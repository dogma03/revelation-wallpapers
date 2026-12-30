import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import Quickshell

// Содержимое панели выбора обоев: сетка миниатюр из ~/Wallpapers.
PanelStack {
    id: root
    panelKey: "wallpaper"
    gap: 8

    readonly property int tileColumns: 4
    readonly property int cellGap: 8
    readonly property int maxRows: 4
    readonly property real cellW: (width - tileColumns * cellGap) / tileColumns
    readonly property real cellH: Math.round(cellW * 9 / 16)
    readonly property int rowCount: Math.ceil(Wallpaper.files.length / tileColumns)
    readonly property int visibleRows: Math.min(rowCount, maxRows)
    readonly property real gridH: visibleRows > 0
        ? visibleRows * (cellH + cellGap) - cellGap
        : 0

    readonly property string selection: Wallpaper.selection
    function chooseWallpaper(path) {
        if (!path) return
        picker.applyWallpaper(path)
    }
    Runner { id: runner }

    // ---- шапка -----------------------------------------------------
    RowLayout {
        Layout.column: 0
        Layout.row: root.slot("header")
        visible: root.shown("header")
        Layout.fillWidth: true
        spacing: 8

        Text {
            text: WidgetPrefs.label("ОБОИ // ВЫБОР", "WALLPAPER // SELECT")
            color: Theme.accent
            font.family: Theme.mono
            font.pixelSize: Theme.fontSize
            font.letterSpacing: 2
        }
        Item { Layout.fillWidth: true }
        Text {
            text: WidgetPrefs.label("Файлов: ", "Files: ") + Wallpaper.files.length
            color: Theme.dim
            font.family: Theme.mono
            font.pixelSize: Theme.fontSize - 1
        }
    }

    Rectangle { Layout.column: 0; Layout.row: root.slot("header", 1); visible: root.shown("header"); Layout.fillWidth: true; Layout.preferredHeight: 1; color: Theme.line }

    // ---- сетка миниатюр -------------------------------------------
    GridView {
        Layout.column: 0
        Layout.row: root.slot("gallery")
        id: grid
        readonly property real scrollOffset: Math.max(0, contentY - originY)
        Binding {
            target: Wallpaper; property: "previewStart"
            value: grid.cellHeight > 0 ? Math.floor(grid.scrollOffset / grid.cellHeight) * root.tileColumns : 0
        }
        Binding {
            target: Wallpaper; property: "previewEnd"
            value: Ui.wallpaperOpen && grid.cellHeight > 0 && grid.height > 0
                ? (Math.ceil((grid.scrollOffset + grid.height) / grid.cellHeight) + 1) * root.tileColumns : 0
        }

        Layout.fillWidth: true
        Layout.preferredHeight: root.gridH
        implicitHeight: root.gridH

        visible: Wallpaper.files.length > 0
        cellWidth: root.cellW + root.cellGap
        cellHeight: root.cellH + root.cellGap
        interactive: root.rowCount > root.maxRows
        Controls.ScrollBar.vertical: Controls.ScrollBar { policy: Controls.ScrollBar.AsNeeded }
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        model: Wallpaper.files
        readonly property int selectedIndex: Ui.wallpaperOpen && root.selection
            ? Wallpaper.files.indexOf(root.selection) : -1
        function revealSelection() {
            if (selectedIndex < 0 || !visible || width <= 0 || height <= 0) return
            const tile = itemAtIndex(selectedIndex)
            if (!tile || tile.y < contentY || tile.y + tile.height > contentY + height)
                positionViewAtIndex(selectedIndex, GridView.Contain)
        }
        onSelectedIndexChanged: Qt.callLater(revealSelection)
        onModelChanged: Qt.callLater(revealSelection)
        onVisibleChanged: if (visible) Qt.callLater(revealSelection)
        onWidthChanged: Qt.callLater(revealSelection)
        onHeightChanged: Qt.callLater(revealSelection)

        delegate: Item {
            id: tile

            required property var modelData

            readonly property bool isCurrent: modelData === root.selection
            readonly property string name: Wallpaper.baseName(modelData)

            width: root.cellW
            height: root.cellH

            Image {
                anchors.fill: parent
                readonly property string preview: Wallpaper.previews === null
                    ? tile.modelData : (Wallpaper.previews[tile.modelData] || "")
                source: preview ? Wallpaper.fileUrl(preview) : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
                sourceSize.width: Math.round(root.cellW * 2)
                sourceSize.height: Math.round(root.cellH * 2)
            }

            // рамка: акцент у текущих обоев, светлее при наведении
            Rectangle {
                anchors.fill: parent
                color: "transparent"
                border.width: tile.isCurrent ? 2 : 1
                border.color: tile.isCurrent ? Theme.accent
                            : tileHover.hovered ? Theme.muted
                            : Theme.line
            }

            // подпись поверх миниатюры
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 16
                color: Theme.bg
                opacity: 0.82
                visible: tile.isCurrent || tileHover.hovered

                Text {
                    anchors.fill: parent
                    anchors.leftMargin: 4
                    anchors.rightMargin: 4
                    verticalAlignment: Text.AlignVCenter
                    text: tile.name
                    elide: Text.ElideMiddle
                    color: tile.isCurrent ? Theme.accent : Theme.fg
                    font.family: Theme.mono
                    font.pixelSize: Theme.fontSize - 3
                }
            }

            TapHandler {
                onTapped: root.chooseWallpaper(tile.modelData)
            }
            HoverHandler { id: tileHover; cursorShape: Qt.PointingHandCursor }
        }
    }

    Text {
        Layout.column: 0
        Layout.row: root.slot("gallery", 1)
        Layout.fillWidth: true
        Layout.preferredHeight: 40
        visible: Wallpaper.files.length === 0
        text: !Wallpaper.ready && Wallpaper.lister.running ? WidgetPrefs.label("Загрузка…", "Loading…")
            : WidgetPrefs.label("нет картинок в ~/Wallpapers", "No images in ~/Wallpapers")
        color: Theme.dim
        font.family: Theme.mono
        font.pixelSize: Theme.fontSize - 1
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignHCenter
    }

    Rectangle { Layout.column: 0; Layout.row: root.slot("palette"); visible: root.shown("palette"); Layout.fillWidth: true; Layout.preferredHeight: 1; color: Theme.line }

    Text {
        Layout.column: 0
        Layout.row: root.slot("gallery", 2)
        visible: Wallpaper.failure !== ""
        text: Wallpaper.failure
        color: Theme.warn
        font.family: Theme.mono
    }

    PalettePicker {
        Layout.column: 0
        Layout.row: root.slot("palette", 1)
        visible: root.shown("palette")
        id: picker
        Layout.fillWidth: true
        imagePath: root.selection
    }

    // ---- подвал: действия -----------------------------------------
    RowLayout {
        Layout.column: 0
        Layout.row: root.slot("footer")
        visible: root.shown("footer")
        Layout.fillWidth: true
        spacing: 8

        component SmallButton: Rectangle {
            id: btn
            property string label: ""
            signal clicked

            implicitWidth: btnLabel.implicitWidth + 18
            implicitHeight: 22
            color: btnHover.hovered ? Theme.line : "transparent"
            border.width: 1
            border.color: Theme.line

            Text {
                id: btnLabel
                anchors.centerIn: parent
                text: btn.label
                color: btnHover.hovered ? Theme.fg : Theme.muted
                font.family: Theme.mono
                font.pixelSize: Theme.fontSize - 1
            }

            TapHandler { onTapped: btn.clicked() }
            HoverHandler { id: btnHover; cursorShape: Qt.PointingHandCursor }
        }

        SmallButton {
            label: WidgetPrefs.label("Случайные", "random")
            onClicked: {
                const choices = Wallpaper.files.filter(path => path !== root.selection)
                root.chooseWallpaper(choices[Math.floor(Math.random() * choices.length)] || Wallpaper.files[0])
            }
        }
        SmallButton {
            label: WidgetPrefs.label("Обновить", "refresh")
            onClicked: Wallpaper.refresh()
        }
        SmallButton {
            label: WidgetPrefs.label("Открыть папку", "open folder")
            onClicked: runner.run(["bash", "-lc", "xdg-open ~/Wallpapers"])
        }

        Item { Layout.fillWidth: true }

        Text {
            text: "esc"
            color: Theme.dim
            font.family: Theme.mono
            font.pixelSize: Theme.fontSize - 2
        }
    }
}
