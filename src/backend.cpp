#include "backend.h"
#include "localapps.h"
#include <QFutureWatcher>
#include <QtConcurrentRun>

#include <QClipboard>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDesktopServices>
#include <QSaveFile>
#include <QDir>
#include <QDirIterator>
#include <QEventLoopLocker>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMetaObject>
#include <QProcess>
#include <QRegularExpression>
#include <QSet>
#include <QStorageInfo>
#include <QSysInfo>
#include <QUrl>
#include <algorithm>
#include <cmath>
#include <csignal>
#include <functional>
#include <memory>
#include <thread>

#include <fcntl.h>
#include <linux/openat2.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <unistd.h>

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
    if (dir.canonicalPath() != dir.absolutePath())
        return false;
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
    QString impact;
    QStringList relPaths;
};

QStringList displayPaths(QStringList paths, const QString &home) {
    for (auto &path : paths)
        if (path.startsWith(home + '/'))
            path.replace(0, home.size(), "~");
    return paths;
}

// The order is intentional. Only standard, regenerable previews are suggested.
// In particular, yay can contain local edits and uv can back active environments.
QList<CleanupSpec> cleanupSpecs() {
    return {
        {"thumbnails", "low", {".cache/thumbnails"}},
        {"browsers", "network", {".cache/google-chrome", ".cache/chromium"}},
        {"mise", "network", {".cache/mise"}},
        {"yay", "keep", {".cache/yay"}},
        {"uv", "keep", {".cache/uv"}},
        {"dev_tools", "keep", {".cache/electron", ".cache/puppeteer", ".cache/copilot",
                               ".cache/@zcodedesktop-updater", ".cache/codex-runtimes"}},
        {"omarchy", "keep", {".cache/omarchy"}},
        {"pacman", "system", {}},
        {"journal", "system", {}}
    };
}

// A scan retains a small signature per directory. The file list is only
// needed during cleanup, when we compare it to the reviewed signature.
struct CacheFile {
    QByteArray path;
    qint64 bytes;
    quint64 inode;
    timespec changed;
};

struct CacheListing {
    qint64 bytes = 0;
    QByteArray signature;
    QList<CacheFile> files;
};

CacheListing listCache(const QString &path, bool thumbnails, bool forRemoval = false) {
    static const QRegularExpression preview(
        R"(^(normal|large|x-large|xx-large)/[a-fA-F0-9]{32}\.png$)");
    CacheListing result;
    QCryptographicHash hash(QCryptographicHash::Sha256);
    QDirIterator it(path, QDir::Files | QDir::Hidden | QDir::NoSymLinks, QDirIterator::Subdirectories);
    while (it.hasNext()) {
        const QString name = it.next().mid(path.size() + 1);
        if (thumbnails && !preview.match(name).hasMatch())
            continue;
        const QByteArray native = QFile::encodeName(it.filePath());
        struct stat info {};
        if (::lstat(native.constData(), &info) || !S_ISREG(info.st_mode))
            continue;
        result.bytes += info.st_size;
        hash.addData(native + '\0');
        hash.addData(QByteArray::number(info.st_ino) + '/' + QByteArray::number(info.st_size) + '/'
                     + QByteArray::number(info.st_ctim.tv_sec) + '/' + QByteArray::number(info.st_ctim.tv_nsec) + '\0');
        if (forRemoval)
            result.files.append(CacheFile{native, info.st_size, info.st_ino, info.st_ctim});
    }
    result.signature = hash.result();
    return result;
}

// Pin the parent before unlinking. An intermediate folder replaced by a
// symlink or a mount after scanning must never redirect the deletion.
bool removeReviewedFile(int homeFd, const QByteArray &prefix, const CacheFile &file) {
    if (homeFd < 0 || !file.path.startsWith(prefix))
        return false;
    const auto relative = file.path.mid(prefix.size());
    const auto slash = relative.lastIndexOf('/');
    if (slash < 1)
        return false;
    const auto parent = relative.left(slash);
    const auto name = relative.mid(slash + 1);
    struct open_how how {};
    how.flags = O_PATH | O_DIRECTORY | O_CLOEXEC;
    how.resolve = RESOLVE_BENEATH | RESOLVE_NO_SYMLINKS | RESOLVE_NO_XDEV;
    const int fd = ::syscall(SYS_openat2, homeFd, parent.constData(), &how, sizeof(how));
    if (fd < 0)
        return false;
    struct stat now {};
    const bool ok = ::fstatat(fd, name.constData(), &now, AT_SYMLINK_NOFOLLOW) == 0
        && S_ISREG(now.st_mode) && now.st_ino == file.inode && now.st_size == file.bytes
        && now.st_ctim.tv_sec == file.changed.tv_sec && now.st_ctim.tv_nsec == file.changed.tv_nsec
        && ::unlinkat(fd, name.constData(), 0) == 0;
    ::close(fd);
    return ok;
}

} // namespace

