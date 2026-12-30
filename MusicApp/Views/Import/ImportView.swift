import SwiftUI
import UniformTypeIdentifiers

/// What the library already holds for the names typed in the review form.
struct ImportMatch {
    var artist: Artist?
    var work: Work?
    /// The work's edition of the chosen type and subtitle, if it has one.
    var edition: WorkEdition?
    var piece: Piece?
}

/// Collects files/folders into pieces and walks through them one piece at a time. Files that name the
/// same artist, work and piece (a guitar score and a bass score, say) share one form. Each piece is
/// pre-filled from its files' contents, reviewed (everything editable), then imported together.
@MainActor
@Observable
final class ImportViewModel {
    var drafts: [ImportDraft] = []
    var selectedID: UUID?
    var isImporting = false
    var pickerError: String?
    /// Set when files are being added to a specific piece; nil means "make pieces from the files".
    var pickerTarget: UUID?

    /// Security-scoped roots stay open until the sheet closes so folder contents remain readable.
    private var scopedURLs: [URL] = []

    var selectedIndex: Int? { drafts.firstIndex { $0.id == selectedID } }

    var pending: [ImportDraft] { drafts.filter { !$0.pendingFiles.isEmpty } }
    var pendingCount: Int { pending.count }

    // MARK: Adding

