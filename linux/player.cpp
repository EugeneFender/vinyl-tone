#include "player.h"
#include <gio/gio.h>
#include <cstring>
#include <utility>

namespace music {
static constexpr auto path="/org/mpris/MediaPlayer2";
static constexpr auto iface="org.mpris.MediaPlayer2.Player";

struct Player::Session {
    GMainContext *context=g_main_context_new();
    GDBusConnection *bus=g_bus_get_sync(G_BUS_TYPE_SESSION,nullptr,nullptr);
    guint subscription=0;
    gint64 retry=0;
    bool dirty=false;
    Session(){
        if(!bus)return;
        // Pump this context from either toolkit's UI timer. Coalesce signals and
        // never make synchronous D-Bus queries from inside a signal callback.
        g_main_context_push_thread_default(context);
        subscription=g_dbus_connection_signal_subscribe(bus,nullptr,
            "org.freedesktop.DBus.Properties","PropertiesChanged",path,iface,
            G_DBUS_SIGNAL_FLAGS_NONE,[](GDBusConnection*,const char*,const char*,const char*,
                                      const char*,GVariant *args,gpointer data){
                if(!g_variant_is_of_type(args,G_VARIANT_TYPE("(sa{sv}as)")))return;
                auto values=g_variant_get_child_value(args,1);
                auto state=g_variant_lookup_value(values,"PlaybackStatus",G_VARIANT_TYPE_STRING);
                if(state){
                    static_cast<Session*>(data)->dirty=true;
                    g_variant_unref(state);
                }
                g_variant_unref(values);
            },this,nullptr);
        g_main_context_pop_thread_default(context);
    }
    ~Session(){
        if(subscription)g_dbus_connection_signal_unsubscribe(bus,subscription);
        if(bus)g_object_unref(bus);
        g_main_context_unref(context);
    }
};
Player::Player()=default;
Player::~Player()=default;

bool Player::changed(){
    if(!session)return false;
    for(int i=0;i<12 && g_main_context_iteration(session->context,false);i++){}
    return session->dirty || (session->retry && g_get_monotonic_time()>=session->retry);
}

void Player::refresh(){
    if(!session)session=std::make_unique<Session>();
    session->dirty=false;
    session->retry=0;
    auto previous=std::exchange(service,{});
    playing=false;
    title.clear();
    art.clear();
    auto bus=session->bus;
    if(!bus)return;
    auto names=g_dbus_connection_call_sync(bus,"org.freedesktop.DBus","/org/freedesktop/DBus",
        "org.freedesktop.DBus","ListNames",nullptr,G_VARIANT_TYPE("(as)"),G_DBUS_CALL_FLAGS_NONE,150,nullptr,nullptr);
    if(!names)return;
    GVariantIter *it;
    const char *name;
    g_variant_get(names,"(as)",&it);
    int best=-1;
    while(g_variant_iter_next(it,"&s",&name)){
        if(!strcmp(name,"org.mpris.MediaPlayer2.VinylTone") || !g_str_has_prefix(name,"org.mpris.MediaPlayer2."))continue;
        auto props=g_dbus_connection_call_sync(bus,name,path,"org.freedesktop.DBus.Properties","GetAll",
            g_variant_new("(s)",iface),G_VARIANT_TYPE("(a{sv})"),G_DBUS_CALL_FLAGS_NONE,150,nullptr,nullptr);
        if(!props)continue;
        auto dict=g_variant_get_child_value(props,0);
        const char *state="";
        g_variant_lookup(dict,"PlaybackStatus","&s",&state);
        bool active=!strcmp(state,"Playing");
        // Keep the paused player selected so the next click resumes the same track.
        int rank=(active?4:!strcmp(state,"Paused")?2:0)+(previous==name);
        if(rank>best){
            best=rank;
            service=name;
            playing=active;
            auto meta=g_variant_lookup_value(dict,"Metadata",G_VARIANT_TYPE("a{sv}"));
            const char *value=nullptr;
            title=meta && g_variant_lookup(meta,"xesam:title","&s",&value)?value:"";
            art=meta && g_variant_lookup(meta,"mpris:artUrl","&s",&value)?value:"";
            if(meta)g_variant_unref(meta);
        }
        g_variant_unref(dict);
        g_variant_unref(props);
        if(best==5)break;
    }
    g_variant_iter_free(it);
    g_variant_unref(names);
}

void Player::send(const char *action){
    if(!available())return;
    g_dbus_connection_call(session->bus,service.c_str(),path,iface,action,
        nullptr,nullptr,G_DBUS_CALL_FLAGS_NONE,500,nullptr,nullptr,nullptr);
    // Some players accept the command without emitting PropertiesChanged.
    session->retry=g_get_monotonic_time()+150000;
}
}
