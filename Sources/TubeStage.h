#pragma once

#include <stdbool.h>

enum { TubeModelCount = 5 };

typedef struct {
    float drive_min, drive_range, bias, nominal_slope, nominal_zero;
    float sag_amount, attack, release;
    float bass_coefficient, bass_gain, presence_coefficient, presence_gain;
} TubeFlavor;

typedef struct {
    float previous_input, residual[7], dc, bass, presence;
} TubeChannel;

typedef struct {
    unsigned model;
    float envelope;
    TubeChannel channels[2];
} TubePath;

typedef struct {
    TubeFlavor flavors[TubeModelCount];
    TubePath paths[2];
    unsigned active_path, target_model, fade_left, fade_length;
    float dc_coefficient, smoothing, drive, target_drive;
    bool configured;
} TubeStage;

void tube_initialize(TubeStage *tube, double rate);
void tube_configure(TubeStage *tube, unsigned model, float drive);
void tube_process(TubeStage *tube, float *left, float *right);
