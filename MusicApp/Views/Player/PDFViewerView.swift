import SwiftUI
import PDFKit
import WebKit

struct PDFViewerView: View {
    let url: URL
    var title: String = "Score"
    /// Open on the last page (used when arriving from the next piece).
    var startAtEnd: Bool = false
    /// Title of the adjacent piece, shown on the edge page. `nil` means no neighbour.
    var previousTitle: String? = nil
    var nextTitle: String? = nil
    var onPrevious: (() -> Void)? = nil
    var onNext: (() -> Void)? = nil

    @State private var pdfDocument: PDFDocument?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var currentPage = 0
    @State private var pageCount = 0

    /// Tags for the edge pages placed before the first / after the last page.
    private var previousEdgeTag: Int { -1 }
    private var nextEdgeTag: Int { pageCount }

    private var hasPrevious: Bool { previousTitle != nil && onPrevious != nil }
    private var hasNext: Bool { nextTitle != nil && onNext != nil }

    var body: some View {
        Group {
            if isLoading {
                ProgressView("Loading PDF...")
            } else if let doc = pdfDocument {
                ZStack(alignment: .bottom) {
                    TabView(selection: $currentPage) {
                        if let previousTitle, hasPrevious {
                            EdgePageView(direction: .previous, title: previousTitle)
                                .tag(previousEdgeTag)
                        }
                        ForEach(0..<pageCount, id: \.self) { index in
                            PDFPageView(document: doc, pageIndex: index)
                                .tag(index)
                        }
                        if let nextTitle, hasNext {
                            EdgePageView(direction: .next, title: nextTitle)
                                .tag(nextEdgeTag)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .onChange(of: currentPage) { _, newValue in
                        // Swiping onto an edge page moves to the adjacent piece.
                        if newValue == previousEdgeTag, hasPrevious {
                            onPrevious?()
                        } else if newValue == nextEdgeTag, hasNext {
                            onNext?()
                        }
                    }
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
            } else {
                ContentUnavailableView(
                    "Could not load PDF",
                    systemImage: "doc.questionmark",
                    description: Text(errorMessage ?? "Unknown error")
                )
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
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

/// Placeholder page shown past the first/last page, announcing the adjacent piece.
private struct EdgePageView: View {
    enum Direction { case previous, next }

    let direction: Direction
    let title: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: direction == .next ? "chevron.right.circle" : "chevron.left.circle")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text(direction == .next ? "Next" : "Previous")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(title)
                .font(.headline)
                .multilineTextAlignment(.center)
            ProgressView()
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Renders a single PDF page as an image to avoid PDFKit Metal crashes.
struct PDFPageView: View {
    let document: PDFDocument
    let pageIndex: Int

    var body: some View {
        GeometryReader { geo in
            if let image = renderPage(size: geo.size) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func renderPage(size: CGSize) -> UIImage? {
        guard let page = document.page(at: pageIndex) else { return nil }
        let pageRect = page.bounds(for: .mediaBox)

        let scale = min(size.width / pageRect.width, size.height / pageRect.height)
        let renderSize = CGSize(width: pageRect.width * scale, height: pageRect.height * scale)

        let renderer = UIGraphicsImageRenderer(size: renderSize)
        return renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: renderSize))

            ctx.cgContext.translateBy(x: 0, y: renderSize.height)
            ctx.cgContext.scaleBy(x: scale, y: -scale)

            page.draw(with: .mediaBox, to: ctx.cgContext)
        }
    }
}
