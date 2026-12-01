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

  function close() { opened = false }

  function dismiss() {
    opened = false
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

  function submitQuery() {
    service.setFilters({ query: queryField.text })
    search()
  }

  function itemAt(index) {
    var row = results.get(index)
    return { key: row.key, kind: row.kind, full: row.full, thumb: row.thumb, path: row.path, resolution: row.resolution }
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

  component Choice: ButtonGroup {
    foreground: root.foreground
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
        Keys.onEscapePressed: root.dismiss()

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
          anchors.right: parent.right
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

            Rectangle {
              anchors.fill: parent
              anchors.margins: Style.spacing.sm
              color: Qt.alpha(root.foreground, 0.06)
              border.width: cell.inUse !== "" || hover.hovered ? Style.space(2) : 0
              border.color: cell.inUse !== "" ? Commons.Color.accent : Qt.alpha(root.foreground, 0.5)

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

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.service.apply(root.targetNames(), root.itemAt(cell.index), root.onLock)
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

        Column {
          id: footer
          width: parent.width
          anchors.bottom: parent.bottom
          spacing: root.gap

          Flow {
            width: parent.width
            spacing: root.gap * 2

            Row {
              spacing: Style.spacing.md
              Label { text: "Auto-change"; anchors.verticalCenter: parent.verticalCenter }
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
              Label { text: "from"; anchors.verticalCenter: parent.verticalCenter }
              Choice {
                options: [{ value: "favorites", label: "Favorites" }, { value: "local", label: "Local" },
                          { value: "search", label: "This search" }]
                value: root.service ? root.service.rotateFor(root.onLock).source : "favorites"
                onChanged: function(value) { root.service.setRotate({ source: value }, root.onLock) }
              }
              Chip { text: "Change now"; onClicked: root.service.rotateNow(root.onLock) }
            }

            Chip {
              text: root.onLock ? "Use default lock wallpaper" : "Use theme wallpaper"
              onClicked: root.service.reset(root.targetNames(), root.onLock)
            }

            Chip {
              visible: root.onLock
              text: "Blur"
              selected: root.service ? root.service.lock.blur : true
              onClicked: root.service.setLockBlur(!root.service.lock.blur)
            }

            // Off: an idle lock turns the monitors off. On: it dims them instead.
            Chip {
              visible: root.onLock
              text: "Dim when idle"
              selected: root.service ? root.service.lock.dim : true
              onClicked: root.service.setLockDim(!root.service.lock.dim)
            }

            // Dim level, 0-100% of each monitor's maximum brightness. Saved on
            // release (and per wheel step), not on every drag frame.
            Row {
              visible: root.onLock && root.service && root.service.lock.dim
              spacing: Style.spacing.md

              PanelSlider {
                id: dimSlider
                width: Style.space(200)
                anchors.verticalCenter: parent.verticalCenter
                minimum: 0
                maximum: 100
                step: 1
                integer: true
                value: root.service ? root.service.lock.dimPercent : 10
                trackColor: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.25)
                fillColor: root.foreground
                knobColor: root.foreground
                onReleased: function(v) { root.service.setLockDimPercent(Math.round(v)) }
              }

              Label {
                anchors.verticalCenter: parent.verticalCenter
                width: Style.space(40)
                text: Math.round(dimSlider.liveValue) + "%"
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
          }

          Label {
            width: parent.width
            wrapMode: Text.WordWrap
            visible: root.onLock && root.service && !root.service.lockInstalled
            color: Commons.Color.urgent
            text: "The lock screen will not show these yet. Run lockscreen/lockscreen.sh install from the plugin folder."
          }

          Label {
            width: parent.width
            elide: Text.ElideRight
            opacity: 0.7
            text: {
              var parts = []
              if (root.tab === "search" && root.total > 0) parts.push(results.count + " of " + root.total + " results")
              if (root.tab === "search" && root.searchError) parts.push(root.searchError)
              if (root.service && root.service.status) parts.push(root.service.status)
              parts.push("Click to set · ☆ to favorite · Esc to close")
              return parts.join("   ·   ")
            }
          }
        }
      }
    }
  }
}
