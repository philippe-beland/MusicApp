import SwiftUI

// MARK: - Discover Root

/// The soundtrack watch-list: pick what to listen to next and record how each album landed.
struct DiscoverView: View {
    @Environment(DiscoverProvider.self) private var discover
    @Environment(DataProvider.self) private var dataProvider
    @Environment(\.openURL) private var openURL

    @State private var searchText = ""

    /// The genre tab is remembered between launches; the status filter always starts on "To listen".
    @AppStorage("discover.genre") private var genreRaw = ""
    @State private var selectedStatus: AlbumStatusFilter = .unlistened
    @State private var selectedSort: DiscoverSort = .title
    @State private var period = DiscoverPeriod()
    @State private var showingPeriodSheet = false
    @State private var showingNewAlbum = false

    /// Falls back to the first genre when nothing valid is stored.
    private var selectedGenre: SoundtrackGenre {
        get { SoundtrackGenre(rawValue: genreRaw) ?? SoundtrackGenre.allCases[0] }
        nonmutating set { genreRaw = newValue.rawValue }
    }

    private var isSearching: Bool { !searchText.trimmed.isEmpty }

    /// Albums come pre-filtered (and paged) from the database for `query`.
    private var shownAlbums: [Album] { discover.albums }

    /// The database query for what's on screen. Searching covers every status and period in the genre.
    private var query: DiscoverQuery {
        DiscoverQuery(genre: selectedGenre, status: selectedStatus, period: period,
                      sort: selectedSort, search: searchText.trimmed)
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
                        filterMenu
                        Button { showingNewAlbum = true } label: {
                            Label("Add Album", systemImage: "plus")
                        }
                    }
                }
                .sheet(isPresented: $showingNewAlbum) {
                    AlbumEditView(mode: .create)
                }
                .sheet(isPresented: $showingPeriodSheet) {
                    ReleasePeriodSheet(period: $period)
                }
                // Reloads on open and whenever genre/status/period/sort/search change. Status and
                // period don't matter while searching, so they're dropped from the key then.
                .task(id: reloadKey) {
                    // Debounce typing; changing the key cancels this task and restarts it.
                    if isSearching {
                        try? await Task.sleep(for: .milliseconds(300))
                        if Task.isCancelled { return }
                    }
                    await discover.load(query)
                }
        }
    }

    private var reloadKey: DiscoverQuery {
        var key = query
        if isSearching {
            key.status = .unlistened
            key.period = DiscoverPeriod()
        }
        return key
    }

    @ViewBuilder
    private var content: some View {
        if discover.isLoading && shownAlbums.isEmpty {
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
                            // Reaching the last loaded row fetches the next page.
                            .onAppear {
                                if album.id == shownAlbums.last?.id {
                                    Task { await discover.loadMore() }
                                }
                            }
                        }
                        if discover.isLoadingMore {
                            ProgressView().frame(maxWidth: .infinity).padding(.vertical, 8)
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
        // "+" when more pages remain in the database.
        var line = "\(shownAlbums.count)\(discover.hasMore ? "+" : "") \(shownAlbums.count == 1 ? "album" : "albums") · \(statusTitle)"
        if period.isActive && !isSearching { line += " · \(periodTitle)" }
        return line
    }

    private var statusTitle: String {
        if isSearching { return "All statuses" }
        switch selectedStatus {
        case .unlistened: return "To listen"
        case .value(let value): return value.displayName
        }
    }

    /// Pinned genre tabs: the genre is the first decision when looking for something to hear.
    private var genreTabs: some View {
        TabStrip(
            items: SoundtrackGenre.allCases.map { ($0, $0.displayName) },
            selection: Binding(get: { selectedGenre }, set: { selectedGenre = $0 })
        )
    }

    /// Status, sort and release period. Defaults ("To listen", A–Z, any period) show the plain
    /// icon; anything else is a deliberate filter and fills it.
    private var filterMenu: some View {
        Menu {
            SwiftUI.Section("Status") {
                Picker("Status", selection: $selectedStatus) {
                    Text("To listen").tag(AlbumStatusFilter.unlistened)
                    ForEach(SoundtrackAppreciation.allCases) { value in
                        Text(value.displayName).tag(AlbumStatusFilter.value(value))
                    }
                }
            }
            SwiftUI.Section("Sort by") {
                Picker("Sort", selection: $selectedSort) {
                    ForEach(DiscoverSort.allCases) { sort in
                        Text(sort.displayName).tag(sort)
                    }
                }
            }
            SwiftUI.Section("Release date") {
                Button {
                    showingPeriodSheet = true
                } label: {
                    Label(period.isActive ? "Period: \(periodTitle)" : "Choose period…",
                          systemImage: "calendar")
                }
                if period.isActive {
                    Button("Clear period", role: .destructive) { period = DiscoverPeriod() }
                }
            }
        } label: {
            Label("Filter", systemImage: hasCustomFilters
                  ? "line.3.horizontal.decrease.circle.fill"
                  : "line.3.horizontal.decrease.circle")
        }
    }

    private var hasCustomFilters: Bool {
        selectedStatus != .unlistened || selectedSort != .title || period.isActive
    }

    /// "Mar 2019 – Dec 2019", "From 2019", "Until 2019".
    private var periodTitle: String {
        func text(_ value: MonthYear) -> String {
            "\(Calendar.current.shortMonthSymbols[value.month - 1]) \(value.year)"
        }
        switch (period.from, period.to) {
        case let (from?, to?): return "\(text(from)) – \(text(to))"
        case let (from?, nil): return "From \(text(from))"
        case let (nil, to?): return "Until \(text(to))"
        case (nil, nil): return ""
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
        Clipboard.copy(query)
        Task { await openQobuz(searching: query) }
    }

    /// Tries several ways of reaching Qobuz and stops at the first one the system accepts:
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
            let accepted = await withCheckedContinuation { continuation in
                openURL(url) { continuation.resume(returning: $0) }
            }
            if accepted { return }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if let error = discover.error {
            ContentUnavailableView("Couldn't load albums",
                                   systemImage: "exclamationmark.triangle",
                                   description: Text(error))
        } else if isSearching {
            ContentUnavailableView.search(text: searchText)
        } else {
            ContentUnavailableView(
                selectedStatus == .unlistened ? "Nothing left to listen to" : "Nothing here",
                systemImage: selectedStatus == .unlistened ? "checkmark.circle" : "line.3.horizontal.decrease.circle",
                description: Text(selectedStatus == .unlistened
                                  ? "No \(selectedGenre.displayName) album left to listen to."
                                  : "No \(selectedGenre.displayName) album is marked \(statusTitle). Pick another status in the filter menu.")
            )
        }
    }
}

