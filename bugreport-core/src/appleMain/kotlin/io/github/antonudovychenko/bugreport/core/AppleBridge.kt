package io.github.antonudovychenko.bugreport.core

import androidx.compose.runtime.snapshots.ObserverHandle
import androidx.compose.runtime.snapshots.Snapshot
import io.github.antonudovychenko.bugreport.BugReport
import io.github.antonudovychenko.bugreport.BugReportImage
import io.github.antonudovychenko.bugreport.DeviceInfo
import io.github.antonudovychenko.bugreport.logs.DiagnosticLogBuffer
import io.github.antonudovychenko.bugreport.logs.redactDiagnosticText
import kotlinx.cinterop.BetaInteropApi
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.addressOf
import kotlinx.cinterop.usePinned
import platform.Foundation.NSData
import platform.Foundation.create
import platform.darwin.dispatch_async
import platform.darwin.dispatch_get_main_queue
import platform.posix.memcpy

/**
 * Calls [onChange] on the main queue after any snapshot state changes, at most once per run-loop
 * turn — how a SwiftUI `ObservableObject` learns that a [BugReportDraft] or [MarkupEditorState] moved.
 *
 * Nothing else in a Swift app drives Compose's snapshot system, so this also sends the apply
 * notifications that Compose UI would otherwise send. [close] it when the observer goes away.
 */
@InternalBugReportApi
public class StateObserver(private val onChange: () -> Unit) {
    private var scheduled = false
    private var closed = false
    private val handle: ObserverHandle = Snapshot.registerGlobalWriteObserver { schedule() }

    private fun schedule() {
        if (scheduled || closed) return
        scheduled = true
        dispatch_async(dispatch_get_main_queue()) {
            scheduled = false
            if (closed) return@dispatch_async
            Snapshot.sendApplyNotifications()
            onChange()
        }
    }

    public fun close() {
        closed = true
        handle.dispose()
    }
}

/** Conversions Swift needs at the edge of the Kotlin API. */
@InternalBugReportApi
public object AppleBridge {
    @OptIn(ExperimentalForeignApi::class, BetaInteropApi::class)
    public fun data(bytes: ByteArray): NSData {
        if (bytes.isEmpty()) return NSData()
        return bytes.usePinned { pinned -> NSData.create(bytes = pinned.addressOf(0), length = bytes.size.toULong()) }
    }

    @OptIn(ExperimentalForeignApi::class)
    public fun bytes(data: NSData): ByteArray {
        val length = data.length.toInt()
        if (length == 0) return ByteArray(0)
        return ByteArray(length).apply { usePinned { pinned -> memcpy(pinned.addressOf(0), data.bytes, data.length) } }
    }

    /** [BugReportDraft.buildReport] with Swift's `Data`. */
    public fun buildReport(draft: BugReportDraft<*>, encodedImages: List<NSData>, metadata: Map<String, String>): BugReport =
        draft.buildReport(encodedImages.map(::bytes), metadata)

    public fun imageData(image: BugReportImage): NSData = data(image.bytes)

    public fun currentDevice(): DeviceInfo = DeviceInfo.current

    public fun logBuffer(capacityBytes: Int): DiagnosticLogBuffer = DiagnosticLogBuffer(capacityBytes)

    public fun logBuffer(capacityBytes: Int, redact: (String) -> String): DiagnosticLogBuffer =
        DiagnosticLogBuffer(capacityBytes, redact)

    /** The built-in redaction, for a Swift `redact` closure that adds its own rules on top. */
    public fun redact(text: String): String = redactDiagnosticText(text)

    public fun texts(preferredLanguages: List<String>): BugReportTexts = BugReportTexts.forLanguages(preferredLanguages)
}
