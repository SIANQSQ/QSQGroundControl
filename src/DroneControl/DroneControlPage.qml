import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

Rectangle {
    id: panelRoot

    anchors.fill: parent

    color: qgcPal.windowShade
    radius: ScreenTools.defaultFontPixelHeight
    border.color: qgcPal.groupBorder
    border.width: 1

    QGCPalette {
        id: qgcPal
        colorGroupEnabled: true
    }

    // ── external control ──────────────────────────────
    property bool showCloseButton: false
    signal closeRequested()

    // ── data definitions ──────────────────────────────
    readonly property var _stateDefs: [
        {label: qsTr("空"), value:-1},
        {label: qsTr("等待"), value:0},
        {label: qsTr("起飞"), value:1},
        {label: qsTr("目标"), value:2},
        {label: qsTr("返回"), value:3},
        {label: qsTr("降落"), value:4},
        {label: qsTr("侦察"), value:5},
        {label: qsTr("瞄准"), value:6}
    ]

    readonly property var _servoDefs: [
        {text: qsTr("1开关"), id:1}, {text: qsTr("2开关"), id:2},
        {text: qsTr("1开"),   id:3}, {text: qsTr("1关"),   id:4},
        {text: qsTr("2开"),   id:5}, {text: qsTr("2关"),   id:6},
        {text: qsTr("12开"), id:7}, {text: qsTr("12关"), id:8}
    ]

    // ════════════════════════════════════════════════════
    // Top section: header + connection + main content
    // ════════════════════════════════════════════════════
    ColumnLayout {
        id: topSection
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: ScreenTools.defaultFontPixelHeight * 0.5
        anchors.margins: ScreenTools.defaultFontPixelWidth
        spacing: ScreenTools.defaultFontPixelHeight * 0.4

        // ── Header ────────────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            QGCLabel {
                text: qsTr("QSQ DroneControl")
                font.bold: true
                font.pointSize: ScreenTools.largeFontPointSize * 1.2
            }
            Item { Layout.fillWidth: true }
            Rectangle {
                width: ScreenTools.defaultFontPixelHeight * 0.8
                height: width
                radius: width / 2
                color: DroneControllerBackend.statusColor
            }
            QGCLabel {
                text: DroneControllerBackend.statusText
                color: DroneControllerBackend.statusColor
            }
            QGCButton {
                text: qsTr("✕ 关闭")
                visible: showCloseButton
                onClicked: panelRoot.closeRequested()
            }
        }

        // ── Connection ────────────────────────────────
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: connRow.implicitHeight + 10
            color: qgcPal.window

            RowLayout {
                id: connRow
                anchors.centerIn: parent
                width: parent.width - 20

                QGCLabel { text: qsTr("IP") }
                QGCTextField {
                    Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 16
                    text: DroneControllerBackend.ip
                    onTextChanged: DroneControllerBackend.ip = text
                }

                QGCButton {
                    text: qsTr("1号")
                    onClicked: DroneControllerBackend.setDroneIP(1)
                }

                QGCButton {
                    text: qsTr("2号")
                    onClicked: DroneControllerBackend.setDroneIP(2)
                }

                QGCLabel { text: qsTr("端口") }
                QGCTextField {
                    Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 7
                    text: DroneControllerBackend.port.toString()
                    onTextChanged: {
                        var v = parseInt(text)
                        if (!isNaN(v)) DroneControllerBackend.port = v
                    }
                }

                QGCLabel { text: qsTr("超时(s)") }
                QGCTextField {
                    Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 5
                    text: DroneControllerBackend.timeout.toString()
                    onTextChanged: {
                        var v = parseFloat(text)
                        if (!isNaN(v)) DroneControllerBackend.timeout = v
                    }
                }

                QGCLabel {
                    Layout.fillWidth: true
                    text: DroneControllerBackend.lastUrl || qsTr("─ 等待指令 ─")
                    elide: Text.ElideMiddle
                    color: qgcPal.textShade
                }
            }
        }

        // ── Main content row ──────────────────────────
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: ScreenTools.defaultFontPixelWidth

            // --- LEFT (55%): Mode + Log -----------------
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: parent.width * 0.55

                // Mode Control
                Rectangle {
                    Layout.fillWidth: true
                    color: qgcPal.window
                    implicitHeight: modeGrid.implicitHeight + 10

                    GridLayout {
                        id: modeGrid
                        anchors.centerIn: parent
                        width: parent.width - 20
                        columns: 4
                        rowSpacing: 4
                        columnSpacing: 4

                        QGCLabel { text: qsTr("📡 模式控制"); font.bold: true; Layout.columnSpan: 4 }

                        Repeater {
                            model: panelRoot._stateDefs
                            QGCButton {
                                text: modelData.label + " (" + modelData.value + ")"
                                Layout.fillWidth: true
                                // 起飞按钮保持绿色，其余按钮使用与舵机按钮一致的默认灰色
                                backgroundColor: modelData.value === 1 ? "#4caf50" : qgcPal.button
                                textColor: modelData.value === 1 ? "white" : qgcPal.buttonText
                                onClicked: DroneControllerBackend.sendState(modelData.value)
                            }
                        }
                    }
                }

                // Log
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    color: qgcPal.window

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 10

                        QGCLabel {
                            text: qsTr("📋 请求日志")
                            font.bold: true
                        }

                        ScrollView {
                            id: logScrollView

                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            clip: true
                            contentWidth: availableWidth
                            contentHeight: logText.implicitHeight

                            // 日志变化后不要把 position 设置为 1.0。
                            // ScrollBar 的合法最大位置是 1.0 - size；
                            // 设置为 1.0 会越过真实底部，出现大片空白。
                            function requestScrollToBottom() {
                                logScrollTimer.restart()
                            }

                            function scrollToBottom() {
                                var verticalBar = logScrollView.ScrollBar.vertical

                                if (!verticalBar) {
                                    return
                                }

                                verticalBar.position = Math.max(
                                    0.0,
                                    1.0 - verticalBar.size
                                )
                            }

                            Timer {
                                id: logScrollTimer

                                // 等待 Text 和 ScrollView 在下一帧完成高度计算
                                interval: 16
                                repeat: false

                                onTriggered: logScrollView.scrollToBottom()
                            }

                            Text {
                                id: logText

                                width: logScrollView.availableWidth

                                font.family: ScreenTools.normalFontFamily
                                font.pixelSize: ScreenTools.defaultFontPixelHeight * 0.7

                                color: qgcPal.text
                                text: DroneControllerBackend.logText
                                wrapMode: Text.Wrap

                                // 文本换行、窗口尺寸变化等也可能改变实际高度。
                                // 高度稳定后重新定位到合法的底部位置。
                                onImplicitHeightChanged: {
                                    logScrollView.requestScrollToBottom()
                                }
                            }
                        }
                    }
                }
            }

            // --- RIGHT (45%): Goal → PID → Servo ---------
            ScrollView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: parent.width * 0.45

                ColumnLayout {
                    width: parent.width
                    spacing: 8

                    // Goal Control
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: goalCol.implicitHeight + 10
                        color: qgcPal.window

                        ColumnLayout {
                            id: goalCol
                            anchors.fill: parent
                            anchors.margins: ScreenTools.defaultFontPixelWidth * 0.75
                            spacing: ScreenTools.defaultFontPixelHeight * 0.2

                            QGCLabel {
                                text: qsTr("🎯 目标控制 /setgoal")
                                font.bold: true
                            }

                            GridLayout {
                                Layout.fillWidth: true
                                columns: 4
                                rowSpacing: 2
                                columnSpacing: ScreenTools.defaultFontPixelWidth * 0.3

                                QGCLabel { text: qsTr("位置"); font.bold: true; Layout.columnSpan: 2 }
                                QGCLabel { text: qsTr("速度"); font.bold: true; Layout.columnSpan: 2 }

                                QGCLabel { text: "px" }
                                QGCTextField { id: pxField; text: "0"; Layout.fillWidth: true }
                                QGCLabel { text: "vx" }
                                QGCTextField { id: vxField; text: "0"; Layout.fillWidth: true }

                                QGCLabel { text: "py" }
                                QGCTextField { id: pyField; text: "0"; Layout.fillWidth: true }
                                QGCLabel { text: "vy" }
                                QGCTextField { id: vyField; text: "0"; Layout.fillWidth: true }

                                QGCLabel { text: "pz" }
                                QGCTextField { id: pzField; text: "2"; Layout.fillWidth: true }
                                QGCLabel { text: "pz" }
                                QGCTextField { id: pzVelField; text: "2"; Layout.fillWidth: true }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                QGCButton {
                                    text: qsTr("位置控制")
                                    Layout.fillWidth: true
                                    onClicked: DroneControllerBackend.sendPositionControl(
                                        parseFloat(pxField.text),
                                        parseFloat(pyField.text),
                                        parseFloat(pzField.text))
                                }
                                QGCButton {
                                    text: qsTr("速度控制")
                                    Layout.fillWidth: true
                                    onClicked: DroneControllerBackend.sendVelocityControl(
                                        parseFloat(vxField.text),
                                        parseFloat(vyField.text),
                                        parseFloat(pzVelField.text))
                                }
                            }
                        }
                    }

                    // PID Tuning
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: pidCol.implicitHeight + 10
                        color: qgcPal.window

                        ColumnLayout {
                            id: pidCol
                            anchors.fill: parent
                            anchors.margins: ScreenTools.defaultFontPixelWidth * 0.75
                            spacing: ScreenTools.defaultFontPixelHeight * 0.2

                            QGCLabel {
                                text: qsTr("📐 PID 调参")
                                font.bold: true
                            }

                            GridLayout {
                                Layout.fillWidth: true
                                columns: 4
                                rowSpacing: 2
                                columnSpacing: ScreenTools.defaultFontPixelWidth * 0.3

                                QGCLabel { text: "kp" }
                                QGCTextField { id: kpField; text: "2.0"; Layout.fillWidth: true }
                                QGCLabel { text: "ki" }
                                QGCTextField { id: kiField; text: "0.05"; Layout.fillWidth: true }
                                QGCLabel { text: "kd" }
                                QGCTextField { id: kdField; text: "0.1"; Layout.fillWidth: true }
                                QGCLabel { text: "deadzone" }
                                QGCTextField { id: dzField; text: "0.05"; Layout.fillWidth: true }
                                QGCLabel { text: "limit" }
                                QGCTextField { id: limField; text: "50.0"; Layout.fillWidth: true }
                                Item { Layout.fillWidth: true }
                            }

                            QGCButton {
                                text: qsTr("发送 PID 参数")
                                Layout.fillWidth: true
                                onClicked: DroneControllerBackend.sendPID(
                                    parseFloat(kpField.text),
                                    parseFloat(kiField.text),
                                    parseFloat(kdField.text),
                                    parseFloat(dzField.text),
                                    parseFloat(limField.text))
                            }
                        }
                    }

                    // Servo Control
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 100
                        color: qgcPal.window

                        ColumnLayout {
                            anchors.fill: parent

                            QGCLabel {
                                text: qsTr("⚙ 舵机控制")
                                font.bold: true
                            }

                            GridLayout {
                                columns: 4

                                Repeater {
                                    model: panelRoot._servoDefs

                                    QGCButton {
                                        text: modelData.text
                                        Layout.fillWidth: true
                                        onClicked: DroneControllerBackend.sendThrow(modelData.id)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ════════════════════════════════════════════════════
    // Bottom: Telemetry — full width, pinned at bottom
    // ════════════════════════════════════════════════════
    Rectangle {
        id: telemetryPanel
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: ScreenTools.defaultFontPixelWidth
        anchors.top: topSection.bottom
        anchors.topMargin: ScreenTools.defaultFontPixelHeight * 0.4
        color: qgcPal.window

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: ScreenTools.defaultFontPixelWidth * 0.75
            spacing: ScreenTools.defaultFontPixelHeight * 0.3

            QGCLabel {
                text: qsTr("📊 遥测数据")
                font.bold: true
            }

            RowLayout {
                Layout.fillWidth: true

                QGCLabel { text: qsTr("UDP") }
                QGCTextField {
                    Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 9
                    text: DroneControllerBackend.telemPort.toString()
                    onTextChanged: {
                        var v = parseInt(text)
                        if (!isNaN(v)) DroneControllerBackend.telemPort = v
                    }
                }

                QGCButton {
                    text: DroneControllerBackend.telemRunning ? qsTr("停止") : qsTr("启动")
                    onClicked: DroneControllerBackend.toggleTelemetry()
                }

                QGCLabel {
                    text: DroneControllerBackend.telemStatText
                    color: "#2196F3"
                }

                Item { Layout.fillWidth: true }
            }

            // Connection / Armed / Mode / State
            RowLayout {
                spacing: ScreenTools.defaultFontPixelWidth

                QGCLabel { text: qsTr("MAVROS:") }
                QGCLabel {
                    text: DroneControllerBackend.telemConnected
                    font.bold: true
                    color: DroneControllerBackend.telemConnected.includes("已连接") ? "#00e676" : "#ff2d78"
                }

                QGCLabel { text: qsTr("ARMED:") }
                QGCLabel {
                    text: DroneControllerBackend.telemArmed
                    font.bold: true
                    color: DroneControllerBackend.telemArmed === "ARMED" ? "#ffab00" : qgcPal.text
                }

                QGCLabel { text: qsTr("模式:") }
                QGCLabel { text: DroneControllerBackend.telemMode; font.bold: true }

                QGCLabel { text: qsTr("状态:") }
                QGCLabel { text: DroneControllerBackend.telemState; font.bold: true }

                Item { Layout.fillWidth: true }
            }

            // Keep both telemetry groups in a compact horizontal row so the bottom panel stays in bounds.
            RowLayout {
                id: positionVelocityRow

                Layout.fillWidth: true
                spacing: ScreenTools.defaultFontPixelWidth

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: Math.max(0, (positionVelocityRow.width - positionVelocityRow.spacing) / 2)
                    spacing: 2

                    QGCLabel {
                        font.bold: true
                        text: qsTr("Position")
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        QGCLabel { Layout.fillWidth: true; elide: Text.ElideRight; text: "X " + DroneControllerBackend.telemPosX }
                        QGCLabel { Layout.fillWidth: true; elide: Text.ElideRight; text: "Y " + DroneControllerBackend.telemPosY }
                        QGCLabel { Layout.fillWidth: true; elide: Text.ElideRight; text: "Z " + DroneControllerBackend.telemPosZ }
                        QGCLabel { Layout.fillWidth: true; elide: Text.ElideRight; text: "Yaw " + DroneControllerBackend.telemYaw }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: Math.max(0, (positionVelocityRow.width - positionVelocityRow.spacing) / 2)
                    spacing: 2

                    QGCLabel {
                        font.bold: true
                        text: qsTr("Velocity")
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        QGCLabel { Layout.fillWidth: true; elide: Text.ElideRight; text: "VX " + DroneControllerBackend.telemVelX }
                        QGCLabel { Layout.fillWidth: true; elide: Text.ElideRight; text: "VY " + DroneControllerBackend.telemVelY }
                        QGCLabel { Layout.fillWidth: true; elide: Text.ElideRight; text: "VZ " + DroneControllerBackend.telemVelZ }
                        QGCLabel { Layout.fillWidth: true; elide: Text.ElideRight; text: "TS " + DroneControllerBackend.telemTs }
                    }
                }
            }
        }
    }

    Connections {
        target: DroneControllerBackend

        function onLogTextChanged() {
            logScrollView.requestScrollToBottom()
        }
    }
}
