import Foundation

/// How a work behaves in the app (which fields and screens it gets), not what the music is.
/// The musical kind lives in `WorkForm`.
enum WorkType: String, CaseIterable, Codable {
    case album
    case multiMovement = "multi_movement"
    case singleMovement = "single_movement"
    case soundtrack
    case opera
    case other

    var displayName: String {
        switch self {
        case .album: "Album"
        case .multiMovement: "Multi-movement"
        case .singleMovement: "Single movement"
        case .soundtrack: "Soundtrack"
        case .opera: "Opera"
        case .other: "Other"
        }
    }
}

/// Musical form of a classical work (optional, independent of `WorkType`).
enum WorkForm: String, CaseIterable, Codable {
    case symphony
    case concerto
    case sonata
    case suite
    case chamber
    case tonePoem = "tone_poem"
    case overture
    case prelude
    case etude
    case variations
    case fugue
    case mass
    case songCycle = "song_cycle"
    case ballet
    case other

    var displayName: String {
        switch self {
        case .symphony: "Symphony"
        case .concerto: "Concerto"
        case .sonata: "Sonata"
        case .suite: "Suite"
        case .chamber: "Chamber work"
        case .tonePoem: "Tone poem"
        case .overture: "Overture"
        case .prelude: "Prelude"
        case .etude: "Étude"
        case .variations: "Variations"
        case .fugue: "Fugue"
        case .mass: "Mass / Requiem"
        case .songCycle: "Song cycle"
        case .ballet: "Ballet"
        case .other: "Other"
        }
    }
}

struct Work: Identifiable, Hashable, Codable {
    let id: UUID

    // External IDs
    var mbid: String?
    var spotifyId: String?
    var qobuzId: String?

    /// Artists linked via `work_artist` (composer, performer, …).
    var artists: [WorkArtist] = []

    // Metadata
    var title: String
    var workType: WorkType
    /// The raw `work_type` column. `workType` collapses NULL and codes unknown to the app to `.other`.
    var storedWorkType: String?
    /// Musical form (symphony, tone poem, …); nil when not set.
    var form: WorkForm?
    var country: String?
    var releaseDate: Date?
    var artworkURL: URL?
    
    // Classical Metadata
    var opus: String?
    var premiereDate: Date?
    var premiereLocation: String?
    /// Scholar catalogue: 'BWV 1007', 'K. 550', 'D. 960'.
    var catalogueNumber: String?
    
    // Film Metadata
    var filmTitle: String?
    var director: String?
    var awards: [String]
    
    // Additional Metadata
    var label: String?
    var producer: String?
    var recordingStudio: String?
    
    var notes: String?

    /// The universe this work belongs to (`work.universe_id`); its pieces inherit it.
    var universeId: UUID?

    /// Not columns — attached from `work_artist` and `piece` when the library is assembled.
    var pieces: [Piece] = []
    /// Releases of this work (`work_edition`), attached at assembly; always at least one.
    var editions: [WorkEdition] = []

    /// Pieces of one edition, in work order.
    func pieces(in editionId: UUID) -> [Piece] {
        pieces.filter { $0.editionId == editionId }
    }

    /// Artwork shown for an edition: its own when set, else the work's.
    func artworkURL(for edition: WorkEdition?) -> URL? {
        edition?.artworkURL ?? artworkURL
    }

    /// Primary artist for display: the composer if present, else the first credited artist.
    /// Genre is no longer stored on the work — it's derived from the work's pieces.
    var artist: Artist {
        (artists.first(where: { $0.role == .composer }) ?? artists.first)?.artist ?? .unknown
    }

    /// Derived genre: the (root) genre of the work's first genre-tagged piece.
    var genre: Genre {
        pieces.compactMap(\.genre).first ?? .other
    }

    /// `work_type` to send on update: nil (leave the column alone) unless `workType` was changed
    /// from what the stored value decodes to, so saving other fields never overwrites a NULL or
    /// not-yet-known type with `other`.
    var workTypeUpdate: String? {
        let decoded = storedWorkType.flatMap(WorkType.init(rawValue:)) ?? .other
        return workType == decoded ? nil : workType.rawValue
    }

