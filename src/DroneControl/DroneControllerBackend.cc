#include "DroneControllerBackend.h"

#include <QtCore/QDateTime>
#include <QtCore/QJsonDocument>
#include <QtCore/QJsonObject>
#include <QtCore/QUrl>
#include <QtCore/QUrlQuery>
#include <QtCore/QDebug>
#include <QtNetwork/QNetworkRequest>

DroneControllerBackend::DroneControllerBackend(QObject* parent)
    : QObject(parent)
    , _networkManager(new QNetworkAccessManager(this))
    , _statusText(QStringLiteral("就绪"))
    , _telemStatText(QStringLiteral("等待启动..."))
    , _telemConnected(QStringLiteral("--"))
    , _telemArmed(QStringLiteral("--"))
    , _telemMode(QStringLiteral("--"))
    , _telemState(QStringLiteral("--"))
    , _telemPosX(QStringLiteral("--"))
    , _telemPosY(QStringLiteral("--"))
    , _telemPosZ(QStringLiteral("--"))
    , _telemVelX(QStringLiteral("--"))
    , _telemVelY(QStringLiteral("--"))
    , _telemVelZ(QStringLiteral("--"))
    , _telemYaw(QStringLiteral("--"))
    , _telemTs(QStringLiteral("--"))
    , _telemTimer(new QTimer(this))
{
    connect(_networkManager, &QNetworkAccessManager::finished,
            this, &DroneControllerBackend::_onRequestFinished);

    connect(_telemTimer, &QTimer::timeout,
            this, &DroneControllerBackend::_processTelemetryDatagrams);

    _appendLog(QStringLiteral("⚡ 无人机控制台已就绪"));
    emit logTextChanged();
}

DroneControllerBackend::~DroneControllerBackend()
{
    _stopTelemetry();
}

void DroneControllerBackend::setIp(const QString& ip)
{
    if (_ip != ip) {
        _ip = ip;
        emit ipChanged();
    }
}

void DroneControllerBackend::setPort(int port)
{
    if (_port != port) {
        _port = port;
        emit portChanged();
    }
}

void DroneControllerBackend::setTimeout(double timeout)
{
    if (!qFuzzyCompare(_timeout, timeout)) {
        _timeout = timeout;
        emit timeoutChanged();
    }
}

void DroneControllerBackend::setTelemPort(int port)
{
    if (_telemPort != port) {
        _telemPort = port;
        emit telemPortChanged();
    }
}

// ── HTTP request helpers ─────────────────────────────────────

QString DroneControllerBackend::_buildUrl(const QString& path, const QVariantMap& params) const
{
    QUrl url;
    url.setScheme(QStringLiteral("http"));
    url.setHost(_ip);
    url.setPort(_port);
    url.setPath(path);

    QUrlQuery query;
    for (auto it = params.cbegin(); it != params.cend(); ++it) {
        query.addQueryItem(it.key(), it.value().toString());
    }
    url.setQuery(query);

    return url.toString();
}

void DroneControllerBackend::_sendAsync(const QString& path, const QVariantMap& params)
{
    QString url = _buildUrl(path, params);
    QString truncatedUrl = url;
    if (truncatedUrl.length() > 120) {
        truncatedUrl = truncatedUrl.left(117) + QStringLiteral("...");
    }

    _setStatus(QStringLiteral("#ffaa00"), QStringLiteral("发送中..."));
    _lastUrl = url;
    emit lastUrlChanged();

    _appendLog(QStringLiteral("→  GET %1").arg(truncatedUrl));

    QUrl qurl(url);
    QNetworkRequest request(qurl);
    request.setTransferTimeout(static_cast<int>(_timeout * 1000));

    _networkManager->get(request);
}

void DroneControllerBackend::_onRequestFinished(QNetworkReply* reply)
{
    reply->deleteLater();

    if (reply->error() == QNetworkReply::NoError) {
        int statusCode = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        QByteArray body = reply->readAll();
        QString msg = QStringLiteral("HTTP %1").arg(statusCode);
        if (!body.isEmpty()) {
            msg += QStringLiteral(" | %1").arg(QString::fromUtf8(body).trimmed());
        }
        _setStatus(QStringLiteral("#00e676"), QStringLiteral("成功"));
        _appendLog(QStringLiteral("←  OK  %1").arg(msg));
    } else {
        _setStatus(QStringLiteral("#ff2d78"), QStringLiteral("失败"));
        _appendLog(QStringLiteral("←  ERR %1").arg(reply->errorString()));
    }
}

