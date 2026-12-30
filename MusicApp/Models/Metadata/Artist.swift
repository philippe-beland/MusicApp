import Foundation

enum ArtistType: String, Codable, CaseIterable {
    case person
    case ensemble
    case alias
}

/// Mirrors the Python `Artist` model and the `artist` table.
struct Artist: Identifiable, Hashable, Codable {
    var id: UUID

    // External IDs
    var mbid: String?
    var spotifyId: String?
    var qobuzId: String?

    /// Natural-order display name ("Ludwig van Beethoven").
    var name: String
    /// People only: separate parts used for sorting. Nil for ensembles/aliases.
    var givenName: String?
    var familyName: String?
    var type: ArtistType
    var country: String?
    var birthDate: Date?
    var deathDate: Date?
    var members: [String]
    var notes: String?
    /// Photo on the CDN (`artist.image_url`); nil shows the initials avatar.
    var imageURL: URL?

    enum CodingKeys: String, CodingKey {
        case id, mbid
        case spotifyId = "spotify_id"
        case qobuzId = "qobuz_id"
        case name, type, country
        case givenName = "given_name"
        case familyName = "family_name"
        case birthDate = "birth_date"
        case deathDate = "death_date"
        case members, notes
        case imageURL = "image_url"
    }

    init(
        id: UUID,
        mbid: String? = nil,
        spotifyId: String? = nil,
        qobuzId: String? = nil,
        name: String,
        givenName: String? = nil,
        familyName: String? = nil,
        type: ArtistType = .person,
        country: String? = nil,
        birthDate: Date? = nil,
        deathDate: Date? = nil,
        members: [String] = [],
        notes: String? = nil,
        imageURL: URL? = nil
    ) {
        self.id = id
        self.mbid = mbid
        self.spotifyId = spotifyId
        self.qobuzId = qobuzId
        self.name = name
        self.givenName = givenName
        self.familyName = familyName
        self.type = type
        self.country = country
        self.birthDate = birthDate
        self.deathDate = deathDate
        self.members = members
        self.notes = notes
        self.imageURL = imageURL
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        mbid = try c.decodeIfPresent(String.self, forKey: .mbid)
        spotifyId = try c.decodeIfPresent(String.self, forKey: .spotifyId)
        qobuzId = try c.decodeIfPresent(String.self, forKey: .qobuzId)
        name = try c.decode(String.self, forKey: .name)
        givenName = try c.decodeIfPresent(String.self, forKey: .givenName)
        familyName = try c.decodeIfPresent(String.self, forKey: .familyName)
        type = try c.decodeIfPresent(String.self, forKey: .type).flatMap(ArtistType.init(rawValue:)) ?? .person
        country = try c.decodeIfPresent(String.self, forKey: .country)
        birthDate = DBDate.parse(try c.decodeIfPresent(String.self, forKey: .birthDate))
        deathDate = DBDate.parse(try c.decodeIfPresent(String.self, forKey: .deathDate))
        members = try c.decodeIfPresent([String].self, forKey: .members) ?? []
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        imageURL = try c.decodeIfPresent(String.self, forKey: .imageURL).flatMap { URL(string: $0) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(mbid, forKey: .mbid)
        try c.encodeIfPresent(spotifyId, forKey: .spotifyId)
        try c.encodeIfPresent(qobuzId, forKey: .qobuzId)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(givenName, forKey: .givenName)
        try c.encodeIfPresent(familyName, forKey: .familyName)
        try c.encode(type, forKey: .type)
        try c.encodeIfPresent(country, forKey: .country)
        try c.encodeIfPresent(DBDate.string(birthDate), forKey: .birthDate)
        try c.encodeIfPresent(DBDate.string(deathDate), forKey: .deathDate)
        try c.encode(members, forKey: .members)
        try c.encodeIfPresent(notes, forKey: .notes)
        try c.encodeIfPresent(imageURL?.absoluteString, forKey: .imageURL)
    }

    /// Placeholder used when a work has no linked artist.
    static let unknown = Artist(id: UUID(), name: "Unknown Artist")

    // MARK: - Name helpers

    /// Family name used for sorting and the A–Z index. People use the stored
    /// family name, else a heuristic split of `name`; ensembles use `name`.
    var sortFamily: String {
        if let family = familyName?.trimmed, !family.isEmpty { return family }
        if type == .person, let parts = ArtistNameParser.parse(name) { return parts.family }
        return name
    }

    /// Key for alphabetical sorting: "Beethoven Ludwig van".
    var sortKey: String {
        guard type == .person else { return name }
        let given = givenName?.trimmed ?? ArtistNameParser.parse(name)?.given ?? ""
        return given.isEmpty ? sortFamily : "\(sortFamily) \(given)"
    }

    /// Avatar initials: first letters of first and last name for people.
    var initials: String {
        guard type == .person else { return String(name.prefix(1)).uppercased() }
        let given = givenName?.trimmed ?? ArtistNameParser.parse(name)?.given ?? ""
        let family = sortFamily
        let letters = [given.first, family.first].compactMap { $0 }
        return String(letters).uppercased()
    }

    /// True when `input` names this artist in any order ("Last, First", "First Last").
    func matches(_ input: String) -> Bool {
        let wanted = ArtistNameParser.variants(of: input)
        return !wanted.isDisjoint(with: ArtistNameParser.variants(of: name, given: givenName, family: familyName))
    }
}

/// Splits and compares person names written in either order.
enum ArtistNameParser {
    private static let suffixes: Set<String> = ["jr", "jr.", "sr", "sr.", "ii", "iii", "iv"]

    /// Parses "Last, First" or "First Last" into parts; nil for a single word.
    static func parse(_ raw: String) -> (given: String, family: String)? {
        let text = raw.trimmed
        if let comma = text.firstIndex(of: ",") {
            let family = String(text[..<comma]).trimmed
            let given = String(text[text.index(after: comma)...]).trimmed
            if !family.isEmpty, !given.isEmpty { return (given, family) }
        }
        var words = text.split(separator: " ").map(String.init)
        guard words.count > 1 else { return nil }
        var tail: [String] = []
        // Keep "Jr."/"III" with the family name.
        while words.count > 1, suffixes.contains(words[words.count - 1].lowercased()) {
            tail.insert(words.removeLast(), at: 0)
        }
        guard words.count > 1 else { return nil }
        // Particles ("van", "de") stay with the given name, as in "Beethoven, Ludwig van",
        // so the family name is what the library files the person under.
        let family = words.removeLast()
        return (words.joined(separator: " "), ([family] + tail).joined(separator: " "))
    }

    /// "Ludwig van Beethoven" from parts.
    static func natural(given: String, family: String) -> String {
        [given.trimmed, family.trimmed].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Normalized spellings a name can take; two names match when these sets overlap.
    static func variants(of name: String, given: String? = nil, family: String? = nil) -> Set<String> {
        var result: Set<String> = [normalize(name)]
        if let given = given?.trimmed, let family = family?.trimmed, !given.isEmpty, !family.isEmpty {
            result.insert(normalize(natural(given: given, family: family)))
            result.insert(normalize("\(family), \(given)"))
        } else if name.contains(","), let parts = parse(name) {
            result.insert(normalize(natural(given: parts.given, family: parts.family)))
        }
        return result
    }

    private static func normalize(_ text: String) -> String {
        text.trimmed.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
