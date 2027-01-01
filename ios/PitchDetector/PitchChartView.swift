import SwiftUI
import UIKit

struct PitchChartView: View {
    let samples: [PitchSample]
    let playhead: Double?
    let followLive: Bool
    let elapsed: Double
    var topInset: Double = 10
    var bottomInset: Double = 28
    var leadingInset: Double = 0
    var trailingInset: Double = 0
    @Binding var timeOrigin: Double
    @Binding var secondsVisible: Double
    @Binding var midiCenter: Double
    @Binding var semitonesVisible: Double
    var scheme: ColorScheme
    var keyboardWidth: CGFloat = 36
    var lockVertical = false
    var beatGridEnabled = false
    var metronomeBPM = 80.0
    var beatsPerBar = 4
    var onUserMoved: () -> Void
    var onKeyDown: (Int) -> Void = { _ in }
    var onKeyUp: () -> Void = {}
    @State private var lastDrag = CGSize.zero
    @State private var lastScale = 1.0
    @State private var trackingDrag = false
    @State private var shownCenter = 64.0
    @State private var lastEaseTime: Date?
    @State private var pressedMidi: Int?
    @State private var keyHaptic = UIImpactFeedbackGenerator(style: .rigid)
    private var keyboardOriginX: CGFloat { CGFloat(leadingInset) }

    private func keyboardBreadth(_ viewWidth: CGFloat) -> CGFloat {
        CGFloat(KeyboardSize.scaledWidth(
            base: Double(keyboardWidth),
            semitonesVisible: semitonesVisible,
            screenWidth: Double(viewWidth)
        ))
    }

    private func plotLeading(_ viewWidth: CGFloat) -> CGFloat {
        keyboardOriginX + keyboardBreadth(viewWidth)
    }

    private func axisFontSize(_ viewWidth: CGFloat) -> CGFloat {
        let scale = KeyboardSize.deviceScale(screenWidth: Double(viewWidth))
        return min(16, max(11, 11 * scale))
    }
    private var plotTrailing: CGFloat { CGFloat(trailingInset) + 8 }

