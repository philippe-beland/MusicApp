//
//  Theme.swift
//  MusicApp
//
//  Design system for the "Bibliothèque Musicale" handoff: OKLCH-accurate color
//  tokens, typography helpers, per-entity hue tinting, and small reusable views.
//
//  The handoff is a light, near-white design. These tokens are intentionally
//  fixed (light-only) to match it faithfully rather than adapting to dark mode.
//

import SwiftUI

// MARK: - OKLCH → sRGB

extension Color {
    /// Create a `Color` from OKLCH components (as used throughout the design handoff).
    /// - Parameters:
    ///   - l: Perceptual lightness, `0...1`.
    ///   - c: Chroma, typically `0...0.4`.
    ///   - h: Hue angle in degrees.
    ///   - opacity: Alpha, `0...1`.
    ///
    /// Uses Björn Ottosson's OKLab→linear-sRGB matrix, then applies the sRGB
    /// transfer function so the result matches CSS `oklch()` output.
    init(oklch l: Double, _ c: Double, _ h: Double, opacity: Double = 1) {
        let hRad = h * .pi / 180
        let a = c * cos(hRad)
        let b = c * sin(hRad)

        // OKLab → LMS (cube of the intermediate terms)
        let l_ = l + 0.3963377774 * a + 0.2158037573 * b
        let m_ = l - 0.1055613458 * a - 0.0638541728 * b
        let s_ = l - 0.0894841775 * a - 1.2914855480 * b
        let lc = l_ * l_ * l_
        let mc = m_ * m_ * m_
        let sc = s_ * s_ * s_

        // LMS → linear sRGB
        let r = 4.0767416621 * lc - 3.3077115913 * mc + 0.2309699292 * sc
        let g = -1.2684380046 * lc + 2.6097574011 * mc - 0.3413193965 * sc
        let bl = -0.0041960863 * lc - 0.7034186147 * mc + 1.7076147010 * sc

        func encode(_ x: Double) -> Double {
            let v = min(max(x, 0), 1)
            return v >= 0.0031308 ? 1.055 * pow(v, 1 / 2.4) - 0.055 : 12.92 * v
        }

        self.init(.sRGB, red: encode(r), green: encode(g), blue: encode(bl), opacity: opacity)
    }
}

extension Color {
    /// A color that follows the system appearance: `light` in light mode, `dark` in dark mode.
    init(light: Color, dark: Color) {
        // SwiftUI has no dynamic light/dark Color initializer, so go through the platform color.
        #if canImport(UIKit)
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light) })
        #else
        self.init(nsColor: NSColor(name: nil) {
            $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(dark) : NSColor(light)
        })
        #endif
    }
}

// MARK: - Design tokens

/// Central palette + hue helpers for the redesign. Reference these instead of
/// hardcoding colors so screens stay consistent with the handoff.
enum Theme {
    // Surfaces & text.
    // Readability model: a grouped screen background with raised card surfaces
    // (hairline-bordered), so text always sits on the highest-contrast surface.
    // `cardFill` is used only for small chips, pills, and inset fields — never
    // behind paragraphs of text. Every token has a light and a dark value.
    // Warm neutrals: a faint amber hue (about 60–80°) keeps greys from feeling cold or flat.
    static let background = Color(light: Color(oklch: 0.955, 0.012, 80), dark: Color(oklch: 0.175, 0.014, 55))
    static let surface = Color(light: Color(oklch: 0.985, 0.006, 80), dark: Color(oklch: 0.225, 0.016, 55))
    static let cardFill = Color(light: Color(oklch: 0.915, 0.014, 80), dark: Color(oklch: 0.285, 0.018, 55))
    static let cardFillPressed = Color(light: Color(oklch: 0.885, 0.016, 80), dark: Color(oklch: 0.325, 0.02, 55))
    static let primaryText = Color(light: Color(oklch: 0.22, 0.01, 60), dark: Color(oklch: 0.95, 0.01, 80))
    static let secondaryText = Color(light: Color(oklch: 0.41, 0.012, 60), dark: Color(oklch: 0.77, 0.014, 75))
    static let tertiaryText = Color(light: Color(oklch: 0.52, 0.012, 60), dark: Color(oklch: 0.63, 0.014, 70))
    static let divider = Color(light: Color(oklch: 0.85, 0.012, 75), dark: Color(oklch: 0.34, 0.016, 55))
    static let border = Color(light: Color(oklch: 0.89, 0.012, 75), dark: Color(oklch: 0.31, 0.016, 55))

