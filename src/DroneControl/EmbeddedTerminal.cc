#include "EmbeddedTerminal.h"
#include "EmbeddedTerminalSettings.h"
#include "Fact.h"
#include "SettingsManager.h"

#include <QtCore/QDebug>
#include <QtCore/QRegularExpression>
#include <QtCore/QTimer>
#include <QtCore/QStringList>

#include <iterator>
#include <string>

// ============================================================================
// Platform-specific PTY implementation details
// ============================================================================

#ifdef Q_OS_WIN

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>

// ConPTY is available since Windows 10 1809 (SDK 10.0.17763+).
// Declare function pointers — we load them dynamically for forward compat.
using CreatePseudoConsoleFn = HRESULT(WINAPI*)(COORD, HANDLE, HANDLE, DWORD, HPCON*);
using ClosePseudoConsoleFn  = void(WINAPI*)(HPCON);
using ResizePseudoConsoleFn = HRESULT(WINAPI*)(HPCON, COORD);

static CreatePseudoConsoleFn  s_CreatePseudoConsole  = nullptr;
static ClosePseudoConsoleFn   s_ClosePseudoConsole   = nullptr;
static ResizePseudoConsoleFn  s_ResizePseudoConsole  = nullptr;

static bool _loadConPTY()
{
    if (s_CreatePseudoConsole) {
        return true;
    }
    HMODULE kernel32 = GetModuleHandleW(L"kernel32.dll");
    if (!kernel32) {
        return false;
    }
    s_CreatePseudoConsole = reinterpret_cast<CreatePseudoConsoleFn>(
        GetProcAddress(kernel32, "CreatePseudoConsole"));
    s_ClosePseudoConsole = reinterpret_cast<ClosePseudoConsoleFn>(
        GetProcAddress(kernel32, "ClosePseudoConsole"));
    s_ResizePseudoConsole = reinterpret_cast<ResizePseudoConsoleFn>(
        GetProcAddress(kernel32, "ResizePseudoConsole"));
    return s_CreatePseudoConsole && s_ClosePseudoConsole;
}

#ifndef PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE
#define PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE ProcThreadAttributeValue(22, FALSE, TRUE, FALSE)
#endif

struct EmbeddedTerminal::PtyImpl
{
    HPCON   hPC            = nullptr;
    HANDLE  hInputWrite    = nullptr;  // host writes here → child stdin
    HANDLE  hOutputRead    = nullptr;  // child stdout → host reads here
    HANDLE  hProcess       = nullptr;
    HANDLE  hThread        = nullptr;
    QTimer* pollTimer      = nullptr;
};

#else // Unix

#include <pty.h>
#include <unistd.h>
#include <stdlib.h>
#include <sys/wait.h>
#include <signal.h>
#include <QtCore/QSocketNotifier>

struct EmbeddedTerminal::PtyImpl
{
    int              masterFd       = -1;
    pid_t            childPid       = -1;
    QSocketNotifier* readNotifier   = nullptr;
};

#endif // Q_OS_WIN

namespace {

void appendHtmlCharacter(QString& html, const QChar character)
{
    switch (character.unicode()) {
    case '&':
        html += QStringLiteral("&amp;");
        break;
    case '<':
        html += QStringLiteral("&lt;");
        break;
    case '>':
        html += QStringLiteral("&gt;");
        break;
    case '"':
        html += QStringLiteral("&quot;");
        break;
    case '\'':
        html += QStringLiteral("&#39;");
        break;
    case '\n':
        html += QStringLiteral("<br/>");
        break;
    case '\t':
        html += QStringLiteral("&nbsp;&nbsp;&nbsp;&nbsp;");
        break;
    case ' ':
        html += QStringLiteral("&nbsp;");
        break;
    default:
        html += character;
        break;
    }
}

QString ansiColor(const int color)
{
    static constexpr const char* kAnsiColors[] = {
        "#000000", "#cd3131", "#0dbc79", "#e5e510", "#2472c8", "#bc3fbc", "#11a8cd", "#e5e5e5",
        "#666666", "#cd3131", "#23d18b", "#f5f543", "#3b8eea", "#d670d6", "#29b8db", "#ffffff",
    };

    if ((color >= 0) && (color < std::size(kAnsiColors))) {
        return QString::fromLatin1(kAnsiColors[color]);
    }
    if ((color >= 16) && (color <= 231)) {
        static constexpr int kColorCube[] = {0, 95, 135, 175, 215, 255};
        const int cubeIndex = color - 16;
        const int red = kColorCube[cubeIndex / 36];
        const int green = kColorCube[(cubeIndex / 6) % 6];
        const int blue = kColorCube[cubeIndex % 6];
        return QStringLiteral("#%1%2%3")
            .arg(red, 2, 16, QLatin1Char('0'))
            .arg(green, 2, 16, QLatin1Char('0'))
            .arg(blue, 2, 16, QLatin1Char('0'));
    }
    if ((color >= 232) && (color <= 255)) {
        const int gray = 8 + (color - 232) * 10;
        return QStringLiteral("#%1%1%1").arg(gray, 2, 16, QLatin1Char('0'));
    }

    return {};
}

} // namespace

