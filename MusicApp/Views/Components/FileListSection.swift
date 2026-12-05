import SwiftUI

struct FileListSection: View {
    let files: [File]
    let piece: Piece
    let work: Work

    @Environment(AudioPlayerManager.self) private var audioManager
    @State private var selectedPDF: File?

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
        .fullScreenCover(item: $selectedPDF) { file in
            ScoreReaderView(piece: piece, file: file, work: work) {
                selectedPDF = nil
            }
        }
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

                VStack(alignment: .leading, spacing: 2) {
                    Text(fileLabel(for: file))
                        .font(.subheadline.weight(.medium))
                    if file.isPrimary {
                        Text("Primary")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 12)
            .background(.fill.quaternary)
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled(file.storageURL == nil)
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
            selectedPDF = file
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

/// Full-screen score reader. Swiping past the first/last page moves to the
/// previous/next piece of the work, keeping the same instrument's PDF.
private struct ScoreReaderView: View {
    let work: Work
    let onDone: () -> Void

    @Environment(DataProvider.self) private var dataProvider
    @Environment(AudioPlayerManager.self) private var audioManager

    @State private var piece: Piece
    @State private var file: File
    /// Instrument chosen when the reader was opened; kept across pieces.
    private let instrument: String?
    @State private var startAtEnd = false

    init(piece: Piece, file: File, work: Work, onDone: @escaping () -> Void) {
        self.work = work
        self.onDone = onDone
        self.instrument = file.instrumentName?.lowercased()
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
                }

                if audioManager.isLoaded {
                    MiniPlayerBar(manager: audioManager)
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
        }
    }

    /// The PDF in `piece` for the reader's instrument (or its first PDF if no instrument is known).
    private func matchingPDF(in piece: Piece) -> File? {
        let pdfs = (piece.files ?? []).filter { $0.sourceType == .pdfScore && $0.storageURL != nil }
        guard let instrument else { return pdfs.first }
        return pdfs.first(where: { $0.instrumentName?.lowercased() == instrument })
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
