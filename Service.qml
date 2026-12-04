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

  readonly property color vermilion: "#D0331F"      // big titles only
  readonly property color vermilionText: "#E0533F"  // small red text: ≥4.5:1 on the dark gate
  readonly property color driedBlood: "#7A1E12"
  readonly property color edgeBlood: "#B52B1C"      // the T-10 border: ≥3:1 on a dark desktop
  readonly property color bg: Qt.darker(Commons.Color.background, 1.35)
  readonly property color fg: Commons.Color.foreground
  // readable secondary text: 70% of the way from the background to fg
  readonly property color muted: Qt.rgba(bg.r * 0.3 + fg.r * 0.7, bg.g * 0.3 + fg.g * 0.7, bg.b * 0.3 + fg.b * 0.7, 1)
  // the theme's own muted, for drawings and hairlines (not text)
  readonly property color artMuted: Commons.Color.muted
  readonly property color accent: Commons.Color.accent
  readonly property string mono: Style.font.family
  readonly property string serif: "Noto Serif CJK JP"
  readonly property string sounds: st.share + "/assets/sounds/"

  function play(name) { Quickshell.execDetached(["pw-play", root.sounds + name + ".ogg"]) }
  // per-keystroke sounds: at most one every `gap` ms per kind (no pile-up)
  property var lastSoundAt: ({})
  function playLimited(kind, name, gap) {
    var now = Date.now()
    if (now - Number(root.lastSoundAt[kind] || 0) < gap) return
    root.lastSoundAt[kind] = now
    root.play(name)
  }

  // ---------------------------------------------------------------- voice
  // No words you understand: grunts, kiai, mutter and old Japanese, through
  // the same toy-microphone chain as every other sound (dev/voice/gen.py).
  readonly property string voiceDir: st.share + "/assets/voice/"
  property var voiceIdx: ({})
  FileView { id: voiceIndexFile; path: root.voiceDir + "index.json"; blockLoading: false; printErrors: false
    onLoaded: { try { root.voiceIdx = JSON.parse(voiceIndexFile.text()) } catch (e) {} } }
  property var lastPick: ({})
  property var lastVoAt: ({})
  function vo(cat) {
    var n = Number(root.voiceIdx[cat] || 0)
    if (!n) return
    // one clip per category at a time: the same kind again within 700 ms is
    // skipped (babble grains are short and meant to overlap)
    var now = Date.now()
    if (cat !== "babble") {
      if (now - Number(root.lastVoAt[cat] || 0) < 700) return
      root.lastVoAt[cat] = now
    }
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
  // reduced motion (門 → panel, or the shell's own setting): no shaking, no
  // red flashes, no pulsing
  readonly property bool calm: root.sd.reduceMotion === true || Style.reduceMotion === true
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
    width: Math.min(implicitWidth, parent.width * 0.9); wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
    font.family: root.mono; font.pixelSize: Style.font.body; font.letterSpacing: root.trackLS(text, 2); color: root.accent
    z: 100
  }
  // What the gate shows. If the daemon died behind a closed gate (lockedStale)
  // st.d is empty: read its last word instead, so the gate still says until when.
  readonly property var sd: st.alive ? st.d : (st.lockedStale && st.s ? st.s : ({}))
  readonly property bool stale: !st.alive && st.lockedStale
  // the clock he lives by: in the demo it's the shifted one, so the screen never says 20:33 at the gate
  function clockNow() { return st.d.demo === true && st.d.now ? new Date(st.d.now) : new Date() }
  function vars() {
    var d = root.clockNow(), x = root.sd
    return {
      // a streak of 0 fills nothing: "it costs your streak (0)" / "I cast away 0 nights" are dropped
      name: x.name || "", streak: Number(x.streak || 0) > 0 ? x.streak : "", best_streak: x.bestStreak,
      cap: Number(x.negoCap || 0) > 0 ? x.negoCap : "",
      wake: x.wakeHM, cutoff: x.cutoffHM,
      time: Qt.formatTime(d, "HH:mm"),
      budget_left: Math.max(0, (x.budget || 0) - (x.budgetUsed || 0)), budget_total: x.budget   // a budget cut mid-week: 0 left, not -10
    }
  }
  function addMin(hhmm, delta) {
    if (!hhmm) return "—"
    var p = String(hhmm).split(":"), m = (Number(p[0]) * 60 + Number(p[1]) + delta + 1440) % 1440
    var h = Math.floor(m / 60), mm = m % 60
    return (h < 10 ? "0" : "") + h + ":" + (mm < 10 ? "0" : "") + mm
  }
  function bare(c) { return String(c).normalize("NFD").replace(/[\u0300-\u036f]/g, "") }
  // typed vs wanted, forgiving what a keyboard can't tell apart: accents a dead
  // key dropped, typographic quotes, odd spaces, full-width punctuation
  // zero of every decimal digit set a keyboard row may type (Arabic, Persian, Devanagari, Bengali, … Thai, Lao, Myanmar)
  readonly property var digitBases: [0x0660, 0x06F0, 0x0966, 0x09E6, 0x0A66, 0x0AE6, 0x0B66, 0x0BE6, 0x0C66, 0x0CE6, 0x0D66, 0x0DE6, 0x0E50, 0x0ED0, 0x1040]
  function plainChar(c) {
    return root.bare(String(c).normalize("NFKC"))
      .replace(/[\u2018\u2019\u201A\u201B\u2032\u02BC\u0060\u00B4]/g, "'")
      .replace(/[\u201C\u201D\u201E\u201F\u2033\u00AB\u00BB]/g, "\"")
      .replace(/[\u00A0\u2007\u2009\u202F]/g, " ")
      .replace(/\u3002/g, ".").replace(/\u3001/g, ",")
      // letters with a stroke have no decomposition: the bare one is forgiven like an accent
      .replace(/[\u0111\u0110\u0142\u0141\u00F8\u00D8]/g, function(m) { return ({ "\u0111": "d", "\u0110": "D", "\u0142": "l", "\u0141": "L", "\u00F8": "o", "\u00D8": "O" })[m] })
      .replace(/[\u0660-\u0669\u06F0-\u06F9\u0966-\u096F\u09E6-\u09EF\u0A66-\u0A6F\u0AE6-\u0AEF\u0B66-\u0B6F\u0BE6-\u0BEF\u0C66-\u0C6F\u0CE6-\u0CEF\u0D66-\u0D6F\u0DE6-\u0DEF\u0E50-\u0E59\u0ED0-\u0ED9\u1040-\u1049]/g,
               function(d) { var c = d.charCodeAt(0); for (var i = 0; i < root.digitBases.length; i++) if (c >= root.digitBases[i] && c <= root.digitBases[i] + 9) return String(c - root.digitBases[i]); return d })
  }
  // a space typed where the sentence has a zero-width non-joiner (Persian habit) counts
  function sameChar(c, want) { return c === want || (want === "\u200C" && c === " ") || root.plainChar(c) === root.plainChar(want) }
  // zero-width joiners and Arabic vowel marks: rarely typed, never required
  function optionalMark(c) { return /^[\u200C\u200D\u200E\u200F\u064B-\u0652\u0670]$/.test(c) }
  // letters outside the Latin alphabet (Greek, Cyrillic, Arabic, Indic, CJK…)
  function nonLatin(s) { return /[\u0370-\u1DFF\u1F00-\u1FFF\u2C00-\u2DFF\u2E80-\uD7FF\uF900-\uFDFF\uFE70-\uFEFF\uFF66-\uFFDC]/.test(String(s)) }
  // the English lines, for the surrender sentence in Latin letters
  property var enLines: ({})
  FileView { id: enLinesFile; path: st.share + "/i18n/en/lines.json"; blockLoading: false; printErrors: false
    onLoaded: { try { root.enLines = JSON.parse(enLinesFile.text()) } catch (e) {} } }
  function enSentence(idx) {
    var arr = (root.enLines.panic && root.enLines.panic.sentences) || []
    var v = root.vars()
    // an English line takes English forms, whatever the interface language counts like
    if (idx !== undefined && idx >= 0 && idx < arr.length) { var f = lines.fill(arr[idx], v, "en"); if (f) return f }
    for (var i = 0; i < arr.length; i++) { var g = lines.fill(arr[i], v, "en"); if (g) return g }
    return String(lines.uiEn["fallback.sentence"] || "")
  }
  // Wide titles: letters spaced out, but only in scripts where a letter is
  // one code point that stands alone (Latin, Greek, Cyrillic, CJK, kana,
  // hangul). Arabic, Indic, Thai… would lose their shaping: left as they are,
  // and wideLS() gives them a little letterSpacing instead (none for Arabic
  // script, where any gap breaks the joins).
  function spaceable(s) { return /^[\u0000-\u02FF\u0370-\u03FF\u0400-\u052F\u1E00-\u1FFF\u2000-\u2BFF\u3000-\u30FF\u3400-\u4DBF\u4E00-\u9FFF\uAC00-\uD7AF\uF900-\uFAFF\uFF00-\uFFEF]*$/.test(String(s)) }
  function spaced(s) { s = String(s); return root.spaceable(s) ? Array.from(s).join(" ") : s }
  // tracking for a title: none for scripts it breaks apart (Arabic joining, Indic and Thai clusters)
  function trackLS(s, ls) { return /[\u0600-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF\u0900-\u0DFF\u0E00-\u0EFF]/.test(String(s)) ? 0 : ls }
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
  Timer { interval: 500; repeat: true; running: root.edgeShown && root.secsLeft <= 60 && !root.calm; onTriggered: root.pulse = !root.pulse }

  // on every monitor: the one you're working on may not be the focused one at T-10
  readonly property bool edgeShown: st.alive && st.phase === "ultimos"
  Variants {
    model: Quickshell.screens
    PanelWindow {
      required property var modelData
      screen: modelData
      visible: root.edgeShown
      anchors { top: true; bottom: true; left: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      WlrLayershell.namespace: "monban-edge"
      color: "transparent"
      mask: Region {}

      Rectangle {
        anchors.fill: parent
        color: "transparent"
        border.width: 2
        border.color: root.secsLeft <= 60 ? root.vermilionText : root.edgeBlood
        opacity: root.secsLeft <= 60 && !root.calm ? (root.pulse ? 1 : 0.55) : 1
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
        onTextChanged: { opacity = 0.7; if (!root.calm) fade.restart() }
        NumberAnimation { id: fade; target: bigDigit; property: "opacity"; to: 0; duration: 900; easing.type: Easing.OutCubic }
      }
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
    function onboard(): void { if (!st.alive || st.d.setup === false) root.onboarding = true }
  }

  // ================================================================ first run
  // No service yet: Monban introduces himself and asks his questions. Shown
  // once by itself; after "Not now", only from the bar.
  readonly property string unitPath: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/systemd/user/monban.service"
  readonly property string seenPath: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/monban/onboarding-seen"
  // once seen (dismissed, finished or uninstalled), never pops up by itself again
  function markSeen() { Quickshell.execDetached(["sh", "-c", "mkdir -p \"$(dirname \"$1\")\" && echo 1 > \"$1\"", "sh", root.seenPath]) }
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
        onFinished: { root.markSeen(); root.onboarding = false }
        onDismissed: { root.markSeen(); root.onboarding = false }
      }
      onLoaded: Qt.callLater(function() { item.forceActiveFocus() })
    }
  }
  function openNego() {
    if (!st.alive || root.cutting) return       // nothing interrupts the blade
    // a surrender under way (the sentence, the wait, the door opening) is not left for a plea: a
    // global key (omarchy-shell monban negotiate) would drop the wait, and its new panic-start
    // would start the five minutes over
    if (root.gateUp && root.panicStage !== "" && root.panicStage !== "nego") return
    root.hushNego()                 // nothing of an earlier window carries into this one
    root.negotiating = true
    if (root.gateUp) root.panicStage = "nego"
    st.cmd(["nego-close"])          // clear the previous verdict
    // a plea still with the judge (closed while he thought): its answer is news when it lands
    var n = st.d.nego || {}
    root.lastSeenNego = Number(n.id || 0) - (n.status === "pending" ? 1 : 0)
    root.reaction = ""
    root.lastLen = 0
    root.lastTrigAt = -1            // a new plea: the excuse words can make him react again
    root.pickGreeting()
    root.vo(root.anger >= 6 ? "growl" : "hmm")
    greetT.restart()
    if (n.status === "pending") root.startThinking()
  }
  // his voice, his reactions, the reply being written out: all of it stops with the window
  function hushNego() {
    revealT.stop(); greetT.stop(); thinkT.stop(); furyT.stop(); unFury.stop(); laughT.stop()
    babbler.stop(); root.babbleLeft = 0
    root.maskOverride = ""
    root.revealed = 100000
  }
  // his opening line, picked fresh each time for the current stage of the night
  property string negoGreeting: ""
  function pickGreeting() {
    root.negoGreeting = lines.pick("negotiation.open." + (st.d.negoStage || "evening"), root.vars()) || lines.t("fallback.nego")
  }
  // the words arrived late (or the language changed): say it again, properly
  Connections { target: lines
    function onDataChanged() { root.linesArrived() }
    function onUiChanged() { root.linesArrived() } }
  function linesArrived() {
    if (root.negotiating) root.pickGreeting()
    if (root.gateShown && root.panicStage === "" && !root.cutting) monLine.full = lines.pick("lock.lines", root.vars()) || lines.t("fallback.lock")
  }
  Timer { id: greetT; interval: 700; onTriggered: root.babble(8) }
  function closeNego() {
    root.negotiating = false
    root.hushNego()
    st.cmd(["nego-close"])          // a finished verdict must not replay later (a pending plea stays)
    // the gate already went (a grant): close everything now
    if (root.holdGate) { root.releaseGate(); return }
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

  property bool negoSeeded: false
  onNegoChanged: {
    // the first state read after a (shell) restart: an old verdict is history, not news
    if (!root.negoSeeded && st.alive) { root.negoSeeded = true; root.lastSeenNego = Number(nego.id || 0); return }
    // the daemon restarted (ids start over)
    if (Number(nego.id || 0) < root.lastSeenNego) root.lastSeenNego = Number(nego.id || 0)
    // a reply that lands with the window closed: note it, say nothing
    if (!root.negotiating) { if (nego.status === "done") root.lastSeenNego = Math.max(root.lastSeenNego, Number(nego.id || 0)); return }
    // a reply that lands while the blade falls waits for the cut to end (resumePlea)
    if (nego.status === "done" && Number(nego.id) > root.lastSeenNego && !root.cutting) root.revealReply(nego)
  }
  function revealReply(n) {
    root.lastSeenNego = Number(n.id)
    thinkT.stop()
    root.revealed = 0
    revealT.restart()
    root.babble(Math.ceil(String(n.reply || "").length / 4))
    root.reaction = ""
  }
  // A plea still with the judge when the gate fell: the cut plays first (the night is lost, he laughs),
  // then his answer, inside the gate. pleaBehindCut marks that the plea waits behind the cut.
  property bool pleaBehindCut: false
  function pleaStillOpen() {
    var n = root.nego
    return root.negotiating && (n.status === "pending" || (n.status === "done" && Number(n.id) > root.lastSeenNego))
  }
  // after the laugh: his answer if it came during the cut, or more deliberation
  Timer { id: pleaResume; interval: 1200; onTriggered: root.resumePlea() }
  function resumePlea() {
    if (!root.negotiating || root.panicStage !== "nego") return
    var n = root.nego
    if (n.status === "done" && Number(n.id) > root.lastSeenNego) root.revealReply(n)
    else if (n.status === "pending") root.startThinking()
  }
  Timer {
    id: revealT; interval: 32; repeat: true
    onTriggered: {
      // the verdict went (window closed, the daemon cleared it): no reaction to nothing
      if (root.nego.status !== "done" || !root.negotiating) { stop(); return }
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
    // the gate opened under him: now that the seal is shown, let it go
    if (root.holdGate) gateRelease.restart()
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
    onTriggered: {
      if (!root.negoPending || !root.negotiating) { stop(); return }   // nothing left to think about
      if (root.anger >= 6 && Math.random() < 0.5) root.vo("growl"); else root.babble(3 + Math.floor(Math.random() * 4))
      interval = 2200 + Math.random() * 1800 } }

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
    readonly property bool canType: inputBox.visible && input.enabled
    function focusInput() { if (nv.canType) input.forceActiveFocus(); else nv.forceActiveFocus() }
    onCanTypeChanged: if (nv.visible) Qt.callLater(nv.focusInput)

    readonly property int cap: Number(st.d.negoCap || 0)
    readonly property int attempts: Number(st.d.negoAttempts || 0)
    readonly property int maxAttempts: Number(st.d.negoMax || 3)
    readonly property var log: st.d.negoLog || []
    readonly property string seal: root.revealed < String(root.nego.reply || "").length || root.nego.status !== "done" ? ""
      : root.nego.verdict === "grant" ? "許" : root.nego.verdict === "partial" ? "半" : "否"
    readonly property string angerWord: lines.t(root.anger >= 8 ? "nego.anger.furious" : root.anger >= 6 ? "nego.anger.angry" : root.anger >= 3 ? "nego.anger.annoyed" : "nego.anger.calm")

    Rectangle { anchors.fill: parent; color: root.bg; opacity: root.gateShown ? 1 : 0.98 }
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
      Accessible.role: Accessible.Button
      Accessible.name: lines.t("nego.closeButton")
      Accessible.onPressAction: root.closeNego()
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
          fg: root.fg; muted: root.artMuted; accent: root.accent
        }
        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: root.reaction
          font.family: root.serif; font.weight: Font.Black; font.pixelSize: Style.font.displayLarge
          color: root.reaction === "許" || root.reaction === "半" ? root.fg : root.vermilion
          opacity: root.reaction === "" ? 0 : 1
          Accessible.ignored: root.reaction === ""
        }
        // how fed up he is
        Column {
          anchors.horizontalCenter: parent.horizontalCenter
          spacing: Style.space(4)
          Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Style.space(4)
            Text { textFormat: Text.PlainText; text: "怒"; font.family: root.serif; font.pixelSize: Style.font.body * 1.4; color: root.anger >= 6 ? root.vermilionText : root.muted }
            Repeater {
              model: 10
              Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: Style.space(12); height: Style.space(18)
                color: index < root.anger ? (index >= 7 ? root.vermilion : index >= 4 ? root.driedBlood : root.fg) : "transparent"
                border.width: 1; border.color: root.artMuted
              }
            }
          }
          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText; text: nv.angerWord
            font.family: root.mono; font.pixelSize: Style.font.body * 0.95; color: root.anger >= 6 ? root.vermilionText : root.muted
          }
        }
      }

      Column {
        width: Math.min(nv.width * 0.5, Style.space(900))
        spacing: Style.space(16)

        Text {
          width: parent.width; wrapMode: Text.WordWrap
          textFormat: Text.PlainText
          text: lines.lead("問   ", root.spaced(lines.t("nego.title")))
          font.family: root.mono; font.pixelSize: Style.font.body * 1.3; color: root.accent
          font.letterSpacing: root.wideLS(lines.t("nego.title"))
        }
        Text {
          width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText
          text: nv.cap > 0
            ? lines.t("nego.cap", { cap: nv.cap, left: Math.max(0, (st.d.budget || 0) - (st.d.budgetUsed || 0)), attempt: Math.min(nv.attempts + 1, nv.maxAttempts), max: nv.maxAttempts })
            : lines.t("nego.noMinutes")
          font.family: root.mono; font.pixelSize: Style.font.body; color: root.muted
        }
        Text {
          width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText
          text: lines.t("nego.rules")
          font.family: root.mono; font.pixelSize: Style.font.body * 0.95; color: root.muted
        }

        Rectangle { width: parent.width; height: 1; color: root.artMuted; opacity: 0.3 }

        Column {
          width: parent.width
          spacing: Style.space(10)
          Text {
            width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText
            visible: nv.log.length === 0
            text: lines.lead("門  ", root.negoGreeting)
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
                text: lines.lead("門  ", parent.reply) + (parent.typing ? "▌" : (modelData.minutes ? "   " + lines.tn("unit.plusMinParen", modelData.minutes, { n: modelData.minutes }) : ""))
                font.family: root.mono; font.pixelSize: Style.font.body * 1.2
                color: modelData.verdict === "deny" ? root.vermilionText : root.fg
              }
            }
          }
          // your plea stays on screen while he thinks
          Text {
            visible: root.negoPending && String(root.nego.text || "") !== ""
            width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText
            text: "›  " + String(root.nego.text || "")
            font.family: root.mono; font.pixelSize: Style.font.body; color: root.muted
          }
          Text {
            visible: root.negoPending
            textFormat: Text.PlainText
            property int dots: 1
            text: lines.lead("門  ", (root.anger >= 6 ? "‥ " : "") + ".".repeat(dots))
            font.family: root.mono; font.pixelSize: Style.font.body * 1.2; color: root.anger >= 6 ? root.vermilionText : root.muted
            Timer { running: root.negoPending; interval: 350; repeat: true; onTriggered: parent.dots = parent.dots % 3 + 1 }
          }
        }

        Text {
          visible: nv.seal !== ""
          textFormat: Text.PlainText
          text: root.nego.minutes ? lines.lead(nv.seal + "   ", lines.tn("unit.plusMin", root.nego.minutes, { n: root.nego.minutes })) : nv.seal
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
            Accessible.role: Accessible.EditableText
            Accessible.name: lines.t("nego.placeholder")
            // hidden (no attempts or minutes left) means no keys either: blind pleas would only anger him
            enabled: nv.cap > 0 && nv.attempts < nv.maxAttempts && !root.negoPending && root.revealed >= String(root.nego.reply || "").length
            focus: true
            Text {
              anchors.verticalCenter: parent.verticalCenter
              width: input.width; elide: Text.ElideRight
              visible: input.text === ""
              textFormat: Text.PlainText
              text: lines.t("nego.placeholder")
              font: input.font; color: root.muted
            }
            Keys.onPressed: function(ev) {
              if (root.demoKey(ev)) return
              if (ev.key === Qt.Key_Escape) { ev.accepted = true; root.closeNego() }
              // the N that opened this, held a little long, must not type "nnn"
              else if (ev.isAutoRepeat && input.length === 0) ev.accepted = true
            }
            onTextChanged: root.watchTyping(text)
            onAccepted: { if (text.trim() !== "") { st.cmd(["plea"].concat(text.trim().split(/\s+/))); text = ""; root.lastTrigAt = -1; root.startThinking() } }
          }
        }
        Text {
          width: parent.width; wrapMode: Text.WordWrap
          textFormat: Text.PlainText
          text: lines.t("nego.close")
          font.family: root.mono; font.pixelSize: Style.font.body * 0.95; color: root.muted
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
    shown: root.negotiating && !root.gateShown && st.alive
    shownKeyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "monban-nego"
    NegoView { id: negoFree; onVisibleChanged: if (visible) focusInput() }
    onShownChanged: if (shown) Qt.callLater(function() { negoFree.focusInput() })
  }

  // ================================================================ gate
  readonly property bool gateUp: st.gateDown
  // A grant inside the gate opens it at once (phase → tregua), before his
  // reply and the seal are on screen: hold the gate until they have been seen.
  property bool holdGate: false
  readonly property bool gateShown: root.gateUp || root.holdGate
  // "" lock | "confess" | "wait" | "done" | "nego"
  property string panicStage: ""
  property bool cutting: false
  property real cutMs: 0

  onGateUpChanged: {
    if (!gateUp) {
      if (cutting && pleaBehindCut && negotiating) {
        // the judge said yes while the blade fell: stop it, read his answer, then the gate goes
        cutting = false; pleaBehindCut = false
        cutAnim.stop(); soundTimer.stop(); defeatTimer.stop(); laughAfter.stop()
        panicStage = "nego"; holdGate = true
        gateRelease.restart(); gateSafety.restart()
        Qt.callLater(root.resumePlea)
        return
      }
      if (panicStage === "nego" && negotiating) {
        holdGate = true
        // the reply already fully shown (or none coming): let go soon; if it is
        // still coming, verdictReaction() starts the countdown once it is sealed
        gateRelease.restart()
        gateSafety.restart()
        return
      }
      releaseGate(); return
    }
    holdGate = false; gateRelease.stop(); gateSafety.stop()
    // the cut happens once a night, only when the gate has just come down. Read the state that
    // brought it down (st.s), never a copy of it that may not have caught up yet: with the copy, a
    // gate falling at the cut read "no cut yet" and skipped the whole cut (斬, the blade, "you lost")
    var sd = st.alive ? (st.s || {}) : ({})
    var cutAt = sd.cutAt ? new Date(sd.cutAt).getTime() : 0
    var freshCut = cutAt > 0 && Date.now() - cutAt < 20000
    // a plea still with the judge at the cut: his answer lands inside the gate, where it can be read
    // (a grant lifts the gate again only after the reply and the seal are on screen). The cut comes first.
    if (negotiating && negoPending) {
      if (!freshCut) { panicStage = "nego"; return }
      hushNego()                    // no muttering over the blade
      pleaBehindCut = true; panicStage = ""
      startCut(); return
    }
    // a negotiation window open at the cut is gone with it: keys must reach the lock (P, N)
    negotiating = false; hushNego()
    panicStage = (sd.panicWaitLeft !== null && sd.panicWaitLeft !== undefined) ? "wait" : ""
    if (panicStage === "wait") waitScreen.enter()
    else if (freshCut) startCut()
    else lockScreen.enter()
  }
  function releaseGate() {
    gateRelease.stop(); gateSafety.stop()
    holdGate = false
    if (gateUp) return
    panicStage = ""; cutting = false; negotiating = false; pleaBehindCut = false
    // nothing of the night keeps playing over the desktop
    cutAnim.stop(); soundTimer.stop(); defeatTimer.stop(); laughAfter.stop(); pleaResume.stop()
    hushNego(); toWait.stop(); finalLaugh.stop()
  }
  // after the reply has been written out and sealed: 3.5 s, then the gate goes
  Timer { id: gateRelease; interval: 3500
    onTriggered: {
      // still thinking, or still writing his answer: wait for the seal
      if (root.negoPending || revealT.running || (root.nego.status === "done" && Number(root.nego.id) > root.lastSeenNego)) return
      root.releaseGate()
    } }
  // never hold it longer than this, whatever happens
  Timer { id: gateSafety; interval: 45000; onTriggered: root.releaseGate() }

  // The daemon stopped answering behind the closed gate: nothing it would
  // have to answer (surrender, negotiation) can go on. Back to the lock.
  // the guard went quiet with the window open (not behind the gate): close it, or it would come
  // back by itself, with the keyboard, whenever the guard answers again
  Connections { target: st
    function onAliveChanged() { if (!st.alive && root.negotiating && !root.gateUp) { root.negotiating = false; root.hushNego() } } }
  onStaleChanged: {
    // the guard is back behind a gate that never went up: a surrender wait it still counts comes back
    var sd = st.alive ? (st.s || {}) : ({})      // the state itself, not a copy that may lag (see onGateUpChanged)
    if (!stale && gateUp && st.alive && panicStage === "" && sd.panicWaitLeft !== null && sd.panicWaitLeft !== undefined) {
      panicStage = "wait"; waitScreen.enter(); return
    }
    if (!stale || !gateUp) return
    negotiating = false; hushNego()
    toWait.stop(); finalLaugh.stop()
    if (panicStage !== "") { panicStage = ""; lockScreen.enter() }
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
    onFinished: {
      root.cutting = false
      var plea = root.pleaBehindCut && root.gateUp && root.pleaStillOpen()
      root.pleaBehindCut = false
      if (plea) { root.panicStage = "nego"; pleaResume.restart() }
      else { if (root.negotiating) { root.negotiating = false; root.hushNego() } lockScreen.enter() }
    }
  }
  Timer { id: soundTimer; interval: 180; onTriggered: { root.play("shing"); defeatTimer.restart() } }   // 180 ms of silence first
  Timer { id: defeatTimer; interval: 2020; onTriggered: { root.play("defeat"); laughAfter.restart() } }
  Timer { id: laughAfter; interval: 5000; onTriggered: root.vo("laugh") }

  // Omarchy locks an idle screen (and then turns it off) through its screensaver: when that window
  // goes before the lock, it reads "dismissed" and calls the lock off. Behind the gate the window
  // can't last (the guard closes every window, and the screensaver quits when it isn't focused), so
  // the gate would stay lit and the session unlocked all night. Lock it ourselves after the user's
  // own lock time (0 = never), unless "stay awake" is on.
  readonly property int idleLockS: {
    var c = root.shell && root.shell.shellConfig && root.shell.shellConfig.idle ? root.shell.shellConfig.idle
          : (root.shell && root.shell.idleConfig ? root.shell.idleConfig : ({}))
    var n = Number(c.lock === undefined ? 300 : c.lock)
    return isFinite(n) && n >= 0 ? Math.floor(n) : 300
  }
  IdleMonitor {
    id: gateIdle
    enabled: root.gateShown && !st.d.demo && root.idleLockS > 0
    timeout: Math.max(1, root.idleLockS)
    respectInhibitors: true
    onIsIdleChanged: if (isIdle && root.gateShown && !st.d.demo)
      Quickshell.execDetached(["sh", "-c", "[ -e \"$HOME/.local/state/omarchy/indicators/stay-awake\" ] || exec omarchy-system-lock"])
  }

  // the other monitors go black and swallow the mouse while the gate is up
  Variants {
    model: Quickshell.screens
    PanelWindow {
      required property var modelData
      screen: modelData
      visible: root.gateShown && !!gate.targetScreen && modelData.name !== gate.targetScreen.name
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
    shown: root.gateShown
    shownKeyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "monban-gate"

    Rectangle {
      id: surface
      anchors.fill: parent
      color: root.bg

      // the surrender sentence in the interface language, and the same one in
      // English for a keyboard that can't write that script (Tab switches)
      property string sentenceNative: ""
      property string sentenceEn: ""
      property bool useEn: false
      readonly property string sentence: useEn && sentenceEn !== "" ? sentenceEn : sentenceNative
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
            // calm: no red flash, the slash just completes
            ctx.strokeStyle = t < 180 || root.calm ? root.fg : root.vermilion
            ctx.lineWidth = t < 180 || root.calm ? 3 : 10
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
        width: parent.width * 0.92
        spacing: Style.space(28)
        visible: root.cutting && root.cutMs >= 2020
        opacity: root.cutMs < 3400 ? Math.max(0, (root.cutMs - 2020) / 1380)
               : root.cutMs < 5400 ? 1 : Math.max(0, 1 - (root.cutMs - 5400) / 1000)
        scale: 0.97 + 0.03 * Math.min(1, Math.max(0, (root.cutMs - 2020) / 4000))
        Text {
          // a long translation shrinks to the screen instead of running off it
          width: parent.width; horizontalAlignment: Text.AlignHCenter
          fontSizeMode: Text.HorizontalFit; minimumPixelSize: Style.font.body * 2
          textFormat: Text.PlainText
          text: lines.t("gate.lost")
          font.family: root.serif; font.weight: Font.Black
          font.pixelSize: surface.height * 0.13; font.letterSpacing: root.trackLS(text, surface.height * 0.13 * 0.12)
          color: root.vermilion
        }
        Text {
          width: parent.width; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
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
        width: parent.width * 0.8; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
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
        // only while it is really on screen (the gate up, this page showing)
        readonly property bool live: root.gateShown && lockScreen.visible

        function enter() {
          monLine.full = lines.pick("lock.lines", root.vars()) || lines.t("fallback.lock")
          lockScreen.forceActiveFocus()
        }
        Keys.onPressed: function(ev) {
          ev.accepted = true
          if (root.demoKey(ev)) return
          // with the guard silent, nobody would answer a plea or a surrender
          if (root.stale) return
          // a plea typed while its window is still opening must not land here
          if (root.panicStage !== "" || root.negotiating) return
          // by letter or by position (XKB keycodes 33/57): a Cyrillic, Greek or Arabic layout types its own letter there
          var byPos = root.nonLatin(ev.text)     // Latin layouts (Dvorak, Colemak…) have other letters there
          if (ev.key === Qt.Key_P || (byPos && ev.nativeScanCode === 33)) { if (root.sd.panicUsed) root.refusePanic(); else root.beginConfession() }
          else if (ev.key === Qt.Key_N || (byPos && ev.nativeScanCode === 57)) root.openNego()
        }

        Text {
          anchors.left: parent.left; anchors.leftMargin: Style.space(32); y: Style.space(24)
          textFormat: Text.PlainText; text: "門番"
          font.family: root.mono; font.pixelSize: Style.font.body * 1.2; color: root.muted
        }
        Text {
          anchors.right: parent.right; anchors.rightMargin: Style.space(32); y: Style.space(24)
          textFormat: Text.PlainText
          text: { st.nowSec; return lines.dateTime(root.clockNow(), "ddd dd · HH:mm") }
          font.family: root.mono; font.pixelSize: Style.font.body * 1.2; color: root.muted
        }

        Column {
          id: lockCol
          anchors.centerIn: parent
          anchors.verticalCenterOffset: -parent.height * 0.04
          width: parent.width * 0.8
          spacing: Style.space(26)

          Text {
            width: parent.width; horizontalAlignment: Text.AlignHCenter
            fontSizeMode: Text.HorizontalFit; minimumPixelSize: Style.font.body * 1.5
            textFormat: Text.PlainText
            text: lines.t("gate.lost")
            font.family: root.serif; font.weight: Font.Black
            font.pixelSize: lockScreen.height * 0.06; font.letterSpacing: root.trackLS(text, lockScreen.height * 0.06 * 0.12)
            color: root.vermilion
          }
          AsciiArt {
            id: mask
            anchors.horizontalCenter: parent.horizontalCenter
            art: lockScreen.height > 1000 ? "mask/mask_watching" : "mask/mask_watching_40"
            cell: lockScreen.height > 1000 ? 22 : 18
            family: root.mono
            fg: root.fg; muted: root.artMuted; accent: root.accent
          }
          // blink: every 7–19 s the eyes go out for 120 ms
          Timer {
            id: blink; running: lockScreen.live; repeat: true
            interval: 7000 + Math.random() * 12000
            onTriggered: { mask.eyesOff = 1; unblink.restart(); interval = 7000 + Math.random() * 12000 }
          }
          Timer { id: unblink; interval: 120; onTriggered: mask.eyesOff = 0 }

          Text {
            width: parent.width; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: lines.lead("閂   ", root.spaced(lines.t("gate.closedUntil", { wake: root.sd.wakeHM || "—" })))
            font.family: root.mono; font.pixelSize: Style.font.body * 1.5
            font.letterSpacing: root.wideLS(lines.t("gate.closedUntil"))
            color: root.fg
          }
          TypeText {
            id: monLine
            width: parent.width; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
            font.pixelSize: Style.font.body * 1.35
            color: root.fg
          }
          // a new line every 45 s; now and then he says it out loud
          Timer { running: lockScreen.live; interval: 45000; repeat: true
            onTriggered: {
              monLine.full = lines.pick("lock.lines", root.vars()) || monLine.full
              if (Math.random() < 0.33) root.vo("sleep")
            } }
          Text {
            width: parent.width; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: root.stale ? lines.t("gate.stale", { wake: root.sd.wakeHM || "—" })
                : lines.t(root.sd.panicUsed ? "gate.keysNoPanic" : "gate.keys")
            font.family: root.mono; font.pixelSize: Style.font.body
            color: root.muted
          }
        }

        Text {
          anchors.left: parent.left; anchors.leftMargin: Style.space(32); anchors.bottom: parent.bottom; anchors.bottomMargin: Style.space(24)
          width: parent.width * 0.6; wrapMode: Text.WordWrap
          textFormat: Text.PlainText
          text: lines.t("gate.footer", { streak: root.sd.streak || 0, used: root.sd.budgetUsed || 0, total: root.sd.budget || 0 })
          font.family: root.mono; font.pixelSize: Style.font.body; color: root.muted
        }
      }

      // ----------------------------------------------------------- panic a: confession
      Item {
        id: confess
        readonly property bool compact: height < 860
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
          typoLine.text = ""             // the scolding goes once you're typing right again
          // every letter costs: the glass splits under a deep blow (at most
          // one crack every 90 ms, so fast typing doesn't pile them up)
          root.playLimited("crack", "crack_" + (1 + Math.floor(Math.random() * 4)), 90)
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
            finalLaugh.restart()
            toWait.restart()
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
        // an input method commits whole words: only when typing the sentence in
        // its own (CJK) script, not the English one
        // (any letter past Latin Extended-B: other scripts, and Vietnamese's stacked tones)
        readonly property bool canSwitch: surface.sentenceEn !== "" && surface.sentenceEn !== surface.sentenceNative && /[^\u0000-\u024F]/.test(surface.sentenceNative)
        function switchLanguage() {
          typoTimer.stop()
          surface.useEn = !surface.useEn
          surface.typed = ""; surface.typo = false
          badChar.text = ""; typoLine.text = ""
          confess.sync()
          root.vo("hmm")
        }
        // languages typed through an input method that commits whole words (CJK, Vietnamese
        // Telex/VNI, Indic phonetic): a long commit there is a word, not a paste
        readonly property bool cjk: ["ja", "zh-CN", "zh-TW", "ko", "vi", "hi", "bn", "si", "ta"].indexOf(lines.code) >= 0 && !surface.useEn
        // committed text from the keyboard or an input method (Japanese,
        // Chinese, Korean…), compared against the sentence letter by letter
        // the P that opened this screen can still arrive as text: nobody types the first
        // letter within 300 ms of the sentence appearing, so that's never a mistake
        property real openedAt: 0
        function commit(t) {
          if (confess.syncing) return
          if (Date.now() - confess.openedAt < 300) { confess.sync(); return }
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
            // marks no keyboard types by habit (zero-width joiners, Arabic
            // vowel signs) are written for you, unless you typed them
            while (want !== "" && root.optionalMark(want) && c !== want && !(want === "\u200C" && c === " ")) {
              surface.typed += want
              want = surface.sentence.charAt(surface.typed.length)
            }
            if (want === "") break
            // a layout that types the tone after its vowel (Vietnamese XKB): the vowel already
            // counted as the toned letter, so the separate mark is no mistake
            if (/^[\u0300-\u036f]$/.test(c) && c !== want && surface.typed.length > 0) continue
            // dead keys may arrive bare: accept the bare letter for an accented
            // one; typographic quotes and odd spaces match the plain ones
            if (root.sameChar(c, want)) {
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
        // the heart speeds up as the sentence fills (never past ~2 beats a second)
        Timer {
          running: confess.visible && surface.typed.length > 0
          repeat: true
          interval: 1300
          // set the next beat here: a binding would restart the timer on every letter (no beat while typing)
          onTriggered: { root.play("heart"); if (!root.calm) beat.restart(); interval = Math.max(520, 1300 - 900 * loss.progress) }
        }
        property real pulse: 0
        NumberAnimation { id: beat; target: confess; property: "pulse"; from: 1; to: 0; duration: 500; easing.type: Easing.OutQuad }
        // the room reddens as you go; calm: a steady tint, no throb
        Rectangle { anchors.fill: parent; color: root.vermilion; opacity: Math.min(0.5, root.flash + loss.progress * (root.calm ? 0.08 : 0.06 + 0.1 * confess.pulse)); z: -1 }
        transform: Translate { x: root.shakeX }
        Timer { id: toWait; interval: 1800
          onTriggered: { sealed.visible = false; if (root.panicStage !== "confess") return; st.cmd(["panic-start"]); root.panicStage = "wait"; waitScreen.enter() } }

        Text {
          id: rajaste
          x: parent.width * 0.06; y: parent.height * 0.06
          width: parent.width * 0.88
          fontSizeMode: Text.HorizontalFit; minimumPixelSize: Style.font.body * 2
          textFormat: Text.PlainText
          text: lines.t("panic.title")
          font.family: root.serif; font.weight: Font.Black
          font.pixelSize: parent.height * 0.1; font.letterSpacing: root.trackLS(text, parent.height * 0.012)
          color: root.vermilion
        }
        AsciiArt {
          id: cracked
          x: parent.width * 0.06; y: parent.height * (confess.compact ? 0.24 : 0.3)
          art: "mask/mask_cracked_40"
          // short screens (768 px): a smaller mask, or the sentence block below runs into it
          cell: confess.compact ? 12 : 18
          fg: root.fg; muted: root.artMuted; accent: root.accent
        }
        // ---- what you are about to throw away
        Column {
          id: loss
          x: cracked.x + cracked.width + parent.width * 0.05
          y: parent.height * (confess.compact ? 0.2 : 0.24)
          width: parent.width - x - parent.width * 0.06
          // never over the sentence to type (short screens, tall scripts): the oldest nights go first
          height: Math.max(0, sentenceBlock.y - y - Style.space(12)); clip: true
          spacing: Style.space(confess.compact ? 10 : 18)
          readonly property real progress: surface.sentence.length ? surface.typed.length / surface.sentence.length : 0
          readonly property int streak: Number(st.d.streak || 0)
          readonly property int boxes: Math.min(streak, 30)
          readonly property int brokenCount: Math.ceil(boxes * progress)
          property int heardBroken: 0
          onBrokenCountChanged: {
            if (brokenCount > heardBroken) {
              // the big one belongs to the sealed sentence (rightChar): here, just glass
              root.playLimited("glass", "glass_" + (1 + Math.floor(Math.random() * 3)), 90)
            }
            heardBroken = brokenCount
          }

          TypeText { id: intro; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: Style.font.body * 1.2 }

          // 1) the road (everything measured as the lock time)
          Column {
            id: roadCol
            width: parent.width
            spacing: Style.space(6)
            // the road in plan minutes, like the panel: tonight's clock time also carries the weekend
            // extra and the minutes won or owed, which are not steps walked
            readonly property int minsLeft: Math.max(0, Number(st.d.offsetMin || 0))      // ("left" is a FINAL Item property)
            readonly property int total: Math.max(1, minsLeft, Number(st.d.baselineOffsetMin || 0))
            readonly property int walked: total - minsLeft
            readonly property real frac: Math.max(0, Math.min(1, walked / total))
            Text {
              width: parent.width; wrapMode: Text.WordWrap
              textFormat: Text.PlainText
              text: lines.t("panic.road.title")
              font.family: root.mono; font.pixelSize: Style.font.body; font.letterSpacing: root.trackLS(text, 3); color: root.muted
            }
            Item {
              width: parent.width; height: Style.space(30)
              Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 2; color: root.artMuted; opacity: 0.5 }
              Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width * roadCol.frac; height: 4; color: root.fg }
              Rectangle {
                x: parent.width * roadCol.frac - width / 2; anchors.verticalCenter: parent.verticalCenter
                width: Style.space(16); height: width; radius: width / 2; color: root.vermilion
              }
            }
            // three labels in thirds: long translations shrink, never overlap
            Item {
              width: parent.width; height: roadL.height
              // the bar above runs left to right in every language: in RTL its labels must not mirror
              LayoutMirroring.enabled: false; LayoutMirroring.childrenInherit: true
              Text { id: roadL; width: parent.width / 3; horizontalAlignment: Text.AlignLeft; fontSizeMode: Text.HorizontalFit; minimumPixelSize: Style.font.body * 0.7; textFormat: Text.PlainText; text: lines.t("panic.road.start", { time: st.d.baselineCutoff || "—" }); font.family: root.mono; font.pixelSize: Style.font.body; color: root.muted }
              Text { x: parent.width / 3; width: parent.width / 3; horizontalAlignment: Text.AlignHCenter; fontSizeMode: Text.HorizontalFit; minimumPixelSize: Style.font.body * 0.7; textFormat: Text.PlainText; text: lines.t("panic.road.today", { time: st.d.cutoffHM || "—" }); font.family: root.mono; font.pixelSize: Style.font.body; color: root.vermilionText }
              Text { x: parent.width * 2 / 3; width: parent.width / 3; horizontalAlignment: Text.AlignRight; fontSizeMode: Text.HorizontalFit; minimumPixelSize: Style.font.body * 0.7; textFormat: Text.PlainText; text: lines.t("panic.road.goal", { time: st.d.goalCutoffHM || "—" }); font.family: root.mono; font.pixelSize: Style.font.body; color: root.muted }
            }
            Text {
              width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText
              text: lines.tn("panic.road.walked", roadCol.total, { walked: roadCol.walked, total: roadCol.total })
              font.family: root.mono; font.pixelSize: Style.font.body; color: root.fg
            }
          }

          // 2) the streak, cracking letter by letter
          Column {
            width: parent.width
            spacing: Style.space(6)
            Text {
              width: parent.width; wrapMode: Text.WordWrap
              textFormat: Text.PlainText
              text: lines.t("panic.streak.title")
              font.family: root.mono; font.pixelSize: Style.font.body; font.letterSpacing: root.trackLS(text, 3); color: root.muted
            }
            Flow {
              width: parent.width
              spacing: Style.space(6)
              visible: loss.streak > 0
              Repeater {
                model: Math.min(loss.streak, 30)
                Text {
                  textFormat: Text.PlainText
                  readonly property bool broken: index >= Math.min(loss.streak, 30) - Math.ceil(Math.min(loss.streak, 30) * loss.progress)
                  text: broken ? "✕" : "■"
                  font.family: root.mono; font.pixelSize: Style.font.body * 2
                  color: broken ? root.vermilionText : root.fg
                }
              }
            }
            Text {
              width: parent.width; wrapMode: Text.WordWrap
              textFormat: Text.PlainText
              text: loss.streak > 0 ? lines.tn("panic.streak", loss.streak, { n: loss.streak })
                                    : lines.t("panic.streak.none")
              font.family: root.mono; font.pixelSize: Style.font.body; color: root.fg
            }
          }

          // 3) the last nights
          Column {
            id: nightsCol
            width: parent.width
            spacing: Style.space(3)
            Text {
              width: parent.width; wrapMode: Text.WordWrap
              textFormat: Text.PlainText
              text: lines.t("panic.nights.title")
              font.family: root.mono; font.pixelSize: Style.font.body; font.letterSpacing: root.trackLS(text, 3); color: root.muted
            }
            Text {
              width: parent.width; wrapMode: Text.WordWrap
              textFormat: Text.PlainText
              text: lines.t("panic.nights.today", { cutoff: st.d.cutoffHM || "—" })
              font.family: root.mono; font.pixelSize: Style.font.body; font.bold: true
              color: root.vermilionText
              opacity: 0.75 + 0.25 * loss.progress
            }
            Repeater {
              model: (st.d.history || []).slice(-7).reverse()      // newest first, under tonight
              Text {
                width: parent.width; elide: Text.ElideRight
                textFormat: Text.PlainText
                readonly property var n: modelData
                readonly property string day: lines.date(new Date(n.night + "T12:00:00"), "ddd dd")
                text: lines.t("panic.nights.row", { day: day, cutoff: n.cutoff || "—", seen: n.lastSeen || "—",
                      status: n.complied === null ? lines.t("panic.nights.none") : (n.panic || n.deserter) ? "✕ " + lines.t("panic.nights.broken") : n.complied ? "✓" : "✕ " + lines.t("panic.nights.late", { min: n.lateMin }) })
                font.family: root.mono; font.pixelSize: Style.font.body
                color: n.complied === false ? root.vermilionText : root.fg
                // a row the clip would cut in half is left out whole (opacity: the rows keep their places)
                opacity: nightsCol.y + y + height <= loss.height ? 1 : 0
              }
            }
          }
        }

        Column {
          id: sentenceBlock
          x: parent.width * 0.06
          anchors.bottom: parent.bottom; anchors.bottomMargin: parent.height * 0.08
          width: parent.width * 0.88
          spacing: Style.space(14)
          Rectangle { width: parent.width; height: 1; color: root.artMuted; opacity: 0.4 }
          // the sentence, wrapped to the column (some run past 150 letters)
          Item {
            width: parent.width; height: Math.max(sentenceText.height, sealed.height)
            Text {
              id: sentenceText
              width: parent.width - sealed.width - Style.space(16)
              wrapMode: Text.WordWrap
              textFormat: Text.PlainText; text: surface.sentence
              font.family: root.mono; font.pixelSize: Style.font.body * 1.3; color: root.fg
            }
            Text { id: sealed; anchors.right: parent.right; visible: false; textFormat: Text.PlainText; text: "破"; font.family: root.serif; font.pixelSize: Style.font.body * 1.8; color: root.vermilion }
          }
          // the real input (so input methods work), styled as the typed line and
          // wrapped like the sentence; the wrong letter and the cursor ride at its end
          TextInput {
            id: confessInput
            width: sentenceText.width
            wrapMode: TextInput.Wrap
            font.family: root.mono; font.pixelSize: Style.font.body * 1.3; color: root.accent
            cursorVisible: false
            cursorDelegate: Item {}         // focus turns the stock cursor back on: the "_" below is the cursor
            selectByMouse: false
            persistentSelection: false
            readOnly: surface.typed === surface.sentence && surface.sentence !== ""
            inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
            Accessible.role: Accessible.EditableText
            Accessible.name: surface.sentence
            onTextChanged: confess.commit(text)
            Keys.onPressed: function(ev) {
              if (root.demoKey(ev)) return
              if (ev.key === Qt.Key_Escape) { ev.accepted = true; root.cancelPanic(); return }
              // letter by letter: a held key (the P that opened this, held 0.3 s) is not typing
              if (ev.isAutoRepeat && ev.key !== Qt.Key_Backspace) { ev.accepted = true; return }
              // Tab: the same sentence in English, for a keyboard without this script
              if ((ev.key === Qt.Key_Tab || ev.key === Qt.Key_Backtab) && confess.canSwitch && !confessInput.readOnly) {
                ev.accepted = true; confess.switchLanguage(); return
              }
              // no paste, no shortcuts, no moving the cursor back into the text
              var ctrl = ev.modifiers & (Qt.ControlModifier | Qt.MetaModifier)
              if (ctrl || (ev.key === Qt.Key_Insert && (ev.modifiers & Qt.ShiftModifier)) || ev.key === Qt.Key_Paste
                  || [Qt.Key_Left, Qt.Key_Right, Qt.Key_Up, Qt.Key_Down, Qt.Key_Home, Qt.Key_End, Qt.Key_Delete, Qt.Key_Tab, Qt.Key_Backtab].indexOf(ev.key) >= 0) {
                ev.accepted = true; return
              }
              if (surface.typo) ev.accepted = true
            }
            // where the typed text ends, for the wrong letter and the cursor
            // (the cursor's own rectangle: it follows the layout, positionToRectangle ran before it)
            readonly property rect endRect: confessInput.cursorRectangle
            Row {
              x: confessInput.effectiveHorizontalAlignment === TextInput.AlignRight ? confessInput.endRect.x - width : confessInput.endRect.x
              y: confessInput.endRect.y
              Text {
                id: badChar
                textFormat: Text.PlainText; text: ""
                font.family: root.mono; font.pixelSize: Style.font.body * 1.3; color: root.vermilionText
              }
              Text {
                textFormat: Text.PlainText; text: surface.typo ? "" : "_"
                font.family: root.mono; font.pixelSize: Style.font.body * 1.3; color: root.accent
              }
            }
            // middle-click (primary selection) paste and mouse selection never reach it
            MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: confessInput.forceActiveFocus() }
          }
          Text {
            id: typoLine
            width: parent.width; wrapMode: Text.WordWrap
            textFormat: Text.PlainText; text: ""
            font.family: root.mono; font.pixelSize: Style.font.body; color: root.vermilionText
          }
          // a script your keyboard may not have: the English sentence counts too
          Text {
            visible: confess.canSwitch
            width: parent.width; wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: lines.t(surface.useEn ? "panic.tabNative" : "panic.tabEnglish")
            font.family: root.mono; font.pixelSize: Style.font.body; color: root.accent
          }
          Item {
            width: parent.width; height: Math.max(hintL.height, regretL.height)
            Text {
              id: hintL
              width: parent.width - regretL.width - Style.space(24); wrapMode: Text.WordWrap
              textFormat: Text.PlainText
              text: lines.t("panic.hint", { typed: surface.typed.length, total: surface.sentence.length })
              font.family: root.mono; font.pixelSize: Style.font.body; color: root.muted
            }
            Text {
              id: regretL
              anchors.right: parent.right
              width: Math.min(implicitWidth, parent.width * 0.4); wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignRight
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
        // a binding: the words may arrive after the shell (re)started
        readonly property var waitLines: lines.list("panic.wait")
        property int lastAt: -1

        // also on a shell restart in the middle of the wait (or right after it
        // ran out): look at where it stands now, don't wait for it to move
        function enter() { lastAt = -1; waitLine.full = ""; waitScreen.forceActiveFocus(); waitScreen.check() }
        Keys.onPressed: function(ev) {
          ev.accepted = true
          if (root.demoKey(ev)) return
          if (ev.key === Qt.Key_Escape && root.panicStage === "wait") root.cancelPanic()
        }

        readonly property int total: Number(st.d.panicWaitTotal || 300)
        readonly property int waitLeft: st.d.panicWaitLeft === null || st.d.panicWaitLeft === undefined ? total : Number(st.d.panicWaitLeft)
        readonly property int elapsed: total - waitLeft
        onElapsedChanged: check()
        onWaitLinesChanged: if (waitLine.full === "") { lastAt = -1; check() }
        function check() {
          if (root.panicStage !== "wait" && root.panicStage !== "done") return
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
            confirmTimer.restart()
          }
        }
        Timer { id: confirmTimer; interval: 1500; onTriggered: st.cmd(["panic-confirm"]) }
        // the confirmation can get lost (a restart, a dropped datagram): ask
        // again every 3 s until the daemon opens the door (phase → tregua)
        Timer {
          interval: 3000; repeat: true
          running: root.panicStage === "done" && st.alive && st.d.panicWaitLeft !== null && st.d.panicWaitLeft !== undefined
          onTriggered: st.cmd(["panic-confirm"])
        }
        // the start can get lost too, or be refused: ask again; if he says it
        // was already used tonight, back to the lock
        Timer {
          interval: 4000; repeat: true
          running: root.panicStage === "wait" && st.alive && (st.d.panicWaitLeft === null || st.d.panicWaitLeft === undefined)
          onTriggered: {
            if (st.d.panicUsed) { root.panicStage = ""; lockScreen.enter(); root.refusePanic(); return }
            st.cmd(["panic-start"])
          }
        }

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
            width: waitScreen.width * 0.7; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
            font.pixelSize: Style.font.body * 1.3
          }
          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            width: waitScreen.width * 0.7; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            // "the streak (0) still lives" says nothing: with no streak, just the way back
            text: root.panicStage !== "wait" ? "" : (st.d.streak || 0) > 0 ? lines.t("panic.waitHint", { streak: st.d.streak }) : lines.t("panic.regret")
            font.family: root.mono; font.pixelSize: Style.font.body; color: root.muted
          }
          // the demo shortens the wait; say so, or "five minutes" reads like a lie
          Text {
            visible: !!st.d.demo && root.panicStage === "wait"
            anchors.horizontalCenter: parent.horizontalCenter
            width: waitScreen.width * 0.7; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            // (the demo's wait is always one minute: the words follow the real one)
            text: lines.tn("panic.demoWait", Number(st.d.panicWaitReal || 5), { minutes: Math.round(waitScreen.total / 60), real: Number(st.d.panicWaitReal || 5) })
            font.family: root.mono; font.pixelSize: Style.font.body; color: root.accent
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
        // under the lock's last line (the key legend), never over it
        y: Math.max(parent.height * 0.88, lockScreen.mapFromItem(lockCol, 0, lockCol.height).y + Style.space(14))
        width: Math.min(implicitWidth, parent.width * 0.9); wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: lines.t("panic.refused")
        font.family: root.mono; font.pixelSize: Style.font.body * 1.3; color: root.vermilionText
        Timer { id: refuseHide; interval: 3000; onTriggered: refuseLine.visible = false }
      }

      // a cancel line, shown 2 s over the lock
      Text {
        id: cancelLine
        visible: false
        anchors.horizontalCenter: parent.horizontalCenter
        // under the lock's last line (the key legend), never over it
        y: Math.max(parent.height * 0.88, lockScreen.mapFromItem(lockCol, 0, lockCol.height).y + Style.space(14))
        width: Math.min(implicitWidth, parent.width * 0.9); wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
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
    if (root.stale || !st.alive) return
    if (st.d.panicUsed) { root.refusePanic(); return }
    var s = lines.pick("panic.sentences", root.vars())
    surface.useEn = false
    surface.sentenceNative = s || lines.t("fallback.sentence")
    surface.sentenceEn = root.enSentence(s ? lines.lastPick["panic.sentences"] : -1)
    surface.typed = ""; surface.typo = false
    typoTimer.stop(); badChar.text = ""
    sealed.visible = false
    typoLine.text = ""
    intro.full = lines.pick("panic.intro", root.vars()) || lines.t("fallback.intro")
    root.panicStage = "confess"
    confess.openedAt = Date.now()
    confess.sync()
    confessInput.forceActiveFocus()
  }
  function cancelPanic() {
    // regret after the last letter, before the wait: nothing must follow
    toWait.stop(); finalLaugh.stop(); sealed.visible = false
    if (root.panicStage === "wait") st.cmd(["panic-cancel"])
    root.panicStage = ""
    cancelLine.text = lines.pick("panic.cancel", root.vars()) || lines.t("fallback.cancel")
    cancelLine.visible = true
    cancelHide.restart()
    lockScreen.enter()
  }
}
