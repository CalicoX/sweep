#include "backend.h"

#include <QClipboard>
#include <QCryptographicHash>
#include <QDesktopServices>
#include <QSaveFile>
#include <QDir>
#include <QDirIterator>
#include <QEventLoopLocker>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QMetaObject>
#include <QProcess>
#include <QRegularExpression>
#include <QSet>
#include <QStorageInfo>
#include <QUrl>
#include <algorithm>
#include <cmath>
#include <csignal>
#include <functional>
#include <memory>
#include <thread>

namespace {

qint64 dirSizeBytes(const QString &path) {
    QFileInfo info(path);
    if (!info.exists())
        return 0;
    if (info.isFile())
        return info.size();
    qint64 total = 0;
    QDirIterator it(path, QDir::Files | QDir::Hidden | QDir::NoSymLinks, QDirIterator::Subdirectories);
    while (it.hasNext()) {
        it.next();
        total += it.fileInfo().size();
    }
    return total;
}

bool clearDirectoryContents(const QString &path) {
    QDir dir(path);
    if (!dir.exists())
        return true;
    bool ok = true;
    const QFileInfoList entries = dir.entryInfoList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden | QDir::System);
    for (const QFileInfo &entry : entries) {
        if (entry.isDir() && !entry.isSymLink()) {
            QDir sub(entry.absoluteFilePath());
            if (!sub.removeRecursively())
                ok = false;
        } else {
            if (!QFile::remove(entry.absoluteFilePath()))
                ok = false;
        }
    }
    return ok;
}

struct CleanupSpec {
    QString id;
    QString name;
    QString description;
    QStringList relPaths;
    bool defaultSelected;
    bool systemOnly;
    QString commandHint;
};

QList<CleanupSpec> cleanupSpecs() {
    return {
        {"yay", "AUR build cache (yay)", "~/.cache/yay", {".cache/yay"}, true, false, "yay -Sc"},
        {"uv", "Python cache (uv)", "~/.cache/uv", {".cache/uv"}, true, false, "uv cache prune"},
        {"thumbnails", "Thumbnails", "~/.cache/thumbnails", {".cache/thumbnails"}, true, false, ""},
        {"browsers", "Browser caches", "~/.cache/google-chrome, chromium", {".cache/google-chrome", ".cache/chromium"}, false, false, ""},
        {"mise", "Runtime cache (mise)", "~/.cache/mise", {".cache/mise"}, false, false, ""},
        {"dev_tools", "Dev & app caches", "electron, puppeteer, copilot, updaters",
         {".cache/electron", ".cache/puppeteer", ".cache/copilot", ".cache/@zcodedesktop-updater", ".cache/codex-runtimes"},
         false, false, ""},
        {"omarchy", "Omarchy cache", "~/.cache/omarchy", {".cache/omarchy"}, false, false, ""},
        {"pacman", "Package cache (pacman)", "/var/cache/pacman/pkg", {}, false, true, "sudo paccache -rk2"},
        {"journal", "System logs (journald)", "Archived systemd journal logs", {}, false, true, "sudo journalctl --vacuum-time=14d"}
    };
}

} // namespace

Backend::Backend(const QString &homeOverride, QObject *parent)
    : QObject(parent), m_homeDir(homeOverride.isEmpty() ? QDir::homePath() : homeOverride) {
    m_statusTimer.setSingleShot(true);
    m_statusTimer.setInterval(4500);
    connect(&m_statusTimer, &QTimer::timeout, this, &Backend::clearStatus);

    if (homeOverride.isEmpty())
        refreshHealth();
}

void Backend::setStatus(const QString &text, bool isError) {
    m_statusText = text;
    m_statusIsError = isError;
    emit statusChanged();
    if (!text.isEmpty())
        m_statusTimer.start();
}

void Backend::clearStatus() {
    if (m_statusText.isEmpty())
        return;
    m_statusText.clear();
    m_statusIsError = false;
    emit statusChanged();
}

void Backend::setLargeFilesThresholdMb(qint64 mb) {
    const qint64 clamped = qBound<qint64>(10LL, mb, 1024LL);
    if (clamped == m_largeFilesThresholdMb)
        return;
    m_largeFilesThresholdMb = clamped;
    emit filesChanged();
}

QString Backend::formatBytes(qint64 bytes) {
    if (bytes <= 0)
        return "0 B";
    static const char *units[] = {"B", "KB", "MB", "GB", "TB"};
    double value = static_cast<double>(bytes);
    int idx = 0;
    while (value >= 1024.0 && idx < 4) {
        value /= 1024.0;
        ++idx;
    }
    const int decimals = idx == 0 ? 0 : (value >= 100.0 ? 0 : 1);
    return QString("%1 %2").arg(value, 0, 'f', decimals).arg(units[idx]);
}