Backend::Backend(const QString &homeOverride, QObject *parent)
    : QObject(parent), m_homeDir(homeOverride.isEmpty() ? QDir::homePath() : homeOverride), m_updates(m_homeDir) {
    connect(&m_updates, &SoftwareUpdates::changed, this, &Backend::stateChanged);
    connect(&m_store, &AppStore::installingChanged, this, &Backend::stateChanged);
    connect(&m_store, &AppStore::finished, this, [this](const QString &message, bool error) {
        setStatus(message, error);
        if (!error) {
            refreshApps();
            refreshHealth();
        }
    });
    m_statusTimer.setSingleShot(true);
    m_statusTimer.setInterval(4500);
    connect(&m_statusTimer, &QTimer::timeout, this, &Backend::clearStatus);

    m_kernelVersion = QSysInfo::kernelVersion();
    QFile cpuFile("/proc/cpuinfo");
    if (cpuFile.open(QIODevice::ReadOnly)) {
        const QString text = QString::fromUtf8(cpuFile.readAll());
        for (const QString &line : text.split('\n')) {
            if (line.startsWith("model name")) {
                m_cpuModel = line.section(':', 1).trimmed();
                break;
            }
        }
    }

    connect(&m_healthTimer, &QTimer::timeout, this, &Backend::refreshHealth);
    connect(&m_autoScanTimer, &QTimer::timeout, this, [this]() {
        if (!m_scanning && !m_cleaning && !runningCommand())
            startScan();
    });

    m_settingsFile = m_homeDir + "/.config/manager/settings.json";
    loadSettings();
    if (homeOverride.isEmpty()) {
        m_periodicMonitoring = true;
        applyTimers();
        refreshHealth();
        checkSystemUpdates();
    }
}

void Backend::setUiLanguage(const QString &language) {
    if (language == m_uiLanguage || (!language.isEmpty() && language != "en" && language != "zh-CN"))
        return;
    m_uiLanguage = language;
    saveSettings();
    emit uiLanguageChanged(language);
}

void Backend::setSidebarCollapsed(bool collapsed) {
    if (m_sidebarCollapsed == collapsed)
        return;
    m_sidebarCollapsed = collapsed;
    saveSettings();
    emit settingsChanged();
}

void Backend::setSidebarWidth(int width) {
    const int clamped = qBound(sidebarMin(), width, sidebarMax());
    if (m_sidebarWidth == clamped)
        return;
    m_sidebarWidth = clamped;
    saveSettings();
    emit settingsChanged();
}

void Backend::setGlassOpacity(double value) {
    const double clamped = qBound(0.28, value, 0.85);
    if (qFuzzyCompare(clamped, m_glassOpacity))
        return;
    m_glassOpacity = clamped;
    saveSettings();
    emit settingsChanged();
}

void Backend::setGrainStrength(double value) {
    const double clamped = qBound(0.0, value, 1.0);
    if (qFuzzyCompare(clamped, m_grainStrength))
        return;
    m_grainStrength = clamped;
    saveSettings();
    emit settingsChanged();
}

void Backend::setAutoScanMinutes(int minutes) {
    const int clamped = qBound(0, minutes, 1440);
    if (clamped == m_autoScanMinutes)
        return;
    m_autoScanMinutes = clamped;
    saveSettings();
    applyTimers();
    emit settingsChanged();
}

void Backend::setRefreshIntervalSec(int sec) {
    const int clamped = qBound(2, sec, 60);
    if (clamped == m_refreshIntervalSec)
        return;
    m_refreshIntervalSec = clamped;
    saveSettings();
    applyTimers();
    emit settingsChanged();
}

void Backend::applyTimers() {
    if (!m_periodicMonitoring)
        return;
    m_healthTimer.setInterval(m_refreshIntervalSec * 1000);
    if (!m_monitorPage.isEmpty() && !m_healthTimer.isActive())
        m_healthTimer.start();

    if (m_autoScanMinutes > 0) {
        m_autoScanTimer.setInterval(m_autoScanMinutes * 60 * 1000);
        m_autoScanTimer.start();
    } else {
        m_autoScanTimer.stop();
    }
}

void Backend::loadSettings() {
    if (m_settingsFile.isEmpty())
        return;
    QFile f(m_settingsFile);
    if (!f.open(QIODevice::ReadOnly))
        return;
    m_savedSettings = QJsonDocument::fromJson(f.readAll()).object();
    const auto &obj = m_savedSettings;
    const QString language = obj.value("uiLanguage").toString();
    if (language == "zh-CN" || language == "en")
        m_uiLanguage = language;
    m_sidebarCollapsed = obj.value("sidebarCollapsed").toBool(false);
    m_sidebarWidth = qBound(sidebarMin(), obj.value("sidebarWidth").toInt(sidebarDefault()), sidebarMax());
    if (obj.contains("glassOpacity"))
        m_glassOpacity = qBound(0.28, obj.value("glassOpacity").toDouble(0.56), 0.85);
    if (obj.contains("grainStrength"))
        m_grainStrength = qBound(0.0, obj.value("grainStrength").toDouble(m_grainStrength), 1.0);
    if (obj.contains("autoScanMinutes"))
        m_autoScanMinutes = qBound(0, obj.value("autoScanMinutes").toInt(60), 1440);
    if (obj.contains("refreshIntervalSec"))
        m_refreshIntervalSec = qBound(2, obj.value("refreshIntervalSec").toInt(5), 60);
    emit settingsChanged();
}

