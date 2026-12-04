pragma Singleton
import QtQuick
QtObject {
  property var files: ({})          // path -> string (overrides disk)
  property var cmds: []             // monban-send commands
  property var execs: []            // every execDetached
  property var screens: [ ({ name: "DP-1", width: 1600, height: 900 }), ({ name: "HDMI-A-1", width: 1280, height: 720 }) ]
  property string focusedMonitor: "DP-1"
  property bool rtl: false
  property bool reduceMotion: false
  property var env: ({ HOME: "/fake/home", XDG_RUNTIME_DIR: "/fake/run", XDG_CONFIG_HOME: "FAKECFG", XDG_STATE_HOME: "/fake/state" })
  signal fileTouched(string path)
  function setFile(p, t) { var f = files; f[p] = t; files = f; fileTouched(p) }
  function clearCmds() { cmds = []; execs = [] }
}