// ============================================================================
// EmbeddedTerminal
// ============================================================================

EmbeddedTerminal::EmbeddedTerminal(QObject* parent)
    : QObject(parent)
{
    _outputFlushTimer.setInterval(kOutputFlushInterval);
    _outputFlushTimer.setSingleShot(true);
    connect(&_outputFlushTimer, &QTimer::timeout, this, &EmbeddedTerminal::_flushOutput);
}

EmbeddedTerminal::EmbeddedTerminal(int terminalIndex, QObject* parent)
    : EmbeddedTerminal(parent)
{
    _terminalIndex = terminalIndex;
}

EmbeddedTerminal::~EmbeddedTerminal()
{
    stop();
}

void EmbeddedTerminal::_cleanupPTY()
{
    if (!_pImpl) {
        return;
    }

#ifdef Q_OS_WIN
    if (_pImpl->pollTimer) {
        _pImpl->pollTimer->stop();
        delete _pImpl->pollTimer;
        _pImpl->pollTimer = nullptr;
    }
    if (_pImpl->hPC) {
        s_ClosePseudoConsole(_pImpl->hPC);
        _pImpl->hPC = nullptr;
    }
    if (_pImpl->hInputWrite) {
        CloseHandle(_pImpl->hInputWrite);
        _pImpl->hInputWrite = nullptr;
    }
    if (_pImpl->hOutputRead) {
        CloseHandle(_pImpl->hOutputRead);
        _pImpl->hOutputRead = nullptr;
    }
    if (_pImpl->hThread) {
        CloseHandle(_pImpl->hThread);
        _pImpl->hThread = nullptr;
    }
    if (_pImpl->hProcess) {
        CloseHandle(_pImpl->hProcess);
        _pImpl->hProcess = nullptr;
    }
#else
    if (_pImpl->readNotifier) {
        delete _pImpl->readNotifier;
        _pImpl->readNotifier = nullptr;
    }
    if (_pImpl->masterFd >= 0) {
        ::close(_pImpl->masterFd);
        _pImpl->masterFd = -1;
    }
    if (_pImpl->childPid > 0) {
        // Reap zombie
        int status = 0;
        ::waitpid(_pImpl->childPid, &status, WNOHANG);
        _pImpl->childPid = -1;
    }
#endif

    delete _pImpl;
    _pImpl = nullptr;
}

void EmbeddedTerminal::_onOutputAvailable()
{
#ifdef Q_OS_WIN
    if (!_pImpl || !_pImpl->hOutputRead) {
        return;
    }

    char buf[4096];
    DWORD bytesRead = 0;
    while (true) {
        // Check if data is available without blocking
        DWORD bytesAvail = 0;
        if (!PeekNamedPipe(_pImpl->hOutputRead, nullptr, 0, nullptr, &bytesAvail, nullptr)) {
            break;
        }
        if (bytesAvail == 0) {
            break;
        }
        DWORD toRead = (bytesAvail < sizeof(buf) - 1) ? bytesAvail : sizeof(buf) - 1;
        if (!ReadFile(_pImpl->hOutputRead, buf, toRead, &bytesRead, nullptr) || bytesRead == 0) {
            break;
        }
        buf[bytesRead] = '\0';
        _appendOutput(QString::fromUtf8(buf, static_cast<int>(bytesRead)));
    }
#else
    if (!_pImpl || _pImpl->masterFd < 0) {
        return;
    }

    char buf[4096];
    ssize_t n = 0;
    while ((n = ::read(_pImpl->masterFd, buf, sizeof(buf) - 1)) > 0) {
        buf[n] = '\0';
        _appendOutput(QString::fromUtf8(buf, static_cast<int>(n)));
    }
#endif
}

void EmbeddedTerminal::_onProcessExited()
{
    _running = false;

#ifdef Q_OS_WIN
    if (_pImpl && _pImpl->hProcess) {
        DWORD exitCode = 0;
        GetExitCodeProcess(_pImpl->hProcess, &exitCode);
        _appendOutput(QStringLiteral("\n=== Process exited with code %1 ===\n")
                      .arg(static_cast<int>(exitCode)));
    }
#else
    if (_pImpl && _pImpl->childPid > 0) {
        int status = 0;
        if (::waitpid(_pImpl->childPid, &status, WNOHANG) > 0) {
            if (WIFEXITED(status)) {
                _appendOutput(QStringLiteral("\n=== Process exited with code %1 ===\n")
                              .arg(WEXITSTATUS(status)));
            } else if (WIFSIGNALED(status)) {
                _appendOutput(QStringLiteral("\n=== Process killed by signal %1 ===\n")
                              .arg(WTERMSIG(status)));
            }
        }
        _pImpl->childPid = -1;
    }
#endif

    emit runningChanged();
}

