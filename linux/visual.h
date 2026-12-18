#pragma once
#include <cairo.h>
#include <future>
#include <memory>
#include <string>

using Image=std::shared_ptr<cairo_surface_t>;
inline constexpr const char *skinNames[]={"skinStudio","skinGraphite","skinPorcelain","skinChrome","skinWalnut"};
inline constexpr const char *discNames[]={"discBlack","discOxblood","discAmber","discJade","discCobalt","discPearl","discOrchid","discLagoon","discGlitter","discSplatter","discMarble","discEclipse","discSplit","discPicture","discSmoke","discBone","discClear"};
struct Finish {
    const char *background,*panel,*button,*accent,*ink;
    unsigned trim,edge,sky,sun,land,desk;
};
inline constexpr Finish finishes[]={
    {"#171a23","#232734","#343949","#ffad60","#211923",0xffb45d,0xf26843,0xeb7862,0xffda79,0x665073,0x33656b},
    {"#111b23","#1d2b38","#2b4050","#77e6cb","#122132",0x7be7ca,0x417784,0x254466,0xabe9d2,0x18314d,0x305864},
    {"#f5ebd7","#fff8e8","#f0e2ca","#b53d29","#ffffff",0xfa734b,0xffe6bd,0x86ceca,0xffeead,0x578d94,0xef9d69},
    {"#171b34","#252b4b","#3d456c","#adceff","#11172c",0x92e1ff,0xb1bde2,0x8566af,0xff9aa4,0x514881,0x3e4977},
    {"#261f21","#3b2c2a","#554039","#ffca73","#251b21",0xffca73,0xb55235,0xf2a458,0xffe3a3,0x9c4840,0x874332}
};
enum class View {Deck, Amp, Thumbnail, Room};
struct Visual {
    double brush=-1, exchange=1;
    bool flip=false,empty=false;
    int size=12;
    int rpm=0,pickup=1,wear=28;
    int skin=0,disc=0,model=0;
    double angle=0,arm=0,heat=0,level=0,time=0,yaw=-.12,elevation=.55,zoom=1;
    Image art;
    void artwork(const std::string &url,const std::string &file="");
    bool pollArt();
    bool tick(double dt,bool playing,bool power,bool tubes,double peak);
    void draw(cairo_t*,View,double width,double height);
    void orbit(double dx,double dy);
    void scale(double delta);
private:
    std::string request,loading;
    std::future<Image> pending;
    Image record;
    int previous=-1,oldSkin=-1;
    void vinyl(cairo_t*);
    void deck(cairo_t*,bool raised);
    void amplifier(cairo_t*);
    void room(cairo_t*,double,double);
};
