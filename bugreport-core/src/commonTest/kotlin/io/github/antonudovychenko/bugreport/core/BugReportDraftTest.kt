package io.github.antonudovychenko.bugreport.core

import io.github.antonudovychenko.bugreport.BugReport
import io.github.antonudovychenko.bugreport.BugReportPlatform
import io.github.antonudovychenko.bugreport.BugReportSendException
import io.github.antonudovychenko.bugreport.DeviceInfo
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class BugReportDraftTest {
    private val device = DeviceInfo(BugReportPlatform.Desktop, "TestOS", "1.0")
    private val text = TextDescription()
    private val draft = BugReportDraft<String>(text)

    private fun type(markdown: String) = text.update(markdown, markdown.replace("*", "").replace("`", ""))

    @Test
    fun openIsIdempotentAndBumpsTheGenerationOnce() {
        assertTrue(draft.open())
        assertFalse(draft.open())
        assertTrue(draft.isOpen)
        assertEquals(1, draft.openGeneration)
    }

    @Test
    fun aBlankDescriptionCannotBeSent() = runTest {
        draft.open()
        type("   ")
        var sent = false

        assertFalse(draft.submit({ sent = true }, { emptyMap() }, { ByteArray(0) }, device = { device }))
        assertFalse(sent)
        assertTrue(draft.isOpen)
    }

    @Test
    fun submitSendsTextLogsAndMetadataThenClosesClearsAndConfirms() = runTest {
        draft.open()
        draft.snapshotLogs("INFO [App] started\n", attachLogsByDefault = true)
        type("**Crash** when saving a `record` ")
        var received: BugReport? = null

        val sent = draft.submit({ received = it }, { mapOf("build" to "7") }, { ByteArray(0) }, showSuccessDialog = true, device = { device })

        assertTrue(sent)
        val report = received!!
        assertEquals("**Crash** when saving a `record`", report.description)
        assertEquals("Crash when saving a record", report.plainTextDescription)
        assertEquals("INFO [App] started\n", report.logs)
        assertEquals(mapOf("build" to "7"), report.metadata)
        assertFalse(draft.isOpen)
        assertTrue(draft.showSuccess)
        assertEquals("", text.markdown)
        assertEquals(2, text.revision, "cleared on open and again after sending")
    }

    @Test
    fun logsFollowTheDefaultAndTheCheckbox() {
        draft.open()
        draft.snapshotLogs("lines", attachLogsByDefault = false)
        type("x")
        assertNull(draft.buildReport(emptyList(), emptyMap(), device).logs)

        draft.includeLogs = true
        assertEquals("lines", draft.buildReport(emptyList(), emptyMap(), device).logs)

        draft.snapshotLogs("   ", attachLogsByDefault = true)
        assertNull(draft.logsSnapshot)
    }

    @Test
    fun imagesAreEncodedInOrderAndNamed() = runTest {
        draft.open()
        type("Two images")
        draft.addImages(listOf("a", "bb"), maxImages = 4)
        var received: BugReport? = null

        draft.submit({ received = it }, { emptyMap() }, { image -> byteArrayOf(image.length.toByte()) }, device = { device })

        val images = received!!.images
        assertEquals(listOf("screenshot_0.jpg", "screenshot_1.jpg"), images.map { it.fileName })
        assertEquals(listOf(1.toByte(), 2.toByte()), images.map { it.bytes.single() })
    }

    @Test
    fun aFailedSendKeepsTheDraftAndShowsTheSendersMessage() = runTest {
        draft.open()
        type("Keep me")

        assertFalse(draft.submit({ throw BugReportSendException("Too many reports") }, { emptyMap() }, { ByteArray(0) }, device = { device }))
        assertTrue(draft.isOpen)
        assertFalse(draft.sending)
        assertEquals("Keep me", text.plainText)
        assertEquals(BugReportError.SendFailed("Too many reports"), draft.error)

        draft.submit({ error("boom") }, { emptyMap() }, { ByteArray(0) }, device = { device })
        assertEquals(BugReportError.SendFailed(null), draft.error)
        assertEquals(BugReportTexts.English.sendFailed, draft.error!!.message(BugReportTexts.English))
    }

    @Test
    fun theSteppedSubmitIsWhatSwiftUses() {
        draft.open()
        type("x")
        assertTrue(draft.beginSubmit())
        assertTrue(draft.sending)
        assertFalse(draft.beginSubmit())
        draft.dismiss()
        assertTrue(draft.isOpen, "dismiss is ignored while sending")

        draft.submitFailed("nope")
        assertFalse(draft.sending)
        assertEquals(BugReportError.SendFailed("nope"), draft.error)

        assertTrue(draft.beginSubmit())
        draft.submitSucceeded(showSuccessDialog = false)
        assertFalse(draft.isOpen)
        assertFalse(draft.showSuccess)
    }

    @Test
    fun imagesNeverExceedTheLimitAndTheScreenshotGoesFirst() {
        draft.open()
        draft.addImages(listOf("1", "2", "3", "4", "5"), maxImages = 3)
        draft.captureStarted()
        draft.captureFinished("shot", maxImages = 3)
        assertContentEquals(listOf("1", "2", "3"), draft.images)
        assertFalse(draft.capturing)
        assertFalse(draft.canAddImages(3))

        draft.removeImage(0)
        draft.captureFinished("shot", maxImages = 3)
        assertContentEquals(listOf("shot", "2", "3"), draft.images)
        assertEquals(1, draft.pickerLimit(3))
    }

    @Test
    fun aFailedCaptureOrUnreadableImageShowsAnError() {
        draft.open()
        draft.captureFinished(null, maxImages = 4)
        assertEquals(BugReportError.CaptureFailed, draft.error)

        draft.addPickedImages(listOf("ok", null), maxImages = 4)
        assertContentEquals(listOf("ok"), draft.images)
        assertEquals(BugReportError.ImageUnreadable, draft.error)
    }

    @Test
    fun aCaptureThatEndsAfterClosingIsDropped() {
        draft.open()
        draft.captureStarted()
        draft.dismiss()
        draft.captureFinished("late", maxImages = 4)
        assertTrue(draft.images.isEmpty())
        assertNull(draft.error)
    }

    @Test
    fun dismissClosesAndClearsTheDraft() {
        draft.open()
        type("draft")
        draft.addImages(listOf("a"), maxImages = 4)

        draft.dismiss()

        assertFalse(draft.isOpen)
        assertTrue(draft.images.isEmpty())
        assertTrue(text.isBlank)
    }
}
