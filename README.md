# Revelation · Обои и палитры

Обои, фильтры, палитры и ASCII. Для меню выбора нужны панели. Зависимости — `core`.

Для отдельных функций в Arch Linux используются пакеты `python-pillow imagemagick swaybg xorg-xrdb python-pip`.

## Установка без Control

Для начала нужны Git и Python 3.12 или новее. Запусти из клона этого репозитория в сеансе Wayland с Quickshell.

```bash
./install.sh --plan
./install.sh
~/.local/bin/revelation start
```

Для установки без сети положи рядом `revelation-core` и выполни `./install.sh --offline`. При отдельном клоне с GitHub установщик получает недостающие зависимости по хешам из `install.sh` у владельца `origin`. Для другого источника задай `REVELATION_SOURCE` с путём к папке репозиториев или адресом вида `https://github.com/dogma03`.

Обычная установка выполняется от пользователя. На Arch Linux `./install.sh --deps` дополнительно предложит установить пакеты через sudo и pacman, включая Rust с Cargo. Для локальных модулей используется последний коммит. Повторный запуск обновляет модуль и его зависимости, сохраняя другие выбранные компоненты. Для переноса старого цельного профиля сначала проверь `./install.sh --migrate --plan`. Вариант `--migrate` заменит его этим набором. Для возврата выполни `~/.local/bin/revelation rollback` и снова `~/.local/bin/revelation start`.

## Настройки

Открой [пример wallpapers.toml](profile/defaults/wallpapers.toml) или редактируй свою копию. Изменения подхватываются после сохранения. При ошибке сохраняются рабочие значения.

```bash
~/.local/bin/revelation config edit wallpapers
~/.local/bin/revelation config check wallpapers
```

Общие параметры находятся в `common.toml`. Команда `revelation config show wallpapers` выводит действующие значения, `revelation config apply wallpapers` повторно применяет все указанные поля. Обновление сохраняет файлы пользователя. Удаление через `revelation remove wallpapers` доступно, пока модуль не нужен другим компонентам.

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

В `module.json` хранится контракт версии 1. Точка входа — `WallpaperModule.qml`. Содержимое `profile/` попадает в общий профиль Quickshell только после выбора модуля. Для общего выпуска обнови каталог и установщики командой `tools/repos.py commit` в репозитории Control.

Проверка программ на Rust

```bash
cargo test --offline --locked --all-targets
```

Исходная версия выделена из [dogma03/Revelation-shell](https://github.com/dogma03/Revelation-shell) на коммите `de6e0cf`. Там сохранена история до разделения.
