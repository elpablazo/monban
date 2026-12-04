import QtQuick
Item {
  id: v
  property var model: []
  default property Component delegate
  property alias instances: inst
  Instantiator { id: inst; model: v.model; delegate: v.delegate }
}
