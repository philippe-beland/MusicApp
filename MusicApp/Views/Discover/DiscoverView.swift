import SwiftUI
import UIKit

// MARK: - Discover Root

/// The soundtrack watch-list: pick what to listen to next and record how each album landed.
struct DiscoverView: View {
    @Environment(DiscoverProvider.self) private var discover
    @Environment(DataProvider.self) private var dataProvider

    /// Appreciation is how the user tracks whether they've listened to an album:
    /// no appreciation = still "to listen", any value = listened (that opinion).
    private enum AppreciationFilter: Hashable {
        case value(SoundtrackAppreciation)
        case unlistened
    }

    @State private var searchText = ""
    /// A genre tab. Unclassified only appears when some album has no recognised genre.
    private enum GenreTab: Hashable {
        case genre(SoundtrackGenre)
        case unclassified

        var title: String {
            switch self {
            case .genre(let genre): genre.displayName
            case .unclassified: "Unclassified"
            }
        }
        var storageKey: String {
            switch self {
            case .genre(let genre): genre.rawValue
            case .unclassified: "-"
            }
        }
    }

    /// The genre tab is remembered between launches; the status filter always starts on "To listen".
    @AppStorage("discover.genre") private var genreRaw = ""
    @State private var selectedStatus: AppreciationFilter = .unlistened

    private var tabs: [GenreTab] {
        SoundtrackGenre.allCases.map(GenreTab.genre)
            + (discover.albums.contains { $0.genre == nil } ? [GenreTab.unclassified] : [])
    }

    /// Falls back to the first genre when nothing valid is stored.
    private var selectedTab: GenreTab {
        get { tabs.first { $0.storageKey == genreRaw } ?? tabs[0] }
        nonmutating set { genreRaw = newValue.storageKey }
    }
    @State private var showingNewAlbum = false

    private var isSearching: Bool { !searchText.trimmed.isEmpty }

    private var shownAlbums: [Album] {
        let tab = selectedTab
        var base = discover.albums.filter { album in
            switch tab {
            case .genre(let genre): album.genre == genre
            case .unclassified: album.genre == nil
            }
        }
        base = base.filter { album in
            switch selectedStatus {
            case .unlistened: album.appreciation == nil
            case .value(let value): album.appreciation == value
            }
        }
        guard isSearching else { return base }
        return base.filter {
            $0.title.localizedStandardContains(searchText) ||
            ($0.artist?.localizedStandardContains(searchText) ?? false) ||
            ($0.director?.localizedStandardContains(searchText) ?? false) ||
            ($0.author?.localizedStandardContains(searchText) ?? false) ||
            ($0.genre?.displayName.localizedStandardContains(searchText) ?? false)
        }
    }