    // Accent (links, active states, transport controls) — a clear, saturated
    // blue. Light mode keeps lightness at 0.48 so small text still has strong
    // contrast on white; dark mode uses a lighter blue for the same reason.
    static let accent = Color(light: Color(oklch: 0.48, 0.17, 257), dark: Color(oklch: 0.72, 0.14, 257))
    static let accentPressed = Color(light: Color(oklch: 0.40, 0.17, 257), dark: Color(oklch: 0.80, 0.12, 257))
    static let accentOn = Color(light: Color(oklch: 0.97, 0.01, 257), dark: Color(oklch: 0.20, 0.02, 257)) // text on accent fills
    /// Tint used behind the now-playing row / active states.
    static let accentTint = Color(light: Color(oklch: 0.48, 0.17, 257, opacity: 0.12),
                                  dark: Color(oklch: 0.72, 0.14, 257, opacity: 0.20))

    // MARK: Per-entity hue tinting

    /// Solid tint at a given OKLCH hue angle (genre swatches, small badges).
    static func entityColor(hue: Double, opacity: Double = 1) -> Color {
        Color(oklch: 0.50, 0.1, hue, opacity: opacity)
    }

    /// Two-stop gradient for entity artwork / avatars at a given hue angle.
    static func entityGradient(hue: Double) -> LinearGradient {
        LinearGradient(
            colors: [Color(oklch: 0.55, 0.09, hue), Color(oklch: 0.38, 0.09, hue + 10)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// A stable hue angle (0..<360) derived from an arbitrary string (entity
    /// name or id), so each artist/work keeps a consistent color across screens.
    static func stableHue(for string: String) -> Double {
        let hash = string.unicodeScalars.reduce(UInt64(5381)) { ($0 &* 33) &+ UInt64($1.value) }
        return Double(hash % 360)
    }

    /// Fixed hue per genre, matching the handoff's per-category tinting.
    static func hue(for genre: Genre) -> Double {
        switch genre {
        case .classical: 300   // purple
        case .filmScore: 40    // terracotta
        case .jazz: 250        // blue
        case .rock: 20         // red-brown
        case .pop: 350         // pink
        case .electronic: 200  // cyan
        case .other: 160       // teal-green
        }
    }
}

// MARK: - Typography

extension Font {
    /// Design used for large titles (20pt and up). Set to `.default` for the plain system font everywhere.
    private static let titleDesign: Font.Design = .serif

    /// Themed fonts are built on the system text styles, so every screen follows Dynamic Type.
    /// Call sites pass a reference point size, which picks a style; nothing renders below `.footnote`
    /// (13pt), because the old 9–12pt labels were too small to read comfortably.
    private static func textStyle(for size: CGFloat) -> Font.TextStyle {
        switch size {
        case ..<13: .footnote
        case ..<15: .subheadline
        case ..<17: .callout
        case ..<19: .body
        case ..<22: .title3
        case ..<25: .title2
        case ..<32: .title
        default: .largeTitle
        }
    }

    /// Titles and entity names. Large sizes use the title design; smaller ones fall back to the
    /// regular system font at a semibold weight, which reads better than a small serif.
    static func serif(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        if size >= 20 {
            return .system(textStyle(for: size), design: titleDesign, weight: weight)
        }
        return .system(textStyle(for: size), design: .default, weight: weight == .bold ? .semibold : weight)
    }

    /// Body copy and UI labels.
    static func sans(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(textStyle(for: size), design: .default, weight: weight)
    }

    /// Counts, durations and timestamps: the regular font with fixed-width digits, so numbers line up.
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(textStyle(for: size), design: .default, weight: weight).monospacedDigit()
    }
}

// MARK: - Reusable views

/// Small light-gray pill tag (work type / opus chips in the handoff).
struct PillTag: View {
    let text: String
    var color: Color = Theme.secondaryText
    var background: Color = Theme.cardFill

    var body: some View {
        Text(text)
            .font(.mono(11, .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(background, in: Capsule())
    }
}

/// Rounded-rect gradient artwork tinted by a hue, with an optional real image
/// (AsyncImage) layered on top. Mirrors the handoff's placeholder artwork.
struct HueArtwork: View {
    var hue: Double
    var size: CGFloat
    var cornerRadius: CGFloat = 10
    var imageURL: URL? = nil
    var systemImage: String? = nil

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Theme.entityGradient(hue: hue))
            .overlay {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: size * 0.28))
                        .foregroundStyle(.white.opacity(0.35))
                }
            }
            .overlay {
                if let imageURL {
                    AsyncImage(url: imageURL) { phase in
                        if case .success(let image) = phase {
                            image.resizable().aspectRatio(contentMode: .fill)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                }
            }
            .frame(width: size, height: size)
    }
}

/// Circular gradient avatar with serif-bold initials (artist header/rows).
struct HueAvatar: View {
    var hue: Double
    var initials: String
    var size: CGFloat
    /// A photo shown over the initials once it has loaded.
    var imageURL: URL? = nil

