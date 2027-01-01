#include "pitch_detector.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#define WINDOW_SIZE 2048
#define HOP_SIZE 1024
#define MIN_HZ 70.0f
#define MAX_HZ 1200.0f
#define YIN_THRESHOLD 0.15f
#define RMS_GATE 0.01f
#define CLARITY_GATE 0.55f

struct PitchDetector {
    float sample_rate;
    float window[WINDOW_SIZE];
    int filled;
    float yin[WINDOW_SIZE / 2];
    float smoothed_hz;
    int octave_direction;
};

static void clear_reading(PitchReading *reading) {
    memset(reading, 0, sizeof(*reading));
    reading->midi_note = -1;
    reading->note_name[0] = '\0';
}

static void fill_note(PitchReading *reading, float frequency_hz) {
    static const char *names[] = {
        "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"
    };
    float midi = 69.0f + 12.0f * log2f(frequency_hz / 440.0f);
    int nearest = (int)lrintf(midi);
    int octave;
    int index;

    if (nearest < 0) {
        nearest = 0;
    }
    if (nearest > 127) {
        nearest = 127;
    }

    reading->midi_note = nearest;
    reading->cents = (midi - (float)nearest) * 100.0f;
    index = nearest % 12;
    octave = nearest / 12 - 1;
    reading->note_name[0] = '\0';
    strncat(reading->note_name, names[index], sizeof(reading->note_name) - 1);
    {
        char octave_text[4];
        octave_text[0] = (char)('0' + (octave < 0 ? 0 : (octave > 9 ? 9 : octave)));
        octave_text[1] = '\0';
        if (octave >= 0 && octave <= 9) {
            strncat(reading->note_name, octave_text, sizeof(reading->note_name) - strlen(reading->note_name) - 1);
        }
    }
}

static float yin_frequency(PitchDetector *detector, float *clarity_out) {
    const int half = WINDOW_SIZE / 2;
    const int tau_min = (int)floorf(detector->sample_rate / MAX_HZ);
    const int tau_max = (int)ceilf(detector->sample_rate / MIN_HZ);
    int tau;
    int best_tau = -1;
    float running_sum = 0.0f;
    float best_value = 1.0f;

    detector->yin[0] = 1.0f;
    for (tau = 1; tau < half; tau++) {
        float sum = 0.0f;
        int i;
        for (i = 0; i < half; i++) {
            float delta = detector->window[i] - detector->window[i + tau];
            sum += delta * delta;
        }
        detector->yin[tau] = sum;
    }

    for (tau = 1; tau < half; tau++) {
        running_sum += detector->yin[tau];
        detector->yin[tau] = running_sum > 0.0f ? detector->yin[tau] * (float)tau / running_sum : 1.0f;
    }

    if (tau_min < 2) {
        /* keep search inside the YIN buffer */
    }
    for (tau = tau_min < 2 ? 2 : tau_min; tau <= tau_max && tau < half - 1; tau++) {
        if (detector->yin[tau] < YIN_THRESHOLD) {
            while (tau + 1 < half && detector->yin[tau + 1] < detector->yin[tau]) {
                tau++;
            }
            best_tau = tau;
            best_value = detector->yin[tau];
            break;
        }
        if (detector->yin[tau] < best_value) {
            best_value = detector->yin[tau];
            best_tau = tau;
        }
    }

    if (best_tau < 0 || best_value > 0.45f) {
        *clarity_out = 0.0f;
        return 0.0f;
    }

    {
        float refined = (float)best_tau;
        if (best_tau > 1 && best_tau < half - 1) {
            float s0 = detector->yin[best_tau - 1];
            float s1 = detector->yin[best_tau];
            float s2 = detector->yin[best_tau + 1];
            float denom = 2.0f * (2.0f * s1 - s2 - s0);
            if (fabsf(denom) > 1.0e-6f) {
                refined += (s2 - s0) / denom;
            }
        }
        *clarity_out = 1.0f - best_value;
        if (*clarity_out < 0.0f) {
            *clarity_out = 0.0f;
        }
        if (refined <= 0.0f) {
            return 0.0f;
        }
        return detector->sample_rate / refined;
    }
}

PitchDetector *pitch_detector_create(float sample_rate) {
    PitchDetector *detector;
    if (sample_rate < 8000.0f) {
        return NULL;
    }
    detector = (PitchDetector *)calloc(1, sizeof(PitchDetector));
    if (detector == NULL) {
        return NULL;
    }
    detector->sample_rate = sample_rate;
    return detector;
}

void pitch_detector_destroy(PitchDetector *detector) {
    free(detector);
}

void pitch_detector_reset(PitchDetector *detector) {
    if (detector == NULL) {
        return;
    }
    memset(detector->window, 0, sizeof(detector->window));
    detector->filled = 0;
    detector->smoothed_hz = 0.0f;
    detector->octave_direction = 0;
}

PitchReading pitch_detector_process(PitchDetector *detector, const float *samples, int count) {
    PitchReading reading;
    int i;
    float rms = 0.0f;
    float clarity = 0.0f;
    float frequency = 0.0f;

    clear_reading(&reading);
    if (detector == NULL || samples == NULL || count <= 0) {
        return reading;
    }

    if (count >= WINDOW_SIZE) {
        memcpy(detector->window, samples + (count - WINDOW_SIZE), sizeof(float) * WINDOW_SIZE);
        detector->filled = WINDOW_SIZE;
    } else if (detector->filled + count <= WINDOW_SIZE) {
        memcpy(detector->window + detector->filled, samples, sizeof(float) * (size_t)count);
        detector->filled += count;
    } else {
        int overflow = detector->filled + count - WINDOW_SIZE;
        memmove(detector->window, detector->window + overflow, sizeof(float) * (size_t)(detector->filled - overflow));
        memcpy(detector->window + (WINDOW_SIZE - count), samples, sizeof(float) * (size_t)count);
        detector->filled = WINDOW_SIZE;
    }

    if (detector->filled < WINDOW_SIZE) {
        return reading;
    }

    for (i = 0; i < WINDOW_SIZE; i++) {
        rms += detector->window[i] * detector->window[i];
    }
    rms = sqrtf(rms / (float)WINDOW_SIZE);
    reading.rms = rms;

    if (rms < RMS_GATE) {
        detector->octave_direction = 0;
        detector->smoothed_hz = 0.0f;
        return reading;
    }

    frequency = yin_frequency(detector, &clarity);
    reading.clarity = clarity;

    if (frequency < MIN_HZ || frequency > MAX_HZ || clarity < CLARITY_GATE) {
        detector->octave_direction = 0;
        detector->smoothed_hz = 0.0f;
        return reading;
    }

    // Suppress one isolated octave error, but accept a sustained jump in
    // either direction. Silence clears the anchor. Never average across notes.
    float last = detector->smoothed_hz;
    float delta = last > 0 ? 12 * log2f(frequency / last) : 0;
    int direction = fabsf(fabsf(delta)-12) < 1.2f ? (delta > 0 ? 1 : -1) : 0;
    if (direction && detector->octave_direction != direction) {
        detector->octave_direction = direction;
    } else {
        detector->octave_direction = 0;
        detector->smoothed_hz = last > 0 && fabsf(delta) < 1 ?
            last * 0.2f + frequency * 0.8f : frequency;
    }

    reading.voiced = 1;
    reading.frequency_hz = detector->smoothed_hz;
    fill_note(&reading, reading.frequency_hz);
    return reading;
}