void EmbeddedTerminal::start()
{
    if (_running) {
        return;
    }

    _cleanupPTY();
    _resetAnsiFormatting();
    _resetScreen();
    _awaitingSshPassword = false;
    _sshPassword.clear();
    _sshPromptBuffer.clear();

    const int kCols = kTerminalColumns;
    const int kRows = kTerminalRows;

#ifdef Q_OS_WIN
    // ── Windows ConPTY path ──────────────────────────────────────────
    if (!_loadConPTY()) {
        _appendOutput(QStringLiteral("ERROR: ConPTY (Pseudo Console) not available.\n"
                                     "Requires Windows 10 1809 or later.\n"));
        return;
    }

    _pImpl = new PtyImpl;

    // Create two pipes:
    //   pipeIn:  host writes → child reads (stdin for the process)
    //   pipeOut: child writes → host reads (stdout/stderr for the process)
    HANDLE pipeInRead  = nullptr;
    HANDLE pipeInWrite = nullptr;
    HANDLE pipeOutRead = nullptr;
    HANDLE pipeOutWrite = nullptr;

    SECURITY_ATTRIBUTES sa{};
    sa.nLength        = sizeof(sa);
    sa.bInheritHandle = TRUE;
    sa.lpSecurityDescriptor = nullptr;

    if (!CreatePipe(&pipeInRead, &pipeInWrite, &sa, 0) ||
        !CreatePipe(&pipeOutRead, &pipeOutWrite, &sa, 0)) {
        _appendOutput(QStringLiteral("ERROR: Failed to create pipes for PTY.\n"));
        _cleanupPTY();
        return;
    }

    // Ensure the host-side handles are NOT inherited
    SetHandleInformation(pipeInWrite, HANDLE_FLAG_INHERIT, 0);
    SetHandleInformation(pipeOutRead,  HANDLE_FLAG_INHERIT, 0);

    COORD size = { static_cast<SHORT>(kCols), static_cast<SHORT>(kRows) };
    HRESULT hr = s_CreatePseudoConsole(size, pipeInRead, pipeOutWrite, 0, &_pImpl->hPC);
    if (FAILED(hr)) {
        _appendOutput(QStringLiteral("ERROR: CreatePseudoConsole failed (0x%1).\n")
                      .arg(static_cast<ulong>(hr), 8, 16, QChar('0')));
        CloseHandle(pipeInRead);
        CloseHandle(pipeInWrite);
        CloseHandle(pipeOutRead);
        CloseHandle(pipeOutWrite);
        _cleanupPTY();
        return;
    }

    _pImpl->hInputWrite = pipeInWrite;
    _pImpl->hOutputRead = pipeOutRead;

    // We no longer need the child-side handles — ConPTY owns them now
    CloseHandle(pipeInRead);
    CloseHandle(pipeOutWrite);

    // ── Create child process attached to the PTY ─────────────────────
    STARTUPINFOEXW siEx{};
    siEx.StartupInfo.cb = sizeof(siEx);
    siEx.StartupInfo.dwFlags |= STARTF_USESTDHANDLES;

    // Determine the required attribute list size
    SIZE_T attrListSize = 0;
    InitializeProcThreadAttributeList(nullptr, 1, 0, &attrListSize);
    siEx.lpAttributeList = reinterpret_cast<LPPROC_THREAD_ATTRIBUTE_LIST>(
        HeapAlloc(GetProcessHeap(), 0, attrListSize));
    if (!siEx.lpAttributeList || !InitializeProcThreadAttributeList(
            siEx.lpAttributeList, 1, 0, &attrListSize)) {
        _appendOutput(QStringLiteral("ERROR: InitializeProcThreadAttributeList failed.\n"));
        _cleanupPTY();
        return;
    }

    UpdateProcThreadAttribute(
        siEx.lpAttributeList, 0,
        PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE,
        _pImpl->hPC, sizeof(HPCON),
        nullptr, nullptr);

    // Use the system command processor directly. Resolving "cmd.exe" through the
    // application's search path can select a local executable that requires elevation.
    WCHAR systemDirectory[MAX_PATH] = {};
    const UINT systemDirectoryLength = GetSystemDirectoryW(systemDirectory, MAX_PATH);
    if ((systemDirectoryLength == 0) || (systemDirectoryLength >= MAX_PATH)) {
        _appendOutput(QStringLiteral("ERROR: Could not locate the Windows system directory.\n"));
        _cleanupPTY();
        return;
    }

    const std::wstring commandProcessor =
        (QString::fromWCharArray(systemDirectory, systemDirectoryLength) + QStringLiteral("\\cmd.exe")).toStdWString();
    // ConPTY transports bytes. Switch cmd.exe to UTF-8 so its output and the
    // UTF-8 decoding in _onOutputAvailable agree for non-ASCII text.
    WCHAR cmdLine[] = L"cmd.exe /D /K chcp 65001>nul";

    PROCESS_INFORMATION pi{};
    BOOL ok = CreateProcessW(
        commandProcessor.c_str(), // lpApplicationName
        cmdLine,            // lpCommandLine
        nullptr,            // lpProcessAttributes
        nullptr,            // lpThreadAttributes
        FALSE,              // bInheritHandles
        EXTENDED_STARTUPINFO_PRESENT,
        nullptr,            // lpEnvironment
        nullptr,            // lpCurrentDirectory
        &siEx.StartupInfo,
        &pi);

    DeleteProcThreadAttributeList(siEx.lpAttributeList);
    HeapFree(GetProcessHeap(), 0, siEx.lpAttributeList);

    if (!ok) {
        const DWORD error = GetLastError();
        _appendOutput(QStringLiteral("ERROR: Could not start the Windows command processor (error %1).\n")
                      .arg(error));
        _cleanupPTY();
        return;
    }

    _pImpl->hProcess = pi.hProcess;
    _pImpl->hThread  = pi.hThread;

    // ── Polling timer for reading PTY output ─────────────────────────
    _pImpl->pollTimer = new QTimer(this);
    QObject::connect(_pImpl->pollTimer, &QTimer::timeout, this, &EmbeddedTerminal::_onOutputAvailable);
    _pImpl->pollTimer->start(50); // 20 Hz polling — responsive enough, low CPU

    _running = true;
    _appendOutput(QStringLiteral("=== Terminal started (ConPTY) ===\n"));
    emit runningChanged();
    _autoConnectSsh();

#else // Unix
    // ── Unix forkpty path ────────────────────────────────────────────
    _pImpl = new PtyImpl;

    struct winsize ws;
    ws.ws_col = kCols;
    ws.ws_row = kRows;
    ws.ws_xpixel = 0;
    ws.ws_ypixel = 0;

    pid_t pid = forkpty(&_pImpl->masterFd, nullptr, nullptr, &ws);
    if (pid < 0) {
        _appendOutput(QStringLiteral("ERROR: forkpty() failed.\n"));
        _cleanupPTY();
        return;
    }

    if (pid == 0) {
        // Child process — exec shell
        const char* shell = "/bin/sh";
        const char* homeShell = ::getenv("SHELL");
        if (homeShell && homeShell[0] != '\0') {
            shell = homeShell;
        }
        ::execl(shell, shell, static_cast<char*>(nullptr));
        // If execl returns, it failed
        ::_exit(127);
    }

    _pImpl->childPid = pid;

    // ── Socket notifier for reading PTY output ───────────────────────
    _pImpl->readNotifier = new QSocketNotifier(_pImpl->masterFd, QSocketNotifier::Read, this);
    QObject::connect(_pImpl->readNotifier, &QSocketNotifier::activated,
                     this, &EmbeddedTerminal::_onOutputAvailable);

    _running = true;
    _appendOutput(QStringLiteral("=== Terminal started (PTY) ===\n"));
    emit runningChanged();
    _autoConnectSsh();
#endif
}

