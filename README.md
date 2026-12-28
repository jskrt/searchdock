# searchdock

A dock for KDE Plasma where your apps and search live in one pane of glass.

Touch the bottom edge of the screen and the dock slides up. Click the search icon, or press
**Alt+Space**, and the apps fold into a small grid while the search icon turns into a search bar.
Results grow up out of the dock itself, so dock and results stay one rounded piece of glass.

![The dock](docs/dock.png)

![Searching](docs/search.png)

## Features

- **Apps:** pinned and running apps in your order, with running dots, the active app highlighted,
  and apps that need attention pulsing. Drag icons to reorder them, or drop an app from the menu or
  a file manager to pin it.
- **Search everywhere:** uses KDE's own search (the same plugins as KRunner): apps, files,
  settings, calculator, windows, shortcuts and anything else you have turned on.
  Want AI answers too? Install the KRunner plugin from
  [lookup-chat](https://github.com/jskrt/lookup-chat) (`./install.sh --krunner`) and every search
  offers to ask your AI, with no setup in searchdock.
- **Window previews:** hover an app to see live thumbnails of its windows. Click one to switch to
  it, or middle-click to close it.
- **Badges and progress:** unread counts and progress bars from apps that publish them (the same
  ones Plasma's task manager shows).
- **Drop files on apps** to open them there. Optional Trash icon.
- **Follows your system:** icon theme, color scheme and fonts come from Plasma and change live.
  The glass is blurred by KWin.
- **Hiding your way:** hide when the pointer leaves, only when a window overlaps the dock, or never.
  When you log in or unlock, it's there as the desktop appears, then hides as usual.
  Works over full-screen apps too.
- **Multi-monitor:** choose which screen the dock lives on.
- **Settings** in KDE's card style, with every change applied immediately. Right-click the dock and
  choose *Dock Settings…*, or run `searchdock --settings`.

![Settings](docs/settings.png)

## Requirements

- KDE Plasma 6 on **Wayland**. The dock uses the layer-shell protocol, and KWin's window list and
  window thumbnails, so it won't run on X11 or on other desktops.
- Qt 6 and KDE Frameworks 6.

## Install

On Fedora 44 and later, from [COPR](https://copr.fedorainfracloud.org/coprs/jaskees/searchdock/):

```sh
sudo dnf copr enable jaskees/searchdock
sudo dnf install searchdock
```

Then run `searchdock` and turn on **Start at login** in its settings.

## Build from source

On Fedora:

```sh
sudo dnf install cmake gcc-c++ extra-cmake-modules \
    qt6-qtbase-devel qt6-qtbase-private-devel qt6-qtdeclarative-devel \
    kf6-kwindowsystem-devel kf6-kglobalaccel-devel kf6-kconfig-devel \
    layer-shell-qt-devel wayland-devel
```

The QML parts it runs on come with a standard Plasma install: `plasma-workspace`, `plasma-milou`,
`libplasma`, `kf6-kirigami`, `kf6-kirigami-addons`, `kf6-kdeclarative` and `kpipewire`.

Then:

```sh
cmake -B build -DCMAKE_INSTALL_PREFIX=~/.local
cmake --build build
cmake --install build
searchdock
```

Turn on **Start at login** in its settings to have it start with Plasma.

If you're replacing Plasma's own dock, remove that panel (right-click it → *Show Panel
Configuration* → *Delete Panel*). If Alt+Space is taken by KRunner, unbind it in *System Settings →
Shortcuts → KRunner* first, or pick another shortcut in searchdock's settings.

## Usage

| | |
|---|---|
| Show the dock | Move the pointer to the bottom edge of the screen |
| Search | Click the search icon, or press Alt+Space (changeable) |
| Pin / unpin | Right-click an app |
| Reorder | Drag an icon |
| New window | Middle-click an app |
| Settings | Right-click the dock → *Dock Settings…* |

From the command line:

```
searchdock              start the dock (if it's already running, open its settings)
searchdock --settings   open the settings
searchdock --search     open or close the search
```

Over D-Bus (`io.github.jskrt.searchdock`, `/SearchDock`), `Peek <milliseconds>` shows the dock for a
moment, then it hides as usual.

Settings are stored in `~/.config/searchdockrc`. Edits to that file apply immediately.

## How it works

searchdock is a small Qt Quick app. The C++ side ([src/shell.cpp](src/shell.cpp)) sets it up as a
layer-shell surface along the bottom of the screen, tells KWin which parts to blur and which parts
take clicks (the rest of the strip clicks through), registers the global shortcut, and stores the
settings. The dock itself ([qml/Main.qml](qml/Main.qml)) uses Plasma's task manager model for apps
and windows and Milou for search results.

## License

GPL-3.0-or-later. See [LICENSE](LICENSE).
