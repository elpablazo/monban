import QtQuick
import QtQuick.Window
import Harness
Window {
  id: w
  property var scr: null
  property var mask: null
  property int exclusionMode: 0
  property int kbFocus: 0          // 2 = exclusive
  width: scr ? scr.width : 1600
  height: scr ? scr.height : 900
  // the compositor hands an exclusive layer the keyboard when it maps
  property Timer _act: Timer { interval: 1; onTriggered: if (w.visible && w.kbFocus === 2) w.requestActivate() }
  onVisibleChanged: if (visible && kbFocus === 2) _act.restart()
}
