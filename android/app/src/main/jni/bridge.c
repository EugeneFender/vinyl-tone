#include "VinylDSP.h"
#include <jni.h>
#include <stdint.h>
#include <math.h>

#define JNI(name) Java_app_vinyltone_lab_Engine_##name
#define UNUSED __attribute__((unused))

JNIEXPORT jlong JNICALL JNI(create)(JNIEnv *env UNUSED, jobject self UNUSED, jint rate) {
    if (rate < 16000 || rate > 192000) return 0;
    return (jlong)(intptr_t)vinyl_create(rate);
}

JNIEXPORT void JNICALL JNI(destroy)(JNIEnv *env UNUSED, jobject self UNUSED, jlong handle) {
    vinyl_destroy((VinylDSP *)(intptr_t)handle);
}

static size_t unpack(JNIEnv *env, jfloatArray params, VinylEQBand *bands) {
    if (!params || (*env)->GetArrayLength(env,params) != VINYL_EQ_BANDS*5) return 0;
    float values[VINYL_EQ_BANDS*5];
    (*env)->GetFloatArrayRegion(env,params,0,VINYL_EQ_BANDS*5,values);
    for (int i=0; i<VINYL_EQ_BANDS; i++) {
        float *v = values + 5*i;
        bands[i] = (VinylEQBand){(int)v[0],v[1],v[2],v[3],v[4]>0};
    }
    return VINYL_EQ_BANDS;
}

JNIEXPORT void JNICALL JNI(configure)(JNIEnv *env, jobject self UNUSED, jlong handle,
                                      jint profile, jfloat amount, jfloat noise, jint tube,
                                      jfloat drive, jfloatArray params) {
    VinylEQBand bands[VINYL_EQ_BANDS];
    size_t n = unpack(env,params,bands);
    vinyl_configure((VinylDSP *)(intptr_t)handle,profile,amount,noise,bands,n,tube,drive);
}

JNIEXPORT jfloatArray JNICALL JNI(response)(JNIEnv *env, jobject self UNUSED, jfloatArray params) {
    VinylEQBand bands[VINYL_EQ_BANDS];
    size_t n = unpack(env,params,bands);
    double freq[161];
    float db[161];
    for (int i=0;i<=160;i++) freq[i]=20*pow(1000,i/160.0);
    vinyl_eq_response(bands,n,48000,freq,db,161);
    jfloatArray out = (*env)->NewFloatArray(env,161);
    if (out) (*env)->SetFloatArrayRegion(env,out,0,161,db);
    return out;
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

JNIEXPORT void JNICALL JNI(locate)(JNIEnv *env UNUSED, jobject self UNUSED, jlong handle,
           jint rpm, jint pickup, jfloat wear, jint stamp, jdouble seconds, jdouble duration) {
    vinyl_locate((VinylDSP *)(intptr_t)handle,rpm,pickup,wear,(unsigned)stamp,seconds,duration);
}
