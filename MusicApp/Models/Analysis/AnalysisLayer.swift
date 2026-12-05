import Foundation

enum LayerType: String, Codable, CaseIterable {
    case human
    case automatic
    case hybrid
}

/// A single layer of analysis for a piece (mirrors Python `AnalysisLayer` and the `analysis_layer` table).
/// Layers stack like Photoshop layers; each owns its own annotations.
struct AnalysisLayer: Identifiable, Hashable, Codable {
    var id: UUID
    var pieceId: UUID

    var label: String?
    var createdBy: String?
    var layerType: LayerType?
    /// The "official" reference layer.
    var isCanonical: Bool = false
    var notes: String?

    enum CodingKeys: String, CodingKey {
        case id
        case pieceId = "piece_id"
        case label
        case createdBy = "created_by"
        case layerType = "layer_type"
        case isCanonical = "is_canonical"
        case notes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        pieceId = try c.decode(UUID.self, forKey: .pieceId)
        label = try c.decodeIfPresent(String.self, forKey: .label)
        createdBy = try c.decodeIfPresent(String.self, forKey: .createdBy)
        layerType = try c.decodeIfPresent(String.self, forKey: .layerType).flatMap(LayerType.init(rawValue:))
        isCanonical = try c.decodeIfPresent(Bool.self, forKey: .isCanonical) ?? false
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
    }
}
