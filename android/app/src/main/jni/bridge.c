#include "VinylDSP.h"
#include <jni.h>
#include <stdint.h>
#include <math.h>

#define JNI(name) Java_app_vinyltone_lab_Engine_##name
#define UNUSED __attribute__((unused))

JNIEXPORT jlong JNICALL JNI(create)(JNIEnv *env UNUSED, jobject self UNUSED) {
    return (jlong)(intptr_t)vinyl_create(48000);
}

JNIEXPORT void JNICALL JNI(destroy)(JNIEnv *env UNUSED, jobject self UNUSED, jlong handle) {
    vinyl_destroy((VinylDSP *)(intptr_t)handle);
}

JNIEXPORT void JNICALL JNI(configure)(JNIEnv *env UNUSED, jobject self UNUSED, jlong handle,
                                      jint profile, jfloat amount, jfloat noise, jint tube,
                                      jfloat drive, jboolean eq) {
    const VinylEQBand contour[] = {
        {1, 95, 3, .71f, true}, {0, 280, -2, .9f, true}, {0, 1200, 1, 1, true},
        {0, 3000, 2, 1.2f, true}, {2, 9000, -2, .71f, true}
    };
    vinyl_configure((VinylDSP *)(intptr_t)handle, profile, amount, noise,
                    contour, eq ? VINYL_EQ_BANDS : 0, tube, drive);
}

JNIEXPORT void JNICALL JNI(render)(JNIEnv *env, jobject self UNUSED, jlong handle,
                                   jfloatArray pcm, jint frames, jfloatArray levels) {
    if (!handle || frames < 1 || frames > 1024 || (*env)->GetArrayLength(env, pcm) < 2*frames ||
        (*env)->GetArrayLength(env, levels) < 8) return;
    float samples[2048];
    (*env)->GetFloatArrayRegion(env, pcm, 0, frames*2, samples);
    VinylDSP *dsp = (VinylDSP *)(intptr_t)handle;
    vinyl_process_stereo(dsp, samples, (unsigned)frames);
    (*env)->SetFloatArrayRegion(env, pcm, 0, frames*2, samples);
    VinylMeters m = vinyl_read_meters(dsp);
    float data[] = {m.inputLeft.rms, m.inputRight.rms, m.outputLeft.rms, m.outputRight.rms,
                    m.inputLeft.peak, m.inputRight.peak, m.outputLeft.peak, m.outputRight.peak};
    (*env)->SetFloatArrayRegion(env, levels, 0, 8, data);
}
