#include "pitch_detector.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>

static int failures = 0;

static void expect_true(int condition, const char *message) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", message);
        failures += 1;
    } else {
        printf("PASS: %s\n", message);
    }
}

static PitchReading feed_tone(PitchDetector *detector, float sample_rate, float hz, float seconds) {
    int total = (int)(sample_rate * seconds);
    int i;
    PitchReading reading = {0};
    float *block = (float *)malloc(sizeof(float) * 256);
    int offset = 0;

    while (offset < total) {
        int n = total - offset;
        int j;
        if (n > 256) {
            n = 256;
        }
        for (j = 0; j < n; j++) {
            float t = (float)(offset + j) / sample_rate;
            block[j] = 0.4f * sinf(2.0f * (float)M_PI * hz * t);
        }
        reading = pitch_detector_process(detector, block, n);
        offset += n;
    }
    free(block);
    (void)i;
    return reading;
}

static void test_vocal_signals(PitchDetector *detector) {
    unsigned seed = 12345;
    float block[960];
    for (int mode = 0; mode < 3; ++mode) {
        pitch_detector_reset(detector);
        double phase = 0;
        int matches = 0;
        float lowest = 1000, highest = 0;
        for (int frame = 0; frame < 50; ++frame) {
            for (int j = 0; j < 960; ++j) {
                double t = (frame * 960 + j) / 48000.0;
                double hz = mode == 2 ? 220 + 6 * sin(2 * M_PI * 5 * t) : 110;
                phase += 2 * M_PI * hz / 48000;
                seed = seed * 1664525u + 1013904223u;
                block[j] = 0.04f * ((seed >> 16) / 32768.0f - 1);
                if (mode != 0) {
                    // A stronger second harmonic can cause a false octave jump.
                    block[j] += 0.20 * sin(phase) + 0.40 * sin(2 * phase) + 0.15 * sin(3 * phase);
                }
            }
            PitchReading r = pitch_detector_process(detector, block, 960);
            if (frame < 3) continue;
            if (mode == 0) matches += !r.voiced;
            else if (r.voiced && fabsf(r.frequency_hz - (mode == 1 ? 110 : 220)) < 8) {
                ++matches;
                lowest = fminf(lowest, r.frequency_hz);
                highest = fmaxf(highest, r.frequency_hz);
            }
        }
        if (mode == 0) expect_true(matches == 47, "white noise is unvoiced");
        if (mode == 1) expect_true(matches == 47, "noisy low voice retains fundamental");
        if (mode == 2) expect_true(matches == 47 && highest - lowest > 8, "vibrato tracks pitch without octave jumps");
    }
}

int main(void) {
    const float sample_rate = 48000.0f;
    PitchDetector *detector = pitch_detector_create(sample_rate);
    PitchReading reading;
    float silence[512];
    int i;

    expect_true(detector != NULL, "detector creates");

    for (i = 0; i < 512; i++) {
        silence[i] = 0.0f;
    }
    reading = pitch_detector_process(detector, silence, 512);
    expect_true(reading.voiced == 0, "silence is unvoiced");

    pitch_detector_reset(detector);
    reading = feed_tone(detector, sample_rate, 440.0f, 0.25f);
    expect_true(reading.voiced == 1, "A4 is voiced");
    expect_true(fabsf(reading.frequency_hz - 440.0f) < 3.0f, "A4 frequency is close to 440 Hz");
    expect_true(reading.note_name[0] == 'A' && reading.note_name[1] == '4', "A4 note name");
    expect_true(fabsf(reading.cents) < 15.0f, "A4 cents stay near zero");

    pitch_detector_reset(detector);
    reading = feed_tone(detector, sample_rate, 261.63f, 0.25f);
    expect_true(reading.voiced == 1, "C4 is voiced");
    expect_true(reading.note_name[0] == 'C' && reading.note_name[1] == '4', "C4 note name");

    test_vocal_signals(detector);
    pitch_detector_destroy(detector);
    if (failures != 0) {
        fprintf(stderr, "%d test(s) failed\n", failures);
        return 1;
    }
    printf("All core tests passed\n");
    return 0;
}
