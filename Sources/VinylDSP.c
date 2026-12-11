#include "VinylDSP.h"

#include <math.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define DELAY_LENGTH 4096
#define PI 3.14159265358979323846f

typedef struct { float b0, b1, b2, a1, a2; } Coefficients;
typedef struct { float z1, z2; } FilterState;
typedef enum { HIGH_PASS, LOW_PASS, LOW_SHELF, BELL, HIGH_SHELF } FilterKind;

typedef struct {
    float low_cut, high_cut, drive, wow, noise, bass, treble;
} Profile;

static const Profile profiles[] = {
    { 30, 15500, 0.23f, 0.00016f, 0.37f, 1.6f, -0.8f },
    { 52,  9300, 0.43f, 0.00034f, 0.65f, 2.3f, -2.0f },
    {115,  5600, 0.66f, 0.00065f, 1.00f, 0.5f, -3.5f }
};

struct VinylDSP {
    double rate;
    _Atomic uint64_t settings;
    uint64_t applied;
    _Atomic float level;
    Coefficients filters[5];
    FilterState history[2][5];
    float delay[2][DELAY_LENGTH];
    unsigned cursor;
    uint32_t random;
    float amount, target_amount, noise, target_noise, wow, drive;
    float phase, flutter_phase, envelope, click, rumble, meter, smoothing, release;
    float phase_step, flutter_step;
};

static unsigned encode(float value, float scale, float offset) {
    return (unsigned)lroundf(value * scale + offset);
}

void vinyl_configure(VinylDSP *dsp, int profile, float amount, float noise,
                     float low, float mid, float high) {
    uint64_t settings = (uint64_t)(profile >= 0 && profile < 3 ? profile : 0)
        | (uint64_t)encode(amount, 100, 0) << 2
        | (uint64_t)encode(noise, 100, 0) << 9
        | (uint64_t)encode(low, 10, 120) << 16
        | (uint64_t)encode(mid, 10, 120) << 24
        | (uint64_t)encode(high, 10, 120) << 32;
    atomic_store_explicit(&dsp->settings, settings, memory_order_relaxed);
}

VinylDSP *vinyl_create(double rate) {
    if (rate < 8000 || rate > 384000) return NULL;
    VinylDSP *dsp = calloc(1, sizeof(*dsp));
    if (!dsp) return NULL;
    dsp->rate = rate;
    dsp->random = 0x93ad621c;
    dsp->applied = UINT64_MAX;
    dsp->smoothing = 1 - expf(-1 / (0.025f * (float)rate));
    dsp->release = expf(-1 / (0.16f * (float)rate));
    dsp->phase_step = 0.47f / (float)rate;
    dsp->flutter_step = 4.9f / (float)rate;
    atomic_init(&dsp->settings, 0);
    atomic_init(&dsp->level, 0);
    vinyl_configure(dsp, 0, 0, 0, 0, 0, 0);
    return dsp;
}

void vinyl_destroy(VinylDSP *dsp) { free(dsp); }

float vinyl_level(const VinylDSP *dsp) {
    return atomic_load_explicit(&dsp->level, memory_order_relaxed);
}

static Coefficients coefficients(FilterKind kind, float hz, float gain, float rate) {
    float w = 2 * PI * fminf(hz, rate * 0.44f) / rate;
    float c = cosf(w), s = sinf(w), a = powf(10, gain / 40);
    float alpha = s / 1.41421356f;
    float b0, b1, b2, a0, a1, a2;
    switch (kind) {
    case HIGH_PASS:
    case LOW_PASS: {
        float sign = kind == HIGH_PASS ? -1 : 1;
        b0 = (1 - sign * c) / 2;
        b1 = sign * b0 * 2;
        b2 = b0; a0 = 1 + alpha; a1 = -2 * c; a2 = 1 - alpha;
        break;
    }
    case BELL:
        alpha = s / 1.6f;
        b0 = 1 + alpha * a; b1 = -2 * c; b2 = 1 - alpha * a;
        a0 = 1 + alpha / a; a1 = b1; a2 = 1 - alpha / a;
        break;
    default: {
        float sign = kind == LOW_SHELF ? 1 : -1;
        float plus = a + 1, minus = a - 1, root = 2 * sqrtf(a) * alpha;
        b0 = a * (plus - sign * minus * c + root);
        b1 = 2 * sign * a * (minus - sign * plus * c);
        b2 = a * (plus - sign * minus * c - root);
        a0 = plus + sign * minus * c + root;
        a1 = -2 * sign * (minus + sign * plus * c);
        a2 = plus + sign * minus * c - root;
        break;
    }
    }
    return (Coefficients){b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0};
}

