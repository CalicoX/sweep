#include "updates.h"

#include <QFile>
#include <QFileInfo>
#include <memory>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QRegularExpression>
#include <QTemporaryDir>
#include <QTime>
#include <QTimer>
#include <algorithm>

namespace {
QVariantMap package(const QString &name, const QString &from, const QString &to) {
    return {{"name", name}, {"from", from}, {"to", to}};
}

// checkupdates returns 2 for an empty list. A failing mirror, a missing
// program or unexpected output must not turn into a green "up to date".
bool parseUpdates(const QString &id, int code, const QByteArray &output, QVariantList &items) {
    if (id == "system" && code == 2 && output.trimmed().isEmpty())
        return true;
    if (code != 0)
        return false;
    if (id == "mise") {
        const auto doc = QJsonDocument::fromJson(output);
        if (!doc.isObject())
            return false;
        const auto tools = doc.object();
        for (auto it = tools.begin(); it != tools.end(); ++it) {
            const auto tool = it.value().toObject();
            // A config request with no local install is not an upgrade.
            if (tool.value("current").isNull())
                continue;
            const auto current = tool.value("current").toString();
            const auto latest = tool.value("latest").toString();
            if (current.isEmpty() || latest.isEmpty() || it.key().isEmpty() || it.key().startsWith('-'))
                return false;
            items.append(package(it.key(), current, latest));
        }
        return true;
    }
    const auto lines = QString::fromUtf8(output).split('\n', Qt::SkipEmptyParts);
    static const QRegularExpression version(R"(^(\S+)\s+(\S+)\s+->\s+(\S+)$)");
    for (const auto &line : lines) {
        if (id == "flatpak") {
            const auto ref = line.section('\t', 0, 0).trimmed();
            if (ref.startsWith('-') || !ref.contains('/'))
                return false;
            items.append(package(ref, {}, line.section('\t', 1, 1).trimmed()));
        } else {
            const auto match = version.match(line.trimmed());
            if (!match.hasMatch())
                return false;
            items.append(package(match.captured(1), match.captured(2), match.captured(3)));
        }
    }
    return id == "flatpak" || !items.isEmpty();
}
} // namespace

SoftwareUpdates::SoftwareUpdates(const QString &home, const QString &bin)
    : m_home(home), m_bin(bin + "/") {
    m_sources.append(Source{"system", "idle", {}});
    for (const QString &tool : {QStringLiteral("mise"), QStringLiteral("flatpak")}) {
        if (QFileInfo(m_bin + tool).isExecutable())
            m_sources.append(Source{tool, "idle", {}, true});
    }
}

QVariantList SoftwareUpdates::sources() const {
    QVariantList list;
    for (const auto &source : m_sources) {
        list.append(QVariantMap{{"id", source.id}, {"state", source.state}, {"items", source.items},
                                {"authorized", source.authorized}, {"installed", source.installed}});
    }
    return list;
}

int SoftwareUpdates::pending() const {
    int total = 0;
    for (const auto &source : m_sources)
        total += source.items.size();
    return total;
}

bool SoftwareUpdates::checking() const {
    return std::any_of(m_sources.cbegin(), m_sources.cend(), [](const auto &s) { return s.state == "checking"; });
}

bool SoftwareUpdates::failed() const {
    return std::any_of(m_sources.cbegin(), m_sources.cend(), [](const auto &s) {
        return s.state == "error" || s.state == "failed" || s.state == "remaining";
    });
}

void SoftwareUpdates::run(const QString &program, const QStringList &arguments, int timeout,
                          std::function<void(int, const QByteArray &)> done) {
    auto *process = new QProcess(this);
    process->setWorkingDirectory(m_home);
    process->setStandardInputFile(QProcess::nullDevice());
    process->setStandardErrorFile(QProcess::nullDevice());
    if (!timeout)
        process->setStandardOutputFile(QProcess::nullDevice());
    auto env = QProcessEnvironment::systemEnvironment();
    if (program == "checkupdates") {
        // checkupdates may otherwise contend with the shell's own package
        // check. Reuse the isolated DB for subsequent refreshes in Sweep.
        if (!m_syncDb.isValid()) {
            process->deleteLater();
            done(-1, {});
            return;
        }
        env.insert("CHECKUPDATES_DB", m_syncDb.path());
    }
    env.insert("NO_COLOR", "1");
    env.insert("GIT_TERMINAL_PROMPT", "0");
    process->setProcessEnvironment(env);
    connect(process, &QProcess::errorOccurred, this, [process, done](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            process->deleteLater();
            done(-1, {});
        }
    });
    connect(process, &QProcess::finished, this, [process, done, timeout](int code, QProcess::ExitStatus status) {
        process->deleteLater();
        done(status == QProcess::NormalExit ? code : -1, timeout ? process->readAllStandardOutput() : QByteArray());
    });
    // Never interrupt an installation just because a download is slow.
    if (timeout)
        QTimer::singleShot(timeout, process, &QProcess::kill);
    process->start(m_bin + program, arguments);
}

void SoftwareUpdates::refresh() {
    if (checking() || upgrading())
        return;
    for (auto &source : m_sources) {
        source.installed = false;
        source.state = "checking";
        source.items.clear();
    }
    emit changed();
    for (int i = 0; i < m_sources.size(); ++i)
        check(i);
}

