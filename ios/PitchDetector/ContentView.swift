import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var engine = PitchEngine()
    @AppStorage("appearancePreference") private var appearanceRaw = AppearancePreference.system.rawValue
    @Environment(\.colorScheme) private var colorScheme
    @State private var timeOrigin = 0.0
    @State private var secondsVisible = 8.0
    @State private var showArchive = false
    @State private var topBarHeight = 0.0
    @State private var bottomBarHeight = 0.0

    private var appearance: AppearancePreference {
        AppearancePreference(rawValue: appearanceRaw) ?? .system
    }

    private var resolvedScheme: ColorScheme {
        switch appearance {
        case .dark: .dark
        case .light: .light
        case .system: colorScheme
        }
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                PitchChartView(
                    samples: engine.samples,
                    playhead: engine.playhead,
                    followLive: engine.followLive && engine.isSessionActive,
                    elapsed: engine.elapsed,
                    topInset: proxy.safeAreaInsets.top + topBarHeight + 6,
                    bottomInset: proxy.safeAreaInsets.bottom + bottomBarHeight + 6,
                    timeOrigin: $timeOrigin,
                    secondsVisible: $secondsVisible,
                    midiCenter: $engine.midiCenter,
                    semitonesVisible: $engine.semitonesVisible,
                    scheme: resolvedScheme,
                    onUserMoved: { engine.followLive = false }
                )
                .ignoresSafeArea()

                VStack(spacing: 0) {
                    topOverlay
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                        .background(heightReader { topBarHeight = $0 })
                    Spacer(minLength: 0)
                    bottomOverlay
                        .padding(.horizontal, 18)
                        .padding(.bottom, 6)
                        .background(heightReader { bottomBarHeight = $0 })
                }
            }
        }
        .tint(MonitorPalette.curve(resolvedScheme))
        .environment(\.colorScheme, resolvedScheme)
        .onAppear { applyWindowStyle() }
        .onChange(of: appearanceRaw) { _, _ in
            applyWindowStyle()
        }
        .sheet(isPresented: $showArchive) {
            archiveSheet
        }
    }

    private var topOverlay: some View {
        HStack(alignment: .center, spacing: 8) {
            iconButton("存档", systemImage: "tray.full") { showArchive = true }
            Text(engine.currentNote)
                .font(.system(size: 28, weight: .semibold, design: .rounded))
                .foregroundStyle(MonitorPalette.ink(resolvedScheme))
                .monospacedDigit()
            Text(topDetail)
                .font(.caption)
                .foregroundStyle(MonitorPalette.muted(resolvedScheme))
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(engine.rangeText)
                .font(.caption2)
                .foregroundStyle(MonitorPalette.muted(resolvedScheme))
            appearanceMenu
            iconButton("示例", systemImage: "waveform") { engine.playDemoPhrase() }
                .disabled(engine.isSessionActive)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .monitorGlass(in: Capsule())
    }

    private var topDetail: String {
        if engine.currentHz > 0 {
            return String(format: "%.0f Hz  %+.0f", engine.currentHz, engine.currentCents)
        }
        if engine.isRecording { return "录音中" }
        if engine.isPaused { return "已暂停" }
        if engine.isPlaying { return "回放中" }
        if !engine.samples.isEmpty { return "可回看" }
        return "等待声音"
    }

    private var bottomOverlay: some View {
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
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .monitorGlass(in: Capsule())
    }

    private var recordButton: some View {
        Group {
            if #available(iOS 26.0, *) {
                Button(action: engine.toggleRecordPause) {
                    Image(systemName: recordSymbol)
                        .font(.system(size: 20, weight: .semibold))
                        .frame(width: 52, height: 52)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.circle)
                .tint(recordColor)
            } else {
                Button(action: engine.toggleRecordPause) {
                    Image(systemName: recordSymbol)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 52, height: 52)
                        .background(recordColor, in: Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityLabel(recordTitle)
    }

    private var recordSymbol: String {
        engine.isRecording ? "pause.fill" : "mic.fill"
    }

    private var recordTitle: String {
        if engine.isRecording { return "暂停" }
        if engine.isPaused { return "继续" }
        return "录制"
    }

    private var recordColor: Color {
        engine.isRecording ? MonitorPalette.pause(resolvedScheme) : MonitorPalette.record(resolvedScheme)
    }

    private func dockButton(_ title: String, systemImage: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .regular))
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(enabled ? MonitorPalette.ink(resolvedScheme).opacity(0.78) : MonitorPalette.muted(resolvedScheme).opacity(0.35))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(title)
    }

    private func iconButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(MonitorPalette.ink(resolvedScheme))
                .frame(width: 32, height: 32)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private var appearanceMenu: some View {
        Menu {
            ForEach(AppearancePreference.allCases) { option in
                Button {
                    appearanceRaw = option.rawValue
                    applyWindowStyle()
                    DispatchQueue.main.async {
                        applyWindowStyle()
                    }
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
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(MonitorPalette.ink(resolvedScheme))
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

    private func applyWindowStyle() {
        let style: UIUserInterfaceStyle
        switch appearance {
        case .dark: style = .dark
        case .light: style = .light
        case .system: style = .unspecified
        }
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                window.overrideUserInterfaceStyle = style
                window.rootViewController?.overrideUserInterfaceStyle = style
                window.rootViewController?.setNeedsStatusBarAppearanceUpdate()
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
    func monitorGlass(in shape: some Shape) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else {
            self
        }
    }
}