QVariantMap Backend::parseMemInfo(const QString &text) {
    static const QRegularExpression re(R"(^([A-Za-z0-9_()]+):\s+(\d+)\s*kB)", QRegularExpression::MultilineOption);
    QHash<QString, qint64> kv;
    for (auto it = re.globalMatch(text); it.hasNext();) {
        const auto m = it.next();
        kv[m.captured(1)] = m.captured(2).toLongLong() * 1024LL;
    }
    const qint64 total = kv.value("MemTotal");
    const qint64 avail = kv.contains("MemAvailable") ? kv.value("MemAvailable") : kv.value("MemFree");
    const qint64 used = qMax<qint64>(0, total - avail);
    const qint64 swapTotal = kv.value("SwapTotal");
    const qint64 swapFree = kv.value("SwapFree");
    const qint64 swapUsed = qMax<qint64>(0, swapTotal - swapFree);
    const double pct = total > 0 ? (static_cast<double>(used) * 100.0 / static_cast<double>(total)) : 0.0;
    return {
        {"totalBytes", total},
        {"usedBytes", used},
        {"availableBytes", avail},
        {"usedPercent", pct},
        {"swapTotalBytes", swapTotal},
        {"swapUsedBytes", swapUsed}
    };
}

QVariantList Backend::parseTopProcesses(const QString &psOutput, int limit) {
    QVariantList result;
    const QStringList lines = psOutput.split('\n', Qt::SkipEmptyParts);
    for (const QString &raw : lines) {
        const QString line = raw.trimmed();
        if (line.isEmpty() || line.startsWith("PID"))
            continue;
        const QStringList cols = line.split(QRegularExpression("\\s+"));
        if (cols.size() < 5)
            continue;
        bool okPid = false;
        bool okRss = false;
        const int pid = cols.at(0).toInt(&okPid);
        const qint64 rssBytes = cols.at(2).toLongLong(&okRss) * 1024LL;
        if (!okPid || !okRss)
            continue;
        const QString name = cols.mid(4).join(' ');
        result.append(QVariantMap{
            {"pid", pid},
            {"user", cols.at(1)},
            {"rssBytes", rssBytes},
            {"rssText", formatBytes(rssBytes)},
            {"cpu", cols.at(3).toDouble()},
            {"name", name}
        });
        if (result.size() >= limit)
            break;
    }
    return result;
}

QStringList Backend::parseFailedUnits(const QString &output) {
    QStringList units;
    for (const QString &raw : output.split('\n', Qt::SkipEmptyParts)) {
        QString line = raw.trimmed();
        if (line.startsWith(QChar(0x25CF)))
            line = line.mid(1).trimmed();
        const QString name = line.section(QRegularExpression("\\s+"), 0, 0);
        if (name.contains('.') && !units.contains(name))
            units.append(name);
    }
    return units;
}

qint64 Backend::parseJournalUsageBytes(const QString &output) {
    static const QRegularExpression re(R"((\d+(?:\.\d+)?)\s*([KMGT]?))", QRegularExpression::CaseInsensitiveOption);
    const auto m = re.match(output);
    if (!m.hasMatch())
        return 0;
    double value = m.captured(1).toDouble();
    const QString unit = m.captured(2).toUpper();
    if (unit == "K") value *= 1024.0;
    else if (unit == "M") value *= 1024.0 * 1024.0;
    else if (unit == "G") value *= 1024.0 * 1024.0 * 1024.0;
    else if (unit == "T") value *= 1024.0 * 1024.0 * 1024.0 * 1024.0;
    return static_cast<qint64>(std::llround(value));
}

bool Backend::isSafeUserCachePath(const QString &path, const QString &homeDir) {
    const QString cleanHome = QDir::cleanPath(QFileInfo(homeDir).absoluteFilePath());
    const QString cleanCache = cleanHome + "/.cache/";
    const QString cleanTarget = QDir::cleanPath(QFileInfo(path).absoluteFilePath());
    if (!cleanTarget.startsWith(cleanCache))
        return false;
    return cleanTarget.size() > cleanCache.size();
}

