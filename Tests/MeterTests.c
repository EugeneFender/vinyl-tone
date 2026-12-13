// clang -std=c11 -O2 -I Sources Tests/MeterTests.c Sources/{VinylDSP,TubeStage}.c -framework CoreAudio -o /tmp/meter-test
#include "VinylDSP.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>

static void feed(VinylDSP *dsp, int rate, int ms, float left, float right, bool impulse) {
    float x[512], y[512];
    int count = rate * ms / 1000;
    for (int i = 0; i < count; i += 256) {
        unsigned n = count - i < 256 ? count - i : 256;
        for (unsigned j = 0; j < n; j++) {
            float sample = impulse ? (i + j == 0) : cos(6.283185307179586 * 1000 * (i+j) / rate);
            x[2*j] = left * sample;
            x[2*j+1] = right * sample;
        }
        AudioBufferList in = {1, {{2, 2*n*sizeof(float), x}}};
        AudioBufferList out = {1, {{2, 2*n*sizeof(float), y}}};
        assert(vinyl_io(0, NULL, &in, NULL, &out, NULL, dsp) == noErr);
        for (unsigned j = 0; j < 2*n; j++) assert(fabsf(y[j]) <= 1);
    }
}

static void check(int rate) {
    VinylDSP *dsp = vinyl_create(rate);
    vinyl_configure(dsp, 0, 0, 0, NULL, 0, 0, 0);
    feed(dsp, rate, 300, .1f, .002f, false);
    VinylMeters m = vinyl_read_meters(dsp);
    assert(m.inputLeft.peak == .1f && m.inputRight.peak == .002f);
    assert(fabs(m.inputLeft.rms - .1/sqrt(2)) < 1e-6);
    assert(fabs(m.inputRight.rms - .002/sqrt(2)) < 1e-7);
    assert(m.outputLeft.peak == m.inputLeft.peak);
    feed(dsp, rate, 100, 0, -1.25f, true);
    m = vinyl_read_meters(dsp);
    assert(m.inputLeft.peak == 0 && m.inputRight.peak == 1.25f);
    assert(m.outputRight.peak == 1.25f && vinyl_read_meters(dsp).outputRight.peak == 0);
    feed(dsp, rate, 300, 0, 0, false);
    m = vinyl_read_meters(dsp);
    assert(m.inputLeft.rms < 1e-6 && m.inputRight.rms < 1e-6);
    VinylEQBand boost = {0, 1000, 12, 1, true};
    vinyl_configure(dsp, 0, 0, 0, &boost, 1, 0, 0);
    feed(dsp, rate, 500, .5f, 0, false);
    m = vinyl_read_meters(dsp);
    assert(m.inputLeft.peak == .5f && m.outputLeft.peak > 1.95f && m.outputRight.peak == 0);
    printf("%d Hz: input %.1f, output %.1f dBFS before clamp\n", rate,
           20*log10(m.inputLeft.peak), 20*log10(m.outputLeft.peak));
    vinyl_destroy(dsp);
}

int main(void) {
    check(44100);
    check(48000);
    check(96000);
}
