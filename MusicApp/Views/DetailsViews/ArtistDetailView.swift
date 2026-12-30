import SwiftUI

/// How the artist's works are grouped in the Works section.
enum ArtistGrouping: String, CaseIterable, Identifiable {
    case decade = "Decade"
    case genre = "Genre"
    case type = "Type"

    var id: String { rawValue }
}

/// One grouped bucket of works, with an optional hue for a colored marker.
private struct WorkGroup: Identifiable {
    let id: String
    let title: String
    let hue: Double?
    let works: [Work]
}

struct ArtistDetailView: View {
    let artist: Artist
    @Environment(DataProvider.self) private var dataProvider
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showingNewWork = false
    @State private var showingEdit = false
    @State private var deletion: DeletionTarget?
    @Environment(\.dismiss) private var dismiss
    @State private var grouping: ArtistGrouping = .decade
    @State private var typeFilter: WorkType?

    /// Live copy from the data provider, so edits show up while this screen is open.
    private var liveArtist: Artist {
        dataProvider.artists.first(where: { $0.id == artist.id }) ?? artist
    }

    private static let yearFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy"
        return f
    }()

    /// "Person · 1770–1827" style subtitle under the artist name.
    private var subtitle: String {
        var parts = [liveArtist.type.rawValue.capitalized]
        if let lifespan { parts.append(lifespan) }
        else if let country = liveArtist.country?.trimmedOrNil { parts.append(country) }
        return parts.joined(separator: " · ")
    }

    private var lifespan: String? {
        let begin = liveArtist.birthDate.map { Self.yearFormatter.string(from: $0) }
        let end = liveArtist.deathDate.map { Self.yearFormatter.string(from: $0) }
        switch (begin, end) {
        case let (b?, e?): return "\(b)–\(e)"
        case let (b?, nil): return b
        default: return nil
        }
    }

    private var liveWorks: [Work] {
        dataProvider.works.filter { $0.artist.id == artist.id }
    }

    /// "4 works · 31 pieces · 12 analyzed", over all of the artist's works regardless of filters.
    private var statsLine: String? {
        let works = liveWorks
        guard !works.isEmpty else { return nil }
        let pieces = works.flatMap(\.pieces)
        var parts = ["\(works.count) \(works.count == 1 ? "work" : "works")"]
        if !pieces.isEmpty {
            parts.append("\(pieces.count) \(pieces.count == 1 ? "piece" : "pieces")")
            let analyzed = pieces.filter(\.analyzed).count
            if analyzed > 0 { parts.append("\(analyzed) analyzed") }
        }
        return parts.joined(separator: " · ")
    }

    /// The cover that colours this page: the artist's most recent work that has artwork.
    private var washWork: Work? {
        liveWorks
            .filter { $0.artworkURL != nil }
            .max { ($0.releaseDate ?? .distantPast) < ($1.releaseDate ?? .distantPast) }
    }

    private var displayedWorks: [Work] {
        guard dataProvider.isFiltering else { return liveWorks }
        return liveWorks.compactMap { work in
            let kept = work.pieces.filter { dataProvider.piecePassesFilters($0) }
            guard !kept.isEmpty else { return nil }
            var filtered = work
            filtered.pieces = kept
            return filtered
        }
    }

    private var sortedWorks: [Work] {
        displayedWorks.sorted {
            ($0.releaseDate ?? .distantFuture) < ($1.releaseDate ?? .distantFuture)
        }
    }

    /// Work types present among this artist's works (for the filter chips).
    private var availableTypes: [WorkType] {
        let present = Set(sortedWorks.map(\.workType))
        return WorkType.allCases.filter { present.contains($0) }
    }

    /// Works after applying the selected type filter.
    private var filteredWorks: [Work] {
        guard let typeFilter else { return sortedWorks }
        return sortedWorks.filter { $0.workType == typeFilter }
    }

    /// The filtered works organized into ordered groups per the current grouping.
    private var groups: [WorkGroup] {
        switch grouping {
        case .decade:
            let buckets = Dictionary(grouping: filteredWorks) { work -> Int in
                guard let date = work.releaseDate else { return Int.max }
                let year = Calendar.current.component(.year, from: date)
                return year - (year % 10)
            }
            return buckets.keys.sorted().map { start in
                let title = start == Int.max ? "Unknown" : "\(start)–\(start + 9)"
                return WorkGroup(id: "\(start)", title: title, hue: nil, works: buckets[start] ?? [])
            }
        case .genre:
            let buckets = Dictionary(grouping: filteredWorks) { $0.genre }
            return Genre.allCases.compactMap { genre in
                guard let works = buckets[genre], !works.isEmpty else { return nil }
                return WorkGroup(id: genre.rawValue, title: genre.displayName,
                                 hue: Theme.hue(for: genre), works: works)
            }
        case .type:
            let buckets = Dictionary(grouping: filteredWorks) { $0.workType }
            return WorkType.allCases.compactMap { type in
                guard let works = buckets[type], !works.isEmpty else { return nil }
                return WorkGroup(id: type.rawValue, title: type.displayName, hue: nil, works: works)
            }
        }
    }

    // MARK: Body

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header
                worksSection
                infoSection
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .artworkWash(url: washWork?.artworkURL, key: liveArtist.name)
        .navigationTitle(liveArtist.name)
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { showingNewWork = true } label: {
                    Label("Add Work", systemImage: "plus")
                }
                Button("Edit") { showingEdit = true }
                Menu {
                    Button(role: .destructive) { deletion = .artist(liveArtist) } label: {
                        Label("Delete Artist", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .confirmDeletion($deletion) { dismiss() }
        .sheet(isPresented: $showingNewWork) { NewWorkView(artist: liveArtist) }
        .sheet(isPresented: $showingEdit) { ArtistEditSheet(artist: liveArtist) }
    }

    // MARK: Header

    private var header: some View {
        let wide = sizeClass == .regular
        let avatar = HueAvatar(
            hue: Theme.stableHue(for: liveArtist.name),
            initials: liveArtist.initials,
            size: wide ? 120 : 96,
            imageURL: liveArtist.imageURL
        )
        .artworkEditing(.artist(liveArtist), badge: true, badgeInset: 0)
        let info = VStack(alignment: wide ? .leading : .center, spacing: 6) {
            Text(liveArtist.name)
                .font(.serif(28, .bold))
                .foregroundStyle(Theme.primaryText)
                .multilineTextAlignment(wide ? .leading : .center)
            Text(subtitle)
                .font(.sans(13))
                .foregroundStyle(Theme.secondaryText)
            if let statsLine {
                Text(statsLine)
                    .font(.sans(13))
                    .foregroundStyle(Theme.tertiaryText)
            }
        }
        return Group {
            if wide {
                HStack(spacing: 24) { avatar; info; Spacer(minLength: 0) }
            } else {
                VStack(spacing: 14) { avatar; info }.frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: Works

    @ViewBuilder
    private var worksSection: some View {
        if sortedWorks.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeaderLabel(title: "Works")
                Text(liveWorks.isEmpty ? "No works yet." : "Everything is hidden by the current filters.")
                    .font(.sans(14))
                    .foregroundStyle(Theme.secondaryText)
                if liveWorks.isEmpty {
                    Button { showingNewWork = true } label: {
                        Label("Add a work", systemImage: "plus")
                            .font(.sans(14, .medium))
                            .foregroundStyle(Theme.accent)
                    }
                    .buttonStyle(.plain)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    SectionHeaderLabel(title: "Works", count: filteredWorks.count)
                    Spacer()
                    groupingMenu
                }

                if availableTypes.count > 1 {
                    typeFilterChips
                }

                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 10) {
                        WorkGroupHeader(title: group.title, hue: group.hue)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140, maximum: 220), spacing: 16)], spacing: 20) {
                            ForEach(group.works) { work in
                                NavigationLink { WorkDetailView(work: work) } label: { WorkTile(work: work) }
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
    }

    private var groupingMenu: some View {
        Menu {
            Picker("Group by", selection: $grouping) {
                ForEach(ArtistGrouping.allCases) { Text($0.rawValue).tag($0) }
            }
        } label: {
            Label("By \(grouping.rawValue.lowercased())", systemImage: "rectangle.3.group")
                .font(.sans(13, .medium))
                .foregroundStyle(Theme.accent)
        }
    }

    private var typeFilterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                LibraryChip(title: "All", isSelected: typeFilter == nil) { typeFilter = nil }
                ForEach(availableTypes, id: \.self) { type in
                    LibraryChip(title: type.displayName, isSelected: typeFilter == type) {
                        typeFilter = (typeFilter == type) ? nil : type
                    }
                }
            }
        }
    }

    // MARK: Info

    /// Only what is filled in; gaps are filled from the edit sheet instead of shown as blanks.
    @ViewBuilder
    private var infoSection: some View {
        let artist = liveArtist
        let country = artist.country?.trimmedOrNil
        let notes = artist.notes?.trimmedOrNil
        let members = artist.type == .ensemble ? artist.members : []

        if country == nil && notes == nil && members.isEmpty {
            Button { showingEdit = true } label: {
                Label("Add details", systemImage: "square.and.pencil")
                    .font(.sans(14, .medium))
                    .foregroundStyle(Theme.accent)
            }
            .buttonStyle(.plain)
        } else {
            VStack(alignment: .leading, spacing: 18) {
                SectionHeaderLabel(title: "About")
                if let country { MetadataRow(label: "Country", value: country) }
                if !members.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Members")
                            .font(.mono(11, .medium))
                            .foregroundStyle(Theme.secondaryText)
                        ForEach(members, id: \.self) { member in
                            Label(member, systemImage: "person.fill")
                                .font(.sans(15))
                                .foregroundStyle(Theme.primaryText)
                        }
                    }
                }
                if let notes { MetadataRow(label: "Notes", value: notes) }
            }
        }
    }
}

