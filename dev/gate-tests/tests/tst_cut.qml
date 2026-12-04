import QtQuick
import QtTest
import Harness
import "../work"
import "common.js" as C
Item {
  id: top
  width: 10; height: 10
  Service { id: svc }
  property var log: []
  property bool everCut: false
  property bool captionSeen: false
  property bool lostSeen: false
  Connections { target: svc
    function onCuttingChanged() { if (svc.cutting) top.everCut = true; top.log.push("cutting=" + svc.cutting) }
    function onCutMsChanged() {
      if (svc.h.caption && svc.h.caption.visible) top.captionSeen = true
      if (svc.cutting && svc.cutMs >= 2100) top.lostSeen = true } }
  function localIso(d) {
    function p(n) { return (n < 10 ? "0" : "") + n }
    return d.getFullYear() + "-" + p(d.getMonth() + 1) + "-" + p(d.getDate()) + "T" + p(d.getHours()) + ":" + p(d.getMinutes()) + ":" + p(d.getSeconds())
  }
  TestCase {
    name: "cut"; when: true
    function test_a_cut_plays_at_the_cut() {
      var now = new Date()
      var cutoff = localIso(new Date(now.getTime() + 1000))
      svc.h.st.s = C.state({ phase: "ultimos", cutoff: cutoff, cutAt: null, secsToCutoff: 1 })
      wait(400)
      Fake.clearCmds()
      // the guard's next write: the cut has just happened
      svc.h.st.s = C.state({ phase: "cerrado", cutoff: cutoff, cutAt: localIso(new Date()), secsToCutoff: 0 })
      wait(8200)
      var ex = Fake.execs.map(function(a) { return a.join(" ") })
      var snd = ex.filter(function(e) { return e.indexOf("pw-play") >= 0 }).map(function(e) { return e.replace(/.*\//, "") })
      console.warn("RESULT cut=" + top.everCut + " caption=" + top.captionSeen + " lost=" + top.lostSeen + " sounds=" + JSON.stringify(snd) + " stage=" + JSON.stringify(svc.panicStage) + " lockVisible=" + svc.h.lockScreen.visible)
      verify(top.everCut, "the cut did not play")
      verify(snd.indexOf("shing.ogg") >= 0, "no blade sound")
      verify(snd.indexOf("defeat.ogg") >= 0, "no defeat sound")
      verify(top.captionSeen, "no caption")
      verify(top.lostSeen, "no 'you lost'")
    }

    function test_demo_cut() {
      top.everCut = false; top.captionSeen = false; top.lostSeen = false
      svc.h.st.s = C.state({ phase: "dia", cutAt: null, demo: false }); wait(400)
      var now = new Date(), cutoff = localIso(new Date(now.getTime() + 1000))
      svc.h.st.s = C.state({ phase: "ultimos", cutoff: cutoff, cutAt: null, demo: true }); wait(300)
      Fake.clearCmds()
      svc.h.st.s = C.state({ phase: "cerrado", cutoff: cutoff, cutAt: localIso(new Date()), demo: true }); wait(7500)
      var snd = Fake.execs.map(function(a) { return a.join(" ") }).filter(function(e) { return e.indexOf("pw-play") >= 0 }).map(function(e) { return e.replace(/.*\//, "") })
      console.warn("DEMO cut=" + top.everCut + " lost=" + top.lostSeen + " sounds=" + JSON.stringify(snd))
      verify(top.everCut && top.lostSeen && snd.indexOf("shing.ogg") >= 0)
    }
    function test_wait_at_fall() {
      svc.h.st.s = C.state({ phase: "dia", cutAt: null }); wait(400)
      var now = new Date(), cutoff = localIso(new Date(now.getTime() - 60000))
      svc.h.st.s = C.state({ phase: "tregua", cutoff: cutoff, cutAt: null }); wait(300)
      svc.h.st.s = C.state({ phase: "cerrado", cutoff: cutoff, cutAt: localIso(new Date(now.getTime() - 600000)), panicWaitLeft: 120, panicStarted: localIso(now) }); wait(300)
      console.warn("WAIT stage=" + svc.panicStage)
      compare(svc.panicStage, "wait")
    }
  }
}
