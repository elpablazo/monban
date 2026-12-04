import QtQuick
import QtTest
import Harness
import "../work"
import "common.js" as C
Item {
  id: top
  width: 10; height: 10
  Service { id: svc }
  property var stages: []
  Connections { target: svc; function onPanicStageChanged() { top.stages.push(svc.panicStage) } }
  function localIso(d) {
    function p(n) { return (n < 10 ? "0" : "") + n }
    return d.getFullYear() + "-" + p(d.getMonth() + 1) + "-" + p(d.getDate()) + "T" + p(d.getHours()) + ":" + p(d.getMinutes()) + ":" + p(d.getSeconds())
  }
  TestCase {
    name: "surrender"; when: true
    function test_wait_to_open() {
      var cutoff = localIso(new Date(Date.now() - 3600000))
      svc.h.st.s = C.state({ phase: "cerrado", cutoff: cutoff, cutAt: localIso(new Date(Date.now() - 3000000)) }); wait(400)
      // P, then the sentence is accepted: the daemon starts the wait
      top.stages = []
      svc.panicStage = "wait"; svc.h.waitScreen.enter()
      for (var left = 3; left >= 0; left--) {
        svc.h.st.s = C.state({ phase: "cerrado", cutoff: cutoff, panicWaitLeft: left, panicStarted: localIso(new Date()), panicWaitTotal: 300 })
        wait(1000)
      }
      wait(1700)
      var cmds = Fake.cmds.slice()
      // the daemon opens the door
      svc.h.st.s = C.state({ phase: "tregua", cutoff: cutoff, treguaKind: "panic", treguaLeft: 3600, panicUsed: true }); wait(600)
      var snd = Fake.execs.map(function(a) { return a.join(" ") }).filter(function(e) { return e.indexOf("pw-play") >= 0 }).map(function(e) { return e.replace(/.*\//, "").replace(/_[0-9]+/, "") })
      console.warn("SURR stages=" + JSON.stringify(top.stages) + " cmds=" + JSON.stringify(cmds) + " sounds=" + JSON.stringify(snd) + " gateShown=" + svc.gateShown)
      compare(JSON.stringify(top.stages), JSON.stringify(["wait", "done", ""]))
      verify(cmds.indexOf("panic-confirm") >= 0, "the door is asked to open")
      verify(snd.indexOf("shing.ogg") >= 0 && snd.indexOf("laugh.ogg") >= 0, "the blade and his laugh when the wait ends")
      verify(!svc.gateShown, "the gate lifts")
    }
  }
}
