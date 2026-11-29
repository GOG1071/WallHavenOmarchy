import QtQuick
import qs.Commons
import qs.Ui

// Left click opens the panel, right click changes wallpapers now.
BarWidget {
  id: root
  moduleName: "local.wallpaper"

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰸉"
    centerFigures: false
    tooltipText: "Wallpapers"
    onPressed: function(mouseButton) {
      if (!root.bar) return
      if (mouseButton === Qt.RightButton) root.bar.run("omarchy-shell localwallpaper next")
      else root.bar.run("omarchy-shell shell toggle local.wallpaper '{}'")
    }
  }
}
