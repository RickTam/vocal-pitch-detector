#include "midi_export.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#define MIDI_PPQ 480
#define MIN_NOTE_SECONDS 0.08
#define MERGE_GAP_SECONDS 0.045
#define NOTE_HYSTERESIS 0.70

typedef struct {
    double start;
    double end;
    int note;
} MelodyNote;

typedef struct {
    unsigned char *data;
    int size;
    int capacity;
    int failed;
} ByteBuffer;

static int round_note(double midi) {
    int note = (int)floor(midi + 0.5);
    if (note < 0) {
        note = 0;
    }
    if (note > 127) {
        note = 127;
    }
    return note;
}

static double sample_hop(const double *times, int count) {
    double hops[64];
    int hop_count = 0;
    int i;

    for (i = 1; i < count && hop_count < 64; i++) {
        double delta = times[i] - times[i - 1];
        if (delta > 0.001 && delta < 0.2) {
            hops[hop_count++] = delta;
        }
    }
    if (hop_count == 0) {
        return 0.02;
    }
    for (i = 1; i < hop_count; i++) {
        double value = hops[i];
        int j = i;
        while (j > 0 && hops[j - 1] > value) {
            hops[j] = hops[j - 1];
            j--;
        }
        hops[j] = value;
    }
    return hops[hop_count / 2];
}

static int append_note(MelodyNote **notes, int *count, int *capacity, MelodyNote note) {
    if (*count == *capacity) {
        int next = *capacity == 0 ? 16 : *capacity * 2;
        MelodyNote *grown = (MelodyNote *)realloc(*notes, sizeof(MelodyNote) * (size_t)next);
        if (grown == NULL) {
            return -1;
        }
        *notes = grown;
        *capacity = next;
    }
    (*notes)[*count] = note;
    *count += 1;
    return 0;
}

static int collect_notes(
    const double *times,
    const double *midis,
    int count,
    MelodyNote **out_notes,
    int *out_count
) {
    MelodyNote *notes = NULL;
    int note_count = 0;
    int capacity = 0;
    int open = 0;
    MelodyNote current = {0, 0, 0};
    double hop = sample_hop(times, count);
    int i;

    for (i = 0; i < count; i++) {
        double midi = midis[i];
        int voiced = isfinite(midi);
        double time = times[i];

        if (!voiced) {
            if (open) {
                current.end = time;
                if (append_note(&notes, &note_count, &capacity, current) != 0) {
                    free(notes);
                    return -2;
                }
                open = 0;
            }
            continue;
        }

        if (!open) {
            current.start = time;
            current.end = time + hop;
            current.note = round_note(midi);
            open = 1;
            continue;
        }

        if (fabs(midi - (double)current.note) <= NOTE_HYSTERESIS) {
            current.end = time + hop;
            continue;
        }

        current.end = time;
        if (append_note(&notes, &note_count, &capacity, current) != 0) {
            free(notes);
            return -2;
        }
        current.start = time;
        current.end = time + hop;
        current.note = round_note(midi);
    }

    if (open) {
        if (append_note(&notes, &note_count, &capacity, current) != 0) {
            free(notes);
            return -2;
        }
    }

    {
        MelodyNote *kept = NULL;
        int kept_count = 0;
        int kept_capacity = 0;
        for (i = 0; i < note_count; i++) {
            if (notes[i].end - notes[i].start < MIN_NOTE_SECONDS) {
                continue;
            }
            if (kept_count > 0 &&
                kept[kept_count - 1].note == notes[i].note &&
                notes[i].start - kept[kept_count - 1].end <= MERGE_GAP_SECONDS) {
                kept[kept_count - 1].end = notes[i].end;
                continue;
            }
            if (append_note(&kept, &kept_count, &kept_capacity, notes[i]) != 0) {
                free(notes);
                free(kept);
                return -2;
            }
        }
        free(notes);
        *out_notes = kept;
        *out_count = kept_count;
    }

    return *out_count > 0 ? 0 : -1;
}

static void buffer_reserve(ByteBuffer *buffer, int extra) {
    int needed;
    unsigned char *grown;
    if (buffer->failed) {
        return;
    }
    needed = buffer->size + extra;
    if (needed <= buffer->capacity) {
        return;
    }
    if (buffer->capacity == 0) {
        buffer->capacity = 128;
    }
    while (buffer->capacity < needed) {
        buffer->capacity *= 2;
    }
    grown = (unsigned char *)realloc(buffer->data, (size_t)buffer->capacity);
    if (grown == NULL) {
        buffer->failed = 1;
        return;
    }
    buffer->data = grown;
}

static void buffer_u8(ByteBuffer *buffer, unsigned char value) {
    buffer_reserve(buffer, 1);
    if (buffer->failed) {
        return;
    }
    buffer->data[buffer->size++] = value;
}

static void buffer_bytes(ByteBuffer *buffer, const unsigned char *bytes, int count) {
    int i;
    for (i = 0; i < count; i++) {
        buffer_u8(buffer, bytes[i]);
    }
}

