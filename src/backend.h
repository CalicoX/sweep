#pragma once

#include <QObject>
#include <QStringList>
#include <QSet>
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
    Q_PROPERTY(bool runningCommand READ runningCommand NOTIFY stateChanged)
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
    Q_PROPERTY(QString bootSummary READ bootSummary NOTIFY bootChanged)
    Q_PROPERTY(double cpuUsedPercent READ cpuUsedPercent NOTIFY healthChanged)
    Q_PROPERTY(QString cpuTempText READ cpuTempText NOTIFY healthChanged)
    Q_PROPERTY(QString cpuModel READ cpuModel NOTIFY healthChanged)
    Q_PROPERTY(QString kernelVersion READ kernelVersion NOTIFY healthChanged)
    Q_PROPERTY(double gpuUsedPercent READ gpuUsedPercent NOTIFY gpuChanged)
    Q_PROPERTY(QString gpuSummary READ gpuSummary NOTIFY gpuChanged)
    Q_PROPERTY(QString gpuVramSummary READ gpuVramSummary NOTIFY gpuChanged)
    Q_PROPERTY(QString netDownText READ netDownText NOTIFY healthChanged)
    Q_PROPERTY(QString netUpText READ netUpText NOTIFY healthChanged)
    Q_PROPERTY(QVariantList diskPartitions READ diskPartitions NOTIFY partitionsChanged)
    Q_PROPERTY(QVariantList listeningPorts READ listeningPorts NOTIFY portsChanged)
    Q_PROPERTY(int pendingUpdates READ pendingUpdates NOTIFY updatesChanged)
    Q_PROPERTY(QVariantList topProcesses READ topProcesses NOTIFY processesChanged)
    Q_PROPERTY(QStringList failedUnits READ failedUnits NOTIFY healthChanged)

    // Settings
    Q_PROPERTY(QString uiLanguage READ uiLanguage WRITE setUiLanguage NOTIFY uiLanguageChanged)
    Q_PROPERTY(QString wallpaperPath READ wallpaperPath WRITE setWallpaperPath NOTIFY wallpaperChanged)
    Q_PROPERTY(QString wallpaperUrl READ wallpaperUrl NOTIFY wallpaperChanged)
    Q_PROPERTY(QVariantList wallpaperPresets READ wallpaperPresets NOTIFY wallpaperPresetsChanged)
    Q_PROPERTY(double glassOpacity READ glassOpacity WRITE setGlassOpacity NOTIFY settingsChanged)
    Q_PROPERTY(double bgDim READ bgDim WRITE setBgDim NOTIFY settingsChanged)
    Q_PROPERTY(int autoScanMinutes READ autoScanMinutes WRITE setAutoScanMinutes NOTIFY settingsChanged)
    Q_PROPERTY(int refreshIntervalSec READ refreshIntervalSec WRITE setRefreshIntervalSec NOTIFY settingsChanged)

    // Lemon modules: Startup Items, Duplicates, Uninstaller, Privacy
    Q_PROPERTY(QVariantList startupItems READ startupItems NOTIFY startupChanged)
    Q_PROPERTY(bool scanningDuplicates READ scanningDuplicates NOTIFY duplicatesChanged)
    Q_PROPERTY(QVariantList duplicateGroups READ duplicateGroups NOTIFY duplicatesChanged)
    Q_PROPERTY(int duplicateGroupCount READ duplicateGroupCount NOTIFY duplicatesChanged)
    Q_PROPERTY(QVariantList duplicateRows READ duplicateRows NOTIFY duplicatesChanged)
    Q_PROPERTY(qint64 duplicateSavingsBytes READ duplicateSavingsBytes NOTIFY duplicatesChanged)
    Q_PROPERTY(QVariantList installedApps READ installedApps NOTIFY appsChanged)
    Q_PROPERTY(QVariantList privacyItems READ privacyItems NOTIFY privacyChanged)

