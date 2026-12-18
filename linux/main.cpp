#include "theme.h"
#include "sources.h"
#include "edition.h"
#include "help.h"
#include <cstring>
#include "deck.h"
#include "session.h"
#include "presets.h"
#include <QtWidgets>
#include "player.h"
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
        setFixedSize(126,34);
        setAttribute(Qt::WA_StyledBackground);
        setObjectName("switch");
        for(int i=0;i<2;i++) {
            auto b=buttons[i]=new QPushButton(t(i?"enable":"disable"));
            b->setAccessibleName(name+", "+b->text());
            b->setObjectName(i?"on":"off");
            b->setCheckable(true);
            b->setFixedSize(60,28);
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
    Curve(VinylEQBand *data):bands(data){setFixedHeight(92);}
    void paintEvent(QPaintEvent*) override {
        QPainter p(this);
        p.setRenderHint(QPainter::Antialiasing);
        p.fillRect(rect(),QColor("#171929"));
        p.setPen(QColor("#38394a"));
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
        auto fill=path;
        fill.lineTo(width(),height());fill.lineTo(0,height());
        QLinearGradient shade(0,0,0,height());
        auto tint=palette().color(QPalette::Highlight);tint.setAlpha(90);shade.setColorAt(0,tint);shade.setColorAt(1,Qt::transparent);
        p.fillPath(fill,shade);
        p.setPen(QColor("#a49f96"));
        for(int f:{50,100,200,500,1000,2000,5000,10000})
            p.drawText(x(f)+3,height()-5,f<1000?QString::number(f):QString::number(f/1000)+"k");
        p.drawText(5,14,"+12");p.drawText(5,height()-8,"−12");
        p.setPen(QPen(palette().color(QPalette::Highlight),2));
        p.drawPath(path);
        p.setBrush(QColor("#171929"));
        for(int i=0;i<5;i++)if(bands[i].enabled){
            double f=bands[i].frequency;float db;
            vinyl_eq_response(bands,5,48000,&f,&db,1);
            p.drawEllipse(QPointF(x(f),y(db)),3.5,3.5);
        }
    }
};

