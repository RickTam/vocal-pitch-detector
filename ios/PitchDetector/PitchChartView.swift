import SwiftUI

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
    var onUserMoved: () -> Void
    @State private var lastDrag = CGSize.zero
    @State private var lastScale = 1.0
    private let keyboardWidth: CGFloat = 54
    private let plotLeading: CGFloat = 60

    var body: some View {
        GeometryReader { proxy in
            Canvas { context, size in
                draw(context: context, size: size)
            }
            .background(MonitorPalette.canvas(scheme))
            .gesture(dragGesture(in: proxy.size))
            .simultaneousGesture(zoomGesture)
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
        context.stroke(path, with: .color(MonitorPalette.curve(scheme)), style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))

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
        clipped.clip(to: Path(CGRect(x: 0, y: plot.minY, width: keyboardWidth, height: plot.height)))
        clipped.fill(
            Path(CGRect(x: 0, y: plot.minY, width: keyboardWidth, height: plot.height)),
            with: .color(MonitorPalette.canvas(scheme))
        )
        let highlight = highlightedMidi
        for midi in firstMidi...lastMidi {
            let yy = y(Double(midi))
            if yy < plot.minY - rowHeight / 2 || yy > plot.maxY + rowHeight / 2 { continue }
            let black = PitchMath.isBlackKey(midi: midi)
            let inset = min(1, rowHeight * 0.08)
            let keyWidth = black ? keyboardWidth * 0.62 : keyboardWidth
            let key = CGRect(
                x: 0,
                y: yy - rowHeight / 2 + inset,
                width: keyWidth,
                height: max(1, rowHeight - inset * 2)
            )
            clipped.fill(Path(key), with: .color(black ? MonitorPalette.blackKey(scheme) : MonitorPalette.whiteKey(scheme)))
            if highlight == midi {
                clipped.fill(Path(key), with: .color(MonitorPalette.curve(scheme).opacity(0.42)))
            }
            let isC = ((midi % 12) + 12) % 12 == 0
            if rowHeight >= 16, isC || rowHeight >= 34 {
                let labelColor = black ? Color.white.opacity(0.92) : MonitorPalette.ink(.light).opacity(0.78)
                clipped.draw(
                    Text(PitchMath.noteName(midi: Double(midi)))
                        .font(.system(size: min(11, rowHeight * 0.42), weight: isC ? .semibold : .regular))
                        .foregroundStyle(labelColor),
                    at: CGPoint(x: black ? key.maxX - 13 : keyboardWidth - 16, y: yy)
                )
            }
        }
        var edge = Path()
        edge.move(to: CGPoint(x: keyboardWidth, y: plot.minY))
        edge.addLine(to: CGPoint(x: keyboardWidth, y: plot.maxY))
        context.stroke(edge, with: .color(MonitorPalette.ink(scheme).opacity(0.16)), lineWidth: 0.5)
    }

    private var highlightedMidi: Int? {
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
        DragGesture()
            .onChanged { value in
                onUserMoved()
                let plotWidth = max(1, size.width - plotLeading - 8)
                let plotHeight = max(1, size.height - topInset - bottomInset)
                let dx = value.translation.width - lastDrag.width
                let dy = value.translation.height - lastDrag.height
                timeOrigin -= Double(dx / plotWidth) * secondsVisible
                midiCenter += Double(dy / plotHeight) * semitonesVisible
                timeOrigin = max(0, timeOrigin)
                midiCenter = min(96, max(36, midiCenter))
                lastDrag = value.translation
            }
            .onEnded { _ in
                lastDrag = .zero
            }
    }

    private var zoomGesture: some Gesture {
        MagnificationGesture()
            .onChanged { scale in
                onUserMoved()
                let factor = Double(scale / lastScale)
                secondsVisible = min(24, max(2, secondsVisible / factor))
                semitonesVisible = min(48, max(8, semitonesVisible / factor))
                lastScale = scale
            }
            .onEnded { _ in
                lastScale = 1
            }
    }
}
