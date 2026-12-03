import QtQuick
import Quickshell
import qs.Ui
import qs.Commons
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

  readonly property color vermilion: "#D0331F"
  readonly property color gold: "#c9a24a"
  readonly property string phase: st.phase
  readonly property int secs: Number(st.d.secsToCutoff || 0)
  readonly property bool panicking: st.alive && st.d.panicWaitLeft !== null && st.d.panicWaitLeft !== undefined
  readonly property bool small: { st.nowSec; var h = new Date().getHours(); return h >= 3 && h < 5 }
  property bool blinkOn: true
  Timer { interval: 500; repeat: true; running: root.phase === "ultimos" && root.secs <= 60; onTriggered: root.blinkOn = !root.blinkOn }

  // [glyph, label, color-or-null]
  readonly property var look: {
    if (!st.alive) return ["門", "·", null]
    if (panicking) return ["悶", st.fmt(st.d.panicWaitLeft), vermilion]
    switch (phase) {
      case "aviso": return ["門", "", null]
      case "gris": return ["門", String(Math.ceil(secs / 60)), null]
      case "ultimos": return ["閃", (secs <= 60 && !blinkOn) ? "" : st.fmt(secs), vermilion]
      case "cerrado": return ["閂", "", null]
      case "tregua":
        if (st.d.treguaKind === "panic") return [small ? "闇" : "破", "", small ? null : vermilion]
        return st.d.treguaLeft <= 600 ? ["閃", st.fmt(st.d.treguaLeft), vermilion] : ["間", st.fmt(st.d.treguaLeft), gold]
    }
    return ["門", "", null]
  }

  // CJK glyphs are wider than an icon slot: keep a gap to the next widget
  implicitWidth: countLabel.width + button.implicitWidth + Style.space(10)
  implicitHeight: button.implicitHeight

  IpcHandler {
    target: root.ipcTarget
    function open(): void { root.open() }
    function close(): void { root.close() }
    function toggle(): void { root.clickMain() }
  }
  // not running yet: the click starts the first-run questions instead
  function clickMain() {
    if (!st.alive) { Quickshell.execDetached(["omarchy-shell", "monban", "onboard"]); return }
    root.toggle()
  }

  function hm(isoStr) { return isoStr ? String(isoStr).substr(11, 5) : "—" }
  function pad(s, n) { s = String(s); while (s.length < n) s += " "; return s }

  // installed but silent (crashed, stopped) is not the same as never installed
  readonly property string unitPath: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/systemd/user/monban.service"
  property bool unitExists: false
  FileView { id: unitFile; path: root.unitPath; blockLoading: true; printErrors: false
    onLoaded: root.unitExists = unitFile.text() !== ""; onLoadFailed: root.unitExists = false }
  Timer { interval: 30000; repeat: true; running: !st.alive; triggeredOnStart: true; onTriggered: unitFile.reload() }

  function tooltip() {
    if (!st.alive) return "門·  " + lines.t(root.unitExists ? "bar.notResponding" : "bar.notInstalled")
    var d = st.d, L = []
    var rem = st.fmt(Math.max(0, secs))
    var head = {
      aviso: "門  " + lines.t("bar.tip.aviso", { rem: rem }), gris: "門  " + lines.t("bar.tip.gris", { rem: rem }), ultimos: "閃  " + rem,
      cerrado: "閂  " + lines.t("bar.tip.cerrado", { wake: d.wakeHM }),
      tregua: (d.treguaKind === "panic" ? "破  " + lines.t("bar.tip.broken") : "間  " + lines.t("bar.tip.tregua", { left: st.fmt(d.treguaLeft) }))
    }[phase] || ("門  " + lines.t("bar.tip.idle", { cutoff: d.cutoffHM }))
    if (panicking) head = "悶  " + lines.t("bar.tip.panicking", { left: st.fmt(d.panicWaitLeft) })
    L.push(head)
    L.push("────────────────────────────────────────────")
    var meta = d.mode === "transicion" && d.offsetMin > 0 ? "   " + lines.t("bar.tip.goal", { goal: d.targetCutoffHM }) : ""
    if (d.debtMin) meta = "   " + lines.t("bar.tip.debt", { debt: d.debtMin })
    L.push(pad(lines.t("bar.tip.today"), 16) + d.cutoffHM + meta)
    L.push(pad(lines.t("bar.tip.streak"), 16) + lines.t(d.streak === 1 ? "bar.tip.streakValue.one" : "bar.tip.streakValue.other", { n: d.streak, best: d.bestStreak || d.streak }))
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
    if (!d.setup) L.push(lines.t("bar.tip.notSetup"))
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
    if (ln && ln.complied === false) f = lines.pick("tooltip.flavor.after_red", { streak: d.streak })
    else if (d.debtMin) f = lines.pick("tooltip.flavor.debt_today", { debt: d.debtMin })
    else if (d.weekend) f = lines.pick("tooltip.flavor.weekend", { weekday: Qt.formatDate(new Date(), "dddd") })
    else if (ln && ln.complied) f = lines.pick("tooltip.flavor.after_compliant", { streak: d.streak })
    else if (ln) f = lines.pick("tooltip.flavor.after_unknown", {})
    flavorText = f
  }
  Connections { target: lines; function onDataChanged() { root.computeFlavor() } }
  Timer { interval: 600000; repeat: true; running: true; triggeredOnStart: true; onTriggered: root.computeFlavor() }

  // the countdown, drawn by us (the button's own label doesn't reserve its width)
  Text {
    id: countLabel
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    width: text !== "" ? implicitWidth + Style.space(4) : 0
    textFormat: Text.PlainText
    text: root.look[1]
    font.family: root.bar && root.bar.fontFamily ? root.bar.fontFamily : Style.font.family
    font.pixelSize: Style.font.body
    color: root.look[2] !== null ? root.look[2] : (Color.bar ? Color.bar.text : Color.foreground)
    MouseArea { anchors.fill: parent; onClicked: root.clickMain() }
  }

  BarIconButton {
    id: button
    anchors.top: parent.top; anchors.bottom: parent.bottom
    anchors.right: parent.right; anchors.rightMargin: Style.space(10)
    width: implicitWidth
    bar: root.bar
    text: root.look[0]
    labelText: ""
    // reserve real room for the countdown so it never overlaps the neighbour
    slotSize: Style.bar.statusSlot
    active: root.look[2] !== null
    activeColor: root.look[2] !== null ? root.look[2] : Color.foreground
    dimmed: st.alive && root.phase === "dia" && !root.panicking
    tooltipText: root.opened ? "" : root.tooltip()
    onPressed: function(b) { root.toggle() }
  }

  // ------------------------------------------------------------ settings panel
  readonly property color pfg: Color.popups.text
  readonly property color pmuted: Qt.rgba(pfg.r, pfg.g, pfg.b, 0.55)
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
  function mins(n) { return lines.t("unit.min", { n: n }) }
  function dur(min) { min = Math.max(0, Math.round(min)); var h = Math.floor(min / 60), m = min % 60; return h ? (m ? lines.t("unit.hmin", { h: h, m: m }) : lines.t("unit.h", { h: h })) : root.mins(m) }
  readonly property var labels: ({
    dormir: lines.t("bar.set.dormir"), despertar: lines.t("bar.set.despertar"), relajacion_min: lines.t("bar.set.relajacion"),
    fin_de_semana_extra_min: lines.t("bar.set.finde"), paso_min: lines.t("bar.set.paso")
  })
  function fmtVal(name, v) { return (name === "dormir" || name === "despertar") ? v : root.mins(v) }

  component PlainText: Text { textFormat: Text.PlainText; font.family: Style.font.family; font.pixelSize: Style.font.body; color: root.pfg }

  // one setting: label · value · [−] [+]; the hint says which side waits a day
  component Stepper: Column {
    id: stp
    property string name: ""
    property string label: ""
    property string shown: ""
    property var minusFn: null
    property var plusFn: null
    property string slowSide: ""   // "minus" | "plus": the looser direction
    // label on its own line, controls under it: no language can make them overlap
    width: parent ? parent.width : 0
    spacing: Style.space(4)
    PlainText {
      width: parent.width; wrapMode: Text.WordWrap
      text: stp.label
      color: root.pmuted
    }
    Row {
      spacing: Style.space(8)
      Button { text: stp.slowSide === "minus" ? "−  " + lines.t("bar.tomorrow") : "−"; foreground: root.pfg; bordered: true; enabled: root.editable && stp.minusFn !== null; onClicked: stp.minusFn() }
      PlainText {
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(90); horizontalAlignment: Text.AlignHCenter
        text: stp.shown; font.pixelSize: Style.font.body * 1.25
      }
      Button { text: stp.slowSide === "plus" ? "+  " + lines.t("bar.tomorrow") : "+"; foreground: root.pfg; bordered: true; enabled: root.editable && stp.plusFn !== null; onClicked: stp.plusFn() }
    }
  }

  // ------------------------------------------------------------ the judge
  readonly property string judge: String(st.d.judge || "ninguno")
  readonly property string judgeSetting: String(st.d.judgeSetting || root.judge)
  readonly property var judgeStatus: st.d.judgeStatus || null
  readonly property bool judgeTesting: !!(root.judgeStatus && root.judgeStatus.testing)
  readonly property bool agentAvailable: String(st.d.agentName || "") === "claude"
  function judgeLabel(j) {
    if (j === "agente") return lines.t("bar.judge.agent", { agent: st.d.agentName || "claude" })
    if (j === "openrouter") return lines.t("bar.judge.openrouter")
    if (j === "templo") return lines.t("bar.judge.templo")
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
  function setJudge(j) { st.cmd(["judge", j]); if (j !== "ninguno") judgeTestT.restart() }
  // the two commands travel as separate processes: let the switch land first
  Timer { id: judgeTestT; interval: 800; onTriggered: st.cmd(["judge-test"]) }

  property string keyMsg: ""
  Process {
    id: setKey
    onExited: function(code) {
      if (code === 0) { root.keyMsg = lines.t("bar.key.saved"); keyField.text = ""; root.setJudge("openrouter") }
      else root.keyMsg = lines.t("bar.key.failed")
    }
  }
  function saveKey() {
    var k = keyField.text.trim()
    if (k.length < 20) { root.keyMsg = lines.t("ob.ai.needKey"); return }
    // the key travels in the environment, never on a command line
    setKey.environment = ({ "MONBAN_OPENROUTER_KEY": k })
    setKey.command = [st.share + "/bin/monban-setkey"]
    root.keyMsg = lines.t("bar.key.saving")
    setKey.running = true
  }

  property string nameMsg: ""
  function saveName() {
    var n = nameField.text.trim()
    st.cmd(["name"].concat(n === "" ? [] : n.split(/\s+/)))
    root.nameMsg = lines.t("bar.name.saved")
    keys.forceActiveFocus()
  }
  onOpenedChanged: if (opened) { root.keyMsg = ""; root.nameMsg = ""; root.uninstallArmed = false; nameField.text = st.d.name || "" }

  // ------------------------------------------------------------ uninstall (by day)
  readonly property bool dayNow: { st.nowSec; var h = new Date().getHours(); return h >= 8 && h < 20 }
  property bool uninstallArmed: false
  property string uninstallMsg: ""
  Timer { id: disarm; interval: 8000; onTriggered: root.uninstallArmed = false }
  Process {
    id: uninstaller
    stderr: StdioCollector { id: uninstallErr }
    onExited: function(code) {
      root.uninstallArmed = false
      if (code === 0) root.uninstallMsg = lines.t("bar.uninstall.done")
      else if (!root.dayNow || /day|día/i.test(String(uninstallErr.text || ""))) root.uninstallMsg = lines.t("bar.uninstall.night")
      else root.uninstallMsg = lines.t("bar.uninstall.failed")
    }
  }
  function uninstallClick() {
    if (!root.dayNow || uninstaller.running) return
    if (!root.uninstallArmed) { root.uninstallArmed = true; root.uninstallMsg = ""; disarm.restart(); return }
    disarm.stop()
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
      // the text fields need their keys (Esc hands focus back)
      blocked: keyField.activeFocus || nameField.activeFocus
      onCloseRequested: root.close()

      ScrollView {
        id: scroll
        anchors.fill: parent
        clip: true
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

        Column {
          id: col
          width: scroll.availableWidth
          spacing: Style.space(14)

          // ---- tonight, big
          PlainText { text: "門番  " + lines.t("bar.tonight"); color: root.pmuted; font.letterSpacing: 2 }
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
            readonly property int start: root.night(st.d.baselineCutoff || st.d.cutoffHM)
            readonly property int today: root.night(st.d.cutoffHM)
            readonly property int goal: root.night(st.d.goalCutoffHM)
            readonly property real frac: start <= goal ? 1 : Math.max(0, Math.min(1, (start - today) / (start - goal)))
            Item {
              width: parent.width; height: Style.space(18)
              Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 2; color: root.pmuted }
              Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width * parent.parent.frac; height: 4; color: root.pfg }
              Rectangle { x: parent.width * parent.parent.frac - width / 2; anchors.verticalCenter: parent.verticalCenter; width: Style.space(14); height: width; radius: width / 2; color: root.vermilion }
            }
            Item {
              width: parent.width; height: Style.space(18)
              PlainText { text: lines.t("bar.road.start", { time: st.d.baselineCutoff || "—" }); color: root.pmuted; font.pixelSize: Style.font.caption }
              PlainText { anchors.horizontalCenter: parent.horizontalCenter; text: lines.t("bar.road.today", { time: st.d.cutoffHM || "—" }); color: root.vermilion; font.pixelSize: Style.font.caption }
              PlainText { anchors.right: parent.right; text: lines.t("bar.road.goal", { time: st.d.goalCutoffHM || "—" }); color: root.pmuted; font.pixelSize: Style.font.caption }
            }
            PlainText {
              width: parent.width; wrapMode: Text.WordWrap
              text: parent.today <= parent.goal ? lines.t("bar.road.reached") :
                    lines.t("bar.road.left", { left: root.dur(parent.today - parent.goal), step: root.cfg.paso || 30 })
              color: root.pmuted; font.pixelSize: Style.font.caption
            }
          }

          Button {
            text: "問  " + lines.t("bar.negotiate")
            foreground: root.pfg; bordered: true
            enabled: st.alive
            onClicked: { root.close(); Quickshell.execDetached(["omarchy-shell", "monban", "negotiate"]) }
          }
          Button {
            text: lines.t("bar.earlier15")
            foreground: root.pfg; bordered: true
            enabled: root.editable
            onClicked: root.set("start", root.addMin(st.d.cutoffHM, -15))
          }

          PanelSeparator { width: parent.width; foreground: root.pfg }

          // ---- the rules, then the knobs
          PlainText {
            width: parent.width; wrapMode: Text.WordWrap
            // say WHY nothing can change: the night, or a contract restored from its copy
            text: root.editable ? lines.t("bar.rules.day")
                : st.d.contractRestored === true ? lines.t("bar.rules.restored")
                : lines.t("bar.rules.night")
            color: root.editable ? root.pmuted : root.vermilion
            font.pixelSize: Style.font.caption
          }

          Stepper {
            label: root.labels.dormir; shown: root.cfg.dormir || "—"; slowSide: "plus"
            minusFn: function() { root.set("dormir", root.addMin(root.cfg.dormir, -15)) }
            plusFn: function() { root.set("dormir", root.addMin(root.cfg.dormir, 15)) }
          }
          Stepper {
            label: root.labels.despertar; shown: root.cfg.despertar || "—"; slowSide: "plus"
            minusFn: function() { root.set("despertar", root.addMin(root.cfg.despertar, -15)) }
            plusFn: function() { root.set("despertar", root.addMin(root.cfg.despertar, 15)) }
          }
          Stepper {
            label: root.labels.relajacion_min; shown: root.mins(root.cfg.relajacion || 0); slowSide: "minus"
            minusFn: function() { root.set("relajacion_min", Math.max(0, (root.cfg.relajacion || 0) - 5)) }
            plusFn: function() { root.set("relajacion_min", (root.cfg.relajacion || 0) + 5) }
          }
          Stepper {
            label: root.labels.fin_de_semana_extra_min; shown: root.mins(root.cfg.finde || 0); slowSide: "plus"
            minusFn: function() { root.set("fin_de_semana_extra_min", Math.max(0, (root.cfg.finde || 0) - 15)) }
            plusFn: function() { root.set("fin_de_semana_extra_min", (root.cfg.finde || 0) + 15) }
          }
          Stepper {
            label: root.labels.paso_min; shown: root.mins(root.cfg.paso || 0); slowSide: "minus"
            minusFn: function() { root.set("paso_min", Math.max(5, (root.cfg.paso || 0) - 5)) }
            plusFn: function() { root.set("paso_min", Math.min(60, (root.cfg.paso || 0) + 5)) }
          }

          // ---- waiting loosening requests
          Column {
            width: parent.width
            spacing: Style.space(6)
            visible: (st.d.pending || []).length > 0
            PanelSeparator { width: parent.width; foreground: root.pfg }
            PlainText { text: lines.t("bar.pending"); color: root.pmuted; font.letterSpacing: 2; font.pixelSize: Style.font.caption }
            Repeater {
              model: st.d.pending || []
              Item {
                width: parent.width; height: Style.space(36)
                PlainText {
                  anchors.verticalCenter: parent.verticalCenter
                  text: lines.t("bar.pendingItem", { label: root.labels[modelData.name] || modelData.name, value: root.fmtVal(modelData.name, modelData.value),
                                                     date: Qt.formatDate(new Date(modelData.applyOn + "T12:00:00"), "d MMM") })
                  font.pixelSize: Style.font.caption
                }
                Button {
                  anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                  text: lines.t("bar.cancel"); foreground: root.pfg; bordered: true
                  onClicked: root.set("cancel", modelData.name)
                }
              }
            }
          }

          // ---- the judge: who reads your pleas
          PanelSeparator { width: parent.width; foreground: root.pfg }
          PlainText { text: lines.t("bar.judge.title"); color: root.pmuted; font.letterSpacing: 2; font.pixelSize: Style.font.caption }
          PlainText { width: parent.width; wrapMode: Text.WordWrap; text: root.judgeLabel(root.judge); font.pixelSize: Style.font.body * 1.15 }
          PlainText {
            width: parent.width; wrapMode: Text.WordWrap
            visible: root.judgeSetting !== root.judge
            text: lines.t("bar.judge.fallback", { chosen: root.judgeLabel(root.judgeSetting) })
            color: root.vermilion; font.pixelSize: Style.font.caption
          }
          Item {
            width: parent.width; height: Math.max(judgeState.implicitHeight, testBtn.implicitHeight)
            PlainText {
              id: judgeState
              anchors.left: parent.left; anchors.right: testBtn.left; anchors.rightMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              wrapMode: Text.WordWrap
              text: root.judgeStatusText()
              color: root.judgeStatus && !root.judgeStatus.ok && !root.judgeStatus.testing && root.judge !== "ninguno" ? root.vermilion : root.pmuted
              font.pixelSize: Style.font.caption
            }
            Button {
              id: testBtn
              anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
              text: lines.t("bar.judge.test"); foreground: root.pfg; bordered: true
              enabled: st.alive && root.judge !== "ninguno" && !root.judgeTesting
              onClicked: st.cmd(["judge-test"])
            }
          }
          Flow {
            width: parent.width
            spacing: Style.space(8)
            Button {
              visible: root.agentAvailable || root.judgeSetting === "agente"
              text: root.judgeLabel("agente"); foreground: root.pfg; bordered: true
              selected: root.judgeSetting === "agente"; enabled: st.alive
              onClicked: root.setJudge("agente")
            }
            Button {
              text: root.judgeLabel("openrouter"); foreground: root.pfg; bordered: true
              selected: root.judgeSetting === "openrouter"; enabled: st.alive
              onClicked: root.setJudge("openrouter")
            }
            Button {
              text: root.judgeLabel("ninguno"); foreground: root.pfg; bordered: true
              selected: root.judgeSetting === "ninguno"; enabled: st.alive
              onClicked: root.setJudge("ninguno")
            }
          }
          PlainText { width: parent.width; wrapMode: Text.WordWrap; text: lines.t("bar.key.label"); color: root.pmuted; font.pixelSize: Style.font.caption }
          Row {
            width: parent.width
            spacing: Style.space(8)
            Kit.TextField {
              id: keyField
              width: parent.width - keySave.width - parent.spacing
              password: true
              placeholderText: "sk-or-v1-…"
              foreground: root.pfg
              onAccepted: root.saveKey()
              Keys.onEscapePressed: function(ev) { ev.accepted = true; keys.forceActiveFocus() }
            }
            Button {
              id: keySave
              text: lines.t("bar.save"); foreground: root.pfg; bordered: true
              enabled: !setKey.running && keyField.text.trim() !== ""
              onClicked: root.saveKey()
            }
          }
          PlainText { visible: root.keyMsg !== ""; width: parent.width; wrapMode: Text.WordWrap; text: root.keyMsg; color: root.pmuted; font.pixelSize: Style.font.caption }
          Kit.Toggle {
            width: parent.width
            label: lines.t("bar.titles")
            description: lines.t("bar.titles.desc")
            checked: st.d.sendTitles === true
            foreground: root.pfg
            enabled: st.alive
            onClicked: st.cmd(["titles", st.d.sendTitles === true ? "off" : "on"])
          }

          // ---- your name
          PlainText { width: parent.width; wrapMode: Text.WordWrap; text: lines.t("bar.name.label"); color: root.pmuted; font.pixelSize: Style.font.caption }
          Row {
            width: parent.width
            spacing: Style.space(8)
            Kit.TextField {
              id: nameField
              width: parent.width - nameSave.width - parent.spacing
              maximumLength: 40
              foreground: root.pfg
              onAccepted: root.saveName()
              Keys.onEscapePressed: function(ev) { ev.accepted = true; keys.forceActiveFocus() }
            }
            Button {
              id: nameSave
              text: lines.t("bar.save"); foreground: root.pfg; bordered: true
              enabled: st.alive
              onClicked: root.saveName()
            }
          }
          PlainText { visible: root.nameMsg !== ""; text: root.nameMsg; color: root.pmuted; font.pixelSize: Style.font.caption }

          PanelSeparator { width: parent.width; foreground: root.pfg }
          Button {
            text: st.d.demo ? lines.t("bar.demo.end") : lines.t("bar.demo.start")
            foreground: root.pfg; bordered: true
            enabled: st.alive && (st.d.demo || root.phase === "dia")
            onClicked: { root.close(); st.cmd([st.d.demo ? "demo-end" : "demo"]) }
          }

          // ---- leaving (by day only; two clicks)
          PanelSeparator { width: parent.width; foreground: root.pfg }
          PlainText {
            width: parent.width; wrapMode: Text.WordWrap
            text: lines.t(root.dayNow ? "bar.uninstall.note" : "bar.uninstall.nightNote")
            color: root.pmuted; font.pixelSize: Style.font.caption
          }
          Button {
            text: uninstaller.running ? lines.t("bar.uninstall.busy") : root.uninstallArmed ? lines.t("bar.uninstall.confirm") : lines.t("bar.uninstall")
            foreground: root.uninstallArmed ? root.vermilion : root.pfg; bordered: true
            enabled: root.dayNow && !uninstaller.running
            onClicked: root.uninstallClick()
          }
          PlainText {
            visible: root.uninstallMsg !== ""
            width: parent.width; wrapMode: Text.WordWrap
            text: root.uninstallMsg
            color: root.uninstallMsg === lines.t("bar.uninstall.done") ? root.pfg : root.vermilion
            font.pixelSize: Style.font.caption
          }
        }
      }
    }
  }
}
