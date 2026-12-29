#include "sceneitem.h"

#include <QElapsedTimer>
#include <QFile>
#include <QMatrix4x4>
#include <QOpenGLBuffer>
#include <QOpenGLContext>
#include <QOpenGLExtraFunctions>
#include <QOpenGLFramebufferObject>
#include <QOpenGLShaderProgram>
#include <QOpenGLVertexArrayObject>
#include <QPointer>
#include <QQuickOpenGLUtils>
#include <QtMath>
#include <array>
#include <cstring>
#include <memory>
#include <vector>

namespace {

// The Three.js build step emits immutable, shared geometry and ordered draw
// lists. Joint animations move a subtree. Channels update a batch of instances.
enum class Joint { Static, Tower, Fan, Memory, Disk, Rotor, Scanner, Platter, Plug, Rocket, Jet, Shield, Heart };
enum class Channel { Static, Selection, Dust, Signature, Files, Apps, Sparks, Traces, HeartTint, Score, Pulse };
struct Shader {
    const char *vertex, *fragment;
};
struct Node {
    int parent;
    Joint joint;
    float matrix[16];
};
struct Draw {
    int node, program, firstIndex, indexCount, firstInstance, instanceCount;
    Channel channel;
    bool ownsBatch, transparent;
    int side, column;
    unsigned tint;
    float opacity, core;
};
struct Scene {
    const char *name;
    unsigned light;
    std::vector<Node> nodes;
    std::vector<Draw> draws;
};
struct Instance {
    float matrix[16]; // column-major, shared with GLSL
    float color[3];
    void paint(unsigned rgb, float power = 1) {
        color[0] = (rgb >> 16) * (power / 255);
        color[1] = ((rgb >> 8) & 255) * (power / 255);
        color[2] = (rgb & 255) * (power / 255);
    }
};
static_assert(sizeof(Instance) == 19 * sizeof(float));
#include "scene.inc"

constexpr unsigned gold = 0xffb456, cyan = 0x54edff, mint = 0x52ffbc, rose = 0xf0647a;
constexpr unsigned ice = 0x68b5ff, navy = 0x213753, steel = 0x515157;
constexpr float tau = 6.28318530718f;

QVector3D rgb(unsigned c) {
    return QVector3D(c >> 16, (c >> 8) & 255, c & 255) / 255;
}

float pulseY(float x) {
    for (size_t i = 1; i < std::size(pulsePath); ++i) {
        const auto a = pulsePath[i - 1], b = pulsePath[i];
        if (x <= b.x())
            return a.y() + (b.y() - a.y()) * (x - a.x()) / (b.x() - a.x());
    }
    return 0;
}

class SceneRenderer final : public QQuickFramebufferObject::Renderer, protected QOpenGLExtraFunctions {
public:
    QOpenGLFramebufferObject *createFramebufferObject(const QSize &size) override {
        QOpenGLFramebufferObjectFormat format;
        format.setAttachment(QOpenGLFramebufferObject::CombinedDepthStencil);
        format.setSamples(4);
        return new QOpenGLFramebufferObject(size, format);
    }

    void synchronize(QQuickFramebufferObject *item) override {
        auto *view = static_cast<SceneItem *>(item);
        owner = view;
        const Scene *next = &scenes[0];
        for (const auto &candidate : scenes)
            if (view->mode == QLatin1String(candidate.name))
                next = &candidate;
        if (scene != next) {
            scene = next;
            matrices.resize(scene->nodes.size());
            scan = 0;
            dirty = true;
        }
        if (view->payload != payload) {
            payload = view->payload;
            dirty = true;
        }
        angles = view->angles;
        levels = view->levels;
    }

    void render() override;

private:
    bool initialize();
    QOpenGLShaderProgram *program(int index);
    void animate();
    void updateBatch(const Draw &draw);
    void bindInstances(int first);
    void draw(const Draw &d, const QMatrix4x4 &modelView, bool floor = false);
    void pass(bool reflected);

