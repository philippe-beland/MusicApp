import SwiftUI
import PDFKit
#if os(iOS)
import PencilKit
#endif

struct PDFViewerView: View {
    let url: URL
    var title: String = "Score"
    /// Open on the last page (used when arriving from the next piece).
    var startAtEnd: Bool = false
    /// Title of the adjacent piece. `nil` means no neighbour (kept for the caller's API).
    var previousTitle: String? = nil
    var nextTitle: String? = nil
    var onPrevious: (() -> Void)? = nil
    var onNext: (() -> Void)? = nil

    @State private var pdfDocument: PDFDocument?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var currentPage = 0
    @State private var pageCount = 0
    /// Spike: Apple Pencil drawing on top of the pages (iOS only, kept in memory, not saved).
    @State private var isAnnotating = false

    private var hasPrevious: Bool { previousTitle != nil && onPrevious != nil }
    private var hasNext: Bool { nextTitle != nil && onNext != nil }

    var body: some View {
        Group {
            if isLoading {
                ProgressView("Loading PDF...")
            } else if let doc = pdfDocument {
                ZStack(alignment: .bottom) {
                    NativePDFView(
                        document: doc,
                        currentPage: $currentPage,
                        onPrevious: hasPrevious ? onPrevious : nil,
                        onNext: hasNext ? onNext : nil,
                        isAnnotating: isAnnotating
                    )
                    .overlay {
                        HStack(spacing: 0) {
                            Button("") {
                                if currentPage > 0 {
                                    withAnimation { currentPage -= 1 }
                                } else if hasPrevious {
                                    onPrevious?()
                                }
                            }
                            .keyboardShortcut(.leftArrow, modifiers: [])

                            Button("") {
                                if currentPage < pageCount - 1 {
                                    withAnimation { currentPage += 1 }
                                } else if hasNext {
                                    onNext?()
                                }
                            }
                            .keyboardShortcut(.rightArrow, modifiers: [])
                        }
                        .opacity(0)
                        .allowsHitTesting(false)
                    }

                    if pageCount > 1, (0..<pageCount).contains(currentPage) {
                        Text("\(currentPage + 1) / \(pageCount)")
                            .font(.caption)
                            .monospacedDigit()
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(.bottom, 8)
                    }
                }
                #if os(iOS)
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            isAnnotating.toggle()
                        } label: {
                            Image(systemName: isAnnotating ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle")
                        }
                        .accessibilityLabel(isAnnotating ? "Stop annotating" : "Annotate")
                    }
                }
                #endif
            } else {
                ContentUnavailableView(
                    "Could not load PDF",
                    systemImage: "doc.questionmark",
                    description: Text(errorMessage ?? "Unknown error")
                )
            }
        }
        .navigationTitle(title)
        .toolbarTitleDisplayMode(.inline)
        .task(id: url) { await loadPDF() }
    }

    private func loadPDF() async {
        isLoading = true
        errorMessage = nil
        pdfDocument = nil
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            if let doc = PDFDocument(data: data) {
                pdfDocument = doc
                pageCount = doc.pageCount
                currentPage = startAtEnd ? max(doc.pageCount - 1, 0) : 0
            } else {
                errorMessage = "Invalid PDF data."
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

#if os(iOS)
/// System `PDFView` wrapper: one page at a time, horizontal paging, pinch to zoom.
private struct NativePDFView: UIViewRepresentable {
    let document: PDFDocument
    @Binding var currentPage: Int
    /// Called when the reader swipes past the first / last page. `nil` means no neighbouring piece.
    var onPrevious: (() -> Void)?
    var onNext: (() -> Void)?
    /// Whether the Apple Pencil draws on the pages (spike: drawings stay in memory).
    var isAnnotating: Bool = false

    func makeCoordinator() -> Coordinator { Coordinator(currentPage: $currentPage, document: document) }

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePage
        view.displayDirection = .horizontal
        view.usePageViewController(true)
        // Per-page drawing canvases; set before the document so the first page gets its overlay.
        view.pageOverlayViewProvider = context.coordinator
        view.document = document
        if let page = document.page(at: currentPage) { view.go(to: page) }
        NotificationCenter.default.addObserver(
            context.coordinator, selector: #selector(Coordinator.pageChanged(_:)),
            name: .PDFViewPageChanged, object: view
        )
        // Observes swipes alongside PDFView's own gestures (it never consumes them).
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.delegate = context.coordinator
        pan.cancelsTouchesInView = false
        // Fingers only: Pencil strokes must not count as a swipe to the next piece.
        pan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        context.coordinator.currentPage = $currentPage
        context.coordinator.onPrevious = onPrevious
        context.coordinator.onNext = onNext
        context.coordinator.setAnnotating(isAnnotating, in: view)
        if let page = document.page(at: currentPage), view.currentPage != page {
            view.go(to: page)
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate, PDFPageOverlayViewProvider, PKCanvasViewDelegate {
        var currentPage: Binding<Int>
        var onPrevious: (() -> Void)?
        var onNext: (() -> Void)?
        /// Edge state captured when the swipe starts, so a swipe that merely turns onto the
        /// first/last page isn't mistaken for a swipe past it.
        private var startedOnFirstPage = false
        private var startedOnLastPage = false

        // MARK: Annotation spike (in memory only)

        private let document: PDFDocument
        private var isAnnotating = false
        /// Drawings by page index; PDFKit recycles the canvases, so this is the source of truth.
        private var drawings: [Int: PKDrawing] = [:]
        /// Canvases currently on screen, by page index (also stored in each canvas's `tag`).
        private var canvases: [Int: PKCanvasView] = [:]
        private let toolPicker = PKToolPicker()

        init(currentPage: Binding<Int>, document: PDFDocument) {
            self.currentPage = currentPage
            self.document = document
        }

        func setAnnotating(_ on: Bool, in view: PDFView) {
            guard on != isAnnotating else { return }
            isAnnotating = on
            for canvas in canvases.values { canvas.isUserInteractionEnabled = on }
            if on {
                if let page = view.currentPage, let canvas = canvases[document.index(for: page)] {
                    attachToolPicker(to: canvas)
                }
            } else {
                for canvas in canvases.values {
                    toolPicker.setVisible(false, forFirstResponder: canvas)
                    canvas.resignFirstResponder()
                }
            }
        }

        private func attachToolPicker(to canvas: PKCanvasView) {
            toolPicker.addObserver(canvas)
            toolPicker.setVisible(true, forFirstResponder: canvas)
            // The canvas may not be in a window yet when PDFKit hands it over.
            Task { @MainActor in canvas.becomeFirstResponder() }
        }

        // MARK: PDFPageOverlayViewProvider

        func pdfView(_ view: PDFView, overlayViewFor page: PDFPage) -> UIView? {
            let index = document.index(for: page)
            let canvas = PKCanvasView()
            canvas.tag = index
            canvas.drawing = drawings[index] ?? PKDrawing()
            canvas.drawingPolicy = .pencilOnly   // fingers keep paging, zooming and tapping
            canvas.backgroundColor = .clear
            canvas.isOpaque = false
            canvas.isScrollEnabled = false
            canvas.isUserInteractionEnabled = isAnnotating
            canvas.delegate = self
            canvases[index] = canvas
            return canvas
        }

        func pdfView(_ pdfView: PDFView, willDisplayOverlayView overlayView: UIView, for page: PDFPage) {
            guard isAnnotating, let canvas = overlayView as? PKCanvasView else { return }
            attachToolPicker(to: canvas)
        }

        func pdfView(_ pdfView: PDFView, willEndDisplayingOverlayView overlayView: UIView, for page: PDFPage) {
            guard let canvas = overlayView as? PKCanvasView else { return }
            drawings[canvas.tag] = canvas.drawing
            toolPicker.removeObserver(canvas)
            canvases[canvas.tag] = nil
        }

        // MARK: PKCanvasViewDelegate

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            drawings[canvasView.tag] = canvasView.drawing
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool { true }

        @objc func handlePan(_ pan: UIPanGestureRecognizer) {
            guard let view = pan.view as? PDFView, let doc = view.document else { return }
            switch pan.state {
            case .began:
                let index = view.currentPage.map { doc.index(for: $0) } ?? 0
                startedOnFirstPage = index == 0
                startedOnLastPage = index == doc.pageCount - 1
            case .ended:
                // Zoomed in: the swipe pans the page, it isn't a page turn.
                guard abs(view.scaleFactor - view.scaleFactorForSizeToFit) < 0.01 else { return }
                let t = pan.translation(in: view)
                let v = pan.velocity(in: view)
                // Mostly horizontal, and either long enough or fast enough to be deliberate.
                guard abs(t.x) > 2 * abs(t.y), abs(t.x) > 80 || abs(v.x) > 600 else { return }
                if t.x < 0, startedOnLastPage {
                    onNext?()
                } else if t.x > 0, startedOnFirstPage {
                    onPrevious?()
                }
            default:
                break
            }
        }

        @objc func pageChanged(_ notification: Notification) {
            guard let view = notification.object as? PDFView,
                  let page = view.currentPage, let doc = view.document else { return }
            let index = doc.index(for: page)
            if index != currentPage.wrappedValue { currentPage.wrappedValue = index }
        }
    }
}
#else
/// System `PDFView` wrapper for macOS. Moving to the neighbouring piece uses the arrow keys
/// handled by `PDFViewerView` (there is no swipe gesture here).
private struct NativePDFView: NSViewRepresentable {
    let document: PDFDocument
    @Binding var currentPage: Int
    var onPrevious: (() -> Void)?
    var onNext: (() -> Void)?
    /// Not supported on macOS yet (the annotation spike is iPad only).
    var isAnnotating: Bool = false

    func makeCoordinator() -> Coordinator { Coordinator(currentPage: $currentPage) }

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePage
        view.displayDirection = .horizontal
        view.document = document
        if let page = document.page(at: currentPage) { view.go(to: page) }
        NotificationCenter.default.addObserver(
            context.coordinator, selector: #selector(Coordinator.pageChanged(_:)),
            name: .PDFViewPageChanged, object: view
        )
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        context.coordinator.currentPage = $currentPage
        if let page = document.page(at: currentPage), view.currentPage != page {
            view.go(to: page)
        }
    }

    final class Coordinator: NSObject {
        var currentPage: Binding<Int>
        init(currentPage: Binding<Int>) { self.currentPage = currentPage }

        @objc func pageChanged(_ notification: Notification) {
            guard let view = notification.object as? PDFView,
                  let page = view.currentPage, let doc = view.document else { return }
            let index = doc.index(for: page)
            if index != currentPage.wrappedValue { currentPage.wrappedValue = index }
        }
    }
}
#endif
