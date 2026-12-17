#pragma once

#include <stddef.h>
#ifdef __APPLE__
#include <TargetConditionals.h>
#if TARGET_OS_OSX
#define VINYL_MAC_AUDIO 1
#include <CoreAudio/CoreAudio.h>
#endif
#endif
#include <stdbool.h>

typedef struct VinylDSP VinylDSP;

VinylDSP *vinyl_create(double sample_rate);
void vinyl_destroy(VinylDSP *dsp);
// Call on the render queue before processing or after a seek. Mode 0/1/2
// selects 33 1/3, 45 or 78 rpm. The music keeps its original tempo.
void vinyl_locate(VinylDSP *dsp, unsigned mode, unsigned pickup, float wear,
                  unsigned pressing, double elapsed, double duration);
// Thread-safe for live audio. Applied at the next buffer boundary.
void vinyl_live_disc(VinylDSP *dsp, unsigned mode, unsigned pickup, float wear);
double vinyl_turn(const VinylDSP *dsp);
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
typedef struct { float rms, peak; } VinylLevel;
typedef struct { VinylLevel inputLeft, inputRight, outputLeft, outputRight; } VinylMeters;
// One consumer. Each read collects the maximum since the previous read.
VinylMeters vinyl_read_meters(VinylDSP *dsp);
// Interleaved stereo Float32. Process in place on a single audio thread.
void vinyl_process_stereo(VinylDSP *dsp, float *samples, unsigned frames);

#ifdef VINYL_MAC_AUDIO
OSStatus vinyl_register(AudioObjectID device, VinylDSP *dsp, AudioDeviceIOProcID *io_proc);

OSStatus vinyl_io(AudioObjectID device, const AudioTimeStamp *now,
                  const AudioBufferList *input, const AudioTimeStamp *input_time,
                  AudioBufferList *output, const AudioTimeStamp *output_time, void *context);
#endif