    QPointer<SceneItem> owner;
    const Scene *scene = nullptr;
    QVariantMap payload;
    QPointF angles, levels;
    bool dirty = true, initialized = false, failed = false;
    QElapsedTimer timer;
    float time = 0, scan = 0, fanAngle = 0, pulse = 0, spacing = 0, pixel = 0;
    QVector2D span, bases[2];
    std::vector<QMatrix4x4> matrices;
    QMatrix4x4 view, projection;
    QOpenGLBuffer vertices, indices{QOpenGLBuffer::IndexBuffer}, instances;
    QOpenGLVertexArrayObject vao;
    std::unique_ptr<QOpenGLFramebufferObject> mirror;
    std::array<std::unique_ptr<QOpenGLShaderProgram>, std::size(shaders)> programs;
    std::vector<Instance> batch;
};

bool SceneRenderer::initialize() {
    auto *context = QOpenGLContext::currentContext();
    const auto minimum = context->isOpenGLES() ? qMakePair(3, 0) : qMakePair(3, 3);
    if (context->format().version() < minimum)
        return false;
    initializeOpenGLFunctions();
    glActiveTexture(GL_TEXTURE0);
    QFile file(":/scene.bin");
    if (!file.open(QFile::ReadOnly) || file.size() != vertexBytes + indexBytes + instanceBytes)
        return false;
    const auto bytes = file.readAll();
    if (!vao.create() || !vertices.create() || !indices.create() || !instances.create())
        return false;
    {
        QOpenGLVertexArrayObject::Binder binder(&vao);
        vertices.bind();
        vertices.allocate(bytes.constData(), vertexBytes);
        indices.bind();
        indices.allocate(bytes.constData() + vertexBytes, indexBytes);
        const int sizes[] = {3, 3, 2, 3};
        quintptr offset = 0;
        for (int i = 0; i < 4; i++) {
            glEnableVertexAttribArray(i);
            glVertexAttribPointer(i, sizes[i], GL_FLOAT, GL_FALSE, 11 * sizeof(float),
                                  reinterpret_cast<const void *>(offset));
            offset += sizes[i] * sizeof(float);
        }
        batch.resize(instanceBytes / sizeof(Instance));
        std::memcpy(batch.data(), bytes.constData() + vertexBytes + indexBytes, instanceBytes);
        instances.bind();
        instances.setUsagePattern(QOpenGLBuffer::DynamicDraw);
        instances.allocate(batch.data(), instanceBytes);
        for (int i = 4; i < 9; ++i) {
            glEnableVertexAttribArray(i);
            glVertexAttribDivisor(i, 1);
        }
        bindInstances(0);
    }
    QOpenGLFramebufferObjectFormat format;
    format.setAttachment(QOpenGLFramebufferObject::Depth);
    format.setMipmap(true);
    mirror = std::make_unique<QOpenGLFramebufferObject>(384, 192, format);
    if (!mirror->isValid())
        return false;
    glBindTexture(GL_TEXTURE_2D, mirror->texture());
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR_MIPMAP_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    return true;
}

// Use the original display-space Three.js shader bodies on desktop GL and GLES.
QOpenGLShaderProgram *SceneRenderer::program(int index) {
    auto &p = programs[index];
    if (p)
        return p.get();
    const QByteArray prefix = QOpenGLContext::currentContext()->isOpenGLES()
                                  ? "#version 300 es\nprecision highp float;\n"
                                  : "#version 330 core\n";
    const auto vs = prefix + R"(
        #define varying out
        layout(location=0) in vec3 position;
        layout(location=1) in vec3 normal;
        layout(location=2) in vec2 uv;
        layout(location=4) in mat4 instanceMatrix;
        layout(location=8) in vec3 instanceColor;
        uniform mat4 projectionMatrix, modelViewMatrix;
        uniform mat3 normalMatrix;
    )" + shaders[index].vertex;
    const auto fs = prefix + R"(
        #define varying in
        #define texture2D texture
        #define gl_FragColor fragColor
        out vec4 fragColor;
    )" + shaders[index].fragment;
    p = std::make_unique<QOpenGLShaderProgram>();
    if (!p->addCacheableShaderFromSourceCode(QOpenGLShader::Vertex, vs) ||
        !p->addCacheableShaderFromSourceCode(QOpenGLShader::Fragment, fs) || !p->link()) {
        qWarning() << "Sweep shader" << index << p->log();
        failed = true;
        return nullptr;
    }
    return p.get();
}

