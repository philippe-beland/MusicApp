import SwiftUI

/// Fixed set of appreciation ratings for the Discover section — how the user
/// tracks their opinion of an album. Defined in code (no database table); raw
/// values match the `appreciation` text stored in `discover.albums`, and a null
/// column means the album hasn't been listened to yet ("to listen").
enum SoundtrackAppreciation: String, CaseIterable, Identifiable, Hashable {
    case interessant = "Intéressant"
    case ok = "Ok"
    case ininteressant = "Inintéressant"
    case notApplicable = "Not applicable"

    var id: String { rawValue }
    var displayName: String { rawValue }

    /// Colors mirror the Notion board: green / amber / red / grey.
    var color: Color {
        switch self {
        case .interessant: Color(oklch: 0.62, 0.15, 150)
        case .ok: Color(oklch: 0.72, 0.14, 80)
        case .ininteressant: Color(oklch: 0.58, 0.18, 25)
        case .notApplicable: Color(oklch: 0.60, 0.0, 0)
        }
    }
}
