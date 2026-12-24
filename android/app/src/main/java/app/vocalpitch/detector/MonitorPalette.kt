package app.vocalpitch.detector

import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.ui.graphics.Color

object MonitorPalette {
    val lightCanvas = Color(0xFFF4F1EB)
    val lightInk = Color(0xFF1F1C18)
    val lightMuted = Color(0xFF7C766C)
    val lightCurve = Color(0xFF245E59)
    val lightRecord = Color(0xFFB5523A)
    val lightPause = Color(0xFFB07A38)

    val darkCanvas = Color(0xFF141311)
    val darkInk = Color(0xFFEDE8DF)
    val darkMuted = Color(0xFFA39C91)
    val darkCurve = Color(0xFF8ED0C6)
    val darkRecord = Color(0xFFD4785C)
    val darkPause = Color(0xFFD49F5C)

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
