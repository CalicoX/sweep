#pragma once

#include <QObject>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

// Core system optimization backend: cache/junk scanning, safe cleanup,
// large-file discovery, and system health telemetry. All heavy I/O runs
// off the GUI thread.
class Backend : public QObject {
    Q_OBJECT

    Q_PROPERTY(bool scanning READ scanning NOTIFY stateChanged)
    Q_PROPERTY(bool cleaning READ cleaning NOTIFY stateChanged)
    Q_PROPERTY(bool hasScanned READ hasScanned NOTIFY stateChanged)
    Q_PROPERTY(QString statusText READ statusText NOTIFY statusChanged)
    Q_PROPERTY(bool statusIsError READ statusIsError NOTIFY statusChanged)

    // Cleanup categories
    Q_PROPERTY(QVariantList cleanupItems READ cleanupItems NOTIFY cleanupChanged)
    Q_PROPERTY(qint64 totalReclaimableBytes READ totalReclaimableBytes NOTIFY cleanupChanged)
    Q_PROPERTY(qint64 selectedReclaimableBytes READ selectedReclaimableBytes NOTIFY cleanupChanged)
    Q_PROPERTY(qint64 lastCleanedBytes READ lastCleanedBytes NOTIFY cleanupChanged)
    Q_PROPERTY(int orphanCount READ orphanCount NOTIFY cleanupChanged)
    Q_PROPERTY(int healthScore READ healthScore NOTIFY healthChanged)

    // Large files
    Q_PROPERTY(bool scanningFiles READ scanningFiles NOTIFY filesChanged)
    Q_PROPERTY(QVariantList largeFiles READ largeFiles NOTIFY filesChanged)
    Q_PROPERTY(qint64 largeFilesThresholdMb READ largeFilesThresholdMb WRITE setLargeFilesThresholdMb NOTIFY filesChanged)

    // Health telemetry
    Q_PROPERTY(double memoryUsedPercent READ memoryUsedPercent NOTIFY healthChanged)
    Q_PROPERTY(QString memorySummary READ memorySummary NOTIFY healthChanged)
    Q_PROPERTY(QString swapSummary READ swapSummary NOTIFY healthChanged)
    Q_PROPERTY(double diskUsedPercent READ diskUsedPercent NOTIFY healthChanged)
    Q_PROPERTY(QString diskSummary READ diskSummary NOTIFY healthChanged)
    Q_PROPERTY(QString loadSummary READ loadSummary NOTIFY healthChanged)
    Q_PROPERTY(QString uptimeSummary READ uptimeSummary NOTIFY healthChanged)
    Q_PROPERTY(QString bootSummary READ bootSummary NOTIFY healthChanged)
    Q_PROPERTY(QVariantList topProcesses READ topProcesses NOTIFY healthChanged)
    Q_PROPERTY(QStringList failedUnits READ failedUnits NOTIFY healthChanged)

    // Lemon modules: Startup Items, Duplicates, Uninstaller, Privacy
    Q_PROPERTY(QVariantList startupItems READ startupItems NOTIFY startupChanged)
    Q_PROPERTY(bool scanningDuplicates READ scanningDuplicates NOTIFY duplicatesChanged)
    Q_PROPERTY(QVariantList duplicateGroups READ duplicateGroups NOTIFY duplicatesChanged)
    Q_PROPERTY(qint64 duplicateSavingsBytes READ duplicateSavingsBytes NOTIFY duplicatesChanged)
    Q_PROPERTY(QVariantList installedApps READ installedApps NOTIFY appsChanged)
    Q_PROPERTY(QVariantList privacyItems READ privacyItems NOTIFY privacyChanged)

public:
    explicit Backend(const QString &homeOverride = {}, QObject *parent = nullptr);

    bool scanning() const { return m_scanning; }
    bool cleaning() const { return m_cleaning; }
    bool hasScanned() const { return m_hasScanned; }
    QString statusText() const { return m_statusText; }
    bool statusIsError() const { return m_statusIsError; }

    QVariantList cleanupItems() const { return m_cleanupItems; }
    qint64 totalReclaimableBytes() const { return m_totalReclaimableBytes; }
    qint64 selectedReclaimableBytes() const { return m_selectedReclaimableBytes; }
    qint64 lastCleanedBytes() const { return m_lastCleanedBytes; }
    int orphanCount() const { return m_orphanCount; }
    int healthScore() const { return m_healthScore; }

    bool scanningFiles() const { return m_scanningFiles; }
    QVariantList largeFiles() const { return m_largeFiles; }
    qint64 largeFilesThresholdMb() const { return m_largeFilesThresholdMb; }
    void setLargeFilesThresholdMb(qint64 mb);