void SceneRenderer::animate() {
    const float dt = timer.isValid() ? qMin(.1f, timer.restart() / 1000.f) : .016f;
    if (!timer.isValid())
        timer.start();
    const bool scanning = payload.value("scanning").toBool() || payload.value("cleaning").toBool();
    scan += ((scanning ? 1.f : 0.f) - scan) * (1 - std::exp(-dt * 12));
    time += dt * (1 + scan * .76f);
    fanAngle = std::fmod(fanAngle - dt * (2.3f + 4.6f * scan), tau);
    pulse = (std::fmod(time * .64f, 1.f) - .5f) * 3.04f;
    const auto size = framebufferObject()->size();
    const float aspect = float(size.width()) / size.height();
    const bool home = scene == &scenes[0];
    spacing = qBound(2.22f, aspect * 1.03f, 3.05f);
    const float height = home ? qMax(3.85f, (spacing + 5.55f) / aspect) : qMax(3.87f, 7.52f / aspect);
    span = QVector2D(height * aspect, height);
    pixel = height / size.height();
    projection.setToIdentity();
    projection.ortho(-span.x() / 2, span.x() / 2, -height / 2, height / 2, .1f, 40.f);
    view.setToIdentity();
    QMatrix4x4 root;
    if (home) {
        view.translate(0, 0, -10);
        view.rotate(qRadiansToDegrees(angles.y()), 1, 0, 0);
        view.translate(0, -1.06f, 0);
    } else {
        view.translate(0, 0, -10);
        root.rotate(qRadiansToDegrees(angles.y()), 1, 0, 0);
        root.rotate(qRadiansToDegrees(angles.x()), 0, 1, 0);
    }

    for (size_t i = 0; i < matrices.size(); ++i) {
        const Node &node = scene->nodes[i];
        QMatrix4x4 m(node.matrix);
        switch (node.joint) {
        case Joint::Tower:
        case Joint::Memory:
        case Joint::Disk: {
            const bool disk = node.joint == Joint::Disk;
            const float x =
                node.joint == Joint::Tower ? -2.35f - (spacing - 2.22f) * .55f : (disk ? spacing : 0) - .16f;
            m.translate(x, 0, disk ? -.32f : .32f);
            m.rotate(qRadiansToDegrees(angles.x()), 0, 1, 0);
            if (node.joint != Joint::Tower)
                bases[disk] = (view * m).column(3).toVector2D();
            break;
        }
        case Joint::Fan:
            m.rotate(qRadiansToDegrees(fanAngle), 0, 0, 1);
            break;
        case Joint::Rotor:
            m.rotate(qRadiansToDegrees(-time * .68f), 0, 0, 1);
            break;
        case Joint::Scanner:
            m(1, 3) = .8f * std::sin(time * 1.42f);
            break;
        case Joint::Platter:
            m.rotate(qRadiansToDegrees(time * .21f), 0, 0, 1);
            break;
        case Joint::Plug:
            m(1, 3) = 1.32f + .096f * std::sin(time * 1.65f);
            break;
        case Joint::Rocket:
            m(1, 3) = .07f + .06f * std::sin(time * 2);
            break;
        case Joint::Jet: {
            const float thrust =
                payload.value("enabledCount").toFloat() / qMax(1, payload.value("totalCount").toInt());
            if (thrust <= 0)
                m.fill(0);
            else
                m.scale(1, .6f + .41f * thrust + .05f * std::sin(17 * time), 1);
            break;
        }
        case Joint::Shield:
            m.rotate(qRadiansToDegrees(.33f + .27f * std::sin(time * .75f)), 0, 1, 0);
            break;
        case Joint::Heart:
            m.scale(1 + .087f * std::exp(-45 * pulse * pulse));
            break;
        case Joint::Static:
            break;
        }
        matrices[i] = (node.parent < 0 ? root : matrices[node.parent]) * m;
    }
}

