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
    onViewportChange: (timeOrigin: Double, secondsVisible: Double, midiCenter: Double, semitonesVisible: Double) -> Unit,
    onKeyDown: (Int) -> Unit = {},
    onKeyUp: () -> Unit = {},
    onDragActive: (Boolean) -> Unit = {},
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
    val latestDragActive by rememberUpdatedState(onDragActive)
    val latestViewportChange by rememberUpdatedState(onViewportChange)
    val latestKeyboardWidthDp by rememberUpdatedState(keyboardWidthDp)
    val gridColor = MaterialTheme.colorScheme.onSurface
    val labelColor = MaterialTheme.colorScheme.onSurfaceVariant
    val curveColor = MaterialTheme.colorScheme.primary

    Canvas(
        modifier = modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background)
            .pointerInput(Unit) {
                fun scaledKeyboardWidthPx(): Float {
                    val screenDp = with(density) { size.width.toDp().value }
                    val widthDp = KeyboardSize.scaledWidthDp(latestKeyboardWidthDp, latestSemitones, screenDp)
                    return with(density) { widthDp.dp.toPx() }
                }
                fun keyboardHitWidthPx(): Float = max(scaledKeyboardWidthPx(), with(density) { 36.dp.toPx() })
                awaitEachGesture {
                    val down = awaitFirstDown()
                    if (down.position.x <= keyboardHitWidthPx()) {
                        var lastMidi: Int? = null
                        fun strike(x: Float, y: Float) {
                            val key = keyAt(
                                x = x,
                                y = y,
                                height = size.height.toFloat(),
                                keyboardWidth = scaledKeyboardWidthPx(),
                                midiCenter = latestMidiCenter,
                                semitonesVisible = latestSemitones,
                                topInset = latestTopInset,
                                bottomInset = latestBottomInset,
                            )
                            if (lastMidi == key) return
                            lastMidi = key
                            pressedMidi = key
                            view.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                            latestKeyDown(key)
                        }
                        strike(down.position.x, down.position.y)
                        down.consume()
                        while (true) {
                            val event = awaitPointerEvent()
                            val change = event.changes.firstOrNull { it.id == down.id } ?: break
                            if (!change.pressed) {
                                change.consume()
                                break
                            }
                            strike(change.position.x, change.position.y)
                            change.consume()
                        }
                        pressedMidi = null
                        latestKeyUp()
                    } else {
                        latestDragActive(true)
                        var origin = latestOrigin
                        var seconds = latestSeconds
                        var midi = latestMidiCenter
                        var semitones = latestSemitones
                        do {
                            val event = awaitPointerEvent()
                            val zoom = event.calculateZoom()
                            val pan = event.calculatePan()
                            if (pan != Offset.Zero || zoom != 1f) {
                                val plotWidth = max(1f, size.width - scaledKeyboardWidthPx() - 8.dp.toPx())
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
                        latestDragActive(false)
                    }
                }
            },
    ) {
        val screenWidthDp = size.width / density.density
        val axisScale = KeyboardSize.deviceScale(screenWidthDp)
        val labelStyle = TextStyle(color = labelColor, fontSize = (11f * axisScale).coerceIn(11f, 16f).sp)
        val keyboardWidth = KeyboardSize.scaledWidthDp(keyboardWidthDp, semitonesVisible, screenWidthDp).dp.toPx()
        val plotLeft = keyboardWidth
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
            topLeft = Offset(0f, 0f),
            size = Size(keyboardWidth, size.height),
        )
        clipRect(left = 0f, top = 0f, right = keyboardWidth, bottom = size.height) {
            val detailed = rowHeight >= 12.dp.toPx()
            val drawFirst = firstMidi - 2
            val drawLast = lastMidi + 2
            for (midi in drawFirst..drawLast) {
                if (PitchMath.isBlackKey(midi)) continue
                drawWhiteKey(
                    midi = midi,
                    rowHeight = rowHeight,
                    canvasHeight = size.height,
                    keyboardWidth = keyboardWidth,
                    y = { midi -> y(midi) },
                    dark = dark,
                    highlighted = highlightMidi == midi,
                    pressed = pressedMidi == midi,
                    detailed = detailed,
                    curveColor = curveColor,
                )
            }
            for (midi in drawFirst..drawLast) {
                if (!PitchMath.isBlackKey(midi)) continue
                drawBlackKey(
                    yy = y(midi.toDouble()),
                    rowHeight = rowHeight,
                    canvasHeight = size.height,
                    keyboardWidth = keyboardWidth,
                    dark = dark,
                    highlighted = highlightMidi == midi,
                    pressed = pressedMidi == midi,
                    detailed = detailed,
                    curveColor = curveColor,
                )
            }
            for (midi in drawFirst..drawLast) {
                drawNoteLabel(
                    midi = midi,
                    yy = y(midi.toDouble()),
                    rowHeight = rowHeight,
                    canvasHeight = size.height,
                    keyboardWidth = keyboardWidth,
                    textMeasurer = textMeasurer,
                    labelStyle = labelStyle,
                )
            }
        }
        drawLine(
            color = gridColor.copy(alpha = 0.16f),
            start = Offset(keyboardWidth, 0f),
            end = Offset(keyboardWidth, size.height),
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
            val beats = beatsPerBar.coerceAtLeast(1)
            val beatSpacing = (plotWidth / secondsVisible.toFloat()) * beat.toFloat()
            val labelStride = beatLabelStride(beatSpacing, beats, 22.dp.toPx())
            for (index in firstBeat..lastBeat) {
                if (index < 0) continue
                val xx = x(index * beat)
                val accent = index % beats == 0
                drawLine(
                    color = gridColor.copy(alpha = if (accent) 0.22f else 0.1f),
                    start = Offset(xx, plotTop),
                    end = Offset(xx, plotTop + plotHeight),
                    strokeWidth = if (accent) 1.6f else 1f,
                )
                if (index % labelStride == 0 && xx >= plotLeft + 16.dp.toPx() && xx <= plotLeft + plotWidth - 8.dp.toPx()) {
                    val text = "${index % beats + 1}"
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
            val widest = textMeasurer.measure("${max(lastSecond, 0)}s", labelStyle)
            val minSpacing = widest.size.width + 12.dp.toPx()
            val pixelsPerSecond = plotWidth / secondsVisible.toFloat().coerceAtLeast(0.001f)
            val step = timeLabelStep(pixelsPerSecond, minSpacing)
            for (second in firstSecond..lastSecond) {
                if (second < 0) continue
                val xx = x(second.toDouble())
                drawLine(
                    color = gridColor.copy(alpha = 0.12f),
                    start = Offset(xx, plotTop),
                    end = Offset(xx, plotTop + plotHeight),
                    strokeWidth = 1f,
                )
                if (second % step == 0 && xx >= plotLeft + 16.dp.toPx() && xx <= plotLeft + plotWidth - 8.dp.toPx()) {
                    val label = textMeasurer.measure("${second}s", labelStyle)
                    drawText(
                        label,
                        topLeft = Offset(xx - label.size.width / 2f, plotTop + plotHeight - label.size.height - 4.dp.toPx()),
                    )
                }
            }
        }

        val path = Path()
        var drawing = false
        var previousTime = -1.0
        // Include one point beyond each edge so crossing segments remain visible.
        val firstPoint = (samples.indexAtTime(origin) - 1).coerceAtLeast(0)
        val endPoint = (samples.indexAtTime(origin + secondsVisible) + 1).coerceAtMost(samples.size)
        for (index in firstPoint until endPoint) {
            val sample = samples[index]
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
    midi: Int,
    rowHeight: Float,
    canvasHeight: Float,
    keyboardWidth: Float,
    y: (Double) -> Float,
    dark: Boolean,
    highlighted: Boolean,
    pressed: Boolean,
    detailed: Boolean,
    curveColor: Color,
) {
    val lower = neighboringWhite(midi, -1)
    val upper = neighboringWhite(midi, 1)
    val gap = minOf(0.55f, rowHeight * 0.035f)
    val left = 0f
    val top = y((midi + upper) / 2.0) + gap
    val right = keyboardWidth - 0.5f
    val bottom = y((midi + lower) / 2.0) - gap
    if (bottom - top < 1f || bottom < 0f || top > canvasHeight) return
    val radius = if (detailed) minOf(1.2f, (bottom - top) * 0.08f) else 0f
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
        drawLine(seam.copy(alpha = 0.38f), Offset(left, bottom - 0.4f), Offset(right - radius, bottom - 0.4f), 0.5f)
    }
    if (highlighted) {
        drawPath(path, curveColor.copy(alpha = if (pressed) 0.62f else 0.38f))
        drawPath(path, Color.Black.copy(alpha = if (pressed) 0.16f else if (dark) 0.08f else 0.04f))
    }
}

private fun DrawScope.drawBlackKey(
    yy: Float,
    rowHeight: Float,
    canvasHeight: Float,
    keyboardWidth: Float,
    dark: Boolean,
    highlighted: Boolean,
    pressed: Boolean,
    detailed: Boolean,
    curveColor: Color,
) {
    val height = max(2f, rowHeight * 1.06f)
    val left = 0f
    val top = yy - height / 2f
    val right = keyboardWidth * 0.74f
    val bottom = top + height
    if (bottom < 0f || top > canvasHeight) return
    val radius = if (detailed) minOf(1.1f, (bottom - top) * 0.16f) else 0f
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
    if (highlighted) {
        drawPath(path, curveColor.copy(alpha = if (pressed) 0.7f else 0.46f))
    }
}

private fun DrawScope.drawNoteLabel(
    midi: Int,
    yy: Float,
    rowHeight: Float,
    canvasHeight: Float,
    keyboardWidth: Float,
    textMeasurer: androidx.compose.ui.text.TextMeasurer,
    labelStyle: TextStyle,
) {
    if (keyboardWidth < 24.dp.toPx()) return
    if (yy < -rowHeight * 2f || yy > canvasHeight + rowHeight * 2f) return
    val black = PitchMath.isBlackKey(midi)
    val gap = minOf(0.55f, rowHeight * 0.035f)
    val keyTop: Float
    val keyBottom: Float
    val keyRight: Float
    if (black) {
        val height = max(2f, rowHeight * 1.06f)
        keyTop = yy - height / 2f
        keyBottom = yy + height / 2f
        keyRight = keyboardWidth * 0.74f
    } else {
        val lower = neighboringWhite(midi, -1)
        val upper = neighboringWhite(midi, 1)
        keyTop = yy - ((upper - midi) / 2f) * rowHeight + gap
        keyBottom = yy + ((midi - lower) / 2f) * rowHeight - gap
        keyRight = keyboardWidth - 0.5f
    }
    if (keyBottom < 0f || keyTop > canvasHeight) return

    val horizontalPadding = if (black) 1.6.dp.toPx() else 3.dp.toPx()
    val verticalPadding = 0.5.dp.toPx()
    val maxWidth = keyRight - horizontalPadding * 2f
    val maxHeight = keyBottom - keyTop - verticalPadding * 2f
    if (maxWidth <= 6.dp.toPx() || maxHeight <= 6.dp.toPx()) return

    val isC = ((midi % 12) + 12) % 12 == 0
    val name = PitchMath.noteName(midi.toDouble())
    val preferred = minOf(rowHeight * 0.35f, maxWidth * 0.9f)
    val minimumPx = 8.sp.toPx()
    var labelPx = max(preferred, minimumPx)
    var style = labelStyle.copy(
        color = if (black) Color.White.copy(alpha = 0.94f) else MonitorPalette.lightInk.copy(alpha = 0.8f),
        fontSize = labelPx.toSp(),
        fontWeight = if (isC) androidx.compose.ui.text.font.FontWeight.SemiBold else androidx.compose.ui.text.font.FontWeight.Normal,
    )
    var label = textMeasurer.measure(name, style)
    while ((label.size.width > maxWidth || label.size.height > maxHeight) && labelPx > minimumPx) {
        labelPx = max(minimumPx, labelPx - 0.4.sp.toPx())
        style = style.copy(fontSize = labelPx.toSp())
        label = textMeasurer.measure(name, style)
    }
    // Keep the name only when it fits inside this key.
    if (label.size.width > maxWidth || label.size.height > maxHeight) return
    val labelX = if (black) {
        keyRight / 2f - label.size.width / 2f
    } else {
        keyRight - horizontalPadding - label.size.width
    }
    val halfHeight = label.size.height / 2f
    val minCenter = keyTop + verticalPadding + halfHeight
    val maxCenter = keyBottom - verticalPadding - halfHeight
    val centerY = yy.coerceIn(minCenter, max(minCenter, maxCenter))
    drawText(label, topLeft = Offset(labelX, centerY - halfHeight))
}

private fun neighboringWhite(midi: Int, direction: Int): Int {
    var next = midi + direction
    while (PitchMath.isBlackKey(next)) next += direction
    return next
}

private fun keyAt(
    x: Float,
    y: Float,
    height: Float,
    keyboardWidth: Float,
    midiCenter: Double,
    semitonesVisible: Double,
    topInset: Float,
    bottomInset: Float,
): Int {
    val plotHeight = max(1f, height - topInset - bottomInset)
    val midiTop = midiCenter + semitonesVisible / 2
    val rowHeight = plotHeight / semitonesVisible.toFloat()
    fun pitchY(midi: Double) = topInset + ((midiTop - midi) / semitonesVisible * plotHeight).toFloat()
    val midi = midiTop - ((y - topInset) / plotHeight) * semitonesVisible
    val nearest = midi.roundToInt().coerceIn(24, 96)
    // Black keys only cover the left 74% of the keyboard. The exposed white-key
    // strip on the right must not inherit the black key that shares this Y.
    if (x <= keyboardWidth * 0.74f) {
        for (candidate in (nearest - 1)..(nearest + 1)) {
            if (candidate !in 24..96 || !PitchMath.isBlackKey(candidate)) continue
            val yy = pitchY(candidate.toDouble())
            val keyHeight = max(2f, rowHeight * 1.06f)
            if (y >= yy - keyHeight / 2f && y <= yy + keyHeight / 2f) return candidate
        }
    }
    for (candidate in (nearest - 2)..(nearest + 2)) {
        if (candidate !in 24..96 || PitchMath.isBlackKey(candidate)) continue
        val topMidi = (candidate + neighboringWhite(candidate, 1)) / 2.0
        val bottomMidi = (candidate + neighboringWhite(candidate, -1)) / 2.0
        val top = pitchY(topMidi)
        val bottom = pitchY(bottomMidi)
        if (y >= top && y <= bottom) return candidate
    }
    return nearest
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

private fun List<PitchSample>.indexAtTime(time: Double): Int {
    val index = binarySearchBy(time) { it.time }
    return if (index >= 0) index else -index - 1
}

private fun highlightedMidi(samples: List<PitchSample>, playhead: Double?): Int? {
    if (playhead != null) {
        val index = samples.indexAtTime(playhead)
        val nearest = listOfNotNull(samples.getOrNull(index - 1), samples.getOrNull(index))
            .minByOrNull { kotlin.math.abs(it.time - playhead) }
        nearest?.midi?.let { return it.roundToInt() }
    }
    if (samples is LiveCurve.Snapshot) return samples.latest?.roundToInt()
    return samples.lastOrNull { it.midi != null }?.midi?.roundToInt()
}

private fun timeLabelStep(pixelsPerSecond: Float, minSpacing: Float): Int {
    for (step in intArrayOf(1, 2, 5, 10, 15, 30, 60)) {
        if (step * pixelsPerSecond >= minSpacing) return step
    }
    return 60
}

private fun beatLabelStride(beatSpacing: Float, beatsPerBar: Int, minSpacing: Float): Int {
    if (beatSpacing >= minSpacing) return 1
    var bars = 1
    val barSpacing = beatSpacing * beatsPerBar
    while (bars * barSpacing < minSpacing && bars < 16) {
        bars *= 2
    }
    return beatsPerBar * bars
}