static void apply_settings(VinylDSP *dsp) {
    uint64_t settings = atomic_load_explicit(&dsp->settings, memory_order_relaxed);
    if (settings == dsp->applied) return;
    dsp->applied = settings;
    Profile p = profiles[settings & 3];
    float amount = (float)((settings >> 2) & 127) / 100;
    float low = ((float)((settings >> 16) & 255) - 120) / 10;
    float mid = ((float)((settings >> 24) & 255) - 120) / 10;
    float high = ((float)((settings >> 32) & 255) - 120) / 10;
    dsp->target_amount = amount;
    dsp->target_noise = (float)((settings >> 9) & 127) / 100 * p.noise;
    dsp->wow = p.wow * (float)dsp->rate;
    dsp->drive = p.drive;
    float rate = (float)dsp->rate;
    dsp->filters[0] = coefficients(HIGH_PASS, p.low_cut, 0, rate);
    dsp->filters[1] = coefficients(LOW_PASS, p.high_cut, 0, rate);
    dsp->filters[2] = coefficients(LOW_SHELF, 170, low + p.bass * amount, rate);
    dsp->filters[3] = coefficients(BELL, 1100, mid, rate);
    dsp->filters[4] = coefficients(HIGH_SHELF, 4200, high + p.treble * amount, rate);
}

static float filter(float sample, Coefficients c, FilterState *state) {
    float output = c.b0 * sample + state->z1;
    state->z1 = c.b1 * sample - c.a1 * output + state->z2;
    state->z2 = c.b2 * sample - c.a2 * output;
    return output;
}

static float random_sample(VinylDSP *dsp) {
    uint32_t x = dsp->random;
    x ^= x << 13; x ^= x >> 17; x ^= x << 5;
    dsp->random = x;
    return (float)(x >> 8) / 8388608.f - 1;
}

static float triangle(float phase) {
    return 1 - fabsf(4 * phase - 2);
}

static float render(VinylDSP *dsp, float input, unsigned ch, float delay, float grit) {
    dsp->delay[ch][dsp->cursor] = input;
    unsigned whole = (unsigned)delay;
    unsigned i = (dsp->cursor - whole) & (DELAY_LENGTH - 1);
    float now = dsp->delay[ch][i];
    float previous = dsp->delay[ch][(i - 1) & (DELAY_LENGTH - 1)];
    float sample = now + (delay - (float)whole) * (previous - now);
    float colored = filter(sample, dsp->filters[0], &dsp->history[ch][0]);
    colored = filter(colored, dsp->filters[1], &dsp->history[ch][1]);
    sample += dsp->amount * (colored - sample);
    for (int i = 2; i < 5; i++) sample = filter(sample, dsp->filters[i], &dsp->history[ch][i]);
    sample /= 1 + dsp->drive * dsp->amount * fabsf(sample);
    return fminf(1, fmaxf(-1, sample + grit));
}

typedef struct {
    float *samples;
    unsigned stride;
    unsigned count;
} Channel;

static Channel channel(const AudioBufferList *list, unsigned index) {
    for (unsigned i = 0; i < list->mNumberBuffers; i++) {
        AudioBuffer buffer = list->mBuffers[i];
        if (index < buffer.mNumberChannels && buffer.mData) {
            unsigned frames = buffer.mDataByteSize / sizeof(float) / buffer.mNumberChannels;
            if (frames) return (Channel){(float *)buffer.mData + index, buffer.mNumberChannels, frames};
        }
        if (index < buffer.mNumberChannels) break;
        index -= buffer.mNumberChannels;
    }
    return (Channel){0};
}

