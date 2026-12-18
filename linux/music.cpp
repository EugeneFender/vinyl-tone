#include "music.h"
#include <sys/wait.h>
#include <spawn.h>
#include <signal.h>
#include <unistd.h>
#include <algorithm>
#include <cctype>
#include <fstream>
#include <map>
#include <set>
#include <cstring>
#include <cerrno>

namespace music {
namespace fs=std::filesystem;
using std::string;
static string lower(string s){
    for(char &c:s)c=std::tolower(static_cast<unsigned char>(c));
    return s;
}
static string trim(string s){
    auto a=s.find_first_not_of(" \r\n\t");
    return a==string::npos?"":s.substr(a,s.find_last_not_of(" \r\n\t")-a+1);
}
static bool playable(const Path &file){
    static const std::set<string> types={".wav",".wave",".aif",".aiff",".au",".flac",".ogg",".opus",".mp3",".caf",".oga"};
    std::error_code ec;
    return types.count(lower(file.extension())) && fs::is_regular_file(file,ec);
}
static string unescape(const string &line){
    string result;
    for(size_t i=0;i<line.size();i++){
        if(line[i]=='%' && i+2<line.size() && std::isxdigit((unsigned char)line[i+1]) && std::isxdigit((unsigned char)line[i+2])){
            result+=char(std::stoi(line.substr(i+1,2),nullptr,16));
            i+=2;
        } else result+=line[i];
    }
    return result;
}
Selection scan(Kind kind,Files paths){
    Selection out;
    if(paths.empty())return out;
    if(kind==Tracks){
        for(const auto &p:paths){
            if(playable(p))out.files.push_back(p);
            else out.skipped++;
        }
        return out;
    }
    const auto &root=paths.front();
    std::error_code ec;
    if(kind==Folder){
        fs::recursive_directory_iterator it(root,fs::directory_options::skip_permission_denied,ec),end;
        while(!ec && it!=end){
            if(!it->is_symlink(ec) && playable(it->path()))out.files.push_back(it->path());
            it.increment(ec);
        }
        std::sort(out.files.begin(),out.files.end(),[](const Path &a,const Path &b){
            return strverscmp(a.c_str(),b.c_str())<0;
        });
        return out;
    }
    if(fs::file_size(root,ec)>4194304 || ec)return out;
    std::ifstream input(root);
    string line;
    std::vector<string> entries;
    std::map<int,string> pls;
    bool numbered=lower(root.extension())==".pls";
    while(std::getline(input,line)){
        if(line.compare(0,3,"\xef\xbb\xbf")==0)line.erase(0,3);
        line=trim(line);
        if(line.empty() || line.front()=='#')continue;
        if(numbered){
            auto eq=line.find('=');
            if(eq==string::npos || lower(line.substr(0,4))!="file")continue;
            auto key=trim(line.substr(4,eq-4));
            if(!key.empty() && key.size()<=8 && key.find_first_not_of("0123456789")==string::npos)
                pls[std::stoi(key)]=trim(line.substr(eq+1));
        }else entries.push_back(line);
    }
    for(auto &pair:pls)entries.push_back(pair.second);
    const auto base=fs::canonical(root.parent_path(),ec);
    if(ec)return {};
    for(auto entry:entries){
        std::replace(entry.begin(),entry.end(),'\\','/');
        bool found=false;
        for(const string &s:{entry,unescape(entry)}){
            if(s.find(':')!=string::npos || s.find('\0')!=string::npos || Path(s).is_absolute())continue;
            auto target=fs::canonical(base/s,ec);
            if(ec || *target.lexically_relative(base).begin()==".." || !playable(target))continue;
            out.files.push_back(target);
            found=true;
            break;
        }
        if(!found)out.skipped++;
    }
    return out;
}


void Queue::terminate(){
    if(pid>0){
        kill(pid,SIGKILL);
        while(waitpid(pid,nullptr,0)<0 && errno==EINTR){}
        pid=-1;
    }
    paused=false;
}
void Queue::stop(){
    terminate();
    songs.clear();
    index=0;
}
void Queue::open(Kind kind,Files files){
    if(loading() || files.empty())return;
    error.clear();
    skipped=0;
    result=std::async(std::launch::async,scan,kind,std::move(files));
}
void Queue::start(){
    // No shell or automatic output selection. The child decodes a single
    // local file and sends its signal to our virtual PipeWire sink.
    char tool[]="/usr/bin/paplay",sink[]="--device=vinyl-tone",latency[]="--latency-msec=60";
    char name[]="--client-name=Vinyl Tone",separator[]="--";
    string file=songs[index].string();
    char *argv[]={tool,sink,latency,name,separator,file.data(),nullptr};
    std::vector<char*> env;
    for(char **p=environ;*p;p++)if(strncmp(*p,"LD_LIBRARY_PATH=",16))env.push_back(*p);
    env.push_back(nullptr);
    pid_t child;
    if(posix_spawn(&child,tool,nullptr,nullptr,argv,env.data())){
        error="playError";
        stop();
    }else pid=child;
}
bool Queue::can(int delta) const{
    return active() && (delta==0 || (delta<0?index>0:index+1<songs.size()));
}
void Queue::select(size_t i){
    if(i>=songs.size())return;
    terminate();
    index=i;
    start();
}
void Queue::control(int delta){
    if(!can(delta))return;
    if(delta)select(index+delta);
    else if(pid<=0)start();
    else if(pid>0 && kill(pid,paused?SIGCONT:SIGSTOP)==0)paused=!paused;
}
string Queue::label() const{
    if(!active())return {};
    return std::to_string(index+1)+" / "+std::to_string(songs.size())+"  ·  "+songs[index].filename().string();
}
bool Queue::poll(bool ready){
    bool changed=syncRemote();
    if(loading() && result.wait_for(std::chrono::seconds(0))==std::future_status::ready){
        Selection incoming;
        try { incoming=result.get(); } catch(const std::exception&) { error="emptySongs"; return true; }
        if(incoming.files.empty()){error="emptySongs";return true;}
        if(!ready){error="connectionFailed";return true;}
        stop();
        skipped=incoming.skipped;
        songs=std::move(incoming.files);
        start();
        return true;
    }
    if(pid<=0)return changed;
    int status=0;
    auto done=waitpid(pid,&status,WNOHANG);
    if(!done || (done<0 && errno==EINTR))return changed;
    pid=-1;
    paused=false;
    if(done<0 || !WIFEXITED(status) || WEXITSTATUS(status))error="playError";
    if(!ready || ++index>=songs.size())stop();
    else start();
    return true;
}
}
