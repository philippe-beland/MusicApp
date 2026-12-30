import SwiftUI

struct FileListSection: View {
    let files: [File]
    let piece: Piece
    let work: Work

    @Environment(AudioPlayerManager.self) private var audioManager
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif
    @State private var selectedPDF: File?
    @State private var fileToDelete: File?

    private var pdfFiles: [File] {
        files.filter { $0.sourceType == .pdfScore }
    }

    private var otherFiles: [File] {
        files.filter { $0.sourceType != .audio && $0.sourceType != .pdfScore }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // PDF scores grid
            if !pdfFiles.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Sheet Music")
                        .font(.title3.bold())

                    LazyVGrid(columns: [
                        GridItem(.adaptive(minimum: 100), spacing: 12)
                    ], spacing: 12) {
                        ForEach(pdfFiles) { file in
                            let color = instrumentColor(for: file)
                            Button {
                                handleTap(file)
                            } label: {
                                VStack(spacing: 6) {
                                    Image(systemName: "doc.richtext")
                                        .font(.largeTitle)
                                        .foregroundStyle(color)
                                    Text(fileLabel(for: file))
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.center)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(color.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                            .disabled(file.storageURL == nil)
                            .contextMenu { deleteButton(for: file) }
                        }
                    }
                }
            }

            // Other files (MusicXML, MIDI, etc.)
            if !otherFiles.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Files")
                        .font(.title3.bold())

                    ForEach(otherFiles) { file in
                        fileRow(file)
                    }
                }
            }
        }
        #if os(iOS)
        .fullScreenCover(item: $selectedPDF) { file in
            ScoreReaderView(piece: piece, file: file, work: work) {
                selectedPDF = nil
            }
        }
        #endif
        .confirmDeleteFile($fileToDelete)
    }

    @ViewBuilder
    private func fileRow(_ file: File) -> some View {
        Button {
            handleTap(file)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: iconName(for: file.sourceType))
                    .font(.title3)
                    .foregroundStyle(iconColor(for: file.sourceType))
                    .frame(width: 32)

                Text(fileLabel(for: file))
                    .font(.subheadline.weight(.medium))

                Spacer()
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 12)
            .background(.fill.quaternary)
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled(file.storageURL == nil)
        .contextMenu { deleteButton(for: file) }
    }

    private func deleteButton(for file: File) -> some View {
        Button(role: .destructive) { fileToDelete = file } label: {
            Label("Delete File", systemImage: "trash")
        }
    }

    private func handleTap(_ file: File) {
        switch file.sourceType {
        case .pdfScore:
            if audioManager.nowPlayingPiece?.id != piece.id,
               let audioFile = piece.files?.first(where: { $0.sourceType == .audio }),
               let audioURL = audioFile.storageURL {
                audioManager.load(url: audioURL)
                audioManager.nowPlayingPiece = piece
                audioManager.nowPlayingWork = work
            }
            #if os(macOS)
            // On Mac the score opens in its own window, which can go full screen and sit beside the library.
            openWindow(id: ScoreReaderRoute.windowID, value: ScoreReaderRoute(workID: work.id, pieceID: piece.id, fileID: file.id))
            #else
            selectedPDF = file
            #endif
        default:
            break
        }
    }

    private func iconName(for type: SourceType) -> String {
        switch type {
        case .audio: "speaker.wave.2.fill"
        case .pdfScore: "doc.richtext"
        case .musicxml: "doc.text"
        case .musescore: "music.note.list"
        case .guitarPro: "guitars"
        case .midi: "pianokeys"
        case .video: "film"
        case .artwork: "photo"
        }
    }

    private func iconColor(for type: SourceType) -> Color {
        switch type {
        case .audio: .blue
        case .pdfScore: .red
        case .musicxml: .orange
        case .video: .purple
        default: .secondary
        }
    }

    private func instrumentColor(for file: File) -> Color {
        guard let name = file.instrumentName?.lowercased() else { return .white }
        if name.contains("bass") { return .blue }
        if name.contains("guitar") { return .red }
        if name.contains("drum") || name.contains("percussion") { return .yellow }
        if name.contains("piano") || name.contains("keyboard") || name.contains("organ") { return .purple }
        return .white
    }

    private func fileLabel(for file: File) -> String {
        if file.sourceType == .pdfScore, let instrument = file.instrumentName {
            return instrument
        }
        switch file.sourceType {
        case .audio: return "Audio"
        case .pdfScore: return "PDF Score"
        case .musicxml: return "MusicXML"
        case .musescore: return "MuseScore"
        case .guitarPro: return "Guitar Pro"
        case .midi: return "MIDI"
        case .video: return "Video"
        case .artwork: return "Artwork"
        }
    }
}

#if os(macOS)
/// Identifies the score a Mac reader window shows.
struct ScoreReaderRoute: Codable, Hashable {
    static let windowID = "score-reader"
    let workID: UUID
    let pieceID: UUID
    let fileID: UUID
}

