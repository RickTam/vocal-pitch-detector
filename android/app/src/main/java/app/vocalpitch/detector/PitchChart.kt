package app.vocalpitch.detector

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.unit.dp
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max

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
    onViewportChange: (timeOrigin: Double, secondsVisible: Double, midiCenter: Double, semitonesVisible: Double) -> Unit,
    modifier: Modifier = Modifier,
) {
    Canvas(
        modifier = modifier
            .fillMaxSize()
            .pointerInput(timeOrigin, secondsVisible, midiCenter, semitonesVisible) {
                detectTransformGestures { _, pan, zoom, _ ->
                    val plotWidth = max(1f, size.width - 54.dp.toPx())
                    val plotHeight = max(1f, size.height - 28.dp.toPx())
                    val nextOrigin = (timeOrigin - pan.x / plotWidth * secondsVisible).coerceAtLeast(0.0)
                    val nextMidi = (midiCenter + pan.y / plotHeight * semitonesVisible).coerceIn(36.0, 96.0)
                    val nextSeconds = (secondsVisible / zoom).coerceIn(2.0, 24.0)
                    val nextSemitones = (semitonesVisible / zoom).coerceIn(8.0, 48.0)
                    onViewportChange(nextOrigin, nextSeconds, nextMidi, nextSemitones)
                }
            },
    ) {
        val plotLeft = 46.dp.toPx()
        val plotTop = 10.dp.toPx()
        val plotWidth = size.width - 54.dp.toPx()
        val plotHeight = size.height - 28.dp.toPx()
        val origin = if (followLive) max(0.0, elapsed - secondsVisible * 0.82) else timeOrigin
        val midiTop = midiCenter + semitonesVisible / 2
        val midiBottom = midiCenter - semitonesVisible / 2

        fun y(midi: Double) = plotTop + ((midiTop - midi) / semitonesVisible * plotHeight).toFloat()
        fun x(time: Double) = plotLeft + ((time - origin) / secondsVisible * plotWidth).toFloat()

        val firstMidi = floor(midiBottom).toInt()
        val lastMidi = ceil(midiTop).toInt()
        for (midi in firstMidi..lastMidi) {
            val yy = y(midi.toDouble())
            if (PitchMath.isBlackKey(midi)) {
                val rowHeight = (plotHeight / semitonesVisible).toFloat()
                drawRect(
                    color = Color.Black.copy(alpha = 0.05f),
                    topLeft = Offset(plotLeft, yy - rowHeight / 2),
                    size = androidx.compose.ui.geometry.Size(plotWidth, rowHeight),
                )
            }
            val isC = ((midi % 12) + 12) % 12 == 0
            drawLine(
                color = Color.Black.copy(alpha = if (isC) 0.28f else 0.1f),
                start = Offset(plotLeft, yy),
                end = Offset(plotLeft + plotWidth, yy),
                strokeWidth = if (isC) 1.4f else 0.7f,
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
        drawPath(path, Color(0xFF1565C0), style = Stroke(width = 5f, cap = StrokeCap.Round))

        playhead?.let { head ->
            val xx = x(head)
            drawLine(Color.Red.copy(alpha = 0.8f), Offset(xx, plotTop), Offset(xx, plotTop + plotHeight), 3f)
        }
    }
}
