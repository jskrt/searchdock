// SPDX-FileCopyrightText: 2026 Jaskeerat Sethi
// SPDX-License-Identifier: GPL-3.0-or-later
// The bridge between the QML dock and KDE: blur and click-through regions for exactly the
// visible glass, keyboard focus on demand (layer-shell), the search shortcut, settings
// (~/.config/searchdockrc, applied live), start-at-login, and app badges / progress
// (the Unity LauncherEntry API, as Plasma's task manager uses it).
#pragma once

#include <QHash>
#include <QPointer>
#include <functional>
#include <QKeySequence>
#include <QObject>
#include <QRectF>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>

#include <KSharedConfig>

class QFileSystemWatcher;

class QQuickWindow;
class QAction;
class QScreen;

class Shell : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "io.github.jskrt.searchdock")
    Q_PROPERTY(QStringList launchers READ launchers WRITE saveLaunchers NOTIFY launchersChanged)
    // Settings ([General] in searchdockrc): writable from the settings window, and picked up live
    // when the file changes on disk.
    Q_PROPERTY(int iconSize READ iconSize WRITE setIconSize NOTIFY settingsChanged)            // px, 32..96
    Q_PROPERTY(bool magnify READ magnify WRITE setMagnify NOTIFY settingsChanged)              // zoom icons under the pointer
    Q_PROPERTY(qreal magnifyAmount READ magnifyAmount WRITE setMagnifyAmount NOTIFY settingsChanged) // 1.2..2.0
    Q_PROPERTY(qreal glassOpacity READ glassOpacity WRITE setGlassOpacity NOTIFY settingsChanged) // 0.3..1
    Q_PROPERTY(QString autoHide READ autoHide WRITE setAutoHide NOTIFY settingsChanged)        // always | dodge | never
    Q_PROPERTY(int hideDelay READ hideDelay WRITE setHideDelay NOTIFY settingsChanged)         // ms
    Q_PROPERTY(QString screenName READ screenName WRITE setScreenName NOTIFY settingsChanged)  // "" = primary
    Q_PROPERTY(bool showTrash READ showTrash WRITE setShowTrash NOTIFY settingsChanged)
    Q_PROPERTY(bool previews READ previews WRITE setPreviews NOTIFY settingsChanged)           // window thumbnails on hover
    Q_PROPERTY(bool startAtLogin READ startAtLogin WRITE setStartAtLogin NOTIFY settingsChanged)
    Q_PROPERTY(QKeySequence searchShortcut READ searchShortcut WRITE setSearchShortcut NOTIFY settingsChanged)
    Q_PROPERTY(QStringList screenNames READ screenNames NOTIFY screensChanged)
    // started as you log in: out of sight until it flies in
    Q_PROPERTY(bool waitingToArrive READ waitingToArrive CONSTANT)
    Q_PROPERTY(int badgeRevision READ badgeRevision NOTIFY badgesChanged)                      // bumps when any badge changes
    Q_PROPERTY(QString version READ version CONSTANT)
    // Plasma's splash screen is up (logging in) or the screen is locked: the dock stays shown, so
    // it's there when the desktop arrives (and flies in with the bar), then hides as usual
    Q_PROPERTY(bool splashUp READ splashUp NOTIFY splashUpChanged)

