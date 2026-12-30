import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls

RowLayout {
    id: editor
    signal edited()
    required property string imagePath
    property string effect: Wallpaper.filterSettings[0]
    property int strength: Number(Wallpaper.filterSettings[1])
    readonly property var options: [
        ["none", WidgetPrefs.label("Без фильтра", "No filter")], ["dim", WidgetPrefs.label("Темнее", "Darker")], ["blur", WidgetPrefs.label("Размытие", "Blur")],
        ["cyan", WidgetPrefs.label("Бирюза", "Turquoise")], ["amber", WidgetPrefs.label("Янтарь", "Amber")], ["violet", WidgetPrefs.label("Фиолет", "Violet")],
        ["negative", WidgetPrefs.label("Негатив", "Negative")], ["mono", WidgetPrefs.label("Монохром", "Monochrome")], ["sepia", WidgetPrefs.label("Сепия", "Sepia")]
    ]
    spacing: 10
    WallpaperPreview {
        id: preview
        highlightedStyle: stylePicker.popup.visible ? stylePicker.highlightedIndex : -1
        imagePath: editor.imagePath
        effect: editor.effect
        strength: editor.strength
        color: Theme.bg
        border.color: Theme.line
        textColor: Theme.muted
    }
    component FilterButton: Controls.Button {
        id: button
        checkable: true
        leftPadding: 9
        rightPadding: 9
        topPadding: 3
        bottomPadding: 3
        contentItem: Text {
            text: button.text
            color: button.checked ? Theme.bg : Theme.fg
            font.family: Theme.mono
            font.pixelSize: Theme.fontSize - 1
            horizontalAlignment: Text.AlignHCenter
        }
        background: Rectangle {
            color: button.checked ? Theme.accent : button.hovered ? Theme.line : Theme.bg
            border.color: button.visualFocus ? Theme.fg : button.checked ? Theme.accent : Theme.line
        }
    }
    ColumnLayout {
        Layout.fillWidth: true
        RowLayout {
            Layout.fillWidth: true
            FilterButton {
                text: "ASCII"
                checked: WidgetPrefs.asciiWallpaper
                onClicked: WidgetPrefs.save("asciiWallpaper", checked)
            }
            WallpaperComboBox {
                id: stylePicker
                Layout.fillWidth: true
                visible: WidgetPrefs.asciiWallpaper
                widthSample: WidgetPrefs.label("Телетекст", "Teletext")
                Accessible.name: WidgetPrefs.label("Стиль ASCII", "ASCII style")
                model: WidgetPrefs.wallpaperStyleNames
                currentIndex: model.length ? WidgetPrefs.wallpaperStyles.indexOf(WidgetPrefs.asciiWallpaperStyle) : -1
                onActivated: i => WidgetPrefs.save("asciiWallpaperStyle", WidgetPrefs.wallpaperStyles[i])
            }
            WallpaperComboBox {
                Layout.fillWidth: true
                visible: WidgetPrefs.asciiWallpaper
                widthSample: WidgetPrefs.label("Крупные", "Medium")
                Accessible.name: WidgetPrefs.label("Размер знаков", "Glyph size")
                model: WidgetPrefs.wallpaperSizeNames
                currentIndex: model.length ? WidgetPrefs.wallpaperSizes.indexOf(WidgetPrefs.asciiWallpaperSize) : -1
                onActivated: i => WidgetPrefs.save("asciiWallpaperSize", WidgetPrefs.wallpaperSizes[i])
            }
            Item { visible: !WidgetPrefs.asciiWallpaper; Layout.fillWidth: true }
            FilterButton {
                visible: WidgetPrefs.asciiWallpaper
                text: "1:1"
                checked: preview.detail
                onClicked: preview.detail = checked
                Accessible.name: WidgetPrefs.label("Показать фрагмент в натуральную величину", "Show actual pixels")
                Controls.ToolTip.visible: hovered || visualFocus
                Controls.ToolTip.text: checked ? WidgetPrefs.label("Показать обои целиком", "Show full wallpaper")
                                               : WidgetPrefs.label("Рассмотреть символы", "Inspect glyphs")
            }
        }
        WallpaperComboBox {
            Layout.fillWidth: true
            widthSample: WidgetPrefs.label("Без фильтра", "No filter")
            Accessible.name: WidgetPrefs.label("Фильтр обоев", "Wallpaper filter")
            model: editor.options.map(option => option[1])
            currentIndex: model.length ? editor.options.findIndex(option => option[0] === editor.effect) : -1
            onActivated: index => { editor.effect = editor.options[index][0]; editor.edited() }
        }
        RowLayout {
            Layout.fillWidth: true
            visible: editor.effect !== "none"
            Controls.Slider {
                id: amount
                Accessible.name: WidgetPrefs.label("Сила фильтра", "Filter strength")
                Layout.fillWidth: true
                from: 0; to: 100; stepSize: 1
                value: editor.strength
                onMoved: {
                    editor.strength = Math.round(value)
                    if (!pressed) editor.edited()
                }
                onPressedChanged: if (!pressed) editor.edited()
                background: Rectangle {
                    x: amount.leftPadding; y: (amount.height - height) / 2
                    width: amount.availableWidth; height: 3; color: Theme.line
                    Rectangle { width: parent.width * amount.visualPosition; height: parent.height; color: Theme.accent }
                }
                handle: Rectangle {
                    x: amount.leftPadding + amount.visualPosition * (amount.availableWidth - width)
                    y: (amount.height - height) / 2
                    implicitWidth: 8; implicitHeight: 14; color: Theme.accent
                }
            }
            Text { text: editor.strength + "%"; color: Theme.muted; font.family: Theme.mono }
        }
    }
}
