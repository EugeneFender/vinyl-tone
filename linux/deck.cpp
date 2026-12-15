#include "deck.h"
#include <QMouseEvent>
#include <QPainter>
#include <QPainterPath>
#include <QSettings>
#include <algorithm>
#include <cmath>

Deck::Deck(QWidget *parent):QWidget(parent) {
    setMinimumSize(300,220);
    tint = std::clamp(QSettings().value("pressing").toInt(),0,5);
    setCursor(Qt::PointingHandCursor);
}
void Deck::advance(bool playing, bool on, double seconds) {
    double before=arm;
    arm=std::clamp(arm+(on?1:-1)*seconds*2.1,0.,1.);
    if (playing) angle=std::fmod(angle+seconds*200,360.);
    if (playing || arm!=before) update();
}
void Deck::mousePressEvent(QMouseEvent *e) {
    auto at=e->position()-QPointF(width()/2.,height()/2.);
    at/=std::min(width()/460.,height()/330.);
    if (QLineF(at,QPointF(-47,0)).length()<142) {
        tint=(tint+1)%6;
        QSettings().setValue("pressing",tint);
        update();
    } else if (at.x()>100 && toggle) toggle();
}
void Deck::paintEvent(QPaintEvent *) {
    QPainter p(this);
    p.setRenderHints(QPainter::Antialiasing|QPainter::SmoothPixmapTransform);
    p.translate(width()/2.,height()/2.);
    double s=std::min(width()/460.,height()/330.);
    p.scale(s,s);
    QRectF plinth(-230,-165,460,330);
    QPainterPath path;
    path.addRoundedRect(plinth,13,13);
    p.setClipPath(path);
    p.fillRect(plinth,QColor("#623c24"));
    p.drawPixmap(plinth,wood,wood.rect());
    QLinearGradient light(0,-165,0,165);
    light.setColorAt(0,QColor(255,205,145,32));
    light.setColorAt(.55,QColor(20,8,0,34));
    light.setColorAt(1,QColor(10,3,0,148));
    p.fillRect(plinth,light);
    p.setClipping(false);
    p.setPen(QPen(QColor(255,224,196,90),1.4));
    p.drawRoundedRect(plinth.adjusted(1,1,-1,-1),12,12);
    auto circle=[&](qreal x,qreal y,qreal r,const QBrush &b){
        p.setPen(Qt::NoPen);p.setBrush(b);p.drawEllipse(QPointF(x,y),r,r);
    };
    auto steel=[&](double x,double y,double r){
        QConicalGradient g(x,y,20);
        g.setColorAt(0,QColor("#59574e")); g.setColorAt(.22,QColor("#fff8e9"));
        g.setColorAt(.48,QColor("#565352")); g.setColorAt(.75,QColor("#ded5c8"));
        g.setColorAt(1,QColor("#59574e"));
        circle(x,y,r,g);
    };
    p.save();
    p.translate(-47,0);
    circle(1,5,156,QColor(0,0,0,160));
    steel(0,0,155);
    circle(0,0,151,QColor("#151414"));
    for(int i=0;i<160;i++) { p.rotate(2.25);circle(0,149,1,QColor("#a19a91")); }
    static const QColor colors[]={"#111113","#78202a","#bc6830","#11635c","#2a4284","#ddd3ad"};
    circle(0,0,145,colors[tint]);
    p.setBrush(Qt::NoBrush);
    for(int i=47;i<144;i++) {
        p.setPen(QPen(i%19==0?QColor(0,0,0,155):QColor(224,216,198,i%2?16:31),i%19==0?1.6:.48));
        p.drawEllipse(QPointF(),i,i);
    }
    // The glints stay fixed while the paper label rotates under the light.
    QConicalGradient shine(0,0,15);
    for(int i=0;i<=8;i++) shine.setColorAt(i/8.,QColor(240,231,220,i%4==1?62:0));
    circle(0,0,145,shine);
    p.rotate(angle);
    circle(0,0,46,QColor("#181516"));
    circle(0,0,43,QColor("#ecac60"));
    circle(0,0,37,QColor("#edbb76"));
    p.setPen(QColor("#432b19"));
    p.setFont(QFont("DejaVu Serif",12,QFont::Bold));
    p.drawText(QRectF(-40,-29,80,26),Qt::AlignCenter,"VT");
    p.setFont(QFont("DejaVu Sans",6,QFont::Bold));
    p.drawText(QRectF(-40,9,80,16),Qt::AlignCenter,"33 ⅓   •   A");
    p.restore();
    steel(-47,0,5);
    circle(160,-93,49,QColor(0,0,0,115));
    steel(160,-96,45);
    circle(160,-96,41,QColor("#242423"));
    steel(160,-96,26);
    p.save();
    p.translate(160,-96);
    p.rotate(arm*26);
    auto line=[&](double x,double y,double w,QColor c){
        p.setPen(QPen(c,w,Qt::SolidLine,Qt::RoundCap));
        p.drawLine(QPointF(x,y),QPointF(x,179+y));
    };
    line(5,6,17,QColor(0,0,0,100));line(0,0,13,QColor("#151515"));
    line(0,0,10,QColor("#928c84"));line(-2,0,3,QColor("#f9eee0"));
    p.setPen(QPen(QColor("#191918"),1));
    p.setBrush(QColor("#292928"));
    p.drawRoundedRect(QRectF(-15,-54,30,40),6,6);
    p.drawRoundedRect(QRectF(-12,159,24,41),4,4);
    p.fillRect(QRectF(-9,192,18,7),QColor("#e89c4d"));
    steel(0,0,15); circle(0,0,9,QColor("#413e39"));
    p.restore();
    circle(158,131,19,QColor("#131313")); steel(158,131,15);
    circle(190,131,4,arm>.5?QColor("#ffd997"):QColor("#462e21"));
}
