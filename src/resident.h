#pragma once
#include <QSet>
#include <QLocalServer>
#include <QProcess>
#include <QTimer>
#include <QLockFile>
#include <QStandardPaths>

class Backend;
class QQuickWindow;

class Resident : public QObject {
    const QString path = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation) + "/sweep-manager.sock";
    QLockFile lock{path + ".lock"};
    QLocalServer server;
    QProcess sampler;
    QTimer timer;
    bool pending = false;
    QSet<QLocalSocket *> watchers;
    void sample();
public:
    int start(const QByteArray &command);
    void attach(Backend *backend, QQuickWindow *window);
    ~Resident() override;
};
