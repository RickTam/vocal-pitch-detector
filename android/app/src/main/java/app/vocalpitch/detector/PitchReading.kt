package app.vocalpitch.detector

data class PitchReading(
    val voiced: Boolean,
    val frequencyHz: Float,
    val clarity: Float,
    val rms: Float,
    val cents: Float,
    val midiNote: Int,
    val noteName: String,
)
