cmake_minimum_required(VERSION 3.20)
project(searchdock VERSION 0.3.2 LANGUAGES CXX)

find_package(ECM REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})
set(QT_MAJOR_VERSION 6)
set(QT_NO_PRIVATE_MODULE_WARNING ON)   # Qt private API is used on purpose (the Wayland surface)
include(KDEInstallDirs6)
include(KDECMakeSettings)
include(KDECompilerSettings NO_POLICY_SCOPE)

find_package(Qt6 REQUIRED COMPONENTS Core Gui GuiPrivate DBus Qml Quick)

find_package(PkgConfig REQUIRED)
pkg_check_modules(WaylandClient REQUIRED IMPORTED_TARGET wayland-client)
find_package(KF6 REQUIRED COMPONENTS WindowSystem GlobalAccel Config)
find_package(LayerShellQt REQUIRED)

qt_add_executable(searchdock src/main.cpp src/shell.cpp src/shell.h)
# the QML file lives in qml/, but registers as plain "Main" in the module
set_source_files_properties(qml/Main.qml PROPERTIES QT_RESOURCE_ALIAS Main.qml)
set_source_files_properties(qml/Settings.qml PROPERTIES QT_RESOURCE_ALIAS Settings.qml)
# QML lives at qrc:/qt/qml/SearchDock/; the QML modules it imports are system plugins loaded at
# run time, so no import scan is needed
qt_policy(SET QTP0001 NEW)
qt_add_qml_module(searchdock
    URI SearchDock
    VERSION 1.0
    QML_FILES qml/Main.qml qml/Settings.qml qml/KodaSpring.qml
    NO_IMPORT_SCAN
)
target_compile_definitions(searchdock PRIVATE SEARCHDOCK_VERSION="${PROJECT_VERSION}")
target_link_libraries(searchdock PRIVATE
    Qt6::Quick
    Qt6::DBus
    KF6::WindowSystem
    KF6::GlobalAccel
    KF6::ConfigCore
    LayerShellQt::Interface
    Qt6::GuiPrivate
    PkgConfig::WaylandClient
)

install(TARGETS searchdock DESTINATION ${KDE_INSTALL_BINDIR})
install(FILES data/io.github.jskrt.searchdock.desktop DESTINATION ${KDE_INSTALL_APPDIR})
install(FILES data/io.github.jskrt.searchdock.svg DESTINATION ${KDE_INSTALL_FULL_ICONDIR}/hicolor/scalable/apps)
install(FILES data/io.github.jskrt.searchdock.metainfo.xml DESTINATION ${KDE_INSTALL_METAINFODIR})
