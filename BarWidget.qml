import QtQuick
import Quickshell
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import QtQuick.Controls
import Quickshell.Io
import qs.Ui as Kit

// The door in the bar. Its state is read by what is INSIDE 門
// (dev/ascii). By day there is no glyph: Monban doesn't
// exist yet.
//   門 watching · 閃 last ten · 閂 locked · 間 borrowed time · 破 broken door
//   悶 panic wait · 闇 03:00–04:59 with the session open
Panel {
  id: root
  moduleName: "elpablazo.monban"
  ipcTarget: "elpablazo.monban"
  manageIpc: false

  MonbanState { id: st }
  Lines { id: lines }

  readonly property color vermilion: "#D0331F"      // big numbers and the bar glyph
  readonly property color vermilionText: "#E0533F"  // small red text: ≥4.5:1 on a dark panel
  readonly property color gold: "#c9a24a"
  readonly property string phase: st.phase
  readonly property int secs: Number(st.d.secsToCutoff || 0)
  readonly property bool panicking: st.alive && st.phase === "cerrado" && st.d.panicWaitLeft !== null && st.d.panicWaitLeft !== undefined
  readonly property bool small: { st.nowSec; var h = new Date().getHours(); return h >= 3 && h < 5 }
  property bool blinkOn: true
  // the last minute blinks in the bar (not with reduced motion)
  readonly property bool calm: st.d.reduceMotion === true || Style.reduceMotion === true
  Timer { interval: 500; repeat: true; running: root.phase === "ultimos" && root.secs <= 60 && !root.calm; onTriggered: root.blinkOn = !root.blinkOn }
  onCalmChanged: if (calm) blinkOn = true

  // [glyph, label, color-or-null]
  readonly property var look: {
    if (!st.alive) return ["門", "·", null]
    if (panicking) return ["悶", st.fmt(st.d.panicWaitLeft), vermilion]
    switch (phase) {
      case "aviso": return ["門", "", null]
      case "gris": return ["門", String(Math.ceil(secs / 60)), null]
      case "ultimos": return ["閃", st.fmt(secs), vermilion]
      case "cerrado": return ["閂", "", null]
      case "tregua":
        if (st.d.treguaKind === "panic") return [small ? "闇" : "破", "", small ? null : vermilion]
        return st.d.treguaLeft <= 600 ? ["閃", st.fmt(st.d.treguaLeft), vermilion] : ["間", st.fmt(st.d.treguaLeft), gold]
    }
    return ["門", "", null]
  }

  // CJK glyphs are wider than an icon slot: the same gap on both sides, so the
  // widget's center is the glyph's center and the bar's open-panel mark sits under it
  readonly property real gap: Style.space(5)
  implicitWidth: root.gap + countLabel.width + button.implicitWidth + root.gap
  implicitHeight: button.implicitHeight

  IpcHandler {
    target: root.ipcTarget
    function open(): void { root.open() }
    function close(): void { root.close() }
    function toggle(): void { root.clickMain() }
  }
  // not running yet: the click starts the first-run questions instead
  function clickMain() {
    if ((!st.alive || st.d.setup === false) && !root.opened) { Quickshell.execDetached(["omarchy-shell", "monban", "onboard"]); return }
    root.toggle()
  }

  function hm(isoStr) { return isoStr ? String(isoStr).substr(11, 5) : "—" }
  // a label as long as the column (German, Russian, Polish…) still gets a gap before its value
  // columns in the monospace tooltip: a CJK or Hangul letter takes two cells, not one
  function cells(s) { var n = 0; s = String(s); for (var i = 0; i < s.length; i++) n += /[\u1100-\u115F\u2E80-\u303E\u3041-\u33FF\u3400-\u4DBF\u4E00-\u9FFF\uA960-\uA97F\uAC00-\uD7A3\uF900-\uFAFF\uFE30-\uFE4F\uFF00-\uFF60\uFFE0-\uFFE6]/.test(s[i]) ? 2 : 1; return n }
  function pad(s, n) { s = String(s) + "  "; var c = root.cells(s); while (c < n) { s += " "; c++ } return s }

  // installed but silent (crashed, stopped) is not the same as never installed
  readonly property string unitPath: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/systemd/user/monban.service"
  property bool unitExists: false
  FileView { id: unitFile; path: root.unitPath; blockLoading: true; printErrors: false
    onLoaded: root.unitExists = unitFile.text() !== ""; onLoadFailed: root.unitExists = false }
  Timer { interval: 30000; repeat: true; running: !st.alive; triggeredOnStart: true; onTriggered: unitFile.reload() }

  function tooltip() {
    if (!st.alive) return lines.lead("門·  ", lines.t(root.unitExists ? "bar.notResponding" : "bar.notInstalled"))
    var d = st.d, L = []
    var rem = st.fmt(Math.max(0, secs))
    var head = {
      aviso: lines.lead("門  ", lines.t("bar.tip.aviso", { rem: rem })), gris: lines.lead("門  ", lines.t("bar.tip.gris", { rem: rem })), ultimos: "閃  " + rem,
      cerrado: lines.lead("閂  ", lines.t("bar.tip.cerrado", { wake: d.wakeHM })),
      tregua: (d.treguaKind === "panic" ? lines.lead("破  ", lines.t("bar.tip.broken")) : lines.lead("間  ", lines.t("bar.tip.tregua", { left: st.fmt(d.treguaLeft) })))
    }[phase] || lines.lead("門  ", lines.t("bar.tip.idle", { cutoff: d.cutoffHM }))
    if (panicking) head = lines.lead("悶  ", lines.t("bar.tip.panicking", { left: st.fmt(d.panicWaitLeft) }))
    L.push(head)
    L.push("────────────────────────────────────────────")
    var meta = d.mode === "transicion" && d.offsetMin > 0 ? "   " + lines.t("bar.tip.goal", { goal: d.goalCutoffHM }) : ""
    if (d.debtMin) meta = "   " + lines.t("bar.tip.debt", { debt: root.mins(d.debtMin) })
    L.push(pad(lines.t("bar.tip.today"), 16) + d.cutoffHM + meta)
    L.push(pad(lines.t("bar.tip.streak"), 16) + lines.tn("bar.tip.streakValue", d.streak, { n: d.streak, best: d.bestStreak || d.streak }))
    L.push(pad(lines.t("bar.tip.week"), 16) + lines.t("bar.tip.weekValue", { used: d.budgetUsed, total: d.budget }))
    var ln = d.lastNight
    if (ln) {
      var s = ln.deserter ? lines.t("bar.tip.ln.deserter") : ln.panic ? lines.t("bar.tip.ln.panic") : ln.complied === null || ln.complied === undefined ? lines.t("bar.tip.ln.none")
              : ln.complied ? lines.t("bar.tip.ln.ok") : lines.t("bar.tip.ln.late", { min: ln.lateMin })
      L.push(pad(lines.t("bar.tip.lastNight"), 16) + s)
    }
    if (d.week && d.week.length) {
      var marks = { ok: "▪", ext: "▫", red: "✕", none: " ", today: "·" }
      L.push(pad("", 16) + d.week.map(function(m) { return marks[m] || " " }).join(" "))
    }
    // the bar centers every line of its tooltip: the rows of this table must be one width,
    // or each is centered on its own and the columns drift apart
    var w = 0
    for (var r = 2; r < L.length; r++) w = Math.max(w, root.cells(L[r]))
    // (figure spaces: trailing plain spaces are dropped from a centered line's width)
    for (var r2 = 2; r2 < L.length; r2++) { var c = root.cells(L[r2]); while (c < w) { L[r2] += "\u2007"; c++ } }
    if (d.setup === false) L.push(lines.t("bar.tip.notSetup"))
    L.push("────────────────────────────────────────────")
    var flavor = root.flavorText
    if (flavor) L.push(flavor)
    return L.join("\n")
  }

  // one line of flavor, chosen once and kept (not re-rolled every second)
  property string flavorText: ""
  function computeFlavor() {
    var d = st.d, ln = d.lastNight
    var f = ""
    // a surrender and being late are different nights; the weekend line only with an extra, on the night's weekday
    // a surrender tonight counts as red already (the streak is gone): never "you complied last night"
    if ((ln && ln.complied === false && (ln.panic || ln.deserter)) || d.panicUsed === true) f = lines.pick("tooltip.flavor.after_red", { streak: d.streak })
    else if (ln && ln.complied === false) f = lines.pick("tooltip.flavor.after_late", { late: root.mins(ln.lateMin || 0) }) || lines.pick("tooltip.flavor.after_unknown", {})
    else if (d.debtMin) f = lines.pick("tooltip.flavor.debt_today", { debt: d.debtMin })
    else if (d.weekend && Number((d.settings || {}).finde || 0) > 0)
      f = lines.pick("tooltip.flavor.weekend", { weekday: d.night ? lines.date(new Date(d.night + "T12:00:00"), "dddd") : "", extra: root.dur(Number(d.settings.finde)) })
    else if (ln && ln.complied) f = lines.pick("tooltip.flavor.after_compliant", { streak: d.streak > 0 ? d.streak : "" })   // "0 in a row" is dropped
    else if (ln) f = lines.pick("tooltip.flavor.after_unknown", {})
    flavorText = f
  }
  // both files of the new language: the line (lines.json) and its units (ui.json, "47 min") load apart
  Connections { target: lines; function onDataChanged() { root.computeFlavor() } function onUiChanged() { root.computeFlavor() } }
  Connections { target: st; function onAliveChanged() { if (st.alive) root.computeFlavor() } }
  onPhaseChanged: root.computeFlavor()
  Timer { interval: 600000; repeat: true; running: true; triggeredOnStart: true; onTriggered: root.computeFlavor() }

  // the countdown, drawn by us (the button's own label doesn't reserve its width)
  Text {
    id: countLabel
    anchors.left: parent.left; anchors.leftMargin: root.gap
    anchors.verticalCenter: parent.verticalCenter
    width: text !== "" ? implicitWidth + Style.space(4) : 0
    textFormat: Text.PlainText
    text: root.look[1]
    // the last minute blinks without changing width (neighbours must not jump)
    opacity: root.phase === "ultimos" && root.secs <= 60 && !root.blinkOn ? 0 : 1
    font.family: root.bar && root.bar.fontFamily ? root.bar.fontFamily : Style.font.family
    font.pixelSize: Style.font.body
    // same colour as the glyph (the bar's own foreground follows its background)
    color: root.look[2] !== null ? root.look[2] : (root.bar ? root.bar.barForeground : Commons.Color.foreground)
    MouseArea { anchors.fill: parent; onClicked: root.clickMain() }
  }

  BarIconButton {
    id: button
    anchors.top: parent.top; anchors.bottom: parent.bottom
    anchors.right: parent.right; anchors.rightMargin: root.gap
    width: implicitWidth
    bar: root.bar
    // The kit centers glyphs from font metrics that are off for CJK (門 lands ~7 px right
    // of the slot's center, and the open-panel mark under the slot looks crooked). The
    // button keeps the slot, the click and the mark; the glyph is drawn centered by us.
    text: root.look[0]
    foreground: "transparent"; activeColor: "transparent"
    labelText: ""
    // reserve real room for the countdown so it never overlaps the neighbour
    slotSize: Style.bar.statusSlot
    active: root.look[2] !== null
    dimmed: st.alive && root.phase === "dia" && !root.panicking
    tooltipText: root.opened ? "" : root.tooltip()
    // the bar keeps a copy of the text it shows: show it again (at most every 5 s, to avoid flicker)
    property real tipShownAt: 0
    onTooltipTextChanged: {
      if (!root.bar || !button.tooltipHovered || tooltipText === "" || Date.now() - tipShownAt < 5000) return
      tipShownAt = Date.now()
      root.bar.showTooltip(button, tooltipText)
    }
    // every way in goes through clickMain: not running yet → the first-run questions
    onPressed: function(b) { root.clickMain() }
    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: root.look[0]
      font.family: "Noto Sans CJK JP"      // noto-fonts-cjk ships with Omarchy
      font.pixelSize: Math.round(Style.bar.iconSize * 1.12)
      color: root.look[2] !== null ? root.look[2] : (root.bar ? root.bar.barForeground : Commons.Color.foreground)
      scale: button.pressScale
      renderType: Text.NativeRendering
    }
  }

  // ------------------------------------------------------------ settings panel
  readonly property color pfg: Commons.Color.popups.text
  readonly property color pbg: Commons.Color.popups.background
  // secondary text, opaque and readable: 70% of the way from the card to the text
  readonly property color pmuted: Qt.rgba(pbg.r * 0.3 + pfg.r * 0.7, pbg.g * 0.3 + pfg.g * 0.7, pbg.b * 0.3 + pfg.b * 0.7, 1)
  readonly property real noteSize: Style.font.body * 0.95
  readonly property var cfg: st.d.settings || ({})
  readonly property bool editable: st.alive && st.d.canEdit === true

  // minutes on a night axis (noon = 0) so 23:00 < 01:00
  function night(hhmm) { if (!hhmm) return 0; var p = String(hhmm).split(":"); return (Number(p[0]) * 60 + Number(p[1]) + 720) % 1440 }
  function addMin(hhmm, delta) {
    if (!hhmm) return "00:00"
    var p = String(hhmm).split(":"), m = (Number(p[0]) * 60 + Number(p[1]) + delta + 1440) % 1440
    var h = Math.floor(m / 60), mm = m % 60
    return (h < 10 ? "0" : "") + h + ":" + (mm < 10 ? "0" : "") + mm
  }
  function set(name, value) { st.cmd(["set", name, String(value)]) }
  // a queued (tomorrow) value is where the next step starts: "+" then "−" undoes, "+" "+" adds up
  function pendingOf(name, cur) { var P = st.d.pending || []; for (var i = P.length - 1; i >= 0; i--) if (P[i].name === name) return P[i].value; return cur }
  // the daemon's own limits (TIME_RANGES, LIMITS, at least 7 h of sleep): a button never sends a refused value
  function clockMin(v) { var p = String(v).split(":"); return Number(p[0]) * 60 + Number(p[1]) }
  function inClock(v, a, b) { var m = clockMin(v), A = clockMin(a), B = clockMin(b); return A <= B ? (m >= A && m <= B) : (m >= A || m <= B) }
  // on a 15:00-based day bedtime comes before wake: no wrap, so "wake before bed" is never 23 h
  function dayMin(v) { return (root.clockMin(v) - 900 + 1440) % 1440 }
  // minutes in bed on a weeknight and on a Friday/Saturday, as it will be tomorrow (queued values
  // count, like in the daemon), with one change applied
  function sleepWins(ch) {
    var c = { dormir: root.pendingOf("dormir", root.cfg.dormir || "00:00"), despertar: root.pendingOf("despertar", root.cfg.despertar || "08:00"),
              finde: Number(root.pendingOf("fin_de_semana_extra_min", root.cfg.finde || 0)),
              findeW: Number(root.pendingOf("fin_de_semana_despertar_extra_min", root.cfg.findeDespertar || 0)) }
    for (var k in ch) c[k] = ch[k]
    var bed = root.dayMin(c.dormir), wake = root.dayMin(c.despertar)
    return [wake - bed, Math.min(wake + c.findeW, root.dayMin("14:30")) - (bed + c.finde)]
  }
  // at least 7 h, weekends too; a contract already under it may still move toward it
  function sleepFine(ch) { var n = root.sleepWins(ch), o = root.sleepWins({}); for (var i = 0; i < 2; i++) if (n[i] < 420 && n[i] < o[i]) return false; return true }
  function okDormir(v) { return root.inClock(v, "20:00", "04:00") && root.sleepFine({ dormir: v }) }
  function okDespertar(v) { return root.inClock(v, "03:00", "14:00") && root.sleepFine({ despertar: v }) }
  function mins(n) { return lines.tn("unit.min", n, { n: n }) }
  // (where the units are words, "1 ώρα 30 λεπ.": the hour's form, and a minute word that needs none)
  function dur(min) { min = Math.max(0, Math.round(min)); var h = Math.floor(min / 60), m = min % 60; return h ? (m ? lines.tn("unit.hmin", h, { h: h, m: m }) : lines.tn("unit.h", h, { h: h })) : root.mins(m) }
  readonly property var labels: ({
    dormir: lines.t("bar.set.dormir"), despertar: lines.t("bar.set.despertar"), relajacion_min: lines.t("bar.set.relajacion"),
    fin_de_semana_extra_min: lines.t("bar.set.finde"), paso_min: lines.t("bar.set.paso")
  })
  function fmtVal(name, v) { return (name === "dormir" || name === "despertar") ? v : root.mins(v) }

  // where the keyboard cursor is: the kit's own highlight is too faint on some themes
  component FocusRing: Rectangle {
    property bool on: false
    anchors.fill: parent; anchors.margins: -Style.space(3)
    z: 10
    visible: on
    color: "transparent"
    radius: Style.cornerRadius + Style.space(3)
    border.width: Math.max(2, Math.round(Style.space(2)))
    border.color: root.gold
  }
  component PlainText: Text { textFormat: Text.PlainText; font.family: Style.font.family; font.pixelSize: Style.font.body; color: root.pfg }
  // a panel button: themed, named for screen readers, and lit when the
  // keyboard cursor is on it
  component PButton: Kit.Button {
    id: pb
    foreground: root.pfg; bordered: true
    hasCursor: root.cursor === pb
    // the kit has no disabled look: a button that can't be pressed must not look pressable
    opacity: enabled ? 1 : 0.38
    Accessible.role: Accessible.Button
    Accessible.name: pb.text
    Accessible.onPressAction: if (pb.enabled) pb.clicked()
    FocusRing { on: pb.hasCursor }
  }

  // one setting per row: name (and which side waits a day) on the left, a fixed
  // [−] value [+] block on the right so every value sits in the same column.
  // At night nothing changes: the buttons go away and the values stay put.
  component Stepper: Item {
    id: stp
    property string name: ""
    property string label: ""
    property string shown: ""
    property var minusFn: null
    property var plusFn: null
    property string slowSide: ""   // "minus" | "plus" | "both": the side(s) that wait a day
    property alias minusButton: minusB
    property alias plusButton: plusB
    readonly property real btnW: Style.space(40)
    readonly property real valW: Style.space(92)
    width: parent ? parent.width : 0
    height: Math.max(names.implicitHeight, cluster.height)
    Column {
      id: names
      anchors.left: parent.left; anchors.right: cluster.left; anchors.rightMargin: Style.space(12)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(2)
      PlainText { width: parent.width; wrapMode: Text.WordWrap; text: stp.label }
      PlainText {
        visible: root.editable && stp.slowSide !== ""
        width: parent.width; wrapMode: Text.WordWrap
        text: (stp.slowSide === "both" ? "− +" : stp.slowSide === "minus" ? "−" : "+") + "  " + lines.t("bar.tomorrow")
        color: root.pmuted; font.pixelSize: root.noteSize * 0.92
      }
    }
    Item {
      id: cluster
      anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
      // by night only the value is left: give the name the room the buttons had
      width: root.editable ? stp.btnW * 2 + stp.valW : stp.valW; height: minusB.implicitHeight
      PButton {
        id: minusB
        x: 0; width: stp.btnW
        visible: root.editable
        text: "−"
        readonly property bool slow: stp.slowSide === "minus" || stp.slowSide === "both"
        Accessible.name: stp.label + ": −" + (slow ? "  " + lines.t("bar.tomorrow") : "")
        enabled: root.editable && stp.minusFn !== null; onClicked: stp.minusFn()
      }
      PlainText {
        x: root.editable ? stp.btnW : 0; width: stp.valW; anchors.verticalCenter: parent.verticalCenter
        horizontalAlignment: Text.AlignHCenter
        text: stp.shown; font.pixelSize: Style.font.body * 1.2
      }
      PButton {
        id: plusB
        x: stp.btnW + stp.valW; width: stp.btnW
        visible: root.editable
        text: "+"
        readonly property bool slow: stp.slowSide === "plus" || stp.slowSide === "both"
        Accessible.name: stp.label + ": +" + (slow ? "  " + lines.t("bar.tomorrow") : "")
        enabled: root.editable && stp.plusFn !== null; onClicked: stp.plusFn()
      }
    }
  }

  // ------------------------------------------------------------ keyboard
  // The panel has its own cursor (the kit's hasCursor ring): Tab/Shift+Tab or
  // the arrows walk every control in order, Enter/Space presses it (or starts
  // typing in a field), Esc closes. Fields hand the keys back with Esc or Tab.
  property Item cursor: null
  function focusList() {
    var L = [negBtn, earlierBtn,
             stDormir.minusButton, stDormir.plusButton, stDespertar.minusButton, stDespertar.plusButton,
             stRelax.minusButton, stRelax.plusButton, stFinde.minusButton, stFinde.plusButton,
             stPaso.minusButton, stPaso.plusButton]
    for (var i = 0; i < pendingRep.count; i++) { var it = pendingRep.itemAt(i); if (it) L.push(it.cancelButton) }
    L = L.concat([judgeAgent, judgeOr, judgeNone, testBtn, keyField, keySave, titlesToggle,
                  nameField, nameSave, motionToggle, demoBtn, uninstallBtn])
    return L.filter(function(x) { return x && x.visible && x.enabled })
  }
  function moveCursor(dir) {
    var L = root.focusList()
    if (!L.length) { root.cursor = null; return }
    var i = L.indexOf(root.cursor)
    if (i < 0) i = dir > 0 ? 0 : L.length - 1
    else i = (i + dir + L.length) % L.length
    root.cursor = L[i]
    root.showCursor()
  }
  function activateCursor() {
    var c = root.cursor
    if (!c || !c.visible || !c.enabled) return
    if (c === keyField || c === nameField) { c.forceActiveFocus(); return }
    c.clicked()
  }
  // leave a text field by keyboard: the cursor stays there, or moves on with Tab
  function leaveField(dir) { keys.forceActiveFocus(); if (dir) root.moveCursor(dir) }
  // keep the cursor in view inside the scrolling column
  function showCursor() {
    var c = root.cursor, f = scroll.contentItem
    if (!c || !f || f.contentY === undefined) return
    var p = c.mapToItem(col, 0, 0), pad = Style.space(12)
    var maxY = Math.max(0, col.height - f.height)
    if (p.y - pad < f.contentY) f.contentY = Math.max(0, p.y - pad)
    else if (p.y + c.height + pad > f.contentY + f.height) f.contentY = Math.min(maxY, p.y + c.height + pad - f.height)
  }

  // ------------------------------------------------------------ the judge
  readonly property string judge: String(st.d.judge || "ninguno")
  // "auto" (the default) means "whatever is available": show and select what it resolved to
  readonly property string judgeSetting: st.d.judgeSetting && st.d.judgeSetting !== "auto" ? String(st.d.judgeSetting) : root.judge
  readonly property var judgeStatus: st.d.judgeStatus || null
  readonly property bool judgeTesting: !!(root.judgeStatus && root.judgeStatus.testing)
  readonly property bool agentAvailable: String(st.d.agentName || "") === "claude"
  function judgeLabel(j) {
    if (j === "agente") return lines.t("bar.judge.agent", { agent: st.d.agentName || "claude" })
    if (j === "openrouter") return lines.t("bar.judge.openrouter")
    return lines.t("bar.judge.none")
  }
  function judgeStatusText() {
    var js = root.judgeStatus
    if (root.judge === "ninguno") return lines.t("bar.judge.noneNote")
    if (!js) return lines.t("bar.judge.untested")
    if (js.testing) return lines.t("bar.judge.testing")
    if (js.ok) return "✓  " + lines.t("bar.judge.ok")
    return "✕  " + lines.t("bar.judge.failed", { error: js.error || "?" })
  }
  function setJudge(j) {
    st.cmd(["judge", j])
    // testing OpenRouter before a key exists only shows a file-not-found error
    if (j === "agente" || (j === "openrouter" && st.d.openrouterKey === true)) judgeTestT.restart()
  }
  // the two commands travel as separate processes: let the switch land first
  Timer { id: judgeTestT; interval: 800; onTriggered: st.cmd(["judge-test"]) }

  property string keyMsg: ""
  Process {
    id: setKey
    onExited: function(code) {
      // the key exists now (the state saying otherwise is a second old): switch and test
      if (code === 0) { root.keyMsg = lines.t("bar.key.saved"); keyField.text = ""; st.cmd(["judge", "openrouter"]); judgeTestT.restart() }
      else root.keyMsg = lines.t("bar.key.failed")
    }
  }
  function saveKey() {
    if (setKey.running) return
    var k = keyField.text.trim()
    if (k.length < 20) { root.keyMsg = lines.t("ob.ai.needKey"); return }
    // the key travels in the environment, never on a command line
    setKey.environment = ({ "MONBAN_OPENROUTER_KEY": k })
    setKey.command = [st.share + "/bin/monban-setkey"]
    root.keyMsg = lines.t("bar.key.saving")
    setKey.running = true
    keys.forceActiveFocus()
  }

  property string nameMsg: ""
  // the guard keeps only letters, digits, marks and " ._-'": show what it really saved
  // (as soon as the guard has written it: its next state can take a couple of seconds, not a fixed 1.5)
  property string nameBefore: ""
  property int nameTries: 0
  Timer { id: nameEcho; interval: 400; repeat: true
    onTriggered: {
      root.nameTries++
      var now = st.d.name || ""
      if (now === root.nameBefore && root.nameTries < 15) return
      stop()
      if (!nameField.activeFocus) nameField.text = now
    } }
  // an empty field forgets the name (the daemon takes a bare ["name"])
  function saveName() {
    if (!st.alive) return
    var n = nameField.text.trim()
    root.nameBefore = st.d.name || ""
    root.nameTries = 0
    st.cmd(["name"].concat(n === "" ? [] : n.split(/\s+/)))
    root.nameMsg = lines.t("bar.name.saved")
    nameEcho.restart()
    keys.forceActiveFocus()
  }
  onOpenedChanged: if (opened) { root.keyMsg = ""; root.nameMsg = ""; root.uninstallMsg = ""; root.uninstallArmed = false; root.cursor = null; nameField.text = st.d.name || "" }

  // ------------------------------------------------------------ uninstall (by day)
  // the same rule bin/monban-uninstall applies: the guard says edits are allowed, and no demo is running
  // after 08:00 with the gate still down (a weekend wake, a late wake): "come back at 08:00" would be false
  readonly property bool closedByDay: { st.nowSec; var h = new Date().getHours(); return h >= 8 && h < 20 && (root.phase === "cerrado" || root.phase === "tregua") }
  // a silent guard is no proof of daytime (its folder can be swapped for a file at 1 a.m.): the clock decides
  readonly property bool canLeave: {
    if (st.alive) return st.d.canEdit === true && st.d.demo !== true
    st.nowSec; var h = new Date().getHours(); return h >= 8 && h < 20
  }
  property bool uninstallArmed: false
  property string uninstallMsg: ""
  property bool uninstallOk: false
  // gone on purpose: the full-screen first-run must not come back by itself
  readonly property string seenPath: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/monban/onboarding-seen"
  Timer { id: disarm; interval: 8000; onTriggered: root.uninstallArmed = false }
  Process {
    id: uninstaller
    stderr: StdioCollector { id: uninstallErr }
    onExited: function(code) {
      root.uninstallArmed = false
      root.uninstallOk = code === 0
      if (code === 0) {
        root.uninstallMsg = lines.t("bar.uninstall.done")
        Quickshell.execDetached(["sh", "-c", "mkdir -p \"$(dirname \"$1\")\" && echo 1 > \"$1\"", "sh", root.seenPath])
      }
      else if (!root.canLeave || /day|día/i.test(String(uninstallErr.text || ""))) root.uninstallMsg = lines.t("bar.uninstall.night")
      else root.uninstallMsg = lines.t("bar.uninstall.failed")
    }
  }
  function uninstallClick() {
    if (!root.canLeave || uninstaller.running) return
    if (!root.uninstallArmed) { root.uninstallArmed = true; root.uninstallMsg = ""; disarm.restart(); return }
    disarm.stop()
    root.uninstallOk = false
    root.uninstallMsg = lines.t("bar.uninstall.busy")
    uninstaller.command = [st.share + "/bin/monban-uninstall"]
    uninstaller.running = true
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keys
    contentWidth: panel.fittedContentWidth(Style.space(460))
    contentHeight: panel.fittedContentHeight(col.implicitHeight, Style.space(760))

    PanelKeyCatcher {
      id: keys
      anchors.fill: parent
      // the text fields need their keys (Esc or Tab hands them back)
      blocked: keyField.activeFocus || nameField.activeFocus
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.moveCursor(direction) }
      onMoveRequested: function(dx, dy) { root.moveCursor(dy !== 0 ? dy : dx) }
      onActivateRequested: root.activateCursor()

      ScrollView {
        id: scroll
        anchors.fill: parent
        clip: true
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        // more below must be visible without scrolling first: a thin themed bar, always shown when it overflows
        readonly property bool overflows: col.height > scroll.availableHeight + 1
        ScrollBar.vertical: ScrollBar {
          parent: scroll
          x: scroll.width - width; y: scroll.topPadding
          height: scroll.availableHeight
          policy: scroll.overflows ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
          contentItem: Rectangle { implicitWidth: Style.space(4); radius: width / 2; color: root.pmuted }
          background: Rectangle { implicitWidth: Style.space(4); radius: width / 2; color: Qt.rgba(root.pfg.r, root.pfg.g, root.pfg.b, 0.12) }
        }

        Column {
          id: col
          width: scroll.availableWidth - (scroll.overflows ? Style.space(16) : 0)
          spacing: Style.space(14)

          // ---- the guard isn't answering: say so, show nothing made up
          PlainText {
            visible: !st.alive
            width: parent.width; wrapMode: Text.WordWrap
            text: lines.lead("門·  ", lines.t(root.unitExists ? "bar.notResponding" : "bar.notInstalled"))
            color: root.vermilionText
          }
          Column {
            visible: st.alive
            width: parent.width
            spacing: Style.space(14)

          // ---- tonight, big
          PlainText { width: parent.width; wrapMode: Text.WordWrap; text: lines.lead("門番  ", lines.t("bar.tonight")); color: root.pmuted; font.letterSpacing: 2 }
          PlainText { text: st.d.cutoffHM || "—"; font.pixelSize: Style.font.displayLarge * 1.6; color: root.vermilion }
          PlainText {
            width: parent.width; wrapMode: Text.WordWrap
            text: lines.t("bar.asleepBy", { sleep: root.addMin(st.d.cutoffHM, root.cfg.relajacion || 0), wake: st.d.wakeHM || "—" })
            color: root.pmuted
          }

          // ---- the road: where you started → tonight → goal (all lock times)
          Column {
            width: parent.width
            spacing: Style.space(6)
            // in minutes from the goal: weekend extras and tonight's debt don't move the road
            readonly property int minsLeft: Math.max(0, Number(st.d.offsetMin || 0))
            readonly property int minsTotal: Math.max(minsLeft, Number(st.d.baselineOffsetMin || 0))
            readonly property real frac: minsTotal <= 0 ? 1 : Math.max(0, Math.min(1, (minsTotal - minsLeft) / minsTotal))
            Item {
              width: parent.width; height: Style.space(18)
              Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 2; color: root.pmuted }
              Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width * parent.parent.frac; height: 4; color: root.pfg }
              Rectangle { x: parent.width * parent.parent.frac - width / 2; anchors.verticalCenter: parent.verticalCenter; width: Style.space(14); height: width; radius: width / 2; color: root.vermilion }
            }
            // three labels in thirds: long translations shrink, never overlap
            Item {
              width: parent.width; height: roadStart.height
              // the bar above runs left to right in every language: in RTL its labels must not mirror
              // (explicit x stays, the alignments would flip and bunch all three in the middle)
              LayoutMirroring.enabled: false; LayoutMirroring.childrenInherit: true
              PlainText { id: roadStart; width: parent.width / 3; horizontalAlignment: Text.AlignLeft; fontSizeMode: Text.HorizontalFit; minimumPixelSize: Style.font.body * 0.7
                text: lines.t("bar.road.start", { time: st.d.baselineCutoff || "—" }); color: root.pmuted; font.pixelSize: root.noteSize }
              PlainText { x: parent.width / 3; width: parent.width / 3; horizontalAlignment: Text.AlignHCenter; fontSizeMode: Text.HorizontalFit; minimumPixelSize: Style.font.body * 0.7
                text: lines.t("bar.road.today", { time: st.d.cutoffHM || "—" }); color: root.vermilionText; font.pixelSize: root.noteSize }
              PlainText { x: parent.width * 2 / 3; width: parent.width / 3; horizontalAlignment: Text.AlignRight; fontSizeMode: Text.HorizontalFit; minimumPixelSize: Style.font.body * 0.7
                text: lines.t("bar.road.goal", { time: st.d.goalCutoffHM || "—" }); color: root.pmuted; font.pixelSize: root.noteSize }
            }
            PlainText {
              width: parent.width; wrapMode: Text.WordWrap
              text: parent.minsLeft <= 0 ? lines.t("bar.road.reached") :
                    lines.t("bar.road.left", { left: root.dur(parent.minsLeft), step: root.cfg.paso || 20 })
              color: root.pmuted; font.pixelSize: root.noteSize
            }
          }

          PButton {
            id: negBtn
            text: lines.lead("問  ", lines.t("bar.negotiate"))
            enabled: st.alive
            onClicked: { root.close(); Quickshell.execDetached(["omarchy-shell", "monban", "negotiate"]) }
          }
          PButton {
            id: earlierBtn
            // it moves the plan itself (tonight and every night after): nothing to move once at the goal
            text: lines.hasKey("bar.earlierPlan") ? lines.t("bar.earlierPlan") : lines.t("bar.earlier15")
            visible: root.editable && Number(st.d.offsetMin || 0) > 0; enabled: visible
            onClicked: root.set("earlier", 15)
          }

          PanelSeparator { width: parent.width; foreground: root.pfg }

          // ---- the rules, then the knobs
          PlainText {
            width: parent.width; wrapMode: Text.WordWrap
            // say WHY nothing can change: the night, or a contract restored from its copy
            text: root.editable ? lines.t("bar.rules.day")
                : st.d.demo === true ? lines.t("demo.badge")
                : st.d.contractRestored === true ? lines.t("bar.rules.restored")
                : root.closedByDay ? lines.t("bar.tip.cerrado", { wake: st.d.wakeHM })
                : lines.t("bar.rules.night")
            color: root.editable ? root.pmuted : root.vermilionText
            font.pixelSize: root.noteSize
          }

          Stepper {
            id: stDormir
            label: root.labels.dormir; shown: root.cfg.dormir || "—"; slowSide: "plus"
            readonly property string base: root.pendingOf("dormir", root.cfg.dormir || "00:00")
            minusFn: root.okDormir(root.addMin(base, -15)) ? function() { root.set("dormir", root.addMin(base, -15)) } : null
            plusFn: root.okDormir(root.addMin(base, 15)) ? function() { root.set("dormir", root.addMin(base, 15)) } : null
          }
          Stepper {
            id: stDespertar
            // any wake change waits a day: earlier opens the gate sooner, later drifts
            label: root.labels.despertar; shown: root.cfg.despertar || "—"; slowSide: "both"
            readonly property string base: root.pendingOf("despertar", root.cfg.despertar || "08:00")
            minusFn: root.okDespertar(root.addMin(base, -15)) ? function() { root.set("despertar", root.addMin(base, -15)) } : null
            plusFn: root.okDespertar(root.addMin(base, 15)) ? function() { root.set("despertar", root.addMin(base, 15)) } : null
          }
          Stepper {
            id: stRelax
            label: root.labels.relajacion_min; shown: root.mins(root.cfg.relajacion || 0); slowSide: "minus"
            readonly property int base: Number(root.pendingOf("relajacion_min", root.cfg.relajacion || 0))
            minusFn: base - 5 >= 0 ? function() { root.set("relajacion_min", base - 5) } : null
            plusFn: base + 5 <= 240 ? function() { root.set("relajacion_min", base + 5) } : null
          }
          Stepper {
            id: stFinde
            label: root.labels.fin_de_semana_extra_min; shown: root.mins(root.cfg.finde || 0); slowSide: "plus"
            readonly property int base: Number(root.pendingOf("fin_de_semana_extra_min", root.cfg.finde || 0))
            minusFn: base - 15 >= 0 ? function() { root.set("fin_de_semana_extra_min", base - 15) } : null
            plusFn: base + 15 <= 360 && root.sleepFine({ finde: base + 15 }) ? function() { root.set("fin_de_semana_extra_min", base + 15) } : null
          }
          Stepper {
            id: stPaso
            label: root.labels.paso_min; shown: root.mins(root.cfg.paso || 0); slowSide: "minus"
            readonly property int base: Number(root.pendingOf("paso_min", root.cfg.paso || 20))
            minusFn: base - 5 >= 5 ? function() { root.set("paso_min", base - 5) } : null
            plusFn: base + 5 <= 90 ? function() { root.set("paso_min", base + 5) } : null
          }

          // ---- waiting loosening requests
          Column {
            width: parent.width
            spacing: Style.space(6)
            visible: (st.d.pending || []).length > 0
            PanelSeparator { width: parent.width; foreground: root.pfg }
            PlainText { width: parent.width; wrapMode: Text.WordWrap; text: lines.t("bar.pending"); color: root.pmuted; font.letterSpacing: 2; font.pixelSize: root.noteSize }
            Repeater {
              id: pendingRep
              model: st.d.pending || []
              Item {
                property alias cancelButton: cancelB
                width: parent.width; height: Math.max(Style.space(36), pendingText.implicitHeight, cancelB.implicitHeight)
                PlainText {
                  id: pendingText
                  anchors.left: parent.left; anchors.right: cancelB.left; anchors.rightMargin: Style.space(10)
                  anchors.verticalCenter: parent.verticalCenter
                  wrapMode: Text.WordWrap
                  text: lines.t("bar.pendingItem", { label: root.labels[modelData.name] || modelData.name, value: root.fmtVal(modelData.name, modelData.value),
                                                     date: lines.date(new Date(modelData.applyOn + "T12:00:00"), Locale.ShortFormat) })
                  font.pixelSize: root.noteSize
                }
                PButton {
                  id: cancelB
                  anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                  text: lines.t("bar.cancel")
                  Accessible.name: lines.t("bar.cancel") + ": " + pendingText.text
                  enabled: st.d.demo !== true          // the demo runs on a copy: a cancel there would come back
                  onClicked: root.set("cancel", modelData.name)
                }
              }
            }
          }

          // ---- the judge: who reads your pleas
          PanelSeparator { width: parent.width; foreground: root.pfg }
          PlainText { width: parent.width; wrapMode: Text.WordWrap; text: lines.t("bar.judge.title"); color: root.pmuted; font.letterSpacing: 2; font.pixelSize: root.noteSize }
          Flow {
            width: parent.width
            spacing: Style.space(8)
            PButton {
              id: judgeAgent
              visible: root.agentAvailable || root.judgeSetting === "agente"
              text: root.judgeLabel("agente")
              selected: root.judgeSetting === "agente"; enabled: root.editable   // the daemon refuses judge changes at night
              Accessible.checkable: true; Accessible.checked: selected
              onClicked: root.setJudge("agente")
            }
            PButton {
              id: judgeOr
              text: root.judgeLabel("openrouter")
              selected: root.judgeSetting === "openrouter"; enabled: root.editable   // the daemon refuses judge changes at night
              Accessible.checkable: true; Accessible.checked: selected
              onClicked: root.setJudge("openrouter")
            }
            PButton {
              id: judgeNone
              text: root.judgeLabel("ninguno")
              selected: root.judgeSetting === "ninguno"; enabled: root.editable   // the daemon refuses judge changes at night
              Accessible.checkable: true; Accessible.checked: selected
              onClicked: root.setJudge("ninguno")
            }
          }
          PlainText {
            width: parent.width; wrapMode: Text.WordWrap
            visible: root.judgeSetting !== root.judge
            text: lines.t("bar.judge.fallback", { chosen: root.judgeLabel(root.judgeSetting) }) + "\n→  " + root.judgeLabel(root.judge)
            color: root.vermilionText; font.pixelSize: root.noteSize
          }
          Item {
            width: parent.width; height: Math.max(judgeState.implicitHeight, testBtn.implicitHeight)
            PlainText {
              id: judgeState
              anchors.left: parent.left; anchors.right: testBtn.visible ? testBtn.left : parent.right; anchors.rightMargin: testBtn.visible ? Style.space(10) : 0
              anchors.verticalCenter: parent.verticalCenter
              wrapMode: Text.WordWrap
              text: root.judgeStatusText()
              color: root.judgeStatus && !root.judgeStatus.ok && !root.judgeStatus.testing && root.judge !== "ninguno" ? root.vermilionText : root.pmuted
              font.pixelSize: root.noteSize
            }
            PButton {
              id: testBtn
              anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
              text: lines.t("bar.judge.test")
              visible: root.judge !== "ninguno"
              enabled: st.alive && root.judge !== "ninguno" && !root.judgeTesting
              onClicked: st.cmd(["judge-test"])
            }
          }
          PlainText { visible: root.judgeSetting === "openrouter"; width: parent.width; wrapMode: Text.WordWrap; text: lines.t("bar.key.label"); color: root.pmuted; font.pixelSize: root.noteSize }
          Row {
            visible: root.judgeSetting === "openrouter"
            width: parent.width
            spacing: Style.space(8)
            Kit.TextField {
              id: keyField
              width: parent.width - keySave.width - parent.spacing
              password: true
              placeholderText: "sk-or-v1-…"
              foreground: root.pfg
              hasCursor: root.cursor === keyField
            FocusRing { on: keyField.hasCursor }
              Accessible.name: lines.t("bar.key.label")
              onActiveFocusChanged: if (activeFocus) root.cursor = keyField
              onAccepted: root.saveKey()
              Keys.onEscapePressed: function(ev) { ev.accepted = true; root.leaveField(0) }
              Keys.onTabPressed: function(ev) { ev.accepted = true; root.leaveField(1) }
              Keys.onBacktabPressed: function(ev) { ev.accepted = true; root.leaveField(-1) }
            }
            PButton {
              id: keySave
              text: lines.t("bar.save")
              Accessible.name: lines.t("bar.save") + ": " + lines.t("bar.key.label")
              enabled: !setKey.running && keyField.text.trim() !== ""
              onClicked: root.saveKey()
            }
          }
          PlainText { visible: root.keyMsg !== "" && root.judgeSetting === "openrouter"; width: parent.width; wrapMode: Text.WordWrap; text: root.keyMsg; color: root.pmuted; font.pixelSize: root.noteSize }
          Kit.Toggle {
            id: titlesToggle
            width: parent.width
            label: lines.t("bar.titles")
            description: lines.t("bar.titles.desc")
            descriptionSize: root.noteSize
            checked: st.d.sendTitles === true
            foreground: root.pfg
            visible: root.judgeSetting !== "ninguno"
            enabled: st.alive
            hasCursor: root.cursor === titlesToggle
            FocusRing { on: titlesToggle.hasCursor }
            Accessible.role: Accessible.CheckBox
            Accessible.name: lines.t("bar.titles")
            Accessible.description: lines.t("bar.titles.desc")
            Accessible.checkable: true; Accessible.checked: checked
            Accessible.onPressAction: if (enabled) clicked()
            onClicked: st.cmd(["titles", st.d.sendTitles === true ? "off" : "on"])
          }

          // ---- your name
          PanelSeparator { width: parent.width; foreground: root.pfg }
          PlainText { width: parent.width; wrapMode: Text.WordWrap; text: lines.t("bar.name.label"); color: root.pmuted; font.pixelSize: root.noteSize }
          Row {
            width: parent.width
            spacing: Style.space(8)
            Kit.TextField {
              id: nameField
              width: parent.width - nameSave.width - parent.spacing
              maximumLength: 40
              foreground: root.pfg
              hasCursor: root.cursor === nameField
            FocusRing { on: nameField.hasCursor }
              Accessible.name: lines.t("bar.name.label")
              onActiveFocusChanged: if (activeFocus) root.cursor = nameField
              onAccepted: root.saveName()
              Keys.onEscapePressed: function(ev) { ev.accepted = true; root.leaveField(0) }
              Keys.onTabPressed: function(ev) { ev.accepted = true; root.leaveField(1) }
              Keys.onBacktabPressed: function(ev) { ev.accepted = true; root.leaveField(-1) }
            }
            PButton {
              id: nameSave
              text: lines.t("bar.save")
              Accessible.name: lines.t("bar.save") + ": " + lines.t("bar.name.label")
              enabled: st.alive
              onClicked: root.saveName()
            }
          }
          PlainText { visible: root.nameMsg !== ""; width: parent.width; wrapMode: Text.WordWrap; text: root.nameMsg; color: root.pmuted; font.pixelSize: root.noteSize }

          // ---- comfort: the shaking, the red flashes, the throbbing
          Kit.Toggle {
            id: motionToggle
            width: parent.width
            label: lines.t("bar.motion")
            description: lines.t("bar.motion.desc")
            descriptionSize: root.noteSize
            checked: st.d.reduceMotion === true
            foreground: root.pfg
            enabled: st.alive
            hasCursor: root.cursor === motionToggle
            FocusRing { on: motionToggle.hasCursor }
            Accessible.role: Accessible.CheckBox
            Accessible.name: lines.t("bar.motion")
            Accessible.description: lines.t("bar.motion.desc")
            Accessible.checkable: true; Accessible.checked: checked
            Accessible.onPressAction: if (enabled) clicked()
            onClicked: st.cmd(["motion", st.d.reduceMotion === true ? "off" : "on"])
          }

          PanelSeparator { width: parent.width; foreground: root.pfg }
          PButton {
            id: demoBtn
            text: st.d.demo ? lines.t("bar.demo.end") : lines.t("bar.demo.try")
            enabled: st.alive && (st.d.demo === true || (st.d.demoLeft || 0) > 0)
            onClicked: { root.close(); st.cmd([st.d.demo ? "demo-end" : "demo"]) }
          }
          PlainText {
            visible: st.alive && st.d.demo !== true && (st.d.demoLeft || 0) <= 0
            width: parent.width; wrapMode: Text.WordWrap
            text: lines.t("bar.demo.closed")
            color: root.pmuted; font.pixelSize: root.noteSize
          }

          }

          // ---- leaving (by day only; two clicks)
          PanelSeparator { width: parent.width; foreground: root.pfg }
          PlainText {
            width: parent.width; wrapMode: Text.WordWrap
            text: root.canLeave ? lines.t("bar.uninstall.note") : st.d.demo === true ? lines.t("demo.badge") : root.closedByDay ? lines.t("bar.tip.cerrado", { wake: st.d.wakeHM }) : lines.t("bar.uninstall.nightNote")
            color: root.pmuted; font.pixelSize: root.noteSize
          }
          PButton {
            id: uninstallBtn
            text: uninstaller.running ? lines.t("bar.uninstall.busy") : root.uninstallArmed ? lines.t("bar.uninstall.confirm") : lines.t("bar.uninstall")
            foreground: root.uninstallArmed ? root.vermilionText : root.pfg
            enabled: root.canLeave && !uninstaller.running
            onClicked: root.uninstallClick()
          }
          PlainText {
            visible: root.uninstallMsg !== ""
            width: parent.width; wrapMode: Text.WordWrap
            text: root.uninstallMsg
            color: root.uninstallOk ? root.pfg : root.vermilionText
            font.pixelSize: root.noteSize
          }
        }
      }
    }
  }
}