    var body: some View {
        NavigationStack {
            content
                .safeAreaInset(edge: .top, spacing: 0) { genreTabs }
                .background(Theme.background.ignoresSafeArea())
                .navigationTitle("Discover")
                .searchable(text: $searchText, prompt: "Search albums")
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        statusMenu
                        archiveButton
                        Button { showingNewAlbum = true } label: {
                            Label("Add Album", systemImage: "plus")
                        }
                    }
                }
                .sheet(isPresented: $showingNewAlbum) {
                    AlbumEditView(mode: .create)
                }
                // Reload the section's albums each time Discover is opened.
                .task { await discover.loadAll() }
        }
    }

    @ViewBuilder
    private var content: some View {
        if discover.isLoading {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if shownAlbums.isEmpty {
            emptyState
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(countLine)
                        .font(.sans(13))
                        .foregroundStyle(Theme.secondaryText)
                        .contentTransition(.numericText())
                        .animation(.easeInOut(duration: 0.15), value: shownAlbums.count)

                    LazyVStack(spacing: 10) {
                        ForEach(shownAlbums) { album in
                            AlbumListRow(
                                album: album,
                                onSetAppreciation: { setAppreciation($0, for: album) },
                                onCopy: { copyTitleArtist(for: album) }
                            )
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
    }

    // MARK: Filters

    /// "12 albums · To listen"
    private var countLine: String {
        "\(shownAlbums.count) \(shownAlbums.count == 1 ? "album" : "albums") · \(statusTitle)"
    }

    private var statusTitle: String {
        switch selectedStatus {
        case .unlistened: "To listen"
        case .value(let value): value.displayName
        }
    }

    /// Pinned genre tabs: the genre is the first decision when looking for something to hear.
    private var genreTabs: some View {
        TabStrip(
            items: tabs.map { ($0, $0.title) },
            selection: Binding(get: { selectedTab }, set: { selectedTab = $0 })
        )
    }

    /// Which albums to show by status. "To listen" is the default; anything else is a deliberate filter.
    private var statusMenu: some View {
        Menu {
            Picker("Status", selection: $selectedStatus) {
                Text("To listen").tag(AppreciationFilter.unlistened)
                ForEach(SoundtrackAppreciation.allCases) { value in
                    Text(value.displayName).tag(AppreciationFilter.value(value))
                }
            }
        } label: {
            Label("Status", systemImage: selectedStatus == .unlistened
                  ? "line.3.horizontal.decrease.circle"
                  : "line.3.horizontal.decrease.circle.fill")
        }
    }

    private var archiveButton: some View {
        Button {
            discover.showArchived.toggle()
            Task { await discover.loadAll() }
        } label: {
            Label(discover.showArchived ? "Hide archived" : "Show archived",
                  systemImage: discover.showArchived ? "archivebox.fill" : "archivebox")
        }
    }

    // MARK: Row actions

    /// Updates an album's appreciation inline and persists it immediately.
    private func setAppreciation(_ value: SoundtrackAppreciation?, for album: Album) {
        guard album.appreciation != value else { return }
        var updated = album
        updated.appreciation = value
        Task {
            do {
                try await discover.saveAlbum(updated)
            } catch {
                dataProvider.report(error, while: "update the album")
            }
        }
    }

    /// Copies "Title Artist" to the clipboard to paste into Qobuz (which has no
    /// API / search deep link).
    private func copyTitleArtist(for album: Album) {
        var parts = [album.title]
        // Same credit fallback as the row subtitle: artist, then director, then author.
        if let credit = album.artist?.trimmedOrNil
            ?? album.director?.trimmedOrNil
            ?? album.author?.trimmedOrNil {
            parts.append(credit)
        }
        let query = parts.joined(separator: " ")
        UIPasteboard.general.string = query
        Task { await openQobuz(searching: query) }
    }

    /// Tries several ways of reaching Qobuz and stops at the first one iOS accepts:
    /// the app schemes (search, then plain launch), then the Qobuz web player (login
    /// required). The player keeps its search state out of the URL, so `?q=` may be
    /// ignored; the query is on the clipboard either way.
    private func openQobuz(searching query: String) async {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        let candidates = [
            "qobuzapp://search?q=\(encoded)",
            "qobuzapp://",
            "https://play.qobuz.com/search/all?q=\(encoded)"
        ]
        for candidate in candidates {
            guard let url = URL(string: candidate) else { continue }
            if await UIApplication.shared.open(url) { return }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if isSearching {
            ContentUnavailableView.search(text: searchText)
        } else if !discover.albums.isEmpty {
            ContentUnavailableView(
                selectedStatus == .unlistened ? "Nothing left to listen to" : "Nothing here",
                systemImage: selectedStatus == .unlistened ? "checkmark.circle" : "line.3.horizontal.decrease.circle",
                description: Text(selectedStatus == .unlistened
                                  ? "Every \(selectedTab.title) album has been listened to."
                                  : "No \(selectedTab.title) album is marked \(statusTitle). Pick another status in the filter menu.")
            )
        } else {
            ContentUnavailableView {
                Label("No Albums", systemImage: "film.stack")
            } description: {
                Text("Add a soundtrack to start classifying it.")
            } actions: {
                Button("Add Album") { showingNewAlbum = true }
            }
        }
    }
}

// MARK: - Album Row

struct AlbumListRow: View {
    let album: Album
    let onSetAppreciation: (SoundtrackAppreciation?) -> Void
    let onCopy: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            // Tapping the main content opens the editor.
            NavigationLink {
                AlbumEditView(mode: .edit(album))
            } label: {
                mainContent
            }
            .buttonStyle(.plain)

            appreciationMenu
            copyButton
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .cardSurface(cornerRadius: 10)
    }

    private var mainContent: some View {
        HStack(spacing: 12) {
            HueArtwork(
                hue: Theme.stableHue(for: album.title),
                size: 52,
                cornerRadius: 10,
                systemImage: album.inTheaters ? "film" : "opticaldisc"
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(album.title)
                    .font(.serif(15, .semibold))
                    .foregroundStyle(Theme.primaryText)
                    .lineLimit(1)

                if let subtitle = album.subtitle {
                    Text(subtitle)
                        .font(.sans(12))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    if let length = album.formattedLength {
                        Text(length)
                            .font(.mono(10, .medium))
                            .foregroundStyle(Theme.secondaryText)
                    }
                    if let appreciation = album.appreciation {
                        PillTag(text: appreciation.displayName,
                                color: appreciation.color,
                                background: appreciation.color.opacity(0.15))
                    }
                    if album.inTheaters { PillTag(text: "In Theaters") }
                    if album.archived { PillTag(text: "Archived") }
                }
            }

            Spacer(minLength: 8)
        }
        .contentShape(Rectangle())
    }

    /// Inline appreciation picker — selecting a value saves it immediately.
    private var appreciationMenu: some View {
        Menu {
            appreciationOption(nil, label: "To listen")
            ForEach(SoundtrackAppreciation.allCases) { value in
                appreciationOption(value, label: value.displayName)
            }
        } label: {
            Image(systemName: album.appreciation == nil ? "circle.dashed" : "circle.fill")
                .font(.system(size: 17))
                .foregroundStyle(album.appreciation?.color ?? Theme.tertiaryText)
                .frame(width: 34, height: 34)
                .contentShape(Rectangle())
        }
    }

    @ViewBuilder
    private func appreciationOption(_ value: SoundtrackAppreciation?, label: String) -> some View {
        Button {
            onSetAppreciation(value)
        } label: {
            if album.appreciation == value {
                Label(label, systemImage: "checkmark")
            } else {
                Text(label)
            }
        }
    }

    /// Copies "Title Artist" to the clipboard.
    private var copyButton: some View {
        Button(action: onCopy) {
            Image(systemName: "doc.on.doc")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 34, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Create / Edit

struct AlbumEditView: View {
    enum Mode {
        case create
        case edit(Album)
    }

    @Environment(DiscoverProvider.self) private var discover
    @Environment(\.dismiss) private var dismiss

    let mode: Mode

    // Core
    @State private var title: String
    @State private var artist: String
    @State private var genre: SoundtrackGenre?
    @State private var source: String
    @State private var albumType: String
    @State private var author: String
    @State private var director: String
    @State private var actors: String
    @State private var country: String

    // Classification
    @State private var appreciation: SoundtrackAppreciation?
    @State private var archived: Bool
    @State private var inTheaters: Bool

    // Dates
    @State private var hasProjectReleaseDate: Bool
    @State private var projectReleaseDate: Date
    @State private var hasReleaseDate: Bool
    @State private var releaseDate: Date

    // Links
    @State private var spotifyURL: String
    @State private var appleMusicURL: String
    @State private var soundtrackNetURL: String
    @State private var notionURL: String

    @State private var isSaving = false
    @State private var errorMessage: String?

    init(mode: Mode) {
        self.mode = mode
        let album: Album? = if case let .edit(a) = mode { a } else { nil }

        _title = State(initialValue: album?.title ?? "")
        _artist = State(initialValue: album?.artist ?? "")
        _genre = State(initialValue: album?.genre)
        _source = State(initialValue: album?.source ?? "")
        _albumType = State(initialValue: album?.albumType ?? "")
        _author = State(initialValue: album?.author ?? "")
        _director = State(initialValue: album?.director ?? "")
        _actors = State(initialValue: album?.actors ?? "")
        _country = State(initialValue: album?.country ?? "")
        _appreciation = State(initialValue: album?.appreciation)
        _archived = State(initialValue: album?.archived ?? false)
        _inTheaters = State(initialValue: album?.inTheaters ?? false)
        _hasProjectReleaseDate = State(initialValue: album?.projectReleaseDate != nil)
        _projectReleaseDate = State(initialValue: album?.projectReleaseDate ?? Date())
        _hasReleaseDate = State(initialValue: album?.releaseDate != nil)
        _releaseDate = State(initialValue: album?.releaseDate ?? Date())
        _spotifyURL = State(initialValue: album?.spotifyURL?.absoluteString ?? "")
        _appleMusicURL = State(initialValue: album?.appleMusicURL?.absoluteString ?? "")
        _soundtrackNetURL = State(initialValue: album?.soundtrackNetURL?.absoluteString ?? "")
        _notionURL = State(initialValue: album?.notionURL?.absoluteString ?? "")
    }

    private var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    var body: some View {
        NavigationStack {
            Form {
                SwiftUI.Section {
                    TextField("Title", text: $title)
                    TextField("Artist", text: $artist)
                    Picker("Genre", selection: $genre) {
                        Text("None").tag(SoundtrackGenre?.none)
                        ForEach(SoundtrackGenre.allCases) { genre in
                            Text(genre.displayName).tag(SoundtrackGenre?.some(genre))
                        }
                    }
                    TextField("Type", text: $albumType)
                    TextField("Source", text: $source)
                } header: {
                    FormSectionHeader(title: "Album")
                }

                SwiftUI.Section {
                    TextField("Director", text: $director)
                    TextField("Author", text: $author)
                    TextField("Actors", text: $actors)
                    TextField("Country", text: $country)
                    Toggle("In Theaters", isOn: $inTheaters)
                } header: {
                    FormSectionHeader(title: "Film")
                }

                SwiftUI.Section {
                    Picker("Appreciation", selection: $appreciation) {
                        Text("To listen").tag(SoundtrackAppreciation?.none)
                        ForEach(SoundtrackAppreciation.allCases) { appreciation in
                            Text(appreciation.displayName).tag(SoundtrackAppreciation?.some(appreciation))
                        }
                    }
                    Toggle("Archived", isOn: $archived)
                } header: {
                    FormSectionHeader(title: "Classification")
                }

                SwiftUI.Section {
                    optionalDateRow("Release Date", isOn: $hasReleaseDate, date: $releaseDate)
                    optionalDateRow("Project Release", isOn: $hasProjectReleaseDate, date: $projectReleaseDate)
                } header: {
                    FormSectionHeader(title: "Dates")
                }

                SwiftUI.Section {
                    linkField("Spotify", text: $spotifyURL)
                    linkField("Apple Music", text: $appleMusicURL)
                    linkField("Soundtrack.net", text: $soundtrackNetURL)
                    linkField("Notion", text: $notionURL)
                } header: {
                    FormSectionHeader(title: "Links")
                }

                if isEditing {
                    SwiftUI.Section {
                        Button(role: .destructive) { delete() } label: {
                            Text("Delete Album")
                        }
                        .disabled(isSaving)
                    }
                }

                if let errorMessage {
                    SwiftUI.Section {
                        Text(errorMessage).foregroundStyle(.red)
                    }
                }
            }
            .themedForm()
            .navigationTitle(isEditing ? "Edit Album" : "New Album")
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
                        Button("Save") { save() }
                            .disabled(title.trimmed.isEmpty)
                    }
                }
            }
        }
    }

    // MARK: Field builders

    @ViewBuilder
    private func optionalDateRow(_ label: String, isOn: Binding<Bool>, date: Binding<Date>) -> some View {
        Toggle(label, isOn: isOn)
        if isOn.wrappedValue {
            DatePicker(label, selection: date, displayedComponents: .date)
                .datePickerStyle(.compact)
                .labelsHidden()
        }
    }

    @ViewBuilder
    private func linkField(_ label: String, text: Binding<String>) -> some View {
        TextField(label, text: text)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.URL)
    }

    // MARK: Actions

    private func save() {
        isSaving = true
        errorMessage = nil
        Task {
            do {
                switch mode {
                case .create:
                    try await discover.createAlbum(makeInsert())
                case .edit(let original):
                    try await discover.saveAlbum(applyEdits(to: original))
                }
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }

    private func delete() {
        guard case .edit(let album) = mode else { return }
        isSaving = true
        errorMessage = nil
        Task {
            do {
                try await discover.removeAlbum(album)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }

    private func makeInsert() -> AlbumInsert {
        AlbumInsert(
            title: title.trimmed,
            artist: artist.trimmedOrNil,
            genre: genre?.rawValue,
            source: source.trimmedOrNil,
            album_type: albumType.trimmedOrNil,
            author: author.trimmedOrNil,
            director: director.trimmedOrNil,
            actors: actors.trimmedOrNil,
            country: country.trimmedOrNil,
            appreciation: appreciation?.rawValue,
            archived: archived,
            in_theaters: inTheaters,
            project_release_date: Discover.dayString(hasProjectReleaseDate ? projectReleaseDate : nil),
            release_date: Discover.dayString(hasReleaseDate ? releaseDate : nil),
            spotify_url: spotifyURL.trimmedOrNil,
            apple_music_url: appleMusicURL.trimmedOrNil,
            soundtrack_net_url: soundtrackNetURL.trimmedOrNil,
            notion_url: notionURL.trimmedOrNil
        )
    }

    private func applyEdits(to original: Album) -> Album {
        var album = original
        album.title = title.trimmed
        album.artist = artist.trimmedOrNil
        album.genre = genre
        album.source = source.trimmedOrNil
        album.albumType = albumType.trimmedOrNil
        album.author = author.trimmedOrNil
        album.director = director.trimmedOrNil
        album.actors = actors.trimmedOrNil
        album.country = country.trimmedOrNil
        album.appreciation = appreciation
        album.archived = archived
        album.inTheaters = inTheaters
        album.projectReleaseDate = hasProjectReleaseDate ? projectReleaseDate : nil
        album.releaseDate = hasReleaseDate ? releaseDate : nil
        album.spotifyURL = spotifyURL.trimmedOrNil.flatMap { URL(string: $0) }
        album.appleMusicURL = appleMusicURL.trimmedOrNil.flatMap { URL(string: $0) }
        album.soundtrackNetURL = soundtrackNetURL.trimmedOrNil.flatMap { URL(string: $0) }
        album.notionURL = notionURL.trimmedOrNil.flatMap { URL(string: $0) }
        return album
    }
}