void EmbeddedTerminal::stop()
{
    if (!_running) {
        return;
    }

#ifdef Q_OS_WIN
    if (_pImpl && _pImpl->hProcess) {
        // Send Ctrl+C then "exit\n" to cleanly terminate
        // We can't easily send Ctrl+C through the ConPTY input pipe,
        // so just terminate the process tree.
        TerminateProcess(_pImpl->hProcess, 0);
        WaitForSingleObject(_pImpl->hProcess, 3000);
    }
#else
    if (_pImpl && _pImpl->childPid > 0) {
        ::kill(_pImpl->childPid, SIGTERM);
        // Wait briefly for clean exit
        int status = 0;
        for (int i = 0; i < 30; ++i) {
            if (::waitpid(_pImpl->childPid, &status, WNOHANG) > 0) {
                _pImpl->childPid = -1;
                break;
            }
            ::usleep(100000); // 100ms
        }
        if (_pImpl->childPid > 0) {
            ::kill(_pImpl->childPid, SIGKILL);
            ::waitpid(_pImpl->childPid, &status, 0);
            _pImpl->childPid = -1;
        }
    }
#endif

    _running = false;
    _appendOutput(QStringLiteral("\n=== Terminal stopped ===\n"));
    emit runningChanged();
    _cleanupPTY();
}

