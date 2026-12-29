#include "navigationicons.h"

#include <QDir>
#include <QImageReader>

NavigationIcons::NavigationIcons() : QQuickImageProvider(QQuickImageProvider::Image) {
    // Rasterize once at 4x sidebar size. Both renderers use the same artwork.
    const QDir folder(":/icons");
    for (const auto &file : folder.entryList({"*.svg"}, QDir::Files)) {
        QImageReader reader(folder.filePath(file));
        reader.setScaledSize({96, 96});
        auto image = reader.read().convertToFormat(QImage::Format_ARGB32);
        if (image.isNull()) {
            qWarning() << file << reader.errorString();
            continue;
        }
        const auto name = QFileInfo(file).baseName();
        icons.insert(name, image);
        for (int y = 0; y < image.height(); ++y) {
            auto *pixels = reinterpret_cast<QRgb *>(image.scanLine(y));
            for (int x = 0; x < image.width(); ++x) {
                // Keep the glass layers distinct against the dark sidebar.
                const int gray = 46 + qGray(pixels[x]) * 203 / 255;
                pixels[x] = qRgba(gray, gray, gray, qAlpha(pixels[x]));
            }
        }
        icons.insert("gray/" + name, image);
    }
}

QImage NavigationIcons::requestImage(const QString &id, QSize *size, const QSize &) {
    const auto image = icons.value(id);
    if (size)
        *size = image.size();
    return image;
}
