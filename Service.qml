import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Monban's surfaces (design notes: dev/screens.md)
//  - T-10: a 2 px dried-blood border; last minute pulses; last 10 s, big digits
//  - T-0:  the cut — a slash, 斬 split along it, black — then the gate
//  - gate: mask, "閂 CERRADO HASTA LAS 08:00", his line, [P] to break the door
//  - panic: confession (type the sentence, no paste) → 5:00 wait → truce
Item {
  id: root
  property var shell: null

  MonbanState { id: st; fastMs: (st.phase === "ultimos" || st.phase === "cerrado" || root.negotiating) ? 500 : 1000 }
  Lines { id: lines }

  readonly property color vermilion: "#D0331F"
  readonly property color driedBlood: "#7A1E12"
  readonly property color bg: Qt.darker(Commons.Color.background, 1.35)
  readonly property color fg: Commons.Color.foreground
  readonly property color muted: Commons.Color.muted
  readonly property color accent: Commons.Color.accent
  readonly property string mono: Style.font.family
  readonly property string serif: "Noto Serif CJK JP"
  readonly property string sounds: st.share + "/assets/sounds/"

  function play(name) { Quickshell.execDetached(["pw-play", root.sounds + name + ".ogg"]) }

  // ---------------------------------------------------------------- voice
  // No words you understand: grunts, kiai, mutter and old Japanese, through
  // the same toy-microphone chain as every other sound (dev/voice/gen.py).
  readonly property string voiceDir: st.share + "/assets/voice/"
  property var voiceIdx: ({})
  FileView { id: voiceIndexFile; path: root.voiceDir + "index.json"; blockLoading: false; printErrors: false
    onLoaded: { try { root.voiceIdx = JSON.parse(voiceIndexFile.text()) } catch (e) {} } }
  property var lastPick: ({})
  function vo(cat) {
    var n = Number(root.voiceIdx[cat] || 0)
    if (!n) return
    var k = 1 + Math.floor(Math.random() * n)
    if (n > 1 && k === root.lastPick[cat]) k = k % n + 1
    root.lastPick[cat] = k
    Quickshell.execDetached(["pw-play", root.voiceDir + cat + "_" + (k < 10 ? "0" : "") + k + ".ogg"])
  }
  function voAny(cats) { root.vo(cats[Math.floor(Math.random() * cats.length)]) }
  property int babbleLeft: 0
  Timer { id: babbler; interval: 90; repeat: true
    onTriggered: { if (root.babbleLeft <= 0) { stop(); return } root.babbleLeft--; root.vo("babble"); interval = 75 + Math.random() * 70 } }
  function babble(n) { root.babbleLeft = Math.max(1, Math.min(n, 36)); babbler.restart() }

  // ---------------------------------------------------------------- shake / flash
  property real shakeX: 0
  property real shakeAmp: 0
  property real flash: 0
  // reduced motion: no shaking, no red flashes (the daemon may not say yet)
  readonly property bool calm: st.d.reduceMotion === true
  function shake(a) { if (root.calm) return; root.shakeAmp = a; shakeAnim.restart() }
  SequentialAnimation {
    id: shakeAnim
    NumberAnimation { target: root; property: "shakeX"; to: root.shakeAmp; duration: 35 }
    NumberAnimation { target: root; property: "shakeX"; to: -root.shakeAmp * 0.8; duration: 55 }
    NumberAnimation { target: root; property: "shakeX"; to: root.shakeAmp * 0.55; duration: 55 }
    NumberAnimation { target: root; property: "shakeX"; to: -root.shakeAmp * 0.3; duration: 55 }
    NumberAnimation { target: root; property: "shakeX"; to: 0; duration: 70 }
  }
  NumberAnimation { id: flashAnim; target: root; property: "flash"; to: 0; duration: 1100; easing.type: Easing.OutCubic }
  function hit(op) { if (root.calm) return; root.flash = op; flashAnim.restart() }

  // ---------------------------------------------------------------- demo
  // a throwaway night: the daemon runs every rule on a copy; Ctrl+Q ends it
  function demoKey(ev) {
    if (st.d.demo && ev.key === Qt.Key_Q && (ev.modifiers & Qt.ControlModifier)) { st.cmd(["demo-end"]); ev.accepted = true; return true }
    return false
  }
  component DemoBadge: Text {
    visible: !!st.d.demo
    anchors.top: parent.top; anchors.horizontalCenter: parent.horizontalCenter; anchors.topMargin: Style.space(20)
    textFormat: Text.PlainText
    text: lines.t("demo.badge")
    font.family: root.mono; font.pixelSize: Style.font.body; font.letterSpacing: 2; color: root.accent
    z: 100
  }
  function vars() {
    var d = new Date()
    return {
      name: st.d.name || "", streak: st.d.streak, best_streak: st.d.bestStreak,
      wake: st.d.wakeHM, cutoff: st.d.cutoffHM,
      time: Qt.formatTime(d, "HH:mm"),
      budget_left: (st.d.budget || 0) - (st.d.budgetUsed || 0), budget_total: st.d.budget
    }
  }
  function addMin(hhmm, delta) {
    if (!hhmm) return "—"
    var p = String(hhmm).split(":"), m = (Number(p[0]) * 60 + Number(p[1]) + delta + 1440) % 1440
    var h = Math.floor(m / 60), mm = m % 60
    return (h < 10 ? "0" : "") + h + ":" + (mm < 10 ? "0" : "") + mm
  }
  function bare(c) { return String(c).normalize("NFD").replace(/[\u0300-\u036f]/g, "") }
  // Wide titles: letters spaced out, but only in scripts where a letter is
  // one code point that stands alone (Latin, Greek, Cyrillic, CJK, kana,
  // hangul). Arabic, Indic, Thai… would lose their shaping: left as they are,
  // and wideLS() gives them a little letterSpacing instead (none for Arabic
  // script, where any gap breaks the joins).
  function spaceable(s) { return /^[\u0000-\u02FF\u0370-\u03FF\u0400-\u052F\u1E00-\u1FFF\u2000-\u2BFF\u3000-\u30FF\u3400-\u4DBF\u4E00-\u9FFF\uAC00-\uD7AF\uF900-\uFAFF\uFF00-\uFFEF]*$/.test(String(s)) }
  function spaced(s) { s = String(s); return root.spaceable(s) ? Array.from(s).join(" ") : s }
  function wideLS(s) { s = String(s); return root.spaceable(s) || /[\u0600-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]/.test(s) ? 0 : Style.space(3) }

  // Typewriter text: set `full`, it writes itself.
  component TypeText: Text {
    id: tt
    property string full: ""
    property int shown: 0
    property int msPerChar: 28
    textFormat: Text.PlainText
    text: full.substring(0, shown) + (shown < full.length ? "▌" : "")
    font.family: root.mono
    color: root.fg
    onFullChanged: { shown = 0; typer.restart() }
    Timer { id: typer; interval: tt.msPerChar; repeat: true; onTriggered: { if (tt.shown < tt.full.length) tt.shown++; else stop() } }
  }

  // ================================================================ T-10
  readonly property int secsLeft: Number(st.d.secsToCutoff || 0)
  property bool pulse: true
  Timer { interval: 500; repeat: true; running: edge.shown && root.secsLeft <= 60; onTriggered: root.pulse = !root.pulse }

  OverlayWindow {
    id: edge
    shown: st.alive && st.phase === "ultimos"
    shownKeyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "monban-edge"
    mask: Region {}

    Rectangle {
      anchors.fill: parent
      color: "transparent"
      border.width: 2
      border.color: root.secsLeft <= 60 ? root.vermilion : root.driedBlood
      opacity: root.secsLeft <= 60 ? (root.pulse ? 1 : 0.55) : 1
    }
    // last ten seconds: the number, big, appearing dry and fading
    Text {
      id: bigDigit
      anchors.centerIn: parent
      visible: root.secsLeft <= 10 && root.secsLeft > 0
      textFormat: Text.PlainText
      text: String(root.secsLeft)
      font.family: root.mono
      font.pixelSize: parent.height * 0.12
      color: root.vermilion
      opacity: 0.7
      onTextChanged: { opacity = 0.7; fade.restart() }
      NumberAnimation { id: fade; target: bigDigit; property: "opacity"; to: 0; duration: 900; easing.type: Easing.OutCubic }
    }
  }


  // ================================================================ negotiation
  // Talk to Monban for minutes. The code computes the cap; the model only
  // picks within it. Usable before the cut (its own overlay) and after it
  // (inside the gate).
  property bool negotiating: false
  property int lastSeenNego: 0
  readonly property var nego: st.d.nego || ({ status: "idle" })
  readonly property bool negoPending: nego.status === "pending"

  IpcHandler {
    target: "monban"
    function negotiate(): void { root.openNego() }
    function onboard(): void { if (!st.alive) root.onboarding = true }
  }

  // ================================================================ first run
  // No service yet: Monban introduces himself and asks his questions. Shown
  // once by itself; after "Not now", only from the bar.
  readonly property string unitPath: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/systemd/user/monban.service"
  readonly property string seenPath: Quickshell.env("HOME") + "/.local/state/monban/onboarding-seen"
  property bool onboarding: false
  FileView { id: unitFile; path: root.unitPath; blockLoading: true; printErrors: false }
  FileView { id: seenFile; path: root.seenPath; blockLoading: true; printErrors: false }
  Timer {
    interval: 2500; running: true
    onTriggered: if (!st.alive && unitFile.text() === "" && seenFile.text() === "") root.onboarding = true
  }
  OverlayWindow {
    id: onboardWin
    shown: root.onboarding
    shownKeyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "monban-onboarding"
    Loader {
      anchors.fill: parent
      active: root.onboarding
      sourceComponent: Onboarding {
        service: root
        onFinished: root.onboarding = false
        onDismissed: {
          Quickshell.execDetached(["sh", "-c", "mkdir -p \"$(dirname \"$1\")\" && echo 1 > \"$1\"", "sh", root.seenPath])
          root.onboarding = false
        }
      }
      onLoaded: Qt.callLater(function() { item.forceActiveFocus() })
    }
  }
  function openNego() {
    if (!st.alive) return
    root.negotiating = true
    if (root.gateUp) root.panicStage = "nego"
    st.cmd(["nego-close"])          // clear the previous verdict
    root.lastSeenNego = Number((st.d.nego || {}).id || 0)
    root.revealed = 100000
    root.reaction = ""
    root.lastLen = 0
    root.vo(root.anger >= 6 ? "growl" : "hmm")
    greetT.restart()
  }
  Timer { id: greetT; interval: 700; onTriggered: root.babble(8) }
  function closeNego() {
    root.negotiating = false
    if (root.panicStage === "nego") { root.panicStage = ""; lockScreen.enter() }
  }
  // He reads as you type, mutters while he thinks, talks while he writes,
  // and reacts to the verdict according to how fed up he is.
  readonly property int anger: Number(st.d.negoAnger || 0)
  property int revealed: 100000          // chars of the newest reply shown
  property string reaction: ""            // the small sign under the mask
  property string maskOverride: ""
  property real lastHum: 0
  property int lastLen: 0
  property int lastTrigAt: -1
  property real eyes: 0

  onNegoChanged: {
    if (nego.status === "done" && Number(nego.id) > root.lastSeenNego) {
      root.lastSeenNego = Number(nego.id)
      thinkT.stop()
      root.revealed = 0
      revealT.restart()
      root.babble(Math.ceil(String(nego.reply || "").length / 4))
      root.reaction = ""
    }
  }
  Timer {
    id: revealT; interval: 32; repeat: true
    onTriggered: {
      var r = String(root.nego.reply || "")
      if (root.revealed < r.length) root.revealed += 1
      else { stop(); root.verdictReaction(root.nego) }
    }
  }
  function verdictReaction(n) {
    var hitv = Number(n.hit || 0), ang = Number(n.anger || 0)
    if (n.verdict === "grant") { root.play("seal"); root.voAny(["ok", "yield"]); root.reaction = "許" }
    else if (n.verdict === "partial") { root.play("seal"); root.voAny(["yield", "hmm"]); root.reaction = "半" }
    else if (hitv >= 9 || ang >= 8) { root.play("shing"); root.reaction = "怒"; furyT.restart() }
    else if (hitv >= 6 || ang >= 5) { root.voAny(["liar", "no", "tch"]); root.play("taiko"); root.shake(10); root.hit(0.18); root.reaction = "否" }
    else { root.voAny(["no", "tch", "laugh"]); root.reaction = "否" }
    if (Number(st.d.negoAttempts || 0) >= Number(st.d.negoMax || 3)) laughT.restart()
  }
  // the sword is out; then the shout
  Timer { id: furyT; interval: 700
    onTriggered: { root.voAny(["kiai", "fool"]); root.play("taiko"); root.shake(28); root.hit(0.45); root.maskOverride = "mask/mask_close_40"; unFury.restart() } }
  Timer { id: unFury; interval: 1600; onTriggered: root.maskOverride = "" }
  Timer { id: laughT; interval: 2600; onTriggered: root.vo("laugh") }

  function startThinking() {
    root.reaction = "考"
    root.vo("think")
    thinkT.interval = 2600
    thinkT.restart()
  }
  // while he deliberates: muttering, and growling if he is already angry
  Timer { id: thinkT; repeat: true
    onTriggered: { if (root.anger >= 6 && Math.random() < 0.5) root.vo("growl"); else root.babble(3 + Math.floor(Math.random() * 4)); interval = 2200 + Math.random() * 1800 } }

  // he reads over your shoulder
  function watchTyping(t) {
    root.eyes = 1; eyesBack.restart()
    if (t.length < root.lastLen) { root.lastLen = t.length; return }
    root.lastLen = t.length
    var now = Date.now()
    if (now - root.lastHum < 2000) return
    var low = t.toLowerCase()
    var m = root.watchRe ? low.match(root.watchRe) : null
    if (m) {
      var at = low.lastIndexOf(m[1])
      if (at !== root.lastTrigAt) {
        root.lastTrigAt = at; root.lastHum = now
        root.voAny(root.anger >= 6 ? ["tch", "laugh"] : ["notice", "hmm"])
        root.reaction = "!"; root.shake(4)
        return
      }
    }
    if (low.endsWith(" ") && Math.random() < 0.16) {
      root.lastHum = now
      root.vo(root.anger >= 6 ? "growl" : "hmm")
      root.reaction = "…"
    }
  }
  Timer { id: eyesBack; interval: 90; onTriggered: root.eyes = 0 }
  // the excuse stems he listens for, per language (lines.json "watch_words")
  readonly property var watchFallback: ["trabaj", "chamba", "solo ", "nomás", "nada más", "porfa", "por favor", "juego", "jugar", "serie", "video", "ya casi", "tantito", "un rato", "ratito", "te lo juro", "prometo", "urgente", "importante", "pendiente", "ya merito", "último", "ultimo"]
  readonly property var watchRe: {
    var w = lines.list("watch_words")
    if (!w.length) w = root.watchFallback
    var parts = []
    for (var i = 0; i < w.length; i++) {
      var x = String(w[i] || "").toLowerCase()
      if (x !== "") parts.push(x.replace(/[.*+?^${}()|[\]\\\/]/g, "\\$&"))
    }
    return parts.length ? new RegExp("(" + parts.join("|") + ")\\S*\\s*$") : null
  }

  // The view itself always holds the keyboard (a FocusScope): Esc closes it
  // even when the input is hidden (no attempts left) or disabled (he is
  // thinking), and typing anywhere lands in the input when it can take it.
  component NegoView: FocusScope {
    id: nv
    anchors.fill: parent
    property string greeting: ""
    readonly property bool canType: inputBox.visible && input.enabled
    function focusInput() { if (nv.canType) input.forceActiveFocus(); else nv.forceActiveFocus() }
    onCanTypeChanged: if (nv.visible) Qt.callLater(nv.focusInput)
    Component.onCompleted: greeting = lines.pick("negotiation.open." + (st.d.negoStage || "evening"), root.vars()) || lines.t("fallback.nego")

    readonly property int cap: Number(st.d.negoCap || 0)
    readonly property int attempts: Number(st.d.negoAttempts || 0)
    readonly property int maxAttempts: Number(st.d.negoMax || 3)
    readonly property var log: st.d.negoLog || []
    readonly property string seal: root.revealed < String(root.nego.reply || "").length || root.nego.status !== "done" ? ""
      : root.nego.verdict === "grant" ? "許" : root.nego.verdict === "partial" ? "半" : "否"
    readonly property string angerWord: lines.t(root.anger >= 8 ? "nego.anger.furious" : root.anger >= 6 ? "nego.anger.angry" : root.anger >= 3 ? "nego.anger.annoyed" : "nego.anger.calm")

    Rectangle { anchors.fill: parent; color: root.bg; opacity: root.gateUp ? 1 : 0.98 }
    // his temper tints the room
    Rectangle { anchors.fill: parent; color: root.vermilion; opacity: Math.min(0.6, root.flash + root.anger * 0.008) }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: nv.focusInput() }
    DemoBadge {}

    // always there, always clickable
    Rectangle {
      anchors.top: parent.top; anchors.right: parent.right
      anchors.topMargin: Style.space(24); anchors.rightMargin: Style.space(32)
      width: closeText.implicitWidth + Style.space(32); height: Style.space(44)
      color: closeMouse.containsMouse ? Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.12) : "transparent"
      border.width: 1; border.color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.45)
      z: 50
      Text {
        id: closeText
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: "✕  " + lines.t("nego.closeButton")
        font.family: root.mono; font.pixelSize: Style.font.body; color: root.fg
      }
      MouseArea { id: closeMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.closeNego() }
    }

    Row {
      anchors.centerIn: parent
      spacing: parent.width * 0.04
      transform: Translate { x: root.shakeX }

      Column {
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(14)
        AsciiArt {
          id: nmask
          anchors.horizontalCenter: parent.horizontalCenter
          art: root.maskOverride !== "" ? root.maskOverride
             : root.nego.status === "done" && root.revealed >= String(root.nego.reply || "").length && root.nego.verdict === "grant" ? "mask/mask_respect_40"
             : root.anger >= 4 ? "mask/mask_angry_40" : "mask/mask_watching_40"
          cell: 18
          eyesOff: root.eyes
          fg: root.fg; muted: root.muted; accent: root.accent
        }
        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: root.reaction
          font.family: root.serif; font.weight: Font.Black; font.pixelSize: Style.font.displayLarge
          color: root.reaction === "許" || root.reaction === "半" ? root.fg : root.vermilion
          opacity: root.reaction === "" ? 0 : 1
        }
        // how fed up he is
        Column {
          anchors.horizontalCenter: parent.horizontalCenter
          spacing: Style.space(4)
          Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Style.space(4)
            Text { textFormat: Text.PlainText; text: "怒"; font.family: root.serif; font.pixelSize: Style.font.body * 1.4; color: root.anger >= 6 ? root.vermilion : root.muted }
            Repeater {
              model: 10
              Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: Style.space(12); height: Style.space(18)
                color: index < root.anger ? (index >= 7 ? root.vermilion : index >= 4 ? root.driedBlood : root.fg) : "transparent"
                border.width: 1; border.color: root.muted
              }
            }
          }
          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText; text: nv.angerWord
            font.family: root.mono; font.pixelSize: Style.font.caption; color: root.anger >= 6 ? root.vermilion : root.muted
          }
        }
      }

      Column {
        width: Math.min(nv.width * 0.5, Style.space(900))
        spacing: Style.space(16)

        Text {
          textFormat: Text.PlainText
          text: "問   " + root.spaced(lines.t("nego.title"))
          font.family: root.mono; font.pixelSize: Style.font.body * 1.3; color: root.accent
          font.letterSpacing: root.wideLS(lines.t("nego.title"))
        }
        Text {
          width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText
          text: nv.cap > 0
            ? lines.t("nego.cap", { cap: nv.cap, left: (st.d.budget || 0) - (st.d.budgetUsed || 0), attempt: Math.min(nv.attempts + 1, nv.maxAttempts), max: nv.maxAttempts })
            : lines.t("nego.noMinutes")
          font.family: root.mono; font.pixelSize: Style.font.body; color: root.muted
        }
        Text {
          width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText
          text: lines.t("nego.rules")
          font.family: root.mono; font.pixelSize: Style.font.caption; color: root.muted
        }

        Rectangle { width: parent.width; height: 1; color: root.muted; opacity: 0.3 }

        Column {
          width: parent.width
          spacing: Style.space(10)
          Text {
            width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText
            visible: nv.log.length === 0
            text: "門  " + nv.greeting
            font.family: root.mono; font.pixelSize: Style.font.body * 1.2; color: root.fg
          }
          Repeater {
            model: nv.log.slice(-3)
            Column {
              width: parent.width
              spacing: Style.space(4)
              readonly property bool newest: index === Math.min(nv.log.length, 3) - 1
              readonly property string reply: newest ? String(modelData.reply).substring(0, root.revealed) : String(modelData.reply)
              readonly property bool typing: newest && root.revealed < String(modelData.reply).length
              Text {
                width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText
                text: "›  " + modelData.text
                font.family: root.mono; font.pixelSize: Style.font.body; color: root.muted
              }
              Text {
                width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText
                text: "門  " + parent.reply + (parent.typing ? "▌" : (modelData.minutes ? "   " + lines.t("unit.plusMinParen", { n: modelData.minutes }) : ""))
                font.family: root.mono; font.pixelSize: Style.font.body * 1.2
                color: modelData.verdict === "deny" ? root.vermilion : root.fg
              }
            }
          }
          Text {
            visible: root.negoPending
            textFormat: Text.PlainText
            property int dots: 1
            text: "門  " + (root.anger >= 6 ? "‥ " : "") + ".".repeat(dots)
            font.family: root.mono; font.pixelSize: Style.font.body * 1.2; color: root.anger >= 6 ? root.vermilion : root.muted
            Timer { running: root.negoPending; interval: 350; repeat: true; onTriggered: parent.dots = parent.dots % 3 + 1 }
          }
        }

        Text {
          visible: nv.seal !== ""
          textFormat: Text.PlainText
          text: nv.seal + (root.nego.minutes ? "   " + lines.t("unit.plusMin", { n: root.nego.minutes }) : "")
          font.family: root.serif; font.weight: Font.Black; font.pixelSize: Style.font.displayLarge * 1.4
          color: root.nego.verdict === "deny" ? root.vermilion : root.fg
        }

        Rectangle {
          id: inputBox
          width: parent.width; height: Style.space(48)
          color: "transparent"; border.width: 1
          border.color: root.anger >= 6 ? root.vermilion : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.35)
          visible: nv.cap > 0 && nv.attempts < nv.maxAttempts
          TextInput {
            id: input
            anchors.fill: parent; anchors.margins: Style.space(12)
            verticalAlignment: TextInput.AlignVCenter
            font.family: root.mono; font.pixelSize: Style.font.body * 1.15
            color: root.fg
            maximumLength: 600
            enabled: !root.negoPending && root.revealed >= String(root.nego.reply || "").length
            focus: true
            Text {
              anchors.verticalCenter: parent.verticalCenter
              visible: input.text === ""
              textFormat: Text.PlainText
              text: lines.t("nego.placeholder")
              font: input.font; color: root.muted
            }
            Keys.onPressed: function(ev) {
              if (root.demoKey(ev)) return
              if (ev.key === Qt.Key_Escape) { ev.accepted = true; root.closeNego() }
            }
            onTextChanged: root.watchTyping(text)
            onAccepted: { if (text.trim() !== "") { st.cmd(["plea"].concat(text.trim().split(/\s+/))); text = ""; root.startThinking() } }
          }
        }
        Text {
          textFormat: Text.PlainText
          text: lines.t("nego.close")
          font.family: root.mono; font.pixelSize: Style.font.caption; color: root.muted
        }
      }
    }
    // reached when the input can't take the key (hidden, disabled, unfocused)
    Keys.onPressed: function(ev) {
      if (root.demoKey(ev)) return
      if (ev.key === Qt.Key_Escape) { ev.accepted = true; root.closeNego(); return }
      if (nv.canType && !input.activeFocus && ev.text && ev.text.length > 0 && ev.text.charCodeAt(0) >= 32
          && !(ev.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
        input.forceActiveFocus()
        input.insert(input.cursorPosition, ev.text)
        ev.accepted = true
      }
    }
  }

  OverlayWindow {
    id: negoWin
    shown: root.negotiating && !root.gateUp && st.alive
    shownKeyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "monban-nego"
    NegoView { id: negoFree; onVisibleChanged: if (visible) focusInput() }
    onShownChanged: if (shown) Qt.callLater(function() { negoFree.focusInput() })
  }

  // ================================================================ gate
  readonly property bool gateUp: (st.alive && st.phase === "cerrado") || st.lockedStale
  // "" lock | "confess" | "wait" | "done"
  property string panicStage: ""
  property bool cutting: false
  property real cutMs: 0

  onGateUpChanged: {
    if (!gateUp) { panicStage = ""; cutting = false; negotiating = false; return }
    // the cut happens once a night, only when the gate has just come down
    var cutAt = st.d.cutAt ? new Date(st.d.cutAt).getTime() : 0
    panicStage = (st.d.panicWaitLeft !== null && st.d.panicWaitLeft !== undefined) ? "wait" : ""
    if (panicStage === "wait") waitScreen.enter()
    else if (cutAt && Date.now() - cutAt < 20000) startCut()
    else lockScreen.enter()
  }

  function startCut() {
    cutting = true
    cutMs = -180
    cutAnim.restart()
  }
  NumberAnimation {
    id: cutAnim
    target: root; property: "cutMs"; from: -180; to: 6400; duration: 6580
    onStarted: soundTimer.restart()
    onFinished: { root.cutting = false; lockScreen.enter() }
  }
  Timer { id: soundTimer; interval: 180; onTriggered: { root.play("shing"); defeatTimer.restart() } }   // 180 ms of silence first
  Timer { id: defeatTimer; interval: 2020; onTriggered: { root.play("defeat"); laughAfter.restart() } }
  Timer { id: laughAfter; interval: 5000; onTriggered: root.vo("laugh") }

  // the other monitors go black and swallow the mouse while the gate is up
  Variants {
    model: Quickshell.screens
    PanelWindow {
      required property var modelData
      screen: modelData
      visible: root.gateUp && !!gate.targetScreen && modelData.name !== gate.targetScreen.name
      anchors { top: true; bottom: true; left: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      WlrLayershell.namespace: "monban-gate-blackout"
      color: "black"
      MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText; text: "閂"
        font.family: root.serif; font.pixelSize: parent.height * 0.08; color: root.driedBlood
      }
    }
  }

  OverlayWindow {
    id: gate
    shown: root.gateUp
    shownKeyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "monban-gate"

    Rectangle {
      id: surface
      anchors.fill: parent
      color: root.bg

      property string sentence: ""
      property string typed: ""
      property bool typo: false

      MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: true }

      // ----------------------------------------------------------- the cut
      Canvas {
        id: cutCanvas
        anchors.fill: parent
        visible: root.cutting
        property real ms: root.cutMs
        onMsChanged: requestPaint()
        onPaint: {
          var ctx = getContext("2d"); ctx.reset()
          var W = width, H = height, cx = W / 2, cy = H / 2
          var t = ms
          if (t < 0) return                                       // frozen silence
          var ang = -24 * Math.PI / 180                          // slash rises to the right
          var dx = Math.cos(ang), dy = Math.sin(ang), L = Math.hypot(W, H)
          // the slash: top-right → bottom-left over 180 ms, flash at 180–250
          if (t < 250) {
            var p = Math.min(1, t / 180)
            var x0 = cx + dx * L / 2, y0 = cy + dy * L / 2
            var x1 = x0 - dx * L * p, y1 = y0 - dy * L * p
            ctx.strokeStyle = t < 180 ? root.fg : root.vermilion
            ctx.lineWidth = t < 180 ? 3 : 10
            ctx.beginPath(); ctx.moveTo(x0, y0); ctx.lineTo(x1, y1); ctx.stroke()
            return
          }
          if (t >= 1620) return                                   // black
          // 斬, split along the cut
          var size = H * 0.6
          var slide = t < 760 ? 0 : Math.min(1, (t - 760) / 400)
          var alpha = t < 1160 ? 1 : Math.max(0, 1 - (t - 1160) / 460)
          ctx.globalAlpha = alpha
          ctx.font = "900 " + Math.round(size) + "px \"" + root.serif + "\""
          ctx.textAlign = "center"; ctx.textBaseline = "middle"
          for (var half = 0; half < 2; half++) {
            ctx.save()
            ctx.beginPath()
            var sgn = half === 0 ? -1 : 1                         // 0 = upper piece
            ctx.moveTo(cx + dx * L, cy + dy * L)
            ctx.lineTo(cx - dx * L, cy - dy * L)
            ctx.lineTo(cx - dx * L, cy - dy * L + sgn * L * 2)
            ctx.lineTo(cx + dx * L, cy + dy * L + sgn * L * 2)
            ctx.closePath()
            ctx.clip()
            var ox = half === 0 ? -0.04 * W : 0.01 * W
            var oy = half === 0 ? 0.02 * H : -0.005 * H
            ctx.fillStyle = root.vermilion
            ctx.fillText("斬", cx + ox * slide, cy + oy * slide)
            ctx.restore()
          }
          // a thread of fg crossing the kanji at 670–760
          if (t >= 670 && t < 880) {
            ctx.globalAlpha = alpha * (t < 760 ? 1 : 1 - (t - 760) / 120)
            ctx.strokeStyle = root.fg; ctx.lineWidth = 2
            ctx.beginPath(); ctx.moveTo(cx + dx * size * 0.7, cy + dy * size * 0.7); ctx.lineTo(cx - dx * size * 0.7, cy - dy * size * 0.7); ctx.stroke()
          }
        }
      }
      // the souls moment: HAS PERDIDO rises out of the black, holds, sinks
      Column {
        anchors.centerIn: parent
        spacing: Style.space(28)
        visible: root.cutting && root.cutMs >= 2020
        opacity: root.cutMs < 3400 ? Math.max(0, (root.cutMs - 2020) / 1380)
               : root.cutMs < 5400 ? 1 : Math.max(0, 1 - (root.cutMs - 5400) / 1000)
        scale: 0.97 + 0.03 * Math.min(1, Math.max(0, (root.cutMs - 2020) / 4000))
Text {
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: lines.t("gate.lost")
          font.family: root.serif; font.weight: Font.Black
          font.pixelSize: surface.height * 0.13; font.letterSpacing: surface.height * 0.13 * 0.12
          color: root.vermilion
        }
        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: root.spaced(lines.t("gate.nightWon"))
          font.family: root.mono; font.pixelSize: Style.font.body * 1.3
          font.letterSpacing: root.wideLS(lines.t("gate.nightWon"))
          color: root.muted
        }
      }
      Text {
        id: caption
        visible: root.cutting && root.cutMs >= 250 && root.cutMs < 1620
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * 0.84
        textFormat: Text.PlainText
        onVisibleChanged: if (visible) text = lines.pick("escalation.t0_caption", root.vars()) || lines.t("fallback.cut")
        font.family: root.mono; font.pixelSize: Style.font.body * 1.4
        color: root.muted
      }

      // ----------------------------------------------------------- lock
      Item {
        id: lockScreen
        anchors.fill: parent
        visible: !root.cutting && root.panicStage === ""
        focus: visible

        function enter() {
          monLine.full = lines.pick("lock.lines", root.vars()) || lines.t("fallback.lock")
          lockScreen.forceActiveFocus()
        }
        Keys.onPressed: function(ev) {
          ev.accepted = true
          if (root.demoKey(ev)) return
          if (ev.key === Qt.Key_P) { if (st.d.panicUsed) root.refusePanic(); else root.beginConfession() }
          else if (ev.key === Qt.Key_N) root.openNego()
        }

        Text {
          x: Style.space(32); y: Style.space(24)
          textFormat: Text.PlainText; text: "門番"
          font.family: root.mono; font.pixelSize: Style.font.body * 1.2; color: root.muted
        }
        Text {
          anchors.right: parent.right; anchors.rightMargin: Style.space(32); y: Style.space(24)
          textFormat: Text.PlainText
          text: { st.nowSec; return Qt.formatDateTime(new Date(), "ddd dd · HH:mm") }
          font.family: root.mono; font.pixelSize: Style.font.body * 1.2; color: root.muted
        }

        Column {
          anchors.centerIn: parent
          anchors.verticalCenterOffset: -parent.height * 0.04
          spacing: Style.space(26)

Text {
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: lines.t("gate.lost")
          font.family: root.serif; font.weight: Font.Black
          font.pixelSize: lockScreen.height * 0.06; font.letterSpacing: lockScreen.height * 0.06 * 0.12
          color: root.vermilion
        }
          AsciiArt {
            id: mask
            anchors.horizontalCenter: parent.horizontalCenter
            art: lockScreen.height > 1000 ? "mask/mask_watching" : "mask/mask_watching_40"
            cell: lockScreen.height > 1000 ? 22 : 18
            family: root.mono
            fg: root.fg; muted: root.muted; accent: root.accent
          }
          // blink: every 7–19 s the eyes go out for 120 ms
          Timer {
            id: blink; running: lockScreen.visible; repeat: false
            interval: 7000 + Math.random() * 12000
            onTriggered: { mask.eyesOff = 1; unblink.start() }
          }
          Timer { id: unblink; interval: 120; onTriggered: { mask.eyesOff = 0; blink.interval = 7000 + Math.random() * 12000; blink.restart() } }

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: "閂   " + root.spaced(lines.t("gate.closedUntil", { wake: st.d.wakeHM || "—" }))
            font.family: root.mono; font.pixelSize: Style.font.body * 1.5
            font.letterSpacing: root.wideLS(lines.t("gate.closedUntil"))
            color: root.fg
          }
          TypeText {
            id: monLine
            anchors.horizontalCenter: parent.horizontalCenter
            font.pixelSize: Style.font.body * 1.35
            color: root.fg
          }
          // a new line every 45 s; now and then he says it out loud
          Timer { running: lockScreen.visible; interval: 45000; repeat: true
            onTriggered: {
              monLine.full = lines.pick("lock.lines", root.vars()) || monLine.full
              if (Math.random() < 0.33) root.vo("sleep")
            } }
          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: lines.t(st.d.panicUsed ? "gate.keysNoPanic" : "gate.keys")
            font.family: root.mono; font.pixelSize: Style.font.body
            color: root.muted
          }
        }

        Text {
          x: Style.space(32); anchors.bottom: parent.bottom; anchors.bottomMargin: Style.space(24)
          textFormat: Text.PlainText
          text: lines.t("gate.footer", { streak: st.d.streak || 0, used: st.d.budgetUsed || 0, total: st.d.budget || 0 })
          font.family: root.mono; font.pixelSize: Style.font.body; color: root.muted
        }
      }

      // ----------------------------------------------------------- panic a: confession
      Item {
        id: confess
        anchors.fill: parent
        visible: root.panicStage === "confess"
        focus: visible

        // Keys that reach the page itself (the input has lost focus): Esc
        // still regrets, anything else puts the focus back in the input.
        Keys.onPressed: function(ev) {
          ev.accepted = true
          if (root.demoKey(ev)) return
          if (ev.key === Qt.Key_Escape) { root.cancelPanic(); return }
          confessInput.forceActiveFocus()
        }
        // One letter right: it costs. Called once per committed character.
        function rightChar(want) {
          surface.typed += want
          // every letter costs: the glass splits under a deep blow
          root.play("crack_" + (1 + Math.floor(Math.random() * 4)))
          var pr = surface.typed.length / surface.sentence.length
          root.shake(2 + 7 * pr)
          if (pr >= 0.25 && confess.said < 1) { confess.said = 1; root.vo("hmm") }
          else if (pr >= 0.5 && confess.said < 2) { confess.said = 2; root.voAny(["laugh", "notice"]) }
          else if (pr >= 0.8 && confess.said < 3) { confess.said = 3; root.vo("laugh") }
          if (surface.typed === surface.sentence) {
            root.play("glass_big")
            root.hit(0.5)
            root.shake(30)
            sealed.visible = true
            finalLaugh.start()
            toWait.start()
          }
        }
        function wrongChar(c) {
          surface.typo = true
          badChar.text = c
          root.voAny(["laugh", "tch"])
          typoLine.text = lines.pick("panic.typo", root.vars()) || lines.t("fallback.typo")
          typoTimer.start()
        }
        // what the input holds is always exactly what counts
        property bool syncing: false
        function sync() {
          confess.syncing = true
          confessInput.text = surface.typed
          confessInput.cursorPosition = confessInput.text.length
          confess.syncing = false
        }
        readonly property bool cjk: ["ja", "zh-CN", "zh-TW", "ko"].indexOf(lines.code) >= 0
        // committed text from the keyboard or an input method (Japanese,
        // Chinese, Korean…), compared against the sentence letter by letter
        function commit(t) {
          if (confess.syncing) return
          var prev = surface.typed
          if (surface.typo || prev === surface.sentence) { confess.sync(); return }
          if (t.length < prev.length) { surface.typed = prev.slice(0, t.length); confess.sync(); return }
          var added = t.substring(prev.length)
          // a jump of several letters at once is a paste, unless an input
          // method just committed a whole word
          if (added.length > 4 && !confess.cjk) { confess.sync(); confess.wrongChar(""); return }
          for (var i = 0; i < added.length; i++) {
            var c = added.charAt(i)
            var want = surface.sentence.charAt(surface.typed.length)
            if (want === "") break
            // dead keys may arrive bare: accept the bare letter for an accented one
            if (c === want || root.bare(c) === root.bare(want)) {
              confess.rightChar(want)
              if (surface.typed === surface.sentence) break
            } else { confess.wrongChar(c); break }
          }
          confess.sync()
        }
        Timer { id: typoTimer; interval: 400; onTriggered: { surface.typed = ""; surface.typo = false; badChar.text = ""; confess.sync() } }
        property int said: 0
        onVisibleChanged: if (visible) said = 0
        Timer { id: finalLaugh; interval: 900; onTriggered: { root.vo("laugh"); root.play("seal") } }
        // the heart speeds up as the sentence fills
        Timer {
          running: confess.visible && surface.typed.length > 0
          repeat: true
          interval: Math.max(380, 1300 - 900 * loss.progress)
          onTriggered: { root.play("heart"); beat.restart() }
        }
        property real pulse: 0
        NumberAnimation { id: beat; target: confess; property: "pulse"; from: 1; to: 0; duration: 500; easing.type: Easing.OutQuad }
        Rectangle { anchors.fill: parent; color: root.vermilion; opacity: Math.min(0.5, root.flash + loss.progress * (0.06 + 0.1 * confess.pulse)); z: -1 }
        transform: Translate { x: root.shakeX }
        Timer { id: toWait; interval: 1800; onTriggered: { sealed.visible = false; st.cmd(["panic-start"]); root.panicStage = "wait"; waitScreen.enter() } }

        Text {
          id: rajaste
          x: parent.width * 0.06; y: parent.height * 0.06
          textFormat: Text.PlainText
          text: lines.t("panic.title")
          font.family: root.serif; font.weight: Font.Black
          font.pixelSize: parent.height * 0.1; font.letterSpacing: parent.height * 0.012
          color: root.vermilion
        }
        AsciiArt {
          id: cracked
          x: parent.width * 0.06; y: parent.height * 0.3
          art: "mask/mask_cracked_40"
          cell: 18
          fg: root.fg; muted: root.muted; accent: root.accent
        }
        // ---- what you are about to throw away
        Column {
          id: loss
          x: cracked.x + cracked.width + parent.width * 0.05
          y: parent.height * 0.24
          width: parent.width - x - parent.width * 0.06
          spacing: Style.space(18)
          readonly property real progress: surface.sentence.length ? surface.typed.length / surface.sentence.length : 0
          readonly property int streak: Number(st.d.streak || 0)
          readonly property int boxes: Math.min(streak, 30)
          readonly property int brokenCount: Math.ceil(boxes * progress)
          property int heardBroken: 0
          onBrokenCountChanged: {
            if (brokenCount > heardBroken) root.play(brokenCount === boxes ? "glass_big" : "glass_" + (1 + Math.floor(Math.random() * 3)))
            heardBroken = brokenCount
          }

          TypeText { id: intro; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: Style.font.body * 1.2 }

          // 1) the road (everything measured as the lock time)
          Column {
            id: roadCol
            width: parent.width
            spacing: Style.space(6)
            function night(hhmm) { if (!hhmm) return 0; var p = String(hhmm).split(":"); return (Number(p[0]) * 60 + Number(p[1]) + 720) % 1440 }
            readonly property int start: night(st.d.baselineCutoff || st.d.cutoffHM)
            readonly property int today: night(st.d.cutoffHM)
            readonly property int goal: night(st.d.goalCutoffHM)
            readonly property int walked: Math.max(0, start - today)
            readonly property int total: Math.max(1, start - goal)
            readonly property real frac: Math.max(0, Math.min(1, walked / total))
            Text {
              textFormat: Text.PlainText
              text: lines.t("panic.road.title")
              font.family: root.mono; font.pixelSize: Style.font.body; font.letterSpacing: 3; color: root.muted
            }
            Item {
              width: parent.width; height: Style.space(30)
              Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 2; color: root.muted; opacity: 0.5 }
              Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width * roadCol.frac; height: 4; color: root.fg }
              Rectangle {
                x: parent.width * roadCol.frac - width / 2; anchors.verticalCenter: parent.verticalCenter
                width: Style.space(16); height: width; radius: width / 2; color: root.vermilion
              }
            }
            Item {
              width: parent.width; height: roadL.height
              Text { id: roadL; textFormat: Text.PlainText; text: lines.t("panic.road.start", { time: st.d.baselineCutoff || "—" }); font.family: root.mono; font.pixelSize: Style.font.body; color: root.muted }
              Text { anchors.horizontalCenter: parent.horizontalCenter; textFormat: Text.PlainText; text: lines.t("panic.road.today", { time: st.d.cutoffHM || "—" }); font.family: root.mono; font.pixelSize: Style.font.body; color: root.vermilion }
              Text { anchors.right: parent.right; textFormat: Text.PlainText; text: lines.t("panic.road.goal", { time: st.d.goalCutoffHM || "—" }); font.family: root.mono; font.pixelSize: Style.font.body; color: root.muted }
            }
            Text {
              width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText
              text: lines.t("panic.road.walked", { walked: roadCol.walked, total: roadCol.total })
              font.family: root.mono; font.pixelSize: Style.font.body; color: root.fg
            }
          }

          // 2) the streak, cracking letter by letter
          Column {
            width: parent.width
            spacing: Style.space(6)
            Text {
              textFormat: Text.PlainText
              text: lines.t("panic.streak.title")
              font.family: root.mono; font.pixelSize: Style.font.body; font.letterSpacing: 3; color: root.muted
            }
            Row {
              spacing: Style.space(6)
              visible: loss.streak > 0
              Repeater {
                model: Math.min(loss.streak, 30)
                Text {
                  textFormat: Text.PlainText
                  readonly property bool broken: index >= Math.min(loss.streak, 30) - Math.ceil(Math.min(loss.streak, 30) * loss.progress)
                  text: broken ? "✕" : "■"
                  font.family: root.mono; font.pixelSize: Style.font.body * 2
                  color: broken ? root.vermilion : root.fg
                }
              }
            }
            Text {
              textFormat: Text.PlainText
              text: loss.streak > 0 ? lines.t(loss.streak === 1 ? "panic.streak.one" : "panic.streak.other", { n: loss.streak })
                                    : lines.t("panic.streak.none")
              font.family: root.mono; font.pixelSize: Style.font.body; color: root.fg
            }
          }

          // 3) the last nights
          Column {
            width: parent.width
            spacing: Style.space(3)
            Text {
              textFormat: Text.PlainText
              text: lines.t("panic.nights.title")
              font.family: root.mono; font.pixelSize: Style.font.body; font.letterSpacing: 3; color: root.muted
            }
            Repeater {
              model: (st.d.history || []).slice(-7)
              Text {
                textFormat: Text.PlainText
                readonly property var n: modelData
                readonly property string day: Qt.formatDate(new Date(n.night + "T12:00:00"), "ddd dd")
                text: lines.t("panic.nights.row", { day: day, cutoff: n.cutoff || "—", seen: n.lastSeen || "—",
                      status: n.complied === null ? lines.t("panic.nights.none") : n.panic ? "✕ " + lines.t("panic.nights.broken") : n.complied ? "✓" : "✕ " + lines.t("panic.nights.late", { min: n.lateMin }) })
                font.family: root.mono; font.pixelSize: Style.font.body
                color: n.complied === false ? root.vermilion : root.fg
              }
            }
            Text {
              textFormat: Text.PlainText
              text: lines.t("panic.nights.today", { cutoff: st.d.cutoffHM || "—" })
              font.family: root.mono; font.pixelSize: Style.font.body; font.bold: true
              color: root.vermilion
              opacity: 0.75 + 0.25 * loss.progress
            }
          }
        }

        Column {
          x: parent.width * 0.06
          anchors.bottom: parent.bottom; anchors.bottomMargin: parent.height * 0.08
          width: parent.width * 0.88
          spacing: Style.space(14)
          Rectangle { width: parent.width; height: 1; color: root.muted; opacity: 0.4 }
          Row {
            spacing: Style.space(16)
            Text {
              textFormat: Text.PlainText; text: surface.sentence
              font.family: root.mono; font.pixelSize: Style.font.body * 1.3; color: root.fg
            }
            Text { id: sealed; visible: false; textFormat: Text.PlainText; text: "破"; font.family: root.serif; font.pixelSize: Style.font.body * 1.8; color: root.vermilion }
          }
          Row {
            // the real input (so input methods work); styled as the typed line
            TextInput {
              id: confessInput
              width: Math.max(contentWidth, Style.space(2))
              font.family: root.mono; font.pixelSize: Style.font.body * 1.3; color: root.accent
              cursorVisible: false
              selectByMouse: false
              persistentSelection: false
              readOnly: surface.typed === surface.sentence && surface.sentence !== ""
              inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
              onTextChanged: confess.commit(text)
              Keys.onPressed: function(ev) {
                if (root.demoKey(ev)) return
                if (ev.key === Qt.Key_Escape) { ev.accepted = true; root.cancelPanic(); return }
                // no paste, no shortcuts, no moving the cursor back into the text
                var ctrl = ev.modifiers & (Qt.ControlModifier | Qt.MetaModifier)
                if (ctrl || (ev.key === Qt.Key_Insert && (ev.modifiers & Qt.ShiftModifier)) || ev.key === Qt.Key_Paste
                    || [Qt.Key_Left, Qt.Key_Right, Qt.Key_Up, Qt.Key_Down, Qt.Key_Home, Qt.Key_End, Qt.Key_Delete, Qt.Key_Tab, Qt.Key_Backtab].indexOf(ev.key) >= 0) {
                  ev.accepted = true; return
                }
                if (surface.typo) ev.accepted = true
              }
              // middle-click (primary selection) paste and mouse selection never reach it
              MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: confessInput.forceActiveFocus() }
            }
            Text {
              id: badChar
              textFormat: Text.PlainText; text: ""
              font.family: root.mono; font.pixelSize: Style.font.body * 1.3; color: root.vermilion
            }
            Text {
              textFormat: Text.PlainText; text: surface.typo ? "" : "_"
              font.family: root.mono; font.pixelSize: Style.font.body * 1.3; color: root.accent
            }
          }
          Text {
            id: typoLine
            textFormat: Text.PlainText; text: ""
            font.family: root.mono; font.pixelSize: Style.font.body; color: root.vermilion
          }
          Item {
            width: parent.width; height: hintL.height
            Text {
              id: hintL
              textFormat: Text.PlainText
              text: lines.t("panic.hint", { typed: surface.typed.length, total: surface.sentence.length })
              font.family: root.mono; font.pixelSize: Style.font.body; color: root.muted
            }
            Text {
              anchors.right: parent.right
              textFormat: Text.PlainText; text: lines.t("panic.regret")
              font.family: root.mono; font.pixelSize: Style.font.body; color: root.muted
            }
          }
        }
      }

      // ----------------------------------------------------------- panic b: the wait
      Item {
        id: waitScreen
        anchors.fill: parent
        visible: root.panicStage === "wait" || root.panicStage === "done"
        focus: visible
        property var waitLines: []
        property int lastAt: -1

        function enter() { lastAt = -1; waitLines = lines.list("panic.wait"); waitLine.full = ""; waitScreen.forceActiveFocus() }
        Keys.onPressed: function(ev) {
          ev.accepted = true
          if (root.demoKey(ev)) return
          if (ev.key === Qt.Key_Escape && root.panicStage === "wait") root.cancelPanic()
        }

        readonly property int total: Number(st.d.panicWaitTotal || 300)
        readonly property int waitLeft: st.d.panicWaitLeft === null || st.d.panicWaitLeft === undefined ? total : Number(st.d.panicWaitLeft)
        readonly property int elapsed: total - waitLeft
        onElapsedChanged: {
          if (!visible) return
          // the line whose `at` was most recently passed (random among equals)
          var best = -1, cands = []
          for (var i = 0; i < waitLines.length; i++) {
            var at = Number(waitLines[i].at || 0)
            if (at <= elapsed && at > best) { best = at; cands = [waitLines[i]] }
            else if (at === best) cands.push(waitLines[i])
          }
          if (best >= 0 && best !== lastAt && cands.length) {
            lastAt = best
            var c = cands[Math.floor(Math.random() * cands.length)]
            var f = lines.fill(c.text, root.vars())
            if (f) waitLine.full = f
          }
          if (waitLeft === 0 && root.panicStage === "wait") {
            root.panicStage = "done"
            root.play("shing")
            root.vo("laugh")
            waitLine.full = lines.pick("panic.done", root.vars()) || lines.t("fallback.done")
            confirmTimer.start()
          }
        }
        Timer { id: confirmTimer; interval: 1500; onTriggered: st.cmd(["panic-confirm"]) }

        Column {
          anchors.centerIn: parent
          spacing: Style.space(30)
          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText; text: "悶"
            font.family: root.serif; font.pixelSize: Style.font.displayLarge * 2; color: root.vermilion
          }
          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: root.spaced(st.fmt(waitScreen.waitLeft))
            font.family: root.mono; font.pixelSize: Style.font.displayLarge * 1.6; color: root.fg
          }
          Row {
            anchors.horizontalCenter: parent.horizontalCenter
            readonly property int done: Math.round(60 * waitScreen.elapsed / waitScreen.total)
            Text {
              textFormat: Text.PlainText
              text: root.panicStage === "done" ? "━".repeat(29) + " ╱ " + "━".repeat(29) : "━".repeat(Math.max(0, Math.min(60, parent.done)))
              font.family: root.mono; font.pixelSize: Style.font.body * 1.2; color: root.vermilion
            }
            Text {
              textFormat: Text.PlainText
              text: root.panicStage === "done" ? "" : "─".repeat(Math.max(0, 60 - parent.done))
              font.family: root.mono; font.pixelSize: Style.font.body * 1.2; color: root.muted
            }
          }
          TypeText {
            id: waitLine
            anchors.horizontalCenter: parent.horizontalCenter
            font.pixelSize: Style.font.body * 1.3
          }
          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: root.panicStage === "wait" ? lines.t("panic.waitHint", { streak: st.d.streak || 0 }) : ""
            font.family: root.mono; font.pixelSize: Style.font.body; color: root.muted
          }
        }
      }

      // negotiation inside the gate
      Loader {
        anchors.fill: parent
        active: root.panicStage === "nego"
        sourceComponent: NegoView {}
        onLoaded: Qt.callLater(function() { item.focusInput() })
      }

      DemoBadge {}

      // a second surrender is refused: shown 3 s over the lock
      Text {
        id: refuseLine
        visible: false
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * 0.88
        width: Math.min(implicitWidth, parent.width * 0.9); wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: lines.t("panic.refused")
        font.family: root.mono; font.pixelSize: Style.font.body * 1.3; color: root.vermilion
        Timer { id: refuseHide; interval: 3000; onTriggered: refuseLine.visible = false }
      }

      // a cancel line, shown 2 s over the lock
      Text {
        id: cancelLine
        visible: false
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * 0.88
        textFormat: Text.PlainText
        font.family: root.mono; font.pixelSize: Style.font.body * 1.3; color: root.fg
        Timer { id: cancelHide; interval: 2000; onTriggered: cancelLine.visible = false }
      }
    }
  }

  function refusePanic() {
    cancelLine.visible = false
    refuseLine.visible = true
    refuseHide.restart()
    root.voAny(["no", "tch"])
    root.shake(6)
  }
  function beginConfession() {
    if (st.d.panicUsed) { root.refusePanic(); return }
    var s = lines.pick("panic.sentences", root.vars())
    surface.sentence = s || lines.t("fallback.sentence")
    surface.typed = ""; surface.typo = false
    typoLine.text = ""
    intro.full = lines.pick("panic.intro", root.vars()) || lines.t("fallback.intro")
    root.panicStage = "confess"
    confess.sync()
    confessInput.forceActiveFocus()
  }
  function cancelPanic() {
    if (root.panicStage === "wait") st.cmd(["panic-cancel"])
    root.panicStage = ""
    cancelLine.text = lines.pick("panic.cancel", root.vars()) || lines.t("fallback.cancel")
    cancelLine.visible = true
    cancelHide.restart()
    lockScreen.enter()
  }
}
