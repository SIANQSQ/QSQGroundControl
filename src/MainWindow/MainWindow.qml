import QGroundControl
import QGroundControl.Controls
import QGroundControl.FactControls
import QGroundControl.FlightMap
import QGroundControl.FlyView
import QGroundControl.PlanView
import QGroundControl.Toolbar
import QtMultimedia
import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import QtQuick.Window

/// @brief Native QML top level window
/// All properties defined here are visible to all QML pages.
ApplicationWindow {
    id: mainWindow

    property int _closeChecksToSkip: 0
    property bool _forceClose: false
    property bool _terminalPanelExpanded: true
    property real _terminalPanelWidth: Math.min(width * 0.24, 400)
    readonly property real _terminalPanelMinimumWidth: 240
    readonly property real _terminalPanelMaximumWidth: Math.max(_terminalPanelMinimumWidth, width * 0.6)

    function _sendTerminalKey(terminal, event) {
        if (!terminal || !terminal.running) {
            return;
        }

        let input = "";
        if (event.modifiers & Qt.ControlModifier) {
            if ((event.key >= Qt.Key_A) && (event.key <= Qt.Key_Z)) {
                input = String.fromCharCode(event.key - Qt.Key_A + 1);
            }
        } else {
            switch (event.key) {
            case Qt.Key_Return:
            case Qt.Key_Enter:
                input = "\r";
                break;
            case Qt.Key_Backspace:
                input = "\u007f";
                break;
            case Qt.Key_Delete:
                input = "\u001b[3~";
                break;
            case Qt.Key_Tab:
                input = "\t";
                break;
            case Qt.Key_Escape:
                input = "\u001b";
                break;
            case Qt.Key_Left:
                input = "\u001b[D";
                break;
            case Qt.Key_Right:
                input = "\u001b[C";
                break;
            case Qt.Key_Up:
                input = "\u001b[A";
                break;
            case Qt.Key_Down:
                input = "\u001b[B";
                break;
            case Qt.Key_Home:
                input = "\u001b[H";
                break;
            case Qt.Key_End:
                input = "\u001b[F";
                break;
            case Qt.Key_PageUp:
                input = "\u001b[5~";
                break;
            case Qt.Key_PageDown:
                input = "\u001b[6~";
                break;
            default:
                if (event.text.length > 0) {
                    input = event.modifiers & Qt.AltModifier ? "\u001b" + event.text : event.text;
                }
                break;
            }
        }

        if (input.length > 0) {
            terminal.sendInput(input);
            event.accepted = true;
        }
    }

    // Analyze page items (both in-panel and popped-out windows) are created with mainWindow as their
    // QObject parent so their lifetime is not tied to AnalyzeView. This lets a popped-out window
    // survive AnalyzeView being unloaded from the tool drawer.

    // Tracks the analyze page item currently shown inside AnalyzeView's panel (not popped out).
    // null when no page is loaded or the item has been handed off to a popup window.
    property var _inPanelAnalyzePage: null
    property bool _reentrantCloseGuard: false
    readonly property int _skipActiveConnectionsCheckMask: 0x04
    readonly property int _skipPendingParameterWritesCheckMask: 0x02

    // Check for things which should prevent the app from closing
    //  Returns true if it is OK to close
    readonly property int _skipUnsavedMissionCheckMask: 0x01
    property bool _startupSoundPlayed: false
    readonly property real _topBottomMargins: ScreenTools.defaultFontPixelHeight * 0.5
    property bool suppressCriticalVehicleMessages: false

    //-------------------------------------------------------------------------
    //-- Actions

    signal armVehicleRequest
    signal disarmVehicleRequest
    signal forceArmVehicleRequest
    signal showPreFlightChecklistIfNeeded
    signal vtolTransitionToFwdFlightRequest
    signal vtolTransitionToMRFlightRequest

    // This variant is only meant to be called by QGCApplication
    function _showMessageDialog(dialogTitle, dialogText) {
        _showMessageDialogWorker(mainWindow, dialogTitle, dialogText);
    }

    //-------------------------------------------------------------------------
    //-- Global simple message dialog

    function _showMessageDialogWorker(owner, dialogTitle, dialogText, buttons = Dialog.Ok, acceptFunction = null, closeFunction = null, bypassNavigationCheck = false) {
        let dialog = simpleMessageDialogComponent.createObject(owner, {
            title: dialogTitle,
            text: dialogText,
            buttons: buttons,
            acceptFunction: acceptFunction,
            closeFunction: closeFunction,
            bypassNavigationCheck: bypassNavigationCheck
        });
        dialog.open();
    }

    //-------------------------------------------------------------------------
    //-- Global Scope Functions

    // This function is used to prevent view switching if there are validation errors
    function allowViewSwitch(previousValidationErrorCount = 0, showErrorOnDisallow = true) {
        // Check for explicit navigation block (e.g. calibration in progress)
        if (globals.navigationBlockedReason !== "") {
            if (showErrorOnDisallow) {
                validationErrorToast.text = globals.navigationBlockedReason;
                if (validationErrorToast.visible) {
                    validationErrorToast.close();
                }
                validationErrorToast.open();
            }
            return false;
        }
        // Run validation on active focus control to ensure it is valid before switching views
        if (mainWindow.activeFocusControl instanceof FactTextField) {
            mainWindow.activeFocusControl._onEditingFinished();
        }
        var allowed = globals.validationErrorCount <= previousValidationErrorCount;
        if (!allowed && showErrorOnDisallow) {
            validationErrorToast.text = qsTr("Please correct the invalid value before continuing");
            if (validationErrorToast.visible) {
                validationErrorToast.close();
            }
            validationErrorToast.open();
        }
        return allowed;
    }

    // Called by AnalyzeView when the in-panel item is handed off to a popup window.
    // Clears _inPanelAnalyzePage so destroyInPanelAnalyzePage() does not destroy it
    // when AnalyzeView is torn down.
    function analyzePageMovedToPopup() {
        _inPanelAnalyzePage = null;
    }

    function checkForActiveConnections() {
        if (QGroundControl.multiVehicleManager.activeVehicle) {
            let accepted = false;
            _reentrantCloseGuard = true;
            _showMessageDialogWorker(mainWindow, qsTr("Active Vehicle Connections"), qsTr("There are still active connections to vehicles. Are you sure you want to exit?"), Dialog.Yes | Dialog.No, function () {
                accepted = true;
                _closeChecksToSkip |= _skipActiveConnectionsCheckMask;
                performCloseChecks();
            }, function () {
                if (!accepted)
                    _reentrantCloseGuard = false;
            }, true /* bypassNavigationCheck */);
            return false;
        } else {
            return true;
        }
    }

    function checkForPendingParameterWrites() {
        for (var index = 0; index < QGroundControl.multiVehicleManager.vehicles.count; index++) {
            if (QGroundControl.multiVehicleManager.vehicles.get(index).parameterManager.pendingWrites) {
                let accepted = false;
                _reentrantCloseGuard = true;
                _showMessageDialogWorker(mainWindow, qsTr("Pending Parameter Updates"), qsTr("You have pending parameter updates to a vehicle. If you close you will lose changes. Are you sure you want to close?"), Dialog.Yes | Dialog.No, function () {
                    accepted = true;
                    _closeChecksToSkip |= _skipPendingParameterWritesCheckMask;
                    performCloseChecks();
                }, function () {
                    if (!accepted)
                        _reentrantCloseGuard = false;
                }, true /* bypassNavigationCheck */);
                return false;
            }
        }
        return true;
    }

    function checkForUnsavedMission() {
        if (planView._planMasterController.dirtyForSave || planView._planMasterController.dirtyForUpload) {
            let accepted = false;
            _reentrantCloseGuard = true;
            _showMessageDialogWorker(mainWindow, qsTr("Unsaved Mission"), qsTr("You have a mission edit in progress which has not been saved/uploaded. If you close you will lose changes. Are you sure you want to close?"), Dialog.Yes | Dialog.No, function () {
                accepted = true;
                _closeChecksToSkip |= _skipUnsavedMissionCheckMask;
                performCloseChecks();
            }, function () {
                if (!accepted)
                    _reentrantCloseGuard = false;
            }, true /* bypassNavigationCheck */);
            return false;
        } else {
            return true;
        }
    }

    function closeIndicatorDrawer() {
        indicatorDrawer.close();
    }

    // Called by AnalyzeView to create an analyze page item owned by mainWindow.
    // The caller sets the visual parent to panelContainer after creation.
    function createAnalyzePage(source) {
        if (_inPanelAnalyzePage) {
            _inPanelAnalyzePage.destroy();
            _inPanelAnalyzePage = null;
        }
        var component = Qt.createComponent(source);
        if (component.status !== Component.Ready) {
            console.warn("createAnalyzePage failed source:", source, "errorString:", component.errorString());
            return null;
        }
        _inPanelAnalyzePage = component.createObject(mainWindow);
        return _inPanelAnalyzePage;
    }

    function createWindowedAnalyzePage(title, source, requiresVehicle, existingItem) {
        var windowedPage = windowedAnalyzePage.createObject(mainWindow);
        windowedPage.title = title;
        windowedPage.requiresVehicle = requiresVehicle;
        if (existingItem) {
            windowedPage.adoptItem(existingItem);
        } else {
            windowedPage.source = source;
        }
        windowedPage.visible = true;
    }

    // Called by AnalyzeView.Component.onDestruction to destroy the in-panel item while
    // panelContainer is still alive.
    function destroyInPanelAnalyzePage() {
        if (_inPanelAnalyzePage) {
            _inPanelAnalyzePage.destroy();
            _inPanelAnalyzePage = null;
        }
    }

    function finishCloseProcess() {
        _forceClose = true;
        // For some reason on the Qml side Qt doesn't automatically disconnect a signal when an object is destroyed.
        // So we have to do it ourselves otherwise the signal flows through on app shutdown to an object which no longer exists.
        firstRunPromptManager.clearNextPromptSignal();
        QGroundControl.linkManager.shutdown();
        QGroundControl.videoManager.stopVideo();
        mainWindow.close();
    }

    function performCloseChecks() {
        if (!(_closeChecksToSkip & _skipUnsavedMissionCheckMask) && !checkForUnsavedMission()) {
            return false;
        }
        if (!(_closeChecksToSkip & _skipPendingParameterWritesCheckMask) && !checkForPendingParameterWrites()) {
            return false;
        }
        if (!(_closeChecksToSkip & _skipActiveConnectionsCheckMask) && !checkForActiveConnections()) {
            return false;
        }
        finishCloseProcess();
        return true;
    }

    function showAnalyzeTool() {
        showTool(qsTr("Analyze Tools"), "qrc:/qml/QGroundControl/AnalyzeView/AnalyzeView.qml", "/qmlimages/Analyze.svg");
    }

    //-------------------------------------------------------------------------
    //-- Critical Vehicle Message Popup

    function showCriticalVehicleMessage(message) {
        if (suppressCriticalVehicleMessages) {
            return;
        }
        if (criticalVehicleMessagePopup.visible || QGroundControl.videoManager.fullScreen) {
            // We received additional warning message while an older warning message was still displayed.
            // When the user close the older one drop the message indicator tool so they can see the rest of them.
            criticalVehicleMessagePopup.additionalCriticalMessagesReceived = true;
        } else {
            criticalVehicleMessagePopup.criticalVehicleMessage = message;
            criticalVehicleMessagePopup.additionalCriticalMessagesReceived = false;
            criticalVehicleMessagePopup.open();
        }
    }

    function showDroneControl() {
        showTool(qsTr("Drone Control"), "qrc:/qml/DroneControl/DroneControlPage.qml", "/res/helicoptericon.svg");
    }

    function showFlyView() {
        flyView.visible = true;
        planView.visible = false;
        toolDrawer.visible = false;
    }

    //-------------------------------------------------------------------------
    //-- Indicator Drawer

    function showIndicatorDrawer(drawerComponent, indicatorItem) {
        indicatorDrawer.sourceComponent = drawerComponent;
        indicatorDrawer.indicatorItem = indicatorItem;
        indicatorDrawer.open();
    }

    function showKnownVehicleComponentConfigPage(knownVehicleComponent) {
        showVehicleConfig();
        let vehicleComponent = globals.activeVehicle.autopilotPlugin.findKnownVehicleComponent(knownVehicleComponent);
        if (vehicleComponent) {
            toolDrawerLoader.item.showVehicleComponentPanel(vehicleComponent);
        }
    }

    function showPlanView() {
        flyView.visible = false;
        planView.visible = true;
        toolDrawer.visible = false;
    }

    function showSettingsTool(settingsPage = "") {
        showTool(qsTr("Application Settings"), "qrc:/qml/QGroundControl/Controls/AppSettings.qml", "/res/QGCLogoWhite");
        if (settingsPage !== "") {
            toolDrawerLoader.item.showSettingsPage(settingsPage);
        }
    }

    function showTool(toolTitle, toolSource, toolIcon) {
        toolDrawer.backIcon = flyView.visible ? "/qmlimages/PaperPlane.svg" : "/qmlimages/Plan.svg";
        toolDrawer.toolTitle = toolTitle;
        toolDrawer.toolSource = toolSource;
        toolDrawer.toolIcon = toolIcon;
        toolDrawer.visible = true;
    }

    function showToolSelectDialog() {
        if (mainWindow.allowViewSwitch()) {
            mainWindow.showIndicatorDrawer(toolSelectComponent, null);
        }
    }

    function showVehicleConfig() {
        showTool(qsTr("Vehicle Configuration"), "qrc:/qml/QGroundControl/VehicleSetup/VehicleConfigView.qml", "/qmlimages/Gears.svg");
    }

    function showVehicleConfigParametersPage() {
        showVehicleConfig();
        toolDrawerLoader.item.showParametersPanel();
    }

    // The special casing for android prevents white bars from showing up on the edges of the screen with newer android versions
    flags: Qt.Window | (ScreenTools.isAndroid ? Qt.ExpandedClientAreaHint | Qt.NoTitleBarBackgroundHint : 0)
    title: "QSQ GroundControl V2.3"
    visible: true

    background: Rectangle {
        anchors.fill: parent
        color: QGroundControl.globalPalette.window
    }
    footer: LogReplayStatusBar {
        visible: QGroundControl.settingsManager.flyViewSettings.showLogReplayStatusBar.rawValue
    }

    Component.onCompleted: {
        // Start the sequence of first run prompt(s)
        firstRunPromptManager.nextPrompt();
    }
    onClosing: close => {
        if (!_forceClose) {
            if (_reentrantCloseGuard) {
                close.accepted = false;
                return;
            }
            _closeChecksToSkip = 0;
            close.accepted = performCloseChecks();
        }
    }

    SoundEffect {
        id: startupSound

        source: "qrc:/res/audio/startup.wav"
        volume: 1.0

        onStatusChanged: {
            if (status === SoundEffect.Ready && !_startupSoundPlayed) {
                _startupSoundPlayed = true;
                play();
            }
        }
    }

    /// Saves main window position and size and re-opens it in the same position and size next time
    MainWindowSavedState {
        window: mainWindow
    }

    QtObject {
        id: firstRunPromptManager

        property var currentDialog: null
        property int nextPromptIdIndex: 0
        property var rgPromptIds: QGroundControl.corePlugin.firstRunPromptsToShow()

        function clearNextPromptSignal() {
            if (currentDialog) {
                currentDialog.closed.disconnect(nextPrompt);
            }
        }

        function nextPrompt() {
            if (nextPromptIdIndex < rgPromptIds.length) {
                var component = Qt.createComponent(QGroundControl.corePlugin.firstRunPromptResource(rgPromptIds[nextPromptIdIndex]));
                currentDialog = component.createObject(mainWindow);
                currentDialog.closed.connect(nextPrompt);
                currentDialog.open();
                nextPromptIdIndex++;
            } else {
                currentDialog = null;
                showPreFlightChecklistIfNeeded();
            }
        }
    }

    //-------------------------------------------------------------------------
    //-- Global Scope Variables

    QtObject {
        id: globals

        readonly property var activeVehicle: QGroundControl.multiVehicleManager.activeVehicle

        // Property to manage RemoteID quick access to settings page
        property bool commingFromRIDIndicator: false
        readonly property real defaultTextHeight: ScreenTools.defaultFontPixelHeight
        readonly property real defaultTextWidth: ScreenTools.defaultFontPixelWidth
        readonly property var guidedControllerFlyView: flyView.guidedController

        // Set to a non-empty string to block navigation with a custom reason (e.g. during calibration)
        property string navigationBlockedReason: ""
        readonly property var planMasterControllerFlyView: flyView.planController

        // Number of QGCTextField's with validation errors. Used to prevent closing panels with validation errors.
        property int validationErrorCount: 0
    }

    /// Default color palette used throughout the UI
    QGCPalette {
        id: qgcPal

        colorGroupEnabled: true
    }

    Connections {
        function onShowMessageDialogRequested(owner, title, text, buttons, acceptFunction, closeFunction) {
            _showMessageDialogWorker(owner, title, text, buttons, acceptFunction, closeFunction);
        }

        target: QGroundControl
    }

    Component {
        id: simpleMessageDialogComponent

        QGCSimpleMessageDialog {
        }
    }

    QGCPopupDialogFactory {
        id: sshSettingsDialogFactory

        dialogComponent: Component {
            QGCPopupDialog {
                id: sshSettingsDialog

                property var _autoConnectFact: terminalNumber === 1 ? _sshSettings.terminal1AutoConnect : _sshSettings.terminal2AutoConnect
                property var _hostFact: terminalNumber === 1 ? _sshSettings.terminal1Host : _sshSettings.terminal2Host
                property var _passwordFact: terminalNumber === 1 ? _sshSettings.terminal1Password : _sshSettings.terminal2Password
                property var _portFact: terminalNumber === 1 ? _sshSettings.terminal1Port : _sshSettings.terminal2Port
                property var _quickCommandFact: terminalNumber === 1 ? _sshSettings.terminal1QuickCommand : _sshSettings.terminal2QuickCommand
                property var _sshSettings: QGroundControl.settingsManager.embeddedTerminalSettings
                property var _usernameFact: terminalNumber === 1 ? _sshSettings.terminal1Username : _sshSettings.terminal2Username
                property int terminalNumber: 1

                buttons: Dialog.Close
                title: qsTr("Terminal %1 SSH").arg(terminalNumber)

                ColumnLayout {
                    spacing: ScreenTools.defaultFontPixelHeight * 0.5
                    width: ScreenTools.defaultFontPixelWidth * 38

                    FactCheckBoxSlider {
                        Layout.fillWidth: true
                        fact: sshSettingsDialog._autoConnectFact
                        text: qsTr("Connect automatically on start")
                    }

                    LabelledFactTextField {
                        Layout.fillWidth: true
                        fact: sshSettingsDialog._hostFact
                    }

                    LabelledFactTextField {
                        Layout.fillWidth: true
                        fact: sshSettingsDialog._portFact
                    }

                    LabelledFactTextField {
                        Layout.fillWidth: true
                        fact: sshSettingsDialog._usernameFact
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: ScreenTools.defaultFontPixelWidth * 0.5

                        LabelledFactTextField {
                            id: passwordField

                            Layout.fillWidth: true
                            fact: sshSettingsDialog._passwordFact
                            textField.echoMode: showPassword.checked ? TextInput.Normal : TextInput.Password
                        }

                        QGCCheckBox {
                            id: showPassword

                            text: qsTr("Show")
                        }
                    }

                    LabelledFactTextField {
                        Layout.fillWidth: true
                        fact: sshSettingsDialog._quickCommandFact
                    }
                }
            }
        }
    }

    // Terminal side panel — defined first so FlyView/PlanView can bind to its width
    Rectangle {
        id: terminalSidePanel

        anchors.bottom: parent.bottom
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: ScreenTools.toolbarHeight
        color: "#131820"
        visible: flyView.visible && !toolDrawer.visible && _terminalPanelExpanded
        width: Math.min(Math.max(_terminalPanelWidth, _terminalPanelMinimumWidth), _terminalPanelMaximumWidth)
        z: QGroundControl.zOrderWidgets + 1

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 6
            spacing: 6

            // ── Terminal 1 ────────────────────────
            Rectangle {
                id: term1Root

                property var commandHistory: []
                property bool directInputMode: false
                property int historyIndex: 0
                property string pendingCommandPrefix: ""
                property var quickCommandFact: QGroundControl.settingsManager.embeddedTerminalSettings.terminal1QuickCommand
                property var term: EmbeddedTerminalManager.terminal1

                Layout.fillWidth: true
                Layout.minimumHeight: 0
                Layout.preferredHeight: (terminalSidePanel.height - 18) * 0.25
                border.color: "#3a4658"
                border.width: 1
                color: "#171b22"

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 6
                    spacing: 6

                    // Header
                    Rectangle {
                        Layout.fillWidth: true
                        color: "#222a35"
                        implicitHeight: term1BarRow.implicitHeight + 8
                        radius: 4

                        RowLayout {
                            id: term1BarRow

                            anchors.fill: parent
                            anchors.margins: 5
                            spacing: 6

                            QGCLabel {
                                color: "#e6edf3"
                                font.bold: true
                                text: qsTr("Terminal 1")
                            }

                            QGCLabel {
                                color: term1Root.term && term1Root.term.running ? "#57d6a1" : "#aeb8c5"
                                text: term1Root.term && term1Root.term.running ? qsTr("Running") : qsTr("Stopped")
                            }

                            Item {
                                Layout.fillWidth: true
                            }

                            QGCButton {
                                Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 9
                                text: term1Root.term && term1Root.term.running ? qsTr("Stop") : qsTr("Start")

                                onClicked: {
                                    if (term1Root.term) {
                                        if (term1Root.term.running)
                                            term1Root.term.stop();
                                        else
                                            term1Root.term.start();
                                    }
                                }
                            }

                            QGCButton {
                                text: qsTr("SSH")

                                onClicked: sshSettingsDialogFactory.open({
                                    terminalNumber: 1
                                })
                            }

                            QGCButton {
                                enabled: term1Root.term && term1Root.term.running && term1Root.quickCommandFact.rawValue.toString().trim() !== ""
                                text: qsTr("Run")

                                onClicked: term1Root.term.sendCommand(term1Root.quickCommandFact.rawValue.toString())
                            }
                        }
                    }

                    // Output area
                    ScrollView {
                        id: term1Scroll

                        Layout.fillHeight: true
                        Layout.fillWidth: true
                        clip: true
                        contentWidth: availableWidth

                        TextArea {
                            id: term1Output

                            background: null
                            bottomPadding: 0
                            color: "#d4d4d4"
                            font.family: "Consolas, 'Courier New', monospace"
                            font.pixelSize: ScreenTools.defaultFontPixelHeight * 0.65
                            height: Math.max(contentHeight, term1Scroll.availableHeight)
                            leftPadding: 0
                            readOnly: true
                            rightPadding: 0
                            selectByMouse: true
                            textFormat: TextEdit.RichText
                            topPadding: 0
                            verticalAlignment: TextEdit.AlignTop
                            width: term1Scroll.availableWidth
                            wrapMode: TextEdit.Wrap

                            function resetOutput() {
                                text = term1Root.term ? term1Root.term.formattedOutput : "";
                                cursorPosition = length;
                                term1ScrollTimer.restart();
                            }

                            function appendOutput(formattedText) {
                                insert(length, formattedText);
                                cursorPosition = length;
                                term1ScrollTimer.restart();
                            }

                            Component.onCompleted: resetOutput()
                            Keys.onPressed: function (event) {
                                mainWindow._sendTerminalKey(term1Root.term, event);
                            }
                            onActiveFocusChanged: {
                                terminalCursorVisible = true;
                                if (activeFocus && term1Root.term && term1Root.term.running)
                                    term1Command.forceActiveFocus();
                            }
                            onContentHeightChanged: term1ScrollTimer.restart()
                            onTextChanged: terminalCursorVisible = true

                            property bool terminalCursorVisible: true

                            Timer {
                                id: term1CursorTimer

                                interval: 500
                                repeat: true
                                running: term1Root.term && term1Root.term.running && term1Output.activeFocus

                                onTriggered: term1Output.terminalCursorVisible = !term1Output.terminalCursorVisible
                            }

                            Rectangle {
                                parent: term1Output.contentItem

                                readonly property rect _cursorRectangle: term1Output.positionToRectangle(term1Output.length)

                                color: "#d4d4d4"
                                height: Math.max(2, _cursorRectangle.height)
                                visible: term1Root.term && term1Root.term.running && term1Output.activeFocus && term1Output.terminalCursorVisible
                                width: 2
                                x: _cursorRectangle.x
                                y: _cursorRectangle.y
                                z: 1
                            }
                        }

                        TextField {
                            id: term1Command

                            parent: term1Output.contentItem

                            readonly property int _inputPosition: term1Root.directInputMode && term1Root.term
                                ? Math.max(0, term1Output.length - term1Root.term.cursorOffset)
                                : term1Output.length
                            readonly property rect _inputRectangle: term1Output.positionToRectangle(_inputPosition)

                            background: null
                            bottomPadding: 0
                            color: "#d4d4d4"
                            font.family: "Consolas, 'Courier New', monospace"
                            font.pixelSize: ScreenTools.defaultFontPixelHeight * 0.65
                            height: Math.max(_inputRectangle.height, contentHeight)
                            inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                            leftPadding: 0
                            rightPadding: 0
                            selectByMouse: true
                            topPadding: 0
                            visible: term1Root.term && term1Root.term.running
                            width: Math.max(ScreenTools.defaultFontPixelWidth, term1Output.width - x)
                            x: _inputRectangle.x
                            y: _inputRectangle.y
                            z: 2

                            Keys.priority: Keys.BeforeItem
                            Keys.onPressed: function (event) {
                                if (term1Root.directInputMode) {
                                    mainWindow._sendTerminalKey(term1Root.term, event);
                                    text = "";

                                    if ((event.key === Qt.Key_Return) || (event.key === Qt.Key_Enter)
                                            || ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_C))) {
                                        term1Root.directInputMode = false;
                                        term1Root.pendingCommandPrefix = "";
                                    }

                                    event.accepted = true;
                                    return;
                                }

                                if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_C)) {
                                    term1Root.term.sendInput("\u0003");
                                    text = "";
                                    term1Root.pendingCommandPrefix = "";
                                    term1Root.historyIndex = term1Root.commandHistory.length;
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Tab) {
                                    // The shell cannot complete input that is still only in this TextField.
                                    term1Root.pendingCommandPrefix += text;
                                    term1Root.term.sendInput(text + "\t");
                                    text = "";
                                    term1Root.directInputMode = true;
                                    term1Root.historyIndex = term1Root.commandHistory.length;
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Up) {
                                    if (term1Root.pendingCommandPrefix.length > 0) {
                                        term1Root.term.sendInput("\u0003");
                                        term1Root.pendingCommandPrefix = "";
                                    }
                                    if (term1Root.commandHistory.length > 0) {
                                        term1Root.historyIndex = Math.max(0, term1Root.historyIndex - 1);
                                        text = term1Root.commandHistory[term1Root.historyIndex];
                                        cursorPosition = length;
                                    }
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Down) {
                                    if (term1Root.pendingCommandPrefix.length > 0) {
                                        term1Root.term.sendInput("\u0003");
                                        term1Root.pendingCommandPrefix = "";
                                    }
                                    term1Root.historyIndex = Math.min(term1Root.commandHistory.length, term1Root.historyIndex + 1);
                                    text = term1Root.historyIndex < term1Root.commandHistory.length
                                        ? term1Root.commandHistory[term1Root.historyIndex] : "";
                                    cursorPosition = length;
                                    event.accepted = true;
                                }
                            }

                            onAccepted: {
                                const bufferedText = text;
                                const command = term1Root.pendingCommandPrefix + bufferedText;
                                if (command.trim().length === 0) {
                                    return;
                                }

                                const history = term1Root.commandHistory;
                                if ((history.length === 0) || (history[history.length - 1] !== command)) {
                                    history.push(command);
                                }
                                term1Root.historyIndex = history.length;
                                term1Root.term.sendInput(bufferedText + "\r");
                                term1Root.pendingCommandPrefix = "";
                                text = "";
                            }

                            onActiveFocusChanged: {
                                if (activeFocus)
                                    term1Root.historyIndex = term1Root.commandHistory.length;
                            }
                        }
                    }
                }

                Timer {
                    id: term1ScrollTimer

                    interval: 16
                    repeat: false

                    onTriggered: {
                        var v = term1Scroll.ScrollBar.vertical;
                        if (v)
                            v.position = Math.max(0, 1.0 - v.size);
                    }
                }

                Connections {
                    function onOutputAppended(formattedText) {
                        term1Output.appendOutput(formattedText);
                    }

                    function onOutputReset() {
                        term1Output.resetOutput();
                    }

                    function onRunningChanged() {
                        if (term1Root.term && term1Root.term.running) {
                            term1Command.forceActiveFocus();
                        } else {
                            term1Root.directInputMode = false;
                            term1Root.pendingCommandPrefix = "";
                        }
                    }

                    target: term1Root.term
                }
            }

            // ── Terminal 2 ────────────────────────
            Rectangle {
                id: term2Root

                property var commandHistory: []
                property bool directInputMode: false
                property int historyIndex: 0
                property string pendingCommandPrefix: ""
                property var quickCommandFact: QGroundControl.settingsManager.embeddedTerminalSettings.terminal2QuickCommand
                property var term: EmbeddedTerminalManager.terminal2

                Layout.fillWidth: true
                Layout.minimumHeight: 0
                Layout.preferredHeight: (terminalSidePanel.height - 18) * 0.75
                border.color: "#3a4658"
                border.width: 1
                color: "#171b22"

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 6
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        color: "#222a35"
                        implicitHeight: term2BarRow.implicitHeight + 8
                        radius: 4

                        RowLayout {
                            id: term2BarRow

                            anchors.fill: parent
                            anchors.margins: 5
                            spacing: 6

                            QGCLabel {
                                color: "#e6edf3"
                                font.bold: true
                                text: qsTr("Terminal 2")
                            }

                            QGCLabel {
                                color: term2Root.term && term2Root.term.running ? "#57d6a1" : "#aeb8c5"
                                text: term2Root.term && term2Root.term.running ? qsTr("Running") : qsTr("Stopped")
                            }

                            Item {
                                Layout.fillWidth: true
                            }

                            QGCButton {
                                Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 9
                                text: term2Root.term && term2Root.term.running ? qsTr("Stop") : qsTr("Start")

                                onClicked: {
                                    if (term2Root.term) {
                                        if (term2Root.term.running)
                                            term2Root.term.stop();
                                        else
                                            term2Root.term.start();
                                    }
                                }
                            }

                            QGCButton {
                                text: qsTr("SSH")

                                onClicked: sshSettingsDialogFactory.open({
                                    terminalNumber: 2
                                })
                            }

                            QGCButton {
                                enabled: term2Root.term && term2Root.term.running && term2Root.quickCommandFact.rawValue.toString().trim() !== ""
                                text: qsTr("Run")

                                onClicked: term2Root.term.sendCommand(term2Root.quickCommandFact.rawValue.toString())
                            }
                        }
                    }

                    ScrollView {
                        id: term2Scroll

                        Layout.fillHeight: true
                        Layout.fillWidth: true
                        clip: true
                        contentWidth: availableWidth

                        TextArea {
                            id: term2Output

                            background: null
                            bottomPadding: 0
                            color: "#d4d4d4"
                            font.family: "Consolas, 'Courier New', monospace"
                            font.pixelSize: ScreenTools.defaultFontPixelHeight * 0.65
                            height: Math.max(contentHeight, term2Scroll.availableHeight)
                            leftPadding: 0
                            readOnly: true
                            rightPadding: 0
                            selectByMouse: true
                            textFormat: TextEdit.RichText
                            topPadding: 0
                            verticalAlignment: TextEdit.AlignTop
                            width: term2Scroll.availableWidth
                            wrapMode: TextEdit.Wrap

                            function resetOutput() {
                                text = term2Root.term ? term2Root.term.formattedOutput : "";
                                cursorPosition = length;
                                term2ScrollTimer.restart();
                            }

                            function appendOutput(formattedText) {
                                insert(length, formattedText);
                                cursorPosition = length;
                                term2ScrollTimer.restart();
                            }

                            Component.onCompleted: resetOutput()
                            Keys.onPressed: function (event) {
                                mainWindow._sendTerminalKey(term2Root.term, event);
                            }
                            onActiveFocusChanged: {
                                terminalCursorVisible = true;
                                if (activeFocus && term2Root.term && term2Root.term.running)
                                    term2Command.forceActiveFocus();
                            }
                            onContentHeightChanged: term2ScrollTimer.restart()
                            onTextChanged: terminalCursorVisible = true

                            property bool terminalCursorVisible: true

                            Timer {
                                id: term2CursorTimer

                                interval: 500
                                repeat: true
                                running: term2Root.term && term2Root.term.running && term2Output.activeFocus

                                onTriggered: term2Output.terminalCursorVisible = !term2Output.terminalCursorVisible
                            }

                            Rectangle {
                                parent: term2Output.contentItem

                                readonly property rect _cursorRectangle: term2Output.positionToRectangle(term2Output.length)

                                color: "#d4d4d4"
                                height: Math.max(2, _cursorRectangle.height)
                                visible: term2Root.term && term2Root.term.running && term2Output.activeFocus && term2Output.terminalCursorVisible
                                width: 2
                                x: _cursorRectangle.x
                                y: _cursorRectangle.y
                                z: 1
                            }
                        }

                        TextField {
                            id: term2Command

                            parent: term2Output.contentItem

                            readonly property int _inputPosition: term2Root.directInputMode && term2Root.term
                                ? Math.max(0, term2Output.length - term2Root.term.cursorOffset)
                                : term2Output.length
                            readonly property rect _inputRectangle: term2Output.positionToRectangle(_inputPosition)

                            background: null
                            bottomPadding: 0
                            color: "#d4d4d4"
                            font.family: "Consolas, 'Courier New', monospace"
                            font.pixelSize: ScreenTools.defaultFontPixelHeight * 0.65
                            height: Math.max(_inputRectangle.height, contentHeight)
                            inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                            leftPadding: 0
                            rightPadding: 0
                            selectByMouse: true
                            topPadding: 0
                            visible: term2Root.term && term2Root.term.running
                            width: Math.max(ScreenTools.defaultFontPixelWidth, term2Output.width - x)
                            x: _inputRectangle.x
                            y: _inputRectangle.y
                            z: 2

                            Keys.priority: Keys.BeforeItem
                            Keys.onPressed: function (event) {
                                if (term2Root.directInputMode) {
                                    mainWindow._sendTerminalKey(term2Root.term, event);
                                    text = "";

                                    if ((event.key === Qt.Key_Return) || (event.key === Qt.Key_Enter)
                                            || ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_C))) {
                                        term2Root.directInputMode = false;
                                        term2Root.pendingCommandPrefix = "";
                                    }

                                    event.accepted = true;
                                    return;
                                }

                                if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_C)) {
                                    term2Root.term.sendInput("\u0003");
                                    text = "";
                                    term2Root.pendingCommandPrefix = "";
                                    term2Root.historyIndex = term2Root.commandHistory.length;
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Tab) {
                                    // The shell cannot complete input that is still only in this TextField.
                                    term2Root.pendingCommandPrefix += text;
                                    term2Root.term.sendInput(text + "\t");
                                    text = "";
                                    term2Root.directInputMode = true;
                                    term2Root.historyIndex = term2Root.commandHistory.length;
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Up) {
                                    if (term2Root.pendingCommandPrefix.length > 0) {
                                        term2Root.term.sendInput("\u0003");
                                        term2Root.pendingCommandPrefix = "";
                                    }
                                    if (term2Root.commandHistory.length > 0) {
                                        term2Root.historyIndex = Math.max(0, term2Root.historyIndex - 1);
                                        text = term2Root.commandHistory[term2Root.historyIndex];
                                        cursorPosition = length;
                                    }
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Down) {
                                    if (term2Root.pendingCommandPrefix.length > 0) {
                                        term2Root.term.sendInput("\u0003");
                                        term2Root.pendingCommandPrefix = "";
                                    }
                                    term2Root.historyIndex = Math.min(term2Root.commandHistory.length, term2Root.historyIndex + 1);
                                    text = term2Root.historyIndex < term2Root.commandHistory.length
                                        ? term2Root.commandHistory[term2Root.historyIndex] : "";
                                    cursorPosition = length;
                                    event.accepted = true;
                                }
                            }

                            onAccepted: {
                                const bufferedText = text;
                                const command = term2Root.pendingCommandPrefix + bufferedText;
                                if (command.trim().length === 0) {
                                    return;
                                }

                                const history = term2Root.commandHistory;
                                if ((history.length === 0) || (history[history.length - 1] !== command)) {
                                    history.push(command);
                                }
                                term2Root.historyIndex = history.length;
                                term2Root.term.sendInput(bufferedText + "\r");
                                term2Root.pendingCommandPrefix = "";
                                text = "";
                            }

                            onActiveFocusChanged: {
                                if (activeFocus)
                                    term2Root.historyIndex = term2Root.commandHistory.length;
                            }
                        }
                    }
                }

                Timer {
                    id: term2ScrollTimer

                    interval: 16
                    repeat: false

                    onTriggered: {
                        var v = term2Scroll.ScrollBar.vertical;
                        if (v)
                            v.position = Math.max(0, 1.0 - v.size);
                    }
                }

                Connections {
                    function onOutputAppended(formattedText) {
                        term2Output.appendOutput(formattedText);
                    }

                    function onOutputReset() {
                        term2Output.resetOutput();
                    }

                    function onRunningChanged() {
                        if (term2Root.term && term2Root.term.running) {
                            term2Command.forceActiveFocus();
                        } else {
                            term2Root.directInputMode = false;
                            term2Root.pendingCommandPrefix = "";
                        }
                    }

                    target: term2Root.term
                }
            }
        }

        Rectangle {
            id: terminalResizeHandle

            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            color: resizeMouseArea.containsMouse || resizeMouseArea.pressed ? "#3d92c9" : "transparent"
            width: 6
            z: 1

            MouseArea {
                id: resizeMouseArea

                anchors.fill: parent
                cursorShape: Qt.SizeHorCursor
                hoverEnabled: true
                preventStealing: true

                onPositionChanged: function (mouse) {
                    if (!pressed) {
                        return;
                    }

                    const mousePosition = mapToItem(mainWindow.contentItem, mouse.x, mouse.y);
                    mainWindow._terminalPanelWidth = Math.max(mainWindow._terminalPanelMinimumWidth,
                                                              Math.min(mainWindow._terminalPanelMaximumWidth,
                                                                       mainWindow.width - mousePosition.x));
                }
            }
        }
    }

    FlyView {
        id: flyView

        anchors.fill: parent
        objectName: "mainView_fly"
        rightOverlayInset: terminalSidePanel.visible ? terminalSidePanel.width : 0
    }

    QGCButton {
        id: terminalPanelToggleButton

        anchors.right: terminalSidePanel.visible ? terminalSidePanel.left : parent.right
        anchors.rightMargin: ScreenTools.defaultFontPixelWidth * 0.75
        anchors.verticalCenter: parent.verticalCenter
        text: _terminalPanelExpanded ? qsTr("Hide Terminal") : qsTr("Terminal")
        visible: flyView.visible && !toolDrawer.visible
        z: QGroundControl.zOrderWidgets + 2

        onClicked: _terminalPanelExpanded = !_terminalPanelExpanded
    }

    PlanView {
        id: planView

        anchors.fill: parent
        objectName: "mainView_plan"
        visible: false
    }

    MessageDialog {
        id: showTouchAreasNotification

        buttons: MessageDialog.Ok
        text: qsTr("Touch Area display toggled")
        title: qsTr("Debug Touch Areas")
    }

    MessageDialog {
        id: advancedModeOnConfirmation

        buttons: MessageDialog.Yes | MessageDialog.No
        text: QGroundControl.corePlugin.showAdvancedUIMessage
        title: qsTr("Advanced Mode")

        onButtonClicked: function (button, role) {
            if (button === MessageDialog.Yes) {
                QGroundControl.corePlugin.showAdvancedUI = true;
            }
        }
    }

    MessageDialog {
        id: advancedModeOffConfirmation

        buttons: MessageDialog.Yes | MessageDialog.No
        text: qsTr("Turn off Advanced Mode?")
        title: qsTr("Advanced Mode")

        onButtonClicked: function (button, role) {
            if (button === MessageDialog.Yes) {
                QGroundControl.corePlugin.showAdvancedUI = false;
            }
        }
    }

    // Toast notification shown when a view switch is blocked by a validation error
    ToolTip {
        id: validationErrorToast

        closePolicy: Popup.NoAutoClose
        text: qsTr("Please correct the invalid value before continuing")
        timeout: 3000
        x: (mainWindow.width - width) / 2
        y: mainWindow.height - height - ScreenTools.defaultFontPixelHeight * 3

        background: Rectangle {
            color: qgcPal.alertBackground
            radius: ScreenTools.defaultFontPixelWidth / 2
        }
        contentItem: QGCLabel {
            color: qgcPal.alertText
            text: validationErrorToast.text
        }
    }

    Component {
        id: toolSelectComponent

        SelectViewDropdown {
        }
    }

    Rectangle {
        id: toolDrawer

        property var backIcon
        property var toolIcon
        property alias toolSource: toolDrawerLoader.source
        property string toolTitle

        anchors.fill: parent
        color: qgcPal.window
        objectName: "mainView_toolDrawer"
        visible: false

        onVisibleChanged: {
            if (!toolDrawer.visible) {
                toolDrawerLoader.source = "";
            }
        }

        // This need to block click event leakage to underlying map.
        DeadMouseArea {
            anchors.fill: parent
        }

        Rectangle {
            id: toolDrawerToolbar

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            color: qgcPal.toolbarBackground
            height: ScreenTools.toolbarHeight

            RowLayout {
                id: toolDrawerToolbarLayout

                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.leftMargin: ScreenTools.defaultFontPixelWidth
                anchors.top: parent.top
                spacing: ScreenTools.defaultFontPixelWidth

                QGCToolBarButton {
                    id: qgcButton

                    height: parent.height
                    icon.source: "/res/QGCLogoFull.svg"
                    logo: true
                    objectName: "toolbar_qgcLogo"

                    onClicked: mainWindow.showToolSelectDialog()
                }

                QGCLabel {
                    id: toolbarDrawerText

                    font.pointSize: ScreenTools.largeFontPointSize
                    text: toolDrawer.toolTitle
                }
            }
        }

        Loader {
            id: toolDrawerLoader

            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: toolDrawerToolbar.bottom
        }
    }

    Popup {
        id: criticalVehicleMessagePopup

        property bool additionalCriticalMessagesReceived: false
        property alias criticalVehicleMessage: criticalVehicleMessageText.text

        focus: true
        height: criticalVehicleMessageText.contentHeight + ScreenTools.defaultFontPixelHeight * 2
        modal: false
        width: mainWindow.width * 0.55
        x: Math.round((mainWindow.width - width) * 0.5)
        y: ScreenTools.toolbarHeight + ScreenTools.defaultFontPixelHeight

        background: Rectangle {
            anchors.fill: parent
            border.color: qgcPal.alertBorder
            border.width: 2
            color: qgcPal.alertBackground
            radius: ScreenTools.defaultFontPixelHeight * 0.5

            Rectangle {
                property real _margins: ScreenTools.defaultFontPixelHeight * 0.25

                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.topMargin: -(height / 2)
                border.color: qgcPal.alertBorder
                border.width: 1
                color: qgcPal.alertBackground
                height: vehicleWarningLabel.contentHeight + _margins
                radius: ScreenTools.defaultFontPixelHeight * 0.25
                width: vehicleWarningLabel.contentWidth + _margins

                QGCLabel {
                    id: vehicleWarningLabel

                    anchors.centerIn: parent
                    color: qgcPal.alertText
                    font.pointSize: ScreenTools.smallFontPointSize
                    text: qsTr("Vehicle Error")
                }
            }

            Rectangle {
                id: additionalErrorsIndicator

                property real _margins: ScreenTools.defaultFontPixelHeight * 0.25

                anchors.bottom: parent.bottom
                anchors.bottomMargin: -(height / 2)
                anchors.horizontalCenter: parent.horizontalCenter
                border.color: qgcPal.alertBorder
                border.width: 1
                color: qgcPal.alertBackground
                height: additionalErrorsLabel.contentHeight + _margins
                radius: ScreenTools.defaultFontPixelHeight * 0.25
                visible: criticalVehicleMessagePopup.additionalCriticalMessagesReceived
                width: additionalErrorsLabel.contentWidth + _margins

                QGCLabel {
                    id: additionalErrorsLabel

                    anchors.centerIn: parent
                    color: qgcPal.alertText
                    font.pointSize: ScreenTools.smallFontPointSize
                    text: qsTr("Additional errors received")
                }
            }
        }

        QGCLabel {
            id: criticalVehicleMessageText

            anchors.centerIn: parent
            color: qgcPal.alertText
            textFormat: TextEdit.RichText
            width: criticalVehicleMessagePopup.width - ScreenTools.defaultFontPixelHeight
            wrapMode: Text.WordWrap
        }

        MouseArea {
            anchors.fill: parent

            onClicked: {
                criticalVehicleMessagePopup.close();
                if (criticalVehicleMessagePopup.additionalCriticalMessagesReceived) {
                    criticalVehicleMessagePopup.additionalCriticalMessagesReceived = false;
                    flyView.dropMainStatusIndicatorTool();
                } else if (QGroundControl.multiVehicleManager.activeVehicle) {
                    QGroundControl.multiVehicleManager.activeVehicle.resetErrorLevelMessages();
                }
            }
        }
    }

    Popup {
        id: indicatorDrawer

        property bool _expanded: false
        property real _margins: ScreenTools.defaultFontPixelHeight / 4
        property var indicatorItem
        property var sourceComponent

        function calcXPosition() {
            if (indicatorItem) {
                var xCenter = indicatorItem.mapToItem(mainWindow.contentItem, indicatorItem.width / 2, 0).x;
                return Math.max(_margins, Math.min(xCenter - (contentItem.implicitWidth / 2), mainWindow.contentItem.width - contentItem.implicitWidth - _margins - (indicatorDrawer.padding * 2) - (ScreenTools.defaultFontPixelHeight / 2)));
            } else {
                return _margins;
            }
        }

        bottomInset: 0
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        focus: true
        leftInset: 0
        modal: true
        padding: _margins * 2
        rightInset: 0
        topInset: 0
        visible: false
        x: calcXPosition()
        y: ScreenTools.toolbarHeight + _margins

        background: Item {
            Rectangle {
                id: backgroundRect

                anchors.fill: parent
                color: QGroundControl.globalPalette.window
                opacity: 0.85
                radius: indicatorDrawer._margins
            }

            Rectangle {
                anchors.horizontalCenter: backgroundRect.right
                anchors.verticalCenter: backgroundRect.top
                border.color: QGroundControl.globalPalette.buttonText
                color: QGroundControl.globalPalette.button
                height: width
                objectName: "indicatorDrawerExpandButton"
                radius: width / 2
                visible: indicatorDrawerLoader.item && indicatorDrawerLoader.item._showExpand && !indicatorDrawer._expanded
                width: ScreenTools.largeFontPixelHeight

                QGCLabel {
                    anchors.centerIn: parent
                    color: QGroundControl.globalPalette.buttonText
                    text: ">"
                }

                QGCMouseArea {
                    fillItem: parent

                    onClicked: indicatorDrawer._expanded = true
                }
            }
        }
        contentItem: QGCFlickable {
            id: indicatorDrawerLoaderFlickable

            contentHeight: indicatorDrawerLoader.height
            contentWidth: indicatorDrawerLoader.width
            implicitHeight: Math.min(mainWindow.contentItem.height - ScreenTools.toolbarHeight - (2 * indicatorDrawer._margins) - (indicatorDrawer.padding * 2), indicatorDrawerLoader.height)
            implicitWidth: Math.min(mainWindow.contentItem.width - (2 * indicatorDrawer._margins) - (indicatorDrawer.padding * 2), indicatorDrawerLoader.width)

            Loader {
                id: indicatorDrawerLoader

                objectName: "indicatorDrawerLoader"

                Binding {
                    property: "expanded"
                    target: indicatorDrawerLoader.item
                    value: indicatorDrawer._expanded
                }

                Binding {
                    property: "drawer"
                    target: indicatorDrawerLoader.item
                    value: indicatorDrawer
                }
            }
        }

        onClosed: {
            _expanded = false;
            indicatorItem = undefined;
            indicatorDrawerLoader.sourceComponent = undefined;
        }
        onOpened: {
            _expanded = false;
            indicatorDrawerLoader.sourceComponent = indicatorDrawer.sourceComponent;
        }
    }

    Component {
        id: windowedAnalyzePage

        Window {
            property bool requiresVehicle: false
            property alias source: loader.source

            function adoptItem(item) {
                loader.visible = false;
                loader.source = "";
                item.parent = contentRect;
                item.anchors.fill = contentRect;
                item.popped = true;
                item.visible = true;
            }

            height: ScreenTools.defaultFontPixelHeight * 40
            visible: false
            width: ScreenTools.defaultFontPixelWidth * 100

            onClosing: {
                visible = false;
                // Destroy any reparented children (not owned by loader)
                for (var i = contentRect.children.length - 1; i >= 0; i--) {
                    var child = contentRect.children[i];
                    if (child !== loader) {
                        child.destroy();
                    }
                }
                source = "";
                Qt.callLater(destroy);
            }

            Connections {
                function onActiveVehicleChanged() {
                    if (requiresVehicle) {
                        close();
                    }
                }

                target: QGroundControl.multiVehicleManager
            }

            Rectangle {
                id: contentRect

                anchors.fill: parent
                color: QGroundControl.globalPalette.window

                Loader {
                    id: loader

                    anchors.fill: parent

                    onLoaded: item.popped = true
                }
            }
        }
    }
}
