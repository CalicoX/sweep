#include <QDir>
#include <QFile>
#include <QFontDatabase>
#include <QFontInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalServer>
#include <QLocalSocket>
#include <QQmlApplicationEngine>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQuickItem>
#include <QQuickStyle>
#include <QtQuickTest/quicktest.h>
#include <QQuickWindow>
#include <QRawFont>
#include <QRegularExpression>
#include <QTemporaryDir>
#include <QTextLayout>
#include <QtTest>
#include <QtTest/qtestwheel.h>
#include <memory>

#include "backend.h"
#include "localapps.h"
#include "sceneitem.h"
#include "flowitem.h"
#include "navigationicons.h"
#include "theme.h"
#include "translator.h"

namespace {

bool write(const QString &path, const QByteArray &contents) {
    QFile file(path);
    return file.open(QIODevice::WriteOnly) && file.write(contents) == contents.size();
}

bool writeTool(const QTemporaryDir &tools, const QString &name, const QByteArray &body) {
    const auto path = tools.filePath(name);
    return write(path, "#!/bin/sh\nset -eu\n" + body)
        && QFile::setPermissions(path, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
}

int lines(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll().count('\n') : 0;
}

// The window's item with this objectName. What a Repeater, ListView or Loader
// makes isn't a QObject child of the window, so findChild never finds it; walk
// the items instead. Popups aren't items: find those with findChild.
QQuickItem *item(QQuickItem *from, const QString &name) {
    for (auto *child : from->childItems()) {
        if (child->objectName() == name)
            return child;
        if (auto *found = item(child, name))
            return found;
    }
    return nullptr;
}

// A hyprctl that answers with response.json beside it and counts its calls.
QString fakeHyprctl(const QString &directory) {
    const QString command = directory + "/hyprctl";
    write(command, "#!/bin/bash\necho >> '" + directory.toUtf8() + "/calls'\ncat '" + directory.toUtf8()
                       + "/response.json'\n");
    QFile::setPermissions(command, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    return command;
}

QJsonObject readCatalog(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject();
}

// The placeholders in a text, sorted: %1 to %99, and the count (%n, %Ln).
QStringList placeholders(const QString &text) {
    static const QRegularExpression placeholder("%L?(?:[1-9][0-9]?|n)");
    QStringList found;
    for (auto it = placeholder.globalMatch(text); it.hasNext();)
        found << it.next().captured();
    found.sort();
    return found;
}

// Every text the sources hand to qsTr() or tr(), and whether a call passes it
// a count. It walks the code a token at a time, so a string never hides a
// comment or the other way round, C++'s adjacent literals join, and QML's
// single quotes count. A text that isn't a literal can't be in a catalog.
QMap<QString, bool> translatables(const QString &folder, QStringList *problems) {
    QMap<QString, bool> found;
    for (const QFileInfo &info : QDir(folder).entryInfoList({"*.qml", "*.js", "*.cpp", "*.h"}, QDir::Files)) {
        QFile file(info.filePath());
        if (!file.open(QIODevice::ReadOnly))
            continue;
        const QString code = QString::fromUtf8(file.readAll());
        qsizetype i = 0;
        auto literal = [&](QString *text) {
            const QChar quote = code[i++];
            for (; i < code.size() && code[i] != quote; ++i) {
                if (code[i] == '\\' && i + 1 < code.size()) {
                    const QChar escaped = code[++i];
                    const int digits = escaped == 'u' ? 4 : escaped == 'x' ? 2 : 0;
                    bool hex = false;
                    const ushort unit = code.mid(i + 1, digits).toUShort(&hex, 16);
                    if (digits && hex) {
                        *text += QChar(unit);
                        i += digits;
                    } else {
                        *text += escaped == 'n' ? QChar('\n') : escaped == 't' ? QChar('\t') : escaped;
                    }
                } else {
                    *text += code[i];
                }
            }
            ++i;
        };
        auto skipSpace = [&] {
            while (i < code.size() && code[i].isSpace())
                ++i;
        };
        while (i < code.size()) {
            const QChar c = code[i];
            if (code.mid(i, 2) == "//") {
                i = code.indexOf('\n', i);
                if (i < 0)
                    break;
            } else if (code.mid(i, 2) == "/*") {
                i = code.indexOf("*/", i + 2);
                if (i < 0)
                    break;
                i += 2;
            } else if (c == '"' || c == '\'') {
                QString skipped;
                literal(&skipped);
            } else if (c.isLetter() || c == '_') {
                const qsizetype start = i;
                while (i < code.size() && (code[i].isLetterOrNumber() || code[i] == '_'))
                    ++i;
                const QString word = code.mid(start, i - start);
                skipSpace();
                if ((word != "qsTr" && word != "tr") || i >= code.size() || code[i] != '(')
                    continue;
                ++i;
                skipSpace();
                if (i >= code.size() || (code[i] != '"' && code[i] != '\'')) {
                    *problems << info.fileName() + ": not a literal: " + code.mid(start, 40);
                    continue;
                }
                QString text;
                do {
                    literal(&text);
                    skipSpace();
                } while (i < code.size() && code[i] == '"');
                // The arguments after the text, to the call's closing parenthesis.
                int depth = 0, commas = 0;
                while (i < code.size()) {
                    const QChar d = code[i];
                    if (d == '"' || d == '\'') {
                        QString skipped;
                        literal(&skipped);
                        continue;
                    }
                    if (d == '(' || d == '[' || d == '{')
                        ++depth;
                    else if ((d == ')' || d == ']' || d == '}') && depth-- == 0)
                        break;
                    else if (d == ',' && depth == 0)
                        ++commas;
                    ++i;
                }
                found[text] = found.value(text) || commas >= 2;
            } else {
                ++i;
            }
        }
    }
    return found;
}

} // namespace

class SweepTests : public QObject {
    Q_OBJECT

private slots:
    void initTestCase() {
        QQuickWindow::setDefaultAlphaBuffer(true);
        QQuickStyle::setStyle("Material");
        QGuiApplication::setFont(Theme::interfaceFont());
        qmlRegisterType<SceneItem>("Sweep.Graphics", 1, 0, "SceneView");
        qmlRegisterType<FlowItem>("Sweep.Graphics", 1, 0, "FlowView");
    }

    void navigationIconsPreserveAlphaAndColor() {
        NavigationIcons icons;
        for (const QString &name : QStringList{"overview", "cleanup", "disk", "duplicates", "files",
                                               "store", "apps", "updates", "startup", "privacy", "health", "settings"}) {
            const auto color = icons.requestImage(name, nullptr, {});
            const auto gray = icons.requestImage("gray/" + name, nullptr, {});
            QCOMPARE(color.size(), QSize(96,96));
            QCOMPARE(gray.size(), color.size());
            QVERIFY(gray.allGray());
            QVERIFY(!color.allGray());
            QVERIFY(color.hasAlphaChannel());
            QCOMPARE(color.createAlphaMask(), gray.createAlphaMask());
            QVERIFY(qAlpha(color.pixel(0,0)) < 10);
        }
    }

    void formatBytesHandlesUnits() {
        QCOMPARE(Backend::formatBytes(0), QString("0 B"));
        QCOMPARE(Backend::formatBytes(512), QString("512 B"));
        QCOMPARE(Backend::formatBytes(2048), QString("2.0 KB"));
        QCOMPARE(Backend::formatBytes(5LL * 1024 * 1024), QString("5.0 MB"));
        QCOMPARE(Backend::formatBytes(3LL * 1024 * 1024 * 1024), QString("3.0 GB"));
    }

    void parseMemInfoCalculatesUsageAndSwap() {
        const QString sample =
            "MemTotal:       16384000 kB\n"
            "MemFree:         2048000 kB\n"
            "MemAvailable:    8192000 kB\n"
            "SwapTotal:       4096000 kB\n"
            "SwapFree:        3072000 kB\n";
        const QVariantMap m = Backend::parseMemInfo(sample);
        QCOMPARE(m["usedBytes"].toLongLong(), 8192000LL * 1024);
        QCOMPARE(m["swapUsedBytes"].toLongLong(), 1024000LL * 1024);
        QCOMPARE(qRound(m["usedPercent"].toDouble()), 50);
    }

    void parseTopProcessesAndFailedUnits() {
        const QString ps =
            "  PID USER       RSS %CPU COMMAND\n"
            " 1234 stillpilot 524288 12.5 firefox\n"
            " 5678 stillpilot 262144  2.1 code\n";
        const QVariantList procs = Backend::parseTopProcesses(ps, 5);
        QCOMPARE(procs.size(), 2);
        QCOMPARE(procs.at(0).toMap()["pid"].toInt(), 1234);
        QCOMPARE(procs.at(0).toMap()["name"].toString(), QString("firefox"));
        QCOMPARE(procs.at(0).toMap()["rssText"].toString(), QString("512 MB"));

        const QString failed = "● foo.service loaded failed failed Foo Service\nbar.timer loaded failed failed Bar\n";
        QCOMPARE(Backend::parseFailedUnits(failed), (QStringList{"foo.service", "bar.timer"}));
    }

    void parseJournalUsageAndSafetyGuard() {
        QCOMPARE(Backend::parseJournalUsageBytes("Archived and active journals take up 176.7M in the file system."),
                 static_cast<qint64>(std::llround(176.7 * 1024 * 1024)));

        QTemporaryDir home;
        QVERIFY(Backend::isSafeUserCachePath(home.path() + "/.cache/yay", home.path()));
        QVERIFY(!Backend::isSafeUserCachePath(home.path() + "/.cache", home.path()));
        QVERIFY(!Backend::isSafeUserCachePath(home.path() + "/Documents", home.path()));
        QVERIFY(!Backend::isSafeUserCachePath("/var/cache/pacman/pkg", home.path()));
    }

    void scanAndCleanTempCacheDirectory() {
        QTemporaryDir home;
        QDir root(home.path());
        const QString preview = root.filePath(".cache/thumbnails/normal/0123456789abcdef0123456789abcdef.png");
        QVERIFY(root.mkpath(".cache/thumbnails/normal"));
        QVERIFY(write(preview, QByteArray(2048, 'y')));
        QVERIFY(write(root.filePath(".cache/thumbnails/normal/holiday.png"), "original"));
        for (const auto &folder : {"yay", "uv", "mise", "omarchy", "chromium", "electron"}) {
            const auto cache = QStringLiteral(".cache/") + folder;
            QVERIFY(root.mkpath(cache));
            QVERIFY(write(root.filePath(cache + "/sample.bin"), QByteArray(4096, 'x')));
        }

        Backend backend(home.path());
        backend.startScan();
        QTRY_VERIFY_WITH_TIMEOUT(backend.hasScanned() && !backend.scanning(), 10000);
        QCOMPARE(backend.totalReclaimableBytes(), 6 * 4096 + 2048);
        QCOMPARE(backend.selectedReclaimableBytes(), 2048);
        QCOMPARE(backend.cleanupItems().first().toMap().value("id").toString(), "thumbnails");
        for (const auto &item : backend.cleanupItems()) {
            const auto map = item.toMap();
            QCOMPARE(map["selected"].toBool(), map["impact"] == "low");
            QCOMPARE(map["systemOnly"].toBool(), map["impact"] == "system");
        }
        backend.toggleCleanupItem("yay", true);
        backend.toggleCleanupItem("browsers", true);
        backend.toggleCleanupItem("journal", true);
        backend.toggleCleanupItem("pacman", true);
        QCOMPARE(backend.selectedReclaimableBytes(), 2048 + 8192);
        backend.selectLowImpactOnly(false);
        QCOMPARE(backend.selectedReclaimableBytes(), 0);
        backend.selectLowImpactOnly(true);
        QCOMPARE(backend.selectedReclaimableBytes(), 2048);
        backend.setReviewingCleanup(true);
        backend.startScan();
        backend.toggleCleanupItem("uv", true);
        backend.selectLowImpactOnly(false);
        backend.cleanSelected();
        QVERIFY(!backend.scanning() && !backend.cleaning());
        QCOMPARE(backend.selectedReclaimableBytes(), 2048);
        backend.setReviewingCleanup(false);
        backend.cleanSelected();
        QTRY_VERIFY_WITH_TIMEOUT(!backend.cleaning(), 5000);
        QCOMPARE(backend.lastCleanedBytes(), 2048);
        QVERIFY(!QFileInfo::exists(preview));
        QVERIFY(QFileInfo::exists(root.filePath(".cache/thumbnails/normal/holiday.png")));
        QVERIFY(QFileInfo::exists(root.filePath(".cache/yay/sample.bin")));
        QCOMPARE(backend.totalReclaimableBytes(), 6 * 4096);
        backend.selectLowImpactOnly(true);
        QCOMPARE(backend.selectedReclaimableBytes(), 0);
    }

    void neverWipeChangedCachesOrRedirectedDirectories() {
        QTemporaryDir home;
        QDir root(home.path());
        QVERIFY(root.mkpath("Documents"));
        QVERIFY(write(root.filePath("Documents/notes"), "notes"));
        QVERIFY(root.mkpath(".cache/uv"));
        QVERIFY(root.mkpath(".cache/mise"));
        QVERIFY(write(root.filePath(".cache/uv/old"), "old"));
        QVERIFY(write(root.filePath(".cache/mise/data"), "abc"));
        QVERIFY(QFile::link(root.filePath("Documents"), root.filePath(".cache/yay")));
        QVERIFY(!Backend::isSafeUserCachePath(root.filePath(".cache/yay/notes"), home.path()));
        Backend backend(home.path());
        backend.startScan();
        QTRY_VERIFY_WITH_TIMEOUT(!backend.scanning(), 10000);
        QCOMPARE(backend.totalReclaimableBytes(), 6);
        QCOMPARE(backend.selectedReclaimableBytes(), 0);
        backend.toggleCleanupItem("uv", true);
        backend.toggleCleanupItem("mise", true);
        QVERIFY(write(root.filePath(".cache/uv/new"), "changed after scanning"));
        QVERIFY(root.rename(".cache/mise", ".cache/original"));
        QVERIFY(QFile::link(root.filePath("Documents"), root.filePath(".cache/mise")));
        backend.cleanSelected();
        QVERIFY(!backend.cleaning());
        QVERIFY(backend.statusIsError());
        QCOMPARE(backend.selectedReclaimableBytes(), 6);
        backend.cleanSelected(true);
        QTRY_VERIFY(!backend.cleaning());
        QVERIFY(backend.statusIsError());
        QCOMPARE(backend.lastCleanedBytes(), 0);
        QCOMPARE(backend.selectedReclaimableBytes(), 0);
        QVERIFY(QFileInfo::exists(root.filePath("Documents/notes")));
        QVERIFY(QFileInfo::exists(root.filePath(".cache/uv/new")));
        QVERIFY(QFileInfo::exists(root.filePath(".cache/uv/old")));
        QVERIFY(QFileInfo::exists(root.filePath(".cache/original/data")));
    }

    void privacyCleanupLeavesFilesAndRedirectedTrashAlone() {
        QTemporaryDir home;
        const QDir root(home.path());
        QVERIFY(root.mkpath(".local/share/Trash"));
        QVERIFY(root.mkpath("Documents"));
        QVERIFY(write(root.filePath("Documents/notes"), "keep"));
        QVERIFY(write(root.filePath(".local/share/recently-used.xbel"), "history"));
        QVERIFY(QFile::link(root.filePath("Documents"), root.filePath(".local/share/Trash/files")));
        Backend backend(home.path());
        backend.cleanPrivacyItem("recent");
        QVERIFY(!QFileInfo::exists(root.filePath(".local/share/recently-used.xbel")));
        backend.cleanPrivacyItem("trash");
        QVERIFY(backend.statusIsError());
        QVERIFY(QFileInfo::exists(root.filePath("Documents/notes")));
    }

    void storeInstallsOnlyCatalogPackages() {
        QTemporaryDir tools;
        QVERIFY(tools.isValid());
        QVERIFY(writeTool(tools, "pacman", R"sh(test "$*" = "-Ss --color never"
cd "$(dirname "$0")"
echo 'core/example 1.0 [installed: 0.9]'
echo '    An installed tool'
echo 'private/untrusted 1'
echo '    Not in the store'
echo 'extra/-bad 1'
echo '    Invalid option'
echo 'extra/cancel 2.0'
echo '    Cancelled app'
echo 'extra/broken 3.0'
echo '    Broken app'
if test -f installed; then echo 'extra/editor 2 [installed]'; else echo 'extra/editor 2'; fi
echo '    Text processor'
)sh"));
        QVERIFY(writeTool(tools, "pkexec", R"sh(cd "$(dirname "$0")"
echo "$*" >> attempts
test "$1" = "--disable-internal-agent"
test "$2" = "$PWD/pacman"
test "$3 $4 $5" = "-S --needed --noconfirm"
test "$#" = 6
case "$6" in
  extra/cancel) exit 126 ;;
  extra/broken) echo 'error' >&2; exit 1 ;;
  extra/editor) touch installed ;;
  *) exit 99 ;;
esac
)sh"));
        AppStore store(tools.path());
        QSignalSpy done(&store, &AppStore::finished);
        store.refresh();
        QTRY_VERIFY(!store.loading());
        QCOMPARE(store.count(), 4);
        QCOMPARE(store.search("", {}).size(), store.count());
        QCOMPARE(store.categoryItems("utilities").size(), 4);
        const auto matches = store.search("PROCESSOR", {});
        QCOMPARE(matches, QStringList{"editor"});
        for (auto name : {"example", "untrusted", "-bad", "editor; touch foo", "extra/editor"})
            store.install(name);
        QVERIFY(store.installing().isEmpty());
        for (auto name : {"cancel", "broken", "editor"}) {
            store.install(name);
            QCOMPARE(store.installing(), QString(name));
            store.install("editor");
            QTRY_VERIFY(store.installing().isEmpty() && !store.loading());
            QCOMPARE(done.size(), 1);
            QCOMPARE(done.takeFirst().at(1).toBool(), QString(name) != "editor");
        }
        QCOMPARE(lines(tools.filePath("attempts")), 3);
        const auto picks = store.search("", {"editor"});
        QVERIFY(store.details(picks.first())["installed"].toBool());
        AppStore missing(tools.filePath("missing"));
        missing.refresh();
        QTRY_VERIFY(!missing.loading());
        QCOMPARE(missing.count(), 0);
    }

