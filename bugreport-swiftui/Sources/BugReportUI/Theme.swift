import SwiftUI

/// The colours the form uses, named after their Material 3 roles so the SwiftUI form and the Compose
/// one (which reads the app's `MaterialTheme`) can be given the same palette.
public struct BugReportColors: Equatable, Sendable {
    public var primary: Color
    public var onPrimary: Color
    public var surface: Color
    public var onSurface: Color
    public var surfaceVariant: Color
    public var onSurfaceVariant: Color
    /// Dialogs (the link dialog and "Report sent").
    public var surfaceContainerHigh: Color
    public var outline: Color
    public var outlineVariant: Color
    public var error: Color
    /// Links in the description.
    public var link: Color

    public init(
        primary: Color, onPrimary: Color, surface: Color, onSurface: Color, surfaceVariant: Color,
        onSurfaceVariant: Color, surfaceContainerHigh: Color, outline: Color, outlineVariant: Color,
        error: Color, link: Color
    ) {
        self.primary = primary
        self.onPrimary = onPrimary
        self.surface = surface
        self.onSurface = onSurface
        self.surfaceVariant = surfaceVariant
        self.onSurfaceVariant = onSurfaceVariant
        self.surfaceContainerHigh = surfaceContainerHigh
        self.outline = outline
        self.outlineVariant = outlineVariant
        self.error = error
        self.link = link
    }

    /// Material 3's baseline light scheme — what Compose's `lightColorScheme()` gives.
    public static let materialLight = BugReportColors(
        primary: Color(hex: 0x6750A4), onPrimary: Color(hex: 0xFFFFFF), surface: Color(hex: 0xFEF7FF),
        onSurface: Color(hex: 0x1D1B20), surfaceVariant: Color(hex: 0xE7E0EC), onSurfaceVariant: Color(hex: 0x49454F),
        surfaceContainerHigh: Color(hex: 0xECE6F0), outline: Color(hex: 0x79747E), outlineVariant: Color(hex: 0xCAC4D0),
        error: Color(hex: 0xB3261E), link: Color(hex: 0x0000FF)
    )

    /// Material 3's baseline dark scheme — what Compose's `darkColorScheme()` gives.
    public static let materialDark = BugReportColors(
        primary: Color(hex: 0xD0BCFF), onPrimary: Color(hex: 0x381E72), surface: Color(hex: 0x141218),
        onSurface: Color(hex: 0xE6E0E9), surfaceVariant: Color(hex: 0x49454F), onSurfaceVariant: Color(hex: 0xCAC4D0),
        surfaceContainerHigh: Color(hex: 0x2B2930), outline: Color(hex: 0x938F99), outlineVariant: Color(hex: 0x49454F),
        error: Color(hex: 0xF2B8B5), link: Color(hex: 0x8AB4F8)
    )
}

/// A light and a dark palette; the form follows the system's appearance.
public struct BugReportTheme: Equatable, Sendable {
    public var light: BugReportColors
    public var dark: BugReportColors

    public init(light: BugReportColors = .materialLight, dark: BugReportColors = .materialDark) {
        self.light = light
        self.dark = dark
    }

    /// Material 3's baseline palettes, matching a Compose app on the default `MaterialTheme`.
    public static let material = BugReportTheme()

    func colors(for scheme: ColorScheme) -> BugReportColors { scheme == .dark ? dark : light }
}

/// Material 3's type scale, at the sizes Compose uses (sp ≈ pt).
enum Typography {
    static let headlineSmall = Font.system(size: 24)
    static let titleLarge = Font.system(size: 22)
    static let bodyLarge = Font.system(size: 16)
    static let bodyMedium = Font.system(size: 14)
    static let bodySmall = Font.system(size: 12)
    static let labelLarge = Font.system(size: 14, weight: .medium)
    static let labelMedium = Font.system(size: 12, weight: .medium)

    static let bodyLargeSize: CGFloat = 16
    static let bodyLargeLineHeight: CGFloat = 24
}

private struct ColorsKey: EnvironmentKey {
    static let defaultValue = BugReportColors.materialLight
}

private struct TextsKey: EnvironmentKey {
    static let defaultValue = Texts.current
}

extension EnvironmentValues {
    var bugReportColors: BugReportColors {
        get { self[ColorsKey.self] }
        set { self[ColorsKey.self] = newValue }
    }

    var bugReportTexts: Texts {
        get { self[TextsKey.self] }
        set { self[TextsKey.self] = newValue }
    }
}

/// Resolves the theme for the current appearance and hands it, and the texts, to the views below.
struct ThemeProvider<Content: View>: View {
    let theme: BugReportTheme
    @ViewBuilder let content: Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        content.environment(\.bugReportColors, theme.colors(for: scheme))
    }
}
