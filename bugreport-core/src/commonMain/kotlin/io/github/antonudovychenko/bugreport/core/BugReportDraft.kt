package io.github.antonudovychenko.bugreport.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import io.github.antonudovychenko.bugreport.BugReport
import io.github.antonudovychenko.bugreport.BugReportImage
import io.github.antonudovychenko.bugreport.BugReportSendException
import io.github.antonudovychenko.bugreport.BugReportSender
import io.github.antonudovychenko.bugreport.DeviceInfo
import kotlinx.coroutines.CancellationException

/**
 * The text the user typed, as whichever editor the UI uses holds it. Compose wraps its rich-text
 * state; SwiftUI uses [TextDescription] and feeds it on every edit.
 */
@InternalBugReportApi
public interface DraftDescription {
    /** Read when deciding whether the report can be sent; must be observable snapshot state. */
    public val isBlank: Boolean
    public fun toMarkdown(): String
    public fun toPlainText(): String
    public fun clear()
}

/**
 * A [DraftDescription] that holds finished strings, for an editor that converts its own content
 * (the SwiftUI one, through [MarkdownWriter]). [revision] changes when the draft clears it, so the
 * editor knows to empty itself.
 */
@InternalBugReportApi
public class TextDescription : DraftDescription {
    public var markdown: String by mutableStateOf("")
        private set
    public var plainText: String by mutableStateOf("")
        private set
    public var revision: Int by mutableIntStateOf(0)
        private set

    public fun update(markdown: String, plainText: String) {
        this.markdown = markdown
        this.plainText = plainText
    }

    override val isBlank: Boolean get() = plainText.isBlank()
    override fun toMarkdown(): String = markdown
    override fun toPlainText(): String = plainText
    override fun clear() {
        markdown = ""
        plainText = ""
        revision++
    }
}

/** Problems shown inline in the form. */
@InternalBugReportApi
public sealed interface BugReportError {
    /** [message] is the sender's [BugReportSendException.userMessage], or null for the generic text. */
    public data class SendFailed(val message: String?) : BugReportError
    public data object CaptureFailed : BugReportError
    public data object ImageUnreadable : BugReportError
}

/** The text a UI shows for this error. */
@InternalBugReportApi
public fun BugReportError.message(texts: BugReportTexts): String = when (this) {
    is BugReportError.SendFailed -> message ?: texts.sendFailed
    BugReportError.CaptureFailed -> texts.captureFailed
    BugReportError.ImageUnreadable -> texts.imageUnreadable
}

/**
 * Everything a report form does, without drawing anything: opening and closing, the log snapshot,
 * the screenshot capture's progress, the images and their limit, and sending. Both UIs drive one of
 * these; [Image] is what each displays (`ImageBitmap` in Compose, `UIImage`/`NSImage` in SwiftUI).
 *
 * All state is snapshot state, so Compose recomposes on it and Swift observes it through
 * `StateObserver`. Use it from the main thread.
 */
@InternalBugReportApi
public class BugReportDraft<Image : Any>(public val description: DraftDescription) {

    /** Whether the form (or its image editor) is showing. */
    public var isOpen: Boolean by mutableStateOf(false)
        private set

    /** Bumped by every [open], so a host runs its once-per-opening work (capture, logs) once. */
    public var openGeneration: Int by mutableIntStateOf(0)
        private set

    private val imageList = mutableStateListOf<Image>()
    public val images: List<Image> get() = imageList

    public var capturing: Boolean by mutableStateOf(false)
        private set
    public var sending: Boolean by mutableStateOf(false)
        private set
    public var error: BugReportError? by mutableStateOf(null)
        private set
    public var logsSnapshot: String? by mutableStateOf(null)
        private set
    public var includeLogs: Boolean by mutableStateOf(true)
    public var showSuccess: Boolean by mutableStateOf(false)

    public val canSend: Boolean
        get() = !sending && !description.isBlank

    /** Whether the "add image" tile shows. */
    public fun canAddImages(maxImages: Int): Boolean = !sending && imageList.size < maxImages

    /** How many more images fit, at least one (pickers want a positive limit). */
    public fun pickerLimit(maxImages: Int): Int = (maxImages - imageList.size).coerceAtLeast(1)

    /** Opens an empty report. Returns false, doing nothing, while one is already open. */
    public fun open(): Boolean {
        if (isOpen) return false
        resetDraft()
        isOpen = true
        openGeneration++
        return true
    }

    /** Closes the form and discards the draft. Ignored while a report is being sent. */
    public fun dismiss() {
        if (sending) return
        isOpen = false
        resetDraft()
    }

