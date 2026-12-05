import Foundation

/// Functional role of a chord within its local key.
enum HarmonicFunction: String, Codable, CaseIterable {
    case tonic
    case dominant
    case subdominant
    case predominant
    case secondaryDominant = "secondary_dominant"
    case borrowed
    case chromatic
    case modal
}

/// Harmonic annotation at a precise score position.
/// Independent of instruments — describes the harmony of the moment,
/// so it is linked to a `Section` rather than a `PartSection`.
struct ChordAnnotation: Identifiable, Hashable, Codable {
    let id: UUID

    var sectionId: UUID
    var analysisLayerId: UUID?

    // Exact score position
    var measureNumber: Int
    var beat: Float
    var durationBeats: Float?

    // Chord spelling
    var rootPitch: String?              // 'E', 'F#', 'Bb'
    var chordQuality: String?           // 'minor', 'major', 'dim', 'aug', 'sus4'
    var extensions: [String]?           // ['7', '9', 'b5']
    var inversion: Int = 0              // 0=root, 1=first, 2=second
    var bassNote: String?               // slash chord bass if different from root

    // Functional analysis
    var romanNumeral: String?           // 'i', 'bVII', 'V7/iv'
    var keyContext: String?             // local key at this chord
    var harmonicFunction: HarmonicFunction?
    var modalContext: String?           // 'aeolian', 'mixolydian', 'phrygian'

    var confidence: Float = 1.0
    var notes: String?

    /// Compact symbol for display: roman numeral if present, else root + quality (e.g. "Am").
    var displaySymbol: String {
        if let romanNumeral, !romanNumeral.isEmpty { return romanNumeral }
        if let rootPitch, !rootPitch.isEmpty { return rootPitch + (chordQuality ?? "") }
        return notes ?? "?"
    }
}