void SceneRenderer::updateBatch(const Draw &d) {
    auto *data = batch.data() + d.firstInstance;
    const int n = d.instanceCount;
    switch (d.channel) {
    case Channel::Selection: {
        const double ratio =
            payload.value("selectedBytes").toDouble() / qMax(1., payload.value("totalBytes").toDouble());
        for (int i = 0; i < n; ++i)
            data[i].paint(i < qRound(n * ratio) ? gold : navy);
        break;
    }
    case Channel::Dust:
        for (int i = 0; i < n; ++i) {
            const float u = std::fmod(i * .618f + time * .18f, 1.f);
            const float r = (1 - u) * 1.58f, a = i * 2.4f - u * 4;
            QMatrix4x4 m;
            m.translate(r * std::cos(a), r * std::sin(a), .58f + r * .68f);
            m.rotate(qRadiansToDegrees(a), 0, 0, 1);
            m.rotate(qRadiansToDegrees(a), 1, 0, 0);
            m.scale(qMax(.0001f, (.032f + .087f * (i % 5) / 4) * std::sin(u * tau / 2)));
            std::memcpy(data[i].matrix, m.constData(), sizeof(data[i].matrix));
        }
        break;
    case Channel::Signature: {
        const int count = payload.value("groupCount").toInt();
        for (int i = 0; i < n; ++i) {
            data[i].matrix[0] = (i + count) % 3 ? .016f : .039f;
            data[i].paint(count ? cyan : steel);
        }
        break;
    }
    case Channel::Files: {
        const auto rows = payload.value("files").toList();
        double sum = 0, end = 0;
        for (const auto &row : rows)
            sum += row.toMap().value("sizeBytes").toDouble();
        constexpr unsigned palette[] = {gold, ice, cyan, 0x597baf};
        int j = 0;
        for (int i = 0; i < n; ++i) {
            while (j < rows.size() && end <= sum * (i + .5) / n)
                end += rows[j++].toMap().value("sizeBytes").toDouble();
            data[i].paint(sum > 0 && j > 0 ? palette[(j - 1) % 4] : 0x375070);
        }
        break;
    }
    case Channel::Apps: {
        const auto rows = payload.value("apps").toList();
        for (int i = 0; i < n; ++i)
            data[i].paint(i >= rows.size() ? steel : rows[i].toMap().value("residueCount").toInt() ? gold : cyan);
        break;
    }
    case Channel::Sparks:
        for (int i = 0; i < n; ++i) {
            const float f = std::fmod(time + i * .618f, 1.f), r = .024f * (1 - f);
            auto *m = data[i].matrix;
            m[0] = m[10] = r;
            m[5] = r * 3;
            m[12] = .33f * std::sin(i * 7);
            m[13] = -f - .05f;
            m[14] = .2f * std::cos(i);
        }
        break;
    case Channel::Traces: {
        const int count = qMin(n, payload.value("traceCount").toInt());
        for (int i = 0; i < count; ++i) {
            data[i].matrix[12] = 1.52f * std::cos(tau * i / count);
            data[i].matrix[13] = 1.52f * std::sin(tau * i / count);
            data[i].paint(i < payload.value("cleanableCount").toInt() ? gold : ice);
        }
        break;
    }
    case Channel::HeartTint:
    case Channel::Score: {
        const float score = payload.value("healthScore").toFloat();
        const auto tint = score >= 75 ? mint : score >= 50 ? gold : rose;
        if (d.channel == Channel::HeartTint)
            data[0].paint(tint, .75f);
        else
            for (int i = 0; i < n; ++i)
                data[i].paint(i < qRound(score * n / 100) ? tint : navy);
        break;
    }
    case Channel::Pulse:
        data[0].matrix[12] = pulse;
        data[0].matrix[13] = pulseY(pulse);
        break;
    case Channel::Static:
        return;
    }
    instances.write(d.firstInstance * sizeof(Instance), data, n * sizeof(Instance));
}

void SceneRenderer::draw(const Draw &d, const QMatrix4x4 &modelView, bool floor) {
    auto *p = program(d.program);
    if (!p || !p->bind()) {
        failed = true;
        return;
    }
    if (floor || d.transparent) {
        glEnable(GL_BLEND);
        glDepthMask(GL_FALSE);
    } else {
        glDisable(GL_BLEND);
        glDepthMask(GL_TRUE);
    }
    if (d.side == 2)
        glDisable(GL_CULL_FACE);
    else {
        glEnable(GL_CULL_FACE);
        glCullFace(d.side == 1 ? GL_FRONT : GL_BACK);
    }
    p->setUniformValue("pixel", pixel);
    if (floor) {
        p->setUniformValue("reflection", 0);
        p->setUniformValue("span", span);
        p->setUniformValue("a", bases[0]);
        p->setUniformValue("b", bases[1]);
        p->setUniformValue("pitch", float(angles.y()));
        p->setUniformValue("yaw", float(angles.x()));
        p->setUniformValue("tint", rgb(scene->light));
    } else {
        p->setUniformValue("projectionMatrix", projection);
        p->setUniformValue("modelViewMatrix", modelView);
        p->setUniformValue("normalMatrix", modelView.normalMatrix());
        if (d.firstInstance >= 0) {
            p->setUniformValue("opacity", d.opacity);
            p->setUniformValue("core", d.core);
        } else {
            p->setUniformValue("clockTime", time);
            p->setUniformValue("scan", scan);
            p->setUniformValue("level", float(d.column ? levels.y() : levels.x()));
            p->setUniformValue("tint", rgb(d.tint));
        }
    }
    const auto *offset = reinterpret_cast<const void *>(d.firstIndex * sizeof(GLuint));
    if (d.firstInstance < 0) {
        glDrawElements(GL_TRIANGLES, d.indexCount, GL_UNSIGNED_INT, offset);
        return;
    }
    int count = d.instanceCount;
    if (d.channel == Channel::Traces)
        count = qBound(0, payload.value("traceCount").toInt(), count);
    if (!count)
        return;
    bindInstances(d.firstInstance);
    glDrawElementsInstanced(GL_TRIANGLES, d.indexCount, GL_UNSIGNED_INT, offset, count);
}