// ── Public control slots ─────────────────────────────────────

void DroneControllerBackend::sendState(int newstate)
{
    QVariantMap params;
    params[QStringLiteral("newstate")] = QString::number(newstate);
    _sendAsync(QStringLiteral("/setstat"), params);
}

void DroneControllerBackend::sendPositionControl(double px, double py, double pz)
{
    QVariantMap params;
    params[QStringLiteral("mode")] = QStringLiteral("0");
    params[QStringLiteral("px")] = QString::number(px, 'f', 4);
    params[QStringLiteral("py")] = QString::number(py, 'f', 4);
    params[QStringLiteral("pz")] = QString::number(pz, 'f', 4);
    _sendAsync(QStringLiteral("/setgoal"), params);
}

void DroneControllerBackend::sendVelocityControl(double vx, double vy, double pz)
{
    QVariantMap params;
    params[QStringLiteral("mode")] = QStringLiteral("1");
    params[QStringLiteral("vx")] = QString::number(vx, 'f', 4);
    params[QStringLiteral("vy")] = QString::number(vy, 'f', 4);
    params[QStringLiteral("pz")] = QString::number(pz, 'f', 4);
    _sendAsync(QStringLiteral("/setgoal"), params);
}

void DroneControllerBackend::sendPID(double kp, double ki, double kd, double deadzone, double limit)
{
    QVariantMap params;
    params[QStringLiteral("p")]       = QString::number(kp, 'f', 7);
    params[QStringLiteral("i")]       = QString::number(ki, 'f', 7);
    params[QStringLiteral("d")]       = QString::number(kd, 'f', 7);
    params[QStringLiteral("deadzone")] = QString::number(deadzone, 'f', 7);
    params[QStringLiteral("limit")]   = QString::number(limit, 'f', 7);
    _sendAsync(QStringLiteral("/setpid"), params);
}

void DroneControllerBackend::sendThrow(int id)
{
    QVariantMap params;
    params[QStringLiteral("id")] = QString::number(id);
    _sendAsync(QStringLiteral("/throw"), params);
}

void DroneControllerBackend::setDroneIP(int droneId)
{
    QString ip;
    if (droneId == 1) {
        ip = QStringLiteral("192.168.0.101");
    } else if (droneId == 2) {
        ip = QStringLiteral("192.168.0.102");
    } else {
        return;
    }
    setIp(ip);
    _appendLog(QStringLiteral("🔀 切换到 %1号机 (%2)").arg(droneId).arg(ip));
}

// ── Logging helpers ──────────────────────────────────────────

void DroneControllerBackend::_appendLog(const QString& text)
{
    QString timestamp = QDateTime::currentDateTime().toString(QStringLiteral("HH:mm:ss"));
    _logText += QStringLiteral("[%1] %2\n").arg(timestamp, text);

    // Keep only last 500 lines
    QStringList lines = _logText.split(QLatin1Char('\n'), Qt::KeepEmptyParts);
    if (lines.size() > 501) {
        lines = lines.mid(lines.size() - 501);
        _logText = lines.join(QLatin1Char('\n'));
    }

    emit logTextChanged();
}

void DroneControllerBackend::_setStatus(const QString& color, const QString& text)
{
    _statusColor = color;
    _statusText = text;
    emit statusChanged();
}

// ── UDP Telemetry ────────────────────────────────────────────

void DroneControllerBackend::toggleTelemetry()
{
    if (_telemRunning) {
        _stopTelemetry();
    } else {
        _startTelemetry();
    }
}

void DroneControllerBackend::_startTelemetry()
{
    if (_telemSocket) {
        return;
    }

    _telemSocket = new QUdpSocket(this);
    if (!_telemSocket->bind(QHostAddress::AnyIPv4, static_cast<quint16>(_telemPort))) {
        _appendLog(QStringLiteral("⚠ 遥测端口绑定失败: %1").arg(_telemSocket->errorString()));
        delete _telemSocket;
        _telemSocket = nullptr;
        return;
    }

    _telemRunning = true;
    _telemPacketCount = 0;
    _telemStartTime = QDateTime::currentMSecsSinceEpoch();

    _telemTimer->start(100);

    _telemConnected = QStringLiteral("--");
    _telemArmed = QStringLiteral("--");
    _telemMode = QStringLiteral("--");
    _telemState = QStringLiteral("--");
    _telemPosX = QStringLiteral("--");
    _telemPosY = QStringLiteral("--");
    _telemPosZ = QStringLiteral("--");
    _telemVelX = QStringLiteral("--");
    _telemVelY = QStringLiteral("--");
    _telemVelZ = QStringLiteral("--");
    _telemYaw = QStringLiteral("--");
    _telemTs = QStringLiteral("--");

    emit telemRunningChanged();
    emit telemDataChanged();

    _telemStatText = QStringLiteral("监听中...");
    emit telemStatTextChanged();

    _appendLog(QStringLiteral("📡 遥测监听启动中 (UDP :%1)").arg(_telemPort));
}

