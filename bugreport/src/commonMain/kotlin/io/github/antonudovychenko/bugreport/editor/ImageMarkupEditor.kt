package io.github.antonudovychenko.bugreport.editor

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.drag
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Undo
import androidx.compose.material.icons.filled.Crop
import androidx.compose.material.icons.filled.Draw
import androidx.compose.material.icons.filled.RestartAlt
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import io.github.antonudovychenko.bugreport.BugReportConfig
import io.github.antonudovychenko.bugreport.core.FitTransform
import io.github.antonudovychenko.bugreport.core.MarkupEditorState
import io.github.antonudovychenko.bugreport.core.MarkupMode
import io.github.antonudovychenko.bugreport.core.MarkupOp
import io.github.antonudovychenko.bugreport.core.MarkupPoint
import androidx.compose.ui.graphics.toArgb
import io.github.antonudovychenko.bugreport.internal.LocalBugReportStrings
import io.github.antonudovychenko.bugreport.internal.bugReportStrings
import io.github.antonudovychenko.bugreport.internal.FullScreenDialogSystemBars
import io.github.antonudovychenko.bugreport.internal.fullScreenDialogProperties
import kotlin.math.roundToInt

private val ImageInset = 16.dp
private val CropTouchRadius = 24.dp
private val CropMinSize = 48.dp

/** Test tag of the editor's drawing surface. */
public const val ImageMarkupEditorCanvasTag: String = "bugreport-markup-canvas"

/**
 * A full-screen editor for marking up an image: freehand pen strokes to circle a problem, and a
 * crop to cut away what does not matter (or what is private). Every step can be undone.
 *
 * [onDone] receives a new bitmap with the crop applied and the strokes baked in, or [image] itself
 * when nothing was changed; [onCancel] discards everything.
 *
 * Usable on its own, outside a bug report — it depends on nothing else in this library.
 */
@Composable
public fun ImageMarkupEditor(
    image: ImageBitmap,
    onDone: (ImageBitmap) -> Unit,
    onCancel: () -> Unit,
    penColor: Color = BugReportConfig.DefaultPenColor,
    penWidth: Dp = 4.dp,
) {
    // Resolved outside the dialog, as BugReportHost does for its own dialogs (see BugReportStrings).
    val strings = bugReportStrings()
    Dialog(
        onDismissRequest = onCancel,
        properties = fullScreenDialogProperties(),
    ) {
        CompositionLocalProvider(LocalBugReportStrings provides strings) {
            FullScreenDialogSystemBars(lightBackground = false)
            Surface(modifier = Modifier.fillMaxSize(), color = Color.Black) {
                ImageMarkupEditorContent(
                    image = image,
                    onDone = onDone,
                    onCancel = onCancel,
                    penColor = penColor,
                    penWidth = penWidth,
                )
            }
        }
    }
}

