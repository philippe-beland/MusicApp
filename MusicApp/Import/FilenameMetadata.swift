import Foundation

/// Identity inferred from a file's name and folders. Port of Python `get_metadata_from_filepath`.
///
/// Expected layout: `<Artist>/<[N-]Work>/<[NN - ]Title[ - Instrument]>.ext`
struct FilenameMetadata {
    var artistName: String
    var workTitle: String
    var title: String
    var pieceNumber: Int?
    var instrumentName: String?

    init(url: URL) {
        let stem = url.deletingPathExtension().lastPathComponent
        let parts = stem.components(separatedBy: " - ")
        let words = stem.split(separator: " ")

        let number: Int? = (words.count > 1) ? Int(words[0]) : nil
        var title = parts.count > 1 ? parts[1] : stem
        if number != nil {
            let stripped = title
                .replacingOccurrences(of: #"^\d+\s*[-.]?\s*"#, with: "", options: .regularExpression)
                .trimmed
            title = stripped.isEmpty ? title : stripped
        }

        let workFolder = url.deletingLastPathComponent().lastPathComponent
        let workParts = workFolder.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let workTitle = workParts.count > 1 ? String(workParts[1]).trimmed : workFolder

        self.title = title
        self.pieceNumber = number
        self.instrumentName = parts.count > 2 ? parts[2] : nil
        self.artistName = url.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
        self.workTitle = workTitle
    }
}