    void interactiveUpgradeVerifiesAfterTerminalExits() {
        QTemporaryDir tools;
        QVERIFY(writeTool(tools, "checkupdates", "test ! -e done || exit 2\necho 'sample 1 -> 2'\n"));
        QVERIFY(writeTool(tools, "omarchy", R"sh(test "$*" = "update -y"
sleep 0.4
touch done
)sh"));
        QVERIFY(writeTool(tools, "xdg-terminal-exec", R"sh(shift
"$@" &
)sh"));
        SoftwareUpdates updates(tools.path(), tools.path());
        updates.refresh();
        QTRY_VERIFY(!updates.checking());
        QCOMPARE(updates.pending(), 1);
        updates.upgrade("system");
        QVERIFY(updates.upgrading());
        QTRY_VERIFY(!updates.upgrading() && !updates.checking());
        QCOMPARE(updates.pending(), 0);
        QVERIFY(!updates.failed());
    }

    void upgradeChecksAreNoninteractiveAndFailClosed() {
        QTemporaryDir tools;
        QVERIFY(writeTool(tools, "checkupdates", R"(test "$*" = "--nocolor"
test -d "$CHECKUPDATES_DB"
test ! -e done || exit 2
echo 'sample 1.0-1 -> 2.0-2'
)"));
        QVERIFY(writeTool(tools, "omarchy", "exit 99\n"));
        QVERIFY(writeTool(tools, "omarchy-sudo-passwordless", R"(test "$*" = "--active"
test -f allowed
)"));
        QVERIFY(writeTool(tools, "systemd-run", "echo \"$*\" >> calls\ntouch done\n"));
        SoftwareUpdates updates(tools.path(), tools.path());
        const auto system = [&updates] { return updates.sources().first().toMap(); };
        updates.refresh();
        QTRY_VERIFY(!updates.checking());
        QCOMPARE(updates.pending(), 1);
        QVERIFY(!system()["authorized"].toBool());
        QCOMPARE(system()["items"].toList().first().toMap()["to"].toString(), "2.0-2");
        QVERIFY(writeTool(tools, "xdg-terminal-exec", R"sh(test "$1" = "--"
shift
echo launched >> terminals
exec "$@"
)sh"));
        QVERIFY(!QFileInfo::exists(tools.filePath("terminals")));
        updates.upgrade("system");
        updates.upgrade("system");
        QTRY_VERIFY(!updates.upgrading());
        QCOMPARE(lines(tools.filePath("terminals")), 1);
        QCOMPARE(system()["state"].toString(), "failed");
        QVERIFY(write(tools.filePath("allowed"), "yes"));
        updates.refresh();
        QTRY_VERIFY(!updates.checking());
        QVERIFY(system()["authorized"].toBool());
        QVERIFY(QFile::remove(tools.filePath("allowed")));
        updates.upgrade("system");
        QTRY_VERIFY(!updates.upgrading());
        QCOMPARE(lines(tools.filePath("terminals")), 2);
        QCOMPARE(system()["state"].toString(), "failed");
        QVERIFY(!QFileInfo::exists(tools.filePath("calls")));

        QVERIFY(write(tools.filePath("allowed"), "yes"));
        updates.refresh();
        QTRY_VERIFY(!updates.checking());
        updates.upgrade("system");
        updates.upgrade("system");
        QTRY_VERIFY(!updates.upgrading() && !updates.checking());
        QCOMPARE(lines(tools.filePath("calls")), 1);
        QFile log(tools.filePath("calls"));
        QVERIFY(log.open(QIODevice::ReadOnly));
        const auto command = log.readAll();
        QVERIFY(command.contains("--no-ask-password"));
        QVERIFY(command.contains("--setenv=OMARCHY_UPDATE_UNATTENDED=1"));
        QVERIFY(command.endsWith("/omarchy update -y\n"));
        QCOMPARE(updates.pending(), 0);
        QCOMPARE(system()["state"].toString(), "current");
        QVERIFY(system()["installed"].toBool());

        // A program returning success without installing anything must
        // not produce a green success message after verification.
        QVERIFY(writeTool(tools, "checkupdates", "echo 'same 1 -> 2'\n"));
        updates.refresh();
        QTRY_VERIFY(!updates.checking());
        updates.upgrade("system");
        QTRY_VERIFY(!updates.upgrading() && !updates.checking());
        QCOMPARE(system()["state"].toString(), "remaining");
        QCOMPARE(updates.pending(), 1);
        QVERIFY(updates.failed());

        QVERIFY(writeTool(tools, "checkupdates", "exit 1\n"));
        updates.refresh();
        QTRY_VERIFY(!updates.checking());
        QVERIFY(updates.failed());
        QCOMPARE(system()["state"].toString(), "error");
        QVERIFY(writeTool(tools, "checkupdates", "echo broken\n"));
        updates.refresh();
        QTRY_VERIFY(!updates.checking());
        QVERIFY(updates.failed());
        QVERIFY(QFile::remove(tools.filePath("checkupdates")));
        updates.refresh();
        QTRY_VERIFY(!updates.checking());
        QVERIFY(updates.failed());
    }

    void userUpgradesStayInScope() {
        QTemporaryDir tools;
        QVERIFY(writeTool(tools, "checkupdates", "exit 2\n"));
        QVERIFY(writeTool(tools, "mise", R"(if [ "$1" = outdated ]; then
  test "$*" = "outdated --global --json"
  if [ -e installed ]; then echo '{}'; else
    echo '{"node":{"current":"20.1","latest":"20.3"},"go":{"current":null,"latest":"1"}}'
  fi
else
  test "$*" = "upgrade --global --yes --no-prune -- node"
  echo node >> calls
  touch installed
fi
)"));
        QVERIFY(writeTool(tools, "flatpak", R"(if [ "$1" = remote-ls ]; then
  test "$*" = "remote-ls --user --updates --columns=ref,version"
  printf 'org.example.App/x86_64/stable\t2.0\n'
else
  test "$*" = "update --user --noninteractive -y -- org.example.App/x86_64/stable"
  echo flatpak >> calls
  exit 1
fi
)"));
        SoftwareUpdates updates(tools.path(), tools.path());
        updates.refresh();
        QTRY_VERIFY(!updates.checking());
        QCOMPARE(updates.pending(), 2);
        updates.upgrade("invalid");
        QVERIFY(!updates.upgrading());
        updates.upgrade("mise");
        updates.upgrade("flatpak");
        updates.refresh();
        QTRY_VERIFY(!updates.upgrading() && !updates.checking());
        QCOMPARE(updates.pending(), 1);
        QCOMPARE(lines(tools.filePath("calls")), 1);
        QVERIFY(!updates.failed());
        updates.upgrade("flatpak");
        QTRY_VERIFY(!updates.upgrading());
        QVERIFY(updates.failed());
        QCOMPARE(lines(tools.filePath("calls")), 2);
        QCOMPARE(updates.sources().last().toMap()["state"].toString(), "failed");
    }

    void healthScoreReflectsPressure() {
        QCOMPARE(Backend::computeHealthScore(40.0, 50.0, 100LL * 1024 * 1024, 0), 100);
        QVERIFY(Backend::computeHealthScore(92.0, 95.0, 25LL * 1024 * 1024 * 1024, 2) < 50);
    }

    void desktopEntryParseAndToggleHidden() {
        const QString desktop = "[Desktop Entry]\nName=FooApp\nExec=foo --tray\nComment=Helper\n";
        const QVariantMap entry = Backend::parseDesktopEntry(desktop, "/tmp/foo.desktop");
        QCOMPARE(entry["name"].toString(), QString("FooApp"));
        QCOMPARE(entry["enabled"].toBool(), true);

        const QString hidden = Backend::setDesktopHidden(desktop, true);
        QCOMPARE(Backend::parseDesktopEntry(hidden, "/tmp/foo.desktop")["enabled"].toBool(), false);

        const QString shown = Backend::setDesktopHidden(hidden, false);
        QCOMPARE(Backend::parseDesktopEntry(shown, "/tmp/foo.desktop")["enabled"].toBool(), true);
    }

    void duplicateGroupsFindsIdenticalFiles() {
        QTemporaryDir dir;
        const QByteArray payload(2048, 'Z');
        QVERIFY(write(dir.filePath("a.bin"), payload));
        QVERIFY(write(dir.filePath("b.bin"), payload));
        QVERIFY(write(dir.filePath("unique.bin"), QByteArray(2048, 'Q')));

        const QVariantList groups = Backend::findDuplicateGroups(dir.path(), 1024);
        QCOMPARE(groups.size(), 1);
        QCOMPARE(groups.first().toMap()["files"].toList().size(), 2);
        QCOMPARE(groups.first().toMap()["savingsBytes"].toLongLong(), 2048LL);
    }

    void parsePacmanAppsCountsResidueDirs() {
        QTemporaryDir home;
        QVERIFY(QDir(home.path()).mkpath(".config/demo"));
        QVERIFY(QDir(home.path()).mkpath(".cache/demo"));
        const QString out = "demo\t10485760\tDemo app\nother\t2048\tOther tool\n";
        const QVariantList apps = Backend::parsePacmanApps(out, home.path());
        QCOMPARE(apps.size(), 2);
        QCOMPARE(apps.at(0).toMap()["name"].toString(), QString("demo"));
        QCOMPARE(apps.at(0).toMap()["residueCount"].toInt(), 2);
        QVERIFY(!apps.at(0).toMap()["removable"].toBool());
        QVERIFY(QDir(home.path()).mkpath("usr/share/applications"));
        const QByteArray entry = "[Desktop Entry]\nType=Application\nName=Demo\nExec=demo\nCategories=Graphics;\n";
        for (auto file : {"blender", "vlc", "fake", "settings"})
            QVERIFY(write(home.filePath("usr/share/applications/" + QString(file) + ".desktop"), entry));
        const auto eligible = Backend::ordinaryApps(
            "blender /usr/share/applications/blender.desktop\n"
            "linux /usr/share/applications/fake.desktop\n"
            "unverified /usr/share/applications/tools.desktop\n"
            "gnome-keyring /usr/share/applications/settings.desktop\n"
            "vlc /usr/share/applications/vlc.desktop\n"
            "vlc /usr/lib/systemd/system/example.service\n"
            "krita /usr/bin/krita\n", home.path());
        QCOMPARE(eligible, QSet<QString>{"blender"});
        Backend backend(home.path());
        backend.uninstallPackage("linux");
        QVERIFY(!backend.runningCommand());
        QVERIFY(backend.statusIsError());
    }

    void desktopSourcesAreSeparatedAndRevalidated() {
        QTemporaryDir home;
        const auto launchers = home.filePath(".local/share/applications/");
        QVERIFY(QDir().mkpath(launchers));
        QVERIFY(QDir().mkpath(home.filePath("Applications")));
        QVERIFY(QDir().mkpath(home.filePath(".local/opt/demo")));
        const auto image = home.filePath("Applications/My App.AppImage");
        QVERIFY(write(image, QByteArray::fromHex("7f454c460201010041490200")));
        const auto binary = home.filePath(".local/opt/demo/demo");
        QVERIFY(write(binary, "test"));
        QVERIFY(QFile::setPermissions(binary, QFile::ReadOwner | QFile::ExeOwner));
        auto launch = [&](QString file, QString exec, QString other = {}) {
            return write(launchers + file + ".desktop", ("[Desktop Entry]\nType=Application\nName=Demo\nExec=" +
                         exec + "\n" + other).toUtf8());
        };
        QVERIFY(launch("app", "\"" + image + "\" %U"));
        QVERIFY(launch("alias", "\"" + image + "\"", "NoDisplay=true\n"));
        QVERIFY(launch("demo", binary));
        QVERIFY(launch("web", "omarchy-launch-webapp https://example.org"));
        QVERIFY(launch("system", home.filePath(".local/bin/sweep"), "Categories=System;\n"));
        QVERIFY(launch("project", home.filePath("Development/test/bin/program")));
        const auto entries = LocalApps::scan(home.path());
        QCOMPARE(entries.size(), 5);
        QSet<QString> ids;
        QVariantMap web;
        for (const auto &value : entries) {
            const auto app = value.toMap();
            ids.insert(app["id"].toString());
            const auto paths = app["paths"].toStringList();
            if (app["source"] == "Web") web = app;
            if (app["source"] == "AppImage") {
                QCOMPARE(paths.size(), 3);
                QVERIFY(paths.contains(image));
            }
            if (app["source"] == "Local") QVERIFY(paths.contains(home.filePath(".local/opt/demo")));
            if (paths.contains(launchers + "system.desktop")) QVERIFY(!app["removable"].toBool());
            QVERIFY(!paths.contains(home.filePath("Development/test/bin/program")));
        }
        QCOMPARE(ids.size(), entries.size());
        QCOMPARE(web["paths"].toStringList(), QStringList{launchers + "web.desktop"});
        QVERIFY(launch("web", "omarchy-launch-webapp https://example.org/changed"));
        QVERIFY(!LocalApps::trash(home.path(), web));
        QVERIFY(QFileInfo::exists(launchers + "web.desktop"));
    }

    void localizedPackageDescriptions() {
        QCOMPARE(AppStore::chineseDescription("decoder", "QR code scanner and generator"), QString("扫描和生成二维码"));
        QVERIFY(AppStore::chineseDescription("decoder", "Changed description").isEmpty());
    }

    void themeFallsBack() {
        QTemporaryDir dir;
        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#FFD60A"));
        QCOMPARE(theme.accentForeground(), QColor("black"));
        QVERIFY(!theme.light());
        QCOMPARE(theme.radius(), 0);
    }

    void themeReadsThePalette() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("theme"));
        QVERIFY(write(dir.path() + "/theme/colors.toml", "mode = \"light\"\n"
                                                         "theme_type = \"dark\"\n"
                                                         "accent = \"#112233\"\n"
                                                         "bg = #fafafa # paper\n"
                                                         "foreground = '#202020'\n"
                                                         "color1 = \"#aa0000\"\n"));

        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#112233"));
        QCOMPARE(theme.accentForeground(), QColor("white"));
        QCOMPARE(theme.background(), QColor("#fafafa"));
        QCOMPARE(theme.foreground(), QColor("#202020"));
        QCOMPARE(theme.colors().value("red").value<QColor>(), QColor("#aa0000"));
        QVERIFY(theme.light());
    }

    void themeAsksHyprlandAgainOnlyWhenItReloads() {
        // The fake Hyprland lives outside the theme directory, whose changes
        // the Theme also follows.
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));

        // Once on start, and once more when the event socket connects.
        Theme theme(dir.path(), nullptr, command, events.fullServerName());
        QTRY_VERIFY(events.hasPendingConnections());
        QLocalSocket *hyprland = events.nextPendingConnection();
        QTRY_COMPARE(lines(hypr.filePath("calls")), 2);
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":10}"));
        QTest::qWait(300);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        // Events arrive in pieces; only a whole configreloaded line counts.
        hyprland->write("activewindow>>kitty,~\nconfigrel");
        hyprland->flush();
        QTest::qWait(100);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        hyprland->write("oaded>>\n");
        QTRY_COMPARE(theme.radius(), 10);
        QCOMPARE(lines(hypr.filePath("calls")), 3);
    }

    void themeReachesHyprlandOnceItListens() {
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        Theme theme(dir.path(), nullptr, command, hypr.filePath("events.sock"));
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":8}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));
        QTRY_VERIFY_WITH_TIMEOUT(events.hasPendingConnections(), 5000);
        QTRY_COMPARE(theme.radius(), 8);
    }

    void translatorFallsBackToEnglish() {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("en"));
        QVERIFY(translator.translate("Main", "Save").isNull());
    }

