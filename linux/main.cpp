#include "deck.h"
#include "presets.h"
#include <QtWidgets>
#include <QtDBus>
#include <cmath>

static QHash<QString,QString> words;
static QString t(const QString &key) { return words.value(key,key); }
static int language;
static QString local(const char *en,const char *ru,const char *es,const char *zh) {
    const char *strings[]={en,ru,es,zh};
    return QString::fromUtf8(strings[language]);
}
static const QStringList locales={"en","ru","es","zh"};

static void loadLanguage() {
    QString code=QSettings().value("language",QLocale::system().name().left(2)).toString();
    language=std::max(0,int(locales.indexOf(code)));
    QFile file(":/"+locales[language]);
    file.open(QFile::ReadOnly);
    words.clear();
    for (auto line:QString::fromUtf8(file.readAll()).split('\n')) {
        auto parts=line.split("\" = \"");
        if (parts.size()==2) words[parts[0].mid(1)]=parts[1].chopped(2);
    }
}

static QByteArray pulse(QStringList args,bool *ok=nullptr) {
    QProcess command;
    auto env=QProcessEnvironment::systemEnvironment();
    env.insert("LC_ALL","C");
    env.remove("LD_LIBRARY_PATH"); // never inject bundled Qt libraries into system tools
    command.setProcessEnvironment(env);
    command.start("pactl",args);
    bool good=command.waitForFinished(1800) && command.exitStatus()==QProcess::NormalExit && !command.exitCode();
    if (ok) *ok=good;
    return good?command.readAllStandardOutput():QByteArray{};
}
static QJsonArray items(QString type) {
    return QJsonDocument::fromJson(pulse({"-f","json","list",type})).array();
}

class Switch : public QWidget {
    QPushButton *buttons[2];
public:
    std::function<void(bool)> changed;
    bool on;
    Switch(QString name,bool initial) {
        auto *row=new QHBoxLayout(this);
        row->setContentsMargins(3,3,3,3);
        row->setSpacing(0);
        setFixedSize(132,38);
        setAttribute(Qt::WA_StyledBackground);
        setObjectName("switch");
        for(int i=0;i<2;i++) {
            auto b=buttons[i]=new QPushButton(t(i?"enable":"disable"));
            b->setAccessibleName(name+", "+b->text());
            b->setObjectName(i?"on":"off");
            b->setCheckable(true);
            b->setFixedSize(63,32);
            row->addWidget(b);
            connect(b,&QPushButton::clicked,this,[this,i]{set(i);});
        }
        set(initial);
    }
    void set(bool value) {
        on=value;
        buttons[0]->setChecked(!on);
        buttons[1]->setChecked(on);
        if (changed) changed(on);
    }
};

class Curve : public QWidget {
public:
    VinylEQBand *bands;
    Curve(VinylEQBand *data):bands(data){setFixedHeight(98);}
    void paintEvent(QPaintEvent*) override {
        QPainter p(this);
        p.setRenderHint(QPainter::Antialiasing);
        p.fillRect(rect(),QColor("#141414"));
        p.setPen(QColor("#393530"));
        double hz[256];float gain[256];
        for(int i=0;i<256;i++) hz[i]=20*std::pow(1000.,i/255.);
        vinyl_eq_response(bands,5,48000,hz,gain,256);
        auto x=[this](double f){return width()*std::log10(f/20)/3;};
        auto y=[this](double db){return height()*(.5-db/32);};
        for(int f:{50,100,200,500,1000,2000,5000,10000})p.drawLine(x(f),0,x(f),height());
        for(int g:{-12,-6,0,6,12})p.drawLine(0,y(g),width(),y(g));
        QPainterPath path;
        path.moveTo(0,y(gain[0]));
        for(int i=1;i<256;i++)path.lineTo(x(hz[i]),y(gain[i]));
        p.setPen(QPen(QColor("#efba77"),2));
        p.drawPath(path);
        p.setBrush(QColor("#141414"));
        for(int i=0;i<5;i++)if(bands[i].enabled){
            double f=bands[i].frequency;float db;
            vinyl_eq_response(bands,5,48000,&f,&db,1);
            p.drawEllipse(QPointF(x(f),y(db)),3.5,3.5);
        }
    }
};

