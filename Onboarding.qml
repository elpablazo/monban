import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons

// First run: Monban asks a few questions, then seals the contract and
// installs his daemon. Everything is chosen here, by day, with the mouse or
// the keyboard; nothing needs a terminal.
Item {
  id: ob
  anchors.fill: parent
  signal finished()
  signal dismissed()
  property var service: null           // Service root: voice, play, shake

  Lines { id: lines }

  readonly property color vermilion: "#D0331F"      // big titles only
  readonly property color vermilionText: "#E0533F"  // small red text: ≥4.5:1 on the dark page
  readonly property color bg: Qt.darker(Commons.Color.background, 1.35)
  readonly property color fg: Commons.Color.foreground
  // readable secondary text: 70% of the way from the background to fg
  readonly property color muted: Qt.rgba(bg.r * 0.3 + fg.r * 0.7, bg.g * 0.3 + fg.g * 0.7, bg.b * 0.3 + fg.b * 0.7, 1)
  // the theme's own muted, for drawings and hairlines (not text)
  readonly property color artMuted: Commons.Color.muted
  readonly property color accent: Commons.Color.accent
  readonly property string mono: Style.font.family
  readonly property string serif: "Noto Serif CJK JP"
  readonly property string plugin: decodeURIComponent(Qt.resolvedUrl(".").toString().replace("file://", "")).replace(/\/$/, "")

  // ---------------------------------------------------------------- answers
  property string name: { var u = Quickshell.env("USER") || ""; return u ? u.charAt(0).toUpperCase() + u.slice(1) : "" }
  property string start: "02:00"       // PC off lately
  property string sleep: "00:00"       // asleep by (goal)
  property string wake: "08:00"
  property int relax: 60
  property int weekend: 120
  property int weekendWake: 60
  property int step: 20
  property string ai: "ninguno"
  property string agentName: ""
  property string orKey: ""
  property bool sendTitles: true       // window names go to the AI (private ones never)

  property int page: 0
  // A contract sealed before (a reinstall) is kept as it was: no questions about
  // rules that won't change, only the judge.
  readonly property string stateHome: Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")
  readonly property string configHome: Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")
  readonly property string dataHome: Quickshell.env("XDG_DATA_HOME") || (Quickshell.env("HOME") + "/.local/share")
  // the same four places bin/monban-setup looks: otherwise the questions promise rules it won't seal
  FileView { id: oldHistory; path: ob.stateHome + "/monban/history.json"; blockLoading: true; printErrors: false }
  FileView { id: oldHistory1; path: ob.stateHome + "/monban/history.json.1"; blockLoading: true; printErrors: false }
  FileView { id: oldSeal; path: ob.configHome + "/monban/.seal.json"; blockLoading: true; printErrors: false }
  FileView { id: oldSeal2; path: ob.dataHome + "/monban/seal.json"; blockLoading: true; printErrors: false }
  FileView { id: oldConfig; path: ob.configHome + "/monban/config.toml"; blockLoading: true; printErrors: false }
  readonly property bool resume: {
    var texts = [oldHistory.text(), oldHistory1.text(), oldSeal.text(), oldSeal2.text()]
    for (var i = 0; i < texts.length; i++) { try { if (texts[i] && JSON.parse(texts[i]).setup === true) return true } catch (e) {} }
    return false
  }
  // resuming: start from the judge and the window-names choice already in the config
  property bool aiChosen: false
  property bool keyOnFile: false
  Component.onCompleted: {
    if (!ob.resume) return
    var t = String(oldConfig.text() || "")
    var m = /^motor\s*=\s*"(\w+)"/m.exec(t)
    if (m && ["agente", "openrouter", "ninguno"].indexOf(m[1]) >= 0) { ob.ai = m[1]; ob.aiChosen = true; if (m[1] === "openrouter") keyProbe.running = true }
    var tt = /^titulos\s*=\s*(true|false)/m.exec(t)
    if (tt) ob.sendTitles = tt[1] === "true"
  }
  // only an existing key file counts (its contents never come into the shell)
  Process { id: keyProbe; command: ["test", "-s", ob.configHome + "/monban/openrouter.key"]; onExited: function(code) { ob.keyOnFile = code === 0 } }
  readonly property var pages: ob.resume ? ["intro", "resume", "ai", "seal", "done"]
                                         : ["intro", "name", "start", "goal", "relax", "weekend", "step", "ai", "seal", "done"]
  readonly property string pageId: pages[page]
  property bool busy: false
  property string error: ""

  function vo(c) { if (ob.service) ob.service.vo(c) }

  // a line this language already has (newer lines fall back with care, not to English)
  function hasLine(key) { var x = lines.ui[key]; return typeof x === "string" && x !== "" }
  // the page's explanation; with no name, the goodbye must not read "…tonight, ."
  function bodyText() {
    var key = (ob.resume && ob.pageId === "seal" ? "ob.resume.seal" : "ob." + ob.pageId) + ".body"
    // the step example walks the real road: from the habit (or the goal, if the habit is already
    // earlier), never past the goal (the daemon holds it there)
    var from = ob.night(ob.start) > ob.night(ob.goalOff) ? ob.start : ob.goalOff
    var v = { name: ob.name.trim(), agent: ob.agentName, sleep: ob.sleep, relax: ob.relax,
              off: ob.goalOff, start: from,
              next: ob.night(from) - ob.step > ob.night(ob.goalOff) ? ob.add(from, -ob.step) : ob.goalOff }
    if (ob.pageId === "done" && v.name === "") {
      if (ob.hasLine("ob.done.bodyAnon")) return lines.t("ob.done.bodyAnon")
      // a language without that line yet: drop the empty name and the comma before it
      v.name = "\u0001"
      return lines.t(key, v).replace(/[,،，、]?[ \u00A0]*\u0001/g, "")
    }
    return lines.t(key, v)
  }
  function play(n) { if (ob.service) ob.service.play(n) }

  // ---------------------------------------------------------------- time maths (night axis: noon = 0)
  function mins(hhmm) { var p = String(hhmm).split(":"); return Number(p[0]) * 60 + Number(p[1]) }
  function hm(m) { m = ((m % 1440) + 1440) % 1440; var h = Math.floor(m / 60), r = m % 60; return (h < 10 ? "0" : "") + h + ":" + (r < 10 ? "0" : "") + r }
  function night(hhmm) { return (mins(hhmm) + 720) % 1440 }
  function add(hhmm, d) { return hm(mins(hhmm) + d) }
  // the daemon never cuts before 21:00: show the cut it will really make
  readonly property string goalOff: { var g = add(sleep, -relax); return night(g) < night("21:00") ? "21:00" : g }
  function clampSleep(hhmm) { return hm(Math.max(480, Math.min(960, night(hhmm))) - 720) }   // 20:00–04:00
  // on the 15:00-based day, like sleepOk: 04:00 → 03:00 is no sleep at all, not 23 hours
  readonly property real sleepHours: Math.max(0, Math.round((((mins(wake) - 900 + 1440) % 1440) - ((mins(sleep) - 900 + 1440) % 1440)) / 6) / 10)
  readonly property int gap: Math.max(0, night(start) - night(goalOff))
  readonly property int nights: step > 0 ? Math.ceil(gap / step) : 0
  // on a 15:00-based day bedtime comes before wake (the daemon checks the same, without a wrap)
  readonly property bool sleepOk: ((mins(wake) - 900 + 1440) % 1440) - ((mins(sleep) - 900 + 1440) % 1440) >= 7 * 60
  // and on Friday and Saturday, with both extras (the night ends at 15:00: no wake past 14:30)
  readonly property bool weekendOk: Math.min(((mins(wake) - 900 + 1440) % 1440) + weekendWake, 870 - 900 + 1440)
      - (((mins(sleep) - 900 + 1440) % 1440) + weekend) >= 7 * 60

  // ---------------------------------------------------------------- limits
  // wake: 03:00–14:00. Tonight's start: 18:00–06:00 (night axis 360–1080)
  // and at least an hour before waking (the daemon enforces the same).
  function clampWake(hhmm) { return hm(Math.max(180, Math.min(840, mins(hhmm)))) }
  readonly property int startMax: mins(wake) >= 720 ? 1080 : Math.min(1080, night(wake) - 60)
  function clampStart(hhmm) { return hm(Math.max(360, Math.min(ob.startMax, night(hhmm))) - 720) }
  function stepStart(d) { ob.start = clampStart(hm(mins(ob.start) + d)) }
  function stepWake(d) { ob.wake = clampWake(hm(mins(ob.wake) + d)); ob.start = clampStart(ob.start) }
  function units(n) { return lines.tn("unit.min", n, { n: n }) }

  // ---------------------------------------------------------------- too late for tonight?
  // If the chosen start is under an hour away (or gone), the daemon locks an
  // hour from the moment of sealing, rounded up to 5 minutes. Show that.
  property real nowMs: Date.now()
  Timer { interval: 15000; repeat: true; running: ob.pageId === "seal"; triggeredOnStart: true; onTriggered: ob.nowMs = Date.now() }
  readonly property int nowMin: { var d = new Date(ob.nowMs); return d.getHours() * 60 + d.getMinutes() }
  // Everything on the night axis (minutes from the evening's noon; the morning before it is negative).
  // The road starts from the habit on any day; on a Friday or Saturday tonight gets the weekend
  // extra on top, and never later than an hour before waking (the daemon does the same).
  // before 06:00 the running night is tonight only if an hour from now still fits before its last cut
  // (wake - 1 h); otherwise the contract starts with the next night (the daemon does the same)
  readonly property bool nightOver: { var d = new Date(ob.nowMs); if (d.getHours() >= 6) return false
    d.setDate(d.getDate() - 1); var wk = d.getDay() === 5 || d.getDay() === 6
    return Math.ceil((nowMin + 60) / 5) * 5 > Math.min(870, mins(wake) + (wk ? weekendWake : 0)) - 60 }
  readonly property int nowN: ((nowMin >= 360 && nowMin < 720) || nightOver) ? nowMin - 720 : night(hm(nowMin))
  readonly property bool weekendTonight: { var d = new Date(ob.nowMs); if (d.getHours() < 6 && !ob.nightOver) d.setDate(d.getDate() - 1); return d.getDay() === 5 || d.getDay() === 6 }
  readonly property string goalTonight: add(goalOff, weekendTonight ? weekend : 0)
  readonly property int ceilTonightN: Math.min(870, mins(wake) + (weekendTonight ? weekendWake : 0)) + 720 - 60
  readonly property int plannedTonightN: Math.min(ceilTonightN, Math.max(night(start) + (weekendTonight ? weekend : 0), night(goalTonight)))
  readonly property bool lateTonight: plannedTonightN - nowN < 60
  readonly property string lateStart: hm(Math.min(ceilTonightN, Math.ceil((nowN + 60) / 5) * 5) - 720)
  readonly property string tonightStart: lateTonight ? lateStart : hm(plannedTonightN - 720)

  // which agent Omarchy has
  Process {
    id: agentProbe
    // the agent Omarchy names, only if it's actually installed
    command: ["sh", "-c", "a=$(omarchy-default-agent 2>/dev/null) && command -v \"$a\" >/dev/null 2>&1 && printf %s \"$a\""]
    running: true
    stdout: StdioCollector { onStreamFinished: { ob.agentName = String(text).trim(); if (ob.agentName === "claude" && !ob.aiChosen) ob.ai = "agente" } }
  }
  readonly property bool agentOk: agentName === "claude"   // the only agent that can run with zero tools

  function next() {
    if (busy) return
    if (pageId === "goal" && !sleepOk) { error = lines.t("ob.goal.tooShort"); vo("tch"); return }
    if (pageId === "weekend" && !(sleepOk && weekendOk)) { error = lines.t("ob.goal.tooShort"); vo("tch"); return }
    // a key typed here must look like one, even with one on file (setup would refuse it anyway)
    if (pageId === "ai" && ai === "openrouter" && (orKey.trim() !== "" || !keyOnFile) && !/^[A-Za-z0-9_.-]{20,200}$/.test(orKey.trim())) { error = lines.t("ob.ai.needKey"); vo("tch"); return }
    error = ""
    if (pageId === "seal") { sealIt(); return }
    if (pageId === "done") { ob.finished(); return }
    page = Math.min(page + 1, pages.length - 1)
    vo(pageId === "seal" ? "think" : "hmm")
  }
  function back() { if (busy) return; holdStop(); error = ""; if (page === 0) ob.dismissed(); else if (pageId !== "done") page-- }
  // "Not now", from any page: nothing is saved, he waits in the bar
  function notNow() { if (busy || pageId === "done") return; holdStop(); ob.dismissed() }

  // each page starts with the keyboard somewhere useful
  onPageChanged: Qt.callLater(ob.focusPage)
  function focusPage() {
    if (ob.pageId === "name") { nameInput.forceActiveFocus(); nameInput.selectAll(); return }
    if (ob.pageId === "start") { startRow.forceActiveFocus(); return }
    if (ob.pageId === "goal") { sleepRow.forceActiveFocus(); return }
    ob.forceActiveFocus()
  }
  // Tab / arrows from the page itself: into the chain of choices
  function moveFocus(fwd) {
    var it = ob.nextItemInFocusChain(fwd)
    if (it && it !== ob) it.forceActiveFocus()
  }

  // ---------------------------------------------------------------- sealing
  Process {
    id: setup
    stderr: StdioCollector { id: setupErr }
    onExited: function(code) {
      ob.busy = false
      if (code === 0) {
        ob.sealed = true
        ob.error = ""
        ob.play("seal"); ob.vo("ok")
        if (ob.service) ob.service.shake(14)
        ob.page = ob.pages.indexOf("done")
      } else {
        // say what actually went wrong (last line of the script's error output)
        var lastLine = String(setupErr.text || "").trim().split("\n").pop()
        ob.error = lines.t("ob.seal.failed", { detail: lastLine || ("code " + code) })
        ob.vo("growl")
      }
    }
  }
  property bool sealed: false
  function sealIt() {
    if (busy || sealed) return          // one contract, one run (Enter and the button can both fire)
    // the goal changed after the weekend page: still 7 h every night, or the guard would refuse it later
    if (!(sleepOk && weekendOk)) { error = lines.t("ob.goal.tooShort"); vo("tch"); return }
    busy = true
    // the key travels in the environment of the setup script, which writes it 0600
    setup.environment = ob.ai === "openrouter" ? ({ "MONBAN_OPENROUTER_KEY": ob.orKey.trim() }) : ({})
    setup.command = [plugin + "/bin/monban-setup", "name=" + name.trim(), "start=" + start, "sleep=" + sleep, "wake=" + wake,
                     "relax=" + relax, "weekend=" + weekend, "weekend_wake=" + weekendWake, "step=" + step, "ai=" + ai,
                     "titles=" + (sendTitles ? "on" : "off")]
    setup.running = true
  }
  // hold Enter (or the button) for 1.5 s to seal: a contract is not a click
  property real hold: 0
  NumberAnimation { id: holdAnim; target: ob; property: "hold"; from: 0; to: 1; duration: 1500
    onFinished: if (ob.hold >= 1 && ob.pageId === "seal") { ob.hold = 0; ob.sealIt() } }
  function holdStart() { if (pageId === "seal" && !busy) { holdAnim.restart(); vo("growl") } }
  function holdStop() { holdAnim.stop(); hold = 0 }

  // ---------------------------------------------------------------- look
  Rectangle { anchors.fill: parent; color: ob.bg }
  MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
  focus: true
  Keys.onPressed: function(ev) {
    if (nameInput.activeFocus || keyInput.activeFocus) {
      if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { ob.forceActiveFocus(); ob.next(); ev.accepted = true }
      else if (ev.key === Qt.Key_Escape) { ob.forceActiveFocus(); ev.accepted = true }
      return
    }
    ev.accepted = true
    if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { if (ev.isAutoRepeat) return; if (ob.pageId === "seal") ob.holdStart(); else ob.next() }
    else if (ev.key === Qt.Key_Escape) ob.back()
    else if (ev.key === Qt.Key_Backspace) { if (ob.page > 0) ob.back() }
    else if (ev.key === Qt.Key_Tab || ev.key === Qt.Key_Right || ev.key === Qt.Key_Down) ob.moveFocus(true)
    else if (ev.key === Qt.Key_Backtab || ev.key === Qt.Key_Left || ev.key === Qt.Key_Up) ob.moveFocus(false)
  }
  Keys.onReleased: function(ev) { if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && !ev.isAutoRepeat) ob.holdStop() }

  Text {
    // anchored, not x: in RTL it moves to the right corner, clear of "✕ Not now" (mirrored to the left)
    anchors.left: parent.left; anchors.leftMargin: Style.space(32); y: Style.space(24)
    textFormat: Text.PlainText; text: "門番"
    font.family: ob.mono; font.pixelSize: Style.font.body * 1.2; color: ob.muted
  }
  // progress
  Row {
    anchors.top: parent.top; anchors.topMargin: Style.space(30); anchors.horizontalCenter: parent.horizontalCenter
    spacing: Style.space(8)
    visible: ob.page > 0 && ob.pageId !== "done"
    Repeater {
      model: ob.pages.length - 2
      Rectangle { width: Style.space(26); height: 3; color: index < ob.page ? ob.vermilion : ob.artMuted; opacity: index < ob.page ? 1 : 0.35 }
    }
  }

  Row {
    anchors.centerIn: parent
    spacing: parent.width * 0.05
    // a long language on a short screen (1280x720: de, ga, id, ms, ta) makes a page taller than the
    // screen: shrink it to fit below the corner button and above the bottom edge, never off screen
    scale: Math.min(1, (ob.height - Style.space(144)) / Math.max(1, height))
    transform: Translate { x: ob.service ? ob.service.shakeX : 0 }

    AsciiArt {
      anchors.verticalCenter: parent.verticalCenter
      art: ob.pageId === "done" ? "mask/mask_respect_40" : ob.pageId === "seal" ? (ob.hold > 0.5 ? "mask/mask_close_40" : "mask/mask_angry_40") : "mask/mask_watching_40"
      cell: 18
      fg: ob.fg; muted: ob.artMuted; accent: ob.accent
    }

    Column {
      id: col
      width: Math.min(ob.width * 0.5, Style.space(900))
      spacing: Style.space(20)

      Text {
        width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText
        text: lines.t((ob.resume && ob.pageId === "seal" ? "ob.resume.seal" : "ob." + ob.pageId) + ".title", { name: ob.name })
        font.family: ob.pageId === "intro" || ob.pageId === "done" ? ob.serif : ob.mono
        font.weight: ob.pageId === "intro" || ob.pageId === "done" ? Font.Black : Font.Normal
        font.pixelSize: ob.pageId === "intro" || ob.pageId === "done" ? Style.font.displayLarge * 1.1 : Style.font.body * 1.6
        color: ob.pageId === "intro" || ob.pageId === "done" ? ob.vermilion : ob.fg
      }
      // intro: what this is, in one plain sentence
      Text {
        visible: ob.pageId === "intro"
        width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText
        text: lines.t("ob.intro.subtitle")
        font.family: ob.mono; font.pixelSize: Style.font.body * 1.35; color: ob.fg
        lineHeight: 1.2
      }
      Text {
        width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText
        text: ob.bodyText()
        font.family: ob.mono; font.pixelSize: Style.font.body * 1.1
        color: Qt.rgba(ob.fg.r, ob.fg.g, ob.fg.b, 0.82)
        lineHeight: 1.3
      }

      // ---- name
      Rectangle {
        visible: ob.pageId === "name"
        width: parent.width; height: Style.space(52)
        color: "transparent"; border.width: 1; border.color: nameInput.activeFocus ? ob.accent : ob.muted
        TextInput {
          id: nameInput
          anchors.fill: parent; anchors.margins: Style.space(14)
          verticalAlignment: TextInput.AlignVCenter
          font.family: ob.mono; font.pixelSize: Style.font.body * 1.3; color: ob.fg
          maximumLength: 40
          Accessible.role: Accessible.EditableText
          Accessible.name: lines.t("ob.name.title")
          text: ob.name
          onTextChanged: ob.name = text
          Keys.onTabPressed: function(ev) { ev.accepted = true; ob.moveFocus(true) }
        }
      }

      // ---- times
      Column {
        visible: ob.pageId === "start" || ob.pageId === "goal"
        width: parent.width
        spacing: Style.space(14)
        TimeRow { id: startRow; visible: ob.pageId === "start"; label: lines.t("ob.start.label"); value: ob.start; onMinus: ob.stepStart(-15); onPlus: ob.stepStart(15) }
        Text {
          visible: ob.pageId === "start"
          width: parent.width; wrapMode: Text.WordWrap
          textFormat: Text.PlainText
          text: lines.t("ob.start.limits")
          font.family: ob.mono; font.pixelSize: Style.font.body * 0.95; color: ob.muted
        }
        TimeRow { id: sleepRow; visible: ob.pageId === "goal"; label: lines.t("ob.goal.sleep"); value: ob.sleep; onMinus: ob.sleep = ob.clampSleep(ob.add(ob.sleep, -15)); onPlus: ob.sleep = ob.clampSleep(ob.add(ob.sleep, 15)) }
        TimeRow { visible: ob.pageId === "goal"; label: lines.t("ob.goal.wake"); value: ob.wake; onMinus: ob.stepWake(-15); onPlus: ob.stepWake(15) }
        Text {
          visible: ob.pageId === "goal"
          width: parent.width; wrapMode: Text.WordWrap
          textFormat: Text.PlainText
          // "8 hours", "7,5 hours": a whole number takes its own form, a fraction the form its
          // language gives fractions (by the whole part: "1,5 heure", "7,5 heures", "7,5 часа")
          text: ob.sleepHours % 1 === 0 ? lines.tn("ob.goal.hours", ob.sleepHours, { hours: ob.sleepHours })
                                        : lines.tn("ob.goal.hoursDecimal", Math.floor(ob.sleepHours), { hours: lines.decimal(ob.sleepHours) })
          font.family: ob.mono; font.pixelSize: Style.font.body; color: ob.sleepOk ? ob.muted : ob.vermilionText
        }
      }

      // ---- choices
      Flow {
        visible: ["relax", "weekend", "step"].indexOf(ob.pageId) >= 0
        width: parent.width
        spacing: Style.space(10)
        Repeater {
          model: ob.pageId === "relax" ? [30, 45, 60, 90] : ob.pageId === "weekend" ? [0, 60, 90, 120] : [15, 20, 30]
          Choice {
            label: ob.units(modelData) + ((ob.pageId === "relax" && modelData === 60) || (ob.pageId === "step" && modelData === 20) ? "  ·  " + lines.t("ob.recommended") : "")
            selected: (ob.pageId === "relax" ? ob.relax : ob.pageId === "weekend" ? ob.weekend : ob.step) === modelData
            onPick: { if (ob.pageId === "relax") ob.relax = modelData; else if (ob.pageId === "weekend") ob.weekend = modelData; else ob.step = modelData; ob.vo("hmm") }
          }
        }
      }
      Column {
        visible: ob.pageId === "weekend"
        width: parent.width
        spacing: Style.space(8)
        Text { width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText; text: lines.t("ob.weekend.wake"); font.family: ob.mono; font.pixelSize: Style.font.body; color: ob.muted }
        Flow {
          width: parent.width
          spacing: Style.space(10)
          Repeater {
            model: [0, 30, 60]
            Choice { label: lines.tn("unit.plusMin", modelData, { n: modelData }); selected: ob.weekendWake === modelData; onPick: ob.weekendWake = modelData }
          }
        }
      }

      // ---- AI
      Column {
        visible: ob.pageId === "ai"
        width: parent.width
        spacing: Style.space(10)
        Choice { width: parent.width; visible: ob.agentOk; label: lines.t("ob.ai.agent", { agent: ob.agentName }); selected: ob.ai === "agente"; onPick: ob.ai = "agente" }
        Choice { width: parent.width; label: lines.t("ob.ai.openrouter"); selected: ob.ai === "openrouter"; advance: false; checkable: true; onPick: { ob.ai = "openrouter"; keyInput.forceActiveFocus() } }
        Rectangle {
          visible: ob.ai === "openrouter"
          width: parent.width; height: Style.space(48)
          color: "transparent"; border.width: 1; border.color: keyInput.activeFocus ? ob.accent : ob.muted
          TextInput {
            id: keyInput
            anchors.fill: parent; anchors.margins: Style.space(12)
            verticalAlignment: TextInput.AlignVCenter
            echoMode: TextInput.Password
            Accessible.role: Accessible.EditableText
            Accessible.name: lines.t("ob.ai.openrouter")
            Keys.onTabPressed: function(ev) { ev.accepted = true; ob.moveFocus(true) }
            font.family: ob.mono; font.pixelSize: Style.font.body; color: ob.fg
            onTextChanged: ob.orKey = text
            Text { anchors.verticalCenter: parent.verticalCenter; visible: keyInput.text === ""; textFormat: Text.PlainText; text: "sk-or-v1-…"; font: keyInput.font; color: ob.muted }
          }
        }
        Choice { width: parent.width; label: lines.t("ob.ai.none"); selected: ob.ai === "ninguno"; onPick: ob.ai = "ninguno" }
        // what the judge may see of your screen
        Choice {
          width: parent.width
          visible: ob.ai !== "ninguno"
          advance: false; checkable: true
          label: (ob.sendTitles ? "■  " : "□  ") + lines.t("ob.ai.titles")
          selected: ob.sendTitles
          onPick: ob.sendTitles = !ob.sendTitles
        }
        // what that choice actually means
        Text {
          visible: ob.ai !== "ninguno"
          width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText
          text: lines.t(ob.sendTitles ? "ob.ai.titlesOn" : "ob.ai.titlesOff")
          font.family: ob.mono; font.pixelSize: Style.font.body * 0.95
          color: Qt.rgba(ob.fg.r, ob.fg.g, ob.fg.b, 0.75); lineHeight: 1.25
        }
      }

      // ---- the contract
      Column {
        visible: ob.pageId === "seal"
        width: parent.width
        spacing: Style.space(10)
        Text {
          visible: !ob.resume
          width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText
          text: lines.t("ob.seal.tonight", { start: ob.tonightStart })
          font.family: ob.serif; font.weight: Font.Black; font.pixelSize: Style.font.body * 2; color: ob.vermilion
        }
        Text {
          visible: ob.lateTonight && !ob.resume
          width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText
          text: lines.t("ob.seal.late", { time: ob.lateStart })
          font.family: ob.mono; font.pixelSize: Style.font.body * 1.15; font.bold: true; color: ob.vermilionText
        }
        Text {
          visible: !ob.resume
          width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText
          // already at (or past) the goal: no "about 0 nights" (a language
          // without that line keeps only the first sentence, the goal)
          text: {
            var v = { goal: ob.goalOff, sleep: ob.sleep, wake: ob.wake, step: ob.step, nights: ob.nights }
            if (ob.nights > 0) return lines.tn("ob.seal.road", ob.nights, v)
            return ob.hasLine("ob.seal.roadReached") ? lines.t("ob.seal.roadReached", v) : lines.tn("ob.seal.road", 2, v).split("\n")[0]
          }
          font.family: ob.mono; font.pixelSize: Style.font.body * 1.1; color: ob.fg
        }
        Text {
          width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText
          text: lines.t("ob.seal.rules")
          font.family: ob.mono; font.pixelSize: Style.font.body; color: ob.muted; lineHeight: 1.25
        }
        // hold to seal
        Rectangle {
          width: parent.width; height: Math.max(Style.space(56), holdText.height + Style.space(20))
          color: "transparent"; border.width: 1; border.color: ob.vermilionText
          Accessible.role: Accessible.Button
          Accessible.name: holdText.text
          Rectangle { width: parent.width * ob.hold; height: parent.height; color: ob.vermilion; opacity: 0.85 }
          Text {
            id: holdText
            anchors.centerIn: parent; textFormat: Text.PlainText
            width: parent.width - Style.space(24); wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
            text: ob.busy ? lines.t("ob.seal.busy") : lines.t(ob.resume ? "ob.resume.hold" : "ob.seal.hold")
            font.family: ob.mono; font.pixelSize: Style.font.body * 1.2; font.letterSpacing: 2; color: ob.fg
          }
          MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onPressed: ob.holdStart(); onReleased: ob.holdStop(); onCanceled: ob.holdStop() }
        }
      }

      Text {
        visible: ob.error !== ""
        width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText
        text: ob.error
        font.family: ob.mono; font.pixelSize: Style.font.body; color: ob.vermilionText
      }

      // ---- nav
      Row {
        spacing: Style.space(14)
        visible: ob.pageId !== "seal"
        // on the first page the way out is the ✕ in the corner
        Choice { label: lines.t("ob.back"); visible: ob.pageId !== "done" && ob.page > 0; advance: false; onPick: ob.back() }
        Choice { label: ob.pageId === "done" ? lines.t("ob.close") : lines.t("ob.next"); selected: true; advance: false; onPick: ob.next() }
      }
      Row {
        spacing: Style.space(14)
        visible: ob.pageId === "seal"
        Choice { label: lines.t("ob.back"); advance: false; onPick: ob.back() }
      }
      Text {
        width: parent.width; wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        text: lines.t(ob.pageId === "seal" ? (ob.resume ? "ob.keys.resume" : "ob.keys.seal") : ob.page === 0 && ob.hasLine("ob.keys.first") ? "ob.keys.first" : "ob.keys")
        font.family: ob.mono; font.pixelSize: Style.font.body * 0.95; color: ob.muted
      }
    }
  }

  // ✕ Not now: a way out on every page but the last, never in the middle of sealing
  Choice {
    anchors.top: parent.top; anchors.right: parent.right
    anchors.topMargin: Style.space(18); anchors.rightMargin: Style.space(32)
    visible: ob.pageId !== "done" && !ob.busy
    advance: false
    label: "✕  " + lines.t("ob.notNow")
    onPick: ob.notNow()
  }

  // ---------------------------------------------------------------- pieces
  // A choice: click, or Tab/arrows to reach it and Space to pick it. Enter
  // picks it and moves on (`advance`), or only presses it (nav, toggles).
  component Choice: Rectangle {
    id: ch
    property string label: ""
    property bool selected: false
    property bool advance: true
    property bool focusable: true
    property bool checkable: advance    // a choice among several (or a switch)
    signal pick()
    activeFocusOnTab: focusable
    implicitWidth: chText.implicitWidth + Style.space(36)
    // never wider than the column: a long translated label wraps inside
    width: Math.min(implicitWidth, Math.min(ob.width * 0.5, Style.space(900)))
    height: Math.max(Style.space(46), chText.height + Style.space(20))
    color: selected ? Qt.rgba(ob.vermilion.r, ob.vermilion.g, ob.vermilion.b, 0.18) : "transparent"
    border.width: ch.activeFocus ? 2 : 1
    border.color: ch.activeFocus ? ob.accent : selected ? ob.vermilionText : Qt.rgba(ob.fg.r, ob.fg.g, ob.fg.b, 0.35)
    Accessible.role: Accessible.Button
    Accessible.name: ch.label
    Accessible.checkable: ch.checkable
    Accessible.checked: ch.selected
    Accessible.focusable: ch.focusable
    Accessible.onPressAction: ch.pick()
    Text { id: chText; anchors.verticalCenter: parent.verticalCenter; x: Style.space(18)
      width: Math.min(implicitWidth, ch.width - Style.space(36)); wrapMode: Text.WordWrap
      textFormat: Text.PlainText; text: ch.label
      font.family: ob.mono; font.pixelSize: Style.font.body * 1.05; color: ch.selected || ch.activeFocus ? ob.fg : ob.muted }
    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: ch.pick() }
    Keys.onPressed: function(ev) {
      if (ev.key === Qt.Key_Space) { ev.accepted = true; ch.pick() }
      else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) {
        ev.accepted = true
        if (ev.isAutoRepeat) return
        ch.pick()
        if (ch.advance) ob.next()
      }
      else if (ev.key === Qt.Key_Right || ev.key === Qt.Key_Down) { ev.accepted = true; ch.nextItemInFocusChain(true).forceActiveFocus() }
      else if (ev.key === Qt.Key_Left || ev.key === Qt.Key_Up) { ev.accepted = true; ch.nextItemInFocusChain(false).forceActiveFocus() }
    }
  }
  // A time: ←/→ or −/+ move it 15 minutes; ↑/↓ and Tab go to the next field.
  component TimeRow: Row {
    id: tr
    property string label: ""
    property string value: ""
    signal minus()
    signal plus()
    spacing: Style.space(14)
    activeFocusOnTab: true
    Accessible.role: Accessible.SpinBox
    Accessible.name: tr.label
    Accessible.description: tr.value
    Accessible.focusable: true
    Accessible.onIncreaseAction: { tr.plus(); ob.vo("hmm") }
    Accessible.onDecreaseAction: { tr.minus(); ob.vo("hmm") }
    Keys.onPressed: function(ev) {
      var k = ev.key
      if (k === Qt.Key_Left || k === Qt.Key_Minus || k === Qt.Key_Underscore) { ev.accepted = true; tr.minus(); ob.vo("hmm") }
      else if (k === Qt.Key_Right || k === Qt.Key_Plus || k === Qt.Key_Equal) { ev.accepted = true; tr.plus(); ob.vo("hmm") }
      else if (k === Qt.Key_Down) { ev.accepted = true; tr.nextItemInFocusChain(true).forceActiveFocus() }
      else if (k === Qt.Key_Up) { ev.accepted = true; tr.nextItemInFocusChain(false).forceActiveFocus() }
    }
    Text { anchors.verticalCenter: parent.verticalCenter; width: Style.space(300); wrapMode: Text.WordWrap; textFormat: Text.PlainText; text: (tr.activeFocus ? "›  " : "") + tr.label; font.family: ob.mono; font.pixelSize: Style.font.body * 1.1; color: tr.activeFocus ? ob.fg : ob.muted }
    Choice { label: "−15"; focusable: false; advance: false; Accessible.name: tr.label + " −15"; onPick: { tr.minus(); ob.vo("hmm") } }
    Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: tr.value; font.family: ob.mono; font.pixelSize: Style.font.body * 2.2; color: tr.activeFocus ? ob.vermilion : ob.fg }
    Choice { label: "+15"; focusable: false; advance: false; Accessible.name: tr.label + " +15"; onPick: { tr.plus(); ob.vo("hmm") } }
  }
}