/// Content of the Mac score window: finds the route's score in the loaded library.
struct ScoreReaderWindow: View {
    let route: ScoreReaderRoute?
    @Environment(DataProvider.self) private var dataProvider
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let route,
           let work = dataProvider.works.first(where: { $0.id == route.workID }),
           let piece = work.pieces.first(where: { $0.id == route.pieceID }),
           let file = piece.files?.first(where: { $0.id == route.fileID }) {
            ScoreReaderView(piece: piece, file: file, work: work) { dismiss() }
        } else {
            ProgressView()   // the library is still loading
        }
    }
}
#endif

/// Full-screen score reader (a window on Mac). Swiping past the first/last page moves to the
/// previous/next piece of the work, keeping the same instrument's PDF.
struct ScoreReaderView: View {
    let work: Work
    let onDone: () -> Void

    @Environment(DataProvider.self) private var dataProvider
    @Environment(AudioPlayerManager.self) private var audioManager

    @State private var piece: Piece
    @State private var file: File
    /// Instrument chosen when the reader was opened; kept across pieces.
    /// `nil` means the full score (a PDF not tied to one instrument).
    private let instrumentId: UUID?
    @State private var startAtEnd = false
    /// Bars start hidden so the page uses the full screen; a tap on the page toggles them.
    #if os(iOS)
    @State private var barsHidden = true
    #else
    // The Mac has no navigation bar to reveal, so the mini player starts visible.
    @State private var barsHidden = false
    #endif

    init(piece: Piece, file: File, work: Work, onDone: @escaping () -> Void) {
        self.work = work
        self.onDone = onDone
        self.instrumentId = file.instrumentId
        _piece = State(initialValue: piece)
        _file = State(initialValue: file)
    }

    /// Pieces of the work (in album order) that have a PDF for the current instrument.
    private var readablePieces: [(piece: Piece, file: File)] {
        let liveWork = dataProvider.works.first(where: { $0.id == work.id }) ?? work
        return liveWork.pieces.compactMap { p in
            matchingPDF(in: p).map { (p, $0) }
        }
    }

    private var currentIndex: Int? {
        readablePieces.firstIndex(where: { $0.piece.id == piece.id })
    }

    private var previous: (piece: Piece, file: File)? {
        guard let i = currentIndex, i > 0 else { return nil }
        return readablePieces[i - 1]
    }

    private var next: (piece: Piece, file: File)? {
        guard let i = currentIndex, i < readablePieces.count - 1 else { return nil }
        return readablePieces[i + 1]
    }

    private var audioURL: URL? {
        piece.files?.first(where: { $0.sourceType == .audio })?.storageURL
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                if let url = file.storageURL {
                    PDFViewerView(
                        url: url,
                        title: piece.title,
                        startAtEnd: startAtEnd,
                        previousTitle: previous?.piece.title,
                        nextTitle: next?.piece.title,
                        onPrevious: { go(to: previous, startAtEnd: true) },
                        onNext: { go(to: next, startAtEnd: false) }
                    )
                    .id(url)
                    .ignoresSafeArea(edges: .bottom)
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.2)) { barsHidden.toggle() }
                    }
                }

                // Hidden together with the navigation bar so the page can use the full height.
                if audioManager.isLoaded, !barsHidden {
                    MiniPlayerBar(manager: audioManager)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done", action: onDone)
                }
                if !audioManager.isLoaded, let audioURL {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            audioManager.load(url: audioURL)
                            audioManager.nowPlayingPiece = piece
                            audioManager.nowPlayingWork = work
                            audioManager.playPause()
                        } label: {
                            Image(systemName: "play.circle")
                        }
                    }
                }
            }
            #if os(iOS)
            .toolbarVisibility(barsHidden ? .hidden : .visible, for: .navigationBar)
            .statusBarHidden(barsHidden)
            .persistentSystemOverlays(barsHidden ? .hidden : .automatic)
            #endif
        }
    }

    /// The PDF in `piece` for the reader's instrument — or the full score when the reader was opened on one.
    private func matchingPDF(in piece: Piece) -> File? {
        let pdfs = (piece.files ?? []).filter { $0.sourceType == .pdfScore && $0.storageURL != nil }
        return pdfs.first(where: { $0.instrumentId == instrumentId })
    }

    private func go(to target: (piece: Piece, file: File)?, startAtEnd: Bool) {
        guard let target else { return }
        self.startAtEnd = startAtEnd
        piece = target.piece
        file = target.file

        // Keep the audio in sync with the score being read (loaded, not auto-played).
        if audioManager.nowPlayingPiece?.id != target.piece.id {
            if let url = target.piece.files?.first(where: { $0.sourceType == .audio })?.storageURL {
                audioManager.load(url: url)
                audioManager.nowPlayingPiece = target.piece
                audioManager.nowPlayingWork = work
            } else {
                audioManager.stop()
                audioManager.nowPlayingPiece = nil
            }
        }
    }
}
