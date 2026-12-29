#pragma once

#include <QObject>
#include <QTemporaryDir>
#include <QVariantList>
#include <functional>

// All installation commands are chosen here. QML can request a known source
// but cannot supply command lines, executable paths or package arguments.
class SoftwareUpdates : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList sources READ sources NOTIFY changed)
    Q_PROPERTY(int pending READ pending NOTIFY changed)
    Q_PROPERTY(bool checking READ checking NOTIFY changed)
    Q_PROPERTY(bool upgrading READ upgrading NOTIFY changed)
    Q_PROPERTY(bool failed READ failed NOTIFY changed)
    Q_PROPERTY(QString checkedAt READ checkedAt NOTIFY changed)

public:
    explicit SoftwareUpdates(const QString &home, const QString &bin = "/usr/bin");

    QVariantList sources() const;
    int pending() const;
    bool checking() const;
    bool upgrading() const { return !m_active.isEmpty(); }
    bool failed() const;
    QString checkedAt() const { return m_checkedAt; }

    void refresh();
    void upgrade(const QString &id);

signals:
    void changed();

private:
    struct Source {
        QString id;
        QString state = "idle";
        QVariantList items;
        bool authorized = false;
        bool installed = false;
    };
    void check(int index);
    void finishCheck(int index, bool ok);
    void install(int index);
    void run(const QString &program, const QStringList &arguments, int timeout,
             std::function<void(int, const QByteArray &)> done);

    QString m_home;
    QString m_bin;
    QTemporaryDir m_syncDb{"/tmp/sweep-check-XXXXXX"};
    QString m_active;
    QString m_checkedAt;
    QList<Source> m_sources;
};
