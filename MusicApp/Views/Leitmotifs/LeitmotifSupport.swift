import SwiftUI

extension MusicalPattern {
    /// Stable colour per leitmotif, so a motif looks the same everywhere it appears.
    var tint: Color {
        Color(hue: Theme.stableHue(for: name) / 360, saturation: 0.55, brightness: 0.85)
    }
}

extension WorkType {
    /// Works whose pieces get a Leitmotifs section: screen music, opera, and `.other` (unknown).
    var supportsLeitmotifs: Bool {
        switch self {
        case .soundtrack, .opera, .other: true
        case .album, .multiMovement, .singleMovement: false
        }
    }
}

/// "m:ss" times for tagged statements, and parsing of what the user types back.
enum LeitmotifTime {
    static func format(_ ms: Int) -> String {
        let seconds = ms / 1000
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    /// "1:42", "1:02:03" or plain seconds ("95", "95.5"); nil when blank or unreadable.
    static func parse(_ text: String) -> Int? {
        let parts = text.trimmed.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty }) else { return nil }
        var total = 0.0
        for part in parts {
            guard let value = Double(part.replacingOccurrences(of: ",", with: ".")), value >= 0 else { return nil }
            total = total * 60 + value
        }
        return Int((total * 1000).rounded())
    }

    /// "1:42" or "1:42 – 2:10".
    static func range(start: Int?, end: Int?) -> String? {
        guard let start else { return nil }
        return format(start) + (end.map { " – " + format($0) } ?? "")
    }
}

/// "bass_line" -> "Bass line", for catalog values the app has no display name for.
func humanized(_ raw: String) -> String {
    let spaced = raw.replacingOccurrences(of: "_", with: " ")
    return spaced.prefix(1).uppercased() + spaced.dropFirst()
}

/// A leitmotif's name as a coloured capsule.
struct LeitmotifChip: View {
    let leitmotif: MusicalPattern
    var count: Int? = nil

    var body: some View {
        HStack(spacing: 4) {
            Text(leitmotif.name)
            if let count, count > 1 { Text("×\(count)").font(.mono(10)) }
        }
        .font(.sans(12, .semibold))
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .foregroundStyle(leitmotif.tint)
        .background(leitmotif.tint.opacity(0.16), in: Capsule())
    }
}

/// Small grey capsule for key, variation and similar facts.
struct FactChip: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.mono(10, .medium))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .foregroundStyle(Theme.secondaryText)
            .background(Theme.cardFill, in: Capsule())
    }
}

/// One tagged statement: leitmotif, time, key, variation, context. Shared by the piece page
/// (where it is editable) and the leitmotif page (where it also names the piece).
struct OccurrenceRow: View {
    let occurrence: PieceLeitmotif
    let leitmotif: MusicalPattern?
    var showsName = true
    var onSeek: ((Int) -> Void)? = nil

    private var chips: [String] {
        var result: [String] = []
        if let key = occurrence.keySignature?.trimmedOrNil { result.append(key) }
        if let mode = occurrence.modalFlavor?.trimmedOrNil { result.append(mode) }
        if let type = occurrence.transformationType { result.append(humanized(type.rawValue)) }
        if let label = occurrence.variationLabel?.trimmedOrNil { result.append(label) }
        if let role = occurrence.role { result.append(role.displayName) }
        if occurrence.isFirstStatement { result.append("First statement") }
        return result
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 2)
                .fill(leitmotif?.tint ?? Theme.divider)
                .frame(width: 4)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    if showsName {
                        Text(leitmotif?.name ?? "Unknown leitmotif")
                            .font(.serif(15, .semibold))
                            .foregroundStyle(Theme.primaryText)
                    }
                    Spacer(minLength: 8)
                    timeLabel
                }

                if !chips.isEmpty {
                    // Wraps onto several lines on narrow screens.
                    FlowChips(items: chips)
                }
                if let context = occurrence.dramaticContext?.trimmedOrNil {
                    Text(context)
                        .font(.sans(13))
                        .foregroundStyle(Theme.secondaryText)
                }
                if let instrumentation = occurrence.instrumentation?.trimmedOrNil {
                    Label(instrumentation, systemImage: "music.quarternote.3")
                        .font(.sans(12))
                        .foregroundStyle(Theme.tertiaryText)
                }
                if let notes = occurrence.notes?.trimmedOrNil {
                    Text(notes)
                        .font(.sans(12))
                        .foregroundStyle(Theme.tertiaryText)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(cornerRadius: 10)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var timeLabel: some View {
        if let text = LeitmotifTime.range(start: occurrence.startTimeMs, end: occurrence.endTimeMs) {
            if let onSeek, let start = occurrence.startTimeMs {
                Button { onSeek(start) } label: {
                    Label(text, systemImage: "play.circle")
                        .font(.mono(11))
                        .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
            } else {
                Text(text).font(.mono(11)).foregroundStyle(Theme.secondaryText)
            }
        } else if let start = occurrence.startMeasure {
            Text("m. \(start)" + (occurrence.endMeasure.map { "–\($0)" } ?? ""))
                .font(.mono(11))
                .foregroundStyle(Theme.secondaryText)
        }
    }
}

/// Chips laid out left to right, wrapping to the next line.
private struct FlowChips: View {
    let items: [String]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 70), spacing: 6, alignment: .leading)],
                  alignment: .leading, spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { FactChip(text: $0.element) }
        }
    }
}
