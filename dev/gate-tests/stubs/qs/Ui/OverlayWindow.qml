import QtQuick
import QtQuick.Window
import Quickshell
import Harness
import qs.Commons as Commons
PanelWindow {
  id: window
  property bool shown: false
  property int shownKeyboardFocus: 2
  kbFocus: shownKeyboardFocus
  property var targetScreen: null
  function focusedScreen() {
    var name = Fake.focusedMonitor
    for (var i = 0; i < Quickshell.screens.length; i++) if (Quickshell.screens[i].name === name) return Quickshell.screens[i]
    return Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
  }
  onShownChanged: { targetScreen = shown ? focusedScreen() : null; console.warn("OVERLAY", window.objectName, "shown", shown) }
  Connections {
    target: Fake
    function onScreensChanged() {
      if (window.shown && Quickshell.screens.indexOf(window.targetScreen) < 0) {
        window.targetScreen = null
        Qt.callLater(function() { if (window.shown && !window.targetScreen) window.targetScreen = window.focusedScreen() })
      }
    }
  }
  scr: targetScreen
  visible: shown && !!targetScreen
  color: "transparent"
  Binding { target: window.contentItem; property: "LayoutMirroring.enabled"; value: Commons.I18n.rightToLeft }
  Binding { target: window.contentItem; property: "LayoutMirroring.childrenInherit"; value: true }
}
