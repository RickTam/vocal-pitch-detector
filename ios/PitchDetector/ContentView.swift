import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var engine = PitchEngine()
    @AppStorage("appearancePreference") private var appearanceRaw = AppearancePreference.system.rawValue
    @Environment(\.colorScheme) private var colorScheme
    @State private var timeOrigin = 0.0
    @State private var secondsVisible = 8.0
    @State private var showArchive = false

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
        NavigationStack {
            GeometryReader { proxy in
                PitchChartView(
                    samples: engine.samples,
                    playhead: engine.isPlaying ? engine.playhead : nil,
                    followLive: engine.followLive && engine.isSessionActive,
                    elapsed: engine.elapsed,
                    topInset: proxy.safeAreaInsets.top + 8,
                    bottomInset: proxy.safeAreaInsets.bottom + 8,
                    timeOrigin: $timeOrigin,
                    secondsVisible: $secondsVisible,
                    midiCenter: $engine.midiCenter,
                    semitonesVisible: $engine.semitonesVisible,
                    scheme: resolvedScheme,
                    onUserMoved: { engine.followLive = false }
                )
                .ignoresSafeArea()
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarVisibility(.visible, for: .navigationBar, .bottomBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showArchive = true
                    } label: {
                        Image(systemName: "tray.full")
                    }
                    .accessibilityLabel("存档")
                }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 1) {
                        Text(principalTitle)
                            .font(.system(size: 20, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        Text(principalDetail)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    appearanceMenu
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        engine.playDemoPhrase()
                    } label: {
                        Image(systemName: "waveform")
                    }
                    .disabled(engine.isSessionActive)
                    .accessibilityLabel("示例")
                }
                bottomToolbar
            }
        }
        .tint(MonitorPalette.ink(resolvedScheme))
        .environment(\.colorScheme, resolvedScheme)
        .onAppear { applyWindowStyle() }
        .onChange(of: appearanceRaw) { _, _ in
            applyWindowStyle()
        }
        .sheet(isPresented: $showArchive) {
            archiveSheet
        }
    }

    private var principalTitle: String {
        if engine.currentHz > 0 { return engine.currentNote }
        if engine.isRecording { return "录音中" }
        if engine.isPaused { return "已暂停" }
        if engine.isPlaying { return "回放中" }
        if !engine.samples.isEmpty { return "可回看" }
        return "音调仪"
    }

    private var principalDetail: String {
        if engine.currentHz > 0 {
            return String(format: "%.0f Hz   %+.0f 音分", engine.currentHz, engine.currentCents)
        }
        if !engine.samples.isEmpty { return engine.rangeText }
        return "等待声音"
    }

    @ToolbarContentBuilder
    private var bottomToolbar: some ToolbarContent {
        ToolbarItem(placement: .bottomBar) {
            Button {
                engine.newTake()
            } label: {
                Image(systemName: "plus")
            }
            .disabled(engine.isSessionActive)
            .accessibilityLabel("新建")
        }
        ToolbarItem(placement: .bottomBar) {
            Button {
                engine.togglePlayback()
            } label: {
                Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
            }
            .disabled(engine.isSessionActive)
            .accessibilityLabel(engine.isPlaying ? "暂停回放" : "播放")
        }
        if #available(iOS 26.0, *) {
            ToolbarSpacer(.flexible, placement: .bottomBar)
        }
        if #available(iOS 26.0, *) {
            ToolbarItem(placement: .bottomBar) {
                recordButton
            }
            .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .bottomBar) {
                recordButton
            }
        }
        if #available(iOS 26.0, *) {
            ToolbarSpacer(.flexible, placement: .bottomBar)
        }
        ToolbarItem(placement: .bottomBar) {
            Button {
                engine.endSession()
            } label: {
                Image(systemName: "stop.fill")
            }
            .disabled(!engine.isSessionActive)
            .accessibilityLabel("结束")
        }
        ToolbarItem(placement: .bottomBar) {
            Button {
                engine.saveCurrentTake()
            } label: {
                Image(systemName: "square.and.arrow.down")
            }
            .disabled(engine.isSessionActive || engine.samples.isEmpty)
            .accessibilityLabel("保存")
        }
    }

    private var recordButton: some View {
        Button(action: engine.toggleRecordPause) {
            Image(systemName: recordSymbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .background(recordColor, in: Circle())
        }
        .buttonStyle(.plain)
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
}
