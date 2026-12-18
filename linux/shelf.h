#pragma once
#include "music.h"
#include <glib.h>
#include <algorithm>
#include <array>

// One private, atomically replaced index shared by the Qt and GTK frontends.
#include "cutting.h"
void cacheCover(const std::string&,const std::string&);
namespace shelf {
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
        auto &r=out.back();
        if(auto v=g_key_file_get_string(key.get(),*p,"edition",nullptr)){r.edition=v;g_free(v);}
        r.plays=value("plays",G_MAXINT);
        int diameter=value("size",12);
        if(diameter==7 || diameter==10)r.size=diameter;
        if(auto h=g_key_file_get_string(key.get(),*p,"history",nullptr)){r.history=h;g_free(h);}
        if(auto k=g_key_file_get_string(key.get(),*p,"kind",nullptr)){r.kind=k;g_free(k);}
        gsize n=0;
        if(auto e=g_key_file_get_integer_list(key.get(),*p,"ends",&n,nullptr)){
            if(n && n<=2*r.files.size() && e[0]>0 && std::is_sorted(e,e+n) && e[n-1]==int(r.files.size()))r.ends.assign(e,e+n);
            g_free(e);
        }
        auto read=[&](const char *name,size_t count,double fallback){
            std::vector<double> v(count,fallback);
            if(auto data=g_key_file_get_double_list(key.get(),*p,name,&n,nullptr)){
                if(n==count)for(size_t i=0;i<count;i++)if(std::isfinite(data[i]) && data[i]>=0)v[i]=data[i];
                g_free(data);
            }
            return v;
        };
        r.durations=read("seconds",r.files.size(),240);
        r.damage=read("damage",(r.sides()+1)/2,r.wear);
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
        g_key_file_set_integer(key.get(),id,"plays",r.plays);
        g_key_file_set_integer(key.get(),id,"size",r.size);
        g_key_file_set_string(key.get(),id,"edition",r.edition.c_str());
        g_key_file_set_string(key.get(),id,"history",r.history.c_str());
        g_key_file_set_string(key.get(),id,"kind",r.kind.c_str());
        auto ends=r.ends;auto times=r.durations,damage=r.damage;
        if(!ends.empty())g_key_file_set_integer_list(key.get(),id,"ends",ends.data(),ends.size());
        if(!times.empty())g_key_file_set_double_list(key.get(),id,"seconds",times.data(),times.size());
        if(!damage.empty())g_key_file_set_double_list(key.get(),id,"damage",damage.data(),damage.size());
    }
    return g_key_file_save_to_file(key.get(),file.c_str(),nullptr);
}
inline const char *speeds[]={"33⅓ RPM","45 RPM","78 RPM"};
inline const char *pickups[]={"—","MM","MC"};
inline const char *wears[]={"0%","28%","60%","100%"};
inline constexpr int wearValues[]={0,28,60,100};
}

