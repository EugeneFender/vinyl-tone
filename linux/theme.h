#pragma once
#include "visual.h"
inline std::string theme(std::string style,int skin){
    auto &f=finishes[skin];
    auto replace=[&](std::string key,std::string value){
        size_t i=0;
        while((i=style.find(key,i))!=std::string::npos){
            style.replace(i,key.size(),value);i+=value.size();
        }
    };
    replace("#191b1e",f.background);replace("#232529",f.panel);replace("#303338",f.button);
    replace("#edac6d",f.accent);replace("#21190f",f.ink);replace("#da9e61",f.accent);
    if(skin==2){
        replace("#f2efe8","#292525");replace("#abcabb","#71412e");
        replace("#45484d","#bfb4a7");replace("#383b40","#c6bcad");replace("#424447","#bfb4a7");
    }
    return style;
}
