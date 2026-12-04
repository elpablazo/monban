pragma Singleton
import QtQuick
import Harness
QtObject {
  readonly property bool reduceMotion: Fake.reduceMotion
  function space(px) { return Math.round(px) }
  readonly property QtObject font: QtObject { readonly property string family: "monospace"; readonly property int body: 12; readonly property int displayLarge: 28; readonly property int bodySmall: 11 }
}
