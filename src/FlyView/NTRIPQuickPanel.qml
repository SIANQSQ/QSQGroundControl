import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtMultimedia

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FactControls
import QGroundControl.GPS.NTRIP

/// Persistently visible NTRIP quick-access panel for FlyView main page.
/// Collapsed: connection status + connect/disconnect button.
/// Expanded: inline server settings + connection details.
///
/// Width is fixed; height follows ColumnLayout implicitHeight computed after
/// layout gets its real width from parent anchors — no sizing cycle.

Rectangle {
    id:                     control
    implicitWidth:          ScreenTools.defaultFontPixelWidth * 34
    implicitHeight:         mainLayout.height + _margin * 2
    color:                  qgcPal.window
    radius:                 ScreenTools.defaultFontPixelWidth / 2
    opacity:                0.85

    property var  _ntripSettings: QGroundControl.settingsManager.ntripSettings
    property var  _ntripMgr:      QGroundControl.ntripManager
    property var  _activeVehicle: QGroundControl.multiVehicleManager.activeVehicle
    property bool _connected:     _ntripMgr
                                  ? _ntripMgr.connectionStatus === NTRIPManager.Connected
                                  : false
    property bool _connecting:    _ntripMgr
                                  ? (_ntripMgr.connectionStatus === NTRIPManager.Connecting
                                     || _ntripMgr.connectionStatus === NTRIPManager.Reconnecting)
                                  : false
    property bool _expanded:      false
    property bool _canConnect:    _ntripSettings.ntripServerHostAddress.rawValue !== ""
    property bool _rtkAnnounced:  false

    property real _margin:        ScreenTools.defaultFontPixelWidth * 0.75

    QGCPalette { id: qgcPal }

    SoundEffect {
        id:     rtkLockSound
        source: "qrc:/res/audio/rtk_locked.wav"
        volume: 1.0
    }

    Connections {
        target: _activeVehicle ? _activeVehicle.gps.lock : null
        enabled: _activeVehicle && _connected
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

    on_ConnectedChanged: {
        if (_connected) {
            _expanded = false
        }
    }

    ColumnLayout {
        id:                 mainLayout
        anchors.left:       parent.left
        anchors.right:      parent.right
        anchors.top:        parent.top
        anchors.margins:    _margin
        spacing:            ScreenTools.defaultFontPixelHeight / 6

        // ---- Header row ----
        RowLayout {
            Layout.fillWidth: true
            spacing: ScreenTools.defaultFontPixelWidth * 0.5

            QGCColoredImage {
                width:              ScreenTools.defaultFontPixelHeight * 0.7
                height:             width
                source:             "/qmlimages/Gps.svg"
                fillMode:           Image.PreserveAspectFit
                sourceSize.height:  height
                color:              _connected ? "#00FF00" : (_connecting ? "#FFA500" : qgcPal.colorGrey)
                Layout.alignment:   Qt.AlignVCenter
            }

            QGCLabel {
                text:       qsTr("NTRIP")
                font.bold:  true
                color:      qgcPal.text
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
            }

            QGCButton {
                Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 1.2
                Layout.preferredHeight: ScreenTools.defaultFontPixelHeight * 1.2
                text:                   _expanded ? "\u25BC" : "\u25B6"
                onClicked:              _expanded = !_expanded
                flat:                   true
                Layout.alignment:       Qt.AlignVCenter
            }
        }

        // ---- Connection status row ----
        NTRIPConnectionStatusRow {
            Layout.fillWidth: true
            ntripManager:     control._ntripMgr
            canConnect:       control._canConnect || control._connected
            onClicked: {
                if (_ntripMgr) {
                    if (_connected) {
                        _ntripSettings.ntripServerConnectEnabled.rawValue = false
                    } else if (_canConnect) {
                        _ntripSettings.ntripServerConnectEnabled.rawValue = true
                    }
                }
            }
        }

        // ---- Expandable server settings ----
        ColumnLayout {
            Layout.fillWidth: true
            visible:          _expanded
            spacing:          ScreenTools.defaultFontPixelHeight / 6

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: qgcPal.groupBorder
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: ScreenTools.defaultFontPixelWidth / 2

                QGCLabel {
                    text:             _ntripSettings.ntripServerHostAddress.shortDescription
                    Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 14
                    wrapMode:         Text.NoWrap
                    color:            qgcPal.text
                }
                QGCTextField {
                    Layout.fillWidth:  true
                    text:              _ntripSettings.ntripServerHostAddress.rawValue
                    enabled:           !_connected
                    onEditingFinished: _ntripSettings.ntripServerHostAddress.rawValue = text
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: ScreenTools.defaultFontPixelWidth / 2

                QGCLabel {
                    text:             _ntripSettings.ntripServerPort.shortDescription
                    Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 14
                    wrapMode:         Text.NoWrap
                    color:            qgcPal.text
                }
                QGCTextField {
                    Layout.fillWidth:  true
                    text:              _ntripSettings.ntripServerPort.rawValue.toString()
                    enabled:           !_connected
                    inputMethodHints:  Qt.ImhDigitsOnly
                    onEditingFinished: _ntripSettings.ntripServerPort.rawValue = parseInt(text) || 0
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: ScreenTools.defaultFontPixelWidth / 2

                QGCLabel {
                    text:             _ntripSettings.ntripUsername.shortDescription
                    Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 14
                    wrapMode:         Text.NoWrap
                    color:            qgcPal.text
                }
                QGCTextField {
                    Layout.fillWidth: true
                    text:              _ntripSettings.ntripUsername.rawValue
                    enabled:           !_connected
                    onEditingFinished: _ntripSettings.ntripUsername.rawValue = text
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: ScreenTools.defaultFontPixelWidth / 2

                QGCLabel {
                    text:             _ntripSettings.ntripPassword.shortDescription
                    Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 14
                    wrapMode:         Text.NoWrap
                    color:            qgcPal.text
                }
                QGCTextField {
                    id:                 passwordField
                    Layout.fillWidth:   true
                    text:               _ntripSettings.ntripPassword.rawValue
                    echoMode:           _showPass ? TextInput.Normal : TextInput.Password
                    enabled:            !_connected
                    onEditingFinished:  _ntripSettings.ntripPassword.rawValue = text
                }
                QGCButton {
                    text:       _showPass ? qsTr("H") : qsTr("S")
                    onClicked:  _showPass = !_showPass
                    flat:       true
                    Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 2.5
                }
                property bool _showPass: false
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: ScreenTools.defaultFontPixelWidth / 2

                QGCLabel {
                    text:             _ntripSettings.ntripMountpoint.shortDescription
                    Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 14
                    wrapMode:         Text.NoWrap
                    color:            qgcPal.text
                }
                QGCTextField {
                    Layout.fillWidth: true
                    text:              _ntripSettings.ntripMountpoint.rawValue
                    enabled:           !_connected
                    onEditingFinished: _ntripSettings.ntripMountpoint.rawValue = text
                }
            }

            FactCheckBoxSlider {
                Layout.fillWidth: true
                text:             _ntripSettings.ntripUseTls.shortDescription
                fact:             _ntripSettings.ntripUseTls
                visible:          _ntripSettings.ntripUseTls.userVisible
                enabled:          !_connected && !_connecting
            }

            FactCheckBoxSlider {
                Layout.fillWidth: true
                text:             _ntripSettings.ntripAllowSelfSignedCerts.shortDescription
                fact:             _ntripSettings.ntripAllowSelfSignedCerts
                visible:          _ntripSettings.ntripAllowSelfSignedCerts.userVisible
                                  && _ntripSettings.ntripUseTls.rawValue
                enabled:          !_connected && !_connecting
            }
        }

        NTRIPConnectionStatus {
            Layout.fillWidth: true
            rtcmMavlink:      _ntripMgr ? _ntripMgr.rtcmMavlink : null
            visible:          _expanded && _connected
        }
    }
}