class Studio : public QWidget {
    Audio *audio=nullptr;
    Deck *deck=new Deck;
    QSettings settings;
    QLabel *status=new QLabel, *ampImage=new QLabel, *song=new QLabel;
    QComboBox *output=new QComboBox,*preset=new QComboBox,*model=new QComboBox,*profile=new QComboBox;
    Switch *power, *eq, *amp;
    QSlider *color,*noise,*drive;
    QProgressBar *bars[4];
    VinylEQBand bands[5];
    QDoubleSpinBox *controls[5][3];
    QComboBox *shape[5];
    QCheckBox *active[5];
    Curve *curve=new Curve(bands);
    QString player;
    int lastModel=-1;
    bool editing=false;
    QElapsedTimer elapsed;
    QTimer timer,media;

    void configure() {
        if(editing) return;
        int index=model->currentIndex()+1;
        if(index!=lastModel){
            lastModel=index;
            auto image=QPixmap(QString(":/%1.jpg").arg(index));
            ampImage->setPixmap(image.scaled(340,104,Qt::KeepAspectRatio,Qt::SmoothTransformation));
        }
        audio_set(audio,power->on,profile->currentIndex(),color->value()/100.f,noise->value()/100.f,
                  eq->on?bands:nullptr,amp->on?index:0,drive->value()/100.f);
        curve->setEnabled(eq->on);
        curve->update();
        drive->setEnabled(amp->on);
    }
    void refreshOutputs() {
        auto target=output->currentData().toString();
        if(target.isEmpty())target=QString::fromUtf8(pulse({"get-default-sink"})).trimmed();
        QSignalBlocker lock(output);
        output->clear();
        for(QJsonValue item:items("sinks")) {
            QString name=item["name"].toString();
            if(name.isEmpty() || name=="vinyl-tone")continue;
            output->addItem(item["description"].toString(name),name);
        }
        int i=output->findData(target);
        if(i>=0)output->setCurrentIndex(i);
        connectOutput();
    }
    void connectOutput() {
        audio_close(audio);
        audio=audio_open(output->currentData().toString().toUtf8().constData());
        configure();
        tick();
    }
    void tick() {
        int state=audio_status(audio);
        QString message=state<0 ? t("connectionFailed")+" · PipeWire" :
            state==0 ? t("connecting") : state==1 ? t("waitingForSource") :
            t(power->on?"processingOn":"processingOff");
        if(status->text()!=message) status->setText(message);
        float levels[4];
        audio_peaks(audio,levels);
        for(int i=0;i<4;i++) {
            int db=int(20*std::log10(std::max(.001f,levels[i])));
            bars[i]->setValue(std::max(db+60,bars[i]->value()-2));
        }
        deck->advance(state==2,power->on,std::min(.1,elapsed.restart()/1000.));
    }
    void save() {
        settings.setValue("color",color->value());
        settings.setValue("drive",drive->value());
        settings.setValue("noise",noise->value());
        settings.setValue("profile",profile->currentIndex());
        settings.setValue("model",model->currentIndex());
        settings.setValue("power",power->on);
        settings.setValue("amp",amp->on);
        settings.setValue("eq",eq->on);
        for(int i=0;i<5;i++) {
            auto &b=bands[i];
            settings.setValue("band"+QString::number(i),QVariantList{b.kind,b.frequency,b.gain,b.q,b.enabled});
        }
        settings.sync();
    }
    QSlider *slider(QVBoxLayout *box,QString key,QString store,int initial) {
        auto row=new QHBoxLayout;
        auto slider=new QSlider(Qt::Horizontal);
        slider->setRange(0,100);
        slider->setValue(settings.value(store,initial).toInt());
        slider->setAccessibleName(t(key));
        auto label=new QLabel(t(key));
        label->setMinimumWidth(132);
        auto value=new QLabel(QString::number(slider->value())+"%");
        value->setFixedWidth(44);
        value->setAlignment(Qt::AlignRight|Qt::AlignVCenter);
        row->addWidget(label);row->addWidget(slider);row->addWidget(value);
        connect(slider,&QSlider::valueChanged,this,[this,value](int v){
            value->setText(QString::number(v)+"%");configure();
        });
        box->addLayout(row);
        return slider;
    }
    static QVBoxLayout *panel(QVBoxLayout *column) {
        auto card=new QFrame;
        card->setObjectName("card");
        auto box=new QVBoxLayout(card);
        box->setContentsMargins(16,12,16,12);
        box->setSpacing(8);
        column->addWidget(card);
        return box;
    }
    static QLabel *heading(QString text) {
        auto label=new QLabel(text);
        label->setObjectName("heading");
        return label;
    }
    void eqPanel(QVBoxLayout *box) {
        auto top=new QHBoxLayout;
        top->addWidget(heading("EQ"));top->addStretch();
        for(auto item:{"eqFlat","eqBass","eqVocals","eqWarm","eqAir","eqRock","eqCustom"})preset->addItem(t(item));
        preset->setAccessibleName(t("eqPreset"));
        top->addWidget(preset);
        top->addWidget(eq);
        box->addLayout(top);
        box->addWidget(curve);
        auto grid=new QGridLayout;
        QStringList titles={"",t("eqShape"),"Hz","dB","Q"};
        for(int j=1;j<5;j++)grid->addWidget(new QLabel(titles[j]),0,j);
        for(int i=0;i<5;i++){
            auto saved=settings.value("band"+QString::number(i)).toList();
            bands[i]=presets[0][i];
            if(saved.size()==5)bands[i]={saved[0].toInt(),saved[1].toFloat(),saved[2].toFloat(),saved[3].toFloat(),saved[4].toBool()};
            active[i]=new QCheckBox(QString::number(i+1));
            active[i]->setAccessibleName(t("eqBandEnabled")+" "+QString::number(i+1));
            grid->addWidget(active[i],i+1,0);
            auto apply=[this,i]{
                if(editing)return;
                bands[i]={shape[i]->currentIndex(),float(controls[i][0]->value()),float(controls[i][1]->value()),
                          float(controls[i][2]->value()),active[i]->isChecked()};
                preset->setCurrentIndex(6);
                configure();
            };
            connect(active[i],&QCheckBox::toggled,this,apply);
            shape[i]=new QComboBox;
            for(auto key:{"eqBell","eqLowShelf","eqHighShelf"})shape[i]->addItem(t(key));
            shape[i]->setAccessibleName(t("eqShape")+" "+QString::number(i+1));
            grid->addWidget(shape[i],i+1,1);
            connect(shape[i],&QComboBox::currentIndexChanged,this,apply);
            for(int j=0;j<3;j++){
                auto spin=controls[i][j]=new QDoubleSpinBox;
                spin->setDecimals(j);
                spin->setRange(j==0?20:j==1?-12:.25,j==0?20000:j==1?12:8);
                spin->setSingleStep(j==0?10:j==1?.5:.05);
                spin->setAccessibleName(titles[j+2]+" "+QString::number(i+1));
                spin->setKeyboardTracking(false);
                grid->addWidget(spin,i+1,j+2);
                connect(spin,&QDoubleSpinBox::valueChanged,this,apply);
            }
        }
        box->addLayout(grid);
        updateBands();
        preset->setCurrentIndex(settings.contains("band0")?6:0);
        connect(preset,&QComboBox::activated,this,[this](int n){
            if(n>=6)return;
            std::copy_n(presets[n],5,bands);
            updateBands();
            eq->set(true);
        });
    }
    void updateBands() {
        editing=true;
        for(int i=0;i<5;i++){
            auto &b=bands[i];
            active[i]->setChecked(b.enabled);
            shape[i]->setCurrentIndex(b.kind);
            controls[i][0]->setValue(b.frequency);
            controls[i][1]->setValue(b.gain);
            controls[i][2]->setValue(b.q);
        }
        editing=false;
    }
    void nowPlaying() {
        auto bus=QDBusConnection::sessionBus();
        if(!bus.isConnected())return;
        player.clear();
        QString title;
        auto names=bus.interface()->registeredServiceNames();
        auto services=names.value();
        for(auto name:services) {
            if(!name.startsWith("org.mpris.MediaPlayer2."))continue;
            auto req=QDBusMessage::createMethodCall(name,"/org/mpris/MediaPlayer2",
                "org.freedesktop.DBus.Properties","GetAll");
            req<<"org.mpris.MediaPlayer2.Player";
            QDBusReply<QVariantMap> result=bus.call(req,QDBus::Block,150);
            if(!result.isValid())continue;
            auto props=result.value();
            auto meta=qdbus_cast<QVariantMap>(props.value("Metadata"));
            player=name;
            title=meta.value("xesam:title").toString();
            if(props.value("PlaybackStatus")=="Playing")break;
        }
        song->setText(title.isEmpty()?t("nowPlaying"):song->fontMetrics().elidedText(title,Qt::ElideRight,210));
    }
public:
    Studio(){
        setWindowTitle("Vinyl Tone");
        setWindowIcon(QIcon(":/icon.png"));
        auto root=new QVBoxLayout(this);
        root->setContentsMargins(20,12,20,16);
        root->setSpacing(12);
        auto header=new QHBoxLayout;
        auto logo=new QLabel("Vinyl Tone");
        logo->setStyleSheet("font: bold 28px 'DejaVu Serif'; color:#fff0dc");
        header->addWidget(logo);header->addSpacing(16);
        header->addWidget(status);header->addStretch();
        auto lang=new QComboBox;
        lang->addItems({"English","Русский","Español","简体中文"});
        lang->setCurrentIndex(language);
        lang->setAccessibleName(t("languageMenu"));
        connect(lang,&QComboBox::activated,this,[this](int n){
            if(n==language)return;
            settings.setValue("language",locales[n]);save();QCoreApplication::exit(42);
        });
        auto help=new QPushButton("?");
        help->setAccessibleName(t("help"));
        connect(help,&QPushButton::clicked,this,[this]{
            QMessageBox::information(this,"Vinyl Tone " VINYL_VERSION,local(
                "Choose your speakers or headphones under Output. In your system mixer, send the player or all audio to Vinyl Tone. Off keeps music playing without effects. Click the record to change its color. Media keys control the active MPRIS player independently.",
                "Выберите колонки или наушники в поле «Выход». В системном микшере направьте плеер или весь звук в Vinyl Tone. «Выкл» возвращает исходный звук без паузы. Щелчок по пластинке меняет цвет. Кнопки воспроизведения управляют активным плеером MPRIS независимо.",
                "Elige los altavoces o auriculares en Salida. En el mezclador del sistema envía el reproductor o todo el audio a Vinyl Tone. Apagado mantiene la música sin efectos. Pulsa el disco para cambiar el color. Los controles actúan sobre el reproductor MPRIS activo.",
                "在输出中选择扬声器或耳机。在系统混音器中将播放器或全部音频发送到 Vinyl Tone。关掉音效不影响播放。点击唱片更换颜色。播放按钮单独控制活动的 MPRIS 播放器。"));
        });
        power=new Switch(t("processing"),settings.value("power",true).toBool());
        eq=new Switch(t("equalizer"),settings.value("eq",true).toBool());
        amp=new Switch(t("ampTitle"),settings.value("amp",true).toBool());
        header->addWidget(lang);header->addWidget(help);header->addSpacing(10);
        header->addWidget(new QLabel(t("processing")));header->addWidget(power);
        root->addLayout(header);
        auto columns=new QHBoxLayout;
        auto left=new QVBoxLayout, right=new QVBoxLayout;
        columns->setSpacing(16);columns->addLayout(left,10);columns->addLayout(right,11);
        root->addLayout(columns);
        left->addWidget(deck,1);
        auto transport=new QHBoxLayout;
        song->setTextFormat(Qt::PlainText);
        song->setSizePolicy(QSizePolicy::Ignored,QSizePolicy::Preferred);
        transport->addWidget(song,1);
        for(auto method:{"Previous","PlayPause","Next"}){
            auto button=new QPushButton;
            QString action(method);
            button->setText(action=="Previous"?"|◀":action=="Next"?"▶|":"▶ Ⅱ");
            button->setAccessibleName(t(action=="Previous"?"previousTrack":action=="Next"?"nextTrack":"playPause"));
            button->setEnabled(false);
            connect(&media,&QTimer::timeout,button,[this,button]{button->setEnabled(!player.isEmpty());});
            connect(button,&QPushButton::clicked,this,[this,action]{
                if(!player.isEmpty())QDBusConnection::sessionBus().send(QDBusMessage::createMethodCall(
                    player,"/org/mpris/MediaPlayer2","org.mpris.MediaPlayer2.Player",action));
            });
            transport->addWidget(button);
        }
        left->addLayout(transport);
        auto vinyl=panel(left);
        auto choose=new QHBoxLayout;
        choose->addWidget(heading(t("vinyl")));choose->addStretch();
        profile->addItems({t("hiFi"),t("warm"),t("vintage")});
        profile->setCurrentIndex(settings.value("profile",1).toInt());
        choose->addWidget(profile);vinyl->addLayout(choose);
        color=slider(vinyl,"coloration","color",65);
        noise=slider(vinyl,"recordNoise","noise",15);
        auto line=new QHBoxLayout;
        line->addWidget(new QLabel(t("meterOutput")));
        output->setSizeAdjustPolicy(QComboBox::AdjustToMinimumContentsLengthWithIcon);
        output->setMinimumContentsLength(10);
        output->setAccessibleName(t("meterOutput"));
        line->addWidget(output,1);
        auto refresh=new QPushButton("↻");
        refresh->setAccessibleName(local("Refresh","Обновить","Actualizar","刷新"));
        line->addWidget(refresh);
        connect(refresh,&QPushButton::clicked,this,[this]{refreshOutputs();});
        connect(output,&QComboBox::activated,this,[this]{connectOutput();});
        left->addLayout(line);
        eqPanel(panel(right));
        auto tube=panel(right);
        auto tubeTop=new QHBoxLayout;
        tubeTop->addWidget(heading(t("amp")));tubeTop->addStretch();
        model->addItems({"300B SET","KT88 Push-Pull","EL84 Chime","6L6 Reserve","6V6 Velvet"});
        model->setCurrentIndex(settings.value("model",0).toInt());
        model->setAccessibleName(t("ampTitle"));
        tubeTop->addWidget(model);tubeTop->addWidget(amp);
        tube->addLayout(tubeTop);
        ampImage->setAlignment(Qt::AlignCenter);
        tube->addWidget(ampImage,1);
        drive=slider(tube,"ampDrive","drive",45);
        auto meters=new QGridLayout;
        for(int i=0;i<4;i++){
            if(i%2==0)meters->addWidget(new QLabel(t(i?"meterOutput":"meterInput")),0,i,2,1);
            auto bar=bars[i]=new QProgressBar;
            bar->setRange(0,60);bar->setValue(0);bar->setTextVisible(false);bar->setFixedHeight(6);
            meters->addWidget(bar,i%2,i%2?i:i+1);
        }
        right->addLayout(meters);
        auto hint=new QLabel(local("System mixer  →  Vinyl Tone  →  Output","Системный микшер  →  Vinyl Tone  →  Выход",
                                   "Mezclador del sistema  →  Vinyl Tone  →  Salida","系统混音器  →  Vinyl Tone  →  输出"));
        hint->setObjectName("hint");root->addWidget(hint);
        for(auto sw:{power,eq,amp})sw->changed=[this](bool){configure();};
        for(auto combo:{profile,model})connect(combo,&QComboBox::currentIndexChanged,this,[this]{configure();});
        deck->toggle=[this]{power->set(!power->on);};
        elapsed.start();
        refreshOutputs();
        connect(&timer,&QTimer::timeout,this,[this]{tick();});
        timer.start(33);
        connect(&media,&QTimer::timeout,this,[this]{nowPlaying();});
        media.start(1500);
        nowPlaying();
        resize(1010,726);
    }
    ~Studio() override {save();audio_close(audio);}
};

