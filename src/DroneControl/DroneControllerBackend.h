#pragma once

#include <QtCore/QObject>
#include <QtCore/QString>
#include <QtCore/QTimer>
#include <QtNetwork/QNetworkAccessManager>
#include <QtNetwork/QNetworkReply>
#include <QtNetwork/QUdpSocket>
#include <QtQmlIntegration/QtQmlIntegration>

class DroneControllerBackend : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(QString ip           READ ip           WRITE setIp           NOTIFY ipChanged)
    Q_PROPERTY(int     port         READ port         WRITE setPort         NOTIFY portChanged)
    Q_PROPERTY(double  timeout      READ timeout      WRITE setTimeout      NOTIFY timeoutChanged)
    Q_PROPERTY(QString statusText   READ statusText                         NOTIFY statusChanged)
    Q_PROPERTY(QString statusColor  READ statusColor                        NOTIFY statusChanged)
    Q_PROPERTY(QString lastUrl      READ lastUrl                            NOTIFY lastUrlChanged)
    Q_PROPERTY(QString logText      READ logText                            NOTIFY logTextChanged)

    Q_PROPERTY(bool    telemRunning   READ telemRunning                      NOTIFY telemRunningChanged)
    Q_PROPERTY(int     telemPort      READ telemPort      WRITE setTelemPort NOTIFY telemPortChanged)
    Q_PROPERTY(QString telemStatText  READ telemStatText                     NOTIFY telemStatTextChanged)
    Q_PROPERTY(QString telemConnected READ telemConnected                    NOTIFY telemDataChanged)
    Q_PROPERTY(QString telemArmed     READ telemArmed                        NOTIFY telemDataChanged)
    Q_PROPERTY(QString telemMode      READ telemMode                         NOTIFY telemDataChanged)
    Q_PROPERTY(QString telemState     READ telemState                        NOTIFY telemDataChanged)
    Q_PROPERTY(QString telemPosX      READ telemPosX                         NOTIFY telemDataChanged)
    Q_PROPERTY(QString telemPosY      READ telemPosY                         NOTIFY telemDataChanged)
    Q_PROPERTY(QString telemPosZ      READ telemPosZ                         NOTIFY telemDataChanged)
    Q_PROPERTY(QString telemVelX      READ telemVelX                         NOTIFY telemDataChanged)
    Q_PROPERTY(QString telemVelY      READ telemVelY                         NOTIFY telemDataChanged)
    Q_PROPERTY(QString telemVelZ      READ telemVelZ                         NOTIFY telemDataChanged)
    Q_PROPERTY(QString telemYaw       READ telemYaw                          NOTIFY telemDataChanged)
    Q_PROPERTY(QString telemTs        READ telemTs                           NOTIFY telemDataChanged)

public:
    explicit DroneControllerBackend(QObject* parent = nullptr);
    ~DroneControllerBackend() override;

    // Connection properties
    QString ip() const { return _ip; }
    int     port() const { return _port; }
    double  timeout() const { return _timeout; }
    QString statusText() const { return _statusText; }
    QString statusColor() const { return _statusColor; }
    QString lastUrl() const { return _lastUrl; }
    QString logText() const { return _logText; }

    void setIp(const QString& ip);
    void setPort(int port);
    void setTimeout(double timeout);

    // Telemetry properties
    bool    telemRunning() const { return _telemRunning; }
    int     telemPort() const { return _telemPort; }
    QString telemStatText() const { return _telemStatText; }
    QString telemConnected() const { return _telemConnected; }
    QString telemArmed() const { return _telemArmed; }
    QString telemMode() const { return _telemMode; }
    QString telemState() const { return _telemState; }
    QString telemPosX() const { return _telemPosX; }
    QString telemPosY() const { return _telemPosY; }
    QString telemPosZ() const { return _telemPosZ; }
    QString telemVelX() const { return _telemVelX; }
    QString telemVelY() const { return _telemVelY; }
    QString telemVelZ() const { return _telemVelZ; }
    QString telemYaw() const { return _telemYaw; }
    QString telemTs() const { return _telemTs; }

    void setTelemPort(int port);

    // HTTP control actions
    Q_INVOKABLE void sendState(int newstate);
    Q_INVOKABLE void sendPositionControl(double px, double py, double pz);
    Q_INVOKABLE void sendVelocityControl(double vx, double vy, double pz);
    Q_INVOKABLE void sendPID(double kp, double ki, double kd, double deadzone, double limit);
    Q_INVOKABLE void sendThrow(int id);
    Q_INVOKABLE void setDroneIP(int droneId);

    // Telemetry control
    Q_INVOKABLE void toggleTelemetry();

signals:
    void ipChanged();
    void portChanged();
    void timeoutChanged();
    void statusChanged();
    void lastUrlChanged();
    void logTextChanged();
    void telemRunningChanged();
    void telemPortChanged();
    void telemStatTextChanged();
    void telemDataChanged();

private slots:
    void _onRequestFinished(QNetworkReply* reply);

private:
    void _sendAsync(const QString& path, const QVariantMap& params);
    QString _buildUrl(const QString& path, const QVariantMap& params) const;
    void _appendLog(const QString& text);
    void _setStatus(const QString& color, const QString& text);

    void _startTelemetry();
    void _stopTelemetry();
    void _processTelemetryDatagrams();

    QNetworkAccessManager* _networkManager = nullptr;

    // Connection state
    QString _ip = QStringLiteral("192.168.0.101");
    int     _port = 8880;
    double  _timeout = 3.0;
    QString _statusText;
    QString _statusColor = QStringLiteral("#00ffc8");
    QString _lastUrl;
    QString _logText;

    // Telemetry state
    bool       _telemRunning = false;
    int        _telemPort = 18881;
    QString    _telemStatText;
    QUdpSocket* _telemSocket = nullptr;
    int         _telemPacketCount = 0;
    qint64      _telemStartTime = 0;

    // Latest telemetry data
    QString _telemConnected;
    QString _telemArmed;
    QString _telemMode;
    QString _telemState;
    QString _telemPosX;
    QString _telemPosY;
    QString _telemPosZ;
    QString _telemVelX;
    QString _telemVelY;
    QString _telemVelZ;
    QString _telemYaw;
    QString _telemTs;

    QTimer* _telemTimer = nullptr;

    static constexpr const char* kMagicBytes = "TEL\x00";
    static constexpr int kMagicLen = 4;
};
