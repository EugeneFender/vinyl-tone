#include "visual.h"
#include <cassert>
#include <iostream>
#include <set>
#include <thread>
#include <filesystem>
#include <fstream>
#include <unistd.h>

int main(int argc,char **argv){
    Visual v;
    auto render=[&](View view,const std::string &name){
        int w=view==View::Room?1120:510,h=view==View::Room?650:view==View::Amp?170:370;
        auto im=cairo_image_surface_create(CAIRO_FORMAT_ARGB32,w,h);
        auto c=cairo_create(im);
        v.draw(c,view,w,h);
        assert(cairo_status(c)==CAIRO_STATUS_SUCCESS);
        cairo_destroy(c);
        cairo_surface_flush(im);
        uint64_t hash=5381;
        auto p=cairo_image_surface_get_data(im);
        for(int i=0;i<w*h*4;i+=13)hash=hash*33+p[i];
        if(argc>1 && !name.empty())cairo_surface_write_to_png(im,(std::string(argv[1])+"/"+name+".png").c_str());
        cairo_surface_destroy(im);
        return hash;
    };
    for(int m=0;m<5;m++){
        v.model=m;v.heat=0;
        auto cold=render(View::Amp,"");
        for(int i=0;i<90;i++)v.tick(1./30,true,true,true,.4);
        assert(cold!=render(View::Amp,m==3?"meter":""));
    }
    namespace fs=std::filesystem;
    auto icon=fs::canonical(std::string(ASSET_ROOT)+"/../docs/assets/icon.png");
    auto tmp=fs::temp_directory_path()/("vt-art-"+std::to_string(getpid()));
    if(!fs::create_directory(tmp))return 1;
    auto expectArt=[&](const fs::path &file){
        v.artwork("",file.string());
        for(int i=0;i<200 && !v.art;i++){
            v.pollArt();
            std::this_thread::sleep_for(std::chrono::milliseconds(10));
        }
        assert(v.art);
    };
    std::ifstream data(icon,std::ios::binary);
    std::string png((std::istreambuf_iterator<char>(data)),{});
    auto bytes=[](size_t n,int bits){
        std::string s;
        for(int j=3;j>=0;j--)s.push_back((n>>(bits*j))&((1<<bits)-1));
        return s;
    };
    std::string pic=std::string("\0image/png\0\3\0",13)+png;
    std::string frame="APIC"+bytes(pic.size(),8)+std::string(2,0)+pic;
    std::ofstream(tmp/"id3.mp3",std::ios::binary)<<"ID3\3"<<std::string(2,0)<<bytes(frame.size(),7)<<frame;
    expectArt(tmp/"id3.mp3");
    std::string block=bytes(3,8)+bytes(9,8)+"image/png"+std::string(20,0)+bytes(png.size(),8)+png;
    std::ofstream(tmp/"track.flac",std::ios::binary)<<"fLaC"<<bytes(0x86000000u+block.size(),8)<<block;
    expectArt(tmp/"track.flac");
    fs::copy_file(icon,tmp/"cover.png");
    expectArt(tmp/"other.wav");
    fs::remove_all(tmp);
    v.artwork("file://"+icon.string());
    for(int i=0;i<200 && !v.art;i++){v.pollArt();std::this_thread::sleep_for(std::chrono::milliseconds(10));}
    assert(v.art);
    std::set<uint64_t> discs;
    for(int d=0;d<17;d++){v.disc=d;discs.insert(render(View::Deck,""));}
    assert(discs.size()==17);
    for(int s=0;s<5;s++){
        v.skin=s;v.model=s;v.disc=7+s;
        if(s==2)v.orbit(110,8);
        if(s==4){v.artwork("");v.orbit(-125,15);}
        if(argc>1 || s==0)render(View::Room,"room"+std::to_string(s));
    }
    assert(!v.art);
    std::cout<<"17 pressings, cover, tube warmup and room passed\n";
}
