#pragma once

#include <QPainterPath>
#include <QQuickPaintedItem>

class FlowItem : public QQuickPaintedItem {
    Q_OBJECT
    Q_PROPERTY(QVariantList rows MEMBER rows NOTIFY dataChanged)
    Q_PROPERTY(QStringList labels MEMBER labels NOTIFY dataChanged)
    Q_PROPERTY(double magnification MEMBER magnification NOTIFY dataChanged)
    Q_PROPERTY(double offsetY MEMBER offsetY NOTIFY dataChanged)
    Q_PROPERTY(int sourceIndex MEMBER sourceIndex NOTIFY changed)
    Q_PROPERTY(int typeIndex MEMBER typeIndex NOTIFY changed)
public:
    explicit FlowItem(QQuickItem *parent = nullptr);
    void paint(QPainter *painter) override;
    Q_INVOKABLE QPointF pick(QPointF point) const;
signals:
    void dataChanged();
    void changed();
private:
    struct Node {
        QString text;
        QColor color;
        double bytes = 0, cursor = 0;
        QRectF bar, label;
    };
    struct Band { int from, to; QPainterPath path; };
    void rebuild();
    bool active(const Band &band) const;
    QList<Node> sources, targets;
    QList<Band> bands;
    QVariantList rows;
    QStringList labels;
    double magnification = 1, offsetY = 0;
    int sourceIndex = -1, typeIndex = -1;
};