int Backend::computeHealthScore(double memUsedPct, double diskUsedPct, qint64 reclaimableBytes, int failedCount) {
    int score = 100;
    if (memUsedPct > 85.0) score -= 18;
    else if (memUsedPct > 70.0) score -= 8;

    if (diskUsedPct > 90.0) score -= 25;
    else if (diskUsedPct > 80.0) score -= 12;

    const double reclaimGb = static_cast<double>(reclaimableBytes) / (1024.0 * 1024.0 * 1024.0);
    if (reclaimGb > 20.0) score -= 20;
    else if (reclaimGb > 10.0) score -= 12;
    else if (reclaimGb > 4.0) score -= 6;

    score -= qMin(20, failedCount * 10);
    return qBound(10, score, 100);
}

void Backend::recomputeTotals() {
    qint64 total = 0;
    qint64 selected = 0;
    for (const QVariant &v : m_cleanupItems) {
        const QVariantMap item = v.toMap();
        const qint64 sz = item.value("sizeBytes").toLongLong();
        total += sz;
        if (item.value("selected").toBool() && !item.value("systemOnly").toBool())
            selected += sz;
    }
    m_totalReclaimableBytes = total;
    m_selectedReclaimableBytes = selected;
    m_healthScore = computeHealthScore(m_memoryUsedPercent, m_diskUsedPercent, m_totalReclaimableBytes, m_failedUnits.size());
    emit cleanupChanged();
    emit healthChanged();
}

void Backend::runShellAsync(const QString &script, std::function<void(int, const QString &)> onDone) {
    auto *proc = new QProcess(this);
    auto *timeout = new QTimer(proc);
    timeout->setSingleShot(true);
    timeout->setInterval(12000);
    connect(timeout, &QTimer::timeout, proc, [proc] {
        if (proc->state() != QProcess::NotRunning)
            proc->kill();
    });
    connect(proc, &QProcess::finished, this, [proc, timeout, onDone](int code, QProcess::ExitStatus status) {
        timeout->stop();
        const QString out = QString::fromUtf8(proc->readAllStandardOutput());
        if (onDone)
            onDone(status == QProcess::NormalExit ? code : -1, out);
        proc->deleteLater();
    });
    proc->start("/bin/sh", {"-c", script});
    timeout->start();
}

void Backend::startScan() {
    if (m_scanning || m_cleaning)
        return;
    m_scanning = true;
    emit stateChanged();
    setStatus(tr("Scanning caches and system health..."));

    refreshHealth();

    const QString home = m_homeDir;
    const QList<CleanupSpec> specs = cleanupSpecs();
    auto locker = std::make_shared<QEventLoopLocker>();

    std::thread([this, home, specs, locker]() {
        QVariantList found;
        for (const CleanupSpec &spec : specs) {
            qint64 bytes = 0;
            QStringList resolvedPaths;

            if (!spec.systemOnly) {
                for (const QString &rel : spec.relPaths) {
                    const QString full = home + "/" + rel;
                    if (QFileInfo::exists(full)) {
                        resolvedPaths.append(full);
                        bytes += dirSizeBytes(full);
                    }
                }
            } else if (spec.id == "pacman") {
                bytes = dirSizeBytes("/var/cache/pacman/pkg");
                resolvedPaths.append("/var/cache/pacman/pkg");
            } else if (spec.id == "journal") {
                QProcess p;
                p.start("journalctl", {"--disk-usage"});
                if (p.waitForFinished(4000))
                    bytes = parseJournalUsageBytes(QString::fromUtf8(p.readAllStandardOutput()));
            }

            if (bytes > 0) {
                found.append(QVariantMap{
                    {"id", spec.id},
                    {"name", spec.name},
                    {"description", spec.description},
                    {"paths", resolvedPaths},
                    {"sizeBytes", bytes},
                    {"sizeText", formatBytes(bytes)},
                    {"selected", spec.defaultSelected && !spec.systemOnly},
                    {"systemOnly", spec.systemOnly},
                    {"commandHint", spec.commandHint}
                });
            }
        }

        int orphans = 0;
        {
            QProcess p;
            p.start("pacman", {"-Qtdq"});
            if (p.waitForFinished(4000) && p.exitCode() == 0) {
                const QString out = QString::fromUtf8(p.readAllStandardOutput()).trimmed();
                if (!out.isEmpty())
                    orphans = out.split('\n', Qt::SkipEmptyParts).size();
            }
        }

        std::sort(found.begin(), found.end(), [](const QVariant &a, const QVariant &b) {
            return a.toMap().value("sizeBytes").toLongLong() > b.toMap().value("sizeBytes").toLongLong();
        });

        QMetaObject::invokeMethod(this, [this, found, orphans]() {
            m_cleanupItems = found;
            m_orphanCount = orphans;
            m_scanning = false;
            m_hasScanned = true;
            recomputeTotals();
            emit stateChanged();
            setStatus(tr("Scan complete: %1 found").arg(formatBytes(m_totalReclaimableBytes)));
        }, Qt::QueuedConnection);
    }).detach();
}

