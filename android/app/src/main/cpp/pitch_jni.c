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