static void buffer_u16(ByteBuffer *buffer, int value) {
    buffer_u8(buffer, (unsigned char)((value >> 8) & 0xff));
    buffer_u8(buffer, (unsigned char)(value & 0xff));
}

static void buffer_u32(ByteBuffer *buffer, unsigned int value) {
    buffer_u8(buffer, (unsigned char)((value >> 24) & 0xff));
    buffer_u8(buffer, (unsigned char)((value >> 16) & 0xff));
    buffer_u8(buffer, (unsigned char)((value >> 8) & 0xff));
    buffer_u8(buffer, (unsigned char)(value & 0xff));
}

static void buffer_vlq(ByteBuffer *buffer, unsigned int value) {
    unsigned char stack[4];
    int count = 0;
    stack[count++] = (unsigned char)(value & 0x7f);
    value >>= 7;
    while (value > 0 && count < 4) {
        stack[count++] = (unsigned char)((value & 0x7f) | 0x80);
        value >>= 7;
    }
    while (count > 0) {
        buffer_u8(buffer, stack[--count]);
    }
}

static int seconds_to_ticks(double seconds, double bpm) {
    double ticks = seconds * bpm / 60.0 * (double)MIDI_PPQ;
    if (ticks < 0) {
        ticks = 0;
    }
    return (int)floor(ticks + 0.5);
}

int midi_export_melody(
    const double *times,
    const double *midis,
    int count,
    double bpm,
    int beats_per_bar,
    unsigned char **out_bytes,
    int *out_size
) {
    MelodyNote *notes = NULL;
    int note_count = 0;
    int status;
    ByteBuffer track = {0};
    ByteBuffer file = {0};
    unsigned int tempo;
    int previous_tick = 0;
    int i;

    if (out_bytes == NULL || out_size == NULL) {
        return -2;
    }
    *out_bytes = NULL;
    *out_size = 0;
    if (times == NULL || midis == NULL || count <= 0) {
        return -1;
    }
    if (!(bpm >= 20.0 && bpm <= 300.0)) {
        bpm = 120.0;
    }
    if (beats_per_bar < 1 || beats_per_bar > 12) {
        beats_per_bar = 4;
    }

    status = collect_notes(times, midis, count, &notes, &note_count);
    if (status != 0) {
        return status;
    }

    tempo = (unsigned int)floor(60000000.0 / bpm + 0.5);

    buffer_vlq(&track, 0);
    buffer_u8(&track, 0xff);
    buffer_u8(&track, 0x51);
    buffer_u8(&track, 0x03);
    buffer_u8(&track, (unsigned char)((tempo >> 16) & 0xff));
    buffer_u8(&track, (unsigned char)((tempo >> 8) & 0xff));
    buffer_u8(&track, (unsigned char)(tempo & 0xff));

    buffer_vlq(&track, 0);
    buffer_u8(&track, 0xff);
    buffer_u8(&track, 0x58);
    buffer_u8(&track, 0x04);
    buffer_u8(&track, (unsigned char)beats_per_bar);
    buffer_u8(&track, 0x02);
    buffer_u8(&track, 0x18);
    buffer_u8(&track, 0x08);

    buffer_vlq(&track, 0);
    buffer_u8(&track, 0xff);
    buffer_u8(&track, 0x03);
    buffer_u8(&track, 0x0c);
    buffer_bytes(&track, (const unsigned char *)"Vocal melody", 12);

    for (i = 0; i < note_count; i++) {
        int start_tick = seconds_to_ticks(notes[i].start, bpm);
        int end_tick = seconds_to_ticks(notes[i].end, bpm);
        if (end_tick <= start_tick) {
            end_tick = start_tick + 1;
        }
        buffer_vlq(&track, (unsigned int)(start_tick - previous_tick));
        buffer_u8(&track, 0x90);
        buffer_u8(&track, (unsigned char)notes[i].note);
        buffer_u8(&track, 80);
        previous_tick = start_tick;

        buffer_vlq(&track, (unsigned int)(end_tick - previous_tick));
        buffer_u8(&track, 0x80);
        buffer_u8(&track, (unsigned char)notes[i].note);
        buffer_u8(&track, 0);
        previous_tick = end_tick;
    }

    buffer_vlq(&track, 0);
    buffer_u8(&track, 0xff);
    buffer_u8(&track, 0x2f);
    buffer_u8(&track, 0x00);

    free(notes);

    if (track.failed) {
        free(track.data);
        return -2;
    }

    buffer_bytes(&file, (const unsigned char *)"MThd", 4);
    buffer_u32(&file, 6);
    buffer_u16(&file, 0);
    buffer_u16(&file, 1);
    buffer_u16(&file, MIDI_PPQ);
    buffer_bytes(&file, (const unsigned char *)"MTrk", 4);
    buffer_u32(&file, (unsigned int)track.size);
    buffer_bytes(&file, track.data, track.size);
    free(track.data);

    if (file.failed) {
        free(file.data);
        return -2;
    }

    *out_bytes = file.data;
    *out_size = file.size;
    return 0;
}

void midi_export_free(unsigned char *bytes) {
    free(bytes);
}
