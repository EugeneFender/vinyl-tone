#pragma once
#include "music.h"
#include <glib.h>
#include <algorithm>
#include <array>

// One private, atomically replaced index shared by the Qt and GTK frontends.
namespace shelf {
struct Record {
    std::string title;
    music::Files files;
    int rpm, pickup, wear;
    music::Files side(bool b) const {
        auto middle=files.begin()+(files.size()+1)/2;
        return b ? music::Files(middle,files.end()) : music::Files(files.begin(),middle);
    }
};
inline auto path(){ return music::Path(g_get_user_data_dir())/"vinyl-tone"/"collection.ini"; }
inline auto index(){
    auto key=g_key_file_new();
    g_key_file_load_from_file(key,path().c_str(),G_KEY_FILE_NONE,nullptr);
    return std::unique_ptr<GKeyFile,decltype(&g_key_file_free)>(key,g_key_file_free);
}
inline std::vector<Record> records(){
    auto key=index();
    std::vector<Record> out;
    auto groups=g_key_file_get_groups(key.get(),nullptr);
    for(auto p=groups; p && *p; ++p){
        auto names=g_key_file_get_string_list(key.get(),*p,"files",nullptr,nullptr);
        music::Files files;
        for(auto n=names;n && *n;++n)if(music::Path(*n).is_absolute())files.emplace_back(*n);
        g_strfreev(names);
        if(files.empty())continue;
        auto value=[&](const char *k,int max){return std::clamp(g_key_file_get_integer(key.get(),*p,k,nullptr),0,max);};
        out.push_back({*p,std::move(files),value("rpm",2),value("pickup",2),value("wear",100)});
    }
    g_strfreev(groups);
    return out;
}
inline bool update(const Record &r){
    auto file=path();
    if(g_mkdir_with_parents(file.parent_path().c_str(),0700)!=0)return false;
    auto key=index();
    auto id=r.title.c_str();
    if(r.title.empty() || r.title.find_first_of("[]\r\n")!=std::string::npos)return false;
    if(r.files.empty())g_key_file_remove_group(key.get(),id,nullptr);
    else {
        std::vector<const char*> names;
        for(auto &f:r.files)names.push_back(f.c_str());
        g_key_file_set_string_list(key.get(),id,"files",names.data(),names.size());
        g_key_file_set_integer(key.get(),id,"rpm",r.rpm);
        g_key_file_set_integer(key.get(),id,"pickup",r.pickup);
        g_key_file_set_integer(key.get(),id,"wear",r.wear);
    }
    return g_key_file_save_to_file(key.get(),file.c_str(),nullptr);
}
inline const char *speeds[]={"33⅓ RPM","45 RPM","78 RPM"};
inline const char *pickups[]={"—","MM","MC"};
inline const char *wears[]={"0%","28%","60%","100%"};
inline constexpr int wearValues[]={0,28,60,100};
}
