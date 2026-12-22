package io.github.antonudovychenko.bugreport.core

import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.min

/*
 * The image editor's document model. Every coordinate here is in pixels of the ORIGINAL image, never
 * of the screen: a stroke drawn before a crop stays exactly where it was drawn, a crop can be undone
 * without losing the strokes outside it, and a window resize or rotation cannot shift anything.
 * Screen coordinates exist only inside [FitTransform], at the moment of drawing or hit-testing.
 *
 * Plain classes rather than Compose's Offset/Rect: these cross into Swift, where value classes
 * would arrive as packed longs.
 */

/** A point, in image pixels or view units depending on where it is used. */
@InternalBugReportApi
public data class MarkupPoint(val x: Float, val y: Float) {
    public operator fun minus(other: MarkupPoint): MarkupPoint = MarkupPoint(x - other.x, y - other.y)
    public operator fun div(factor: Float): MarkupPoint = MarkupPoint(x / factor, y / factor)
}

/** An axis-aligned rectangle; [right] and [bottom] are exclusive edges, as in Compose's Rect. */
@InternalBugReportApi
public data class MarkupRect(val left: Float, val top: Float, val right: Float, val bottom: Float) {
    val width: Float get() = right - left
    val height: Float get() = bottom - top
    val center: MarkupPoint get() = MarkupPoint((left + right) / 2f, (top + bottom) / 2f)

    public fun contains(point: MarkupPoint): Boolean =
        point.x >= left && point.x < right && point.y >= top && point.y < bottom

    public fun translate(dx: Float, dy: Float): MarkupRect = MarkupRect(left + dx, top + dy, right + dx, bottom + dy)

    /** Rounds outwards to whole pixels and clips to an image of [width] x [height], so baking matches display. */
    public fun snappedTo(width: Float, height: Float): MarkupRect = MarkupRect(
        left = floor(left).coerceIn(0f, width),
        top = floor(top).coerceIn(0f, height),
        right = ceil(right).coerceIn(0f, width),
        bottom = ceil(bottom).coerceIn(0f, height),
    )

    public companion object {
        public fun ofSize(width: Float, height: Float): MarkupRect = MarkupRect(0f, 0f, width, height)
    }
}

/** One undoable step. */
@InternalBugReportApi
public sealed interface MarkupOp {
    /**
     * A freehand line. [width] is in image pixels so it bakes at the thickness it was drawn;
     * [colorArgb] is 0xAARRGGBB.
     */
    public class Stroke(public val points: List<MarkupPoint>, public val width: Float, public val colorArgb: Int) : MarkupOp

    /** Keep only [rect]; always integral and inside the image (see [MarkupRect.snappedTo]). */
    public class Crop(public val rect: MarkupRect) : MarkupOp
}

/** The part of an image of [width] x [height] the latest crop kept, or all of it. */
@InternalBugReportApi
public fun List<MarkupOp>.visibleRect(width: Float, height: Float): MarkupRect =
    (lastOrNull { it is MarkupOp.Crop } as MarkupOp.Crop?)?.rect ?: MarkupRect.ofSize(width, height)

/**
 * Fits [source] (a region of the image) into [box] (view units) the way an aspect-fit image would —
 * centred, letterboxed, aspect preserved — and maps points between the two spaces.
 */
@InternalBugReportApi
public class FitTransform(public val source: MarkupRect, box: MarkupRect) {
    public val scale: Float =
        if (source.width <= 0f || source.height <= 0f) 1f
        else min(box.width / source.width, box.height / source.height)
    private val originX = box.left + (box.width - source.width * scale) / 2f
    private val originY = box.top + (box.height - source.height * scale) / 2f

    public fun toScreen(point: MarkupPoint): MarkupPoint =
        MarkupPoint((point.x - source.left) * scale + originX, (point.y - source.top) * scale + originY)

    public fun toImage(point: MarkupPoint): MarkupPoint =
        MarkupPoint((point.x - originX) / scale + source.left, (point.y - originY) / scale + source.top)

