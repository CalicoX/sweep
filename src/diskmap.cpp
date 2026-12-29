#include "backend.h"

#include <QDir>
#include <array>
#include <algorithm>
#include <cstring>
#include <QFutureWatcher>
#include <QtConcurrent/QtConcurrentRun>
#include <dirent.h>
#include <fcntl.h>
#include <linux/openat2.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <unistd.h>

namespace {
int openFolder(int parent, const char *name) {
    struct open_how how {};
    how.flags = O_RDONLY | O_DIRECTORY | O_CLOEXEC;
    how.resolve = RESOLVE_BENEATH | RESOLVE_NO_SYMLINKS | RESOLVE_NO_XDEV;
    return ::syscall(SYS_openat2, parent, name, &how, sizeof(how));
}

// Order matches the localized destination labels in DiskMap.qml.
using Sizes = std::array<qint64, 8>;
int fileType(const char *name) {
    static const auto types = [] {
        QHash<QByteArray, int> result;
        const QList<QByteArray> groups = {
            "jpg jpeg png gif svg webp avif heic bmp raw tif tiff",
            "mp4 webm mov mkv avi m4v flv mpeg",
            "mp3 flac wav ogg aac opus m4a",
            "zip tar gz xz zst bz2 rar 7z iso tgz",
            "pdf doc docx txt md odt xls xlsx csv ppt pptx epub",
            "js ts jsx tsx py cpp h c rs go java rb css html qml json xml sh",
            "so a o bin exe dll deb rpm appimage wasm"
        };
        for (int i = 0; i < groups.size(); ++i)
            for (const auto &suffix : groups[i].split(' '))
                result.insert(suffix, i);
        return result;
    }();
    const char *dot = strrchr(name, '.');
    return dot && dot != name ? types.value(QByteArray(dot+1).toLower(), 7) : 7;
}

struct Entry {
    QString name;
    bool folder = false;
    qint64 bytes = 0;
    qint64 files = 0;
    QList<Entry> children;
    Sizes sizes {};

    bool operator<(const Entry &other) const {
        return bytes != other.bytes ? bytes > other.bytes : name < other.name;
    }

    QVariantMap data() const {
        QVariantList branches;
        for (const auto &child : children)
            branches.append(child.bytes);
        QVariantList types;
        for (auto bytes : sizes)
            types.append(bytes);
        return {{"types", types}, {"name", name}, {"folder", folder}, {"bytes", bytes},
                {"files", files}, {"branches", branches}};
    }
};

struct Walker {
    const std::atomic_bool &cancel;
    int skipped = 0;

    // Take ownership of fd. Only retain direct entries and a bounded
    // sample of their largest children, even for very deep trees.
    bool visit(int fd, Entry &parent, int depth) {
        if (fd < 0)
            return false;
        DIR *dir = ::fdopendir(fd);
        if (!dir) {
            ::close(fd);
            return false;
        }
        while (!cancel.load()) {
            errno = 0;
            auto *entry = ::readdir(dir);
            if (!entry) {
                if (errno)
                    ++skipped;
                break;
            }
            const char *name = entry->d_name;
            if (!strcmp(name, ".") || !strcmp(name, ".."))
                continue;
            struct stat st {};
            if (::fstatat(fd, name, &st, AT_SYMLINK_NOFOLLOW)) {
                ++skipped;
                continue;
            }
            Entry child;
            if (depth <= 1) {
                child.name = QFile::decodeName(name);
                if (QFile::encodeName(child.name) != name) {
                    ++skipped;
                    continue;
                }
            }
            if (S_ISDIR(st.st_mode)) {
                child.folder = true;
                if (depth >= 256 || !visit(openFolder(fd, name), child, depth + 1)) {
                    ++skipped;
                    continue;
                }
            } else if (S_ISREG(st.st_mode)) {
                child.bytes = st.st_size;
                child.files = 1;
                child.sizes[fileType(name)] = child.bytes;
            } else {
                continue;
            }
            for (size_t i = 0; i < parent.sizes.size(); ++i)
                parent.sizes[i] += child.sizes[i];
            parent.bytes += child.bytes;
            parent.files += child.files;
            if (depth == 0) {
                parent.children.append(std::move(child));
            } else if (depth == 1 && child.bytes > 0) {
                auto &top = parent.children;
                if (top.size() < 12 || child < top.last()) {
                    top.insert(std::lower_bound(top.begin(), top.end(), child), child);
                    if (top.size() > 12)
                        top.removeLast();
                }
            }
        }
        ::closedir(dir);
        return true;
    }
};
}

void Backend::analyzeDisk(const QString &relative) {
    if (analyzingDisk() || (!relative.isEmpty() &&
        (QDir::isAbsolutePath(relative) || QDir::cleanPath(relative) != relative ||
         relative == "." || relative == ".." || relative.startsWith("../"))))
        return;
    auto cancel = m_diskCancel = std::make_shared<std::atomic_bool>(false);
    emit analyzingDiskChanged();
    auto *watcher = new QFutureWatcher<QVariantMap>(this);
    connect(watcher, &QObject::destroyed, [cancel] { cancel->store(true); });
    connect(watcher, &QFutureWatcherBase::finished, this, [this, watcher, cancel] {
        watcher->deleteLater();
        if (cancel != m_diskCancel)
            return;
        m_diskCancel.reset();
        const auto result = watcher->result();
        if (result.isEmpty())
            setStatus(tr("Cannot read this folder."), true);
        else {
            m_diskMap = result;
            emit diskMapChanged();
        }
        emit analyzingDiskChanged();
    });
    watcher->setFuture(QtConcurrent::run([home = m_homeDir, relative, cancel]() -> QVariantMap {
        int fd = ::open(QFile::encodeName(home), O_DIRECTORY | O_RDONLY | O_CLOEXEC);
        if (fd >= 0 && !relative.isEmpty()) {
            int sub = openFolder(fd, QFile::encodeName(relative));
            ::close(fd);
            fd = sub;
        }
        Walker walker{*cancel};
        Entry root;
        if (!walker.visit(fd, root, 0) || cancel->load())
            return {};
        std::sort(root.children.begin(), root.children.end());
        QVariantList rows;
        for (const auto &entry : std::as_const(root.children)) {
            if (cancel->load())
                return {};
            rows.append(entry.data());
        }
        return {{"relative", relative}, {"path", QDir(home).filePath(relative)},
                {"bytes", root.bytes}, {"files", root.files}, {"skipped", walker.skipped}, {"rows", rows}};
    }));
}

void Backend::cancelDiskAnalysis() {
    if (m_diskCancel) {
        m_diskCancel->store(true);
        m_diskCancel.reset();
        emit analyzingDiskChanged();
    }
}
