#pragma once
#include <filesystem>
#include <future>
#include <memory>
#include <vector>
#include <string>
#include <sys/types.h>

namespace music {
using Path = std::filesystem::path;
using Files = std::vector<Path>;
struct Selection { Files files; size_t skipped=0; };
enum Kind { Tracks, Folder, Playlist };
Selection scan(Kind kind, Files paths);

struct Remote;
class Queue {
    std::unique_ptr<Remote> remote;
    bool syncRemote();
    pid_t pid=-1;
    bool paused=false;
    size_t index=0;
    Files songs;
    std::future<Selection> result;
    void terminate();
    void start();
public:
    Queue();
    ~Queue();
    bool active() const { return !songs.empty(); }
    bool loading() const { return result.valid(); }
    bool playing() const { return pid>0 && !paused; }
    bool can(int delta) const;
    const Files &files() const { return songs; }
    size_t current() const { return index; }
    std::string label() const;
    std::string error;
    size_t skipped=0;
    void mount(Files files){stop();songs=std::move(files);}
    void open(Kind kind,Files files);
    void select(size_t i);
    void control(int delta);
    void stop();
    bool poll(bool ready);
};
}
