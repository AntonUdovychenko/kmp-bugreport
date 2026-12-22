package io.github.antonudovychenko.bugreport.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertTrue

class MarkupEditorStateTest {
    // A 400x200 image in a 220x120 view with a 10-unit inset: scale 0.5, image at (10, 10)-(210, 110).
    private val state = MarkupEditorState(400, 200)
    private val transform get() = state.layout(220f, 120f, inset = 10f)!!

    private fun drag(vararg points: Pair<Float, Float>, end: Boolean = true): Boolean {
        val (x, y) = points.first()
        val taken = state.startDrag(x, y, transform, penWidth = 4f, penColorArgb = Red, touchRadius = 12f, minCropSize = 24f)
        points.drop(1).forEach { (px, py) -> state.drag(px, py) }
        if (end) state.endDrag()
        return taken
    }

    @Test
    fun aStrokeIsRecordedInImagePixelsAtTheDrawnWidth() {
        drag(10f to 10f, 110f to 60f)

        val stroke = assertIs<MarkupOp.Stroke>(state.ops.single())
        assertEquals(listOf(MarkupPoint(0f, 0f), MarkupPoint(200f, 100f)), stroke.points)
        assertEquals(8f, stroke.width) // 4 view units at scale 0.5
        assertEquals(Red, stroke.colorArgb)
        assertTrue(state.currentStroke.isEmpty())
    }

    @Test
    fun aTapLeavesADotAndACancelledDragLeavesNothing() {
        drag(50f to 50f)
        assertEquals(1, (state.ops.single() as MarkupOp.Stroke).points.size)

        drag(50f to 50f, 60f to 60f, end = false)
        assertEquals(2, state.currentStroke.size)
        state.cancelDrag()
        assertEquals(1, state.ops.size)
        assertTrue(state.currentStroke.isEmpty())
    }

    @Test
    fun draggingACornerCropsWhenLeavingCropMode() {
        state.selectCrop()
        assertTrue(drag(10f to 10f, 60f to 35f)) // top-left corner, moved by 50x25 view = 100x50 image

        assertEquals(MarkupRect(100f, 50f, 400f, 200f), state.pendingCrop)
        assertTrue(state.ops.isEmpty())
        assertTrue(state.canReset)

        state.selectDraw()
        assertEquals(MarkupRect(100f, 50f, 400f, 200f), assertIs<MarkupOp.Crop>(state.ops.single()).rect)
        assertEquals(state.visibleRect, state.pendingCrop)
    }

    @Test
    fun aDragOutsideTheCropIsNotTaken() {
        state.selectCrop()
        drag(10f to 10f, 60f to 35f) // the crop now starts at (60, 35) on screen
        val framed = state.pendingCrop
        assertFalse(drag(20f to 20f, 50f to 50f))
        assertEquals(framed, state.pendingCrop)
    }

    @Test
    fun finishAppliesAFramedCropAndUndoBringsTheImageBack() {
        state.selectCrop()
        drag(210f to 110f, 110f to 60f) // bottom-right corner to the middle

        val ops = state.finish()
        assertEquals(MarkupRect(0f, 0f, 200f, 100f), assertIs<MarkupOp.Crop>(ops.single()).rect)

        state.undo()
        assertEquals(MarkupRect.ofSize(400f, 200f), state.visibleRect)
        assertFalse(state.canUndo)
    }

    @Test
    fun resetDropsEverything() {
        drag(20f to 20f, 30f to 30f)
        state.selectCrop()
        drag(10f to 10f, 50f to 50f)
        state.reset()

        assertTrue(state.ops.isEmpty())
        assertFalse(state.canReset)
    }

    private companion object {
        const val Red = 0xFFFF0000.toInt()
    }
}
