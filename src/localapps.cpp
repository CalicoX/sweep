#include "localapps.h"
#include "backend.h"

#include <QCryptographicHash>
#include <QDirIterator>
#include <QFile>
#include <QProcess>
#include <QRegularExpression>
#include <sys/stat.h>
#include <unistd.h>

namespace {
struct Entry {
    QString name, source, target;
    QStringList paths;
    bool visible = false;
    bool protectedItem = false;
};

// Never follow a directory alias out of a vetted install location. A symlink
// is eligible only as an alias to a separately identified application.
bool owned(const QString &path, bool link = false) {
    const QFileInfo info(path);
    struct stat st {};
    return info.absolutePath() == info.dir().canonicalPath()
        && ::lstat(QFile::encodeName(path).constData(), &st) == 0
        && st.st_uid == ::getuid()
        && (link ? S_ISLNK(st.st_mode) : S_ISREG(st.st_mode) || S_ISDIR(st.st_mode));
}

QString fingerprint(const QStringList &paths) {
    QCryptographicHash hash(QCryptographicHash::Sha256);
    for (const auto &path : paths) {
        struct stat st {};
        if (::lstat(QFile::encodeName(path).constData(), &st) || st.st_uid != ::getuid())
            return {};
        hash.addData(path.toUtf8());
        hash.addData(QByteArray::number(qulonglong(st.st_dev)) + ":" +
                     QByteArray::number(qulonglong(st.st_ino)) + ":" +
                     QByteArray::number(st.st_ctim.tv_sec) + ":" + QByteArray::number(st.st_ctim.tv_nsec));
    }
    return QString::fromLatin1(hash.result().toHex());
}

QString field(const QString &text, const QString &key) {
    return text.section('\n' + key + '=', 1, 1).section('\n', 0, 0).trimmed();
}

bool image(const QString &path) {
    if (!path.endsWith(".AppImage", Qt::CaseInsensitive) || !owned(path) || !QFileInfo(path).isFile())
        return false;
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) return false;
    const auto header = file.read(12);
    return header.startsWith("\x7f" "ELF") && (header.mid(8, 2) == "AI" || QFileInfo(path).isExecutable());
}

QString slug(QString name) {
    return name.toLower().remove(QRegularExpression("[^a-z0-9]"));
}
}

