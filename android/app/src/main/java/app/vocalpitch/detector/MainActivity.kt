package app.vocalpitch.detector

import android.Manifest
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Archive
import androidx.compose.material.icons.filled.Contrast
import androidx.compose.material.icons.filled.GraphicEq
import androidx.compose.material.icons.filled.Mic
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Save
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.view.WindowCompat

class MainActivity : ComponentActivity() {
    private val viewModel: PitchViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val preferences = getSharedPreferences("pitch-detector", MODE_PRIVATE)
        setContent {
            var appearance by remember {
                mutableStateOf(AppearancePreference.fromStorage(preferences.getString("appearance", null)))
            }
            val dark = when (appearance) {
                AppearancePreference.Dark -> true
                AppearancePreference.Light -> false
                AppearancePreference.System -> isSystemInDarkTheme()
            }
            val view = LocalView.current
            SideEffect {
                WindowCompat.getInsetsController(window, view).isAppearanceLightStatusBars = !dark
                WindowCompat.getInsetsController(window, view).isAppearanceLightNavigationBars = !dark
            }
            MaterialTheme(colorScheme = if (dark) darkColorScheme() else lightColorScheme()) {
                val state by viewModel.state.collectAsState()
                val permissionLauncher = rememberLauncherForActivityResult(
                    ActivityResultContracts.RequestPermission(),
                ) { granted -> viewModel.onPermissionResult(granted) }

                PitchScreen(
                    state = state,
                    appearance = appearance,
                    onAppearance = { next ->
                        appearance = next
                        preferences.edit().putString("appearance", next.storageValue).apply()
                    },
                    onRecord = {
                        if (state.recording || state.paused) viewModel.toggleRecordPause()
                        else permissionLauncher.launch(Manifest.permission.RECORD_AUDIO)
                    },
                    onEnd = viewModel::endSession,
                    onNew = viewModel::newTake,
                    onPlay = viewModel::togglePlayback,
                    onSave = viewModel::saveCurrentTake,
                    onDemo = viewModel::playDemoPhrase,
                    onOpen = viewModel::open,
                    onUserMoved = viewModel::userMovedChart,
                )
            }
        }
    }
}

