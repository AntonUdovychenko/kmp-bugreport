package io.github.antonudovychenko.bugreport.editor

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Canvas
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.PaintingStyle
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import io.github.antonudovychenko.bugreport.core.MarkupOp
import io.github.antonudovychenko.bugreport.core.MarkupPoint
import io.github.antonudovychenko.bugreport.core.MarkupRect
import io.github.antonudovychenko.bugreport.core.visibleRect

/*
 * Compose drawing for the shared markup model (bugreport-core's MarkupEditorState and MarkupOp,
 * whose coordinates are pixels of the original image).
 */

internal fun MarkupPoint.toOffset(): Offset = Offset(x, y)

internal fun MarkupRect.toRect(): Rect = Rect(left, top, right, bottom)

/** The path of a stroke, with every point passed through [map]. */
internal inline fun strokePath(points: List<MarkupPoint>, map: (MarkupPoint) -> Offset): Path = Path().apply {
    val start = map(points.first())
    moveTo(start.x, start.y)
    for (index in 1 until points.size) {
        val point = map(points[index])
        lineTo(point.x, point.y)
    }
}

/**
 * Bakes [ops] into a new bitmap: the visible (cropped) region of [original] with every stroke drawn
 * over it. Returns [original] itself when there is nothing to apply.
 */
internal fun renderMarkup(original: ImageBitmap, ops: List<MarkupOp>): ImageBitmap {
    val imageWidth = original.width.toFloat()
    val imageHeight = original.height.toFloat()
    val visible = ops.visibleRect(imageWidth, imageHeight).snappedTo(imageWidth, imageHeight)
    val strokes = ops.filterIsInstance<MarkupOp.Stroke>().filter { it.points.isNotEmpty() }
    val isFullImage = visible.width.toInt() == original.width && visible.height.toInt() == original.height
    if (strokes.isEmpty() && isFullImage) return original

    val width = visible.width.toInt().coerceAtLeast(1)
    val height = visible.height.toInt().coerceAtLeast(1)
    val output = ImageBitmap(width, height)
    val canvas = Canvas(output)
    canvas.drawImageRect(
        image = original,
        srcOffset = IntOffset(visible.left.toInt(), visible.top.toInt()),
        srcSize = IntSize(width, height),
        dstOffset = IntOffset.Zero,
        dstSize = IntSize(width, height),
        paint = Paint(),
    )
    canvas.translate(-visible.left, -visible.top)
    strokes.forEach { stroke ->
        val color = Color(stroke.colorArgb)
        if (stroke.points.size == 1) {
            canvas.drawCircle(stroke.points.first().toOffset(), stroke.width / 2f, Paint().apply {
                this.color = color
                style = PaintingStyle.Fill
                isAntiAlias = true
            })
        } else {
            canvas.drawPath(strokePath(stroke.points) { it.toOffset() }, Paint().apply {
                this.color = color
                style = PaintingStyle.Stroke
                strokeWidth = stroke.width
                strokeCap = StrokeCap.Round
                strokeJoin = StrokeJoin.Round
                isAntiAlias = true
            })
        }
    }
    return output
}
