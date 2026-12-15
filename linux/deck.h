#pragma once
#include "visual.h"
#include <QWidget>
#include <functional>

class Canvas : public QWidget {
    Visual &visual;
    View view;
    QPointF last;
public:
    std::function<void()> toggle,choose;
    Canvas(Visual &state,View type,QWidget *parent=nullptr);
    void paintEvent(QPaintEvent *) override;
    void mousePressEvent(QMouseEvent *) override;
    void mouseMoveEvent(QMouseEvent *) override;
    void mouseDoubleClickEvent(QMouseEvent *) override;
    void wheelEvent(QWheelEvent *) override;
    void keyPressEvent(QKeyEvent *) override;
};