public:
    explicit Shell(QObject *parent = nullptr);

    void setupWindow(QQuickWindow *window, QScreen *screen);
    // a dock on every screen (or on the one chosen in the settings), made with `factory`;
    // kept in step as screens come and go and the setting changes
    void setWindowFactory(std::function<QQuickWindow *(QScreen *)> factory);
    void updateWindows();

    QStringList launchers() const { return m_launchers; }
    int iconSize() const { return m_iconSize; }
    bool magnify() const { return m_magnify; }
    qreal magnifyAmount() const { return m_magnifyAmount; }
    qreal glassOpacity() const { return m_glassOpacity; }
    QString autoHide() const { return m_autoHide; }
    int hideDelay() const { return m_hideDelay; }
    QString screenName() const { return m_screen; }
    bool showTrash() const { return m_showTrash; }
    bool previews() const { return m_previews; }
    bool startAtLogin() const;
    QKeySequence searchShortcut() const;
    QStringList screenNames() const;
    int badgeRevision() const { return m_badgeRevision; }
    QString version() const;

    void setIconSize(int v);
    void setMagnify(bool v);
    void setMagnifyAmount(qreal v);
    void setGlassOpacity(qreal v);
    void setAutoHide(const QString &v);
    void setHideDelay(int v);
    void setScreenName(const QString &v);
    void setShowTrash(bool v);
    void setPreviews(bool v);
    void setStartAtLogin(bool v);
    void setSearchShortcut(const QKeySequence &v);

    // Remembers the pinned apps (after pin/unpin or reordering)
    Q_INVOKABLE void saveLaunchers(const QStringList &launchers);
    // Name and icon of a pinned app ("applications:org.kde.dolphin.desktop") for the settings list
    Q_INVOKABLE QVariantMap launcherInfo(const QString &launcher) const;
    // Glass: each shape { x, y, width, height, radius } is blurred and clickable; `clickRects` are
    // clickable too. Everything else in the window is see-through and clicks go to what's below.
    Q_INVOKABLE void setRegions(QQuickWindow *window, const QVariantList &shapes, const QVariantList &clickRects);
    // Keyboard focus: on while searching, off otherwise.
    Q_INVOKABLE void setKeyboard(QQuickWindow *window, bool on);
    // Moves the dock to the screen with this name ("" = primary)
    Q_INVOKABLE void moveToScreen(QQuickWindow *window, const QString &name);
    // Badge / progress for an app, by its desktop file id: { count, countVisible, progress, progressVisible, urgent }
    Q_INVOKABLE QVariantMap badge(const QString &appId) const;
    Q_INVOKABLE int trashCount() const;
    Q_INVOKABLE void openTrash() const;
    Q_INVOKABLE void openUrl(const QString &url) const;
    Q_INVOKABLE void configureSearchPlugins() const;

public Q_SLOTS:
    // D-Bus (io.github.jskrt.searchdock, /SearchDock): a second launch asks the running dock
    Q_SCRIPTABLE void ShowSettings() { Q_EMIT settingsRequested(); }
    Q_SCRIPTABLE void ToggleSearch() { Q_EMIT searchRequested(); }
    // show the dock for a moment (then it hides as usual), e.g. as the desktop arrives
    Q_SCRIPTABLE void Peek(int milliseconds) { Q_EMIT peekRequested(qBound(200, milliseconds, 10000)); }
    // the dock flies in as at logging in (shown for a moment first, so it can be seen)
    Q_SCRIPTABLE void Arrive() { Q_EMIT peekRequested(3000); Q_EMIT arriveRequested(); }

Q_SIGNALS:
    void searchRequested();
    void peekRequested(int milliseconds);
    void arriveRequested();   // logged in / unlocked: the dock flies in
    void splashUpChanged();
    void settingsRequested();
    void launchersChanged();
    void settingsChanged();
    void screensChanged();
    void badgesChanged();

private Q_SLOTS:
    void onLauncherEntryUpdate(const QString &appUri, const QVariantMap &properties);
    void onScreenLockChanged(bool locked);

public:
    bool splashUp() const { return m_splashUp; }
    bool waitingToArrive() const { return m_waitingToArrive; }

private:
    bool m_splashUp = false;
    bool m_waitingToArrive = false;
    bool m_splash = false;
    bool m_locked = false;
    void updateSplashUp();
    void readSettings();
    void writeSetting(const char *key, const QVariant &value);
    QScreen *screenFor(const QString &name) const;
    std::function<QQuickWindow *(QScreen *)> m_factory;
    QHash<QScreen *, QPointer<QQuickWindow>> m_windows;

    KSharedConfig::Ptr m_config;
    QFileSystemWatcher *m_watcher = nullptr;
    void reloadFromDisk();
    QStringList m_launchers;
    int m_iconSize = 50;
    bool m_magnify = false;
    qreal m_magnifyAmount = 1.5;
    qreal m_glassOpacity = 0.7;
    QString m_autoHide = QStringLiteral("always");
    int m_hideDelay = 500;
    QString m_screen;
    bool m_showTrash = false;
    bool m_previews = true;
    QAction *m_searchAction = nullptr;
    QHash<QString, QVariantMap> m_badges;
    int m_badgeRevision = 0;
};
