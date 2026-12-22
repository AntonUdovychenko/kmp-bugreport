package io.github.antonudovychenko.bugreport.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/** Whether a drag on the image draws or moves the crop. */
@InternalBugReportApi
public enum class MarkupMode { Draw, Crop }

/**
 * The image editor without its drawing: the undo stack of strokes and crops, the crop being framed,
 * the mode, and what a drag does. Both UIs feed it pointer positions in their own view units
 * (pixels in Compose, points in SwiftUI) together with sizes in the same units, and draw what it
 * holds; neither repeats the rules.
 */
@InternalBugReportApi
public class MarkupEditorState(public val imageWidth: Int, public val imageHeight: Int) {
    private val fullImage = MarkupRect.ofSize(imageWidth.toFloat(), imageHeight.toFloat())
    private val opList = mutableStateListOf<MarkupOp>()
    private val strokeInProgress = mutableStateListOf<MarkupPoint>()

    public val ops: List<MarkupOp> get() = opList

    /** The stroke under the finger, in image pixels; empty between strokes. */
    public val currentStroke: List<MarkupPoint> get() = strokeInProgress

    public var mode: MarkupMode by mutableStateOf(MarkupMode.Draw)
        private set

    /** The part of the image the latest crop kept. */
    public val visibleRect: MarkupRect get() = opList.visibleRect(fullImage.width, fullImage.height)

    /** The crop being dragged, in image pixels. Starts as everything currently visible. */
    public var pendingCrop: MarkupRect by mutableStateOf(fullImage)
        private set

    public val canUndo: Boolean get() = opList.isNotEmpty()
    public val canReset: Boolean get() = opList.isNotEmpty() || pendingCrop != visibleRect

    public fun undo() {
        if (opList.isEmpty()) return
        opList.removeAt(opList.lastIndex)
        pendingCrop = visibleRect
    }

    public fun reset() {
        opList.clear()
        pendingCrop = fullImage
    }

    public fun selectDraw() {
        // Leaving crop mode keeps the crop the user framed: what was dimmed is cut.
        if (mode == MarkupMode.Crop) applyPendingCrop()
        mode = MarkupMode.Draw
    }

    public fun selectCrop() {
        pendingCrop = visibleRect
        mode = MarkupMode.Crop
    }

    /** What to bake when the user is done; a crop still being framed counts. */
    public fun finish(): List<MarkupOp> {
        if (mode == MarkupMode.Crop) applyPendingCrop()
        return opList.toList()
    }

    /**
     * How the visible part of the image sits in a view of [viewWidth] x [viewHeight] with [inset] on
     * every side; null until the view has a size.
     */
    public fun layout(viewWidth: Float, viewHeight: Float, inset: Float): FitTransform? {
        if (viewWidth <= 0f || viewHeight <= 0f) return null
        return FitTransform(visibleRect, MarkupRect(inset, inset, viewWidth - inset, viewHeight - inset))
    }

    // ---- One drag: start, moves, end. Everything in the transform's view units. ----

    private var gestureTransform: FitTransform? = null
    private var gestureHandle: CropHandle? = null
    private var gestureRect: MarkupRect = fullImage
    private var gestureLast: MarkupPoint = MarkupPoint(0f, 0f)
    private var gestureStrokeWidth: Float = 0f
    private var gestureColor: Int = 0
    private var gestureMinCrop: Float = 0f

    /**
     * A pointer went down at ([x], [y]). Draw mode starts a stroke there, so a tap leaves a dot; crop
     * mode grabs the handle within [touchRadius], if any. Returns whether the drag is taken.
     */
    public fun startDrag(
        x: Float,
        y: Float,
        transform: FitTransform,
        penWidth: Float,
        penColorArgb: Int,
        touchRadius: Float,
        minCropSize: Float,
    ): Boolean {
        val point = MarkupPoint(x, y)
        gestureTransform = transform
        gestureLast = point
        return when (mode) {
            MarkupMode.Draw -> {
                gestureStrokeWidth = penWidth / transform.scale
                gestureColor = penColorArgb
                strokeInProgress.clear()
                strokeInProgress.add(transform.toImage(point))
                true
            }
            MarkupMode.Crop -> {
                val handle = hitCropHandle(transform.toScreen(pendingCrop), point, touchRadius)
                gestureHandle = handle
                gestureRect = pendingCrop
                gestureMinCrop = minCropSize / transform.scale
                if (handle == null) gestureTransform = null
                handle != null
            }
        }
    }

    public fun drag(x: Float, y: Float) {
        val transform = gestureTransform ?: return
        val point = MarkupPoint(x, y)
        when (mode) {
            MarkupMode.Draw -> strokeInProgress.add(transform.toImage(point))
            MarkupMode.Crop -> {
                val handle = gestureHandle ?: return
                // Accumulated here: several moves can arrive before a UI reads pendingCrop back.
                gestureRect = dragCropRect(gestureRect, handle, (point - gestureLast) / transform.scale, transform.source, gestureMinCrop)
                pendingCrop = gestureRect
            }
        }
        gestureLast = point
    }

    /** The pointer went up: a stroke becomes an undoable step. */
    public fun endDrag() {
        if (gestureTransform != null && mode == MarkupMode.Draw && strokeInProgress.isNotEmpty()) {
            opList.add(MarkupOp.Stroke(strokeInProgress.toList(), gestureStrokeWidth, gestureColor))
        }
        clearGesture()
    }

    /** The drag was taken away (a system gesture, the window lost focus): nothing is recorded. */
    public fun cancelDrag() {
        clearGesture()
    }

    private fun clearGesture() {
        strokeInProgress.clear()
        gestureTransform = null
        gestureHandle = null
    }

    private fun applyPendingCrop() {
        val snapped = pendingCrop.snappedTo(fullImage.width, fullImage.height)
        if (snapped != visibleRect && snapped.width >= 1f && snapped.height >= 1f) {
            opList.add(MarkupOp.Crop(snapped))
        }
        pendingCrop = visibleRect
    }
}
