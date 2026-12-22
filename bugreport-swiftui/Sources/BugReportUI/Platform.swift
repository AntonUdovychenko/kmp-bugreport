import SwiftUI
import CoreGraphics
#if canImport(UIKit)
import UIKit
/// The platform's image type: `UIImage` on iOS, `NSImage` on macOS.
public typealias PlatformImage = UIImage
typealias PlatformColor = UIColor
typealias PlatformFont = UIFont
#else
import AppKit
/// The platform's image type: `UIImage` on iOS, `NSImage` on macOS.
public typealias PlatformImage = NSImage
typealias PlatformColor = NSColor
typealias PlatformFont = NSFont
#endif

extension Image {
    init(platformImage: PlatformImage) {
        #if canImport(UIKit)
        self.init(uiImage: platformImage)
        #else
        self.init(nsImage: platformImage)
        #endif
    }
}

extension PlatformImage {
    /// The bitmap behind the image, drawn upright.
    var bitmap: CGImage? {
        #if canImport(UIKit)
        if imageOrientation == .up, let cgImage { return cgImage }
        return redrawn(maxDimension: Int.max)?.cgImage
        #else
        var rect = CGRect(origin: .zero, size: size)
        return cgImage(forProposedRect: &rect, context: nil, hints: nil)
        #endif
    }

    /// Width and height of [bitmap], in pixels.
    var pixelSize: CGSize {
        guard let bitmap else { return .zero }
        return CGSize(width: bitmap.width, height: bitmap.height)
    }

    static func fromBitmap(_ bitmap: CGImage) -> PlatformImage {
        #if canImport(UIKit)
        return UIImage(cgImage: bitmap, scale: 1, orientation: .up)
        #else
        return NSImage(cgImage: bitmap, size: CGSize(width: bitmap.width, height: bitmap.height))
        #endif
    }

    /// An upright copy whose longest side is at most [maxDimension] pixels; already-small images keep their size.
    func redrawn(maxDimension: Int) -> PlatformImage? {
        #if canImport(UIKit)
        let pixels = CGSize(width: size.width * scale, height: size.height * scale)
        guard pixels.width > 0, pixels.height > 0 else { return nil }
        let factor = min(1, CGFloat(maxDimension) / max(pixels.width, pixels.height))
        let target = CGSize(width: (pixels.width * factor).rounded(), height: (pixels.height * factor).rounded())
        let format = UIGraphicsImageRendererFormat.preferred()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
        #else
        var rect = CGRect(origin: .zero, size: size)
        guard let source = cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
        return source.scaled(maxDimension: maxDimension).map(PlatformImage.fromBitmap)
        #endif
    }

    /// The image as a JPEG at [quality] (0...100).
    func jpegData(quality: Int) -> Data? {
        let factor = CGFloat(min(max(quality, 0), 100)) / 100
        #if canImport(UIKit)
        return jpegData(compressionQuality: factor)
        #else
        guard let bitmap else { return nil }
        return NSBitmapImageRep(cgImage: bitmap).representation(using: .jpeg, properties: [.compressionFactor: factor])
        #endif
    }

    /// Decodes picked bytes (JPEG, PNG, HEIC, ...) into an upright image no larger than [maxDimension].
    static func decode(_ data: Data, maxDimension: Int) -> PlatformImage? {
        guard let image = PlatformImage(data: data), image.size.width > 0 else { return nil }
        return image.redrawn(maxDimension: maxDimension)
    }
}

extension CGImage {
    /// A copy whose longest side is at most [maxDimension] pixels, drawn onto opaque white.
    func scaled(maxDimension: Int) -> CGImage? {
        let factor = min(1, CGFloat(maxDimension) / CGFloat(max(width, height)))
        let target = CGSize(width: (CGFloat(width) * factor).rounded(), height: (CGFloat(height) * factor).rounded())
        guard let context = CGContext.bitmap(width: Int(target.width), height: Int(target.height)) else { return nil }
        context.interpolationQuality = .high
        context.draw(self, in: CGRect(origin: .zero, size: target))
        return context.makeImage()
    }
}

extension CGContext {
    /// An opaque sRGB bitmap context (JPEG has no alpha), filled white.
    static func bitmap(width: Int, height: Int) -> CGContext? {
        guard width > 0, height > 0,
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              ) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context
    }
}

extension Color {
    /// 0xAARRGGBB, as the shared markup model stores pen colours.
    var argb: Int32 {
        #if canImport(UIKit)
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        UIColor(self).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        #else
        let color = NSColor(self).usingColorSpace(.sRGB) ?? .red
        let (red, green, blue, alpha) = (color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent)
        #endif
        func byte(_ value: CGFloat) -> UInt32 { UInt32(max(0, min(255, (value * 255).rounded()))) }
        return Int32(bitPattern: byte(alpha) << 24 | byte(red) << 16 | byte(green) << 8 | byte(blue))
    }

    init(argb: Int32) {
        let value = UInt32(bitPattern: argb)
        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255,
            opacity: Double((value >> 24) & 0xFF) / 255
        )
    }

    init(hex: UInt32) {
        self.init(argb: Int32(bitPattern: 0xFF00_0000 | hex))
    }
}

extension CGColor {
    static func argb(_ argb: Int32) -> CGColor {
        let value = UInt32(bitPattern: argb)
        return CGColor(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: CGFloat((value >> 24) & 0xFF) / 255
        )
    }
}

// MARK: - Window capture

/// Hands the window a view lives in to [onWindow], for capturing it.
struct WindowReader: View {
    let onWindow: (WindowHandle) -> Void

    var body: some View {
        WindowProbe(onWindow: onWindow).frame(width: 0, height: 0).allowsHitTesting(false)
    }
}

/// A weak reference to the platform window.
final class WindowHandle {
    #if canImport(UIKit)
    weak var window: UIWindow?
    init(_ window: UIWindow?) { self.window = window }
    #else
    weak var window: NSWindow?
    init(_ window: NSWindow?) { self.window = window }
    #endif

    /// What the window shows right now, before anything this frame adds on top of it.
    func capture() -> PlatformImage? {
        #if canImport(UIKit)
        guard let window, window.bounds.width > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat.preferred()
        format.scale = window.screen.scale
        format.opaque = true
        return UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        #else
        guard let view = window?.contentView, view.bounds.width > 0,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let bitmap = rep.cgImage else { return nil }
        return PlatformImage.fromBitmap(bitmap)
        #endif
    }
}

#if canImport(UIKit)
private struct WindowProbe: UIViewRepresentable {
    let onWindow: (WindowHandle) -> Void

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.onWindow = onWindow
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {}

    final class ProbeView: UIView {
        var onWindow: ((WindowHandle) -> Void)?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            onWindow?(WindowHandle(window))
        }
    }
}
#else
private struct WindowProbe: NSViewRepresentable {
    let onWindow: (WindowHandle) -> Void

    func makeNSView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.onWindow = onWindow
        return view
    }

    func updateNSView(_ nsView: ProbeView, context: Context) {}

    final class ProbeView: NSView {
        var onWindow: ((WindowHandle) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onWindow?(WindowHandle(window))
        }
    }
}
#endif

/// Carries an image to or from a background task. Images are immutable once made; NSImage only
/// declares Sendable from macOS 14.
struct Unchecked<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}
