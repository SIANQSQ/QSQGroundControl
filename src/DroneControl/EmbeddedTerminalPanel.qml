import QGroundControl
import QGroundControl.Controls
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

/// @brief A single embedded terminal panel with output area and command input.
/// Binds to an EmbeddedTerminal C++ backend instance.
Rectangle {
    id: terminalRoot

    property var terminal: null

    border.color: "#3a4658"
    border.width: 1
    color: "#171b22"
    implicitHeight: 100

    // Required for Loader to size correctly in a Layout
    implicitWidth: 200

    QGCPalette {
        id: qgcPal

        colorGroupEnabled: true
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 6
        spacing: 6

        // ── Header bar ────────────────────────────
        Rectangle {
            Layout.fillWidth: true
            color: "#222a35"
            implicitHeight: barRow.implicitHeight + 8
            radius: 4

            RowLayout {
                id: barRow

                anchors.fill: parent
                anchors.margins: 5
                spacing: 6

                QGCLabel {
                    color: "#e6edf3"
                    font.bold: true
                    text: qsTr("Terminal")
                }

                QGCLabel {
                    color: terminalRoot.terminal && terminalRoot.terminal.running ? "#57d6a1" : "#aeb8c5"
                    font.pixelSize: ScreenTools.defaultFontPixelHeight * 0.85
                    text: terminalRoot.terminal && terminalRoot.terminal.running ? qsTr("Running") : qsTr("Stopped")
                }

                Item {
                    Layout.fillWidth: true
                }

                QGCButton {
                    Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 9
                    text: terminalRoot.terminal && terminalRoot.terminal.running ? qsTr("Stop") : qsTr("Start")

                    onClicked: {
                        if (terminalRoot.terminal) {
                            if (terminalRoot.terminal.running) {
                                terminalRoot.terminal.stop();
                            } else {
                                terminalRoot.terminal.start();
                            }
                        }
                    }
                }
            }
        }

        // ── Output area ───────────────────────────
        ScrollView {
            id: scrollView

            Layout.fillHeight: true
            Layout.fillWidth: true
            clip: true
            contentWidth: availableWidth

            TextArea {
                id: outputArea

                background: null
                color: "#d4d4d4"
                font.family: "Consolas, 'Courier New', monospace"
                font.pixelSize: ScreenTools.defaultFontPixelHeight * 0.65
                readOnly: true
                selectByMouse: true
                text: terminalRoot.terminal ? terminalRoot.terminal.output : ""
                textFormat: TextEdit.PlainText
                width: scrollView.availableWidth
                wrapMode: TextEdit.Wrap
            }
        }

        // ── Input bar ─────────────────────────────
        Rectangle {
            Layout.fillWidth: true
            color: "#222a35"
            implicitHeight: inputRow.implicitHeight + 6
            radius: 4

            RowLayout {
                id: inputRow

                anchors.fill: parent
                anchors.margins: 5
                spacing: 6

                QGCLabel {
                    color: "#57d6a1"
                    font.bold: true
                    font.family: "Consolas, 'Courier New', monospace"
                    text: ">"
                }

                TextField {
                    id: cmdInput

                    Layout.fillWidth: true
                    color: "#d4d4d4"
                    font.family: "Consolas, 'Courier New', monospace"
                    font.pixelSize: ScreenTools.defaultFontPixelHeight * 0.65

                    background: Rectangle {
                        border.color: cmdInput.activeFocus ? "#3d92c9" : "#3a4658"
                        border.width: 1
                        color: "#11161d"
                        radius: 3
                    }

                    onAccepted: {
                        if (terminalRoot.terminal && text.trim() !== "") {
                            terminalRoot.terminal.sendCommand(text);
                            text = "";
                        }
                    }
                }

                QGCButton {
                    Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 8
                    text: qsTr("Send")

                    onClicked: {
                        if (terminalRoot.terminal && cmdInput.text.trim() !== "") {
                            terminalRoot.terminal.sendCommand(cmdInput.text);
                            cmdInput.text = "";
                        }
                    }
                }
            }
        }
    }

    // Auto-scroll to bottom on new output
    Connections {
        function onOutputChanged() {
            // Defer scroll to let TextArea update its contentHeight
            scrollTimer.restart();
        }

        function onRunningChanged() {
            if (terminalRoot.terminal && terminalRoot.terminal.running) {
                cmdInput.forceActiveFocus();
            }
        }

        target: terminalRoot.terminal
    }

    Timer {
        id: scrollTimer

        interval: 16
        repeat: false

        onTriggered: {
            var vbar = scrollView.ScrollBar.vertical;
            if (vbar) {
                vbar.position = Math.max(0.0, 1.0 - vbar.size);
            }
        }
    }
}
