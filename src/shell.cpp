// SPDX-FileCopyrightText: 2026 Jaskeerat Sethi
// SPDX-License-Identifier: GPL-3.0-or-later
#include "shell.h"

#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusReply>
#include <QDBusServiceWatcher>

#include <KConfigGroup>
#include <KDesktopFile>
#include <KGlobalAccel>
#include <KSharedConfig>
#include <KWindowEffects>
#include <LayerShellQt/Window>

#include <QAction>
#include <QCoreApplication>
#include <QDBusConnection>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFileSystemWatcher>
#include <QGuiApplication>
#include <QProcess>
#include <QQuickWindow>
#include <QRegion>
#include <QScreen>
#include <QTimer>
#include <QStandardPaths>
#include <QUrl>
#include <QtMath>
#include <tuple>
#include <qpa/qplatformnativeinterface.h>
#include <wayland-client.h>

namespace
{
const auto kDesktopId = QStringLiteral("io.github.jskrt.searchdock");

// A rounded rectangle as a region, built from 1px rows near the corners (regions are made of
// rectangles); used for both the blur and the clickable area.
QRegion roundedRegion(const QRect &r, int radius)
{
    if (r.isEmpty()) {
        return {};
    }
    radius = qMin(radius, qMin(r.width(), r.height()) / 2);
    QRegion region(r.adjusted(0, radius, 0, -radius));
    for (int i = 0; i < radius; ++i) {
        const double dy = radius - i - 0.5;
        const int inset = radius - int(std::round(std::sqrt(double(radius) * radius - dy * dy)));
        region += QRect(r.left() + inset, r.top() + i, r.width() - 2 * inset, 1);
        region += QRect(r.left() + inset, r.bottom() - i, r.width() - 2 * inset, 1);
    }
    return region;
}

// Which parts of the window take clicks (Wayland input region); the rest clicks through.
// (QWindow::setMask can't be used: on Wayland it also stops the window from being drawn there.)
void setInputRegion(QWindow *window, const QRegion &region)
{
    auto *native = QGuiApplication::platformNativeInterface();
    auto *surface = static_cast<wl_surface *>(native->nativeResourceForWindow("surface", window));
    auto *compositor = static_cast<wl_compositor *>(native->nativeResourceForIntegration("compositor"));
    if (!surface || !compositor) {
        return;
    }
    wl_region *wlRegion = wl_compositor_create_region(compositor);
    for (const QRect &r : region) {
        wl_region_add(wlRegion, r.x(), r.y(), r.width(), r.height());
    }
    wl_surface_set_input_region(surface, wlRegion);
    wl_region_destroy(wlRegion);
    window->requestUpdate();   // the region applies with the next frame
}

// First run: start with the same pinned apps as Plasma's task manager, if there is one
QStringList plasmaDockLaunchers()
{
    KSharedConfig::Ptr applets = KSharedConfig::openConfig(QStringLiteral("plasma-org.kde.plasma.desktop-appletsrc"));
    KConfigGroup containments(applets, QStringLiteral("Containments"));
    for (const QString &c : containments.groupList()) {
        KConfigGroup appletsGroup = containments.group(c).group(QStringLiteral("Applets"));
        for (const QString &a : appletsGroup.groupList()) {
            KConfigGroup applet = appletsGroup.group(a);
            const QString plugin = applet.readEntry("plugin");
            if (plugin == QLatin1String("org.kde.plasma.icontasks") || plugin == QLatin1String("org.kde.plasma.taskmanager")) {
                const QStringList list = applet.group(QStringLiteral("Configuration")).group(QStringLiteral("General")).readEntry("launchers", QStringList());
                if (!list.isEmpty()) {
                    return list;
                }
            }
        }
    }
    return {QStringLiteral("applications:org.kde.dolphin.desktop"), QStringLiteral("applications:org.kde.konsole.desktop"),
            QStringLiteral("applications:systemsettings.desktop")};
}

QString autostartPath()
{
    return QStandardPaths::writableLocation(QStandardPaths::ConfigLocation) + QStringLiteral("/autostart/") + kDesktopId + QStringLiteral(".desktop");
}
}

