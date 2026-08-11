import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

Rectangle {
    id: panelRoot

    implicitWidth: ScreenTools.defaultFontPixelWidth * 30
    implicitHeight: checklistColumn.implicitHeight + ScreenTools.defaultFontPixelHeight

    color: qgcPal.windowShade
    radius: ScreenTools.defaultFontPixelHeight
    border.width: 1
    border.color: takeoffChecklistPassed ? "#00c853" : "#ef5350"

    property bool expanded: true
    property real compassTargetDegrees: 0
    property real compassToleranceDegrees: 3
    property var _activeVehicle: QGroundControl.multiVehicleManager.activeVehicle

    readonly property bool _communicationLost: _activeVehicle
        && _activeVehicle.vehicleLinkManager.communicationLost
    readonly property bool _healthAndArmingChecksSupported: _activeVehicle
        && _activeVehicle.healthAndArmingCheckReport.supported
    readonly property real _compassHeading: {
        if (!_activeVehicle || !_activeVehicle.vehicle || !_activeVehicle.vehicle.heading) {
            return NaN
        }

        return Number(_activeVehicle.vehicle.heading.rawValue)
    }
    readonly property real _telemetryX: Number(DroneControllerBackend.telemPosX)
    readonly property real _telemetryY: Number(DroneControllerBackend.telemPosY)
    readonly property bool _rtkReady: _activeVehicle
        && _activeVehicle.gps.telemetryAvailable
        && _activeVehicle.gps.lock.rawValue >= 6
    readonly property bool _compassReady: isFinite(_compassHeading)
        && _headingDifference(_compassHeading, compassTargetDegrees) <= compassToleranceDegrees
    readonly property bool _flightControllerReady: {
        if (!_activeVehicle || _communicationLost || _activeVehicle.armed) {
            return false
        }

        if (_healthAndArmingChecksSupported) {
            return _activeVehicle.healthAndArmingCheckReport.canArm
                && !_activeVehicle.healthAndArmingCheckReport.hasWarningsOrErrors
        }

        if (_activeVehicle.readyToFlyAvailable) {
            return _activeVehicle.readyToFly
        }

        return _activeVehicle.allSensorsHealthy && _activeVehicle.autopilotPlugin.setupComplete
    }
    readonly property bool _positionReady: isFinite(_telemetryX)
        && isFinite(_telemetryY)
        && Math.abs(_telemetryX) < 1.0
        && Math.abs(_telemetryY) < 1.0
    readonly property bool takeoffChecklistPassed: _rtkReady
        && _compassReady
        && _flightControllerReady
        && _positionReady

    function _headingDifference(actualDegrees, targetDegrees) {
        const difference = Math.abs(actualDegrees - targetDegrees) % 360
        return difference > 180 ? 360 - difference : difference
    }

    function _normaliseHeading(headingDegrees) {
        const normalised = headingDegrees % 360
        return normalised < 0 ? normalised + 360 : normalised
    }

    function _formatNumber(value, decimals) {
        return isFinite(value) ? value.toFixed(decimals) : "--"
    }

    QGCPalette {
        id: qgcPal
        colorGroupEnabled: true
    }

    ColumnLayout {
        id: checklistColumn
        anchors.fill: parent
        anchors.margins: ScreenTools.defaultFontPixelHeight * 0.5
        spacing: ScreenTools.defaultFontPixelHeight * 0.3

        RowLayout {
            Layout.fillWidth: true

            Rectangle {
                width: ScreenTools.defaultFontPixelHeight * 0.8
                height: width
                radius: width / 2
                color: panelRoot.takeoffChecklistPassed ? "#00c853" : "#ef5350"
            }

            QGCLabel {
                text: qsTr("起飞检查")
                font.bold: true
            }

            Item { Layout.fillWidth: true }

            QGCButton {
                text: panelRoot.expanded ? qsTr("收起") : qsTr("展开")
                onClicked: panelRoot.expanded = !panelRoot.expanded
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            visible: panelRoot.expanded
            spacing: ScreenTools.defaultFontPixelHeight * 0.2

            RowLayout {
                Layout.fillWidth: true

                Rectangle {
                    width: ScreenTools.defaultFontPixelHeight * 0.55
                    height: width
                    radius: width / 2
                    color: panelRoot._rtkReady ? "#00c853" : "#ef5350"
                }

                QGCLabel {
                    Layout.fillWidth: true
                    text: qsTr("RTK解算完成且锁定")
                }

                QGCLabel {
                    text: panelRoot._rtkReady ? qsTr("RTK固定") : qsTr("等待")
                    color: panelRoot._rtkReady ? "#00c853" : "#ef5350"
                }
            }

            RowLayout {
                Layout.fillWidth: true

                Rectangle {
                    width: ScreenTools.defaultFontPixelHeight * 0.55
                    height: width
                    radius: width / 2
                    color: panelRoot._compassReady ? "#00c853" : "#ef5350"
                }

                QGCLabel {
                    Layout.fillWidth: true
                    text: qsTr("磁罗盘角度")
                }

                QGCLabel {
                    text: panelRoot._formatNumber(panelRoot._compassHeading, 1) + " deg"
                    color: panelRoot._compassReady ? "#00c853" : "#ef5350"
                }
            }

            RowLayout {
                Layout.fillWidth: true

                Rectangle {
                    width: ScreenTools.defaultFontPixelHeight * 0.55
                    height: width
                    radius: width / 2
                    color: panelRoot._flightControllerReady ? "#00c853" : "#ef5350"
                }

                QGCLabel {
                    Layout.fillWidth: true
                    text: qsTr("飞控就绪")
                }

                QGCLabel {
                    text: panelRoot._flightControllerReady ? qsTr("就绪") : qsTr("未就绪")
                    color: panelRoot._flightControllerReady ? "#00c853" : "#ef5350"
                }
            }

            RowLayout {
                Layout.fillWidth: true

                Rectangle {
                    width: ScreenTools.defaultFontPixelHeight * 0.55
                    height: width
                    radius: width / 2
                    color: panelRoot._positionReady ? "#00c853" : "#ef5350"
                }

                QGCLabel {
                    Layout.fillWidth: true
                    text: qsTr("位置在1米内")
                }

                QGCLabel {
                    text: "X " + panelRoot._formatNumber(panelRoot._telemetryX, 2)
                        + "  Y " + panelRoot._formatNumber(panelRoot._telemetryY, 2)
                    color: panelRoot._positionReady ? "#00c853" : "#ef5350"
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: ScreenTools.defaultFontPixelWidth * 0.4

                QGCLabel { text: qsTr("目标") }

                QGCTextField {
                    id: compassTargetField
                    Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 6
                    text: panelRoot.compassTargetDegrees.toFixed(1)
                    inputMethodHints: Qt.ImhFormattedNumbersOnly
                    onEditingFinished: {
                        const value = Number(text)
                        if (isFinite(value)) {
                            panelRoot.compassTargetDegrees = panelRoot._normaliseHeading(value)
                        }
                        text = panelRoot.compassTargetDegrees.toFixed(1)
                    }
                }

                QGCLabel { text: qsTr("度 +/-") }

                QGCTextField {
                    id: compassToleranceField
                    Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 5
                    text: panelRoot.compassToleranceDegrees.toFixed(1)
                    inputMethodHints: Qt.ImhFormattedNumbersOnly
                    onEditingFinished: {
                        const value = Number(text)
                        if (isFinite(value) && value >= 0) {
                            panelRoot.compassToleranceDegrees = value
                        }
                        text = panelRoot.compassToleranceDegrees.toFixed(1)
                    }
                }

                QGCLabel { text: qsTr("度") }
                Item { Layout.fillWidth: true }
            }

            QGCButton {
                Layout.fillWidth: true
                text: qsTr("起飞")
                enabled: panelRoot.takeoffChecklistPassed
                backgroundColor: panelRoot.takeoffChecklistPassed ? "#00a844" : "#a33c3c"
                textColor: "white"
                onClicked: DroneControllerBackend.sendState(1)
            }
        }
    }
}
