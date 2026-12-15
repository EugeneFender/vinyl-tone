# Vinyl Tone для Linux · 0.1.0

Пробная версия для x86-64. Поддерживает стерео через PipeWire, три профиля винила, окраску и шум, пять моделей усилителей и пятиполосный параметрический эквалайзер с шестью пресетами. Кнопки плеера используют MPRIS. Выбор плеера для управления и направление его звука в обработку независимы.

## Установка

Выберите один формат. Для DEB используйте APT, для RPM на Fedora используйте DNF. Они проверят зависимости и при необходимости предложат их установить.

```sh
sudo apt install ./vinyl-tone_0.1.0_amd64.deb
```

```sh
sudo dnf install ./vinyl-tone-0.1.0-1.x86_64.rpm
```

Для AppImage дайте файлу право на запуск и откройте его от обычного пользователя.

```sh
chmod +x VinylTone-0.1.0-x86_64.AppImage
./VinylTone-0.1.0-x86_64.AppImage
```

Нужны glibc 2.36+, libstdc++ от GCC 12 или новее, PipeWire 0.3.65+, менеджер сеанса (например, WirePlumber), pipewire-pulse и pactl из pulseaudio-utils. AppImage также использует системные графические и звуковые библиотеки. При проблемах с FUSE попробуйте параметр `--appimage-extract-and-run`.

## Как услышать эффект

1. Откройте Vinyl Tone. В разделе «Выход» укажите физические колонки или наушники.
2. Запустите музыку. В системном микшере или pavucontrol выберите Vinyl Tone как выход нужного плеера. Для обработки всего звука выберите Vinyl Tone системным выходом. Уже открытые приложения могут потребовать отдельного перенаправления.
3. Сравните «Вкл» и «Выкл». При выключении обработка прекращается, сигнал продолжает проходить. Чтобы сменить цвет, нажмите на пластинку.
4. Если сменили устройство, нажмите ↻ и проверьте выбранный выход. Перед закрытием программы можно вернуть плеер на обычный выход. Виртуальное устройство исчезает при выходе.

## Системное оформление

При каждом запуске программа проверяет XDG_CURRENT_DESKTOP, затем XDG_SESSION_DESKTOP и DESKTOP_SESSION. В KDE Plasma и LXQt она предпочитает Qt 6 Widgets, в GNOME, Cinnamon, MATE, Xfce, Unity, Budgie и Pantheon выбирает GTK 3. В неопознанном окружении первой проверяется GTK, если нет признака KDE_FULL_SESSION.

Для DEB и RPM достаточно одного комплекта библиотек GTK 3.24+ или Qt 6.4+ с Widgets, D-Bus и платформенным плагином. Если предпочтительный интерфейс недоступен, проверяется второй. AppImage дополнительно содержит резервный Qt для X11 или XWayland. Для нативного Wayland в Qt установите системный плагин Qt Wayland. Вид системных элементов зависит от установленных тем.

Эти команды показывают выбранный интерфейс и позволяют запустить его вручную в графическом сеансе.

```sh
vinyl-tone --print-ui
VINYL_UI=gtk vinyl-tone
VINYL_UI=qt vinyl-tone
```

При явном выборе запускается только указанное семейство интерфейса. Для AppImage замените vinyl-tone на путь к файлу. Настройки эффектов, цвета и языка сохраняются при закрытии в `$XDG_CONFIG_HOME/VinylTone/vinyl-tone.conf` (по умолчанию в ~/.config).

## Сборка и проверки

В корне репозитория выполните команды для Podman. Скрипты установки и проверки звука рассчитаны на одноразовые контейнеры. Путь к рабочему столу и пользовательский сервер звука внутрь не передаются.

```sh
mkdir -p .build
podman build --platform linux/amd64 -t vinyl-builder -f linux/packaging/Containerfile linux/packaging
curl -fL https://github.com/AppImage/type2-runtime/releases/download/continuous/runtime-x86_64 -o .build/runtime-x86_64
podman run --rm --network none --platform linux/amd64 \
  -v "$PWD:/src:ro" -v "$PWD/.build:/build:rw" vinyl-builder bash -ec '
  cmake -S linux -B /build/bin -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr
  cmake --build /build/bin -j3
  ctest --test-dir /build/bin --output-on-failure
  linux/packaging/package.sh
  linux/test-ui.sh
  linux/test-appimage.sh
  mkdir -p /run/systemd/{sessions,seats,users}
  VT_UI_CHECK=/build linux/test-audio.sh /build/bin
'
```

Пакеты и SHA256SUMS появятся в .build/dist. Скрипт сверяет SHA-256 загрузчика AppImage с зафиксированным в package.sh. Если upstream обновил continuous, проверьте происхождение новой сборки перед обновлением контрольной суммы.

Тест интерфейсов запускает DEB в Xvfb, проверяет смену окружений, общий файл настроек, содержимое RPM и распакованный AppImage. Проверка звука пропускает стереосигнал через изолированный PipeWire и сравнивает уровни на виртуальном выходе.
