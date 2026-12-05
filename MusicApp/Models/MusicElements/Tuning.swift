import Foundation

/// Instrument tuning (`tuning` table), e.g. "Drop D" → D A D G B E.
/// Python only stores `tuning_id` on `SubPart` for now; this model is read-only on the Swift side.
struct Tuning: Identifiable, Hashable, Codable {
    var id: UUID
    var name: String
    var notes: [String]?
    var instrumentId: UUID?
    var description: String?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case notes
        case instrumentId = "instrument_id"
        case description
    }
}