void EmbeddedTerminal::sendCommand(const QString& command)
{
    QString input = command;

#ifdef Q_OS_WIN
    if (!input.endsWith(QStringLiteral("\r\n"))) {
        input += QStringLiteral("\r\n");
    }
#else
    if (!input.endsWith(QLatin1Char('\n'))) {
        input += QLatin1Char('\n');
    }
#endif

    sendInput(input);
}

void EmbeddedTerminal::sendInput(const QString& input)
{
    if (!_running || !_pImpl) {
        _appendOutput(QStringLiteral("ERROR: Terminal is not running.\n"));
        return;
    }

    if (input.isEmpty()) {
        return;
    }

    _writeInput(input);
}

void EmbeddedTerminal::_writeInput(const QString& input)
{
#ifdef Q_OS_WIN
    const QByteArray data = input.toUtf8();
    DWORD written = 0;
    if (!WriteFile(_pImpl->hInputWrite, data.constData(),
                   static_cast<DWORD>(data.size()), &written, nullptr)) {
        _appendOutput(QStringLiteral("ERROR: Failed to write to PTY input.\n"));
    }
#else
    const QByteArray data = input.toUtf8();
    ssize_t n = ::write(_pImpl->masterFd, data.constData(),
                        static_cast<size_t>(data.size()));
    if (n < 0) {
        _appendOutput(QStringLiteral("ERROR: Failed to write to PTY master.\n"));
    }
#endif
}

void EmbeddedTerminal::_appendOutput(const QString& text)
{
    const QString plainText = _processTerminalOutput(text);
    _sendSshPasswordIfRequested(plainText);

    _screenDirty = true;
    if (!_outputFlushTimer.isActive()) {
        _outputFlushTimer.start();
    }
}

void EmbeddedTerminal::_flushOutput()
{
    if (!_screenDirty) {
        return;
    }

    _screenDirty = false;
    _renderScreen();
    emit outputChanged();
    emit outputReset();
}

void EmbeddedTerminal::_ensureCursorLine()
{
    if (_screenLines.isEmpty()) {
        _screenLines.append(TerminalLine(kTerminalColumns));
    }
    while (_cursorRow >= _screenLines.size()) {
        _screenLines.append(TerminalLine(kTerminalColumns));
    }
    _cursorRow = qMax(0, _cursorRow);
    _cursorColumn = qBound(0, _cursorColumn, kTerminalColumns - 1);
}

void EmbeddedTerminal::_trimScreenHistory()
{
    while (_screenLines.size() > kMaxOutputLines) {
        _screenLines.removeFirst();
        _cursorRow = qMax(0, _cursorRow - 1);
        _savedCursorRow = qMax(0, _savedCursorRow - 1);
    }
}

void EmbeddedTerminal::_resetScreen()
{
    _screenLines.clear();
    _screenLines.append(TerminalLine(kTerminalColumns));
    _cursorColumn = 0;
    _cursorRow = 0;
    _savedCursorColumn = 0;
    _savedCursorRow = 0;
    _output.clear();
    _formattedOutput.clear();
}

void EmbeddedTerminal::_lineFeed()
{
    ++_cursorRow;
    _cursorColumn = 0;
    _ensureCursorLine();
    _trimScreenHistory();
}

void EmbeddedTerminal::_putCharacter(const QChar character)
{
    _ensureCursorLine();
    TerminalCell& cell = _screenLines[_cursorRow][_cursorColumn];
    cell.character = character;
    cell.foregroundColor = _ansiForegroundColor;
    cell.bold = _ansiBold;

    ++_cursorColumn;
    if (_cursorColumn >= kTerminalColumns) {
        _lineFeed();
    }
}

void EmbeddedTerminal::_eraseLine(const int mode)
{
    _ensureCursorLine();
    TerminalLine& line = _screenLines[_cursorRow];
    int firstColumn = 0;
    int lastColumn = kTerminalColumns - 1;
    if (mode == 0) {
        firstColumn = _cursorColumn;
    } else if (mode == 1) {
        lastColumn = _cursorColumn;
    }

    for (int column = firstColumn; column <= lastColumn; ++column) {
        line[column] = TerminalCell{};
    }
}

void EmbeddedTerminal::_eraseDisplay(const int mode)
{
    _ensureCursorLine();
    if (mode == 2 || mode == 3) {
        _resetScreen();
        return;
    }

    if (mode == 0) {
        _eraseLine(0);
        for (int row = _cursorRow + 1; row < _screenLines.size(); ++row) {
            _screenLines[row] = TerminalLine(kTerminalColumns);
        }
    } else if (mode == 1) {
        for (int row = 0; row < _cursorRow; ++row) {
            _screenLines[row] = TerminalLine(kTerminalColumns);
        }
        _eraseLine(1);
    }
}

