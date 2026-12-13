#include "TubeStage.h"

#include <math.h>
#include <string.h>

#define TAU 6.28318530717958647692f

static float one_pole(float hz, float rate) { return 1 - expf(-TAU * hz / rate); }
static float envelope_coefficient(float seconds, float rate) { return 1 - expf(-1 / (seconds * rate)); }

static float saturate(float input) {
    return input / sqrtf(1 + input * input);
}

static TubeFlavor flavor(float rate, float drive_min, float drive_range, float bias, float sag,
                         float attack, float release, float bass_hz, float bass_db,
                         float presence_hz, float presence_db) {
    float square = 1 + bias * bias;
    return (TubeFlavor){
        .drive_min = drive_min, .drive_range = drive_range, .bias = bias,
        .nominal_slope = square * sqrtf(square), .nominal_zero = saturate(bias),
        .sag_amount = sag, .attack = envelope_coefficient(attack, rate),
        .release = envelope_coefficient(release, rate),
        .bass_coefficient = one_pole(bass_hz, rate), .bass_gain = powf(10, bass_db / 20) - 1,
        .presence_coefficient = one_pole(presence_hz, rate), .presence_gain = powf(10, presence_db / 20) - 1
    };
}

void tube_initialize(TubeStage *tube, double rate) {
    float sr = (float)rate;
    /* SET, high-headroom push-pull, and cathode-biased EL84 voicings. */
    tube->flavors[0] = flavor(sr, 0.52f, 1.80f, 0.50f, 0.080f, .027f, .160f, 140, 0.9f, 5500, -1.35f);
    tube->flavors[1] = flavor(sr, 0.28f, 1.00f, 0.035f, 0.045f, .013f, .095f, 65, -0.35f, 9000, -0.40f);
    tube->flavors[2] = flavor(sr, 0.78f, 2.55f, 0.16f, 0.32f, .009f, .230f, 155, -1.55f, 2450, 1.75f);
    // Reserve preserves transients. Velvet compresses early with asymmetric clipping.
    tube->flavors[3] = flavor(sr, 0.21f, 0.86f, 0.06f, 0.025f, .038f, .115f, 115, 2.0f, 6500, 0.60f);
    tube->flavors[4] = flavor(sr, 0.66f, 2.10f, 0.34f, 0.38f, .005f, .285f, 185, -1.2f, 3150, -2.40f);
    tube->dc_coefficient = one_pole(6, sr);
    tube->smoothing = envelope_coefficient(0.020f, sr);
    tube->fade_length = (unsigned)(0.030 * rate);
}

void tube_configure(TubeStage *tube, unsigned model, float drive) {
    tube->target_model = model <= TubeModelCount ? model : 0;
    tube->target_drive = fminf(1, fmaxf(0, drive));
    if (!tube->configured) {
        tube->paths[0].model = tube->target_model;
        tube->drive = tube->target_drive;
        tube->configured = true;
    }
}

static float residual(const TubeFlavor *model, float sample, float drive, float compensation) {
    return (saturate(model->bias + drive * sample) - model->nominal_zero) * compensation - sample;
}

static float tube_channel(TubeChannel *channel, const TubeFlavor *model, float dry,
                          float drive, float compensation, float supply, float dc_coefficient) {
    /* Interpolate and shape at 2×, then filter the nonlinear residual before
       decimating. The linear path does not inherit the decimator's delay. */
    float midpoint = 0.5f * (dry + channel->previous_input);
    channel->previous_input = dry;
    float *history = channel->residual;
    for (int i = 6; i >= 2; i--) history[i] = history[i - 2];
    history[1] = residual(model, midpoint, drive, compensation);
    history[0] = residual(model, dry, drive, compensation);
    float shaped = dry - 0.0456359f * (history[0] + history[6])
        + 0.283829f * (history[2] + history[4]) + 0.523614f * history[3];

    channel->dc += dc_coefficient * (shaped - channel->dc);
    shaped -= channel->dc;
    channel->bass += model->bass_coefficient * (shaped - channel->bass);
    channel->presence += model->presence_coefficient * (shaped - channel->presence);
    return supply * (shaped + model->bass_gain * channel->bass
                      + model->presence_gain * (shaped - channel->presence));
}

static void process_path(TubeStage *tube, TubePath *path, float *left, float *right) {
    if (!path->model) return;
    const TubeFlavor *model = &tube->flavors[path->model - 1];
    float input_left = fminf(16, fmaxf(-16, *left));
    float input_right = fminf(16, fmaxf(-16, *right));
    float peak = fminf(2, fmaxf(fabsf(input_left), fabsf(input_right)));
    float speed = peak > path->envelope ? model->attack : model->release;
    path->envelope += speed * (peak - path->envelope);
    float supply = 1 / (1 + model->sag_amount * tube->drive * path->envelope);
    float drive = (model->drive_min + model->drive_range * tube->drive) * supply;
    float compensation = model->nominal_slope / drive;
    *left = tube_channel(&path->channels[0], model, input_left, drive, compensation, supply, tube->dc_coefficient);
    *right = tube_channel(&path->channels[1], model, input_right, drive, compensation, supply, tube->dc_coefficient);
}

void tube_process(TubeStage *tube, float *left, float *right) {
    TubePath *current = &tube->paths[tube->active_path];
    TubePath *next = &tube->paths[tube->active_path ^ 1];
    if (!tube->fade_left && current->model != tube->target_model) {
        memset(next, 0, sizeof(*next));
        next->model = tube->target_model;
        tube->fade_left = tube->fade_length;
    }
    if (!current->model && !tube->fade_left) return;
    tube->drive += tube->smoothing * (tube->target_drive - tube->drive);

    if (!tube->fade_left) {
        process_path(tube, current, left, right);
        return;
    }

    float next_left = *left, next_right = *right;
    process_path(tube, current, left, right);
    process_path(tube, next, &next_left, &next_right);
    float mix = 1 - (float)tube->fade_left / tube->fade_length;
    *left += (next_left - *left) * mix;
    *right += (next_right - *right) * mix;
    if (--tube->fade_left == 0) tube->active_path ^= 1;
}
