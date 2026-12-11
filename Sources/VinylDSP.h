#pragma once

#include <CoreAudio/CoreAudio.h>

typedef struct VinylDSP VinylDSP;

VinylDSP *vinyl_create(double sample_rate);
void vinyl_destroy(VinylDSP *dsp);
void vinyl_configure(VinylDSP *dsp, int profile, float amount, float noise,
                     float low, float mid, float high);
float vinyl_level(const VinylDSP *dsp);
OSStatus vinyl_register(AudioObjectID device, VinylDSP *dsp, AudioDeviceIOProcID *io_proc);

OSStatus vinyl_io(AudioObjectID device, const AudioTimeStamp *now,
                  const AudioBufferList *input, const AudioTimeStamp *input_time,
                  AudioBufferList *output, const AudioTimeStamp *output_time, void *context);
