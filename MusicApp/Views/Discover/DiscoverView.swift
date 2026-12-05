import SwiftUI
import UIKit

// MARK: - Discover Root

struct DiscoverView: View {
    @Environment(DiscoverProvider.self) private var discover
    @Binding var section: AppSection

    /// Appreciation is how the user tracks whether they've listened to an album:
    /// no appreciation = still "to listen", any value = listened (that opinion).
    private enum AppreciationFilter: Hashable {
        case value(SoundtrackAppreciation)
        case unlistened
    }

    @State private var searchText = ""
    @State private var selectedGenre: SoundtrackGenre?
    @State private var selectedAppreciation: AppreciationFilter?
    @State private var showingNewAlbum = false

    private var isSearching: Bool { !searchText.isEmpty }

    private var shownAlbums: [Album] {
        var base = discover.albums
        if let selectedGenre {
            base = base.filter { $0.genre == selectedGenre }
        }
        if let selectedAppreciation {
            base = base.filter { album in
                switch selectedAppreciation {
                case .unlistened: album.appreciation == nil
                case .value(let value): album.appreciation == value
                }
            }
        }
        guard isSearching else { return base }
        let query = searchText.lowercased()
        return base.filter {
            $0.title.lowercased().contains(query) ||
            ($0.artist?.lowercased().contains(query) ?? false) ||
            ($0.director?.lowercased().contains(query) ?? false) ||
            ($0.author?.lowercased().contains(query) ?? false) ||
            ($0.genre?.displayName.lowercased().contains(query) ?? false)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    LibrarySearchField(text: $searchText)
                    genreSwitcher
                    appreciationSwitcher

                    if !discover.isLoading {
                        resultCount
                    }

                    if discover.isLoading {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    } else if shownAlbums.isEmpty {
                        emptyState
                    } else {
                        albumList
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(Theme.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingNewAlbum) {
                AlbumEditView(mode: .create)
            }
            // Reload the section's albums each time Discover is opened.
            .task { await discover.loadAll() }
        }
    }

    // MARK: Switchers

    private var genreSwitcher: some View {
        switcherSection("Genre") {
            filterChip(title: "All", tint: nil, isSelected: selectedGenre == nil) {
                selectedGenre = nil
            }
            ForEach(SoundtrackGenre.allCases) { genre in
                filterChip(title: genre.displayName, tint: nil, isSelected: selectedGenre == genre) {
                    selectedGenre = (selectedGenre == genre) ? nil : genre
                }
            }
        }
    }

    private var appreciationSwitcher: some View {
        switcherSection("Appreciation") {
            filterChip(title: "All", tint: nil, isSelected: selectedAppreciation == nil) {
                selectedAppreciation = nil
            }
            filterChip(title: "To listen", tint: Theme.secondaryText, isSelected: selectedAppreciation == .unlistened) {
                selectedAppreciation = (selectedAppreciation == .unlistened) ? nil : .unlistened
            }
            ForEach(SoundtrackAppreciation.allCases) { appreciation in
                let filter = AppreciationFilter.value(appreciation)
                filterChip(title: appreciation.displayName, tint: appreciation.color, isSelected: selectedAppreciation == filter) {
                    selectedAppreciation = (selectedAppreciation == filter) ? nil : filter
                }
            }
        }
    }

    /// A labeled, edge-bleeding horizontal row of filter chips.
    @ViewBuilder
    private func switcherSection<Content: View>(_ label: String, @ViewBuilder chips: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label.uppercased())
                .font(.mono(10, .medium))
                .foregroundStyle(Theme.secondaryText)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { chips() }
                    .padding(.horizontal, 20)
            }
            .padding(.horizontal, -20)   // bleed to screen edges
        }
    }

    /// A single filter chip. `tint` colors an optional leading dot and, when
    /// selected, fills the chip (used for appreciation values); `nil` tint uses
    /// the plain accent style (genre / "All").
    private func filterChip(title: String, tint: Color?, isSelected: Bool, action: @escaping () -> Void) -> some View {
        let fill: Color = isSelected ? (tint ?? Theme.accent) : Theme.cardFill
        let textColor: Color = isSelected ? Theme.accentOn : Theme.secondaryText
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) { action() }
        } label: {
            HStack(spacing: 6) {
                if let tint, !isSelected {
                    Circle().fill(tint).frame(width: 8, height: 8)
                }
                Text(title)
                    .font(.sans(13, .semibold))
                    .foregroundStyle(textColor)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(fill, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: Result count

    /// Number of albums matching the current search and filters.
    private var resultCount: some View {
        Text("\(shownAlbums.count) \(shownAlbums.count == 1 ? "ALBUM" : "ALBUMS")")
            .font(.mono(10, .medium))
            .foregroundStyle(Theme.secondaryText)
            .contentTransition(.numericText())
            .animation(.easeInOut(duration: 0.15), value: shownAlbums.count)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Discover")
                .font(.serif(30, .bold))
                .foregroundStyle(Theme.primaryText)

            Spacer()

            HStack(spacing: 18) {
                SectionSwitchButton(selection: $section)

                Button {
                    discover.showArchived.toggle()
                    Task { await discover.loadAll() }
                } label: {
                    Image(systemName: discover.showArchived ? "archivebox.fill" : "archivebox")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(discover.showArchived ? Theme.accent : Theme.secondaryText)
                }

                Button {
                    showingNewAlbum = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                }
            }
        }
    }

    // MARK: List

    private var albumList: some View {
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

    // MARK: Row actions

    /// Updates an album's appreciation inline and persists it immediately.
    private func setAppreciation(_ value: SoundtrackAppreciation?, for album: Album) {
        guard album.appreciation != value else { return }
        var updated = album
        updated.appreciation = value
        Task { try? await discover.saveAlbum(updated) }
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
                .padding(.top, 40)
        } else {
            ContentUnavailableView {
                Label("No Albums", systemImage: "film.stack")
            } description: {
                Text("Add a soundtrack to start classifying it.")
            } actions: {
                Button("Add Album") { showingNewAlbum = true }
            }
            .padding(.top, 40)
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
