#include "resident.h"
#include "backend.h"
#include <QFile>
#include <QJsonDocument>
#include <QLocalSocket>
#include <QQuickWindow>
#include <QCoreApplication>
#include <QThread>

int Resident::start(const QByteArray &command) {
    lock.setStaleLockTime(0);
    if (!lock.tryLock()) {
        QLocalSocket client;
        for (int n = 0; n < 30; ++n) {
            client.connectToServer(path);
            if (client.waitForConnected(100)) {
                client.write(command + "\n");
                client.flush();
                if (!client.bytesAvailable() && !client.waitForReadyRead(4000)) return 1;
                return client.readLine() == "ok\n" ? 0 : 2;
            }
            client.abort();
            QThread::msleep(40);
        }
        return 1;
    }
    if (command == "quit") return 0;
    QLocalServer::removeServer(path);
    server.setSocketOptions(QLocalServer::UserAccessOption);
    return server.listen(path) ? -1 : 1;
}

void Resident::sample() {
    if (pending) return;
    if (sampler.state() == QProcess::NotRunning) {
        QFile script(":/collect.py");
        if (!script.open(QIODevice::ReadOnly)) return;
        sampler.start("/usr/bin/python3", {"-I", "-u", "-c", QString::fromUtf8(script.readAll())});
    }
    pending = true;
    sampler.write("\n");
}

void Resident::attach(Backend *backend, QQuickWindow *window) {
    connect(&server, &QLocalServer::newConnection, this, [this, backend, window] {
        while (auto *peer = server.nextPendingConnection()) {
            peer->setReadBufferSize(128);
            connect(peer, &QLocalSocket::disconnected, this, [this, peer] {
                watchers.remove(peer);
                peer->deleteLater();
            });
            connect(peer, &QLocalSocket::readyRead, this, [this, peer, backend, window] {
                if (!peer->canReadLine()) return;
                const auto command = peer->readLine().trimmed();
                if (command == "watch") {
                    watchers.insert(peer);
                    sample();
                    timer.start();
                    return;
                }
                bool ok = true;
                if (command == "quit") {
                    ok = !backend->runningCommand() && !backend->cleaning();
                    if (ok) QTimer::singleShot(60, qApp, [] { QCoreApplication::exit(0); });
                } else if (command == "performance" || command == "show") {
                    QMetaObject::invokeMethod(window, "activateManager", Q_ARG(QVariant, QVariant(command == "performance")));
                } else if (command != "background") ok = false;
                peer->write(ok ? "ok\n" : "busy\n");
                peer->disconnectFromServer();
            });
        }
    });
    connect(&sampler, &QProcess::readyReadStandardOutput, this, [this, backend] {
        while (sampler.canReadLine()) {
            pending = false;
            const auto line = sampler.readLine();
            auto sample = QJsonDocument::fromJson(line).object();
            if (sample.isEmpty()) continue;
            backend->setProperty("performance", sample);
            sample.insert("language", backend->uiLanguage());
            const auto payload = QJsonDocument(sample).toJson(QJsonDocument::Compact) + '\n';
            for (auto *peer : watchers)
                if (peer->bytesToWrite() < 65536) peer->write(payload);
        }
    });
    connect(&sampler, &QProcess::errorOccurred, this, [this] { pending = false; });
    connect(&sampler, &QProcess::finished, this, [this] { pending = false; });
    timer.setInterval(2000);
    connect(&timer, &QTimer::timeout, this, [this, window] {
        const bool page = window->property("monitorPage").toString() == "performance";
        if (watchers.isEmpty() && !page) {
            if (sampler.state() == QProcess::Running) sampler.terminate();
            timer.stop();
            return;
        }
        if (timer.interval() != (page ? 1000 : 2000)) timer.setInterval(page ? 1000 : 2000);
        sample();
    });
    connect(backend, &Backend::performanceRequested, this, [this] { timer.start(); sample(); });
    if (window->property("monitorPage").toString() == "performance") { timer.start(); sample(); }
}

Resident::~Resident() {
    if (sampler.state() != QProcess::NotRunning) {
        sampler.kill();
        sampler.waitForFinished(1000);
    }
}
