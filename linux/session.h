#pragma once
#include <cstdlib>
#include <string>
#include <sys/file.h>
#include <fcntl.h>
#include <unistd.h>

inline bool lock_session() {
    auto runtime=getenv("XDG_RUNTIME_DIR");
    if(!runtime || !*runtime) return true;
    // Keep the descriptor until exit. Stale files do not hold advisory locks.
    static int fd=open((std::string(runtime)+"/vinyl-tone.lock").c_str(),
                       O_CREAT|O_RDWR|O_CLOEXEC|O_NOFOLLOW,0600);
    return fd>=0 && flock(fd,LOCK_EX|LOCK_NB)==0;
}