void Backend::saveSettings() const {
    if (m_settingsFile.isEmpty())
        return;
    QDir().mkpath(QFileInfo(m_settingsFile).absolutePath());
    // Retain unrecognized keys for other versions of Sweep.
    QJsonObject obj = m_savedSettings;
    obj["uiLanguage"] = m_uiLanguage;
    obj["sidebarCollapsed"] = m_sidebarCollapsed;
    obj["sidebarWidth"] = m_sidebarWidth;
    obj["glassOpacity"] = m_glassOpacity;
    obj["grainStrength"] = m_grainStrength;
    obj["autoScanMinutes"] = m_autoScanMinutes;
    obj["refreshIntervalSec"] = m_refreshIntervalSec;
    QSaveFile f(m_settingsFile);
    if (f.open(QIODevice::WriteOnly)) {
        f.write(QJsonDocument(obj).toJson(QJsonDocument::Indented));
        f.commit();
    }
}

void Backend::sampleCpuAndNet() {
    // 1. CPU usage from /proc/stat
    QFile statFile("/proc/stat");
    if (statFile.open(QIODevice::ReadOnly)) {
        const QString firstLine = QString::fromUtf8(statFile.readLine()).trimmed();
        const QStringList parts = firstLine.split(QRegularExpression("\\s+"), Qt::SkipEmptyParts);
        if (parts.size() >= 5 && parts[0] == "cpu") {
            quint64 total = 0;
            for (int i = 1; i < parts.size(); ++i)
                total += parts[i].toULongLong();
            const quint64 idle = parts[4].toULongLong() + (parts.size() > 5 ? parts[5].toULongLong() : 0);
            if (m_prevCpuTotal > 0 && total > m_prevCpuTotal) {
                const quint64 dt = total - m_prevCpuTotal;
                const quint64 di = idle >= m_prevCpuIdle ? (idle - m_prevCpuIdle) : 0;
                m_cpuUsedPercent = qBound(0.0, (1.0 - static_cast<double>(di) / static_cast<double>(dt)) * 100.0, 100.0);
            }
            m_prevCpuTotal = total;
            m_prevCpuIdle = idle;
        }
    }

    // 2. CPU temperature from hwmon (prefer k10temp / zenpower / coretemp)
    QDir hwmon("/sys/class/hwmon");
    int bestTemp = -1;
    int fallbackTemp = -1;
    for (const QString &entry : hwmon.entryList(QDir::Dirs | QDir::NoDotAndDotDot)) {
        const QString dirPath = hwmon.filePath(entry);
        QFile nf(dirPath + "/name");
        QString name;
        if (nf.open(QIODevice::ReadOnly))
            name = QString::fromUtf8(nf.readAll()).trimmed().toLower();
        QFile tf(dirPath + "/temp1_input");
        if (!tf.open(QIODevice::ReadOnly))
            continue;
        bool ok = false;
        const int milliC = QString::fromUtf8(tf.readAll()).trimmed().toInt(&ok);
        if (!ok || milliC <= 0 || milliC > 130000)
            continue;
        if (name.contains("k10temp") || name.contains("zenpower") || name.contains("coretemp")) {
            bestTemp = milliC / 1000;
            break;
        }
        if (fallbackTemp < 0)
            fallbackTemp = milliC / 1000;
    }
    const int tempC = bestTemp > 0 ? bestTemp : fallbackTemp;
    if (tempC > 0)
        m_cpuTempText = QString("%1°C").arg(tempC);

    // 3. Network speed from /proc/net/dev
    QFile netFile("/proc/net/dev");
    if (netFile.open(QIODevice::ReadOnly)) {
        quint64 rx = 0, tx = 0;
        const QStringList lines = QString::fromUtf8(netFile.readAll()).split('\n', Qt::SkipEmptyParts);
        for (int i = 2; i < lines.size(); ++i) {
            const QString line = lines[i].trimmed();
            const int colon = line.indexOf(':');
            if (colon < 0)
                continue;
            const QString iface = line.left(colon).trimmed();
            if (iface == "lo" || iface.startsWith("docker") || iface.startsWith("veth"))
                continue;
            const QStringList cols = line.mid(colon + 1).trimmed().split(QRegularExpression("\\s+"), Qt::SkipEmptyParts);
            if (cols.size() >= 9) {
                rx += cols[0].toULongLong();
                tx += cols[8].toULongLong();
            }
        }
        const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
        if (m_prevNetMs > 0 && nowMs > m_prevNetMs) {
            const double sec = static_cast<double>(nowMs - m_prevNetMs) / 1000.0;
            const qint64 rxRate = rx >= m_prevNetRx ? static_cast<qint64>((rx - m_prevNetRx) / sec) : 0;
            const qint64 txRate = tx >= m_prevNetTx ? static_cast<qint64>((tx - m_prevNetTx) / sec) : 0;
            m_netDownText = formatBytes(rxRate) + "/s";
            m_netUpText = formatBytes(txRate) + "/s";
        }
        m_prevNetRx = rx;
        m_prevNetTx = tx;
        m_prevNetMs = nowMs;
    }
}

void Backend::checkSystemUpdates() {
    if (!runningCommand())
        m_updates.refresh();
}

