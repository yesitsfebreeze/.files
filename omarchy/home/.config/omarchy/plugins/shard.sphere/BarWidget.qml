import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The sphere at rest: a dot on the bar. A click opens the chat.
BarWidget {
  id: root
  moduleName: "shard.sphere"
  readonly property var sphere: bar?.shell?.serviceFor("shard.sphere") ?? null
  readonly property bool busy: sphere?.working ?? false

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: " "
    tooltipText: strings.t(root.busy ? "working" : "empty")
    onPressed: root.sphere?.toggle()
  }

  Orb {
    anchors.centerIn: parent
    width: Style.space(10); height: width
    working: root.busy && !(root.sphere?.listening ?? false)
    muted: root.sphere !== null && root.sphere.opened && !root.sphere.micOn
    level: root.sphere?.level ?? 0
  }
}
