pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Gallery, original image and serialized wallpaper/palette changes.
QtObject {
    id: root

    // Keep the last applied original separate from an in-flight selection.
    // Both outlive the chooser and its short-lived thumbnail cache.
    property string current: ""
    property var activeRequest: null
    property var pendingRequest: null
    readonly property string selection: pendingRequest?.path || activeRequest?.path || current
    readonly property string selectedPreset: pendingRequest?.preset || activeRequest?.preset || savedPreset
    readonly property var filterSettings: pendingRequest?.filter || activeRequest?.filter || savedFilter
    property var files: []
    property var previews: null
    property bool ready: false

    property int previewStart: 0
    property int previewEnd: 0
    property int listRevision: 0

    function requestPreview() {
        if (!Ui.wallpaperOpen || !previews || thumbnail.running) return
        const end = Math.min(files.length, previewEnd)
        for (let i = previewStart; i < end; ++i) {
            const path = files[i]
            if (previews[path] !== undefined) continue
            thumbnail.path = path
            thumbnail.revision = listRevision
            thumbnail.exec([Quickshell.shellPath("kiroshi-wallpaper-list"), path, "--thumbnail"])
            return
        }
    }
    onPreviewStartChanged: Qt.callLater(requestPreview)
    onPreviewEndChanged: Qt.callLater(requestPreview)

    readonly property Process thumbnail: Process {
        property string path: ""
        property int revision: 0
        stdout: StdioCollector { id: thumbnailOutput }
        onExited: code => {
            if (revision === root.listRevision) {
                const preview = code === 0 ? JSON.parse(thumbnailOutput.text) : path
                // Only one entry changed. Copying the entire gallery on each
                // thumbnail would make a scroll through N images quadratic.
                root.previews[path] = preview
                root.previewsChanged()
            }
            Qt.callLater(root.requestPreview)
        }
    }

    function refresh() {
        if (lister.running)
            lister.write("refresh\n")
        else
            lister.running = true
    }

    // The chooser owns the inotify watcher. Keep the list briefly for
    // closing animations and rapid reopen, then drop paths and previews.
    readonly property bool browsing: Ui.wallpaperOpen
    onBrowsingChanged: {
        if (browsing) {
            releaseGallery.stop()
            if (!lister.running) refresh()
        } else if (ready || lister.running) releaseGallery.restart()
    }
    readonly property Timer releaseGallery: Timer {
        interval: 3000
        onTriggered: {
            if (root.browsing) return
            root.lister.running = false
            root.listRevision++
            root.ready = false
            root.files = []
            root.previews = null
        }
    }

    readonly property FileView presetFile: FileView {
        path: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/kiroshi/wallpaper-preset"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.savedPreset = text().trim() || "Auto"
    }
    property string savedPreset: "Auto"
    property var savedFilter: ["none", "45"]
    readonly property FileView filterFile: FileView {
        path: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/kiroshi/wallpaper-filter"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const fields = text().trim().split(/\s+/)
            if (fields.length >= 2) root.savedFilter = fields.slice(0, 2)
        }
    }
    function setWallpaper(path, preset, effect, strength) {
        if (!path)
            return
        enqueue({path, preset: preset || "", filter: effect ? [effect, String(strength)] : null})
    }

    function setPalette(preset) {
        enqueue({preset})
    }

    readonly property bool changingWallpaper: restorer.running || activeRequest !== null || pendingRequest !== null
    property string failure: ""
    function actionName(request) { return request.path ? "wallpaper" : "palette" }
    function enqueue(request) {
        WidgetPrefs.interaction(actionName(request))
        pendingRequest = request
        applyPending()
    }
    property bool redrawRequested: false
    readonly property Connections asciiChanges: Connections {
        target: WidgetPrefs
        function onAsciiWallpaperModeChanged() {
            // The startup restorer already reads the saved settings.
            if (WidgetPrefs.settingsLoaded) root.redrawDelay.restart()
        }
    }
    readonly property Timer redrawDelay: Timer {
        interval: 140
        onTriggered: {
            root.redrawRequested = true
            root.applyPending()
        }
    }
    function applyPending() {
        if (restorer.running || activeRequest)
            return
        if (!pendingRequest) {
            if (!redrawRequested || !current) return
            redrawRequested = false
            setWallpaper(current)
            return
        }
        failure = ""
        activeRequest = pendingRequest
        pendingRequest = null
        const request = activeRequest
        WidgetPrefs.interaction(actionName(request))
        // A pending image selection reads the latest ASCII settings itself.
        if (request.path) {
            redrawDelay.stop()
            redrawRequested = false
            setter.exec(["bash", Quickshell.shellPath("scripts/wallpaper-set.sh"),
                         request.path, request.preset].concat(request.filter || []))
        } else {
            setter.exec(["bash", Quickshell.shellPath("scripts/apply-palette.sh"), request.preset])
        }
    }

    readonly property Timer rotationTimer: Timer {
        interval: WidgetPrefs.numberOption("rotateMinutes", 1, 1440, 10) * 60 * 1000
        repeat: true
        running: WidgetPrefs.rotateWallpaper && !root.changingWallpaper
        onTriggered: root.random()
    }

    function random() {
        if (ready) chooseRandom(files)
        else if (!randomList.running) randomList.running = true
    }
    function chooseRandom(paths) {
        const choices = paths.filter(path => path !== selection)
        if (choices.length)
            setWallpaper(choices[Math.floor(Math.random() * choices.length)])
    }

    function baseName(path) {
        const parts = path.split("/")
        return parts[parts.length - 1]
    }

    function fileUrl(path) {
        return "file://" + path.split("/").map(encodeURIComponent).join("/")
    }

    // восстановление при старте: сохранённые обои или случайные в первый раз
    readonly property Process restorer: Process {
        command: ["bash", Quickshell.shellPath("scripts/wallpaper-restore.sh")]
        running: true
        onExited: code => {
            if (code === 0) {
                root.reader.reload()
                Theme.wal.colors.reload()
            }
            Qt.callLater(root.applyPending)
        }
    }

    readonly property string directory: Quickshell.env("HOME") + "/Wallpapers"
    readonly property Process randomList: Process {
        command: [Quickshell.shellPath("kiroshi-wallpaper-list"), root.directory, "--once"]
        stdout: SplitParser {
            onRead: line => root.chooseRandom(JSON.parse(line))
        }
    }
    readonly property Process lister: Process {
        command: [Quickshell.shellPath("kiroshi-wallpaper-list"), root.directory, "--cached-thumbnails"]
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                if (!root.browsing && !root.releaseGallery.running) return
                const event = JSON.parse(line)
                root.listRevision++
                root.previews = event.previews || null
                root.files = event.files || event
                root.ready = true
                Qt.callLater(root.requestPreview)
            }
        }
    }

    readonly property FileView reader: FileView {
        path: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/kiroshi/wallpaper"
        preload: true
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            // wallpaper-set.sh atomically publishes the original here. The
            // filtered PNG in wallpaper-frame is only for display.
            const path = text().replace(/\n$/, "")
            if (path.startsWith("/")) {
                root.current = path
                if (root.redrawRequested) Qt.callLater(root.applyPending)
            }
        }
    }

    readonly property Process setter: Process {
        onExited: code => {
            const request = root.activeRequest
            WidgetPrefs.interaction(root.actionName(request))
            if (code === 0) {
                if (request.path) root.current = request.path
                if (request.preset) root.savedPreset = request.preset
                if (request.filter) root.savedFilter = request.filter
                Theme.wal.colors.reload()
            } else {
                root.failure = WidgetPrefs.label("Не удалось применить обои и палитру pywal", "Could not apply wallpaper and pywal palette")
            }
            root.activeRequest = null
            Qt.callLater(root.applyPending)
        }
    }

    Component.onCompleted: if (browsing && !lister.running) refresh()
}
