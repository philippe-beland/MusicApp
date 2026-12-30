import SwiftUI

/// The dominant colour of a cover, as hue / saturation / brightness in 0...1.
struct CoverColor: Codable, Equatable {
    var hue: Double
    var saturation: Double
    var brightness: Double
}

/// Finds a cover's dominant colour once and remembers it (in memory and on disk, keyed by the
/// cover's address), so screens can tint themselves without re-reading the image.
@MainActor
final class CoverColorCache {
    static let shared = CoverColorCache()

    private static let defaultsKey = "coverColors.v1"
    private var colors: [String: CoverColor]
    private var inFlight: [String: Task<CoverColor?, Never>] = [:]

    private init() {
        colors = UserDefaults.standard.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode([String: CoverColor].self, from: $0) } ?? [:]
    }

    func color(for url: URL) async -> CoverColor? {
        let key = url.absoluteString
        if let hit = colors[key] { return hit }
        if let running = inFlight[key] { return await running.value }

        let task = Task<CoverColor?, Never> { await Self.extract(from: url) }
        inFlight[key] = task
        let result = await task.value
        inFlight[key] = nil
        if let result {
            colors[key] = result
            UserDefaults.standard.set(try? JSONEncoder().encode(colors), forKey: Self.defaultsKey)
        }
        return result
    }

    /// Shrinks the cover to a tiny bitmap and averages it, weighting vivid, bright pixels so a
    /// mostly dark or grey cover still yields its accent colour. Greyscale covers come back with
    /// zero saturation.
    nonisolated private static func extract(from url: URL) async -> CoverColor? {
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let image = ImageDecoding.cgImage(from: data) else { return nil }

        let size = 24
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: size, height: size, bitsPerComponent: 8,
                bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
            return true
        }
        guard drawn else { return nil }

        var (r, g, b, total) = (0.0, 0.0, 0.0, 0.0)
        var (plainR, plainG, plainB) = (0.0, 0.0, 0.0)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let (pr, pg, pb) = (Double(pixels[i]) / 255, Double(pixels[i + 1]) / 255, Double(pixels[i + 2]) / 255)
            plainR += pr; plainG += pg; plainB += pb
            let top = max(pr, pg, pb), bottom = min(pr, pg, pb)
            let saturation = top == 0 ? 0 : (top - bottom) / top
            let weight = top < 0.12 ? 0 : saturation * saturation * top
            r += pr * weight; g += pg * weight; b += pb * weight; total += weight
        }

        let count = Double(size * size)
        if total > 0.5 {
            let (hue, saturation, brightness) = hsb(red: r / total, green: g / total, blue: b / total)
            return CoverColor(hue: hue, saturation: saturation, brightness: brightness)
        }
        // Greyscale cover: keep only how light it is.
        let (_, _, brightness) = hsb(red: plainR / count, green: plainG / count, blue: plainB / count)
        return CoverColor(hue: 0, saturation: 0, brightness: brightness)
    }

    /// RGB (0...1) to hue / saturation / brightness (0...1).
    nonisolated private static func hsb(red: Double, green: Double, blue: Double) -> (Double, Double, Double) {
        let top = max(red, green, blue), bottom = min(red, green, blue)
        let delta = top - bottom
        let saturation = top == 0 ? 0 : delta / top
        guard delta > 0 else { return (0, saturation, top) }
        var hue: Double
        switch top {
        case red: hue = ((green - blue) / delta).truncatingRemainder(dividingBy: 6)
        case green: hue = (blue - red) / delta + 2
        default: hue = (red - green) / delta + 4
        }
        hue /= 6
        if hue < 0 { hue += 1 }
        return (hue, saturation, top)
    }
}

private struct ArtworkWash: ViewModifier {
    let url: URL?
    let key: String?
    @State private var cover: CoverColor?
    @State private var finished = false

    /// The wash colour: from the cover when it has loaded, else from the work's title so a work
    /// without artwork still gets a stable colour. While a cover is loading there is no wash, so
    /// the screen never flashes the wrong hue.
    private var tint: Color? {
        if let cover {
            guard cover.saturation > 0.06 else {
                return Color(light: Color(white: 0.9), dark: Color(white: 0.24))
            }
            return Color(
                light: Color(hue: cover.hue, saturation: min(cover.saturation, 0.32), brightness: 0.93),
                dark: Color(hue: cover.hue, saturation: min(cover.saturation * 0.9, 0.55), brightness: 0.36)
            )
        }
        guard url == nil || finished, let key else { return nil }
        let hue = Theme.stableHue(for: key)
        return Color(light: Color(oklch: 0.90, 0.05, hue), dark: Color(oklch: 0.32, 0.07, hue))
    }

    func body(content: Content) -> some View {
        content
            .background {
                ZStack(alignment: .top) {
                    Theme.background
                    if let tint {
                        LinearGradient(colors: [tint, tint.opacity(0)], startPoint: .top, endPoint: .bottom)
                            .frame(height: 440)
                            .transition(.opacity)
                    }
                }
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 0.5), value: cover)
            }
            .task(id: url) {
                finished = false
                guard let url else { cover = nil; return }
                cover = await CoverColorCache.shared.color(for: url)
                finished = true
            }
    }
}

extension View {
    /// Page background: the normal background with a soft wash of the cover's main colour fading
    /// out from the top. Pass the cover URL and a stable key (e.g. the work title) for the fallback.
    func artworkWash(url: URL?, key: String?) -> some View {
        modifier(ArtworkWash(url: url, key: key))
    }
}