public:
    explicit Backend(const QString &homeOverride = {}, QObject *parent = nullptr);

    bool scanning() const { return m_scanning; }
    bool cleaning() const { return m_cleaning; }
    bool runningCommand() const { return m_runningCommand; }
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
    double cpuUsedPercent() const { return m_cpuUsedPercent; }
    QString cpuTempText() const { return m_cpuTempText; }
    QString cpuModel() const { return m_cpuModel; }
    QString kernelVersion() const { return m_kernelVersion; }
    double gpuUsedPercent() const { return m_gpuUsedPercent; }
    QString gpuSummary() const { return m_gpuSummary; }
    QString gpuVramSummary() const { return m_gpuVramSummary; }
    QString netDownText() const { return m_netDownText; }
    QString netUpText() const { return m_netUpText; }
    QVariantList diskPartitions() const { return m_diskPartitions; }
    QVariantList listeningPorts() const { return m_listeningPorts; }
    int pendingUpdates() const { return m_pendingUpdates; }
    QVariantList topProcesses() const { return m_topProcesses; }
    QStringList failedUnits() const { return m_failedUnits; }

    QString uiLanguage() const { return m_uiLanguage; }
    void setUiLanguage(const QString &language);
    QString wallpaperPath() const { return m_wallpaperPath; }
    void setWallpaperPath(const QString &path);
    QString wallpaperUrl() const;
    QVariantList wallpaperPresets() const { return m_wallpaperPresets; }
    double glassOpacity() const { return m_glassOpacity; }
    void setGlassOpacity(double value);
    double bgDim() const { return m_bgDim; }
    void setBgDim(double value);
    int autoScanMinutes() const { return m_autoScanMinutes; }
    void setAutoScanMinutes(int minutes);
    int refreshIntervalSec() const { return m_refreshIntervalSec; }
    void setRefreshIntervalSec(int sec);

    QVariantList startupItems() const { return m_startupItems; }
    bool scanningDuplicates() const { return m_scanningDuplicates; }
    QVariantList duplicateGroups() const { return m_duplicateGroups; }
    int duplicateGroupCount() const { return m_duplicateGroups.size(); }
    QVariantList duplicateRows() const;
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
    Q_INVOKABLE void setMonitorPage(const QString &page);
    Q_INVOKABLE void terminateProcess(int pid, const QString &name);
    Q_INVOKABLE void copyCommand(const QString &command);
    Q_INVOKABLE void runMaintenance(const QString &actionId, const QString &label);
    Q_INVOKABLE void uninstallPackage(const QString &pkgName);
    Q_INVOKABLE void pickWallpaper(const QString &fileUrlOrPath);
    Q_INVOKABLE void refreshWallpaperPresets();
    Q_INVOKABLE void checkSystemUpdates();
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
    void gpuChanged();
    void portsChanged();
    void processesChanged();
    void partitionsChanged();
    void bootChanged();
    void updatesChanged();
    void startupChanged();
    void duplicatesChanged();
    void appsChanged();
    void privacyChanged();
    void uiLanguageChanged(const QString &language);
    void wallpaperChanged();
    void wallpaperPresetsChanged();
    void settingsChanged();

private:
    void setStatus(const QString &text, bool isError = false);
    void recomputeTotals();
    void runMonitorQuery(const QString &script, std::function<void(int, const QString &)> onDone);
    void runShellAsync(const QString &script, std::function<void(int, const QString &)> onDone);
    void loadSettings();
    void saveSettings() const;
    void applyTimers();
    void sampleCpuAndNet();

    QString m_homeDir;
    bool m_scanning = false;
    bool m_cleaning = false;
    bool m_runningCommand = false;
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
    double m_cpuUsedPercent = 0.0;
    QString m_cpuTempText = "--";
    QString m_cpuModel;
    QString m_kernelVersion;
    double m_gpuUsedPercent = 0.0;
    QString m_gpuSummary = "--";
    QString m_gpuVramSummary = "--";
    QString m_netDownText = "0 B/s";
    QString m_netUpText = "0 B/s";
    QVariantList m_diskPartitions;
    QVariantList m_listeningPorts;
    int m_pendingUpdates = -1;
    QVariantList m_topProcesses;
    QStringList m_failedUnits;
    int m_healthScore = 100;

    quint64 m_prevCpuTotal = 0;
    quint64 m_prevCpuIdle = 0;
    quint64 m_prevNetRx = 0;
    quint64 m_prevNetTx = 0;
    qint64 m_prevNetMs = 0;

    // Settings
    QString m_settingsFile;
    QString m_uiLanguage;
    QString m_wallpaperPath;
    QVariantList m_wallpaperPresets;
    double m_glassOpacity = 0.56;
    double m_bgDim = 0.40;
    int m_autoScanMinutes = 60;
    int m_refreshIntervalSec = 5;
    QString m_monitorPage = "overview";
    QSet<QString> m_pendingQueries;
    bool m_periodicMonitoring = false;
    QTimer m_healthTimer;
    QTimer m_autoScanTimer;

    QVariantList m_startupItems;
    bool m_scanningDuplicates = false;
    QVariantList m_duplicateGroups;
    qint64 m_duplicateSavingsBytes = 0;
    QVariantList m_installedApps;
    QVariantList m_privacyItems;
};
