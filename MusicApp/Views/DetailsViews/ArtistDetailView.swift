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
    let works: [Work]
    @Environment(DataProvider.self) private var dataProvider
    @State private var showingNewWork = false
    @State private var grouping: ArtistGrouping = .decade
    @State private var typeFilter: WorkType?

    // Inline edit mode: drafts populated on Edit, written back on Save.
    @State private var isEditing = false
    @State private var isSaving = false
    @State private var editError: String?
    @State private var dName = ""
    @State private var dType: ArtistType = .person
    @State private var dCountry = ""
    @State private var dMembers: [String] = []
    @State private var dNotes = ""

    private static let yearFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy"
        return f
    }()

    /// "Person · 1770–1827" style subtitle under the artist name.
    private var subtitle: String {
        var parts = [artist.type.rawValue.capitalized]
        if let lifespan { parts.append(lifespan) }
        else if let country = artist.country { parts.append(country) }
        return parts.joined(separator: " · ")
    }

    private var lifespan: String? {
        let begin = artist.beginDate.map { Self.yearFormatter.string(from: $0) }
        let end = artist.endDate.map { Self.yearFormatter.string(from: $0) }
        switch (begin, end) {
        case let (b?, e?): return "\(b)–\(e)"
        case let (b?, nil): return b
        default: return nil
        }
    }

    private var liveWorks: [Work] {
        dataProvider.works.filter { $0.artist.id == artist.id }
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

    /// Work types present among this artist's works (for the filter pills).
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
                return WorkGroup(id: genre.rawValue, title: genre.displayName.uppercased(),
                                 hue: Theme.hue(for: genre), works: works)
            }
        case .type:
            let buckets = Dictionary(grouping: filteredWorks) { $0.workType }
            return WorkType.allCases.compactMap { type in
                guard let works = buckets[type], !works.isEmpty else { return nil }
                return WorkGroup(id: type.rawValue, title: type.rawValue.capitalized.uppercased(),
                                 hue: nil, works: works)
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                // Artist header
                VStack(spacing: 10) {
                    HueAvatar(
                        hue: Theme.stableHue(for: artist.name),
                        initials: String(artist.name.prefix(1)).uppercased(),
                        size: 88
                    )

                    if isEditing {
                        TextField("Name", text: $dName)
                            .font(.serif(22, .bold))
                            .foregroundStyle(Theme.primaryText)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .editSurface()
                    } else {
                        Text(artist.name)
                            .font(.serif(22, .bold))
                            .foregroundStyle(Theme.primaryText)
                            .multilineTextAlignment(.center)
                    }

                    Text(subtitle)
                        .font(.sans(12))
                        .foregroundStyle(Theme.secondaryText)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 8)

                if isEditing {
                    editContent
                }

                // Works by this artist, grouped and filterable
                if !isEditing, !sortedWorks.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            SectionHeaderLabel(title: "Works", count: filteredWorks.count)
                            Spacer()
                            groupingMenu
                        }

                        if availableTypes.count > 1 {
                            typeFilterPills
                        }

                        ForEach(groups) { group in
                            VStack(alignment: .leading, spacing: 6) {
                                WorkGroupHeader(title: group.title, hue: group.hue)
                                VStack(spacing: 4) {
                                    ForEach(group.works) { work in
                                        NavigationLink(destination: WorkDetailView(work: work)) {
                                            ArtistWorkRow(work: work)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                }

                // Editable fields shown even when empty ("—") so gaps are visible.
                if !isEditing {
                    VStack(alignment: .leading, spacing: 6) {
                        SectionHeaderLabel(title: "Details")
                        MetadataRow(label: "Country", value: artist.country)
                    }

                    // Notes
                    VStack(alignment: .leading, spacing: 6) {
                        SectionHeaderLabel(title: "Notes")
                        Text(artist.notes ?? "—")
                            .font(.sans(14))
                            .foregroundStyle(artist.notes == nil ? Theme.tertiaryText : Theme.secondaryText)
                    }

                    // Members (relevant for ensembles/bands)
                    if artist.type == .ensemble {
                        VStack(alignment: .leading, spacing: 6) {
                            SectionHeaderLabel(title: "Members")
                            if artist.members.isEmpty {
                                Text("—")
                                    .font(.sans(14))
                                    .foregroundStyle(Theme.tertiaryText)
                            } else {
                                ForEach(artist.members, id: \.self) { member in
                                    Label(member, systemImage: "person.fill")
                                        .font(.sans(14))
                                        .foregroundStyle(Theme.primaryText)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if isEditing {
                    Button("Cancel") { isEditing = false }
                        .disabled(isSaving)
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save") { save() }
                            .fontWeight(.semibold)
                            .disabled(dName.trimmed.isEmpty)
                    }
                } else {
                    Button {
                        showingNewWork = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    Button("Edit") { beginEdit() }
                        .tint(Theme.accent)
                }
            }
        }
        .sheet(isPresented: $showingNewWork) {
            NewWorkView(artist: artist)
        }
    }

    // MARK: - Inline editing

    private var editContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                EditPickerField(label: "Type", options: ArtistType.allCases, selection: $dType) {
                    $0.rawValue.capitalized
                }
                EditField(label: "Country", text: $dCountry)
            }

            // Members are relevant for ensembles/bands.
            if dType == .ensemble {
                EditStringList(label: "Members", addLabel: "Add Member", placeholder: "Member name", items: $dMembers)
            }

            EditField(label: "Notes", text: $dNotes, multiline: true)

            if let editError {
                Text(editError)
                    .font(.sans(12))
                    .foregroundStyle(.red)
            }
        }
    }

    private func beginEdit() {
        dName = artist.name
        dType = artist.type
        dCountry = artist.country ?? ""
        dMembers = artist.members
        dNotes = artist.notes ?? ""
        editError = nil
        isEditing = true
    }

    private func save() {
        isSaving = true
        editError = nil
        Task {
            do {
                try await dataProvider.saveArtist(Artist(
                    id: artist.id, name: dName.trimmed, sortName: dName.trimmed,
                    type: dType, aliases: artist.aliases,
                    country: dCountry.trimmedOrNil,
                    beginDate: artist.beginDate, endDate: artist.endDate,
                    members: dMembers.map(\.trimmed).filter { !$0.isEmpty },
                    notes: dNotes.trimmedOrNil
                ))
                isEditing = false
            } catch {
                editError = error.localizedDescription
            }
            isSaving = false
        }
    }

    // MARK: Grouping menu & filter pills

    private var groupingMenu: some View {
        Menu {
            ForEach(ArtistGrouping.allCases) { option in
                Button {
                    grouping = option
                } label: {
                    if grouping == option {
                        Label(option.rawValue, systemImage: "checkmark")
                    } else {
                        Text(option.rawValue)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(grouping.rawValue)
                    .font(.sans(12, .medium))
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
            }
            .foregroundStyle(Theme.secondaryText)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Theme.cardFill, in: Capsule())
        }
    }

    private var typeFilterPills: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterPill(title: "All", isActive: typeFilter == nil) { typeFilter = nil }
                ForEach(availableTypes, id: \.self) { type in
                    filterPill(title: type.rawValue.capitalized, isActive: typeFilter == type) {
                        typeFilter = (typeFilter == type) ? nil : type
                    }
                }
            }
        }
    }

    private func filterPill(title: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.sans(12, .medium))
                .foregroundStyle(isActive ? Theme.accentOn : Theme.secondaryText)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(isActive ? Theme.accent : Theme.cardFill, in: Capsule())
        }
        .buttonStyle(.plain)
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
                .font(.mono(10, .semibold))
                .foregroundStyle(Theme.secondaryText)
        }
        .padding(.top, 4)
    }
}

// MARK: - Artist Work Row (with release date)

struct ArtistWorkRow: View {
    let work: Work

    private static let yearFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy"
        return f
    }()

    private var subtitle: String {
        var parts = [work.workType.rawValue.capitalized]
        if let date = work.releaseDate {
            parts.append(Self.yearFormatter.string(from: date))
        }
        return parts.joined(separator: " · ")
    }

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
                    .font(.serif(15, .bold))
                    .foregroundStyle(Theme.primaryText)
                    .lineLimit(1)

                Text(subtitle)
                    .font(.sans(11))
                    .foregroundStyle(Theme.secondaryText)
            }

            Spacer()
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

// MARK: - Section header label ("Works · N")

/// The small serif section label used across detail screens, with an optional
/// monospaced count (e.g. "Works · 2", "Movements · 4").
struct SectionHeaderLabel: View {
    let title: String
    var count: Int? = nil

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.serif(16, .bold))
                .foregroundStyle(Theme.primaryText)
            if let count {
                Text("·")
                    .foregroundStyle(Theme.tertiaryText)
                Text("\(count)")
                    .font(.mono(12))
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
                            Text(t.rawValue.capitalized).tag(t)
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
