package app.vocalpitch.detector

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.roundToInt

@Composable
fun PitchChart(
    samples: List<PitchSample>,
    playhead: Double?,
    followLive: Boolean,
    elapsed: Double,
    timeOrigin: Double,
    secondsVisible: Double,
    midiCenter: Double,
    semitonesVisible: Double,
    topInset: Float,
    bottomInset: Float,
    onViewportChange: (timeOrigin: Double, secondsVisible: Double, midiCenter: Double, semitonesVisible: Double) -> Unit,
    modifier: Modifier = Modifier,
) {
    val textMeasurer = rememberTextMeasurer()
    val gridColor = MaterialTheme.colorScheme.onSurface
    val labelColor = MaterialTheme.colorScheme.onSurfaceVariant
    val curveColor = MaterialTheme.colorScheme.primary
    val canvasColor = MaterialTheme.colorScheme.background
    val labelStyle = TextStyle(color = labelColor, fontSize = 11.sp)

    Canvas(
        modifier = modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background)
            .pointerInput(timeOrigin, secondsVisible, midiCenter, semitonesVisible, topInset, bottomInset) {
                detectTransformGestures { _, pan, zoom, _ ->
                    val plotWidth = max(1f, size.width - 60.dp.toPx() - 8.dp.toPx())
                    val plotHeight = max(1f, size.height - topInset - bottomInset)
                    val nextOrigin = (timeOrigin - pan.x / plotWidth * secondsVisible).coerceAtLeast(0.0)
                    val nextMidi = (midiCenter + pan.y / plotHeight * semitonesVisible).coerceIn(36.0, 96.0)
                    val nextSeconds = (secondsVisible / zoom).coerceIn(2.0, 24.0)
                    val nextSemitones = (semitonesVisible / zoom).coerceIn(8.0, 48.0)
                    onViewportChange(nextOrigin, nextSeconds, nextMidi, nextSemitones)
                }
            },
    ) {
        val keyboardWidth = 54.dp.toPx()
        val plotLeft = 60.dp.toPx()
        val plotTop = topInset
        val plotWidth = size.width - plotLeft - 8.dp.toPx()
        val plotHeight = max(1f, size.height - topInset - bottomInset)
        val origin = if (followLive) max(0.0, elapsed - secondsVisible * 0.82) else timeOrigin
        val midiTop = midiCenter + semitonesVisible / 2
        val midiBottom = midiCenter - semitonesVisible / 2
        val rowHeight = plotHeight / semitonesVisible.toFloat()

        fun y(midi: Double) = plotTop + ((midiTop - midi) / semitonesVisible * plotHeight).toFloat()
        fun x(time: Double) = plotLeft + ((time - origin) / secondsVisible * plotWidth).toFloat()

        val midiAtScreenTop = midiTop + plotTop / max(rowHeight, 1f)
        val midiAtScreenBottom = midiBottom - (size.height - plotTop - plotHeight) / max(rowHeight, 1f)
        val firstMidi = floor(midiAtScreenBottom).toInt()
        val lastMidi = ceil(midiAtScreenTop).toInt()
        val dark = curveColor == MonitorPalette.darkCurve
        val whiteKey = if (dark) MonitorPalette.darkWhiteKey else MonitorPalette.lightWhiteKey
        val blackKey = if (dark) MonitorPalette.darkBlackKey else MonitorPalette.lightBlackKey
        val highlightMidi = highlightedMidi(samples, playhead)
        drawRect(
            canvasColor,
            topLeft = Offset(0f, plotTop),
            size = Size(keyboardWidth, plotHeight),
        )
        clipRect(left = 0f, top = plotTop, right = keyboardWidth, bottom = plotTop + plotHeight) {
            for (midi in firstMidi..lastMidi) {
                val yy = y(midi.toDouble())
                if (yy < plotTop - rowHeight / 2 || yy > plotTop + plotHeight + rowHeight / 2) continue
                val black = PitchMath.isBlackKey(midi)
                val inset = minOf(1f, rowHeight * 0.08f)
                val keyWidth = if (black) keyboardWidth * 0.62f else keyboardWidth
                val keyTop = yy - rowHeight / 2 + inset
                val keyHeight = max(1f, rowHeight - inset * 2)
                drawRect(
                    color = if (black) blackKey else whiteKey,
                    topLeft = Offset(0f, keyTop),
                    size = Size(keyWidth, keyHeight),
                )
                if (highlightMidi == midi) {
                    drawRect(
                        color = curveColor.copy(alpha = 0.42f),
                        topLeft = Offset(0f, keyTop),
                        size = Size(keyWidth, keyHeight),
                    )
                }
                val isC = ((midi % 12) + 12) % 12 == 0
                if (rowHeight >= 16.dp.toPx() && (isC || rowHeight >= 34.dp.toPx())) {
                    val labelPx = rowHeight * 0.42f
                    val keyLabelStyle = labelStyle.copy(
                        color = if (black) Color.White.copy(alpha = 0.92f) else MonitorPalette.lightInk.copy(alpha = 0.78f),
                        fontSize = if (labelPx < 11.sp.toPx()) labelPx.toSp() else 11.sp,
                    )
                    val label = textMeasurer.measure(PitchMath.noteName(midi.toDouble()), keyLabelStyle)
                    val labelX = if (black) keyWidth - label.size.width - 4.dp.toPx() else keyboardWidth - label.size.width - 6.dp.toPx()
                    drawText(label, topLeft = Offset(labelX, yy - label.size.height / 2f))
                }
            }
        }
        drawLine(
            color = gridColor.copy(alpha = 0.16f),
            start = Offset(keyboardWidth, plotTop),
            end = Offset(keyboardWidth, plotTop + plotHeight),
            strokeWidth = 1f,
        )
        for (midi in firstMidi..lastMidi) {
            val yy = y(midi.toDouble())
            if (PitchMath.isBlackKey(midi)) {
                drawRect(
                    color = gridColor.copy(alpha = 0.05f),
                    topLeft = Offset(plotLeft, yy - rowHeight / 2),
                    size = Size(size.width - plotLeft, rowHeight),
                )
            }
            val isC = ((midi % 12) + 12) % 12 == 0
            drawLine(
                color = gridColor.copy(alpha = if (isC) 0.28f else 0.1f),
                start = Offset(plotLeft, yy),
                end = Offset(size.width, yy),
                strokeWidth = if (isC) 1.4f else 0.7f,
            )
        }

        val firstSecond = floor(origin).toInt()
        val lastSecond = ceil(origin + secondsVisible).toInt()
        for (second in firstSecond..lastSecond) {
            if (second < 0) continue
            val xx = x(second.toDouble())
            drawLine(
                color = gridColor.copy(alpha = 0.12f),
                start = Offset(xx, plotTop),
                end = Offset(xx, plotTop + plotHeight),
                strokeWidth = 1f,
            )
            if (xx >= plotLeft + 16.dp.toPx() && xx <= plotLeft + plotWidth - 8.dp.toPx()) {
                val label = textMeasurer.measure("${second}s", labelStyle)
                drawText(
                    label,
                    topLeft = Offset(xx - label.size.width / 2f, plotTop + plotHeight - label.size.height - 4.dp.toPx()),
                )
            }
        }

        val path = Path()
        var drawing = false
        var previousTime = -1.0
        samples.forEach { sample ->
            val midi = sample.midi
            if (midi == null) {
                drawing = false
            } else {
                val point = Offset(x(sample.time), y(midi))
                if (!drawing || sample.time - previousTime > 0.12) {
                    path.moveTo(point.x, point.y)
                    drawing = true
                } else {
                    path.lineTo(point.x, point.y)
                }
                previousTime = sample.time
            }
        }
        drawPath(path, curveColor, style = Stroke(width = 6f, cap = StrokeCap.Round))

        playhead?.let { head ->
            val xx = x(head)
            val playheadColor = if (curveColor == MonitorPalette.darkCurve) {
                MonitorPalette.darkRecord
            } else {
                MonitorPalette.lightRecord
            }
            if (xx >= plotLeft && xx <= plotLeft + plotWidth) {
                drawLine(playheadColor.copy(alpha = 0.9f), Offset(xx, plotTop), Offset(xx, plotTop + plotHeight), 2.4f)
            }
        }
    }
}

private fun highlightedMidi(samples: List<PitchSample>, playhead: Double?): Int? {
    if (playhead != null) {
        val nearest = samples.minByOrNull { kotlin.math.abs(it.time - playhead) }
        nearest?.midi?.let { return it.roundToInt() }
    }
    return samples.lastOrNull { it.midi != null }?.midi?.roundToInt()
}
