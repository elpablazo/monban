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

  property int page: 0
  readonly property var pages: ["intro", "name", "start", "goal", "relax", "weekend", "step", "ai", "seal", "done"]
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

  // ---------------------------------------------------------------- sealing
  Process {
    id: setup
    onExited: function(code) {
      ob.busy = false
      if (code === 0) {
        ob.play("seal"); ob.vo("ok")
        if (ob.service) ob.service.shake(14)
        ob.page = ob.pages.indexOf("done")
      } else { ob.error = lines.t("ob.seal.failed"); ob.vo("growl") }
    }
  }
  function sealIt() {
    busy = true
    // the key travels in the environment of the setup script, which writes it 0600
    setup.environment = ob.ai === "openrouter" ? ({ "MONBAN_OPENROUTER_KEY": ob.orKey.trim() }) : ({})
    setup.command = [plugin + "/bin/monban-setup", "name=" + name, "start=" + start, "sleep=" + sleep, "wake=" + wake,
                     "relax=" + relax, "weekend=" + weekend, "weekend_wake=" + weekendWake, "step=" + step, "ai=" + ai]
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
        text: lines.t("ob." + ob.pageId + ".title", { name: ob.name })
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
        text: lines.t("ob." + ob.pageId + ".body", { name: ob.name, agent: ob.agentName, sleep: ob.sleep, relax: ob.relax,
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
        }
      }

      // ---- times
      Column {
        visible: ob.pageId === "start" || ob.pageId === "goal"
        spacing: Style.space(14)
        TimeRow { visible: ob.pageId === "start"; label: lines.t("ob.start.label"); value: ob.start; onMinus: ob.start = ob.add(ob.start, -15); onPlus: ob.start = ob.add(ob.start, 15) }
        TimeRow { visible: ob.pageId === "goal"; label: lines.t("ob.goal.sleep"); value: ob.sleep; onMinus: ob.sleep = ob.add(ob.sleep, -15); onPlus: ob.sleep = ob.add(ob.sleep, 15) }
        TimeRow { visible: ob.pageId === "goal"; label: lines.t("ob.goal.wake"); value: ob.wake; onMinus: ob.wake = ob.add(ob.wake, -15); onPlus: ob.wake = ob.add(ob.wake, 15) }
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
            label: modelData + " min" + ((ob.pageId === "relax" && modelData === 60) || (ob.pageId === "step" && modelData === 20) ? "  ·  " + lines.t("ob.recommended") : "")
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
            Choice { label: "+" + modelData + " min"; selected: ob.weekendWake === modelData; onPick: ob.weekendWake = modelData }
          }
        }
      }

      // ---- AI
      Column {
        visible: ob.pageId === "ai"
        width: parent.width
        spacing: Style.space(10)
        Choice { width: parent.width; visible: ob.agentOk; label: lines.t("ob.ai.agent", { agent: ob.agentName }); selected: ob.ai === "agente"; onPick: ob.ai = "agente" }
        Choice { width: parent.width; label: lines.t("ob.ai.openrouter"); selected: ob.ai === "openrouter"; onPick: { ob.ai = "openrouter"; keyInput.forceActiveFocus() } }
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
      }

      // ---- the contract
      Column {
        visible: ob.pageId === "seal"
        width: parent.width
        spacing: Style.space(10)
        Text {
          width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText
          text: lines.t("ob.seal.tonight", { start: ob.start })
          font.family: ob.serif; font.weight: Font.Black; font.pixelSize: Style.font.body * 2; color: ob.vermilion
        }
        Text {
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
            text: ob.busy ? lines.t("ob.seal.busy") : lines.t("ob.seal.hold")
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
        Choice { label: ob.pageId === "intro" ? lines.t("ob.notNow") : lines.t("ob.back"); visible: ob.pageId !== "done"; onPick: ob.back() }
        Choice { label: ob.pageId === "done" ? lines.t("ob.close") : lines.t("ob.next"); selected: true; onPick: ob.next() }
      }
      Row {
        spacing: Style.space(14)
        visible: ob.pageId === "seal"
        Choice { label: lines.t("ob.back"); onPick: ob.back() }
      }
      Text {
        textFormat: Text.PlainText
        text: lines.t(ob.pageId === "seal" ? "ob.keys.seal" : "ob.keys")
        font.family: ob.mono; font.pixelSize: Style.font.caption; color: ob.muted
      }
    }
  }

  // ---------------------------------------------------------------- pieces
  component Choice: Rectangle {
    id: ch
    property string label: ""
    property bool selected: false
    signal pick()
    implicitWidth: chText.implicitWidth + Style.space(36)
    height: Style.space(46)
    color: selected ? Qt.rgba(ob.vermilion.r, ob.vermilion.g, ob.vermilion.b, 0.18) : "transparent"
    border.width: 1; border.color: selected ? ob.vermilion : Qt.rgba(ob.fg.r, ob.fg.g, ob.fg.b, 0.35)
    Text { id: chText; anchors.verticalCenter: parent.verticalCenter; x: Style.space(18); textFormat: Text.PlainText; text: ch.label
      font.family: ob.mono; font.pixelSize: Style.font.body * 1.05; color: ch.selected ? ob.fg : ob.muted }
    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: ch.pick() }
  }
  component TimeRow: Row {
    id: tr
    property string label: ""
    property string value: ""
    signal minus()
    signal plus()
    spacing: Style.space(14)
    Text { anchors.verticalCenter: parent.verticalCenter; width: Style.space(300); textFormat: Text.PlainText; text: tr.label; font.family: ob.mono; font.pixelSize: Style.font.body * 1.1; color: ob.muted }
    Choice { label: "−15"; onPick: { tr.minus(); ob.vo("hmm") } }
    Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: tr.value; font.family: ob.mono; font.pixelSize: Style.font.body * 2.2; color: ob.fg }
    Choice { label: "+15"; onPick: { tr.plus(); ob.vo("hmm") } }
  }
}