Shell::Shell(QObject *parent)
    : QObject(parent)
    , m_config(KSharedConfig::openConfig(QStringLiteral("searchdockrc")))
{
    // Logging in: while Plasma's splash is up, stay shown; when it goes, show a moment longer, so
    // the dock is there when the desktop arrives (and then hides as usual)
    const QString splashService = QStringLiteral("org.kde.KSplash");
    auto *splashWatcher = new QDBusServiceWatcher(splashService, QDBusConnection::sessionBus(),
                                                  QDBusServiceWatcher::WatchForRegistration | QDBusServiceWatcher::WatchForUnregistration, this);
    connect(splashWatcher, &QDBusServiceWatcher::serviceRegistered, this, [this] {
        m_splash = true;
        updateSplashUp();
    });
    connect(splashWatcher, &QDBusServiceWatcher::serviceUnregistered, this, [this] {
        m_splash = false;
        updateSplashUp();
        Q_EMIT peekRequested(2500);
        if (!m_locked) {
            Q_EMIT arriveRequested();
        }
    });
    m_splash = QDBusConnection::sessionBus().interface()->isServiceRegistered(splashService);
    // …and the same for the screen locker (with the seamless login, unlocking is logging in)
    QDBusConnection::sessionBus().connect(QStringLiteral("org.freedesktop.ScreenSaver"), QStringLiteral("/ScreenSaver"),
                                          QStringLiteral("org.freedesktop.ScreenSaver"), QStringLiteral("ActiveChanged"),
                                          this, SLOT(onScreenLockChanged(bool)));
    const QDBusReply<bool> active = QDBusConnection::sessionBus().call(
        QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.ScreenSaver"), QStringLiteral("/ScreenSaver"),
                                       QStringLiteral("org.freedesktop.ScreenSaver"), QStringLiteral("GetActive")));
    m_locked = active.isValid() && active.value();
    m_splashUp = m_splash || m_locked;
    // Started as you log in (by the session's autostart): fly in once the desktop is there, and
    // stay out of sight until then (shown over Plasma's splash, then flying in, it looked backwards)
    QFile cgroup(QStringLiteral("/proc/self/cgroup"));
    const bool autostarted = cgroup.open(QIODevice::ReadOnly) && cgroup.readAll().contains("autostart");
    // (locked, at boot with the seamless login: it flies in at the unlock)
    m_waitingToArrive = m_locked || m_splash || autostarted;
    if (autostarted && !m_splash && !m_locked) {
        QTimer::singleShot(400, this, [this] {
            Q_EMIT arriveRequested();
        });
    }

    KConfigGroup general(m_config, QStringLiteral("General"));
    m_launchers = general.readEntry("Launchers", QStringList());
    if (m_launchers.isEmpty()) {   // carried over from the dock's earlier name, if any
        m_launchers = KConfigGroup(KSharedConfig::openConfig(QStringLiteral("glassdockrc")), QStringLiteral("General")).readEntry("Launchers", QStringList());
    }
    if (m_launchers.isEmpty()) {
        m_launchers = plasmaDockLaunchers();
    }
    if (!general.hasKey("Launchers")) {
        general.writeEntry("Launchers", m_launchers);
        general.syncNow();
    }
    readSettings();

    // the settings file changed on disk (edited by hand, or by another program): apply live.
    // (A file watcher, not KConfigWatcher: that only sees writers who send a change notification.)
    const QString path = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + QStringLiteral("/searchdockrc");
    m_watcher = new QFileSystemWatcher({path}, this);
    connect(m_watcher, &QFileSystemWatcher::fileChanged, this, [this, path] {
        if (!m_watcher->files().contains(path) && QFile::exists(path)) {
            m_watcher->addPath(path);   // saved by replacing the file: watch the new one
        }
        reloadFromDisk();
    });
    connect(qGuiApp, &QGuiApplication::screenAdded, this, &Shell::screensChanged);
    connect(qGuiApp, &QGuiApplication::screenRemoved, this, &Shell::screensChanged);

    // badges and progress, as apps publish them for Plasma's task manager
    QDBusConnection::sessionBus().connect(QString(), QString(), QStringLiteral("com.canonical.Unity.LauncherEntry"), QStringLiteral("Update"),
                                          this, SLOT(onLauncherEntryUpdate(QString, QVariantMap)));

    m_searchAction = new QAction(QStringLiteral("Search"), this);
    m_searchAction->setObjectName(QStringLiteral("search"));
    connect(m_searchAction, &QAction::triggered, this, &Shell::searchRequested);
    KGlobalAccel::self()->setDefaultShortcut(m_searchAction, {QKeySequence(Qt::ALT | Qt::Key_Space)});
    KGlobalAccel::self()->setShortcut(m_searchAction, {QKeySequence(Qt::ALT | Qt::Key_Space)});   // (keeps a user's own choice)
}

