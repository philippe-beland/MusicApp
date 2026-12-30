import SwiftUI

/// The catalogue, browsed top-down: artists (with genre tabs) -> works -> pieces.
/// The search bar is always there and looks across artists, works and pieces at once.
struct LibraryView: View {
    @Environment(DataProvider.self) private var dataProvider

    enum ArtistSort: String, CaseIterable, Identifiable {
        case name = "Name", workCount = "Most works", recent = "Recently listened"
        var id: Self { self }
    }

    @AppStorage("library.artistSort") private var artistSort: ArtistSort = .name

    @State private var searchText = ""
    @State private var genre: Genre?
    @State private var showingNewArtist = false
    @State private var showingImport = false

    // MARK: Derived data

    private var searching: Bool { !searchText.trimmed.isEmpty }

    /// Works after the status filters and the genre tab.
    private var baseWorks: [Work] {
        let works = dataProvider.filteredWorks
        guard let genre else { return works }
        return works.filter { $0.genre == genre }
    }

    private var genresPresent: [Genre] {
        let present = Set(dataProvider.filteredWorks.map(\.genre))
        return Genre.allCases.filter(present.contains)
    }

    private func lastListened(_ work: Work) -> Date? {
        work.pieces.compactMap { dataProvider.listenedAt[$0.id] }.max()
    }

    private func byName(_ a: String, _ b: String) -> Bool {
        a.localizedStandardCompare(b) == .orderedAscending
    }

    private struct ArtistEntry: Identifiable {
        let artist: Artist
        var workCount = 0
        var lastListened: Date?
        var id: UUID { artist.id }
    }

    /// One entry per artist of `works`. Artists with no works (e.g. just created) are added when
    /// `includeEmpty` is set.
    private func artistEntries(from works: [Work], includeEmpty: Bool) -> [ArtistEntry] {
        var entries: [UUID: ArtistEntry] = [:]
        for work in works {
            let artist = work.artist
            var entry = entries[artist.id] ?? ArtistEntry(artist: artist)
            entry.workCount += 1
            if let date = lastListened(work) { entry.lastListened = max(entry.lastListened ?? .distantPast, date) }
            entries[artist.id] = entry
        }
        if includeEmpty {
            for artist in dataProvider.artists where entries[artist.id] == nil {
                entries[artist.id] = ArtistEntry(artist: artist)
            }
        }
        return Array(entries.values)
    }

    private func browseArtists() -> [ArtistEntry] {
        // Artists without works are only listed while nothing narrows the library.
        let list = artistEntries(from: baseWorks, includeEmpty: genre == nil && !dataProvider.isFiltering)
        switch artistSort {
        case .name:
            return list.sorted { byName($0.artist.sortKey, $1.artist.sortKey) }
        case .workCount:
            return list.sorted {
                $0.workCount == $1.workCount ? byName($0.artist.sortKey, $1.artist.sortKey) : $0.workCount > $1.workCount
            }
        case .recent:
            return list.sorted { ($0.lastListened ?? .distantPast) > ($1.lastListened ?? .distantPast) }
        }
    }

    // MARK: Search (artists, works and pieces, whatever the genre tab)

    private struct PieceEntry: Identifiable {
        let piece: Piece
        let work: Work
        var id: UUID { piece.id }
    }

    private struct SearchResults {
        var artists: [ArtistEntry] = []
        var works: [Work] = []
        var pieces: [PieceEntry] = []
        var isEmpty: Bool { artists.isEmpty && works.isEmpty && pieces.isEmpty }
    }

    private func searchResults() -> SearchResults {
        let works = dataProvider.filteredWorks
        let limit = 50
        var results = SearchResults()

        results.artists = artistEntries(from: works, includeEmpty: !dataProvider.isFiltering)
            .filter { $0.artist.name.localizedStandardContains(searchText) }
            .sorted { byName($0.artist.sortKey, $1.artist.sortKey) }

        results.works = works
            .filter {
                $0.title.localizedStandardContains(searchText) ||
                $0.artist.name.localizedStandardContains(searchText) ||
                ($0.opus?.localizedStandardContains(searchText) ?? false) ||
                ($0.catalogueNumber?.localizedStandardContains(searchText) ?? false)
            }
            .sorted { byName($0.title, $1.title) }
            .prefix(limit).map { $0 }

        results.pieces = works
            .flatMap { work in work.pieces.map { PieceEntry(piece: $0, work: work) } }
            .filter {
                $0.piece.title.localizedStandardContains(searchText) ||
                ($0.piece.composer?.localizedStandardContains(searchText) ?? false)
            }
            .sorted { byName($0.piece.title, $1.piece.title) }
            .prefix(limit).map { $0 }

        return results
    }

