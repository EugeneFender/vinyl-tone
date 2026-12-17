#include "VinylDSP.h"
#include "TubeStage.h"

#include <math.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

_Static_assert(TubeModelCount <= 7, "Tube model must fit bits 16..18");
#define DELAY_LENGTH 4096
#define PI 3.14159265358979323846
#define DEFAULT_Q 0.7071067811865476

typedef struct { double b0, b1, b2, a1, a2; } Coefficients;
typedef struct { double z1, z2; } FilterState;
typedef enum { HIGH_PASS, LOW_PASS, LOW_SHELF, BELL, HIGH_SHELF } FilterKind;

typedef struct {
    float low_cut, high_cut, drive, wow, noise, bass, treble;
} Profile;

static const Profile profiles[] = {
    { 30, 15500, 0.23f, 0.00016f, 0.37f, 1.6f, -0.8f },
    { 52,  9300, 0.43f, 0.00034f, 0.65f, 2.3f, -2.0f },
    {115,  5600, 0.66f, 0.00065f, 1.00f, 0.5f, -3.5f }
};

typedef struct {
    Coefficients filters[VINYL_EQ_BANDS];
    FilterState history[2][VINYL_EQ_BANDS];
    unsigned count;
} Equalizer;

// 30 ten-millisecond energy buckets per channel. Only the audio thread writes history.
enum { MeterBuckets = 30, MeterChannels = 4 };
typedef struct {
    double history[MeterBuckets], sum, energy;
    float peak;
    _Atomic float rms, pending;
} MeterChannel;

struct VinylDSP {
    double rate;
    _Atomic unsigned live_disc;
    unsigned current_disc;
    _Atomic uint64_t revision, settings, bands[VINYL_EQ_BANDS];
    uint64_t applied_revision, applied_settings, applied_bands[VINYL_EQ_BANDS];
    MeterChannel meters[MeterChannels];
    unsigned bucket, frames, bucket_size;
    Coefficients filters[4];
    FilterState history[2][4];
    Equalizer equalizers[2];
    TubeStage tube;
    unsigned active_eq, fade_left, fade_length;
    bool initialized_eq;
    float delay[2][DELAY_LENGTH];
    unsigned cursor;
    uint32_t random;
    float amount, target_amount, noise, target_noise, wow, drive;
    double phase, phase_step, flutter_phase, flutter_step, radius, advance, scar;
    float envelope, click, rumble, smoothing, release, wear;
    float pickup[2], pickup_alpha, separation, damping, scar_pan;
    float temperature, heat_step, dust_decay, rumble_alpha;

};

static float clamp(float value, float lower, float upper) {
    return fminf(upper, fmaxf(lower, value));
}

static uint64_t encode_band(VinylEQBand band) {
    if (!band.enabled || fabsf(band.gain) < 0.05f) return 0;
    return (uint64_t)lroundf(clamp(band.frequency, 20, 20000))
        | (uint64_t)lroundf(clamp(band.gain, -12, 12) * 10 + 120) << 16
        | (uint64_t)lroundf(clamp(band.q, 0.25f, 8) * 100) << 24
        | (uint64_t)(band.kind >= 0 && band.kind <= 2 ? band.kind : 0) << 34;
}

static VinylEQBand decode_band(uint64_t word) {
    return (VinylEQBand){
        .kind = (int)((word >> 34) & 3),
        .frequency = (float)(word & 65535),
        .gain = ((float)((word >> 16) & 255) - 120) / 10,
        .q = (float)((word >> 24) & 1023) / 100,
        .enabled = word != 0
    };
}

void vinyl_configure(VinylDSP *dsp, int profile, float amount, float noise,
                     const VinylEQBand *bands, size_t count, unsigned tube_model, float tube_drive) {
    uint64_t settings = (uint64_t)(profile >= 0 && profile < 3 ? profile : 0)
        | (uint64_t)lroundf(clamp(amount, 0, 1) * 100) << 2
        | (uint64_t)lroundf(clamp(noise, 0, 1) * 100) << 9
        | (uint64_t)(tube_model <= TubeModelCount ? tube_model : 0) << 16
        | (uint64_t)lroundf(clamp(tube_drive, 0, 1) * 100) << 19;

    // Configuration has a single writer on the control queue. The render callback
    // keeps the previous complete snapshot if the writer is in the middle of an update.
    atomic_fetch_add(&dsp->revision, 1);
    atomic_store(&dsp->settings, settings);
    for (size_t i = 0; i < VINYL_EQ_BANDS; i++) {
        atomic_store(&dsp->bands[i], i < count ? encode_band(bands[i]) : 0);
    }
    atomic_fetch_add(&dsp->revision, 1);
}

