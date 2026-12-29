#pragma once

#include <QQuickImageProvider>

// Serve both states from the same SVG, including on Qt's software renderer.
class NavigationIcons final : public QQuickImageProvider {
public:
    NavigationIcons();
    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;

private:
    QHash<QString, QImage> icons;
};