    // MARK: Body

    var body: some View {
        NavigationStack {
            content
                .safeAreaInset(edge: .top, spacing: 0) {
                    if !searching { genreTabs }
                }
                .background(Theme.background.ignoresSafeArea())
                .navigationTitle("Library")
                .searchable(
                    text: $searchText,
                    placement: .drawer,
                    prompt: "Search artists, works, pieces"
                )
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        NavigationLink { UniverseListView() } label: {
                            Label("Universes", systemImage: "film.stack")
                        }
                        optionsMenu
                        addMenu
                    }
                }
                .sheet(isPresented: $showingNewArtist) { NewArtistView() }
                .sheet(isPresented: $showingImport) {
                    ImportView().environment(dataProvider)
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        if dataProvider.isLoading {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if dataProvider.works.isEmpty && dataProvider.artists.isEmpty {
            ContentUnavailableView(
                "Your library is empty",
                systemImage: "music.note.house",
                description: Text("Import files with the + button to get started.")
            )
        } else if searching {
            searchResultsList
        } else {
            artistsList
        }
    }

    // MARK: Genre tabs

    private var genreTabs: some View {
        TabStrip(
            items: [(Genre?.none, "All")] + genresPresent.map { (Genre?.some($0), $0.displayName) },
            selection: $genre
        )
    }

    // MARK: Toolbar menus

    private var optionsMenu: some View {
        Menu {
            SwiftUI.Section("Sort artists by") {
                Picker("Sort artists", selection: $artistSort) {
                    ForEach(ArtistSort.allCases) { Text($0.rawValue).tag($0) }
                }
            }
            // Keeps only pieces that have sheet music (PDF, MusicXML, MuseScore, Guitar Pro) for the instrument.
            SwiftUI.Section("Sheet music for") {
                Picker("Instrument", selection: Binding(
                    get: { dataProvider.sheetMusicInstrument },
                    set: { dataProvider.sheetMusicInstrument = $0 }
                )) {
                    Text("Any instrument").tag(String?.none)
                    ForEach(dataProvider.sheetMusicInstruments, id: \.self) { Text($0).tag(String?.some($0)) }
                }
            }
            // Turning a status on HIDES pieces that already have it, leaving what's still to do.
            SwiftUI.Section("Hide pieces already") {
                ForEach(PieceStatusFilter.allCases, id: \.self) { filter in
                    Toggle(filter.label, systemImage: filter.icon, isOn: Binding(
                        get: { dataProvider.activeFilters.contains(filter) },
                        set: { isOn in
                            if isOn { dataProvider.activeFilters.insert(filter) }
                            else { dataProvider.activeFilters.remove(filter) }
                        }
                    ))
                }
            }
        } label: {
            Label("Sort and filter", systemImage: dataProvider.isFiltering
                  ? "line.3.horizontal.decrease.circle.fill"
                  : "line.3.horizontal.decrease.circle")
        }
    }

    private var addMenu: some View {
        Menu {
            Button { showingNewArtist = true } label: {
                Label("New Artist", systemImage: "person.badge.plus")
            }
            Button { showingImport = true } label: {
                Label("Import Files", systemImage: "square.and.arrow.down")
            }
        } label: {
            Label("Add", systemImage: "plus")
        }
    }

    // MARK: Artists

    private var artistsList: some View {
        let entries = browseArtists()
        // Long name-sorted lists get a header per initial letter.
        let letters = artistSort == .name && entries.count > 12
        let grouped = Dictionary(grouping: entries) { indexLetter(for: $0.artist.name) }
        let orderedLetters = grouped.keys.sorted { $0 == "#" ? false : $1 == "#" ? true : $0 < $1 }

        return Group {
            if entries.isEmpty {
                ContentUnavailableView(
                    "Nothing matches",
                    systemImage: "line.3.horizontal.decrease.circle",
                    description: Text("Pick another genre tab or clear the hidden statuses.")
                )
            } else {
                List {
                    if letters {
                        ForEach(orderedLetters, id: \.self) { letter in
                            SwiftUI.Section(letter) {
                                ForEach(grouped[letter] ?? []) { artistRow($0) }
                            }
                        }
                    } else {
                        ForEach(entries) { artistRow($0) }
                    }
                }
                .scrollContentBackground(.hidden)
            }
        }
    }

    private func artistRow(_ entry: ArtistEntry) -> some View {
        NavigationLink {
            ArtistDetailView(artist: entry.artist)
        } label: {
            HStack(spacing: 12) {
                HueAvatar(hue: Theme.stableHue(for: entry.artist.name),
                          initials: entry.artist.initials, size: 40,
                          imageURL: entry.artist.imageURL)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.artist.name)
                        .font(.sans(16, .medium))
                        .foregroundStyle(Theme.primaryText)
                    Text(entry.workCount == 1 ? "1 work" : "\(entry.workCount) works")
                        .font(.sans(13))
                        .foregroundStyle(Theme.secondaryText)
                }
            }
        }
        .listRowBackground(Theme.surface)
    }

    /// Index letter for an artist name: diacritics folded (Ólafur -> O), non-letters grouped under "#".
    private func indexLetter(for name: String) -> String {
        let first = String(name.prefix(1))
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .uppercased()
        return first.first?.isLetter == true ? first : "#"
    }

    // MARK: Search results

    @ViewBuilder
    private var searchResultsList: some View {
        let results = searchResults()
        if results.isEmpty {
            ContentUnavailableView.search(text: searchText)
        } else {
            List {
                if !results.artists.isEmpty {
                    SwiftUI.Section("Artists") {
                        ForEach(results.artists.prefix(50)) { artistRow($0) }
                    }
                }
                if !results.works.isEmpty {
                    SwiftUI.Section("Works") {
                        ForEach(results.works) { work in
                            NavigationLink { WorkDetailView(work: work) } label: {
                                HStack(spacing: 12) {
                                    WorkCover(work: work).frame(width: 44)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(work.title)
                                            .font(.sans(16, .medium))
                                            .foregroundStyle(Theme.primaryText)
                                            .lineLimit(1)
                                        Text("\(work.artist.name) · \(work.workType.rawValue.capitalized)")
                                            .font(.sans(13))
                                            .foregroundStyle(Theme.secondaryText)
                                            .lineLimit(1)
                                    }
                                }
                            }
                            .listRowBackground(Theme.surface)
                        }
                    }
                }
                if !results.pieces.isEmpty {
                    SwiftUI.Section("Pieces") {
                        ForEach(results.pieces) { entry in
                            NavigationLink {
                                PieceDetailView(piece: entry.piece, work: entry.work)
                            } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(entry.piece.title)
                                            .font(.sans(16, .medium))
                                            .foregroundStyle(Theme.primaryText)
                                            .lineLimit(1)
                                        Text("\(entry.work.artist.name) · \(entry.work.title)")
                                            .font(.sans(13))
                                            .foregroundStyle(Theme.secondaryText)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 8)
                                    ProgressDots(piece: entry.piece, workType: entry.work.workType)
                                }
                            }
                            .listRowBackground(Theme.surface)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
        }
    }
}

