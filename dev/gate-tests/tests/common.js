.pragma library
// a daemon state.json as write_live() builds it, defaults for a closed gate
function state(over) {
  var now = Date.now() / 1000
  var base = {
    t: now, now: new Date().toISOString().slice(0, 19), phase: "cerrado", night: "2026-12-03",
    cutoff: "2026-12-03T23:20:00", cutoffHM: "23:20", targetCutoffHM: "23:00", wake: "2026-12-04T08:00:00", wakeHM: "08:00",
    secsToCutoff: -600, secsToWake: 30000, treguaLeft: 0, cutAt: null, demo: false, demoLeft: 0,
    judge: "ninguno", judgeSetting: "auto", openrouterKey: false, judgeStatus: null, sendTitles: true, reduceMotion: false,
    agentName: "", panicUsed: false, contractRestored: false, wakeEpoch: now + 30000, panicWaitTotal: 300, panicWaitReal: 5,
    panicStarted: null, panicWaitLeft: null, panicCount: 0, mode: "transicion", strict: false, setup: true, offsetMin: 60,
    atTarget: false, toMaintenance: 7, streak: 4, baselineSleep: "01:30", baselineCutoff: "00:50", baselineOffsetMin: 110,
    goalCutoffHM: "23:20", pending: [], nego: { id: 0, status: "idle" }, negoStage: "after", negoCap: 15, negoAnger: 0,
    negoAttempts: 0, negoMax: 3, negoLog: [], bestStreak: 4, nightsKept: 4, name: "Pablo", treguaKind: "", week: [],
    history: [], canEdit: false, settings: {}, budget: 90, budgetUsed: 0, debtMin: 0, extensionMin: 0, weekend: false, lastNight: null
  }
  for (var k in over) base[k] = over[k]
  return base
}
