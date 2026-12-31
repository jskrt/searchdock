Name:           searchdock
Version:        0.4
Release:        1%{?dist}
Summary:        A KDE Plasma dock with apps and search in one pane of glass

License:        GPL-3.0-or-later
URL:            https://github.com/jskrt/searchdock
Source0:        %{url}/archive/v%{version}/%{name}-%{version}.tar.gz

BuildRequires:  cmake
BuildRequires:  gcc-c++
BuildRequires:  extra-cmake-modules
BuildRequires:  cmake(Qt6Core)
BuildRequires:  cmake(Qt6Gui)
BuildRequires:  cmake(Qt6DBus)
BuildRequires:  cmake(Qt6Qml)
BuildRequires:  cmake(Qt6Quick)
BuildRequires:  qt6-qtbase-private-devel
BuildRequires:  cmake(KF6WindowSystem)
BuildRequires:  cmake(KF6GlobalAccel)
BuildRequires:  cmake(KF6Config)
BuildRequires:  cmake(LayerShellQt)
BuildRequires:  pkgconfig(wayland-client)
BuildRequires:  desktop-file-utils
BuildRequires:  libappstream-glib

# The QML modules the dock and its settings import (loaded at run time)
Requires:       qt6qml(org.kde.kirigami)
Requires:       qt6qml(org.kde.kirigamiaddons.formcard)
Requires:       qt6qml(org.kde.kquickcontrols)
Requires:       qt6qml(org.kde.milou)
Requires:       qt6qml(org.kde.pipewire)
Requires:       qt6qml(org.kde.plasma.components)
Requires:       qt6qml(org.kde.taskmanager)
Requires:       layer-shell-qt
# uses Qt private API (the Wayland surface), so it must match the Qt it was built against
Requires:       qt6-qtbase%{?_isa} = %{_qt6_version}

%description
searchdock is a dock for KDE Plasma on Wayland. Touch the bottom edge of the
screen and it slides up with your pinned and running apps. Click its search
icon, or press Alt+Space, and the apps fold away while the icon turns into a
search bar; results from KDE's search grow up out of the dock itself, as one
pane of glass. It has live window previews, unread badges, auto-hide modes,
multi-monitor support and a settings window that applies changes live.

%prep
%autosetup

%build
%cmake_kf6
%cmake_build

%install
%cmake_install

%check
desktop-file-validate %{buildroot}%{_kf6_datadir}/applications/io.github.jskrt.searchdock.desktop
appstream-util validate-relax --nonet %{buildroot}%{_kf6_metainfodir}/io.github.jskrt.searchdock.metainfo.xml

%files
%license LICENSE
%doc README.md
%{_kf6_bindir}/searchdock
%{_kf6_datadir}/applications/io.github.jskrt.searchdock.desktop
%{_kf6_datadir}/icons/hicolor/scalable/apps/io.github.jskrt.searchdock.svg
%{_kf6_metainfodir}/io.github.jskrt.searchdock.metainfo.xml

%changelog
* Wed Dec 30 2026 Jaskeerat Sethi <9060866+jskrt@users.noreply.github.com> - 0.4-1
- A dock on every screen (Settings, Screen: every screen or one); the search shortcut opens on
  the active app's screen
- Moves on springs (Koda motion): sliding in and out, the glass growing, reordering,
  magnification; flies in as you log in or unlock, in step with kodabar, on its own screen
- Started at login: out of sight until it flies in (D-Bus Arrive() replays it)

* Sun Dec 27 2026 Jaskeerat Sethi <9060866+jskrt@users.noreply.github.com> - 0.3.2-1
- Shown while logging in or the screen is locked, and for a moment after, then hides as usual
- Peek(milliseconds) over D-Bus shows the dock for a moment

* Sun Dec 27 2026 Jaskeerat Sethi <9060866+jskrt@users.noreply.github.com> - 0.3.1-1
- Running indicator: dots only; the active app's dot becomes a pill

* Sun Dec 27 2026 Jaskeerat Sethi <9060866+jskrt@users.noreply.github.com> - 0.3-1
- Minimize and restore animations now go to the app's dock icon

* Sat Dec 26 2026 Jaskeerat Sethi <9060866+jskrt@users.noreply.github.com> - 0.2-1
- First release
