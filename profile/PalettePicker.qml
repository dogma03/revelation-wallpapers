import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

ColumnLayout {
    id: picker
    required property string imagePath
    property string preset: Wallpaper.selectedPreset || Wallpaper.savedPreset
    readonly property var cyberpunk: ({
        "Arasaka": WidgetPrefs.label("Графит, холодный белый и алый", "Graphite, cool white and scarlet"),
        "Afterlife": WidgetPrefs.label("Индиго, бирюзовые рамки и фиолетовый", "Indigo, turquoise borders and violet"),
        "Amber Terminal": WidgetPrefs.label("Тёмный янтарный терминал", "Dark amber terminal"),
        "Icebreaker": WidgetPrefs.label("Ледяной голубой и мягкий розовый", "Icy blue and soft pink")
    })
    readonly property bool customMode: preset.startsWith("custom:")
    readonly property bool fixedMode: customMode || Object.keys(cyberpunk).includes(preset)
    readonly property int category: customMode ? 2 : fixedMode ? 1 : 0
    readonly property var options: customMode ? Object.keys(schemes || {}).filter(key => key.startsWith("custom:")).map(key => key.slice(7))
                                              : Object.keys(fixedMode ? cyberpunk : descriptions)
    readonly property string lookupKey: customMode ? "--custom" : fixedMode ? "--fixed" : imagePath
    property var schemes: null
    property string loadedPath: ""
    property string error: ""
    readonly property var scheme: loadedPath === lookupKey ? schemes?.[preset] : null
    readonly property var descriptions: ({
        Auto: WidgetPrefs.label("Исходные цвета pywal", "Original pywal colors"),
        Soft: WidgetPrefs.label("Мягкие пастельные акценты", "Soft pastel accents"),
        Vibrant: WidgetPrefs.label("Усиленная насыщенность", "Increased saturation"),
        Undertone: WidgetPrefs.label("Приглушённый оттенок из второстепенных цветов", "Muted secondary tones"),
        Shadows: WidgetPrefs.label("Акцент из тёмных деталей", "Accents from dark details"),
        Complement: WidgetPrefs.label("Противоположные оттенки на цветовом круге", "Opposite hues on the color wheel"),
        Negative: WidgetPrefs.label("Инвертирует акценты, сохраняя тёмный фон и цвет текста", "Inverted accents with a dark background and light text"),
        Duotone: WidgetPrefs.label("Переходы между двумя цветами обоев", "Gradients between two wallpaper colors"),
        Split: WidgetPrefs.label("Два встречных сдвига оттенка", "Two opposing hue shifts"),
        Glacier: WidgetPrefs.label("От стального синего до ледяной бирюзы", "Steel blue to icy turquoise"),
        Amber: WidgetPrefs.label("От медного до светлого янтаря", "Copper to light amber")
    })
    function optionLabel(key) {
        if (customMode) return key === "purple-white palette"
            ? WidgetPrefs.label("Фиолетово-белая", "Purple-white palette") : key
        const names = {Auto:"Авто", Soft:"Мягкая", Vibrant:"Насыщенная", Undertone:"Полутон",
            Shadows:"Тени", Complement:"Дополнительные цвета", Negative:"Негатив", Duotone:"Два тона",
            Split:"Раздельная", Glacier:"Ледник", Amber:"Янтарь", Arasaka:"Арасака",
            Afterlife:"Посмертие", "Amber Terminal":"Янтарный терминал", Icebreaker:"Ледокол"}
        return WidgetPrefs.label(names[key] || key, key)
    }
    function applyWallpaper(path) {
        Wallpaper.setWallpaper(path, preset, filterEditor.effect, filterEditor.strength)
    }
    function choosePreset(value) {
        preset = value
        if ((!imagePath && fixedMode) ||
                (imagePath === Wallpaper.current && imagePath && !Wallpaper.changingWallpaper))
            Wallpaper.setPalette(value)
        else if (imagePath)
            applyWallpaper(imagePath)
    }
    function load() {
        if (!lookupKey) return
        if (worker.running) { debounce.restart(); return }
        error = ""
        worker.path = lookupKey
        worker.exec([Quickshell.shellPath("kiroshi-palette"), lookupKey])
    }
    FileView {
        path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/kiroshi-palettes.json"
        printErrors: false
        watchChanges: true
        onFileChanged: if (picker.customMode) debounce.restart()
    }
    onLookupKeyChanged: debounce.restart()
    Component.onCompleted: debounce.restart()
    Timer { id: debounce; interval: 150; onTriggered: picker.load() }
    Process {
        id: worker
        property string path
        stdout: SplitParser {
            onRead: line => {
                if (worker.path !== picker.lookupKey) return
                try {
                    picker.schemes = JSON.parse(line)
                    picker.loadedPath = worker.path
                } catch (e) { picker.error = WidgetPrefs.label("Не удалось прочитать палитру", "Could not read palette") }
            }
        }
        onExited: code => {
            if (path !== picker.lookupKey) debounce.restart()
            else if (code !== 0) picker.error = WidgetPrefs.label("Не удалось извлечь цвета из картинки", "Could not extract colors from image")
        }
    }
    WallpaperFilter {
        id: filterEditor
        Layout.fillWidth: true
        visible: !picker.fixedMode || !!picker.imagePath
        imagePath: picker.imagePath
        onEdited: if (picker.imagePath) picker.applyWallpaper(picker.imagePath)
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 8
        WallpaperComboBox {
            widthSample: WidgetPrefs.label("Кастомные", "From wallpaper")
            Accessible.name: WidgetPrefs.label("Источник палитры", "Palette source")
            model: [WidgetPrefs.label("Из обоев", "From wallpaper"), WidgetPrefs.label("Киберпанк", "Cyberpunk"), WidgetPrefs.label("Кастомные", "Custom")]
            currentIndex: model.length ? picker.category : -1
            onActivated: index => {
                if (index !== picker.category)
                    picker.choosePreset(["Auto", "Arasaka", "custom:purple-white palette"][index])
            }
        }
        WallpaperComboBox {
            widthSample: picker.optionLabel(picker.customMode ? "purple-white palette" : picker.fixedMode ? "Amber Terminal" : "Complement")
            Accessible.name: WidgetPrefs.label("Палитра", "Palette")
            onPressedChanged: if (pressed && picker.customMode) debounce.restart()
            model: picker.options.map(key => picker.optionLabel(key))
            currentIndex: model.length ? picker.options.indexOf(picker.customMode ? picker.preset.slice(7) : picker.preset) : -1
            onActivated: index => picker.choosePreset((picker.customMode ? "custom:" : "") + picker.options[index])
        }
        Text {
            Layout.fillWidth: true
            text: picker.error || (picker.customMode ? "" : (picker.fixedMode ? picker.cyberpunk : picker.descriptions)[picker.preset])
            elide: Text.ElideRight
            font.family: Theme.mono
            color: picker.error ? Theme.warn : Theme.muted
        }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 2
        Repeater {
            model: picker.scheme ? [picker.scheme.special.background, picker.scheme.special.foreground,
                ...(picker.fixedMode ? [4,8,1,2,3,5,6] : [4,1,2,3,5,6]).map(i => picker.scheme.colors["color" + i])] : []
            Rectangle {
                required property string modelData
                Layout.fillWidth: true
                implicitHeight: 19
                color: modelData
                border.color: Theme.line
            }
        }
        Text {
            visible: !picker.scheme && !picker.error
            text: picker.imagePath ? WidgetPrefs.label("Подбираем цвета…", "Picking colors…") : WidgetPrefs.label("Выбери обои", "Choose a wallpaper")
            color: Theme.dim
        }
    }
}
