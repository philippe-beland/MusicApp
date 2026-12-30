import SwiftUI
import ImageIO

/// Image decoding on top of ImageIO, so the same code runs on iOS and macOS without UIKit/AppKit.
enum ImageDecoding {
    /// Decodes any image format, applying the image's EXIF orientation.
    /// - Parameter maxPixelSize: Longest side to decode at; `nil` keeps the full size.
    static func cgImage(from data: Data, maxPixelSize: Int? = nil) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        var longestSide = maxPixelSize ?? 0
        if maxPixelSize == nil {
            guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
            longestSide = max(width, height)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,   // applies the orientation
            kCGImageSourceThumbnailMaxPixelSize: longestSide
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

extension Image {
    /// A SwiftUI image from decoded pixels (1 pixel = 1 point).
    init(cgImage: CGImage) {
        self.init(decorative: cgImage, scale: 1)
    }
}

extension View {
    /// A full-screen cover on iOS; a large sheet on macOS, which has no full-screen cover.
    func fullScreenCoverOrSheet<Content: View>(
        isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        #if os(iOS)
        fullScreenCover(isPresented: isPresented, content: content)
        #else
        sheet(isPresented: isPresented) { content().frame(minWidth: 900, minHeight: 700) }
        #endif
    }
}

// MARK: - iOS-only input and navigation modifiers

/// Keyboard layouts for text fields. Only iOS has on-screen keyboards, so macOS ignores them.
enum KeyboardKind {
    case `default`, numberPad, decimalPad, emailAddress, url

    #if os(iOS)
    var uiKeyboardType: UIKeyboardType {
        switch self {
        case .default: .default
        case .numberPad: .numberPad
        case .decimalPad: .decimalPad
        case .emailAddress: .emailAddress
        case .url: .URL
        }
    }
    #endif
}

extension View {
    /// `keyboardType` on iOS; no-op on macOS.
    func inputKeyboard(_ kind: KeyboardKind) -> some View {
        #if os(iOS)
        keyboardType(kind.uiKeyboardType)
        #else
        self
        #endif
    }

    /// Turns off automatic capitalization on iOS; no-op on macOS.
    func neverAutocapitalize() -> some View {
        #if os(iOS)
        textInputAutocapitalization(.never)
        #else
        self
        #endif
    }

    /// Hides the navigation bar on iOS; macOS keeps its window toolbar.
    func hidesNavigationBar() -> some View {
        #if os(iOS)
        toolbar(.hidden, for: .navigationBar)
        #else
        self
        #endif
    }
}

extension ToolbarItemPlacement {
    /// The bottom bar on iOS; the default placement on macOS, which has no bottom bar.
    static var bottomBarOrAutomatic: ToolbarItemPlacement {
        #if os(iOS)
        .bottomBar
        #else
        .automatic
        #endif
    }
}

extension SearchFieldPlacement {
    /// The search field under the navigation bar on iOS; in the toolbar on macOS.
    static var drawer: SearchFieldPlacement {
        #if os(iOS)
        .navigationBarDrawer(displayMode: .always)
        #else
        .toolbar
        #endif
    }
}

/// The few clipboard operations SwiftUI has no API for.
enum Clipboard {
    static func copy(_ string: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = string
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
        #endif
    }

    /// Whatever is on the clipboard, as item providers (images, files, ...).
    static var itemProviders: [NSItemProvider] {
        #if canImport(UIKit)
        UIPasteboard.general.itemProviders
        #else
        (NSPasteboard.general.readObjects(forClasses: [NSItemProvider.self]) as? [NSItemProvider]) ?? []
        #endif
    }
}
