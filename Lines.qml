import QtQuick
import Quickshell
import Quickshell.Io
import "Plural.js" as Plural

// Monban's words, in the Omarchy display language (~/.config/omarchy/language):
//  - pick(path): a variant of the character's lines (i18n/<lang>/lines.json),
//    never the same one twice in a row; drops variants it can't fill.
//  - t(key, vars): an interface string (i18n/<lang>/ui.json, English fallback).
Item {
  id: root
  property var data: ({})
  property var ui: ({})
  property var uiEn: ({})
  property var lastPick: ({})
  readonly property string dir: decodeURIComponent(Qt.resolvedUrl("i18n/").toString().replace("file://", ""))
  readonly property string configHome: Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")
  property var available: []
  readonly property string code: {
    var c = String(langFile.text() || "").trim() || "en"
    var tries = [c, c.split("-")[0], "en"]
    for (var i = 0; i < tries.length; i++) if (root.available.indexOf(tries[i]) >= 0) return tries[i]
    return "en"
  }
  readonly property string path: root.dir + root.code + "/lines.json"
  // dates and day names in the interface language, not the system's
  readonly property var locale: Qt.locale(root.code.replace("-", "_"))
  function date(d, fmt) { return d.toLocaleDateString(root.locale, fmt) }
  function dateTime(d, fmt) { return d.toLocaleString(root.locale, fmt) }

  FileView { id: langFile; path: root.configHome + "/omarchy/language"; blockLoading: true; printErrors: false; watchChanges: true; onFileChanged: reload() }
  FileView { id: indexFile; path: root.dir + "index.json"; blockLoading: true; printErrors: false
    onLoaded: { try { root.available = JSON.parse(indexFile.text()) } catch (e) {} } }
  FileView { id: uiFile; path: root.dir + root.code + "/ui.json"; blockLoading: false; printErrors: false
    onLoaded: { try { root.ui = JSON.parse(uiFile.text()) } catch (e) { root.ui = ({}) } }
    onLoadFailed: root.ui = ({}) }
  FileView { id: uiEnFile; path: root.dir + "en/ui.json"; blockLoading: false; printErrors: false
    onLoaded: { try { root.uiEn = JSON.parse(uiEnFile.text()) } catch (e) {} } }

  // a count's form (CLDR: one, few, many…) of an interface string: key.<category>, else key.other
  // in this language, else English by its own rule ("2 noce", "5 nocy", "21 ніч")
  function tn(key, n, vars) {
    var k = key + "." + Plural.category(root.code, n)
    if (typeof root.ui[k] === "string" && root.ui[k] !== "") return root.t(k, vars)
    if (typeof root.ui[key + ".other"] === "string" && root.ui[key + ".other"] !== "") return root.t(key + ".other", vars)
    return root.t(key + "." + Plural.category("en", n), vars)
  }
  function hasKey(key) { return typeof root.ui[key] === "string" && root.ui[key] !== "" || typeof root.uiEn[key] === "string" && root.uiEn[key] !== "" }
  // interface string; {name} holes filled from vars (left as-is when missing)
  function t(key, vars) {
    var s = root.ui[key]
    if (typeof s !== "string" || s === "") s = root.uiEn[key]
    if (typeof s !== "string" || s === "") return key
    return String(s).replace(/\{([a-zA-Z_]+)\}/g, function(m, k) { return vars && vars[k] !== undefined && vars[k] !== null ? String(vars[k]) : m })
  }

  FileView {
    id: file
    path: root.path
    blockLoading: false
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
    onLoaded: { try { root.data = JSON.parse(file.text()) } catch (e) {} }
  }

  function node(p) {
    var n = root.data
    var parts = String(p).split(".")
    for (var i = 0; i < parts.length; i++) {
      if (n === null || n === undefined || typeof n !== "object") return null
      n = n[parts[i]]
    }
    return n
  }

  function fill(text, vars) {
    var ok = true
    var out = String(text).replace(/\{([a-z_]+)\}/g, function(m, k) {
      var v = vars ? vars[k] : undefined
      if (v === undefined || v === null || v === "") { ok = false; return m }
      return String(v)
    })
    return ok ? out : null
  }

  // Returns a string (or {title, body}) — "" when nothing fits.
  function pick(p, vars) {
    var opts = node(p)
    if (!opts || !opts.length) return ""
    var idx = []
    for (var i = 0; i < opts.length; i++) idx.push(i)
    for (var j = idx.length - 1; j > 0; j--) { var r = Math.floor(Math.random() * (j + 1)); var t = idx[j]; idx[j] = idx[r]; idx[r] = t }
    var last = root.lastPick[p]
    // (a variant from another catalog, after a language switch, may not exist here: indexOf -1 would drop one)
    if (idx.length > 1 && last !== undefined && idx.indexOf(last) >= 0) { idx.splice(idx.indexOf(last), 1); idx.push(last) }
    for (var k = 0; k < idx.length; k++) {
      var o = opts[idx[k]]
      var txt = (typeof o === "object" && o !== null) ? (o.text !== undefined ? o.text : (o.title !== undefined ? null : "")) : o
      if (txt === null) {
        var tt = fill(o.title, vars), bb = fill(o.body || "", vars)
        if (tt !== null && bb !== null) { root.lastPick[p] = idx[k]; return { title: tt, body: bb } }
        continue
      }
      var f = fill(txt, vars)
      if (f !== null) { root.lastPick[p] = idx[k]; return f }
    }
    return ""
  }
  // The raw array (for timed sequences like panic.wait).
  function list(p) { var n = node(p); return n && n.length ? n : [] }
}
