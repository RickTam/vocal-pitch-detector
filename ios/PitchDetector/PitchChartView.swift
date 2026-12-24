import SwiftUI
import UIKit

struct PitchChartView: View {
    let samples: [PitchSample]
    let playhead: Double?
    let followLive: Bool
    let elapsed: Double
    var topInset: Double = 10
    var bottomInset: Double = 28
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
    var guideNotes: [GuideNote] = []
    var onUserMoved: () -> Void
    var onKeyDown: (Int) -> Void = { _ in }
    var onKeyUp: () -> Void = {}
    @State private var lastDrag = CGSize.zero
    @State private var lastScale = 1.0
    @State private var keyboardGesture = false
    @State private var pressedMidi: Int?
    @State private var keyHaptic = UIImpactFeedbackGenerator(style: .rigid)
    private var scaledKeyboardWidth: CGFloat {
        CGFloat(KeyboardSize.scaledWidth(base: Double(keyboardWidth), semitonesVisible: semitonesVisible))
    }
    private var keyboardHitWidth: CGFloat { max(scaledKeyboardWidth, 36) }
    private var plotLeading: CGFloat { scaledKeyboardWidth + 6 }

    var body: some View {
        GeometryReader { proxy in
            Canvas { context, size in
                draw(context: context, size: size)
            }
            .background(MonitorPalette.canvas(scheme))
            .gesture(dragGesture(in: proxy.size))
            .simultaneousGesture(zoomGesture)
            .onAppear { keyHaptic.prepare() }
            .onDisappear { releasePressedKey() }
        }
    }

    private var visibleOrigin: Double {
        if followLive {
            return max(0, elapsed - secondsVisible * 0.82)
        }
        return timeOrigin
    }

    private func draw(context: GraphicsContext, size: CGSize) {
        let plot = CGRect(
            x: plotLeading,
            y: topInset,
            width: max(1, size.width - plotLeading - 8),
            height: max(1, size.height - topInset - bottomInset)
        )
        let midiTop = midiCenter + semitonesVisible / 2
        let midiBottom = midiCenter - semitonesVisible / 2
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
            if firstBeat <= lastBeat {
                for index in firstBeat...lastBeat where index >= 0 {
                    let xx = x(for: Double(index) * beat)
                    let accent = index % max(1, beatsPerBar) == 0
                    var line = Path()
                    line.move(to: CGPoint(x: xx, y: plot.minY))
                    line.addLine(to: CGPoint(x: xx, y: plot.maxY))
                    context.stroke(line, with: .color(MonitorPalette.ink(scheme).opacity(accent ? 0.18 : 0.08)), lineWidth: accent ? 1 : 0.5)
                    if xx >= plot.minX + 16 && xx <= plot.maxX - 8 {
                        let beatInBar = index % max(1, beatsPerBar) + 1
                        context.draw(
                            Text("\(beatInBar)").font(.caption2).foregroundStyle(MonitorPalette.muted(scheme)),
                            at: CGPoint(x: xx, y: plot.maxY - 12)
                        )
                    }
                }
            }
        } else {
            let firstSecond = Int(floor(origin))
            let lastSecond = Int(ceil(origin + secondsVisible))
            if firstSecond <= lastSecond {
                for second in firstSecond...lastSecond where second >= 0 {
                    let xx = x(for: Double(second))
                    var line = Path()
                    line.move(to: CGPoint(x: xx, y: plot.minY))
                    line.addLine(to: CGPoint(x: xx, y: plot.maxY))
                    context.stroke(line, with: .color(MonitorPalette.ink(scheme).opacity(0.08)), lineWidth: 0.5)
                    if xx >= plot.minX + 16 && xx <= plot.maxX - 8 {
                        context.draw(
                            Text("\(second)s").font(.caption2).foregroundStyle(MonitorPalette.muted(scheme)),
                            at: CGPoint(x: xx, y: plot.maxY - 12)
                        )
                    }
                }
            }
        }

