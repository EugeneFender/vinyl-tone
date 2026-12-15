#pragma once
#include <QWidget>
#include <QPixmap>
#include <functional>

class Deck : public QWidget {
    QPixmap wood{":/wood.jpg"};
    int tint = 0;
    double angle = 0, arm = 0;
public:
    std::function<void()> toggle;
    explicit Deck(QWidget *parent=nullptr);
    void advance(bool playing, bool on, double seconds);
    void paintEvent(QPaintEvent *) override;
    void mousePressEvent(QMouseEvent *) override;
};
