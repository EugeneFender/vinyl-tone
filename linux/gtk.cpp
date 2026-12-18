#include <functional>
#include "player.h"
#include "theme.h"
#include "sources.h"
#include "edition.h"
#include "session.h"
#include "presets.h"
#include "help.h"
#include <gtk/gtk.h>
#include <algorithm>
#include <cmath>
#include <fstream>
#include <map>
#include <sstream>
#include <cstring>

using W=GtkWidget*;
using std::string;
static music::Queue tracks;
static shelf::Session library;
static shelf::Editor editor;
static void updateShelfError();
static W openMusic,queueItem,stopItem;
static gboolean media(gpointer);
static W window,status,song,transport[3],deck,curve,ampImage,bars[4];
static Sources sources;
static bool checking;
static W source,output,profile,model,power,eq,amp,color,noise,drive,preset;
static W shape[5],active[5],values[5][3];
static VinylEQBand bands[5];
static Audio *audio;
static bool editing=true,restart=false;
static GKeyFile *config;
static Visual visual;
static W room,cover,pressing;
static music::Player player;
static string assets;
static std::map<string,string> words;
static const char *languages[]={"en","ru","es","zh"};
static int lang;

static const char *t(const char *key){
    auto it=words.find(key);
    return it==words.end()?key:it->second.c_str();
}
static string setting(const char *key,string fallback=""){
    char *s=g_key_file_get_string(config,"General",key,nullptr);
    string result=s?s:fallback;
    g_free(s);
    return result;
}
static int number(const char *key,int fallback,int maximum){
    int n=atoi(setting(key,std::to_string(fallback)).c_str());
    return std::clamp(n,0,maximum);
}
static void put(const char *key,string value){
    g_key_file_set_string(config,"General",key,value.c_str());
}
static W add(W parent,W child,bool expand=false){
    gtk_box_pack_start(GTK_BOX(parent),child,expand,true,0);
    return child;
}
static W box(W parent,bool vertical=false,bool expand=false){
    return add(parent,gtk_box_new(vertical?GTK_ORIENTATION_VERTICAL:GTK_ORIENTATION_HORIZONTAL,7),expand);
}
static W label(W parent,const char *key,bool expand=false){
    W w=add(parent,gtk_label_new(t(key)),expand);
    gtk_label_set_xalign(GTK_LABEL(w),0);
    return w;
}
static int indexOf(W w){ return gtk_combo_box_get_active(GTK_COMBO_BOX(w)); }
static bool on(W w){ return gtk_toggle_button_get_active(GTK_TOGGLE_BUTTON(w)); }
static int percent(W w){ return gtk_range_get_value(GTK_RANGE(w)); }
static void configure(){
    if(editing)return;
    int n=indexOf(model);
    visual.model=std::max(0,n);
    gtk_widget_queue_draw(ampImage);
    audio_disc(audio,visual.rpm,visual.pickup,visual.wear);
    audio_set(audio,on(power),indexOf(profile),percent(color)/100.f,percent(noise)/100.f,
              on(eq)?bands:nullptr,on(amp)?n+1:0,percent(drive)/100.f);
    gtk_widget_set_sensitive(drive,on(amp));
    gtk_widget_queue_draw(curve);
}
static W toggle(W parent,const char *key){
    W row=box(parent);
    gtk_box_set_spacing(GTK_BOX(row),0);
    gtk_style_context_add_class(gtk_widget_get_style_context(row),"linked");
    W off=add(row,gtk_radio_button_new_with_label(nullptr,t("disable")));
    W yes=add(row,gtk_radio_button_new_with_label_from_widget(GTK_RADIO_BUTTON(off),t("enable")));
    for(W w:{off,yes})gtk_toggle_button_set_mode(GTK_TOGGLE_BUTTON(w),false);
    gtk_toggle_button_set_active(GTK_TOGGLE_BUTTON(setting(key,strcmp(key,"power")?"true":"false")=="true"?yes:off),true);
    g_signal_connect(yes,"toggled",G_CALLBACK(+[](W,gpointer){configure();}),nullptr);
    return yes;
}
static W combo(W parent,std::initializer_list<const char*> options,int selected){
    W w=gtk_combo_box_text_new();
    if(parent)add(parent,w);
    for(auto s:options)gtk_combo_box_text_append_text(GTK_COMBO_BOX_TEXT(w),t(s));
    gtk_combo_box_set_active(GTK_COMBO_BOX(w),selected);
    return w;
}
static W slider(W parent,const char *key,const char *store,int initial){
    W row=box(parent);
    gtk_widget_set_size_request(label(row,key),130,-1);
    W w=add(row,gtk_scale_new_with_range(GTK_ORIENTATION_HORIZONTAL,0,100,1),true);
    gtk_scale_set_value_pos(GTK_SCALE(w),GTK_POS_RIGHT);
    g_signal_connect(w,"format-value",G_CALLBACK(+[](GtkScale*,double v,gpointer){
        return g_strdup_printf("%.0f%%",v);
    }),nullptr);
    gtk_range_set_value(GTK_RANGE(w),number(store,initial,100));
    g_signal_connect(w,"value-changed",G_CALLBACK(+[](W,gpointer){configure();}),nullptr);
    return w;
}
static void reconnect(){
    if(editing)return;
    tracks.stop();
    audio_close(audio);
    auto id=gtk_combo_box_get_active_id(GTK_COMBO_BOX(output));
    audio=audio_open(id?id:"");
    configure();
}
static string pulse(const char *command){
    char *out=nullptr;
    int rc=-1;
    g_spawn_command_line_sync(command,&out,nullptr,&rc,nullptr);
    string result=out && !rc?g_strstrip(out):"";
    g_free(out);
    return result;
}
static void refresh(){
    editing=true;
    auto id=gtk_combo_box_get_active_id(GTK_COMBO_BOX(output));
    string target=id?id:pulse("pactl get-default-sink");
    gtk_combo_box_text_remove_all(GTK_COMBO_BOX_TEXT(output));
    std::istringstream stream(pulse("env LC_ALL=C pactl list sinks"));
    string line,name;
    while(std::getline(stream,line)){
        if(line.rfind("\tName: ",0)==0)name=line.substr(7);
        if(line.rfind("\tDescription: ",0)==0 && !name.empty() && name!="vinyl-tone")
            gtk_combo_box_text_append(GTK_COMBO_BOX_TEXT(output),name.c_str(),line.substr(14).c_str());
    }
    if(!gtk_combo_box_set_active_id(GTK_COMBO_BOX(output),target.c_str()))
        gtk_combo_box_set_active(GTK_COMBO_BOX(output),0);
    editing=false;
    reconnect();
}
static void loadBands(){
    editing=true;
    for(int i=0;i<5;i++){
        auto &b=bands[i];
        gtk_toggle_button_set_active(GTK_TOGGLE_BUTTON(active[i]),b.enabled);
        gtk_combo_box_set_active(GTK_COMBO_BOX(shape[i]),b.kind);
        gtk_spin_button_set_value(GTK_SPIN_BUTTON(values[i][0]),b.frequency);
        gtk_spin_button_set_value(GTK_SPIN_BUTTON(values[i][1]),b.gain);
        gtk_spin_button_set_value(GTK_SPIN_BUTTON(values[i][2]),b.q);
    }
    editing=false;
}
static void editBand(W,gpointer data){
    if(editing)return;
    int i=GPOINTER_TO_INT(data);
    auto get=[i](int j){return float(gtk_spin_button_get_value(GTK_SPIN_BUTTON(values[i][j])));};
    bands[i]={indexOf(shape[i]),get(0),get(1),get(2),on(active[i])};
    editing=true;
    gtk_combo_box_set_active(GTK_COMBO_BOX(preset),presetIndex(bands));
    editing=false;
    configure();
}
static gboolean graph(W w,cairo_t *p,gpointer){
    double width=gtk_widget_get_allocated_width(w),h=gtk_widget_get_allocated_height(w);
    double hz[256];float db[256];
    for(int i=0;i<256;i++)hz[i]=20*pow(1000.,i/255.);
    vinyl_eq_response(bands,5,48000,hz,db,256);
    unsigned accent=finishes[visual.skin].trim;
    double r=(accent>>16)/255.,g=(accent>>8&255)/255.,b=(accent&255)/255.;
    cairo_set_source_rgb(p,.09,.10,.16);cairo_paint(p);
    cairo_set_line_width(p,1);
    cairo_set_source_rgb(p,.22,.22,.29);
    for(int f:{50,100,200,500,1000,2000,5000,10000}){
        double x=width*log10(f/20.)/3;
        cairo_move_to(p,x,0);cairo_line_to(p,x,h);
    }
    for(int g:{-12,-6,0,6,12}){
        double y=h*(.5-g/32.);
        cairo_move_to(p,0,y);cairo_line_to(p,width,y);
    }
    cairo_stroke(p);
    cairo_set_source_rgb(p,r,g,b);cairo_set_line_width(p,2);
    for(int i=0;i<256;i++)cairo_line_to(p,i*width/255,h*(.5-db[i]/32));
    cairo_stroke_preserve(p);
    cairo_line_to(p,width,h);cairo_line_to(p,0,h);
    auto gradient=cairo_pattern_create_linear(0,0,0,h);
    cairo_pattern_add_color_stop_rgba(gradient,0,r,g,b,.35);
    cairo_pattern_add_color_stop_rgba(gradient,1,r,g,b,0);
    cairo_set_source(p,gradient);cairo_fill(p);cairo_pattern_destroy(gradient);
    cairo_set_source_rgb(p,.67,.64,.60);
    cairo_set_font_size(p,11);
    for(int f:{50,100,200,500,1000,2000,5000,10000}){
        cairo_move_to(p,width*log10(f/20.)/3+3,h-5);
        cairo_show_text(p,(f<1000?std::to_string(f):std::to_string(f/1000)+"k").c_str());
    }
    cairo_move_to(p,5,14);cairo_show_text(p,"+12");
    cairo_move_to(p,5,h-8);cairo_show_text(p,"−12");
    cairo_set_source_rgb(p,r,g,b);
    for(auto b:bands)if(b.enabled){
        double f=b.frequency;float gain;
        vinyl_eq_response(bands,5,48000,&f,&gain,1);
        cairo_arc(p,width*log10(f/20.)/3,h*(.5-gain/32),4,0,2*M_PI);cairo_fill(p);
    }
    return true;
}
static void equalizer(W parent){
    W row=box(parent);
    gtk_widget_set_name(label(row,"equalizer",true),"heading");
    preset=combo(row,{"eqFlat","eqBass","eqVocals","eqWarm","eqAir","eqRock","eqCustom"},0);
    eq=toggle(row,"eq");
    curve=add(parent,gtk_drawing_area_new());
    gtk_widget_set_size_request(curve,-1,94);
    g_signal_connect(curve,"draw",G_CALLBACK(graph),nullptr);
    W grid=add(parent,gtk_grid_new());
    gtk_grid_set_column_spacing(GTK_GRID(grid),6);
    gtk_grid_set_row_spacing(GTK_GRID(grid),4);
    auto cell=[grid](W w,int x,int y){gtk_grid_attach(GTK_GRID(grid),w,x,y,1,1);};
    int col=1;
    for(auto s:{"eqShape","Hz","dB","Q"})cell(gtk_label_new(t(s)),col++,0);
    for(int i=0;i<5;i++){
        auto key="band"+std::to_string(i);
        VinylEQBand b;
        std::istringstream input(setting(key.c_str()));
        bands[i]=presets[0][i];
        if(input>>b.kind>>b.frequency>>b.gain>>b.q>>b.enabled && b.kind>=0 && b.kind<=2)bands[i]=b;
        active[i]=gtk_check_button_new_with_label(std::to_string(i+1).c_str());
        cell(active[i],0,i+1);
        shape[i]=combo(nullptr,{"eqBell","eqLowShelf","eqHighShelf"},0);
        gtk_widget_set_hexpand(shape[i],true);
        cell(shape[i],1,i+1);
        g_signal_connect(active[i],"toggled",G_CALLBACK(editBand),GINT_TO_POINTER(i));
        g_signal_connect(shape[i],"changed",G_CALLBACK(editBand),GINT_TO_POINTER(i));
        for(int j=0;j<3;j++){
            W spin=values[i][j]=gtk_spin_button_new_with_range(j==0?20:j==1?-12:.25,j==0?20000:j==1?12:8,j==0?10:j==1?.5:.05);
            gtk_spin_button_set_digits(GTK_SPIN_BUTTON(spin),j);
            gtk_entry_set_width_chars(GTK_ENTRY(spin),j==2?4:5);
            cell(spin,j+2,i+1);
            g_signal_connect(spin,"value-changed",G_CALLBACK(editBand),GINT_TO_POINTER(i));
        }
    }
    gtk_combo_box_set_active(GTK_COMBO_BOX(preset),presetIndex(bands));
    g_signal_connect(preset,"changed",G_CALLBACK(+[](W w,gpointer){
        int n=indexOf(w);
        if(editing || n<0 || n>=6)return;
        std::copy_n(presets[n],5,bands);
        loadBands();
        gtk_toggle_button_set_active(GTK_TOGGLE_BUTTON(eq),true);
        configure();
    }),nullptr);
}
static gboolean paint(W w,cairo_t *c,gpointer){
    auto view=w==room?View::Room:w==cover?View::Thumbnail:w==ampImage?View::Amp:View::Deck;
    visual.draw(c,view,gtk_widget_get_allocated_width(w),gtk_widget_get_allocated_height(w));
    return true;
}
static gboolean click(W w,GdkEventButton *e,gpointer){
    if(e->button==3){
        W menu=gtk_menu_new();
        for(int i=0;i<17;i++){
            W item=gtk_check_menu_item_new_with_label(t(discNames[i]));
            gtk_check_menu_item_set_active(GTK_CHECK_MENU_ITEM(item),i==visual.disc);
            g_signal_connect(item,"activate",G_CALLBACK(+[](W,gpointer p){
                visual.disc=GPOINTER_TO_INT(p);gtk_widget_queue_draw(deck);
            }),GINT_TO_POINTER(i));
            gtk_menu_shell_append(GTK_MENU_SHELL(menu),item);
        }
        g_signal_connect_swapped(menu,"selection-done",G_CALLBACK(gtk_widget_destroy),menu);
        gtk_widget_show_all(menu);gtk_menu_popup_at_pointer(GTK_MENU(menu),(GdkEvent*)e);
        return true;
    }
    double width=gtk_widget_get_allocated_width(w),height=gtk_widget_get_allocated_height(w);
    double ratio=std::min(width/460,height/330);
    double x=(e->x-width/2)/ratio,y=(e->y-height/2)/ratio;
    if(hypot(x+47,y)<145)visual.disc=(visual.disc+1)%17;
    else if(x>100)gtk_toggle_button_set_active(GTK_TOGGLE_BUTTON(power),!on(power));
    gtk_widget_queue_draw(w);
    return true;
}
static double lastX,lastY;
static void createRoom(){
    room=gtk_window_new(GTK_WINDOW_TOPLEVEL);
    gtk_window_set_transient_for(GTK_WINDOW(room),GTK_WINDOW(window));
    gtk_window_set_destroy_with_parent(GTK_WINDOW(room),true);
    gtk_widget_add_events(room,GDK_BUTTON_PRESS_MASK|GDK_BUTTON1_MOTION_MASK|GDK_SCROLL_MASK|GDK_SMOOTH_SCROLL_MASK);
    g_signal_connect(room,"draw",G_CALLBACK(paint),nullptr);
    g_signal_connect(room,"delete-event",G_CALLBACK(gtk_widget_hide_on_delete),nullptr);
    g_signal_connect(room,"key-press-event",G_CALLBACK(+[](W w,GdkEventKey *e,gpointer)->gboolean{
        if(e->keyval==GDK_KEY_Escape)gtk_widget_hide(w);
        return true;
    }),nullptr);
    g_signal_connect(room,"button-press-event",G_CALLBACK(+[](W w,GdkEventButton *e,gpointer)->gboolean{
        if(e->type==GDK_2BUTTON_PRESS)gtk_widget_hide(w);
        lastX=e->x;lastY=e->y;return true;
    }),nullptr);
    g_signal_connect(room,"motion-notify-event",G_CALLBACK(+[](W w,GdkEventMotion *e,gpointer)->gboolean{
        if(!(e->state&GDK_BUTTON1_MASK))return false;
        visual.orbit(e->x-lastX,e->y-lastY);lastX=e->x;lastY=e->y;gtk_widget_queue_draw(w);
        return true;
    }),nullptr);
    g_signal_connect(room,"scroll-event",G_CALLBACK(+[](W w,GdkEventScroll *e,gpointer)->gboolean{
        visual.scale(e->direction==GDK_SCROLL_SMOOTH?-e->delta_y:e->direction==GDK_SCROLL_UP?1:-1);
        gtk_widget_queue_draw(w);return true;
    }),nullptr);
}
static gboolean tick(gpointer){
    static gint64 last=g_get_monotonic_time();
    auto now=g_get_monotonic_time();
    double dt=std::min(.1,(now-last)/1e6);last=now;
    int s=audio_status(audio);
    editor.search.poll();
        if(!library.complete())updateShelfError();
    if(library.tick(tracks,visual.wear))configure();
    if(tracks.poll(s>0) || (!tracks.active() && player.changed()))media(nullptr);
    gtk_widget_set_sensitive(openMusic,!tracks.loading());
    auto selected=gtk_combo_box_get_active_id(GTK_COMBO_BOX(source));
    string id=selected?selected:"*";
    if(sources.update(audio,on(power) && s>0,id,checking)){
        auto combo=GTK_COMBO_BOX_TEXT(source);
        auto rows=gtk_combo_box_get_model(GTK_COMBO_BOX(source));
        while(gtk_tree_model_iter_n_children(rows,nullptr)>2)gtk_combo_box_text_remove(combo,2);
        for(auto &app:sources.apps)gtk_combo_box_text_append(combo,app.c_str(),app.c_str());
        gtk_combo_box_set_active_id(GTK_COMBO_BOX(source),id.c_str());
    }
    string msg=t(sources.status(s));
    if(s<0)msg+=" · PipeWire";
    if(tracks.loading())msg=t("readingMusic");
    else if(!tracks.error.empty())msg=t(tracks.error.c_str());
    else if(tracks.skipped)msg+=string(" · ")+t("skippedSongs")+" "+std::to_string(tracks.skipped);
    if(msg!=gtk_label_get_text(GTK_LABEL(status)))gtk_label_set_text(GTK_LABEL(status),msg.c_str());
    float peaks[4];audio_peaks(audio,peaks);
    for(int i=0;i<4;i++){
        auto b=GTK_PROGRESS_BAR(bars[i]);
        double v=1+log10(std::max(.001f,peaks[i]))/3.;
        gtk_progress_bar_set_fraction(b,std::clamp(std::max(v,gtk_progress_bar_get_fraction(b)-.033),0.,1.));
    }
    if(indexOf(pressing)!=visual.disc)gtk_combo_box_set_active(GTK_COMBO_BOX(pressing),visual.disc);
    bool sweeping=visual.brush>=0 || visual.exchange<1;
    double before=visual.arm;
    auto prior=visual.art;
    if(visual.tick(dt,s==2,on(power),on(amp),std::max(peaks[2],peaks[3]))){
        if(s==2 && on(power))visual.angle=audio_turn(audio)*6.283185307179586;
        if(gtk_widget_get_visible(room))gtk_widget_queue_draw(room);
        else {
            if(sweeping || before!=visual.arm || s==2 || prior!=visual.art || visual.disc==7)gtk_widget_queue_draw(deck);
            gtk_widget_queue_draw(ampImage);
            if(prior!=visual.art)gtk_widget_queue_draw(cover);
        }
    }
    return true;
}
static void updateKeys(){
    for(int i=0;i<3;i++)gtk_widget_set_sensitive(transport[i],tracks.active()?tracks.can(i-1):player.available());
    bool playing=tracks.active()?tracks.playing():player.playing;
    auto icon=playing?"media-playback-pause-symbolic":"media-playback-start-symbolic";
    auto image=gtk_button_get_image(GTK_BUTTON(transport[1]));
    gtk_image_set_from_icon_name(GTK_IMAGE(image),icon,GTK_ICON_SIZE_BUTTON);
    gtk_widget_set_tooltip_text(transport[1],t(playing?"pause":"play"));
    atk_object_set_name(gtk_widget_get_accessible(transport[1]),t(playing?"pause":"play"));
    gtk_widget_set_sensitive(queueItem,tracks.active());
    gtk_widget_set_sensitive(stopItem,tracks.active());
}
static void chooseMusic(W,gpointer data){
    auto kind=music::Kind(GPOINTER_TO_INT(data));
    auto action=kind==music::Folder?GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER:GTK_FILE_CHOOSER_ACTION_OPEN;
    auto picker=gtk_file_chooser_native_new(t("openMusic"),GTK_WINDOW(window),action,nullptr,nullptr);
    auto chooser=GTK_FILE_CHOOSER(picker);
    gtk_file_chooser_set_select_multiple(chooser,kind==music::Tracks);
    if(kind!=music::Folder){
        auto filter=gtk_file_filter_new();
        gtk_file_filter_set_name(filter,t(kind==music::Playlist?"playlistChoice":"filesChoice"));
        if(kind==music::Playlist){
            for(auto glob:{"*.m3u","*.m3u8","*.pls","*.M3U","*.M3U8","*.PLS"})gtk_file_filter_add_pattern(filter,glob);
        }else gtk_file_filter_add_mime_type(filter,"audio/*");
        gtk_file_chooser_add_filter(chooser,filter);
    }
    if(gtk_native_dialog_run(GTK_NATIVE_DIALOG(picker))==GTK_RESPONSE_ACCEPT){
        auto names=gtk_file_chooser_get_filenames(chooser);
        music::Files paths;
        for(auto n=names;n;n=n->next)paths.emplace_back((char*)n->data);
        g_slist_free_full(names,g_free);
        if(!tracks.loading()){library.reset();visual.empty=false;visual.size=12;}
    tracks.open(kind,std::move(paths));
    }
    g_object_unref(picker);
}
static void showQueue(W,gpointer){
    W dialog=gtk_dialog_new_with_buttons(t("playQueue"),GTK_WINDOW(window),GTK_DIALOG_MODAL,
        t("stopQueue"),GTK_RESPONSE_REJECT,nullptr);
    gtk_window_set_default_size(GTK_WINDOW(dialog),420,400);
    W scroll=gtk_scrolled_window_new(nullptr,nullptr);
    add(gtk_dialog_get_content_area(GTK_DIALOG(dialog)),scroll,true);
    W list=gtk_list_box_new();
    gtk_container_add(GTK_CONTAINER(scroll),list);
    for(const auto &file:tracks.files()){
        W name=gtk_label_new(file.filename().c_str());
        gtk_label_set_ellipsize(GTK_LABEL(name),PANGO_ELLIPSIZE_END);
        gtk_widget_set_margin_top(name,7);
        gtk_widget_set_margin_bottom(name,7);
        gtk_container_add(GTK_CONTAINER(list),name);
    }
    gtk_list_box_select_row(GTK_LIST_BOX(list),gtk_list_box_get_row_at_index(GTK_LIST_BOX(list),tracks.current()));
    g_signal_connect(list,"row-activated",G_CALLBACK(+[](GtkListBox*,GtkListBoxRow *row,gpointer d){
        tracks.select(gtk_list_box_row_get_index(row));
        gtk_dialog_response(GTK_DIALOG(d),GTK_RESPONSE_OK);
    }),dialog);
    gtk_widget_show_all(dialog);
    if(gtk_dialog_run(GTK_DIALOG(dialog))==GTK_RESPONSE_REJECT)tracks.stop();
    gtk_widget_destroy(dialog);
    media(nullptr);
}
static W menuEntry(W parent,const char *title,std::function<void()> action={}){
    W item=gtk_menu_item_new_with_label(title);
    gtk_menu_shell_append(GTK_MENU_SHELL(parent),item);
    using Action=std::function<void()>;
    if(action)g_signal_connect_data(item,"activate",G_CALLBACK(+[](W,gpointer p){
        auto callback=*static_cast<Action*>(p);
        callback();
    }),new Action(std::move(action)),+[](gpointer p,GClosure*){delete static_cast<Action*>(p);},G_CONNECT_DEFAULT);
    return item;
}
static W submenu(W menu,const char *name){
    W sub=gtk_menu_new();
    gtk_menu_item_set_submenu(GTK_MENU_ITEM(menuEntry(menu,name)),sub);
    return sub;
}
static void updateShelfError(){
    W dialog=gtk_message_dialog_new(GTK_WINDOW(window),GTK_DIALOG_MODAL,GTK_MESSAGE_ERROR,GTK_BUTTONS_CLOSE,"%s",t("recordError"));
    gtk_dialog_run(GTK_DIALOG(dialog));gtk_widget_destroy(dialog);
}
static void editRecord(shelf::Record r){
    editor.tr=[](auto key){return string(t(key));};
    editor.choose=[](string title,auto items){
        W dlg=gtk_dialog_new_with_buttons(t("edTitle"),GTK_WINDOW(window),GTK_DIALOG_MODAL,t("cancelRecord"),GTK_RESPONSE_CANCEL,nullptr);
        W box=gtk_dialog_get_content_area(GTK_DIALOG(dlg));
        gtk_container_set_border_width(GTK_CONTAINER(box),12);
        W heading=gtk_label_new(title.c_str());
        gtk_label_set_line_wrap(GTK_LABEL(heading),true);
        gtk_label_set_max_width_chars(GTK_LABEL(heading),58);
        gtk_box_pack_start(GTK_BOX(box),heading,false,false,10);
        W scroll=gtk_scrolled_window_new(nullptr,nullptr);
        gtk_widget_set_size_request(scroll,440,270);
        gtk_container_add(GTK_CONTAINER(box),scroll);
        W list=gtk_list_box_new();gtk_container_add(GTK_CONTAINER(scroll),list);
        for(auto &item:items){
            W label=gtk_label_new(item.c_str());
            gtk_label_set_xalign(GTK_LABEL(label),0);
            gtk_label_set_line_wrap(GTK_LABEL(label),true);
            gtk_label_set_max_width_chars(GTK_LABEL(label),55);
            gtk_widget_set_margin_top(label,8);gtk_widget_set_margin_bottom(label,8);
            gtk_container_add(GTK_CONTAINER(list),label);
        }
        g_signal_connect(list,"row-activated",G_CALLBACK(+[](W,GtkListBoxRow *row,gpointer d){
            gtk_dialog_response(GTK_DIALOG(d),gtk_list_box_row_get_index(row));
        }),dlg);
        gtk_widget_show_all(dlg);int result=gtk_dialog_run(GTK_DIALOG(dlg));
        gtk_widget_destroy(dlg);return result;
    };
    editor.input=[](string title,string &value,string *artist){
        W dlg=gtk_dialog_new_with_buttons(t("edTitle"),GTK_WINDOW(window),GTK_DIALOG_MODAL,t("cancelRecord"),GTK_RESPONSE_CANCEL,"OK",GTK_RESPONSE_OK,nullptr);
        W box=gtk_dialog_get_content_area(GTK_DIALOG(dlg));
        gtk_container_set_border_width(GTK_CONTAINER(box),16);gtk_box_set_spacing(GTK_BOX(box),8);
        W hint=gtk_label_new(title.c_str());
        gtk_label_set_line_wrap(GTK_LABEL(hint),true);
        gtk_label_set_max_width_chars(GTK_LABEL(hint),50);
        gtk_container_add(GTK_CONTAINER(box),hint);
        auto add=[&](const char *name,const string &text){
            gtk_container_add(GTK_CONTAINER(box),gtk_label_new(t(name)));
            W field=gtk_entry_new();gtk_entry_set_text(GTK_ENTRY(field),text.c_str());
            gtk_container_add(GTK_CONTAINER(box),field);return field;
        };
        W field=add(artist?"edAlbum":"edSides",value),credit=artist?add("edArtist",*artist):nullptr;
        gtk_widget_show_all(dlg);
        bool ok=gtk_dialog_run(GTK_DIALOG(dlg))==GTK_RESPONSE_OK;
        value=gtk_entry_get_text(GTK_ENTRY(field));
        if(artist)*artist=gtk_entry_get_text(GTK_ENTRY(credit));
        gtk_widget_destroy(dlg);return ok;
    };
    editor.alert=[](string msg){
        W dlg=gtk_message_dialog_new(GTK_WINDOW(window),GTK_DIALOG_MODAL,GTK_MESSAGE_INFO,GTK_BUTTONS_CLOSE,"%s",msg.c_str());
        gtk_dialog_run(GTK_DIALOG(dlg));gtk_widget_destroy(dlg);
    };
    editor.save=[](auto &record){
        if(library.current.title==record.title){
            if(tracks.active() || tracks.loading())return false;
            library.reset();
        }
        return library.edit(record);
    };
    editor.open(r);
}
static void fillShelf(W menu,gpointer){
    GList *children=gtk_container_get_children(GTK_CONTAINER(menu));
    for(auto p=children;p;p=p->next)gtk_widget_destroy(GTK_WIDGET(p->data));
    g_list_free(children);
    W save=menuEntry(menu,t("storeRecord"),[]{
        if(!tracks.active())return;
        W dialog=gtk_dialog_new_with_buttons(t("storeRecord"),GTK_WINDOW(window),GTK_DIALOG_MODAL,
            t("cancelRecord"),GTK_RESPONSE_CANCEL,"OK",GTK_RESPONSE_OK,nullptr);
        W entry=gtk_entry_new();
        gtk_entry_set_text(GTK_ENTRY(entry),tracks.files().front().stem().c_str());
        gtk_container_add(GTK_CONTAINER(gtk_dialog_get_content_area(GTK_DIALOG(dialog))),entry);
        gtk_widget_show_all(dialog);
        auto record=shelf::Record{"",tracks.files(),visual.rpm,visual.pickup,visual.wear};
        if(gtk_dialog_run(GTK_DIALOG(dialog))==GTK_RESPONSE_OK){
            record.title=gtk_entry_get_text(GTK_ENTRY(entry));if(!record.title.empty())library.import(record.files,visual.pickup,record.title);
        }
        gtk_widget_destroy(dialog);
    });
    gtk_widget_set_sensitive(save,tracks.active());
    W split=menuEntry(menu,t("splitQueue"),[]{library.import(tracks.files(),visual.pickup);});
    gtk_widget_set_sensitive(split,tracks.active() && !library.pending.valid());
    menuEntry(menu,t("cleanSurface"),[]{library.clean();visual.wear=0;visual.brush=0;configure();});
    library.flush();
    int group=number("shelfGroup",7,7),order=number("shelfSort",0,5);
    bool reverse=number("shelfReverse",0,1);
    auto choices=[&](const char *key,auto &options,int selected){
        W child=submenu(menu,t(key));
        for(int n:options){
            auto label=string(n==selected?"✓  ":"    ")+t(shelf::fields[n]);
            menuEntry(child,label.c_str(),[key,n]{put(key,std::to_string(n));});
        }
        return child;
    };
    choices("shelfGroup",shelf::grouping,group);
    W sorting=choices("shelfSort",shelf::ordering,order);
    auto direction=string(reverse?"✓  ":"    ")+t("shelfReverse");
    menuEntry(sorting,direction.c_str(),[reverse]{put("shelfReverse",reverse?"0":"1");});
    W section=menu;
    string last;
    for(auto &entry:shelf::arrange(shelf::records(),group,order,reverse)){
        auto &r=entry.record;
        if(group!=7 && (section==menu || last!=entry.groupKey)){
            last=entry.groupKey;
            section=submenu(menu,entry.group.empty()?t("shelfUnknown"):entry.group.c_str());
        }
        W row=menuEntry(section,"");
        gtk_widget_destroy(gtk_bin_get_child(GTK_BIN(row)));
        W line=gtk_box_new(GTK_ORIENTATION_HORIZONTAL,12);
        if(auto img=gdk_pixbuf_new_from_file_at_scale(r.thumbnail().c_str(),44,44,true,nullptr)){
            gtk_container_add(GTK_CONTAINER(line),gtk_image_new_from_pixbuf(img));
            g_object_unref(img);
        }
        gtk_container_add(GTK_CONTAINER(line),gtk_label_new(((entry.year.empty()?"":entry.year+" · ")+r.label()).c_str()));
        gtk_container_add(GTK_CONTAINER(row),line);
        W sub=gtk_menu_new();
        gtk_menu_item_set_submenu(GTK_MENU_ITEM(row),sub);
        for(int i=0;i<r.sides();i++)
            if(r.end(i)!=r.end(i-1))menuEntry(sub,(std::to_string(i/2+1)+" · "+std::string(1,char(65+i))).c_str(),[r,i]{
                if(tracks.loading())return;
        library.select(r,i,visual);
                configure();tracks.open(music::Tracks,r.side(i));media(nullptr);
            });
        W edit=menuEntry(sub,t("edTitle"),[r]{editRecord(r);});
        gtk_widget_set_sensitive(edit,library.current.title!=r.title || (!tracks.active() && !tracks.loading()));
        menuEntry(sub,t("listenLog"),[r]{
            W dialog=gtk_dialog_new_with_buttons(t("listenLog"),GTK_WINDOW(window),GTK_DIALOG_MODAL,"OK",GTK_RESPONSE_OK,nullptr);
            W scroll=gtk_scrolled_window_new(nullptr,nullptr);
            gtk_widget_set_size_request(scroll,420,320);
            gtk_container_add(GTK_CONTAINER(scroll),gtk_label_new(r.history.empty()?"—":r.history.c_str()));
            gtk_container_add(GTK_CONTAINER(gtk_dialog_get_content_area(GTK_DIALOG(dialog))),scroll);
            gtk_widget_show_all(dialog);gtk_dialog_run(GTK_DIALOG(dialog));gtk_widget_destroy(dialog);
        });
        menuEntry(sub,t("removeRecord"),[r]{
            if(library.current.title==r.title)library.reset();
            if(!shelf::update({r.title,{},0,0,0}))updateShelfError();
        });
    }
    gtk_container_foreach(GTK_CONTAINER(menu),+[](W w,gpointer){gtk_widget_show_all(w);},nullptr);
}
static void addDiscMenus(W menu){
    W collection=submenu(menu,t("recordShelf"));
    g_signal_connect(collection,"show",G_CALLBACK(fillShelf),nullptr);
    auto options=[menu](const char *title,auto &labels,int &value,bool wear=false){
        W sub=submenu(menu,title);
        int i=0;
        for(auto label:labels){
            int n=wear?shelf::wearValues[i]:i;
            menuEntry(sub,label,[&value,n]{value=n;configure();});
            ++i;
        }
    };
    options("RPM",shelf::speeds,visual.rpm);
    options("MM / MC",shelf::pickups,visual.pickup);
    options(t("recordWear"),shelf::wears,visual.wear,true);
}
static void musicMenu(W row){
    openMusic=add(row,gtk_menu_button_new());
    gtk_button_set_label(GTK_BUTTON(openMusic),t("openMusic"));
    W menu=gtk_menu_new();
    int i=0;
    for(auto key:{"filesChoice","folderChoice","playlistChoice","playQueue","stopQueue"}){
        W item=gtk_menu_item_new_with_label(t(key));
        gtk_menu_shell_append(GTK_MENU_SHELL(menu),item);
        if(i<3)g_signal_connect(item,"activate",G_CALLBACK(chooseMusic),GINT_TO_POINTER(i));
        else if(i==3){
            queueItem=item;
            g_signal_connect(item,"activate",G_CALLBACK(showQueue),nullptr);
        }else{
            stopItem=item;
            g_signal_connect(item,"activate",G_CALLBACK(+[](W,gpointer){tracks.stop();media(nullptr);}),nullptr);
        }
        i++;
    }
    addDiscMenus(menu);
    gtk_widget_show_all(menu);
    gtk_menu_button_set_popup(GTK_MENU_BUTTON(openMusic),menu);
}

