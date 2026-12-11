#pragma once

#include <CoreAudio/CoreAudio.h>
#include <stdbool.h>

typedef struct VinylDSP VinylDSP;

VinylDSP *vinyl_create(double sample_rate);
void vinyl_destroy(VinylDSP *dsp);
#define VINYL_EQ_BANDS 5

typedef struct {
    int kind;
    float frequency, gain, q;
    bool enabled;
} VinylEQBand;

void vinyl_configure(VinylDSP *dsp, int profile, float amount, float noise,
                     const VinylEQBand *bands, size_t count, unsigned tube_model, float tube_drive);
void vinyl_eq_response(const VinylEQBand *bands, size_t count, double sample_rate,
                       const double *frequencies, float *decibels, size_t points);
float vinyl_level(const VinylDSP *dsp);
OSStatus vinyl_register(AudioObjectID device, VinylDSP *dsp, AudioDeviceIOProcID *io_proc);

OSStatus vinyl_io(AudioObjectID device, const AudioTimeStamp *now,
                  const AudioBufferList *input, const AudioTimeStamp *input_time,
                  AudioBufferList *output, const AudioTimeStamp *output_time, void *context);
