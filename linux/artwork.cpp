#include "visual.h"
#include <gdk-pixbuf/gdk-pixbuf.h>
#include <gio/gio.h>
#include <filesystem>
#include <fstream>
#include <vector>
#include <algorithm>

using namespace std;
namespace fs=std::filesystem;
static constexpr size_t Max=8*1024*1024;
static Image convert(GdkPixbuf *p){
    if(!p)return {};
    int w=gdk_pixbuf_get_width(p),h=gdk_pixbuf_get_height(p);
    Image result(cairo_image_surface_create(CAIRO_FORMAT_ARGB32,w,h),cairo_surface_destroy);
    auto data=cairo_image_surface_get_data(result.get());
    if(!data){g_object_unref(p);return {};}
    int n=gdk_pixbuf_get_n_channels(p);
    for(int y=0;y<h;y++){
        auto src=gdk_pixbuf_read_pixels(p)+gdk_pixbuf_get_rowstride(p)*y;
        auto dst=reinterpret_cast<uint32_t*>(data+y*cairo_image_surface_get_stride(result.get()));
        for(int x=0;x<w;x++,src+=n){
            unsigned a=n==4?src[3]:255;
            dst[x]=(a<<24)|(src[0]*a/255<<16)|(src[1]*a/255<<8)|(src[2]*a/255);
        }
    }
    cairo_surface_mark_dirty(result.get());
    g_object_unref(p);
    return result;
}
static Image decode(const unsigned char *p,size_t len){
    if(len<12 || len>Max)return {};
    // Never pass external SVG documents or arbitrary file types to a loader.
    if(memcmp(p,"\xff\xd8\xff",3) && memcmp(p,"\x89PNG\r\n\x1a\n",8) && memcmp(p,"RIFF",4))return {};
    auto stream=g_memory_input_stream_new_from_data(p,len,nullptr);
    auto image=convert(gdk_pixbuf_new_from_stream_at_scale(stream,600,600,true,nullptr,nullptr));
    g_object_unref(stream);
    return image;
}
static Image local(const fs::path &file,bool embedded){
    error_code ec;
    if(!fs::is_regular_file(file,ec))return {};
    ifstream input(file,ios::binary);
    unsigned char header[10];
    if(!input.read((char*)header,10))return {};
    bool flac=!memcmp(header,"fLaC",4);
    if(embedded && !flac && memcmp(header,"ID3",3))return {};
    input.seekg(0,ios::end);
    auto size=input.tellg();
    if(size<10 || (!embedded && size>streamoff(Max)))return {};
    size_t len=min<size_t>(size,Max);
    if(embedded && !flac){
        size_t tags=0;
        for(int i=6;i<10;i++)tags=(tags<<7)|(header[i]&127);
        len=min(len,tags+10);
    }
    vector<unsigned char> buf(len);
    input.seekg(0);
    if(!input.read((char*)buf.data(),len))return {};
    if(!embedded)return decode(buf.data(),len);
    auto be=[](const unsigned char *b){return unsigned(b[0])<<24|unsigned(b[1])<<16|b[2]<<8|b[3];};
    for(size_t i=flac?4:10;i+(flac?4:10)<=len;){
        auto p=buf.data()+i;
        bool picture=flac?(p[0]&127)==6:!memcmp(p,"APIC",4);
        size_t bytes=flac?be(p)&0xffffff:be(p+4);
        if(!flac && header[3]==4){
            bytes=0;
            for(int j=4;j<8;j++)bytes=(bytes<<7)|(p[j]&127);
        }
        i+=flac?4:10;
        if(!bytes || bytes>len-i)break;
        if(picture){
            for(size_t j=i;j+12<i+bytes;j++)
                if(!memcmp(&buf[j],"\xff\xd8\xff",3)||!memcmp(&buf[j],"\x89PNG",4))
                    return decode(&buf[j],i+bytes-j);
        }
        if(flac && (p[0]&128))break;
        i+=bytes;
    }
    return {};
}
static Image load(const string &key){
    if(key[0]=='/'){
        if(auto art=local(key,true))return art;
        for(auto stem:{"cover","folder","front","Cover","Folder","Front"})
            for(auto ext:{".jpg",".png",".jpeg"})
                if(auto art=local(fs::path(key).parent_path()/(string(stem)+ext),false))return art;
    }else if(key.rfind("file://",0)==0){
        auto path=g_filename_from_uri(key.c_str(),nullptr,nullptr);
        Image result=path?local(path,false):Image{};
        g_free(path);
        return result;
    }else if(key.rfind("https://",0)==0 && key.size()<8192){
        // Run outside the UI thread. No shell, cookie jar, config or protocol downgrade.
        auto launcher=g_subprocess_launcher_new(GSubprocessFlags(G_SUBPROCESS_FLAGS_STDOUT_PIPE|G_SUBPROCESS_FLAGS_STDERR_SILENCE));
        g_subprocess_launcher_unsetenv(launcher,"LD_LIBRARY_PATH");
        auto child=g_subprocess_launcher_spawn(launcher,nullptr,"/usr/bin/curl","-q","-fsL","--proto","=https","--max-time","4","--max-redirs","3","--max-filesize","8388608","--",key.c_str(),nullptr);
        g_object_unref(launcher);
        if(!child)return {};
        vector<unsigned char> buf(Max+1);
        gsize n=0;
        bool ok=g_input_stream_read_all(g_subprocess_get_stdout_pipe(child),buf.data(),buf.size(),&n,nullptr,nullptr);
        if(!ok || n>Max)g_subprocess_force_exit(child);
        bool done=g_subprocess_wait_check(child,nullptr,nullptr);
        g_object_unref(child);
        if(done && ok)return decode(buf.data(),n);
    }
    return {};
}
void Visual::artwork(const string &url,const string &file){
    string next=file.empty()?url:file;
    if(next==request)return;
    request=next;
    art.reset();previous=-1;
}
bool Visual::pollArt(){
    if(pending.valid() && pending.wait_for(chrono::seconds(0))==future_status::ready){
        auto image=pending.get();
        if(loading==request){art=image;previous=-1;return true;}
    }
    if(!pending.valid() && loading!=request){
        loading=request;
        if(!loading.empty())pending=async(launch::async,load,loading);
        return true;
    }
    return false;
}

// Decode on the import worker. Menus only read small, local PNG thumbnails.
void cacheCover(const std::string &file,const std::string &destination){
    if(file.empty() || file.front()!='/')return;
    auto cover=load(file);
    if(!cover || g_mkdir_with_parents(fs::path(destination).parent_path().c_str(),0700)!=0)return;
    auto w=cairo_image_surface_get_width(cover.get()),h=cairo_image_surface_get_height(cover.get());
    if(!w || !h)return;
    Image thumb(cairo_image_surface_create(CAIRO_FORMAT_ARGB32,96,96),cairo_surface_destroy);
    auto painter=cairo_create(thumb.get());
    double scale=96./min(w,h);
    cairo_scale(painter,scale,scale);
    cairo_set_source_surface(painter,cover.get(),(96/scale-w)/2,(96/scale-h)/2);
    cairo_paint(painter);
    cairo_destroy(painter);
    cairo_surface_write_to_png(thumb.get(),destination.c_str());
}
