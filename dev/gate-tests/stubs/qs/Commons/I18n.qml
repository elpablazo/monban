pragma Singleton
import QtQuick
import Harness
QtObject {
  readonly property bool rightToLeft: Fake.rtl
  property string language: "es"
  property string decimal: "."
  property string formatLocale: "es"
}
