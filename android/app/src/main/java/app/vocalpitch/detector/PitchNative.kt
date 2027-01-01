package app.vocalpitch.detector

object PitchNative {
    init {
        System.loadLibrary("pitch_detector")
    }

    external fun exportMidi(times: DoubleArray, pitches: DoubleArray, bpm: Double, beats: Int): ByteArray?
    external fun analyze(times: DoubleArray, pitches: DoubleArray): DoubleArray?
    external fun create(sampleRate: Float)
    external fun reset()
    external fun destroy()
    external fun process(samples: FloatArray): PitchReading?
}
