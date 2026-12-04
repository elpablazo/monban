import QtQuick
import QtTest
import Harness
import "../work"
import "common.js" as C
Item {
  id: top
  width: 10; height: 10
  Service { id: svc }
  property bool everCut: false
  property bool revealedDuringCut: false
  property bool negoDuringCut: false
  Connections { target: svc
    function onCuttingChanged() { if (svc.cutting) top.everCut = true }
    function onCutMsChanged() { if (svc.cutting && svc.h.revealT.running) top.revealedDuringCut = true; if (svc.cutting && svc.panicStage === "nego") top.negoDuringCut = true } }
  function localIso(d) {
    function p(n) { return (n < 10 ? "0" : "") + n }
    return d.getFullYear() + "-" + p(d.getMonth() + 1) + "-" + p(d.getDate()) + "T" + p(d.getHours()) + ":" + p(d.getMinutes()) + ":" + p(d.getSeconds())
  }
  function sounds() { return Fake.execs.map(function(a) { return a.join(" ") }).filter(function(e) { return e.indexOf("pw-play") >= 0 }).map(function(e) { return e.replace(/.*\//, "") }) }
  property string cutoff: ""
  function pleadThenFall(extra) {
    top.everCut = false; top.revealedDuringCut = false; top.negoDuringCut = false
    svc.releaseGate(); svc.negotiating = false
    svc.h.st.s = C.state({ phase: "dia", cutAt: null, nego: { id: 0, status: "idle" } }); tc.wait(300)
    top.cutoff = localIso(new Date(Date.now() + 1000))
    var pend = { id: 1, status: "pending", text: "solo diez minutos" }
    svc.h.st.s = C.state({ phase: "ultimos", cutoff: top.cutoff, cutAt: null, nego: pend }); tc.wait(300)
    svc.openNego(); tc.wait(300)
    Fake.clearCmds()
    svc.h.st.s = C.state({ phase: "cerrado", cutoff: top.cutoff, cutAt: localIso(new Date()), nego: pend }); tc.wait(200)
  }
  TestCase {
    id: tc
    name: "plea"; when: true
    function test_a_pending_plea_still_gets_the_cut() {
      pleadThenFall()
      verify(svc.cutting, "the cut must play")
      wait(7000)
      var snd = sounds()
      console.warn("A sounds=" + JSON.stringify(snd) + " stage=" + svc.panicStage + " negotiating=" + svc.negotiating + " thinking=" + svc.h.thinkT.running)
      verify(snd.indexOf("shing.ogg") >= 0 && snd.indexOf("defeat.ogg") >= 0)
      verify(!top.negoDuringCut)
      wait(1500)
      compare(svc.panicStage, "nego")
      verify(svc.h.thinkT.running, "he goes back to thinking")
    }
    function test_b_reply_during_cut_waits() {
      pleadThenFall()
      wait(1500)
      var done = { id: 1, status: "done", verdict: "deny", reply: "No. Duerme.", hit: 2, anger: 1 }
      svc.h.st.s = C.state({ phase: "cerrado", cutoff: top.cutoff, cutAt: localIso(new Date(Date.now() - 1500)), nego: done })
      wait(5500)
      console.warn("B revealedDuringCut=" + top.revealedDuringCut + " stage=" + svc.panicStage)
      verify(!top.revealedDuringCut, "his answer must wait for the cut")
      wait(2000)
      compare(svc.panicStage, "nego")
      verify(svc.revealed > 0, "the answer is shown after the cut")
      wait(1000)
      console.warn("B revealed=" + svc.revealed + " reaction=" + svc.reaction)
      compare(svc.reaction, "否")
    }
    function test_c_grant_during_cut() {
      pleadThenFall()
      wait(1500)
      var done = { id: 1, status: "done", verdict: "grant", reply: "Diez minutos. Ni uno más.", hit: 0, anger: 0, minutes: 10 }
      svc.h.st.s = C.state({ phase: "tregua", cutoff: top.cutoff, cutAt: localIso(new Date(Date.now() - 1500)), nego: done, treguaLeft: 600 })
      wait(300)
      console.warn("C cutting=" + svc.cutting + " stage=" + svc.panicStage + " holdGate=" + svc.holdGate + " gateShown=" + svc.gateShown)
      verify(!svc.cutting); compare(svc.panicStage, "nego"); verify(svc.gateShown)
      wait(1500)
      console.warn("C reaction=" + svc.reaction + " gateShown=" + svc.gateShown)
      compare(svc.reaction, "許")
      wait(4500)
      verify(!svc.gateShown, "the gate goes after his answer")
    }
    function test_d_plea_behind_cut_dropped() {
      pleadThenFall()
      wait(1500)
      svc.h.st.s = C.state({ phase: "cerrado", cutoff: top.cutoff, cutAt: localIso(new Date(Date.now() - 1500)), nego: { id: 1, status: "idle" } })
      wait(5500)
      console.warn("D stage=" + JSON.stringify(svc.panicStage) + " negotiating=" + svc.negotiating + " lock=" + svc.h.lockScreen.visible)
      compare(svc.panicStage, ""); verify(!svc.negotiating); verify(svc.h.lockScreen.visible)
    }
  }
}
