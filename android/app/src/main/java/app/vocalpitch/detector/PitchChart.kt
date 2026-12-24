package app.vocalpitch.detector

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.positionChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.TextStyle
import android.view.HapticFeedbackConstants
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
    keyboardWidthDp: Int = 36,
    lockVertical: Boolean = false,
    beatGridEnabled: Boolean = false,
    metronomeBPM: Double = 80.0,
    beatsPerBar: Int = 4,
    guideNotes: List<GuideNote> = emptyList(),
    onViewportChange: (timeOrigin: Double, secondsVisible: Double, midiCenter: Double, semitonesVisible: Double) -> Unit,
    onKeyDown: (Int) -> Unit = {},
    onKeyUp: () -> Unit = {},
    modifier: Modifier = Modifier,
) {
    val textMeasurer = rememberTextMeasurer()
    val view = LocalView.current
    val density = LocalDensity.current
    var pressedMidi by remember { mutableStateOf<Int?>(null) }
    val latestOrigin by rememberUpdatedState(timeOrigin)
    val latestSeconds by rememberUpdatedState(secondsVisible)
    val latestMidiCenter by rememberUpdatedState(midiCenter)
    val latestSemitones by rememberUpdatedState(semitonesVisible)
    val latestTopInset by rememberUpdatedState(topInset)
    val latestBottomInset by rememberUpdatedState(bottomInset)
    val latestLockVertical by rememberUpdatedState(lockVertical)
    val latestKeyDown by rememberUpdatedState(onKeyDown)
    val latestKeyUp by rememberUpdatedState(onKeyUp)
    val latestViewportChange by rememberUpdatedState(onViewportChange)
    val latestKeyboardWidthDp by rememberUpdatedState(keyboardWidthDp)
    val gridColor = MaterialTheme.colorScheme.onSurface
    val labelColor = MaterialTheme.colorScheme.onSurfaceVariant
    val curveColor = MaterialTheme.colorScheme.primary
    val labelStyle = TextStyle(color = labelColor, fontSize = 11.sp)

    Canvas(
        modifier = modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background)
            .pointerInput(Unit) {
                fun scaledKeyboardWidthPx(): Float {
                    val widthDp = KeyboardSize.scaledWidthDp(latestKeyboardWidthDp, latestSemitones)
                    return with(density) { widthDp.dp.toPx() }
                }
                fun keyboardHitWidthPx(): Float = max(scaledKeyboardWidthPx(), with(density) { 36.dp.toPx() })
                awaitEachGesture {
                    val down = awaitFirstDown()
                    if (down.position.x <= keyboardHitWidthPx()) {
                        var lastMidi: Int? = null
                        fun strike(y: Float) {
                            val plotHeight = max(1f, size.height - latestTopInset - latestBottomInset)
                            val midiTop = latestMidiCenter + latestSemitones / 2
                            val midi = midiTop - ((y - latestTopInset) / plotHeight) * latestSemitones
                            val key = midi.roundToInt().coerceIn(24, 96)
                            if (lastMidi == key) return
                            lastMidi = key
                            pressedMidi = key
                            view.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                            latestKeyDown(key)
                        }
                        strike(down.position.y)
                        down.consume()
                        while (true) {
                            val event = awaitPointerEvent()
                            val change = event.changes.firstOrNull { it.id == down.id } ?: break
                            if (!change.pressed) {
                                change.consume()
                                break
                            }
                            strike(change.position.y)
                            change.consume()
                        }
                        pressedMidi = null
                        latestKeyUp()
                    } else {
                        var origin = latestOrigin
                        var seconds = latestSeconds
                        var midi = latestMidiCenter
                        var semitones = latestSemitones
                        do {
                            val event = awaitPointerEvent()
                            val zoom = event.calculateZoom()
                            val pan = event.calculatePan()
                            if (pan != Offset.Zero || zoom != 1f) {
                                val plotWidth = max(1f, size.width - scaledKeyboardWidthPx() - 6.dp.toPx() - 8.dp.toPx())
                                val plotHeight = max(1f, size.height - latestTopInset - latestBottomInset)
                                origin = (origin - pan.x / plotWidth * seconds).coerceAtLeast(0.0)
                                if (!latestLockVertical) {
                                    midi = (midi + pan.y / plotHeight * semitones).coerceIn(36.0, 96.0)
                                }
                                seconds = (seconds / zoom).coerceIn(2.0, 24.0)
                                if (!latestLockVertical) {
                                    semitones = (semitones / zoom).coerceIn(8.0, 48.0)
                                }
                                latestViewportChange(origin, seconds, midi, semitones)
                            }
                            event.changes.forEach { change ->
                                if (change.positionChanged()) change.consume()
                            }
                        } while (event.changes.any { it.pressed })
                    }
                }
            },
    ) {
        val keyboardWidth = KeyboardSize.scaledWidthDp(keyboardWidthDp, semitonesVisible).dp.toPx()
        val plotLeft = keyboardWidth + 6.dp.toPx()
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
        val highlightMidi = pressedMidi ?: highlightedMidi(samples, playhead)
        val keyBed = if (dark) MonitorPalette.darkKeyBed else MonitorPalette.lightKeyBed
        drawRect(
            keyBed,
            topLeft = Offset(0f, plotTop),
            size = Size(keyboardWidth, plotHeight),
        )
        clipRect(left = 0f, top = plotTop, right = keyboardWidth, bottom = plotTop + plotHeight) {
            val detailed = rowHeight >= 12.dp.toPx()
            for (midi in firstMidi..lastMidi) {
                if (PitchMath.isBlackKey(midi)) continue
                drawWhiteKey(
                    yy = y(midi.toDouble()),
                    rowHeight = rowHeight,
                    plotTop = plotTop,
                    plotHeight = plotHeight,
                    keyboardWidth = keyboardWidth,
                    dark = dark,
                    highlighted = highlightMidi == midi,
                    pressed = pressedMidi == midi,
                    detailed = detailed,
                    curveColor = curveColor,
                )
            }
            for (midi in firstMidi..lastMidi) {
                if (!PitchMath.isBlackKey(midi)) continue
                drawBlackKey(
                    yy = y(midi.toDouble()),
                    rowHeight = rowHeight,
                    plotTop = plotTop,
                    plotHeight = plotHeight,
                    keyboardWidth = keyboardWidth,
                    dark = dark,
                    highlighted = highlightMidi == midi,
                    pressed = pressedMidi == midi,
                    detailed = detailed,
                    curveColor = curveColor,
                )
            }
            for (midi in firstMidi..lastMidi) {
                val yy = y(midi.toDouble())
                if (yy < plotTop - rowHeight / 2 || yy > plotTop + plotHeight + rowHeight / 2) continue
                val black = PitchMath.isBlackKey(midi)
                val isC = ((midi % 12) + 12) % 12 == 0
                if (rowHeight >= 16.dp.toPx() && keyboardWidth >= 34.dp.toPx() && (isC || rowHeight >= 34.dp.toPx())) {
                    val keyWidth = if (black) keyboardWidth * 0.64f else keyboardWidth - 1f
                    val labelPx = minOf(rowHeight * 0.42f, keyboardWidth * 0.28f)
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

        if (beatGridEnabled) {
            val beat = 60.0 / metronomeBPM.coerceAtLeast(40.0)
            val firstBeat = floor(origin / beat).toInt()
            val lastBeat = ceil((origin + secondsVisible) / beat).toInt()
            for (index in firstBeat..lastBeat) {
                if (index < 0) continue
                val xx = x(index * beat)
                val accent = index % beatsPerBar.coerceAtLeast(1) == 0
                drawLine(
                    color = gridColor.copy(alpha = if (accent) 0.22f else 0.1f),
                    start = Offset(xx, plotTop),
                    end = Offset(xx, plotTop + plotHeight),
                    strokeWidth = if (accent) 1.6f else 1f,
                )
                if (xx >= plotLeft + 16.dp.toPx() && xx <= plotLeft + plotWidth - 8.dp.toPx()) {
                    val text = "${index % beatsPerBar.coerceAtLeast(1) + 1}"
                    val label = textMeasurer.measure(text, labelStyle)
                    drawText(
                        label,
                        topLeft = Offset(xx - label.size.width / 2f, plotTop + plotHeight - label.size.height - 4.dp.toPx()),
                    )
                }
            }
        } else {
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
        }

        guideNotes.forEach { note ->
            val left = x(note.start)
            val right = x(note.start + note.duration)
            val yy = y(note.midi.toDouble())
            drawRoundRect(
                color = curveColor.copy(alpha = 0.22f),
                topLeft = Offset(left, yy - 3.5.dp.toPx()),
                size = Size(max(2f, right - left), 7.dp.toPx()),
                cornerRadius = androidx.compose.ui.geometry.CornerRadius(3.dp.toPx(), 3.dp.toPx()),
            )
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
        clipRect(left = plotLeft, top = plotTop, right = plotLeft + plotWidth, bottom = plotTop + plotHeight) {
            drawPath(path, curveColor, style = Stroke(width = 6f, cap = StrokeCap.Round))
        }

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

private fun DrawScope.drawWhiteKey(
    yy: Float,
    rowHeight: Float,
    plotTop: Float,
    plotHeight: Float,
    keyboardWidth: Float,
    dark: Boolean,
    highlighted: Boolean,
    pressed: Boolean,
    detailed: Boolean,
    curveColor: Color,
) {
    if (yy < plotTop - rowHeight / 2 || yy > plotTop + plotHeight + rowHeight / 2) return
    val gap = minOf(0.35f, rowHeight * 0.025f)
    val left = 0f
    val top = yy - rowHeight / 2 + gap
    val right = keyboardWidth - 0.5f
    val bottom = top + max(1f, rowHeight - gap * 2)
    val radius = if (detailed) minOf(2.4f, (bottom - top) * 0.18f) else 0f
    val path = keyPath(left, top, right, bottom, radius)
    drawPath(
        path,
        brush = Brush.linearGradient(
            colors = listOf(
                if (dark) MonitorPalette.darkWhiteKeyBack else MonitorPalette.lightWhiteKeyBack,
                if (dark) MonitorPalette.darkWhiteKeyFront else MonitorPalette.lightWhiteKeyFront,
            ),
            start = Offset(left, (top + bottom) / 2f),
            end = Offset(right, (top + bottom) / 2f),
        ),
    )
    if (detailed) {
        val seam = if (dark) MonitorPalette.darkWhiteKeySeam else MonitorPalette.lightWhiteKeySeam
        drawLine(seam.copy(alpha = 0.9f), Offset(left, bottom - 0.6f), Offset(right - radius, bottom - 0.6f), 0.7f)
        drawLine(
            Color.White.copy(alpha = if (dark) 0.28f else 0.8f),
            Offset(left, top + 0.5f),
            Offset(right - radius, top + 0.5f),
            0.6f,
        )
    }
    if (highlighted) {
        drawPath(path, curveColor.copy(alpha = if (pressed) 0.62f else 0.38f))
        drawPath(path, Color.Black.copy(alpha = if (pressed) 0.16f else if (dark) 0.08f else 0.04f))
    }
}

private fun DrawScope.drawBlackKey(
    yy: Float,
    rowHeight: Float,
    plotTop: Float,
    plotHeight: Float,
    keyboardWidth: Float,
    dark: Boolean,
    highlighted: Boolean,
    pressed: Boolean,
    detailed: Boolean,
    curveColor: Color,
) {
    if (yy < plotTop - rowHeight / 2 || yy > plotTop + plotHeight + rowHeight / 2) return
    val gap = minOf(0.35f, rowHeight * 0.025f)
    val bedTop = yy - rowHeight / 2 + gap
    val bedBottom = bedTop + max(1f, rowHeight - gap * 2)
    val bedRight = keyboardWidth - 0.5f
    val bedRadius = if (detailed) minOf(2.4f, (bedBottom - bedTop) * 0.18f) else 0f
    drawPath(
        keyPath(0f, bedTop, bedRight, bedBottom, bedRadius),
        brush = Brush.linearGradient(
            colors = listOf(
                (if (dark) MonitorPalette.darkWhiteKeyBack else MonitorPalette.lightWhiteKeyBack).copy(alpha = 0.92f),
                (if (dark) MonitorPalette.darkWhiteKeyFront else MonitorPalette.lightWhiteKeyFront).copy(alpha = 0.88f),
            ),
            start = Offset(0f, (bedTop + bedBottom) / 2f),
            end = Offset(bedRight, (bedTop + bedBottom) / 2f),
        ),
    )
    if (detailed) {
        val seam = if (dark) MonitorPalette.darkWhiteKeySeam else MonitorPalette.lightWhiteKeySeam
        drawLine(seam.copy(alpha = 0.75f), Offset(0f, bedBottom - 0.6f), Offset(bedRight - bedRadius, bedBottom - 0.6f), 0.6f)
    }
    val inset = minOf(1.6f, rowHeight * 0.14f)
    val left = 0f
    val top = yy - rowHeight / 2 + inset
    val right = keyboardWidth * 0.64f
    val bottom = top + max(1f, rowHeight - inset * 2)
    val radius = if (detailed) minOf(2.2f, (bottom - top) * 0.22f) else 0f
    if (detailed) {
        drawPath(
            keyPath(left + 0.8f, top + 1.1f, right + 0.8f, bottom + 1.1f, radius),
            Color.Black.copy(alpha = if (dark) 0.45f else 0.22f),
        )
    }
    val path = keyPath(left, top, right, bottom, radius)
    drawPath(
        path,
        brush = Brush.linearGradient(
            colors = listOf(
                if (dark) MonitorPalette.darkBlackKeyTop else MonitorPalette.lightBlackKeyTop,
                if (dark) MonitorPalette.darkBlackKeyBottom else MonitorPalette.lightBlackKeyBottom,
            ),
            start = Offset((left + right) / 2f, top),
            end = Offset((left + right) / 2f, bottom),
        ),
    )
    if (detailed) {
        drawLine(
            Color.White.copy(alpha = if (dark) 0.22f else 0.28f),
            Offset(left + 1f, top + 0.7f),
            Offset(right - radius - 1f, top + 0.7f),
            0.7f,
        )
    }
    if (highlighted) {
        drawPath(path, curveColor.copy(alpha = if (pressed) 0.7f else 0.46f))
    }
}

private fun keyPath(left: Float, top: Float, right: Float, bottom: Float, radius: Float): Path {
    val radius = minOf(radius, (bottom - top) / 2f, (right - left) / 2f)
    return Path().apply {
        if (radius <= 0.4f) {
            addRect(Rect(left, top, right, bottom))
        } else {
            moveTo(left, top)
            lineTo(right - radius, top)
            quadraticTo(right, top, right, top + radius)
            lineTo(right, bottom - radius)
            quadraticTo(right, bottom, right - radius, bottom)
            lineTo(left, bottom)
            close()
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
