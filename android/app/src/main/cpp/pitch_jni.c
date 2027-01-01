#include <jni.h>
#include "pitch_detector.h"

static PitchDetector *detector = NULL;

JNIEXPORT void JNICALL
Java_app_vocalpitch_detector_PitchNative_create(JNIEnv *env, jobject thiz, jfloat sample_rate) {
    (void)env;
    (void)thiz;
    if (detector != NULL) {
        pitch_detector_destroy(detector);
    }
    detector = pitch_detector_create(sample_rate);
}

JNIEXPORT void JNICALL
Java_app_vocalpitch_detector_PitchNative_reset(JNIEnv *env, jobject thiz) {
    (void)env;
    (void)thiz;
    if (detector != NULL) {
        pitch_detector_reset(detector);
    }
}

JNIEXPORT void JNICALL
Java_app_vocalpitch_detector_PitchNative_destroy(JNIEnv *env, jobject thiz) {
    (void)env;
    (void)thiz;
    if (detector != NULL) {
        pitch_detector_destroy(detector);
        detector = NULL;
    }
}

JNIEXPORT jobject JNICALL
Java_app_vocalpitch_detector_PitchNative_process(JNIEnv *env, jobject thiz, jfloatArray samples) {
    PitchReading reading;
    jclass cls;
    jmethodID ctor;
    jstring note;
    jfloat *buffer;
    jsize count;

    (void)thiz;
    if (detector == NULL || samples == NULL) {
        return NULL;
    }

    count = (*env)->GetArrayLength(env, samples);
    buffer = (*env)->GetFloatArrayElements(env, samples, NULL);
    reading = pitch_detector_process(detector, buffer, (int)count);
    (*env)->ReleaseFloatArrayElements(env, samples, buffer, JNI_ABORT);

    cls = (*env)->FindClass(env, "app/vocalpitch/detector/PitchReading");
    ctor = (*env)->GetMethodID(env, cls, "<init>", "(ZFFFFILjava/lang/String;)V");
    note = (*env)->NewStringUTF(env, reading.note_name);
    return (*env)->NewObject(
        env,
        cls,
        ctor,
        reading.voiced ? JNI_TRUE : JNI_FALSE,
        reading.frequency_hz,
        reading.clarity,
        reading.rms,
        reading.cents,
        reading.midi_note,
        note
    );
}

#include "midi_export.h"

static int read_curve(JNIEnv *env, jdoubleArray times, jdoubleArray pitches,
                      jdouble **t, jdouble **m) {
    jsize n = (*env)->GetArrayLength(env, times);
    if (!n || n != (*env)->GetArrayLength(env, pitches)) return 0;
    *t = (*env)->GetDoubleArrayElements(env, times, NULL);
    if (!*t) return 0;
    *m = (*env)->GetDoubleArrayElements(env, pitches, NULL);
    if (*m) return n;
    (*env)->ReleaseDoubleArrayElements(env, times, *t, JNI_ABORT);
    return 0;
}

JNIEXPORT jdoubleArray JNICALL
Java_app_vocalpitch_detector_PitchNative_analyze(JNIEnv *env, jobject self,
                                                jdoubleArray times, jdoubleArray pitches) {
    jdouble *t, *m;
    int n = read_curve(env, times, pitches, &t, &m);
    if (!n) return NULL;
    VoiceReport r = voice_analyze(t, m, n);
    (*env)->ReleaseDoubleArrayElements(env, times, t, JNI_ABORT);
    (*env)->ReleaseDoubleArrayElements(env, pitches, m, JNI_ABORT);
    if (!r.notes) return NULL;
    jdouble result[] = {r.low, r.high, r.start, r.duration, r.pitch, r.deviation,
                        r.rate, r.depth, r.period_cv};
    jdoubleArray array = (*env)->NewDoubleArray(env, 9);
    if (array) (*env)->SetDoubleArrayRegion(env, array, 0, 9, result);
    return array;
}

JNIEXPORT jbyteArray JNICALL
Java_app_vocalpitch_detector_PitchNative_exportMidi(JNIEnv *env, jobject self,
        jdoubleArray times, jdoubleArray pitches, jdouble bpm, jint beats) {
    jdouble *t, *m;
    int n = read_curve(env, times, pitches, &t, &m);
    if (!n) return NULL;
    unsigned char *bytes = NULL;
    int size = 0;
    int status = midi_export_melody(t, m, n, bpm, beats, &bytes, &size);
    (*env)->ReleaseDoubleArrayElements(env, times, t, JNI_ABORT);
    (*env)->ReleaseDoubleArrayElements(env, pitches, m, JNI_ABORT);
    if (status != 0) return NULL;
    jbyteArray result = (*env)->NewByteArray(env, size);
    if (result) (*env)->SetByteArrayRegion(env, result, 0, size, (const jbyte *)bytes);
    midi_export_free(bytes);
    return result;
}
