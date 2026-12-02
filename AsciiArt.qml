import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons

// Draws one piece of Monban's block art (assets/ascii/<art>.txt) coloured
// cell by cell from its .map: f fg · m muted · a accent · g gold · s vermilion.
Canvas {
  id: root
  property string art: ""                 // e.g. "mask/mask_watching"
  property real cell: 14                  // font pixel size; cells are ~0.6 wide
  property string family: "monospace"
  property color fg: Commons.Color.foreground
  property color muted: Commons.Color.muted
  property color accent: Commons.Color.accent
  property color gold: "#c9a24a"
  property color vermilion: "#D0331F"
  property real eyesOff: 0                // 1 = paint vermilion cells as muted (blink)
  property var rows: []
  property var maps: []
  readonly property string base: decodeURIComponent(Qt.resolvedUrl("assets/ascii/").toString().replace("file://", ""))
  readonly property int cols: { var m = 0; for (var i = 0; i < rows.length; i++) m = Math.max(m, rows[i].length); return m }
  // terminal-like cell, 1:2
  readonly property real cw: cell * 0.5
  readonly property real ch: cell
  // quadrant glyph -> bits (1 TL, 2 TR, 4 BL, 8 BR)
  readonly property var quads: ({ "▘": 1, "▝": 2, "▀": 3, "▖": 4, "▌": 5, "▞": 6, "▛": 7, "▗": 8, "▚": 9, "▐": 10, "▜": 11, "▄": 12, "▙": 13, "▟": 14, "█": 15 })

  implicitWidth: cols * cw
  implicitHeight: rows.length * ch

  FileView { id: txt; path: root.art ? root.base + root.art + ".txt" : ""; blockLoading: false; printErrors: false
    onLoaded: { root.rows = txt.text().replace(/\n$/, "").split("\n"); root.requestPaint() } }
  FileView { id: map; path: root.art ? root.base + root.art + ".map" : ""; blockLoading: false; printErrors: false
    onLoaded: { root.maps = map.text().replace(/\n$/, "").split("\n"); root.requestPaint() } }

  onFgChanged: requestPaint()
  onEyesOffChanged: requestPaint()
  onCellChanged: requestPaint()

  function colorFor(c) {
    switch (c) {
      case "m": return root.muted
      case "a": return root.accent
      case "g": return root.gold
      case "s": return root.eyesOff > 0 ? root.muted : root.vermilion
      default: return root.fg
    }
  }

  onPaint: {
    var ctx = getContext("2d")
    ctx.reset()
    ctx.font = Math.round(root.cell) + "px \"" + root.family + "\""
    ctx.textBaseline = "top"
    for (var y = 0; y < rows.length; y++) {
      var line = rows[y], m = maps[y] || ""
      for (var x = 0; x < line.length; x++) {
        var ch = line[x]
        if (ch === " ") continue
        ctx.fillStyle = colorFor(m[x] || "f")
        var q = root.quads[ch]
        var px = x * root.cw, py = y * root.ch, hw = root.cw / 2, hh = root.ch / 2
        if (q !== undefined) {
          // +0.5 px overlap so neighbouring cells never show hairline seams
          if (q & 1) ctx.fillRect(px, py, hw + 0.5, hh + 0.5)
          if (q & 2) ctx.fillRect(px + hw, py, hw + 0.5, hh + 0.5)
          if (q & 4) ctx.fillRect(px, py + hh, hw + 0.5, hh + 0.5)
          if (q & 8) ctx.fillRect(px + hw, py + hh, hw + 0.5, hh + 0.5)
        } else {
          ctx.fillText(ch, px, py)
        }
      }
    }
  }
}
