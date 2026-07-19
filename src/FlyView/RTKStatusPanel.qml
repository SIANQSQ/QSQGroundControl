import QtQuick
import QtQuick.Layouts
import QtMultimedia

import QGroundControl
import QGroundControl.Controls

// Persistently visible RTK status panel for FlyView main page.
// Shows RTK connection state, lock type, satellites, duration and accuracy
// without requiring the user to click into a dropdown.

Rectangle {
    id:             control
    implicitWidth:  mainLayout.width + (_margin * 2)
    implicitHeight: mainLayout.height + (_margin * 2)
    color:          qgcPal.window
    radius:         ScreenTools.defaultFontPixelWidth / 2
    opacity:        0.75
    visible:        _rtkConnected

    property real _margin:      ScreenTools.defaultFontPixelWidth * 0.75
    property bool _rtkConnected: QGroundControl.gpsRtk.connected.value
    property var  _activeVehicle: QGroundControl.multiVehicleManager.activeVehicle
    property bool _rtkAnnounced: false ///< prevent repeated RTK lock announcements

    QGCPalette { id: qgcPal }

    SoundEffect {
        id:     rtkLockSound
        source: "qrc:/res/audio/rtk_locked.wav"
        volume: 1.0
    }

    // Detect RTK lock and play custom audio
    Connections {
        target: _activeVehicle ? _activeVehicle.gps.lock : null
        enabled: _activeVehicle && _rtkConnected
        function onRawValueChanged() {
            var lockVal = _activeVehicle.gps.lock.rawValue
            if (lockVal >= 5 && !_rtkAnnounced && rtkLockSound.status === SoundEffect.Ready) {
                _rtkAnnounced = true
                rtkLockSound.play()
            } else if (lockVal < 5 && _rtkAnnounced) {
                _rtkAnnounced = false
            }
        }
    }

    function _lockColor() {
        if (!_activeVehicle) return qgcPal.text
        var lockVal = _activeVehicle.gps.lock.rawValue
        if (lockVal >= 6) return "#00FF00"
        if (lockVal === 5) return "#FFA500"
        if (lockVal === 4) return "#9ACD32"
        if (lockVal === 3) return qgcPal.text
        if (lockVal === 2) return "#AAAAAA"
        return "#FF4444"
    }

    function _lockText() {
        if (!_activeVehicle || !_activeVehicle.gps.telemetryAvailable) return ""
        return _activeVehicle.gps.lock.enumStringValue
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
                source:             "/qmlimages/Gps.svg"
                fillMode:           Image.PreserveAspectFit
                sourceSize.height:  height
                color:              "#00FF00"
            }

            QGCLabel {
                text:               qsTr("RTK GPS")
                font.bold:          true
                color:              qgcPal.text
            }
        }

        // RTK streaming / Survey-in status
        QGCLabel {
            Layout.alignment:   Qt.AlignLeft
            color:              QGroundControl.gpsRtk.active.value ? "#00FF00" : "#AAAAAA"
            text:               QGroundControl.gpsRtk.active.value ? qsTr("Survey-in Active") : qsTr("RTK Streaming")
        }

        // Vehicle GPS Lock
        RowLayout {
            visible: _activeVehicle && _activeVehicle.gps.telemetryAvailable
            QGCLabel {
                text:       qsTr("Lock:")
                color:      qgcPal.text
            }
            QGCLabel {
                text:       _lockText()
                color:      _lockColor()
                font.bold:  _activeVehicle && _activeVehicle.gps.lock.rawValue >= 5
            }
        }

        // RTK Satellites
        RowLayout {
            visible: QGroundControl.gpsRtk.numSatellites.value > 0
            QGCLabel {
                text:       qsTr("Sats:")
                color:      qgcPal.text
            }
            QGCLabel {
                text:       QGroundControl.gpsRtk.numSatellites.value
                color:      qgcPal.text
            }
        }

        // Duration
        RowLayout {
            visible: QGroundControl.gpsRtk.currentDuration.value > 0
            QGCLabel {
                text:       qsTr("Dur:")
                color:      qgcPal.text
            }
            QGCLabel {
                text:       QGroundControl.gpsRtk.currentDuration.value + " s"
                color:      qgcPal.text
            }
        }

        // Accuracy
        RowLayout {
            visible: QGroundControl.gpsRtk.currentAccuracy.value > 0
            QGCLabel {
                text:       QGroundControl.gpsRtk.valid.value ? qsTr("Acc:") : qsTr("Cur Acc:")
                color:      qgcPal.text
            }
            QGCLabel {
                text:       QGroundControl.gpsRtk.currentAccuracy.valueString + " " + QGroundControl.unitsConversion.appSettingsHorizontalDistanceUnitsString
                color:      QGroundControl.gpsRtk.valid.value ? "#00FF00" : qgcPal.text
            }
        }
    }
}
