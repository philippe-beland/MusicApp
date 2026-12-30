import SwiftUI

/// Existing library names the review form can offer in its pickers.
struct ImportSuggestions {
    var artists: [String] = []
    var works: [String] = []
    var pieces: [String] = []
}

/// Status colors that sit well on the warm palette.
enum ImportPalette {
    static let success = Color(light: Color(oklch: 0.52, 0.14, 150), dark: Color(oklch: 0.74, 0.15, 150))
    static let failure = Color(light: Color(oklch: 0.52, 0.19, 27), dark: Color(oklch: 0.72, 0.15, 27))
    static let warning = Color(light: Color(oklch: 0.55, 0.13, 70), dark: Color(oklch: 0.78, 0.13, 75))
}

extension SourceType {
    var symbol: String {
        switch self {
        case .audio: "waveform"
        case .pdfScore: "doc.richtext"
        case .musicxml: "music.note.list"
        case .musescore: "music.quarternote.3"
        case .midi: "pianokeys"
        case .guitarPro: "guitars"
        case .video: "film"
        case .artwork: "photo"
        }
    }
}

// MARK: - Review form

/// One piece and all of its files before import: the files, where the piece goes, and its details.
/// All fields are editable; those pre-filled from the files are marked.
struct ImportReviewView: View {
    @Binding var draft: ImportDraft
    let match: ImportMatch
    let suggestions: ImportSuggestions
    let genreOptions: [DataProvider.GenreOption]
    let editable: Bool
    let onAddFile: () -> Void
    let onRemoveFile: (UUID) -> Void

    @State private var picking: Pick?

    private enum Pick: String, Identifiable {
        case artist, work, piece
        var id: String { rawValue }
    }

    /// Still to be reviewed: has something importable and isn't done yet.
    private var isReviewing: Bool { draft.hasImportableFile && !draft.isFinished }

    /// A piece that already exists (files added from its own page) keeps its identity.
    private var showsIdentity: Bool { isReviewing && draft.lock == nil }
    private var showsDetails: Bool { isReviewing && !draft.isArtworkOnly }