void EmbeddedTerminal::_applySgr(const QString& parameters)
{
    const QStringList codes = parameters.isEmpty()
        ? QStringList{QStringLiteral("0")}
        : parameters.split(QLatin1Char(';'), Qt::KeepEmptyParts);
    for (int index = 0; index < codes.count(); ++index) {
        bool ok = false;
        const int code = codes.at(index).isEmpty() ? 0 : codes.at(index).toInt(&ok);
        if (!ok && !codes.at(index).isEmpty()) {
            continue;
        }
        if (code == 0) {
            _ansiForegroundColor.clear();
            _ansiBold = false;
        } else if (code == 1) {
            _ansiBold = true;
        } else if (code == 22) {
            _ansiBold = false;
        } else if ((code >= 30) && (code <= 37)) {
            _ansiForegroundColor = ansiColor(code - 30);
        } else if ((code >= 90) && (code <= 97)) {
            _ansiForegroundColor = ansiColor(code - 90 + 8);
        } else if (code == 39) {
            _ansiForegroundColor.clear();
        } else if (code == 38) {
            if ((index + 2 < codes.count()) && (codes.at(index + 1) == QStringLiteral("5"))) {
                bool colorOk = false;
                const int color = codes.at(index + 2).toInt(&colorOk);
                if (colorOk) {
                    _ansiForegroundColor = ansiColor(color);
                }
                index += 2;
            } else if ((index + 4 < codes.count()) && (codes.at(index + 1) == QStringLiteral("2"))) {
                bool redOk = false;
                bool greenOk = false;
                bool blueOk = false;
                const int red = codes.at(index + 2).toInt(&redOk);
                const int green = codes.at(index + 3).toInt(&greenOk);
                const int blue = codes.at(index + 4).toInt(&blueOk);
                if (redOk && greenOk && blueOk && (red >= 0) && (red <= 255) && (green >= 0)
                    && (green <= 255) && (blue >= 0) && (blue <= 255)) {
                    _ansiForegroundColor = QStringLiteral("#%1%2%3")
                        .arg(red, 2, 16, QLatin1Char('0'))
                        .arg(green, 2, 16, QLatin1Char('0'))
                        .arg(blue, 2, 16, QLatin1Char('0'));
                }
                index += 4;
            }
        }
    }
}

void EmbeddedTerminal::_processCsi(const QChar command)
{
    const QStringList parameters = _ansiCsiParameters.split(QLatin1Char(';'), Qt::KeepEmptyParts);
    const auto parameter = [&parameters](const int index, const int defaultValue) {
        if (index >= parameters.count() || parameters.at(index).isEmpty()) {
            return defaultValue;
        }

        bool ok = false;
        const int value = parameters.at(index).toInt(&ok);
        return ok ? value : defaultValue;
    };
    const int count = qMax(1, parameter(0, 1));

    _ensureCursorLine();
    switch (command.unicode()) {
    case 'A':
        _cursorRow = qMax(0, _cursorRow - count);
        break;
    case 'B':
        _cursorRow += count;
        _ensureCursorLine();
        _trimScreenHistory();
        break;
    case 'C':
        _cursorColumn = qMin(kTerminalColumns - 1, _cursorColumn + count);
        break;
    case 'D':
        _cursorColumn = qMax(0, _cursorColumn - count);
        break;
    case 'E':
        _cursorRow += count;
        _cursorColumn = 0;
        _ensureCursorLine();
        _trimScreenHistory();
        break;
    case 'F':
        _cursorRow = qMax(0, _cursorRow - count);
        _cursorColumn = 0;
        break;
    case 'G':
        _cursorColumn = qBound(0, count - 1, kTerminalColumns - 1);
        break;
    case 'H':
    case 'f': {
        const int visibleTop = qMax(0, _screenLines.size() - kTerminalRows);
        _cursorRow = visibleTop + qMax(0, parameter(0, 1) - 1);
        _cursorColumn = qBound(0, parameter(1, 1) - 1, kTerminalColumns - 1);
        _ensureCursorLine();
        _trimScreenHistory();
        break;
    }
    case 'J':
        _eraseDisplay(parameter(0, 0));
        break;
    case 'K':
        _eraseLine(parameter(0, 0));
        break;
    case 'P': {
        TerminalLine& line = _screenLines[_cursorRow];
        const int eraseCount = qMin(count, kTerminalColumns - _cursorColumn);
        for (int column = _cursorColumn; column < kTerminalColumns - eraseCount; ++column) {
            line[column] = line[column + eraseCount];
        }
        for (int column = kTerminalColumns - eraseCount; column < kTerminalColumns; ++column) {
            line[column] = TerminalCell{};
        }
        break;
    }
    case '@': {
        TerminalLine& line = _screenLines[_cursorRow];
        const int insertCount = qMin(count, kTerminalColumns - _cursorColumn);
        for (int column = kTerminalColumns - 1; column >= _cursorColumn + insertCount; --column) {
            line[column] = line[column - insertCount];
        }
        for (int column = _cursorColumn; column < _cursorColumn + insertCount; ++column) {
            line[column] = TerminalCell{};
        }
        break;
    }
    case 'X': {
        TerminalLine& line = _screenLines[_cursorRow];
        for (int column = _cursorColumn; column < qMin(kTerminalColumns, _cursorColumn + count); ++column) {
            line[column] = TerminalCell{};
        }
        break;
    }
    case 'm':
        _applySgr(_ansiCsiParameters);
        break;
    case 's':
        _savedCursorColumn = _cursorColumn;
        _savedCursorRow = _cursorRow;
        break;
    case 'u':
        _cursorColumn = _savedCursorColumn;
        _cursorRow = _savedCursorRow;
        _ensureCursorLine();
        break;
    default:
        break;
    }
}

