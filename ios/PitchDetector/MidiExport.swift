import Foundation

enum MidiExport {
    static func data(samples: [PitchSample], bpm: Double, beatsPerBar: Int) -> Data? {
        guard !samples.isEmpty else { return nil }
        let times = samples.map(\.time)
        let midis = samples.map { $0.midi ?? Double.nan }
        var bytes: UnsafeMutablePointer<UInt8>?
        var size: Int32 = 0
        let status = times.withUnsafeBufferPointer { timeBuffer in
            midis.withUnsafeBufferPointer { midiBuffer in
                midi_export_melody(
                    timeBuffer.baseAddress,
                    midiBuffer.baseAddress,
                    Int32(samples.count),
                    bpm,
                    Int32(beatsPerBar),
                    &bytes,
                    &size
                )
            }
        }
        guard status == 0, let bytes, size > 0 else {
            if let bytes {
                midi_export_free(bytes)
            }
            return nil
        }
        let data = Data(bytes: bytes, count: Int(size))
        midi_export_free(bytes)
        return data
    }
}
