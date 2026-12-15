#include "player.h"
#include <gio/gio.h>
#include <cassert>
#include <future>
#include <thread>
#include <filesystem>
#include <iostream>

namespace {
constexpr auto path="/org/mpris/MediaPlayer2";
constexpr auto iface="org.mpris.MediaPlayer2.Player";
constexpr auto xml=R"(<node><interface name="org.mpris.MediaPlayer2.Player">
    <property name="PlaybackStatus" type="s" access="read"/>
    <method name="PlayPause"/>
</interface></node>)";
bool playing=false;
GVariant *status(){
    return g_variant_new_string(playing?"Playing":"Paused");
}
GVariant *get(GDBusConnection*,const char*,const char*,const char*,const char*,GError**,void*){
    return status();
}
void toggle(GDBusConnection *bus,const char*,const char*,const char*,const char*,GVariant*,
            GDBusMethodInvocation *call,void*){
    playing=!playing;
    GVariantBuilder props;
    g_variant_builder_init(&props,G_VARIANT_TYPE_VARDICT);
    g_variant_builder_add(&props,"{sv}","PlaybackStatus",status());
    g_dbus_connection_emit_signal(bus,nullptr,path,"org.freedesktop.DBus.Properties","PropertiesChanged",
        g_variant_new("(sa{sv}as)",iface,&props,nullptr),nullptr);
    g_dbus_method_invocation_return_value(call,nullptr);
}
}

int main(int argc,char **argv){
    // Always run under dbus-run-session, never send commands to a desktop player.
    auto loop=g_main_loop_new(nullptr,false);
    std::promise<void> ready;
    std::thread server([&]{
        auto bus=g_bus_get_sync(G_BUS_TYPE_SESSION,nullptr,nullptr);
        assert(bus);
        auto node=g_dbus_node_info_new_for_xml(xml,nullptr);
        const GDBusInterfaceVTable api={toggle,get,nullptr,{}};
        auto id=g_dbus_connection_register_object(bus,path,node->interfaces[0],&api,nullptr,nullptr,nullptr);
        assert(id);
        auto owner=g_bus_own_name_on_connection(bus,"org.mpris.MediaPlayer2.TestPlayer",G_BUS_NAME_OWNER_FLAGS_NONE,
            [](GDBusConnection*,const char*,gpointer data){static_cast<std::promise<void>*>(data)->set_value();},
            nullptr,&ready,nullptr);
        g_main_loop_run(loop);
        g_bus_unown_name(owner);
        g_dbus_connection_unregister_object(bus,id);
        g_dbus_node_info_unref(node);
        g_object_unref(bus);
    });
    ready.get_future().wait();
    music::Player player,keyboard;
    player.refresh();
    keyboard.refresh();
    assert(player.available() && !player.playing);
    auto capture=[&](const char *suffix){
        if(argc!=2)return;
        int result=-1;
        assert(g_spawn_command_line_sync("vinyl-tone --check-ui",nullptr,nullptr,&result,nullptr));
        assert(result==0);
        std::filesystem::rename("window.png",std::string(argv[1])+suffix+".png");
    };
    auto wait=[&](bool expected){
        for(int i=0;i<200;i++){
            if(player.changed()){
                player.refresh();
                if(player.available() && player.playing==expected)return;
            }
            g_usleep(10000);
        }
        assert(false);
    };
    capture("-paused");
    player.send("PlayPause");
    wait(true);
    capture("-playing");
    keyboard.send("PlayPause");
    wait(false);
    keyboard.send("PlayPause");
    wait(true);
    g_main_loop_quit(loop);
    server.join();
    g_main_loop_unref(loop);
    std::cout<<"MPRIS play, external pause and resume passed\n";
}
