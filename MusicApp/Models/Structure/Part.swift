import Foundation

struct Part: Identifiable, Hashable, Codable {
    let id: UUID

    var pieceId: UUID?
    var name: String?
    var instrument: String?
    var staffCount: Int?
    var musicXMLPartId: String?
    var orderIndex: Int?

    /// Column header label: explicit name, else the instrument name, else a fallback.
    var displayName: String {
        if let name, !name.isEmpty { return name }
        if let instrument, !instrument.isEmpty { return instrument }
        return "Part"
    }
}