void DroneControllerBackend::_stopTelemetry()
{
    _telemRunning = false;

    _telemTimer->stop();

    if (_telemSocket) {
        _telemSocket->close();
        _telemSocket->deleteLater();
        _telemSocket = nullptr;
    }

    emit telemRunningChanged();

    qint64 elapsed = (QDateTime::currentMSecsSinceEpoch() - _telemStartTime) / 1000;
    _telemStatText = QStringLiteral("已停止 | 收包: %1 | 运行: %2s")
                         .arg(_telemPacketCount)
                         .arg(elapsed);
    emit telemStatTextChanged();

    _appendLog(QStringLiteral("📡 遥测监听已停止"));
}

void DroneControllerBackend::_processTelemetryDatagrams()
{
    if (!_telemSocket || !_telemRunning) {
        return;
    }

    while (_telemSocket->hasPendingDatagrams()) {
        QByteArray datagram;
        datagram.resize(static_cast<int>(_telemSocket->pendingDatagramSize()));
        _telemSocket->readDatagram(datagram.data(), datagram.size());

        // Check magic bytes
        if (datagram.size() < kMagicLen) {
            continue;
        }
        if (QByteArrayView(datagram).first(kMagicLen) != QByteArrayView(kMagicBytes, kMagicLen)) {
            continue;
        }

        QByteArray jsonData = datagram.mid(kMagicLen);
        QJsonParseError parseError;
        QJsonDocument doc = QJsonDocument::fromJson(jsonData, &parseError);
        if (parseError.error != QJsonParseError::NoError) {
            continue;
        }

        QJsonObject obj = doc.object();
        _telemPacketCount++;

        // Parse telemetry fields
        int connected = obj.value(QStringLiteral("connected")).toInt(0);
        _telemConnected = connected ? QStringLiteral("● 已连接") : QStringLiteral("● 未连接");

        int armed = obj.value(QStringLiteral("armed")).toInt(0);
        _telemArmed = armed ? QStringLiteral("ARMED") : QStringLiteral("DISARMED");

        _telemMode = obj.value(QStringLiteral("mode")).toString(QStringLiteral("--"));
        _telemState = obj.value(QStringLiteral("state_name")).toString(QStringLiteral("--"));

        auto fmt3 = [](const QJsonObject& o, const QString& key) -> QString {
            return QString::number(o.value(key).toDouble(), 'f', 4);
        };
        auto fmt4 = [](const QJsonObject& o, const QString& key) -> QString {
            return QString::number(o.value(key).toDouble(), 'f', 3);
        };

        _telemPosX = fmt4(obj, QStringLiteral("pos_x"));
        _telemPosY = fmt4(obj, QStringLiteral("pos_y"));
        _telemPosZ = fmt4(obj, QStringLiteral("pos_z"));
        _telemVelX = fmt4(obj, QStringLiteral("vel_x"));
        _telemVelY = fmt4(obj, QStringLiteral("vel_y"));
        _telemVelZ = fmt4(obj, QStringLiteral("vel_z"));
        _telemYaw  = fmt3(obj, QStringLiteral("initial_yaw"));
        _telemTs   = fmt3(obj, QStringLiteral("ts"));

        // Update stats text
        qint64 elapsed = (QDateTime::currentMSecsSinceEpoch() - _telemStartTime) / 1000;
        if (elapsed <= 0) {
            elapsed = 1;
        }
        double pps = static_cast<double>(_telemPacketCount) / static_cast<double>(elapsed);
        _telemStatText = QStringLiteral("包: %1 | PPS: %2 | 运行: %3s")
                             .arg(_telemPacketCount)
                             .arg(pps, 0, 'f', 1)
                             .arg(elapsed);
        emit telemStatTextChanged();

        emit telemDataChanged();
    }
}
