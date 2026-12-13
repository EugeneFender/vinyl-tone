// clang -std=c11 -O2 -I Sources Tests/TubeStageTests.c Sources/TubeStage.c -framework CoreAudio -o /tmp/tube-test
// Include the implementation to test the private settings snapshot without a live audio device.
#include "VinylDSP.c"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

typedef struct {
    double h2, h3, rms;
} Harmonics;

static double sine(int i, double hz, double rate) {
    return sin(6.283185307179586 * hz * i / rate);
}

static Harmonics analyze(unsigned model, double hz, float drive, float level) {
    const double rate = 48000;
    TubeStage tube = {0};
    tube_initialize(&tube, rate);
    tube_configure(&tube, model, drive);
    double h2_sin = 0, h2_cos = 0, h3_sin = 0, h3_cos = 0, energy = 0;
    for (int i = 0; i < 48000; i++) {
        float x = level * (float)sine(i, hz, rate);
        float dry = x, right = 0;
        tube_process(&tube, &x, &right);
        assert(isfinite(x) && right == 0);
        if (!model) assert(x == dry);
        if (i >= 24000) {
            h2_sin += x * sine(i, 2 * hz, rate);
            h2_cos += x * cos(6.283185307179586 * 2 * hz * i / rate);
            h3_sin += x * sine(i, 3 * hz, rate);
            h3_cos += x * cos(6.283185307179586 * 3 * hz * i / rate);
            energy += x * x;
        }
    }
    return (Harmonics){hypot(h2_sin, h2_cos)/12000, hypot(h3_sin, h3_cos)/12000, sqrt(energy/24000)};
}

int main(void) {
    const Harmonics dry = analyze(0, 400, 1, 0.43f);
    const Harmonics triode = analyze(1, 400, 1, 0.43f);
    const Harmonics symmetric = analyze(2, 400, 1, 0.43f);
    const Harmonics bright = analyze(3, 400, 1, 0.43f);
    assert(dry.h2 < 1e-7 && dry.h3 < 1e-7);
    assert(triode.h2 > 0.025 && triode.h2 > symmetric.h2 * 8);
    assert(symmetric.h2 < symmetric.h3 * 0.4 && symmetric.rms > bright.rms * 1.12);
    assert(bright.h3 > symmetric.h3 * 2);
    assert(analyze(1, 8000, 0.5f, 0.01f).rms < analyze(1, 100, 0.5f, 0.01f).rms);
    assert(analyze(3, 8000, 0.5f, 0.01f).rms > analyze(3, 100, 0.5f, 0.01f).rms);
    const Harmonics stronger = analyze(1, 400, 1, 0.18f);
    const Harmonics lighter = analyze(1, 400, 0.1f, 0.18f);
    assert(hypot(stronger.h2, stronger.h3) > hypot(lighter.h2, lighter.h3) * 2);
    for (unsigned m = 0; m <= TubeModelCount + 1; ++m) {
        for (int d = 0; d <= 100; ++d) {
            VinylDSP *dsp = vinyl_create(48000);
            vinyl_configure(dsp, 1, .5f, .5f, NULL, 0, m, d / 100.f);
            apply_settings(dsp);
            assert(dsp->tube.target_model == (m <= TubeModelCount ? m : 0));
            assert(fabsf(dsp->tube.target_drive - d / 100.f) < 1e-5f);
            vinyl_destroy(dsp);
        }
    }
    for (unsigned m = 4; m <= 5; ++m) {
        double low = analyze(m, 50, .5f, .01f).rms;
        double mid = analyze(m, 1000, .5f, .01f).rms;
        double high = analyze(m, 10000, .5f, .01f).rms;
        printf("Model %u relative to 1 kHz: 50 Hz %+.2f dB, 10 kHz %+.2f dB\n",
               m, 20*log10(low/mid), 20*log10(high/mid));
        if (m == 4) assert(low > mid * 1.15 && high > mid);
        if (m == 5) assert(low < mid * .94 && high < mid * .9);
    }
    assert(analyze(4, 1000, 1, .75f).rms > analyze(5, 1000, 1, .75f).rms * 1.3);
    TubeStage stage = {0};
    tube_initialize(&stage, 48000);
    tube_configure(&stage, 0, 1);
    for (int i = 0; i < 12000; i++) {
        if (i == 200) tube_configure(&stage, 1, 1);
        if (i == 4000) tube_configure(&stage, 4, 0.7f);
        if (i == 5500) tube_configure(&stage, 5, 0.9f);
        if (i == 7000) tube_configure(&stage, 0, 0.9f);
        float sample = 0.25f * (float)sine(i, 400, 48000);
        float right = sample, left = sample;
        tube_process(&stage, &left, &right);
        assert(fabsf(left - right) < 1e-7f && isfinite(left));
        if (i == 200 || i > 8500) assert(left == sample);
    }
    printf("Tube PASS: bypass equality, stereo isolation, drive, tonal contrast and smoothed switching. H2/H3 SET %.3f/%.3f, KT88 %.3f/%.3f, EL84 %.3f/%.3f\n",
           triode.h2, triode.h3, symmetric.h2, symmetric.h3, bright.h2, bright.h3);
}
