import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Prepares a picked image for upload: web-sized JPEG, so a 20 MB scan doesn't end up on the CDN.
enum ArtworkProcessor {
    /// Longest side of the stored picture, in pixels.
    static let maxDimension: CGFloat = 1200

    /// Decodes any image format and returns a JPEG no larger than `maxDimension`.
    /// With `square`, the picture is center-cropped first (artist photos).
    /// Returns nil when the data isn't an image.
    static func jpegData(from data: Data, square: Bool) async -> Data? {
        await Task.detached(priority: .userInitiated) { () -> Data? in
            // Decoding applies the image's orientation.
            guard let image = ImageDecoding.cgImage(from: data) else { return nil }
            let width = CGFloat(image.width)
            let height = CGFloat(image.height)
            guard width > 0, height > 0 else { return nil }

            let drawRect: CGRect
            let canvas: CGSize
            if square {
                let side = min(width, height)
                let target = min(side, maxDimension)
                let factor = target / side
                canvas = CGSize(width: target, height: target)
                drawRect = CGRect(
                    x: -(width - side) / 2 * factor, y: -(height - side) / 2 * factor,
                    width: width * factor, height: height * factor
                )
            } else {
                let factor = min(1, maxDimension / max(width, height))
                canvas = CGSize(width: (width * factor).rounded(), height: (height * factor).rounded())
                drawRect = CGRect(origin: .zero, size: canvas)
            }

            guard let context = CGContext(
                data: nil, width: Int(canvas.width), height: Int(canvas.height), bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue   // opaque, as JPEG has no alpha
            ) else { return nil }

            // Transparent PNGs would turn black as JPEG, so paint white underneath.
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(origin: .zero, size: canvas))
            context.interpolationQuality = .high
            context.draw(image, in: drawRect)

            guard let output = context.makeImage() else { return nil }
            let encoded = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(
                encoded, UTType.jpeg.identifier as CFString, 1, nil
            ) else { return nil }
            CGImageDestinationAddImage(
                destination, output, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary
            )
            guard CGImageDestinationFinalize(destination) else { return nil }
            return encoded as Data
        }.value
    }
}
