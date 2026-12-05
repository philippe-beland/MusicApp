import Foundation

/// Fixed set of soundtrack genres for the Discover section. Defined in code
/// (no database table); raw values match the `genre` text stored in
/// `discover.albums`, so decoding an unrecognized string yields `nil`.
enum SoundtrackGenre: String, CaseIterable, Identifiable, Hashable {
    case musiqueALimage = "Musique à l'image"
    case metal = "Metal"
    case rockProgressif = "Rock progressif"
    case experimental = "Expérimental"
    case classiqueContemporain = "Classique contemporain"
    case quebecois = "Quebecois"

    var id: String { rawValue }
    var displayName: String { rawValue }
}
