pragma Singleton
import QtQuick
import Harness
QtObject {
  readonly property var screens: Fake.screens
  function env(n) { var v = Fake.env[n]; return v === undefined ? "" : v }
  function execDetached(args) {
    var e = Fake.execs; e.push(args); Fake.execs = e
    if (String(args[0]).indexOf("monban-send") >= 0) { var c = Fake.cmds; c.push(args.slice(1).join(" ")); Fake.cmds = c; console.warn("CMD", args.slice(1).join(" ")) }
  }
}
