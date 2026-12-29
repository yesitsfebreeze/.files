import QtQuick
import QtQuick.Controls as Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The chat behind the dot on the bar. The hotkey opens it and, pressed
// again, sends and closes; Enter sends and stays; Escape closes without sending. Held, the hotkey
// records a command without the chat and sends it on release.
Item {
  id: root
  visible: false

  property bool opened: false
  property bool micOn: false
  property bool micWanted: true
  property real level: 0
  property bool hearing: false
  property int writing: 0
  property bool working: false
  property string step: ""
  property string problem: ""
  // Steps that wait for a yes or no.
  property var asks: []
  // The message being typed or said, kept while the chat is closed.
  property string draft: ""
  // The answer shown beside the sphere while the chat is closed.
  property string bubble: ""
  // While the hotkey is down, and whether it is down long enough to be talking and not a tap.
  property bool pressed: false
  property bool talking: false
  // A command said while holding: its words, apart from the draft, until it is sent.
  property bool blurting: false
  property string blurt: ""
  readonly property bool listening: micOn && (opened || talking)
  property int flushes: 0
  property var waiting: ({})
  readonly property int history: 100

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }
  ListModel { id: chat }

  function tell(message) {
    if (!helper.running) helper.running = true
    helper.write(JSON.stringify(message) + "\n")
  }

  function open() {
    if (opened) return
    opened = true
    problem = ""
    bubble = ""
    tell({ type: "open" })
    if (!micWanted) tell({ type: "mic", on: false })
  }

  function close() {
    if (!opened) return
    opened = false
    hearing = false
    level = 0
    tell({ type: "close" })
  }

  // What is still being said comes first, then the message goes.
  function submit(thenClose) {
    var id = ++flushes
    waiting[id] = true
    tell({ type: "flush", id: id })
    if (thenClose) close()
  }

  // The microphone starts with the press, or the first word would be missing.
  function press() {
    if (pressed) return
    pressed = true
    talking = false
    if (!opened) { problem = ""; tell({ type: "mic", on: true }) }
    else if (!micOn) tell({ type: "mic", on: true })
    holdTimer.restart()
  }

  function release() {
    if (!pressed) return
    pressed = false
    holdTimer.stop()
    if (!talking) return toggle()
    talking = false
    if (opened) { submit(false); if (!micWanted) tell({ type: "mic", on: false }) }
    else {
      var id = ++flushes
      waiting[id] = true
      tell({ type: "flush", id: id })
      level = 0
      tell({ type: "close" })
    }
  }

  // It was another shortcut, or nobody let go: forget what was heard.
  function abort() {
    if (!pressed) return
    pressed = false
    holdTimer.stop()
    var talked = talking
    talking = false
    if (opened) { if (!micWanted) tell({ type: "mic", on: false }); return }
    blurting = false
    blurt = ""
    level = 0
    writing = 0
    tell({ type: "drop" })
    tell({ type: "close" })
  }

  Timer {
    id: holdTimer
    interval: 300
    onTriggered: {
      root.talking = true
      if (!root.opened) {
        root.blurting = true
        root.blurt = ""
        root.bubble = ""
        root.tell({ type: "open" })
      }
      overdue.restart()
    }
  }
  Timer { id: overdue; interval: 90000; onTriggered: if (root.talking) root.abort() }

  function toggle() { if (opened) submit(true); else open() }

  function cancel() {
    waiting = ({})
    writing = 0
    if (helper.running) tell({ type: "drop" })
    close()
  }

  function forget() {
    waiting = ({})
    writing = 0
    chat.clear()
    draft = ""
    bubble = ""
    step = ""
    problem = ""
    asks = []
    working = false
    tell({ type: "drop" })
    tell({ type: "forget" })
  }

  function settle(yes) {
    if (!asks.length) return
    tell({ type: "settle", id: asks[0].id, yes: yes })
  }

  function stop() { if (working) tell({ type: "interrupt" }) }

  function setMic(on) {
    micWanted = on
    tell({ type: "mic", on: on })
  }

  function send() {
    var said = blurting
    var text = (said ? blurt : draft).trim()
    if (said) { blurting = false; blurt = "" }
    if (!text) return
    // What was understood, until the answer takes its place.
    if (said && !opened) { bubble = "› " + text; bubbleTimer.restart() }
    if (!said) draft = ""
    chat.append({ mine: true, body: text })
    chat.append({ mine: false, body: "" })
    while (chat.count > history) chat.remove(0)
    working = true
    step = ""
    problem = ""
    tell({ type: "ask", text: text })
  }

  // The answer being written: the first one still empty or the last.
  property int answering: -1
  function answerRow() {
    if (answering < 0 || answering >= chat.count) {
      for (var i = 0; i < chat.count; i++) if (!chat.get(i).mine && !chat.get(i).body) { answering = i; return i }
      answering = chat.count - 1
    }
    return answering
  }
  function write(text) {
    var row = answerRow()
    if (row >= 0) chat.setProperty(row, "body", (chat.get(row).body + text).slice(0, 20000))
  }
  function finished() {
    var row = answerRow()
    if (!opened && row >= 0) { bubble = chat.get(row).body; bubbleTimer.restart() }
    answering = -1
  }

  function hear(line) {
    var said
    try { said = JSON.parse(line) } catch (e) { return }
    switch (said.type) {
    case "level": level = opened || talking ? said.value : 0; break
    case "mic":
      micOn = said.on
      if (!said.on) { level = 0; hearing = false }
      if (said.text) problem = said.text
      break
    case "hearing": hearing = true; break
    case "transcribing": hearing = false; writing++; break
    case "heard":
      writing = Math.max(0, writing - 1)
      if (said.problem) problem = said.problem
      if (!said.text) break
      if (blurting) blurt += (blurt ? " " : "") + said.text
      else draft += (draft && !/\s$/.test(draft) ? " " : "") + said.text
      break
    case "flushed":
      if (waiting[said.id]) { delete waiting[said.id]; send() }
      break
    case "delta": write(said.text); break
    case "tool": step = said.name; break
    case "leads": if (opened && !draft.trim()) close(); break
    case "ask":
      asks = asks.concat([said])
      if (!opened) { bubble = strings.t("asks") + "\n" + said.text; bubbleTimer.stop() }
      break
    case "settled": asks = asks.filter(ask => ask.id !== said.id); break
    case "done": step = ""; working = said.busy; finished(); break
    case "error":
      write(said.text)
      working = false
      step = ""
      finished()
      break
    }
  }

  Process {
    id: helper
    command: ["node", Qt.resolvedUrl("helper.mjs").toString().replace("file://", "")]
    stdinEnabled: true
    stdout: SplitParser { onRead: data => root.hear(data) }
    stderr: SplitParser { onRead: data => console.warn("sphere", data) }
    onExited: {
      root.micOn = false
      root.hearing = false
      root.writing = 0
      root.level = 0
      root.waiting = ({})
      root.talking = false
      root.blurting = false
      root.asks = []
      if (root.working) { root.write("…"); root.working = false; root.finished() }
    }
  }

  Timer {
    id: bubbleTimer
    interval: 6000 + Math.min(12000, root.bubble.length * 50)
    onTriggered: if (over.hovered) restart(); else root.bubble = ""
  }

  ShellIpc {
    target: "sphere"
    function press(): string { root.press(); return "ok" }
    function release(): string { root.release(); return "ok" }
    function abort(): string { root.abort(); return "ok" }
    function toggle(): string { root.toggle(); return "ok" }
    function open(): string { root.open(); return "ok" }
    function close(): string { root.cancel(); return "ok" }
    // Types into the chat without sending.
    function stop(): string { root.stop(); return "ok" }
    function say(text: string): string { root.draft = text.slice(0, 4000); return "ok" }
    function status(): string {
      var last = chat.count ? chat.get(chat.count - 1) : null
      return JSON.stringify({ opened: root.opened, mic: root.micOn, talking: root.talking, blurt: root.blurt, working: root.working, writing: root.writing, draft: root.draft, messages: chat.count, last: last ? last.body : "", bubble: root.bubble, problem: root.problem, step: root.step, asks: root.asks.length })
    }
  }

  // While the chat is closed: the answer to what was asked last, above the bar.
  PanelWindow {
    id: small
    visible: !root.opened && root.bubble !== ""
    anchors.bottom: true
    implicitWidth: Style.space(440)
    implicitHeight: Style.space(220)
    exclusionMode: ExclusionMode.Normal
    exclusiveZone: 0
    color: "transparent"
    WlrLayershell.namespace: "omarchy-sphere"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    mask: Region { item: note }

    BorderSurface {
      id: note
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom
      anchors.bottomMargin: Style.space(8)
      width: Math.min(small.width, noteText.implicitWidth + Style.space(28))
      height: noteText.height + Style.space(20)
      color: Util.alpha(Commons.Color.background, 0.96)
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, 1)
      radius: Style.cornerRadius
      Text {
        id: noteText
        anchors.centerIn: parent
        width: Math.min(implicitWidth, small.width - Style.space(28))
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        maximumLineCount: 7
        elide: Text.ElideRight
        text: root.bubble
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }
      HoverHandler { id: over }
      TapHandler { onTapped: root.open() }
    }
  }

  OverlayWindow {
    id: big
    shown: root.opened
    WlrLayershell.namespace: "omarchy-sphere-chat"
    onShownChanged: if (shown) Qt.callLater(function() { input.forceActiveFocus(); input.cursorPosition = input.length; list.positionViewAtEnd() })

    MouseArea { anchors.fill: parent; onClicked: root.cancel() }

    BorderSurface {
      id: card
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom
      anchors.bottomMargin: Style.space(40)
      width: Math.min(parent.width - Style.space(40), Style.space(560))
      height: body.height + Style.space(28)
      color: Util.alpha(Commons.Color.background, 0.97)
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, 1)
      radius: Style.cornerRadius
      // Clicks here do not close it.
      MouseArea { anchors.fill: parent }

      Column {
        id: body
        x: Style.space(14); y: Style.space(14)
        width: parent.width - Style.space(28)
        spacing: Style.space(10)

        ListView {
          id: list
          width: parent.width
          height: Math.min(contentHeight, big.height * 0.55)
          visible: count > 0
          clip: true
          spacing: Style.space(10)
          model: chat
          boundsBehavior: Flickable.StopAtBounds
          onContentHeightChanged: Qt.callLater(positionViewAtEnd)
          delegate: Item {
            id: row
            required property bool mine
            required property string body
            required property int index
            width: list.width
            height: body ? words.height + (mine ? Style.space(12) : 0) : 0
            Rectangle {
              visible: row.mine
              anchors.right: parent.right
              width: words.width + Style.space(20); height: parent.height
              radius: Style.cornerRadius
              color: Util.alpha(Commons.Color.accent, 0.18)
            }
            Text {
              id: words
              anchors.verticalCenter: parent.verticalCenter
              x: row.mine ? row.width - width - Style.space(10) : 0
              width: Math.min(implicitWidth, row.width * (row.mine ? 0.85 : 1))
              textFormat: Text.PlainText
              wrapMode: Text.Wrap
              text: row.body
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }
          }
        }

        Text {
          visible: root.working && !root.asks.length
          width: parent.width
          textFormat: Text.PlainText
          elide: Text.ElideRight
          text: (root.step || strings.t("working")) + "…  ·  " + strings.t("stops")
          color: Commons.Color.accent
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        // One step at a time, in its own words.
        Column {
          visible: root.asks.length > 0
          width: parent.width
          spacing: Style.space(8)
          Text {
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            text: strings.t("asks") + (root.asks.length && root.asks[0].why ? "  " + root.asks[0].why : "")
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }
          Text {
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.WrapAnywhere
            maximumLineCount: 12
            elide: Text.ElideRight
            text: root.asks.length ? root.asks[0].text : ""
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }
          Row {
            spacing: Style.space(8)
            Button { text: strings.t("allow"); onClicked: root.settle(true) }
            Button { text: strings.t("refuse"); onClicked: root.settle(false) }
          }
        }

        Controls.ScrollView {
          width: parent.width
          height: Math.min(input.implicitHeight, Style.space(150))
          Controls.TextArea {
            id: input
            wrapMode: TextEdit.Wrap
            textFormat: TextEdit.PlainText
            text: root.draft
            onTextChanged: if (text !== root.draft) root.draft = text
            placeholderText: strings.t("empty")
            placeholderTextColor: Util.alpha(Commons.Color.popups.text, 0.45)
            color: Commons.Color.popups.text
            selectionColor: Style.selectionFillFor(Commons.Color.foreground, Commons.Color.accent)
            selectedTextColor: color
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            padding: Style.space(8)
            background: Rectangle {
              radius: Style.cornerRadius
              color: Util.alpha(Commons.Color.popups.text, 0.06)
            }
            Keys.onPressed: event => {
              if (root.asks.length && event.modifiers === Qt.ControlModifier && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) root.settle(true)
              else if (root.asks.length && event.modifiers === Qt.ControlModifier && event.key === Qt.Key_Backspace) root.settle(false)
              else if (root.working && event.modifiers === Qt.ControlModifier && event.key === Qt.Key_C && !input.selectedText) root.stop()
              else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !(event.modifiers & Qt.ShiftModifier)) root.submit(false)
              else if (event.key === Qt.Key_Escape) root.cancel()
              else if (event.key === Qt.Key_M && event.modifiers === Qt.ControlModifier) root.setMic(!root.micWanted)
              else if (event.key === Qt.Key_N && event.modifiers === Qt.ControlModifier) root.forget()
              else return
              event.accepted = true
            }
            Connections {
              target: root
              // Spoken words land at the end.
              function onDraftChanged() { if (input.text !== root.draft) { input.text = root.draft; input.cursorPosition = input.length } }
            }
          }
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          wrapMode: Text.Wrap
          text: root.problem ? root.problem
            : (root.hearing ? strings.t("hearing") : root.writing ? strings.t("transcribing") : strings.t(root.micOn ? "listening" : "muted")) + "  ·  " + strings.t("keys")
          color: root.problem ? Commons.Color.urgent : Commons.Color.popups.text
          opacity: root.problem ? 1 : 0.5
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }
      }
    }
  }
}
