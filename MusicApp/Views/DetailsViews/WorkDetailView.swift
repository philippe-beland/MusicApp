import SwiftUI

// MARK: - Work-type field relevance

/// Which metadata fields make sense for each kind of work. `.other` shows
/// everything since we can't know what applies. Read mode additionally keeps a
/// field visible whenever it contains data, so nothing gets silently hidden.
extension WorkType {
    /// Opus number and premiere date/location (classical forms).
    var showsClassicalFields: Bool {
        switch self {
        case .multiMovement, .singleMovement, .opera, .other: true
        case .album, .soundtrack: false
        }
    }

    /// Film title and director (screen music).
    var showsFilmFields: Bool {
        switch self {
        case .soundtrack, .other: true
        case .album, .multiMovement, .singleMovement, .opera: false
        }
    }

    /// Label, producer, recording studio (recorded releases).
    var showsRecordingFields: Bool {
        switch self {
        case .album, .soundtrack, .other: true
        case .multiMovement, .singleMovement, .opera: false
        }
    }

    /// Classical works name their pieces movements; releases name them tracks.
    var pieceNoun: String {
        switch self {
        case .multiMovement, .singleMovement, .opera: "Movement"
        case .album, .soundtrack, .other: "Track"
        }
    }
}

struct WorkDetailView: View {
    let work: Work
    @Environment(AudioPlayerManager.self) private var audioManager
    @Environment(DataProvider.self) private var dataProvider
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showingNewPiece = false
    @State private var showingEdit = false
    @State private var deletion: DeletionTarget?
    @State private var selectedEditionId: UUID?
    @Environment(\.dismiss) private var dismiss

    /// Live copy from the data provider, so edits show up while this screen is open.
    private var liveWork: Work {
        dataProvider.works.first(where: { $0.id == work.id }) ?? work
    }

    /// The edition being shown: the picked one, else the work's first.
    private var currentEdition: WorkEdition? {
        liveWork.editions.first { $0.id == selectedEditionId } ?? liveWork.editions.first
    }

    /// Pieces of the shown edition, in work order.
    private var editionPieces: [Piece] {
        currentEdition.map { liveWork.pieces(in: $0.id) } ?? liveWork.pieces
    }

    private var displayedPieces: [Piece] {
        guard dataProvider.isFiltering else { return editionPieces }
        return editionPieces.filter { dataProvider.piecePassesFilters($0) }
    }

    /// Cover edits go to the shown edition when the work has several, else to the work itself.
    private var coverTarget: ArtworkTarget {
        if liveWork.editions.count > 1, let edition = currentEdition { .edition(edition, in: liveWork) }
        else { .work(liveWork) }
    }

    private var pieceLabel: String {
        liveWork.workType.pieceNoun + "s"
    }

    private func hasAudio(_ piece: Piece) -> Bool {
        piece.files?.contains(where: { $0.sourceType == .audio }) ?? false
    }

    private var currentPieceInWork: Piece? {
        liveWork.pieces.first { $0.id == audioManager.nowPlayingPiece?.id }
    }

    var body: some View {
        // A single-movement work is its one piece: skip the work page and show the piece.
        if liveWork.workType == .singleMovement, liveWork.editions.count == 1,
           liveWork.pieces.count == 1, let only = liveWork.pieces.first {
            PieceDetailView(piece: only, work: liveWork)
        } else {
            workBody
        }
    }

