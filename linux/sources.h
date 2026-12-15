#pragma once
#include "audio.h"
#include <chrono>
#include <sstream>
#include <string>
#include <vector>

struct Sources {
    std::vector<std::string> apps;
    std::string selected="*";
    std::chrono::steady_clock::time_point next{};
    int linked=0;
    bool enabled=false;
    bool update(Audio *audio,bool on,const std::string &choice,bool checking){
        auto now=std::chrono::steady_clock::now();
        if(now<next && choice==selected && enabled==on)return false;
        next=now+std::chrono::milliseconds(250);
        selected=choice;
        enabled=on;
        char names[8192]={};
        linked=audio_route(audio,on && !checking?selected.c_str():"",names,sizeof names);
        std::istringstream input(names);
        std::vector<std::string> current;
        bool found=false;
        for(std::string name;std::getline(input,name);){
            current.push_back(name);
            if(name==selected)found=true;
        }
        if(!found && !selected.empty() && selected!="*")current.push_back(selected);
        if(current==apps)return false;
        apps.swap(current);
        return true;
    }
    const char *status(int state)const{
        if(state<0)return "connectionFailed";
        if(!state)return "connecting";
        if(!enabled)return "processingOff";
        if(linked<0)return "routeFailed";
        if(state==2)return "processingOn";
        return linked?"routeSilent":"routeReady";
    }
};