@Composable
internal fun ImageMarkupEditorContent(
    image: ImageBitmap,
    onDone: (ImageBitmap) -> Unit,
    onCancel: () -> Unit,
    penColor: Color,
    penWidth: Dp,
) {
    // The rules — undo stack, crop framing, what a drag does — are shared with the SwiftUI editor.
    val state = remember(image) { MarkupEditorState(image.width, image.height) }
    var canvasSize by remember { mutableStateOf(IntSize.Zero) }
    val visible = state.visibleRect

    val density = LocalDensity.current
    val insetPx = with(density) { ImageInset.toPx() }
    val transform = remember(visible, canvasSize, insetPx) {
        state.layout(canvasSize.width.toFloat(), canvasSize.height.toFloat(), insetPx)
    }
    // Gesture handlers outlive recomposition, so they read the latest transform through this.
    val latestTransform by rememberUpdatedState(transform)
    val penWidthPx = with(density) { penWidth.toPx() }
    val penColorArgb = penColor.toArgb()

    // The black background runs under the system bars; the controls and the image stay clear of
    // them and of a notch (on iOS, the safe area).
    Column(
        modifier = Modifier
            .fillMaxSize()
            .windowInsetsPadding(WindowInsets.systemBars.union(WindowInsets.displayCutout)),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = 8.dp, vertical = 4.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            TextButton(onClick = onCancel) {
                Text(bugReportStrings().cancel, color = Color.White)
            }
            Row {
                EditorIconButton(
                    icon = Icons.AutoMirrored.Filled.Undo,
                    description = bugReportStrings().undo,
                    enabled = state.canUndo,
                    onClick = state::undo,
                )
                EditorIconButton(
                    icon = Icons.Default.RestartAlt,
                    description = bugReportStrings().reset,
                    enabled = state.canReset,
                    onClick = state::reset,
                )
            }
            TextButton(onClick = { onDone(renderMarkup(image, state.finish())) }) {
                Text(bugReportStrings().done, color = Color.White)
            }
        }

        Canvas(
            modifier = Modifier
                .fillMaxWidth()
                .weight(1f)
                .testTag(ImageMarkupEditorCanvasTag)
                .onSizeChanged { canvasSize = it }
                .pointerInput(state) {
                    // Hand-rolled rather than detectDragGestures: that reports a drag only once it
                    // passes the touch slop, so every stroke lost its first ~8 dp and the crop
                    // handle was hit-tested where the slop ended instead of where the finger went
                    // down. Here both start at the down position, and a tap leaves a dot.
                    awaitEachGesture {
                        val down = awaitFirstDown()
                        val t = latestTransform ?: return@awaitEachGesture
                        val taken = state.startDrag(
                            x = down.position.x,
                            y = down.position.y,
                            transform = t,
                            penWidth = penWidthPx,
                            penColorArgb = penColorArgb,
                            touchRadius = CropTouchRadius.toPx(),
                            minCropSize = CropMinSize.toPx(),
                        )
                        if (!taken) return@awaitEachGesture
                        down.consume()
                        val released = drag(down.id) { change ->
                            change.consume()
                            state.drag(change.position.x, change.position.y)
                        }
                        if (released) state.endDrag() else state.cancelDrag()
                    }
                },
        ) {
            val t = transform ?: return@Canvas
            val destination = t.destination
            drawImage(
                image = image,
                srcOffset = IntOffset(visible.left.roundToInt(), visible.top.roundToInt()),
                srcSize = IntSize(visible.width.roundToInt(), visible.height.roundToInt()),
                dstOffset = IntOffset(destination.left.roundToInt(), destination.top.roundToInt()),
                dstSize = IntSize(destination.width.roundToInt(), destination.height.roundToInt()),
            )
            clipRect(destination.left, destination.top, destination.right, destination.bottom) {
                state.ops.forEach { op -> if (op is MarkupOp.Stroke) drawStroke(op.points, op.width, Color(op.colorArgb), t) }
                val current = state.currentStroke
                if (current.isNotEmpty()) drawStroke(current, penWidthPx / t.scale, penColor, t)
            }
            if (state.mode == MarkupMode.Crop) drawCropOverlay(t.toScreen(state.pendingCrop).toRect(), destination.toRect())
        }

        Text(
            text = if (state.mode == MarkupMode.Draw) bugReportStrings().drawHint else bugReportStrings().cropHint,
            style = MaterialTheme.typography.bodySmall,
            color = Color.White,
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp),
        )

        Row(
            modifier = Modifier.fillMaxWidth().padding(bottom = 12.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterHorizontally),
        ) {
            ModeButton(
                icon = Icons.Default.Draw,
                label = bugReportStrings().draw,
                selected = state.mode == MarkupMode.Draw,
                onClick = state::selectDraw,
            )
            ModeButton(
                icon = Icons.Default.Crop,
                label = bugReportStrings().crop,
                selected = state.mode == MarkupMode.Crop,
                onClick = state::selectCrop,
            )
        }
    }
}