void Backend::toggleCleanupItem(const QString &id, bool selected) {
    for (int i = 0; i < m_cleanupItems.size(); ++i) {
        QVariantMap item = m_cleanupItems.at(i).toMap();
        if (item.value("id").toString() == id) {
            if (item.value("systemOnly").toBool())
                return;
            item["selected"] = selected;
            m_cleanupItems[i] = item;
            break;
        }
    }
    recomputeTotals();
}

void Backend::selectAllUserCleanup(bool selected) {
    for (int i = 0; i < m_cleanupItems.size(); ++i) {
        QVariantMap item = m_cleanupItems.at(i).toMap();
        if (!item.value("systemOnly").toBool()) {
            item["selected"] = selected;
            m_cleanupItems[i] = item;
        }
    }
    recomputeTotals();
}

void Backend::cleanSelected() {
    if (m_cleaning || m_scanning)
        return;

    QStringList targetPaths;
    QSet<QString> cleanedIds;
    qint64 plannedBytes = 0;
    for (const QVariant &v : m_cleanupItems) {
        const QVariantMap item = v.toMap();
        if (!item.value("selected").toBool() || item.value("systemOnly").toBool())
            continue;
        cleanedIds.insert(item.value("id").toString());
        plannedBytes += item.value("sizeBytes").toLongLong();
        for (const QString &p : item.value("paths").toStringList()) {
            if (isSafeUserCachePath(p, m_homeDir))
                targetPaths.append(p);
        }
    }

    if (targetPaths.isEmpty()) {
        setStatus(tr("No user cache items selected"), true);
        return;
    }

    m_cleaning = true;
    emit stateChanged();
    setStatus(tr("Cleaning selected caches..."));

    const QString home = m_homeDir;
    auto locker = std::make_shared<QEventLoopLocker>();

    std::thread([this, targetPaths, cleanedIds, plannedBytes, home, locker]() {
        bool allOk = true;
        for (const QString &p : targetPaths) {
            if (!isSafeUserCachePath(p, home))
                continue;
            if (!clearDirectoryContents(p))
                allOk = false;
        }

        QMetaObject::invokeMethod(this, [this, cleanedIds, plannedBytes, allOk]() {
            QVariantList remaining;
            for (const QVariant &v : m_cleanupItems) {
                const QVariantMap item = v.toMap();
                if (!cleanedIds.contains(item.value("id").toString()))
                    remaining.append(item);
            }
            m_cleanupItems = remaining;
            m_lastCleanedBytes += plannedBytes;
            m_cleaning = false;
            recomputeTotals();
            emit stateChanged();
            setStatus(allOk ? tr("Cleaned %1 safely").arg(formatBytes(plannedBytes))
                            : tr("Cleaned some items; a few files were in use"), !allOk);
        }, Qt::QueuedConnection);
    }).detach();
}

void Backend::scanLargeFiles() {
    if (m_scanningFiles)
        return;
    m_scanningFiles = true;
    emit filesChanged();
    setStatus(tr("Scanning for large files..."));

    const QString home = m_homeDir;
    const qint64 thresholdBytes = m_largeFilesThresholdMb * 1024LL * 1024LL;
    auto locker = std::make_shared<QEventLoopLocker>();

    std::thread([this, home, thresholdBytes, locker]() {
        struct Entry {
            QString path;
            QString name;
            QString folder;
            qint64 size;
        };
        QList<Entry> hits;
        const QStringList skipSubstrings{"/.cache/", "/.local/share/Trash/", "/.local/share/Steam/",
                                         "/node_modules/", "/.git/", "/.cargo/", "/.rustup/"};

        QDirIterator it(home, QDir::Files | QDir::NoSymLinks, QDirIterator::Subdirectories);
        int visited = 0;
        while (it.hasNext() && visited < 150000) {
            it.next();
            ++visited;
            const QString path = it.filePath();
            bool skip = false;
            for (const QString &s : skipSubstrings) {
                if (path.contains(s)) {
                    skip = true;
                    break;
                }
            }
            if (skip)
                continue;
            const QFileInfo fi = it.fileInfo();
            if (fi.size() >= thresholdBytes)
                hits.append({path, fi.fileName(), fi.absolutePath(), fi.size()});
        }

        std::sort(hits.begin(), hits.end(), [](const Entry &a, const Entry &b) {
            return a.size > b.size;
        });

        QVariantList out;
        for (int i = 0; i < qMin(50, hits.size()); ++i) {
            const Entry &e = hits.at(i);
            QString relFolder = e.folder;
            if (relFolder.startsWith(home))
                relFolder = "~" + relFolder.mid(home.size());
            out.append(QVariantMap{
                {"path", e.path},
                {"name", e.name},
                {"folder", relFolder},
                {"sizeBytes", e.size},
                {"sizeText", formatBytes(e.size)}
            });
        }

        QMetaObject::invokeMethod(this, [this, out]() {
            m_largeFiles = out;
            m_scanningFiles = false;
            emit filesChanged();
            setStatus(tr("Found %1 large files").arg(out.size()));
        }, Qt::QueuedConnection);
    }).detach();
}