void Shell::reloadFromDisk()
{
    m_config->reparseConfiguration();
    const auto before = std::make_tuple(m_iconSize, m_magnify, m_magnifyAmount, m_glassOpacity, m_autoHide, m_hideDelay, m_screen, m_showTrash, m_previews);
    readSettings();
    const QStringList launchers = KConfigGroup(m_config, QStringLiteral("General")).readEntry("Launchers", m_launchers);
    if (launchers != m_launchers) {
        m_launchers = launchers;
        Q_EMIT launchersChanged();
    }
    if (before != std::make_tuple(m_iconSize, m_magnify, m_magnifyAmount, m_glassOpacity, m_autoHide, m_hideDelay, m_screen, m_showTrash, m_previews)) {
        Q_EMIT settingsChanged();
    }
}

void Shell::readSettings()
{
    KConfigGroup general(m_config, QStringLiteral("General"));
    m_iconSize = qBound(32, general.readEntry("IconSize", 50), 96);
    m_magnify = general.readEntry("Magnify", false);
    m_magnifyAmount = qBound(1.2, general.readEntry("MagnifyAmount", 1.5), 2.0);
    m_glassOpacity = qBound(0.3, general.readEntry("GlassOpacity", 0.7), 1.0);
    m_autoHide = general.readEntry("AutoHide", QStringLiteral("always"));
    if (m_autoHide != QLatin1String("dodge") && m_autoHide != QLatin1String("never")) {
        m_autoHide = QStringLiteral("always");
    }
    m_hideDelay = qBound(0, general.readEntry("HideDelay", 500), 3000);
    m_screen = general.readEntry("Screen", QString());   // output name, e.g. eDP-1; empty = every screen
    m_showTrash = general.readEntry("ShowTrash", false);
    m_previews = general.readEntry("Previews", true);
}

void Shell::writeSetting(const char *key, const QVariant &value)
{
    KConfigGroup general(m_config, QStringLiteral("General"));
    general.writeEntry(key, value);
    general.syncNow();
    Q_EMIT settingsChanged();
}

void Shell::setIconSize(int v) { v = qBound(32, v, 96); if (v != m_iconSize) { m_iconSize = v; writeSetting("IconSize", v); } }
void Shell::setMagnify(bool v) { if (v != m_magnify) { m_magnify = v; writeSetting("Magnify", v); } }
void Shell::setMagnifyAmount(qreal v) { v = qBound(1.2, v, 2.0); if (!qFuzzyCompare(v, m_magnifyAmount)) { m_magnifyAmount = v; writeSetting("MagnifyAmount", v); } }
void Shell::setGlassOpacity(qreal v) { v = qBound(0.3, v, 1.0); if (!qFuzzyCompare(v, m_glassOpacity)) { m_glassOpacity = v; writeSetting("GlassOpacity", v); } }
void Shell::setHideDelay(int v) { v = qBound(0, v, 3000); if (v != m_hideDelay) { m_hideDelay = v; writeSetting("HideDelay", v); } }
void Shell::setScreenName(const QString &v) { if (v != m_screen) { m_screen = v; writeSetting("Screen", v); } }
void Shell::setShowTrash(bool v) { if (v != m_showTrash) { m_showTrash = v; writeSetting("ShowTrash", v); } }
void Shell::setPreviews(bool v) { if (v != m_previews) { m_previews = v; writeSetting("Previews", v); } }

void Shell::setAutoHide(const QString &v)
{
    if (v != m_autoHide && (v == QLatin1String("always") || v == QLatin1String("dodge") || v == QLatin1String("never"))) {
        m_autoHide = v;
        writeSetting("AutoHide", v);
    }
}

bool Shell::startAtLogin() const
{
    return QFile::exists(autostartPath());
}

void Shell::setStartAtLogin(bool v)
{
    if (v == startAtLogin()) {
        return;
    }
    if (v) {
        QDir().mkpath(QFileInfo(autostartPath()).absolutePath());
        QFile f(autostartPath());
        if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
            f.write(QStringLiteral("[Desktop Entry]\nType=Application\nName=searchdock\nComment=A dock with apps and search in one pane of glass\n"
                                   "Exec=%1\nIcon=%2\nX-KDE-Wayland-Interfaces=org_kde_plasma_window_management,zkde_screencast_unstable_v1\n")
                        .arg(QCoreApplication::applicationFilePath(), kDesktopId)
                        .toUtf8());
        }
    } else {
        QFile::remove(autostartPath());
    }
    Q_EMIT settingsChanged();
}

QKeySequence Shell::searchShortcut() const
{
    const auto list = KGlobalAccel::self()->shortcut(m_searchAction);
    return list.isEmpty() ? QKeySequence() : list.constFirst();
}

