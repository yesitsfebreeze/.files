import QtQuick
import qs.Commons
import qs.Commons as Commons

// The sphere: a flat circle in the theme's accent color. It grows with the voice, pulses while
// an answer is being worked on, and is only a ring while the microphone is off.
Item {
  id: orb

  property bool working: false
  property bool muted: false
  // How loud it is, 0 to 1.
  property real level: 0

  Behavior on level { NumberAnimation { duration: Style.duration(90) } }

  Rectangle {
    id: circle
    anchors.centerIn: parent
    width: parent.width * (1 + 0.8 * orb.level); height: width
    radius: width / 2
    antialiasing: true
    color: orb.muted ? "transparent" : Commons.Color.accent
    border.width: orb.muted ? Math.max(1, Style.space(2)) : 0
    border.color: Commons.Color.accent

    SequentialAnimation on opacity {
      running: orb.working && orb.visible && Style.duration(100) > 0
      loops: Animation.Infinite
      NumberAnimation { to: 0.45; duration: 700; easing.type: Easing.InOutSine }
      NumberAnimation { to: 1; duration: 700; easing.type: Easing.InOutSine }
      onStopped: circle.opacity = 1
    }
  }
}
