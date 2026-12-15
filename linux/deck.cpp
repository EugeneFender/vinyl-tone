#include "deck.h"
#include <QMouseEvent>
#include <QPainter>
#include <algorithm>

Canvas::Canvas(Visual &state,View type,QWidget *parent):QWidget(parent),visual(state),view(type){
    if(view==View::Deck){setMinimumSize(340,220);setCursor(Qt::PointingHandCursor);}
    if(view==View::Amp)setMinimumHeight(128);
    if(view==View::Thumbnail)setFixedSize(36,36);
    if(view==View::Room){setWindowFlag(Qt::Window);setCursor(Qt::OpenHandCursor);}
}
void Canvas::paintEvent(QPaintEvent*){
    double ratio=std::min(devicePixelRatioF(),view==View::Room?1600./std::max(1,width()):2.);
    QImage data(std::max(1,int(width()*ratio)),std::max(1,int(height()*ratio)),QImage::Format_ARGB32_Premultiplied);
    data.fill(Qt::transparent);
    auto surface=cairo_image_surface_create_for_data(data.bits(),CAIRO_FORMAT_ARGB32,data.width(),data.height(),data.bytesPerLine());
    auto c=cairo_create(surface);
    cairo_scale(c,ratio,ratio);
    visual.draw(c,view,width(),height());
    cairo_destroy(c);cairo_surface_destroy(surface);
    QPainter(this).drawImage(rect(),data);
}
void Canvas::mousePressEvent(QMouseEvent *e){
    last=e->position();
    if(view!=View::Deck)return;
    if(e->button()==Qt::RightButton){if(choose)choose();return;}
    auto at=(last-QPointF(width()/2.,height()/2.))/std::min(width()/460.,height()/330.);
    if(QLineF(at,QPointF(-47,0)).length()<145)visual.disc=(visual.disc+1)%17;
    else if(at.x()>100 && toggle)toggle();
    update();
}
void Canvas::mouseMoveEvent(QMouseEvent *e){
    if(view!=View::Room)return;
    auto d=e->position()-last;last=e->position();visual.orbit(d.x(),d.y());update();
}
void Canvas::mouseDoubleClickEvent(QMouseEvent*){if(view==View::Room)hide();}
void Canvas::wheelEvent(QWheelEvent *e){
    if(view==View::Room){visual.scale(e->angleDelta().y()/120.);update();}
}
void Canvas::keyPressEvent(QKeyEvent *e){
    if(view==View::Room && e->key()==Qt::Key_Escape)hide();
    else QWidget::keyPressEvent(e);
}
