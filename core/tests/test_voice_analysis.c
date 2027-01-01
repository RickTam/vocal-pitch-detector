#include "pitch_detector.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "Failed: %s at %d\n", #x, __LINE__); exit(1); } } while (0)

static PitchReading frame(PitchDetector *detector, double hz) {
    float block[2048];
    for (int i = 0; i < 2048; ++i)
        block[i] = 0.5 * sin(2 * acos(-1) * hz * i / 48000);
    return pitch_detector_process(detector, block, 2048);
}

// Exercise the whole detector-to-report path at the mobile capture cadences.
static void test_modulation(int rate, int block_size) {
    PitchDetector *detector = pitch_detector_create(rate);
    CHECK(detector);
    float block[960];
    double t[300], m[300], phase = 0, tau = 2 * acos(-1);
    int frames = 3 * rate / block_size;
    for (int i=0; i<frames; i++) {
        for (int j=0; j<block_size; j++) {
            double time = (i*block_size+j)/(double)rate;
            double hz = 220 * exp2(35 * sin(tau*5*time)/1200);
            phase += tau * hz / rate;
            block[j] = 0.4*sin(phase) + 0.2*sin(2*phase);
        }
        PitchReading reading = pitch_detector_process(detector, block, block_size);
        t[i] = (i+1)*block_size/(double)rate;
        m[i] = reading.voiced ? 69 + 12*log2(reading.frequency_hz/440.0) : NAN;
    }
    VoiceReport r = voice_analyze(t,m,frames);
    CHECK(fabs(r.pitch-57) < 0.1 && r.duration > 2.8);
    CHECK(fabs(r.rate-5) < 0.15 && r.depth > 24 && r.depth < 40);
    pitch_detector_destroy(detector);
}

int main(void) {
    test_modulation(44100,512);
    test_modulation(48000,960);
    PitchDetector *detector = pitch_detector_create(48000);
    CHECK(detector);
    CHECK(frame(detector, 220).midi_note == 57);
    CHECK(frame(detector, 440).midi_note == 57);
    CHECK(frame(detector, 220).midi_note == 57);
    frame(detector, 440);
    CHECK(frame(detector, 440).midi_note == 69);
    frame(detector, 220);
    CHECK(frame(detector, 220).midi_note == 57);
    CHECK(!frame(detector, 0).voiced);
    CHECK(frame(detector, 440).midi_note == 69);
    pitch_detector_destroy(detector);

    double t[220], m[220];
    for (int i=0; i<220; ++i) {
        t[i] = i*0.02;
        m[i] = NAN;
    }
    CHECK(!voice_analyze(t,m,220).notes);
    m[0] = 90;
    for (int i=10; i<=40; ++i) m[i] = 57;
    for (int i=50; i<=200; ++i) m[i] = 69.1;
    VoiceReport r = voice_analyze(t,m,220);
    CHECK(r.notes == 2 && r.low == 57 && r.high == 69.1);
    CHECK(r.duration == 3 && r.start == 1 && r.deviation < 0.001 && !r.rate);
    for (int i=50; i<=200; ++i)
        m[i] += 0.35*sin(2*acos(-1)*5*t[i]);
    r = voice_analyze(t,m,220);
    CHECK(fabs(r.rate-5) < 0.1 && fabs(r.depth-35) < 3);
    CHECK(r.period_cv < 2 && fabs(r.deviation-24.75) < 1);
    for (int i=50; i<=200; ++i) m[i] = 67 + 0.2*t[i];
    CHECK(!voice_analyze(t,m,220).rate);
    m[120] = NAN;
    CHECK(voice_analyze(t,m,220).duration < 2);
    puts("PASS: octave jumps, silence, range, sustained pitch, drift and vibrato");
}