    /// Adds files (or the files inside folders). With a `draftID` they join that piece; otherwise they
    /// are grouped into pieces by the artist, work and title their names suggest.
    func add(_ urls: [URL], genres: [GenreRow], to draftID: UUID? = nil) {
        for root in urls {
            if root.startAccessingSecurityScopedResource() { scopedURLs.append(root) }
            let isDir = (try? root.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            for url in isDir ? Self.files(in: root) : [root] {
                guard !drafts.contains(where: { $0.files.contains { $0.url == url } }) else { continue }
                let meta = FilenameMetadata(url: url)
                let file = Self.file(for: url, meta: meta)

                // Same shape as `ImportDraft.groupKey` for a draft with the default edition.
                let defaults = ImportDraft(artist: meta.artistName, work: meta.workTitle, title: meta.title, files: [])
                let key = defaults.groupKey
                let index = draftID.flatMap { id in drafts.firstIndex { $0.id == id } }
                    ?? drafts.firstIndex { !$0.isFinished && $0.groupKey == key }

                if let index {
                    drafts[index].files.append(file)
                } else {
                    var draft = ImportDraft(
                        artist: meta.artistName, work: meta.workTitle, title: meta.title, files: [file]
                    )
                    let number = meta.pieceNumber.map(String.init) ?? ""
                    draft.details.pieceNumber = number
                    draft.prefill.pieceNumber = number
                    drafts.append(draft)
                    if selectedID == nil { selectedID = draft.id }
                }
                if file.isInspecting { inspect(file.id, genres: genres) }
            }
        }
    }

    /// Starts an empty draft for a piece that already exists; files added to it go on that piece.
    /// The form starts from the piece's own values, so what the new files add stands out.
    func seed(piece: Piece, work: Work) {
        var draft = ImportDraft(artist: work.artist.name, work: work.title, title: piece.title, files: [])
        draft.lock = ImportDraft.Lock(
            piece: piece, workID: work.id, workArtworkURL: work.artworkURL?.absoluteString
        )
        draft.details = ImportDetails(piece: piece)
        // Edits to existing values should save; blank fields still never clear anything.
        draft.overwriteExisting = true
        drafts = [draft]
        selectedID = draft.id
    }

    func stopAccess() {
        scopedURLs.forEach { $0.stopAccessingSecurityScopedResource() }
        scopedURLs = []
    }

    func removeSelected() {
        guard let index = selectedIndex else { return }
        let next = nextPendingID(after: index)
        drafts.remove(at: index)
        selectedID = next ?? drafts.first?.id
    }

    func removeFile(_ fileID: UUID, from draftID: UUID) {
        guard let d = drafts.firstIndex(where: { $0.id == draftID }) else { return }
        drafts[d].files.removeAll { $0.id == fileID }
        // A piece that already exists stays on screen so more files can be chosen.
        if drafts[d].files.isEmpty && drafts[d].lock == nil { removeSelected() }
    }

    // MARK: Matching

    /// Compares the typed names with the loaded library, so the form can say "In library" or "New".
    func match(for draft: ImportDraft, in provider: DataProvider) -> ImportMatch {
        func same(_ a: String, _ b: String) -> Bool {
            a.trimmed.localizedCaseInsensitiveCompare(b.trimmed) == .orderedSame
        }
        guard let artistName = draft.artist.trimmedOrNil,
              let artist = provider.artists.first(where: { $0.matches(artistName) })
        else { return ImportMatch() }

        // Same quirk as the import pipeline: "Artist - Title" works keep only the title part.
        let raw = draft.work.trimmed
        let workTitle = raw.components(separatedBy: " - ").dropFirst().first?.trimmed ?? raw
        guard !workTitle.isEmpty,
              let work = provider.works.first(where: { w in
                  same(w.title, workTitle) && w.artists.contains { $0.artistId == artist.id }
              })
        else { return ImportMatch(artist: artist) }

        // Pieces are matched inside the chosen edition: the same title can be an album track and a cue.
        let subtitle = draft.editionSubtitle.trimmed
        guard let edition = work.editions.first(where: {
            $0.editionType == draft.editionType && same($0.subtitle ?? "", subtitle)
        }) else { return ImportMatch(artist: artist, work: work) }

        guard let title = draft.title.trimmedOrNil,
              let piece = work.pieces(in: edition.id).first(where: { same($0.title, title) })
        else { return ImportMatch(artist: artist, work: work, edition: edition) }
        return ImportMatch(artist: artist, work: work, edition: edition, piece: piece)
    }

    // MARK: Importing

    /// Imports every file of the piece being reviewed, then moves on to the next piece waiting.
    func importSelected(then refresh: () async -> Void) async {
        guard let id = selectedID else { return }
        isImporting = true
        let succeeded = await perform(id)
        isImporting = false
        await refresh()
        if succeeded, let index = selectedIndex, let next = nextPendingID(after: index) { selectedID = next }
    }

    func importAllPending(then refresh: () async -> Void) async {
        isImporting = true
        for id in pending.map(\.id) {
            selectedID = id
            _ = await perform(id)
        }
        isImporting = false
        await refresh()
    }

    func skipSelected() { selectNextPending() }

    func selectNextPending() {
        guard let index = selectedIndex, let next = nextPendingID(after: index) else { return }
        selectedID = next
    }

    func hasOtherPending(than id: UUID) -> Bool {
        pending.contains { $0.id != id }
    }

    /// Prepares the piece once, then uploads each pending file into it. A file that fails doesn't stop
    /// the others; it can be retried, because files already imported are recognised and skipped.
    private func perform(_ draftID: UUID) async -> Bool {
        guard let draft = drafts.first(where: { $0.id == draftID }) else { return false }
        let files = draft.pendingFiles

        var target: ImportService.Target
        do {
            target = try await ImportService.prepare(draft)
        } catch {
            for file in files { setStatus(.failed(error.localizedDescription), file: file.id) }
            return false
        }

        var allSucceeded = true
        for file in files {
            setStatus(.importing, file: file.id)
            do {
                setStatus(.done(try await ImportService.importFile(file, into: &target)), file: file.id)
            } catch {
                setStatus(.failed(error.localizedDescription), file: file.id)
                allSucceeded = false
            }
        }
        return allSucceeded
    }

    private func setStatus(_ status: ImportFile.Status, file fileID: UUID) {
        guard let (d, f) = locate(fileID) else { return }
        drafts[d].files[f].status = status
    }

    private func locate(_ fileID: UUID) -> (draft: Int, file: Int)? {
        for (d, draft) in drafts.enumerated() {
            if let f = draft.files.firstIndex(where: { $0.id == fileID }) { return (d, f) }
        }
        return nil
    }

    /// The next piece still to import after `index`, wrapping around to the start.
    private func nextPendingID(after index: Int) -> UUID? {
        let ordered = Array(drafts[(index + 1)...]) + Array(drafts[..<index])
        return ordered.first { !$0.pendingFiles.isEmpty }?.id
    }

    // MARK: Reading files

    /// Reads the file's tags / parsed score and fills the piece's blank details from it.
    private func inspect(_ fileID: UUID, genres: [GenreRow]) {
        Task {
            guard let (d, f) = locate(fileID),
                  let type = drafts[d].files[f].sourceType else { return }
            let url = drafts[d].files[f].url
            var content = FileContentMetadata()
            var note: String?
            do {
                content = try await ImportService.readContent(of: url, sourceType: type)
            } catch {
                note = error.localizedDescription
            }
            guard let (d, f) = locate(fileID) else { return }
            drafts[d].files[f].artwork = content.artwork
            drafts[d].files[f].inspectNote = note
            drafts[d].files[f].isInspecting = false

            let incoming = ImportDetails(
                content: content, pieceNumber: nil,
                genreId: ImportService.matchGenre(tag: content.genre, in: genres)
            )
            var details = drafts[d].details
            var prefill = drafts[d].prefill
            ImportDetails.fillBlanks(&details, &prefill, from: incoming)
            drafts[d].details = details
            drafts[d].prefill = prefill
        }
    }

    private static func files(in folder: URL) -> [URL] {
        guard let e = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        return (e.allObjects as? [URL] ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
            .filter { SourceType.from(pathExtension: $0.pathExtension) != nil }
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    private static func file(for url: URL, meta: FilenameMetadata) -> ImportFile {
        let type = SourceType.from(pathExtension: url.pathExtension)
        var status = ImportFile.Status.ready
        if type == nil {
            status = .unsupported("Unknown file type")
        } else if type?.bunnyFolder == nil {
            status = .unsupported("\(type!.importLabel) import isn't supported yet")
        }
        var file = ImportFile(url: url, sourceType: type, instrumentName: meta.instrumentName, status: status)
        file.isInspecting = file.isImportable
        return file
    }
}

// MARK: - Screen

struct ImportView: View {
    @Environment(DataProvider.self) private var dataProvider
    @Environment(\.dismiss) private var dismiss

    @State private var model: ImportViewModel
    @State private var showingPicker = false
    /// True when adding files to one existing piece rather than importing new pieces.
    private let isLockedToPiece: Bool

    /// With a piece and its work, the sheet adds files to that piece; without, it imports new pieces.
    init(piece: Piece? = nil, work: Work? = nil) {
        let model = ImportViewModel()
        if let piece, let work { model.seed(piece: piece, work: work) }
        _model = State(initialValue: model)
        isLockedToPiece = piece != nil && work != nil
    }

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.background.ignoresSafeArea())
                .navigationTitle(isLockedToPiece ? "Add Files" : "Import")
                .toolbarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if let index = model.selectedIndex { actionBar(for: model.drafts[index]) }
                }
                .fileImporter(
                    isPresented: $showingPicker,
                    allowedContentTypes: [.item, .folder],
                    allowsMultipleSelection: true
                ) { result in
                    let target = model.pickerTarget
                    model.pickerTarget = nil
                    switch result {
                    case .success(let urls): model.add(urls, genres: dataProvider.genreTree, to: target)
                    case .failure(let error): model.pickerError = error.localizedDescription
                    }
                }
                .alert("Couldn't open files", isPresented: .constant(model.pickerError != nil)) {
                    Button("OK") { model.pickerError = nil }
                } message: {
                    Text(model.pickerError ?? "")
                }
        }
        .tint(Theme.accent)
        .interactiveDismissDisabled(model.isImporting)
        .onDisappear { model.stopAccess() }
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        if model.drafts.isEmpty {
            emptyState
        } else if let index = model.selectedIndex {
            let draft = model.drafts[index]
            VStack(spacing: 0) {
                if model.drafts.count > 1 {
                    ImportQueueStrip(
                        drafts: model.drafts,
                        selectedID: $model.selectedID,
                        locked: model.isImporting
                    )
                }
                ScrollView {
                    ImportReviewView(
                        draft: $model.drafts[index],
                        match: model.match(for: draft, in: dataProvider),
                        suggestions: suggestions(for: draft),
                        genreOptions: dataProvider.genreOptions,
                        editable: !model.isImporting,
                        onAddFile: {
                            model.pickerTarget = draft.id
                            showingPicker = true
                        },
                        onRemoveFile: { model.removeFile($0, from: draft.id) }
                    )
                    .id(draft.id)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
    }

    /// Existing names the form can offer, narrowed by what has already been matched.
    private func suggestions(for draft: ImportDraft) -> ImportSuggestions {
        let match = model.match(for: draft, in: dataProvider)
        func sorted(_ names: [String]) -> [String] {
            Array(Set(names)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        }
        return ImportSuggestions(
            artists: sorted(dataProvider.artists.map(\.name)),
            works: sorted(dataProvider.works
                .filter { work in match.artist.map { a in work.artists.contains { $0.artistId == a.id } } ?? false }
                .map(\.title)),
            pieces: sorted(match.edition.flatMap { e in match.work?.pieces(in: e.id).map(\.title) } ?? [])
        )
    }

    private var emptyState: some View {
        VStack(spacing: 22) {
            ZStack {
                Circle().fill(Theme.accentTint).frame(width: 96, height: 96)
                Image(systemName: "square.and.arrow.down.on.square")
                    .font(.system(size: 38, weight: .light))
                    .foregroundStyle(Theme.accent)
            }
            VStack(spacing: 8) {
                Text("Add to your library")
                    .font(.serif(24, .bold))
                    .foregroundStyle(Theme.primaryText)
                Text("Pick files and review what we found before it's saved. Files for the same piece, like a guitar and a bass score, share one form.")
                    .font(.sans(14))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.secondaryText)
            }
            Button {
                model.pickerTarget = nil
                showingPicker = true
            } label: {
                Label("Choose Files or Folders", systemImage: "plus")
                    .font(.sans(16, .semibold))
                    .padding(.horizontal, 22)
                    .padding(.vertical, 13)
                    .background(Theme.accent, in: Capsule())
                    .foregroundStyle(Theme.accentOn)
            }
            .buttonStyle(.plain)

            HStack(spacing: 6) {
                ForEach(["Audio", "PDF", "MusicXML", "MuseScore", "MIDI", "Artwork"], id: \.self) { PillTag(text: $0) }
            }
            .padding(.top, 4)
        }
        .padding(32)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Close") { dismiss() }.disabled(model.isImporting)
        }
        if !model.drafts.isEmpty && !isLockedToPiece {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    model.pickerTarget = nil
                    showingPicker = true
                } label: { Image(systemName: "plus") }
                    .disabled(model.isImporting)
                Menu {
                    if model.pendingCount > 1 {
                        Button { importAll() } label: {
                            Label("Import All Remaining (\(model.pendingCount))", systemImage: "square.and.arrow.down.on.square")
                        }
                    }
                    Button(role: .destructive) { model.removeSelected() } label: {
                        Label("Remove This Piece", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .disabled(model.isImporting)
            }
        }
    }

    // MARK: Action bar

    @ViewBuilder private func actionBar(for draft: ImportDraft) -> some View {
        let hasOthers = model.hasOtherPending(than: draft.id)
        let count = draft.pendingFiles.count
        VStack(spacing: 10) {
            if draft.files.isEmpty && draft.lock != nil {
                ImportBarButton("Import", systemImage: "square.and.arrow.down", style: .primary, isDisabled: true) {}
            } else if !draft.hasImportableFile {
                ImportBarButton("Remove", style: .secondary) { model.removeSelected() }
            } else if draft.isImporting {
                ImportBarButton("Importing…", style: .primary, isBusy: true) {}
            } else if draft.isFinished {
                if hasOthers {
                    ImportBarButton("Next Piece", systemImage: "arrow.right", style: .primary) { model.selectNextPending() }
                } else {
                    ImportBarButton("Done", style: .primary) { dismiss() }
                }
            } else {
                ImportBarButton(
                    draft.hasFailure ? "Try Again" : (count > 1 ? "Import \(count) Files" : "Import"),
                    systemImage: "square.and.arrow.down",
                    style: .primary,
                    isDisabled: draft.isInspecting || model.isImporting
                ) { start() }
                if hasOthers {
                    ImportBarButton("Skip for Now", style: .plain) { model.skipSelected() }
                        .disabled(model.isImporting)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(.regularMaterial)
        .overlay(alignment: .top) { Divider() }
    }

    private func start() {
        Task { await model.importSelected { await dataProvider.loadAll() } }
    }

    private func importAll() {
        Task { await model.importAllPending { await dataProvider.loadAll() } }
    }
}

// MARK: - Queue strip

/// Horizontal chips, one per piece, so you can see progress and jump between pieces.
private struct ImportQueueStrip: View {
    let drafts: [ImportDraft]
    @Binding var selectedID: UUID?
    let locked: Bool

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(drafts) { draft in
                    chip(draft)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    private func chip(_ draft: ImportDraft) -> some View {
        let selected = draft.id == selectedID
        let name = draft.title.trimmedOrNil ?? draft.files.first?.fileName ?? "Untitled"
        return Button {
            selectedID = draft.id
        } label: {
            HStack(spacing: 6) {
                statusIcon(draft)
                Text(name)
                    .font(.sans(13, selected ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 140, alignment: .leading)
                if draft.files.count > 1 {
                    Text("\(draft.files.count)")
                        .font(.mono(10, .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Theme.cardFill, in: Capsule())
                }
            }
            .foregroundStyle(selected ? Theme.accent : Theme.secondaryText)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(selected ? Theme.accentTint : Theme.surface, in: Capsule())
            .overlay { Capsule().strokeBorder(selected ? Theme.editBorder : Theme.border, lineWidth: 1) }
        }
        .buttonStyle(.plain)
        .disabled(locked)
        .animation(.snappy(duration: 0.2), value: selected)
    }

    @ViewBuilder private func statusIcon(_ draft: ImportDraft) -> some View {
        if draft.isImporting {
            ProgressView().controlSize(.mini)
        } else if draft.isFinished {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(ImportPalette.success)
        } else if draft.hasFailure {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(ImportPalette.failure)
        } else if !draft.hasImportableFile {
            Image(systemName: "slash.circle").foregroundStyle(Theme.tertiaryText)
        } else {
            Image(systemName: draft.files.first?.sourceType?.symbol ?? "doc").foregroundStyle(Theme.tertiaryText)
        }
    }
}

// MARK: - Bar button

private struct ImportBarButton: View {
    enum Style { case primary, secondary, plain }

    let title: String
    var systemImage: String?
    let style: Style
    var isBusy = false
    var isDisabled = false
    let action: () -> Void

    init(
        _ title: String, systemImage: String? = nil, style: Style,
        isBusy: Bool = false, isDisabled: Bool = false, action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.style = style
        self.isBusy = isBusy
        self.isDisabled = isDisabled
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isBusy { ProgressView().tint(Theme.accentOn) }
                else if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
            .font(.sans(16, style == .plain ? .medium : .semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, style == .plain ? 6 : 14)
            .foregroundStyle(foreground)
            .background {
                switch style {
                case .primary:
                    RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.accent)
                case .secondary:
                    RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.cardFill)
                case .plain:
                    Color.clear
                }
            }
            .opacity(isDisabled ? 0.5 : 1)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled || isBusy)
    }

    private var foreground: Color {
        switch style {
        case .primary: Theme.accentOn
        case .secondary: Theme.primaryText
        case .plain: Theme.secondaryText
        }
    }
}