void SceneRenderer::bindInstances(int first) {
    for (int i = 0; i < 5; ++i) {
        const auto start = first * sizeof(Instance) + i * 4 * sizeof(float);
        glVertexAttribPointer(4 + i, i == 4 ? 3 : 4, GL_FLOAT, GL_FALSE, sizeof(Instance),
                              reinterpret_cast<const void *>(start));
    }
}

void SceneRenderer::pass(bool reflected) {
    auto camera = view;
    if (reflected)
        camera.scale(1, -1, 1);
    glFrontFace(reflected ? GL_CW : GL_CCW);
    glEnable(GL_DEPTH_TEST);
    for (const auto &d : scene->draws) {
        if (failed)
            break;
        if (matrices[d.node](3, 3) != 0)
            draw(d, camera * matrices[d.node]);
    }
}

void SceneRenderer::render() {
    if (failed)
        return;
    auto *target = framebufferObject();
    if (!initialized) {
        initialized = initialize();
        failed = !initialized;
    }
    if (!failed) {
        glActiveTexture(GL_TEXTURE0);
        animate();
        QOpenGLVertexArrayObject::Binder binder(&vao);
        instances.bind();
        // Glow sprites and their emitters share a single transform range.
        for (const auto &d : scene->draws) {
            if (d.channel == Channel::Static || !d.ownsBatch)
                continue;
            const bool animated =
                d.channel == Channel::Pulse || d.channel == Channel::Dust || d.channel == Channel::Sparks;
            if (dirty || animated)
                updateBatch(d);
        }
        dirty = false;
        glDisable(GL_SCISSOR_TEST);
        glDisable(GL_STENCIL_TEST);
        glDepthFunc(GL_LEQUAL);
        glBlendFuncSeparate(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA, GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
        glClearColor(0, 0, 0, 0);
        glBindTexture(GL_TEXTURE_2D, 0);
        mirror->bind();
        glViewport(0, 0, mirror->width(), mirror->height());
        glDepthMask(GL_TRUE);
        glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
        pass(true);
        target->bind();
        glViewport(0, 0, target->width(), target->height());
        glDepthMask(GL_TRUE);
        glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
        glBindTexture(GL_TEXTURE_2D, mirror->texture());
        glGenerateMipmap(GL_TEXTURE_2D);
        glFrontFace(GL_CCW);
        glDisable(GL_DEPTH_TEST);
        draw(floors[scene != &scenes[0]].draws.front(), QMatrix4x4(), true);
        pass(false);
        glBindTexture(GL_TEXTURE_2D, 0);
        glDepthMask(GL_TRUE);
        instances.release();
    }
    QQuickOpenGLUtils::resetOpenGLState();
    if (failed && owner)
        QMetaObject::invokeMethod(owner, &SceneItem::reportFailure, Qt::QueuedConnection);
}

} // namespace

SceneItem::SceneItem(QQuickItem *parent) : QQuickFramebufferObject(parent) {
    setMirrorVertically(true);
    connect(this, &SceneItem::sceneChanged, this, &QQuickItem::update);
    connect(&clock, &QTimer::timeout, this, &QQuickItem::update);
}

QQuickFramebufferObject::Renderer *SceneItem::createRenderer() const {
    return new SceneRenderer;
}

void SceneItem::setFrameInterval(int ms) {
    if (ms == frameInterval() || failure)
        return;
    if (ms > 0)
        clock.start(ms);
    else
        clock.stop();
    emit frameIntervalChanged();
}

void SceneItem::reportFailure() {
    failure = true;
    clock.stop();
    emit failedChanged();
    emit frameIntervalChanged();
}
