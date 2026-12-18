#include "edition.h"
#include <cassert>
int main(){
    shelf::Record x,y,z;
    x.indexed=y.indexed=z.indexed=true;
    x.title="First";x.performer="Artist";x.date="1999-01-12";x.plays=3;
    y.title="Second";y.performer="ARTIST";y.date="2001";y.plays=11;
    z.title="1989"; // Album titles alone are not reliable release dates.
    auto grouped=shelf::arrange({z,x,y},1,2,true);
    assert(grouped[0].record.title=="Second" && grouped[1].year=="1999" && grouped.back().group.empty());
    auto byCount=shelf::arrange({x,y,z},7,4,true);
    assert(byCount[0].record.plays==11);
    auto decades=shelf::arrange({y,z,x},6,0,false);
    assert(decades.front().group=="1990–1999" && decades.back().year.empty());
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
    auto albums=shelf::group({"/a/One/CD1/1.wav","/a/One/CD2/2.wav","/a/Two/3.wav"},1);
    assert(albums.size()==2 && albums[0].sides()==3 && albums[0].side(2).size()==1);
    assert(albums[1].size==7 && albums[1].rpm==1);
    auto lp=albums[0];lp.files.assign(16,"/test.wav");lp.durations.assign(16,300);
    lp.plan({16});assert(lp.ends==std::vector<int>({4,8,12,16}));
    lp.damage[1]=3.75;lp.plays=2;assert(shelf::update(lp));
    auto restored=shelf::records().front();assert(restored.damage==lp.damage && restored.plays==2 && restored.ends==lp.ends);
    auto edit=shelf::manual(restored);
    edit.layout="3+5, 6+2";edit.rpm="45";edit.size="10";
    assert(shelf::apply(restored,edit) && restored.rpm==1 && restored.size==10);
    assert(shelf::counts(restored)=="3+5,6+2" && restored.plays==2 && restored.damage[1]==3.75);
    restored.edition="Album · 1970 · 12 inch";shelf::Session library;
    assert(library.edit(restored));
    auto saved=shelf::records().front();
    struct Deck { bool empty=false,flip=false; double exchange=1; int size,rpm,pickup,wear; } deck;
    music::Queue queue;
    library.select(saved,0,deck);
    library.select(saved,1,deck);assert(deck.flip);
    library.select(saved,2,deck);assert(!deck.flip);
    library.select(saved,3,deck);assert(deck.flip);
    shelf::Session reopened;
    reopened.restore(deck,queue);
    assert(reopened.side==3 && queue.active() && !queue.playing() && !deck.empty);
    reopened.eject(deck,queue);
    deck.empty=false;
    reopened.restore(deck,queue);
    assert(deck.empty && !queue.active() && shelf::records().size()==1);
    assert(saved.edition==restored.edition && saved.plays==2 && saved.damage[1]==3.75);
    edit.layout="8+9";assert(!shelf::apply(restored,edit));
    edit.layout="1+0,15";assert(shelf::apply(restored,edit) && restored.side(1).empty());
    std::filesystem::remove_all(tmp);
    g_free(tmp);
}