QVariantList LocalApps::scan(const QString &home) {
    const QString bin = home + "/.local/bin/", opt = home + "/.local/opt/";
    const QString share = home + "/.local/share/", launchers = share + "applications";
    QMap<QString, Entry> entries;
    const QStringList imageRoots{home + "/Applications", home + "/AppImages", home + "/.local/AppImages",
                                 share + "AppImage", share + "AppImages", share + "cursor-updates",
                                 home + "/.local/bin", home + "/.local/opt"};
    auto addImage = [&](const QString &path) {
        if (!path.startsWith(home + '/') || !image(path)) return false;
        auto &app = entries[path];
        app.source = "AppImage";
        app.name = QFileInfo(path).completeBaseName();
        app.target = path;
        app.paths = QStringList{path};
        app.visible = true;
        return true;
    };
    for (const auto &root : imageRoots) {
        if (QDir(root).canonicalPath() != root) continue;
        QDirIterator files(root, {"*.AppImage", "*.appimage"}, QDir::Files | QDir::NoSymLinks,
                           QDirIterator::Subdirectories);
        while (files.hasNext()) addImage(files.next());
    }
    QDirIterator desktop(launchers, {"*.desktop"}, QDir::Files | QDir::NoSymLinks, QDirIterator::Subdirectories);
    while (desktop.hasNext()) {
        const auto launcher = desktop.next();
        QFile file(launcher);
        if (!owned(launcher) || !file.open(QIODevice::ReadOnly)) continue;
        const auto text = QString::fromUtf8(file.read(128*1024)).section("[Desktop Entry]", 1, 1).section("\n[", 0, 0);
        if (field(text,"Type") != "Application" || field(text,"Hidden") == "true") continue;
        const auto name = field(text, "Name");
        const auto exec = field(text, "Exec");
        auto args = QProcess::splitCommand(exec);
        if (name.isEmpty() || args.isEmpty()) continue;
        if (QFileInfo(args.first()).fileName() == "env") {
            args.removeFirst();
            while (!args.isEmpty() && (args.first().contains('=') || args.first().startsWith('-'))) args.removeFirst();
        }
        if (args.isEmpty()) continue;
        const auto command = args.first();
        const auto program = QFileInfo(command).fileName();
        const auto desktopId = QFileInfo(launcher).completeBaseName();
        const bool hidden = field(text, "NoDisplay") == "true";
        const bool web = program == "omarchy-launch-webapp" || program.startsWith("omarchy-webapp-handler-")
            || exec.contains(" --app=https://") || exec.contains(" --app=http://") || (exec.contains(" --app-id=") && exec.contains("chrome"));
        if (web) {
            if (!hidden) entries[launcher] = {name, "Web", launcher, {launcher}, true, false};
            continue;
        }
        const QString path = QDir::cleanPath(command.contains('/') ? command : bin + program);
        if (!path.startsWith(home + '/')) continue;
        const auto categories = field(text, "Categories").split(';');
        const bool system = categories.contains("System") || categories.contains("Settings") ||
            categories.contains("TerminalEmulator") || categories.contains("FileManager") ||
            program == "sweep" || program.startsWith("omarchy-");
        const QFileInfo binary(path);
        const QString resolved = binary.canonicalFilePath();
        QString target;
        QStringList aliases;
        const bool localBin = binary.absolutePath() == QDir::cleanPath(bin);
        if (resolved.startsWith(opt) && binary.isExecutable()) {
            const auto root = opt + resolved.mid(opt.size()).section('/', 0, 0);
            const auto folder = slug(QFileInfo(root).fileName().section(QRegularExpression("-[0-9]"), 0, 0));
            if (owned(root) && QFileInfo(root).isDir() && !folder.isEmpty()
                && (folder == slug(program) || folder == slug(desktopId) || folder == slug(name)))
                target = root;
        } else if (resolved.startsWith(share) && binary.isSymLink() && localBin
                   && resolved == share + program + "/" + program && owned(share + program)) {
            target = resolved;
        } else if (localBin && binary.isExecutable() && owned(path) && binary.isFile()) {
            // Recognize wrappers without executing or interpreting their shell code.
            QFile wrapper(path);
            if (!wrapper.open(QIODevice::ReadOnly)) continue;
            const auto head = wrapper.read(8192);
            if (head.startsWith("#!") && head.contains(".local/share/AppImage/WeChatLinux_x86_64.AppImage")
                && program == "wechat") {
                target = share + "AppImage/WeChatLinux_x86_64.AppImage";
                aliases.append(path);
            } else if (head.startsWith("#!") && head.contains(".local/opt/cn.com.10jqka")
                       && program == "tonghuashun" && owned(opt + "cn.com.10jqka")) {
                target = opt + "cn.com.10jqka";
                aliases.append(path);
            } else if (head.startsWith("\x7f" "ELF") && (slug(desktopId) == slug(program) || slug(name) == slug(program))) {
                target = path;
            }
        }
        if (resolved.startsWith(home + '/') && image(resolved) &&
            (resolved.startsWith(share) || resolved.startsWith(opt) || resolved.startsWith(bin)
             || resolved.startsWith(home + "/Applications/") || resolved.startsWith(home + "/AppImages/")))
            target = resolved;
        if (!target.isEmpty() && (!owned(target) || (target.endsWith(".AppImage", Qt::CaseInsensitive) && !image(target))))
            target.clear();
        if (target.isEmpty() && !binary.exists() && !command.contains('/')) continue;
        const QString key = target.isEmpty() ? path : target;
        auto &app = entries[key];
        if (!hidden || app.name.isEmpty()) app.name = name;
        app.visible |= !hidden;
        app.source = image(target) ? "AppImage" : target.isEmpty() ? "Shortcut" : "Local";
        app.protectedItem |= system;
        app.target = target.isEmpty() ? launcher : target;
        if (!target.isEmpty()) {
            app.paths << target;
            app.paths += aliases;
            if (binary.isSymLink() && localBin && owned(path, true)) app.paths << path;
        }
        app.paths << launcher;
    }

    QVariantList result;
    for (auto &app : entries) {
        if (!app.visible) continue;
        if (app.source == "Local" && QFileInfo(app.target).isDir()) {
            for (const auto &folder : {bin, opt}) {
                for (const auto &alias : QDir(folder).entryInfoList(QDir::Files | QDir::Dirs | QDir::NoDotAndDotDot)) {
                    if (!alias.isSymLink() || !owned(alias.absoluteFilePath(), true)) continue;
                    auto target = alias.canonicalFilePath();
                    if (target == app.target || target.startsWith(app.target + '/')) app.paths << alias.absoluteFilePath();
                }
            }
        }
        app.paths.removeDuplicates();
        std::sort(app.paths.begin(), app.paths.end());
        const auto id = fingerprint(app.paths);
        if (id.isEmpty()) continue;
        const auto size = QFileInfo(app.target).isFile() ? QFileInfo(app.target).size() : 0;
        result.append(QVariantMap{{"id", "user:" + id}, {"name",app.name}, {"source",app.source},
            {"description",app.target}, {"paths",app.paths}, {"removable",!app.protectedItem},
            {"sizeBytes",size}, {"sizeText",Backend::formatBytes(size)}, {"residueCount",0}});
    }
    return result;
}

bool LocalApps::trash(const QString &home, const QVariantMap &confirmed) {
    // Derive the target list again from current files. Never accept paths from QML.
    for (const auto &candidate : scan(home)) {
        const auto app = candidate.toMap();
        if (app["id"] != confirmed["id"] || !app["removable"].toBool()) continue;
        const auto paths = app["paths"].toStringList();
        if (paths.isEmpty() || "user:" + fingerprint(paths) != app["id"].toString()) return false;
        for (const auto &path : paths)
            if (!QFile::moveToTrash(path)) return false;
        return true;
    }
    return false;
}
