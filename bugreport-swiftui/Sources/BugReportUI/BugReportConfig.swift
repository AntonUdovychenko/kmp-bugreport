import SwiftUI

/// How the form opens; see [BugReportConfig.displayMode].
public enum BugReportDisplayMode: Sendable {
    /// A centred, rounded popup over the dimmed app. A tap beside it does not close it.
    case dialog
    /// A screen that covers the whole window, like the image editor.
    case fullScreen
}

/// Behaviour knobs for `.bugReportHost`, with the same names and defaults as the Compose
/// `BugReportConfig`.
public struct BugReportConfig {
    /// How many images one report may carry, screenshot included.
    public var maxImages: Int
    /// Open the form when the user takes a system screenshot (iOS; macOS has no such signal).
    public var openOnSystemScreenshot: Bool
    /// Attach a capture of the window when the form opens.
    public var captureScreenshotOnOpen: Bool
    /// Show the "+" tile that adds images from the photo library (iOS) or a file dialog (macOS).
    public var allowImagePicking: Bool
    /// Longest side, in pixels, images are scaled down to.
    public var maxImageDimension: Int
    /// 0...100 quality for the encoded images.
    public var jpegQuality: Int
    /// Colour of the markup pen in the image editor.
    public var penColor: Color
    /// On-screen width of the markup pen, in points.
    public var penWidth: CGFloat
    /// Confirm a successful send with a dialog.
    public var showSuccessDialog: Bool
    /// Initial state of the "Attach diagnostic logs" checkbox.
    public var attachLogsByDefault: Bool
    /// Popup or full screen.
    public var displayMode: BugReportDisplayMode
    /// The form's colours. Defaults to Material 3's baseline, as a Compose app gets by default.
    public var theme: BugReportTheme

    public init(
        maxImages: Int = 4,
        openOnSystemScreenshot: Bool = true,
        captureScreenshotOnOpen: Bool = true,
        allowImagePicking: Bool = true,
        maxImageDimension: Int = 1600,
        jpegQuality: Int = 80,
        penColor: Color = BugReportConfig.defaultPenColor,
        penWidth: CGFloat = 4,
        showSuccessDialog: Bool = true,
        attachLogsByDefault: Bool = true,
        displayMode: BugReportDisplayMode = .dialog,
        theme: BugReportTheme = .material
    ) {
        precondition(maxImages >= 0, "maxImages must not be negative")
        precondition(maxImageDimension > 0, "maxImageDimension must be positive")
        precondition((0...100).contains(jpegQuality), "jpegQuality must be within 0...100")
        self.maxImages = maxImages
        self.openOnSystemScreenshot = openOnSystemScreenshot
        self.captureScreenshotOnOpen = captureScreenshotOnOpen
        self.allowImagePicking = allowImagePicking
        self.maxImageDimension = maxImageDimension
        self.jpegQuality = jpegQuality
        self.penColor = penColor
        self.penWidth = penWidth
        self.showSuccessDialog = showSuccessDialog
        self.attachLogsByDefault = attachLogsByDefault
        self.displayMode = displayMode
        self.theme = theme
    }

    /// A red that reads on both light and dark screenshots (the Compose default, 0xFFE53935).
    public static let defaultPenColor = Color(hex: 0xE53935)
}
