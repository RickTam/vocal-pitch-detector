#ifndef PITCH_DETECTOR_H
#define PITCH_DETECTOR_H

#ifdef __cplusplus
extern "C" {
#endif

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
