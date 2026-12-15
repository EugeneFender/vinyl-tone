#include "routing.h"
#include <pipewire/pipewire.h>
#include <pipewire/extensions/metadata.h>
#include <map>
#include <string>
#include <set>
#include <cstring>
#include <cstdlib>

// All graph callbacks run on the PipeWire control loop. UI calls hold its lock.
// Move only playback nodes, never the desktop default, input devices or our return.
using std::string;
struct Node {
    string serial,name,label;
    bool stream=false;
};
struct Link { uint32_t from,to; };
struct Move { uint32_t original; string serial; int attempts=0; };
struct Router {
    pw_registry *registry=nullptr;
    pw_metadata *metadata=nullptr;
    uint32_t metaId=PW_ID_ANY;
    spa_hook listener{};
    std::map<uint32_t,Node> nodes;
    std::map<uint32_t,Link> links;
    std::map<uint32_t,Move> moved;
    std::set<uint32_t> overridden;
    string choice;
    void target(uint32_t id,uint32_t to){
        auto n=nodes.find(to);
        if(n==nodes.end())return;
        pw_metadata_set_property(metadata,id,"target.node","Spa:Id",std::to_string(to).c_str());
        pw_metadata_set_property(metadata,id,"target.object","Spa:Id",n->second.serial.c_str());
    }
};

static void added(void *data,uint32_t id,uint32_t permissions,const char *type,uint32_t version,const spa_dict *props){
    if(!props)return;
    auto &r=*static_cast<Router*>(data);
    auto prop=[props](const char *key){
        auto v=spa_dict_lookup(props,key);
        return string(v?v:"");
    };
    if(!strcmp(type,PW_TYPE_INTERFACE_Metadata) && prop("metadata.name")=="default" && !r.metadata){
        r.metadata=(pw_metadata*)pw_registry_bind(r.registry,id,type,std::min(version,(uint32_t)PW_VERSION_METADATA),0);
        r.metaId=id;
    } else if(!strcmp(type,PW_TYPE_INTERFACE_Node)){
        string kind=prop("media.class"),name=prop("node.name");
        bool stream=kind=="Stream/Output/Audio";
        if(!stream && kind!="Audio/Sink" && kind!="Audio/Sink/Virtual")return;
        if(stream && (name=="vinyl-tone.output" || name=="Vinyl Tone" || prop("node.virtual")=="true"
                || prop("node.dont-move")=="true" || prop("application.name")=="Vinyl Tone"))return;
        string label=prop("application.name");
        if(label.empty())label=name;
        for(char &c:label)if(c=='\n'||c=='\r')c=' ';
        r.nodes[id]={prop("object.serial"),name,label,stream};
    } else if(!strcmp(type,PW_TYPE_INTERFACE_Link)){
        auto from=prop("link.output.node"),to=prop("link.input.node");
        if(!from.empty()&&!to.empty())r.links[id]={(uint32_t)strtoul(from.c_str(),nullptr,10),(uint32_t)strtoul(to.c_str(),nullptr,10)};
    }
}
static void removed(void *data,uint32_t id){
    auto &r=*static_cast<Router*>(data);
    r.links.erase(id);
    r.nodes.erase(id);
    r.moved.erase(id);
    r.overridden.erase(id);
    if(r.metaId==id && r.metadata){
        pw_proxy_destroy((pw_proxy*)r.metadata);
        r.metadata=nullptr;
        r.metaId=PW_ID_ANY;
    }
}
Router *router_new(pw_core *core){
    static const pw_registry_events events={PW_VERSION_REGISTRY_EVENTS,added,removed};
    auto r=new Router;
    r->registry=pw_core_get_registry(core,PW_VERSION_REGISTRY,0);
    if(r->registry)pw_registry_add_listener(r->registry,&r->listener,&events,r);
    return r;
}
void router_destroy(Router *r){
    if(!r)return;
    if(r->metadata)pw_proxy_destroy((pw_proxy*)r->metadata);
    if(r->registry)pw_proxy_destroy((pw_proxy*)r->registry);
    delete r;
}

int router_apply(Router *r,const char *choice,uint32_t sink,uint32_t output,char *labels,int size){
    if(!r)return -1;
    if(r->choice!=choice){r->choice=choice;r->overridden.clear();}
    std::set<string> names;
    std::map<uint32_t,uint32_t> destinations;
    for(auto &[id,link]:r->links){
        auto dest=r->nodes.find(link.to);
        if(dest!=r->nodes.end() && !dest->second.stream)destinations[link.from]=link.to;
    }
    bool failed=false;
    int linked=0;
    for(auto &[id,node]:r->nodes){
        if(!node.stream || id==output || node.label.empty())continue;
        names.insert(node.label);
        const bool wanted=(*choice && (r->choice=="*" || r->choice==node.label));
        auto pos=destinations.find(id);
        uint32_t dest=pos==destinations.end()?PW_ID_ANY:pos->second;
        if(dest==sink && sink!=PW_ID_ANY)linked++;
        if(!r->metadata)continue;
        auto prior=r->moved.find(id);
        if(prior!=r->moved.end()){
            auto &move=prior->second;
            if(!wanted){
                if(dest==sink || dest==PW_ID_ANY || move.attempts>=0){
                    auto old=r->nodes.find(move.original);
                    if(old!=r->nodes.end() && old->second.serial==move.serial)r->target(id,move.original);
                    else {
                        pw_metadata_set_property(r->metadata,id,"target.node",nullptr,nullptr);
                        pw_metadata_set_property(r->metadata,id,"target.object",nullptr,nullptr);
                    }
                }
                r->moved.erase(prior);
            }else if(dest==sink)move.attempts=-1;
            else if(dest!=PW_ID_ANY && move.attempts<0){
                // Respect a later manual move made in the system mixer.
                r->overridden.insert(id);
                r->moved.erase(prior);
            }else if(move.attempts>=0 && ++move.attempts>10)failed=true;
        }else if(wanted && dest!=PW_ID_ANY && dest!=sink && r->nodes.count(sink) && !r->overridden.count(id)){
            r->moved[id]={dest,r->nodes.at(dest).serial,0};
            r->target(id,sink);
        }
    }
    if(labels && size>0){
        int used=0;
        for(auto &name:names){
            if(name.size()+2>size_t(size-used))break;
            memcpy(labels+used,name.data(),name.size());
            used+=name.size();
            labels[used++]='\n';
        }
        labels[used]=0;
    }
    return failed || (!r->metadata && *choice && !names.empty()) ? -1:linked;
}