    private var workBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header
                editionPicker
                tracks
                if liveWork.artists.count > 1 || liveWork.artists.first.map({ $0.role != .composer }) == true {
                    WorkArtistsSection(artists: liveWork.artists)
                }
                details
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .artworkWash(url: liveWork.artworkURL(for: currentEdition), key: liveWork.title)
        .navigationTitle(liveWork.title)
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { showingNewPiece = true } label: {
                    Label("Add \(liveWork.workType.pieceNoun)", systemImage: "plus")
                }
                Button("Edit") { showingEdit = true }
                Menu {
                    Button(role: .destructive) { deletion = .work(liveWork) } label: {
                        Label("Delete Work", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .confirmDeletion($deletion) { dismiss() }
        .sheet(isPresented: $showingNewPiece) {
            if let edition = currentEdition { NewPieceView(work: liveWork, editionId: edition.id) }
        }
        .sheet(isPresented: $showingEdit) { WorkEditSheet(work: liveWork) }
    }

    // MARK: Header

    private var header: some View {
        let wide = sizeClass == .regular
        return Group {
            if wide {
                HStack(alignment: .bottom, spacing: 28) {
                    WorkCover(work: liveWork, edition: currentEdition).frame(width: 240).artworkEditing(coverTarget, badge: true)
                    headerInfo(alignment: .leading)
                    Spacer(minLength: 0)
                }
            } else {
                VStack(spacing: 18) {
                    WorkCover(work: liveWork, edition: currentEdition).frame(maxWidth: 260).artworkEditing(coverTarget, badge: true)
                    headerInfo(alignment: .center)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func headerInfo(alignment: HorizontalAlignment) -> some View {
        let textAlignment: TextAlignment = alignment == .leading ? .leading : .center
        return VStack(alignment: alignment, spacing: 6) {
            Text(liveWork.title)
                .font(.serif(28, .bold))
                .foregroundStyle(Theme.primaryText)
                .multilineTextAlignment(textAlignment)

            if liveWork.artist.id != Artist.unknown.id {
                NavigationLink {
                    ArtistDetailView(artist: liveWork.artist)
                } label: {
                    Text(liveWork.artist.name)
                        .font(.sans(17, .medium))
                        .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
            }

            Text(metaLine)
                .font(.sans(13))
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(textAlignment)

            if let universe = dataProvider.universe(id: liveWork.universeId) {
                NavigationLink {
                    UniverseDetailView(universe: universe)
                } label: {
                    Label(universe.name, systemImage: "film.stack")
                        .font(.sans(13, .medium))
                        .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
            }

            progressSummary
                .padding(.top, 6)

            playButton
                .padding(.top, 8)
        }
    }

    /// "Album · Rock · 1986 · 8 tracks · 47 min"
    private var metaLine: String {
        var parts = [liveWork.form?.displayName ?? liveWork.workType.displayName]
        if liveWork.genre != .other { parts.append(liveWork.genre.displayName) }
        if let date = currentEdition?.releaseDate ?? liveWork.releaseDate {
            parts.append(String(Calendar.current.component(.year, from: date)))
        }
        let count = editionPieces.count
        if count > 0 {
            parts.append("\(count) \(count == 1 ? "track" : "tracks")")
        }
        let totalMS = editionPieces.compactMap(\.durationMS).reduce(0, +)
        if totalMS >= 60_000 { parts.append("\(totalMS / 60_000) min") }
        return parts.joined(separator: " · ")
    }

    /// How far through the work the study statuses are.
    @ViewBuilder
    private var progressSummary: some View {
        let pieces = editionPieces
        if !pieces.isEmpty {
            let listened = pieces.filter(\.listened).count
            let analyzed = pieces.filter(\.analyzed).count
            VStack(spacing: 5) {
                ProgressView(value: Double(listened), total: Double(pieces.count))
                    .tint(Theme.accent)
                    .frame(maxWidth: 220)
                Text("\(listened) of \(pieces.count) listened · \(analyzed) analyzed")
                    .font(.sans(12))
                    .foregroundStyle(Theme.tertiaryText)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var playButton: some View {
        let playable = displayedPieces.first(where: hasAudio)
        let active = currentPieceInWork != nil
        let playing = active && audioManager.isPlaying
        return Button {
            if active {
                audioManager.playPause()
            } else if let playable {
                audioManager.play(piece: playable, work: liveWork)
            }
        } label: {
            Label(playing ? "Pause" : (active ? "Resume" : "Play"),
                  systemImage: playing ? "pause.fill" : "play.fill")
                .font(.sans(16, .semibold))
                .padding(.horizontal, 28)
                .padding(.vertical, 10)
                .foregroundStyle(Theme.accentOn)
                .background(Theme.accent, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!active && playable == nil)
        .opacity(!active && playable == nil ? 0.4 : 1)
    }

    // MARK: Editions

    /// Switches between the work's editions; hidden while there is only one.
    @ViewBuilder
    private var editionPicker: some View {
        let editions = liveWork.editions
        if editions.count > 1 {
            let selection = Binding<UUID?>(
                get: { currentEdition?.id },
                set: { selectedEditionId = $0 }
            )
            if editions.count <= 3 {
                Picker("Edition", selection: selection) {
                    ForEach(editions) { Text($0.displayTitle).tag(UUID?.some($0.id)) }
                }
                .pickerStyle(.segmented)
            } else {
                Picker("Edition", selection: selection) {
                    ForEach(editions) { Text($0.displayTitle).tag(UUID?.some($0.id)) }
                }
                .pickerStyle(.menu)
            }
        }
    }

    // MARK: Tracks

    @ViewBuilder
    private var tracks: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeaderLabel(title: pieceLabel, count: displayedPieces.count)

            if displayedPieces.isEmpty {
                Text(liveWork.pieces.isEmpty ? "Nothing here yet. Use + to add one." : "Everything is hidden by the current filters.")
                    .font(.sans(14))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(displayedPieces.enumerated()), id: \.element.id) { index, piece in
                        if index > 0 { Divider().padding(.leading, 52) }
                        TrackRow(
                            piece: piece,
                            work: liveWork,
                            number: piece.pieceNumber ?? index + 1,
                            hasAudio: hasAudio(piece),
                            isCurrent: audioManager.nowPlayingPiece?.id == piece.id,
                            isPlaying: audioManager.nowPlayingPiece?.id == piece.id && audioManager.isPlaying,
                            onPlay: { audioManager.play(piece: piece, work: liveWork) }
                        )
                    }
                }
                .cardSurface(cornerRadius: 14)

                let hidden = liveWork.pieces.count - displayedPieces.count
                if hidden > 0 {
                    Text("\(hidden) hidden by filters")
                        .font(.sans(12))
                        .foregroundStyle(Theme.tertiaryText)
                }
            }
        }
    }

    // MARK: Details

    /// Only the fields that have a value; gaps are filled from the edit sheet instead of shown as blanks.
    private var detailRows: [(label: String, value: String)] {
        let w = liveWork
        let dateStyle = Date.FormatStyle(date: .abbreviated, time: .omitted)
        let edition = currentEdition
        let candidates: [(String, String?)] = [
            ("Release date", (edition?.releaseDate ?? w.releaseDate)?.formatted(dateStyle)),
            ("Release catalogue no.", edition?.catalogNumber),
            ("Country", w.country),
            ("Opus", w.opus),
            ("Catalogue", w.catalogueNumber),
            ("Premiere", w.premiereDate?.formatted(dateStyle)),
            ("Premiere location", w.premiereLocation),
            ("Label", edition?.recordLabel ?? w.label),
            ("Producer", w.producer),
            ("Studio", w.recordingStudio),
            ("Film", w.filmTitle),
            ("Director", w.director),
            ("Awards", w.awards.isEmpty ? nil : w.awards.joined(separator: ", ")),
            ("Notes", w.notes),
        ]
        return candidates.compactMap { label, value in
            guard let value = value?.trimmedOrNil else { return nil }
            return (label, value)
        }
    }

    @ViewBuilder
    private var details: some View {
        let rows = detailRows
        if rows.isEmpty {
            Button { showingEdit = true } label: {
                Label("Add details", systemImage: "square.and.pencil")
                    .font(.sans(14, .medium))
                    .foregroundStyle(Theme.accent)
            }
            .buttonStyle(.plain)
        } else {
            VStack(alignment: .leading, spacing: 14) {
                Text("Details")
                    .font(.serif(16, .bold))
                    .foregroundStyle(Theme.primaryText)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                          alignment: .leading, spacing: 14) {
                    ForEach(rows, id: \.label) { row in
                        MetadataRow(label: row.label, value: row.value)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .cardSurface(cornerRadius: 14)
        }
    }
}

// MARK: - Track row

struct TrackRow: View {
    let piece: Piece
    let work: Work
    let number: Int
    let hasAudio: Bool
    let isCurrent: Bool
    let isPlaying: Bool
    let onPlay: () -> Void

    private func formatDuration(_ ms: Int) -> String {
        String(format: "%d:%02d", ms / 1000 / 60, ms / 1000 % 60)
    }

    var body: some View {
        HStack(spacing: 4) {
            NavigationLink {
                PieceDetailView(piece: piece, work: work)
            } label: {
                HStack(spacing: 12) {
                    // Track number, or an animated bars icon on the current track.
                    Group {
                        if isCurrent {
                            Image(systemName: "waveform")
                                .symbolEffect(.variableColor.iterative, isActive: isPlaying)
                                .foregroundStyle(Theme.accent)
                        } else {
                            Text("\(number)")
                                .font(.mono(13))
                                .foregroundStyle(Theme.tertiaryText)
                        }
                    }
                    .frame(width: 28)

                    Text(piece.title)
                        .font(.sans(16, isCurrent ? .semibold : .regular))
                        .foregroundStyle(isCurrent ? Theme.accent : Theme.primaryText)
                        .lineLimit(2)

                    Spacer(minLength: 8)

                    ProgressDots(piece: piece, workType: work.workType)

                    if let ms = piece.durationMS {
                        Text(formatDuration(ms))
                            .font(.mono(12))
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: onPlay) {
                Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.title2)
                    .foregroundStyle(hasAudio ? Theme.accent : Theme.tertiaryText.opacity(0.5))
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!hasAudio)
            .accessibilityLabel(isPlaying ? "Pause \(piece.title)" : "Play \(piece.title)")
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .padding(.vertical, 6)
        .background(isCurrent ? Theme.accentTint : Color.clear)
    }
}

// MARK: - Edit sheet

/// Edits a work's metadata in a standard form. Fields follow the chosen work type, and values
/// in sections that are hidden for that type are kept.
struct WorkEditSheet: View {
    let work: Work
    @Environment(DataProvider.self) private var dataProvider
    @Environment(\.dismiss) private var dismiss

    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var title: String
    @State private var type: WorkType
    @State private var form: WorkForm?
    @State private var country: String
    @State private var hasReleaseDate: Bool
    @State private var releaseDate: Date
    @State private var opus: String
    @State private var catalogue: String
    @State private var premiereLocation: String
    @State private var filmTitle: String
    @State private var director: String
    @State private var label: String
    @State private var producer: String
    @State private var studio: String
    @State private var awards: [String]
    @State private var notes: String
    @State private var universeId: UUID?
    @State private var showingNewUniverse = false
    @State private var newUniverseName = ""

    /// Genre lives on the pieces, so the work-level choice applies to all of them.
    private enum GenreChoice: Hashable {
        case unchanged
        case noGenre
        case genre(UUID)

        var genreId: UUID? {
            if case .genre(let id) = self { return id }
            return nil
        }
    }
    @State private var genreChoice: GenreChoice
    private let initialGenreChoice: GenreChoice
    private let piecesDiffer: Bool

    init(work: Work) {
        self.work = work
        _title = State(initialValue: work.title)
        _type = State(initialValue: work.workType)
        _form = State(initialValue: work.form)
        _country = State(initialValue: work.country ?? "")
        _hasReleaseDate = State(initialValue: work.releaseDate != nil)
        _releaseDate = State(initialValue: work.releaseDate ?? Date())
        _opus = State(initialValue: work.opus ?? "")
        _catalogue = State(initialValue: work.catalogueNumber ?? "")
        _premiereLocation = State(initialValue: work.premiereLocation ?? "")
        _filmTitle = State(initialValue: work.filmTitle ?? "")
        _director = State(initialValue: work.director ?? "")
        _label = State(initialValue: work.label ?? "")
        _producer = State(initialValue: work.producer ?? "")
        _studio = State(initialValue: work.recordingStudio ?? "")
        _awards = State(initialValue: work.awards)
        _notes = State(initialValue: work.notes ?? "")
        _universeId = State(initialValue: work.universeId)

        // All pieces share one genre (or none) -> show it; they differ -> leave them as they are.
        let genreIds = Set(work.pieces.map(\.genreId))
        piecesDiffer = genreIds.count > 1
        let initial: GenreChoice
        if genreIds.count == 1, let only = genreIds.first {
            initial = only.map { GenreChoice.genre($0) } ?? .noGenre
        } else {
            initial = .unchanged
        }
        initialGenreChoice = initial
        _genreChoice = State(initialValue: initial)
    }

    var body: some View {
        NavigationStack {
            Form {
                SwiftUI.Section("General") {
                    TextField("Title", text: $title)
                    Picker("Type", selection: $type) {
                        ForEach(WorkType.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    if type.showsClassicalFields {
                        Picker("Form", selection: $form) {
                            Text("None").tag(WorkForm?.none)
                            ForEach(WorkForm.allCases, id: \.self) { Text($0.displayName).tag(WorkForm?.some($0)) }
                        }
                    }
                    TextField("Country", text: $country)
                    Toggle("Release date", isOn: $hasReleaseDate)
                    if hasReleaseDate {
                        DatePicker("Date", selection: $releaseDate, displayedComponents: .date)
                    }
                }

                if !work.pieces.isEmpty && !dataProvider.genreOptions.isEmpty {
                    SwiftUI.Section {
                        Picker("Genre", selection: $genreChoice) {
                            if initialGenreChoice == .unchanged {
                                Text(piecesDiffer ? "Keep each piece's genre" : "Unchanged").tag(GenreChoice.unchanged)
                            }
                            Text("None").tag(GenreChoice.noGenre)
                            ForEach(dataProvider.genreOptions) { Text($0.label).tag(GenreChoice.genre($0.id)) }
                        }
                    } footer: {
                        Text("Applies to every piece in this work.")
                    }
                }

                if type.showsClassicalFields {
                    SwiftUI.Section("Classical") {
                        TextField("Opus", text: $opus)
                        TextField("Catalogue (e.g. BWV 1007)", text: $catalogue)
                        TextField("Premiere location", text: $premiereLocation)
                    }
                }
                if type.showsFilmFields {
                    SwiftUI.Section("Film") {
                        TextField("Film title", text: $filmTitle)
                        TextField("Director", text: $director)
                    }
                }
                if type.supportsLeitmotifs || universeId != nil {
                    SwiftUI.Section {
                        Picker("Universe", selection: $universeId) {
                            Text("None").tag(UUID?.none)
                            ForEach(dataProvider.universes) { Text($0.name).tag(UUID?.some($0.id)) }
                        }
                        Button("New Universe…") { newUniverseName = ""; showingNewUniverse = true }
                    } header: {
                        Text("Universe")
                    } footer: {
                        Text("Pieces of this work can be tagged with the universe's leitmotifs.")
                    }
                }
                if type.showsRecordingFields {
                    SwiftUI.Section("Recording") {
                        TextField("Label", text: $label)
                        TextField("Producer", text: $producer)
                        TextField("Studio", text: $studio)
                    }
                }

                EditionsEditSection(workId: work.id)

                SwiftUI.Section("Awards") {
                    ForEach(awards.indices, id: \.self) { index in
                        TextField("Award", text: $awards[index])
                    }
                    .onDelete { awards.remove(atOffsets: $0) }
                    Button("Add Award") { awards.append("") }
                }

                SwiftUI.Section("Notes") {
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(3...8)
                }

                if let errorMessage {
                    SwiftUI.Section { Text(errorMessage).foregroundStyle(.red) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Edit Work")
            .toolbarTitleDisplayMode(.inline)
            .alert("New Universe", isPresented: $showingNewUniverse) {
                TextField("Name (e.g. Star Wars)", text: $newUniverseName)
                Button("Create") {
                    guard let name = newUniverseName.trimmedOrNil else { return }
                    Task {
                        do { universeId = try await dataProvider.createUniverse(name: name).id }
                        catch { errorMessage = error.localizedDescription }
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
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
                var updated = work
                updated.title = title.trimmed
                updated.workType = type
                updated.form = form
                updated.country = country.trimmedOrNil
                updated.releaseDate = hasReleaseDate ? releaseDate : nil
                updated.opus = opus.trimmedOrNil
                updated.catalogueNumber = catalogue.trimmedOrNil
                updated.premiereLocation = premiereLocation.trimmedOrNil
                updated.filmTitle = filmTitle.trimmedOrNil
                updated.director = director.trimmedOrNil
                updated.label = label.trimmedOrNil
                updated.producer = producer.trimmedOrNil
                updated.recordingStudio = studio.trimmedOrNil
                updated.awards = awards.map(\.trimmed).filter { !$0.isEmpty }
                updated.notes = notes.trimmedOrNil
                updated.universeId = universeId
                try await dataProvider.saveWork(updated)
                if genreChoice != initialGenreChoice, genreChoice != .unchanged {
                    try await dataProvider.setGenre(workId: work.id, genreId: genreChoice.genreId)
                }
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }
}

// MARK: - Credited artists

struct WorkArtistsSection: View {
    let artists: [WorkArtist]
    @Environment(DataProvider.self) private var dataProvider

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeaderLabel(title: "Artists", count: artists.count)

            VStack(spacing: 4) {
                ForEach(artists) { credit in
                    NavigationLink {
                        ArtistDetailView(artist: credit.artist)
                    } label: {
                        HStack(spacing: 12) {
                            HueAvatar(hue: Theme.stableHue(for: credit.artist.name),
                                      initials: String(credit.artist.name.prefix(1)).uppercased(), size: 28,
                                      imageURL: credit.artist.imageURL)
                            Text(credit.artist.name)
                                .font(.sans(15))
                                .foregroundStyle(Theme.primaryText)
                            Spacer()
                            Text(credit.role.displayName)
                                .font(.mono(10, .medium))
                                .foregroundStyle(Theme.secondaryText)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.tertiaryText)
                        }
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct MetadataRow: View {
    let label: String
    let value: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.mono(10, .medium))
                .foregroundStyle(Theme.secondaryText)
            Text(value ?? "—")
                .font(.sans(14))
                .foregroundStyle(value == nil ? Theme.tertiaryText : Theme.primaryText)
        }
    }
}

// MARK: - New Piece View

struct NewPieceView: View {
    @Environment(DataProvider.self) private var dataProvider
    @Environment(\.dismiss) private var dismiss

    let work: Work
    /// The edition the new piece is added to.
    let editionId: UUID
    @State private var title = ""
    @State private var pieceNumber = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                SwiftUI.Section(header: FormSectionHeader(title: "General")) {
                    TextField("Title", text: $title)
                    TextField("Track Number", text: $pieceNumber)
                        .inputKeyboard(.numberPad)
                }

                if let error = errorMessage {
                    SwiftUI.Section {
                        Text(error).foregroundStyle(.red)
                    }
                }
            }
            .themedForm()
            .navigationTitle("New Piece")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Create") { create() }
                            .disabled(title.trimmed.isEmpty)
                    }
                }
            }
        }
    }

    private func create() {
        isSaving = true
        errorMessage = nil
        Task {
            do {
                try await dataProvider.createPiece(
                    workId: work.id,
                    editionId: editionId,
                    title: title.trimmed,
                    pieceNumber: Int(pieceNumber.trimmed)
                )
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }
}
