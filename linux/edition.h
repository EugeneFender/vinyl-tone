#pragma once
#include "shelf.h"
#include <functional>
#include <sstream>
namespace shelf {
struct Edition {
    std::string id,kind,size,rpm,layout,label;
};
inline std::string counts(const Record &r){
    std::string text;
    for(int i=0;i<r.sides();++i){
        if(i)text+=i%2?"+":",";
        text+=std::to_string(r.end(i)-r.end(i-1));
    }
    if(r.sides()%2)text+="+0";
    return text;
}
inline Edition manual(const Record &r){
    return {"",r.kind,std::to_string(r.size),std::to_string(std::array<int,3>{33,45,78}[r.rpm]),counts(r),""};
}
inline bool apply(Record &r,const Edition &e){
    Record next=r;
    if(e.kind=="LP" || e.kind=="Single" || e.kind=="EP")next.kind=e.kind;
    if(e.size=="7" || e.size=="10" || e.size=="12")next.size=std::stoi(e.size);
    if(e.rpm=="33" || e.rpm=="45" || e.rpm=="78")next.rpm=e.rpm=="33"?0:e.rpm=="45"?1:2;
    next.ends.clear();
    std::string layout=e.layout;
    layout.erase(std::remove(layout.begin(),layout.end(),' '),layout.end());
    if(layout.empty() || layout.back()==',')return false;
    std::istringstream stream(layout);
    std::string disc;
    int start=0,n=int(r.files.size());
    while(std::getline(stream,disc,',')){
        std::smatch m;
        static const std::regex format("([0-9]{1,7})([+]([0-9]{1,7}))?");
        if(!std::regex_match(disc,m,format))return false;
        int a=std::stoi(m[1]),b=m[3].matched?std::stoi(m[3]):0;
        if(a<=0 || start+a+b>n)return false;
        if(!m[3].matched)next.cut(start,start+a,true);
        else {
            if(next.ends.size()%2)next.ends.push_back(start);
            next.ends.push_back(start+a);
            if(b)next.ends.push_back(start+a+b);
        }
        start+=a+b;
    }
    if(start!=n)return false;
    next.damage.resize((next.sides()+1)/2,r.wear);
    next.wear=std::lround(std::accumulate(next.damage.begin(),next.damage.end(),0.)/next.damage.size());
    r=std::move(next);return true;
}
using Matches=std::vector<Edition>;
struct Search {
    std::future<Matches> task;
    std::function<void(Matches,bool)> done;
    bool busy()const{return task.valid();}
    void poll(){
        if(!busy() || task.wait_for(std::chrono::seconds(0))!=std::future_status::ready)return;
        auto callback=std::move(done);
        Matches rows; bool error=false;
        try{rows=task.get();}catch(...){error=true;}
        callback(std::move(rows),error);
    }
    void run(int count,std::string term,std::string artist,bool detail,std::function<void(Matches,bool)> callback){
        if(busy())return;
        done=std::move(callback);
        task=std::async(std::launch::async,[=]{
            auto helper=std::filesystem::read_symlink("/proc/self/exe").parent_path().parent_path()/"share/vinyl-tone/catalogue.py";
            auto length=std::to_string(count);
            const char *args[]={"/usr/bin/python3","-I","-B",helper.c_str(),detail?"detail":"search",length.c_str(),term.c_str(),artist.c_str(),nullptr};
            char *data=nullptr;int status=0;
            bool ok=g_spawn_sync(nullptr,const_cast<char**>(args),nullptr,G_SPAWN_STDERR_TO_DEV_NULL,nullptr,nullptr,&data,nullptr,&status,nullptr);
            std::unique_ptr<char,decltype(&g_free)> buffer(data,g_free);
            if(!ok || status || !data)throw std::runtime_error("MusicBrainz");
            std::istringstream lines(data);
            Matches rows;
            std::string line;
            while(std::getline(lines,line)){
                std::istringstream fields(line);Edition e;
                for(auto field:{&e.id,&e.kind,&e.size,&e.rpm,&e.layout,&e.label})std::getline(fields,*field,'\t');
                if(!e.label.empty())rows.push_back(e);
            }
            return rows;
        });
    }
};
inline std::string artist(const Record &r){
    Tags tag(r.files.front());
    return tag.artist;
}
}

namespace shelf {
struct Editor {
    using Text=std::string;
    using Items=std::vector<Text>;
    Search search;
    std::function<Text(const char*)> tr;
    std::function<int(Text,Items)> choose;
    std::function<bool(Text,Text&,Text*)> input;
    std::function<void(Text)> alert;
    std::function<bool(const Record&)> save;
    void open(Record r,Edition source={}){
        bool estimated=source.size=="0" || source.rpm=="0" || source.kind=="-" || (!source.id.empty() && source.layout.find('+')==Text::npos);
        for(;;){
            Edition e=manual(r);
            auto title=r.edition.empty()?r.title:r.edition;
            if(estimated)title+=" · "+tr("edEstimate");
            int action=choose(title,{tr("edKind")+"   "+e.kind,tr("edSize")+"   "+e.size+"″","RPM   "+Text(speeds[r.rpm]),tr("edSides")+"   "+e.layout,tr("edSave"),"MusicBrainz…"});
            if(action<0)return;
            if(action==5){
                if(search.busy()){alert(tr("edBusy"));return;}
                Text name=r.title,credit=artist(r);
                if(!input(tr("edSearch"),name,&credit) || name.empty())continue;
                search.run(r.files.size(),name,credit,false,[this,r](Matches rows,bool error){
                    if(rows.empty()){alert(tr(error?"edError":"edNone"));return;}
                    Items labels;
                    for(auto &row:rows)labels.push_back(row.label);
                    int i=choose("MusicBrainz",labels);
                    if(i<0)return;
                    auto selected=rows[i];
                    search.run(r.files.size(),selected.id,"",true,[this,r,selected](Matches detail,bool) mutable {
                        if(!detail.empty() && detail.front().id==selected.id){
                            selected.layout=detail.front().layout;
                            if(detail.front().rpm!="0")selected.rpm=detail.front().rpm;
                        }
                        Record proposal=r;proposal.edition=selected.label;
                        if(!apply(proposal,selected)){alert(tr("edInvalid"));return;}
                        open(proposal,selected);
                    });
                });
                return;
            }
            if(action==4){
                if(!save(r))alert(tr("recordError"));
                return;
            }
            if(action==3){
                if(!input(tr("edHint"),e.layout,nullptr))continue;
                if(!apply(r,e))alert(tr("edInvalid"));
            }else{
                Items options=action==0?Items{"Single","EP","LP"}:action==1?Items{"7″","10″","12″"}:Items{speeds[0],speeds[1],speeds[2]};
                int i=choose(tr("edTitle"),options);
                if(i<0)continue;
                if(action==0)r.kind=options[i];
                else if(action==1)r.size=std::array<int,3>{7,10,12}[i];
                else r.rpm=i;
            }
        }
    }
};
}
