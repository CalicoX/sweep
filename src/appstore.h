#pragma once

#include <QMap>
#include <QObject>
#include <QVariantList>
#include <functional>

class AppStore : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool loading READ loading NOTIFY catalogChanged)
    Q_PROPERTY(QVariantMap categoryCounts READ categoryCounts NOTIFY catalogChanged)
    Q_PROPERTY(int count READ count NOTIFY catalogChanged)
    Q_PROPERTY(QString installing READ installing NOTIFY installingChanged)
public:
    explicit AppStore(const QString &bin = "/usr/bin") : m_bin(bin) {}
    bool loading() const { return m_loading; }
    int count() const { return m_packages.size(); }
    QString installing() const { return m_installing; }
    static QString chineseDescription(const QString &name, const QString &description);
    QVariantMap categoryCounts() const;
    Q_INVOKABLE QStringList categoryItems(const QString &id) const { return m_categories.value(id); }
    Q_INVOKABLE void refresh();
    Q_INVOKABLE QStringList search(const QString &query, const QStringList &picks) const;
    Q_INVOKABLE QVariantMap details(const QString &name) const;
    void install(const QString &name);

signals:
    void catalogChanged();
    void installingChanged();
    void finished(const QString &message, bool error);

private:
    struct Package {
        QString repo, version, description, zh;
        bool installed;
    };
    void run(const QString &program, const QStringList &args, bool privileged,
             std::function<void(int, const QByteArray &)> done);
    QString m_bin;
    QMap<QString, Package> m_packages;
    QMap<QString, QStringList> m_categories;
    QString m_installing;
    bool m_loading = false;
};
