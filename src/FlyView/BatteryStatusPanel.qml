import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

// Persistently visible battery status panel for FlyView main page.
// Shows battery charge state, remaining %, voltage, consumed, temperature
// without requiring the user to click into a dropdown.

Rectangle {
    id:             control
    implicitWidth:  mainLayout.width + (_margin * 2)
    implicitHeight: mainLayout.height + (_margin * 2)
    color:          qgcPal.window
    radius:         ScreenTools.defaultFontPixelWidth / 2
    opacity:        0.75
    visible:        _activeVehicle && _activeVehicle.batteries.count > 0

    property real _margin:      ScreenTools.defaultFontPixelWidth * 0.75
    property var  _activeVehicle: QGroundControl.multiVehicleManager.activeVehicle
    property var  _batteries:     _activeVehicle ? _activeVehicle.batteries : null

    QGCPalette { id: qgcPal }

    function _batteryColor(battery) {
        if (!battery) return qgcPal.text
        switch (battery.chargeState.rawValue) {
            case MAVLinkEnums.MAV_BATTERY_CHARGE_STATE_OK:
                return qgcPal.colorGreen
            case MAVLinkEnums.MAV_BATTERY_CHARGE_STATE_LOW:
                return qgcPal.colorOrange
            case MAVLinkEnums.MAV_BATTERY_CHARGE_STATE_CRITICAL:
            case MAVLinkEnums.MAV_BATTERY_CHARGE_STATE_EMERGENCY:
            case MAVLinkEnums.MAV_BATTERY_CHARGE_STATE_FAILED:
            case MAVLinkEnums.MAV_BATTERY_CHARGE_STATE_UNHEALTHY:
                return qgcPal.colorRed
            default:
                return qgcPal.text
        }
    }

    function _batteryPercentText(battery) {
        if (!battery) return "n/a"
        if (!isNaN(battery.percentRemaining.rawValue)) {
            return battery.percentRemaining.valueString + battery.percentRemaining.units
        }
        if (!isNaN(battery.voltage.rawValue)) {
            return battery.voltage.valueString + battery.voltage.units
        }
        return "n/a"
    }

    function _batteryVoltageText(battery) {
        if (!battery) return ""
        if (!isNaN(battery.voltage.rawValue)) {
            return battery.voltage.valueString + battery.voltage.units
        }
        return ""
    }

    ColumnLayout {
        id:                 mainLayout
        anchors.margins:    _margin
        anchors.left:       parent.left
        anchors.top:        parent.top
        spacing:            ScreenTools.defaultFontPixelHeight / 4

        // Header row
        RowLayout {
            QGCColoredImage {
                width:              ScreenTools.defaultFontPixelHeight * 0.8
                height:             width
                source:             "/qmlimages/Battery.svg"
                fillMode:           Image.PreserveAspectFit
                sourceSize.height:  height
                color:              qgcPal.text
            }

            QGCLabel {
                text:               qsTr("Battery")
                font.bold:          true
                color:              qgcPal.text
            }
        }

        // Per-battery rows
        Repeater {
            model: _batteries

            ColumnLayout {
                spacing: ScreenTools.defaultFontPixelHeight / 8
                visible: _batteries && _batteries.count > 0

                property var battery: object

                // Battery label (if multiple batteries)
                QGCLabel {
                    text:               _batteries.count > 1 ? qsTr("Battery %1").arg(battery.id.rawValue) : ""
                    color:              qgcPal.text
                    font.italic:        true
                    visible:            _batteries.count > 1
                }

                // Charge State + Percent
                RowLayout {
                    QGCLabel {
                        text:       battery.chargeState.enumStringValue
                        color:      _batteryColor(battery)
                        font.bold:  true
                    }
                    QGCLabel {
                        text:       " - " + _batteryPercentText(battery)
                        color:      _batteryColor(battery)
                    }
                }

                // Voltage
                RowLayout {
                    visible: !isNaN(battery.voltage.rawValue)
                    QGCLabel {
                        text:       qsTr("V:")
                        color:      qgcPal.text
                    }
                    QGCLabel {
                        text:       _batteryVoltageText(battery)
                        color:      qgcPal.text
                    }
                }

                // Consumed
                RowLayout {
                    visible: !isNaN(battery.mahConsumed.rawValue)
                    QGCLabel {
                        text:       qsTr("Used:")
                        color:      qgcPal.text
                    }
                    QGCLabel {
                        text:       battery.mahConsumed.valueString + " " + battery.mahConsumed.units
                        color:      qgcPal.text
                    }
                }

                // Temperature
                RowLayout {
                    visible: !isNaN(battery.temperature.rawValue)
                    QGCLabel {
                        text:       qsTr("Temp:")
                        color:      qgcPal.text
                    }
                    QGCLabel {
                        text:       battery.temperature.valueString + " " + battery.temperature.units
                        color:      qgcPal.text
                    }
                }
            }
        }
    }
}
