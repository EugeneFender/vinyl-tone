#include "music.h"
#include <gio/gio.h>

namespace music {
static constexpr char name[]="org.mpris.MediaPlayer2.VinylTone";
static constexpr char path[]="/org/mpris/MediaPlayer2";
static constexpr char iface[]="org.mpris.MediaPlayer2.Player";
static constexpr char spec[]=R"XML(<node>
<interface name="org.mpris.MediaPlayer2">
 <property name="Identity" type="s" access="read"/>
 <property name="DesktopEntry" type="s" access="read"/>
 <property name="CanQuit" type="b" access="read"/>
 <property name="CanRaise" type="b" access="read"/>
 <property name="HasTrackList" type="b" access="read"/>
 <property name="SupportedUriSchemes" type="as" access="read"/>
 <property name="SupportedMimeTypes" type="as" access="read"/>
</interface>
<interface name="org.mpris.MediaPlayer2.Player">
 <method name="Play"/><method name="PlayPause"/><method name="Pause"/>
 <method name="Next"/><method name="Previous"/><method name="Stop"/>
 <property name="PlaybackStatus" type="s" access="read"/>
 <property name="Metadata" type="a{sv}" access="read"/>
 <property name="CanGoNext" type="b" access="read"/>
 <property name="CanGoPrevious" type="b" access="read"/>
 <property name="CanPause" type="b" access="read"/>
 <property name="CanPlay" type="b" access="read"/>
 <property name="CanControl" type="b" access="read"/>
 <property name="CanSeek" type="b" access="read"/>
 <property name="Rate" type="d" access="read"/>
 <property name="MinimumRate" type="d" access="read"/>
 <property name="MaximumRate" type="d" access="read"/>
</interface>
</node>)XML";

static GVariant *property(Queue &q,const std::string &key){
    if(key=="Identity")return g_variant_new_string("Vinyl Tone");
    if(key=="DesktopEntry")return g_variant_new_string("vinyl-tone");
    if(key=="SupportedUriSchemes" || key=="SupportedMimeTypes")return g_variant_new_strv(nullptr,0);
    if(key=="PlaybackStatus")return g_variant_new_string(!q.active()?"Stopped":q.playing()?"Playing":"Paused");
    if(key=="CanGoNext")return g_variant_new_boolean(q.can(1));
    if(key=="CanGoPrevious")return g_variant_new_boolean(q.can(-1));
    if(key=="Rate" || key=="MinimumRate" || key=="MaximumRate")return g_variant_new_double(1);
    if(key=="Metadata"){
        GVariantBuilder dict;
        g_variant_builder_init(&dict,G_VARIANT_TYPE_VARDICT);
        if(q.active()){
            auto id=std::string(path)+"/track/"+std::to_string(q.current());
            auto title=q.files()[q.current()].stem().string();
            auto valid=g_utf8_make_valid(title.c_str(),-1);
            g_variant_builder_add(&dict,"{sv}","mpris:trackid",g_variant_new_object_path(id.c_str()));
            g_variant_builder_add(&dict,"{sv}","xesam:title",g_variant_new_string(valid));
            g_free(valid);
        }
        return g_variant_builder_end(&dict);
    }
    return g_variant_new_boolean(key=="CanControl" || key=="CanPause" || key=="CanPlay");
}

static GVariant *get(GDBusConnection*,const char*,const char*,const char*,const char *key,GError**,void *data){
    return property(*static_cast<Queue*>(data),key);
}
static void command(GDBusConnection*,const char*,const char*,const char*,const char *method,
                    GVariant*,GDBusMethodInvocation *call,void *data){
    auto &q=*static_cast<Queue*>(data);
    std::string action(method);
    if(action=="Next")q.control(1);
    else if(action=="Previous")q.control(-1);
    else if(action=="Stop")q.stop();
    else if(action=="PlayPause" || (action=="Play" && !q.playing()) || (action=="Pause" && q.playing()))
        q.control(0);
    g_dbus_method_invocation_return_value(call,nullptr);
}

// A private context lets both frontends dispatch commands on their UI thread.
struct Remote {
    GMainContext *context=g_main_context_new();
    GDBusConnection *bus=nullptr;
    GDBusNodeInfo *node=g_dbus_node_info_new_for_xml(spec,nullptr);
    guint owner=0,objects[2]={};
    std::string last;
    explicit Remote(Queue &q){
        static const GDBusInterfaceVTable api={command,get,nullptr,{}};
        g_main_context_push_thread_default(context);
        bus=g_bus_get_sync(G_BUS_TYPE_SESSION,nullptr,nullptr);
        if(bus && node){
            for(int i=0;i<2;i++)
                objects[i]=g_dbus_connection_register_object(bus,path,node->interfaces[i],&api,&q,nullptr,nullptr);
            owner=g_bus_own_name_on_connection(bus,name,G_BUS_NAME_OWNER_FLAGS_DO_NOT_QUEUE,nullptr,nullptr,nullptr,nullptr);
        }
        g_main_context_pop_thread_default(context);
    }
    ~Remote(){
        if(owner)g_bus_unown_name(owner);
        for(auto object:objects)if(object)g_dbus_connection_unregister_object(bus,object);
        if(bus)g_object_unref(bus);
        if(node)g_dbus_node_info_unref(node);
        g_main_context_unref(context);
    }
    bool update(Queue &q){
        for(int i=0;i<12 && g_main_context_iteration(context,false);i++){}
        auto key=q.label()+(q.playing()?"play":"pause");
        if(key==last)return false;
        last=key;
        if(owner){
            GVariantBuilder changes;
            g_variant_builder_init(&changes,G_VARIANT_TYPE_VARDICT);
            for(auto k:{"PlaybackStatus","Metadata","CanGoNext","CanGoPrevious"})
                g_variant_builder_add(&changes,"{sv}",k,property(q,k));
            g_dbus_connection_emit_signal(bus,nullptr,path,"org.freedesktop.DBus.Properties","PropertiesChanged",
                g_variant_new("(sa{sv}as)",iface,&changes,nullptr),nullptr);
        }
        return true;
    }
};
Queue::Queue()=default;
Queue::~Queue(){terminate();}
bool Queue::syncRemote(){
    if(!active()){remote.reset();return false;}
    if(!remote)remote=std::make_unique<Remote>(*this);
    return remote->update(*this);
}
}