void Backend::revealFile(const QString &path) {
    const QFileInfo fi(path);
    const QString folder = fi.isDir() ? fi.absoluteFilePath() : fi.absolutePath();
    if (QFileInfo::exists(folder))
        QDesktopServices::openUrl(QUrl::fromLocalFile(folder));
}

void Backend::trashFile(const QString &path) {
    if (!QFileInfo::exists(path))
        return;
    if (QFile::moveToTrash(path)) {
        QVariantList next;
        for (const QVariant &v : m_largeFiles) {
            if (v.toMap().value("path").toString() != path)
                next.append(v);
        }
        m_largeFiles = next;
        emit filesChanged();
        setStatus(tr("Moved file to Trash"));
    } else {
        setStatus(tr("Could not move file to Trash"), true);
    }
}

void Backend::refreshHealth() {
    // Memory & Swap
    QFile memFile("/proc/meminfo");
    if (memFile.open(QIODevice::ReadOnly)) {
        const QVariantMap m = parseMemInfo(QString::fromUtf8(memFile.readAll()));
        m_memoryUsedPercent = m.value("usedPercent").toDouble();
        m_memorySummary = QString("%1 / %2")
                              .arg(formatBytes(m.value("usedBytes").toLongLong()))
                              .arg(formatBytes(m.value("totalBytes").toLongLong()));
        const qint64 swapTotal = m.value("swapTotalBytes").toLongLong();
        m_swapSummary = swapTotal > 0
            ? QString("%1 / %2")
                  .arg(formatBytes(m.value("swapUsedBytes").toLongLong()))
                  .arg(formatBytes(swapTotal))
            : "0 B";
    }

    // Root disk
    const QStorageInfo root("/");
    if (root.isValid() && root.isReady()) {
        const qint64 total = root.bytesTotal();
        const qint64 used = qMax<qint64>(0, total - root.bytesAvailable());
        m_diskUsedPercent = total > 0 ? (static_cast<double>(used) * 100.0 / static_cast<double>(total)) : 0.0;
        m_diskSummary = QString("%1 / %2")
                            .arg(formatBytes(used))
                            .arg(formatBytes(total));
    }

    // Load average
    QFile loadFile("/proc/loadavg");
    if (loadFile.open(QIODevice::ReadOnly)) {
        const QStringList parts = QString::fromUtf8(loadFile.readAll()).trimmed().split(' ');
        if (parts.size() >= 3)
            m_loadSummary = QString("%1  %2  %3").arg(parts[0], parts[1], parts[2]);
    }

    // Uptime
    QFile upFile("/proc/uptime");
    if (upFile.open(QIODevice::ReadOnly)) {
        const long long sec = static_cast<long long>(QString::fromUtf8(upFile.readAll()).section(' ', 0, 0).toDouble());
        const long long d = sec / 86400;
        const long long h = (sec % 86400) / 3600;
        const long long m = (sec % 3600) / 60;
        m_uptimeSummary = d > 0 ? QString("%1d %2h %3m").arg(d).arg(h).arg(m)
                                : (h > 0 ? QString("%1h %2m").arg(h).arg(m) : QString("%1m").arg(m));
    }

    m_healthScore = computeHealthScore(m_memoryUsedPercent, m_diskUsedPercent, m_totalReclaimableBytes, m_failedUnits.size());
    emit healthChanged();

    // Top processes by RSS
    runShellAsync("LC_ALL=C ps -eo pid,user,rss,pcpu,comm --sort=-rss 2>/dev/null | head -n 15",
                  [this](int code, const QString &out) {
                      if (code == 0) {
                          m_topProcesses = parseTopProcesses(out, 12);
                          emit healthChanged();
                      }
                  });

    // Failed systemd units & boot time
    runShellAsync("(systemctl --failed --no-legend --no-pager 2>/dev/null; systemctl --user --failed --no-legend --no-pager 2>/dev/null)",
                  [this](int, const QString &out) {
                      m_failedUnits = parseFailedUnits(out);
                      m_healthScore = computeHealthScore(m_memoryUsedPercent, m_diskUsedPercent, m_totalReclaimableBytes, m_failedUnits.size());
                      emit healthChanged();
                  });

    runShellAsync("systemd-analyze time 2>/dev/null | head -n 1",
                  [this](int code, const QString &out) {
                      if (code == 0 && !out.trimmed().isEmpty()) {
                          m_bootSummary = out.trimmed();
                          emit healthChanged();
                      }
                  });
}

