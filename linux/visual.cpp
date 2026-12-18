#include <array>
#include "visual.h"
#include <algorithm>
#include <cmath>
#include <random>
#include <vector>
using namespace std;
using C=cairo_t*;
constexpr double tau=2*M_PI;
static void color(C c,unsigned v,double a=1){
    cairo_set_source_rgba(c,(v>>16)/255.,((v>>8)&255)/255.,(v&255)/255.,a);
}
static void disk(C c,double x,double y,double r,unsigned v,double a=1){
    cairo_arc(c,x,y,r,0,tau);color(c,v,a);cairo_fill(c);
}
static void ring(C c,double x,double y,double r,double width,unsigned v,double a=1){
    cairo_arc(c,x,y,r,0,tau);color(c,v,a);cairo_set_line_width(c,width);cairo_stroke(c);
}
static void line(C c,double x,double y,double u,double v,double w,unsigned ink,double a=1){
    cairo_move_to(c,x,y);cairo_line_to(c,u,v);color(c,ink,a);cairo_set_line_width(c,w);cairo_stroke(c);
}
static void box(C c,double x,double y,double w,double h,double r=0){
    if(!r){cairo_rectangle(c,x,y,w,h);return;}
    cairo_new_sub_path(c);
    cairo_arc(c,x+w-r,y+r,r,-M_PI/2,0);cairo_arc(c,x+w-r,y+h-r,r,0,M_PI/2);
    cairo_arc(c,x+r,y+h-r,r,M_PI/2,M_PI);cairo_arc(c,x+r,y+r,r,M_PI,1.5*M_PI);
    cairo_close_path(c);
}
static void fill(C c,unsigned v,double a=1){color(c,v,a);cairo_fill(c);}
static void glow(C c,double x,double y,double w,double h,unsigned v,double opacity){
    cairo_save(c);cairo_translate(c,x,y);cairo_scale(c,w,h);
    auto g=cairo_pattern_create_radial(0,0,0,0,0,1);
    for(double t:{0.,.42,1.})cairo_pattern_add_color_stop_rgba(g,t,(v>>16)/255.,((v>>8)&255)/255.,(v&255)/255.,opacity*(1-t));
    box(c,-1,-1,2,2);cairo_set_source(c,g);cairo_fill(c);cairo_pattern_destroy(g);cairo_restore(c);
}
constexpr unsigned ink=0x171929, ivory=0xffe8ba;
static void outline(C c,unsigned v,double width=2.5){
    color(c,v);cairo_fill_preserve(c);color(c,ink);cairo_set_line_width(c,width);cairo_stroke(c);
}
static void metal(C c,double x,double y,double r,bool brass=false){
    disk(c,x+1,y+2,r,ink);disk(c,x,y,r,brass?0xe69b42:0x89a4b2);
    cairo_arc(c,x,y,r,2.32,5.46);fill(c,brass?0xffdc84:0xf8f0d4);
    ring(c,x,y,r,clamp(r*.15,1.,2.4),ink);
}
static void dots(C c,double x,double y,int nx,int ny,double spacing,unsigned tone,double opacity){
    for(int i=0;i<nx;i++)for(int j=0;j<ny;j++){
        double px=x+(i+.5*(j%2))*spacing,py=y+j*spacing;
        double r=spacing*.34*(1.-double(j)/ny);
        cairo_new_sub_path(c);cairo_arc(c,px,py,r,0,tau);
    }
    fill(c,tone,opacity);
}
static void image(C c,const Image &im,double x,double y,double w,double h,bool crop=false){
    if(!im)return;
    double iw=cairo_image_surface_get_width(im.get()),ih=cairo_image_surface_get_height(im.get());
    double sx=w/iw,sy=h/ih;
    if(crop)sx=sy=max(sx,sy);
    cairo_save(c);box(c,x,y,w,h);cairo_clip(c);
    cairo_translate(c,x+(w-iw*sx)/2,y+(h-ih*sy)/2);cairo_scale(c,sx,sy);
    cairo_set_source_surface(c,im.get(),0,0);cairo_pattern_set_extend(cairo_get_source(c),CAIRO_EXTEND_PAD);
    cairo_paint(c);cairo_restore(c);
}
static void text(C c,const char *s,double x,double y,double size,unsigned ink){
    cairo_select_font_face(c,"DejaVu Sans",CAIRO_FONT_SLANT_NORMAL,CAIRO_FONT_WEIGHT_BOLD);
    cairo_set_font_size(c,size);cairo_text_extents_t ext;cairo_text_extents(c,s,&ext);
    cairo_move_to(c,x-ext.width/2,y);color(c,ink);cairo_show_text(c,s);
}
static constexpr int tubes[][6]={{179,48,430,820},{198,37,386,544,710,870},{198,25,430,563,694,827},{188,36,403,553,704,851},{161,33,388,865}};
static double flicker(double time,int i,double heat,double level){
    return heat*(.8+.07*sin(time*3+i)+.05*sin(time*7.3+i*2)+.08*level);
}
static void filament(C c,double x,double y,double r,double k){
    if(k<.002)return;
    cairo_save(c);cairo_set_operator(c,CAIRO_OPERATOR_ADD);
    glow(c,x,y,r*1.75,r*1.8,0xff4610,.42*k);
    glow(c,x,y,r,r,0xff972f,k*k);
    glow(c,x,y+r*1.1,r*2.2,r*.33,0xfb570c,.38*k);
    for(int d:{-1,1}){
        double dx=d*r*.29;
        line(c,x+dx,y+r*.31,x+dx*.5,y-r*.44,r*.11,0xff621a,k);
        line(c,x+dx,y+r*.31,x+dx*.5,y-r*.44,r*.046,0xffecc1,k*k);
        line(c,x+d*r*.73,y+r*.26,x+d*r*.73,y-r*.45,1.5,0xf88a41,k*.65);
    }
    cairo_restore(c);
}
static void gauge(C c,double x,double y,double level){
    cairo_save(c);cairo_translate(c,x,y);
    box(c,-80,-66,160,68,4);fill(c,0xecd8a6);
    for(int i=-10;i<=10;i++){
        double a=i*.095;
        line(c,46*sin(a),-46*cos(a),54*sin(a),-54*cos(a),1.6,i>5?0xb22c12:0x292320);
    }
    text(c,"VU",0,-24,11,0x39271a);
    double a=level*1.8-.93;
    line(c,0,0,55*sin(a),-55*cos(a),2.6,0x1d1917);disk(c,0,0,6,0x1e1c1a);cairo_restore(c);
}
// The same print inks and filament animation are used in both views.
static void glass(C c,double x,double y,double r,double h,double k){
    cairo_save(c);cairo_translate(c,x,y);
    box(c,-r-1,-h-2,2*r+2,h+1,r);outline(c,0x466479,2.2);
    box(c,-r*.77,-h+3,r*1.54,h-9,r*.75);fill(c,0x243040);
    for(int i=0;i<2;i++)line(c,(i-.5)*r,-h*.73,(i-.5)*r,-3,1.6,0xbc8e62);
    for(int i=0;i<6;i++)line(c,-r*.64,-h*(.29+i*.075),r*.64,-h*(.29+i*.075),1.7,0xb86342);
    box(c,-r*.31,-h-4,r*.62,4,1);fill(c,ink);
    line(c,-r*.74,-h+r,-r*.74,-h*.46,2.2,0xfff4d4);
    line(c,-r*.74,-h*.38,-r*.74,-h*.32,2,0xfff4d4);
    line(c,r*.77,-h*.54,r*.77,-h*.26,1.5,0x9cd9d4);
    filament(c,0,-h*.45,r*1.2,k);
    for(int d:{-1,1})line(c,d*r*.34,-h*.2,d*r*.12,-h*.68,2.5,0xffdb6c,k);
    glow(c,0,-h*.45,r*2.7,h,0xff6724,k*.29);
    box(c,-r-2,-8,r*2+4,11,2);outline(c,0x72818c,2);
    line(c,-r,-5,r,-5,1.4,ivory);
    cairo_restore(c);
}
static void faceplate(C c,int model,double heat,double level,const Finish &f){
    static const char *label[]={"300B   /   SET","KT88   /   PUSH PULL","EL84   /   CHIME","","6V6   /   VELVET"};
    static const unsigned face[]={0xe58246,0x46898b,0xf0c263,0x9ebac5,0xbc5946};
    box(c,-159,-34,318,68,4);outline(c,face[model],3);
    line(c,-156,-30,156,-30,2,ivory,.87);
    line(c,-156,26,156,26,6,ink,.23);
    for(int x:{-121,121}){
        disk(c,x+2,3,22,ink);metal(c,x,-1,19,model==0||model==2);
        line(c,x,-16,x,-8,3,ink);
        for(int j=-3;j<=3;j++)disk(c,x+25*sin(j*.39),-25*cos(j*.39),1,ink);
    }
    if(model==3){
        cairo_save(c);cairo_scale(c,.65,.65);box(c,-86,-39,172,78,7);fill(c,ink);gauge(c,0,32,level);cairo_restore(c);
    }else{
        box(c,-75,-15,150,29,3);fill(c,ink);
        text(c,label[model],0,4,10,ivory);
    }
    disk(c,87,0,6,ink);disk(c,87,0,3,heat>.2?f.trim:0x50403a);
}
void Visual::amplifier(C c){
    auto f=finishes[skin];
    cairo_scale(c,2.32,2.32);
    cairo_translate(c,0,75);
    for(int x:{-128,128}){box(c,x-17,-14,34,18,4);fill(c,ink);}
    for(int i=-1;i<=1;i++){
        double h=(i==0 && model!=1?109:91);
        box(c,i*98-46,-h-24,92,h,7);outline(c,0x364254,3);
        line(c,i*98-39,-h-20,i*98+39,-h-20,2,0x7ea4ad);
        for(int j=-3;j<=3;j++)line(c,i*98+j*10,-h-12,i*98+j*10,-52,4,ink);
    }
    auto row=tubes[model];
    for(int i=2;i<6 && row[i];i++){
        double x=(row[i]-627)*.52,r=row[1]*.57;
        glass(c,x,-52,r,53+r*1.85,flicker(time,i,heat,level));
    }
    cairo_save(c);cairo_translate(c,0,-27);cairo_scale(c,1,.78);
    faceplate(c,model,heat,level,f);cairo_restore(c);
    for(int d:{-1,1}){
        for(int i=0;i<8;i++){
            double x=d*(186+i*9),t=sin(i*.78+time*3);
            double a=4+(17+12*t)*level*heat;
            line(c,x,-65-a,x,-65+a,4,f.trim,.85);
        }
    }
}
void Visual::vinyl(C c){
    static const unsigned bases[]={0x171729,0x831d36,0xcf7019,0x0b7463,0x163ba3,0xe3decb,0x9e4f9e,0x0d4c69,0x391853,0xf1dfac,0xc0e0eb,0x9b223e,0xe89353,0x2c3855,0x62636c,0xf3e8ce,0xb3c2c7};
    if(previous!=disc){
        previous=disc;
        record=Image(cairo_image_surface_create(CAIRO_FORMAT_ARGB32,768,768),cairo_surface_destroy);
        auto p=cairo_create(record.get());cairo_translate(p,384,384);cairo_scale(p,2.6,2.6);
        mt19937 random(815);auto rnd=[&](){return random()/4294967296.;};
        disk(p,0,0,145,bases[disc],disc==16?.36:disc==14?.68:1);
        cairo_arc(p,0,0,145,0,tau);cairo_clip(p);
        if(disc==9){
            for(int i=0;i<360;i++){
                double a=rnd()*tau,r=30+rnd()*124;
                unsigned ink=i%3==0?0xd73e28:i%3==1?0x087777:0x171729;
                disk(p,cos(a)*r,sin(a)*r,.35+pow(rnd(),5)*6,ink,.96);
                if(i%6==0)line(p,36*cos(a),36*sin(a),r*cos(a),r*sin(a),rnd()*2,ink,.8);
            }
        }else if(disc==10 || disc==14 || disc==5){
            for(int i=0;i<1100;i++){
                double a=rnd()*tau,d=90*rnd();
                cairo_move_to(p,0,0);cairo_curve_to(p,d*cos(a),d*sin(a),158*cos(a+.72),158*sin(a+.72),170*cos(a),170*sin(a));
                color(p,i%3==0?0xffffff:disc==10?0x17438a:0x736566,.035+rnd()*.16);
                cairo_set_line_width(p,pow(rnd(),4)*8+.25);cairo_stroke(p);
            }
        }else if(disc==11)disk(p,0,0,97,0xfdb546);
        else if(disc==12){box(p,-145,-145,145,290);fill(p,0x115a65);}
        else if(disc==13){
            if(art)image(p,art,-145,-145,290,290,true);
            else for(int i=0;i<96;i++){cairo_rotate(p,tau/96);disk(p,96,0,40*sin(i*.13)+41,i%2?0xef8542:0x168aa3,.45);}
        }else if(disc==8){
            for(int i=0;i<2300;i++)disk(p,rnd()*290-145,rnd()*290-145,rnd()*1.3,i%2?0xffbfda:0xdacaff,rnd());
        }
        if(art){cairo_save(p);cairo_arc(p,0,0,45,0,tau);cairo_clip(p);image(p,art,-45,-45,90,90,true);cairo_restore(p);}
        else{
            disk(p,0,0,45,finishes[skin].trim);ring(p,0,0,41,.65,0x16161a,.7);
            text(p,"VINYL TONE",0,-16,9,0x1f1914);text(p,"33 ⅓   •   A",0,23,7,0x231f18);
        }
        cairo_destroy(p);
    }
    cairo_save(c);cairo_rotate(c,angle);
    image(c,record,-384/2.6,-384/2.6,768/2.6,768/2.6);
    if(disc==7){
        cairo_arc(c,0,0,143,0,tau);cairo_arc_negative(c,0,0,46,tau,0);cairo_clip(c);
        for(int i=0;i<3;i++){
            cairo_rotate(c,2.09);double w=sin(time*1.6+i);
            cairo_move_to(c,-100,0);cairo_curve_to(c,-160,80,60,15+w*50,104,133);
            cairo_curve_to(c,-90,173,-130,112,-100,0);fill(c,i==2?0x92f2e8:0x00c6b3,.72);
            for(int j=0;j<16;j++)ring(c,j*10-100,83+15*sin(j+time),j%4+.7,.6,0xffffff,.6);
        }
    }
    cairo_restore(c);
    for(int i=49;i<144;i+=3)ring(c,0,0,i,.65,i%18==1?ink:ivory,i%18==1?.56:.15);
    for(int i=0;i<2;i++){
        cairo_save(c);cairo_rotate(c,-.96+i*M_PI);
        for(double a:{-.28,.012,.12}){
            double end=a+(a<0?.24:.054);
            cairo_arc(c,0,0,143,a,end);cairo_arc_negative(c,0,0,47,end,a);
            fill(c,0xffefca,disc==0?.15:.12);
        }
        cairo_restore(c);
    }
    ring(c,0,0,45,2,ink);
    ring(c,0,0,144,.9,0xffffff,.35);metal(c,0,0,5);
}
void Visual::deck(C c,bool raised){
    auto f=finishes[skin];
    if(!raised){
        cairo_save(c);box(c,-230,-165,460,330,skin==2?26:9);cairo_clip(c);
        box(c,-230,-165,460,330);fill(c,f.edge);
        dots(c,-228,-162,78,19,6,ink,.25);
        if(skin==4)for(int i=0;i<16;i++){
            double y=i*22-172;
            cairo_move_to(c,-230,y);cairo_curve_to(c,-110,y+40,95,y-35,230,y+12);
            color(c,ink,.36);cairo_set_line_width(c,2);cairo_stroke(c);
        }
        else for(int i=0;i<3;i++)line(c,75+i*21,-180,-71+i*21,180,14,i==1?ivory:ink,.25);
        box(c,-229,-164,458,328,skin==2?25:8);color(c,ink);cairo_set_line_width(c,5);cairo_stroke(c);
        line(c,-220,-159,220,-159,2,ivory,.69);
        if(skin==4 || skin==1){
            box(c,112,-158,111,315,6);fill(c,0x101217,.84);
            box(c,118,-152,99,303,4);fill(c,0x363535,.62);
        }
        unsigned ink=skin==2||skin==3?0x262831:0xf7ede1;
        if(skin==0||skin==3)for(int x:{-218,218})for(int y:{-153,153}){
            metal(c,x,y,4);line(c,x-2,y,x+2,y,1,0x27231c);
        }
        text(c,"33 ⅓", -195,144,10,ink);
        for(int i=0;i<3;i++)line(c,-215+i*9,120,-209+i*9,107,5,ink);
        if(skin==1 || skin==3){
            line(c,201,-32,201,82,6,0x19191a);
            for(int i=0;i<21;i++)line(c,190,5*i-24,i%5?193:196,5*i-24,.9,ink,.8);
            box(c,191,14,20,13,2);fill(c,0x626566);line(c,191,20,211,20,2,f.trim);
        }
        if(skin==0 || skin==1){
            for(int i=0;i<2;i++){
                box(c,126+41*i,112,38,26,4);fill(c,0x101013);
                box(c,128+41*i,114,34,21,3);fill(c,i?0x34373b:0x545354);
                text(c,i?"45":"33",145+41*i,128,8,i?ink:f.trim);
            }
        }else{
            disk(c,175,122,24,0x171413,.78);metal(c,175,120,21,skin==4);
            ring(c,175,120,17,.7,0x171717,.6);line(c,175,104,175,111,2,0x191616);
        }
        disk(c,213,121,3,arm>.5?f.trim:0x554636);
        if(arm>.5)glow(c,213,121,9,9,f.trim,.7);
        cairo_restore(c);
        disk(c,-44,4,157,ink);
        return;
    }
    cairo_save(c);cairo_translate(c,-47,0);
    metal(c,0,0,154,skin==4);disk(c,0,0,151,0x19191b);
    if(skin!=2)for(int i=0;i<160;i++){cairo_rotate(c,tau/160);disk(c,0,149,1.1,0xdad9d3);}
    cairo_scale(c,size/12.,size/12.);
    if(!empty || exchange<1){
        const double t=(1-cos(exchange*tau/2))*.5;
        const double lift=empty?t:sin(t*tau/2);
        cairo_translate(c,0,-lift*(flip?17:165));
        cairo_scale(c,flip?std::max(.005,std::abs(cos(t*tau/2))):1+lift*.04,1+lift*.04);
        if(flip || lift<.999){
            cairo_push_group(c);
            vinyl(c);
            cairo_pop_group_to_source(c);
            cairo_paint_with_alpha(c,flip?1:1-lift*lift);
        }
    }
    if(brush>=0){
        cairo_rotate(c,tau*brush);
        box(c,47,-6,98,14,4);fill(c,ink);
        box(c,48,-7,96,8,4);fill(c,0xe9bf89);
        line(c,53,-4,138,-4,1,ivory);
    }
    cairo_restore(c);
    disk(c,157,-90,42,0,.55);metal(c,157,-94,39,skin==4);disk(c,157,-94,34,0x1a1918);
    cairo_save(c);cairo_translate(c,157,-94);cairo_rotate(c,arm*(.48+(12-size)*.065));
    double bend=skin==1||skin==4?14:0;
    for(int j=0;j<4;j++){
        double shift=j==0?5:j==3?-2:0;
        cairo_move_to(c,shift,-35);cairo_curve_to(c,shift,110,bend+shift,129,shift,180);
        color(c,j==0?0:j==1?0x16171a:j==2?(skin==4?0xc9985a:0x94b7c8):0xfff9e9,j==0?.48:1);
        cairo_set_line_width(c,j==0?15:j==1?10:j==2?8:2);cairo_stroke(c);
    }
    for(int y=-48;y<-23;y+=4){box(c,-14,y,28,4);fill(c,y%8?0x54514c:0x252625);}
    metal(c,0,0,20,skin==4);disk(c,0,0,12,0x272727);metal(c,0,0,7);
    box(c,-11,162,22,33,3);fill(c,0x171929);box(c,-10,188,20,8);fill(c,f.trim);
    line(c,-1,165,22,171,2,0xcac8c2);cairo_restore(c);
}
// Orthographic camera. Each local plane is a pair of projected 3D basis vectors.
struct Camera{
    C c;
    double a,b,e,h;
    Camera(C ctx,double yaw,double pitch):c(ctx),a(cos(yaw)),b(sin(yaw)),e(sin(pitch)),h(cos(pitch)){}
    void plane(double x,double y,double z,int face=0){
        cairo_save(c);
        cairo_matrix_t m{a,b*e,-b,a*e,x*a-y*b,(x*b+y*a)*e-z*h};
        if(face){m.xy=0;m.yy=h;}
        if(face==2){m.xx=-b;m.yx=a*e;}
        cairo_transform(c,&m);
    }
    void end(){cairo_restore(c);}
    void slab(double x,double y,double w,double d,double z,double height,unsigned base){
        if(fabs(b)>.001){
            plane(x+(b>0?0:w),y,z+height,2);
            box(c,0,0,d,height);fill(c,base);box(c,0,0,d,height);fill(c,0,.4);end();
        }
        plane(x,y+d,z+height,1);
        box(c,0,0,w,height);outline(c,base);
        box(c,0,0,w,height);fill(c,ink,.29);
        line(c,1,3,w-1,3,2,ivory,.58);end();
        plane(x,y,z+height);box(c,0,0,w,d);outline(c,base);end();
    }
    void cylinder(double x,double y,double z,double r,double height,bool glass,double k=0){
        double xx=x*a-y*b,yy=(x*b+y*a)*e-z*h;
        cairo_save(c);cairo_translate(c,xx,yy);
        double hh=height*h;
        if(glass){
            ::glass(c,0,0,r,hh,k);cairo_restore(c);return;
        }
        cairo_move_to(c,-r,-hh);cairo_line_to(c,-r,0);
        cairo_curve_to(c,-r,1.32*r*e,r,1.32*r*e,r,0);
        cairo_line_to(c,r,-hh);outline(c,ink,2);
        cairo_restore(c);
        plane(x,y,z+height);disk(c,0,0,r,0x343334);
        ring(c,0,0,r-.6,1.1,0xe9e8e1,.7);
        end();
    }
};
static void skyline(C c,const Finish &f,double w,double h,double yaw,int skin){
    cairo_save(c);
    cairo_scale(c,w/1100,h/650);
    box(c,0,0,1100,650);fill(c,f.sky);
    dots(c,0,0,157,26,7,ink,.24);
    cairo_translate(c,-yaw*80,0);
    bool night=skin==1||skin==3;
    disk(c,618,137,100,f.sun);
    if(night){
        disk(c,647,115,79,f.sky);
        for(int i=0;i<48;i++){
            double x=(i*233)%1100,y=(i*139)%163;
            if(hypot(x-618,y-137)<105)continue;
            line(c,x-2,y,x+2,y,1,ivory);line(c,x,y-3,x,y+3,1,ivory);
        }
    }else{
        for(int i=0;i<7;i++)line(c,506,153+i*12,727,153+i*12,2+i,f.sky);
        for(int i=0;i<8;i++){
            double x=(171*i+38)%1060,y=36+(i*53)%108;
            box(c,x,y,106,5,2);fill(c,ivory,.64);
            box(c,x-27,y+7,76,3,1);fill(c,ivory,.73);
        }
    }
    for(int i=0;i<2;i++){
        cairo_move_to(c,-100,425);
        for(int j=0;j<26;j++){
            double x=j*55-100,y=155+i*46+32*cos(j*.76)+24*sin(j*2.21);
            cairo_line_to(c,x,y);
        }
        cairo_line_to(c,1200,400);fill(c,f.land,.6+i*.38);
    }
    cairo_translate(c,-yaw*96,0);
    for(int j=-3;j<39;j++){
        double x=j*34,y=185+36*sin(j*2.13)+15*cos(j*11);
        if(j%4==0)line(c,x+14,y-26,x+14,y,2,ink);
        box(c,x,y,36,175);fill(c,ink,.91);
        for(int k=0;k<10;k++)if((j*j+k)%3)
            for(int m=0;m<3;m++)if((j+3*k+m)%5)line(c,x+4+m*9,y+9+k*9,x+8+m*9,y+9+k*9,3,f.sun,.63);
    }
    for(int x:{128,405,786,1034})line(c,x,0,x,404,12,ink);
    line(c,-140,102,1250,102,6,ink);
    // Pendant and foliage along the edges of the window.
    line(c,942,0,942,63,5,ink);disk(c,942,91,15,ivory);
    cairo_arc(c,942,92,49,M_PI,tau);fill(c,ink);
    line(c,896,89,988,89,3,f.sun);
    for(int d:{-1,1})for(int j=0;j<5;j++){
        double x=d==-1?25:1075,y=293-j*42;
        cairo_move_to(c,x,340);cairo_curve_to(c,x-d*10,y,x-d*(j%2?116:57),y-26,x-d*69,y-73);
        cairo_curve_to(c,x-d*4,y-64,x+d*6,y,x,340);fill(c,ink);
    }
    cairo_restore(c);
}
void Visual::room(C c,double w,double h){
    auto f=finishes[skin];
    skyline(c,f,w,h,yaw,skin);
    double s=min(w/955.,h/590.)*zoom;
    cairo_translate(c,w*.5,h*.63);cairo_scale(c,s,s);
    Camera cam(c,yaw,elevation);
    cam.plane(0,0,0);
    double span=max(w,h)/s*3;
    box(c,-span,-270,2*span,span*2);fill(c,f.desk);
    line(c,-span,-269,span,-269,8,ink);
    for(int i=0;i<30;i++){
        double y=-265+i*79;
        line(c,-span,y,span,y,1.8,ink,.55);
        line(c,-span,y+3,span,y+3,1.3,ivory,.28);
        for(int j=0;j<6;j++){
            double x=j*233-740+27*sin(i+j);
            line(c,x,y+31,x+129,y+31,1.6,ink,.3);
        }
    }
    for(int x:{-388,101}){
        double w=x<0?464:322,y=x<0?235:168;
        box(c,x,-45,w,y+45,14);fill(c,ink,.69);
        dots(c,x+6,y-3,int(w/8),5,8,ink,.58);
    }
    cam.end();
    if(art){
        cam.plane(-330,-219,210,1);box(c,-4,-4,218,218);outline(c,ivory);
        image(c,art,0,0,210,210,true);line(c,3,0,3,210,2,0xffffff,.5);cam.end();
    }
    auto player=[&]{
        for(int x:{-369,17})for(int y:{-98,176})cam.cylinder(x,y,0,22,16,false);
        cam.slab(-406,-126,460,330,14,skin==4?44:32,finishes[skin].edge);
        double top=skin==4?58:46;
        cam.plane(-176,39,top);deck(c,false);cam.end();
        cam.cylinder(-223,39,top,155,17,false);
        cam.cylinder(-19,-55,top,36,17,false);
        cam.plane(-176,39,top+17);deck(c,true);cam.end();
    };
    auto amp=[&]{
        for(int x:{123,369})cam.cylinder(x,108,0,18,14,false);
        cam.slab(85,-86,318,222,12,68,f.edge);
        cam.plane(85,-86,80);box(c,0,0,318,222);outline(c,0x34364a);
        dots(c,6,152,44,9,7,ink,.7);cam.end();
        for(int i=0;i<3;i++){
            double x=98+i*99,ht=(i==1 && model!=1?102:77);
            cam.slab(x,-73,92,80,80,ht,f.land);
            cam.plane(x,7,80+ht,1);
            for(int j=0;j<8;j++)line(c,11+j*10,9,11+j*10,ht-9,5,ink);
            cam.end();
            cam.plane(x,-73,80+ht);
            for(int j=0;j<6;j++)line(c,13,10+j*10,79,10+j*10,4,ink,.74);
            cam.end();
        }
        cam.plane(244,137,47,1);faceplate(c,model,heat,level,f);cam.end();
        auto tube=tubes[model];
        for(int j=2;j<6 && tube[j];j++){
            double x=244+(tube[j]-627)*.515,r=tube[1]*.64;
            cam.cylinder(x,68,80,r+4,13,false);
            cam.cylinder(x,68,93,r,45+r*1.8,true,flicker(time,j,heat,level));
        }
    };
    if(yaw<0){amp();player();}else{player();amp();}
}
void Visual::orbit(double dx,double dy){
    yaw=clamp(yaw+dx*.003,-.51,.51);
    elevation=clamp(elevation+dy*.003,.31,.97);
}
void Visual::scale(double delta){zoom=clamp(zoom*exp(delta*.12),.82,1.85);}
bool Visual::tick(double dt,bool playing,bool power,bool tubes,double peak){
    bool moving=exchange<1;
    exchange=min(1.,exchange+dt/(empty?.42:.76));
    time+=dt;
    double before=arm,oldHeat=heat;
    arm=clamp(arm+(power?1:-1)*dt*2.1,0.,1.);
    bool sweeping=brush>=0;
    if(sweeping && (brush+=dt/1.5)>=1)brush=-1;
    if(playing)angle=fmod(angle+dt*tau*(rpm==2?1.3:rpm==1?.75:5./9),tau);
    heat+=((power && tubes?1.:0.)-heat)*(1-exp(-dt*(power && tubes?1.1:.62)));
    level+=(clamp(sqrt(max(0.,peak)),0.,1.)-level)*(1-exp(-dt*(peak>level?26:6)));
    return pollArt() || moving || sweeping || disc==7 || playing || before!=arm || oldHeat>.002 || heat>.002 || level>.005;
}
void Visual::draw(C c,View view,double width,double height){
    if(width<=0 || height<=0)return;
    if(oldSkin!=skin){
        oldSkin=skin;previous=-1;
    }
    cairo_save(c);
    if(view==View::Room)room(c,width,height);
    else if(view==View::Thumbnail){
        if(art){box(c,0,0,width,height,4);cairo_clip(c);image(c,art,0,0,width,height,true);}
        else{disk(c,width/2,height/2,width*.48,0x101114);disk(c,width/2,height/2,width*.19,finishes[skin].trim);}
    }else{
        double s=view==View::Deck?min(width/460,height/330):min(width/1254,height/418);
        cairo_translate(c,width/2,height/2);cairo_scale(c,s,s);
        if(view==View::Deck){deck(c,false);deck(c,true);}
        else amplifier(c);
    }
    cairo_restore(c);
}
