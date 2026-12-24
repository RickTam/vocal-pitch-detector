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
            x: 46,
            y: topInset,
            width: max(1, size.width - 54),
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
            for midi in firstMidi...lastMidi {
                let yy = y(for: Double(midi))
                if PitchMath.isBlackKey(midi: midi) {
                    let row = CGRect(x: 0, y: yy - rowHeight / 2, width: size.width, height: rowHeight)
                    context.fill(Path(row), with: .color(MonitorPalette.ink(scheme).opacity(0.045)))
                }
                var line = Path()
                line.move(to: CGPoint(x: 0, y: yy))
                line.addLine(to: CGPoint(x: size.width, y: yy))
                let isC = ((midi % 12) + 12) % 12 == 0
                context.stroke(line, with: .color(MonitorPalette.ink(scheme).opacity(isC ? 0.28 : 0.10)), lineWidth: isC ? 1 : 0.5)
                let labelVisible = yy >= plot.minY + 8 && yy <= plot.maxY - 8
                if labelVisible && (isC || semitonesVisible <= 28) {
                    context.draw(
                        Text(PitchMath.noteName(midi: Double(midi))).font(.caption2).foregroundStyle(MonitorPalette.muted(scheme)),
                        at: CGPoint(x: 22, y: yy)
                    )
                }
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

    private func dragGesture(in size: CGSize) -> some Gesture {
        DragGesture()
            .onChanged { value in
                onUserMoved()
                let plotWidth = max(1, size.width - 54)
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
