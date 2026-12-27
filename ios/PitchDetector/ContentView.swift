import SwiftUI
import UIKit
import UniformTypeIdentifiers

private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.popoverPresentationController?.sourceView = controller.view
        controller.popoverPresentationController?.sourceRect = CGRect(x: 0, y: 0, width: 1, height: 1)
        controller.popoverPresentationController?.permittedArrowDirections = []
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct ContentView: View {
    @StateObject private var engine = PitchEngine()
    @AppStorage("appearancePreference") private var appearanceRaw = AppearancePreference.system.rawValue
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var verticalBarsActive = false
    @State private var windowInsets = EdgeInsets()
    @State private var timeOrigin = 0.0
    @State private var secondsVisible = 8.0
    @State private var showArchive = false
    @State private var selectingTakes = false
    @State private var selectedTakes = Set<UUID>()
    @State private var renameTarget: SavedTake?
    @State private var renameText = ""
    @State private var showTools = false
    @State private var importAudio = false
    @State private var exportURL: URL?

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

    private var usesVerticalBars: Bool { verticalBarsActive }

    private func monitorInsets(proxy: GeometryProxy) -> EdgeInsets {
        let proxyInsets = proxy.safeAreaInsets
        if proxyInsets.top + proxyInsets.bottom + proxyInsets.leading + proxyInsets.trailing > 0 {
            return proxyInsets
        }
        return windowInsets
    }

    private func usesWideControls(size: CGSize) -> Bool {
        // Duo side bars already hold the actions, so keep the chart clear instead of adding a second bar.
        if usesVerticalBars { return false }
        if horizontalSizeClass == .regular { return true }
        return size.width > size.height && size.width >= 450
    }

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let wideControls = usesWideControls(size: proxy.size)
                let insets = monitorInsets(proxy: proxy)
                // The system bottom bar floats over the chart, so the time labels need the bar's height, not just the home-indicator inset.
                let bottomClearance: CGFloat = wideControls ? 78 : (usesVerticalBars ? 8 : 44)
                PitchChartView(
                    samples: engine.chartSamples,
                    playhead: engine.isPlaying ? engine.playhead : nil,
                    followLive: engine.followLive && engine.isSessionActive,
                    elapsed: engine.elapsed,
                    topInset: insets.top + 8,
                    bottomInset: insets.bottom + bottomClearance,
                    leadingInset: insets.leading,
                    trailingInset: insets.trailing,
                    timeOrigin: $timeOrigin,
                    secondsVisible: $secondsVisible,
                    midiCenter: $engine.midiCenter,
                    semitonesVisible: $engine.semitonesVisible,
                    scheme: resolvedScheme,
                    keyboardWidth: engine.keyboardSize.width,
                    lockVertical: engine.lockVertical,
                    beatGridEnabled: engine.beatGridEnabled,
                    metronomeBPM: engine.metronomeBPM,
                    beatsPerBar: engine.beatsPerBar,
                    onUserMoved: { engine.followLive = false },
                    onKeyDown: { engine.playKey($0) },
                    onKeyUp: { engine.releaseKey() }
                )
                .ignoresSafeArea()
                .overlay(alignment: .bottom) {
                    if wideControls {
                        wideBottomBar
                            .padding(.bottom, 12)
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
                .toolbarVisibility(.visible, for: .navigationBar)
                .toolbarVisibility(wideControls ? .hidden : .visible, for: .bottomBar)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            showArchive = true
                        } label: {
                            Image(systemName: "tray.full")
                        }
                        .accessibilityLabel("存档")
                    }
                    .duoBarPriority(.low, enabled: usesVerticalBars)
                    ToolbarItem(placement: .principal) {
                        VStack(spacing: 1) {
                            Text(principalTitle)
                                .font(.system(size: engine.currentHz > 0 ? 26 : 20, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                            Text(principalDetail)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showTools = true
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                        }
                        .accessibilityLabel("设置")
                    }
                    .duoBarPriority(.low, enabled: usesVerticalBars)
                    if !wideControls {
                        bottomToolbar
                    }
                }
            }
            .ignoresSafeArea()
            .modifier(VerticalBarState(active: $verticalBarsActive))
            .background(WindowSafeAreaReader(insets: $windowInsets))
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
        .sheet(isPresented: $showTools) {
            toolsSheet
        }
        .fileImporter(isPresented: $importAudio, allowedContentTypes: [.audio]) { result in
            if case .success(let url) = result {
                engine.importAudio(from: url)
            }
        }
        .sheet(isPresented: Binding(
            get: { exportURL != nil },
            set: { if !$0 { exportURL = nil } }
        )) {
            if let exportURL {
                ShareSheet(url: exportURL)
            }
        }
    }

    private var principalTitle: String {
        if engine.currentHz > 0 { return engine.currentNote }
        if engine.isRecording { return "录音中" }
        if engine.isPaused { return "已暂停" }
        if engine.isPlaying { return "回放中" }
        if !engine.samples.isEmpty { return "可回看" }
        return AppName.display
    }

    private var principalDetail: String {
        if engine.currentHz > 0 {
            return String(format: "%.0f Hz   %+.0f 音分", engine.currentHz, engine.currentCents)
        }
        if engine.metronomeRunning { return "节拍器 \(Int(engine.metronomeBPM)) BPM" }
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
        .duoBarPriority(.high, enabled: usesVerticalBars)
        ToolbarItem(placement: .bottomBar) {
            Button {
                engine.togglePlayback()
            } label: {
                Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
            }
            .disabled(engine.isSessionActive)
            .accessibilityLabel(engine.isPlaying ? "暂停回放" : "播放")
        }
        .duoBarPriority(.high, enabled: usesVerticalBars)
        if !usesVerticalBars, #available(iOS 26.0, *) {
            ToolbarSpacer(.flexible, placement: .bottomBar)
        }
        if usesVerticalBars {
            ToolbarItem(placement: .bottomBar) {
                Button(action: engine.toggleRecordPause) {
                    Image(systemName: recordSymbol)
                }
                .tint(recordColor)
                .accessibilityLabel(recordTitle)
            }
            .duoBarPriority(.high, enabled: true)
        } else if #available(iOS 26.0, *) {
            ToolbarItem(placement: .bottomBar) {
                recordButton
            }
            .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .bottomBar) {
                recordButton
            }
        }
        if !usesVerticalBars, #available(iOS 26.0, *) {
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
        .duoBarPriority(.high, enabled: usesVerticalBars)
        ToolbarItem(placement: .bottomBar) {
            Button {
                engine.saveCurrentTake()
            } label: {
                Image(systemName: "square.and.arrow.down")
            }
            .disabled(engine.isSessionActive || engine.samples.isEmpty)
            .accessibilityLabel("保存")
        }
        .duoBarPriority(.high, enabled: usesVerticalBars)
    }

    private var wideBottomBar: some View {
        HStack(spacing: 18) {
            Button {
                engine.newTake()
            } label: {
                Image(systemName: "plus")
                    .frame(width: 36, height: 36)
            }
            .disabled(engine.isSessionActive)
            .accessibilityLabel("新建")
            Button {
                engine.togglePlayback()
            } label: {
                Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                    .frame(width: 36, height: 36)
            }
            .disabled(engine.isSessionActive)
            .accessibilityLabel(engine.isPlaying ? "暂停回放" : "播放")
            recordButton
            Button {
                engine.endSession()
            } label: {
                Image(systemName: "stop.fill")
                    .frame(width: 36, height: 36)
            }
            .disabled(!engine.isSessionActive)
            .accessibilityLabel("结束")
            Button {
                engine.saveCurrentTake()
            } label: {
                Image(systemName: "square.and.arrow.down")
                    .frame(width: 36, height: 36)
            }
            .disabled(engine.isSessionActive || engine.samples.isEmpty)
            .accessibilityLabel("保存")
        }
        .font(.system(size: 17, weight: .semibold))
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar, in: Capsule())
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

    private var archiveSheet: some View {
        NavigationStack {
            Group {
                if engine.savedTakes.isEmpty {
                    ContentUnavailableView("还没有保存的录音", systemImage: "tray")
                } else {
                    List(engine.savedTakes, selection: selectingTakes ? $selectedTakes : nil) { take in
                        Button {
                            guard !selectingTakes else { return }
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
                        .tag(take.id)
                        .contextMenu {
                            Button("重命名") {
                                renameText = take.title
                                renameTarget = take
                            }
                            Button("删除", role: .destructive) {
                                engine.deleteTakes([take.id])
                            }
                        }
                    }
                    .environment(\.editMode, .constant(selectingTakes ? .active : .inactive))
                }
            }
            .navigationTitle("录音记录")
            .alert("重命名", isPresented: Binding(
                get: { renameTarget != nil },
                set: { if !$0 { renameTarget = nil } }
            )) {
                TextField("名称", text: $renameText)
                Button("取消", role: .cancel) { renameTarget = nil }
                Button("完成") {
                    if let renameTarget {
                        engine.renameTake(renameTarget.id, title: renameText)
                    }
                    renameTarget = nil
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        selectingTakes = false
                        selectedTakes.removeAll()
                        showArchive = false
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("关闭")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(selectingTakes ? "完成" : "选择") {
                        selectingTakes.toggle()
                        if !selectingTakes { selectedTakes.removeAll() }
                    }
                    .disabled(engine.savedTakes.isEmpty)
                }
                if selectingTakes {
                    ToolbarItem(placement: .bottomBar) {
                        Button {
                            engine.deleteTakes(selectedTakes)
                            selectedTakes.removeAll()
                        } label: {
                            Text("删除")
                                .fontWeight(.semibold)
                                .foregroundStyle(selectedTakes.isEmpty ? Color.red.opacity(0.35) : Color.red)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)
                        .tint(.red)
                        .disabled(selectedTakes.isEmpty)
                    }
                }
            }
        }
    }

    private var toolsSheet: some View {
        NavigationStack {
            Form {
                Section("外观") {
                    Picker("主题", selection: Binding(
                        get: { appearance },
                        set: { option in
                            appearanceRaw = option.rawValue
                            applyWindowStyle()
                            DispatchQueue.main.async {
                                applyWindowStyle()
                            }
                        }
                    )) {
                        ForEach(AppearancePreference.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                }
                Section("曲线") {
                    Toggle("曲线滤波", isOn: Binding(
                        get: { engine.curveFilterEnabled },
                        set: { engine.setCurveFilter($0) }
                    ))
                    Toggle("锁定纵向滚动", isOn: Binding(
                        get: { engine.lockVertical },
                        set: { engine.setLockVertical($0) }
                    ))
                    Picker("键盘尺寸", selection: Binding(
                        get: { engine.keyboardSize },
                        set: { engine.setKeyboardSize($0) }
                    )) {
                        ForEach(KeyboardSize.allCases) { size in
                            Text(size.title).tag(size)
                        }
                    }
                }
                Section("节拍") {
                    Toggle("横轴节拍刻度", isOn: Binding(
                        get: { engine.beatGridEnabled },
                        set: { engine.setBeatGrid($0) }
                    ))
                    Stepper("速度 \(Int(engine.metronomeBPM)) BPM", value: Binding(
                        get: { engine.metronomeBPM },
                        set: { engine.setMetronomeBPM($0) }
                    ), in: 40...208, step: 1)
                    Picker("每小节", selection: Binding(
                        get: { engine.beatsPerBar },
                        set: { engine.setBeatsPerBar($0) }
                    )) {
                        Text("2").tag(2)
                        Text("3").tag(3)
                        Text("4").tag(4)
                    }
                    Button(engine.metronomeRunning ? "停止节拍器" : "开始节拍器") {
                        engine.toggleMetronome()
                    }
                }
                Section("音频") {
                    Button("导入音频并识别音高") {
                        showTools = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            importAudio = true
                        }
                    }
                    Button("导出当前音频") {
                        presentExport(engine.audioFileURL)
                    }
                    .disabled(engine.audioFileURL == nil)
                    Button("导出 MIDI") {
                        presentExport(engine.exportMidi())
                    }
                    .disabled(!engine.canExportMidi)
                }
                Section {
                    VocalFitGuide(scheme: resolvedScheme) {
                        guard let url = URL(string: "https://apps.apple.com/app/id6759431079") else { return }
                        UIApplication.shared.open(url)
                    }
                }
                .listRowInsets(EdgeInsets(top: 6, leading: 4, bottom: 6, trailing: 4))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            .navigationTitle("设置")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        showTools = false
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("关闭")
                }
            }
        }
    }

    private func presentExport(_ url: URL?) {
        guard let url else { return }
        showTools = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            exportURL = url
        }
    }

    private struct VerticalBarState: ViewModifier {
        @Binding var active: Bool

        func body(content: Content) -> some View {
            if #available(iOS 27.1, *) {
                content.modifier(VerticalBarProbe(active: $active))
            } else {
                content
            }
        }
    }

    @available(iOS 27.1, *)
    private struct VerticalBarProbe: ViewModifier {
        @Environment(\.toolbarVerticalEdge) private var edge
        @Binding var active: Bool

        func body(content: Content) -> some View {
            content
                .onAppear { active = edge != nil }
                .onChange(of: edge) { _, newEdge in
                    active = newEdge != nil
                }
        }
    }

    private struct WindowSafeAreaReader: UIViewRepresentable {
        @Binding var insets: EdgeInsets

        func makeUIView(context: Context) -> SafeAreaView {
            let view = SafeAreaView()
            view.onChange = { insets = $0 }
            return view
        }

        func updateUIView(_ view: SafeAreaView, context: Context) {
            view.onChange = { insets = $0 }
            view.publish()
        }

        final class SafeAreaView: UIView {
            var onChange: ((EdgeInsets) -> Void)?

            override func didMoveToWindow() {
                super.didMoveToWindow()
                publish()
            }

            override func safeAreaInsetsDidChange() {
                super.safeAreaInsetsDidChange()
                publish()
            }

            override func layoutSubviews() {
                super.layoutSubviews()
                publish()
            }

            func publish() {
                let raw = window?.safeAreaInsets ?? safeAreaInsets
                let next = EdgeInsets(top: raw.top, leading: raw.left, bottom: raw.bottom, trailing: raw.right)
                DispatchQueue.main.async { [weak self] in
                    self?.onChange?(next)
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

private struct VocalFitGuide: View {
    var scheme: ColorScheme
    var open: () -> Void

    private var dark: Bool { scheme == .dark }
    private var card: Color { dark ? Color(red: 0.090, green: 0.090, blue: 0.090) : Color(red: 0.941, green: 0.941, blue: 0.941) }
    private var title: Color { dark ? .white : Color(red: 0.067, green: 0.067, blue: 0.067) }
    private var slogan: Color { dark ? Color(red: 0.894, green: 0.894, blue: 0.894) : Color(red: 0.227, green: 0.227, blue: 0.227) }
    private var note: Color { Color(red: 0.541, green: 0.541, blue: 0.541) }
    private var buttonFill: Color { dark ? .white : Color(red: 0.090, green: 0.090, blue: 0.090) }
    private var buttonInk: Color { dark ? Color(red: 0.067, green: 0.067, blue: 0.067) : .white }

    var body: some View {
        Button(action: open) {
            VStack(spacing: 0) {
                Image("VocalFitIcon")
                    .resizable()
                    .scaledToFill()
                    .frame(width: 120, height: 120)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                Text("VocalFit")
                    .font(.system(size: 32, weight: .black))
                    .foregroundStyle(title)
                    .padding(.top, 16)
                Text("让学唱歌更简单")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(slogan)
                    .padding(.top, 6)
                Text("按你的音域安排，打开就能唱。")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(note)
                    .padding(.top, 10)
                Text("打开 VocalFit")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(buttonInk)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(buttonFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.top, 18)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 22)
            .frame(maxWidth: .infinity)
            .background(card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("打开 VocalFit，让学唱歌更简单")
    }
}

private extension ToolbarContent {
    @ToolbarContentBuilder
    func duoBarPriority(_ priority: DuoBarPriority, enabled: Bool) -> some ToolbarContent {
        if enabled, #available(iOS 27.0, *) {
            visibilityPriority(priority.systemValue)
        } else {
            self
        }
    }
}

private enum DuoBarPriority {
    case low
    case high

    @available(iOS 27.0, *)
    var systemValue: ToolbarItemVisibilityPriority {
        switch self {
        case .low: .low
        case .high: .high
        }
    }
}
