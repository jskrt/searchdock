// SPDX-FileCopyrightText: 2026 Jaskeerat Sethi
// SPDX-License-Identifier: GPL-3.0-or-later
// searchdock: a dock for KDE Plasma (Wayland): pinned and running apps, a search icon that turns
// the dock into a search bar, and results that grow out of the dock's own glass.
//
//   searchdock              start the dock (a second launch opens the running dock's settings)
//   searchdock --settings   open the settings
//   searchdock --search     open the search (bind it to a key if you like)
#include "shell.h"

#include <QCommandLineParser>
#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QGuiApplication>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQmlComponent>
#include <QScreen>
#include <QQmlContext>
#include <QQuickWindow>
#include <QUrl>

static const auto kService = QStringLiteral("io.github.jskrt.searchdock");

int main(int argc, char *argv[])
{
    QCommandLineParser parser;
    parser.setApplicationDescription(QStringLiteral("A dock with apps and search in one pane of glass"));
    const QCommandLineOption helpOption = parser.addHelpOption();
    const QCommandLineOption versionOption = parser.addVersionOption();
    const QCommandLineOption settingsOption(QStringLiteral("settings"), QStringLiteral("Open the settings."));
    const QCommandLineOption searchOption(QStringLiteral("search"), QStringLiteral("Open the search."));
    parser.addOption(settingsOption);
    parser.addOption(searchOption);

    // Answer --help and --version before connecting to a display, so they work anywhere (a
    // terminal over SSH, a build container). Everything else is checked once the app is up, after
    // Qt has taken its own options (-platform and so on) out of the command line.
    {
        QCoreApplication cli(argc, argv);
        cli.setApplicationName(QStringLiteral("searchdock"));
        cli.setApplicationVersion(QStringLiteral(SEARCHDOCK_VERSION));
        if (parser.parse(cli.arguments()) && (parser.isSet(helpOption) || parser.isSet(versionOption) || parser.isSet(QStringLiteral("help-all")))) {
            parser.process(cli);   // prints and exits
        }
    }

    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("searchdock"));
    app.setApplicationVersion(QStringLiteral(SEARCHDOCK_VERSION));
    app.setOrganizationDomain(QStringLiteral("jskrt.github.io"));
    // Matches data/io.github.jskrt.searchdock.desktop, which asks KWin for the window list and thumbnails
    QGuiApplication::setDesktopFileName(kService);
    app.setWindowIcon(QIcon::fromTheme(kService));
    app.setQuitOnLastWindowClosed(false);
    parser.process(app);   // exits with a message on unknown options

    // One dock: if it's already running, hand the request over (a plain second launch = settings)
    auto bus = QDBusConnection::sessionBus();
    if (bus.interface()->isServiceRegistered(kService)) {
        const QString method = parser.isSet(searchOption) ? QStringLiteral("ToggleSearch") : QStringLiteral("ShowSettings");
        bus.call(QDBusMessage::createMethodCall(kService, QStringLiteral("/SearchDock"), kService, method));
        return 0;
    }

    // A dock surface needs Wayland (layer-shell); the window list needs KWin (KDE Plasma)
    if (QGuiApplication::platformName() != QLatin1String("wayland")) {
        qCritical("searchdock needs a Wayland session (it uses the layer-shell protocol); this one is \"%s\".",
                  qPrintable(QGuiApplication::platformName()));
        return 2;
    }
    if (!qEnvironmentVariable("XDG_CURRENT_DESKTOP").contains(QLatin1String("KDE"), Qt::CaseInsensitive)) {
        qWarning("searchdock is made for KDE Plasma: on other desktops the dock may show only pinned apps (no running windows).");
    }

    Shell shell;
    bus.registerObject(QStringLiteral("/SearchDock"), &shell, QDBusConnection::ExportScriptableSlots);
    bus.registerService(kService);

    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty(QStringLiteral("Shell"), &shell);
    // the QML is compiled into the program as a resource; one dock per screen
    QQmlComponent component(&engine, QUrl(QStringLiteral("qrc:/qt/qml/SearchDock/Main.qml")));
    if (component.isError()) {
        qCritical().noquote() << component.errorString();
        return 1;
    }
    shell.setWindowFactory([&component](QScreen *screen) -> QQuickWindow * {
        QObject *object = component.createWithInitialProperties({{QStringLiteral("screen"), QVariant::fromValue(screen)}});
        auto *window = qobject_cast<QQuickWindow *>(object);
        if (!window) {
            qCritical().noquote() << component.errorString();
            delete object;
        }
        return window;
    });
    if (parser.isSet(settingsOption)) {
        QMetaObject::invokeMethod(&shell, &Shell::ShowSettings, Qt::QueuedConnection);
    }
    if (parser.isSet(searchOption)) {
        QMetaObject::invokeMethod(&shell, &Shell::ToggleSearch, Qt::QueuedConnection);
    }
    return app.exec();
}
