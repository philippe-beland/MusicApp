import SwiftUI

/// Wraps the piece screen so the user can swipe sideways (or use the arrows) to move
/// between the pieces of the same work.
struct PieceDetailView: View {
    let piece: Piece
    let work: Work
    @Environment(DataProvider.self) private var dataProvider
    @State private var currentID: UUID?
    /// Direction of the last move, so the new page slides in from the matching side.
    @State private var forward = true

    /// Pieces of this piece's edition, so paging never jumps between editions.
    private var pieces: [Piece] {
        (dataProvider.works.first(where: { $0.id == work.id }) ?? work).pieces(in: piece.editionId)
    }

    private var index: Int? { pieces.firstIndex(where: { $0.id == (currentID ?? piece.id) }) }

    private var current: Piece {
        index.map { pieces[$0] } ?? piece
    }

    var body: some View {
        PieceDetailContent(piece: current, work: work)
            .id(current.id)
            .transition(.asymmetric(
                insertion: .move(edge: forward ? .trailing : .leading),
                removal: .move(edge: forward ? .leading : .trailing)
            ).combined(with: .opacity))
            // Horizontal-dominant drags only, so vertical scrolling is untouched.
            .simultaneousGesture(
                DragGesture(minimumDistance: 40)
                    .onEnded { value in
                        let dx = value.translation.width, dy = value.translation.height
                        guard abs(dx) > 80, abs(dx) > abs(dy) * 2 else { return }
                        move(dx < 0 ? 1 : -1)
                    }
            )
            .toolbar {
                ToolbarItemGroup(placement: .bottomBarOrAutomatic) {
                    if pieces.count > 1 {
                        Button { move(-1) } label: { Image(systemName: "chevron.left") }
                            .disabled(!canMove(-1))
                        Spacer()
                        if let index { Text("\(index + 1) of \(pieces.count)").font(.mono(12)) }
                        Spacer()
                        Button { move(1) } label: { Image(systemName: "chevron.right") }
                            .disabled(!canMove(1))
                    }
                }
            }
    }

    private func canMove(_ step: Int) -> Bool {
        guard let index else { return false }
        return pieces.indices.contains(index + step)
    }

    private func move(_ step: Int) {
        guard canMove(step), let index else { return }
        forward = step > 0
        withAnimation(.easeInOut(duration: 0.25)) {
            currentID = pieces[index + step].id
        }
    }
}

/// The study screen for one piece: play it with its sections on a timeline, track progress
/// through the five study steps, then read down the page: info, score, sections, analysis.
private struct PieceDetailContent: View {
    let piece: Piece
    let work: Work
    @Environment(DataProvider.self) private var dataProvider
    @Environment(AudioPlayerManager.self) private var audioManager
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showingSectionPicker = false
    @State private var showingEdit = false
    @State private var showingEditWork = false
    @State private var showingAddFiles = false
    @State private var deletion: DeletionTarget?
    @Environment(\.dismiss) private var dismiss
    @State private var capturedTimeMs = 0
    @State private var occurrenceTarget: OccurrenceEditTarget?
    @State private var showingLeitmotifPicker = false
    /// Playhead (ms) when Add was pressed, so a slow pick still lands where it was heard.
    @State private var pickerStartMs: Int?
    @State private var toast: TagToast?

    /// Live tags land this long before the tap, to make up for reaction time. Editable afterwards.
    private static let liveTagLeadMs = 1000

    /// A single-movement work with just this piece: the piece page stands in for the work page.
    private var isWholeWork: Bool {
        liveWork.workType == .singleMovement && liveWork.editions.count == 1 && liveWork.pieces.count == 1
    }

    /// This piece's edition, whose own cover (when set) replaces the work's.
    private var edition: WorkEdition? {
        liveWork.editions.first { $0.id == livePiece.editionId }
    }

    /// Live piece from the data provider (reflects DB changes), falling back to the snapshot.
    private var livePiece: Piece {
        dataProvider.works
            .flatMap(\.pieces)
            .first(where: { $0.id == piece.id }) ?? piece
    }

    /// Live work, so the cover disappears right after it is removed.
    private var liveWork: Work {
        dataProvider.works.first(where: { $0.id == work.id }) ?? work
    }

    private var hasAudio: Bool {
        livePiece.files?.contains(where: { $0.sourceType == .audio }) ?? false
    }

