package app.vocalpitch.detector

import android.Manifest
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

class MainActivity : ComponentActivity() {
    private val viewModel: PitchViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent {
            MaterialTheme {
                val state by viewModel.state.collectAsState()
                val permissionLauncher = rememberLauncherForActivityResult(
                    ActivityResultContracts.RequestPermission(),
                ) { granted -> viewModel.onPermissionResult(granted) }

                PitchScreen(
                    state = state,
                    onRecord = {
                        if (state.recording) viewModel.toggleRecording()
                        else permissionLauncher.launch(Manifest.permission.RECORD_AUDIO)
                    },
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

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun PitchScreen(
    state: PitchUiState,
    onRecord: () -> Unit,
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

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("音调仪") },
                actions = {
                    TextButton(onClick = onRecord) {
                        Text(if (state.recording) "停止" else "录音")
                    }
                },
            )
        },
    ) { padding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding),
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(state.currentNote, fontSize = 40.sp, fontWeight = FontWeight.SemiBold)
                Column(modifier = Modifier.padding(start = 12.dp)) {
                    Text(if (state.currentHz > 0f) String.format("%.1f Hz", state.currentHz) else "等待声音")
                    Text(state.rangeText, style = MaterialTheme.typography.bodySmall)
                }
            }
            PitchChart(
                samples = state.samples,
                playhead = state.playhead,
                followLive = state.followLive && state.recording,
                elapsed = state.elapsed,
                timeOrigin = timeOrigin,
                secondsVisible = secondsVisible,
                midiCenter = midiCenter,
                semitonesVisible = semitonesVisible,
                onViewportChange = { origin, seconds, midi, semitones ->
                    onUserMoved()
                    timeOrigin = origin
                    secondsVisible = seconds
                    midiCenter = midi
                    semitonesVisible = semitones
                },
                modifier = Modifier.weight(1f),
            )
            Text(
                state.statusText,
                modifier = Modifier.padding(horizontal = 16.dp),
                style = MaterialTheme.typography.bodySmall,
            )
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(8.dp),
                horizontalArrangement = Arrangement.SpaceEvenly,
            ) {
                TextButton(onClick = onNew) { Text("新建") }
                TextButton(onClick = onPlay, enabled = !state.recording) {
                    Text(if (state.playing) "暂停" else "播放")
                }
                TextButton(onClick = onSave, enabled = !state.recording && state.samples.isNotEmpty()) { Text("保存") }
                TextButton(onClick = onDemo) { Text("示例") }
            }
            state.savedTakes.take(3).forEach { take ->
                TextButton(onClick = { onOpen(take) }) { Text(take.title) }
            }
        }
    }
}
