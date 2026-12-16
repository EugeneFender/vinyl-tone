#pragma once
#ifdef __cplusplus
extern "C" {
#endif
#include "VinylDSP.h"

typedef struct Audio Audio;
Audio *audio_open(const char *target);
void audio_close(Audio *audio);
double audio_turn(Audio *audio);
void audio_disc(Audio *audio,int rpm,int pickup,int wear);
void audio_set(Audio *audio, bool enabled, int profile, float color, float noise,
               const VinylEQBand *bands, unsigned tube, float drive);
int audio_status(Audio *audio);  // -1 disconnected, 0 connecting, 1 ready, 2 playing
int audio_route(Audio *a,const char *source,char *names,int size);
void audio_peaks(Audio *audio, float peaks[4]);

#ifdef __cplusplus
}
#endif
