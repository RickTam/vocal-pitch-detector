import SwiftUI

struct ContentView: View {
    @StateObject private var engine = PitchEngine()
    @State private var timeOrigin = 0.0
    @State private var secondsVisible = 8.0
    @State private var showArchive = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                PitchChartView(
                    samples: engine.samples,
                    playhead: engine.playhead,
                    followLive: engine.followLive && engine.isRecording,
                    elapsed: engine.elapsed,
                    timeOrigin: $timeOrigin,
                    secondsVisible: $secondsVisible,
                    midiCenter: $engine.midiCenter,
                    semitonesVisible: $engine.semitonesVisible,
                    onUserMoved: { engine.followLive = false }
                )
                footer
            }
            .navigationTitle("音调仪")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("存档") { showArchive = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(engine.isRecording ? "停止" : "录音") {
                        engine.toggleRecording()
                    }
                }
            }
            .sheet(isPresented: $showArchive) {
                archiveSheet
            }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(engine.currentNote)
                .font(.system(size: 42, weight: .semibold, design: .rounded))
            VStack(alignment: .leading, spacing: 2) {
                Text(engine.currentHz > 0 ? String(format: "%.1f Hz", engine.currentHz) : "等待声音")
                    .font(.subheadline)
                Text(engine.currentHz > 0 ? String(format: "%+.0f 音分", engine.currentCents) : " ")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(engine.rangeText)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private var footer: some View {
        VStack(spacing: 8) {
            Text(engine.statusText)
                .font(.footnote)
                .foregroundStyle(.secondary)
            HStack {
                Button("新建") { engine.newTake() }
                Spacer()
                Button(engine.isPlaying ? "暂停" : "播放") { engine.togglePlayback() }
                    .disabled(engine.isRecording)
                Spacer()
                Button("保存") { engine.saveCurrentTake() }
                    .disabled(engine.isRecording || engine.samples.isEmpty)
                Spacer()
                Button("示例") { engine.playDemoPhrase() }
            }
            .padding(.horizontal)
        }
        .padding(.vertical, 10)
    }

    private var archiveSheet: some View {
        NavigationStack {
            List(engine.savedTakes) { take in
                Button {
                    engine.open(take)
                    showArchive = false
                } label: {
                    VStack(alignment: .leading) {
                        Text(take.title)
                        Text(take.createdAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("练声记录")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { showArchive = false }
                }
            }
        }
    }
}
