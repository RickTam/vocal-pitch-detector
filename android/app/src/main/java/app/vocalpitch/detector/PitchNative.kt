package app.vocalpitch.detector

object PitchNative {
    init {
        System.loadLibrary("pitch_detector")
    }

    external fun create(sampleRate: Float)
    external fun reset()
    external fun destroy()
    external fun process(samples: FloatArray): PitchReading?
}