    var body: some View {
        ScrollView {
            Group {
                if sizeClass == .regular {
                    // Wide windows: player and progress stay on the left while the tabs fill the right.
                    HStack(alignment: .top, spacing: 32) {
                        VStack(alignment: .leading, spacing: 20) {
                            header
                            if hasAudio { PiecePlayer(piece: livePiece, work: work) }
                            liveTagBar
                            PieceProgressStepper(piece: livePiece, workType: work.workType)
                            leftDetails
                        }
                        .frame(width: 340)

                        stackedContent(wide: true)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 20) {
                        header
                        if hasAudio { PiecePlayer(piece: livePiece, work: work) }
                        liveTagBar
                        PieceProgressStepper(piece: livePiece, workType: work.workType)
                        stackedContent(wide: false)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .artworkWash(url: liveWork.artworkURL(for: edition), key: work.title)
        .navigationTitle(work.title)
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Edit") { showingEdit = true }
                Menu {
                    Button { showingEditWork = true } label: {
                        Label("Edit Work", systemImage: "square.and.pencil")
                    }
                    if isWholeWork {
                        // The piece is the work's only content, so deleting it deletes the work.
                        Button(role: .destructive) { deletion = .work(liveWork) } label: {
                            Label("Delete Work", systemImage: "trash")
                        }
                    } else {
                        Button(role: .destructive) { deletion = .piece(livePiece) } label: {
                            Label("Delete Piece", systemImage: "trash")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .confirmDeletion($deletion) { dismiss() }
        .sheet(isPresented: $showingEdit) {
            PieceEditSheet(piece: livePiece, work: work)
        }
        .sheet(isPresented: $showingEditWork) {
            WorkEditSheet(work: liveWork)
        }
        .sheet(isPresented: $showingAddFiles) {
            ImportView(piece: livePiece, work: work).environment(dataProvider)
        }
        .sheet(item: $occurrenceTarget) { target in
            OccurrenceEditSheet(piece: livePiece, work: liveWork, target: target)
        }
        .overlay(alignment: .bottom) {
            if let toast {
                TagToastView(toast: toast) { undo(toast) }
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: toast?.id)
        // Each new tag restarts the timer; the message fades after a few seconds.
        .task(id: toast?.id) {
            guard toast != nil else { return }
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            toast = nil
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 14) {
            HueArtwork(
                hue: Theme.stableHue(for: work.title),
                size: 72,
                cornerRadius: 10,
                imageURL: liveWork.artworkURL(for: edition)
            )
            .artworkEditing(liveWork.editions.count > 1 && edition != nil ? .edition(edition!, in: liveWork) : .work(liveWork))
            VStack(alignment: .leading, spacing: 4) {
                // The work is its one piece, so it is titled like the work.
                Text(isWholeWork ? liveWork.title : livePiece.title)
                    .font(.serif(22, .bold))
                    .foregroundStyle(Theme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Text(isWholeWork
                     ? [work.artist.name, liveWork.form?.displayName].compactMap { $0 }.joined(separator: " · ")
                     : "\(work.artist.name) · \(work.title)")
                    .font(.sans(13))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Stacked sections

    /// `wide` windows show the key facts, credits and genre in the left column (`leftDetails`),
    /// so the Info section here only carries what is left over.
    private func stackedContent(wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 28) {
            if !wide || showsRightInfo {
                stacked("Info") { infoContent(wide: wide) }
            }
            stacked("Score", trailing: { addFileButton }) { scoreContent }
            stacked("Sections", trailing: { addSectionButton }) { sectionsContent }
            if liveWork.editions.count > 1 || !(livePiece.links ?? []).isEmpty {
                PieceLinksSection(piece: livePiece, work: liveWork)
            }
            if showsLeitmotifs {
                stacked("Leitmotifs", trailing: { addLeitmotifButton }) {
                    PieceLeitmotifsContent(piece: livePiece, work: liveWork, editing: $occurrenceTarget) { seekToMs(Double($0)) }
                }
            }
            stacked("Analysis") { analysisContent }
        }
    }

    // MARK: Leitmotifs

    /// Screen music and opera get the section; so does any piece that already has tags.
    private var showsLeitmotifs: Bool {
        liveWork.workType.supportsLeitmotifs || liveWork.universeId != nil || !(livePiece.leitmotifs ?? []).isEmpty
    }

    private var isLoadedHere: Bool { audioManager.nowPlayingPiece?.id == livePiece.id }

    /// Statements already tagged in this piece, per leitmotif.
    private var pieceCounts: [UUID: Int] {
        Dictionary(grouping: livePiece.leitmotifs ?? [], by: \.patternId).mapValues(\.count)
    }

    /// Opens the picker; the leitmotif chosen is tagged at the playhead as it was when this was pressed.
    private func openLeitmotifPicker() {
        pickerStartMs = isLoadedHere ? Int(audioManager.currentTime * 1000) : nil
        showingLeitmotifPicker = true
    }

    private var addLeitmotifButton: some View {
        Button { openLeitmotifPicker() } label: {
            Label("Add", systemImage: "plus")
                .font(.sans(14, .medium))
                .foregroundStyle(Theme.accent)
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showingLeitmotifPicker) {
            LeitmotifPicker(work: liveWork, onPick: { leitmotif in
                showingLeitmotifPicker = false
                tag(leitmotif, atMs: pickerStartMs)
            }, pieceCounts: pieceCounts)
        }
    }

    /// While this piece is loaded in the player, the universe's leitmotifs become one-tap buttons.
    @ViewBuilder
    private var liveTagBar: some View {
        if isLoadedHere, let universeId = liveWork.universeId {
            let leitmotifs = dataProvider.leitmotifs(in: universeId)
            if !leitmotifs.isEmpty {
                LiveTagBar(leitmotifs: leitmotifs, pieceCounts: pieceCounts, onTag: { leitmotif in
                    let now = Int(audioManager.currentTime * 1000)
                    tag(leitmotif, atMs: max(0, now - Self.liveTagLeadMs))
                }, onAddOther: { openLeitmotifPicker() })
            }
        }
    }

    /// Tags a leitmotif with just its time, and offers an Undo for a few seconds.
    private func tag(_ leitmotif: MusicalPattern, atMs startMs: Int?) {
        Task { @MainActor in
            do {
                let occurrence = try await dataProvider.tagLeitmotif(leitmotif, in: livePiece.id, atMs: startMs)
                toast = TagToast(
                    occurrence: occurrence,
                    message: leitmotif.name + (startMs.map { " at \(LeitmotifTime.format($0))" } ?? "")
                )
            } catch {
                dataProvider.report(error, while: "tag the leitmotif")
            }
        }
    }

    private func undo(_ toast: TagToast) {
        Task { @MainActor in
            do {
                try await dataProvider.deleteOccurrence(toast.occurrence)
                if self.toast?.id == toast.id { self.toast = nil }
            } catch {
                dataProvider.report(error, while: "undo the tag")
            }
        }
    }

    private func stacked<Content: View, Trailing: View>(
        _ title: String,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() },
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title)
                    .font(.serif(20, .bold))
                    .foregroundStyle(Theme.primaryText)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                trailing()
            }
            content()
        }
    }

    // MARK: Score

    /// Opens the import sheet pinned to this piece, to attach more files (another instrument's score, audio…).
    private var addFileButton: some View {
        Button {
            showingAddFiles = true
        } label: {
            Label("Add File", systemImage: "plus")
                .font(.sans(14, .medium))
                .foregroundStyle(Theme.accent)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var scoreContent: some View {
        let files = livePiece.files ?? []
        if files.contains(where: { $0.sourceType != .audio }) {
            FileListSection(files: files, piece: livePiece, work: work)
        } else {
            PieceEmptyState(text: "No score files yet. Tap Add File to attach one.")
        }
    }

    // MARK: Sections

    /// Captures the current playback position when this piece is the one playing, else 0:00.
    private var addSectionButton: some View {
        Button {
            capturedTimeMs = (audioManager.nowPlayingPiece?.id == livePiece.id)
                ? Int(audioManager.currentTime * 1000)
                : 0
            showingSectionPicker = true
        } label: {
            Label("Add", systemImage: "plus")
                .font(.sans(14, .medium))
                .foregroundStyle(Theme.accent)
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showingSectionPicker) {
            SectionTypePicker(genre: work.genre) { type in
                showingSectionPicker = false
                addSection(type: type, timeMs: capturedTimeMs)
            }
        }
    }

    @ViewBuilder
    private var sectionsContent: some View {
        if let sections = livePiece.sections, !sections.isEmpty {
            VStack(spacing: 6) {
                ForEach(sections) { section in
                    SectionRowView(section: section, depth: 0, onDelete: { sectionId in
                        Task {
                            do {
                                try await deleteSection(id: sectionId)
                            } catch {
                                dataProvider.report(error, while: "delete the section")
                            }
                            await dataProvider.loadAll()
                        }
                    }, onSeek: { ms in
                        seekToMs(ms)
                    })
                }
            }
        } else {
            PieceEmptyState(text: "No sections yet. Play the piece and tap Add where one starts.")
        }
    }

    private func addSection(type: SectionType, timeMs: Int) {
        Task { @MainActor in
            do {
                try await insertSection(SectionInsert(
                    piece_id: livePiece.id,
                    section_type: type.rawValue,
                    start_time_ms: timeMs
                ))
                await dataProvider.loadAll()
            } catch {
                dataProvider.report(error, while: "add the section")
            }
        }
    }

    /// Jumps to a time in this piece, loading it first when it isn't the one playing.
    private func seekToMs(_ ms: Double) {
        if audioManager.nowPlayingPiece?.id != livePiece.id {
            audioManager.play(piece: livePiece, work: work)
        }
        Task { @MainActor in
            // A freshly loaded file reports no duration for a moment.
            for _ in 0..<10 where audioManager.duration <= 0 {
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard audioManager.duration > 0 else { return }
            audioManager.seek(to: min(max((ms / 1000.0) / audioManager.duration, 0), 1))
        }
    }

    // MARK: Analysis

    private var analysisContent: some View {
        NavigationLink {
            AnalysisMatrixView(piece: livePiece)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "square.grid.3x3.topleft.filled")
                    .font(.title2)
                    .foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Analysis Matrix")
                        .font(.serif(16, .semibold))
                        .foregroundStyle(Theme.primaryText)
                    Text("Sections × instruments, patterns and chords")
                        .font(.sans(13))
                        .foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.tertiaryText)
            }
            .padding(14)
            .cardSurface(cornerRadius: 14)
        }
        .buttonStyle(.plain)
    }

    // MARK: Info

    private var genreText: String? {
        guard let name = livePiece.genreName else { return livePiece.genre?.displayName }
        if let root = livePiece.genre, root.displayName.caseInsensitiveCompare(name) != .orderedSame {
            return "\(name) · \(root.displayName)"
        }
        return name
    }

    private func tempoText(_ bpm: Double) -> String {
        bpm.formatted(.number.precision(.fractionLength(0...2)).grouping(.never)) + " BPM"
    }

    /// Only fields that have a value; gaps are filled from the edit sheet instead of shown as blanks.
    private var factCards: [(label: String, value: String)] {
        let p = livePiece
        let candidates: [(String, String?)] = [
            ("Key", p.keySignature),
            ("Mode", p.modalFlavor),
            ("Tempo", p.tempoBPM.map(tempoText)),
            ("Time", p.timeSignature),
            ("Form", p.form),
            ("Feel", p.feel),
            ("Difficulty", p.difficultyLevel?.capitalized),
            ("Duration", p.durationMS.map { String(format: "%d:%02d", $0 / 1000 / 60, $0 / 1000 % 60) }),
            ("Track №", p.pieceNumber.map(String.init)),
        ]
        return candidates.compactMap { label, value in
            guard let value = value?.trimmedOrNil else { return nil }
            return (label, value)
        }
    }

    private var peopleRows: [(label: String, value: String)] {
        let p = livePiece
        var rows: [(String, String?)] = [
            ("Composer", p.composer),
            ("Librettist", p.librettist),
            ("Copyright", p.copyright),
        ]
        for credit in p.credits ?? [] {
            let label = [credit.role.capitalized, credit.instrument?.name].compactMap { $0 }.joined(separator: " · ")
            rows.append((label, credit.displayName))
        }
        return rows.compactMap { label, value in
            guard let value = value?.trimmedOrNil else { return nil }
            return (label, value)
        }
    }

    private var otherRows: [(label: String, value: String)] {
        let p = livePiece
        let candidates: [(String, String?)] = [
            ("Language", p.language),
            ("Scene", p.sceneDescription),
            ("Time code", p.timecode),
        ]
        return candidates.compactMap { label, value in
            guard let value = value?.trimmedOrNil else { return nil }
            return (label, value)
        }
    }

    /// Key, Tempo, Duration and Track № sit with the player in wide layouts.
    private static let leftFactLabels = ["Key", "Tempo", "Duration", "Track №"]

    private var leftFacts: [(label: String, value: String)] {
        Self.leftFactLabels.compactMap { label in factCards.first { $0.label == label } }
    }

    private var rightFacts: [(label: String, value: String)] {
        factCards.filter { !Self.leftFactLabels.contains($0.label) }
    }

    private var genreRows: [(label: String, value: String)] {
        genreText?.trimmedOrNil.map { [("Genre", $0)] } ?? []
    }

    private var hasAnyInfo: Bool {
        !factCards.isEmpty || !peopleRows.isEmpty || !genreRows.isEmpty || !otherRows.isEmpty
    }

    /// In wide layouts the Info section is only shown when something is left for it.
    private var showsRightInfo: Bool {
        !hasAnyInfo || !rightFacts.isEmpty || !otherRows.isEmpty
    }

    /// Wide layouts: key facts, credits and genre under the progress, in the left column.
    @ViewBuilder
    private var leftDetails: some View {
        let facts = leftFacts, people = peopleRows, genre = genreRows
        if !(facts.isEmpty && people.isEmpty && genre.isEmpty) {
            infoBody(facts: facts, people: people, details: genre)
        }
    }

    @ViewBuilder
    private func infoContent(wide: Bool) -> some View {
        if !hasAnyInfo {
            Button { showingEdit = true } label: {
                Label("Add details", systemImage: "square.and.pencil")
                    .font(.sans(14, .medium))
                    .foregroundStyle(Theme.accent)
            }
            .buttonStyle(.plain)
        } else if wide {
            infoBody(facts: rightFacts, people: [], details: otherRows)
        } else {
            infoBody(facts: factCards, people: peopleRows, details: genreRows + otherRows)
        }
    }

    private func infoBody(
        facts: [(label: String, value: String)],
        people: [(label: String, value: String)],
        details: [(label: String, value: String)]
    ) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            if !facts.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 12)], spacing: 12) {
                    ForEach(facts, id: \.label) { DetailCard(label: $0.label, value: $0.value) }
                }
            }
            if !people.isEmpty { infoGroup("Credits", rows: people) }
            if !details.isEmpty { infoGroup("Details", rows: details) }
        }
    }

    private func infoGroup(_ title: String, rows: [(label: String, value: String)]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.mono(11, .medium))
                .foregroundStyle(Theme.tertiaryText)
            ForEach(rows, id: \.label) { MetadataRow(label: $0.label, value: $0.value) }
        }
    }
}

