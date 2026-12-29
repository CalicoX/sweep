// Sweep — Qt Quick system monitor and cleanup manager.

#if defined(__linux__)
#include <malloc.h>
#endif

#include <QGuiApplication>
#include <QIcon>
#include <QKeySequence>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#ifdef SWEEP_BLUR_BEHIND
#include <KWindowEffects>
#include <QQuickItem>
#endif
#include <QTimer>
#include <QUrl>

#include "backend.h"
#include "resident.h"
#include "sceneitem.h"
#include "flowitem.h"
#include "navigationicons.h"
#include "theme.h"
#include "translator.h"

int main(int argc, char *argv[]) {
#ifdef __GLIBC__
    // Large, short-lived image decodes and shader compilations otherwise
    // leave a high-water heap in each worker's arena. Keep this process local,
    // and respect allocator overrides supplied by the launcher.
    if (!qEnvironmentVariableIsSet("MALLOC_ARENA_MAX"))
        mallopt(M_ARENA_MAX, 2);
    if (!qEnvironmentVariableIsSet("MALLOC_MMAP_THRESHOLD_"))
        mallopt(M_MMAP_THRESHOLD, 128 * 1024);
    if (!qEnvironmentVariableIsSet("MALLOC_TRIM_THRESHOLD_"))
        mallopt(M_TRIM_THRESHOLD, 256 * 1024);
#endif
    // The atlas holds only small icons and previews. Qt's default tracks
    // display size and can reserve 32 MiB or more on a high-DPI monitor.
    if (!qEnvironmentVariableIsSet("QSG_ATLAS_WIDTH"))
        qputenv("QSG_ATLAS_WIDTH", "1024");
    if (!qEnvironmentVariableIsSet("QSG_ATLAS_HEIGHT"))
        qputenv("QSG_ATLAS_HEIGHT", "1024");

    QQuickWindow::setDefaultAlphaBuffer(true);

    // Wayland may supply OpenGL ES. Leave the context version to Qt and
    // check it in SceneView before loading the platform's shaders.
    if (!qEnvironmentVariableIsSet("QSG_RHI_BACKEND"))
        QQuickWindow::setGraphicsApi(QSGRendererInterface::OpenGL);
    qmlRegisterType<SceneItem>("Sweep.Graphics", 1, 0, "SceneView");
    qmlRegisterType<FlowItem>("Sweep.Graphics", 1, 0, "FlowView");

    QGuiApplication app(argc, argv);
    app.setApplicationName("sweep");
    app.setApplicationVersion("0.1.0");

    // Matches the window to sweep.desktop, so the compositor (Wayland app_id)
    // and the launcher pick up the installed icon. The compiled-in copy covers
    // a run from build/, and needs qt6-svg's icon engine.
    app.setDesktopFileName("sweep");
    app.setWindowIcon(QIcon::fromTheme("sweep", QIcon(":/sweep.svg")));

    Resident resident;
    const bool preview = qEnvironmentVariableIsSet("OMARCHY_LOOK_SCREENSHOT");
    const auto args = app.arguments();
    const bool background = args.contains("--background");
    const bool performance = args.contains("--performance");
    if (!preview) {
        int result = resident.start(args.contains("--quit") ? "quit" : background ? "background" : performance ? "performance" : "show");
        if (result >= 0) return result;
    }
    app.setQuitOnLastWindowClosed(false);
    QQuickStyle::setStyle("Material");
    app.setFont(Theme::interfaceFont());

    // Installed before anything is translated, and every qsTr() binding is
    // re-evaluated when the Omarchy language changes.
    Translator translator;
    app.installTranslator(&translator);

    Theme theme;
    Backend backend;
    translator.setLanguageOverride(backend.uiLanguage());
    QObject::connect(&backend, &Backend::uiLanguageChanged, &translator, &Translator::setLanguageOverride);

    QQmlApplicationEngine engine;
    engine.addImageProvider("navigation", new NavigationIcons);
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    engine.rootContext()->setContextProperty("translator", &translator);
    engine.rootContext()->setContextProperty("theme", &theme);
    engine.rootContext()->setContextProperty("backend", &backend);
    engine.setInitialProperties({{"backgroundStart", background}, {"currentPage", performance ? "performance" : "overview"}});
    engine.load(QUrl("qrc:/Main.qml"));
    if (engine.rootObjects().isEmpty())
        return 1;

    auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
    window->setPersistentSceneGraph(false);
    window->setPersistentGraphics(false);
    QObject::connect(window, &QWindow::visibleChanged, window, [window](bool visible) {
        if (!visible) window->releaseResources();
    });
    resident.attach(&backend, window);
    if (background) backend.setMonitorPage("");
#ifdef SWEEP_BLUR_BEHIND
    if (window && (app.platformName().startsWith("wayland") || app.platformName() == "xcb")) {
        if (auto *pane = window->findChild<QQuickItem *>("sidebar")) {
            const auto syncBlur = [window, pane] {
                const bool enabled = pane->isVisible() && pane->x() == 0 && pane->width() > 0;
                KWindowEffects::enableBlurBehind(window, enabled, QRegion(pane->mapRectToScene(pane->boundingRect()).toRect()));
            };
            QObject::connect(pane, &QQuickItem::widthChanged, pane, syncBlur);
            QObject::connect(pane, &QQuickItem::heightChanged, pane, syncBlur);
            QObject::connect(pane, &QQuickItem::visibleChanged, pane, syncBlur);
            syncBlur();
        }
    }
#endif

    // `omarchy agent look app` runs the app offscreen with these set, to see
    // the window without a display: size it to OMARCHY_LOOK_SIZE when given,
    // press the keys in OMARCHY_LOOK_KEYS through the window's Shortcuts,
    // save it once it has settled, and quit.
    if (const QString shot = qEnvironmentVariable("OMARCHY_LOOK_SCREENSHOT"); !shot.isEmpty()) {
        const QStringList size = qEnvironmentVariable("OMARCHY_LOOK_SIZE").split('x');
        if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst()); window && size.size() == 2)
            window->resize(size[0].toInt(), size[1].toInt());
        const QStringList keys = qEnvironmentVariable("OMARCHY_LOOK_KEYS").split(' ', Qt::SkipEmptyParts);
        for (int i = 0; i < keys.size(); ++i) {
            QTimer::singleShot(800 + i * 300, &app, [&engine, key = QKeySequence(keys[i])] {
                for (QObject *shortcut : engine.rootObjects().constFirst()->findChildren<QObject *>()) {
                    if (qstrcmp(shortcut->metaObject()->className(), "QQuickShortcut") == 0
                        && shortcut->property("enabled").toBool()
                        && QKeySequence(shortcut->property("sequence").toString()) == key) {
                        QMetaObject::invokeMethod(shortcut, "activated");
                        break;
                    }
                }
            });
        }
        const int delay = qEnvironmentVariableIsSet("OMARCHY_LOOK_DELAY_MS") ? qEnvironmentVariableIntValue("OMARCHY_LOOK_DELAY_MS") : 1500;
        QTimer::singleShot(800 + keys.size() * 300 + delay, &app, [&engine, shot] {
            if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst()))
                window->grabWindow().save(shot);
            QCoreApplication::exit(0);
        });
    }

    return app.exec();
}
