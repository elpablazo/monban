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

  readonly property color vermilion: "#D0331F"
  readonly property color bg: Qt.darker(Commons.Color.background, 1.35)
  readonly property color fg: Commons.Color.foreground
  readonly property color muted: Commons.Color.muted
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
  FileView { id: oldHistory; path: ob.stateHome + "/monban/history.json"; blockLoading: true; printErrors: false }
  FileView { id: oldSeal; path: ob.configHome + "/monban/.seal.json"; blockLoading: true; printErrors: false }
  readonly property bool resume: {
    var texts = [oldHistory.text(), oldSeal.text()]
    for (var i = 0; i < texts.length; i++) { try { if (texts[i] && JSON.parse(texts[i]).setup === true) return true } catch (e) {} }
    return false
  }
  readonly property var pages: ob.resume ? ["intro", "resume", "ai", "seal", "done"]
                                         : ["intro", "name", "start", "goal", "relax", "weekend", "step", "ai", "seal", "done"]
  readonly property string pageId: pages[page]
  property bool busy: false
  property string error: ""

  function vo(c) { if (ob.service) ob.service.vo(c) }
  function play(n) { if (ob.service) ob.service.play(n) }

  // ---------------------------------------------------------------- time maths (night axis: noon = 0)
  function mins(hhmm) { var p = String(hhmm).split(":"); return Number(p[0]) * 60 + Number(p[1]) }
  function hm(m) { m = ((m % 1440) + 1440) % 1440; var h = Math.floor(m / 60), r = m % 60; return (h < 10 ? "0" : "") + h + ":" + (r < 10 ? "0" : "") + r }
  function night(hhmm) { return (mins(hhmm) + 720) % 1440 }
  function add(hhmm, d) { return hm(mins(hhmm) + d) }
  readonly property string goalOff: add(sleep, -relax)
  readonly property real sleepHours: Math.round(((mins(wake) - mins(sleep) + 1440) % 1440) / 6) / 10
  readonly property int gap: Math.max(0, night(start) - night(goalOff))
  readonly property int nights: step > 0 ? Math.ceil(gap / step) : 0
  readonly property bool sleepOk: ((mins(wake) - mins(sleep) + 1440) % 1440) >= 7 * 60

  // ---------------------------------------------------------------- limits
  // wake: 03:00–14:00. Tonight's start: 18:00–06:00 (night axis 360–1080)
  // and at least an hour before waking (the daemon enforces the same).
  function clampWake(hhmm) { return hm(Math.max(180, Math.min(840, mins(hhmm)))) }
  readonly property int startMax: mins(wake) >= 720 ? 1080 : Math.min(1080, night(wake) - 60)
  function clampStart(hhmm) { return hm(Math.max(360, Math.min(ob.startMax, night(hhmm))) - 720) }
  function stepStart(d) { ob.start = clampStart(hm(mins(ob.start) + d)) }
  function stepWake(d) { ob.wake = clampWake(hm(mins(ob.wake) + d)); ob.start = clampStart(ob.start) }
  function units(n) { return lines.t("unit.min", { n: n }) }

  // ---------------------------------------------------------------- too late for tonight?
  // If the chosen start is under an hour away (or gone), the daemon locks an
  // hour from the moment of sealing, rounded up to 5 minutes. Show that.
  property real nowMs: Date.now()
  Timer { interval: 15000; repeat: true; running: ob.pageId === "seal"; triggeredOnStart: true; onTriggered: ob.nowMs = Date.now() }
  readonly property int nowMin: { var d = new Date(ob.nowMs); return d.getHours() * 60 + d.getMinutes() }
  readonly property int minsToStart: (nowMin >= 360 && nowMin < 720)
      ? (mins(start) - nowMin + 1440) % 1440            // morning: tonight is still ahead
      : night(start) - night(hm(nowMin))                // afternoon or night: may be past
  readonly property bool lateTonight: minsToStart < 60
  readonly property string lateStart: hm(Math.ceil((nowMin + 60) / 5) * 5)
  readonly property string tonightStart: lateTonight ? lateStart : start

  // which agent Omarchy has
  Process {
    id: agentProbe
    command: ["omarchy-default-agent"]
    running: true
    stdout: StdioCollector { onStreamFinished: { ob.agentName = String(text).trim(); if (ob.agentName === "claude") ob.ai = "agente" } }
  }
  readonly property bool agentOk: agentName === "claude"   // the only agent that can run with zero tools

  function next() {
    if (busy) return
    if (pageId === "goal" && !sleepOk) { error = lines.t("ob.goal.tooShort"); vo("tch"); return }
    if (pageId === "ai" && ai === "openrouter" && orKey.trim().length < 20) { error = lines.t("ob.ai.needKey"); vo("tch"); return }
    error = ""
    if (pageId === "seal") { sealIt(); return }
    if (pageId === "done") { ob.finished(); return }
    page = Math.min(page + 1, pages.length - 1)
    vo(pageId === "seal" ? "think" : "hmm")
  }
  function back() { if (busy) return; error = ""; if (page === 0) ob.dismissed(); else if (pageId !== "done") page-- }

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
    busy = true
    // the key travels in the environment of the setup script, which writes it 0600
    setup.environment = ob.ai === "openrouter" ? ({ "MONBAN_OPENROUTER_KEY": ob.orKey.trim() }) : ({})
    setup.command = [plugin + "/bin/monban-setup", "name=" + name, "start=" + start, "sleep=" + sleep, "wake=" + wake,
                     "relax=" + relax, "weekend=" + weekend, "weekend_wake=" + weekendWake, "step=" + step, "ai=" + ai,
                     "titles=" + (sendTitles ? "on" : "off")]
    setup.running = true
  }
  // hold Enter (or the button) for 1.5 s to seal: a contract is not a click
  property real hold: 0
  NumberAnimation { id: holdAnim; target: ob; property: "hold"; from: 0; to: 1; duration: 1500
    onFinished: if (ob.hold >= 1) { ob.hold = 0; ob.sealIt() } }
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
    if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { if (ob.pageId === "seal") { if (!ev.isAutoRepeat) ob.holdStart() } else ob.next() }
    else if (ev.key === Qt.Key_Escape || ev.key === Qt.Key_Backspace) ob.back()
    else if (ev.key === Qt.Key_Tab || ev.key === Qt.Key_Right || ev.key === Qt.Key_Down) ob.moveFocus(true)
    else if (ev.key === Qt.Key_Backtab || ev.key === Qt.Key_Left || ev.key === Qt.Key_Up) ob.moveFocus(false)
  }
  Keys.onReleased: function(ev) { if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && !ev.isAutoRepeat) ob.holdStop() }

  Text {
    x: Style.space(32); y: Style.space(24)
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
      Rectangle { width: Style.space(26); height: 3; color: index < ob.page ? ob.vermilion : ob.muted; opacity: index < ob.page ? 1 : 0.35 }
    }
  }

  Row {
    anchors.centerIn: parent
    spacing: parent.width * 0.05
    transform: Translate { x: ob.service ? ob.service.shakeX : 0 }

    AsciiArt {
      anchors.verticalCenter: parent.verticalCenter
      art: ob.pageId === "done" ? "mask/mask_respect_40" : ob.pageId === "seal" ? (ob.hold > 0.5 ? "mask/mask_close_40" : "mask/mask_angry_40") : "mask/mask_watching_40"
      cell: 18
      fg: ob.fg; muted: ob.muted; accent: ob.accent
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
        text: lines.t((ob.resume && ob.pageId === "seal" ? "ob.resume.seal" : "ob." + ob.pageId) + ".body", { name: ob.name, agent: ob.agentName, sleep: ob.sleep, relax: ob.relax,
                                                     off: ob.goalOff, start: ob.start, next: ob.add(ob.start, -ob.step) })
        font.family: ob.mono; font.pixelSize: Style.font.body * 1.1
        color: Qt.rgba(ob.fg.r, ob.fg.g, ob.fg.b, 0.82)
        lineHeight: 1.3
      }

      // ---- name
      Rectangle {
        visible: ob.pageId === "name"
        width: parent.width; height: Style.space(52)
        color: "transparent"; border.width: 1; border.color: ob.muted
        TextInput {
          id: nameInput
          anchors.fill: parent; anchors.margins: Style.space(14)
          verticalAlignment: TextInput.AlignVCenter
          font.family: ob.mono; font.pixelSize: Style.font.body * 1.3; color: ob.fg
          maximumLength: 40
          text: ob.name
          onTextChanged: ob.name = text
          Keys.onTabPressed: function(ev) { ev.accepted = true; ob.moveFocus(true) }
        }
      }

      // ---- times
      Column {
        visible: ob.pageId === "start" || ob.pageId === "goal"
        spacing: Style.space(14)
        TimeRow { id: startRow; visible: ob.pageId === "start"; label: lines.t("ob.start.label"); value: ob.start; onMinus: ob.stepStart(-15); onPlus: ob.stepStart(15) }
        Text {
          visible: ob.pageId === "start"
          textFormat: Text.PlainText
          text: lines.t("ob.start.limits")
          font.family: ob.mono; font.pixelSize: Style.font.caption; color: ob.muted
        }
        TimeRow { id: sleepRow; visible: ob.pageId === "goal"; label: lines.t("ob.goal.sleep"); value: ob.sleep; onMinus: ob.sleep = ob.add(ob.sleep, -15); onPlus: ob.sleep = ob.add(ob.sleep, 15) }
        TimeRow { visible: ob.pageId === "goal"; label: lines.t("ob.goal.wake"); value: ob.wake; onMinus: ob.stepWake(-15); onPlus: ob.stepWake(15) }
        Text {
          visible: ob.pageId === "goal"
          textFormat: Text.PlainText
          text: lines.t("ob.goal.hours", { hours: ob.sleepHours })
          font.family: ob.mono; font.pixelSize: Style.font.body; color: ob.sleepOk ? ob.muted : ob.vermilion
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
        spacing: Style.space(8)
        Text { textFormat: Text.PlainText; text: lines.t("ob.weekend.wake"); font.family: ob.mono; font.pixelSize: Style.font.body; color: ob.muted }
        Flow {
          spacing: Style.space(10)
          Repeater {
            model: [0, 30, 60]
            Choice { label: lines.t("unit.plusMin", { n: modelData }); selected: ob.weekendWake === modelData; onPick: ob.weekendWake = modelData }
          }
        }
      }

      // ---- AI
      Column {
        visible: ob.pageId === "ai"
        width: parent.width
        spacing: Style.space(10)
        Choice { width: parent.width; visible: ob.agentOk; label: lines.t("ob.ai.agent", { agent: ob.agentName }); selected: ob.ai === "agente"; onPick: ob.ai = "agente" }
        Choice { width: parent.width; label: lines.t("ob.ai.openrouter"); selected: ob.ai === "openrouter"; advance: false; onPick: { ob.ai = "openrouter"; keyInput.forceActiveFocus() } }
        Rectangle {
          visible: ob.ai === "openrouter"
          width: parent.width; height: Style.space(48)
          color: "transparent"; border.width: 1; border.color: ob.muted
          TextInput {
            id: keyInput
            anchors.fill: parent; anchors.margins: Style.space(12)
            verticalAlignment: TextInput.AlignVCenter
            echoMode: TextInput.Password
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
          advance: false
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
          font.family: ob.mono; font.pixelSize: Style.font.body * 1.15; font.bold: true; color: ob.vermilion
        }
        Text {
          visible: !ob.resume
          width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText
          text: lines.t("ob.seal.road", { goal: ob.goalOff, sleep: ob.sleep, wake: ob.wake, step: ob.step, nights: ob.nights })
          font.family: ob.mono; font.pixelSize: Style.font.body * 1.1; color: ob.fg
        }
        Text {
          width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText
          text: lines.t("ob.seal.rules")
          font.family: ob.mono; font.pixelSize: Style.font.body; color: ob.muted; lineHeight: 1.25
        }
        // hold to seal
        Rectangle {
          width: parent.width; height: Style.space(56)
          color: "transparent"; border.width: 1; border.color: ob.vermilion
          Rectangle { width: parent.width * ob.hold; height: parent.height; color: ob.vermilion; opacity: 0.85 }
          Text {
            anchors.centerIn: parent; textFormat: Text.PlainText
            text: ob.busy ? lines.t("ob.seal.busy") : lines.t(ob.resume ? "ob.resume.hold" : "ob.seal.hold")
            font.family: ob.mono; font.pixelSize: Style.font.body * 1.2; font.letterSpacing: 2; color: ob.fg
          }
          MouseArea { anchors.fill: parent; onPressed: ob.holdStart(); onReleased: ob.holdStop(); onCanceled: ob.holdStop() }
        }
      }

      Text {
        visible: ob.error !== ""
        width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText
        text: ob.error
        font.family: ob.mono; font.pixelSize: Style.font.body; color: ob.vermilion
      }

      // ---- nav
      Row {
        spacing: Style.space(14)
        visible: ob.pageId !== "seal"
        Choice { label: ob.pageId === "intro" ? lines.t("ob.notNow") : lines.t("ob.back"); visible: ob.pageId !== "done"; advance: false; onPick: ob.back() }
        Choice { label: ob.pageId === "done" ? lines.t("ob.close") : lines.t("ob.next"); selected: true; advance: false; onPick: ob.next() }
      }
      Row {
        spacing: Style.space(14)
        visible: ob.pageId === "seal"
        Choice { label: lines.t("ob.back"); advance: false; onPick: ob.back() }
      }
      Text {
        textFormat: Text.PlainText
        text: lines.t(ob.pageId === "seal" ? "ob.keys.seal" : "ob.keys")
        font.family: ob.mono; font.pixelSize: Style.font.caption; color: ob.muted
      }
    }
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
    signal pick()
    activeFocusOnTab: focusable
    implicitWidth: chText.implicitWidth + Style.space(36)
    height: Style.space(46)
    color: selected ? Qt.rgba(ob.vermilion.r, ob.vermilion.g, ob.vermilion.b, 0.18) : "transparent"
    border.width: ch.activeFocus ? 2 : 1
    border.color: ch.activeFocus ? ob.accent : selected ? ob.vermilion : Qt.rgba(ob.fg.r, ob.fg.g, ob.fg.b, 0.35)
    Text { id: chText; anchors.verticalCenter: parent.verticalCenter; x: Style.space(18); textFormat: Text.PlainText; text: ch.label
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
    Keys.onPressed: function(ev) {
      var k = ev.key
      if (k === Qt.Key_Left || k === Qt.Key_Minus || k === Qt.Key_Underscore) { ev.accepted = true; tr.minus(); ob.vo("hmm") }
      else if (k === Qt.Key_Right || k === Qt.Key_Plus || k === Qt.Key_Equal) { ev.accepted = true; tr.plus(); ob.vo("hmm") }
      else if (k === Qt.Key_Down) { ev.accepted = true; tr.nextItemInFocusChain(true).forceActiveFocus() }
      else if (k === Qt.Key_Up) { ev.accepted = true; tr.nextItemInFocusChain(false).forceActiveFocus() }
    }
    Text { anchors.verticalCenter: parent.verticalCenter; width: Style.space(300); textFormat: Text.PlainText; text: (tr.activeFocus ? "›  " : "") + tr.label; font.family: ob.mono; font.pixelSize: Style.font.body * 1.1; color: tr.activeFocus ? ob.fg : ob.muted }
    Choice { label: "−15"; focusable: false; onPick: { tr.minus(); ob.vo("hmm") } }
    Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: tr.value; font.family: ob.mono; font.pixelSize: Style.font.body * 2.2; color: tr.activeFocus ? ob.vermilion : ob.fg }
    Choice { label: "+15"; focusable: false; onPick: { tr.plus(); ob.vo("hmm") } }
  }
}
