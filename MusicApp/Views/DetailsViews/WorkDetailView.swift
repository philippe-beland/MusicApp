import SwiftUI

// MARK: - Work-type field relevance

/// Which metadata fields make sense for each kind of work. `.other` shows
/// everything since we can't know what applies. Read mode additionally keeps a
/// field visible whenever it contains data, so nothing gets silently hidden.
extension WorkType {
    /// Opus number and premiere date/location (classical forms).
    var showsClassicalFields: Bool {
        switch self {
        case .symphony, .suite, .opera, .other: true
        case .album, .soundtrack: false
        }
    }

    /// Film title and director (screen music).
    var showsFilmFields: Bool {
        switch self {
        case .soundtrack, .other: true
        case .album, .symphony, .suite, .opera: false
        }
    }

    /// Label, producer, recording studio (recorded releases).
    var showsRecordingFields: Bool {
        switch self {
        case .album, .soundtrack, .other: true
        case .symphony, .suite, .opera: false
        }
    }
}

struct WorkDetailView: View {
    let work: Work
    @Environment(AudioPlayerManager.self) private var audioManager
    @Environment(DataProvider.self) private var dataProvider
    @State private var showingNewPiece = false

    // Inline edit mode: drafts populated on Edit, written back on Save.
    @State private var isEditing = false
    @State private var isSaving = false
    @State private var editError: String?
    @State private var dTitle = ""
    @State private var dWorkType: WorkType = .album
    @State private var dCountry = ""
    @State private var dReleaseDate = Date()
    @State private var dHasReleaseDate = false
    @State private var dOpus = ""
    @State private var dCatalogue = ""
    @State private var dLabel = ""
    @State private var dProducer = ""
    @State private var dStudio = ""
    @State private var dDirector = ""
    @State private var dFilmTitle = ""
    @State private var dPremiere = ""
    @State private var dAwards: [String] = []
    @State private var dNotes = ""

    private var liveWork: Work {
        dataProvider.works.first(where: { $0.id == work.id }) ?? work
    }

    private var displayedPieces: [Piece] {
        guard dataProvider.isFiltering else { return liveWork.pieces }
        return liveWork.pieces.filter { dataProvider.piecePassesFilters($0) }
    }