// MARK: - Edit sheet

/// Edits an artist in a standard form; members only apply to ensembles.
struct ArtistEditSheet: View {
    let artist: Artist
    @Environment(DataProvider.self) private var dataProvider
    @Environment(\.dismiss) private var dismiss

    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var name: String
    @State private var givenName: String
    @State private var familyName: String
    @State private var type: ArtistType
    @State private var country: String
    @State private var members: [String]
    @State private var notes: String

    init(artist: Artist) {
        self.artist = artist
        _name = State(initialValue: artist.name)
        // Stored parts, else a best-guess split the user can correct.
        let parts = ArtistNameParser.parse(artist.name)
        _givenName = State(initialValue: artist.givenName ?? parts?.given ?? "")
        _familyName = State(initialValue: artist.familyName ?? parts?.family ?? (artist.type == .person ? artist.name : ""))
        _type = State(initialValue: artist.type)
        _country = State(initialValue: artist.country ?? "")
        _members = State(initialValue: artist.members)
        _notes = State(initialValue: artist.notes ?? "")
    }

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
                        ForEach(ArtistType.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                    }
                    TextField("Country", text: $country)
                }

                if type == .ensemble {
                    SwiftUI.Section("Members") {
                        ForEach(members.indices, id: \.self) { index in
                            TextField("Member name", text: $members[index])
                        }
                        .onDelete { members.remove(atOffsets: $0) }
                        Button("Add Member") { members.append("") }
                    }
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
            .navigationTitle("Edit Artist")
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
                            .disabled(type == .person ? familyName.trimmed.isEmpty : name.trimmed.isEmpty)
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
                var updated = artist
                updated.type = type
                if type == .person {
                    updated.givenName = givenName.trimmedOrNil
                    updated.familyName = familyName.trimmedOrNil
                    updated.name = ArtistNameParser.natural(given: givenName, family: familyName)
                } else {
                    updated.givenName = nil
                    updated.familyName = nil
                    updated.name = name.trimmed
                }
                updated.country = country.trimmedOrNil
                updated.members = members.map(\.trimmed).filter { !$0.isEmpty }
                updated.notes = notes.trimmedOrNil
                try await dataProvider.saveArtist(updated)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }
}

