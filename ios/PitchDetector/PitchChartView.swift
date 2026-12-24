import SwiftUI

struct PitchChartView: View {
    let samples: [PitchSample]
    let playhead: Double?
    let followLive: Bool
    let elapsed: Double
    @Binding var timeOrigin: Double
    @Binding var secondsVisible: Double
    @Binding var midiCenter: Double
    @Binding var semitonesVisible: Double
    var onUserMoved: () -> Void
    @State private var lastDrag = CGSize.zero
    @State private var lastScale = 1.0

    var body: some View {
        GeometryReader { proxy in
            Canvas { context, size in
                draw(context: context, size: size)
            }
            .background(Color(.systemBackground))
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
        let plot = CGRect(x: 46, y: 10, width: max(1, size.width - 54), height: max(1, size.height - 28))
        let midiTop = midiCenter + semitonesVisible / 2
        let midiBottom = midiCenter - semitonesVisible / 2
        let origin = visibleOrigin

        func y(for midi: Double) -> CGFloat {
            plot.minY + CGFloat((midiTop - midi) / semitonesVisible) * plot.height
        }
        func x(for time: Double) -> CGFloat {
            plot.minX + CGFloat((time - origin) / secondsVisible) * plot.width
        }

        let firstMidi = Int(floor(midiBottom))
        let lastMidi = Int(ceil(midiTop))
        if firstMidi <= lastMidi {
            for midi in firstMidi...lastMidi {
                let yy = y(for: Double(midi))
                if PitchMath.isBlackKey(midi: midi) {
                    let row = CGRect(x: plot.minX, y: yy - plot.height / CGFloat(semitonesVisible) / 2, width: plot.width, height: plot.height / CGFloat(semitonesVisible))
                    context.fill(Path(row), with: .color(Color.primary.opacity(0.05)))
                }
                var line = Path()
                line.move(to: CGPoint(x: plot.minX, y: yy))
                line.addLine(to: CGPoint(x: plot.maxX, y: yy))
                let isC = ((midi % 12) + 12) % 12 == 0
                context.stroke(line, with: .color(Color.primary.opacity(isC ? 0.28 : 0.1)), lineWidth: isC ? 1.2 : 0.6)
                if isC || semitonesVisible <= 28 {
                    context.draw(
                        Text(PitchMath.noteName(midi: Double(midi))).font(.caption2).foregroundStyle(.secondary),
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
                context.stroke(line, with: .color(Color.primary.opacity(0.12)), lineWidth: 0.6)
                context.draw(
                    Text("\(second)s").font(.caption2).foregroundStyle(.secondary),
                    at: CGPoint(x: xx, y: size.height - 10)
                )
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
        context.stroke(path, with: .color(.accentColor), style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))

        if let playhead {
            let xx = x(for: playhead)
            var line = Path()
            line.move(to: CGPoint(x: xx, y: plot.minY))
            line.addLine(to: CGPoint(x: xx, y: plot.maxY))
            context.stroke(line, with: .color(.red.opacity(0.8)), lineWidth: 1.4)
        }
    }

    private func dragGesture(in size: CGSize) -> some Gesture {
        DragGesture()
            .onChanged { value in
                onUserMoved()
                let plotWidth = max(1, size.width - 54)
                let plotHeight = max(1, size.height - 28)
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
