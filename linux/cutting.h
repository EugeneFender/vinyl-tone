#pragma once
#include "music.h"
#include <glib.h>
#include <dlfcn.h>
#include <algorithm>
#include <cmath>
#include <map>
#include <regex>
#include <numeric>
namespace shelf {
struct Record {
    std::string title;
    music::Files files;
    int rpm=0, pickup=1, wear=0;
    Record()=default;
    Record(std::string name,music::Files songs,int speed,int cartridge,int condition)
        :title(std::move(name)),files(std::move(songs)),rpm(speed),pickup(cartridge),wear(condition){}
    std::string thumbnail() const{
        auto id=g_compute_checksum_for_string(G_CHECKSUM_SHA256,files.front().c_str(),-1);
        auto result=music::Path(g_get_user_cache_dir())/"vinyl-tone"/(std::string(id)+".png");
        g_free(id);
        return result;
    }
    int size=12,plays=0;
    std::vector<int> ends;
    std::vector<double> durations,damage;
    std::string history,kind="LP",edition,performer,date;
    bool indexed=false;
    int sides()const{return ends.empty()?std::min<int>(2,files.size()):ends.size();}
    int end(int i)const{return i<0?0:ends.empty()?(i?files.size():(files.size()+1)/2):ends.at(i);}
    music::Files side(int i)const{
        return {files.begin()+end(i-1),files.begin()+end(i)};
    }
    std::string label()const{
        return title+"   ·   "+std::to_string((sides()+1)/2)+" × "+std::to_string(size)+"″ "+kind+
            "   ·   ▶ "+std::to_string(plays)+"   ·   "+std::to_string(wear)+"%";
    }
    void cut(int begin,int stop,bool fixed){
        if(ends.size()%2)ends.push_back(begin);
        int n=stop-begin;
        double capacity=size==7?360:size==10?(rpm?480:720):(rpm?900:1380);
        std::vector<int> need(n+1),last(n);
        double load=0;
        int right=n;
        for(int i=n-1;i>=0;--i){
            load+=durations[begin+i];
            while(load>capacity && right>i+1)load-=durations[begin+--right];
            last[i]=right;
            need[i]=need[right]+1;
        }
        int count=std::min(n,fixed?2:2*((need[0]+1)/2)),start=0;
        double left=std::accumulate(durations.begin()+begin,durations.begin()+stop,0.);
        for(;count>0;--count){
            int best=start+1;
            double sum=0,diff=1e100;
            for(int j=start+1;j<=std::min(fixed?n:last[start],n-count+1);++j){
                sum+=durations[begin+j-1];
                if((!fixed && need[j]>=count)||(count==1 && j!=n))continue;
                if(std::abs(sum-left/count)<=diff){best=j;diff=std::abs(sum-left/count);}
            }
            left-=std::accumulate(durations.begin()+begin+start,durations.begin()+begin+best,0.);
            ends.push_back(begin+best);
            start=best;
        }
    }
    void plan(std::vector<int> discs){
        ends.clear();
        auto sum=std::accumulate(durations.begin(),durations.end(),0.);
        auto longest=*std::max_element(durations.begin(),durations.end());
        auto has=[&](const char *s){return std::regex_search(title,std::regex(s,std::regex::icase));};
        kind=has("\\bsingle\\b|сингл|单曲")?"Single":has("\\bep\\b")?"EP":
            discs.size()>1 || has("\\b(lp|album)\\b|альбом")?"LP":
            files.size()<=3 && sum<=720?"Single":files.size()<=6 && sum<=1800?"EP":"LP";
        size=kind=="LP"?12:kind=="Single" && sum<=720 && longest<=360?7:sum<=1200?10:12;
        rpm=kind=="LP" || sum>(size==10?960:1800)?0:1;
        int start=0;
        for(int stop:discs){cut(start,stop,discs.size()>1);start=stop;}
        damage.assign((sides()+1)/2,wear);
    }
};
// libsndfile is also used by paplay. Keep the application usable without it.
struct Tags {
    std::string album,artist,date;
    double seconds=240;
    int track=0;
    explicit Tags(const music::Path &path){
        struct Info {int64_t frames;int rate,channels,format,sections,seekable;} info{};
        static void *lib=dlopen("libsndfile.so.1",RTLD_LAZY|RTLD_LOCAL);
        if(!lib)return;
        static auto openFile=reinterpret_cast<void*(*)(const char*,int,Info*)>(dlsym(lib,"sf_open"));
        static auto get=reinterpret_cast<const char*(*)(void*,int)>(dlsym(lib,"sf_get_string"));
        static auto closeFile=reinterpret_cast<int(*)(void*)>(dlsym(lib,"sf_close"));
        if(!openFile || !get || !closeFile)return;
        if(auto f=openFile(path.c_str(),0x10,&info)){
            if(auto s=get(f,4);s && g_utf8_validate(s,-1,nullptr))artist=s;
            if(auto s=get(f,6);s && g_utf8_validate(s,-1,nullptr))date=s;
            if(auto s=get(f,7);s && g_utf8_validate(s,-1,nullptr))album=s;
            if(auto s=get(f,9))track=atoi(s);
            if(info.frames>0 && info.rate>0)seconds=double(info.frames)/info.rate;
            closeFile(f);
        }
    }
};
inline std::vector<Record> group(const music::Files &files,int pickup,std::string manual=""){
    struct Item {music::Path path;Tags tag;};
    std::map<std::pair<music::Path,std::string>,std::map<int,std::vector<Item>>> groups;
    std::regex cd("^(CD|Disc|Disk|Vinyl|Диск|диск)[ ._-]*([0-9]+)$",std::regex::icase);
    for(auto &path:files){
        Tags tag(path);
        auto dir=path.parent_path();
        std::smatch m;
        std::string name=dir.filename();
        int disc=1;
        if(std::regex_match(name,m,cd)){disc=atoi(m[2].str().c_str());dir=dir.parent_path();}
        if(tag.album.empty())tag.album=dir.filename();
        if(!manual.empty()){tag.album=manual;dir.clear();disc=1;}
        groups[{dir,tag.album}][disc].push_back({path,tag});
    }
    std::vector<Record> out;
    for(auto &[key,discs]:groups){
        std::string title=key.second;
        if(manual.empty())std::replace_if(title.begin(),title.end(),[](char c){return c=='['||c==']'||c=='\n'||c=='\r';},' ');
        Record r{title,{},0,pickup,0};
        std::vector<int> stops;
        for(auto &[number,items]:discs){
            if(manual.empty())std::stable_sort(items.begin(),items.end(),[](auto &a,auto &b){return a.tag.track<b.tag.track;});
            for(auto &item:items){
                if(r.performer.empty())r.performer=item.tag.artist;
                if(r.date.empty())r.date=item.tag.date;
                r.indexed=true;
                r.files.push_back(item.path);r.durations.push_back(item.tag.seconds);
            }
            stops.push_back(r.files.size());
        }
        r.plan(stops);out.push_back(std::move(r));
    }
    return out;
}
}
