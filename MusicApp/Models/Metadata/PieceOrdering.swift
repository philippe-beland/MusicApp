import Foundation

extension Piece {
    /// Order of pieces inside a work: by track number (unnumbered first, as before),
    /// then by title so equal numbers always come out the same way.
    static func isInWorkOrder(_ a: Piece, _ b: Piece) -> Bool {
        let na = a.pieceNumber ?? 0, nb = b.pieceNumber ?? 0
        if na != nb { return na < nb }
        return a.title.localizedStandardCompare(b.title) == .orderedAscending
    }
}
