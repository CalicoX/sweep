#include "appstore.h"
#include "packagecategory.h"
#include <QtConcurrentRun>
#include <QFutureWatcher>

#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QCryptographicHash>
#include <QProcess>
#include <QRegularExpression>
#include <QTimer>

void AppStore::run(const QString &program, const QStringList &args, bool privileged,
                   std::function<void(int, const QByteArray &)> done) {
    auto *process = new QProcess(this);
    auto env = QProcessEnvironment::systemEnvironment();
    env.insert("LC_ALL", "C");
    process->setProcessEnvironment(env);
    process->setStandardInputFile(QProcess::nullDevice());
    if (privileged)
        process->setStandardOutputFile(QProcess::nullDevice());
    else
        QTimer::singleShot(20000, process, &QProcess::kill);
    connect(process, &QProcess::errorOccurred, this, [process, done](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            process->deleteLater();
            done(-1, {});
        }
    });
    connect(process, &QProcess::finished, this, [process, done, privileged](int code, QProcess::ExitStatus status) {
        process->deleteLater();
        done(status == QProcess::NormalExit ? code : -1,
             privileged ? process->readAllStandardError() : process->readAllStandardOutput());
    });
    process->start(m_bin + "/" + program, args);
}

QString AppStore::chineseDescription(const QString &name, const QString &description) {
    static const auto translations = [] {
        QFile data(":/package-zh.json");
        if (!data.open(QIODevice::ReadOnly)) return QJsonObject{};
        return QJsonDocument::fromJson(data.readAll()).object();
    }();
    const auto entry = translations.value(name).toString();
    if (entry.isEmpty()) return {};
    // Never reuse a translation if the repository changed the description.
    const auto digest = QCryptographicHash::hash(description.toUtf8(), QCryptographicHash::Sha256).toHex().left(16);
    return entry.startsWith(QString::fromLatin1(digest)) ? entry.mid(16) : QString();
}

void AppStore::refresh() {
    if (m_loading || !m_installing.isEmpty())
        return;
    m_loading = true;
    emit catalogChanged();
    // Read the local sync databases. Never refresh them in isolation with -Sy.
    run("pacman", {"-Ss", "--color", "never"}, false, [this](int code, const QByteArray &output) {
        struct Catalog {
            QMap<QString, Package> packages;
            QMap<QString, QStringList> categories;
        };
        auto *watcher = new QFutureWatcher<Catalog>(this);
        connect(watcher, &QFutureWatcher<Catalog>::finished, this, [this, watcher] {
            const auto catalog = watcher->result();
            watcher->deleteLater();
            m_packages = catalog.packages;
            m_categories = catalog.categories;
            m_loading = false;
            emit catalogChanged();
        });
        watcher->setFuture(QtConcurrent::run([code, output] {
            Catalog catalog;
            if (code != 0) return catalog;
            QMap<QString, QString> categories;
            static const QRegularExpression header(
                R"(^(core|extra)/([a-z0-9@_+][a-z0-9@._+\-]*) (\S+)(?: |$))");
            const auto lines = QString::fromUtf8(output).split('\n');
            for (int i = 0; i+1 < lines.size(); ++i) {
                if (lines[i].startsWith(' ') || !lines[i+1].startsWith(' '))
                    continue;
                const auto match = header.match(lines[i]);
                if (!match.hasMatch())
                    continue;
                const auto name = match.captured(2);
                const auto group = lines[i].section('(', 1).section(')', 0, 0);
                categories.insert(name, packageCategory(name, group, lines[i+1]));
                const auto description = lines[i+1].trimmed();
                catalog.packages.insert(name, {match.captured(1), match.captured(3),
                    description, chineseDescription(name, description), lines[i].contains("[installed")});
            }
            for (auto it = categories.cbegin(); it != categories.cend(); ++it)
                catalog.categories[it.value()].append(it.key());
            return catalog;
        }));
    });
}

QVariantMap AppStore::categoryCounts() const {
    QVariantMap counts;
    for (auto it = m_categories.cbegin(); it != m_categories.cend(); ++it)
        counts.insert(it.key(), it.value().size());
    return counts;
}

QStringList AppStore::search(const QString &query, const QStringList &picks) const {
    const QString term = query.trimmed().toLower();
    QStringList names;
    if (term.isEmpty()) {
        if (picks.isEmpty())
            return m_packages.keys();
        for (const auto &name : picks)
            if (m_packages.contains(name))
                names.append(name);
    } else {
        QStringList partial, descriptions;
        for (auto it = m_packages.cbegin(); it != m_packages.cend(); ++it) {
            if (it.key().startsWith(term))
                names.append(it.key());
            else if (it.key().contains(term))
                partial.append(it.key());
            else if (it->description.contains(term, Qt::CaseInsensitive) || it->zh.contains(term, Qt::CaseInsensitive))
                descriptions.append(it.key());
        }
        names += partial;
        names += descriptions;
    }
    return names;
}

QVariantMap AppStore::details(const QString &name) const {
    const auto pkg = m_packages.constFind(name);
    if (pkg == m_packages.cend())
        return {};
    return {{"name", name}, {"version", pkg->version}, {"repo", pkg->repo},
            {"description", pkg->description}, {"zh",pkg->zh}, {"installed", pkg->installed}};

}

void AppStore::install(const QString &name) {
    const auto it = m_packages.constFind(name);
    if (m_loading || !m_installing.isEmpty() || it == m_packages.cend() || it->installed)
        return;
    const QString target = it->repo + "/" + it.key();
    m_installing = name;
    emit installingChanged();
    // Only a validated repository identifier can reach pacman, never search text.
    run("pkexec", {"--disable-internal-agent", m_bin + "/pacman", "-S", "--needed", "--noconfirm", target},
        true, [this, name](int code, const QByteArray &errors) {
        m_installing.clear();
        emit installingChanged();
        if (code == 0) {
            m_packages[name].installed = true;
            emit catalogChanged();
            emit finished(tr("Installed %1").arg(name), false);
            refresh();
        } else if (code == 126) {
            emit finished(tr("Installation cancelled"), true);
        } else if (code == 127 || code == -1) {
            emit finished(tr("Could not start installation. Check system authorization."), true);
        } else {
            const auto reason = QString::fromUtf8(errors).trimmed().section('\n', -1).left(180);
            emit finished(tr("Could not install %1").arg(name) + (reason.isEmpty() ? "" : " · " + reason), true);
        }
    });
}
