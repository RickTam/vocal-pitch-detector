package app.vocalpitch.detector

import androidx.compose.ui.res.stringResource
import android.Manifest
import kotlin.math.roundToInt
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.height
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.StrokeCap
import android.content.ActivityNotFoundException
import android.net.Uri
import android.os.Bundle
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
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
import androidx.compose.material.icons.filled.Mic
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Save
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Checkbox
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.Switch
import android.content.Intent
import android.content.pm.PackageManager
import androidx.core.content.ContextCompat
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
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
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
        configurePurchases(applicationContext)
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
                val context = LocalContext.current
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
                        when {
                            state.recording || state.paused -> viewModel.toggleRecordPause()
                            ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED ->
                                viewModel.onPermissionResult(true)
                            else -> permissionLauncher.launch(Manifest.permission.RECORD_AUDIO)
                        }
                    },
                    onEnd = viewModel::endSession,
                    onNew = { viewModel.newTake() },
                    onPlay = viewModel::togglePlayback,
                    onSave = viewModel::saveCurrentTake,
                    onOpen = viewModel::open,
                    onRename = viewModel::renameTake,
                    onDeleteTakes = viewModel::deleteTakes,
                    onUserMoved = viewModel::userMovedChart,
                    onCurveFilter = viewModel::setCurveFilter,
                    onBeatGrid = viewModel::setBeatGrid,
                    onBPM = viewModel::setMetronomeBPM,
                    onBeatsPerBar = viewModel::setBeatsPerBar,
                    onMetronome = viewModel::toggleMetronome,
                    onKeyboardSize = viewModel::setKeyboardSize,
                    onLockVertical = viewModel::setLockVertical,
                    onImportAudio = viewModel::importAudio,
                    onKeyDown = viewModel::playKey,
                    onKeyUp = viewModel::releaseKey,
                    onTune = viewModel::tune,
                    onExportMidi = { exportMidi(state) },
                    onExportAudio = {
                        viewModel.currentAudioFile()?.let { file ->
                            shareFile(file, "audio/wav")
                        }
                    },
                    onOpenVocalFit = { openVocalFit() },
                )
            }
        }
    }

    private fun exportMidi(state: PitchUiState) {
        lifecycleScope.launch {
            val result = withContext(Dispatchers.IO) {
                runCatching {
                    val curve = state.chartSamples
                    val bytes = PitchNative.exportMidi(curve.times(), curve.pitches(), state.metronomeBPM, state.beatsPerBar)
                        ?: return@runCatching null
                    java.io.File.createTempFile("VocalPitch-", ".mid", cacheDir).apply { writeBytes(bytes) }
                }
            }
            val file = result.getOrNull()
            if (file != null) shareFile(file, "audio/midi")
            else android.widget.Toast.makeText(this@MainActivity,
                if (result.isFailure) getString(R.string.midi_failed) else getString(R.string.short_notes), android.widget.Toast.LENGTH_SHORT).show()
        }
    }

    private fun shareFile(file: java.io.File, mime: String) {
        val uri = FileProvider.getUriForFile(this, "$packageName.files", file)
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = mime
            putExtra(Intent.EXTRA_STREAM, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(Intent.createChooser(intent, getString(R.string.purchase_export)))
    }

    private fun openVocalFit() {
        packageManager.getLaunchIntentForPackage("com.ethantam.vocalfit")?.let {
            startActivity(it)
            return
        }
        val market = Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=com.ethantam.vocalfit"))
        val web = Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=com.ethantam.vocalfit"))
        try {
            startActivity(market)
        } catch (_: ActivityNotFoundException) {
            startActivity(web)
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
    onSave: () -> Boolean,
    onOpen: (SavedTake) -> Unit,
    onRename: (String, String) -> Unit,
    onDeleteTakes: (Set<String>) -> Unit,
    onUserMoved: () -> Unit,
    onCurveFilter: (Boolean) -> Unit,
    onBeatGrid: (Boolean) -> Unit,
    onBPM: (Double) -> Unit,
    onBeatsPerBar: (Int) -> Unit,
    onMetronome: () -> Unit,
    onKeyboardSize: (KeyboardSize) -> Unit,
    onLockVertical: (Boolean) -> Unit,
    onImportAudio: (android.net.Uri) -> Unit,
    onKeyDown: (Int) -> Unit,
    onKeyUp: () -> Unit,
    onTune: (Int) -> Unit,
    onExportMidi: () -> Unit,
    onExportAudio: () -> Unit,
    onOpenVocalFit: () -> Unit,
) {
    var timeOrigin by remember { mutableDoubleStateOf(0.0) }
    var secondsVisible by remember { mutableDoubleStateOf(8.0) }
    var midiCenter by remember { mutableDoubleStateOf(64.0) }
    var semitonesVisible by remember { mutableDoubleStateOf(24.0) }
    var topBarHeight by remember { mutableFloatStateOf(0f) }
    var bottomBarHeight by remember { mutableFloatStateOf(0f) }
    var showArchive by remember { mutableStateOf(false) }
    var showTools by remember { mutableStateOf(false) }
    val sessionActive = state.recording || state.paused
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    val access = remember { LifetimeAccess(scope) }
    var showReport by remember { mutableStateOf(false) }
    val canPrompt by androidx.compose.runtime.rememberUpdatedState(!sessionActive)
    LaunchedEffect(Unit) { access.refresh() }
    var draggingChart by remember { mutableStateOf(false) }
    val easedCenter by animateFloatAsState(
        targetValue = midiCenter.toFloat(),
        animationSpec = if (draggingChart) {
            snap()
        } else {
            spring(dampingRatio = Spring.DampingRatioNoBouncy, stiffness = 320f)
        },
        label = "midiCenter",
    )
    val audioPicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) onImportAudio(uri)
    }
    LaunchedEffect(state.viewportToken) {
        val pitches = state.chartSamples.mapNotNull { it.midi }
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
            midiCenter = easedCenter.toDouble(),
            semitonesVisible = semitonesVisible,
            topInset = safeTop + topBarHeight + with(density) { 10.dp.toPx() },
            bottomInset = safeBottom + bottomBarHeight + with(density) { 10.dp.toPx() },
            keyboardWidthDp = state.keyboardSize.widthDp,
            lockVertical = state.lockVertical,
            beatGridEnabled = state.beatGridEnabled,
            metronomeBPM = state.metronomeBPM,
            beatsPerBar = state.beatsPerBar,
            onViewportChange = { origin, seconds, midi, semitones ->
                onUserMoved()
                timeOrigin = origin
                secondsVisible = seconds
                midiCenter = midi
                semitonesVisible = semitones
            },
            onKeyDown = onKeyDown,
            onKeyUp = onKeyUp,
            onDragActive = { draggingChart = it },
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
                    Icon(Icons.Filled.Archive, contentDescription = stringResource(R.string.archive))
                }
                Text(state.currentNote, fontSize = 28.sp, fontWeight = FontWeight.SemiBold)
                if (state.currentHz > 0) {
                    TuningMeter(state, Modifier.weight(1f).padding(horizontal = 12.dp))
                } else {
                    Text(
                        when {
                            state.recording -> stringResource(R.string.recording)
                            state.paused -> stringResource(R.string.paused)
                            state.playing -> stringResource(R.string.playing)
                            state.samples.isNotEmpty() -> stringResource(R.string.ready)
                            else -> state.statusText.ifEmpty { stringResource(R.string.waiting) }
                        },
                        modifier = Modifier
                            .padding(start = 8.dp)
                            .weight(1f),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                    )
                    Text(stringResource(R.string.range_label) + " " + state.rangeText, style = MaterialTheme.typography.labelSmall)
                }
                IconButton(onClick = { showTools = true }) {
                    Icon(Icons.Filled.Tune, contentDescription = stringResource(R.string.settings))
                }
            }
            Box(modifier = Modifier.weight(1f))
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
                    label = stringResource(R.string.new_take),
                    enabled = !sessionActive,
                    onClick = onNew,
                    modifier = Modifier.weight(1f),
                ) { Icon(Icons.Filled.Add, contentDescription = stringResource(R.string.new_take)) }
                DockIcon(
                    label = if (state.playing) stringResource(R.string.pause_play) else stringResource(R.string.play),
                    enabled = !sessionActive,
                    onClick = onPlay,
                    modifier = Modifier.weight(1f),
                ) {
                    Icon(
                        if (state.playing) Icons.Filled.Pause else Icons.Filled.PlayArrow,
                        contentDescription = if (state.playing) stringResource(R.string.pause_play) else stringResource(R.string.play),
                    )
                }
                val recordLabel = when {
                    state.recording -> stringResource(R.string.pause)
                    state.paused -> stringResource(R.string.resume)
                    else -> stringResource(R.string.record)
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
                    label = stringResource(R.string.stop),
                    enabled = sessionActive,
                    onClick = onEnd,
                    modifier = Modifier.weight(1f),
                ) { Icon(Icons.Filled.Stop, contentDescription = stringResource(R.string.stop)) }
                DockIcon(
                    label = stringResource(R.string.save),
                    enabled = !sessionActive && state.samples.isNotEmpty(),
                    onClick = {
                        if (onSave() && state.savedTakes.count { !it.archived } >= FREE_LIMIT) {
                            access.request({ canPrompt && !showTools && !showArchive })
                        }
                    },
                    modifier = Modifier.weight(1f),
                ) { Icon(Icons.Filled.Save, contentDescription = stringResource(R.string.save)) }
            }
        }
    }

    if (showArchive) {
        var selecting by remember { mutableStateOf(false) }
        var selected by remember { mutableStateOf(setOf<String>()) }
        var renaming by remember { mutableStateOf<SavedTake?>(null) }
        var renameText by remember { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { showArchive = false },
            title = {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(R.string.takes), modifier = Modifier.weight(1f))
                    TextButton(
                        onClick = {
                            selecting = !selecting
                            selected = emptySet()
                        },
                        enabled = state.savedTakes.isNotEmpty() || selecting,
                    ) { Text(if (selecting) stringResource(R.string.done) else stringResource(R.string.select)) }
                }
            },
            text = {
                Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
                    if (state.savedTakes.isEmpty()) {
                        Text(stringResource(R.string.empty))
                    } else {
                        val visible = if (access.unlocked) state.savedTakes else state.savedTakes.filterNot { it.archived }
                        visible.forEach { take ->
                            ArchiveRow(
                                title = take.title,
                                selecting = selecting,
                                selected = take.id in selected,
                                onOpen = {
                                    onOpen(take)
                                    showArchive = false
                                },
                                onToggle = {
                                    selected = if (take.id in selected) selected - take.id else selected + take.id
                                },
                                onDelete = { onDeleteTakes(setOf(take.id)) },
                                onRename = {
                                    renameText = take.title
                                    renaming = take
                                },
                            )
                        }
                        if (!selecting && visible.size < state.savedTakes.size) {
                            TextButton(
                                enabled = !sessionActive && !access.busy,
                                onClick = { access.request({ canPrompt && showArchive }) },
                            ) { Text(stringResource(R.string.purchase_history)) }
                        }
                    }
                }
            },
            confirmButton = {
                if (selecting) {
                    TextButton(
                        onClick = {
                            onDeleteTakes(selected)
                            selected = emptySet()
                        },
                        enabled = selected.isNotEmpty(),
                        colors = ButtonDefaults.textButtonColors(
                            contentColor = Color(0xFFD92D20),
                            disabledContentColor = Color(0xFFD92D20).copy(alpha = 0.35f),
                        ),
                    ) { Text(stringResource(R.string.delete)) }
                } else {
                    TextButton(onClick = { showArchive = false }) { Text(stringResource(R.string.close)) }
                }
            },
        )
        renaming?.let { take ->
            AlertDialog(
                onDismissRequest = { renaming = null },
                title = { Text(stringResource(R.string.rename)) },
                text = {
                    OutlinedTextField(
                        value = renameText,
                        onValueChange = { renameText = it },
                        singleLine = true,
                        label = { Text(stringResource(R.string.name)) },
                    )
                },
                confirmButton = {
                    TextButton(onClick = {
                        onRename(take.id, renameText)
                        renaming = null
                    }) { Text(stringResource(R.string.done)) }
                },
                dismissButton = {
                    TextButton(onClick = { renaming = null }) { Text(stringResource(R.string.cancel)) }
                },
            )
        }
    }

    if (showTools) {
        AlertDialog(
            onDismissRequest = { showTools = false },
            title = { Text(stringResource(R.string.settings)) },
            text = {
                Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text("A4 · ${state.reference} Hz", modifier = Modifier.weight(1f))
                        TextButton(enabled = !sessionActive && state.reference > 420, onClick = { onTune(state.reference - 1) }) { Text("−") }
                        TextButton(enabled = !sessionActive && state.reference < 460, onClick = { onTune(state.reference + 1) }) { Text("+") }
                    }
                    if (state.reference != 440) TextButton(enabled = !sessionActive, onClick = { onTune(440) }) { Text(stringResource(R.string.reset)) }
                    Text(stringResource(R.string.guide), style = MaterialTheme.typography.bodySmall)
                    if (state.samples.isNotEmpty()) {
                        TextButton(enabled = !sessionActive, onClick = { showReport = !showReport }) {
                            Text(if (showReport && !sessionActive) stringResource(R.string.collapse) else stringResource(R.string.analyze))
                        }
                        if (showReport && !sessionActive) VocalResults(state.samples)
                    }
                    Text(if (access.unlocked) stringResource(R.string.purchase_unlocked) else
                        stringResource(R.string.purchase_free))
                    TextButton(enabled = access.configured && !sessionActive && !access.busy, onClick = access::restore) {
                        Text(stringResource(R.string.purchase_restore))
                    }
                    Text(stringResource(R.string.theme))
                    Row {
                        AppearancePreference.entries.forEach { option ->
                            TextButton(modifier = Modifier.weight(1f), onClick = { onAppearance(option) }) {
                                Text(if (appearance == option) "· ${stringResource(option.title)}" else stringResource(option.title))
                            }
                        }
                    }
                    ToolSwitch(stringResource(R.string.filter_curve), state.curveFilterEnabled, onCurveFilter)
                    ToolSwitch(stringResource(R.string.lock_scroll), state.lockVertical, onLockVertical)
                    ToolSwitch(stringResource(R.string.beat_grid), state.beatGridEnabled, onBeatGrid)
                    Text(stringResource(R.string.keys))
                    Row {
                        KeyboardSize.entries.forEach { size ->
                            TextButton(modifier = Modifier.weight(1f), onClick = { onKeyboardSize(size) }) {
                                Text(if (state.keyboardSize == size) "· ${stringResource(size.title)}" else stringResource(size.title))
                            }
                        }
                    }
                    Text(stringResource(R.string.tempo) + " ${state.metronomeBPM.toInt()} BPM")
                    Row {
                        TextButton(onClick = { onBPM(state.metronomeBPM - 1) }) { Text("−") }
                        TextButton(onClick = { onBPM(state.metronomeBPM + 1) }) { Text("+") }
                    }
                    Text(stringResource(R.string.bar) + " ${state.beatsPerBar}")
                    Row {
                        listOf(2, 3, 4).forEach { beats ->
                            TextButton(onClick = { onBeatsPerBar(beats) }) { Text("$beats") }
                        }
                    }
                    TextButton(onClick = onMetronome) {
                        Text(if (state.metronomeRunning) stringResource(R.string.stop_click) else stringResource(R.string.start_click))
                    }
                    TextButton(onClick = {
                        showTools = false
                        audioPicker.launch(arrayOf("audio/*"))
                    }) { Text(stringResource(R.string.import_audio)) }
                    TextButton(
                        enabled = !sessionActive && !access.busy && state.samples.isNotEmpty(),
                        onClick = { access.request({ canPrompt && showTools }, onExportAudio) },
                    ) { Text(stringResource(R.string.purchase_audio)) }
                    TextButton(
                        enabled = !sessionActive && !access.busy && state.chartSamples.any { it.midi != null },
                        onClick = { access.request({ canPrompt && showTools }, onExportMidi) },
                    ) { Text(stringResource(R.string.purchase_midi)) }
                    VocalFitGuide(dark = dark, onOpen = {
                        showTools = false
                        onOpenVocalFit()
                    })
                }
            },
            confirmButton = {
                TextButton(onClick = { showTools = false }) { Text(stringResource(R.string.close)) }
            },
        )
    }
    PurchaseDialogs(access)
}