void Shell::setSearchShortcut(const QKeySequence &v)
{
    if (v == searchShortcut()) {
        return;
    }
    KGlobalAccel::self()->setShortcut(m_searchAction, {v}, KGlobalAccel::NoAutoloading);
    Q_EMIT settingsChanged();
}

QString Shell::version() const
{
    return QCoreApplication::applicationVersion();
}

QStringList Shell::screenNames() const
{
    QStringList names;
    for (QScreen *s : QGuiApplication::screens()) {
        names << s->name();
    }
    return names;
}

QScreen *Shell::screenFor(const QString &name) const
{
    for (QScreen *s : QGuiApplication::screens()) {
        if (!name.isEmpty() && s->name() == name) {
            return s;
        }
    }
    return QGuiApplication::primaryScreen();
}

void Shell::setupWindow(QQuickWindow *window, QScreen *screen)
{
    window->setScreen(screen);
    // (placed on that screen too: else, at 0,0, it's put on whichever screen is there when shown)
    window->setPosition(screen->geometry().topLeft());
    window->resize(screen->size().width(), window->height());

    auto *layer = LayerShellQt::Window::get(window);
    layer->setScope(QStringLiteral("searchdock"));
    // Overlay (above full-screen windows too): the bottom-edge trigger must work over any app,
    // including full-screen video; when hidden the dock is just a 2px invisible strip
    layer->setLayer(LayerShellQt::Window::LayerOverlay);
    layer->setAnchors(LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorBottom | LayerShellQt::Window::AnchorLeft
                                                    | LayerShellQt::Window::AnchorRight));
    layer->setExclusiveZone(-1);   // reserve nothing: windows can go underneath
    layer->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
    window->setColor(Qt::transparent);
}

void Shell::setWindowFactory(std::function<QQuickWindow *(QScreen *)> factory)
{
    m_factory = std::move(factory);
    connect(qGuiApp, &QGuiApplication::screenAdded, this, &Shell::updateWindows, Qt::QueuedConnection);
    connect(qGuiApp, &QGuiApplication::screenRemoved, this, &Shell::updateWindows, Qt::QueuedConnection);
    connect(qGuiApp, &QGuiApplication::primaryScreenChanged, this, &Shell::updateWindows, Qt::QueuedConnection);
    connect(this, &Shell::settingsChanged, this, &Shell::updateWindows);
    updateWindows();
}

void Shell::updateWindows()
{
    if (!m_factory) {
        return;
    }
    // which screens get a dock: every one, or just the one chosen
    QList<QScreen *> wanted;
    const auto screens = QGuiApplication::screens();
    for (QScreen *screen : screens) {
        if (m_screen.isEmpty() || screen->name() == m_screen) {
            wanted << screen;
        }
    }
    if (wanted.isEmpty()) {
        wanted << QGuiApplication::primaryScreen();   // (the chosen screen isn't connected)
    }
    for (auto it = m_windows.begin(); it != m_windows.end();) {
        if (!wanted.contains(it.key()) || !it.value()) {
            if (it.value()) {
                it.value()->deleteLater();
            }
            it = m_windows.erase(it);
        } else {
            ++it;
        }
    }
    for (QScreen *screen : std::as_const(wanted)) {
        if (!m_windows.contains(screen)) {
            QQuickWindow *window = m_factory(screen);
            if (!window) {
                continue;
            }
            setupWindow(window, screen);   // before it's shown: layer-shell roles can't change afterwards
            window->show();
            m_windows.insert(screen, window);
        }
    }
    // the one that answers the search shortcut when no app is active, and opens the settings
    QScreen *lead = wanted.contains(QGuiApplication::primaryScreen()) ? QGuiApplication::primaryScreen() : wanted.first();
    for (auto it = m_windows.cbegin(); it != m_windows.cend(); ++it) {
        if (it.value()) {
            it.value()->setProperty("lead", it.key() == lead);
        }
    }
}

void Shell::moveToScreen(QQuickWindow *window, const QString &name)
{
    QScreen *target = screenFor(name);
    if (!window || window->screen() == target) {
        return;
    }
    // a layer surface is bound to its output: re-create it there
    window->hide();
    window->setScreen(target);
    window->show();
}

void Shell::saveLaunchers(const QStringList &launchers)
{
    if (launchers == m_launchers) {
        return;
    }
    m_launchers = launchers;
    KConfigGroup general(m_config, QStringLiteral("General"));
    general.writeEntry("Launchers", m_launchers);
    general.syncNow();
    Q_EMIT launchersChanged();
}

