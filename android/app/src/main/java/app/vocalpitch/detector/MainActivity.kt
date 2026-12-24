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
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Switch
import android.content.Intent
import androidx.core.content.FileProvider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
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
            MaterialTheme(colorScheme = if (dark) MonitorPalette.darkScheme else MonitorPalette.lightScheme) {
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
                    onNew = { viewModel.newTake() },
                    onPlay = viewModel::togglePlayback,
                    onSave = viewModel::saveCurrentTake,
                    onDemo = viewModel::playDemoPhrase,
                    onOpen = viewModel::open,
                    onUserMoved = viewModel::userMovedChart,
                    onCurveFilter = viewModel::setCurveFilter,
                    onBeatGrid = viewModel::setBeatGrid,
                    onBPM = viewModel::setMetronomeBPM,
                    onBeatsPerBar = viewModel::setBeatsPerBar,
                    onMetronome = viewModel::toggleMetronome,
                    onKeyboardSize = viewModel::setKeyboardSize,
                    onLockVertical = viewModel::setLockVertical,
                    onPracticeChange = viewModel::updatePractice,
                    onShowGuide = viewModel::rebuildPracticeGuide,
                    onPlayGuide = viewModel::playPracticeGuide,
                    onPracticeSing = {
                        viewModel.markPracticeSinging()
                        permissionLauncher.launch(Manifest.permission.RECORD_AUDIO)
                    },
                    onImportAudio = viewModel::importAudio,
                    onImportSong = viewModel::importPracticeSong,
                    onExportAudio = {
                        viewModel.currentAudioFile()?.let { file ->
                            shareFile(file, "audio/wav")
                        }
                    },
                    onExportSong = {
                        shareFile(viewModel.exportPracticeSong(), "application/json")
                    },
                )
            }
        }
    }

    private fun shareFile(file: java.io.File, mime: String) {
        val uri = FileProvider.getUriForFile(this, "$packageName.files", file)
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = mime
            putExtra(Intent.EXTRA_STREAM, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(Intent.createChooser(intent, "导出"))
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
    onCurveFilter: (Boolean) -> Unit,
    onBeatGrid: (Boolean) -> Unit,
    onBPM: (Double) -> Unit,
    onBeatsPerBar: (Int) -> Unit,
    onMetronome: () -> Unit,
    onKeyboardSize: (KeyboardSize) -> Unit,
    onLockVertical: (Boolean) -> Unit,
    onPracticeChange: (Int, PracticePattern, PracticeDirection, SequenceShift, Int) -> Unit,
    onShowGuide: () -> Unit,
    onPlayGuide: () -> Unit,
    onPracticeSing: () -> Unit,
    onImportAudio: (android.net.Uri) -> Unit,
    onImportSong: (android.net.Uri) -> Unit,
    onExportAudio: () -> Unit,
    onExportSong: () -> Unit,
) {
    var timeOrigin by remember { mutableDoubleStateOf(0.0) }
    var secondsVisible by remember { mutableDoubleStateOf(8.0) }
    var midiCenter by remember { mutableDoubleStateOf(64.0) }
    var semitonesVisible by remember { mutableDoubleStateOf(24.0) }
    var topBarHeight by remember { mutableFloatStateOf(0f) }
    var bottomBarHeight by remember { mutableFloatStateOf(0f) }
    var showArchive by remember { mutableStateOf(false) }
    var showTools by remember { mutableStateOf(false) }
    var showPractice by remember { mutableStateOf(false) }
    var appearanceMenu by remember { mutableStateOf(false) }
    val audioPicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) onImportAudio(uri)
    }
    val songPicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) onImportSong(uri)
    }
    LaunchedEffect(state.viewportToken) {
        val pitches = state.guideNotes.map { it.midi.toDouble() } + state.chartSamples.mapNotNull { it.midi }
        val low = pitches.minOrNull() ?: return@LaunchedEffect
        val high = pitches.maxOrNull() ?: return@LaunchedEffect
        midiCenter = ((low + high) / 2).coerceIn(36.0, 96.0)
        semitonesVisible = (high - low + 8).coerceIn(16.0, 36.0)
    }
    LaunchedEffect(state.elapsed, state.recording, state.followLive) {
        val midi = state.chartSamples.lastOrNull()?.midi
        if (state.followLive && state.recording && midi != null) {
            val margin = semitonesVisible * 0.28
            val top = midiCenter + semitonesVisible / 2
            val bottom = midiCenter - semitonesVisible / 2
            if (midi > top - margin || midi < bottom + margin) {
                midiCenter = midi.coerceIn(36.0, 96.0)
            }
        }
    }
    val density = LocalDensity.current
    val safeTop = WindowInsets.safeDrawing.getTop(density).toFloat()
    val safeBottom = WindowInsets.safeDrawing.getBottom(density).toFloat()
    val dark = MaterialTheme.colorScheme.background == MonitorPalette.darkCanvas
    val chrome = if (dark) MonitorPalette.darkChrome else MonitorPalette.lightChrome

    Box(modifier = Modifier.fillMaxSize()) {
        PitchChart(
            samples = state.chartSamples,
            playhead = state.playhead,
            followLive = state.followLive && (state.recording || state.paused),
            elapsed = state.elapsed,
            timeOrigin = timeOrigin,
            secondsVisible = secondsVisible,
            midiCenter = midiCenter,
            semitonesVisible = semitonesVisible,
            topInset = safeTop + topBarHeight + with(density) { 10.dp.toPx() },
            bottomInset = safeBottom + bottomBarHeight + with(density) { 10.dp.toPx() },
            keyboardWidthDp = state.keyboardSize.widthDp,
            lockVertical = state.lockVertical,
            beatGridEnabled = state.beatGridEnabled,
            metronomeBPM = state.metronomeBPM,
            beatsPerBar = state.beatsPerBar,
            guideNotes = state.guideNotes,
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
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .onSizeChanged { topBarHeight = it.height.toFloat() }
                    .padding(horizontal = 12.dp, vertical = 4.dp)
                    .background(chrome, RoundedCornerShape(28.dp))
                    .padding(horizontal = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                IconButton(onClick = { showArchive = true }) {
                    Icon(Icons.Filled.Archive, contentDescription = "存档")
                }
                Text(state.currentNote, fontSize = 28.sp, fontWeight = FontWeight.SemiBold)
                Text(
                    when {
                        state.currentHz > 0f -> String.format("%.0f Hz  %+.0f", state.currentHz, state.currentCents)
                        state.recording -> "录音中"
                        state.paused -> "已暂停"
                        state.playing -> "回放中"
                        state.samples.isNotEmpty() -> "可回看"
                        else -> "等待声音"
                    },
                    modifier = Modifier
                        .padding(start = 8.dp)
                        .weight(1f),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                )
                Text(state.rangeText, style = MaterialTheme.typography.labelSmall)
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
                IconButton(onClick = { showTools = true }) {
                    Icon(Icons.Filled.Tune, contentDescription = "功能")
                }
                IconButton(onClick = onDemo, enabled = !state.recording && !state.paused) {
                    Icon(Icons.Filled.GraphicEq, contentDescription = "示例")
                }
            }
            Box(modifier = Modifier.weight(1f))
            val sessionActive = state.recording || state.paused
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .onSizeChanged { bottomBarHeight = it.height.toFloat() }
                    .padding(horizontal = 12.dp, vertical = 8.dp)
                    .background(chrome, RoundedCornerShape(32.dp))
                    .padding(horizontal = 8.dp, vertical = 6.dp),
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
                Box(
                    modifier = Modifier
                        .weight(1.2f)
                        .clickable(onClick = onRecord),
                    contentAlignment = Alignment.Center,
                ) {
                    Box(
                        modifier = Modifier
                            .size(50.dp)
                            .background(
                                if (state.recording) {
                                    if (dark) MonitorPalette.darkPause else MonitorPalette.lightPause
                                } else {
                                    if (dark) MonitorPalette.darkRecord else MonitorPalette.lightRecord
                                },
                                CircleShape,
                            ),
                        contentAlignment = Alignment.Center,
                    ) {
                        Icon(
                            if (state.recording) Icons.Filled.Pause else Icons.Filled.Mic,
                            contentDescription = recordLabel,
                            tint = Color.White,
                        )
                    }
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

    if (showTools) {
        AlertDialog(
            onDismissRequest = { showTools = false },
            title = { Text("功能") },
            text = {
                Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
                    ToolSwitch("曲线滤波", state.curveFilterEnabled, onCurveFilter)
                    ToolSwitch("锁定纵向滚动", state.lockVertical, onLockVertical)
                    ToolSwitch("横轴节拍刻度", state.beatGridEnabled, onBeatGrid)
                    Text("键盘尺寸")
                    Row {
                        KeyboardSize.entries.forEach { size ->
                            TextButton(onClick = { onKeyboardSize(size) }) {
                                Text(if (state.keyboardSize == size) "· ${size.title}" else size.title)
                            }
                        }
                    }
                    Text("速度 ${state.metronomeBPM.toInt()} BPM")
                    Row {
                        TextButton(onClick = { onBPM(state.metronomeBPM - 1) }) { Text("−") }
                        TextButton(onClick = { onBPM(state.metronomeBPM + 1) }) { Text("+") }
                    }
                    Text("每小节 ${state.beatsPerBar}")
                    Row {
                        listOf(2, 3, 4).forEach { beats ->
                            TextButton(onClick = { onBeatsPerBar(beats) }) { Text("$beats") }
                        }
                    }
                    TextButton(onClick = onMetronome) {
                        Text(if (state.metronomeRunning) "停止节拍器" else "开始节拍器")
                    }
                    TextButton(onClick = {
                        showTools = false
                        audioPicker.launch(arrayOf("audio/*"))
                    }) { Text("导入音频并识别音高") }
                    TextButton(onClick = onExportAudio) { Text("导出当前音频") }
                    TextButton(onClick = {
                        showTools = false
                        showPractice = true
                    }) { Text("练声模式") }
                    TextButton(onClick = {
                        showTools = false
                        songPicker.launch(arrayOf("application/json"))
                    }) { Text("导入练声曲") }
                    TextButton(onClick = onExportSong) { Text("导出练声曲") }
                }
            },
            confirmButton = {
                TextButton(onClick = { showTools = false }) { Text("关闭") }
            },
        )
    }

    if (showPractice) {
        AlertDialog(
            onDismissRequest = { showPractice = false },
            title = { Text("练声") },
            text = {
                Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
                    Text("音型 ${state.practicePattern.title}")
                    Row {
                        PracticePattern.entries.forEach { pattern ->
                            TextButton(onClick = {
                                onPracticeChange(state.practiceStartMidi, pattern, state.practiceDirection, state.sequenceShift, state.practiceRepeats)
                            }) { Text(pattern.title) }
                        }
                    }
                    Text("方向 ${state.practiceDirection.title}")
                    Row {
                        PracticeDirection.entries.forEach { direction ->
                            TextButton(onClick = {
                                onPracticeChange(state.practiceStartMidi, state.practicePattern, direction, state.sequenceShift, state.practiceRepeats)
                            }) { Text(direction.title) }
                        }
                    }
                    Text("模进 ${state.sequenceShift.title}")
                    Row {
                        SequenceShift.entries.forEach { shift ->
                            TextButton(onClick = {
                                onPracticeChange(state.practiceStartMidi, state.practicePattern, state.practiceDirection, shift, state.practiceRepeats)
                            }) { Text(shift.title) }
                        }
                    }
                    Text("起始音 ${PitchMath.noteName(state.practiceStartMidi.toDouble())}")
                    Row {
                        TextButton(onClick = {
                            onPracticeChange((state.practiceStartMidi - 1).coerceAtLeast(48), state.practicePattern, state.practiceDirection, state.sequenceShift, state.practiceRepeats)
                        }) { Text("−") }
                        TextButton(onClick = {
                            onPracticeChange((state.practiceStartMidi + 1).coerceAtMost(72), state.practicePattern, state.practiceDirection, state.sequenceShift, state.practiceRepeats)
                        }) { Text("+") }
                    }
                    Text("模进次数 ${state.practiceRepeats}")
                    Row {
                        TextButton(onClick = {
                            onPracticeChange(state.practiceStartMidi, state.practicePattern, state.practiceDirection, state.sequenceShift, (state.practiceRepeats - 1).coerceAtLeast(1))
                        }) { Text("−") }
                        TextButton(onClick = {
                            onPracticeChange(state.practiceStartMidi, state.practicePattern, state.practiceDirection, state.sequenceShift, (state.practiceRepeats + 1).coerceAtMost(8))
                        }) { Text("+") }
                    }
                    TextButton(onClick = {
                        onShowGuide()
                        showPractice = false
                    }) { Text("显示参考") }
                    TextButton(onClick = {
                        onPlayGuide()
                        showPractice = false
                    }) { Text("播放参考") }
                    TextButton(onClick = {
                        onPracticeSing()
                        showPractice = false
                    }) { Text("开始跟唱") }
                }
            },
            confirmButton = {
                TextButton(onClick = { showPractice = false }) { Text("关闭") }
            },
        )
    }
}

@Composable
private fun ToolSwitch(label: String, checked: Boolean, onChecked: (Boolean) -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(label, modifier = Modifier.weight(1f))
        Switch(checked = checked, onCheckedChange = onChecked)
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
    Box(
        modifier = modifier
            .alpha(if (enabled) 0.7f else 0.28f)
            .clickable(enabled = enabled, onClick = onClick)
            .padding(vertical = 8.dp),
        contentAlignment = Alignment.Center,
    ) {
        icon()
    }
}