static void artwork(const string &url,const string &file=""){
    auto old=visual.art;
    visual.artwork(url,file);
    if(old!=visual.art)for(W w:{cover,deck,room})gtk_widget_queue_draw(w);
}
static gboolean media(gpointer){
    if(tracks.active()){
        artwork("",tracks.files()[tracks.current()].string());
        gtk_label_set_text(GTK_LABEL(song),tracks.label().c_str());
        updateKeys();
        return true;
    }
    player.refresh();
    artwork(player.art);
    gtk_label_set_text(GTK_LABEL(song),player.title.empty()?t("nowPlaying"):player.title.c_str());
    updateKeys();
    return true;
}
static void sendAction(W w,gpointer action){
    if(tracks.active()){
        tracks.control(w==transport[0]?-1:w==transport[2]?1:0);
        media(nullptr);
        return;
    }
    player.send((const char*)action);
}
static void applySkin(){
    static auto css=gtk_css_provider_new();
    auto style=theme(R"(
        window {background:#191b1e;color:#f2efe8}
        #state {color:#abcabb}
        #heading {font-weight:bold;font-size:15px}
        #card {padding:10px 14px;background:#232529;border:1px solid #383b40;border-radius:10px}
        button,spinbutton {background:#303338;color:#f2efe8;border:1px solid #45484d;box-shadow:none;text-shadow:none;min-height:26px;padding:0 9px}
        button:hover {border-color:#da9e61}
        button:disabled {color:#85898c}
        spinbutton {padding:0}
        spinbutton entry {min-height:26px;padding:0 5px;color:#f2efe8}
        spinbutton button {border-width:0 0 0 1px;min-width:16px;padding:0 3px}
        button:checked,check:checked,scale highlight,progressbar progress {background:#edac6d;color:#21190f;border-color:#edac6d}
        button:checked {font-weight:bold}
        scale slider {background:#f6e5c9;border:0;min-width:14px;min-height:14px;margin:-5px}
        scale trough,progressbar trough {background:#424447;border:0}
     )",visual.skin);
    gtk_css_provider_load_from_data(css,style.c_str(),-1,nullptr);
    static bool registered=false;
    if(!registered)gtk_style_context_add_provider_for_screen(gdk_screen_get_default(),GTK_STYLE_PROVIDER(css),GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
    registered=true;

}
static void build(){
    window=gtk_window_new(GTK_WINDOW_TOPLEVEL);
    gtk_window_set_title(GTK_WINDOW(window),"Vinyl Tone");
    gtk_window_set_default_size(GTK_WINDOW(window),1090,710);
    gtk_window_set_icon_name(GTK_WINDOW(window),"vinyl-tone");
    gtk_container_set_border_width(GTK_CONTAINER(window),16);
    W root=gtk_box_new(GTK_ORIENTATION_VERTICAL,10);
    gtk_container_add(GTK_CONTAINER(window),root);
    W header=box(root);
    gtk_label_set_markup(GTK_LABEL(label(header,"")),"<span font='Serif Bold 19'>Vinyl Tone   </span>");
    status=label(header,"connecting",true);
    createRoom();
    W scene=gtk_button_new_with_label("3D");
    gtk_widget_set_tooltip_text(scene,t("roomTitle"));
    g_signal_connect(scene,"clicked",G_CALLBACK(+[](W,gpointer){
        gtk_window_fullscreen(GTK_WINDOW(room));gtk_widget_show(room);
    }),nullptr);
    W skins=combo(nullptr,{skinNames[0],skinNames[1],skinNames[2],skinNames[3],skinNames[4]},visual.skin);
    gtk_widget_set_tooltip_text(skins,t("appearance"));
    g_signal_connect(skins,"changed",G_CALLBACK(+[](W w,gpointer){
        visual.skin=indexOf(w);applySkin();gtk_widget_queue_draw(window);
    }),nullptr);
    W language=combo(header,{"English","Русский","Español","简体中文"},lang);
    g_signal_connect(language,"changed",G_CALLBACK(+[](W w,gpointer){
        put("language",languages[indexOf(w)]);restart=true;gtk_main_quit();
    }),nullptr);
    W help=add(header,gtk_button_new_with_label("?"));
    g_signal_connect(help,"clicked",G_CALLBACK(+[](W,gpointer){
        W d=gtk_message_dialog_new(GTK_WINDOW(window),GTK_DIALOG_MODAL,GTK_MESSAGE_INFO,GTK_BUTTONS_CLOSE,"%s",helpHeading);
        gtk_message_dialog_format_secondary_text(GTK_MESSAGE_DIALOG(d),"%s",helpText[lang]);
        gtk_dialog_run(GTK_DIALOG(d));gtk_widget_destroy(d);
    }),nullptr);
    label(header,"processing");power=toggle(header,"power");
    gtk_widget_set_name(status,"state");
    W route=box(root);
    gtk_box_set_spacing(GTK_BOX(route),12);
    gtk_widget_set_name(label(route,"source"),"heading");
    source=add(route,gtk_combo_box_text_new(),true);
    gtk_combo_box_text_append(GTK_COMBO_BOX_TEXT(source),"*",t("systemAudio"));
    gtk_combo_box_text_append(GTK_COMBO_BOX_TEXT(source),"",t("localOnly"));
    auto choice=setting("source","*");
    if(!choice.empty() && choice!="*")gtk_combo_box_text_append(GTK_COMBO_BOX_TEXT(source),choice.c_str(),choice.c_str());
    gtk_combo_box_set_active_id(GTK_COMBO_BOX(source),choice.c_str());
    label(route,"  →  ");
    W columns=box(root,false,true);
    gtk_box_set_spacing(GTK_BOX(columns),18);
    W left=box(columns,true,true),right=box(columns,true,true);
    W appearance=box(left);
    gtk_widget_set_name(label(appearance,"appearance",true),"heading");
    add(appearance,skins);
    pressing=add(appearance,gtk_combo_box_text_new());
    for(auto key:discNames)gtk_combo_box_text_append_text(GTK_COMBO_BOX_TEXT(pressing),t(key));
    gtk_combo_box_set_active(GTK_COMBO_BOX(pressing),visual.disc);
    g_signal_connect(pressing,"changed",G_CALLBACK(+[](W w,gpointer){
        visual.disc=indexOf(w);gtk_widget_queue_draw(deck);
    }),nullptr);
    add(appearance,scene);
    deck=add(left,gtk_drawing_area_new(),true);
    gtk_widget_set_size_request(deck,425,220);
    gtk_widget_add_events(deck,GDK_BUTTON_PRESS_MASK);
    g_signal_connect(deck,"draw",G_CALLBACK(paint),nullptr);
    g_signal_connect(deck,"button-press-event",G_CALLBACK(click),nullptr);
    W row=box(left);
    cover=add(row,gtk_drawing_area_new());
    gtk_widget_set_size_request(cover,36,36);
    g_signal_connect(cover,"draw",G_CALLBACK(paint),nullptr);
    song=label(row,"nowPlaying",true);
    gtk_label_set_ellipsize(GTK_LABEL(song),PANGO_ELLIPSIZE_END);
    gtk_label_set_max_width_chars(GTK_LABEL(song),24);
    musicMenu(row);
    const char *actions[]={"Previous","PlayPause","Next"};
    const char *icons[]={"media-skip-backward-symbolic","media-playback-start-symbolic","media-skip-forward-symbolic"};
    for(int i=0;i<3;i++){
        transport[i]=add(row,gtk_button_new_from_icon_name(icons[i],GTK_ICON_SIZE_BUTTON));
        gtk_widget_set_sensitive(transport[i],false);
        g_signal_connect(transport[i],"clicked",G_CALLBACK(sendAction),(gpointer)actions[i]);
    }
    W vinyl=box(left,true);
    gtk_widget_set_name(vinyl,"card");
    row=box(vinyl);gtk_widget_set_name(label(row,"vinyl",true),"heading");
    profile=combo(row,{"hiFi","warm","vintage"},number("profile",1,2));
    color=slider(vinyl,"coloration","color",65);
    noise=slider(vinyl,"recordNoise","noise",15);
    row=route;gtk_widget_set_name(label(row,"meterOutput"),"heading");
    output=add(row,gtk_combo_box_text_new(),true);
    for(auto control:{output,source}){
    auto cells=gtk_cell_layout_get_cells(GTK_CELL_LAYOUT(control));
    if(cells)g_object_set(cells->data,"ellipsize",PANGO_ELLIPSIZE_END,"width-chars",18,nullptr);
    g_list_free(cells);
    }
    W reload=add(row,gtk_button_new_from_icon_name("view-refresh-symbolic",GTK_ICON_SIZE_BUTTON));
    g_signal_connect(reload,"clicked",G_CALLBACK(+[](W,gpointer){refresh();}),nullptr);
    g_signal_connect(output,"changed",G_CALLBACK(+[](W,gpointer){reconnect();}),nullptr);
    W filters=box(right,true),tube=box(right,true,true);
    for(auto section:{filters,tube})gtk_widget_set_name(section,"card");
    equalizer(filters);
    row=box(tube);gtk_widget_set_name(label(row,"ampTitle",true),"heading");
    model=combo(row,{"300B SET","KT88 Push-Pull","EL84 Chime","6L6 Reserve","6V6 Velvet"},number("model",0,4));
    amp=toggle(row,"amp");
    ampImage=add(tube,gtk_drawing_area_new(),true);
    gtk_widget_set_size_request(ampImage,-1,128);
    g_signal_connect(ampImage,"draw",G_CALLBACK(paint),nullptr);
    drive=slider(tube,"ampDrive","drive",45);
    for(auto w:{model,profile})g_signal_connect(w,"changed",G_CALLBACK(+[](W,gpointer){configure();}),nullptr);
    row=box(right);
    for(int i:{0,2}){
        label(row,i?"meterOutput":"meterInput");
        W pair=box(row,true,true);
        gtk_widget_set_valign(pair,GTK_ALIGN_CENTER);
        for(int j=0;j<2;j++)bars[i+j]=add(pair,gtk_progress_bar_new());
    }
    loadBands();
    g_signal_connect(window,"delete-event",G_CALLBACK(+[](W,GdkEvent*,gpointer)->gboolean{gtk_main_quit();return true;}),nullptr);
}
static int result=0;
static gboolean screenshot(gpointer){
    W window=gtk_widget_get_visible(room)?room : ::window;
    auto image=gdk_pixbuf_get_from_window(gtk_widget_get_window(window),0,0,
        gtk_widget_get_allocated_width(window),gtk_widget_get_allocated_height(window));
    result=image && gdk_pixbuf_save(image,"window.png","png",nullptr,nullptr)?0:2;
    if(image)g_object_unref(image);
    gtk_main_quit();
    return false;
}
int main(int argc,char **argv){
    if(argc==2 && !strcmp(argv[1],"--probe"))return gtk_init_check(&argc,&argv)?0:1;
    if(!lock_session())return 1;
    gtk_init(&argc,&argv);
    checking=argc==2 && !strcmp(argv[1],"--check-ui");
    g_object_set(gtk_settings_get_default(),"gtk-application-prefer-dark-theme",true,nullptr);
    g_set_application_name("Vinyl Tone");
    char *exe=g_file_read_link("/proc/self/exe",nullptr);
    char *dir=g_path_get_dirname(exe);
    assets=string(dir)+"/../share/vinyl-tone/";
    g_free(dir);
    auto folder=string(g_get_user_config_dir())+"/VinylTone";
    auto file=folder+"/vinyl-tone.conf";
    config=g_key_file_new();
    g_key_file_load_from_file(config,file.c_str(),G_KEY_FILE_NONE,nullptr);
    auto code=setting("language",string(g_get_language_names()[0]).substr(0,2));
    for(int i=0;i<4;i++)if(code==languages[i])lang=i;
    std::ifstream strings(assets+(lang==3?"zh-Hans":languages[lang])+".strings");
    string line;
    while(std::getline(strings,line)){
        auto pos=line.find("\" = \"");
        if(pos!=string::npos && line.size()>=pos+7)words[line.substr(1,pos-1)]=line.substr(pos+5,line.size()-pos-7);
    }
    visual.disc=number("pressing",0,16);
    visual.rpm=number("rpm",0,2);
    visual.pickup=number("pickup",1,2);
    visual.wear=number("wear",28,100);
    visual.skin=number("skin",0,4);
    applySkin();
    build();refresh();library.restore(visual,tracks);configure();tick(nullptr);media(nullptr);
    g_signal_connect(window,"key-press-event",G_CALLBACK(+[](W,GdkEventKey *key,gpointer)->gboolean{
        if((key->state&GDK_CONTROL_MASK) && key->keyval==GDK_KEY_e){
            library.eject(visual,tracks);media(nullptr);gtk_widget_queue_draw(deck);return TRUE;
        }
        return FALSE;
    }),nullptr);
    gtk_widget_show_all(window);
    g_timeout_add(33,tick,nullptr);
    g_timeout_add(1500,media,nullptr);
    if(checking){
        if(g_getenv("VT_CHECK_ROOM")){
            gtk_window_resize(GTK_WINDOW(room),1080,640);gtk_widget_show(room);
        }
        g_timeout_add(1100,screenshot,nullptr);
    }
    gtk_main();
    tracks.stop();
    audio_close(audio);
    if(auto id=gtk_combo_box_get_active_id(GTK_COMBO_BOX(source)))put("source",id);
    put("power",on(power)?"true":"false");put("eq",on(eq)?"true":"false");put("amp",on(amp)?"true":"false");
    put("rpm",std::to_string(visual.rpm));
    put("pickup",std::to_string(visual.pickup));
    put("wear",std::to_string(visual.wear));
    put("profile",std::to_string(indexOf(profile)));put("model",std::to_string(indexOf(model)));
    put("skin",std::to_string(visual.skin));
    put("pressing",std::to_string(visual.disc));put("color",std::to_string(percent(color)));
    put("noise",std::to_string(percent(noise)));put("drive",std::to_string(percent(drive)));
    for(int i=0;i<5;i++){
        auto &b=bands[i];
        std::ostringstream out;
        out<<b.kind<<" "<<b.frequency<<" "<<b.gain<<" "<<b.q<<" "<<b.enabled;
        put(("band"+std::to_string(i)).c_str(),out.str());
    }
    g_mkdir_with_parents(folder.c_str(),0700);
    if(!g_key_file_save_to_file(config,file.c_str(),nullptr))g_warning("Cannot save settings");
    if(restart){execv(exe,argv);return 1;}
    return result;
}