void Backend::terminateProcess(int pid, const QString &name) {
    if (pid <= 1)
        return;
    if (::kill(static_cast<pid_t>(pid), SIGTERM) == 0) {
        setStatus(tr("Sent SIGTERM to %1 (%2)").arg(name).arg(pid));
        QTimer::singleShot(500, this, &Backend::refreshHealth);
    } else {
        setStatus(tr("Permission denied to stop %1").arg(name), true);
    }
}

void Backend::copyCommand(const QString &command) {
    if (QClipboard *cb = QGuiApplication::clipboard()) {
        cb->setText(command);
        setStatus(tr("Command copied to clipboard"));
    }
}

// ---------- Lemon Modules: Startup, Duplicates, Apps, Privacy ----------

QVariantMap Backend::parseDesktopEntry(const QString &content, const QString &path) {
    QString name;
    QString exec;
    QString comment;
    bool hidden = false;
    bool inDesktopSection = false;

    for (const QString &raw : content.split('\n')) {
        const QString line = raw.trimmed();
        if (line.startsWith('[')) {
            inDesktopSection = (line == "[Desktop Entry]");
            continue;
        }
        if (!inDesktopSection || line.isEmpty() || line.startsWith('#'))
            continue;
        if (line.startsWith("Name=") && name.isEmpty())
            name = line.mid(5).trimmed();
        else if (line.startsWith("Exec=") && exec.isEmpty())
            exec = line.mid(5).trimmed();
        else if (line.startsWith("Comment=") && comment.isEmpty())
            comment = line.mid(8).trimmed();
        else if (line.startsWith("Hidden="))
            hidden = (line.mid(7).trimmed().toLower() == "true");
    }

    if (name.isEmpty())
        name = QFileInfo(path).completeBaseName();

    return {
        {"name", name},
        {"exec", exec},
        {"comment", comment},
        {"path", path},
        {"enabled", !hidden}
    };
}

QString Backend::setDesktopHidden(const QString &content, bool hidden) {
    const QString flag = hidden ? "Hidden=true" : "Hidden=false";
    QStringList lines = content.split('\n');
    bool inDesktop = false;
    bool replaced = false;
    int insertIdx = -1;

    for (int i = 0; i < lines.size(); ++i) {
        const QString t = lines[i].trimmed();
        if (t.startsWith('[')) {
            if (inDesktop && insertIdx < 0)
                insertIdx = i;
            inDesktop = (t == "[Desktop Entry]");
            continue;
        }
        if (inDesktop && t.startsWith("Hidden=")) {
            lines[i] = flag;
            replaced = true;
            break;
        }
    }

    if (!replaced) {
        if (insertIdx >= 0) {
            lines.insert(insertIdx, flag);
        } else if (lines.contains("[Desktop Entry]")) {
            lines.append(flag);
        } else {
            lines.prepend(flag);
            lines.prepend("[Desktop Entry]");
        }
    }
    return lines.join('\n');
}

void Backend::refreshStartup() {
    QVariantList items;
    QDir autostart(m_homeDir + "/.config/autostart");
    if (autostart.exists()) {
        for (const QFileInfo &fi : autostart.entryInfoList({"*.desktop"}, QDir::Files, QDir::Name)) {
            QFile f(fi.absoluteFilePath());
            if (!f.open(QIODevice::ReadOnly))
                continue;
            items.append(parseDesktopEntry(QString::fromUtf8(f.readAll()), fi.absoluteFilePath()));
        }
    }
    m_startupItems = items;
    emit startupChanged();
}

