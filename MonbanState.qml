import QtQuick
import Quickshell
import Quickshell.Io

// Reads the daemon's live state (tmpfs, rewritten every second).
Item {
  id: root
  property var s: null
  property real nowSec: Date.now() / 1000
  // back from a suspend the clock jumps before the daemon has written again: give it a few seconds
  property real graceUntil: 0
  readonly property bool alive: s !== null && ((nowSec - Number(s.t || 0)) < 15 || nowSec < graceUntil)
  // d and phase come BEFORE gateDown: QML updates bindings in the order they were declared, and a
  // handler of the gate (the cut, the surrender wait) must read the state that brought it down
  readonly property var d: alive && s ? s : ({})
  readonly property string phase: alive ? String(s.phase || "dia") : "off"
  // The daemon stopped on a running night (killed, or stopped by hand). Until the wake time the
  // gate stands where it stood, and falls at the cut (or when the granted time ends) if it wasn't down yet.
  readonly property real cutEpoch: s && s.cutoff ? new Date(s.cutoff).getTime() / 1000 : 0
  readonly property bool lockedStale: {
    if (alive || s === null || s.demo || nowSec >= Number(s.wakeEpoch || 0)) return false
    if (s.phase === "cerrado") return true
    if (s.phase === "tregua") return nowSec >= Number(s.t || 0) + Number(s.treguaLeft || 0)
    if (s.phase === "aviso" || s.phase === "gris" || s.phase === "ultimos") return cutEpoch > 0 && nowSec >= cutEpoch
    return false
  }
  // the gate, in ONE binding of s and the clock: alive, phase and lockedStale change apart, and a
  // guard back after a silence made the gate blink down and up (windows hidden and shown, the cut replayed)
  readonly property bool gateDown: {
    if (s === null) return false
    if ((nowSec - Number(s.t || 0)) < 15 || nowSec < graceUntil) return s.phase === "cerrado"
    if (s.demo || nowSec >= Number(s.wakeEpoch || 0)) return false
    if (s.phase === "cerrado") return true
    if (s.phase === "tregua") return nowSec >= Number(s.t || 0) + Number(s.treguaLeft || 0)
    if (s.phase === "aviso" || s.phase === "gris" || s.phase === "ultimos")
      return !!s.cutoff && nowSec >= new Date(s.cutoff).getTime() / 1000
    return false
  }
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
    onTriggered: {
      var now = Date.now() / 1000
      // the machine slept: give a daemon that was alive before it a few seconds (never a dead one)
      if (now - root.nowSec > 5 && root.s && root.nowSec - Number(root.s.t || 0) < 15) root.graceUntil = now + 4
      root.nowSec = now
      file.reload()
    }
  }
}
