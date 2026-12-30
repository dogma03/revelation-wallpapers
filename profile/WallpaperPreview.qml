import QtQuick
import QtQuick.Controls.Basic as Controls
import Quickshell
import Quickshell.Io

// Shared by Control and the shell. The native crop is lossless. Changing the
// focus view never writes a setting or re-applies the wallpaper.
Rectangle {
    id: preview
    required property string imagePath
    required property string effect
    required property int strength
    required property color textColor
    property string script: Quickshell.shellPath("scripts/wallpaper-render.sh")
    property bool detail: true
    // Highlighting an option asks for a small crop only. Activation is the
    // only action that writes settings and triggers a full wallpaper change.
    property int highlightedStyle: -1
    readonly property string style: WidgetPrefs.wallpaperStyles[highlightedStyle] ?? WidgetPrefs.asciiWallpaperStyle
    readonly property bool comparing: WidgetPrefs.asciiWallpaper && style !== WidgetPrefs.asciiWallpaperStyle
    property point samplePoint: Qt.point(-1, -1)
    onImagePathChanged: samplePoint = Qt.point(-1, -1)
    readonly property bool zoomed: WidgetPrefs.asciiWallpaper && (detail || comparing)
    readonly property bool original: !WidgetPrefs.asciiWallpaper && (effect === "none" || strength === 0)
    readonly property string request: JSON.stringify([imagePath, effect, strength,
        WidgetPrefs.asciiWallpaper ? style + "/" + WidgetPrefs.asciiWallpaperSize : "plain",
        zoomed ? [samplePoint.x, samplePoint.y] : null])
    // Keep the committed crop while comparing, so Escape restores it immediately.
    property var overview: null
    property var fragment: null
    property var savedFragment: null
    readonly property var result: zoomed ? fragment : overview
    readonly property string rendered: result?.url || ""
    property string failed: ""
    readonly property bool ready: original || result?.key === request
    readonly property bool hasImage: ready || (comparing && fragment?.path === imagePath && failed !== request)
    readonly property bool interactive: WidgetPrefs.asciiWallpaper && ready && picture.status === Image.Ready
    function inspect(x, y) {
        if (!interactive) return
        if (zoomed) { detail = false; return }
        // Do not count letterbox bars as part of a portrait or ultrawide photo.
        const u = (x - (width - picture.paintedWidth) / 2) / picture.paintedWidth
        const v = (y - (height - picture.paintedHeight) / 2) / picture.paintedHeight
        if (u < 0 || v < 0 || u > 1 || v > 1) return
        samplePoint = Qt.point(u, v)
        detail = true
    }
    implicitWidth: WidgetPrefs.asciiWallpaper ? 194 : 155
    implicitHeight: WidgetPrefs.asciiWallpaper ? 90 : 84
    onRequestChanged: {
        if (savedFragment?.key === request) {
            fragment = savedFragment
            savedFragment = null
        }
        debounce.restart()
    }
    onVisibleChanged: if (visible) debounce.restart()
    Component.onCompleted: debounce.restart()

    Timer {
        id: debounce
        interval: 140
        onTriggered: {
            if (!preview.visible || !preview.imagePath || preview.ready || worker.running) return
            worker.key = preview.request
            const args = ["bash", preview.script, preview.zoomed ? "detail" : "preview",
                          preview.imagePath, preview.effect, String(preview.strength),
                          WidgetPrefs.asciiWallpaper ? "ascii" : "plain",
                          preview.style, WidgetPrefs.asciiWallpaperSize]
            if (preview.zoomed && preview.samplePoint.x >= 0)
                args.push(String(preview.samplePoint.x), String(preview.samplePoint.y))
            worker.exec(args)
        }
    }
    Process {
        id: worker
        property string key
        stdout: StdioCollector { id: output }
        onExited: code => {
            if (key !== preview.request) {
                if (!debounce.running) debounce.start()
                return
            }
            const prefix = WidgetPrefs.asciiWallpaper ? "data:image/png;base64," : "data:image/jpeg;base64,"
            if (code === 0 && output.text.startsWith(prefix)) {
                const image = { key: key, url: output.text, path: preview.imagePath, style: preview.style }
                if (preview.zoomed) {
                    if (preview.comparing && preview.fragment?.style === WidgetPrefs.asciiWallpaperStyle)
                        preview.savedFragment = preview.fragment
                    preview.fragment = image
                } else preview.overview = image
                preview.failed = ""
            } else preview.failed = key
        }
    }
    HoverHandler {
        id: hover
        enabled: preview.interactive
        cursorShape: preview.zoomed ? Qt.PointingHandCursor : Qt.CrossCursor
    }
    TapHandler {
        enabled: preview.interactive
        onTapped: eventPoint => preview.inspect(eventPoint.position.x, eventPoint.position.y)
    }
    Controls.ToolTip.visible: hover.hovered && preview.interactive
    Controls.ToolTip.delay: 650
    Controls.ToolTip.text: zoomed ? WidgetPrefs.label("Нажми, чтобы увидеть обои целиком", "Click to see the whole wallpaper")
                                  : WidgetPrefs.label("Нажми на участок, чтобы увеличить его", "Click a region to inspect it")
    Rectangle {
        anchors.fill: picture
        visible: WidgetPrefs.asciiWallpaper
        color: "black"
    }
    Image {
        id: picture
        anchors.fill: parent
        anchors.margins: 1
        source: !preview.imagePath ? "" : preview.original
              ? "file://" + preview.imagePath.split("/").map(encodeURIComponent).join("/")
              : preview.hasImage ? preview.rendered : ""
        asynchronous: true
        sourceSize: preview.zoomed ? Qt.size(-1, -1) : Qt.size(384, 176)
        fillMode: preview.zoomed ? Image.Pad : Image.PreserveAspectFit
        smooth: !preview.zoomed
        cache: false
    }
    Text {
        anchors.centerIn: parent
        visible: !preview.hasImage || !preview.imagePath
        text: !preview.imagePath ? WidgetPrefs.label("Выбери обои", "Choose a wallpaper")
            : preview.failed === preview.request ? WidgetPrefs.label("Ошибка фильтра", "Filter error")
            : WidgetPrefs.label("Обработка…", "Processing…")
        color: preview.textColor
        font.family: WidgetPrefs.interfaceFont
        font.pixelSize: 12
    }
}
