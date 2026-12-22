import Foundation
internal import BugReportCore

/// A process-local, size-bounded history of log lines to attach to a bug report — the shared Kotlin
/// buffer, with the same redaction.
///
/// Feed it from your logger with [append] and pass `{ buffer.export() }` as the host's `logs`.
/// Bearer tokens, JWTs, e-mail addresses, credential-looking query parameters and
/// `password=`/`token=`/`secret=`/`api_key=` pairs are redacted before a line is stored.
/// Thread-safe.
public final class DiagnosticLogBuffer: @unchecked Sendable {
    private let core: BugReportCore.DiagnosticLogBuffer
    private let capacityBytes: Int

    /// - Parameters:
    ///   - capacityBytes: upper bound for the UTF-8 size of what is kept; the oldest lines go first.
    ///   - redact: applied to every line before it is stored. Defaults to the built-in rules; build on
    ///     them with `DiagnosticLogBuffer.redact(_:)`.
    public init(capacityBytes: Int = 1024 * 1024, redact: (@Sendable (String) -> String)? = nil) {
        self.capacityBytes = capacityBytes
        if let redact {
            core = AppleBridge.shared.logBuffer(capacityBytes: Int32(capacityBytes), redact: redact)
        } else {
            core = AppleBridge.shared.logBuffer(capacityBytes: Int32(capacityBytes))
        }
    }

    /// Records one line, formatted as `LEVEL [tag] message | ErrorType: error description`.
    public func append(level: String, tag: String, message: String, error: Error? = nil) {
        var line = message
        if let error {
            line += " | \(type(of: error)): \(error.localizedDescription)"
        }
        core.append(level: level, tag: tag, message: line, throwable: nil)
    }

    /// The newest lines that fit in [maxBytes], oldest first; nil when there are none.
    public func export(maxBytes: Int? = nil) -> String? {
        core.export(maxBytes: Int32(maxBytes ?? capacityBytes))
    }

    /// The built-in redaction rules.
    public static func redact(_ text: String) -> String {
        AppleBridge.shared.redact(text: text)
    }
}