void SoftwareUpdates::check(int index) {
    const auto id = m_sources.at(index).id;
    auto result = [this, id, index](int code, const QByteArray &output) {
        auto &source = m_sources[index];
        QVariantList items;
        const bool ok = parseUpdates(id, code, output, items);
        source.items = ok ? items : QVariantList{};
        if (id != "system" || !ok || items.isEmpty() || !QFileInfo(m_bin + "omarchy").isExecutable()
            || !QFileInfo(m_bin + "systemd-run").isExecutable()) {
            finishCheck(index, ok);
            return;
        }
        run("omarchy-sudo-passwordless", {"--active"}, 5000, [this, index](int status, const QByteArray &) {
            m_sources[index].authorized = status == 0;
            finishCheck(index, true);
        });
    };
    if (id == "system") {
        m_sources[index].authorized = false;
        run("checkupdates", {"--nocolor"}, 60000, result);
    } else if (id == "mise") {
        run("mise", {"outdated", "--global", "--json"}, 60000, result);
    } else {
        run("flatpak", {"remote-ls", "--user", "--updates", "--columns=ref,version"}, 60000, result);
    }
}

void SoftwareUpdates::finishCheck(int index, bool ok) {
    auto &source = m_sources[index];
    if (!ok)
        source.state = "error";
    else if (source.items.isEmpty())
        source.state = "current";
    else
        source.state = source.installed ? "remaining" : "ready";
    if (!checking())
        m_checkedAt = QTime::currentTime().toString("HH:mm");
    emit changed();
}

void SoftwareUpdates::upgrade(const QString &id) {
    if (upgrading() || checking())
        return;
    for (int i = 0; i < m_sources.size(); ++i) {
        auto &source = m_sources[i];
        if (id != source.id || source.state != "ready" || source.items.isEmpty())
            continue;
        m_active = id;
        source.state = "installing";
        source.installed = false;
        emit changed();
        if (id != "system") {
            install(i);
            return;
        }
        if (!source.authorized) {
            install(i);
            return;
        }
        // If a previous grant expired, switch to interactive sudo.
        run("omarchy-sudo-passwordless", {"--active"}, 5000, [this, i](int status, const QByteArray &) {
            m_sources[i].authorized = status == 0;
            install(i);
        });
        return;
    }
}

void SoftwareUpdates::install(int index) {
    const auto &source = m_sources.at(index);
    auto finished = [this, index](int code, const QByteArray &) {
        m_active.clear();
        auto &source = m_sources[index];
        if (code) {
            source.state = "failed";
            emit changed();
            return;
        }
        source.installed = true;
        source.state = "checking";
        // Omarchy also updates mise. Refresh its card instead of leaving
        // potentially stale install buttons after a full system update.
        QList<int> checks{index};
        if (source.id == "system") {
            for (int i = 0; i < m_sources.size(); ++i) {
                if (m_sources.at(i).id == "mise") {
                    m_sources[i].state = "checking";
                    checks.append(i);
                }
            }
        }
        emit changed();
        for (int i : checks)
            check(i);
    };
    if (source.id == "system") {
        if (!source.authorized) {
            // A single-instance terminal can return before the command even
            // starts. Track the shell inside it in a private per-run directory.
            auto dir = std::make_shared<QTemporaryDir>();
            const QString path = dir->filePath("status");
            const QString script = QStringLiteral(R"sh(
                echo "$$" > "$1" || exit 1
                "$2" update -y
                echo "$?" >> "$1"
            )sh");
            if (!dir->isValid() || !QFileInfo(m_bin + "omarchy").isExecutable()
                || !QProcess::startDetached(m_bin + "xdg-terminal-exec",
                    {"--", "/bin/sh", "-c", script, "sweep-update", path, m_bin + "omarchy"}, m_home)) {
                finished(-1, {});
                return;
            }
            auto *poll = new QTimer(this);
            connect(poll, &QTimer::timeout, this, [poll, dir, path, finished, attempts = 0]() mutable {
                QFile status(path);
                if (status.open(QIODevice::ReadOnly)) {
                    const auto lines = status.readAll().split('\n');
                    if (lines.size() >= 3) {
                        poll->stop();
                        poll->deleteLater();
                        finished(lines[1] == "0" ? 0 : -1, {});
                        return;
                    }
                    if (lines.size() >= 2 && QFileInfo::exists("/proc/" + QString::fromLatin1(lines[0])))
                        return;
                }
                // Allow startup time, but never time out a running upgrade.
                if (++attempts >= 60) {
                    poll->stop();
                    poll->deleteLater();
                    finished(-1, {});
                }
            });
            poll->start(250);
            return;
        }
        // The user's service manager keeps the real update alive on window
        // loss. Omarchy owns the lock, snapshots, package work and migrations.
        run("systemd-run", {"--user", "--wait", "--collect", "--quiet", "--no-ask-password",
                           "--unit=sweep-omarchy-update", "--working-directory=" + m_home,
                           "--setenv=OMARCHY_UPDATE_UNATTENDED=1", "--setenv=OMARCHY_PATH=/usr/share/omarchy",
                           m_bin + "omarchy", "update", "-y"}, 0, finished);
    } else {
        QStringList args = source.id == "mise"
            ? QStringList{"upgrade", "--global", "--yes", "--no-prune", "--"}
            : QStringList{"update", "--user", "--noninteractive", "-y", "--"};
        for (const auto &item : source.items)
            args.append(item.toMap().value("name").toString());
        run(source.id, args, 0, finished);
    }
}
