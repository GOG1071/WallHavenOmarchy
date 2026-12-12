import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "model.js" as Model

Item {
  id: root

  property var shell: null
  property var manifest: null
  property var service: null

  property bool opened: false
  property string tab: "search"
  property string surface: "desktop"
  readonly property bool onLock: surface === "lock"
  property string target: ""
  property int page: 0
  property int lastPage: 0
  property int total: 0
  property string seed: ""
  property string searchError: ""
  property bool searched: false
  // The search the shown results came from: its page-1 URL without the seed.
  property string searchKey: ""

  readonly property var filters: service ? service.filters : Model.defaultFilters()
  readonly property color foreground: Commons.Color.menu.text
  readonly property int gap: Style.spacing.lg

  function open(payloadJson) {
    opened = true
    var focused = Hyprland.focusedMonitor
    if (target !== "all") target = focused ? focused.name : (service ? service.screenNames()[0] : "")
    if (service) {
      service.refreshLocal()
      service.refreshLockInstalled()
      queryField.text = service.filters.query
      minWidthField.text = service.filters.minWidth
      minHeightField.text = service.filters.minHeight
      showRotateSeconds()
      if (!searched) search()
      else if (tab !== "search") showTab(tab)
    }
    Qt.callLater(function() { queryField.forceActiveFocus() })
  }

  function close() {
    opened = false
    menu.open = false
  }

  function dismiss() {
    opened = false
    menu.open = false
    if (shell && typeof shell.hide === "function") shell.hide((manifest && manifest.id) || "local.wallpaper")
  }

  function targetNames() {
    return target === "all" ? service.screenNames() : [target]
  }

  // "All" searches with the focused monitor's shape and size.
  function searchMonitor() {
    var name = target
    if (name === "all") name = Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : service.screenNames()[0]
    return service.monitorSize(name)
  }

  function showTab(next) {
    tab = next
    grid.positionViewAtBeginning()
    if (next === "search") {
      search()
      return
    }
    if (next === "local") service.refreshLocal()
    fill(next === "favorites" ? service.favorites : service.localItems)
  }

  function fill(list) {
    menu.open = false
    // Keep the selection across a refresh of the same list (e.g. unstarring).
    var kept = {}
    list.forEach(function(entry) { if (selection[entry.key]) kept[entry.key] = true })
    selection = kept
    anchor = -1
    results.clear()
    for (var i = 0; i < list.length; i++) results.append(list[i])
  }

  function currentSearchKey() {
    return Model.searchUrl(service.filters, searchMonitor(), 1, "")
  }

  // A monitor change only searches again when it changes the query, which it
  // does when "Match shape" or "Native size" uses the monitor's shape or size.
  function searchIfChanged() {
    if (searchError || currentSearchKey() !== searchKey) search()
  }

  function search() {
    if (!service) return
    searched = true
    searchKey = currentSearchKey()
    tab = "search"
    page = 0
    lastPage = 0
    total = 0
    seed = ""
    menu.open = false
    clearSelection()
    results.clear()
    loadPage(1)
  }

  function loadPage(number) {
    searchError = ""
    fetch.get(Model.searchUrl(service.filters, searchMonitor(), number, seed), function(result) {
      if (root.tab !== "search") return
      if (result.error) {
        root.searchError = result.error
        return
      }
      root.page = result.page
      root.lastPage = result.lastPage
      root.total = result.total
      root.seed = result.seed
      for (var i = 0; i < result.items.length; i++) results.append(result.items[i])
      Qt.callLater(root.loadMoreIfNeeded)
    })
  }

  // Loads the next page when the end is within one row, which includes a first
  // page too short to scroll. An error stops it until the user searches again.
  function loadMoreIfNeeded() {
    if (!opened || tab !== "search" || fetch.busy || searchError || page < 1 || page >= lastPage) return
    if (grid.height > 0 && grid.contentY - grid.originY + grid.height >= grid.contentHeight - grid.cellHeight)
      loadPage(page + 1)
  }

  function refine(change) {
    service.setFilters(change)
    search()
  }

  function refineSize() {
    var change = { minWidth: minWidthField.text.trim(), minHeight: minHeightField.text.trim() }
    if (change.minWidth !== filters.minWidth || change.minHeight !== filters.minHeight) refine(change)
  }

  // Shows the saved auto-change seconds of the surface on screen.
  function showRotateSeconds() {
    if (service) secondsField.text = String(service.rotateFor(onLock).seconds)
  }

  // Saves a valid entry; an invalid one goes back to the saved value.
  function setRotateSeconds() {
    var seconds = Model.rotateSeconds(secondsField.text)
    if (seconds !== null && seconds !== service.rotateFor(onLock).seconds) service.setRotate({ seconds: seconds }, onLock)
    showRotateSeconds()
  }

  onOnLockChanged: showRotateSeconds()

  function lockOn(key) {
    return !!(service && service.lock[key])
  }

  function setLockOption(key, value) {
    var change = {}
    change[key] = value
    service.setLockOptions(change)
  }

  function submitQuery() {
    service.setFilters({ query: queryField.text })
    search()
  }

  function itemAt(index) {
    var row = results.get(index)
    return { key: row.key, kind: row.kind, full: row.full, thumb: row.thumb, path: row.path, resolution: row.resolution }
  }

  property bool settingsOpen: false

  // Selected pictures (key -> true) and the Shift-click anchor index.
  property var selection: ({})
  property int anchor: -1
  readonly property int selectedCount: Object.keys(selection).length

  function clearSelection() {
    selection = ({})
    anchor = -1
  }

  function resultKeys() {
    var keys = []
    for (var i = 0; i < results.count; i++) keys.push(results.get(i).key)
    return keys
  }

  function clickSelect(index, modifiers) {
    var next = Model.selectClick(selection, resultKeys(), index, anchor,
      (modifiers & Qt.ControlModifier) !== 0, (modifiers & Qt.ShiftModifier) !== 0)
    selection = next.selection
    anchor = next.anchor
  }

  function selectAll() {
    var next = {}
    resultKeys().forEach(function(key) { next[key] = true })
    selection = next
  }

  // Selected pictures in grid order.
  function selectedItems() {
    var items = []
    for (var i = 0; i < results.count; i++)
      if (selection[results.get(i).key]) items.push(itemAt(i))
    return items
  }

  function applyItem(item) {
    service.apply(targetNames(), item, onLock)
  }

  // One selected picture per monitor, in monitor order.
  function spreadSelected() {
    var items = selectedItems()
    var names = service.screenNames()
    for (var i = 0; i < Math.min(items.length, names.length); i++) service.apply([names[i]], items[i], onLock)
  }

  function favoriteSelected(add) {
    selectedItems().forEach(function(item) {
      if (service.isFavorite(item.key) !== add) service.toggleFavorite(item)
    })
  }

  function anySelectedUnstarred() {
    return selectedItems().some(function(item) { return !service.isFavorite(item.key) })
  }

  function targetLabel() {
    return target === "all" ? "all monitors" : target
  }

  function openMenu(x, y) {
    menu.x = Math.max(0, Math.min(x, card.width - menu.width))
    menu.y = Math.max(0, Math.min(y, card.height - menu.height))
    menu.open = true
  }

  function usedBy(key) {
    if (!service) return ""
    var keys = onLock ? service.lock.keys : service.assignedKeys
    return Object.keys(keys).filter(function(name) { return keys[name] === key }).join(", ")
  }

  function monitorOptions() {
    if (!service) return []
    var options = Quickshell.screens.map(function(screen) {
      var size = service.monitorSize(screen.name)
      return { value: screen.name, label: screen.name + "  " + size.width + "×" + size.height }
    })
    options.push({ value: "all", label: "All monitors" })
    return options
  }

  function emptyText() {
    if (tab === "favorites") return "No favorites yet. Use the star on a picture."
    if (tab === "local") return "No images in ~/WallPaper."
    if (searchError) return searchError
    if (fetch.busy) return "Searching…"
    return filters.nativeSize || filters.matchShape
      ? "No results. Try turning off “Native size” or “Match shape”."
      : "No results."
  }

  Fetch { id: fetch }
  ListModel { id: results }

  Connections {
    target: root.service
    function onFavoritesChanged() { if (root.tab === "favorites") root.fill(root.service.favorites) }
    function onLocalItemsChanged() { if (root.tab === "local") root.fill(root.service.localItems) }
    // Settings may finish loading after the panel was first opened.
    function onLoadedChanged() {
      if (root.opened) {
        queryField.text = root.service.filters.query
        root.showRotateSeconds()
        root.search()
      }
    }
  }

  component Label: Text {
    textFormat: Text.PlainText
    color: root.foreground
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }

  component Chip: Button {
    bordered: true
    foreground: root.foreground
  }

  // Shown in place of "Native size": a minimum size in pixels, blank for no limit.
  component SizeField: TextField {
    visible: !root.filters.nativeSize
    width: Style.space(110)
    maximumLength: 5
    validator: RegularExpressionValidator { regularExpression: /\d{0,5}/ }
    foreground: root.foreground
  }

  component MenuEntry: Button {
    width: parent ? parent.width : 0
    leftAlign: true
    foreground: root.foreground
  }

  component Choice: ButtonGroup {
    foreground: root.foreground
  }

  // ---- lock screen settings; key is a lock.json field (Model.LOCK_DEFAULTS),
  // and the allowed range comes from Model.LOCK_RANGES.

  component LockSwitch: Chip {
    property string key: ""
    selected: root.lockOn(key)
    onClicked: root.setLockOption(key, !root.lockOn(key))
  }

  // Saved on release (and per wheel step), not on every drag frame. scale:
  // saved units per shown unit (1000 shows milliseconds as seconds).
  component LockSlider: Row {
    id: lockSlider
    property string key: ""
    property string title: ""
    property real scale: 1
    property real step: 1
    property int decimals: 0
    property string unit: "%"
    readonly property var range: Model.LOCK_RANGES[key] || [0, 100]
    spacing: Style.spacing.md
    leftPadding: Style.space(16)

    Label { width: Style.space(70); anchors.verticalCenter: parent.verticalCenter; text: lockSlider.title }

    PanelSlider {
      id: slider
      width: Math.max(Style.space(80), Math.min(Style.space(200), (lockSlider.parent ? lockSlider.parent.width : 0) - Style.space(170)))
      anchors.verticalCenter: parent.verticalCenter
      minimum: lockSlider.range[0] / lockSlider.scale
      maximum: lockSlider.range[1] / lockSlider.scale
      step: lockSlider.step
      integer: lockSlider.decimals === 0
      value: root.service ? root.service.lock[lockSlider.key] / lockSlider.scale : minimum
      trackColor: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.25)
      fillColor: root.foreground
      knobColor: root.foreground
      onReleased: function(v) { root.setLockOption(lockSlider.key, Math.round(v * lockSlider.scale)) }
    }

    Label {
      anchors.verticalCenter: parent.verticalCenter
      text: slider.liveValue.toFixed(lockSlider.decimals) + lockSlider.unit
    }
  }

  // Whole seconds; a number outside the range is pulled into it, anything
  // else goes back to the saved value.
  component LockSeconds: Row {
    id: lockSeconds
    property string key: ""
    property string title: ""
    property string suffix: "s"
    readonly property var range: Model.LOCK_RANGES[key] || [0, 0]
    spacing: Style.spacing.md
    leftPadding: Style.space(16)

    readonly property int saved: root.service ? root.service.lock[key] : 0

    function show() {
      field.text = String(saved)
    }

    onSavedChanged: show()
    Component.onCompleted: show()

    Label { width: Style.space(70); anchors.verticalCenter: parent.verticalCenter; text: lockSeconds.title }

    TextField {
      id: field
      width: Style.space(90)
      maximumLength: 5
      validator: RegularExpressionValidator { regularExpression: /\d{0,5}/ }
      foreground: root.foreground
      onEditingFinished: {
        var n = parseInt(text, 10)
        if (!isNaN(n)) root.setLockOption(lockSeconds.key, Math.max(lockSeconds.range[0], Math.min(lockSeconds.range[1], n)))
        lockSeconds.show()
      }
    }

    Label { anchors.verticalCenter: parent.verticalCenter; text: lockSeconds.suffix }
  }

  OverlayWindow {
    id: window
    shown: root.opened
    WlrLayershell.namespace: "local-wallpaper-panel"

    Rectangle {
      anchors.fill: parent
      color: Commons.Color.menu.scrim
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.dismiss()
    }

    BorderSurface {
      id: card
      anchors.centerIn: parent
      width: Math.min(window.width - Style.gapsOut * 2, Math.max(Style.space(1180), window.width * 0.72))
      height: window.height * 0.86
      radius: Style.cornerRadius
      color: Commons.Color.menu.background
      borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.menu.border, Math.max(1, Style.space(2)))

      // Clicks inside the card must not reach the dismiss area.
      MouseArea { anchors.fill: parent }

      FocusScope {
        anchors.fill: parent
        anchors.margins: Style.spacing.panelPadding
        focus: true
        Keys.onEscapePressed: {
          if (menu.open) menu.open = false
          else if (root.selectedCount > 0) root.clearSelection()
          else if (root.settingsOpen) root.settingsOpen = false
          else root.dismiss()
        }

        Column {
          id: header
          width: parent.width
          spacing: root.gap

          Flow {
            width: parent.width
            spacing: root.gap * 2

            Choice {
              options: [{ value: "desktop", label: "Desktop" }, { value: "lock", label: "Lock screen" }]
              value: root.surface
              onChanged: function(value) { root.surface = value }
            }

            Choice {
              options: root.monitorOptions()
              value: root.target
              onChanged: function(value) {
                root.target = value
                if (root.tab === "search") root.searchIfChanged()
              }
            }

            Choice {
              options: [{ value: "search", label: "Wallhaven" }, { value: "favorites", label: "Favorites" },
                        { value: "local", label: "Local" }]
              value: root.tab
              onChanged: function(value) { root.showTab(value) }
            }
          }

          Row {
            width: parent.width
            spacing: root.gap
            visible: root.tab === "search"

            TextField {
              id: queryField
              width: parent.width - searchButton.width - parent.spacing
              placeholderText: "Search Wallhaven (e.g. mountain, +city -people)"
              maximumLength: 200
              onAccepted: root.submitQuery()
            }

            Chip {
              id: searchButton
              text: "Search"
              onClicked: root.submitQuery()
            }
          }

          Flow {
            width: parent.width
            spacing: root.gap * 2
            visible: root.tab === "search"

            Row {
              spacing: Style.spacing.md
              Chip { text: "General"; selected: root.filters.general; onClicked: root.refine({ general: !root.filters.general }) }
              Chip { text: "Anime"; selected: root.filters.anime; onClicked: root.refine({ anime: !root.filters.anime }) }
              Chip { text: "People"; selected: root.filters.people; onClicked: root.refine({ people: !root.filters.people }) }
            }

            Choice {
              options: [{ value: "relevance", label: "Relevant" }, { value: "toplist", label: "Top" },
                        { value: "date_added", label: "New" }, { value: "random", label: "Random" },
                        { value: "views", label: "Views" }, { value: "favorites", label: "Faved" }]
              value: root.filters.sorting
              onChanged: function(value) { root.refine({ sorting: value }) }
            }

            Choice {
              visible: root.filters.sorting === "toplist"
              options: Model.TOP_RANGES
              value: root.filters.topRange
              onChanged: function(value) { root.refine({ topRange: value }) }
            }

            Row {
              spacing: Style.spacing.md
              Chip { text: "Match shape"; selected: root.filters.matchShape; onClicked: root.refine({ matchShape: !root.filters.matchShape }) }
              Chip { text: "Native size"; selected: root.filters.nativeSize; onClicked: root.refine({ nativeSize: !root.filters.nativeSize }) }

              SizeField {
                id: minWidthField
                placeholderText: "Min width"
                text: root.filters.minWidth
                onEditingFinished: root.refineSize()
              }

              Label {
                visible: !root.filters.nativeSize
                anchors.verticalCenter: parent.verticalCenter
                text: "×"
              }

              SizeField {
                id: minHeightField
                placeholderText: "Min height"
                text: root.filters.minHeight
                onEditingFinished: root.refineSize()
              }
            }
          }

          Flow {
            width: parent.width
            spacing: Style.spacing.md
            visible: root.tab === "search"

            Repeater {
              model: Model.COLORS

              Rectangle {
                required property string modelData
                width: modelData === "" ? anyLabel.implicitWidth + Style.space(14) : Style.space(22)
                height: Style.space(22)
                radius: Style.cornerRadius
                color: modelData === "" ? "transparent" : "#" + modelData
                border.width: root.filters.color === modelData ? Style.space(2) : 1
                border.color: root.filters.color === modelData ? Commons.Color.accent : Qt.alpha(root.foreground, 0.3)

                Label {
                  id: anyLabel
                  anchors.centerIn: parent
                  visible: parent.modelData === ""
                  text: "Any color"
                }

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.refine({ color: parent.modelData })
                }
              }
            }
          }
        }

        GridView {
          id: grid
          anchors.top: header.bottom
          anchors.bottom: footer.top
          anchors.left: parent.left
          anchors.right: root.settingsOpen ? sheet.left : parent.right
          anchors.rightMargin: root.settingsOpen ? root.gap : 0
          anchors.topMargin: root.gap
          anchors.bottomMargin: root.gap
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          model: results
          readonly property int columns: Math.max(1, Math.floor(width / Style.space(320)))
          cellWidth: Math.floor(width / columns)
          cellHeight: Math.round(cellWidth * 0.6)
          onContentYChanged: root.loadMoreIfNeeded()
          onHeightChanged: Qt.callLater(root.loadMoreIfNeeded)

          delegate: Item {
            id: cell
            required property int index
            required property string key
            required property string thumb
            required property string path
            required property string resolution

            width: grid.cellWidth
            height: grid.cellHeight

            readonly property string inUse: root.usedBy(key)
            readonly property bool starred: root.service ? root.service.isFavorite(key) : false
            readonly property bool picked: root.selection[key] === true

            Rectangle {
              anchors.fill: parent
              anchors.margins: Style.spacing.sm
              color: Qt.alpha(root.foreground, 0.06)
              border.width: cell.picked ? Style.space(4) : cell.inUse !== "" || hover.hovered ? Style.space(2) : 0
              border.color: cell.picked || cell.inUse !== "" ? Commons.Color.accent : Qt.alpha(root.foreground, 0.5)

              Image {
                anchors.fill: parent
                anchors.margins: Style.space(2)
                // A starred Wallhaven picture has a thumb URL; a file has a path.
                source: cell.thumb !== "" ? cell.thumb : Util.fileUrl(cell.path)
                sourceSize.width: 600
                sourceSize.height: 360
                fillMode: Image.PreserveAspectFit
                asynchronous: true
              }

              HoverHandler { id: hover }

              Rectangle {
                anchors.fill: parent
                anchors.margins: Style.space(4)
                visible: cell.picked
                color: Qt.alpha(Commons.Color.accent, 0.2)
              }

              // Click selects (Ctrl toggles, Shift extends), double click
              // applies, right click opens the menu for the selection.
              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: function(mouse) {
                  menu.open = false
                  if (mouse.button === Qt.RightButton) {
                    if (!cell.picked) root.clickSelect(cell.index, 0)
                    var p = mapToItem(card, mouse.x, mouse.y)
                    root.openMenu(p.x, p.y)
                    return
                  }
                  root.clickSelect(cell.index, mouse.modifiers)
                }
                onDoubleClicked: function(mouse) {
                  if (mouse.button !== Qt.LeftButton) return
                  root.clickSelect(cell.index, 0)
                  root.applyItem(root.itemAt(cell.index))
                }
              }

              Rectangle {
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                anchors.margins: Style.spacing.sm
                visible: caption.text !== ""
                width: caption.implicitWidth + Style.space(10)
                height: caption.implicitHeight + Style.space(4)
                color: Qt.rgba(0, 0, 0, 0.7)

                Label {
                  id: caption
                  anchors.centerIn: parent
                  color: "white"
                  font.pixelSize: Style.font.caption
                  text: [cell.resolution.replace("x", "×"), cell.inUse].filter(Boolean).join("  ·  ")
                }
              }

              Rectangle {
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Style.spacing.sm
                width: Style.space(26)
                height: width
                color: Qt.rgba(0, 0, 0, 0.7)
                visible: cell.starred || hover.hovered

                Label {
                  anchors.centerIn: parent
                  text: cell.starred ? "★" : "☆"
                  color: cell.starred ? "#ffd75f" : "white"
                  font.pixelSize: Style.font.heading
                }

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.service.toggleFavorite(root.itemAt(cell.index))
                }
              }
            }
          }
        }

        Label {
          anchors.centerIn: grid
          width: grid.width
          horizontalAlignment: Text.AlignHCenter
          wrapMode: Text.WordWrap
          visible: results.count === 0
          opacity: 0.7
          text: root.emptyText()
        }

        // Settings live in a side sheet so the footer stays one row however
        // many options are added.
        BorderSurface {
          id: sheet
          visible: root.settingsOpen
          anchors.top: grid.top
          anchors.bottom: grid.bottom
          anchors.right: parent.right
          width: Math.min(Style.space(400), parent.width * 0.45)
          radius: Style.cornerRadius
          color: Qt.alpha(root.foreground, 0.04)
          borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.menu.border, 1)

          Flickable {
            id: sheetScroll
            anchors.fill: parent
            anchors.margins: Style.spacing.panelPadding
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            contentHeight: sheetColumn.implicitHeight

            Column {
              id: sheetColumn
              width: sheetScroll.width
              spacing: root.gap

              PanelSectionHeader {
                foreground: root.foreground
                text: "AUTO-CHANGE · " + (root.onLock ? "LOCK SCREEN" : "DESKTOP")
              }

              Row {
                spacing: Style.spacing.md
                Label { text: "Every"; anchors.verticalCenter: parent.verticalCenter }
                TextField {
                  id: secondsField
                  width: Style.space(90)
                  maximumLength: 8
                  validator: RegularExpressionValidator { regularExpression: /-?\d{0,7}/ }
                  foreground: root.foreground
                  onEditingFinished: root.setRotateSeconds()
                }
                Label { text: "s  (-1 off)"; anchors.verticalCenter: parent.verticalCenter }
              }

              Row {
                spacing: Style.spacing.md
                Label { text: "From"; anchors.verticalCenter: parent.verticalCenter }
                Choice {
                  options: [{ value: "favorites", label: "Favorites" }, { value: "local", label: "Local" },
                            { value: "search", label: "This search" }]
                  value: root.service ? root.service.rotateFor(root.onLock).source : "favorites"
                  onChanged: function(value) { root.service.setRotate({ source: value }, root.onLock) }
                }
              }

              PanelSectionHeader {
                foreground: root.foreground
                text: "RESET"
              }

              Chip {
                text: root.onLock ? "Use default lock wallpaper" : "Use theme wallpaper"
                onClicked: root.service.reset(root.targetNames(), root.onLock)
              }

              PanelSectionHeader {
                visible: root.onLock
                foreground: root.foreground
                text: "LOCK SCREEN"
              }

              Column {
                visible: root.onLock
                width: parent.width
                spacing: Style.spacing.sm

                LockSwitch { key: "blur"; text: "Blur" }
                LockSlider { key: "blurPercent"; title: "Amount"; visible: root.lockOn("blur") }
              }

              Column {
                visible: root.onLock
                width: parent.width
                spacing: Style.spacing.sm

                LockSwitch { key: "dim"; text: "Dim when idle" }
                LockSlider { key: "dimPercent"; title: "Level"; visible: root.lockOn("dim") }
                LockSlider {
                  key: "dimFadeMs"; title: "Fade"; visible: root.lockOn("dim")
                  scale: 1000; step: 0.1; decimals: 1; unit: " s"
                }
                LockSeconds { key: "dimDelaySeconds"; title: "Start"; suffix: "s after idle"; visible: root.lockOn("dim") }
              }

              // The monitors' own backlight once the lock is idle (after the dim
              // fade, when dim is on), put back on wake.
              Column {
                visible: root.onLock
                width: parent.width
                spacing: Style.spacing.sm

                LockSwitch { key: "brightness"; text: "Brightness when idle" }
                LockSlider { key: "brightnessPercent"; title: "Backlight"; visible: root.lockOn("brightness") }
              }

              Column {
                visible: root.onLock
                width: parent.width
                spacing: Style.spacing.sm

                LockSwitch { key: "monitorOff"; text: "Monitor off" }
                LockSeconds {
                  key: "monitorOffSeconds"; title: "After"; visible: root.lockOn("monitorOff")
                  suffix: root.lockOn("dim") ? "s once dimmed" : "s idle"
                }
              }

              Chip {
                visible: root.onLock && root.service && root.service.lockInstalled
                text: "Preview (click to close)"
                onClicked: {
                  root.service.previewLock()
                  root.dismiss()
                }
              }

              Label {
                width: parent.width
                wrapMode: Text.WordWrap
                visible: root.onLock && root.service && !root.service.lockInstalled
                color: Commons.Color.urgent
                text: "The lock screen will not show these yet. Run lockscreen/lockscreen.sh install from the plugin folder."
              }
            }
          }
        }

        Row {
          id: footer
          width: parent.width
          anchors.bottom: parent.bottom
          spacing: root.gap

          Label {
            width: parent.width - changeNow.width - settingsButton.width - parent.spacing * 2
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            opacity: 0.7
            text: {
              var parts = []
              if (root.onLock && root.service && !root.service.lockInstalled) parts.push("Lock screen not installed (see Settings)")
              if (root.tab === "search" && root.total > 0) parts.push(results.count + " of " + root.total + " results")
              if (root.tab === "search" && root.searchError) parts.push(root.searchError)
              if (root.service && root.service.status) parts.push(root.service.status)
              if (root.selectedCount > 1) parts.push(root.selectedCount + " selected")
              parts.push("Double click to set · Ctrl/Shift click to select · Right click for more · Esc to close")
              return parts.join("   ·   ")
            }
          }

          Chip {
            id: changeNow
            text: "Change now"
            onClicked: root.service.rotateNow(root.onLock)
          }

          Chip {
            id: settingsButton
            text: "⚙ Settings"
            selected: root.settingsOpen
            onClicked: root.settingsOpen = !root.settingsOpen
          }
        }
      }

      // Catches clicks outside the menu while it is open.
      MouseArea {
        anchors.fill: parent
        visible: menu.open
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: menu.open = false
      }

      // Right-click menu; every entry acts on the selected pictures.
      BorderSurface {
        id: menu
        property bool open: false
        readonly property int count: root.selectedCount
        visible: open && count > 0
        width: Style.space(260)
        height: menuColumn.implicitHeight + Style.spacing.sm * 2
        radius: Style.cornerRadius
        color: Commons.Color.menu.background
        borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.menu.border, Math.max(1, Style.space(2)))

        Column {
          id: menuColumn
          x: Style.spacing.sm
          y: Style.spacing.sm
          width: parent.width - Style.spacing.sm * 2

          MenuEntry {
            visible: menu.count === 1
            text: "Set on " + root.targetLabel()
            onClicked: {
              menu.open = false
              root.applyItem(root.selectedItems()[0])
            }
          }

          MenuEntry {
            visible: menu.count > 1 && root.service && root.service.screenNames().length > 1
            text: "Spread across monitors"
            onClicked: {
              menu.open = false
              root.spreadSelected()
            }
          }

          MenuEntry {
            visible: menu.count > 1
            text: "Set first on " + root.targetLabel()
            onClicked: {
              menu.open = false
              root.applyItem(root.selectedItems()[0])
            }
          }

          MenuEntry {
            readonly property bool add: menu.open && root.service ? root.anySelectedUnstarred() : true
            text: (add ? "Add to favorites" : "Remove from favorites") + (menu.count > 1 ? " (" + menu.count + ")" : "")
            onClicked: {
              menu.open = false
              root.favoriteSelected(add)
            }
          }

          MenuEntry {
            text: "Select all"
            onClicked: {
              menu.open = false
              root.selectAll()
            }
          }

          MenuEntry {
            text: "Clear selection"
            onClicked: {
              menu.open = false
              root.clearSelection()
            }
          }
        }
      }
    }
  }
}