@Composable
private fun ArchiveRow(
    title: String,
    selecting: Boolean,
    selected: Boolean,
    onOpen: () -> Unit,
    onToggle: () -> Unit,
    onDelete: () -> Unit,
    onRename: () -> Unit,
) {
    var menu by remember { mutableStateOf(false) }
    Box(modifier = Modifier.fillMaxWidth()) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .background(MaterialTheme.colorScheme.surface)
                .pointerInput(selecting) {
                    detectTapGestures(
                        onTap = { if (selecting) onToggle() else onOpen() },
                        onLongPress = { menu = true },
                    )
                },
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (selecting) {
                Checkbox(checked = selected, onCheckedChange = { checked ->
                    if (checked != selected) onToggle()
                })
            }
            Text(
                title,
                modifier = Modifier
                    .weight(1f)
                    .padding(vertical = 12.dp),
            )
        }
        DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
            DropdownMenuItem(
                text = { Text(stringResource(R.string.rename)) },
                onClick = {
                    menu = false
                    onRename()
                },
            )
            DropdownMenuItem(
                text = { Text(stringResource(R.string.delete), color = Color(0xFFD92D20)) },
                onClick = {
                    menu = false
                    onDelete()
                },
            )
        }
    }
}

@Composable
private fun VocalFitGuide(dark: Boolean, onOpen: () -> Unit) {
    val card = if (dark) Color(0xFF171717) else Color(0xFFF0F0F0)
    val title = if (dark) Color.White else Color(0xFF111111)
    val slogan = if (dark) Color(0xFFE4E4E4) else Color(0xFF3A3A3A)
    val note = Color(0xFF8A8A8A)
    val button = if (dark) Color.White else Color(0xFF171717)
    val buttonInk = if (dark) Color(0xFF111111) else Color.White
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(24.dp))
            .background(card)
            .clickable(onClick = onOpen)
            .padding(horizontal = 18.dp, vertical = 22.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Image(
            painter = painterResource(R.drawable.vocalfit_icon),
            contentDescription = "VocalFit",
            modifier = Modifier
                .size(120.dp)
                .clip(RoundedCornerShape(28.dp)),
        )
        Text(
            "VocalFit",
            color = title,
            fontSize = 32.sp,
            fontWeight = FontWeight.Black,
            modifier = Modifier.padding(top = 16.dp),
        )
        Text(
            stringResource(R.string.learn),
            color = slogan,
            fontSize = 18.sp,
            fontWeight = FontWeight.Medium,
            modifier = Modifier.padding(top = 6.dp),
        )
        Text(
            stringResource(R.string.learn_detail),
            color = note,
            fontSize = 14.sp,
            fontWeight = FontWeight.Medium,
            textAlign = TextAlign.Center,
            modifier = Modifier.padding(top = 10.dp),
        )
        Text(
            stringResource(R.string.open_fit),
            color = buttonInk,
            fontSize = 16.sp,
            fontWeight = FontWeight.Bold,
            textAlign = TextAlign.Center,
            modifier = Modifier
                .padding(top = 18.dp)
                .fillMaxWidth()
                .clip(RoundedCornerShape(12.dp))
                .background(button)
                .padding(vertical = 14.dp),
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

@Composable
private fun TuningMeter(state: PitchUiState, modifier: Modifier) {
    val cents = state.currentCents
    val inTune = kotlin.math.abs(cents) <= 10
    val color = if (inTune) Color(0xFF269C72) else Color(0xFFE18C35)
    val label = if (inTune) stringResource(R.string.in_tune) else if (cents < 0) stringResource(R.string.flat_note) else stringResource(R.string.sharp_note)
    Column(modifier) {
        Text(String.format("%.0f Hz  %+.0f ¢ · %s", state.currentHz, cents, label),
            style = MaterialTheme.typography.labelMedium, maxLines = 2)
        Canvas(Modifier.fillMaxWidth().height(16.dp)) {
            val y = size.height / 2
            drawLine(Color.Gray.copy(alpha = 0.35f), Offset(0f, y), Offset(size.width, y), 4.dp.toPx(), StrokeCap.Round)
            drawLine(Color(0x80269C72), Offset(size.width*0.4f, y), Offset(size.width*0.6f, y), 6.dp.toPx())
            val x = size.width * (0.5f + cents.toFloat()/100f)
            drawLine(color, Offset(x, 0f), Offset(x, size.height), 3.dp.toPx(), StrokeCap.Round)
        }
    }
}

@Composable
private fun VocalResults(samples: List<PitchSample>) {
    val report = remember(samples) { PitchNative.analyze(samples.times(), samples.pitches()) }
    if (report == null) {
        Text(stringResource(R.string.retry_note))
        return
    }
    val (low, high, start, duration, pitch) = report
    val span = high.roundToInt() - low.roundToInt()
    Text(stringResource(R.string.valid_range) + "  ${PitchMath.noteName(low)} — ${PitchMath.noteName(high)} · $span " + stringResource(R.string.semitones), fontWeight = FontWeight.Bold)
    Text(String.format(stringResource(R.string.longest) + " %s · " + stringResource(R.string.start_time) + " %.2f s · " + stringResource(R.string.duration) + " %.2f s", PitchMath.noteName(pitch), start, duration))
    Text(String.format(stringResource(R.string.mean) + " %+.1f ¢ · " + stringResource(R.string.deviation) + " %.1f ¢", PitchMath.cents(pitch), report[5]))
    Text(stringResource(R.string.stability), style = MaterialTheme.typography.bodySmall)
    if (report[6] > 0) {
        Text(String.format(stringResource(R.string.vibrato) + " %.1f Hz · " + stringResource(R.string.amplitude) + " ±%.1f ¢", report[6], report[7]))
        Text(String.format(stringResource(R.string.variation) + " %.1f%% · " + stringResource(R.string.regularity), report[8]), style = MaterialTheme.typography.bodySmall)
    } else Text(stringResource(R.string.no_vibrato))
}
