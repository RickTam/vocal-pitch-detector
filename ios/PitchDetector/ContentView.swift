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
    @StateObject private var access = LifetimeAccess()
    @Environment(\.scenePhase) private var appPhase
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
    @State private var report: VoiceReport?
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
                        .accessibilityLabel(String(localized: "存档"))
                    }
                    .duoBarPriority(.low, enabled: usesVerticalBars)
                    ToolbarItem(placement: .principal) {
                        VStack(spacing: 1) {
                            HStack(spacing: 8) {
                                Text(principalTitle)
                                    .lineLimit(1).minimumScaleFactor(0.65)
                                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                if engine.currentHz > 0 { TuningMeter(cents: engine.currentCents) }
                            }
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
                        .accessibilityLabel(String(localized: "设置"))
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
        .task(id: appPhase) { if appPhase == .active { await access.refresh() } }
        .modifier(PurchasePresenter(access: access, source: .save))
        .sheet(isPresented: $showArchive) {
            archiveSheet.modifier(PurchasePresenter(access: access, source: .history))
        }
        .sheet(isPresented: $showTools, onDismiss: { report = nil }) {
            toolsSheet.modifier(PurchasePresenter(access: access, source: .export))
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
        if engine.isRecording { return String(localized: "录音中") }
        if engine.isPaused { return String(localized: "已暂停") }
        if engine.isPlaying { return String(localized: "回放中") }
        if !engine.samples.isEmpty { return String(localized: "可回看") }
        return AppName.display
    }

    private var principalDetail: String {
        if engine.currentHz > 0 {
            return String(format: "%.0f Hz   %+.0f ¢", engine.currentHz, engine.currentCents)
        }
        if engine.metronomeRunning { return String(localized: "节拍器") + " \(Int(engine.metronomeBPM)) BPM" }
        if !engine.samples.isEmpty { return engine.rangeText }
        return engine.statusText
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
            .accessibilityLabel(String(localized: "新建"))
        }
        .duoBarPriority(.high, enabled: usesVerticalBars)
        ToolbarItem(placement: .bottomBar) {
            Button {
                engine.togglePlayback()
            } label: {
                Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
            }
            .disabled(engine.isSessionActive)
            .accessibilityLabel(engine.isPlaying ? String(localized: "暂停回放") : String(localized: "播放"))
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
            .accessibilityLabel(String(localized: "结束"))
        }
        .duoBarPriority(.high, enabled: usesVerticalBars)
        ToolbarItem(placement: .bottomBar) {
            Button {
                saveRecording()
            } label: {
                saveIcon
            }
            .disabled(engine.isSessionActive || engine.samples.isEmpty)
            .accessibilityLabel(String(localized: "保存"))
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
            .accessibilityLabel(String(localized: "新建"))
            Button {
                engine.togglePlayback()
            } label: {
                Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                    .frame(width: 36, height: 36)
            }
            .disabled(engine.isSessionActive)
            .accessibilityLabel(engine.isPlaying ? String(localized: "暂停回放") : String(localized: "播放"))
            recordButton
            Button {
                engine.endSession()
            } label: {
                Image(systemName: "stop.fill")
                    .frame(width: 36, height: 36)
            }
            .disabled(!engine.isSessionActive)
            .accessibilityLabel(String(localized: "结束"))
            Button {
                saveRecording()
            } label: {
                saveIcon.frame(width: 36, height: 36)
            }
            .disabled(engine.isSessionActive || engine.samples.isEmpty)
            .accessibilityLabel(String(localized: "保存"))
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
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(recordTitle)
    }

    private var recordSymbol: String {
        engine.isRecording ? "pause.fill" : "mic.fill"
    }

    private var recordTitle: String {
        if engine.isRecording { return String(localized: "暂停") }
        if engine.isPaused { return String(localized: "继续") }
        return String(localized: "录制")
    }

    private var recordColor: Color {
        engine.isRecording ? MonitorPalette.pause(resolvedScheme) : MonitorPalette.record(resolvedScheme)
    }

    private var saveIcon: some View {
        FloppySaveIcon()
            .fill(style: FillStyle(eoFill: true))
            .frame(width: 22, height: 22)
    }

    private func saveRecording() {
        let count = engine.savedTakes.count
        let atLimit = engine.freeTakes.count == 3
        engine.saveCurrentTake()
        if atLimit && engine.savedTakes.count > count {
            access.request(.save, allowed: { !engine.isSessionActive && !showArchive && !showTools })
        }
    }

    private var archiveSheet: some View {
        NavigationStack {
            Group {
                if engine.savedTakes.isEmpty {
                    ContentUnavailableView(String(localized: "还没有保存的录音"), systemImage: "tray")
                } else {
                    let visible = access.unlocked ? engine.savedTakes : engine.freeTakes
                    List(visible, selection: selectingTakes ? $selectedTakes : nil) { take in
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
                            Button(String(localized: "重命名")) {
                                renameText = take.title
                                renameTarget = take
                            }
                            Button(String(localized: "删除"), role: .destructive) {
                                engine.deleteTakes([take.id])
                            }
                        }
                    }
                    .environment(\.editMode, .constant(selectingTakes ? .active : .inactive))
                    .safeAreaInset(edge: .bottom) {
                        if visible.count < engine.savedTakes.count && !selectingTakes {
                            Button(String(localized: "查看更早的录音 · 一次买断")) {
                                access.request(.history, allowed: { showArchive && !engine.isSessionActive })
                            }
                            .disabled(engine.isSessionActive || access.busy)
                            .padding()
                        }
                    }
                }
            }
            .navigationTitle(String(localized: "录音记录"))
            .alert(String(localized: "重命名"), isPresented: Binding(
                get: { renameTarget != nil },
                set: { if !$0 { renameTarget = nil } }
            )) {
                TextField(String(localized: "名称"), text: $renameText)
                Button(String(localized: "取消"), role: .cancel) { renameTarget = nil }
                Button(String(localized: "完成")) {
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
                    .accessibilityLabel(String(localized: "关闭"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(selectingTakes ? String(localized: "完成") : String(localized: "选择")) {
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
                            Text(String(localized: "删除"))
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
                Section(String(localized: "音准与练习")) {
                    Stepper(String(localized: "A4 标准音") + " A4 · \(engine.reference) Hz", value: Binding(
                        get: { engine.reference },
                        set: { engine.tune($0); report = nil }
                    ), in: 420...460).disabled(engine.isSessionActive)
                    if engine.reference != 440 {
                        Button(String(localized: "恢复 440 Hz")) { engine.tune(440); report = nil }.disabled(engine.isSessionActive)
                    }
                    Text(String(localized: "从舒适音开始，逐级唱低再唱高，每音保持约 1 秒。分析颤音时请持续唱同一个音至少 2 秒。"))
                        .font(.footnote).foregroundStyle(.secondary)
                    if !engine.samples.isEmpty {
                        Button(String(localized: "分析音域、长音与颤音")) { report = engine.analyze() }
                            .disabled(engine.isSessionActive)
                    }
                }
                if let report, !engine.isSessionActive { VocalResults(report: report) }
                Section(String(localized: "一次买断")) {
                    if access.unlocked {
                        Label(String(localized: "已买断 · 不限录音条数，可导出"), systemImage: "checkmark.circle")
                    } else {
                        Text(String(localized: "免费版可回放最近 3 条录音。一次买断后可查看本机全部历史并导出。"))
                    }
                    Button(String(localized: "恢复购买")) { access.restore() }
                        .disabled(!access.configured || access.busy || engine.isSessionActive)
                    if access.busy { ProgressView() }
                }
                Section(String(localized: "外观")) {
                    Picker(String(localized: "主题"), selection: Binding(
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
                Section(String(localized: "曲线")) {
                    Toggle(String(localized: "曲线滤波"), isOn: Binding(
                        get: { engine.curveFilterEnabled },
                        set: { engine.setCurveFilter($0) }
                    ))
                    Toggle(String(localized: "锁定纵向滚动"), isOn: Binding(
                        get: { engine.lockVertical },
                        set: { engine.setLockVertical($0) }
                    ))
                    Picker(String(localized: "键盘尺寸"), selection: Binding(
                        get: { engine.keyboardSize },
                        set: { engine.setKeyboardSize($0) }
                    )) {
                        ForEach(KeyboardSize.allCases) { size in
                            Text(size.title).tag(size)
                        }
                    }
                }
                Section(String(localized: "节拍")) {
                    Toggle(String(localized: "横轴节拍刻度"), isOn: Binding(
                        get: { engine.beatGridEnabled },
                        set: { engine.setBeatGrid($0) }
                    ))
                    Stepper(String(localized: "速度") + " \(Int(engine.metronomeBPM)) BPM", value: Binding(
                        get: { engine.metronomeBPM },
                        set: { engine.setMetronomeBPM($0) }
                    ), in: 40...208, step: 1)
                    Picker(String(localized: "每小节"), selection: Binding(
                        get: { engine.beatsPerBar },
                        set: { engine.setBeatsPerBar($0) }
                    )) {
                        Text("2").tag(2)
                        Text("3").tag(3)
                        Text("4").tag(4)
                    }
                    Button(engine.metronomeRunning ? String(localized: "停止节拍器") : String(localized: "开始节拍器")) {
                        engine.toggleMetronome()
                    }
                }
                Section(String(localized: "音频")) {
                    Button(String(localized: "导入音频并识别音高")) {
                        showTools = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            importAudio = true
                        }
                    }
                    Button(String(localized: "导出当前音频")) {
                        access.request(.export, allowed: { showTools && !engine.isSessionActive }) {
                            presentExport(engine.audioFileURL)
                        }
                    }
                    .disabled(engine.audioFileURL == nil || engine.isSessionActive || access.busy)
                    Button(String(localized: "导出 MIDI")) {
                        access.request(.export, allowed: { showTools && !engine.isSessionActive }) {
                            presentExport(engine.exportMidi())
                        }
                    }
                    .disabled(!engine.canExportMidi || engine.isSessionActive || access.busy)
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
            .navigationTitle(String(localized: "设置"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        showTools = false
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel(String(localized: "关闭"))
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
                Text(String(localized: "让学唱歌更简单"))
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(slogan)
                    .padding(.top, 6)
                Text(String(localized: "按你的音域安排，打开就能唱。"))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(note)
                    .padding(.top, 10)
                Text(String(localized: "打开 VocalFit"))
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
        .accessibilityLabel(String(localized: "打开 VocalFit，让学唱歌更简单"))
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

private struct FloppySaveIcon: Shape {
    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let originX = rect.midX - side / 2
        let originY = rect.midY - side / 2
        func x(_ value: CGFloat) -> CGFloat { originX + value / 24 * side }
        func y(_ value: CGFloat) -> CGFloat { originY + value / 24 * side }
        func box(_ left: CGFloat, _ top: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
            CGRect(x: x(left), y: y(top), width: width / 24 * side, height: height / 24 * side)
        }
        var path = Path()
        path.move(to: CGPoint(x: x(6), y: y(2)))
        path.addLine(to: CGPoint(x: x(15), y: y(2)))
        path.addLine(to: CGPoint(x: x(22), y: y(9)))
        path.addLine(to: CGPoint(x: x(22), y: y(18)))
        path.addQuadCurve(to: CGPoint(x: x(18), y: y(22)), control: CGPoint(x: x(22), y: y(22)))
        path.addLine(to: CGPoint(x: x(6), y: y(22)))
        path.addQuadCurve(to: CGPoint(x: x(2), y: y(18)), control: CGPoint(x: x(2), y: y(22)))
        path.addLine(to: CGPoint(x: x(2), y: y(6)))
        path.addQuadCurve(to: CGPoint(x: x(6), y: y(2)), control: CGPoint(x: x(2), y: y(2)))
        path.closeSubpath()
        let corner = CGSize(width: side * 0.06, height: side * 0.06)
        path.addRoundedRect(in: box(7, 4, 6.5, 4.2), cornerSize: corner)
        path.addRoundedRect(in: box(5.5, 12.5, 13, 6.5), cornerSize: corner)
        return path
    }
}

private struct TuningMeter: View {
    let cents: Double
    var body: some View {
        let color: Color = abs(cents) <= 10 ? .green : .orange
        HStack(spacing: 4) {
            ZStack {
                Capsule().fill(.secondary.opacity(0.25)).frame(width: 76, height: 4)
                Capsule().fill(.green.opacity(0.45)).frame(width: 15, height: 6)
                Capsule().fill(color).frame(width: 3, height: 14).offset(x: cents * 0.76)
            }
            Text(abs(cents) <= 10 ? String(localized: "准") : (cents < 0 ? String(localized: "偏低") : String(localized: "偏高")))
                .font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.65).foregroundStyle(color)
        }
    }
}

private struct VocalResults: View {
    let report: VoiceReport
    var body: some View {
        Section(String(localized: "有效音域")) {
            if report.notes == 0 {
                Text(String(localized: "没有找到持续 0.25 秒以上的音，请再唱一次。"))
            } else {
                LabeledContent(String(localized: "最低音 — 最高音"), value: PitchMath.noteName(midi: report.low) + " — " + PitchMath.noteName(midi: report.high))
                LabeledContent(String(localized: "跨度"), value: "\(Int(report.high.rounded() - report.low.rounded()))" + " " + String(localized: "半音"))
            }
        }
        if report.notes > 0 {
            Section(String(localized: "最长持续音") + " · " + PitchMath.noteName(midi: report.pitch)) {
                LabeledContent(String(localized: "开始时间"), value: String(format: "%.2f s", report.start))
                LabeledContent(String(localized: "持续时间"), value: String(format: "%.2f s", report.duration))
                LabeledContent(String(localized: "平均偏差"), value: String(format: "%+.1f ¢", PitchMath.cents(midi: report.pitch)))
                LabeledContent(String(localized: "音高标准差"), value: String(format: "%.1f ¢", report.deviation))
                Text(String(localized: "标准差越小，音高越稳。自然颤音也会增加这个数值。")).font(.footnote).foregroundStyle(.secondary)
            }
            Section(String(localized: "该长音的颤音")) {
                if report.rate > 0 {
                    LabeledContent(String(localized: "频率"), value: String(format: "%.1f Hz", report.rate))
                    LabeledContent(String(localized: "平均振幅"), value: String(format: "±%.1f ¢", report.depth))
                    LabeledContent(String(localized: "周期变异系数"), value: String(format: "%.1f%%", report.period_cv))
                    Text(String(localized: "周期变异系数越低，颤音越均匀。")).font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text(String(localized: "未检测到连续、规律的颤音。"))
                }
            }
        }
    }
}
