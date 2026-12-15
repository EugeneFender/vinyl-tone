#pragma once
#include <memory>
#include <string>

namespace music {
// One snapshot for transport commands, artwork, title and the play/pause button.
class Player {
    struct Session;
    std::unique_ptr<Session> session;
    std::string service;
public:
    Player();
    ~Player();
    std::string title,art;
    bool playing=false;
    bool available() const {return !service.empty();}
    bool changed();
    void refresh();
    void send(const char *action);
};
}
