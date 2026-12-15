#include "music.h"
#include "audio.h"
#include <cassert>
#include <fstream>
#include <iostream>
#include <thread>
#include <cmath>
#include <unistd.h>
#include <gio/gio.h>
using namespace std::chrono_literals;
int main(int argc,char**argv){
    using namespace music;
    char scratch[]="/tmp/queue-XXXXXX";
    assert(mkdtemp(scratch));
    Path dir=scratch;
    auto album=dir/"Album";
    std::filesystem::create_directory(album);
    for(auto name:{"2.wav","10.wav","cover.jpg"}){
        std::ofstream f(album/name);
        if(argc>1)f<<std::ifstream(argv[1],std::ios::binary).rdbuf();
    }
    auto folder=scan(Folder,{dir});
    assert(folder.files==Files({album/"2.wav",album/"10.wav"}));
    for(auto ext:{"mix.m3u","mix.m3u8","mix.pls"}){
        std::ofstream(dir/ext)<<(std::string(ext)=="mix.pls"?
            "[playlist]\nFile10=Album/10.wav\nFile1=Album/10.wav\nFile2=Album/2.wav\nFile3=missing.wav":
            "\xef\xbb\xbf#EXTM3U\r\nAlbum/10.wav\nAlbum\\2.wav\nmissing.wav\nAlbum/10.wav");
        auto mix=scan(Playlist,{dir/ext});
        assert(mix.files==Files({album/"10.wav",album/"2.wav",album/"10.wav"}) && mix.skipped==1);
    }
    if(argc>1){
        auto *a=audio_open("vt_test");
        for(int i=0;i<150 && audio_status(a)<1;i++)std::this_thread::sleep_for(40ms);
        assert(audio_status(a)>0);
        audio_set(a,true,1,.65f,.1f,nullptr,1,.45f);
        Queue q;
        q.open(Folder,{dir});
        auto wait=[&](auto condition){
            for(int i=0;i<250;i++){
                q.poll(audio_status(a)>0);
                assert(q.error.empty());
                if(condition())return;
                std::this_thread::sleep_for(30ms);
            }
            assert(false);
        };
        auto signal=[&]{
            float peaks[4]; audio_peaks(a,peaks);
            return peaks[0]>.01 && peaks[2]>.001;
        };
        wait(signal);
        q.poll(true);
        auto call=[&](const char *method){
            auto future=std::async(std::launch::async,[method]{
                auto bus=g_bus_get_sync(G_BUS_TYPE_SESSION,nullptr,nullptr);
                assert(bus);
                auto reply=g_dbus_connection_call_sync(bus,"org.mpris.MediaPlayer2.VinylTone",
                    "/org/mpris/MediaPlayer2","org.mpris.MediaPlayer2.Player",method,nullptr,
                    nullptr,G_DBUS_CALL_FLAGS_NONE,2000,nullptr,nullptr);
                assert(reply);
                g_variant_unref(reply);
                g_object_unref(bus);
            });
            wait([&]{return future.wait_for(0ms)==std::future_status::ready;});
            future.get();
        };
        call("Pause");
        assert(!q.playing() && q.active());
        std::this_thread::sleep_for(150ms);
        call("Play");
        assert(q.playing());
        call("Next");
        assert(q.current()==1);
        call("Previous");
        assert(q.current()==0);
        wait([&]{return q.current()==1;});
        wait(signal);
        wait([&]{return !q.active();});
        audio_close(a);
        std::cout<<"MPRIS and queue playback through Vinyl Tone passed\n";
    }
    std::filesystem::remove_all(dir);
}