        for note in guideNotes {
            let left = x(for: note.start)
            let right = x(for: note.start + note.duration)
            let yy = y(for: Double(note.midi))
            let rect = CGRect(x: left, y: yy - 3.5, width: max(2, right - left), height: 7)
            context.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(MonitorPalette.curve(scheme).opacity(0.22)))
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
        firstMidi: Int,
        lastMidi: Int,
        rowHeight: CGFloat,
        y: (Double) -> CGFloat
    ) {
        var clipped = context
        let width = scaledKeyboardWidth
        clipped.clip(to: Path(CGRect(x: 0, y: plot.minY, width: width, height: plot.height)))
        clipped.fill(
            Path(CGRect(x: 0, y: plot.minY, width: width, height: plot.height)),
            with: .color(MonitorPalette.keyBed(scheme))
        )
        let highlight = highlightedMidi
        let detailed = rowHeight >= 12
        for midi in firstMidi...lastMidi where !PitchMath.isBlackKey(midi: midi) {
            drawWhiteKey(context: clipped, midi: midi, rowHeight: rowHeight, pitchY: y, plot: plot, highlighted: highlight == midi, detailed: detailed)
        }
        for midi in firstMidi...lastMidi where PitchMath.isBlackKey(midi: midi) {
            drawBlackKey(context: clipped, midi: midi, rowHeight: rowHeight, pitchY: y, plot: plot, highlighted: highlight == midi, detailed: detailed)
        }
        for midi in firstMidi...lastMidi {
            let yy = y(Double(midi))
            if yy < plot.minY - rowHeight / 2 || yy > plot.maxY + rowHeight / 2 { continue }
            let black = PitchMath.isBlackKey(midi: midi)
            let isC = ((midi % 12) + 12) % 12 == 0
            if rowHeight >= 16, width >= 34, isC || rowHeight >= 34 {
                let keyWidth = black ? width * 0.64 : width - 1
                let fontSize = min(11, min(rowHeight * 0.42, width * 0.28))
                let labelColor = black ? Color.white.opacity(0.92) : MonitorPalette.ink(.light).opacity(0.78)
                clipped.draw(
                    Text(PitchMath.noteName(midi: Double(midi)))
                        .font(.system(size: fontSize, weight: isC ? .semibold : .regular))
                        .foregroundStyle(labelColor),
                    at: CGPoint(x: black ? keyWidth - max(10, fontSize + 2) : width - max(12, fontSize + 4), y: yy)
                )
            }
        }
        var edge = Path()
        edge.move(to: CGPoint(x: width, y: plot.minY))
        edge.addLine(to: CGPoint(x: width, y: plot.maxY))
        context.stroke(edge, with: .color(MonitorPalette.ink(scheme).opacity(0.12)), lineWidth: 0.5)
    }

    private func drawWhiteKey(
        context: GraphicsContext,
        midi: Int,
        rowHeight: CGFloat,
        pitchY: (Double) -> CGFloat,
        plot: CGRect,
        highlighted: Bool,
        detailed: Bool
    ) {
        let yy = pitchY(Double(midi))
        if yy < plot.minY - rowHeight / 2 || yy > plot.maxY + rowHeight / 2 { return }
        let gap = min(0.35, rowHeight * 0.025)
        let key = CGRect(x: 0, y: yy - rowHeight / 2 + gap, width: scaledKeyboardWidth - 0.5, height: max(1, rowHeight - gap * 2))
        let radius = detailed ? min(2.4, key.height * 0.18) : 0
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
            lip.move(to: CGPoint(x: key.minX, y: key.maxY - 0.6))
            lip.addLine(to: CGPoint(x: key.maxX - radius, y: key.maxY - 0.6))
            context.stroke(lip, with: .color(MonitorPalette.whiteKeySeam(scheme).opacity(0.9)), lineWidth: 0.7)
            var shine = Path()
            shine.move(to: CGPoint(x: key.minX, y: key.minY + 0.5))
            shine.addLine(to: CGPoint(x: key.maxX - radius, y: key.minY + 0.5))
            context.stroke(shine, with: .color(Color.white.opacity(scheme == .dark ? 0.28 : 0.8)), lineWidth: 0.6)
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
        pitchY: (Double) -> CGFloat,
        plot: CGRect,
        highlighted: Bool,
        detailed: Bool
    ) {
        let yy = pitchY(Double(midi))
        if yy < plot.minY - rowHeight / 2 || yy > plot.maxY + rowHeight / 2 { return }
        let gap = min(0.35, rowHeight * 0.025)
        let bed = CGRect(x: 0, y: yy - rowHeight / 2 + gap, width: scaledKeyboardWidth - 0.5, height: max(1, rowHeight - gap * 2))
        let bedRadius = detailed ? min(2.4, bed.height * 0.18) : 0
        context.fill(
            keyPath(bed, radius: bedRadius),
            with: .linearGradient(
                Gradient(colors: [
                    MonitorPalette.whiteKeyBack(scheme).opacity(0.92),
                    MonitorPalette.whiteKeyFront(scheme).opacity(0.88)
                ]),
                startPoint: CGPoint(x: bed.minX, y: bed.midY),
                endPoint: CGPoint(x: bed.maxX, y: bed.midY)
            )
        )
        if detailed {
            var seam = Path()
            seam.move(to: CGPoint(x: bed.minX, y: bed.maxY - 0.6))
            seam.addLine(to: CGPoint(x: bed.maxX - bedRadius, y: bed.maxY - 0.6))
            context.stroke(seam, with: .color(MonitorPalette.whiteKeySeam(scheme).opacity(0.75)), lineWidth: 0.6)
        }
        let inset = min(1.6, rowHeight * 0.14)
        let key = CGRect(
            x: 0,
            y: yy - rowHeight / 2 + inset,
            width: scaledKeyboardWidth * 0.64,
            height: max(1, rowHeight - inset * 2)
        )
        let radius = detailed ? min(2.2, key.height * 0.22) : 0
        if detailed {
            let shadow = key.offsetBy(dx: 0.8, dy: 1.1)
            context.fill(keyPath(shadow, radius: radius), with: .color(Color.black.opacity(scheme == .dark ? 0.45 : 0.22)))
        }
        let path = keyPath(key, radius: radius)
        context.fill(
            path,
            with: .linearGradient(
                Gradient(colors: [MonitorPalette.blackKeyTop(scheme), MonitorPalette.blackKeyBottom(scheme)]),
                startPoint: CGPoint(x: key.midX, y: key.minY),
                endPoint: CGPoint(x: key.midX, y: key.maxY)
            )
        )
        if detailed {
            var shine = Path()
            shine.move(to: CGPoint(x: key.minX + 1, y: key.minY + 0.7))
            shine.addLine(to: CGPoint(x: key.maxX - radius - 1, y: key.minY + 0.7))
            context.stroke(shine, with: .color(MonitorPalette.blackKeyHighlight(scheme)), lineWidth: 0.7)
        }
        if highlighted {
            context.fill(path, with: .color(MonitorPalette.curve(scheme).opacity(pressedMidi == midi ? 0.7 : 0.46)))
        }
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

    private func dragGesture(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if keyboardGesture || value.startLocation.x <= keyboardHitWidth {
                    keyboardGesture = true
                    pressKey(at: value.location.y, in: size)
                    return
                }
                onUserMoved()
                let plotWidth = max(1, size.width - plotLeading - 8)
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
                lastDrag = .zero
                if keyboardGesture {
                    releasePressedKey()
                }
                keyboardGesture = false
            }
    }

    private func pressKey(at y: CGFloat, in size: CGSize) {
        let plotHeight = max(1, size.height - topInset - bottomInset)
        let midiTop = midiCenter + semitonesVisible / 2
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
