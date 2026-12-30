# Revelation · Обои и палитры

Обои, фильтры, палитры и ASCII. Для меню выбора нужны панели. Зависимости — `core`.

Для отдельных функций в Arch Linux используются пакеты `python-pillow imagemagick swaybg xorg-xrdb python-pip`.

Это самостоятельный репозиторий модуля для Revelation Control. Скопируй его в каталог с репозиториями под именем `revelation-wallpapers`. После установки Control выполни из корня модуля

```bash
~/.local/bin/revelation install --source "$(dirname "$PWD")" wallpapers
~/.local/bin/revelation start
```

Менеджер собирает зафиксированную в Git версию. В локальном режиме используется HEAD. Для обновления и удаления доступны `revelation update wallpapers` и `revelation remove wallpapers`. Другие модули могут требовать этот компонент. Список зависимостей показывает `revelation status`.

## Устройство модуля

В `module.json` хранится контракт версии 1. Точка входа — `WallpaperModule.qml`. Содержимое `profile/` попадает в общий профиль Quickshell только после выбора модуля. Изменения в контракте требуют обновления каталога в репозитории Control.

Проверка программ на Rust

```bash
cargo test --offline --locked --all-targets
```

Исходная версия выделена из `dogma03/sandy-shell` на коммите `de6e0cf`. Там сохранена история до разделения.