double vinyl_turn(const VinylDSP *dsp) { return dsp ? dsp->phase : 0; }

void vinyl_locate(VinylDSP *dsp, unsigned mode, unsigned pickup, float wear,
                  unsigned pressing, double elapsed, double duration) {
    if (!dsp) return;
    const double hz = mode == 1 ? .75 : mode == 2 ? 1.3 : 5.0/9.0;
    elapsed = isfinite(elapsed) ? fmax(0, elapsed) : 0;
    dsp->phase_step = hz/dsp->rate;
    dsp->phase = fmod(elapsed, 1/hz)*hz;
    dsp->flutter_step = 4.9/dsp->rate;
    dsp->flutter_phase = fmod(elapsed, 1/4.9)*4.9;
    dsp->advance = isfinite(duration) && duration > 0 ? 1/(duration*dsp->rate) : 0;
    dsp->radius = fmin(1, elapsed*dsp->rate*dsp->advance);
    dsp->wear = isfinite(wear) ? clamp(wear,0,1) : 0;
    uint32_t hash = pressing*2654435761u + 0x65a0ce77u;
    dsp->scar = .08 + .84*(hash & 65535)/65535.;
    dsp->scar_pan = .44f + .52f*(hash >> 16)/65535.f;
    dsp->separation = pickup == 1 ? .049f : pickup == 2 ? .021f : 0;
    dsp->damping = pickup == 1 ? .14f : pickup == 2 ? .045f : 0;
}

VinylDSP *vinyl_create(double rate) {
    if (!isfinite(rate) || rate < 8000 || rate > 384000) return NULL;
    VinylDSP *dsp = calloc(1, sizeof(*dsp));
    if (!dsp) return NULL;
    dsp->rate = rate;
    tube_initialize(&dsp->tube, rate);
    dsp->random = 0x93ad621c;
    dsp->applied_revision = UINT64_MAX;
    dsp->applied_settings = UINT64_MAX;
    dsp->fade_length = (unsigned)(0.018 * rate);
    dsp->smoothing = 1 - expf(-1 / (0.025f * (float)rate));
    dsp->release = expf(-1 / (0.16f * (float)rate));
    dsp->pickup_alpha = 1 - exp(-2*PI*6500/rate);
    dsp->heat_step = 1 - exp(-1/(2.4*rate));
    dsp->dust_decay = exp(-1450/rate);
    dsp->rumble_alpha = 1 - exp(-2*PI*78/rate);
    vinyl_locate(dsp,0,0,.28f,0,0,0);
    atomic_init(&dsp->live_disc, 0);
    atomic_init(&dsp->revision, 0);
    atomic_init(&dsp->settings, 0);
    dsp->bucket_size = (unsigned)lround(rate / 100);
    for (unsigned i = 0; i < MeterChannels; i++) {
        atomic_init(&dsp->meters[i].rms, 0);
        atomic_init(&dsp->meters[i].pending, 0);
    }
    for (unsigned i = 0; i < VINYL_EQ_BANDS; i++) atomic_init(&dsp->bands[i], 0);
    return dsp;
}

void vinyl_destroy(VinylDSP *dsp) { free(dsp); }

static VinylLevel collect(MeterChannel *m) {
    float peak = atomic_exchange_explicit(&m->pending, 0, memory_order_acquire);
    return (VinylLevel){atomic_load_explicit(&m->rms, memory_order_relaxed), peak};
}

VinylMeters vinyl_read_meters(VinylDSP *dsp) {
    MeterChannel *m = dsp->meters;
    return (VinylMeters){collect(m), collect(m+1), collect(m+2), collect(m+3)};
}

static void measure(MeterChannel *m, float value) {
    if (!isfinite(value)) return;
    m->energy += (double)value * value;
    m->peak = fmaxf(m->peak, fabsf(value));
}

