#pragma once

#include <QtCore/QObject>
#include <QtCore/QString>
#include <QtCore/QTimer>
#include <QtCore/QVector>
#include <QtQmlIntegration/QtQmlIntegration>

/// @brief Backend for a single embedded terminal with PTY (pseudo-terminal) support.
///
/// Uses Windows ConPTY API or Unix forkpty() to create a real terminal capable of
/// running interactive programs (ssh, vim, etc.).
class EmbeddedTerminal : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QString formattedOutput READ formattedOutput NOTIFY outputChanged)
    Q_PROPERTY(QString output READ output NOTIFY outputChanged)
    Q_PROPERTY(bool    running READ running NOTIFY runningChanged)

public:
    explicit EmbeddedTerminal(QObject* parent = nullptr);
    EmbeddedTerminal(int terminalIndex, QObject* parent);
    ~EmbeddedTerminal() override;

    QString output() const { return _output; }
    QString formattedOutput() const { return _formattedOutput; }
    bool    running() const { return _running; }

    /// Send input to the terminal process.
    Q_INVOKABLE void sendCommand(const QString& command);

    /// Send raw key input to the terminal process without adding a newline.
    Q_INVOKABLE void sendInput(const QString& input);

    /// Start the shell process in a PTY.
    Q_INVOKABLE void start();

    /// Terminate the shell process and release PTY resources.
    Q_INVOKABLE void stop();

signals:
    void outputChanged();
    void outputReset();
    void runningChanged();

private:
    struct TerminalCell {
        QChar character = QLatin1Char(' ');
        QString foregroundColor;
        bool bold = false;
    };
    using TerminalLine = QVector<TerminalCell>;

    enum class AnsiState {
        Normal,
        Escape,
        Csi,
        Osc,
        OscEscape,
    };

    void _appendOutput(const QString& text);
    void _writeInput(const QString& input);
    void _onOutputAvailable();
    void _onProcessExited();
    void _cleanupPTY();
    void _autoConnectSsh();
    void _sendSshPasswordIfRequested(const QString& text);
    QString _processTerminalOutput(const QString& text);
    void _processCsi(const QChar command);
    void _applySgr(const QString& parameters);
    void _putCharacter(const QChar character);
    void _lineFeed();
    void _eraseLine(int mode);
    void _eraseDisplay(int mode);
    void _resetScreen();
    void _ensureCursorLine();
    void _trimScreenHistory();
    void _renderScreen();
    void _resetAnsiFormatting();
    void _flushOutput();

    // Platform-specific implementation — defined in .cc
    struct PtyImpl;
    PtyImpl* _pImpl = nullptr;

    QString _ansiCsiParameters;
    QString _ansiForegroundColor;
    QString _formattedOutput;
    QString _output;
    QVector<TerminalLine> _screenLines;
    QTimer _outputFlushTimer;
    bool    _running = false;
    bool _screenDirty = false;
    AnsiState _ansiState = AnsiState::Normal;
    bool _ansiBold = false;
    int _cursorColumn = 0;
    int _cursorRow = 0;
    int _savedCursorColumn = 0;
    int _savedCursorRow = 0;
    int _terminalIndex = 0;
    bool _awaitingSshPassword = false;
    QString _sshPassword;
    QString _sshPromptBuffer;

    static constexpr int kMaxOutputLines = 2000;
    static constexpr int kOutputFlushInterval = 33;
    static constexpr int kTerminalColumns = 120;
    static constexpr int kTerminalRows = 40;
};

/// @brief Manages two EmbeddedTerminal instances for the split-terminal panel.
class EmbeddedTerminalManager : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(EmbeddedTerminal* terminal1 READ terminal1 CONSTANT)
    Q_PROPERTY(EmbeddedTerminal* terminal2 READ terminal2 CONSTANT)

public:
    explicit EmbeddedTerminalManager(QObject* parent = nullptr);
    ~EmbeddedTerminalManager() override;

    EmbeddedTerminal* terminal1() const { return _terminal1; }
    EmbeddedTerminal* terminal2() const { return _terminal2; }

private:
    EmbeddedTerminal* _terminal1 = nullptr;
    EmbeddedTerminal* _terminal2 = nullptr;
};