namespace shelf {
struct Session {
    Record current{};
    int side=0;
    size_t song=size_t(-1);
    gint64 last=0,saved=0;
    double duration=0;
    bool dirty=false;
    std::future<std::vector<Record>> pending;
    void import(music::Files files,int pickup,std::string title=""){
        if(!pending.valid())pending=std::async(std::launch::async,[files=std::move(files),pickup,title]{
            auto albums=group(files,pickup,title);
            for(auto &r:albums)cacheCover(r.files.front(),r.thumbnail());
            return albums;
        });
    }
    bool complete(){
        if(!pending.valid() || pending.wait_for(std::chrono::seconds(0))!=std::future_status::ready)return true;
        try {
            auto old=records();
            for(auto r:pending.get()){
                auto base=r.title;
                int n=1;
                while(std::any_of(old.begin(),old.end(),[&](auto &o){return o.title==r.title;})){
                    r.title=base+" ("+std::to_string(++n)+")";
                }
                if(!update(r))return false;
                old.push_back(std::move(r));
            }
            return true;
        } catch(...){return false;}
    }
    void flush(){
        if(!dirty)return;
        current.wear=std::lround(std::accumulate(current.damage.begin(),current.damage.end(),0.)/current.damage.size());
        if(update(current))dirty=false;
    }
    ~Session(){flush();if(pending.valid()){pending.wait();complete();}}
    static auto deckFile(){return path().parent_path()/"deck";}
    template<class V>void restore(V &v,music::Queue &q){
        gchar *data=nullptr;
        if(!g_file_get_contents(deckFile().c_str(),&data,nullptr,nullptr))return;
        std::string saved(data);g_free(data);
        if(saved=="empty"){v.empty=true;return;}
        for(auto &r:records())for(int i=0;i<r.sides();++i)
            if(saved==std::to_string(i)+"\n"+r.title && r.end(i)>r.end(i-1)){
                select(r,i,v);v.exchange=1;q.mount(r.side(i));return;
            }
    }
    template<class V>void eject(V &v,music::Queue &q){
        if(current.title.empty() || q.loading())return;
        q.stop();reset();v.empty=true;v.flip=false;v.exchange=0;
        g_file_set_contents(deckFile().c_str(),"empty",-1,nullptr);
    }
    void reset(){std::remove(deckFile().c_str());flush();current=Record{};dirty=false;last=0;song=size_t(-1);}
    template<class V>void select(Record r,int i,V &v){
        v.flip=current.title==r.title && side!=i && side/2==i/2;
        if(current.title!=r.title || side!=i)v.exchange=0;
        v.empty=false;
        reset();current=std::move(r);side=i;
        g_file_set_contents(deckFile().c_str(),(std::to_string(i)+"\n"+current.title).c_str(),-1,nullptr);
        v.size=current.size;v.rpm=current.rpm;v.pickup=current.pickup;
        v.wear=std::lround(current.damage[i/2]);
        duration=std::accumulate(current.durations.begin()+current.end(i/2*2-1),
            current.durations.begin()+current.end(std::min(i/2*2+1,current.sides()-1)),0.);
    }
    bool edit(const Record &r){
        for(auto fresh:records())if(fresh.title==r.title && fresh.files==r.files){
            fresh.edition=r.edition;fresh.kind=r.kind;fresh.size=r.size;fresh.rpm=r.rpm;fresh.ends=r.ends;
            fresh.damage.resize((r.sides()+1)/2,fresh.wear);
            fresh.wear=std::lround(std::accumulate(fresh.damage.begin(),fresh.damage.end(),0.)/fresh.damage.size());
            return update(fresh);
        }
        return false;
    }
    void clean(){
        if(!current.title.empty()){current.damage[side/2]=0;dirty=true;flush();}
    }
    bool tick(const music::Queue &q,int &wear){
        if(current.title.empty())return false;
        auto now=g_get_monotonic_time();
        if(!q.playing() || q.loading() || q.current()>=q.files().size()){
            if(last)flush();
            last=0;return false;
        }
        if(!last){last=now;return false;}
        if(song!=q.current()){
            song=q.current();++current.plays;
            auto d=g_date_time_new_now_local();
            auto date=g_date_time_format(d,"%x %H:%M");
            current.history=std::string(date)+"  "+q.files()[song].filename().string()+"\n"+current.history;
            g_free(date);g_date_time_unref(d);
            size_t pos=0;
            for(int i=0;i<100 && pos<current.history.size();++i)pos=current.history.find('\n',pos)+1;
            if(pos)current.history.resize(pos);
        }
        auto &w=current.damage[side/2];
        w=std::min(100.,w+std::min(1.,(now-last)/1e6)/std::max(1.,duration));
        dirty=true;last=now;
        if(now-saved>=5000000){flush();saved=now;}
        int previous=wear;wear=std::lround(w);return previous!=wear;
    }
};
}