// MARK: - Player

/// Inline player: the piece's sections laid out on a timeline, with transport and speed.
/// Before the piece is loaded it is a single Play button.
struct PiecePlayer: View {
    let piece: Piece
    let work: Work
    @Environment(AudioPlayerManager.self) private var audioManager

    private var isCurrent: Bool { audioManager.nowPlayingPiece?.id == piece.id }
    private var isPlaying: Bool { isCurrent && audioManager.isPlaying }

    @State private var audioToDelete: File?

    /// Right-click / long-press on the play button offers to delete the piece's audio file(s).
    @ViewBuilder
    private var audioMenu: some View {
        let audioFiles = (piece.files ?? []).filter { $0.sourceType == .audio }
        ForEach(audioFiles) { file in
            Button(role: .destructive) { audioToDelete = file } label: {
                Label(audioFiles.count > 1 ? "Delete \(file.storageURL?.lastPathComponent ?? "Audio File")" : "Delete Audio File",
                      systemImage: "trash")
            }
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            if isCurrent {
                loaded
            } else {
                Button {
                    audioManager.play(piece: piece, work: work)
                } label: {
                    Label("Play", systemImage: "play.fill")
                        .font(.sans(16, .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .foregroundStyle(Theme.accentOn)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .contextMenu { audioMenu }

                if let sections = piece.sections, !sections.isEmpty, let ms = piece.durationMS {
                    // Preview of the structure before pressing play.
                    SectionTimeline(sections: sections, totalMs: Double(ms), progress: 0, onSeek: nil)
                }
            }
        }
        .padding(14)
        .cardSurface(cornerRadius: 14)
        .confirmDeleteFile($audioToDelete)
    }

    @ViewBuilder
    private var loaded: some View {
        let sections = piece.sections ?? []
        let totalMs = audioManager.duration * 1000

        if sections.isEmpty {
            SeekBar(manager: audioManager)
        } else {
            SectionTimeline(
                sections: sections,
                totalMs: totalMs,
                progress: audioManager.duration > 0 ? audioManager.currentTime / audioManager.duration : 0,
                onSeek: { audioManager.seek(to: $0) }
            )
        }

        HStack {
            Text(formatTime(audioManager.currentTime))
            Spacer()
            if let current = currentSection(in: sections, atMs: audioManager.currentTime * 1000) {
                Text(current.label?.trimmedOrNil ?? current.sectionType.displayName)
                    .font(.sans(12, .semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .foregroundStyle(current.sectionType.color)
                    .background(current.sectionType.color.opacity(0.15), in: Capsule())
            }
            Spacer()
            Text(formatTime(audioManager.duration))
        }
        .font(.mono(12))
        .foregroundStyle(Theme.secondaryText)

        HStack(spacing: 30) {
            Button { skip(-10) } label: { Image(systemName: "gobackward.10") }
            Button { audioManager.playPause() } label: {
                Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 46))
            }
            .contextMenu { audioMenu }
            Button { skip(10) } label: { Image(systemName: "goforward.10") }
            SpeedMenuView(manager: audioManager)
        }
        .font(.title2)
        .foregroundStyle(Theme.accent)
        .buttonStyle(.plain)
    }

    private func skip(_ seconds: Double) {
        guard audioManager.duration > 0 else { return }
        audioManager.seek(to: min(max((audioManager.currentTime + seconds) / audioManager.duration, 0), 1))
    }

    /// The section that most recently started at or before `ms`, children included.
    private func currentSection(in sections: [Section], atMs ms: Double) -> Section? {
        func flatten(_ list: [Section]) -> [Section] { list.flatMap { [$0] + flatten($0.children) } }
        return flatten(sections)
            .filter { ($0.startTimeMs.map(Double.init) ?? .infinity) <= ms }
            .max { ($0.startTimeMs ?? 0) < ($1.startTimeMs ?? 0) }
    }
}

/// A bar split into the piece's top-level sections (coloured by type), with a playhead.
/// Dragging or tapping it seeks when `onSeek` is provided.
struct SectionTimeline: View {
    let sections: [Section]
    let totalMs: Double
    let progress: Double
    let onSeek: ((Double) -> Void)?

    private struct Segment: Identifiable {
        let id: UUID
        let type: SectionType
        let start: Double
        let end: Double
    }

    /// Top-level sections with a start time; a missing end runs to the next section or the end.
    private var segments: [Segment] {
        let timed = sections
            .filter { $0.startTimeMs != nil }
            .sorted { ($0.startTimeMs ?? 0) < ($1.startTimeMs ?? 0) }
        return timed.enumerated().map { index, section in
            let start = Double(section.startTimeMs ?? 0)
            let next = index + 1 < timed.count ? timed[index + 1].startTimeMs.map(Double.init) : nil
            return Segment(
                id: section.id,
                type: section.sectionType,
                start: start,
                end: section.endTimeMs.map(Double.init) ?? next ?? totalMs
            )
        }
    }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.divider).frame(height: 10)

                if totalMs > 0 {
                    ForEach(segments) { segment in
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(segment.type.color.opacity(0.6))
                            .frame(width: max(3, width * (segment.end - segment.start) / totalMs - 1.5), height: 10)
                            .offset(x: width * segment.start / totalMs)
                    }
                }

                if onSeek != nil {
                    Capsule()
                        .fill(Theme.primaryText)
                        .frame(width: 3, height: 24)
                        .offset(x: min(max(width * progress - 1.5, 0), width - 3))
                }
            }
            .frame(height: 28)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { value in
                    onSeek?(min(max(value.location.x / width, 0), 1))
                },
                including: onSeek == nil ? .none : .all
            )
        }
        .frame(height: 28)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sections timeline")
    }
}