    double memoryUsedPercent() const { return m_memoryUsedPercent; }
    QString memorySummary() const { return m_memorySummary; }
    QString swapSummary() const { return m_swapSummary; }
    double diskUsedPercent() const { return m_diskUsedPercent; }
    QString diskSummary() const { return m_diskSummary; }
    QString loadSummary() const { return m_loadSummary; }
    QString uptimeSummary() const { return m_uptimeSummary; }
    QString bootSummary() const { return m_bootSummary; }
    QVariantList topProcesses() const { return m_topProcesses; }
    QStringList failedUnits() const { return m_failedUnits; }

    QVariantList startupItems() const { return m_startupItems; }
    bool scanningDuplicates() const { return m_scanningDuplicates; }
    QVariantList duplicateGroups() const { return m_duplicateGroups; }
    qint64 duplicateSavingsBytes() const { return m_duplicateSavingsBytes; }
    QVariantList installedApps() const { return m_installedApps; }
    QVariantList privacyItems() const { return m_privacyItems; }

    Q_INVOKABLE void startScan();
    Q_INVOKABLE void toggleCleanupItem(const QString &id, bool selected);
    Q_INVOKABLE void selectAllUserCleanup(bool selected);
    Q_INVOKABLE void cleanSelected();
    Q_INVOKABLE void scanLargeFiles();
    Q_INVOKABLE void revealFile(const QString &path);
    Q_INVOKABLE void trashFile(const QString &path);
    Q_INVOKABLE void refreshHealth();
    Q_INVOKABLE void terminateProcess(int pid, const QString &name);
    Q_INVOKABLE void copyCommand(const QString &command);
    Q_INVOKABLE void clearStatus();
    Q_INVOKABLE QString formatSize(qint64 bytes) const { return formatBytes(bytes); }

    // Startup Items
    Q_INVOKABLE void refreshStartup();
    Q_INVOKABLE void setAutostartEnabled(const QString &path, bool enabled);

    // Duplicate Finder
    Q_INVOKABLE void scanDuplicates();
    Q_INVOKABLE void trashDuplicate(const QString &path);

    // Apps / Uninstaller
    Q_INVOKABLE void refreshApps();

    // Privacy
    Q_INVOKABLE void refreshPrivacy();
    Q_INVOKABLE void cleanPrivacyItem(const QString &id);
    Q_INVOKABLE void clearClipboard();

    // Pure helpers (unit-tested)
    static QString formatBytes(qint64 bytes);
    static QVariantMap parseMemInfo(const QString &text);
    static QVariantList parseTopProcesses(const QString &psOutput, int limit = 12);
    static QStringList parseFailedUnits(const QString &output);
    static qint64 parseJournalUsageBytes(const QString &output);
    static bool isSafeUserCachePath(const QString &path, const QString &homeDir);
    static int computeHealthScore(double memUsedPct, double diskUsedPct, qint64 reclaimableBytes, int failedCount);
    static QVariantMap parseDesktopEntry(const QString &content, const QString &path);
    static QString setDesktopHidden(const QString &content, bool hidden);
    static QVariantList parsePacmanApps(const QString &text, const QString &homeDir);
    static QVariantList findDuplicateGroups(const QString &rootDir, qint64 minBytes = 1024);

signals:
    void stateChanged();
    void statusChanged();
    void cleanupChanged();
    void filesChanged();
    void healthChanged();
    void startupChanged();
    void duplicatesChanged();
    void appsChanged();
    void privacyChanged();

private:
    void setStatus(const QString &text, bool isError = false);
    void recomputeTotals();
    void runShellAsync(const QString &script, std::function<void(int, const QString &)> onDone);

    QString m_homeDir;
    bool m_scanning = false;
    bool m_cleaning = false;
    bool m_hasScanned = false;
    bool m_scanningFiles = false;

    QString m_statusText;
    bool m_statusIsError = false;
    QTimer m_statusTimer;

    QVariantList m_cleanupItems;
    qint64 m_totalReclaimableBytes = 0;
    qint64 m_selectedReclaimableBytes = 0;
    qint64 m_lastCleanedBytes = 0;
    int m_orphanCount = 0;

    QVariantList m_largeFiles;
    qint64 m_largeFilesThresholdMb = 50;

    double m_memoryUsedPercent = 0.0;
    QString m_memorySummary;
    QString m_swapSummary;
    double m_diskUsedPercent = 0.0;
    QString m_diskSummary;
    QString m_loadSummary;
    QString m_uptimeSummary;
    QString m_bootSummary;
    QVariantList m_topProcesses;
    QStringList m_failedUnits;
    int m_healthScore = 100;

    QVariantList m_startupItems;
    bool m_scanningDuplicates = false;
    QVariantList m_duplicateGroups;
    qint64 m_duplicateSavingsBytes = 0;
    QVariantList m_installedApps;
    QVariantList m_privacyItems;
};
