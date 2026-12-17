#include "VinylDSP.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
int main(void) {
    int rates[] = {8000,44100,48000,96000,192000,384000};
    double hz[] = {5./9, .75, 1.3};
    for (int i=0;i<6;i++) for(unsigned j=0;j<3;j++) {
        int rate=rates[i];
        VinylDSP *d=vinyl_create(rate);
        vinyl_configure(d,2,1,1,NULL,0,3,.6);
        vinyl_locate(d,j,j,.8,123,31.25,90);
        float pcm[514];
        for(int pos=0;pos<2*rate;) {
            int n=2*rate-pos<257?2*rate-pos:257;
            for(int k=0;k<n;k++){pcm[2*k]=.35f;pcm[2*k+1]=0;}
            vinyl_process_stereo(d,pcm,n);
            for(int k=0;k<2*n;k++)assert(isfinite(pcm[k]) && fabs(pcm[k])<=1);
            pos+=n;
            assert(fabs(remainder(vinyl_turn(d)-(31.25+(double)pos/rate)*hz[j],1))<1e-8);
        }
        // Live controls must not seek or restart the platter between blocks.
        for (unsigned k=0;k<3;k++) {
            double before=vinyl_turn(d);
            vinyl_live_disc(d,k,k,k*.5f);
            vinyl_process_stereo(d,pcm,100);
            assert(fabs(remainder(vinyl_turn(d)-before-100.*hz[k]/rate,1))<1e-8);
        }
        vinyl_destroy(d);
    }
    puts("Groove clock passed: 6 sample rates, 3 speeds, variable blocks and seek");
}
