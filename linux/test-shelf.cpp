#include "shelf.h"
#include <cassert>
int main(){
    auto tmp=g_dir_make_tmp("collection-XXXXXX",nullptr);
    assert(tmp);
    g_setenv("XDG_DATA_HOME",tmp,true);
    music::Files tracks={"/tmp/1;2.flac","/tmp/1;2.flac","/tmp/Шум.wav"};
    assert(shelf::update({"Моя пластинка",tracks,2,1,60}));
    auto records=shelf::records();
    assert(records.size()==1);
    auto &r=records.front();
    assert(r.files==tracks && r.rpm==2 && r.pickup==1 && r.wear==60);
    assert(r.side(false).size()==2 && r.side(true)==music::Files{tracks.back()});
    assert(shelf::update({r.title,{},0,0,0}) && shelf::records().empty());
    std::filesystem::remove_all(tmp);
    g_free(tmp);
}
