package io.github.antonudovychenko.bugreport

import androidx.compose.ui.graphics.ImageBitmap
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * The Compose controller on top of the shared draft: the rich-text editor's content is what gets
 * sent, and what gets cleared. The draft's own rules are tested in bugreport-core.
 */
class BugReportControllerTest {
    private val device = DeviceInfo(BugReportPlatform.Desktop, "TestOS", "1.0")

    @Test
    fun openIsIdempotentAndBumpsTheGenerationOnce() {
        val controller = BugReportController()

        controller.open()
        controller.open()

        assertTrue(controller.isOpen)
        assertEquals(1, controller.openGeneration)
    }

    @Test
    fun anEmptyEditorCannotBeSent() {
        val controller = BugReportController().apply { open() }
        assertFalse(controller.canSend)

        controller.description.setMarkdown("Broken")
        assertTrue(controller.canSend)
    }

    @Test
    fun submitSendsTheEditorsMarkdownThenClearsIt() = runTest {
        val controller = BugReportController().apply { open() }
        controller.description.setMarkdown("**Crash** when saving a `record`")
        controller.draft.addImages(listOf(ImageBitmap(2, 2)), maxImages = 4)
        var received: BugReport? = null

        val sent = controller.draft.submit(
            sender = { received = it },
            metadata = { emptyMap() },
            encodeImage = { bitmap -> byteArrayOf(bitmap.width.toByte()) },
            device = { device },
        )

        assertTrue(sent)
        val report = received!!
        assertEquals("**Crash** when saving a `record`", report.description)
        assertEquals("Crash when saving a record", report.plainTextDescription)
        assertEquals(listOf(2.toByte()), report.images.map { it.bytes.single() })
        assertFalse(controller.isOpen)
        assertEquals("", controller.description.annotatedString.text)
    }

    @Test
    fun dismissClearsTheEditor() {
        val controller = BugReportController().apply { open() }
        controller.description.setMarkdown("draft")

        controller.dismiss()

        assertFalse(controller.isOpen)
        assertEquals("", controller.description.annotatedString.text)
    }
}
