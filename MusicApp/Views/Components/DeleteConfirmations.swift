import SwiftUI

extension File {
    /// A short name for dialogs, e.g. "Bass PDF score" or "audio file".
    var displayName: String {
        let kind: String = switch sourceType {
        case .audio: "audio file"
        case .pdfScore: "PDF score"
        case .musicxml: "MusicXML file"
        case .musescore: "MuseScore file"
        case .guitarPro: "Guitar Pro file"
        case .midi: "MIDI file"
        case .video: "video"
        case .artwork: "artwork"
        }
        guard let instrument = instrumentName?.trimmedOrNil else { return kind }
        return "\(instrument) \(kind)"
    }
}

// MARK: - Delete file

private struct DeleteFileConfirmation: ViewModifier {
    @Binding var file: File?

    @Environment(DataProvider.self) private var dataProvider
    @Environment(AudioPlayerManager.self) private var audioManager

    func body(content: Content) -> some View {
        content.confirmationDialog(
            file.map { "Delete \($0.displayName)?" } ?? "Delete file?",
            isPresented: Binding(get: { file != nil }, set: { if !$0 { file = nil } }),
            titleVisibility: .visible,
            presenting: file
        ) { file in
            Button("Delete", role: .destructive) { delete(file) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This removes the file from your library and from storage. It can't be undone.")
        }
    }

    private func delete(_ file: File) {
        Task {
            // Don't leave the player holding a file that no longer exists.
            if file.sourceType == .audio, audioManager.nowPlayingPiece?.id == file.pieceId {
                audioManager.stop()
            }
            do {
                try await dataProvider.deleteFile(file)
            } catch {
                dataProvider.report(error, while: "delete the file")
            }
        }
    }
}

// MARK: - Delete piece / work / artist

/// Something that can be deleted along with everything under it.
enum DeletionTarget: Identifiable {
    case piece(Piece)
    case work(Work)
    case edition(WorkEdition)
    case artist(Artist)

    var id: UUID {
        switch self {
        case .piece(let piece): piece.id
        case .work(let work): work.id
        case .edition(let edition): edition.id
        case .artist(let artist): artist.id
        }
    }

    var name: String {
        switch self {
        case .piece(let piece): piece.title
        case .work(let work): work.title
        case .edition(let edition): edition.displayTitle
        case .artist(let artist): artist.name
        }
    }

    var kind: String {
        switch self {
        case .piece: "piece"
        case .work: "work"
        case .edition: "edition"
        case .artist: "artist"
        }
    }
}

private struct EntityDeletion: ViewModifier {
    @Binding var target: DeletionTarget?
    let onDeleted: () -> Void

    @Environment(DataProvider.self) private var dataProvider
    @Environment(AudioPlayerManager.self) private var audioManager

    private func impact(of target: DeletionTarget) -> DataProvider.DeletionImpact {
        switch target {
        case .piece(let piece): dataProvider.deletionImpact(of: piece)
        case .work(let work): dataProvider.deletionImpact(of: work)
        case .edition(let edition): dataProvider.deletionImpact(of: edition)
        case .artist(let artist): dataProvider.deletionImpact(of: artist)
        }
    }

    private func message(for target: DeletionTarget) -> String {
        var impact = impact(of: target)
        let tail = "Their files are also removed from storage. This can't be undone."
        switch target {
        case .piece:
            return "This permanently deletes “\(target.name)”, its \(impact.files == 1 ? "file" : "\(impact.files) files"), sections and analysis. Its files are also removed from storage. This can't be undone."
        case .work:
            impact.works = 0
            return "This permanently deletes “\(target.name)” with \(impact.summary), including their sections and analysis. \(tail)"
        case .edition:
            return "This permanently deletes this edition with \(impact.summary), including their sections and analysis. \(tail)"
        case .artist:
            let shared = impact.sharedWorks > 0
                ? " \(impact.sharedWorks) shared with other artists \(impact.sharedWorks == 1 ? "is" : "are") kept."
                : ""
            return "This permanently deletes “\(target.name)” with \(impact.summary), including their sections and analysis.\(shared) \(tail)"
        }
    }

    func body(content: Content) -> some View {
        content.confirmationDialog(
            target.map { "Delete \($0.kind) “\($0.name)”?" } ?? "Delete?",
            isPresented: Binding(get: { target != nil }, set: { if !$0 { target = nil } }),
            titleVisibility: .visible,
            presenting: target
        ) { target in
            Button("Delete \(target.kind.capitalized)", role: .destructive) { delete(target) }
            Button("Cancel", role: .cancel) {}
        } message: { target in
            Text(message(for: target))
        }
    }

    private func delete(_ target: DeletionTarget) {
        let affected = impact(of: target).pieceIDs
        Task {
            // Don't leave the player holding something that no longer exists.
            if let playing = audioManager.nowPlayingPiece?.id, affected.contains(playing) {
                audioManager.stop()
            }
            do {
                switch target {
                case .piece(let piece): try await dataProvider.deletePiece(piece)
                case .work(let work): try await dataProvider.deleteWork(work)
                case .edition(let edition): try await dataProvider.deleteEdition(edition)
                case .artist(let artist): try await dataProvider.deleteArtist(artist)
                }
                onDeleted()
            } catch {
                dataProvider.report(error, while: "delete the \(target.kind)")
            }
        }
    }
}

extension View {
    /// Asks before deleting `file` (from storage and the library) whenever the binding is set.
    func confirmDeleteFile(_ file: Binding<File?>) -> some View {
        modifier(DeleteFileConfirmation(file: file))
    }

    /// Asks before deleting a piece, work or artist with everything under it. `onDeleted` runs after it
    /// succeeds, e.g. to leave the screen that showed it.
    func confirmDeletion(_ target: Binding<DeletionTarget?>, onDeleted: @escaping () -> Void = {}) -> some View {
        modifier(EntityDeletion(target: target, onDeleted: onDeleted))
    }
}
