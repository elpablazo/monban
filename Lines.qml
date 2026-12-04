import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons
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
  // dates and day names in the interface language, not the system's: the shell's own format locale
  // for it (ar-AE, pt-PT…), not Qt's default region for the bare code (ar_EG, pt_BR)
  readonly property string formatLocale: {
    var f = String(Commons.I18n.formatLocale || "")
    return f !== "" && f.split("-")[0] === root.code.split("-")[0] ? f : root.code
  }
  readonly property var locale: Qt.locale(root.formatLocale.replace("-", "_"))
  // every time and count Monban prints is in ASCII digits ("23:20", "21 nights"): a date written next
  // to them must be too, not "الخميس ٠٣ · 23:20" or "پنجشنبه ۰۳" beside "23:20"
  function ascii(s) {
    return String(s).replace(/[\u0660-\u0669\u06F0-\u06F9\u0966-\u096F\u09E6-\u09EF]/g, function(c) {
      var k = c.charCodeAt(0)
      return String(k - (k >= 0x09E6 ? 0x09E6 : k >= 0x0966 ? 0x0966 : k >= 0x06F0 ? 0x06F0 : 0x0660))
    })
  }
  function date(d, fmt) { return root.ascii(d.toLocaleDateString(root.locale, fmt)) }
  // a number with a fraction, with the interface language's decimal mark ("7,5" in German and French)
  // and ASCII digits, like every other number Monban prints; the shell's mark only when the shell
  // speaks this catalog's language (an English fallback keeps "7.5")
  function decimal(x) {
    var mark = String(Commons.I18n.language || "").split("-")[0] === root.code.split("-")[0] ? String(Commons.I18n.decimal || ".") : "."
    return root.ascii(String(x).replace(".", mark))
  }
  function dateTime(d, fmt) { return root.ascii(d.toLocaleString(root.locale, fmt)) }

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
  // Right-to-left interface languages. Qt takes a line's direction from its first strong letter,
  // and many lines start with a kanji (門 閂 問…), a key name (N, P, Esc, Tab) or a number:
  // an Arabic or Hebrew sentence behind one is laid out left to right and its words, numbers and
  // final stop land out of order. An RLM in front keeps the line right to left.
  readonly property bool rtl: ["ar", "fa", "he", "ur"].indexOf(root.code) >= 0
  // a mark (門 …) in front of a line: in RTL the mark opens the line on the right, and the RLM after it
  // keeps a number that starts the line ("10 دقيقة") with the text, not glued to the kanji
  function lead(mark, s) { return root.rtl ? "\u200F" + mark + "\u200F" + String(s) : mark + String(s) }
  function hasKey(key) { return typeof root.ui[key] === "string" && root.ui[key] !== "" || typeof root.uiEn[key] === "string" && root.uiEn[key] !== "" }
  // interface string; {name} holes filled from vars (left as-is when missing)
  function t(key, vars) {
    var s = root.ui[key]
    if (typeof s !== "string" || s === "") s = root.uiEn[key]
    if (typeof s !== "string" || s === "") return key
    return (root.rtl ? "\u200F" : "") + root.ascii(s).replace(/\{([a-zA-Z_]+)\}/g, function(m, k) { return vars && vars[k] !== undefined && vars[k] !== null ? String(vars[k]) : m })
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

  // A line whose words follow a count ({"count": "streak", "one": "…{streak} night…", "other": "…nights…"}):
  // the form this language uses for that number (CLDR categories, like tn). code: another catalog's
  // rules, for a line taken from it (the English twin of the surrender sentence: "21 nights", not "21 night")
  function forCount(text, vars, code) {
    if (typeof text !== "object" || text === null || text.count === undefined) return text
    var n = Number(vars ? vars[text.count] : NaN)
    if (!isFinite(n)) return null
    var f = text[Plural.category(code || root.code, Math.round(n))]
    return typeof f === "string" ? f : (typeof text.other === "string" ? text.other : null)
  }
  function fill(text, vars, code) {
    text = root.forCount(text, vars, code)
    if (text === null || text === undefined) return null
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
      var txt = (typeof o === "object" && o !== null && o.count === undefined) ? (o.text !== undefined ? o.text : (o.title !== undefined ? null : "")) : o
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
