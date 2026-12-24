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

    pitch_detector_destroy(detector);
    if (failures != 0) {
        fprintf(stderr, "%d test(s) failed\n", failures);
        return 1;
    }
    printf("All core tests passed\n");
    return 0;
}
