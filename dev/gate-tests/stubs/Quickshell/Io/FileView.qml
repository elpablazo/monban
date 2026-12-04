import QtQuick
import Harness
QtObject {
  id: fv
  property string path: ""
  property bool blockLoading: false
  property bool printErrors: true
  property bool watchChanges: false
  property string _text: ""
  property bool _ok: false
  signal loaded()
  signal loadFailed(var err)
  signal fileChanged()
  function _read() {
    if (fv.path === "") { fv._ok = false; fv._text = ""; return }
    var p = fv.path.replace("FAKECFG", "/fake/config")
    if (Fake.files[p] !== undefined) { fv._ok = Fake.files[p] !== null; fv._text = Fake.files[p] || ""; return }
    if (p.indexOf("/fake/") === 0) { fv._ok = false; fv._text = ""; return }
    try {
      var x = new XMLHttpRequest(); x.open("GET", "file://" + p, false); x.send()
      fv._ok = x.status === 200 || (x.status === 0 && x.responseText !== ""); fv._text = fv._ok ? x.responseText : ""
    } catch (e) { fv._ok = false; fv._text = "" }
  }
  function text() { return fv._text }
  function reload() { fv._read(); if (fv._ok) fv.loaded(); else fv.loadFailed("nope") }
  onPathChanged: { fv._read(); if (fv.blockLoading) { if (fv._ok) fv.loaded() } else Qt.callLater(function() { if (fv._ok) fv.loaded(); else fv.loadFailed("nope") }) }
  property Connections _c: Connections { target: Fake; function onFileTouched(p) { if (fv.watchChanges && fv.path.replace("FAKECFG", "/fake/config") === p) fv.fileChanged() } }
}
