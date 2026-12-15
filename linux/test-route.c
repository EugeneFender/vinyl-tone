#include "audio.h"
#include <stdio.h>
#include <unistd.h>
int main(int argc, char **argv) {
    if (argc != 2) return 1;
    Audio *a = audio_open(argv[1]);
    if (!a) return 2;
    for (int n = 0; n < 900; n++) {
        // The harness advances the state with files, independently of emulation speed.
        if (!access("finish", F_OK)) break;
        audio_set(a, !access("wet", F_OK), 2, 1, 0, NULL, 5, .8);
        char names[1024]={0};
        int linked=audio_route(a,!access("auto",F_OK)?"*":!access("single",F_OK)?"MusicBox":"",names,sizeof names);
        printf("linked=%d %s",linked,names);
        float peaks[4];
        audio_peaks(a, peaks);
        printf("state=%d %.4f %.4f %.4f %.4f\n", audio_status(a), peaks[0], peaks[1], peaks[2], peaks[3]);
        fflush(stdout);
        usleep(100000);
    }
    audio_close(a);
    return 0;
}
