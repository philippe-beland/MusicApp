import SwiftUI

struct LibraryView: View {
    @Environment(DataProvider.self) private var dataProvider
    @Binding var section: AppSection
    @State private var searchText = ""
    @State private var expandedGenre: Genre?
    @State private var showingFilters = false
    @State private var showingNewArtist = false
    @State private var showingImport = false
    @State private var showingSettings = false
    @State private var artistSort: ArtistSort = .name
    @State private var jumpTarget: String?

    private var isSearching: Bool { !searchText.isEmpty }

    // MARK: Genre → artist grouping (a genre is present only if it has artists)

    enum ArtistSort: String, CaseIterable, Identifiable {
        case name = "Name"
        case workCount = "Most works"
        case recent = "Recently listened"
        var id: String { rawValue }
    }

    private struct GenreGroup {
        let genre: Genre
        let artists: [Artist]
    }

    /// One pass over the (filtered) works builds every genre's artist list, already sorted.
    private func genreGroups() -> [GenreGroup] {
        let works = dataProvider.filteredWorks
        let known = Dictionary(dataProvider.artists.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var ids: [Genre: Set<UUID>] = [:]
        var byId: [UUID: Artist] = [:]
        var workCounts: [UUID: Int] = [:]
        var lastListened: [UUID: Date] = [:]

        for work in works {
            let artist = work.artist
            ids[work.genre, default: []].insert(artist.id)
            byId[artist.id] = known[artist.id] ?? artist
            workCounts[artist.id, default: 0] += 1
            if let date = work.pieces.compactMap({ dataProvider.listenedAt[$0.id] }).max() {
                lastListened[artist.id] = max(lastListened[artist.id] ?? .distantPast, date)
            }
        }

        func byName(_ a: Artist, _ b: Artist) -> Bool {
            a.name.localizedStandardCompare(b.name) == .orderedAscending
        }

        return Genre.allCases.compactMap { genre in
            guard let set = ids[genre] else { return nil }
            let artists = set.compactMap { byId[$0] }.sorted { a, b in
                switch artistSort {
                case .name:
                    return byName(a, b)
                case .workCount:
                    let (x, y) = (workCounts[a.id] ?? 0, workCounts[b.id] ?? 0)
                    return x != y ? x > y : byName(a, b)
                case .recent:
                    let (x, y) = (lastListened[a.id] ?? .distantPast, lastListened[b.id] ?? .distantPast)
                    return x != y ? x > y : byName(a, b)
                }
            }
            return GenreGroup(genre: genre, artists: artists)
        }
    }

    /// Index letter for an artist name: diacritics folded (Ólafur → O), non-letters grouped under "#".
    private func indexLetter(for name: String) -> String {
        let first = String(name.prefix(1))
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .uppercased()
        return first.first?.isLetter == true ? first : "#"
    }

    private func artistDetail(_ artist: Artist) -> ArtistDetailView {
        // Works follow the active status filters, like the rest of the library.
        ArtistDetailView(artist: artist, works: dataProvider.filteredWorks.filter { $0.artist.id == artist.id })
    }

    // MARK: Search

    private var searchedArtists: [Artist] {
        dataProvider
            .filteredArtists(from: dataProvider.artists, works: dataProvider.filteredWorks)
            .filter { $0.name.localizedStandardContains(searchText) }
    }

    private var searchedWorks: [Work] {
        dataProvider.filteredWorks.filter {
            $0.title.localizedStandardContains(searchText) ||
            $0.artist.name.localizedStandardContains(searchText) ||
            $0.genre.displayName.localizedStandardContains(searchText) ||
            ($0.opus?.localizedStandardContains(searchText) ?? false) ||
            ($0.catalogueNumber?.localizedStandardContains(searchText) ?? false)
        }
    }

    private var searchedPieces: [(piece: Piece, work: Work)] {
        dataProvider.filteredWorks.flatMap { work in
            work.pieces
                .filter {
                    $0.title.localizedStandardContains(searchText) ||
                    ($0.composer?.localizedStandardContains(searchText) ?? false)
                }
                .map { (piece: $0, work: work) }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    LibrarySearchField(text: $searchText)

                    if showingFilters {
                        StatusFilterBar()
                    }

                    if dataProvider.isLoading {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    } else if isSearching {
                        searchResults
                    } else {
                        homeContent
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .onChange(of: jumpTarget) { _, target in
                guard let target else { return }
                withAnimation { proxy.scrollTo(target, anchor: .top) }
                jumpTarget = nil
            }
            }
            .background(Theme.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingNewArtist) {
                NewArtistView()
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView()
            }
            .sheet(isPresented: $showingImport) {
                ImportView()
                    .environment(dataProvider)
            }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Library")
                .font(.serif(30, .bold))
                .foregroundStyle(Theme.primaryText)

            Spacer()

            HStack(spacing: 18) {
                SectionSwitchButton(selection: $section)

                Menu {
                    Button {
                        showingNewArtist = true
                    } label: {
                        Label("New Artist", systemImage: "person.badge.plus")
                    }
                    Button {
                        showingImport = true
                    } label: {
                        Label("Import Files", systemImage: "square.and.arrow.down")
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                }

                Button {
                    withAnimation { showingFilters.toggle() }
                } label: {
                    Image(systemName: dataProvider.isFiltering
                          ? "line.3.horizontal.decrease.circle.fill"
                          : "line.3.horizontal.decrease.circle")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(dataProvider.isFiltering ? Theme.accent : Theme.secondaryText)
                }
                .accessibilityLabel(showingFilters ? "Hide filters" : "Show filters")

                Button {
                    showingSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                }
            }
        }
    }

    // MARK: Home content (carousel + genre list)

    private var homeContent: some View {
        VStack(alignment: .leading, spacing: 24) {
            if !dataProvider.recentlyListenedWorks.isEmpty {
                WorkCarousel(title: "Recently Listened", works: dataProvider.recentlyListenedWorks)
                    .padding(.horizontal, -20)   // bleed to screen edges
            }
            genreList
        }
    }

    // MARK: Genre list

    private var genreList: some View {
        let groups = genreGroups()
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Browse")
                    .font(.serif(16, .bold))
                    .foregroundStyle(Theme.primaryText)
                Spacer()
                Menu {
                    Picker("Sort artists", selection: $artistSort) {
                        ForEach(ArtistSort.allCases) { Text($0.rawValue).tag($0) }
                    }
                } label: {
                    Label(artistSort.rawValue, systemImage: "arrow.up.arrow.down")
                        .font(.sans(12))
                        .foregroundStyle(Theme.secondaryText)
                }
            }

            LazyVStack(spacing: 10) {
                ForEach(groups, id: \.genre) { group in
                    GenreDisclosureRow(
                        genre: group.genre,
                        artistCount: group.artists.count,
                        isExpanded: expandedGenre == group.genre
                    ) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            expandedGenre = (expandedGenre == group.genre) ? nil : group.genre
                        }
                    }

                    if expandedGenre == group.genre {
                        artistRows(for: group)
                    }
                }
            }
        }
    }

    /// Artist rows of an expanded genre. Sorted by name, long lists get letter headers
    /// and a letter strip to jump between them.
    @ViewBuilder
    private func artistRows(for group: GenreGroup) -> some View {
        let useLetters = artistSort == .name && group.artists.count > 8
        let letters = Dictionary(grouping: group.artists, by: { indexLetter(for: $0.name) })
        let orderedLetters = letters.keys.sorted { a, b in
            a == "#" ? false : b == "#" ? true : a < b
        }

        if useLetters {
            if group.artists.count > 20 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(orderedLetters, id: \.self) { letter in
                            Button(letter) { jumpTarget = "\(group.genre.rawValue)-\(letter)" }
                                .font(.mono(12, .medium))
                                .foregroundStyle(Theme.accent)
                        }
                    }
                    .padding(.leading, 26)
                }
            }
            ForEach(orderedLetters, id: \.self) { letter in
                Text(letter)
                    .font(.mono(11, .medium))
                    .foregroundStyle(Theme.tertiaryText)
                    .padding(.leading, 26)
                    .padding(.top, 6)
                    .id("\(group.genre.rawValue)-\(letter)")
                ForEach(letters[letter] ?? []) { artistLink($0) }
            }
        } else {
            ForEach(group.artists) { artistLink($0) }
        }
    }

    private func artistLink(_ artist: Artist) -> some View {
        NavigationLink {
            artistDetail(artist)
        } label: {
            ArtistSubRow(artist: artist)
        }
        .buttonStyle(.plain)
    }

    // MARK: Search results

    @ViewBuilder
    private var searchResults: some View {
        if searchedArtists.isEmpty && searchedWorks.isEmpty && searchedPieces.isEmpty {
            ContentUnavailableView.search(text: searchText)
                .padding(.top, 40)
        } else {
            VStack(alignment: .leading, spacing: 20) {
                if !searchedArtists.isEmpty {
                    searchSection("Artists") {
                        ForEach(searchedArtists) { artist in
                            artistLink(artist)
                        }
                    }
                }

                if !searchedWorks.isEmpty {
                    searchSection("Works") {
                        ForEach(searchedWorks) { work in
                            NavigationLink { WorkDetailView(work: work) } label: {
                                WorkSubRow(work: work)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if !searchedPieces.isEmpty {
                    searchSection("Pieces") {
                        ForEach(searchedPieces, id: \.piece.id) { result in
                            NavigationLink {
                                PieceDetailView(piece: result.piece, work: result.work)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(result.piece.title)
                                        .font(.serif(15, .semibold))
                                        .foregroundStyle(Theme.primaryText)
                                    Text("\(result.work.title) · \(result.work.artist.name)")
                                        .font(.sans(12))
                                        .foregroundStyle(Theme.secondaryText)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 8)
                                .padding(.horizontal, 12)
                                .cardSurface(cornerRadius: 8)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func searchSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.serif(15, .bold))
                .foregroundStyle(Theme.primaryText)
            content()
        }
    }
}

// MARK: - Genre disclosure row

struct GenreDisclosureRow: View {
    let genre: Genre
    let artistCount: Int
    let isExpanded: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: 14)

                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Theme.entityColor(hue: Theme.hue(for: genre)))
                    .frame(width: 26, height: 26)

                Text(genre.displayName)
                    .font(.serif(17, .semibold))
                    .foregroundStyle(Theme.primaryText)

                Text("\(artistCount)")
                    .font(.mono(12))
                    .foregroundStyle(Theme.tertiaryText)

                Spacer()
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Artist sub-row (indented under a genre)

struct ArtistSubRow: View {
    let artist: Artist

    private var initials: String {
        String(artist.name.prefix(1)).uppercased()
    }

    var body: some View {
        HStack(spacing: 12) {
            HueAvatar(hue: Theme.stableHue(for: artist.name), initials: initials, size: 30)

            Text(artist.name)
                .font(.sans(16))
                .foregroundStyle(Theme.primaryText)

            Spacer()

            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.tertiaryText)
        }
        .padding(.leading, 26)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

// MARK: - Work sub-row (search results)

struct WorkSubRow: View {
    let work: Work

    var body: some View {
        HStack(spacing: 12) {
            HueArtwork(
                hue: Theme.stableHue(for: work.title),
                size: 44,
                cornerRadius: 8,
                imageURL: work.artworkURL
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(work.title)
                    .font(.serif(15, .semibold))
                    .foregroundStyle(Theme.primaryText)
                    .lineLimit(1)
                Text("\(work.artist.name) · \(work.workType.rawValue.capitalized)")
                    .font(.sans(12))
                    .foregroundStyle(Theme.secondaryText)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.tertiaryText)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

// MARK: - Search field

struct LibrarySearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15))
                .foregroundStyle(Theme.secondaryText)

            TextField("Works, artists, pieces, genres…", text: $text)
                .font(.sans(16))
                .textFieldStyle(.plain)
                .autocorrectionDisabled()

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.tertiaryText)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

// MARK: - New Artist View

struct NewArtistView: View {
    @Environment(DataProvider.self) private var dataProvider
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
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
                    TextField("Name", text: $name)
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
            .navigationBarTitleDisplayMode(.inline)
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
                            .disabled(name.trimmed.isEmpty)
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
                    name: name.trimmed,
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
    LibraryView(section: .constant(.library))
        .environment(DataProvider())
}