    var body: some View {
        Circle()
            .fill(Theme.entityGradient(hue: hue))
            .overlay {
                Text(initials)
                    .font(.serif(size * 0.4, .bold))
                    .foregroundStyle(.white)
            }
            .overlay {
                if let imageURL {
                    AsyncImage(url: imageURL) { phase in
                        if case .success(let image) = phase {
                            image.resizable().aspectRatio(contentMode: .fill)
                        }
                    }
                    .clipShape(Circle())
                }
            }
            .frame(width: size, height: size)
    }
}

extension View {
    /// Wraps content in a white card with a hairline border, so text inside
    /// always sits on pure white for maximum contrast against the grey screen.
    func cardSurface(cornerRadius: CGFloat = 12) -> some View {
        background {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Theme.surface)
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Theme.border, lineWidth: 1)
                }
        }
    }
}

// MARK: - Inline editing

extension Theme {
    /// Accent-tinted border that marks a control as editable when a detail
    /// screen is in edit mode — the visual cue that "this text is now a field".
    static let editBorder = Color(light: Color(oklch: 0.48, 0.17, 257, opacity: 0.45),
                                  dark: Color(oklch: 0.72, 0.14, 257, opacity: 0.55))
}

extension View {
    /// White surface with an accent-tinted border — wraps inline-editable controls.
    func editSurface(cornerRadius: CGFloat = 8) -> some View {
        background {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Theme.surface)
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Theme.editBorder, lineWidth: 1)
                }
        }
    }
}

/// Labeled text field for inline edit mode. Mirrors `MetadataRow`'s
/// mono-uppercase label so fields appear exactly where values normally display.
struct EditField: View {
    let label: String
    @Binding var text: String
    var placeholder: String = ""
    var keyboard: KeyboardKind = .default
    var multiline = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.mono(10, .medium))
                .foregroundStyle(Theme.secondaryText)
            Group {
                if multiline {
                    TextField(placeholder.isEmpty ? label : placeholder, text: $text, axis: .vertical)
                        .lineLimit(3...6)
                } else {
                    TextField(placeholder.isEmpty ? label : placeholder, text: $text)
                        .inputKeyboard(keyboard)
                }
            }
            .font(.sans(14))
            .foregroundStyle(Theme.primaryText)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .editSurface()
    }
}

/// Labeled menu picker for inline edit mode (enum-backed fields like work/artist type).
struct EditPickerField<T: Hashable>: View {
    let label: String
    let options: [T]
    @Binding var selection: T
    let display: (T) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.mono(10, .medium))
                .foregroundStyle(Theme.secondaryText)
            Menu {
                ForEach(options, id: \.self) { option in
                    Button {
                        selection = option
                    } label: {
                        if option == selection {
                            Label(display(option), systemImage: "checkmark")
                        } else {
                            Text(display(option))
                        }
                    }
                }
            } label: {
                HStack {
                    Text(display(selection))
                        .font(.sans(14))
                        .foregroundStyle(Theme.primaryText)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.secondaryText)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .editSurface()
    }
}

/// Inline editor for a `[String]` (members, awards): one bordered field per
/// entry with a remove button, plus an add row. Edit-mode counterpart of the
/// old Form-based StringListEditor.
struct EditStringList: View {
    let label: String
    let addLabel: String
    var placeholder: String = "Value"
    @Binding var items: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.mono(10, .medium))
                .foregroundStyle(Theme.secondaryText)

            ForEach(items.indices, id: \.self) { index in
                HStack(spacing: 8) {
                    TextField(placeholder, text: $items[index])
                        .font(.sans(14))
                        .foregroundStyle(Theme.primaryText)
                    Button {
                        items.remove(at: index)
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .foregroundStyle(Theme.tertiaryText)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .editSurface()
            }

            Button {
                items.append("")
            } label: {
                Label(addLabel, systemImage: "plus.circle")
                    .font(.sans(13, .medium))
                    .foregroundStyle(Theme.accent)
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
        }
    }
}

// MARK: - Form styling

extension View {
    /// Applies the redesign's light background, white row surfaces, and accent
    /// tint to a `Form`, hiding the default grouped-list gray so edit screens
    /// match the polished detail views. `listRowBackground` propagates to every row.
    func themedForm() -> some View {
        scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .listRowBackground(Theme.surface)
            .tint(Theme.accent)
    }
}

/// Serif, non-uppercased section header for `Form` sections — mirrors the
/// `SectionHeaderLabel` used across the detail screens so edit and read views
/// share one visual language.
struct FormSectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.serif(14, .bold))
            .foregroundStyle(Theme.primaryText)
            .textCase(nil)
    }
}