// MARK: - Progress

/// The study steps in order (bass / guitar / guitar solo only for albums). Tap a step to mark it done or not done.
struct PieceProgressStepper: View {
    let piece: Piece
    let workType: WorkType?
    @Environment(DataProvider.self) private var dataProvider

    private var steps: [PieceStatusFilter] { PieceStatusFilter.applicable(to: workType) }

    private var doneCount: Int { steps.filter { piece[keyPath: $0.keyPath] }.count }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Progress")
                    .font(.serif(16, .bold))
                    .foregroundStyle(Theme.primaryText)
                Spacer()
                Text("\(doneCount) of \(steps.count)")
                    .font(.mono(12))
                    .foregroundStyle(Theme.secondaryText)
            }

            HStack(alignment: .top, spacing: 0) {
                ForEach(steps, id: \.self) { step in
                    let isOn = piece[keyPath: step.keyPath]
                    Button { toggle(step.keyPath, label: step.label) } label: {
                        VStack(spacing: 6) {
                            Image(systemName: isOn ? "checkmark" : step.icon)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(isOn ? Theme.accentOn : Theme.secondaryText)
                                .frame(width: 38, height: 38)
                                .background(isOn ? Theme.accent : Theme.cardFill, in: Circle())
                            Text(step.label)
                                .font(.sans(11, isOn ? .semibold : .regular))
                                .foregroundStyle(isOn ? Theme.primaryText : Theme.secondaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(step.label)
                    .accessibilityValue(isOn ? "Done" : "Not done")
                }
            }
        }
        .padding(14)
        .cardSurface(cornerRadius: 14)
    }

    private func toggle(_ keyPath: WritableKeyPath<Piece, Bool>, label: String) {
        var updated = piece
        updated[keyPath: keyPath].toggle()
        Task {
            do {
                try await dataProvider.savePiece(updated)
            } catch {
                // savePiece has already rolled the change back.
                dataProvider.report(error, while: "update \(label.lowercased())")
            }
        }
    }
}