// MARK: - Release Period

/// Picks an inclusive month/year window on the album release date. Either end may be
/// left on "Any" for an open range. Changes apply immediately.
struct ReleasePeriodSheet: View {
    @Binding var period: DiscoverPeriod
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                SwiftUI.Section {
                    MonthYearPicker(title: "From", value: $period.from, defaultMonth: 1)
                    MonthYearPicker(title: "To", value: $period.to, defaultMonth: 12)
                } header: {
                    FormSectionHeader(title: "Release date")
                } footer: {
                    Text("Albums without a release date are hidden while a period is set.")
                }

                SwiftUI.Section {
                    // One tap for the common "what did I like in 2019" case.
                    Button("Whole year of \(wholeYearLabel)") { selectWholeYear() }
                        .disabled(anchorYear == nil)
                    Button("Clear period", role: .destructive) { period = DiscoverPeriod() }
                        .disabled(!period.isActive)
                }
            }
            .themedForm()
            .navigationTitle("Release Period")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }

    /// The year the shortcut applies to: the "From" year, else the "To" year.
    private var anchorYear: Int? { period.from?.year ?? period.to?.year }

    private var wholeYearLabel: String { anchorYear.map(String.init) ?? "…" }

    private func selectWholeYear() {
        guard let year = anchorYear else { return }
        period = DiscoverPeriod(from: MonthYear(year: year, month: 1),
                                to: MonthYear(year: year, month: 12))
    }
}

/// A year menu plus, once a year is chosen, a month menu. "Any" clears the value.
private struct MonthYearPicker: View {
    let title: String
    @Binding var value: MonthYear?
    /// Month used when a year is first picked (January for "From", December for "To").
    let defaultMonth: Int

    private var years: [Int] {
        let current = Calendar.current.component(.year, from: Date())
        return Array((1920...(current + 1)).reversed())
    }

    var body: some View {
        Picker("\(title) year", selection: yearBinding) {
            Text("Any").tag(Int?.none)
            ForEach(years, id: \.self) { year in
                Text(String(year)).tag(Int?.some(year))
            }
        }
        if let current = value {
            Picker("\(title) month", selection: monthBinding(current)) {
                ForEach(1...12, id: \.self) { month in
                    Text(Calendar.current.monthSymbols[month - 1]).tag(month)
                }
            }
        }
    }

    private var yearBinding: Binding<Int?> {
        Binding(
            get: { value?.year },
            set: { year in
                value = year.map { MonthYear(year: $0, month: value?.month ?? defaultMonth) }
            }
        )
    }

    private func monthBinding(_ current: MonthYear) -> Binding<Int> {
        Binding(
            get: { current.month },
            set: { value = MonthYear(year: current.year, month: $0) }
        )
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
            .neverAutocapitalize()
            .autocorrectionDisabled()
            .inputKeyboard(.url)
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
