// clang -std=c11 -O2 -I Sources Tests/PortableDSPTests.c Sources/{VinylDSP,TubeStage}.c -lm
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
#include "VinylDSP.h"

int main(void) {
    const VinylEQBand eq = {0, 900, 4, 0.8f, true};
    for (int i = 0; i < 18; i++) {
        VinylDSP *dsp = vinyl_create(48000);
        vinyl_configure(dsp, i/6, .6f, .15f, &eq, 1, i%6, .5f);
#ifdef __APPLE__
        VinylDSP *mac = vinyl_create(48000);
        vinyl_configure(mac, i/6, .6f, .15f, &eq, 1, i%6, .5f);
#endif
        for (int block = 0; block < 100; block++) {
            float pcm[960];
            for (int j = 0; j < 480; j++) {
                pcm[j*2] = .4f * sinf((480*block+j)*.12f);
                pcm[j*2+1] = .25f * cosf((480*block+j)*.07f);
            }
#ifdef __APPLE__
            float out[960];
            AudioBufferList a = {1,{{2,sizeof pcm,pcm}}}, b = {1,{{2,sizeof out,out}}};
            assert(vinyl_io(0, NULL, &a, NULL, &b, NULL, mac) == noErr);
#endif
            vinyl_process_stereo(dsp, pcm, 480);
#ifdef __APPLE__
            assert(memcmp(out, pcm, sizeof pcm) == 0);
#endif
            for (int j = 0; j < 960; j++) assert(isfinite(pcm[j]) && fabsf(pcm[j]) <= 1);
        }
        VinylMeters m = vinyl_read_meters(dsp);
        assert(m.outputLeft.rms > .01f && m.outputRight.rms > .01f);
        vinyl_destroy(dsp);
#ifdef __APPLE__
        vinyl_destroy(mac);
#endif
    }
    puts("Portable stereo DSP passed: 18 configurations");
}