    var body: some View {
        VStack(spacing: 14) {
            statusBanner
            header
            filesCard

            if showsIdentity { identityCard }
            if showsDetails { detailsCard }
        }
        .animation(.snappy(duration: 0.25), value: draft.isInspecting)
        .animation(.snappy(duration: 0.25), value: draft.files.count)
        .animation(.snappy(duration: 0.25), value: match.piece?.id)
        // A work with a single edition: preselect it, so adding to an album doesn't create a second one.
        .onChange(of: match.work?.id, initial: true) {
            guard showsIdentity, let editions = match.work?.editions, editions.count == 1,
                  let only = editions.first else { return }
            draft.editionType = only.editionType
            draft.editionSubtitle = only.subtitle ?? ""
        }
        .sheet(item: $picking) { pick in
            switch pick {
            case .artist:
                NamePickerSheet(title: "Artist", names: suggestions.artists) { draft.artist = $0 }
            case .work:
                NamePickerSheet(title: "Work", names: suggestions.works) { draft.work = $0 }
            case .piece:
                NamePickerSheet(title: "Piece", names: suggestions.pieces) { draft.title = $0 }
            }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 14) {
            artworkThumb
            VStack(alignment: .leading, spacing: 6) {
                Text(draft.isArtworkOnly ? (draft.work.trimmedOrNil ?? "Artwork") : (draft.title.trimmedOrNil ?? "Untitled piece"))
                    .font(.serif(20, .bold))
                    .foregroundStyle(Theme.primaryText)
                    .lineLimit(2)
                if let subtitle = [draft.artist.trimmedOrNil, draft.work.trimmedOrNil].compactMap({ $0 }).joined(separator: " · ").trimmedOrNil {
                    Text(subtitle)
                        .font(.sans(13))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
                HStack(spacing: 6) {
                    if !draft.files.isEmpty {
                        PillTag(text: "\(draft.files.count) FILE\(draft.files.count == 1 ? "" : "S")")
                    }
                    if let ms = draft.details.durationMS { PillTag(text: Self.duration(ms)) }
                    if draft.isInspecting {
                        HStack(spacing: 5) {
                            ProgressView().controlSize(.mini)
                            Text("Reading…").font(.sans(12)).foregroundStyle(Theme.secondaryText)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(cornerRadius: 18)
    }

    @ViewBuilder private var artworkThumb: some View {
        if let art = draft.artwork, let image = ImageDecoding.cgImage(from: art.data, maxPixelSize: 300) {
            Image(cgImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 68, height: 68)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.border, lineWidth: 1) }
        } else {
            HueArtwork(
                hue: Theme.stableHue(for: draft.artist.isEmpty ? draft.title : draft.artist),
                size: 68, cornerRadius: 12,
                systemImage: draft.files.first?.sourceType?.symbol ?? "music.note"
            )
        }
    }

    private static func duration(_ ms: Int) -> String {
        let seconds = ms / 1000
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    // MARK: Status

    @ViewBuilder private var statusBanner: some View {
        if draft.isFinished {
            banner("Imported \(draft.files.filter(\.isFinished).count) file\(draft.files.count == 1 ? "" : "s").",
                   icon: "checkmark.circle.fill", color: ImportPalette.success)
        } else if !draft.files.isEmpty && !draft.hasImportableFile {
            banner("None of these files can be imported yet.", icon: "slash.circle", color: Theme.tertiaryText)
        } else if draft.hasFailure && !draft.isImporting {
            banner("Some files didn't import. Check the list below and try again.",
                   icon: "exclamationmark.triangle.fill", color: ImportPalette.failure)
        }
    }

    private func banner(_ text: String, icon: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(color)
            Text(text)
                .font(.sans(14, .medium))
                .foregroundStyle(Theme.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(color.opacity(0.35), lineWidth: 1) }
    }

    // MARK: Files

    private var filesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            cardHeader("Files", subtitle: draft.files.isEmpty
                       ? "Choose the files to add to this piece."
                       : draft.files.count > 1
                       ? "These all go on the same piece."
                       : "Add more files, like another instrument's score, to put them on the same piece.")

            VStack(spacing: 10) {
                ForEach($draft.files) { $file in
                    ImportFileRow(
                        file: $file,
                        editable: editable,
                        onRemove: { onRemoveFile(file.id) }
                    )
                }
            }

            if !draft.isFinished {
                Button(action: onAddFile) {
                    Label(draft.files.isEmpty ? "Choose Files" : "Add File to This Piece", systemImage: "plus")
                        .font(.sans(14, .semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Theme.editBorder, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                        }
                }
                .buttonStyle(.plain)
                .disabled(!editable)
            }
        }
        .padding(16)
        .cardSurface(cornerRadius: 18)
    }

    // MARK: Identity

    private var identityCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            cardHeader(
                "Where it goes",
                subtitle: draft.isArtworkOnly ? "Becomes the cover for this work." : "Pick an existing entry or type a new one."
            )

            ReviewField(
                label: "Artist", text: $draft.artist,
                badge: badge(exists: match.artist != nil, hasText: draft.artist.trimmedOrNil != nil),
                onPick: suggestions.artists.isEmpty ? nil : { picking = .artist }
            )
            ReviewField(
                label: "Work", text: $draft.work,
                badge: badge(exists: match.work != nil, hasText: draft.work.trimmedOrNil != nil),
                onPick: suggestions.works.isEmpty ? nil : { picking = .work }
            )
            if !draft.isArtworkOnly {
                EditionMenuField(
                    type: $draft.editionType,
                    badge: draft.work.trimmedOrNil == nil ? nil : (match.edition != nil ? .existing : .new)
                )
                ReviewField(
                    label: "Edition subtitle", text: $draft.editionSubtitle,
                    placeholder: "Optional, e.g. 2021 Intrada 3CD"
                )
                ReviewField(
                    label: "Piece", text: $draft.title,
                    badge: badge(exists: match.piece != nil, hasText: draft.title.trimmedOrNil != nil),
                    onPick: suggestions.pieces.isEmpty ? nil : { picking = .piece }
                )
            }
        }
        .disabled(!editable)
        .padding(16)
        .cardSurface(cornerRadius: 18)
    }

    private func badge(exists: Bool, hasText: Bool) -> MatchBadge.Kind? {
        hasText ? (exists ? .existing : .new) : nil
    }

    // MARK: Details

    private var detailsCard: some View {
        let d = draft.details
        let p = draft.prefill
        return VStack(alignment: .leading, spacing: 12) {
            cardHeader("Details", subtitle: draft.lock == nil
                       ? "Pre-filled from the files. Everything is editable."
                       : "What the new files add is marked ✨ and fills the blanks. Existing values are kept unless you change them.")

            if let ms = d.durationMS { durationRow(ms, fromFile: p.durationMS != nil) }

            ReviewField(label: "Composer", text: $draft.details.composer, isPrefilled: d.composer.isPrefilled(p.composer))
            ReviewField(label: "Librettist", text: $draft.details.librettist, isPrefilled: d.librettist.isPrefilled(p.librettist))

            pair(
                ReviewField(label: "Key", text: $draft.details.keySignature, placeholder: "C major",
                            isPrefilled: d.keySignature.isPrefilled(p.keySignature)),
                ReviewField(label: "Time", text: $draft.details.timeSignature, placeholder: "4/4",
                            isPrefilled: d.timeSignature.isPrefilled(p.timeSignature))
            )
            pair(
                ReviewField(label: "Tempo (BPM)", text: $draft.details.tempo, keyboard: .decimalPad,
                            isPrefilled: d.tempo.isPrefilled(p.tempo)),
                ReviewField(label: "Piece #", text: $draft.details.pieceNumber, keyboard: .numberPad,
                            isPrefilled: d.pieceNumber.isPrefilled(p.pieceNumber))
            )

            GenreMenuField(
                options: genreOptions,
                selection: $draft.details.genreId,
                isPrefilled: d.genreId != nil && d.genreId == p.genreId
            )

            ReviewField(label: "ISRC", text: $draft.details.isrc, isPrefilled: d.isrc.isPrefilled(p.isrc))
            ReviewField(label: "Copyright", text: $draft.details.copyright, isPrefilled: d.copyright.isPrefilled(p.copyright))

            if match.piece != nil && draft.lock == nil { overwriteRow }
        }
        .disabled(!editable)
        .padding(16)
        .cardSurface(cornerRadius: 18)
    }

    /// Length is measured from the audio, so it is shown but can't be edited.
    private func durationRow(_ ms: Int, fromFile: Bool) -> some View {
        HStack(spacing: 8) {
            Text("DURATION")
                .font(.mono(10, .medium))
                .foregroundStyle(Theme.secondaryText)
            if fromFile {
                Image(systemName: "sparkles")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.accent)
                    .accessibilityLabel("From file")
            }
            Spacer(minLength: 0)
            Text(Self.duration(ms))
                .font(.mono(15, .medium))
                .foregroundStyle(Theme.primaryText)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .background(Theme.cardFill.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func pair(_ a: ReviewField, _ b: ReviewField) -> some View {
        HStack(alignment: .top, spacing: 10) {
            a.frame(maxWidth: .infinity)
            b.frame(maxWidth: .infinity)
        }
    }

    private var overwriteRow: some View {
        Toggle(isOn: $draft.overwriteExisting) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Replace existing values")
                    .font(.sans(15, .semibold))
                    .foregroundStyle(Theme.primaryText)
                Text("This piece is already in your library. By default only its empty fields are filled.")
                    .font(.sans(13))
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .tint(Theme.accent)
        .padding(14)
        .background(Theme.accentTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func cardHeader(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.serif(20, .bold)).foregroundStyle(Theme.primaryText)
            Text(subtitle).font(.sans(13)).foregroundStyle(Theme.secondaryText)
        }
        .padding(.bottom, 2)
    }
}

private extension String {
    /// True when the field still holds exactly what the file said.
    func isPrefilled(_ original: String) -> Bool { !trimmed.isEmpty && self == original }
}

// MARK: - File row

/// One file of the piece: its type, name, status and (for scores and audio) which instrument it is for.
private struct ImportFileRow: View {
    @Binding var file: ImportFile
    let editable: Bool
    let onRemove: () -> Void

    private var canEditInstrument: Bool {
        file.isImportable && !file.isFinished && !file.belongsToWork
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: file.sourceType?.symbol ?? "doc")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 38, height: 38)
                .background(Theme.accentTint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(file.fileName)
                        .font(.sans(14, .semibold))
                        .foregroundStyle(Theme.primaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let type = file.sourceType { PillTag(text: type.importLabel.uppercased()) }
                }

                if canEditInstrument {
                    HStack(spacing: 6) {
                        Image(systemName: "guitars").font(.system(size: 11)).foregroundStyle(Theme.tertiaryText)
                        TextField("Instrument (optional)", text: Binding(
                            get: { file.instrumentName ?? "" },
                            set: { file.instrumentName = $0.isEmpty ? nil : $0 }
                        ))
                        .font(.sans(14))
                        .foregroundStyle(Theme.primaryText)
                        .disabled(!editable)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .editSurface(cornerRadius: 9)
                } else if let instrument = file.instrumentName, !instrument.isEmpty, !file.belongsToWork {
                    Label(instrument, systemImage: "guitars")
                        .font(.sans(13))
                        .foregroundStyle(Theme.secondaryText)
                }

                statusLine
            }

            Spacer(minLength: 0)

            if !file.isFinished && file.status != .importing {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(Theme.tertiaryText)
                }
                .buttonStyle(.plain)
                .disabled(!editable)
                .accessibilityLabel("Remove \(file.fileName)")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder private var statusLine: some View {
        switch file.status {
        case .ready:
            if file.isInspecting {
                HStack(spacing: 6) { ProgressView().controlSize(.mini); Text("Reading file…") }
                    .font(.sans(12)).foregroundStyle(Theme.secondaryText)
            } else if let note = file.inspectNote {
                Label("Couldn't read details: \(note)", systemImage: "info.circle.fill")
                    .font(.sans(12)).foregroundStyle(ImportPalette.warning)
            }
        case .importing:
            HStack(spacing: 6) { ProgressView().controlSize(.mini); Text("Importing…") }
                .font(.sans(12)).foregroundStyle(Theme.secondaryText)
        case .done(let message):
            Label(message, systemImage: "checkmark.circle.fill")
                .font(.sans(12)).foregroundStyle(ImportPalette.success)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.sans(12)).foregroundStyle(ImportPalette.failure)
        case .unsupported(let message):
            Label(message, systemImage: "slash.circle")
                .font(.sans(12)).foregroundStyle(Theme.tertiaryText)
        }
    }
}

// MARK: - Components

/// "In library" / "New" tag shown beside a field's label.
struct MatchBadge: View {
    enum Kind { case existing, new }
    let kind: Kind

    var body: some View {
        Label(kind == .existing ? "In library" : "New",
              systemImage: kind == .existing ? "checkmark.circle.fill" : "plus.circle.fill")
            .font(.mono(10, .semibold))
            .foregroundStyle(kind == .existing ? ImportPalette.success : Theme.accent)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background((kind == .existing ? ImportPalette.success : Theme.accent).opacity(0.12), in: Capsule())
    }
}

/// A labelled text field on the edit surface, with optional match badge,
/// "From file" marker and a button to pick an existing value.
struct ReviewField: View {
    let label: String
    @Binding var text: String
    var placeholder = ""
    var keyboard: KeyboardKind = .default
    var isPrefilled = false
    var badge: MatchBadge.Kind?
    var onPick: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(label.uppercased())
                    .font(.mono(10, .medium))
                    .foregroundStyle(Theme.secondaryText)
                if isPrefilled {
                    Image(systemName: "sparkles")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.accent)
                        .accessibilityLabel("From file")
                }
                Spacer(minLength: 0)
                if let badge { MatchBadge(kind: badge) }
            }
            HStack(spacing: 8) {
                TextField(placeholder.isEmpty ? label : placeholder, text: $text)
                    .font(.sans(16))
                    .foregroundStyle(Theme.primaryText)
                    .inputKeyboard(keyboard)
                if let onPick {
                    Button(action: onPick) {
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 28, height: 28)
                            .background(Theme.accentTint, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Choose existing \(label.lowercased())")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .editSurface(cornerRadius: 12)
    }
}

/// Genre picker over the app's genre tree, styled like the text fields.
/// Menu for which release of the work the files belong to (album, complete cues, …).
struct EditionMenuField: View {
    @Binding var type: EditionType
    var badge: MatchBadge.Kind?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text("EDITION")
                    .font(.mono(10, .medium))
                    .foregroundStyle(Theme.secondaryText)
                Spacer(minLength: 0)
                if let badge { MatchBadge(kind: badge) }
            }
            Menu {
                ForEach(EditionType.allCases, id: \.self) { option in
                    Button { type = option } label: {
                        if option == type { Label(option.displayName, systemImage: "checkmark") } else { Text(option.displayName) }
                    }
                }
            } label: {
                HStack {
                    Text(type.displayName)
                        .font(.sans(16))
                        .foregroundStyle(Theme.primaryText)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                }
            }
        }
    }
}

