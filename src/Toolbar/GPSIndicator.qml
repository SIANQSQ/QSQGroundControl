import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

// Used as the base class control for nboth VehicleGPSIndicator and RTKGPSIndicator

Item {
    id:             control
    width:          gpsIndicatorRow.width
    anchors.top:    parent.top
    anchors.bottom: parent.bottom

    property var    _activeVehicle: QGroundControl.multiVehicleManager.activeVehicle
    property bool   _rtkConnected:  QGroundControl.gpsRtk.connected.value

    QGCPalette { id: qgcPal }

    Row {
        id:             gpsIndicatorRow
        anchors.top:    parent.top
        anchors.bottom: parent.bottom
        spacing:        ScreenTools.defaultFontPixelWidth / 2

        Row {
            anchors.top:    parent.top
            anchors.bottom: parent.bottom
            spacing:        -ScreenTools.defaultFontPixelWidth / 2

            QGCLabel {
                id:                     gpsLabel
                rotation:               90
                text:                   qsTr("RTK")
                color:                  qgcPal.text
                anchors.verticalCenter: parent.verticalCenter
                visible:                _rtkConnected
            }

            QGCColoredImage {
                id:                 gpsIcon
                width:              height
                anchors.top:        parent.top
                anchors.bottom:     parent.bottom
                source:             "/qmlimages/Gps.svg"
                fillMode:           Image.PreserveAspectFit
                sourceSize.height:  height
                opacity:            (_activeVehicle && _activeVehicle.gps.count.value >= 0) ? 1 : 0.5
                color:              qgcPal.text
            }
        }

        Column {
            id:                     gpsValuesColumn
            anchors.verticalCenter: parent.verticalCenter
            visible:                _activeVehicle && !isNaN(_activeVehicle.gps.hdop.value)
            spacing:                0

            QGCLabel {
                anchors.horizontalCenter:   parent.horizontalCenter
                color:              qgcPal.text
                text:               _activeVehicle ? _activeVehicle.gps.count.valueString : ""
            }

            QGCLabel {
                id:                     gpsLockLabel
                anchors.horizontalCenter: parent.horizontalCenter
                text:                   _activeVehicle ? _activeVehicle.gps.lock.enumStringValue : ""
                color:                  gpsLockColor()
                font.bold:              _isRTKFixed()
            }

            QGCLabel {
                id:     hdopValue
                anchors.horizontalCenter: parent.horizontalCenter
                color:  qgcPal.text
                text:   _activeVehicle ? _activeVehicle.gps.hdop.value.toFixed(1) : ""
            }
        }
    }

    function gpsLockColor() {
        if (!_activeVehicle) return qgcPal.text
        var lockVal = _activeVehicle.gps.lock.rawValue
        // 6 = RTK Fixed, 7 = Static Fixed -> green
        if (lockVal >= 6) return "#00FF00"
        // 5 = RTK Float -> orange
        if (lockVal === 5) return "#FFA500"
        // 4 = 3D DGPS -> yellow-green
        if (lockVal === 4) return "#9ACD32"
        // 3 = 3D Lock -> white
        if (lockVal === 3) return qgcPal.text
        // 2 = 2D Lock -> light gray
        if (lockVal === 2) return "#AAAAAA"
        // 0 = None, 1 = No Fix -> red/dim
        return "#FF4444"
    }

    function _isRTKFixed() {
        if (!_activeVehicle) return false
        return _activeVehicle.gps.lock.rawValue >= 5
    }

    MouseArea {
        anchors.fill:   parent
        onClicked:      mainWindow.showIndicatorDrawer(gpsIndicatorPage, control)
    }

    Component {
        id: gpsIndicatorPage

        GPSIndicatorPage { }
    }
}
