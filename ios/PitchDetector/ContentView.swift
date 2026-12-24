import SwiftUI

struct ContentView: View {
    @StateObject private var engine = PitchEngine()

    var body: some View {
        NavigationStack {
            VStack(spacing: 28) {
                Spacer()
                Text(engine.display.voiced ? engine.display.noteName : "—")
                    .font(.system(size: 96, weight: .semibold, design: .rounded))
                    .contentTransition(.numericText())
                Text(engine.display.voiced ? String(format: "%.1f Hz", engine.display.frequencyHz) : "等待声音")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                centsMeter
                Text(engine.statusText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding()
            .navigationTitle("音调仪")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(engine.isListening ? "停止" : "开始") {
                        engine.toggleListening()
                    }
                }
                ToolbarItem(placement: .bottomBar) {
                    Button("试音 A4") {
                        engine.playDemoTone()
                    }
                }
            }
        }
    }

    private var centsMeter: some View {
        let cents = engine.display.voiced ? engine.display.cents : 0
        return VStack(spacing: 8) {
            GeometryReader { proxy in
                let width = proxy.size.width
                let x = width / 2 + CGFloat(cents / 50) * (width / 2 - 12)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.quaternary)
                    Capsule()
                        .fill(.primary)
                        .frame(width: 4, height: 28)
                        .offset(x: x - 2)
                }
            }
            .frame(height: 28)
            Text(engine.display.voiced ? String(format: "%+.0f cents", engine.display.cents) : " ")
                .font(.headline.monospacedDigit())
        }
    }
}
