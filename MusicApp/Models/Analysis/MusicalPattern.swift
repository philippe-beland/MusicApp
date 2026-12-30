import Foundation

/// The canonical abstract form of a recurring pattern.
/// Cross-piece, cross-work, cross-artist (e.g. "Enter Sandman main riff", "Fate motif").
enum PatternType: String, Codable, CaseIterable {
    case riff
    case motif
    case leitmotiv
    case theme
    case melody
    case accompaniment
    case ostinato
    case bassLine = "bass_line"
    case harmonicProgression = "harmonic_progression"
    case rhythmicPattern = "rhythmic_pattern"
    case other
}

struct MusicalPattern: Identifiable, Hashable, Codable {
    let id: UUID
    var name: String
    var patternType: PatternType?
    var description: String?

    /// Historical first appearance, only if not yet in the library.
    /// e.g. "First appears in Wagner's Ring Cycle (1876)".
    /// If nil, first appearance is deduced from `PartSection` records.
    var firstAppearanceNotes: String?

    var createdAt: Date?

    // Leitmotif fields (only meaningful when `patternType == .leitmotiv`).

    /// The universe that owns this leitmotif; nil for patterns outside any universe.
    var universeId: UUID?
    /// What the motif stands for: a character, place or idea ("Darth Vader", "The Shire").
    var associatedWith: String?
    /// Key of the reference statement ("G minor").
    var canonicalKey: String?
}
