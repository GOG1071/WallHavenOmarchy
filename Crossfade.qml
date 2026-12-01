import QtQuick

// A cropped picture that crossfades to the next one once that has decoded.
// Used by the desktop layer (Service.qml) and, copied in by lockscreen.sh, by
// the lock screen, so it imports nothing but QtQuick.
Item {
  id: root

  // "" shows nothing.
  property url source: ""
  // Nothing loads until this has a size.
  property size decodeSize: Qt.size(0, 0)
  property int duration: 840
  // true: also fade from and to nothing, blending with whatever is underneath.
  // false: the first picture appears as soon as it decodes, and "" clears at once.
  property bool fadeEmpty: true
  property bool cached: false
  property bool mipmap: false

  // A picture is on screen and decoded.
  readonly property bool ready: front.status === Image.Ready
  // Nothing to show; a window holding only this item can be unmapped.
  readonly property bool empty: !fading && String(front.source) === ""
  property bool fading: false

  signal failed(url source)

  property Image front: first
  readonly property Image back: front === first ? second : first
  property string failedSource: ""
  property bool completed: false

  // Safe to call at any time: it moves one step towards `source`. A source that
  // changes during a fade is picked up when that fade ends.
  function sync() {
    if (!completed || fading) return
    var target = String(source)
    if (target !== failedSource) failedSource = ""
    else target = ""
    if (target !== "" && !(decodeSize.width > 0 && decodeSize.height > 0)) return

    if (!fadeEmpty && (target === "" || !ready)) {
      back.source = ""
      front.opacity = 1
      front.source = target
      if (target !== "" && front.status === Image.Error) fail(target)
      return
    }
    if (target === String(front.source)) {
      back.source = ""
      if (target !== "" && front.status === Image.Error) fail(target)
      return
    }
    if (target === "") {
      back.source = ""
      start(front, 0)
      return
    }
    back.opacity = 0
    back.source = target
    if (back.status === Image.Error) fail(target)
    else if (back.status === Image.Ready) {
      front.z = 0
      back.z = 1
      start(back, 1)
    }
  }

  function fail(target) {
    failedSource = target
    back.source = ""
    root.failed(target)
    Qt.callLater(sync)
  }

  function start(image, opacity) {
    fading = true
    fade.target = image
    fade.from = image.opacity
    fade.to = opacity
    if (duration > 0) fade.restart()
    else finish()
  }

  function finish() {
    var image = fade.target
    image.opacity = fade.to
    if (fade.to === 0) {
      image.source = ""
    } else {
      var old = front
      front = image
      old.opacity = 0
      old.source = ""
    }
    fading = false
    Qt.callLater(sync)
  }

  onSourceChanged: sync()
  onDecodeSizeChanged: sync()
  Component.onCompleted: {
    completed = true
    sync()
  }

  NumberAnimation {
    id: fade
    property: "opacity"
    duration: root.duration
    easing.type: Easing.InOutQuad
    onFinished: root.finish()
  }

  component Slot: Image {
    required property Item owner
    anchors.fill: parent
    opacity: 0
    fillMode: Image.PreserveAspectCrop
    asynchronous: true
    retainWhileLoading: true
    cache: owner.cached
    smooth: true
    mipmap: owner.mipmap
    sourceSize.width: owner.decodeSize.width
    sourceSize.height: owner.decodeSize.height
    onStatusChanged: Qt.callLater(owner.sync)
  }

  Slot { id: first; owner: root }
  Slot { id: second; owner: root }
}
