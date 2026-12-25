#ifndef MIDI_EXPORT_H
#define MIDI_EXPORT_H

#ifdef __cplusplus
extern "C" {
#endif

/*
 * Turn a pitch curve into a Standard MIDI File.
 * times[i] is seconds from the start of the take.
 * midis[i] is a continuous MIDI pitch, or NAN when that moment is unvoiced.
 * bpm and beats_per_bar only set the file tempo and meter; note times stay in seconds.
 * On success returns 0 and stores a malloc'd buffer in out_bytes. Free it with midi_export_free.
 * Returns -1 when there is no usable note, or -2 on bad arguments or allocation failure.
 */
int midi_export_melody(
    const double *times,
    const double *midis,
    int count,
    double bpm,
    int beats_per_bar,
    unsigned char **out_bytes,
    int *out_size
);

void midi_export_free(unsigned char *bytes);

#ifdef __cplusplus
}
#endif

#endif
