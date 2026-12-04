import QtQuick
QtObject { property bool enabled; property int timeout; property bool respectInhibitors; property bool isIdle: false
  onEnabledChanged: isIdle = false }