QString EmbeddedTerminal::_processTerminalOutput(const QString& text)
{
    QString plainText;
    plainText.reserve(text.size());

    for (const QChar character : text) {
        switch (_ansiState) {
        case AnsiState::Normal:
            if (character == QChar(0x1b)) {
                _ansiState = AnsiState::Escape;
            } else if (character == QChar(0x9b)) {
                _ansiState = AnsiState::Csi;
                _ansiCsiParameters.clear();
            } else if (character == QChar(0x9d)) {
                _ansiState = AnsiState::Osc;
            } else if (character == QLatin1Char('\r')) {
                _cursorColumn = 0;
            } else if (character == QLatin1Char('\n')) {
                _lineFeed();
                plainText += character;
            } else if (character == QLatin1Char('\b')) {
                _cursorColumn = qMax(0, _cursorColumn - 1);
            } else if (character == QLatin1Char('\t')) {
                const int nextTabStop = qMin(kTerminalColumns - 1, ((_cursorColumn / 4) + 1) * 4);
                while (_cursorColumn < nextTabStop) {
                    _putCharacter(QLatin1Char(' '));
                }
                plainText += character;
            } else if (character >= QChar(0x20)) {
                _putCharacter(character);
                plainText += character;
            }
            break;

        case AnsiState::Escape:
            if (character == QLatin1Char('[')) {
                _ansiState = AnsiState::Csi;
                _ansiCsiParameters.clear();
            } else if (character == QLatin1Char(']')) {
                _ansiState = AnsiState::Osc;
            } else if (character == QLatin1Char('7')) {
                _savedCursorColumn = _cursorColumn;
                _savedCursorRow = _cursorRow;
                _ansiState = AnsiState::Normal;
            } else if (character == QLatin1Char('8')) {
                _cursorColumn = _savedCursorColumn;
                _cursorRow = _savedCursorRow;
                _ensureCursorLine();
                _ansiState = AnsiState::Normal;
            } else if (character == QLatin1Char('c')) {
                _resetAnsiFormatting();
                _resetScreen();
            } else {
                _ansiState = AnsiState::Normal;
            }
            break;

        case AnsiState::Csi:
            if ((character >= QChar(0x40)) && (character <= QChar(0x7e))) {
                _processCsi(character);
                _ansiCsiParameters.clear();
                _ansiState = AnsiState::Normal;
            } else {
                _ansiCsiParameters += character;
            }
            break;

        case AnsiState::Osc:
            if (character == QChar(0x07)) {
                _ansiState = AnsiState::Normal;
            } else if (character == QChar(0x1b)) {
                _ansiState = AnsiState::OscEscape;
            }
            break;

        case AnsiState::OscEscape:
            if (character == QLatin1Char('\\')) {
                _ansiState = AnsiState::Normal;
            } else if (character != QChar(0x1b)) {
                _ansiState = AnsiState::Osc;
            }
            break;
        }
    }

    return plainText;
}

