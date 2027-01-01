#ifndef PITCH_DETECTOR_H
#define PITCH_DETECTOR_H

#ifdef __cplusplus
extern "C" {
#endif

// Semitone pitches, seconds, deviation and half peak-to-peak depth in cents,
// rate in Hz and period coefficient of variation in percent. Zero rate means
// no reliable oscillation. Input silence is represented by NAN.
typedef struct {
    int notes;
    double low, high, start, duration, pitch, deviation, rate, depth, period_cv;
} VoiceReport;
VoiceReport voice_analyze(const double *times, const double *midis, int count);

typedef struct PitchDetector PitchDetector;

typedef struct {
    int voiced;
    float frequency_hz;
    float clarity;
    float rms;
    int midi_note;
    float cents;
    char note_name[8];
} PitchReading;

PitchDetector *pitch_detector_create(float sample_rate);
void pitch_detector_destroy(PitchDetector *detector);
void pitch_detector_reset(PitchDetector *detector);

/* Process mono float samples in [-1, 1]. The detector keeps a rolling window. */
PitchReading pitch_detector_process(PitchDetector *detector, const float *samples, int count);

#ifdef __cplusplus
}
#endif

#endif