private fun DrawScope.drawStroke(points: List<MarkupPoint>, imageWidth: Float, color: Color, t: FitTransform) {
    if (points.isEmpty()) return
    val width = imageWidth * t.scale
    if (points.size == 1) {
        drawCircle(color, radius = width / 2f, center = t.toScreen(points.first()).toOffset())
        return
    }
    drawPath(
        path = strokePath(points) { t.toScreen(it).toOffset() },
        color = color,
        style = Stroke(width = width, cap = StrokeCap.Round, join = StrokeJoin.Round),
    )
}

private fun DrawScope.drawCropOverlay(crop: Rect, image: Rect) {
    val scrim = Color.Black.copy(alpha = 0.6f)
    drawRect(scrim, Offset(image.left, image.top), Size(image.width, crop.top - image.top))
    drawRect(scrim, Offset(image.left, crop.bottom), Size(image.width, image.bottom - crop.bottom))
    drawRect(scrim, Offset(image.left, crop.top), Size(crop.left - image.left, crop.height))
    drawRect(scrim, Offset(crop.right, crop.top), Size(image.right - crop.right, crop.height))

    val guide = Color.White.copy(alpha = 0.45f)
    val thin = 1.dp.toPx()
    for (step in 1..2) {
        val x = crop.left + crop.width * step / 3f
        val y = crop.top + crop.height * step / 3f
        drawLine(guide, Offset(x, crop.top), Offset(x, crop.bottom), thin)
        drawLine(guide, Offset(crop.left, y), Offset(crop.right, y), thin)
    }
    drawRect(Color.White, crop.topLeft, crop.size, style = Stroke(width = thin))

    // L-shaped corner grips and short edge bars mark what can be dragged.
    val grip = 3.dp.toPx()
    val arm = minOf(20.dp.toPx(), crop.width / 3f, crop.height / 3f)
    val corners = listOf(
        crop.topLeft to Offset(1f, 1f),
        crop.topRight to Offset(-1f, 1f),
        crop.bottomRight to Offset(-1f, -1f),
        crop.bottomLeft to Offset(1f, -1f),
    )
    corners.forEach { (corner, direction) ->
        drawLine(Color.White, corner, corner + Offset(arm * direction.x, 0f), grip, StrokeCap.Square)
        drawLine(Color.White, corner, corner + Offset(0f, arm * direction.y), grip, StrokeCap.Square)
    }
    val bar = arm / 2f
    val center = crop.center
    drawLine(Color.White, Offset(center.x - bar, crop.top), Offset(center.x + bar, crop.top), grip)
    drawLine(Color.White, Offset(center.x - bar, crop.bottom), Offset(center.x + bar, crop.bottom), grip)
    drawLine(Color.White, Offset(crop.left, center.y - bar), Offset(crop.left, center.y + bar), grip)
    drawLine(Color.White, Offset(crop.right, center.y - bar), Offset(crop.right, center.y + bar), grip)
}

@Composable
private fun EditorIconButton(icon: ImageVector, description: String, enabled: Boolean, onClick: () -> Unit) {
    IconButton(onClick = onClick, enabled = enabled) {
        Icon(icon, contentDescription = description, tint = if (enabled) Color.White else Color.Gray)
    }
}

@Composable
private fun ModeButton(icon: ImageVector, label: String, selected: Boolean, onClick: () -> Unit) {
    val shape = RoundedCornerShape(12.dp)
    Column(
        modifier = Modifier
            .clip(shape)
            .background(if (selected) Color.White.copy(alpha = 0.18f) else Color.Transparent, shape)
            .clickable(onClick = onClick)
            .padding(horizontal = 20.dp, vertical = 8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Icon(icon, contentDescription = null, tint = Color.White, modifier = Modifier.size(24.dp))
        Box(Modifier.padding(top = 2.dp)) {
            Text(label, color = Color.White, style = MaterialTheme.typography.labelMedium)
        }
    }
}
