package io.github.antonudovychenko.bugreport.core

import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class MarkupGeometryTest {
    private val image = MarkupRect.ofSize(400f, 200f)

    @Test
    fun fitTransformLetterboxesAndRoundTrips() {
        // A 400x200 image in a 200x200 box scales by 0.5 and sits in the vertical middle.
        val transform = FitTransform(image, MarkupRect(0f, 0f, 200f, 200f))

        assertEquals(0.5f, transform.scale)
        assertEquals(MarkupRect(0f, 50f, 200f, 150f), transform.destination)
        val point = MarkupPoint(123f, 77f)
        assertClose(point, transform.toImage(transform.toScreen(point)))
    }

    @Test
    fun fitTransformMapsACroppedRegionToTheWholeBox() {
        val transform = FitTransform(MarkupRect(100f, 50f, 200f, 150f), MarkupRect(10f, 10f, 210f, 210f))

        assertEquals(2f, transform.scale)
        assertClose(MarkupPoint(10f, 10f), transform.toScreen(MarkupPoint(100f, 50f)))
        assertClose(MarkupPoint(150f, 100f), transform.toImage(MarkupPoint(110f, 110f)))
    }

    @Test
    fun visibleRectIsTheLatestCropOrTheWholeImage() {
        assertEquals(image, emptyList<MarkupOp>().visibleRect(400f, 200f))

        val ops = listOf(
            MarkupOp.Crop(MarkupRect(10f, 10f, 300f, 150f)),
            MarkupOp.Stroke(listOf(MarkupPoint(20f, 20f)), 4f, 0xFFFF0000.toInt()),
            MarkupOp.Crop(MarkupRect(20f, 20f, 100f, 100f)),
        )
        assertEquals(MarkupRect(20f, 20f, 100f, 100f), ops.visibleRect(400f, 200f))
        assertEquals(MarkupRect(10f, 10f, 300f, 150f), ops.dropLast(1).visibleRect(400f, 200f))
    }

    @Test
    fun cornersWinOverEdgesAndInsideMoves() {
        val rect = MarkupRect(100f, 100f, 300f, 300f)

        assertEquals(CropHandle.TopLeft, hitCropHandle(rect, MarkupPoint(110f, 95f), 20f))
        assertEquals(CropHandle.BottomRight, hitCropHandle(rect, MarkupPoint(305f, 290f), 20f))
        assertEquals(CropHandle.Top, hitCropHandle(rect, MarkupPoint(200f, 105f), 20f))
        assertEquals(CropHandle.Left, hitCropHandle(rect, MarkupPoint(90f, 200f), 20f))
        assertEquals(CropHandle.Move, hitCropHandle(rect, MarkupPoint(200f, 200f), 20f))
        assertNull(hitCropHandle(rect, MarkupPoint(10f, 10f), 20f))
    }

    @Test
    fun draggingAnEdgeStopsAtTheBoundsAndTheMinimumSize() {
        val bounds = MarkupRect(0f, 0f, 400f, 200f)
        val rect = MarkupRect(50f, 50f, 350f, 150f)

        // Past the image edge: pinned to it.
        assertEquals(MarkupRect(0f, 50f, 350f, 150f), dragCropRect(rect, CropHandle.Left, MarkupPoint(-500f, 0f), bounds, 20f))
        // Past the opposite edge: pinned to the minimum size.
        assertEquals(MarkupRect(330f, 50f, 350f, 150f), dragCropRect(rect, CropHandle.Left, MarkupPoint(500f, 0f), bounds, 20f))
        // A corner moves two edges at once.
        assertEquals(MarkupRect(60f, 40f, 350f, 150f), dragCropRect(rect, CropHandle.TopLeft, MarkupPoint(10f, -10f), bounds, 20f))
    }

    @Test
    fun movingKeepsTheSizeAndStaysInside() {
        val bounds = MarkupRect(0f, 0f, 400f, 200f)
        val rect = MarkupRect(50f, 50f, 150f, 150f)

        val moved = dragCropRect(rect, CropHandle.Move, MarkupPoint(1000f, 1000f), bounds, 20f)

        assertEquals(MarkupRect(300f, 100f, 400f, 200f), moved)
        assertEquals(rect.width, moved.width); assertEquals(rect.height, moved.height)
    }

    @Test
    fun minimumSizeLargerThanTheBoundsDoesNotThrow() {
        val bounds = MarkupRect(0f, 0f, 30f, 30f)
        val result = dragCropRect(MarkupRect(0f, 0f, 30f, 30f), CropHandle.Right, MarkupPoint(-100f, 0f), bounds, 100f)
        assertTrue(result.width >= 0f)
    }

    @Test
    fun snappingRoundsOutwardsAndClipsToTheImage() {
        assertEquals(MarkupRect(10f, 0f, 400f, 121f), MarkupRect(10.6f, -5f, 420f, 120.2f).snappedTo(400f, 200f))
    }

    private fun assertClose(expected: MarkupPoint, actual: MarkupPoint) {
        assertTrue(abs(expected.x - actual.x) < 0.01f && abs(expected.y - actual.y) < 0.01f, "expected $expected, was $actual")
    }
}