    private var pieceLabel: String {
        liveWork.workType == .symphony ? "Movements" : "Tracks"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // Artwork + info header
                VStack(spacing: 10) {
                    HueArtwork(
                        hue: Theme.stableHue(for: liveWork.title),
                        size: 96,
                        cornerRadius: 10,
                        imageURL: liveWork.artworkURL
                    )

                    VStack(spacing: 4) {
                        if isEditing {
                            TextField("Title", text: $dTitle)
                                .font(.serif(20, .bold))
                                .foregroundStyle(Theme.primaryText)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .editSurface()
                        } else {
                            Text(liveWork.title)
                                .font(.serif(20, .bold))
                                .foregroundStyle(Theme.primaryText)
                                .multilineTextAlignment(.center)
                        }
                        Text(liveWork.artist.name)
                            .font(.sans(12))
                            .foregroundStyle(Theme.secondaryText)
                    }

                    if !isEditing {
                        HStack(spacing: 6) {
                            PillTag(text: liveWork.workType.rawValue.capitalized)
                            if let opus = liveWork.opus, !opus.isEmpty {
                                PillTag(text: opus)
                            }
                        }
                        .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 8)

                if isEditing {
                    editContent
                } else {
                    // Premiere card (classical forms, or whenever data exists)
                    if liveWork.workType.showsClassicalFields || liveWork.premiereDate != nil || liveWork.premiereLocation != nil {
                        WorkPremiereCard(work: liveWork)
                    }

                    // Credited artists beyond the single composer already shown in the header
                    if liveWork.artists.count > 1 || liveWork.artists.first.map({ $0.role != .composer }) == true {
                        WorkArtistsSection(artists: liveWork.artists)
                    }

                    // Pieces / movements
                    if !displayedPieces.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            SectionHeaderLabel(title: pieceLabel, count: displayedPieces.count)

                            VStack(spacing: 4) {
                                ForEach(displayedPieces) { piece in
                                    let originalIndex = liveWork.pieces.firstIndex(where: { $0.id == piece.id }) ?? 0
                                    PieceListRow(
                                        piece: piece,
                                        work: liveWork,
                                        index: originalIndex,
                                        isPlaying: audioManager.nowPlayingPiece?.id == piece.id && audioManager.isPlaying,
                                        onPlay: { audioManager.play(piece: piece, work: liveWork) }
                                    )
                                }
                            }
                        }
                    }

                    // Additional metadata (label, producer, awards, notes, …)
                    WorkMetadataSection(work: liveWork)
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
                            .disabled(dTitle.trimmed.isEmpty)
                    }
                } else {
                    Button {
                        showingNewPiece = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    Button("Edit") { beginEdit() }
                        .tint(Theme.accent)
                }
            }
        }
        .sheet(isPresented: $showingNewPiece) {
            NewPieceView(work: liveWork)
        }
    }

    // MARK: - Inline editing

    private var editContent: some View {
        // Fields follow the *draft* type, so picking a new type immediately
        // reveals or hides the fields that apply to it.
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                EditPickerField(label: "Type", options: WorkType.allCases, selection: $dWorkType) {
                    $0.rawValue.capitalized
                }
                EditField(label: "Country", text: $dCountry)
                releaseDateField
                if dWorkType.showsClassicalFields {
                    EditField(label: "Opus", text: $dOpus)
                    EditField(label: "Catalogue", text: $dCatalogue, placeholder: "e.g. BWV 1007")
                }
                if dWorkType.showsRecordingFields {
                    EditField(label: "Label", text: $dLabel)
                    EditField(label: "Producer", text: $dProducer)
                    EditField(label: "Studio", text: $dStudio)
                }
                if dWorkType.showsFilmFields {
                    EditField(label: "Director", text: $dDirector)
                }
            }

            if dWorkType.showsFilmFields {
                EditField(label: "Film Title", text: $dFilmTitle)
            }
            if dWorkType.showsClassicalFields {
                EditField(label: "Premiere Location", text: $dPremiere)
            }
            EditStringList(label: "Awards", addLabel: "Add Award", placeholder: "Award", items: $dAwards)
            EditField(label: "Notes", text: $dNotes, multiline: true)

            if let editError {
                Text(editError)
                    .font(.sans(12))
                    .foregroundStyle(.red)
            }
        }
    }

    private var releaseDateField: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("RELEASE DATE")
                .font(.mono(10, .medium))
                .foregroundStyle(Theme.secondaryText)
            HStack(spacing: 6) {
                Toggle("", isOn: $dHasReleaseDate)
                    .labelsHidden()
                if dHasReleaseDate {
                    DatePicker("", selection: $dReleaseDate, displayedComponents: .date)
                        .labelsHidden()
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .editSurface()
    }

    private func beginEdit() {
        let w = liveWork
        dTitle = w.title
        dWorkType = w.workType
        dCountry = w.country ?? ""
        dReleaseDate = w.releaseDate ?? Date()
        dHasReleaseDate = w.releaseDate != nil
        dOpus = w.opus ?? ""
        dCatalogue = w.catalogueNumber ?? ""
        dLabel = w.label ?? ""
        dProducer = w.producer ?? ""
        dStudio = w.recordingStudio ?? ""
        dDirector = w.director ?? ""
        dFilmTitle = w.filmTitle ?? ""
        dPremiere = w.premiereLocation ?? ""
        dAwards = w.awards
        dNotes = w.notes ?? ""
        editError = nil
        isEditing = true
    }

    private func save() {
        isSaving = true
        editError = nil
        Task {
            do {
                var updated = liveWork
                updated.title = dTitle.trimmed
                updated.workType = dWorkType
                updated.country = dCountry.trimmedOrNil
                updated.releaseDate = dHasReleaseDate ? dReleaseDate : nil
                updated.opus = dOpus.trimmedOrNil
                updated.catalogueNumber = dCatalogue.trimmedOrNil
                updated.label = dLabel.trimmedOrNil
                updated.producer = dProducer.trimmedOrNil
                updated.recordingStudio = dStudio.trimmedOrNil
                updated.director = dDirector.trimmedOrNil
                updated.filmTitle = dFilmTitle.trimmedOrNil
                updated.premiereLocation = dPremiere.trimmedOrNil
                updated.awards = dAwards.map(\.trimmed).filter { !$0.isEmpty }
                updated.notes = dNotes.trimmedOrNil
                try await dataProvider.saveWork(updated)
                isEditing = false
            } catch {
                editError = error.localizedDescription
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
                        ArtistDetailView(
                            artist: credit.artist,
                            works: dataProvider.works.filter { $0.artists.contains { $0.artistId == credit.artistId } }
                        )
                    } label: {
                        HStack(spacing: 12) {
                            HueAvatar(hue: Theme.stableHue(for: credit.artist.name),
                                      initials: String(credit.artist.name.prefix(1)).uppercased(), size: 28)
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

// MARK: - Premiere Card (CREATION / LOCATION)

struct WorkPremiereCard: View {
    let work: Work

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        return f
    }()

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            column(
                label: "Premiere",
                value: work.premiereDate.map { Self.dateFormatter.string(from: $0) }
            )
            column(
                label: "Location",
                value: work.premiereLocation
            )
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .cardSurface(cornerRadius: 12)
    }

    private func column(label: String, value: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased())
                .font(.mono(10, .medium))
                .foregroundStyle(Theme.secondaryText)
            Text(value ?? "—")
                .font(.serif(14, .bold))
                .foregroundStyle(value == nil ? Theme.tertiaryText : Theme.primaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Metadata Section

struct WorkMetadataSection: View {
    let work: Work

    private static let displayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        return f
    }()

    /// Whether a field relevant to `relevant` (per work type) or already filled
    /// should be shown — filled-but-irrelevant data stays visible.
    private func shows(_ relevant: Bool, _ value: String?) -> Bool {
        relevant || value != nil
    }

    var body: some View {
        // Every field relevant to the work's type is shown, nil values as "—",
        // so gaps are visible; irrelevant fields appear only when filled.
        VStack(alignment: .leading, spacing: 10) {
            SectionHeaderLabel(title: "Details")

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                      alignment: .leading, spacing: 10) {
                MetadataRow(label: "Release Date", value: work.releaseDate.map { Self.displayFormatter.string(from: $0) })
                MetadataRow(label: "Country", value: work.country)
                if shows(work.workType.showsClassicalFields, work.opus) {
                    MetadataRow(label: "Opus", value: work.opus)
                }
                if shows(work.workType.showsClassicalFields, work.catalogueNumber) {
                    MetadataRow(label: "Catalogue", value: work.catalogueNumber)
                }
                if shows(work.workType.showsRecordingFields, work.label) {
                    MetadataRow(label: "Label", value: work.label)
                }
                if shows(work.workType.showsRecordingFields, work.producer) {
                    MetadataRow(label: "Producer", value: work.producer)
                }
                if shows(work.workType.showsRecordingFields, work.recordingStudio) {
                    MetadataRow(label: "Studio", value: work.recordingStudio)
                }
                if shows(work.workType.showsFilmFields, work.director) {
                    MetadataRow(label: "Director", value: work.director)
                }
            }

            if shows(work.workType.showsFilmFields, work.filmTitle) {
                MetadataRow(label: "Film Title", value: work.filmTitle)
            }
            MetadataRow(label: "Awards", value: work.awards.isEmpty ? nil : work.awards.joined(separator: ", "))
            MetadataRow(label: "Notes", value: work.notes)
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

// MARK: - Piece Row

struct PieceListRow: View {
    let piece: Piece
    let work: Work
    let index: Int
    var isPlaying: Bool = false
    var onPlay: (() -> Void)?

    private var hasAudio: Bool {
        piece.files?.contains(where: { $0.sourceType == .audio }) ?? false
    }

    private var fileCount: Int {
        piece.files?.count ?? 0
    }

    private var sectionCount: Int {
        piece.sections?.count ?? 0
    }

    var body: some View {
        HStack(spacing: 12) {
            // Play / pause toggle (plays without navigating)
            Button {
                onPlay?()
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(hasAudio ? Theme.accent : Theme.tertiaryText)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!hasAudio)

            // Title + metadata → navigates to the piece
            NavigationLink(destination: PieceDetailView(piece: piece, work: work)) {
                HStack(spacing: 8) {
                    Text(piece.title)
                        .font(.serif(15, isPlaying ? .bold : .regular))
                        .foregroundStyle(isPlaying ? Theme.accent : Theme.primaryText)
                        .lineLimit(1)

                    Spacer(minLength: 8)

                    // Badges
                    HStack(spacing: 8) {
                        if fileCount > 0 {
                            badge(icon: "doc.fill", count: fileCount)
                        }
                        if sectionCount > 0 {
                            badge(icon: "list.bullet", count: sectionCount)
                        }
                        if let ms = piece.durationMS {
                            Text(formatDuration(ms))
                                .font(.mono(11))
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            isPlaying ? Theme.accentTint : Color.clear,
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
    }

    private func badge(icon: String, count: Int) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 9))
            Text("\(count)")
                .font(.mono(10))
        }
        .foregroundStyle(Theme.tertiaryText)
    }

    private func formatDuration(_ ms: Int) -> String {
        let totalSeconds = ms / 1000
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
}

// MARK: - New Piece View

struct NewPieceView: View {
    @Environment(DataProvider.self) private var dataProvider
    @Environment(\.dismiss) private var dismiss

    let work: Work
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
                        .keyboardType(.numberPad)
                }

                if let error = errorMessage {
                    SwiftUI.Section {
                        Text(error).foregroundStyle(.red)
                    }
                }
            }
            .themedForm()
            .navigationTitle("New Piece")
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
                try await dataProvider.createPiece(
                    workId: work.id,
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
