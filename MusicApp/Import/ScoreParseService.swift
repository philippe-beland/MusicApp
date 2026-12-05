import Foundation

/// Metadata returned by the hosted Python service (`services/api/server.py`).
struct ScoreParseResult: Decodable {
    struct Part: Decodable {
        let name: String
        let musicxmlPartId: String
        let staffCount: Int
        let orderIndex: Int
    }
    struct Section: Decodable {
        let label: String
        let sectionType: String?
        let startMeasure: Int?
        let endMeasure: Int?
        let orderIndex: Int
    }

    let sourceType: String
    let title: String?
    let pieceNumber: Int?
    let composer: String?
    let lyricist: String?
    let librettist: String?
    let copyright: String?
    let keySignature: String?
    let timeSignature: String?
    let tempoBpm: Double?
    let durationMs: Int?
    /// Returned by the service but not persisted yet (the Python pipeline didn't either).
    let parts: [Part]
    let sections: [Section]

    var contentMetadata: FileContentMetadata {
        FileContentMetadata(
            title: title,
            pieceNumber: pieceNumber,
            composer: composer,
            librettist: librettist,
            copyright: copyright,
            keySignature: keySignature,
            timeSignature: timeSignature,
            tempoBPM: tempoBpm,
            durationMS: durationMs
        )
    }
}

/// Client for the parse-only service that handles MusicXML, MuseScore and MIDI.
enum ScoreParseService {
    private struct ErrorBody: Decodable { let detail: String? }

    static func parse(_ fileURL: URL) async throws -> ScoreParseResult {
        guard let base = URL(string: Secrets.parseServiceURL.rawValue),
              base.host != nil, !base.host!.contains("example.com") else {
            throw ImportError.parseServiceUnavailable("set parseServiceURL in Secrets.swift")
        }

        let boundary = "Boundary-\(UUID().uuidString)"
        var request = URLRequest(url: base.appendingPathComponent("parse"))
        request.httpMethod = "POST"
        request.timeoutInterval = 180  // MuseScore conversion can be slow on a cold host
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let apiKey = Secrets.parseServiceKey.rawValue
        if !apiKey.isEmpty { request.setValue(apiKey, forHTTPHeaderField: "X-API-Key") }

        // Stream the multipart body from a temp file so large scores aren't duplicated in memory.
        let bodyURL = FileManager.default.temporaryDirectory.appendingPathComponent("parse-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: bodyURL) }
        try writeMultipartBody(to: bodyURL, fileURL: fileURL, boundary: boundary)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.upload(for: request, fromFile: bodyURL)
        } catch {
            throw ImportError.parseServiceUnavailable(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw ImportError.parseServiceUnavailable("no response")
        }
        guard (200..<300).contains(http.statusCode) else {
            let detail = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.detail
                ?? "HTTP \(http.statusCode)"
            throw http.statusCode >= 500 && http.statusCode != 501
                ? ImportError.parseServiceUnavailable(detail)
                : ImportError.parseFailed(detail)
        }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do {
            return try decoder.decode(ScoreParseResult.self, from: data)
        } catch {
            throw ImportError.parseFailed("unexpected response (\(error.localizedDescription))")
        }
    }

    private static func writeMultipartBody(to bodyURL: URL, fileURL: URL, boundary: String) throws {
        FileManager.default.createFile(atPath: bodyURL.path, contents: nil)
        let out = try FileHandle(forWritingTo: bodyURL)
        defer { try? out.close() }

        // The service only looks at the extension, so keep the name ASCII-safe in the header.
        let safeName = BunnyStorage.sanitize(fileURL.lastPathComponent).replacingOccurrences(of: "\"", with: "")
        try out.write(contentsOf: Data((
            "--\(boundary)\r\n" +
            "Content-Disposition: form-data; name=\"file\"; filename=\"\(safeName)\"\r\n" +
            "Content-Type: application/octet-stream\r\n\r\n"
        ).utf8))

        let input = try FileHandle(forReadingFrom: fileURL)
        defer { try? input.close() }
        while let chunk = try input.read(upToCount: 1 << 20), !chunk.isEmpty {
            try out.write(contentsOf: chunk)
        }
        try out.write(contentsOf: Data("\r\n--\(boundary)--\r\n".utf8))
    }
}
