#pragma once

#include <QQuickFramebufferObject>
#include <QTimer>

// QML owns the pointer interaction and labels. The render thread only reads
// this small snapshot during synchronize(), while the GUI thread is blocked.
class SceneItem : public QQuickFramebufferObject {
    Q_OBJECT
    Q_PROPERTY(QString mode MEMBER mode NOTIFY sceneChanged)
    Q_PROPERTY(QVariantMap payload MEMBER payload NOTIFY sceneChanged)
    Q_PROPERTY(QPointF angles MEMBER angles NOTIFY sceneChanged)
    Q_PROPERTY(QPointF levels MEMBER levels NOTIFY sceneChanged)
    Q_PROPERTY(int frameInterval READ frameInterval WRITE setFrameInterval NOTIFY frameIntervalChanged)
    Q_PROPERTY(bool failed READ failed NOTIFY failedChanged)

public:
    explicit SceneItem(QQuickItem *parent = nullptr);
    Renderer *createRenderer() const override;

    QString mode;
    QVariantMap payload;
    QPointF angles;
    QPointF levels;
    int frameInterval() const { return clock.isActive() ? clock.interval() : 0; }
    void setFrameInterval(int ms);
    bool failed() const { return failure; }

public slots:
    void reportFailure();

signals:
    void sceneChanged();
    void frameIntervalChanged();
    void failedChanged();

private:
    QTimer clock;
    bool failure = false;
};