// MARK: - Edit sheet

/// Edits a piece's metadata in a standard form.
struct PieceEditSheet: View {
    let piece: Piece
    let work: Work
    @Environment(DataProvider.self) private var dataProvider
    @Environment(\.dismiss) private var dismiss

    /// Codes of the `difficulty_level` catalog (the column is a foreign key to it); nil clears the value.
    private static let difficultyOptions: [String?] = [nil, "beginner", "intermediate", "advanced", "expert"]

    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var title: String
    @State private var pieceNumber: String
    @State private var key: String
    @State private var mode: String
    @State private var tempo: String
    @State private var timeSignature: String
    @State private var form: String
    @State private var feel: String
    @State private var difficulty: String?
    @State private var genreId: UUID?
    @State private var durationMin: String
    @State private var durationSec: String
    @State private var composer: String
    @State private var librettist: String
    @State private var copyright: String
    @State private var language: String
    @State private var scene: String
    @State private var timecode: String
    @State private var editionId: UUID

    init(piece: Piece, work: Work) {
        self.piece = piece
        self.work = work
        _editionId = State(initialValue: piece.editionId)
        _title = State(initialValue: piece.title)
        _pieceNumber = State(initialValue: piece.pieceNumber.map(String.init) ?? "")
        _key = State(initialValue: piece.keySignature ?? "")
        _mode = State(initialValue: piece.modalFlavor ?? "")
        _tempo = State(initialValue: piece.tempoBPM.map {
            $0.formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
        } ?? "")
        _timeSignature = State(initialValue: piece.timeSignature ?? "")
        _form = State(initialValue: piece.form ?? "")
        _feel = State(initialValue: piece.feel ?? "")
        _difficulty = State(initialValue: piece.difficultyLevel)
        _genreId = State(initialValue: piece.genreId)
        let seconds = (piece.durationMS ?? 0) / 1000
        _durationMin = State(initialValue: piece.durationMS == nil ? "" : String(seconds / 60))
        _durationSec = State(initialValue: piece.durationMS == nil ? "" : String(seconds % 60))
        _composer = State(initialValue: piece.composer ?? "")
        _librettist = State(initialValue: piece.librettist ?? "")
        _copyright = State(initialValue: piece.copyright ?? "")
        _language = State(initialValue: piece.language ?? "")
        _scene = State(initialValue: piece.sceneDescription ?? "")
        _timecode = State(initialValue: piece.timecode ?? "")
    }