OSStatus vinyl_io(AudioObjectID device, const AudioTimeStamp *now,
                  const AudioBufferList *input, const AudioTimeStamp *input_time,
                  AudioBufferList *output, const AudioTimeStamp *output_time, void *context) {
    (void)device; (void)now; (void)input_time; (void)output_time;
    VinylDSP *dsp = context;
    for (unsigned i = 0; i < output->mNumberBuffers; i++) {
        AudioBuffer buffer = output->mBuffers[i];
        if (buffer.mData) memset(buffer.mData, 0, buffer.mDataByteSize);
    }
    Channel out_l = channel(output, 0), out_r = channel(output, 1);
    if (!out_l.count) return noErr;

    // The HAL appends the stereo subtap after the physical subdevice inputs.
    unsigned channels = 0;
    for (unsigned i = 0; i < input->mNumberBuffers; i++) channels += input->mBuffers[i].mNumberChannels;
    Channel in_l = channel(input, channels > 1 ? channels - 2 : 0);
    Channel in_r = channels > 1 ? channel(input, channels - 1) : in_l;
    apply_settings(dsp);
    float peak = 0;
    float meter = dsp->meter;
    float click_decay = 1 - 85 / (float)dsp->rate;
    for (unsigned i = 0; i < out_l.count; i++) {
        float l = i < in_l.count ? in_l.samples[i * in_l.stride] : 0;
        float r = i < in_r.count ? in_r.samples[i * in_r.stride] : 0;
        if (!isfinite(l)) l = 0;
        if (!isfinite(r)) r = 0;
        float input_peak = fmaxf(fabsf(l), fabsf(r));
        peak = fmaxf(peak, input_peak);
        dsp->envelope = fmaxf(input_peak, dsp->envelope * dsp->release);
        dsp->amount += dsp->smoothing * (dsp->target_amount - dsp->amount);
        dsp->noise += dsp->smoothing * (dsp->target_noise - dsp->noise);
        float delay = dsp->amount * dsp->wow *
            (1.23f + triangle(dsp->phase) + 0.22f * triangle(dsp->flutter_phase));
        dsp->phase += dsp->phase_step;
        dsp->flutter_phase += dsp->flutter_step;
        if (dsp->phase >= 1) dsp->phase -= 1;
        if (dsp->flutter_phase >= 1) dsp->flutter_phase -= 1;
        float white = random_sample(dsp);
        if (white > 1 - 34 / (float)dsp->rate) dsp->click += random_sample(dsp) * 0.14f;
        dsp->click *= click_decay;
        dsp->rumble += 0.062f * (white - dsp->rumble);
        float grit = dsp->noise * fminf(1, dsp->envelope * 7);
        l = render(dsp, l, 0, delay, grit * (0.010f * white + 0.016f * dsp->rumble + dsp->click));
        r = render(dsp, r, 1, delay, grit * (0.009f * white + 0.020f * dsp->rumble + 0.68f * dsp->click));
        out_l.samples[i * out_l.stride] = out_r.count ? l : 0.5f * (l + r);
        if (i < out_r.count) out_r.samples[i * out_r.stride] = r;
        dsp->cursor = (dsp->cursor + 1) & (DELAY_LENGTH - 1);
    }
    meter = fmaxf(peak, meter * powf(dsp->release, (float)out_l.count));
    dsp->meter = meter;
    atomic_store_explicit(&dsp->level, meter, memory_order_relaxed);
    return noErr;
}

OSStatus vinyl_register(AudioObjectID device, VinylDSP *dsp, AudioDeviceIOProcID *io_proc) {
    return AudioDeviceCreateIOProcID(device, vinyl_io, dsp, io_proc);
}