    void translatorFollowsTheLanguageFile() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "pt-BR\n"));
        QVERIFY(write(dir.path() + "/pt.json", R"({"Save": "Guardar", "Open": "Abrir"})"));
        QVERIFY(write(dir.path() + "/pt-BR.json", R"({"Save": "Salvar"})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("pt-BR"));
        QCOMPARE(translator.translate("Main", "Save"), QString("Salvar"));
        QCOMPARE(translator.translate("Main", "Open"), QString("Abrir"));
        QVERIFY(translator.translate("Main", "Quit").isNull());
    }

    void translatorSeesAFirstPick() {
        // Before the first pick there is no ~/.config/omarchy to watch.
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/da.json", R"({"Save": "Gem"})"));
        Translator translator(dir.path() + "/omarchy/language", dir.path());
        QVERIFY(QDir(dir.path()).mkpath("omarchy"));
        QVERIFY(write(dir.path() + "/omarchy/language", "da\n"));
        QTRY_COMPARE(translator.translate("Main", "Save"), QString("Gem"));
    }

    void languageOverridePersistsAndRejoinsSystem() {
        QTemporaryDir home;
        const auto file = home.filePath("language");
        QVERIFY(write(file, "zh-CN"));
        Translator translator(file);
        QCOMPARE(translator.language(), QString("zh-CN"));
        {
            Backend prefs(home.path());
            connect(&prefs, &Backend::uiLanguageChanged, &translator, &Translator::setLanguageOverride);
            prefs.setUiLanguage("en");
            QCOMPARE(translator.language(), QString("en"));
            prefs.setUiLanguage("fr");
            QCOMPARE(prefs.uiLanguage(), QString("en"));
            prefs.setGlassOpacity(.61);
        }
        Backend restored(home.path());
        QCOMPARE(restored.uiLanguage(), QString("en"));
        QCOMPARE(restored.glassOpacity(), .61);
        QCOMPARE(Translator::readLanguage(file), QString("zh-CN"));
        connect(&restored, &Backend::uiLanguageChanged, &translator, &Translator::setLanguageOverride);
        QVERIFY(write(file, "da"));
        QTest::qWait(150);
        QCOMPARE(translator.language(), QString("en"));
        restored.setUiLanguage({});
        QCOMPARE(translator.language(), QString("da"));
        QVERIFY(write(file, "zh-CN"));
        QTRY_COMPARE(translator.language(), QString("zh-CN"));
        QVERIFY(Backend(home.path()).uiLanguage().isEmpty());
    }

    void graphiteSettingsSurviveAnUpgrade() {
        QTemporaryDir home;
        QVERIFY(QDir(home.path()).mkpath(".config/manager"));
        const QString path = home.filePath(".config/manager/settings.json");
        QVERIFY(write(path, R"({"wallpaperPath":"/old/picture.jpg","bgDim":0.78,"glassOpacity":0.84,"autoScanMinutes":0})"));
        Backend backend(home.path());
        QCOMPARE(backend.glassOpacity(), .84);
        QCOMPARE(backend.grainStrength(), .50);
        QCOMPARE(backend.autoScanMinutes(), 0);
        QSignalSpy settings(&backend, &Backend::settingsChanged);
        backend.setGrainStrength(-1);
        backend.setGrainStrength(0);
        QCOMPARE(settings.count(), 1);
        QCOMPARE(Backend(home.path()).grainStrength(), 0.0);
        backend.setGrainStrength(2);
        QCOMPARE(backend.grainStrength(), 1.0);
        QCOMPARE(backend.sidebarWidth(), Backend::sidebarDefault());
        backend.setSidebarWidth(-1);
        QCOMPARE(backend.sidebarWidth(), Backend::sidebarMin());
        backend.setSidebarWidth(4096);
        QCOMPARE(backend.sidebarWidth(), Backend::sidebarMax());
        backend.setSidebarWidth(254);
        backend.setSidebarCollapsed(true);
        backend.setGrainStrength(.37);
        backend.setUiLanguage("en");
        Backend restored(home.path());
        QCOMPARE(restored.glassOpacity(), .84);
        QCOMPARE(restored.grainStrength(), .37);
        QCOMPARE(restored.sidebarWidth(), 254);
        QVERIFY(restored.sidebarCollapsed());
        QCOMPARE(restored.uiLanguage(), QString("en"));
        QCOMPARE(readCatalog(path).value("wallpaperPath").toString(), QString("/old/picture.jpg"));
    }

    void translatorPicksPluralForms() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "ru\n"));
        QVERIFY(write(dir.path() + "/en.json", R"({"%n clips": {"one": "%n clip", "other": "%n clips"},
                                                   "%n files": {"one": "%n file", "other": "%n files"}})"));
        QVERIFY(write(dir.path() + "/ru.json", R"({"%n clips": {"one": "%n клип", "few": "%n клипа", "many": "%n клипов", "other": "%n клипа"}})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 21), QString("%n клип"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 22), QString("%n клипа"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 25), QString("%n клипов"));
        // An untranslated counted string falls back to English, with English rules.
        QCOMPARE(translator.translate("Main", "%n files", nullptr, 21), QString("%n files"));
    }

    void englishCatalogListsEveryString() {
        // en.json is what translators work from: every text the sources
        // translate is in it, as itself or, when counted, as its English
        // plural forms, and nothing else is.
        const QString sources = QFileInfo(QFINDTESTDATA("../src/Main.qml")).absolutePath();
        QStringList problems;
        const QMap<QString, bool> used = translatables(sources, &problems);
        const QJsonObject english = readCatalog(sources + "/i18n/en.json");
        for (auto it = used.begin(); it != used.end(); ++it) {
            const QJsonValue value = english.value(it.key());
            if (value.isUndefined())
                problems << "missing from en.json: " + it.key();
            else if (it.value() && (value.toObject().keys() != QStringList{"one", "other"}
                                    || value.toObject().value("other").toString() != it.key()))
                problems << "counted, so needs its one and other forms: " + it.key();
            else if (!it.value() && value.toString() != it.key())
                problems << "should be itself: " + it.key();
        }
        for (const QString &key : english.keys())
            if (!used.contains(key))
                problems << "in en.json but no source translates it: " + key;
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void catalogsMatchTheEnglishOne() {
        // A catalog may lack a string (it shows in English meanwhile), but what
        // it has translates something in en.json, with the same placeholders,
        // and a counted string has every form its language uses.
        const QString folder = QFileInfo(QFINDTESTDATA("../src/i18n/en.json")).absolutePath();
        const QJsonObject english = readCatalog(folder + "/en.json");
        QStringList problems;
        for (const QFileInfo &file : QDir(folder).entryInfoList({"*.json"}, QDir::Files)) {
            const QString code = file.completeBaseName();
            const QJsonObject catalog = readCatalog(file.filePath());
            if (catalog.isEmpty())
                problems << code + ": not a JSON object, or empty";
            // Some languages reach a form only at a million ("many" in French).
            QSet<QString> categories{"other", Translator::pluralCategory(code, 1000000)};
            for (long long n = 0; n <= 1000; ++n)
                categories << Translator::pluralCategory(code, n);
            for (auto it = catalog.begin(); it != catalog.end(); ++it) {
                const QString where = code + ": " + it.key() + ": ";
                const QJsonValue source = english.value(it.key());
                if (source.isUndefined()) {
                    problems << where + "not in en.json";
                } else if (source.isString()) {
                    if (!it.value().isString() || it.value().toString().isEmpty())
                        problems << where + "needs a translation";
                    else if (placeholders(it.value().toString()) != placeholders(it.key()))
                        problems << where + "has other placeholders than the English";
                } else {
                    const QJsonObject forms = it.value().toObject();
                    const QStringList wanted = placeholders(source.toObject().value("other").toString());
                    for (const QString &category : categories)
                        if (forms.value(category).toString().isEmpty())
                            problems << where + "needs its " + category + " form";
                    // A form other than "other" may say its number in words.
                    for (auto form = forms.begin(); form != forms.end(); ++form) {
                        const QStringList has = placeholders(form.value().toString());
                        QStringList needed = wanted;
                        if (form.key() != "other")
                            needed.removeIf([&](const QString &p) { return p.endsWith('n') && !has.contains(p); });
                        if (has != needed)
                            problems << where + form.key() + " has other placeholders than the English";
                    }
                }
            }
        }
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void sceneAssetsAndModes() {
        QVERIFY(QFile(":/scene.bin").size() > 0);
        QVERIFY(QFile(":/frost.frag.qsb").size() > 0);
        QVERIFY(QFile(":/modal.frag.qsb").size() > 0);
        QVERIFY(!QImage(":/grain.pgm").isNull());
        QQmlEngine engine;
        QQmlComponent component(&engine, QUrl("qrc:/ThreeScene.qml"));
        QVERIFY2(component.isReady(), qPrintable(component.errorString()));
        QQuickWindow window;
        window.resize(510, 194);
        std::unique_ptr<QQuickItem> stage(qobject_cast<QQuickItem *>(component.create()));
        QVERIFY(stage);
        stage->setParentItem(window.contentItem());
        stage->setSize(window.size());
        stage->setProperty("paused", true);
        auto *view = item(stage.get(), "sceneView");
        QVERIFY(view);
        const QVariantMap sample{
            {"title", "Test"}, {"subtitle", "Sample"}, {"memPct", 61}, {"diskPct", 40},
            {"healthScore", 87}, {"load1", 1.25}, {"totalCount", 12}, {"enabledCount", 8},
            {"totalBytes", 536870912}, {"selectedBytes", 268435456}, {"groupCount", 4},
            {"savingsBytes", 12345678}, {"thresholdMb", 50}, {"traceCount", 3}, {"cleanableCount", 2},
            {"files", QVariantList{QVariantMap{{"sizeBytes", 123456}}, QVariantMap{{"sizeBytes", 23456}}}},
            {"apps", QVariantList{QVariantMap{{"residueCount", 1}}}}, {"residueTotal", 1}};
        stage->setProperty("payload", sample);
        window.show();
        QVERIFY(QTest::qWaitForWindowExposed(&window));
        // Offscreen CI may select the software scene graph during expose.
        if (window.rendererInterface()->graphicsApi() != QSGRendererInterface::OpenGL)
            return;
        QImage previous;
        for (const auto &mode : {"overview", "cleanup", "duplicates", "files", "apps", "startup", "privacy", "health", "overview"}) {
            stage->setProperty("sceneMode", QString(mode));
            QTRY_COMPARE(view->property("mode").toString(), QString(mode));
            const QImage image = window.grabWindow();
            QVERIFY(!image.isNull());
            QVERIFY(!view->property("failed").toBool());
            QCOMPARE(view->property("frameInterval").toInt(), 0);
            // Inspect the model area alone, so a HUD update can't hide a blank canvas.
            const auto center = image.copy(image.width()/3, 0, image.width()/3, image.height());
            QVERIFY(center != previous);
            previous = center;
            int lit = 0;
            for (int y = 0; y < center.height(); y += 3)
                for (int x = 0; x < center.width(); x += 3)
                    if (qGray(center.pixel(x,y)) > 45) ++lit;
            QVERIFY2(lit > 200, mode);
        }
        stage->setProperty("paused", false);
        QTest::mouseMove(&window, QPoint(190, 85));
        QTRY_VERIFY(view->property("frameInterval").toInt() > 0);
        QTest::mousePress(&window, Qt::LeftButton, {}, QPoint(190, 85));
        QTest::mouseMove(&window, QPoint(240, 125));
        QTRY_VERIFY(stage->property("turn").toReal() > .15);
        QTest::mouseRelease(&window, Qt::LeftButton, {}, QPoint(240, 125));
        QTRY_VERIFY(qAbs(stage->property("turn").toReal()) < .01);
    }

    void diskAnalysisUsesLogicalSizesAndStaysBelowHome() {
        QTemporaryDir home, outside;
        QVERIFY(home.isValid() && outside.isValid());
        QVERIFY(QDir(home.path()).mkpath("photos/.hidden"));
        QVERIFY(write(home.filePath("photos/.hidden/one.JPG"), "12345678"));
        QVERIFY(write(home.filePath("photos/two.mp4"), "1234"));
        QVERIFY(write(home.filePath("notes.txt"), "123"));
        QVERIFY(write(outside.filePath("other"), "123456789"));
        QVERIFY(QFile::link(outside.path(), home.filePath("redirect")));
        Backend backend(home.path());
        backend.analyzeDisk("");
        backend.cancelDiskAnalysis();
        QVERIFY(!backend.analyzingDisk());
        QVERIFY(backend.diskMap().isEmpty());
        backend.analyzeDisk("");
        QTRY_VERIFY(!backend.analyzingDisk());
        const auto result = backend.diskMap();
        QCOMPARE(result["bytes"].toLongLong(), 15);
        QCOMPARE(result["files"].toInt(), 3);
        const auto rows = result["rows"].toList();
        QCOMPARE(rows.size(), 2);
        QCOMPARE(rows.first().toMap()["name"].toString(), "photos");
        QCOMPARE(rows.first().toMap()["branches"].toList().size(), 2);
        for (const auto &value : rows) {
            const auto row = value.toMap();
            qint64 total = 0;
            for (const auto &size : row["types"].toList())
                total += size.toLongLong();
            QCOMPARE(total, row["bytes"].toLongLong());
        }
        QCOMPARE(rows.first().toMap()["types"].toList().at(0).toInt(), 8);
        backend.analyzeDisk("../");
        QVERIFY(!backend.analyzingDisk());
        backend.analyzeDisk("redirect");
        QTRY_VERIFY(!backend.analyzingDisk());
        QCOMPARE(backend.diskMap(), result);
        backend.analyzeDisk("photos/.hidden");
        QTRY_VERIFY(!backend.analyzingDisk());
        QCOMPARE(backend.diskMap()["bytes"].toInt(), 8);
    }

    void windowLoadsAndAnswersTheKeyboard() {
        // A temp language and theme, so the test never depends on the desktop's.
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend backend(dir.path());
        connect(&backend, &Backend::uiLanguageChanged, &translator, &Translator::setLanguageOverride);

        QQmlApplicationEngine engine;
        engine.addImageProvider("navigation", new NavigationIcons);
        connect(&translator, &Translator::changed, &engine, &QQmlApplicationEngine::retranslate);
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        // Sample a horizontal line clear of controls. A vertical gradient
        // alone must be flat here, even when the device scale changes.
        auto grainRange = [window](QPointF start) {
            const auto frame = window->grabWindow();
            // Software grabs can omit the image's scale metadata.
            const auto origin = (start * (qreal(frame.width()) / window->width())).toPoint();
            if (!frame.valid(origin) || !frame.valid(origin + QPoint(55, 0)))
                return -1;
            int low = 255, high = 0;
            for (int i = 0; i < 56; ++i) {
                const auto gray = qGray(frame.pixel(origin + QPoint(i, 0)));
                low = qMin(low, gray);
                high = qMax(high, gray);
            }
            return high - low;
        };
        const QPointF topMargin(48, 7);
        QTRY_VERIFY(grainRange(topMargin) > 8);
        QCOMPARE(grainRange({400, 7}), 0);
        const auto frame = window->grabWindow();
        const qreal scale = qreal(frame.width()) / window->width();
        QVERIFY(frame.pixelColor((topMargin * scale).toPoint()).alpha() < 255);
        QCOMPARE(frame.pixelColor((QPointF(400, 7) * scale).toPoint()).alpha(), 255);
        backend.setGrainStrength(0);
        QTRY_COMPARE(grainRange(topMargin), 0);
        backend.setGrainStrength(.50);

        auto *score = item(window->contentItem(), "sidebarScore");
        QVERIFY(score);
        auto *button = item(window->contentItem(), "scanButton");
        QVERIFY(button);
        QCOMPARE(button->property("contentItem").value<QQuickItem *>()->property("color").value<QColor>(),
                 QColor("#111419"));

        auto *sidebar = item(window->contentItem(), "sidebar");
        auto *cleanup = item(window->contentItem(), "nav-cleanup");
        QVERIFY(sidebar && cleanup && sidebar->isVisible());
        auto click = [window](QQuickItem *target) {
            // Resizing or rebuilding a list can move a button after it
            // becomes visible. Sample its center after the layout settles.
            QVERIFY(QQuickTest::qWaitForPolish(window));
            QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier,
                              target->mapToScene(target->boundingRect().center()).toPoint());
        };
        QVERIFY(QDir(dir.path()).mkpath("photos"));
        QVERIFY(write(dir.filePath("photos/one.jpg"), QByteArray(8192, 'a')));
        auto *divider = item(window->contentItem(), "sidebarDivider");
        auto *page = item(window->contentItem(), "pageBackground");
        QVERIFY(divider && page);
        QCOMPARE(page->property("color").value<QColor>().alpha(), 255);
        QCOMPARE(sidebar->position(), QPointF(0,0));
        QCOMPARE(sidebar->height(), window->height());
        QCOMPARE(page->x(), sidebar->width());
        const auto dragDivider = [&](int to, int expected) {
            const QPoint start(sidebar->width(), 303);
            QTest::mousePress(window, Qt::LeftButton, {}, start);
            QTest::mouseMove(window, {to, start.y()});
            QTest::mouseRelease(window, Qt::LeftButton, {}, {to, start.y()});
            QTRY_COMPARE(sidebar->width(), expected);
            QCOMPARE(page->x(), sidebar->width());
            QCOMPARE(backend.sidebarWidth(), expected);
        };
        dragDivider(420, Backend::sidebarMax());
        dragDivider(60, Backend::sidebarMin());
        dragDivider(257, 257);
        QCOMPARE(readCatalog(dir.filePath(".config/manager/settings.json"))["sidebarWidth"].toInt(), 257);
        auto *toggle = item(window->contentItem(), "sidebarToggle");
        QVERIFY(toggle && toggle->isVisible());
        click(toggle);
        QTRY_VERIFY(backend.sidebarCollapsed());
        QTRY_COMPARE(sidebar->width(), 68);
        QCOMPARE(page->x(), sidebar->width());
        QCOMPARE(backend.sidebarWidth(), 257);
        QVERIFY(!divider->property("enabled").toBool());
        QTest::mousePress(window, Qt::LeftButton, {}, QPoint(68, 303));
        QTest::mouseMove(window, QPoint(190, 303));
        QTest::mouseRelease(window, Qt::LeftButton, {}, QPoint(190, 303));
        QCOMPARE(backend.sidebarWidth(), 257);
        QTest::mouseMove(window, cleanup->mapToScene(cleanup->boundingRect().center()).toPoint());
        auto *tip = cleanup->findChild<QObject *>("navTip-cleanup");
        QVERIFY(tip);
        QTRY_VERIFY(tip->property("opened").toBool());
        QCOMPARE(tip->property("text"), cleanup->property("text"));
        click(cleanup);
        QTRY_COMPARE(window->property("currentPage").toString(), QString("cleanup"));
        QCOMPARE(sidebar->width(), 68);
        QTest::keyClick(window, Qt::Key_B, Qt::ControlModifier);
        QTRY_COMPARE(sidebar->width(), 257);
        QTRY_VERIFY(divider->property("enabled").toBool());
        QVERIFY(!backend.sidebarCollapsed());
        window->resize(980, 720);
        QTRY_COMPARE(sidebar->width(), 200);
        window->resize(1180, 780);
        QTRY_COMPARE(sidebar->width(), 257);
        QTest::mouseDClick(window, Qt::LeftButton, {}, QPoint(257, 303));
        QTRY_COMPARE(sidebar->width(), Backend::sidebarDefault());
        auto *shop = item(window->contentItem(), "nav-software");
        QVERIFY(shop);
        click(shop);
        QTRY_VERIFY(item(window->contentItem(), "storeSearch"));
        auto *search = item(window->contentItem(), "storeSearch");
        search->forceActiveFocus();
        for (char key : QByteArray("qrjk"))
            QTest::keyClick(window, key);
        QCOMPARE(search->property("text").toString(), QString("qrjk"));
        QCOMPARE(window->property("currentPage").toString(), QString("store"));
        QTRY_VERIFY(!backend.store()->loading());
        const auto results = backend.store()->search("a", {});
        if (results.size() > 100) {
            auto *grid = item(window->contentItem(), "storeGrid");
            QVERIFY(grid);
            auto *viewport = item(window->contentItem(), "mainScroll")->property("contentItem").value<QQuickItem *>();
            QVERIFY(viewport);
            search->setProperty("text", "a");
            QTRY_VERIFY(grid->height() > 3000);
            QVERIFY(grid->childItems().size() < 80);
            viewport->setProperty("contentY", viewport->property("contentHeight").toReal() - viewport->height());
            QTRY_VERIFY(item(grid, "install-" + results.last()));
            QVERIFY(!item(grid, "install-" + results.first()));
            search->setProperty("text", "");
            QTRY_COMPARE(viewport->property("contentY").toReal(), 0.);
            const auto allPackages = backend.store()->search("", {});
            QSet<QString> categorized;
            const auto counts = backend.store()->categoryCounts();
            for (auto it = counts.cbegin(); it != counts.cend(); ++it) {
                const auto items = backend.store()->categoryItems(it.key());
                QCOMPARE(items.size(), it.value().toInt());
                for (const auto &pkg : items) {
                    QVERIFY(!categorized.contains(pkg));
                    categorized.insert(pkg);
                }
            }
            QCOMPARE(categorized.size(), allPackages.size());
            QTRY_COMPARE(grid->property("total").toInt(), backend.store()->count());
            click(item(window->contentItem(), "storeCategory1"));
            QTRY_VERIFY(grid->property("total").toInt() <= 18);
            click(item(window->contentItem(), "storeCategory0"));
            QTRY_COMPARE(grid->property("total").toInt(), allPackages.size());
            QVERIFY(QQuickTest::qWaitForPolish(window));
            viewport->setProperty("contentY", viewport->property("contentHeight").toReal() - viewport->height());
            QTRY_VERIFY(item(grid, "install-" + allPackages.last()));
            auto *tabs = item(window->contentItem(), "storeTabs");
            QVERIFY(tabs);
            QTRY_VERIFY(qAbs(tabs->mapToItem(viewport, QPointF()).y()) < 2);
            click(item(window->contentItem(), "storeCategory2"));
            QTRY_COMPARE(grid->property("total").toInt(), counts.value("creative").toInt());
            click(item(window->contentItem(), "storeCategory0"));
            QTRY_COMPARE(grid->property("total").toInt(), allPackages.size());
            QVERIFY(grid->childItems().size() < 80);
            viewport->setProperty("contentY", 0.);
            QTRY_VERIFY(item(grid, "install-" + allPackages.first()));
        }
        click(item(window->contentItem(), "software-apps"));
        QTRY_COMPARE(window->property("currentPage").toString(), QString("apps"));
        QVERIFY(!item(window->contentItem(), "storeTabs"));
        QVERIFY(item(window->contentItem(), "appProtection"));
        click(item(window->contentItem(), "software-updates"));
        QTRY_COMPARE(window->property("currentPage").toString(), QString("updates"));
        auto *disk = item(window->contentItem(), "nav-disk");
        QVERIFY(disk);
        click(disk);
        QTRY_VERIFY(!backend.analyzingDisk());
        QTRY_VERIFY(item(window->contentItem(), "diskFlows"));
        auto *flow = qobject_cast<FlowItem *>(item(window->contentItem(), "diskFlows"));
        QVERIFY(flow);
        QTRY_VERIFY(flow->width() > 100);
        QCOMPARE(flow->pick({flow->width()/2, flow->height()/2}), QPointF(0,0));
        const auto center = flow->mapToScene(flow->boundingRect().center()).toPoint();
        QTest::mouseClick(window, Qt::LeftButton, {}, center);
        QTRY_COMPARE(flow->property("typeIndex").toInt(), 0);
        QTest::mouseClick(window, Qt::LeftButton, {}, center);
        QTRY_COMPARE(flow->property("typeIndex").toInt(), -1);
        for (const auto name : {"diskTree", "diskRadial"}) {
            auto *mode = item(window->contentItem(), name);
            QVERIFY(mode);
            click(mode);
            QTRY_VERIFY(item(window->contentItem(), "diskNode0"));
        }
        click(item(window->contentItem(), "diskNode0"));
        QTRY_COMPARE(backend.diskMap()["relative"].toString(), QString("photos"));
        // A long directory stays scrollable without rebuilding all delegates.
        for (int i = 1; i <= 71; ++i) {
            const auto path = QString("folder%1").arg(i);
            QVERIFY(QDir(dir.path()).mkpath(path));
            QVERIFY(write(dir.filePath(path + "/data.txt"), QByteArray(i, 'a')));
        }
        click(item(window->contentItem(), "diskUp"));
        QTRY_VERIFY(!backend.analyzingDisk());
        QCOMPARE(backend.diskMap()["relative"].toString(), QString());
        click(item(window->contentItem(), "diskFlow"));
        auto *directory = item(window->contentItem(), "diskEntries");
        QVERIFY(directory);
        QTRY_VERIFY(directory->property("count").toInt() >= 72);
        QVERIFY(QQuickTest::qWaitForPolish(window));
        const auto mouse = directory->mapToScene(directory->boundingRect().center());
        QTest::wheelEvent(window, mouse, QPoint(0, -120));
        QTRY_VERIFY(directory->property("contentY").toReal() > 0);
        QTRY_VERIFY(!directory->property("moving").toBool());
        const auto stride = directory->property("stride").toInt();
        directory->setProperty("contentY", 31. * stride);
        QTRY_VERIFY(item(directory, "diskEntry32"));
        QTRY_COMPARE(flow->property("rows").toList(), backend.diskMap()["rows"].toList());
        click(item(window->contentItem(), "diskZoomIn"));
        QTRY_COMPARE(flow->property("magnification").toDouble(), 2.);
        click(item(window->contentItem(), "diskFit"));
        QTRY_COMPARE(flow->property("magnification").toDouble(), 1.);
        click(item(window->contentItem(), "diskTree"));
        auto *chart = item(window->contentItem(), "diskChart");
        QVERIFY(chart);
        QTRY_VERIFY(item(chart, "diskNode0"));
        QVERIFY(directory->property("contentItem").value<QQuickItem *>()->childItems().size() < 32);
        QVERIFY(QMetaObject::invokeMethod(directory, "positionViewAtEnd"));
        QTRY_VERIFY(item(directory, "diskEntry71"));
        QVERIFY(item(chart, "diskNode0"));
        const auto target = backend.diskMap()["rows"].toList().at(71).toMap()["name"].toString();
        click(item(directory, "diskEntry71"));
        QTRY_COMPARE(backend.diskMap()["relative"].toString(), target);
        QTRY_COMPARE(directory->property("contentY").toReal(), 0.);
        click(cleanup);
        QTRY_COMPARE(window->property("currentPage").toString(), QString("cleanup"));
        QTest::keyClick(window, Qt::Key_K);
        QTRY_COMPARE(window->property("currentPage").toString(), QString("performance"));
        QTRY_VERIFY(item(window->contentItem(), "performanceView"));
        QTRY_VERIFY(item(window->contentItem(), "performanceView")->height() > 300);
        QTest::keyClick(window, Qt::Key_K);
        QTRY_COMPARE(window->property("currentPage").toString(), QString("overview"));

        // On narrow windows the same navigation opens over the content.
        window->resize(500, 620);
        QTRY_VERIFY(window->property("compactMode").toBool());
        auto *menuBtn = item(window->contentItem(), "menuButton");
        QVERIFY(menuBtn);
        QVERIFY(menuBtn->isVisible());
        QVERIFY(!sidebar->isVisible());
        QTRY_VERIFY(menuBtn->width() > 0);
        click(menuBtn);
        QTRY_VERIFY(sidebar->isVisible());
        click(cleanup);
        QTRY_COMPARE(window->property("currentPage").toString(), QString("cleanup"));
        QTRY_VERIFY(!sidebar->isVisible());

        auto *settings = window->findChild<QObject *>("settings");
        QVERIFY(settings);
        window->resize(420, 520);
        QTest::keyClick(window, Qt::Key_Comma, Qt::ControlModifier);
        QTRY_VERIFY(settings->property("opened").toBool());
        auto *grainSlider = item(window->contentItem(), "grainSlider");
        auto *glassSlider = item(window->contentItem(), "glassSlider");
        auto *preview = item(window->contentItem(), "grainPreview");
        QVERIFY(grainSlider && glassSlider && preview);
        auto previewRange = [&] { return grainRange(preview->mapToScene(QPointF(22, 10))); };
        QTRY_VERIFY(previewRange() > 8);
        backend.setGrainStrength(0);
        QTRY_COMPARE(previewRange(), 0);
        backend.setGrainStrength(.50);
        grainSlider->forceActiveFocus(Qt::TabFocusReason);
        QTest::keyClick(window, Qt::Key_Right);
        QTRY_COMPARE(backend.grainStrength(), .51);
        glassSlider->forceActiveFocus(Qt::TabFocusReason);
        QTest::keyClick(window, Qt::Key_Left);
        QTRY_COMPARE(backend.glassOpacity(), .55);
        auto *backdrop = item(window->contentItem(), "settingsBackdrop");
        QVERIFY(backdrop && backdrop->isVisible());
        QCOMPARE(backdrop->size(), QSizeF(window->size()));
        QVERIFY(window->property("monitorPage").toString().isEmpty());
        if (auto *scene = item(window->contentItem(), "sceneView"))
            QTRY_COMPARE(scene->property("frameInterval").toInt(), 0);
        auto *label = item(window->contentItem(), "languageLabel");
        auto *chinese = item(window->contentItem(), "languageChoice-1");
        QVERIFY(label && chinese);
        const auto family = label->property("font").value<QFont>().family();
        click(chinese);
        QTRY_COMPARE(label->property("text").toString(), QString("界面语言"));
        QCOMPARE(backend.uiLanguage(), QString("zh-CN"));
        QCOMPARE(window->property("currentPage").toString(), QString("cleanup"));
        auto *english = item(window->contentItem(), "languageChoice-2");
        QVERIFY(english);
        click(english);
        QTRY_COMPARE(label->property("text").toString(), QString("Language"));
        QCOMPARE(backend.uiLanguage(), QString("en"));
        const auto englishFont = label->property("font").value<QFont>();
        QCOMPARE(englishFont.family(), family);
        if (QFontDatabase::families().contains("OPPO Sans 4.0")) {
            QCOMPARE(QFontInfo(englishFont).family(), QString("OPPO Sans 4.0"));
            const auto raw = QRawFont::fromFont(englishFont, QFontDatabase::Latin);
            QCOMPARE(raw.familyName(), QString("OPPO Sans 4.0"));
            QVERIFY(raw.supportsCharacter('E'));
            QTextLayout mixed(QStringLiteral("软件商店 Sweep Firefox 123"), englishFont);
            mixed.beginLayout();
            mixed.createLine();
            mixed.endLayout();
            const auto runs = mixed.glyphRuns();
            QVERIFY(!runs.isEmpty());
            for (const auto &run : runs)
                QCOMPARE(run.rawFont().familyName(), QString("OPPO Sans 4.0"));
        }
        auto *choice = item(window->contentItem(), "languageChoice");
        QVERIFY(choice);
        choice->forceActiveFocus(Qt::TabFocusReason);
        QTest::keyClick(window, Qt::Key_Left);
        QTRY_COMPARE(backend.uiLanguage(), QString("zh-CN"));
        QTest::keyClick(window, Qt::Key_Left);
        QTRY_VERIFY(backend.uiLanguage().isEmpty());
        QTRY_COMPARE(label->property("text").toString(), QString("Language"));
        // The appearance controls and timers must remain reachable at minimum size.
        auto *settingsScroll = settings->property("contentItem").value<QQuickItem *>();
        QVERIFY(settingsScroll);
        auto *settingsFlick = settingsScroll->property("contentItem").value<QQuickItem *>();
        QVERIFY(settingsFlick);
        QTRY_VERIFY(settingsFlick->height() > 0);
        settingsFlick->setProperty("contentY", qMax(0., settingsFlick->property("contentHeight").toReal() - settingsFlick->height()));
        QTRY_VERIFY(settingsFlick->property("atYEnd").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!settings->property("visible").toBool());
        QTRY_VERIFY(!item(window->contentItem(), "settingsBackdrop"));
        QCOMPARE(window->property("monitorPage").toString(), QString("cleanup"));

        auto *help = window->findChild<QObject *>("help");
        QTest::keyClick(window, '?');
        QTRY_VERIFY(help->property("opened").toBool());
        // A Material popup animates out: `opened` drops at once, `visible` after.
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!help->property("visible").toBool());

        // Exercise the recycled rows with a long list in this isolated home.
        const auto autostart = dir.filePath(".config/autostart");
        QVERIFY(QDir().mkpath(autostart));
        for (int i = 0; i < 120; ++i) {
            const auto name = QString("Entry %1").arg(i, 3, 10, QLatin1Char('0'));
            QVERIFY(write(autostart + "/" + name + ".desktop",
                          "[Desktop Entry]\nName=" + name.toUtf8() + "\nExec=true\n"));
        }
        QVERIFY(QMetaObject::invokeMethod(window, "navigateTo", Q_ARG(QVariant, QVariant("startup"))));
        auto *scroll = item(window->contentItem(), "mainScroll");
        auto *list = item(window->contentItem(), "startupResults-list");
        QVERIFY(scroll && list);
        auto *flick = scroll->property("contentItem").value<QQuickItem *>();
        auto *rows = list->property("contentItem").value<QQuickItem *>();
        QVERIFY(flick && rows);
        QTRY_COMPARE(list->property("count").toInt(), 120);
        QTRY_VERIFY(flick->property("contentHeight").toReal() > 120 * 58);
        auto rowVisible = [rows](int index) {
            for (auto *row : rows->childItems())
                if (row->property("index").isValid() && row->property("index").toInt() == index && row->isVisible())
                    return true;
            return false;
        };
        QTRY_VERIFY(rowVisible(0));
        const auto cardY = list->parentItem()->mapToItem(flick, QPointF()).y();
        for (int first : {12, 50, 75, 30, 5}) {
            flick->setProperty("contentY", cardY + first * 58.);
            QTRY_VERIFY(rowVisible(first));
            QTRY_VERIFY(rowVisible(first + int(flick->height() / 58) - 1));
            QTRY_VERIFY(list->mapToItem(flick, QPointF()).y() <= 0);
        }
        flick->setProperty("contentY", flick->property("contentHeight").toReal() - flick->height());
        QTRY_VERIFY(rowVisible(119));
        QVERIFY(rows->childItems().size() < 40);
        flick->setProperty("contentY", 0.);
        QTRY_VERIFY(rowVisible(0));
        QVERIFY(QMetaObject::invokeMethod(window, "navigateTo", Q_ARG(QVariant, QVariant("duplicates"))));
        QTRY_COMPARE(list->property("count").toInt(), 0);

        QVERIFY(QDir(dir.path()).mkpath("Downloads"));
        const QByteArray bytes(1024 * 1024, 'a');
        QVERIFY(write(dir.filePath("Downloads/first.bin"), bytes));
        QVERIFY(write(dir.filePath("Downloads/second.bin"), bytes));
        backend.scanDuplicates();
        QTRY_VERIFY(!backend.scanningDuplicates());
        QCOMPARE(backend.duplicateGroupCount(), 1);
        const auto duplicateRows = backend.duplicateRows();
        QCOMPARE(duplicateRows.size(), 3);
        QVERIFY(!duplicateRows.first().toMap().value("hash").toString().isEmpty());
        QCOMPARE(duplicateRows.sliced(1), backend.duplicateGroups().first().toMap().value("files").toList());
        auto *duplicates = item(window->contentItem(), "duplicateResults-list");
        QVERIFY(duplicates);
        QTRY_COMPARE(duplicates->property("count").toInt(), 3);
        QVERIFY(!window->grabWindow().isNull());

        // Exercise the actual confirmation flow, including the extra opt-in
        // for build trees, and ensure that returning never deletes anything.
        window->resize(1180, 780);
        QVERIFY(QMetaObject::invokeMethod(window, "navigateTo", Q_ARG(QVariant, QVariant("cleanup"))));
        QVERIFY(QDir(dir.path()).mkpath(".cache/thumbnails/large"));
        QVERIFY(QDir(dir.path()).mkpath(".cache/yay"));
        const auto thumb = dir.filePath(".cache/thumbnails/large/0123456789abcdef0123456789abcdef.png");
        const auto buildFile = dir.filePath(".cache/yay/PKGBUILD");
        QVERIFY(write(thumb, "preview"));
        QVERIFY(write(buildFile, "custom edit"));
        backend.startScan();
        QTRY_VERIFY_WITH_TIMEOUT(backend.hasScanned() && !backend.scanning(), 10000);
        auto *review = window->findChild<QObject *>("cleanupReview");
        auto *reviewButton = item(window->contentItem(), "cacheReview");
        auto *recommended = item(window->contentItem(), "cacheRecommend");
        auto *yay = item(window->contentItem(), "cache-yay");
        QVERIFY(review && reviewButton && recommended && yay);
        QTRY_VERIFY(yay->width() > 0 && reviewButton->isVisible());
        // Sidebar opacity must not bleed into the advice, list or footer.
        for (double opacity : {.28, .84}) {
            backend.setGlassOpacity(opacity);
            for (auto name : {"cleanupAdvice", "cacheResults", "cleanupBar"}) {
                auto *card = item(window->contentItem(), name);
                QVERIFY(card && card->isVisible());
                QCOMPARE(card->property("color").value<QColor>().alpha(), 255);
            }
        }
        click(yay);
        QTRY_COMPARE(backend.selectedReclaimableBytes(), 18);
        click(reviewButton);
        QTRY_VERIFY(review->property("opened").toBool());
        auto *confirm = item(window->contentItem(), "confirmCleanup");
        auto *consent = item(window->contentItem(), "riskConsent");
        QVERIFY(confirm && consent && consent->isVisible());
        QVERIFY(!confirm->isEnabled());
        click(consent);
        QTRY_VERIFY(confirm->isEnabled());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!review->property("visible").toBool());
        QVERIFY(QFileInfo::exists(thumb) && QFileInfo::exists(buildFile));

        // Consent does not persist, even with the same selection.
        click(reviewButton);
        QTRY_VERIFY(review->property("opened").toBool());
        QVERIFY(!confirm->isEnabled());
        window->resize(420, 520);
        QTRY_VERIFY(window->property("compactMode").toBool());
        QTRY_VERIFY(confirm->mapToScene(confirm->boundingRect().bottomRight()).y() < window->height());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!review->property("visible").toBool());
        click(recommended);
        QTRY_COMPARE(backend.selectedReclaimableBytes(), 7);
        click(reviewButton);
        QTRY_VERIFY(review->property("opened").toBool());
        QVERIFY(!consent->isVisible());
        QVERIFY(confirm->isEnabled());
        click(confirm);
        QTRY_VERIFY(!backend.cleaning() && !QFileInfo::exists(thumb));
        QVERIFY(QFileInfo::exists(buildFile));
        QCOMPARE(backend.selectedReclaimableBytes(), 0);
        QVERIFY(!reviewButton->isEnabled());
        QVERIFY(QMetaObject::invokeMethod(window, "navigateTo", Q_ARG(QVariant, QVariant("updates"))));
        auto *checkUpdates = item(window->contentItem(), "checkUpdates");
        auto *systemUpdate = item(window->contentItem(), "upgrade-system");
        QVERIFY(checkUpdates && systemUpdate);
        QTRY_VERIFY(checkUpdates->isVisible());
        QVERIFY(!systemUpdate->isVisible());
        backend.setGlassOpacity(.35);
        for (auto name : {"updateCard-system", "updateResults"}) {
            auto *card = item(window->contentItem(), name);
            QVERIFY(card);
            QCOMPARE(card->property("color").value<QColor>().alpha(), 255);
        }

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }
};

QTEST_MAIN(SweepTests)
#include "sweep_tests.moc"
