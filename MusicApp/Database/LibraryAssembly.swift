import Foundation

/// A row of the `genre` tree. Pieces store a `genre_id` that may point at a subgenre;
/// the root of its chain is what maps onto the app's `Genre` enum.
struct GenreRow: Codable, Sendable, Hashable, Identifiable {
    let id: UUID
    let name: String
    let slug: String?
    let parent_id: UUID?
}

/// Walks a genre id up to its root and returns (root category enum, specific name).
func resolveGenre(_ id: UUID?, in dict: [UUID: GenreRow]) -> (Genre?, String?) {
    guard let id, var row = dict[id] else { return (nil, nil) }
    let specificName = row.name
    while let parentId = row.parent_id, let parent = dict[parentId] {
        row = parent
    }
    let root = row.slug.flatMap { Genre(slug: $0) } ?? .other
    return (root, specificName)
}

/// Groups sections by piece and builds each piece's parent/child tree,
/// returning the top-level sections per piece, ordered by `orderIndex`.
func buildSectionTrees(from sections: [Section]) -> [UUID: [Section]] {
    let byPiece = Dictionary(grouping: sections, by: { $0.pieceId })
    var result: [UUID: [Section]] = [:]

    for (pieceId, pieceSections) in byPiece {
        guard let pieceId else { continue }
        let byParent = Dictionary(grouping: pieceSections, by: { $0.parentSectionId })

        func buildChildren(parentId: UUID?) -> [Section] {
            (byParent[parentId] ?? [])
                .sorted { ($0.orderIndex ?? 0) < ($1.orderIndex ?? 0) }
                .map { section in
                    var node = section
                    node.children = buildChildren(parentId: section.id)
                    return node
                }
        }

        result[pieceId] = buildChildren(parentId: nil)
    }
    return result
}

/// Joins the flat tables into works that carry their artists and pieces,
/// and pieces that carry their files, section tree, credits and resolved genre.
func assembleWorks(
    works: [Work],
    pieces: [Piece],
    files: [File],
    sections: [Section],
    workArtists: [WorkArtist],
    credits: [Credit],
    genres: [GenreRow]
) -> [Work] {
    let genresById = Dictionary(uniqueKeysWithValues: genres.map { ($0.id, $0) })
    let filesByPiece = Dictionary(grouping: files, by: { $0.pieceId })
    let creditsByPiece = Dictionary(grouping: credits, by: { $0.pieceId })
    let sectionsByPiece = buildSectionTrees(from: sections)
    let piecesByWork = Dictionary(grouping: pieces, by: { $0.workId })
    let artistsByWork = Dictionary(grouping: workArtists, by: { $0.workId })

    return works.map { work in
        var work = work

        work.pieces = (piecesByWork[work.id] ?? [])
            .sorted { ($0.pieceNumber ?? 0) < ($1.pieceNumber ?? 0) }
            .map { piece in
                var piece = piece
                let files = filesByPiece[piece.id] ?? []
                let sections = sectionsByPiece[piece.id] ?? []
                let credits = (creditsByPiece[piece.id] ?? []).sorted { $0.orderIndex < $1.orderIndex }
                let (genre, genreName) = resolveGenre(piece.genreId, in: genresById)

                piece.files = files.isEmpty ? nil : files
                piece.sections = sections.isEmpty ? nil : sections
                piece.credits = credits.isEmpty ? nil : credits
                piece.genre = genre
                piece.genreName = genreName
                return piece
            }

        work.artists = (artistsByWork[work.id] ?? []).sorted { $0.orderIndex < $1.orderIndex }
        return work
    }
}