void EmbeddedTerminal::_renderScreen()
{
    QString formatted;
    QString plain;

    for (int row = 0; row < _screenLines.size(); ++row) {
        const TerminalLine& line = _screenLines.at(row);
        int lastColumn = -1;
        for (int column = 0; column < line.size(); ++column) {
            const TerminalCell& cell = line.at(column);
            if ((cell.character != QLatin1Char(' ')) || !cell.foregroundColor.isEmpty() || cell.bold) {
                lastColumn = column;
            }
        }
        if (row == _cursorRow) {
            lastColumn = qMax(lastColumn, _cursorColumn);
        }

        QString activeStyle;
        for (int column = 0; column <= lastColumn; ++column) {
            const TerminalCell& cell = line.at(column);
            QString style;
            if (!cell.foregroundColor.isEmpty()) {
                style += QStringLiteral("color:%1;").arg(cell.foregroundColor);
            }
            if (cell.bold) {
                style += QStringLiteral("font-weight:600;");
            }
            if ((row == _cursorRow) && (column == _cursorColumn)) {
                style += QStringLiteral("background-color:#d4d4d4;color:#171b22;");
            }
            if (style != activeStyle) {
                if (!activeStyle.isEmpty()) {
                    formatted += QStringLiteral("</span>");
                }
                if (!style.isEmpty()) {
                    formatted += QStringLiteral("<span style=\"%1\">").arg(style);
                }
                activeStyle = style;
            }

            appendHtmlCharacter(formatted, cell.character);
            plain += cell.character;
        }
        if (!activeStyle.isEmpty()) {
            formatted += QStringLiteral("</span>");
        }
        if (row < _screenLines.size() - 1) {
            formatted += QStringLiteral("<br/>");
            plain += QLatin1Char('\n');
        }
    }

    _formattedOutput = formatted;
    _output = plain;
}

void EmbeddedTerminal::_autoConnectSsh()
{
    SettingsManager* settingsManager = SettingsManager::instance();
    if (!settingsManager) {
        return;
    }

    EmbeddedTerminalSettings* settings = settingsManager->embeddedTerminalSettings();
    if (!settings) {
        return;
    }

    const bool autoConnect = _terminalIndex == 1
        ? settings->terminal1AutoConnect()->rawValue().toBool()
        : settings->terminal2AutoConnect()->rawValue().toBool();
    if (!autoConnect) {
        return;
    }

    const QString host = _terminalIndex == 1
        ? settings->terminal1Host()->rawValue().toString().trimmed()
        : settings->terminal2Host()->rawValue().toString().trimmed();
    const QString username = _terminalIndex == 1
        ? settings->terminal1Username()->rawValue().toString().trimmed()
        : settings->terminal2Username()->rawValue().toString().trimmed();
    const int port = _terminalIndex == 1
        ? settings->terminal1Port()->rawValue().toInt()
        : settings->terminal2Port()->rawValue().toInt();
    _sshPassword = _terminalIndex == 1
        ? settings->terminal1Password()->rawValue().toString()
        : settings->terminal2Password()->rawValue().toString();

    static const QRegularExpression hostExpression(QStringLiteral("^[A-Za-z0-9][A-Za-z0-9.-]*$"));
    static const QRegularExpression usernameExpression(QStringLiteral("^[A-Za-z0-9][A-Za-z0-9_.-]*$"));
    if (!hostExpression.match(host).hasMatch() || !usernameExpression.match(username).hasMatch()
        || (port < 1) || (port > 65535) || _sshPassword.contains(QLatin1Char('\r'))
        || _sshPassword.contains(QLatin1Char('\n'))) {
        _appendOutput(QStringLiteral("ERROR: SSH auto-connect configuration is incomplete or invalid.\n"));
        _sshPassword.clear();
        return;
    }

    _awaitingSshPassword = !_sshPassword.isEmpty();
    _appendOutput(QStringLiteral("=== Connecting to %1@%2:%3 ===\n").arg(username, host).arg(port));
    sendCommand(QStringLiteral("ssh -o StrictHostKeyChecking=accept-new -p %1 %2@%3").arg(port).arg(username, host));
}

void EmbeddedTerminal::_sendSshPasswordIfRequested(const QString& text)
{
    if (!_awaitingSshPassword) {
        return;
    }

    _sshPromptBuffer += text;
    if (_sshPromptBuffer.contains(QStringLiteral("password:"), Qt::CaseInsensitive)) {
        _awaitingSshPassword = false;
        _sshPromptBuffer.clear();
        sendCommand(_sshPassword);
        _sshPassword.clear();
    } else if (_sshPromptBuffer.size() > 128) {
        _sshPromptBuffer = _sshPromptBuffer.right(128);
    }
}

void EmbeddedTerminal::_resetAnsiFormatting()
{
    _ansiState = AnsiState::Normal;
    _ansiCsiParameters.clear();
    _ansiForegroundColor.clear();
    _ansiBold = false;
}

// ============================================================================
// EmbeddedTerminalManager
// ============================================================================

EmbeddedTerminalManager::EmbeddedTerminalManager(QObject* parent)
    : QObject(parent)
    , _terminal1(new EmbeddedTerminal(1, this))
    , _terminal2(new EmbeddedTerminal(2, this))
{
}

EmbeddedTerminalManager::~EmbeddedTerminalManager() = default;