    public fun toScreen(rect: MarkupRect): MarkupRect {
        val topLeft = toScreen(MarkupPoint(rect.left, rect.top))
        val bottomRight = toScreen(MarkupPoint(rect.right, rect.bottom))
        return MarkupRect(topLeft.x, topLeft.y, bottomRight.x, bottomRight.y)
    }

    /** Where [source] lands on screen. */
    public val destination: MarkupRect get() = toScreen(source)
}

/** What a drag on the crop overlay moves. */
@InternalBugReportApi
public enum class CropHandle { TopLeft, Top, TopRight, Right, BottomRight, Bottom, BottomLeft, Left, Move }

/**
 * Which part of [rect] (screen units) a touch at [point] grabs. Corners win over edges so the
 * small corner targets stay reachable; inside the rectangle moves it; outside grabs nothing.
 */
@InternalBugReportApi
public fun hitCropHandle(rect: MarkupRect, point: MarkupPoint, touchRadius: Float): CropHandle? {
    fun near(a: Float, b: Float) = abs(a - b) <= touchRadius
    val left = near(point.x, rect.left)
    val right = near(point.x, rect.right)
    val top = near(point.y, rect.top)
    val bottom = near(point.y, rect.bottom)
    val withinX = point.x >= rect.left - touchRadius && point.x <= rect.right + touchRadius
    val withinY = point.y >= rect.top - touchRadius && point.y <= rect.bottom + touchRadius
    return when {
        left && top -> CropHandle.TopLeft
        right && top -> CropHandle.TopRight
        right && bottom -> CropHandle.BottomRight
        left && bottom -> CropHandle.BottomLeft
        top && withinX -> CropHandle.Top
        bottom && withinX -> CropHandle.Bottom
        left && withinY -> CropHandle.Left
        right && withinY -> CropHandle.Right
        rect.contains(point) -> CropHandle.Move
        else -> null
    }
}

/**
 * Applies a drag of [delta] (image pixels) on [handle] to [rect], keeping the result inside
 * [bounds] and at least [minSize] on each side (or as large as [bounds] allows, if smaller).
 */
@InternalBugReportApi
public fun dragCropRect(rect: MarkupRect, handle: CropHandle, delta: MarkupPoint, bounds: MarkupRect, minSize: Float): MarkupRect {
    if (handle == CropHandle.Move) {
        val dx = delta.x.clamp(bounds.left - rect.left, bounds.right - rect.right)
        val dy = delta.y.clamp(bounds.top - rect.top, bounds.bottom - rect.bottom)
        return rect.translate(dx, dy)
    }
    val min = min(minSize, min(bounds.width, bounds.height))
    var left = rect.left
    var top = rect.top
    var right = rect.right
    var bottom = rect.bottom
    if (handle in LeftHandles) left = (left + delta.x).clamp(bounds.left, right - min)
    if (handle in RightHandles) right = (right + delta.x).clamp(left + min, bounds.right)
    if (handle in TopHandles) top = (top + delta.y).clamp(bounds.top, bottom - min)
    if (handle in BottomHandles) bottom = (bottom + delta.y).clamp(top + min, bounds.bottom)
    return MarkupRect(left, top, right, bottom)
}

private val LeftHandles = setOf(CropHandle.TopLeft, CropHandle.Left, CropHandle.BottomLeft)
private val RightHandles = setOf(CropHandle.TopRight, CropHandle.Right, CropHandle.BottomRight)
private val TopHandles = setOf(CropHandle.TopLeft, CropHandle.Top, CropHandle.TopRight)
private val BottomHandles = setOf(CropHandle.BottomLeft, CropHandle.Bottom, CropHandle.BottomRight)

/** `coerceIn` that tolerates an empty range (it then pins to [low]) instead of throwing. */
private fun Float.clamp(low: Float, high: Float): Float = if (low >= high) low else coerceIn(low, high)
