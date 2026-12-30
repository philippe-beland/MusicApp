import Foundation

enum BunnyFolder: String {
    case artwork, audio, scores
}

/// Uploads files to Bunny.net Storage and returns their public CDN URL.
/// Port of Python `storage/upload.py`; credentials come from `Secrets`.
enum BunnyStorage {
    /// Replaces accents and whitespace to produce a safe filename.
    static func sanitize(_ name: String) -> String {
        let folded = name.folding(options: .diacriticInsensitive, locale: nil)
        let ascii = String(folded.unicodeScalars.filter(\.isASCII))
        return ascii.replacingOccurrences(of: " ", with: "_")
    }

    /// Deterministic storage path: re-importing the same file maps to the same URL.
    static func storagePath(fileName: String, ownerId: UUID, folder: BunnyFolder, artistName: String?) -> String {
        let prefix = artistName.map { "\(sanitize($0))_" } ?? ""
        return "\(folder.rawValue)/\(prefix)\(ownerId.uuidString)_\(sanitize(fileName))"
    }

    static func publicURL(for storagePath: String) -> URL? {
        var c = URLComponents()
        c.scheme = "https"
        c.host = Secrets.bunnyCDNHostname.rawValue
        c.path = "/" + storagePath
        return c.url
    }

    /// Uploads `fileURL` and returns its CDN URL.
    static func upload(
        fileURL: URL,
        fileName: String? = nil,
        ownerId: UUID,
        folder: BunnyFolder,
        artistName: String? = nil
    ) async throws -> URL {
        let path = storagePath(
            fileName: fileName ?? fileURL.lastPathComponent,
            ownerId: ownerId, folder: folder, artistName: artistName
        )

        var c = URLComponents()
        c.scheme = "https"
        c.host = Secrets.bunnyStorageHostname.rawValue
        c.path = "/\(Secrets.bunnyStorageZone.rawValue)/\(path)"
        guard let uploadURL = c.url, let cdnURL = publicURL(for: path) else {
            throw ImportError.uploadFailed("invalid Bunny configuration")
        }

        var request = URLRequest(url: uploadURL)
        request.httpMethod = "PUT"
        request.timeoutInterval = 600
        request.setValue(Secrets.bunnyStorageAPIKey.rawValue, forHTTPHeaderField: "AccessKey")
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")

        let (data, response) = try await URLSession.shared.upload(for: request, fromFile: fileURL)
        guard let http = response as? HTTPURLResponse else {
            throw ImportError.uploadFailed("no response")
        }
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw ImportError.uploadFailed("HTTP \(http.statusCode) \(body)")
        }
        return cdnURL
    }

    /// Deletes the file behind a CDN URL from storage. A file that is already gone counts as success,
    /// and URLs that don't point at our CDN are left alone (they aren't ours to delete).
    /// The CDN may keep serving a cached copy for a while afterwards.
    static func delete(cdnURL: URL) async throws {
        guard cdnURL.host == Secrets.bunnyCDNHostname.rawValue else { return }

        var c = URLComponents()
        c.scheme = "https"
        c.host = Secrets.bunnyStorageHostname.rawValue
        c.path = "/\(Secrets.bunnyStorageZone.rawValue)\(cdnURL.path)"
        guard let deleteURL = c.url else {
            throw ImportError.uploadFailed("invalid Bunny configuration")
        }

        var request = URLRequest(url: deleteURL)
        request.httpMethod = "DELETE"
        request.setValue(Secrets.bunnyStorageAPIKey.rawValue, forHTTPHeaderField: "AccessKey")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ImportError.uploadFailed("no response")
        }
        guard (200..<300).contains(http.statusCode) || http.statusCode == 404 else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw ImportError.uploadFailed("HTTP \(http.statusCode) \(body)")
        }
    }
}
