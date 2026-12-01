import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Ui
import "model.js" as Model

// Owns the state (per-monitor assignments, favorites, auto-change), the
// downloads, and the layer that draws each monitor's picture. Lock screen
// pictures go to lock.json, which the patched lock screen (lockscreen/) reads.
//
// The pictures sit on the Bottom layer, one above Omarchy's own background,
// with no input region. A monitor without an assignment shows the theme
// wallpaper, and disabling the plugin leaves nothing to restore.
Item {
  id: root

  property var shell: null
  property var manifest: null

  readonly property string home: Quickshell.env("HOME")
  readonly property string libraryDir: home + "/WallPaper"
  readonly property string downloadDir: libraryDir + "/wallhaven"
  readonly property string stateDir: home + "/.local/state/local.wallpaper"

  property bool loaded: false
  property var assignments: ({})
  property var assignedKeys: ({})
  property var favorites: []
  property var rotate: ({ seconds: Model.ROTATE_OFF, source: "favorites" })
  property var lockRotate: ({ seconds: Model.ROTATE_OFF, source: "favorites" })
  property var filters: Model.defaultFilters()
  property var localItems: []
  property string status: ""
  property var lock: ({ monitors: {}, keys: {}, blur: true, dim: true, dimPercent: 10 })
  property bool lockLoaded: false
  property bool lockInstalled: false

  property var queue: []
  property var requestSeq: ({})
  // Monitors still waiting for a search pick: { name, lock }.
  property var rotateScreens: []

  // ---- monitors

  function screenNames() {
    return Quickshell.screens.map(function(screen) { return screen.name })
  }

  // Physical pixels, rotated to match how the monitor is used.
  function monitorSize(name) {
    var screen = null
    for (var i = 0; i < Quickshell.screens.length; i++)
      if (Quickshell.screens[i].name === name) screen = Quickshell.screens[i]
    if (!screen) return null
    var monitors = Hyprland.monitors.values
    for (var j = 0; j < monitors.length; j++) {
      var monitor = monitors[j]
      if (monitor.name !== name || !(monitor.width > 0)) continue
      var turned = (screen.height > screen.width) !== (monitor.height > monitor.width)
      return turned ? { width: monitor.height, height: monitor.width }
                    : { width: monitor.width, height: monitor.height }
    }
    return { width: Math.round(screen.width * screen.devicePixelRatio),
             height: Math.round(screen.height * screen.devicePixelRatio) }
  }

  // ---- state

  function load(text) {
    var raw = {}
    if (String(text || "").trim() !== "") {
      try {
        raw = JSON.parse(text)
      } catch (e) {
        console.warn("local.wallpaper: state.json is corrupt, kept as state.json.bad:", e)
        status = "Saved settings were unreadable; kept as state.json.bad"
        Quickshell.execDetached(["cp", stateDir + "/state.json", stateDir + "/state.json.bad"])
      }
    }
    var state = Model.sanitizeState(raw)
    assignments = state.assignments
    assignedKeys = state.assignedKeys
    favorites = state.favorites
    rotate = state.rotate
    lockRotate = state.lockRotate
    filters = state.filters
    loaded = true
  }

  function save() {
    if (!loaded) return
    stateFile.setText(JSON.stringify({ assignments: assignments, assignedKeys: assignedKeys,
      favorites: favorites, rotate: rotate, lockRotate: lockRotate, filters: filters }, null, 2) + "\n")
  }

  function setFilters(next) {
    filters = Object.assign({}, filters, next)
    save()
  }

  function rotateFor(toLock) {
    return toLock ? lockRotate : rotate
  }

  function setRotate(next, toLock) {
    if (toLock) lockRotate = Object.assign({}, lockRotate, next)
    else rotate = Object.assign({}, rotate, next)
    save()
  }

  function isFavorite(key) {
    return favorites.some(function(item) { return item.key === key })
  }

  function toggleFavorite(item) {
    if (isFavorite(item.key)) {
      favorites = favorites.filter(function(entry) { return entry.key !== item.key })
    } else {
      var clean = Model.sanitizeFavorite(item)
      if (!clean) return
      favorites = [clean].concat(favorites).slice(0, Model.MAX_FAVORITES)
    }
    save()
  }

  // ---- lock screen

  function loadLock(text) {
    var raw = {}
    if (String(text || "").trim() !== "") {
      try {
        raw = JSON.parse(text)
      } catch (e) {
        console.warn("local.wallpaper: lock.json is corrupt, starting empty:", e)
        status = "Saved lock screen settings were unreadable"
      }
    }
    lock = Model.sanitizeLock(raw)
    lockLoaded = true
  }

  function saveLock(next) {
    if (!lockLoaded) return
    lock = next
    lockFile.setText(JSON.stringify(next, null, 2) + "\n")
  }

  // path "" clears the monitor, which then shows Omarchy's background.
  function assignLock(name, path, key) {
    var monitors = Object.assign({}, lock.monitors)
    var keys = Object.assign({}, lock.keys)
    if (path) {
      monitors[name] = path
      keys[name] = key
    } else {
      delete monitors[name]
      delete keys[name]
    }
    saveLock(Object.assign({}, lock, { monitors: monitors, keys: keys }))
  }

  function setLockBlur(blur) {
    saveLock(Object.assign({}, lock, { blur: blur }))
  }

  // dim false: an idle lock turns the monitors off, as Omarchy does.
  function setLockDim(dim) {
    saveLock(Object.assign({}, lock, { dim: dim }))
  }

  function setLockDimPercent(percent) {
    saveLock(Object.assign({}, lock, { dimPercent: percent }))
  }

  function previewLock() {
    Quickshell.execDetached(["omarchy-shell", "lock", "preview"])
  }

  function refreshLockInstalled() {
    if (!lockCheck.running) lockCheck.running = true
  }

  // ---- applying

  function seqName(name, toLock) {
    return toLock ? "lock:" + name : name
  }

  function nextSeq(name) {
    var seq = Object.assign({}, requestSeq)
    seq[name] = (seq[name] || 0) + 1
    requestSeq = seq
    return seq[name]
  }

  function assign(name, path, key) {
    var next = Object.assign({}, assignments)
    var keys = Object.assign({}, assignedKeys)
    next[name] = path
    keys[name] = key
    assignedKeys = keys
    assignments = next
    save()
  }

  function put(target, path, key) {
    if (target.lock) assignLock(target.name, path, key)
    else assign(target.name, path, key)
  }

  function describe(targets) {
    return (targets[0].lock ? "lock screen of " : "") + targets.map(function(t) { return t.name }).join(", ")
  }

  // Returns false when the item cannot be applied.
  function apply(names, item, toLock) {
    var targets = names.map(function(name) {
      return { name: name, lock: toLock === true, seq: nextSeq(seqName(name, toLock)) }
    })
    if (item.kind === "local") {
      if (!Model.isImagePath(item.path)) return false
      targets.forEach(function(t) { put(t, item.path, item.key) })
      status = "Set on " + describe(targets)
      return true
    }
    var file = Model.fileNameFor(item.full)
    if (!file) return false
    queue = queue.concat([{ url: item.full, dest: downloadDir + "/" + file, key: item.key, targets: targets }])
    status = "Downloading for " + describe(targets) + "…"
    startDownload()
    return true
  }

  function startDownload() {
    if (download.running || queue.length === 0) return
    download.job = queue[0]
    // Values are positional arguments, never part of the script text.
    download.command = ["bash", "-c",
      'set -e; mkdir -p "$(dirname "$2")"; [ -s "$2" ] && exit 0; part="$2.part"; trap \'rm -f "$part"\' EXIT; ' +
      'curl -fsS --proto =https --max-time 180 --max-filesize 83886080 -o "$part" "$1"; ' +
      'case $(file -b --mime-type "$part") in image/jpeg|image/png) ;; *) echo "not an image" >&2; exit 1 ;; esac; ' +
      'mv "$part" "$2"',
      "download", download.job.url, download.job.dest]
    download.running = true
  }

  function reset(names, toLock) {
    if (toLock) {
      names.forEach(function(name) {
        nextSeq(seqName(name, true))
        assignLock(name, "", "")
      })
      status = "Default lock screen on " + names.join(", ")
      return
    }
    var next = Object.assign({}, assignments)
    var keys = Object.assign({}, assignedKeys)
    names.forEach(function(name) {
      nextSeq(name)
      delete next[name]
      delete keys[name]
    })
    assignedKeys = keys
    assignments = next
    save()
    status = "Theme wallpaper on " + names.join(", ")
  }

  // ---- local folder

  function refreshLocal() {
    if (!findLocal.running) findLocal.running = true
  }

  // ---- auto-change

  // toLock: change the lock screen pictures instead of the desktop.
  function rotateNow(toLock) {
    var source = rotateFor(toLock).source
    if (source === "search") {
      var wasIdle = rotateScreens.length === 0
      rotateScreens = rotateScreens.concat(screenNames().map(function(name) { return { name: name, lock: toLock === true } }))
      if (wasIdle) rotateFromSearch()
      return
    }
    if (source === "local") {
      // Rotate once the folder has been read again, so new files take part.
      if (findLocal.rotateAfter.indexOf(toLock === true) < 0)
        findLocal.rotateAfter = findLocal.rotateAfter.concat([toLock === true])
      refreshLocal()
      return
    }
    rotateFrom(favorites, toLock)
  }

  function shownKeys(toLock) {
    return toLock ? lock.keys : assignedKeys
  }

  function rotateFrom(list, toLock) {
    if (list.length === 0) {
      status = "Nothing to rotate: " + (rotateFor(toLock).source === "local" ? "~/WallPaper has no images" : "no favorites yet")
      return
    }
    var keys = shownKeys(toLock)
    var used = screenNames().map(function(name) { return keys[name] || "" })
    screenNames().forEach(function(name) {
      var item = Model.pickRandom(list, used)
      used.push(item.key)
      apply([name], item, toLock)
    })
  }

  // One monitor at a time, each searched with its own shape and size.
  function rotateFromSearch() {
    if (rotateScreens.length === 0) return
    var target = rotateScreens[0]
    var name = target.name
    var wanted = Object.assign({}, filters, { sorting: "random" })
    fetch.get(Model.searchUrl(wanted, monitorSize(name), 1, ""), function(result) {
      if (result.error) {
        root.status = result.error
      } else {
        var item = Model.pickRandom(result.items, [root.shownKeys(target.lock)[name] || ""])
        if (item) root.apply([name], item, target.lock)
        else root.status = "Auto-change: no results for " + (target.lock ? "lock screen of " : "") + name
      }
      root.rotateScreens = root.rotateScreens.slice(1)
      Qt.callLater(root.rotateFromSearch)
    })
  }

  Component.onCompleted: {
    makeStateDir.running = true
    refreshLocal()
    refreshLockInstalled()
  }

  Process {
    id: makeStateDir
    command: ["mkdir", "-p", root.stateDir, root.libraryDir]
    onExited: {
      stateFile.path = root.stateDir + "/state.json"
      lockFile.path = root.stateDir + "/lock.json"
    }
  }

  FileView {
    id: lockFile
    printErrors: false
    onLoaded: if (!root.lockLoaded) root.loadLock(text())
    onLoadFailed: function(error) {
      if (root.lockLoaded) return
      if (error === FileViewError.FileNotFound) root.loadLock("")
      else root.status = "Cannot read lock screen settings; they will not be saved"
    }
    onSaveFailed: root.status = "Could not save lock screen settings"
  }

  // Only the patched lock screen reports wallpaperPatch.
  Process {
    id: lockCheck
    command: ["bash", "-c", "omarchy-shell lock status | jq -e '.wallpaperPatch == true' >/dev/null"]
    onExited: function(exitCode) { root.lockInstalled = exitCode === 0 }
  }

  FileView {
    id: stateFile
    printErrors: false
    onLoaded: if (!root.loaded) root.load(text())
    onLoadFailed: function(error) {
      if (root.loaded) return
      if (error === FileViewError.FileNotFound) root.load("")
      else root.status = "Cannot read saved settings; changes will not be saved"
    }
    onSaveFailed: root.status = "Could not save settings"
  }

  Fetch { id: fetch }

  Process {
    id: download
    property var job: null
    stderr: StdioCollector { id: downloadError }
    onExited: function(exitCode) {
      var job = download.job
      if (exitCode === 0) {
        job.targets.forEach(function(t) {
          // A later choice for this monitor wins over a slower download.
          if (root.requestSeq[root.seqName(t.name, t.lock)] === t.seq) root.put(t, job.dest, job.key)
        })
        root.status = "Set on " + root.describe(job.targets)
        root.refreshLocal()
      } else {
        console.warn("local.wallpaper: download failed:", downloadError.text)
        root.status = "Download failed: " + String(downloadError.text).trim().slice(0, 160)
      }
      root.queue = root.queue.slice(1)
      Qt.callLater(root.startDownload)
    }
  }

  Process {
    id: findLocal
    // Which surfaces to rotate once the folder is read: false desktop, true lock.
    property var rotateAfter: []
    command: ["bash", "-c",
      'find -L "$1" -maxdepth 3 -type f \\( -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.png" -o -iname "*.webp" \\) ' +
      '-printf "%T@\\t%p\\n" | sort -rn | head -n 600 | cut -f2-',
      "list", root.libraryDir]
    stdout: StdioCollector { id: found }
    onExited: {
      root.localItems = String(found.text).split("\n").map(Model.localItem).filter(Boolean)
      var pending = rotateAfter
      rotateAfter = []
      pending.forEach(function(toLock) { root.rotateFrom(root.localItems, toLock) })
    }
  }

  Timer {
    interval: Math.max(Model.ROTATE_MIN_SECONDS, root.rotate.seconds) * 1000
    running: root.loaded && root.rotate.seconds > 0
    repeat: true
    onTriggered: root.rotateNow()
  }

  Timer {
    interval: Math.max(Model.ROTATE_MIN_SECONDS, root.lockRotate.seconds) * 1000
    running: root.loaded && root.lockRotate.seconds > 0
    repeat: true
    onTriggered: root.rotateNow(true)
  }

  ShellIpc {
    target: "localwallpaper"

    function set(monitor: string, path: string): string {
      if (root.screenNames().indexOf(monitor) < 0) return "unknown monitor"
      var item = Model.localItem(path)
      return item && root.apply([monitor], item) ? "ok" : "not an image path"
    }

    function reset(monitor: string): string {
      if (root.screenNames().indexOf(monitor) < 0) return "unknown monitor"
      root.reset([monitor])
      return "ok"
    }

    function setLock(monitor: string, path: string): string {
      if (root.screenNames().indexOf(monitor) < 0) return "unknown monitor"
      var item = Model.localItem(path)
      return item && root.apply([monitor], item, true) ? "ok" : "not an image path"
    }

    function resetLock(monitor: string): string {
      if (root.screenNames().indexOf(monitor) < 0) return "unknown monitor"
      root.reset([monitor], true)
      return "ok"
    }

    function next(): string {
      root.rotateNow()
      return "ok"
    }

    function nextLock(): string {
      root.rotateNow(true)
      return "ok"
    }

    function state(): string {
      return JSON.stringify({ assignments: root.assignments, lock: root.lock.monitors,
        lockBlur: root.lock.blur, lockInstalled: root.lockInstalled, rotate: root.rotate, lockRotate: root.lockRotate,
        favorites: root.favorites.length, local: root.localItems.length, status: root.status })
    }
  }

  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: layer
      required property var modelData
      readonly property string path: root.assignments[modelData.name] || ""

      screen: modelData
      visible: !remapGuard.remapping && path !== "" && picture.status !== Image.Error
      anchors { top: true; bottom: true; left: true; right: true }
      color: "transparent"
      exclusionMode: ExclusionMode.Ignore
      mask: Region {}

      WlrLayershell.namespace: "local-wallpaper"
      WlrLayershell.layer: WlrLayer.Bottom
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      ScreenMoveRemap {
        id: remapGuard
        window: layer
      }

      Image {
        id: picture
        anchors.fill: parent
        source: layer.path ? Util.fileUrl(layer.path) : ""
        sourceSize.width: Math.ceil(layer.modelData.width * layer.modelData.devicePixelRatio)
        sourceSize.height: Math.ceil(layer.modelData.height * layer.modelData.devicePixelRatio)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        retainWhileLoading: true
        cache: false
        smooth: true
        mipmap: true
        onStatusChanged: if (status === Image.Error) root.status = "Cannot show " + layer.path
      }
    }
  }
}