// MARK: - Tab strip

/// Underlined text tabs in a horizontally scrolling bar, pinned under the navigation bar.
struct TabStrip<ID: Hashable>: View {
    let items: [(id: ID, title: String)]
    @Binding var selection: ID

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 22) {
                ForEach(items, id: \.id) { item in
                    let isSelected = selection == item.id
                    Button {
                        selection = item.id
                    } label: {
                        VStack(spacing: 6) {
                            Text(item.title)
                                .font(.sans(15, isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? Theme.primaryText : Theme.secondaryText)
                            Capsule()
                                .fill(isSelected ? Theme.accent : Color.clear)
                                .frame(height: 3)
                        }
                        .fixedSize()
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 6)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }
}

// MARK: - Building blocks

/// Square cover + title + artist (+ release year when known), for the works grid.
struct WorkTile: View {
    let work: Work

    private var releaseYear: Int? {
        work.releaseDate.map { Calendar.current.component(.year, from: $0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WorkCover(work: work)
            Text(work.title)
                .font(.sans(15, .semibold))
                .foregroundStyle(Theme.primaryText)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text(work.artist.name)
                .font(.sans(13))
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
            if let releaseYear {
                // `String(_:)` avoids the locale's thousands separator ("2,019").
                Text(String(releaseYear))
                    .font(.sans(12))
                    .foregroundStyle(Theme.tertiaryText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Square artwork that fills the width it is given; a tinted placeholder stands in until there is a cover.
struct WorkCover: View {
    let work: Work
    /// When set, this edition's own cover is shown if it has one.
    var edition: WorkEdition? = nil

    private var icon: String {
        switch work.workType {
        case .multiMovement: "waveform.path"
        case .soundtrack: "film"
        case .album: "opticaldisc"
        default: "music.note"
        }
    }

    private var placeholderIcon: some View {
        Image(systemName: icon).font(.largeTitle).foregroundStyle(.white.opacity(0.4))
    }

    var body: some View {
        Theme.entityGradient(hue: Theme.stableHue(for: work.title))
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let url = work.artworkURL(for: edition) {
                    AsyncImage(url: url) { phase in
                        if case .success(let image) = phase {
                            image.resizable().scaledToFill()
                        } else {
                            placeholderIcon
                        }
                    }
                } else {
                    placeholderIcon
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.border, lineWidth: 0.5)
            }
    }
}

/// One dot per applicable study status (listened, score, transcribed, analyzed, plus bass/guitar/solo for albums).
struct ProgressDots: View {
    let piece: Piece
    var workType: WorkType? = nil

    private var states: [Bool] {
        PieceStatusFilter.applicable(to: workType ?? piece.work?.workType).map { piece[keyPath: $0.keyPath] }
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(states.enumerated()), id: \.offset) { _, on in
                Circle()
                    .fill(on ? Theme.accent : Theme.border)
                    .frame(width: 7, height: 7)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Progress")
        .accessibilityValue("\(states.filter { $0 }.count) of \(states.count) steps done")
    }
}

/// Capsule filter chip. An optional `tint` colours the selected fill and, when unselected, a leading dot.
struct LibraryChip: View {
    let title: String
    let isSelected: Bool
    var tint: Color? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let tint, !isSelected {
                    Circle().fill(tint).frame(width: 8, height: 8)
                }
                Text(title)
                    .font(.sans(14, .medium))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .foregroundStyle(isSelected ? Theme.accentOn : Theme.secondaryText)
            .background(isSelected ? AnyShapeStyle(tint ?? Theme.accent) : AnyShapeStyle(Theme.cardFill), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - New Artist View

struct NewArtistView: View {
    @Environment(DataProvider.self) private var dataProvider
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var givenName = ""
    @State private var familyName = ""
    @State private var type: ArtistType = .person
    @State private var country = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    // Kept for call-site compatibility; artists no longer carry a genre.
    init(defaultGenre: Genre = .other) {}

    var body: some View {
        NavigationStack {
            Form {
                SwiftUI.Section("General") {
                    if type == .person {
                        TextField("First name", text: $givenName)
                        TextField("Last name", text: $familyName)
                    } else {
                        TextField("Name", text: $name)
                    }
                    Picker("Type", selection: $type) {
                        ForEach(ArtistType.allCases, id: \.self) { t in
                            Text(t.rawValue.capitalized).tag(t)
                        }
                    }
                    TextField("Country", text: $country)
                }

                if let error = errorMessage {
                    SwiftUI.Section {
                        Text(error).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("New Artist")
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
                            .disabled(type == .person ? familyName.trimmed.isEmpty : name.trimmed.isEmpty)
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
                try await dataProvider.createArtist(
                    name: type == .person ? ArtistNameParser.natural(given: givenName, family: familyName) : name.trimmed,
                    givenName: givenName,
                    familyName: familyName,
                    type: type,
                    country: country.trimmedOrNil
                )
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }
}

#Preview {
    LibraryView()
        .environment(DataProvider())
}
