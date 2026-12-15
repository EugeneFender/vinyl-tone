#pragma once
#include "audio.h"
// Same five bands as EQPreset in Sources/Equalizer.swift.
constexpr VinylEQBand bell(float hz,float db=0,float q=.71f,int kind=0) {
    return {kind,hz,db,q,true};
}
constexpr VinylEQBand presets[][5]={
    {bell(170,0,.71,1),bell(350,0,1.1),bell(1100,0,.8),bell(3200,0,1.1),bell(4200,0,.71,2)},
    {bell(95,4,.71,1),bell(260,-1.5,1.15),bell(1100,0,.8),bell(3200,0,1.1),bell(9000,.5,.71,2)},
    {bell(110,-1.5,.71,1),bell(310,-2,1.2),bell(1200,1,.9),bell(2800,3.5,1.05),bell(9700,1.5,.71,2)},
    {bell(140,2.5,.71,1),bell(420,1.3,.9),bell(1100,0,.8),bell(3500,-1.5,1.05),bell(7200,-2.5,.71,2)},
    {bell(120,-.5,.71,1),bell(320,-1.2,1.1),bell(1100,0,.8),bell(5500,1.3,1.05),bell(10500,3.5,.71,2)},
    {bell(100,3.2,.71,1),bell(280,-1,1),bell(850,-2.2,.85),bell(3500,1.8,1.1),bell(7000,2.8,.71,2)}
};

// Identify the curve after loading either toolkit's settings.
inline int presetIndex(const VinylEQBand *bands) {
    for (int n=0;n<6;n++) {
        bool match=true;
        for (int i=0;i<5;i++) {
            const auto &a=bands[i], &b=presets[n][i];
            if (a.kind!=b.kind || a.frequency!=b.frequency || a.gain!=b.gain ||
                a.q!=b.q || a.enabled!=b.enabled) {
                match=false;
                break;
            }
        }
        if (match) return n;
    }
    return 6;
}