QVariantMap Shell::launcherInfo(const QString &launcher) const
{
    // "applications:org.kde.dolphin.desktop" or a file:// URL to a .desktop file
    QString path;
    if (launcher.startsWith(QLatin1String("applications:"))) {
        path = QStandardPaths::locate(QStandardPaths::ApplicationsLocation, launcher.mid(13));
    } else {
        path = QUrl(launcher).toLocalFile();
    }
    QVariantMap info{{QStringLiteral("name"), launcher.section(QLatin1Char(':'), -1).remove(QStringLiteral(".desktop"))},
                     {QStringLiteral("icon"), QStringLiteral("application-x-executable")}};
    if (!path.isEmpty() && KDesktopFile::isDesktopFile(path)) {
        KDesktopFile df(path);
        info[QStringLiteral("name")] = df.readName();
        info[QStringLiteral("icon")] = df.readIcon();
    }
    return info;
}

void Shell::onLauncherEntryUpdate(const QString &appUri, const QVariantMap &properties)
{
    // "application://org.kde.dolphin.desktop" -> "org.kde.dolphin"
    QString id = appUri;
    id.remove(QStringLiteral("application://"));
    if (id.endsWith(QLatin1String(".desktop"))) {
        id.chop(8);
    }
    QVariantMap &entry = m_badges[id];
    for (auto it = properties.cbegin(); it != properties.cend(); ++it) {
        if (it.key() == QLatin1String("count")) entry[QStringLiteral("count")] = it.value();
        else if (it.key() == QLatin1String("count-visible")) entry[QStringLiteral("countVisible")] = it.value();
        else if (it.key() == QLatin1String("progress")) entry[QStringLiteral("progress")] = it.value();
        else if (it.key() == QLatin1String("progress-visible")) entry[QStringLiteral("progressVisible")] = it.value();
        else if (it.key() == QLatin1String("urgent")) entry[QStringLiteral("urgent")] = it.value();
    }
    ++m_badgeRevision;
    Q_EMIT badgesChanged();
}

QVariantMap Shell::badge(const QString &appId) const
{
    return m_badges.value(appId);
}

int Shell::trashCount() const
{
    return int(QDir(QDir::homePath() + QStringLiteral("/.local/share/Trash/files")).entryList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden).size());
}

void Shell::openTrash() const
{
    QDesktopServices::openUrl(QUrl(QStringLiteral("trash:/")));
}

void Shell::openUrl(const QString &url) const
{
    QDesktopServices::openUrl(QUrl(url));
}

void Shell::configureSearchPlugins() const
{
    QProcess::startDetached(QStringLiteral("systemsettings"), {QStringLiteral("kcm_plasmasearch")});
}

void Shell::setRegions(QQuickWindow *window, const QVariantList &shapes, const QVariantList &clickRects)
{
    if (!window) {
        return;
    }
    QRegion glass;
    for (const QVariant &v : shapes) {
        const QVariantMap s = v.toMap();
        const QRect r = QRectF(s.value(QStringLiteral("x")).toReal(), s.value(QStringLiteral("y")).toReal(), s.value(QStringLiteral("width")).toReal(),
                               s.value(QStringLiteral("height")).toReal())
                            .toAlignedRect();
        glass += roundedRegion(r, qRound(s.value(QStringLiteral("radius")).toReal()));
    }
    KWindowEffects::enableBlurBehind(window, !glass.isEmpty(), glass);
    QRegion clickable = glass;
    for (const QVariant &v : clickRects) {
        const QRect r = v.toRectF().toAlignedRect();
        if (!r.isEmpty()) {
            clickable += r;
        }
    }
    setInputRegion(window, clickable);
}

void Shell::setKeyboard(QQuickWindow *window, bool on)
{
    if (!window) {
        return;
    }
    LayerShellQt::Window::get(window)->setKeyboardInteractivity(on ? LayerShellQt::Window::KeyboardInteractivityExclusive
                                                                   : LayerShellQt::Window::KeyboardInteractivityNone);
    if (on) {
        window->requestActivate();
    }
}

void Shell::updateSplashUp()
{
    const bool up = m_splash || m_locked;
    if (up != m_splashUp) {
        m_splashUp = up;
        Q_EMIT splashUpChanged();
    }
}

void Shell::onScreenLockChanged(bool locked)
{
    m_locked = locked;
    updateSplashUp();
    if (!locked) {
        Q_EMIT peekRequested(3000);   // unlocked: there as the desktop arrives, then hides as usual
        if (!m_splash) {
            Q_EMIT arriveRequested();   // (still starting up: when the splash closes)
        }
    }
}
