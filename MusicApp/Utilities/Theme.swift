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

// MARK: - Design tokens

/// Central palette + hue helpers for the redesign. Reference these instead of
/// hardcoding colors so screens stay consistent with the handoff.
enum Theme {
    // Surfaces & text.
    // Readability model: a light-grey screen background with *white* card
    // surfaces (hairline-bordered) so text always sits on pure white, plus
    // near-black text. `cardFill` remains a grey used only for small chips,
    // pills, and inset fields — never behind paragraphs of text.
    static let background = Color(oklch: 0.958, 0, 0)  // light-grey screen bg
    static let surface = Color.white                   // cards / form rows
    static let cardFill = Color(oklch: 0.92, 0, 0)     // chips, pills, inset fields
    static let cardFillPressed = Color(oklch: 0.89, 0, 0)
    static let primaryText = Color(oklch: 0.20, 0, 0)
    static let secondaryText = Color(oklch: 0.40, 0, 0)
    static let tertiaryText = Color(oklch: 0.52, 0, 0)
    static let divider = Color(oklch: 0.85, 0, 0)
    static let border = Color(oklch: 0.89, 0, 0)

    // Accent (links, active states, transport controls) — a clear, saturated
    // blue. Lightness is kept at 0.48 so small text like the "Edit" toolbar
    // link still has strong contrast on white.
    static let accent = Color(oklch: 0.48, 0.17, 257)
    static let accentPressed = Color(oklch: 0.40, 0.17, 257)
    static let accentOn = Color(oklch: 0.97, 0.01, 257) // text on accent fills
    /// Tint used behind the now-playing row / active states.
    static let accentTint = Color(oklch: 0.48, 0.17, 257, opacity: 0.12)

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
    /// Global multiplier applied to every themed font. The handoff sizes are a
    /// dense reference; this scales them up uniformly for on-device legibility.
    /// Bump this single value to enlarge (or shrink) all themed text at once.
    static let themeScale: CGFloat = 1.15

    /// Scales a point size with the user's Dynamic Type setting, capped so fixed-width rows stay usable.
    /// The theme fonts are fixed-size system fonts, so they are scaled here instead of via text styles;
    /// ContentView re-creates its content when the setting changes so existing screens pick it up.
    private static func scaled(_ size: CGFloat) -> CGFloat {
        let base = size * themeScale
        return min(UIFontMetrics(forTextStyle: .body).scaledValue(for: base), base * 1.9)
    }

    /// Serif face for headings, titles, and entity names (handoff: Source Serif 4).
    static func serif(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .system(size: scaled(size), weight: weight, design: .serif)
    }

    /// Sans face for body copy and UI labels (handoff: Work Sans).
    static func sans(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: scaled(size), weight: weight, design: .default)
    }

    /// Mono face for counts, durations, and timestamps (handoff: IBM Plex Mono).
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: scaled(size), weight: weight, design: .monospaced)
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

    var body: some View {
        Circle()
            .fill(Theme.entityGradient(hue: hue))
            .overlay {
                Text(initials)
                    .font(.serif(size * 0.4, .bold))
                    .foregroundStyle(Theme.accentOn)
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
    static let editBorder = Color(oklch: 0.48, 0.17, 257, opacity: 0.45)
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
    var keyboard: UIKeyboardType = .default
    var multiline = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased())
                .font(.mono(10, .medium))
                .foregroundStyle(Theme.secondaryText)
            Group {
                if multiline {
                    TextField(placeholder.isEmpty ? label : placeholder, text: $text, axis: .vertical)
                        .lineLimit(3...6)
                } else {
                    TextField(placeholder.isEmpty ? label : placeholder, text: $text)
                        .keyboardType(keyboard)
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
            Text(label.uppercased())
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
            Text(label.uppercased())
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
