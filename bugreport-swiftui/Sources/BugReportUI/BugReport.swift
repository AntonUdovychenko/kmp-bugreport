import Foundation
internal import BugReportCore

/// Everything the user submitted, ready to send — the same report the Compose UI hands its
/// `BugReportSender`.
public struct BugReport: Sendable {
    /// The description as Markdown (bold, italic, strikethrough, inline code, links and lists).
    public let description: String
    /// The same description with the formatting removed — handy for an issue title or a log line.
    public let plainTextDescription: String
    /// Screenshots and picked images, as JPEGs with any markup and crop baked in.
    public let images: [BugReportImage]
    /// The log snapshot taken when the form opened, or nil when there was none or the user unticked it.
    public let logs: String?
    /// The device the report came from.
    public let device: BugReportDevice
    /// Whatever the app supplied through `metadata`.
    public let metadata: [String: String]

    public init(
        description: String, plainTextDescription: String, images: [BugReportImage], logs: String?,
        device: BugReportDevice, metadata: [String: String]
    ) {
        self.description = description
        self.plainTextDescription = plainTextDescription
        self.images = images
        self.logs = logs
        self.device = device
        self.metadata = metadata
    }

    init(_ report: BugReportCore.BugReport) {
        self.init(
            description: report.description_,
            plainTextDescription: report.plainTextDescription,
            images: report.images.map { image in
                BugReportImage(data: AppleBridge.shared.imageData(image: image), fileName: image.fileName, mimeType: image.mimeType)
            },
            logs: report.logs,
            device: BugReportDevice(report.device),
            metadata: report.metadata
        )
    }
}

/// One encoded image of a [BugReport]. Always a JPEG today; [mimeType] says so explicitly.
public struct BugReportImage: Sendable {
    public let data: Data
    public let fileName: String
    public let mimeType: String

    public init(data: Data, fileName: String, mimeType: String = "image/jpeg") {
        self.data = data
        self.fileName = fileName
        self.mimeType = mimeType
    }
}

/// A best-effort description of the reporting device, e.g. "iOS 27.0 (iPhone iPhone18,1)".
public struct BugReportDevice: Sendable, CustomStringConvertible {
    /// "Ios", or "Desktop" for a Mac.
    public let platform: String
    public let operatingSystem: String
    public let osVersion: String
    public let model: String?
    public let description: String

    init(_ device: DeviceInfo) {
        platform = device.platform.name
        operatingSystem = device.operatingSystem
        osVersion = device.osVersion
        model = device.model
        description = device.description
    }

    /// The device this code runs on.
    public static var current: BugReportDevice { BugReportDevice(AppleBridge.shared.currentDevice()) }
}

/// Throw from your sender to show the user [userMessage] instead of the generic failure text. Any
/// failure keeps the draft open, so nothing the user typed is lost.
public struct BugReportSendError: Error, LocalizedError, Sendable {
    public let userMessage: String

    public init(_ userMessage: String) {
        self.userMessage = userMessage
    }

    public var errorDescription: String? { userMessage }
}

/// The library's strings in the user's language — the same translations as the Compose UI,
/// generated from its resources.
struct Texts {
    let core: BugReportTexts

    static var current: Texts { Texts(core: AppleBridge.shared.texts(preferredLanguages: Locale.preferredLanguages)) }

    func message(for error: BugReportError) -> String {
        BugReportDraftKt.message(error, texts: core)
    }
}