void Backend::setAutostartEnabled(const QString &path, bool enabled) {
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly)) {
        setStatus(tr("Could not read startup item"), true);
        return;
    }
    const QString updated = setDesktopHidden(QString::fromUtf8(f.readAll()), !enabled);
    f.close();

    QSaveFile out(path);
    out.setDirectWriteFallback(false);
    if (!out.open(QIODevice::WriteOnly) || out.write(updated.toUtf8()) < 0 || !out.commit()) {
        setStatus(tr("Could not update startup item"), true);
        return;
    }
    refreshStartup();
    setStatus(enabled ? tr("Startup item enabled") : tr("Startup item disabled"));
}

namespace {
QByteArray sha256OfFile(const QString &path) {
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    QCryptographicHash hash(QCryptographicHash::Sha256);
    if (!hash.addData(&f))
        return {};
    return hash.result().toHex();
}
} // namespace

QVariantList Backend::findDuplicateGroups(const QString &rootDir, qint64 minBytes) {
    QHash<qint64, QStringList> bySize;
    const QStringList skip{"/.cache/", "/.local/share/Trash/", "/.local/share/Steam/",
                           "/node_modules/", "/.git/", "/.cargo/", "/.rustup/"};

    QDirIterator it(rootDir, QDir::Files | QDir::NoSymLinks, QDirIterator::Subdirectories);
    int visited = 0;
    while (it.hasNext() && visited < 80000) {
        it.next();
        ++visited;
        const QString p = it.filePath();
        bool ignored = false;
        for (const QString &s : skip) {
            if (p.contains(s)) {
                ignored = true;
                break;
            }
        }
        if (ignored)
            continue;
        const qint64 sz = it.fileInfo().size();
        if (sz >= minBytes)
            bySize[sz].append(p);
    }

    QVariantList groups;
    for (auto itSz = bySize.cbegin(); itSz != bySize.cend(); ++itSz) {
        if (itSz.value().size() < 2)
            continue;
        QHash<QByteArray, QStringList> byHash;
        for (const QString &path : itSz.value()) {
            const QByteArray digest = sha256OfFile(path);
            if (!digest.isEmpty())
                byHash[digest].append(path);
        }
        for (auto itH = byHash.cbegin(); itH != byHash.cend(); ++itH) {
            if (itH.value().size() < 2)
                continue;
            const qint64 sz = itSz.key();
            const qint64 savings = sz * (itH.value().size() - 1);
            QVariantList files;
            for (const QString &p : itH.value()) {
                QFileInfo fi(p);
                files.append(QVariantMap{
                    {"path", p},
                    {"name", fi.fileName()},
                    {"folder", fi.absolutePath()}
                });
            }
            groups.append(QVariantMap{
                {"hash", QString::fromLatin1(itH.key().left(10))},
                {"sizeBytes", sz},
                {"sizeText", Backend::formatBytes(sz)},
                {"savingsBytes", savings},
                {"savingsText", Backend::formatBytes(savings)},
                {"files", files}
            });
        }
    }

    std::sort(groups.begin(), groups.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value("savingsBytes").toLongLong() > b.toMap().value("savingsBytes").toLongLong();
    });
    return groups;
}

void Backend::scanDuplicates() {
    if (m_scanningDuplicates)
        return;
    m_scanningDuplicates = true;
    emit duplicatesChanged();
    setStatus(tr("Scanning for duplicate files..."));

    // Focus on user content folders first for speed and relevance.
    const QString target = QFileInfo::exists(m_homeDir + "/Downloads")
        ? m_homeDir + "/Downloads"
        : m_homeDir;
    auto locker = std::make_shared<QEventLoopLocker>();

    std::thread([this, target, locker]() {
        const QVariantList groups = findDuplicateGroups(target, 1024LL * 1024LL);
        qint64 savings = 0;
        for (const QVariant &g : groups)
            savings += g.toMap().value("savingsBytes").toLongLong();

        QMetaObject::invokeMethod(this, [this, groups, savings]() {
            m_duplicateGroups = groups;
            m_duplicateSavingsBytes = savings;
            m_scanningDuplicates = false;
            emit duplicatesChanged();
            setStatus(tr("Found %1 duplicate groups").arg(groups.size()));
        }, Qt::QueuedConnection);
    }).detach();
}