void Backend::upgradeSoftware(const QString &id) {
    if (!runningCommand() && !m_cleaning && !m_scanning && !m_reviewingCleanup)
        m_updates.upgrade(id);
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
    const QString home = QFileInfo(homeDir).canonicalFilePath();
    if (home.isEmpty())
        return false;
    const QString root = home + "/.cache/";
    const QString target = QDir::cleanPath(QFileInfo(path).absoluteFilePath());
    if (!target.startsWith(root))
        return false;
    // A redirected .cache, category or intermediate directory must never
    // turn a cache cleanup into a recursive delete somewhere else.
    QString current = home;
    for (const auto &part : target.mid(home.size() + 1).split('/')) {
        current += "/" + part;
        if (QFileInfo(current).isSymLink())
            return false;
    }
    return true;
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
        if (item.value("systemOnly").toBool())
            continue;
        total += sz;
        if (item.value("selected").toBool())
            selected += sz;
    }
    m_totalReclaimableBytes = total;
    m_selectedReclaimableBytes = selected;
    m_healthScore = computeHealthScore(m_memoryUsedPercent, m_diskUsedPercent, m_totalReclaimableBytes, m_failedUnits.size());
    emit cleanupChanged();
    emit healthChanged();
}

void Backend::runShellAsync(const QString &script, std::function<void(int, const QString &)> onDone,
                            const QStringList &arguments) {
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
    proc->start("/bin/sh", QStringList{"-c", script, "sweep"} + arguments);
    timeout->start();
}

