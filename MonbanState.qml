import QtQuick
import Quickshell
import Quickshell.Io

// Reads the daemon's live state (tmpfs, rewritten every second).
Item {
  id: root
  property var s: null
  property real nowSec: Date.now() / 1000
  readonly property bool alive: s !== null && (nowSec - Number(s.t || 0)) < 15
  // the daemon died behind a closed gate: the gate stays until morning
  readonly property bool lockedStale: !alive && s !== null && s.phase === "cerrado" && !s.demo && nowSec < Number(s.wakeEpoch || 0)
  readonly property var d: alive && s ? s : ({})
  readonly property string phase: alive ? String(s.phase || "dia") : "off"
  readonly property string path: (Quickshell.env("XDG_RUNTIME_DIR") || "/nonexistent") + "/monban/state.json"
  property string lastText: ""
  // the plugin folder: daemon, assets and i18n all travel with it
  readonly property string share: decodeURIComponent(Qt.resolvedUrl(".").toString().replace("file://", "")).replace(/\/$/, "")
  property int fastMs: 1000

  function fmt(sec) {
    sec = Math.max(0, Math.round(Number(sec) || 0))
    var h = Math.floor(sec / 3600), m = Math.floor((sec % 3600) / 60), r = sec % 60
    if (h > 0) return h + ":" + (m < 10 ? "0" : "") + m + ":" + (r < 10 ? "0" : "") + r
    return m + ":" + (r < 10 ? "0" : "") + r
  }
  function cmd(args) { Quickshell.execDetached([root.share + "/bin/monban-send"].concat(args)) }

  FileView {
    id: file
    path: root.path
    blockLoading: false
    printErrors: false
    // parse only when the daemon actually wrote something new
    onLoaded: { var t = file.text(); if (t === root.lastText) return; root.lastText = t; try { root.s = JSON.parse(t) } catch (e) {} }
    onLoadFailed: {}
  }
  Timer {
    interval: root.fastMs; running: true; repeat: true; triggeredOnStart: true
    onTriggered: { root.nowSec = Date.now() / 1000; file.reload() }
  }
}
