import SwiftUI

struct ContentView: View {
    @StateObject private var engine = PitchEngine()
    @AppStorage("appearancePreference") private var appearanceRaw = AppearancePreference.system.rawValue
    @State private var timeOrigin = 0.0
    @State private var secondsVisible = 8.0
    @State private var showArchive = false
    @State private var topBarHeight = 0.0
    @State private var bottomBarHeight = 0.0

    private var appearance: AppearancePreference {
        AppearancePreference(rawValue: appearanceRaw) ?? .system
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                PitchChartView(
                    samples: engine.samples,
                    playhead: engine.playhead,
                    followLive: engine.followLive && engine.isSessionActive,
                    elapsed: engine.elapsed,
                    topInset: proxy.safeAreaInsets.top + topBarHeight + 10,
                    bottomInset: proxy.safeAreaInsets.bottom + bottomBarHeight + 10,
                    timeOrigin: $timeOrigin,
                    secondsVisible: $secondsVisible,
                    midiCenter: $engine.midiCenter,
                    semitonesVisible: $engine.semitonesVisible,
                    onUserMoved: { engine.followLive = false }
                )
                .ignoresSafeArea()

                VStack(spacing: 0) {
                    topOverlay
                        .padding(.horizontal, 12)
                        .padding(.top, 8)
                        .background(heightReader { topBarHeight = $0 })
                    Spacer(minLength: 0)
                    bottomOverlay
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                        .background(heightReader { bottomBarHeight = $0 })
                }
            }
        }
        .sheet(isPresented: $showArchive) {
            archiveSheet
        }
    }

    private var topOverlay: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                iconButton("存档", systemImage: "tray.full") { showArchive = true }
                Spacer()
                Text("音调仪")
                    .font(.headline)
                Spacer()
                appearanceMenu
                iconButton("示例", systemImage: "waveform") { engine.playDemoPhrase() }
                    .disabled(engine.isSessionActive)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(engine.currentNote)
                    .font(.system(size: 36, weight: .semibold, design: .rounded))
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
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .monitorPanel()
    }

    private var bottomOverlay: some View {
        VStack(spacing: 8) {
            Text(engine.statusText)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
            HStack(alignment: .center, spacing: 0) {
                dockButton("新建", systemImage: "plus", enabled: !engine.isSessionActive) {
                    engine.newTake()
                }
                dockButton(
                    engine.isPlaying ? "暂停回放" : "播放",
                    systemImage: engine.isPlaying ? "pause.fill" : "play.fill",
                    enabled: !engine.isSessionActive
                ) {
                    engine.togglePlayback()
                }
                recordButton
                dockButton("结束", systemImage: "stop.fill", enabled: engine.isSessionActive) {
                    engine.endSession()
                }
                dockButton(
                    "保存",
                    systemImage: "square.and.arrow.down",
                    enabled: !engine.isSessionActive && !engine.samples.isEmpty
                ) {
                    engine.saveCurrentTake()
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 10)
        .monitorPanel()
    }

    private var recordButton: some View {
        Button(action: engine.toggleRecordPause) {
            VStack(spacing: 4) {
                Image(systemName: recordSymbol)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 68, height: 68)
                    .background(recordColor, in: Circle())
                Text(recordTitle)
                    .font(.caption2)
                    .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(recordTitle)
    }

    private var recordSymbol: String {
        if engine.isRecording { return "pause.fill" }
        if engine.isPaused { return "mic.fill" }
        return "mic.fill"
    }

    private var recordTitle: String {
        if engine.isRecording { return "暂停" }
        if engine.isPaused { return "继续" }
        return "录制"
    }

    private var recordColor: Color {
        engine.isRecording ? Color.orange : Color.red
    }

    private func dockButton(_ title: String, systemImage: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 36, height: 36)
                Text(title)
                    .font(.caption2)
            }
            .frame(maxWidth: .infinity)
            .foregroundStyle(enabled ? Color.primary : Color.secondary.opacity(0.45))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(title)
    }

    private func iconButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 32, height: 32)
        }
        .accessibilityLabel(title)
    }

    private var appearanceMenu: some View {
        Menu {
            ForEach(AppearancePreference.allCases) { option in
                Button {
                    appearanceRaw = option.rawValue
                } label: {
                    if option == appearance {
                        Label(option.title, systemImage: "checkmark")
                    } else {
                        Text(option.title)
                    }
                }
            }
        } label: {
            Image(systemName: appearance == .dark ? "moon.fill" : "circle.lefthalf.filled")
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 32, height: 32)
        }
        .accessibilityLabel("外观")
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

    private func heightReader(_ update: @escaping (Double) -> Void) -> some View {
        GeometryReader { proxy in
            Color.clear
                .onAppear { update(proxy.size.height) }
                .onChange(of: proxy.size.height) { _, height in
                    update(height)
                }
        }
    }
}

private extension View {
    @ViewBuilder
    func monitorPanel() -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        } else {
            background(.bar, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }
}