    /// Combined duration in milliseconds, or nil when both fields are blank.
    private var draftDurationMS: Int? {
        let total = (Int(durationMin.trimmed) ?? 0) * 60 + (Int(durationSec.trimmed) ?? 0)
        return total > 0 ? total * 1000 : nil
    }

    var body: some View {
        NavigationStack {
            Form {
                SwiftUI.Section("General") {
                    TextField("Title", text: $title)
                    if work.editions.count > 1 {
                        Picker("Edition", selection: $editionId) {
                            ForEach(work.editions) { Text($0.displayTitle).tag($0.id) }
                        }
                    }
                    TextField("Track number", text: $pieceNumber)
                        .inputKeyboard(.numberPad)
                    HStack {
                        Text("Duration")
                        Spacer()
                        TextField("min", text: $durationMin)
                            .inputKeyboard(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 56)
                        Text(":")
                        TextField("sec", text: $durationSec)
                            .inputKeyboard(.numberPad)
                            .frame(width: 56)
                    }
                }

                SwiftUI.Section("Music") {
                    TextField("Key (e.g. E minor)", text: $key)
                    TextField("Mode (e.g. dorian)", text: $mode)
                    TextField("Tempo (BPM)", text: $tempo)
                        .inputKeyboard(.decimalPad)
                    TextField("Time signature (e.g. 4/4)", text: $timeSignature)
                    TextField("Form (e.g. AABA)", text: $form)
                    TextField("Feel", text: $feel)
                    if !dataProvider.genreOptions.isEmpty {
                        Picker("Genre", selection: $genreId) {
                            Text("None").tag(UUID?.none)
                            ForEach(dataProvider.genreOptions) { Text($0.label).tag(UUID?.some($0.id)) }
                        }
                    }
                    Picker("Difficulty", selection: $difficulty) {
                        ForEach(Self.difficultyOptions, id: \.self) { option in
                            Text(option?.capitalized ?? "—").tag(option)
                        }
                    }
                }

                SwiftUI.Section("Credits") {
                    TextField("Composer", text: $composer)
                    TextField("Librettist", text: $librettist)
                    TextField("Copyright", text: $copyright)
                    TextField("Language", text: $language)
                }

                if work.workType.showsFilmFields {
                    SwiftUI.Section("Film") {
                        TextField("Scene", text: $scene, axis: .vertical)
                            .lineLimit(2...5)
                        TextField("Time code (e.g. 01:23:45)", text: $timecode)
                    }
                }

                if let errorMessage {
                    SwiftUI.Section { Text(errorMessage).foregroundStyle(.red) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Edit Piece")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save") { save() }
                            .fontWeight(.semibold)
                            .disabled(title.trimmed.isEmpty)
                    }
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
    }

    private func save() {
        isSaving = true
        errorMessage = nil
        Task {
            do {
                let update = PieceUpdate(
                    // Only sent when the piece is moved to another edition.
                    edition_id: editionId == piece.editionId ? nil : editionId,
                    title: title.trimmed,
                    piece_number: Int(pieceNumber.trimmed),
                    language: language.trimmedOrNil,
                    composer: composer.trimmedOrNil,
                    librettist: librettist.trimmedOrNil,
                    copyright: copyright.trimmedOrNil,
                    key_signature: key.trimmedOrNil,
                    modal_flavor: mode.trimmedOrNil,
                    time_signature: timeSignature.trimmedOrNil,
                    tempo_bpm: Double(tempo.trimmed.replacingOccurrences(of: ",", with: ".")),
                    duration_ms: draftDurationMS,
                    difficulty_level: difficulty,
                    feel: feel.trimmedOrNil,
                    // Without the genre list loaded the picker has nothing to show, so leave the genre alone.
                    genre_id: dataProvider.genreOptions.isEmpty ? nil : .some(genreId),
                    form: form.trimmedOrNil,
                    scene_description: scene.trimmedOrNil,
                    time_code: timecode.trimmedOrNil
                )
                try await dataProvider.updatePieceFields(id: piece.id, update: update)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }
}

// MARK: - Empty state

struct PieceEmptyState: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.sans(14))
            .foregroundStyle(Theme.secondaryText)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
    }
}

// MARK: - Detail Card

struct DetailCard: View {
    let label: String
    let value: String?