    enum CodingKeys: String, CodingKey {
        case id, mbid
        case spotifyId = "spotify_id"
        case qobuzId = "qobuz_id"
        case title
        case workType = "work_type"
        case form
        case country
        case releaseDate = "release_date"
        case artworkURL = "artwork_url"
        case opus
        case premiereDate = "premiere_date"
        case premiereLocation = "premiere_location"
        case catalogueNumber = "catalogue_number"
        case filmTitle = "film_title"
        case director, awards, label, producer
        case recordingStudio = "recording_studio"
        case notes
        case universeId = "universe_id"
    }
}

extension Work {
    /// Decodes a `work` row. Dates are Postgres `DATE` strings; an unknown `work_type` becomes `.other`.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(UUID.self, forKey: .id),
            mbid: try c.decodeIfPresent(String.self, forKey: .mbid),
            spotifyId: try c.decodeIfPresent(String.self, forKey: .spotifyId),
            qobuzId: try c.decodeIfPresent(String.self, forKey: .qobuzId),
            title: try c.decode(String.self, forKey: .title),
            workType: try c.decodeIfPresent(String.self, forKey: .workType)
                .flatMap(WorkType.init(rawValue:)) ?? .other,
            storedWorkType: try c.decodeIfPresent(String.self, forKey: .workType),
            form: try c.decodeIfPresent(String.self, forKey: .form).flatMap(WorkForm.init(rawValue:)),
            country: try c.decodeIfPresent(String.self, forKey: .country),
            releaseDate: DBDate.parse(try c.decodeIfPresent(String.self, forKey: .releaseDate)),
            artworkURL: try c.decodeIfPresent(String.self, forKey: .artworkURL).flatMap { URL(string: $0) },
            opus: try c.decodeIfPresent(String.self, forKey: .opus),
            premiereDate: DBDate.parse(try c.decodeIfPresent(String.self, forKey: .premiereDate)),
            premiereLocation: try c.decodeIfPresent(String.self, forKey: .premiereLocation),
            catalogueNumber: try c.decodeIfPresent(String.self, forKey: .catalogueNumber),
            filmTitle: try c.decodeIfPresent(String.self, forKey: .filmTitle),
            director: try c.decodeIfPresent(String.self, forKey: .director),
            awards: try c.decodeIfPresent([String].self, forKey: .awards) ?? [],
            label: try c.decodeIfPresent(String.self, forKey: .label),
            producer: try c.decodeIfPresent(String.self, forKey: .producer),
            recordingStudio: try c.decodeIfPresent(String.self, forKey: .recordingStudio),
            notes: try c.decodeIfPresent(String.self, forKey: .notes),
            universeId: try c.decodeIfPresent(UUID.self, forKey: .universeId)
        )
    }

    /// Mirrors Python `Work.to_db()`: relations (`artists`, `pieces`) are never written.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(mbid, forKey: .mbid)
        try c.encodeIfPresent(spotifyId, forKey: .spotifyId)
        try c.encodeIfPresent(qobuzId, forKey: .qobuzId)
        try c.encode(title, forKey: .title)
        try c.encode(workType, forKey: .workType)
        try c.encodeIfPresent(form, forKey: .form)
        try c.encodeIfPresent(country, forKey: .country)
        try c.encodeIfPresent(DBDate.string(releaseDate), forKey: .releaseDate)
        try c.encodeIfPresent(artworkURL?.absoluteString, forKey: .artworkURL)
        try c.encodeIfPresent(opus, forKey: .opus)
        try c.encodeIfPresent(DBDate.string(premiereDate), forKey: .premiereDate)
        try c.encodeIfPresent(premiereLocation, forKey: .premiereLocation)
        try c.encodeIfPresent(catalogueNumber, forKey: .catalogueNumber)
        try c.encodeIfPresent(filmTitle, forKey: .filmTitle)
        try c.encodeIfPresent(director, forKey: .director)
        try c.encode(awards, forKey: .awards)
        try c.encodeIfPresent(label, forKey: .label)
        try c.encodeIfPresent(producer, forKey: .producer)
        try c.encodeIfPresent(recordingStudio, forKey: .recordingStudio)
        try c.encodeIfPresent(notes, forKey: .notes)
        try c.encodeIfPresent(universeId, forKey: .universeId)
    }
}
