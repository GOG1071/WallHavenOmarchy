import QtQuick
import QtTest
import ".."

// QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software /usr/lib/qt6/bin/qmltestrunner -input tests/tst_crossfade.qml
Item {
  id: root
  width: 40
  height: 40

  readonly property string red: "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC"
  readonly property string blue: "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgYPgPAAEDAQAIicLsAAAAAElFTkSuQmCC"
  readonly property string green: "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNg+M8AAAICAQB7CYF4AAAAAElFTkSuQmCC"
  readonly property string missing: "file:///nonexistent/picture.png"

  // What shows through when the crossfade shows nothing.
  Rectangle { anchors.fill: parent; color: "white" }

  Component {
    id: factory
    Crossfade {
      anchors.fill: parent
      decodeSize: Qt.size(40, 40)
      duration: 400
    }
  }

  SignalSpy { id: failures; signalName: "failed" }

  TestCase {
    name: "Crossfade"
    when: windowShown

    function make(properties) {
      return createTemporaryObject(factory, root, properties || {})
    }

    function pixel() {
      var image = grabImage(root)
      return [image.red(20, 20), image.green(20, 20), image.blue(20, 20)]
    }

    function settled(item, source) {
      tryVerify(function() { return !item.fading && String(item.front.source) === source }, 3000)
    }

    function between(value) {
      return value > 20 && value < 235
    }

    function test_starts_empty() {
      var item = make()
      verify(item.empty)
      compare(pixel(), [255, 255, 255])
    }

    function test_fades_in_from_nothing() {
      var item = make({ source: root.red })
      tryVerify(function() { return item.fading })
      verify(!item.empty)
      wait(200)
      verify(between(pixel()[1]), "white shows through half way: " + pixel())
      settled(item, root.red)
      compare(pixel(), [255, 0, 0])
    }

    function test_blends_old_and_new() {
      var item = make({ source: root.red })
      settled(item, root.red)
      item.source = root.blue
      tryVerify(function() { return item.fading })
      wait(200)
      var half = pixel()
      verify(between(half[0]) && between(half[2]), "red and blue mixed: " + half)
      verify(half[1] < 20, "the background must not flash through: " + half)
      settled(item, root.blue)
      compare(pixel(), [0, 0, 255])
      compare(String(item.back.source), "")
    }

    function test_change_during_fade_ends_on_the_last_one() {
      var item = make({ source: root.red })
      settled(item, root.red)
      item.source = root.blue
      tryVerify(function() { return item.fading })
      item.source = root.green
      settled(item, root.green)
      compare(pixel(), [0, 255, 0])
    }

    function test_fades_out_to_nothing() {
      var item = make({ source: root.red })
      settled(item, root.red)
      item.source = ""
      verify(item.fading)
      verify(!item.empty, "stays mapped until the fade ends")
      wait(200)
      verify(between(pixel()[1]), "half faded: " + pixel())
      tryVerify(function() { return item.empty }, 3000)
      compare(pixel(), [255, 255, 255])
    }

    function test_zero_duration_swaps_at_once() {
      var item = make({ source: root.red, duration: 0 })
      settled(item, root.red)
      item.source = root.blue
      settled(item, root.blue)
      compare(pixel(), [0, 0, 255])
    }

    function test_broken_picture_reports_and_shows_nothing() {
      var item = make({ source: root.red })
      settled(item, root.red)
      failures.target = item
      failures.clear()
      ignoreWarning(new RegExp("Cannot open|No such file"))
      item.source = root.missing
      tryCompare(failures, "count", 1)
      tryVerify(function() { return item.empty }, 3000)
      wait(100)
      compare(failures.count, 1)
      item.source = root.blue
      settled(item, root.blue)
    }

    // The lock screen: no fade on the first picture or on release.
    function test_without_fade_empty() {
      var item = make({ source: root.red, fadeEmpty: false })
      tryVerify(function() { return item.ready })
      verify(!item.fading)
      compare(pixel(), [255, 0, 0])
      item.source = root.blue
      tryVerify(function() { return item.fading })
      settled(item, root.blue)
      item.source = ""
      verify(!item.fading)
      verify(item.empty)
    }

    function test_waits_for_a_size() {
      var item = make({ source: root.red, decodeSize: Qt.size(0, 0) })
      wait(100)
      verify(item.empty)
      item.decodeSize = Qt.size(40, 40)
      settled(item, root.red)
    }
  }
}
