package app.vocalpitch.detector

import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.ui.graphics.Color

object MonitorPalette {
    val lightCanvas = Color(0xFFECF0F2)
    val lightInk = Color(0xFF12141A)
    val lightMuted = Color(0xFF6E7480)
    val lightCurve = Color(0xFF0C6E82)
    val lightRecord = Color(0xFFE23D34)
    val lightPause = Color(0xFFD97706)
    val lightChrome = Color(0xE6FFFFFF)

    val darkCanvas = Color(0xFF0B0C0F)
    val darkInk = Color(0xFFF3F4F6)
    val darkMuted = Color(0xFF9AA1AB)
    val darkCurve = Color(0xFF6ED4E8)
    val darkRecord = Color(0xFFFF5A50)
    val darkPause = Color(0xFFF0B24A)
    val darkChrome = Color(0xCC1C1F26)

    val lightKeyBed = Color(0xFFDFE4E8)
    val lightWhiteKeyBack = Color(0xFFF4F5F6)
    val lightWhiteKeyFront = Color(0xFFFCFCFD)
    val lightWhiteKeySeam = Color(0xFFCCD2D8)
    val lightBlackKeyTop = Color(0xFF3A3F47)
    val lightBlackKeyBottom = Color(0xFF25292F)
    val darkKeyBed = Color(0xFF12141A)
    val darkWhiteKeyBack = Color(0xFFB0B5BC)
    val darkWhiteKeyFront = Color(0xFFC2C6CD)
    val darkWhiteKeySeam = Color(0xFF747A84)
    val darkBlackKeyTop = Color(0xFF32363D)
    val darkBlackKeyBottom = Color(0xFF1E2126)

    val lightScheme = lightColorScheme(
        primary = lightCurve,
        onPrimary = Color.White,
        background = lightCanvas,
        onBackground = lightInk,
        surface = lightCanvas,
        onSurface = lightInk,
        onSurfaceVariant = lightMuted,
    )

    val darkScheme = darkColorScheme(
        primary = darkCurve,
        onPrimary = darkCanvas,
        background = darkCanvas,
        onBackground = darkInk,
        surface = darkCanvas,
        onSurface = darkInk,
        onSurfaceVariant = darkMuted,
    )
}