struct GenreMenuField: View {
    let options: [DataProvider.GenreOption]
    @Binding var selection: UUID?
    var isPrefilled = false

    private var selectedLabel: String? { options.first { $0.id == selection }?.label }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text("GENRE")
                    .font(.mono(10, .medium))
                    .foregroundStyle(Theme.secondaryText)
                if isPrefilled {
                    Image(systemName: "sparkles")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.accent)
                        .accessibilityLabel("From file")
                }
            }
            Menu {
                Button { selection = nil } label: {
                    if selection == nil { Label("None", systemImage: "checkmark") } else { Text("None") }
                }
                ForEach(options) { option in
                    Button { selection = option.id } label: {
                        if option.id == selection { Label(option.label, systemImage: "checkmark") } else { Text(option.label) }
                    }
                }
            } label: {
                HStack {
                    Text(selectedLabel ?? "Choose a genre")
                        .font(.sans(16))
                        .foregroundStyle(selectedLabel == nil ? Theme.tertiaryText : Theme.primaryText)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .editSurface(cornerRadius: 12)
    }
}

/// Searchable list of existing names; choosing one fills the field it came from.
struct NamePickerSheet: View {
    let title: String
    let names: [String]
    let onSelect: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var filtered: [String] {
        guard let q = query.trimmedOrNil else { return names }
        return names.filter { $0.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        NavigationStack {
            List(filtered, id: \.self) { name in
                Button {
                    onSelect(name)
                    dismiss()
                } label: {
                    Text(name)
                        .font(.sans(16))
                        .foregroundStyle(Theme.primaryText)
                }
            }
            .themedForm()
            .searchable(text: $query, placement: .drawer)
            .overlay {
                if filtered.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .navigationTitle(title)
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
