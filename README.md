# Revelation · Обои и палитры

Обои, фильтры, палитры и ASCII. Для меню выбора нужны панели. Зависимости — `core`.

Для отдельных функций в Arch Linux используются пакеты `python-pillow imagemagick swaybg xorg-xrdb python-pip`.

Положи этот Git-репозиторий в общую папку рядом с зависимостями под именем `revelation-wallpapers`. Для чистого профиля после установки Control выполни из корня модуля

```bash
~/.local/bin/revelation install --source "$(dirname "$PWD")" wallpapers
~/.local/bin/revelation start
```

Если уже есть цельный профиль, сначала открой «Модули» в Control и перенеси его. В локальном режиме устанавливается HEAD. Для обновления и удаления доступны `revelation update wallpapers` и `revelation remove wallpapers`. Предпросмотр зависимостей и пакетов доступен через `revelation install --plan wallpapers`.

## Подготовка

Положи изображения в `~/Wallpapers`. Если нет совместимого pywal, запусти `./setup.sh`. Это отдельная загрузка pywal16 в пользовательское окружение Python. Скрипт не изменяет системный Python. Для выбора мышью нужен модуль `panels`, для кнопки на панели — `bar`. Случайные обои можно вызвать напрямую.

```bash
qs -c kiroshi ipc call kiroshi randomWallpaper
```

Проверки преобразования изображений используют синтетические файлы, Pillow и ImageMagick.

```bash
python3 -IB -m unittest discover -s tests
```

## Устройство модуля

В `module.json` хранится контракт версии 1. Точка входа — `WallpaperModule.qml`. Содержимое `profile/` попадает в общий профиль Quickshell только после выбора модуля. Изменения в контракте требуют обновления каталога в репозитории Control.

Проверка программ на Rust

```bash
cargo test --offline --locked --all-targets
```

Исходная версия выделена из [dogma03/Revelation-shell](https://github.com/dogma03/Revelation-shell) на коммите `de6e0cf`. Там сохранена история до разделения.