    /**
     * Once per opening, before the capture: keeps [logs] as they are now, so they describe the moment
     * of the bug rather than the moment of sending.
     */
    public fun snapshotLogs(logs: String?, attachLogsByDefault: Boolean) {
        includeLogs = attachLogsByDefault
        logsSnapshot = logs?.takeIf(String::isNotBlank)
    }

    /** Whether this opening should capture the screen at all. */
    public fun shouldCapture(captureScreenshotOnOpen: Boolean, maxImages: Int): Boolean =
        isOpen && captureScreenshotOnOpen && maxImages > 0

    public fun captureStarted() {
        capturing = true
    }

    /** Puts the capture first, or shows that it failed ([screenshot] null). Ignored once closed. */
    public fun captureFinished(screenshot: Image?, maxImages: Int) {
        capturing = false
        if (!isOpen) return
        if (screenshot != null) addImages(listOf(screenshot), maxImages, atStart = true) else error = BugReportError.CaptureFailed
    }

    public fun addImages(images: List<Image>, maxImages: Int, atStart: Boolean = false) {
        val room = (maxImages - imageList.size).coerceAtLeast(0)
        val accepted = images.take(room)
        if (atStart) imageList.addAll(0, accepted) else imageList.addAll(accepted)
    }

    /** Adds what the picker returned; a null is an image that could not be read. */
    public fun addPickedImages(images: List<Image?>, maxImages: Int) {
        addPicked(images.filterNotNull(), failures = images.count { it == null }, maxImages)
    }

    /** [addPickedImages] for Swift, where a list cannot hold nil: [failures] images could not be read. */
    public fun addPicked(images: List<Image>, failures: Int, maxImages: Int) {
        addImages(images, maxImages)
        if (failures > 0) error = BugReportError.ImageUnreadable
    }

    public fun replaceImage(index: Int, image: Image) {
        if (index in imageList.indices) imageList[index] = image
    }

    public fun removeImage(index: Int) {
        if (index in imageList.indices) imageList.removeAt(index)
    }

    public fun dismissSuccess() {
        showSuccess = false
    }

    // ---- Sending, in steps, for a UI that cannot call a suspend function (Swift). ----

    /** Starts sending. Returns false, doing nothing, when the report cannot be sent. */
    public fun beginSubmit(): Boolean {
        if (!canSend) return false
        sending = true
        error = null
        return true
    }

    /** The report for [encodedImages] (JPEGs, in [images] order) and the current text and logs. */
    public fun buildReport(
        encodedImages: List<ByteArray>,
        metadata: Map<String, String>,
        device: DeviceInfo = DeviceInfo.current,
    ): BugReport = BugReport(
        description = description.toMarkdown().trim(),
        plainTextDescription = description.toPlainText().trim(),
        images = encodedImages.mapIndexed { index, bytes -> BugReportImage(bytes = bytes, fileName = "screenshot_$index.jpg") },
        logs = logsSnapshot?.takeIf { includeLogs },
        device = device,
        metadata = metadata,
    )

    /** The sender accepted the report: close, clear, and confirm if asked to. */
    public fun submitSucceeded(showSuccessDialog: Boolean) {
        sending = false
        isOpen = false
        resetDraft()
        if (showSuccessDialog) showSuccess = true
    }

    /** The send failed: keep the draft open with [userMessage], or the generic text when null. */
    public fun submitFailed(userMessage: String?) {
        sending = false
        error = BugReportError.SendFailed(userMessage)
    }

    /** The send was abandoned (its coroutine or task was cancelled): editable again, no error. */
    public fun submitCancelled() {
        sending = false
    }

    /**
     * Builds the report and hands it to [sender]. On success the form closes and the draft is
     * cleared; on failure it stays open with the error shown, so nothing the user typed is lost.
     */
    public suspend fun submit(
        sender: BugReportSender,
        metadata: () -> Map<String, String>,
        encodeImage: suspend (Image) -> ByteArray,
        showSuccessDialog: Boolean = false,
        device: () -> DeviceInfo = { DeviceInfo.current },
    ): Boolean {
        if (!beginSubmit()) return false
        try {
            val encoded = images.toList().map { encodeImage(it) }
            sender.send(buildReport(encoded, metadata(), device()))
        } catch (cancelled: CancellationException) {
            submitCancelled()
            throw cancelled
        } catch (failure: Exception) {
            submitFailed((failure as? BugReportSendException)?.userMessage)
            return false
        }
        submitSucceeded(showSuccessDialog)
        return true
    }

    private fun resetDraft() {
        description.clear()
        imageList.clear()
        capturing = false
        error = null
        logsSnapshot = null
    }
}