    var body: some View {
        GeometryReader { proxy in
            let easing = !trackingDrag && abs(shownCenter - midiCenter) > 0.02
            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !easing)) { timeline in
                Canvas { context, size in
                    draw(context: context, size: size)
                }
                .background(MonitorPalette.canvas(scheme))
                .onChange(of: timeline.date) { _, date in
                    easeCenter(at: date)
                }
            }
            .overlay {
                // Keep the zero-distance keyboard touch off the toolbars. A full-screen
                // drag with minimumDistance 0 steals the record button on iPhone.
                chartGestures(in: proxy.size)
            }
            .onAppear {
                keyHaptic.prepare()
                shownCenter = midiCenter
            }
            .onChange(of: midiCenter) { _, newValue in
                guard trackingDrag else {
                    lastEaseTime = nil
                    return
                }
                shownCenter = newValue
                lastEaseTime = nil
            }
            .onDisappear { releasePressedKey() }
        }
        .coordinateSpace(name: "pitchChart")
    }

    private func chartGestures(in size: CGSize) -> some View {
        let keyboardHit = max(keyboardBreadth(size.width), 36)
        return HStack(spacing: 0) {
            Color.clear
                .frame(width: keyboardHit)
                .contentShape(Rectangle())
                .gesture(keyboardDrag(in: size))
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(plotDrag(in: size))
        }
        .simultaneousGesture(zoomGesture)
        .padding(.top, CGFloat(topInset))
        .padding(.bottom, CGFloat(bottomInset))
        .padding(.leading, CGFloat(leadingInset))
        .padding(.trailing, CGFloat(trailingInset))
    }

    private func easeCenter(at date: Date) {
        guard !trackingDrag else { return }
        let delta = midiCenter - shownCenter
        guard abs(delta) >= 0.02 else {
            if shownCenter != midiCenter { shownCenter = midiCenter }
            lastEaseTime = nil
            return
        }
        let previous = lastEaseTime ?? date
        lastEaseTime = date
        let dt = min(0.05, date.timeIntervalSince(previous))
        guard dt > 0 else { return }
        let distance = abs(delta)
        let settleBand = 2.2
        let tau = distance > settleBand ? 0.11 : 0.11 + (settleBand - distance) / settleBand * 0.4
        shownCenter += delta * (1 - exp(-dt / tau))
    }

    private var visibleOrigin: Double {
        if followLive {
            return max(0, elapsed - secondsVisible * 0.82)
        }
        return timeOrigin
    }

    private func draw(context: GraphicsContext, size: CGSize) {
        let leading = plotLeading(size.width)
        let axisFont = axisFontSize(size.width)
        let plot = CGRect(
            x: leading,
            y: topInset,
            width: max(1, size.width - leading - plotTrailing),
            height: max(1, size.height - topInset - bottomInset)
        )
        let midiTop = shownCenter + semitonesVisible / 2
        let midiBottom = shownCenter - semitonesVisible / 2
        let origin = visibleOrigin

        func y(for midi: Double) -> CGFloat {
            plot.minY + CGFloat((midiTop - midi) / semitonesVisible) * plot.height
        }
        func x(for time: Double) -> CGFloat {
            plot.minX + CGFloat((time - origin) / secondsVisible) * plot.width
        }

        let rowHeight = plot.height / CGFloat(semitonesVisible)
        let midiAtScreenTop = midiTop + Double(plot.minY / max(rowHeight, 1))
        let midiAtScreenBottom = midiBottom - Double((size.height - plot.maxY) / max(rowHeight, 1))
        let firstMidi = Int(floor(midiAtScreenBottom))
        let lastMidi = Int(ceil(midiAtScreenTop))
        if firstMidi <= lastMidi {
            drawKeyboard(
                context: context,
                plot: plot,
                canvasHeight: size.height,
                viewWidth: size.width,
                firstMidi: firstMidi,
                lastMidi: lastMidi,
                rowHeight: rowHeight,
                y: y
            )
            for midi in firstMidi...lastMidi {
                let yy = y(for: Double(midi))
                if PitchMath.isBlackKey(midi: midi) {
                    let row = CGRect(x: plot.minX, y: yy - rowHeight / 2, width: size.width - plot.minX, height: rowHeight)
                    context.fill(Path(row), with: .color(MonitorPalette.ink(scheme).opacity(0.045)))
                }
                var line = Path()
                line.move(to: CGPoint(x: plot.minX, y: yy))
                line.addLine(to: CGPoint(x: size.width, y: yy))
                let isC = ((midi % 12) + 12) % 12 == 0
                context.stroke(line, with: .color(MonitorPalette.ink(scheme).opacity(isC ? 0.28 : 0.10)), lineWidth: isC ? 1 : 0.5)
            }
        }

        if beatGridEnabled {
            let beat = 60.0 / max(40, metronomeBPM)
            let firstBeat = Int(floor(origin / beat))
            let lastBeat = Int(ceil((origin + secondsVisible) / beat))
            let beats = max(1, beatsPerBar)
            let beatSpacing = plot.width / CGFloat(secondsVisible) * CGFloat(beat)
            let labelStride = beatLabelStride(beatSpacing: beatSpacing, beatsPerBar: beats, minSpacing: 22)
            if firstBeat <= lastBeat {
                for index in firstBeat...lastBeat where index >= 0 {
                    let xx = x(for: Double(index) * beat)
                    let accent = index % beats == 0
                    var line = Path()
                    line.move(to: CGPoint(x: xx, y: plot.minY))
                    line.addLine(to: CGPoint(x: xx, y: plot.maxY))
                    context.stroke(line, with: .color(MonitorPalette.ink(scheme).opacity(accent ? 0.18 : 0.08)), lineWidth: accent ? 1 : 0.5)
                    if index % labelStride == 0, xx >= plot.minX + 16 && xx <= plot.maxX - 8 {
                        let beatInBar = index % beats + 1
                        context.draw(
                            Text("\(beatInBar)").font(.system(size: axisFont)).foregroundStyle(MonitorPalette.muted(scheme)),
                            at: CGPoint(x: xx, y: plot.maxY - axisFont)
                        )
                    }
                }
            }
        } else {
            let firstSecond = Int(floor(origin))
            let lastSecond = Int(ceil(origin + secondsVisible))
            let widest = context.resolve(
                Text("\(max(lastSecond, 0))s").font(.system(size: axisFont)).foregroundStyle(MonitorPalette.muted(scheme))
            )
            let minSpacing = widest.measure(in: CGSize(width: 80, height: 20)).width + 12
            let pixelsPerSecond = plot.width / CGFloat(max(secondsVisible, 0.001))
            let step = timeLabelStep(pixelsPerSecond: pixelsPerSecond, minSpacing: minSpacing)
            if firstSecond <= lastSecond {
                for second in firstSecond...lastSecond where second >= 0 {
                    let xx = x(for: Double(second))
                    var line = Path()
                    line.move(to: CGPoint(x: xx, y: plot.minY))
                    line.addLine(to: CGPoint(x: xx, y: plot.maxY))
                    context.stroke(line, with: .color(MonitorPalette.ink(scheme).opacity(0.08)), lineWidth: 0.5)
                    if second % step == 0, xx >= plot.minX + 16 && xx <= plot.maxX - 8 {
                        context.draw(
                            Text("\(second)s").font(.system(size: axisFont)).foregroundStyle(MonitorPalette.muted(scheme)),
                            at: CGPoint(x: xx, y: plot.maxY - axisFont)
                        )
                    }
                }
            }
        }

        var path = Path()
        var drawing = false
        var previousTime = -1.0
        for sample in samples {
            guard let midi = sample.midi else {
                drawing = false
                continue
            }
            let point = CGPoint(x: x(for: sample.time), y: y(for: midi))
            if !drawing || sample.time - previousTime > 0.12 {
                path.move(to: point)
                drawing = true
            } else {
                path.addLine(to: point)
            }
            previousTime = sample.time
        }
        var clippedCurve = context
        clippedCurve.clip(to: Path(plot))
        clippedCurve.stroke(path, with: .color(MonitorPalette.curve(scheme)), style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))

        if let playhead {
            let xx = x(for: playhead)
            if xx >= plot.minX && xx <= plot.maxX {
                var line = Path()
                line.move(to: CGPoint(x: xx, y: plot.minY))
                line.addLine(to: CGPoint(x: xx, y: plot.maxY))
                context.stroke(line, with: .color(MonitorPalette.playhead(scheme)), lineWidth: 1.2)
            }
        }
    }

    private func drawKeyboard(
        context: GraphicsContext,
        plot: CGRect,
        canvasHeight: CGFloat,
        viewWidth: CGFloat,
        firstMidi: Int,
        lastMidi: Int,
        rowHeight: CGFloat,
        y: (Double) -> CGFloat
    ) {
        var clipped = context
        let width = keyboardBreadth(viewWidth)
        clipped.translateBy(x: keyboardOriginX, y: 0)
        clipped.clip(to: Path(CGRect(x: 0, y: 0, width: width, height: canvasHeight)))
        clipped.fill(
            Path(CGRect(x: 0, y: 0, width: width, height: canvasHeight)),
            with: .color(MonitorPalette.keyBed(scheme))
        )
        let highlight = highlightedMidi
        let detailed = rowHeight >= 12
        let drawFirst = firstMidi - 2
        let drawLast = lastMidi + 2
        for midi in drawFirst...drawLast where !PitchMath.isBlackKey(midi: midi) {
            drawWhiteKey(context: clipped, midi: midi, rowHeight: rowHeight, keyboardWidth: width, pitchY: y, canvasHeight: canvasHeight, highlighted: highlight == midi, detailed: detailed)
        }
        for midi in drawFirst...drawLast where PitchMath.isBlackKey(midi: midi) {
            drawBlackKey(context: clipped, midi: midi, rowHeight: rowHeight, keyboardWidth: width, pitchY: y, canvasHeight: canvasHeight, highlighted: highlight == midi, detailed: detailed)
        }
        for midi in drawFirst...drawLast {
            drawNoteLabel(
                context: clipped,
                midi: midi,
                rowHeight: rowHeight,
                width: width,
                pitchY: y,
                canvasHeight: canvasHeight
            )
        }
        var edge = Path()
        edge.move(to: CGPoint(x: keyboardOriginX + width, y: 0))
        edge.addLine(to: CGPoint(x: keyboardOriginX + width, y: canvasHeight))
        context.stroke(edge, with: .color(MonitorPalette.ink(scheme).opacity(0.12)), lineWidth: 0.5)
    }

    private func drawWhiteKey(
        context: GraphicsContext,
        midi: Int,
        rowHeight: CGFloat,
        keyboardWidth: CGFloat,
        pitchY: (Double) -> CGFloat,
        canvasHeight: CGFloat,
        highlighted: Bool,
        detailed: Bool
    ) {
        let span = whiteKeySpan(midi: midi, pitchY: pitchY)
        let gap = min(0.55, rowHeight * 0.035)
        let top = span.top + gap
        let bottom = span.bottom - gap
        guard bottom - top >= 1, bottom >= 0, top <= canvasHeight else { return }
        let key = CGRect(x: 0, y: top, width: keyboardWidth - 0.5, height: bottom - top)
        let radius = detailed ? min(1.2, key.height * 0.08) : 0
        let path = keyPath(key, radius: radius)
        context.fill(
            path,
            with: .linearGradient(
                Gradient(colors: [MonitorPalette.whiteKeyBack(scheme), MonitorPalette.whiteKeyFront(scheme)]),
                startPoint: CGPoint(x: key.minX, y: key.midY),
                endPoint: CGPoint(x: key.maxX, y: key.midY)
            )
        )
        if detailed {
            var lip = Path()
            lip.move(to: CGPoint(x: key.minX, y: key.maxY - 0.4))
            lip.addLine(to: CGPoint(x: key.maxX - radius, y: key.maxY - 0.4))
            context.stroke(lip, with: .color(MonitorPalette.whiteKeySeam(scheme).opacity(0.38)), lineWidth: 0.5)
        }
        if highlighted {
            let pressed = pressedMidi == midi
            context.fill(path, with: .color(MonitorPalette.curve(scheme).opacity(pressed ? 0.62 : 0.38)))
            context.fill(path, with: .color(Color.black.opacity(pressed ? 0.16 : (scheme == .dark ? 0.08 : 0.04))))
        }
    }

    private func drawBlackKey(
        context: GraphicsContext,
        midi: Int,
        rowHeight: CGFloat,
        keyboardWidth: CGFloat,
        pitchY: (Double) -> CGFloat,
        canvasHeight: CGFloat,
        highlighted: Bool,
        detailed: Bool
    ) {
        let yy = pitchY(Double(midi))
        let height = max(2, rowHeight * 1.06)
        let key = CGRect(
            x: 0,
            y: yy - height / 2,
            width: keyboardWidth * 0.74,
            height: height
        )
        guard key.maxY >= 0, key.minY <= canvasHeight else { return }
        let radius = detailed ? min(1.1, key.height * 0.16) : 0
        let path = keyPath(key, radius: radius)
        context.fill(
            path,
            with: .linearGradient(
                Gradient(colors: [MonitorPalette.blackKeyTop(scheme), MonitorPalette.blackKeyBottom(scheme)]),
                startPoint: CGPoint(x: key.midX, y: key.minY),
                endPoint: CGPoint(x: key.midX, y: key.maxY)
            )
        )
        if highlighted {
            context.fill(path, with: .color(MonitorPalette.curve(scheme).opacity(pressedMidi == midi ? 0.7 : 0.46)))
        }
    }

    private func drawNoteLabel(
        context: GraphicsContext,
        midi: Int,
        rowHeight: CGFloat,
        width: CGFloat,
        pitchY: (Double) -> CGFloat,
        canvasHeight: CGFloat
    ) {
        let yy = pitchY(Double(midi))
        guard width >= 24, yy >= -rowHeight * 2, yy <= canvasHeight + rowHeight * 2 else { return }
        let black = PitchMath.isBlackKey(midi: midi)
        let key = labelKeyRect(midi: midi, rowHeight: rowHeight, width: width, pitchY: pitchY)
        guard key.height >= 1, key.maxY >= 0, key.minY <= canvasHeight else { return }

        let horizontalPadding: CGFloat = black ? 1.6 : 3
        let verticalPadding: CGFloat = 0.5
        let maxWidth = key.width - horizontalPadding * 2
        let maxHeight = key.height - verticalPadding * 2
        guard maxWidth > 6, maxHeight > 6 else { return }

        let isC = ((midi % 12) + 12) % 12 == 0
        let name = PitchMath.noteName(midi: Double(midi))
        let labelColor = black ? Color.white.opacity(0.94) : MonitorPalette.ink(.light).opacity(0.8)
        let preferred = min(rowHeight * 0.35, maxWidth * 0.9)
        let minimumSize: CGFloat = 8
        let weight: Font.Weight = isC ? .semibold : .regular
        var fontSize = max(preferred, minimumSize)

        func resolvedLabel(_ size: CGFloat) -> (GraphicsContext.ResolvedText, CGSize) {
            let resolved = context.resolve(
                Text(name)
                    .font(.system(size: size, weight: weight))
                    .foregroundStyle(labelColor)
            )
            return (resolved, resolved.measure(in: CGSize(width: 180, height: 80)))
        }

        var (resolved, textSize) = resolvedLabel(fontSize)
        while (textSize.width > maxWidth || textSize.height > maxHeight), fontSize > minimumSize {
            fontSize = max(minimumSize, fontSize - 0.4)
            (resolved, textSize) = resolvedLabel(fontSize)
        }
        // Keep the name only when it fits inside this key.
        guard textSize.width <= maxWidth, textSize.height <= maxHeight else { return }

        let x = black ? key.midX : key.maxX - horizontalPadding - textSize.width / 2
        let halfHeight = textSize.height / 2
        let minY = key.minY + verticalPadding + halfHeight
        let maxY = key.maxY - verticalPadding - halfHeight
        let y = min(max(yy, minY), max(minY, maxY))
        context.draw(resolved, at: CGPoint(x: x, y: y))
    }

    private func labelKeyRect(
        midi: Int,
        rowHeight: CGFloat,
        width: CGFloat,
        pitchY: (Double) -> CGFloat
    ) -> CGRect {
        if PitchMath.isBlackKey(midi: midi) {
            let height = max(2, rowHeight * 1.06)
            let yy = pitchY(Double(midi))
            return CGRect(x: 0, y: yy - height / 2, width: width * 0.74, height: height)
        }
        let span = whiteKeySpan(midi: midi, pitchY: pitchY)
        let gap = min(0.55, rowHeight * 0.035)
        let top = span.top + gap
        let bottom = span.bottom - gap
        return CGRect(x: 0, y: top, width: width - 0.5, height: max(0, bottom - top))
    }

    private func timeLabelStep(pixelsPerSecond: CGFloat, minSpacing: CGFloat) -> Int {
        for step in [1, 2, 5, 10, 15, 30, 60] where CGFloat(step) * pixelsPerSecond >= minSpacing {
            return step
        }
        return 60
    }

    private func beatLabelStride(beatSpacing: CGFloat, beatsPerBar: Int, minSpacing: CGFloat) -> Int {
        if beatSpacing >= minSpacing { return 1 }
        var bars = 1
        let barSpacing = beatSpacing * CGFloat(beatsPerBar)
        while CGFloat(bars) * barSpacing < minSpacing, bars < 16 {
            bars *= 2
        }
        return beatsPerBar * bars
    }

    private func whiteKeySpan(midi: Int, pitchY: (Double) -> CGFloat) -> (top: CGFloat, bottom: CGFloat) {
        let lower = neighboringWhite(midi, direction: -1)
        let upper = neighboringWhite(midi, direction: 1)
        let topMidi = (Double(midi) + Double(upper)) / 2
        let bottomMidi = (Double(midi) + Double(lower)) / 2
        return (pitchY(topMidi), pitchY(bottomMidi))
    }

    private func neighboringWhite(_ midi: Int, direction: Int) -> Int {
        var next = midi + direction
        while PitchMath.isBlackKey(midi: next) {
            next += direction
        }
        return next
    }

    private func keyPath(_ key: CGRect, radius: CGFloat) -> Path {
        let radius = min(radius, key.height / 2, key.width / 2)
        guard radius > 0.4 else { return Path(key) }
        var path = Path()
        path.move(to: CGPoint(x: key.minX, y: key.minY))
        path.addLine(to: CGPoint(x: key.maxX - radius, y: key.minY))
        path.addQuadCurve(to: CGPoint(x: key.maxX, y: key.minY + radius), control: CGPoint(x: key.maxX, y: key.minY))
        path.addLine(to: CGPoint(x: key.maxX, y: key.maxY - radius))
        path.addQuadCurve(to: CGPoint(x: key.maxX - radius, y: key.maxY), control: CGPoint(x: key.maxX, y: key.maxY))
        path.addLine(to: CGPoint(x: key.minX, y: key.maxY))
        path.closeSubpath()
        return path
    }

    private var highlightedMidi: Int? {
        if let pressedMidi { return pressedMidi }
        if let playhead {
            let nearest = samples.min { abs($0.time - playhead) < abs($1.time - playhead) }
            if let midi = nearest?.midi { return Int(midi.rounded()) }
        }
        if let midi = samples.last(where: { $0.midi != nil })?.midi {
            return Int(midi.rounded())
        }
        return nil
    }

    private func keyboardDrag(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("pitchChart"))
            .onChanged { value in
                pressKey(at: value.location.y, in: size)
            }
            .onEnded { _ in
                releasePressedKey()
            }
    }

    private func plotDrag(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .named("pitchChart"))
            .onChanged { value in
                trackingDrag = true
                onUserMoved()
                let plotWidth = max(1, size.width - plotLeading(size.width) - plotTrailing)
                let plotHeight = max(1, size.height - topInset - bottomInset)
                let dx = value.translation.width - lastDrag.width
                let dy = value.translation.height - lastDrag.height
                timeOrigin -= Double(dx / plotWidth) * secondsVisible
                if !lockVertical {
                    midiCenter += Double(dy / plotHeight) * semitonesVisible
                }
                timeOrigin = max(0, timeOrigin)
                midiCenter = min(96, max(36, midiCenter))
                lastDrag = value.translation
            }
            .onEnded { _ in
                trackingDrag = false
                lastDrag = .zero
            }
    }

    private func pressKey(at y: CGFloat, in size: CGSize) {
        let plotHeight = max(1, size.height - topInset - bottomInset)
        let midiTop = shownCenter + semitonesVisible / 2
        let midi = midiTop - Double((y - topInset) / plotHeight) * semitonesVisible
        let key = min(96, max(24, Int(midi.rounded())))
        guard pressedMidi != key else { return }
        pressedMidi = key
        keyHaptic.impactOccurred(intensity: 0.9)
        keyHaptic.prepare()
        onKeyDown(key)
    }

    private func releasePressedKey() {
        guard pressedMidi != nil else { return }
        pressedMidi = nil
        onKeyUp()
    }

    private var zoomGesture: some Gesture {
        MagnificationGesture()
            .onChanged { scale in
                onUserMoved()
                let factor = Double(scale / lastScale)
                secondsVisible = min(24, max(2, secondsVisible / factor))
                if !lockVertical {
                    semitonesVisible = min(48, max(8, semitonesVisible / factor))
                }
                lastScale = scale
            }
            .onEnded { _ in
                lastScale = 1
            }
    }
}