    var body: some View {
        VStack(spacing: 4) {
            Text(value ?? "—")
                .font(.serif(17, .bold))
                .foregroundStyle(Theme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.sans(12))
                .foregroundStyle(Theme.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .cardSurface(cornerRadius: 12)
    }
}

// MARK: - Section styling

extension SectionType {
    /// Colour used for a section's badge and its segment on the timeline.
    var color: Color {
        switch self {
        case .intro, .outro: .blue
        case .verse: .green
        case .chorus: .orange
        case .bridge, .transition: .purple
        case .solo: .red
        case .preChorus: .yellow
        case .interlude: .teal
        case .exposition, .development, .recapitulation: .indigo
        case .coda: .mint
        case .theme, .variation: .cyan
        case .scene: .pink
        case .other: .secondary
        }
    }
}

// MARK: - Section Row View

struct SectionRowView: View {
    let section: Section
    let depth: Int
    var onDelete: ((UUID) -> Void)?
    var onSeek: ((Double) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                // Section type badge
                Text(section.sectionType.displayName)
                    .font(.mono(10, .semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(section.sectionType.color.opacity(0.18), in: Capsule())
                    .foregroundStyle(section.sectionType.color)

                // Label
                Text(section.label?.isEmpty == false ? section.label! : section.sectionType.displayName)
                    .font(.serif(14, .semibold))
                    .foregroundStyle(Theme.primaryText)

                Spacer()

                // Time range (tap to seek)
                if let start = section.startTimeMs {
                    Button {
                        let seekMs = Double(max(0, start - 2000))
                        onSeek?(seekMs)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "play.circle")
                                .font(.system(size: 12))
                            Text(timeString(Double(start)) + (section.endTimeMs.map { " – " + timeString(Double($0)) } ?? ""))
                                .font(.mono(11))
                        }
                        .foregroundStyle(Theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                }
            }

            // Children (indented)
            if !section.children.isEmpty {
                ForEach(section.children) { child in
                    SectionRowView(section: child, depth: depth + 1, onDelete: onDelete, onSeek: onSeek)
                        .padding(.leading, 16)
                }
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .padding(.leading, CGFloat(depth) * 16)
        .background(
            depth == 0 ? AnyShapeStyle(Theme.surface) : AnyShapeStyle(Color.clear),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay {
            if depth == 0 {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            }
        }
        .contextMenu {
            if onDelete != nil {
                Button(role: .destructive) {
                    onDelete?(section.id)
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
    }

    private func timeString(_ ms: Double) -> String {
        let totalSeconds = Int(ms / 1000)
        return String(format: "%d:%02d", totalSeconds / 60, totalSeconds % 60)
    }
}