void Backend::trashDuplicate(const QString &path) {
    if (!QFileInfo::exists(path))
        return;
    if (!QFile::moveToTrash(path)) {
        setStatus(tr("Could not move file to Trash"), true);
        return;
    }
    QVariantList nextGroups;
    qint64 savings = 0;
    for (const QVariant &gv : m_duplicateGroups) {
        QVariantMap g = gv.toMap();
        QVariantList nextFiles;
        for (const QVariant &fv : g.value("files").toList()) {
            if (fv.toMap().value("path").toString() != path)
                nextFiles.append(fv);
        }
        if (nextFiles.size() >= 2) {
            const qint64 sz = g.value("sizeBytes").toLongLong();
            const qint64 gs = sz * (nextFiles.size() - 1);
            g["files"] = nextFiles;
            g["savingsBytes"] = gs;
            g["savingsText"] = formatBytes(gs);
            savings += gs;
            nextGroups.append(g);
        }
    }
    m_duplicateGroups = nextGroups;
    m_duplicateSavingsBytes = savings;
    emit duplicatesChanged();
    setStatus(tr("Moved file to Trash"));
}

QVariantList Backend::parsePacmanApps(const QString &text, const QString &homeDir) {
    QVariantList apps;
    for (const QString &raw : text.split('\n', Qt::SkipEmptyParts)) {
        const QStringList parts = raw.split('\t');
        if (parts.isEmpty())
            continue;
        const QString name = parts.at(0).trimmed();
        if (name.isEmpty())
            continue;
        const qint64 sizeBytes = parts.size() >= 2 ? parts.at(1).toLongLong() : 0;
        const QString desc = parts.size() >= 3 ? parts.at(2).trimmed() : QString();

        int residueDirs = 0;
        for (const QString &base : {homeDir + "/.config/" + name, homeDir + "/.cache/" + name, homeDir + "/.local/share/" + name}) {
            if (QFileInfo::exists(base))
                ++residueDirs;
        }
        apps.append(QVariantMap{
            {"name", name},
            {"sizeBytes", sizeBytes},
            {"sizeText", formatBytes(sizeBytes)},
            {"description", desc},
            {"residueCount", residueDirs},
            {"uninstallCommand", "sudo pacman -Rns " + name}
        });
    }
    std::sort(apps.begin(), apps.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value("sizeBytes").toLongLong() > b.toMap().value("sizeBytes").toLongLong();
    });
    return apps;
}

void Backend::refreshApps() {
    const QString home = m_homeDir;
    runShellAsync(
        "if command -v expac >/dev/null 2>&1; then "
        "expac -Q '%n\\t%m\\t%d' $(pacman -Qeq 2>/dev/null) 2>/dev/null | head -n 120; "
        "else pacman -Qeq 2>/dev/null | head -n 120; fi",
        [this, home](int code, const QString &out) {
            if (code == 0) {
                m_installedApps = parsePacmanApps(out, home);
                emit appsChanged();
            }
        });
}

void Backend::refreshPrivacy() {
    QVariantList items;
    const QString recentFile = m_homeDir + "/.local/share/recently-used.xbel";
    if (QFileInfo::exists(recentFile)) {
        const qint64 sz = QFileInfo(recentFile).size();
        items.append(QVariantMap{
            {"id", "recent"},
            {"name", "Recently Used Files"},
            {"description", "~/.local/share/recently-used.xbel"},
            {"sizeText", formatBytes(sz)},
            {"cleanable", true}
        });
    }
    const QString trashDir = m_homeDir + "/.local/share/Trash/files";
    if (QFileInfo::exists(trashDir)) {
        const qint64 sz = dirSizeBytes(trashDir);
        if (sz > 0) {
            items.append(QVariantMap{
                {"id", "trash"},
                {"name", "Trash Bin"},
                {"description", "~/.local/share/Trash/files"},
                {"sizeText", formatBytes(sz)},
                {"cleanable", true}
            });
        }
    }
    const QString bashHist = m_homeDir + "/.bash_history";
    if (QFileInfo::exists(bashHist)) {
        items.append(QVariantMap{
            {"id", "bash_history"},
            {"name", "Shell History (read-only)"},
            {"description", "~/.bash_history"},
            {"sizeText", formatBytes(QFileInfo(bashHist).size())},
            {"cleanable", false}
        });
    }
    m_privacyItems = items;
    emit privacyChanged();
}

void Backend::cleanPrivacyItem(const QString &id) {
    if (id == "recent") {
        QFile::remove(m_homeDir + "/.local/share/recently-used.xbel");
        refreshPrivacy();
        setStatus(tr("Cleared recent files history"));
    } else if (id == "trash") {
        clearDirectoryContents(m_homeDir + "/.local/share/Trash/files");
        clearDirectoryContents(m_homeDir + "/.local/share/Trash/info");
        refreshPrivacy();
        setStatus(tr("Emptied Trash"));
    }
}

void Backend::clearClipboard() {
    if (QClipboard *cb = QGuiApplication::clipboard()) {
        cb->clear();
        setStatus(tr("Clipboard cleared"));
    }
}
