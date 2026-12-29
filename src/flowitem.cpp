#include "flowitem.h"
#include "backend.h"
#include <QGuiApplication>
#include <QPainter>
#include <algorithm>

FlowItem::FlowItem(QQuickItem *parent) : QQuickPaintedItem(parent) {
    connect(this, &FlowItem::changed, this, [this] { update(); });
    connect(this, &FlowItem::dataChanged, this, &FlowItem::rebuild);
    connect(this, &QQuickItem::widthChanged, this, &FlowItem::rebuild);
    connect(this, &QQuickItem::heightChanged, this, &FlowItem::rebuild);
}

void FlowItem::rebuild() {
    sources.clear();
    targets.clear();
    bands.clear();
    update();
    if (width() < 120 || height() < 100 || rows.isEmpty())
        return;
    static const QColor colors[] = {"#ff796f","#ff9b74","#fabc84","#ffd590","#ffe9a5",
                                    "#ebeeb2","#c1efd1","#9be5df","#a7ccfa","#c5b7fc"};
    QList<QVariantList> values;
    for (const auto &label : labels)
        targets.append(Node{label, QColor("#9be5df"), 0, 0, {}, {}});
    double total = 0;
    for (const auto &row : rows) {
        const auto data = row.toMap();
        const auto sizes = data.value("types").toList();
        if (sizes.size() != labels.size()) {
            sources.clear();
            targets.clear();
            return;
        }
        values.append(sizes);
        const double bytes = data.value("bytes").toDouble();
        const int color = sources.size() % 10;
        sources.append(Node{data.value("name").toString(), colors[color], bytes, 0, {}, {}});
        total += bytes;
        for (int j = 0; j < sizes.size(); ++j)
            targets[j].bytes += sizes[j].toDouble();
    }

    // Reserve a label slot for every source, even tiny folders.
    // The same byte scale on both sides keeps ribbon thickness constant.
    auto count = [](const QList<Node> &nodes) {
        return std::count_if(nodes.begin(), nodes.end(), [](const Node &n){ return n.bytes > 0; });
    };
    const double usable = height() - 80;
    const double slot = std::min(34., usable * .72 / std::max(sources.size(), count(targets)));
    const double scale = (usable - slot * std::max(sources.size(), count(targets))) / std::max(1., total);
    const double left = std::min(160., width() * .26), right = width() - left;
    auto layout = [&](QList<Node> &nodes, bool source) {
        const double gap = source ? slot + usable * (magnification-1)/nodes.size() : slot;
        double y = (height() - total * scale - gap * (source ? nodes.size() : count(nodes))) / 2 + (source ? offsetY : 0);
        double lastLabel = -100;
        for (auto &node : nodes) {
            if (!source && !node.bytes) continue;
            const double thickness = node.bytes * scale;
            node.cursor = y + gap / 2;
            const double mid = node.cursor + thickness / 2;
            const double barHeight = std::max(std::min(4., gap*.7), thickness);
            node.bar = QRectF(source ? left - 6 : right, mid - barHeight/2, 6, barHeight);
            const double labelHeight = source ? 18 : 32;
            if (mid - lastLabel >= labelHeight && mid > 36 && mid < height()-32) {
                node.label = QRectF(source ? 10 : right + 14, mid - labelHeight/2, left - 24, labelHeight);
                lastLabel = mid;
            }
            y += thickness + gap;
        }
    };
    layout(sources, true);
    layout(targets, false);
    const double mid = width()/2;
    for (int i = 0; i < sources.size(); ++i) {
        for (int j = 0; j < targets.size(); ++j) {
            const double thickness = values[i][j].toDouble() * scale;
            if (thickness <= 0) continue;
            auto &a = sources[i].cursor;
            auto &b = targets[j].cursor;
            QPainterPath path;
            path.moveTo(left, a);
            path.cubicTo(mid, a, mid, b, right, b);
            a += thickness;
            b += thickness;
            path.lineTo(right, b);
            path.cubicTo(mid, b, mid, a, left, a);
            path.closeSubpath();
            bands.append({i, j, path});
        }
    }
}

bool FlowItem::active(const Band &band) const {
    return (sourceIndex < 0 || sourceIndex == band.from) && (typeIndex < 0 || typeIndex == band.to);
}

QPointF FlowItem::pick(QPointF point) const {
    for (const auto *nodes : {&sources, &targets}) {
        for (int i = 0; i < nodes->size(); ++i) {
            const auto &node = nodes->at(i);
            if (!node.bar.isEmpty() && (node.label.contains(point) || node.bar.adjusted(-4,-1,4,1).contains(point)))
                return nodes == &sources ? QPointF(i,-1) : QPointF(-1,i);
        }
    }
    QPointF hit(-1,-1);
    for (const auto &band : bands)
        if ((hit.x() < 0 || active(band)) && band.path.contains(point))
            hit = {double(band.from), double(band.to)};
    return hit;
}

void FlowItem::paint(QPainter *p) {
    p->setRenderHint(QPainter::Antialiasing);
    const bool focused = sourceIndex >= 0 || typeIndex >= 0;
    for (const auto &band : bands) {
        auto color = sources.at(band.from).color;
        color.setAlphaF(!focused ? .46 : active(band) ? .8 : .08);
        p->fillPath(band.path, color);
    }
    auto font = QGuiApplication::font();
    font.setPixelSize(12);
    p->setFont(font);
    for (const auto *nodes : {&sources, &targets}) {
        const bool source = nodes == &sources;
        for (const auto &node : *nodes) {
            if (node.bar.isEmpty()) continue;
            p->fillRect(node.bar, node.color);
            if (node.label.isEmpty()) continue;
            p->setPen(source ? node.color : QColor("#e1e5ea"));
            const auto label = p->fontMetrics().elidedText(node.text, Qt::ElideMiddle, node.label.width());
            p->drawText(node.label, Qt::AlignVCenter | (source ? Qt::AlignRight : Qt::AlignLeft),
                        source ? label : label + "\n" + Backend::formatBytes(node.bytes));
        }
    }
}
