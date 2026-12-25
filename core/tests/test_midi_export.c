#include "midi_export.h"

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

static int read_notes(const unsigned char *bytes, int size, int *notes, int capacity) {
    int i = 22;
    int count = 0;
    if (size < 22 || bytes[0] != 'M' || bytes[1] != 'T' || bytes[2] != 'h' || bytes[3] != 'd') {
        return -1;
    }
    if (bytes[14] != 'M' || bytes[15] != 'T' || bytes[16] != 'r' || bytes[17] != 'k') {
        return -1;
    }
    while (i + 2 < size) {
        unsigned char status;
        while (i < size && (bytes[i] & 0x80)) {
            i++;
        }
        if (i >= size) {
            break;
        }
        i++;
        if (i >= size) {
            break;
        }
        status = bytes[i];
        if (status == 0xff) {
            int length;
            if (i + 2 >= size) {
                break;
            }
            length = bytes[i + 2];
            i += 3 + length;
            continue;
        }
        if ((status & 0xf0) == 0x90 && i + 2 < size) {
            if (bytes[i + 2] > 0 && count < capacity) {
                notes[count++] = bytes[i + 1];
            }
            i += 3;
            continue;
        }
        if ((status & 0xf0) == 0x80 && i + 2 < size) {
            i += 3;
            continue;
        }
        break;
    }
    return count;
}

static void fill_note(double *times, double *midis, int *count, double start, double end, double midi) {
    double time = start;
    while (time < end) {
        times[*count] = time;
        midis[*count] = midi;
        *count += 1;
        time += 0.02;
    }
    times[*count] = end;
    midis[*count] = NAN;
    *count += 1;
}

int main(void) {
    double times[512];
    double midis[512];
    int count = 0;
    unsigned char *bytes = NULL;
    int size = 0;
    int notes[8];
    int note_count;
    int status;
    int i;

    fill_note(times, midis, &count, 0.20, 1.00, 60.1);
    fill_note(times, midis, &count, 1.20, 2.00, 64.0);

    status = midi_export_melody(times, midis, count, 80.0, 4, &bytes, &size);
    expect_true(status == 0 && bytes != NULL && size > 22, "two sung notes export a MIDI file");
    note_count = read_notes(bytes, size, notes, 8);
    expect_true(note_count == 2, "export keeps two separate notes");
    expect_true(note_count == 2 && notes[0] == 60 && notes[1] == 64, "notes are C4 then E4");
    midi_export_free(bytes);

    count = 0;
    for (i = 0; i < 40; i++) {
        double time = 0.2 + i * 0.02;
        times[count] = time;
        midis[count] = 72.0 + 0.30 * sin(2.0 * M_PI * 5.0 * time);
        count++;
    }
    times[count] = 1.02;
    midis[count] = NAN;
    count++;
    bytes = NULL;
    status = midi_export_melody(times, midis, count, 80.0, 4, &bytes, &size);
    note_count = read_notes(bytes, size, notes, 8);
    expect_true(status == 0 && note_count == 1 && notes[0] == 72, "vibrato around C5 stays one note");
    midi_export_free(bytes);

    count = 0;
    fill_note(times, midis, &count, 0.10, 0.14, 67.0);
    fill_note(times, midis, &count, 0.30, 0.90, 69.0);
    bytes = NULL;
    status = midi_export_melody(times, midis, count, 80.0, 4, &bytes, &size);
    note_count = read_notes(bytes, size, notes, 8);
    expect_true(status == 0 && note_count == 1 && notes[0] == 69, "a short blip is dropped");
    midi_export_free(bytes);

    count = 0;
    times[0] = 0.0;
    midis[0] = NAN;
    bytes = NULL;
    status = midi_export_melody(times, midis, 1, 80.0, 4, &bytes, &size);
    expect_true(status == -1 && bytes == NULL, "silence does not produce a MIDI file");

    if (failures != 0) {
        fprintf(stderr, "%d test(s) failed\n", failures);
        return 1;
    }
    printf("All MIDI export tests passed\n");
    return 0;
}