static void applySkin(QApplication &app,int skin){
    auto palette=app.palette();
    auto &f=finishes[skin];
    for(auto role:{QPalette::Window,QPalette::Base,QPalette::Button})palette.setColor(role,f.background);
    for(auto role:{QPalette::WindowText,QPalette::Text,QPalette::ButtonText})palette.setColor(role,skin==2?"#292525":"#f2efe8");
    palette.setColor(QPalette::Highlight,f.accent);
    palette.setColor(QPalette::HighlightedText,f.ink);
    app.setPalette(palette);
    app.setStyleSheet(QString::fromStdString(theme(R"(
      QLabel#heading {font-size:15px;font-weight:bold}
      QLabel#state {color:#abcabb}
      QFrame#card {background:#232529;border:1px solid #383b40;border-radius:10px}
      QComboBox,QDoubleSpinBox,QPushButton {background:#303338;border:1px solid #45484d;border-radius:5px;min-height:25px;padding:1px 7px}
      QComboBox:hover,QPushButton:hover,QDoubleSpinBox:focus {border-color:#da9e61}
      QPushButton:disabled {color:#85898c}
      QWidget#switch {background:#101215;border-radius:8px}
      #switch QPushButton {border:0;padding:0;background:transparent;color:#b1b5bd;border-radius:6px}
      #switch QPushButton:checked {background:#edac6d;color:#21190f;font-weight:bold}
      QSlider::groove:horizontal,QProgressBar {background:#424447;height:5px;border-radius:2px}
      QSlider::sub-page:horizontal,QProgressBar::chunk {background:#edac6d;border-radius:2px}
      QSlider::handle:horizontal {background:#f6e5c9;width:14px;margin:-5px 0;border-radius:7px}
    )",skin)));
}

class Studio : public QWidget {
    Audio *audio=nullptr;
    Visual visual;
    Canvas *deck=new Canvas(visual,View::Deck),*ampImage=new Canvas(visual,View::Amp);
    Canvas *cover=new Canvas(visual,View::Thumbnail),*room=new Canvas(visual,View::Room,this);
    QSettings settings;
    QLabel *status=new QLabel, *song=new QLabel;
    const bool checking=qApp->arguments().contains("--check-ui");
    Sources sources;
    QComboBox *pressing=new QComboBox;
    QComboBox *source=new QComboBox,*output=new QComboBox,*preset=new QComboBox,*model=new QComboBox,*profile=new QComboBox;
    Switch *power, *eq, *amp;
    QSlider *color,*noise,*drive;
    QProgressBar *bars[4];
    VinylEQBand bands[5];
    QDoubleSpinBox *controls[5][3];
    QComboBox *shape[5];
    QCheckBox *active[5];
    Curve *curve=new Curve(bands);
    music::Player player;
    bool editing=false;
    QElapsedTimer elapsed;
    QTimer timer,media;

    void configure() {
        if(editing) return;
        int index=model->currentIndex()+1;
        visual.model=std::max(0,index-1);
        ampImage->update();room->update();
        audio_disc(audio,visual.rpm,visual.pickup,visual.wear);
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
        tracks.stop();
        audio_close(audio);
        audio=audio_open(output->currentData().toString().toUtf8().constData());
        configure();
        tick();
    }
    void tick() {
        int state=audio_status(audio);
        editor.search.poll();
        if(!library.complete())QMessageBox::warning(this,t("recordShelf"),t("recordError"));
        if(library.tick(tracks,visual.wear))configure();
        if(tracks.poll(state>0) || (!tracks.active() && player.changed()))nowPlaying();
        openMusic->setEnabled(!tracks.loading());
        auto id=source->currentData().toString();
        if(sources.update(audio,power->on && state>0,id.toStdString(),checking)){
            QSignalBlocker lock(source);
            while(source->count()>2)source->removeItem(2);
            for(auto &app:sources.apps){
                auto name=QString::fromStdString(app);
                source->addItem(name,name);
            }
            source->setCurrentIndex(source->findData(id));
        }
        QString message=t(sources.status(state));
        if(state<0)message+=" · PipeWire";
        if(tracks.loading())message=t("readingMusic");
        else if(!tracks.error.empty())message=t(QString::fromStdString(tracks.error));
        else if(tracks.skipped)message+=" · "+t("skippedSongs")+" "+QString::number(tracks.skipped);
        if(status->text()!=message) status->setText(message);
        float levels[4];
        audio_peaks(audio,levels);
        for(int i=0;i<4;i++) {
            int db=int(20*std::log10(std::max(.001f,levels[i])));
            bars[i]->setValue(std::max(db+60,bars[i]->value()-2));
        }
        if(pressing->currentIndex()!=visual.disc)pressing->setCurrentIndex(visual.disc);
        bool sweeping=visual.brush>=0 || visual.exchange<1;
        double before=visual.arm;
        auto prior=visual.art;
        if(visual.tick(std::min(.1,elapsed.restart()/1000.),state==2,power->on,amp->on,std::max(levels[2],levels[3]))){
            if(state==2 && power->on)visual.angle=audio_turn(audio)*6.283185307179586;
            if(room->isVisible())room->update();
            else {
                if(sweeping || before!=visual.arm || state==2 || prior!=visual.art || visual.disc==7)deck->update();
                ampImage->update();
                if(prior!=visual.art)cover->update();
            }
        }
    }
    void save() {
        settings.setValue("skin",visual.skin);
        settings.setValue("pressing",visual.disc);
        settings.setValue("color",color->value());
        settings.setValue("drive",drive->value());
        settings.setValue("noise",noise->value());
        settings.setValue("rpm",visual.rpm);
        settings.setValue("pickup",visual.pickup);
        settings.setValue("wear",visual.wear);
        settings.setValue("profile",profile->currentIndex());
        settings.setValue("model",model->currentIndex());
        settings.setValue("power",power->on);
        settings.setValue("source",source->currentData());
        settings.setValue("amp",amp->on);
        settings.setValue("eq",eq->on);
        for(int i=0;i<5;i++) {
            auto &b=bands[i];
            settings.setValue("band"+QString::number(i),QString("%1 %2 %3 %4 %5").arg(b.kind).arg(b.frequency).arg(b.gain).arg(b.q).arg(int(b.enabled)));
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
        box->setContentsMargins(14,8,14,8);
        box->setSpacing(6);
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
        top->addWidget(heading(t("equalizer")));top->addStretch();
        for(auto item:{"eqFlat","eqBass","eqVocals","eqWarm","eqAir","eqRock","eqCustom"})preset->addItem(t(item));
        preset->setAccessibleName(t("eqPreset"));
        top->addWidget(preset);
        top->addWidget(eq);
        box->addLayout(top);
        box->addWidget(curve);
        auto grid=new QGridLayout;
        grid->setVerticalSpacing(4);
        QStringList titles={"",t("eqShape"),"Hz","dB","Q"};
        for(int j=1;j<5;j++)grid->addWidget(new QLabel(titles[j]),0,j);
        for(int i=0;i<5;i++){
            auto saved=settings.value("band"+QString::number(i)).toString().split(' ');
            bands[i]=presets[0][i];
            if(saved.size()==5)bands[i]={saved[0].toInt(),saved[1].toFloat(),saved[2].toFloat(),saved[3].toFloat(),bool(saved[4].toInt())};
            active[i]=new QCheckBox(QString::number(i+1));
            active[i]->setAccessibleName(t("eqBandEnabled")+" "+QString::number(i+1));
            grid->addWidget(active[i],i+1,0);
            auto apply=[this,i]{
                if(editing)return;
                bands[i]={shape[i]->currentIndex(),float(controls[i][0]->value()),float(controls[i][1]->value()),
                          float(controls[i][2]->value()),active[i]->isChecked()};
                preset->setCurrentIndex(presetIndex(bands));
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
        preset->setCurrentIndex(presetIndex(bands));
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
    music::Queue tracks;
    shelf::Session library;
    shelf::Editor editor;
    void editRecord(shelf::Record r){
        editor.tr=[](auto key){return t(key).toStdString();};
        editor.choose=[this](auto title,auto items){
            QDialog dlg(this);dlg.setWindowTitle(t("edTitle"));
            QVBoxLayout box(&dlg);
            QLabel heading(QString::fromStdString(title));heading.setTextFormat(Qt::PlainText);heading.setWordWrap(true);
            QListWidget list;list.setMinimumSize(440,210);
            for(auto &item:items)list.addItem(QString::fromStdString(item));
            box.addWidget(&heading);box.addWidget(&list);
            connect(&list,&QListWidget::itemClicked,&dlg,&QDialog::accept);
            connect(&list,&QListWidget::itemActivated,&dlg,&QDialog::accept);
            return dlg.exec()?list.currentRow():-1;
        };
        editor.input=[this](std::string title,std::string &value,std::string *artist){
            QDialog dlg(this);dlg.setWindowTitle(t("edTitle"));
            QFormLayout box(&dlg);
            QLabel hint(QString::fromStdString(title));hint.setWordWrap(true);box.addRow(&hint);
            QLineEdit field(QString::fromStdString(value)),credit;
            field.setMinimumWidth(330);
            box.addRow(t(artist?"edAlbum":"edSides"),&field);
            if(artist){credit.setText(QString::fromStdString(*artist));box.addRow(t("edArtist"),&credit);}
            QDialogButtonBox buttons(QDialogButtonBox::Ok|QDialogButtonBox::Cancel);
            connect(&buttons,&QDialogButtonBox::accepted,&dlg,&QDialog::accept);
            connect(&buttons,&QDialogButtonBox::rejected,&dlg,&QDialog::reject);
            box.addRow(&buttons);
            if(!dlg.exec())return false;
            value=field.text().trimmed().toStdString();
            if(artist)*artist=credit.text().trimmed().toStdString();
            return true;
        };
        editor.alert=[this](auto msg){QMessageBox::information(this,t("edTitle"),QString::fromStdString(msg));};
        editor.save=[this](auto &record){
            if(library.current.title==record.title){
                if(tracks.active() || tracks.loading())return false;
                library.reset();
            }
            return library.edit(record);
        };
        editor.open(r);
    }

    QPushButton *keys[3], *openMusic;
    void chooseMusic(music::Kind kind) {
        QStringList names;
        if(kind==music::Folder) {
            auto folder=QFileDialog::getExistingDirectory(this,t("folderChoice"));
            if(!folder.isEmpty()) names<<folder;
        } else if(kind==music::Playlist) {
            auto file=QFileDialog::getOpenFileName(this,t("playlistChoice"),{}, "*.m3u *.m3u8 *.pls *.M3U *.M3U8 *.PLS");
            if(!file.isEmpty()) names<<file;
        } else {
            names=QFileDialog::getOpenFileNames(this,t("filesChoice"),{},
                "*.mp3 *.flac *.wav *.aiff *.aif *.ogg *.opus *.oga *.au *.caf *.wave;;*");
        }
        music::Files files;
        for(auto &name:names)files.emplace_back(name.toStdString());
        if(!tracks.loading()){library.reset();visual.empty=false;visual.size=12;}
        tracks.open(kind,std::move(files));
    }
    void showQueue(){
        QDialog dialog(this);
        dialog.setWindowTitle(t("playQueue"));
        auto box=new QVBoxLayout(&dialog);
        auto list=new QListWidget;
        for(auto &path:tracks.files())list->addItem(QString::fromStdString(path.filename().string()));
        list->setCurrentRow(int(tracks.current()));
        box->addWidget(list);
        auto stop=new QPushButton(t("stopQueue"));
        box->addWidget(stop);
        connect(stop,&QPushButton::clicked,&dialog,[&]{ tracks.stop(); dialog.reject(); });
        connect(list,&QListWidget::itemClicked,&dialog,[&]{ dialog.accept(); });
        connect(list,&QListWidget::itemActivated,&dialog,[&]{ dialog.accept(); });
        dialog.resize(420,400);
        if(dialog.exec()==QDialog::Accepted)tracks.select(list->currentRow());
        nowPlaying();
    }
    void musicMenu(QHBoxLayout *row) {
        openMusic=new QPushButton(t("openMusic"));
        auto menu=new QMenu(openMusic);
        menu->addAction(t("filesChoice"),this,[this]{chooseMusic(music::Tracks);});
        menu->addAction(t("folderChoice"),this,[this]{chooseMusic(music::Folder);});
        menu->addAction(t("playlistChoice"),this,[this]{chooseMusic(music::Playlist);});
        menu->addSeparator();
        auto list=menu->addAction(t("playQueue"),this,[this]{showQueue();});
        auto stop=menu->addAction(t("stopQueue"),this,[this]{tracks.stop();nowPlaying();});
        connect(menu,&QMenu::aboutToShow,this,[this,list,stop]{
            list->setEnabled(tracks.active());stop->setEnabled(tracks.active());
        });
        auto collection=menu->addMenu(t("recordShelf"));
        connect(collection,&QMenu::aboutToShow,this,[this,collection]{
            collection->clear();
            collection->addAction(t("storeRecord"),this,[this]{
                if(!tracks.active())return;
                auto files=tracks.files();
                bool ok=false;
                auto name=QInputDialog::getText(this,t("recordShelf"),t("storeRecord"),QLineEdit::Normal,
                    QString::fromStdString(files.front().stem().string()),&ok).trimmed();
                if(ok && !name.isEmpty())library.import(files,visual.pickup,name.toStdString());
            })->setEnabled(tracks.active());
            collection->addAction(t("splitQueue"),this,[this]{library.import(tracks.files(),visual.pickup);})->setEnabled(tracks.active() && !library.pending.valid());
            collection->addAction(t("cleanSurface"),this,[this]{library.clean();visual.wear=0;visual.brush=0;configure();});
            library.flush();
            int group=settings.value("shelfGroup",7).toInt(),order=settings.value("shelfSort",0).toInt();
            bool reverse=settings.value("shelfReverse",false).toBool();
            auto choices=[&](const char *key,auto &options,int selected){
                auto menu=collection->addMenu(t(key));
                for(int n:options){
                    auto action=menu->addAction(t(shelf::fields[n]),this,[this,key,n]{settings.setValue(key,n);});
                    action->setCheckable(true);action->setChecked(n==selected);
                }
                return menu;
            };
            choices("shelfGroup",shelf::grouping,group);
            auto sorting=choices("shelfSort",shelf::ordering,order);
            sorting->addSeparator();
            auto direction=sorting->addAction(t("shelfReverse"),this,[this,reverse]{settings.setValue("shelfReverse",!reverse);});
            direction->setCheckable(true);direction->setChecked(reverse);
            collection->addSeparator();
            QMenu *section=collection;
            std::string last;
            for(auto &entry:shelf::arrange(shelf::records(),group,order,reverse)){
                auto &r=entry.record;
                if(group!=7 && (section==collection || last!=entry.groupKey)){
                    last=entry.groupKey;
                    section=collection->addMenu(entry.group.empty()?t("shelfUnknown"):QString::fromStdString(entry.group).replace("&","&&"));
                }
                auto sub=section->addMenu(QString::fromStdString((entry.year.empty()?"":entry.year+" · ")+r.label()).replace("&","&&"));
                sub->setIcon(QIcon(QString::fromStdString(r.thumbnail())));
                for(int i=0;i<r.sides();i++){
                    if(r.end(i)==r.end(i-1))continue;
                    sub->addAction(QString::number(i/2+1)+" · "+QChar(65+i),this,[this,r,i]{
                        if(tracks.loading())return;
                library.select(r,i,visual);
                        configure();tracks.open(music::Tracks,r.side(i));nowPlaying();
                    });
                }
                sub->addAction(t("edTitle"),this,[this,r]{editRecord(r);})->setEnabled(library.current.title!=r.title || (!tracks.active() && !tracks.loading()));
                sub->addAction(t("listenLog"),this,[this,r]{
                    QMessageBox box(this);
                    box.setWindowTitle(t("listenLog"));box.setTextFormat(Qt::PlainText);
                    box.setText(QString::fromStdString(r.label()));box.setDetailedText(QString::fromStdString(r.history));box.exec();
                });
                sub->addAction(t("removeRecord"),this,[this,r]{
                    if(library.current.title==r.title)library.reset();
                    if(!shelf::update({r.title,{},0,0,0}))QMessageBox::warning(this,t("recordShelf"),t("recordError"));
                });
            }
        });
        auto options=[this,menu](QString title,auto &labels,int &value,bool wear=false){
            auto sub=menu->addMenu(title);
            connect(sub,&QMenu::aboutToShow,this,[this,sub,&labels,&value,wear]{
                sub->clear();
                int i=0;
                for(auto label:labels){
                    int n=wear?shelf::wearValues[i]:i;
                    auto item=sub->addAction(label,this,[this,&value,n]{value=n;configure();});
                    item->setCheckable(true);item->setChecked(value==n);
                    ++i;
                }
            });
        };
        options("RPM",shelf::speeds,visual.rpm);
        options("MM / MC",shelf::pickups,visual.pickup);
        options(t("recordWear"),shelf::wears,visual.wear,true);
        openMusic->setMenu(menu);
        row->addWidget(openMusic);
    }
    void updateKeys(){
        for(int i=0;i<3;i++)keys[i]->setEnabled(tracks.active()?tracks.can(i-1):player.available());
        bool playing=tracks.active()?tracks.playing():player.playing;
        keys[1]->setText(playing?"Ⅱ":"▶");
        keys[1]->setAccessibleName(t(playing?"pause":"play"));
        keys[1]->setToolTip(keys[1]->accessibleName());
    }

    void artwork(const std::string &url,const std::string &file=""){
        auto old=visual.art;
        visual.artwork(url,file);
        if(old!=visual.art){cover->update();deck->update();room->update();}
    }
    void nowPlaying() {
        if(tracks.active()){
            artwork("",tracks.files()[tracks.current()].string());
            song->setText(song->fontMetrics().elidedText(QString::fromStdString(tracks.label()),Qt::ElideRight,std::max(80,song->width())));
            updateKeys();
            return;
        }
        player.refresh();
        updateKeys();
        artwork(player.art);
        auto title=QString::fromStdString(player.title);
        song->setText(title.isEmpty()?t("nowPlaying"):song->fontMetrics().elidedText(title,Qt::ElideRight,210));
    }
public:
    Studio(){
        visual.disc=std::clamp(settings.value("pressing",0).toInt(),0,16);
        visual.rpm=std::clamp(settings.value("rpm",0).toInt(),0,2);
        visual.pickup=std::clamp(settings.value("pickup",1).toInt(),0,2);
        visual.wear=std::clamp(settings.value("wear",28).toInt(),0,100);
        visual.skin=std::clamp(settings.value("skin",0).toInt(),0,4);
        applySkin(*qApp,visual.skin);
        setWindowTitle("Vinyl Tone");
        setWindowIcon(QIcon(":/icon.png"));
        auto root=new QVBoxLayout(this);
        root->setContentsMargins(20,12,20,16);
        root->setSpacing(8);
        auto header=new QHBoxLayout;
        auto logo=new QLabel("Vinyl Tone");
        logo->setStyleSheet("font: bold 28px 'DejaVu Serif'");
        header->addWidget(logo);header->addSpacing(16);
        status->setObjectName("state");header->addWidget(status);header->addStretch();
        auto skins=new QComboBox;
        for(auto name:skinNames)skins->addItem(t(name));
        skins->setCurrentIndex(visual.skin);
        skins->setAccessibleName(t("appearance"));
        connect(skins,&QComboBox::activated,this,[this](int n){
            visual.skin=n;applySkin(*qApp,n);deck->update();cover->update();curve->update();ampImage->update();
        });
        auto scene=new QPushButton("3D");
        scene->setToolTip(t("roomTitle"));
        connect(scene,&QPushButton::clicked,room,&QWidget::showFullScreen);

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
            QMessageBox::information(this,t("help"),QString::fromUtf8(helpHeading)+"\n\n"+QString::fromUtf8(helpText[language]));
        });
        power=new Switch(t("processing"),settings.value("power",false).toBool());
        eq=new Switch(t("equalizer"),settings.value("eq",true).toBool());
        amp=new Switch(t("ampTitle"),settings.value("amp",true).toBool());
        header->addWidget(lang);header->addWidget(help);header->addSpacing(10);
        header->addWidget(new QLabel(t("processing")));header->addWidget(power);
        root->addLayout(header);
        auto columns=new QHBoxLayout;
        auto left=new QVBoxLayout, right=new QVBoxLayout;
        right->setSpacing(7);columns->setSpacing(16);columns->addLayout(left,10);columns->addLayout(right,11);
        root->addLayout(columns);
        auto appearance=new QHBoxLayout;
        appearance->addWidget(heading(t("appearance")));
        appearance->addStretch();
        appearance->addWidget(skins);
        for(auto key:discNames)pressing->addItem(t(key));
        pressing->setCurrentIndex(visual.disc);
        connect(pressing,&QComboBox::currentIndexChanged,this,[this](int n){
            visual.disc=n;deck->update();
        });
        appearance->addWidget(pressing);appearance->addWidget(scene);
        left->addLayout(appearance);
        left->addWidget(deck,1);
        auto transport=new QHBoxLayout;
        song->setTextFormat(Qt::PlainText);
        song->setSizePolicy(QSizePolicy::Ignored,QSizePolicy::Preferred);
        transport->addWidget(cover);transport->addWidget(song,1);
        musicMenu(transport);
        int key=0;
        for(auto method:{"Previous","PlayPause","Next"}){
            auto button=keys[key++]=new QPushButton;
            QString action(method);
            button->setText(action=="Previous"?"|◀":action=="Next"?"▶|":"▶");
            button->setAccessibleName(t(action=="Previous"?"previousTrack":action=="Next"?"nextTrack":"play"));
            if(action=="PlayPause")button->setMinimumWidth(36);
            button->setEnabled(false);
            connect(button,&QPushButton::clicked,this,[this,action]{
                if(tracks.active()){
                    tracks.control(action=="Previous"?-1:action=="Next"?1:0);
                    nowPlaying();
                    return;
                }
                player.send(action.toLatin1().constData());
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
        line->setSpacing(12);
        line->addWidget(heading(t("source")));
        source->setAccessibleName(t("source"));
        source->setSizeAdjustPolicy(QComboBox::AdjustToMinimumContentsLengthWithIcon);
        source->addItem(t("systemAudio"),"*");
        source->addItem(t("localOnly"),"");
        auto choice=settings.value("source","*").toString();
        if(!choice.isEmpty() && choice!="*")source->addItem(choice,choice);
        source->setCurrentIndex(source->findData(choice));
        line->addWidget(source,1);
        line->addWidget(heading("  →  "));
        line->addWidget(heading(t("meterOutput")));
        output->setSizeAdjustPolicy(QComboBox::AdjustToMinimumContentsLengthWithIcon);
        output->setMinimumContentsLength(10);
        output->setAccessibleName(t("meterOutput"));
        line->addWidget(output,1);
        auto refresh=new QPushButton;
        refresh->setIcon(style()->standardIcon(QStyle::SP_BrowserReload));
        refresh->setAccessibleName(local("Refresh","Обновить","Actualizar","刷新"));
        line->addWidget(refresh);
        connect(refresh,&QPushButton::clicked,this,[this]{refreshOutputs();});
        connect(output,&QComboBox::activated,this,[this]{connectOutput();});
        root->insertLayout(1,line);
        eqPanel(panel(right));
        auto tube=panel(right);
        auto tubeTop=new QHBoxLayout;
        tubeTop->addWidget(heading(t("ampTitle")));tubeTop->addStretch();
        model->addItems({"300B SET","KT88 Push-Pull","EL84 Chime","6L6 Reserve","6V6 Velvet"});
        model->setCurrentIndex(settings.value("model",0).toInt());
        model->setAccessibleName(t("ampTitle"));
        tubeTop->addWidget(model);tubeTop->addWidget(amp);
        tube->addLayout(tubeTop);
        ampImage->setObjectName("chassis");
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
        for(auto sw:{power,eq,amp})sw->changed=[this](bool){configure();};
        for(auto combo:{profile,model})connect(combo,&QComboBox::currentIndexChanged,this,[this]{configure();});
        deck->choose=[this]{
            QMenu menu(this);
            for(int i=0;i<17;i++){
                auto item=menu.addAction(t(discNames[i]),this,[this,i]{visual.disc=i;deck->update();});
                item->setCheckable(true);item->setChecked(i==visual.disc);
            }
            menu.exec(QCursor::pos());
        };
        deck->toggle=[this]{power->set(!power->on);};
        library.restore(visual,tracks);
        configure();
        auto eject=new QShortcut(QKeySequence("Ctrl+E"),this);
        connect(eject,&QShortcut::activated,this,[this]{library.eject(visual,tracks);nowPlaying();deck->update();});
        elapsed.start();
        refreshOutputs();
        connect(&timer,&QTimer::timeout,this,[this]{tick();});
        timer.start(33);
        connect(&media,&QTimer::timeout,this,[this]{nowPlaying();});
        media.start(1500);
        nowPlaying();
        resize(1090,710);
    }
    QWidget *preview(){
        if(qEnvironmentVariableIsSet("VT_CHECK_ROOM")){
            room->resize(1080,640);room->show();return room;
        }
        return this;
    }
    ~Studio() override {tracks.stop();save();audio_close(audio);}
};

int main(int argc,char **argv) {
    if(argc==2 && !strcmp(argv[1],"--probe")){
        QCoreApplication probe(argc,argv);
        const QString platforms=QLibraryInfo::path(QLibraryInfo::PluginsPath)+"/platforms/";
        return (qEnvironmentVariableIsSet("DISPLAY") && QFile::exists(platforms+"libqxcb.so")) ||
            (qEnvironmentVariableIsSet("WAYLAND_DISPLAY") && !QDir(platforms).entryList({"libqwayland*.so"}).isEmpty()) ? 0 : 1;
    }
    if(!lock_session())return 1;
    QApplication app(argc,argv);
    app.setOrganizationName("VinylTone");
    app.setApplicationName("vinyl-tone");
    app.setDesktopFileName("vinyl-tone");
    int code;
    do {
        loadLanguage();
        Studio window;
        window.show();
        if(app.arguments().contains("--check-ui"))QTimer::singleShot(1100,&window,[&,target=window.preview()]{
            app.exit(target->grab().save("window.png")?0:2);
        });
        code=app.exec();
    } while(code==42);
    return code;
}