void Backend::startScan() {
    if (m_scanning || m_cleaning || runningCommand() || m_reviewingCleanup)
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
            QVariantMap signatures;
            const bool system = spec.impact == "system";
            if (!system) {
                for (const QString &rel : spec.relPaths) {
                    const QString full = home + "/" + rel;
                    if (!QFileInfo(full).isDir() || !isSafeUserCachePath(full, home))
                        continue;
                    const auto listing = listCache(full, spec.id == "thumbnails");
                    if (listing.bytes == 0)
                        continue;
                    resolvedPaths.append(full);
                    signatures.insert(full, listing.signature);
                    bytes += listing.bytes;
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
                    {"impact", spec.impact},
                    {"signatures", signatures},
                    {"paths", resolvedPaths},
                    {"displayPaths", displayPaths(resolvedPaths, home)},
                    {"sizeBytes", bytes},
                    {"sizeText", formatBytes(bytes)},
                    {"selected", spec.impact == "low"},
                    {"systemOnly", system}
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
    if (m_scanning || m_cleaning || runningCommand() || m_reviewingCleanup)
        return;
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

void Backend::selectLowImpactOnly(bool selected) {
    if (m_scanning || m_cleaning || runningCommand() || m_reviewingCleanup)
        return;
    for (auto &value : m_cleanupItems) {
        QVariantMap item = value.toMap();
        item["selected"] = selected && item.value("impact") == "low" && !item.value("systemOnly").toBool();
        value = item;
    }
    recomputeTotals();
}

void Backend::cleanSelected(bool includeSensitive) {
    if (m_cleaning || m_scanning || runningCommand() || m_reviewingCleanup)
        return;
    if (!m_selectedReclaimableBytes) {
        setStatus(tr("No user cache items selected"), true);
        return;
    }
    for (const auto &value : m_cleanupItems) {
        const auto item = value.toMap();
        if (item.value("selected").toBool() && item.value("impact") == "keep" && !includeSensitive) {
            setStatus(tr("Review the items marked for keeping first."), true);
            return;
        }
    }
    m_cleaning = true;
    emit stateChanged();
    setStatus(tr("Cleaning selected caches..."));

    const QString home = m_homeDir;
    auto locker = std::make_shared<QEventLoopLocker>();
    std::thread([this, items = m_cleanupItems, home, locker]() {
        const auto prefix = QFile::encodeName(home + '/');
        const int homeFd = ::open(QFile::encodeName(home).constData(), O_PATH | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
        QVariantList remaining;
        qint64 removed = 0;
        bool skipped = false;
        for (const QVariant &value : items) {
            QVariantMap item = value.toMap();
            if (!item.value("selected").toBool() || item.value("systemOnly").toBool()) {
                remaining.append(value);
                continue;
            }
            const bool thumbnails = item.value("id") == "thumbnails";
            const auto signatures = item.value("signatures").toMap();
            QStringList paths;
            QVariantMap newSignatures;
            qint64 bytes = 0;
            for (const QString &path : item.value("paths").toStringList()) {
                if (!isSafeUserCachePath(path, home) || !QFileInfo(path).isDir()) {
                    skipped = true;
                    continue;
                }
                const auto listing = listCache(path, thumbnails, true);
                if (listing.signature != signatures.value(path).toByteArray()) {
                    skipped = true;
                } else {
                    // Never recursively remove a directory. New files, links
                    // and non-preview files were not part of the review.
                    for (const auto &file : listing.files) {
                        if (removeReviewedFile(homeFd, prefix, file))
                            removed += file.bytes;
                        else
                            skipped = true;
                    }
                }
                if (!isSafeUserCachePath(path, home))
                    continue;
                const auto leftovers = listCache(path, thumbnails);
                if (leftovers.bytes > 0) {
                    skipped = true;
                    bytes += leftovers.bytes;
                    paths.append(path);
                    newSignatures.insert(path, leftovers.signature);
                }
            }
            if (bytes) {
                item["selected"] = false;
                item["paths"] = paths;
                item["displayPaths"] = displayPaths(paths, home);
                item["signatures"] = newSignatures;
                item["sizeBytes"] = bytes;
                item["sizeText"] = formatBytes(bytes);
                remaining.append(item);
            }
        }

        if (homeFd >= 0)
            ::close(homeFd);
        QMetaObject::invokeMethod(this, [this, remaining, removed, skipped]() {
            m_cleanupItems = remaining;
            m_lastCleanedBytes += removed;
            m_cleaning = false;
            recomputeTotals();
            emit stateChanged();
            setStatus(skipped ? tr("Removed %1. Changed or inaccessible files were skipped.").arg(formatBytes(removed))
                              : tr("Removed %1 of cache files").arg(formatBytes(removed)), skipped);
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

void Backend::setMonitorPage(const QString &page) {
    if (m_monitorPage == page)
        return;
    const bool resuming = m_monitorPage.isEmpty();
    m_monitorPage = page;
    if (page == "performance") emit performanceRequested();
    if (!m_periodicMonitoring)
        return;
    if (page.isEmpty()) {
        m_healthTimer.stop();
        return;
    }
    // The auto-scan timer is independent and keeps its configured schedule.
    if (resuming)
        m_healthTimer.start();
    if (resuming || page == "health" || page == "overview" || page == "startup")
        refreshHealth();
}

void Backend::runMonitorQuery(const QString &script, std::function<void(int, const QString &)> onDone) {
    if (m_pendingQueries.contains(script))
        return;
    m_pendingQueries.insert(script);
    runShellAsync(script, [this, script, onDone](int code, const QString &output) {
        m_pendingQueries.remove(script);
        onDone(code, output);
    });
}

void Backend::refreshHealth() {
    sampleCpuAndNet();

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

    if (m_monitorPage == "health") {
        // Mounted disk partitions
        QVariantList parts;
        QSet<QByteArray> seenDev;
        for (const QStorageInfo &vol : QStorageInfo::mountedVolumes()) {
            if (!vol.isValid() || !vol.isReady() || vol.bytesTotal() <= 0)
                continue;
            const QByteArray fs = vol.fileSystemType();
            if (fs == "tmpfs" || fs == "devtmpfs" || fs == "squashfs" || fs == "overlay" || fs == "efivarfs")
                continue;
            if (seenDev.contains(vol.device()))
                continue;
            seenDev.insert(vol.device());
            const qint64 total = vol.bytesTotal();
            const qint64 used = qMax<qint64>(0, total - vol.bytesAvailable());
            QVariantMap p;
            p["mount"] = vol.rootPath();
            p["fs"] = QString::fromUtf8(fs);
            p["usedPercent"] = total > 0 ? (static_cast<double>(used) * 100.0 / static_cast<double>(total)) : 0.0;
            p["summary"] = QString("%1 / %2").arg(formatBytes(used), formatBytes(total));
            parts.append(p);
            if (parts.size() >= 6)
                break;
        }
        if (m_diskPartitions != parts) {
            m_diskPartitions = parts;
            emit partitionsChanged();
        }
    }

    m_healthScore = computeHealthScore(m_memoryUsedPercent, m_diskUsedPercent, m_totalReclaimableBytes, m_failedUnits.size());
    emit healthChanged();

    // Only request data used by the current view. Boot time is constant
    // throughout a session and listening ports are only shown on Health.
    if ((m_monitorPage == "startup" || m_monitorPage == "health") && m_bootSummary.isEmpty()) {
        runMonitorQuery("systemd-analyze time 2>/dev/null | head -n 1",
                      [this](int code, const QString &out) {
                          if (code == 0 && !out.trimmed().isEmpty()) {
                              m_bootSummary = out.trimmed();
                              emit bootChanged();
                          }
                      });
    }
    if (m_monitorPage != "health" && m_monitorPage != "overview")
        return;
    if (m_monitorPage == "health") {
        // Active listening ports
        runMonitorQuery("ss -tulnp 2>/dev/null | awk 'NR>1 {print $1\"\\t\"$5\"\\t\"$7}' | head -n 12",
                      [this](int code, const QString &out) {
                          if (code == 0) {
                              QVariantList ports;
                              for (const QString &line : out.split('\n', Qt::SkipEmptyParts)) {
                                  const QStringList cols = line.split('\t');
                                  if (cols.size() < 2)
                                      continue;
                                  QVariantMap pm;
                                  pm["proto"] = cols[0].toUpper();
                                  pm["address"] = cols[1];
                                  QString proc = cols.size() >= 3 ? cols[2] : QString();
                                  static const QRegularExpression re(QStringLiteral("\"([^\"]+)\""));
                                  const auto m = re.match(proc);
                                  pm["process"] = m.hasMatch() ? m.captured(1) : QStringLiteral("system");
                                  ports.append(pm);
                              }
                              if (m_listeningPorts != ports) {
                                  m_listeningPorts = ports;
                                  emit portsChanged();
                              }
                          }
                      });
    }

    // GPU telemetry (NVIDIA when present)
    runMonitorQuery("command -v nvidia-smi >/dev/null && nvidia-smi --query-gpu=name,utilization.gpu,memory.used,memory.total,temperature.gpu --format=csv,noheader,nounits 2>/dev/null | head -n 1",
                  [this](int code, const QString &out) {
                      if (code == 0 && !out.trimmed().isEmpty()) {
                          const QStringList c = out.trimmed().split(',');
                          if (c.size() >= 5) {
                              const QString name = c[0].trimmed().replace("NVIDIA GeForce ", "");
                              const double util = c[1].trimmed().toDouble();
                              const int memUsed = c[2].trimmed().toInt();
                              const int memTot = c[3].trimmed().toInt();
                              const int temp = c[4].trimmed().toInt();
                              m_gpuUsedPercent = qBound(0.0, util, 100.0);
                              m_gpuSummary = temp > 0
                                  ? QString("%1 · %2% · %3°C").arg(name).arg(qRound(util)).arg(temp)
                                  : QString("%1 · %2%").arg(name).arg(qRound(util));
                              m_gpuVramSummary = QString("%1 / %2 MiB").arg(memUsed).arg(memTot);
                              emit gpuChanged();
                          }
                      }
                  });

    // Top processes by RSS
    runMonitorQuery("LC_ALL=C ps -eo pid,user,rss,pcpu,comm --sort=-rss 2>/dev/null | head -n 15",
                  [this](int code, const QString &out) {
                      if (code == 0) {
                          m_topProcesses = parseTopProcesses(out, 12);
                          emit processesChanged();
                      }
                  });

    // Failed systemd units
    runMonitorQuery("(systemctl --failed --no-legend --no-pager 2>/dev/null; systemctl --user --failed --no-legend --no-pager 2>/dev/null)",
                  [this](int, const QString &out) {
                      const auto failed = parseFailedUnits(out);
                      if (m_failedUnits == failed)
                          return;
                      m_failedUnits = failed;
                      m_healthScore = computeHealthScore(m_memoryUsedPercent, m_diskUsedPercent, m_totalReclaimableBytes, m_failedUnits.size());
                      emit healthChanged();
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

namespace {
void runPkexecAsync(QObject *owner, const QStringList &cmdArgs, const QString &polkitReason,
                    std::function<void(int, const QString &)> onDone) {
    if (cmdArgs.isEmpty()) {
        if (onDone)
            onDone(-1, {});
        return;
    }
    // Hint Omarchy's polkit dialog with a clear one-line reason when available.
    if (!polkitReason.isEmpty()) {
        QProcess::execute("omarchy-shell", {"-q", "omarchy.polkit", "expect", cmdArgs.join(' '), polkitReason});
    }
    auto *proc = new QProcess(owner);
    QObject::connect(proc, &QProcess::finished, owner, [proc, onDone](int code, QProcess::ExitStatus status) {
        const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
        if (onDone)
            onDone(status == QProcess::NormalExit ? code : -1, err);
        proc->deleteLater();
    });
    proc->start("pkexec", cmdArgs);
}
} // namespace

void Backend::runMaintenance(const QString &actionId, const QString &label) {
    if (runningCommand() || m_cleaning || m_reviewingCleanup)
        return;

    QStringList args;
    QString reason;
    if (actionId == "pacman") {
        if (QFileInfo::exists("/usr/bin/paccache"))
            args = {"paccache", "-rk2"};
        else
            args = {"pacman", "-Sc", "--noconfirm"};
        reason = QStringLiteral("Manager wants to trim pacman package cache");
    } else if (actionId == "journal") {
        args = {"journalctl", "--vacuum-size=200M"};
        reason = QStringLiteral("Manager wants to vacuum systemd journal logs");
    } else if (actionId == "orphans") {
        QProcess probe;
        probe.start("pacman", {"-Qtdq"});
        QStringList orphans;
        if (probe.waitForFinished(4000) && probe.exitCode() == 0) {
            orphans = QString::fromUtf8(probe.readAllStandardOutput()).split('\n', Qt::SkipEmptyParts);
        }
        if (orphans.isEmpty()) {
            setStatus(tr("No orphan packages to remove"));
            return;
        }
        args = QStringList{"pacman", "-Rns", "--noconfirm"} + orphans;
        reason = QStringLiteral("Manager wants to remove unused orphan packages");
    } else if (actionId == "drop_caches") {
        args = {"sh", "-c", "sync && echo 3 > /proc/sys/vm/drop_caches"};
        reason = QStringLiteral("Manager wants to release Linux page caches");
    } else if (actionId == "flush_dns") {
        args = {"resolvectl", "flush-caches"};
        reason = QStringLiteral("Manager wants to flush system DNS caches");
    } else if (actionId == "reset_failed") {
        QProcess::startDetached("systemctl", {"--user", "reset-failed"});
        args = {"systemctl", "reset-failed"};
        reason = QStringLiteral("Manager wants to reset failed systemd services");
    } else if (actionId == "trim_ssd") {
        args = {"fstrim", "-av"};
        reason = QStringLiteral("Manager wants to run SSD TRIM optimization");
    } else {
        return;
    }

    m_runningCommand = true;
    emit stateChanged();
    const QString display = label.isEmpty() ? actionId : label;
    setStatus(tr("Running %1...").arg(display));

    runPkexecAsync(this, args, reason, [this, display](int code, const QString &) {
        m_runningCommand = false;
        emit stateChanged();
        if (code == 0) {
            setStatus(tr("Completed %1").arg(display));
            refreshHealth();
            if (m_hasScanned)
                startScan();
        } else {
            setStatus(tr("Maintenance cancelled or failed"), true);
        }
    });
}

void Backend::installPackage(const QString &name) {
    if (!runningCommand() && !m_cleaning && !m_reviewingCleanup && !m_scanning && !m_updates.checking())
        m_store.install(name);
}

// -Qett excludes mandatory dependencies. Reject system roles and sensitive
// package contents even if there is a freedesktop launcher for the package.
QSet<QString> Backend::ordinaryApps(const QString &leafFiles, const QString &root) {
    static const QRegularExpression reserved(
        R"(^(base|linux|lib32|systemd|omarchy|libreoffice-still-i18n|fcitx5|ibus|xdg|sddm|gdm|lightdm|kwin|hyprland|plasma|xorg|wayland|nvidia|cups|networkmanager|gnome-keyring|gnome-disk-utility|jdk[0-9]*|cmake|settings|uwsm|sweep|quickshell|aether|omasnap|bluez|pipewire|gparted|pacman|polkit|pam|grub|sudo)(-|$))");
    static const QRegularExpression privileged(
        R"(^/(boot/|etc/(pam\.d/|sudoers|systemd/|modprobe\.d/|polkit-1/)|usr/(lib/(modules|firmware|security|systemd/system|udev/rules\.d|sysusers\.d|initcpio|pam\.d)/|share/(wayland-sessions|xsessions)/)))");
    static const QRegularExpression systemRole(
        R"((?:^|;)(System|Settings|TerminalEmulator|FileManager|HardwareSettings|Security|DesktopSettings|PackageManager|FileTools|Printing)(?:;|$))");
    QSet<QString> candidates, protectedPackages;
    for (const auto &line : leafFiles.split('\n', Qt::SkipEmptyParts)) {
        const auto name = line.section(' ', 0, 0);
        if (protectedPackages.contains(name)) continue;
        const auto path = line.mid(name.size() + 1);
        if (privileged.match(path).hasMatch() || path.endsWith("-service-install")) {
            protectedPackages.insert(name);
            continue;
        }
        if (!path.startsWith("/usr/share/applications/") || !path.endsWith(".desktop")
            || reserved.match(name).hasMatch()) continue;
        QFile file(root + path);
        if (!file.open(QIODevice::ReadOnly)) continue;
        const auto text = QString::fromUtf8(file.read(128*1024)).section("[Desktop Entry]",1,1).section("\n[",0,0);
        const auto categories = text.section("\nCategories=",1,1).section('\n',0,0);
        if (systemRole.match(categories).hasMatch()) {
            protectedPackages.insert(name);
            continue;
        }
        if (text.contains("\nType=Application") && text.contains("\nExec=")
            && !text.contains("\nHidden=true") && !text.contains("\nNoDisplay=true"))
            candidates.insert(name);
    }
    return candidates.subtract(protectedPackages);
}

void Backend::uninstallPackage(const QString &id) {
    if (runningCommand() || m_cleaning || m_reviewingCleanup)
        return;
    QVariantMap app;
    for (const auto &value : std::as_const(m_installedApps)) {
        const auto row = value.toMap();
        if (row["id"].toString() == id && row["removable"].toBool()) {
            app = row;
            break;
        }
    }
    if (app.isEmpty() || id.isEmpty()) {
        setStatus(tr("Removal blocked. Only verified standalone apps can be removed."), true);
        return;
    }
    const auto pkgName = app["name"].toString();
    if (id.startsWith("user:")) {
        m_runningCommand = true;
        emit stateChanged();
        auto *watcher = new QFutureWatcher<bool>(this);
        connect(watcher, &QFutureWatcher<bool>::finished, this, [this, watcher, pkgName] {
            const bool ok = watcher->result();
            watcher->deleteLater();
            m_runningCommand = false;
            emit stateChanged();
            if (ok)
                setStatus(tr("Moved %1 to Trash").arg(pkgName));
            else
                setStatus(tr("Removal incomplete. Check the app files and Trash."), true);
            refreshApps();
        });
        watcher->setFuture(QtConcurrent::run(LocalApps::trash, m_homeDir, app));
        return;
    }
    if (id != "pacman:" + pkgName) return;
    m_runningCommand = true;
    emit stateChanged();
    // Recheck leaf status and the exact transaction after the confirmation.
    // Pass the name as a positional argument, never as shell source.
    runShellAsync(R"sh(
        files=$(/usr/bin/pacman -Qettl -- "$1") || exit 1
        if [ "$2" = standalone ]; then
            [ "$(/usr/bin/pacman -Qetq -- "$1")" = "$1" ] || exit 1
        fi
        plan=$(/usr/bin/pacman -Rp --print-format '%n' -- "$1") || exit 1
        [ "$plan" = "$1" ] || exit 1
        printf '%s\n' "$files"
    )sh", [this, pkgName](int status, const QString &files) {
        if (status != 0 || !ordinaryApps(files).contains(pkgName)) {
            m_runningCommand = false;
            emit stateChanged();
            setStatus(tr("Removal blocked. Only verified standalone apps can be removed."), true);
            refreshApps();
            return;
        }
        setStatus(tr("Uninstalling %1...").arg(pkgName));
        const QStringList args{"/usr/bin/pacman", "-R", "--noconfirm", "--", pkgName};
        runPkexecAsync(this, args, "Manager wants to uninstall package " + pkgName,
                       [this, pkgName](int code, const QString &) {
            m_runningCommand = false;
            emit stateChanged();
            if (code == 0) {
                setStatus(tr("Uninstalled %1").arg(pkgName));
                refreshApps();
                refreshHealth();
            } else {
                setStatus(tr("Could not uninstall %1").arg(pkgName), true);
            }
        });
    }, {pkgName, app["optional"].toBool() ? "optional" : "standalone"});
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

QVariantList Backend::duplicateRows() const {
    // One header followed by its files. Use implicit sharing for the file
    // maps, allowing the view to recycle rows even in a single huge group.
    QVariantList rows;
    for (const auto &item : m_duplicateGroups) {
        const auto group = item.toMap();
        rows.append(QVariantMap{{"hash", group.value("hash")},
                                {"sizeText", group.value("sizeText")},
                                {"savingsText", group.value("savingsText")}});
        rows.append(group.value("files").toList());
    }
    return rows;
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
            {"removable", false}
        });
    }
    std::sort(apps.begin(), apps.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value("sizeBytes").toLongLong() > b.toMap().value("sizeBytes").toLongLong();
    });
    return apps;
}

void Backend::refreshApps() {
    const auto generation = ++m_appGeneration;
    const QString home = m_homeDir;
    runShellAsync(R"sh(
        explicit=$(/usr/bin/pacman -Qeq) || exit 1
        names=$( { printf '%s\n' "$explicit"; /usr/bin/pacman -Qoq /usr/share/applications/*.desktop 2>/dev/null; } | /usr/bin/sort -u)
        if [ -x /usr/bin/expac ]; then
            /usr/bin/expac -Q '%n\t%m\t%d' $names || exit 1
        else
            printf '%s\n' "$names"
        fi
        echo '---OPTIONAL---'
        /usr/bin/pacman -Qetq || exit 1
        echo '---LEAVES---'
        /usr/bin/pacman -Qettl || exit 1
    )sh", [this, home, generation](int code, const QString &out) {
        if (generation != m_appGeneration) return;
        auto *watcher = new QFutureWatcher<QVariantList>(this);
        connect(watcher, &QFutureWatcher<QVariantList>::finished, this, [this, generation, watcher, code] {
            watcher->deleteLater();
            if (generation != m_appGeneration) return;
            if (code != 0) setStatus(tr("Could not verify installed apps."), true);
            m_installedApps = watcher->result();
            emit appsChanged();
        });
        watcher->setFuture(QtConcurrent::run([home, code, out] {
            auto result = LocalApps::scan(home);
            if (code != 0 || !out.contains("---LEAVES---\n")) return result;
            const auto standalone = out.section("---OPTIONAL---\n",1).section("---LEAVES---\n",0,0).split('\n');
            const auto allowed = ordinaryApps(out.section("---LEAVES---\n",1));
            const auto packages = parsePacmanApps(out.section("---OPTIONAL---\n",0,0), home);
            for (const auto &value : packages) {
                auto app = value.toMap();
                const auto name = app["name"].toString();
                app["id"] = "pacman:" + name;
                app["source"] = "pacman";
                app["removable"] = allowed.contains(name);
                app["optional"] = allowed.contains(name) && !standalone.contains(name);
                app["zh"] = AppStore::chineseDescription(name, app["description"].toString());
                result.append(app);
            }
            std::stable_sort(result.begin(), result.end(), [](const auto &a, const auto &b) {
                return a.toMap()["sizeBytes"].toLongLong() > b.toMap()["sizeBytes"].toLongLong();
            });
            return result;
        }));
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
            {"sizeBytes", sz},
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
                {"sizeBytes", sz},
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
        const QString path = m_homeDir + "/.local/share/recently-used.xbel";
        const bool ok = QFileInfo(path).canonicalFilePath() == path && QFile::remove(path);
        refreshPrivacy();
        setStatus(ok ? tr("Cleared recent files history") : tr("Could not clear recent files history"), !ok);
    } else if (id == "trash") {
        const bool ok = clearDirectoryContents(m_homeDir + "/.local/share/Trash/files")
            && clearDirectoryContents(m_homeDir + "/.local/share/Trash/info");
        refreshPrivacy();
        setStatus(ok ? tr("Emptied Trash") : tr("Could not empty all items in Trash"), !ok);
    }
}

void Backend::clearClipboard() {
    if (QClipboard *cb = QGuiApplication::clipboard()) {
        cb->clear();
        setStatus(tr("Clipboard cleared"));
    }
}