@Composable
private fun PitchScreen(
    state: PitchUiState,
    appearance: AppearancePreference,
    onAppearance: (AppearancePreference) -> Unit,
    onRecord: () -> Unit,
    onEnd: () -> Unit,
    onNew: () -> Unit,
    onPlay: () -> Unit,
    onSave: () -> Unit,
    onDemo: () -> Unit,
    onOpen: (SavedTake) -> Unit,
    onUserMoved: () -> Unit,
) {
    var timeOrigin by remember { mutableDoubleStateOf(0.0) }
    var secondsVisible by remember { mutableDoubleStateOf(8.0) }
    var midiCenter by remember { mutableDoubleStateOf(64.0) }
    var semitonesVisible by remember { mutableDoubleStateOf(24.0) }
    var topBarHeight by remember { mutableFloatStateOf(0f) }
    var bottomBarHeight by remember { mutableFloatStateOf(0f) }
    var showArchive by remember { mutableStateOf(false) }
    var appearanceMenu by remember { mutableStateOf(false) }
    val density = LocalDensity.current
    val safeTop = WindowInsets.safeDrawing.getTop(density).toFloat()
    val safeBottom = WindowInsets.safeDrawing.getBottom(density).toFloat()

    Box(modifier = Modifier.fillMaxSize()) {
        PitchChart(
            samples = state.samples,
            playhead = state.playhead,
            followLive = state.followLive && (state.recording || state.paused),
            elapsed = state.elapsed,
            timeOrigin = timeOrigin,
            secondsVisible = secondsVisible,
            midiCenter = midiCenter,
            semitonesVisible = semitonesVisible,
            topInset = safeTop + topBarHeight + with(density) { 10.dp.toPx() },
            bottomInset = safeBottom + bottomBarHeight + with(density) { 10.dp.toPx() },
            onViewportChange = { origin, seconds, midi, semitones ->
                onUserMoved()
                timeOrigin = origin
                secondsVisible = seconds
                midiCenter = midi
                semitonesVisible = semitones
            },
            modifier = Modifier.fillMaxSize(),
        )
        Column(
            modifier = Modifier
                .fillMaxSize()
                .windowInsetsPadding(WindowInsets.safeDrawing),
        ) {
            Surface(
                modifier = Modifier
                    .padding(horizontal = 12.dp, vertical = 8.dp)
                    .onSizeChanged { topBarHeight = it.height.toFloat() + with(density) { 16.dp.toPx() } },
                shape = RoundedCornerShape(22.dp),
                color = MaterialTheme.colorScheme.surface.copy(alpha = 0.88f),
                tonalElevation = 3.dp,
                shadowElevation = 8.dp,
            ) {
                Column(modifier = Modifier.padding(horizontal = 14.dp, vertical = 12.dp)) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        IconButton(onClick = { showArchive = true }) {
                            Icon(Icons.Filled.Archive, contentDescription = "存档")
                        }
                        Text(
                            "音调仪",
                            modifier = Modifier.weight(1f),
                            fontWeight = FontWeight.SemiBold,
                        )
                        Box {
                            IconButton(onClick = { appearanceMenu = true }) {
                                Icon(Icons.Filled.Contrast, contentDescription = "外观")
                            }
                            DropdownMenu(expanded = appearanceMenu, onDismissRequest = { appearanceMenu = false }) {
                                AppearancePreference.entries.forEach { option ->
                                    DropdownMenuItem(
                                        text = { Text(option.title) },
                                        onClick = {
                                            onAppearance(option)
                                            appearanceMenu = false
                                        },
                                    )
                                }
                            }
                        }
                        IconButton(onClick = onDemo, enabled = !state.recording && !state.paused) {
                            Icon(Icons.Filled.GraphicEq, contentDescription = "示例")
                        }
                    }
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(state.currentNote, fontSize = 36.sp, fontWeight = FontWeight.SemiBold)
                        Column(modifier = Modifier.padding(start = 12.dp).weight(1f)) {
                            Text(if (state.currentHz > 0f) String.format("%.1f Hz", state.currentHz) else "等待声音")
                            Text(
                                if (state.currentHz > 0f) String.format("%+.0f 音分", state.currentCents) else " ",
                                style = MaterialTheme.typography.bodySmall,
                            )
                        }
                        Text(state.rangeText, style = MaterialTheme.typography.bodySmall)
                    }
                }
            }
            Box(modifier = Modifier.weight(1f))
            Surface(
                modifier = Modifier
                    .padding(horizontal = 12.dp, vertical = 8.dp)
                    .onSizeChanged { bottomBarHeight = it.height.toFloat() + with(density) { 16.dp.toPx() } },
                shape = RoundedCornerShape(22.dp),
                color = MaterialTheme.colorScheme.surface.copy(alpha = 0.88f),
                tonalElevation = 3.dp,
                shadowElevation = 8.dp,
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 8.dp, vertical = 8.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text(state.statusText, style = MaterialTheme.typography.bodySmall)
                    val sessionActive = state.recording || state.paused
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        DockIcon(
                            label = "新建",
                            enabled = !sessionActive,
                            onClick = onNew,
                            modifier = Modifier.weight(1f),
                        ) { Icon(Icons.Filled.Add, contentDescription = "新建") }
                        DockIcon(
                            label = if (state.playing) "暂停回放" else "播放",
                            enabled = !sessionActive,
                            onClick = onPlay,
                            modifier = Modifier.weight(1f),
                        ) {
                            Icon(
                                if (state.playing) Icons.Filled.Pause else Icons.Filled.PlayArrow,
                                contentDescription = if (state.playing) "暂停回放" else "播放",
                            )
                        }
                        val recordLabel = when {
                            state.recording -> "暂停"
                            state.paused -> "继续"
                            else -> "录制"
                        }
                        Column(
                            modifier = Modifier
                                .weight(1.2f)
                                .clickable(onClick = onRecord),
                            horizontalAlignment = Alignment.CenterHorizontally,
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(68.dp)
                                    .background(if (state.recording) Color(0xFFFF9800) else Color(0xFFE53935), CircleShape),
                                contentAlignment = Alignment.Center,
                            ) {
                                Icon(
                                    if (state.recording) Icons.Filled.Pause else Icons.Filled.Mic,
                                    contentDescription = recordLabel,
                                    tint = Color.White,
                                )
                            }
                            Text(recordLabel, style = MaterialTheme.typography.labelSmall)
                        }
                        DockIcon(
                            label = "结束",
                            enabled = sessionActive,
                            onClick = onEnd,
                            modifier = Modifier.weight(1f),
                        ) { Icon(Icons.Filled.Stop, contentDescription = "结束") }
                        DockIcon(
                            label = "保存",
                            enabled = !sessionActive && state.samples.isNotEmpty(),
                            onClick = onSave,
                            modifier = Modifier.weight(1f),
                        ) { Icon(Icons.Filled.Save, contentDescription = "保存") }
                    }
                }
            }
        }
    }

    if (showArchive) {
        AlertDialog(
            onDismissRequest = { showArchive = false },
            title = { Text("练声记录") },
            text = {
                Column {
                    if (state.savedTakes.isEmpty()) {
                        Text("还没有保存的练声")
                    } else {
                        state.savedTakes.forEach { take ->
                            TextButton(onClick = {
                                onOpen(take)
                                showArchive = false
                            }) { Text(take.title) }
                        }
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = { showArchive = false }) { Text("关闭") }
            },
        )
    }
}

@Composable
private fun DockIcon(
    label: String,
    enabled: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    icon: @Composable () -> Unit,
) {
    Column(
        modifier = modifier
            .alpha(if (enabled) 1f else 0.38f)
            .clickable(enabled = enabled, onClick = onClick)
            .padding(vertical = 4.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Box(modifier = Modifier.size(36.dp), contentAlignment = Alignment.Center) {
            icon()
        }
        Text(label, style = MaterialTheme.typography.labelSmall)
    }
}
