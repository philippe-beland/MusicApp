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

    private var isSearching: Bool { !searchText.isEmpty }

    // MARK: Genre → artist grouping (a genre is present only if it has artists)

    private var genresWithArtists: [Genre] {
        Genre.allCases.filter { !artists(in: $0).isEmpty }
    }

    private func works(in genre: Genre) -> [Work] {
        dataProvider.filteredWorks.filter { $0.genre == genre }
    }

    private func artists(in genre: Genre) -> [Artist] {
        let ids = Set(works(in: genre).map { $0.artist.id })
        return dataProvider
            .filteredArtists(from: dataProvider.artists, works: dataProvider.filteredWorks)
            .filter { ids.contains($0.id) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: Search

    private var searchedArtists: [Artist] {
        let query = searchText.lowercased()
        return dataProvider
            .filteredArtists(from: dataProvider.artists, works: dataProvider.filteredWorks)
            .filter { $0.name.lowercased().contains(query) }
    }

    private var searchedWorks: [Work] {
        let query = searchText.lowercased()
        return dataProvider.filteredWorks.filter {
            $0.title.lowercased().contains(query) ||
            $0.artist.name.lowercased().contains(query) ||
            $0.genre.displayName.lowercased().contains(query)
        }
    }

    private var searchedPieces: [(piece: Piece, work: Work)] {
        let query = searchText.lowercased()
        return dataProvider.filteredWorks.flatMap { work in
            work.pieces
                .filter { $0.title.lowercased().contains(query) }
                .map { (piece: $0, work: work) }
        }
    }

    var body: some View {
        NavigationStack {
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
                    Button {
                        withAnimation { showingFilters.toggle() }
                    } label: {
                        Label(showingFilters ? "Hide Filters" : "Show Filters",
                              systemImage: dataProvider.isFiltering ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(dataProvider.isFiltering ? Theme.accent : Theme.secondaryText)
                }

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
            if !dataProvider.filteredWorks.isEmpty {
                WorkCarousel(title: "Recently Listened", works: dataProvider.filteredWorks)
                    .padding(.horizontal, -20)   // bleed to screen edges
            }
            genreList
        }
    }

    // MARK: Genre list

    private var genreList: some View {
        VStack(spacing: 10) {
            ForEach(genresWithArtists, id: \.self) { genre in
                GenreDisclosureRow(
                    genre: genre,
                    artistCount: artists(in: genre).count,
                    isExpanded: expandedGenre == genre
                ) {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        expandedGenre = (expandedGenre == genre) ? nil : genre
                    }
                }

                if expandedGenre == genre {
                    ForEach(artists(in: genre)) { artist in
                        NavigationLink {
                            ArtistDetailView(
                                artist: artist,
                                works: dataProvider.works.filter { $0.artist.id == artist.id }
                            )
                        } label: {
                            ArtistSubRow(artist: artist)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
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
                            NavigationLink {
                                ArtistDetailView(
                                    artist: artist,
                                    works: dataProvider.works.filter { $0.artist.id == artist.id }
                                )
                            } label: { ArtistSubRow(artist: artist) }
                            .buttonStyle(.plain)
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

            TextField("Works, artists, genres…", text: $text)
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

// MARK: - Artist List Row (used elsewhere)

struct ArtistListRow: View {
    let artist: Artist

    var body: some View {
        HStack(spacing: 14) {
            ArtistAvatarPlaceholder(artist: artist, size: 48)

            VStack(alignment: .leading, spacing: 4) {
                Text(artist.name)
                    .font(.body.weight(.medium))
                Text(artist.type.rawValue.capitalized)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Work List Row (used elsewhere)

struct WorkListRow: View {
    let work: Work

    var body: some View {
        HStack(spacing: 14) {
            WorkArtworkPlaceholder(work: work, height: 56)
                .frame(width: 56)

            VStack(alignment: .leading, spacing: 4) {
                Text(work.title)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text(work.artist.name)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    Text(work.workType.rawValue.capitalized)
                    Text("·")
                    Text(work.genre.displayName)
                }
                .font(.caption)
                .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Artist Avatar

struct ArtistAvatarPlaceholder: View {
    let artist: Artist
    let size: CGFloat

    var body: some View {
        HueAvatar(
            hue: Theme.stableHue(for: artist.name),
            initials: String(artist.name.prefix(1)).uppercased(),
            size: size
        )
    }
}

#Preview {
    LibraryView(section: .constant(.library))
        .environment(DataProvider())
}