// MARK: - Work Group Header

private struct WorkGroupHeader: View {
    let title: String
    let hue: Double?

    var body: some View {
        HStack(spacing: 6) {
            if let hue {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Theme.entityColor(hue: hue))
                    .frame(width: 10, height: 10)
            }
            Text(title)
                .font(.mono(11, .semibold))
                .foregroundStyle(Theme.secondaryText)
        }
        .padding(.top, 4)
    }
}

// MARK: - Section header label ("Works · N")

/// The section title used across detail screens, with an optional monospaced count
/// (e.g. "Works · 2", "Movements · 4").
struct SectionHeaderLabel: View {
    let title: String
    var count: Int? = nil

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.serif(20, .bold))
                .foregroundStyle(Theme.primaryText)
                .accessibilityAddTraits(.isHeader)
            if let count {
                Text("·")
                    .foregroundStyle(Theme.tertiaryText)
                Text("\(count)")
                    .font(.mono(13))
                    .foregroundStyle(Theme.tertiaryText)
            }
        }
    }
}

// MARK: - New Work View

struct NewWorkView: View {
    @Environment(DataProvider.self) private var dataProvider
    @Environment(\.dismiss) private var dismiss

    let artist: Artist
    @State private var title = ""
    @State private var workType: WorkType = .album
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(artist: Artist) {
        self.artist = artist
    }

    var body: some View {
        NavigationStack {
            Form {
                SwiftUI.Section(header: FormSectionHeader(title: "General")) {
                    TextField("Title", text: $title)
                    Picker("Type", selection: $workType) {
                        ForEach(WorkType.allCases, id: \.self) { t in
                            Text(t.displayName).tag(t)
                        }
                    }
                }

                if let error = errorMessage {
                    SwiftUI.Section {
                        Text(error).foregroundStyle(.red)
                    }
                }
            }
            .themedForm()
            .navigationTitle("New Work")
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
                try await dataProvider.createWork(
                    artistId: artist.id,
                    title: title.trimmed,
                    workType: workType
                )
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }
}
