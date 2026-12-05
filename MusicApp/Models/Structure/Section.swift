import Foundation

enum SectionType: String, Codable, CaseIterable {
    case intro
    case verse
    case preChorus = "pre_chorus"
    case chorus
    case bridge
    case solo
    case outro
    case interlude
    case exposition
    case development
    case recapitulation
    case coda
    case theme
    case variation
    case scene
    case transition
    case other

    var displayName: String {
        switch self {
        case .preChorus: return "Pre-Chorus"
        default:
            return rawValue.capitalized
        }
    }

    /// Section types relevant to a given genre. Shared types (intro, outro, etc.) appear in all.
    static func types(for genre: Genre) -> [SectionType] {
        let shared: [SectionType] = [.intro, .outro, .interlude, .transition, .solo, .other]

        switch genre {
        case .classical:
            return [.exposition, .development, .recapitulation, .coda, .theme, .variation, .scene] + shared
        case .filmScore:
            return [.theme, .variation, .scene, .coda] + shared
        case .jazz:
            return [.theme, .chorus, .verse, .bridge, .coda] + shared
        case .rock, .pop, .electronic:
            return [.verse, .preChorus, .chorus, .bridge] + shared
        case .other:
            return allCases
        }
    }
}

struct Section: Identifiable, Hashable, Codable {
    let id: UUID
    var pieceId: UUID?
    var parentSectionId: UUID?

    var label: String?
    var sectionType: SectionType

    var startMeasure: Int?
    var endMeasure: Int?
    var startTimeMs: Int?
    var endTimeMs: Int?

    var keyContext: String?
    var timeSignature: String?
    var tempoBPM: Double?

    var orderIndex: Int?
    var notes: String?

    /// Not a column — built from `parentSectionId` when the library is assembled.
    var children: [Section] = []

    enum CodingKeys: String, CodingKey {
        case id
        case pieceId = "piece_id"
        case parentSectionId = "parent_section_id"
        case label
        case sectionType = "section_type"
        case startMeasure = "start_measure"
        case endMeasure = "end_measure"
        case startTimeMs = "start_time_ms"
        case endTimeMs = "end_time_ms"
        case keyContext = "key_context"
        case timeSignature = "time_signature"
        case tempoBPM = "tempo_bpm"
        case orderIndex = "order_index"
        case notes
    }
}

extension Section {
    /// Decodes a `section` row; an unknown or missing `section_type` becomes `.other`.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(UUID.self, forKey: .id),
            pieceId: try c.decodeIfPresent(UUID.self, forKey: .pieceId),
            parentSectionId: try c.decodeIfPresent(UUID.self, forKey: .parentSectionId),
            label: try c.decodeIfPresent(String.self, forKey: .label),
            sectionType: try c.decodeIfPresent(String.self, forKey: .sectionType)
                .flatMap(SectionType.init(rawValue:)) ?? .other,
            startMeasure: try c.decodeIfPresent(Int.self, forKey: .startMeasure),
            endMeasure: try c.decodeIfPresent(Int.self, forKey: .endMeasure),
            startTimeMs: try c.decodeIfPresent(Int.self, forKey: .startTimeMs),
            endTimeMs: try c.decodeIfPresent(Int.self, forKey: .endTimeMs),
            keyContext: try c.decodeIfPresent(String.self, forKey: .keyContext),
            timeSignature: try c.decodeIfPresent(String.self, forKey: .timeSignature),
            tempoBPM: try c.decodeIfPresent(Double.self, forKey: .tempoBPM),
            orderIndex: try c.decodeIfPresent(Int.self, forKey: .orderIndex),
            notes: try c.decodeIfPresent(String.self, forKey: .notes)
        )
    }
}
