import QtQuick
import Quickshell.Io
import "model.js" as Model

// One Wallhaven search at a time. A newer request replaces the one in flight.
Item {
  id: root

  readonly property bool busy: proc.running || pendingUrl !== ""
  property string pendingUrl: ""
  property var pendingDone: null
  property var done: null

  function get(url, callback) {
    pendingUrl = url
    pendingDone = callback
    if (proc.running) proc.running = false
    else start()
  }

  function start() {
    if (pendingUrl === "") return
    proc.command = ["curl", "-sS", "--proto", "=https", "--max-time", "20", "--max-filesize", "2000000",
      "-w", "\n%{http_code}", pendingUrl]
    done = pendingDone
    pendingUrl = ""
    pendingDone = null
    proc.running = true
  }

  Process {
    id: proc
    stdout: StdioCollector { id: out }
    onExited: {
      // A superseded request reports nothing.
      if (root.pendingUrl !== "") {
        Qt.callLater(root.start)
        return
      }
      var callback = root.done
      root.done = null
      if (callback) callback(Model.parseSearch(out.text))
    }
  }
}