int main(int argc,char **argv) {
    QApplication app(argc,argv);
    app.setOrganizationName("VinylTone");
    app.setApplicationName("vinyl-tone");
    app.setDesktopFileName("vinyl-tone");
    app.setStyle("Fusion");
    app.setStyleSheet(R"(
      QWidget {background:#1b1a19; color:#eee5d8; font:13px 'DejaVu Sans'}
      QLabel,QCheckBox,QSlider {background:transparent}
      QLabel#heading {font:bold 17px 'DejaVu Serif';color:#f6dcb5}
      QLabel#hint {color:#c4b8a8;font-size:12px}
      QFrame#card {background:#262524;border:1px solid #403a35;border-radius:14px}
      QPushButton,QComboBox,QDoubleSpinBox {background:#34312f;border:1px solid #504a43;
        border-radius:6px;padding:4px 7px;min-height:21px;selection-background-color:#845325}
      QComboBox {padding-right:22px}
      QPushButton:hover,QComboBox:hover,QDoubleSpinBox:focus {border-color:#e4ac6e}
      QPushButton:disabled {color:#867f76}
      QWidget#switch {background:#25272a;border-radius:19px}
      #switch QPushButton {border:0;padding:0;background:transparent;color:#c3c5c9;font-weight:bold;border-radius:16px}
      QPushButton#on:checked {background:#ffb866;color:#26170a}
      QPushButton#off:checked {background:#54575d;color:white}
      QSlider::groove:horizontal,QProgressBar {height:5px;border:0;border-radius:2px;background:#48443e}
      QSlider::sub-page:horizontal,QProgressBar::chunk {background:#e9ae69;border-radius:2px}
      QSlider::handle:horizontal {width:14px;margin:-5px 0;border-radius:7px;background:#ffcb8b}
    )");
    QLockFile lock(QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation)+"/vinyl-tone.lock");
    lock.setStaleLockTime(0);
    if(!lock.tryLock())return 1;
    int code;
    do {
        loadLanguage();
        Studio window;
        window.show();
        if(app.arguments().contains("--check-ui"))QTimer::singleShot(700,&window,[&]{
            app.exit(window.grab().save("window.png")?0:2);
        });
        code=app.exec();
    } while(code==42);
    return code;
}