static void publish_meters(VinylDSP *dsp) {
    for (unsigned i = 0; i < MeterChannels; i++) {
        MeterChannel *m = &dsp->meters[i];
        m->sum += m->energy - m->history[dsp->bucket];
        m->history[dsp->bucket] = m->energy;
        m->energy = 0;
        float rms = (float)sqrt(fmax(0, m->sum) / (MeterBuckets * dsp->bucket_size));
        atomic_store_explicit(&m->rms, rms, memory_order_relaxed);
        // Only the reader can intervene, and it only clears the pending peak.
        float prior = atomic_load_explicit(&m->pending, memory_order_relaxed);
        float maximum = fmaxf(prior, m->peak);
        if (!atomic_compare_exchange_strong_explicit(&m->pending, &prior, maximum,
                                                     memory_order_release, memory_order_relaxed))
            atomic_store_explicit(&m->pending, m->peak, memory_order_release);
        m->peak = 0;
    }
    dsp->frames = 0;
    dsp->bucket = (dsp->bucket + 1) % MeterBuckets;
}

static Coefficients coefficients(FilterKind kind, double hz, double gain, double q, double rate) {
    double w = 2 * PI * fmin(hz, rate * 0.48) / rate;
    double c = cos(w), sine = sin(w), a = pow(10, gain / 40);
    double alpha = sine / (2 * q);
    double b0, b1, b2, a0, a1, a2;
    switch (kind) {
    case HIGH_PASS:
    case LOW_PASS: {
        double sign = kind == HIGH_PASS ? -1 : 1;
        b0 = (1 - sign * c) / 2;
        b1 = sign * b0 * 2;
        b2 = b0; a0 = 1 + alpha; a1 = -2 * c; a2 = 1 - alpha;
        break;
    }
    case BELL:
        b0 = 1 + alpha * a; b1 = -2 * c; b2 = 1 - alpha * a;
        a0 = 1 + alpha / a; a1 = b1; a2 = 1 - alpha / a;
        break;
    default: {
        double sign = kind == LOW_SHELF ? 1 : -1;
        double plus = a + 1, minus = a - 1, root = 2 * sqrt(a) * alpha;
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

static Coefficients band_coefficients(VinylEQBand band, double rate) {
    FilterKind kind = band.kind == 1 ? LOW_SHELF : band.kind == 2 ? HIGH_SHELF : BELL;
    return coefficients(kind, band.frequency, band.gain, band.q, rate);
}

static void apply_settings(VinylDSP *dsp) {
    if (dsp->fade_left != 0) return;

    uint64_t revision = atomic_load(&dsp->revision);
    if ((revision & 1) || revision == dsp->applied_revision) return;
    uint64_t settings = atomic_load(&dsp->settings);
    uint64_t bands[VINYL_EQ_BANDS];
    for (unsigned i = 0; i < VINYL_EQ_BANDS; i++) bands[i] = atomic_load(&dsp->bands[i]);
    if (revision != atomic_load(&dsp->revision)) return;
    dsp->applied_revision = revision;

    if (settings != dsp->applied_settings) {
        dsp->applied_settings = settings;
        Profile p = profiles[settings & 3];
        float amount = (float)((settings >> 2) & 127) / 100;
        dsp->target_amount = amount;
        dsp->target_noise = (float)((settings >> 9) & 127) / 100 * p.noise;
        dsp->wow = p.wow * (float)dsp->rate;
        dsp->drive = p.drive;
        tube_configure(&dsp->tube, (unsigned)((settings >> 16) & 7),
                       (float)((settings >> 19) & 127) / 100);
        dsp->filters[0] = coefficients(HIGH_PASS, p.low_cut, 0, DEFAULT_Q, dsp->rate);
        dsp->filters[1] = coefficients(LOW_PASS, p.high_cut, 0, DEFAULT_Q, dsp->rate);
        dsp->filters[2] = coefficients(LOW_SHELF, 170, p.bass * amount, DEFAULT_Q, dsp->rate);
        dsp->filters[3] = coefficients(HIGH_SHELF, 4200, p.treble * amount, DEFAULT_Q, dsp->rate);
    }

    if (!dsp->initialized_eq || memcmp(bands, dsp->applied_bands, sizeof(bands)) != 0) {
        unsigned slot = dsp->initialized_eq ? dsp->active_eq ^ 1 : dsp->active_eq;
        Equalizer *equalizer = &dsp->equalizers[slot];
        memset(equalizer, 0, sizeof(*equalizer));
        for (unsigned i = 0; i < VINYL_EQ_BANDS; i++) {
            VinylEQBand band = decode_band(bands[i]);
            if (band.enabled) equalizer->filters[equalizer->count++] = band_coefficients(band, dsp->rate);
        }
        memcpy(dsp->applied_bands, bands, sizeof(bands));
        if (dsp->initialized_eq) dsp->fade_left = dsp->fade_length;
        dsp->initialized_eq = true;
    }
}

static double filter(double sample, Coefficients c, FilterState *state) {
    double output = c.b0 * sample + state->z1;
    state->z1 = c.b1 * sample - c.a1 * output + state->z2;
    state->z2 = c.b2 * sample - c.a2 * output;
    return output;
}

static double equalize(Equalizer *eq, double sample, unsigned channel) {
    for (unsigned i = 0; i < eq->count; i++) sample = filter(sample, eq->filters[i], &eq->history[channel][i]);
    return sample;
}

void vinyl_eq_response(const VinylEQBand *bands, size_t count, double sample_rate,
                       const double *frequencies, float *decibels, size_t points) {
    Coefficients filters[VINYL_EQ_BANDS];
    unsigned length = 0;
    for (size_t i = 0; i < count && i < VINYL_EQ_BANDS; i++) {
        VinylEQBand band = decode_band(encode_band(bands[i]));
        if (band.enabled) filters[length++] = band_coefficients(band, sample_rate);
    }
    for (size_t i = 0; i < points; i++) {
        double w = 2 * PI * fmin(frequencies[i], sample_rate * 0.499) / sample_rate;
        double c1 = cos(w), c2 = cos(2 * w), s1 = sin(w), s2 = sin(2 * w);
        double gain = 0;
        for (unsigned j = 0; j < length; j++) {
            Coefficients c = filters[j];
            double num = hypot(c.b0 + c.b1 * c1 + c.b2 * c2, c.b1 * s1 + c.b2 * s2);
            double den = hypot(1 + c.a1 * c1 + c.a2 * c2, c.a1 * s1 + c.a2 * s2);
            gain += 20 * log10(fmax(1e-10, num) / fmax(1e-10, den));
        }
        decibels[i] = (float)gain;
    }
}

static float random_sample(VinylDSP *dsp) {
    uint32_t x = dsp->random;
    x ^= x << 13; x ^= x >> 17; x ^= x << 5;
    dsp->random = x;
    return (float)(x >> 8) / 8388608.f - 1;
}

// Continuous slope at the turning points avoids the abrupt pitch reversals of a triangle.
static float eccentricity(double phase) {
    float x = 1 - fabsf(4 * (float)phase - 2);
    return x * (1.5f - 0.5f*x*x);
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
    for (unsigned i = 2; i < 4; i++) sample = (float)filter(sample, dsp->filters[i], &dsp->history[ch][i]);
    double output = equalize(&dsp->equalizers[dsp->active_eq], sample, ch);
    if (dsp->fade_left) {
        double next = equalize(&dsp->equalizers[dsp->active_eq ^ 1], sample, ch);
        float mix = 1 - (float)dsp->fade_left / dsp->fade_length;
        output += (next - output) * mix;
    }
    output /= 1 + dsp->drive * dsp->amount * fabs(output);
    return (float)(output + grit);
}

typedef struct {
    float *samples;
    unsigned stride;
    unsigned count;
} Channel;

void vinyl_live_disc(VinylDSP *dsp, unsigned mode, unsigned pickup, float wear) {
    if (!dsp || mode > 2 || pickup > 2 || !isfinite(wear)) return;
    unsigned percent = (unsigned)lroundf(clamp(wear,0,1)*100);
    atomic_store(&dsp->live_disc, 1u | mode<<1 | pickup<<3 | percent<<5);
}

static void process(VinylDSP *dsp, Channel in_l, Channel in_r, Channel out_l, Channel out_r) {
    apply_settings(dsp);
    unsigned live = atomic_load(&dsp->live_disc);
    if (live && live != dsp->current_disc) {
        double phase = dsp->phase, flutter = dsp->flutter_phase;
        vinyl_locate(dsp, (live>>1)&3, (live>>3)&3, (live>>5)*.01f, 0, 0, 0);
        dsp->phase = phase;
        dsp->flutter_phase = flutter;
        dsp->current_disc = live;
    }
    float dust_rate = (2 + 32*dsp->wear) / (float)dsp->rate;
    for (unsigned i = 0; i < out_l.count; i++) {
        float l = i < in_l.count ? in_l.samples[i * in_l.stride] : 0;
        float r = i < in_r.count ? in_r.samples[i * in_r.stride] : 0;
        if (!isfinite(l)) l = 0;
        if (!isfinite(r)) r = 0;
        float input_peak = fmaxf(fabsf(l), fabsf(r));
        measure(&dsp->meters[0], l);
        measure(&dsp->meters[1], r);
        dsp->envelope = fmaxf(input_peak, dsp->envelope * dsp->release);
        dsp->amount += dsp->smoothing * (dsp->target_amount - dsp->amount);
        dsp->noise += dsp->smoothing * (dsp->target_noise - dsp->noise);
        float delay = dsp->amount * dsp->wow *
            (1.23f + eccentricity(dsp->phase) + 0.22f * eccentricity(dsp->flutter_phase));
        double next = dsp->phase + dsp->phase_step;
        bool scar = dsp->phase < dsp->scar && next >= dsp->scar;
        dsp->phase = next >= 1 ? next - 1 : next;
        dsp->flutter_phase += dsp->flutter_step;
        if (dsp->flutter_phase >= 1) dsp->flutter_phase -= 1;
        float white = random_sample(dsp);
        if (white > 1 - dust_rate) dsp->click += random_sample(dsp) * .17f * dsp->wear;
        if (scar) dsp->click += .12f * dsp->wear;
        dsp->click *= dsp->dust_decay;
        dsp->rumble += dsp->rumble_alpha * (white - dsp->rumble);
        // The same angular velocity yields less groove travel at the inner edge.
        float inner = (float)(dsp->radius*dsp->radius) * dsp->wear;
        dsp->radius = fmin(1,dsp->radius+dsp->advance);
        const float bleed = (r-l) * dsp->separation*dsp->amount;
        l += bleed; r -= bleed;
        dsp->pickup[0] += dsp->pickup_alpha*(l-dsp->pickup[0]);
        dsp->pickup[1] += dsp->pickup_alpha*(r-dsp->pickup[1]);
        const float loss = (dsp->damping + .23f*inner) * dsp->amount;
        l += loss*(dsp->pickup[0]-l);
        r += loss*(dsp->pickup[1]-r);
        float grit = dsp->noise * fminf(1, dsp->envelope * 7);
        l = render(dsp, l, 0, delay, grit * (0.010f * white + 0.016f * dsp->rumble + dsp->click));
        r = render(dsp, r, 1, delay, grit * (0.009f * white + 0.020f * dsp->rumble + dsp->scar_pan * dsp->click));
        float coldL = l, coldR = r;
        dsp->temperature += dsp->heat_step * ((dsp->tube.target_model ? 1.f : 0.f) - dsp->temperature);
        tube_process(&dsp->tube, &l, &r);
        // Only the tube contribution warms up. No fade of the dry music.
        float cold = .12f*(1 - dsp->temperature);
        l += cold*(coldL-l);
        r += cold*(coldR-r);
        // Expose overs before the final safety clamp hides them.
        measure(&dsp->meters[2], l);
        measure(&dsp->meters[3], r);
        if (++dsp->frames == dsp->bucket_size) publish_meters(dsp);
        l = clamp(l, -1, 1);
        r = clamp(r, -1, 1);
        out_l.samples[i * out_l.stride] = out_r.count ? l : 0.5f * (l + r);
        if (i < out_r.count) out_r.samples[i * out_r.stride] = r;
        dsp->cursor = (dsp->cursor + 1) & (DELAY_LENGTH - 1);
        if (dsp->fade_left && --dsp->fade_left == 0) dsp->active_eq ^= 1;
    }
}

void vinyl_process_stereo(VinylDSP *dsp, float *samples, unsigned frames) {
    if (!dsp || !samples || !frames) return;
    Channel left = {samples, 2, frames}, right = {samples + 1, 2, frames};
    process(dsp, left, right, left, right);
}

#ifdef VINYL_MAC_AUDIO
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
    process(dsp, in_l, in_r, out_l, out_r);
    return noErr;
}

OSStatus vinyl_register(AudioObjectID device, VinylDSP *dsp, AudioDeviceIOProcID *io_proc) {
    return AudioDeviceCreateIOProcID(device, vinyl_io, dsp, io_proc);
}
#endif
