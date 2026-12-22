package io.github.antonudovychenko.bugreport

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.ImageBitmap
import com.mohamedrejeb.richeditor.model.RichTextState
import io.github.antonudovychenko.bugreport.core.BugReportDraft
import io.github.antonudovychenko.bugreport.core.BugReportError
import io.github.antonudovychenko.bugreport.core.DraftDescription

/**
 * The handle an app uses to open the bug report form, e.g. from a "Report a bug" menu item.
 *
 * It is a plain object, so it can live outside composition — in a DI container, next to a shake
 * detector, wherever the trigger is — and be passed to [BugReportHost]. Use it from the main thread.
 */
@Stable
public class BugReportController {

    /** Whether the report form (or its image editor) is showing. */
    public val isOpen: Boolean get() = draft.isOpen

    /** Opens an empty report. Does nothing while one is already open. */
    public fun open() {
        draft.open()
    }

    /** Closes the form and discards the draft. Ignored while a report is being sent. */
    public fun dismiss() {
        draft.dismiss()
    }

    // ---- Driven by BugReportHost. The rules live in the shared BugReportDraft (bugreport-core),
    // which the SwiftUI UI drives too; this adds the Compose rich-text editor's state. ----

    internal val description: RichTextState = RichTextState()

    internal val draft: BugReportDraft<ImageBitmap> = BugReportDraft(RichTextDescription(description))

    internal val openGeneration: Int get() = draft.openGeneration
    internal val images: List<ImageBitmap> get() = draft.images
    internal val capturing: Boolean get() = draft.capturing
    internal val sending: Boolean get() = draft.sending
    internal val error: BugReportError? get() = draft.error
    internal val logsSnapshot: String? get() = draft.logsSnapshot
    internal var includeLogs: Boolean
        get() = draft.includeLogs
        set(value) {
            draft.includeLogs = value
        }
    internal val showSuccess: Boolean get() = draft.showSuccess
    internal val canSend: Boolean get() = draft.canSend

    internal fun removeImage(index: Int) = draft.removeImage(index)
}

/** Remembers a [BugReportController] for a [BugReportHost] whose trigger lives in composition. */
@Composable
public fun rememberBugReportController(): BugReportController = remember { BugReportController() }

/** The Compose editor's content as the shared draft sees it. */
private class RichTextDescription(private val state: RichTextState) : DraftDescription {
    override val isBlank: Boolean get() = state.annotatedString.text.isBlank()
    override fun toMarkdown(): String = state.toMarkdown()
    override fun toPlainText(): String = state.toText()
    override fun clear() = state.clear()
}
