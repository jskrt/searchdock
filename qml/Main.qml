// SPDX-FileCopyrightText: 2026 Jaskeerat Sethi
// SPDX-License-Identifier: GPL-3.0-or-later
// searchdock's window: a transparent, full-width strip at the bottom of the screen. Only the glass
// (a rounded pane the dock draws itself) is blurred and clickable; the rest is see- and click-through.
//
// - Apps: pinned + running, from KDE's task list (the same one Plasma's task manager uses).
//   Click: open / switch (click the active app to minimize; an app with several windows shows a
//   list); middle-click: new window; right-click: menu; drag: reorder (saved); drop a file on an
//   app: open it there; drop an app on the dock: pin it. Badges and progress from apps, one dot
//   per window, a highlight when an app wants attention.
// - Search: the icon at the end turns the dock into a search bar: the apps fly into a 2x2 grid,
//   the bar grows out of the icon, and results grow the glass upwards, all one pane.
// - Auto-hide (setting): "always" slides away when the pointer leaves, "dodge" only when a window
//   overlaps the dock, "never" stays. Touching the bottom edge always brings it back.
// - Settings: right-click the search icon or the dock's empty space. Everything applies live.
import QtQuick
import QtQuick.Window
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import org.kde.taskmanager as TaskManager
import org.kde.milou as Milou
import org.kde.pipewire as PipeWire

Window {
    id: win
    visible: false                    // shown by main.cpp once it's set up as a dock surface
    color: "transparent"
    title: "searchdock"
    // (a dock on every screen) this one answers the search shortcut when no app is active, and
    // opens the settings
    property bool lead: true
    // the search shortcut: the dock on the active app's screen (else the lead one)
    function answersShortcut() {
        const t = tasks.activeTask
        if (t && t.valid) {
            const g = tasks.data(t, TaskManager.AbstractTasksModel.Geometry)
            if (g && g.width > 0) {
                const cx = g.x + g.width / 2, cy = g.y + g.height / 2
                return cx >= Screen.virtualX && cx < Screen.virtualX + Screen.width && cy >= Screen.virtualY && cy < Screen.virtualY + Screen.height
            }
        }
        return lead
    }

    // ---- measurements (the IconSize setting drives the rest) ----
    readonly property int iconPx: Shell.iconSize
    readonly property int rowH: iconPx + 18                // the dock's height (the search row)
    readonly property int slotW: rowH                      // one app's slot
    readonly property int pad: 8                           // glass to first/last slot
    readonly property int edgeGap: 8                       // floating above the screen edge
    readonly property int radius: Math.round(rowH * 0.32)
    readonly property int gap: Math.round(rowH * 0.16)     // inset of the bar / grid inside the glass
    readonly property int maxResultsH: Math.round(Screen.height * 0.55)
    readonly property int labelSpace: Math.round(iconPx * 0.8) + 44   // room above the glass: labels, menus, magnified icons
    height: rowH + maxResultsH + gap + edgeGap + labelSpace

    // ---- colours: follow the colour scheme ----
    readonly property color fg: Kirigami.Theme.textColor
    readonly property color glassColor: Qt.alpha(Kirigami.Theme.backgroundColor, Shell.glassOpacity)
    readonly property color tint: Qt.alpha(fg, 0.08)
    readonly property color attention: Kirigami.Theme.neutralTextColor

    // ---- state ----
    property bool shown: true
    property bool searching: false
    property real progress: 0          // 0 = apps in the row, 1 = apps in the grid + bar full
    property bool reordering: false
    readonly property int nApps: appRepeater.count
    readonly property int extraSlots: 1 + (Shell.showTrash ? 1 : 0)      // search (+ trash)
    readonly property real dockW: pad * 2 + (nApps + extraSlots) * slotW

    // the glass grows with the results (inside this fixed-size window: smooth)
    readonly property bool hasResults: searching && field.text.length > 0 && results.count > 0
    readonly property real resultsH: hasResults ? Math.min(results.contentHeight, maxResultsH) : 0
    // (Koda motion: the glass grows and shrinks on a spring; see MOTION.md)
    readonly property real targetGlassH: rowH + (resultsH > 0 ? resultsH + gap : 0)
    KodaSpring { id: glassSpring; to: win.targetGlassH }
    readonly property real glassH: glassSpring.value

    // slide offset for auto-hide
    // (slides in and out on a spring; not while flying in: that's the only movement then)
    KodaSpring {
        id: slideSpring
        enabled: !arrivalSpring.moving && !arrivalDelay.running
        to: win.shown ? 0 : win.glassH + win.edgeGap + 6
    }
    readonly property real slide: slideSpring.value
    // (not while flying in: the fly-in is the only movement then; sliding up as well looked backwards)

    // ---- tasks ----
    TaskManager.TasksModel {
        id: tasks
        launcherList: Shell.launchers
        groupMode: TaskManager.TasksModel.GroupApplications
        sortMode: TaskManager.TasksModel.SortManual
        separateLaunchers: true    // as in Plasma's icon-only task manager: keeps the pinned order
        launchInPlace: true
        filterByVirtualDesktop: false
        filterByScreen: false
        filterByActivity: false
        // a click on another window ends the search / closes the menu; taking the keyboard
        // ourselves leaves no active window, which must not count as clicking away
        onActiveTaskChanged: if (activeTask.valid) { if (win.searching) win.closeSearch(); menu.close() }
    }
    function idx(i, child) { return child === undefined ? tasks.makeModelIndex(i) : tasks.makeModelIndex(i, child) }
    function role(i, r, child) { return tasks.data(idx(i, child), r) }
    function windowCount(i) {
        if (role(i, TaskManager.AbstractTasksModel.IsWindow) !== true) return 0
        return role(i, TaskManager.AbstractTasksModel.ChildCount) || 1
    }

    function activate(i, item) {
        const n = windowCount(i)
        if (n > 1) { menu.openWindows(i, item); return }      // several windows: pick one
        if (n === 1 && role(i, TaskManager.AbstractTasksModel.IsActive))
            tasks.requestToggleMinimized(idx(i))
        else
            tasks.requestActivate(idx(i))
    }
    function savePinned() {
        tasks.syncLaunchers()
        Shell.saveLaunchers(tasks.launcherList)
    }

    // ---- settings window ----
    property var settingsWin: null
    Component { id: settingsComp; Settings {} }
    function openSettings() {
        menu.close()
        if (!settingsWin) settingsWin = settingsComp.createObject(null)
        settingsWin.show(); settingsWin.raise(); settingsWin.requestActivate()
    }
    Connections {
        target: Shell
        function onSettingsChanged() {
            overlapCheck.restart(); win.updateShown(); Qt.callLater(win.syncRegions)
        }
        function onSearchRequested() {
            if (win.searching) win.closeSearch()
            else if (win.answersShortcut()) win.openSearch()
        }
        function onSettingsRequested() { if (win.lead) win.openSettings() }
        function onPeekRequested(milliseconds) { peekTimer.interval = milliseconds; peekTimer.restart(); win.updateShown() }
        // (arriving with the bar, in step: they fly in together and stay up the same 3 s, then
        // hide together after the same delay; after that each comes and goes on its own)
        function onArriveRequested() { win.arrive(0); peekTimer.interval = 3000; peekTimer.restart(); win.updateShown() }
        function onSplashUpChanged() { win.updateShown() }
    }

    // ---- "dodge": hide only when a window on this screen and desktop overlaps the dock ----
    TaskManager.VirtualDesktopInfo { id: desktops }
    TaskManager.TasksModel {
        id: windowList
        groupMode: TaskManager.TasksModel.GroupDisabled
        filterByVirtualDesktop: true
        virtualDesktop: desktops.currentDesktop
        filterByScreen: true
        screenGeometry: Qt.rect(Screen.virtualX, Screen.virtualY, Screen.width, Screen.height)
        filterMinimized: true
        filterHidden: true
        onDataChanged: overlapCheck.restart()
        onCountChanged: overlapCheck.restart()
    }
    property bool windowOverlaps: false
    Timer {
        id: overlapCheck
        interval: 100
        onTriggered: {
            if (Shell.autoHide !== "dodge") return
            const dockTop = Screen.virtualY + Screen.height - win.edgeGap - win.rowH
            const left = Screen.virtualX + (win.width - win.dockW) / 2, right = left + win.dockW
            let hit = false
            for (let i = 0; i < windowList.count && !hit; i++) {
                const ix = windowList.makeModelIndex(i)
                if (!windowList.data(ix, TaskManager.AbstractTasksModel.IsWindow)) continue
                const g = windowList.data(ix, TaskManager.AbstractTasksModel.Geometry)
                if (g && g.y + g.height > dockTop && g.x < right && g.x + g.width > left) hit = true
            }
            win.windowOverlaps = hit
            win.updateShown()
        }
    }

    // ---- show / hide ----
    function wantShown() {
        const mode = Shell.autoHide
        return mode === "never" || Shell.splashUp || searching || menu.visible || previews.visible || reordering || dockHover.hovered || dropping
               || (mode === "dodge" && !windowOverlaps)
    }
    function updateShown() {
        if (wantShown() || peekTimer.running) { hideTimer.stop(); shown = true }
        else hideTimer.restart()
    }
    Timer { id: hideTimer; interval: Math.max(100, Shell.hideDelay); onTriggered: if (!win.wantShown()) win.shown = false }
    Timer { id: peekTimer; interval: 1500; running: true; onTriggered: { overlapCheck.restart(); win.updateShown() } }
    onShownChanged: { if (!shown) { menu.close(); previews.close() } syncRegions() }

    // ---- search ----
    function openSearch() {
        menu.close(); previews.close()
        if (!searching) {
            searching = true
            progressAnim.from = progress; progressAnim.to = 1; progressAnim.restart()
        }
        updateShown()
        Shell.setKeyboard(win, true)
        field.forceActiveFocus()
    }
    function closeSearch() {
        if (!searching) return
        searching = false
        field.text = ""
        Shell.setKeyboard(win, false)
        progressAnim.from = progress; progressAnim.to = 0; progressAnim.restart()
        updateShown()
    }
    NumberAnimation on progress {
        id: progressAnim
        running: false
        duration: Kirigami.Units.longDuration
        easing.type: Easing.InOutCubic
    }

    // ---- arriving (logging in, unlocking): the dock flies in from your side of the screen, big
    // and see-through, and lands. Drawn inside this window, so it stays on this screen. ----
    // 0: just starting, 1: landed; on the "bouncy" spring: it overshoots a touch and settles
    KodaSpring { id: arrivalSpring; preset: "bouncy"; response: 0.65; dampingRatio: 0.8; to: 1; initial: Shell.waitingToArrive ? 0 : 1 }
    readonly property real arrival: arrivalSpring.value
    readonly property real arrivalScale: 1 + 0.8 * (1 - arrival)
    function arrive(delay) {
        arrivalSpring.snap(0)
        arrivalDelay.interval = Math.max(1, delay)
        arrivalDelay.restart()
    }
    Timer { id: arrivalDelay; onTriggered: arrivalSpring.go() }
    onArrivalChanged: syncRegions()

    // ---- blur + click regions follow the glass (and an open menu) exactly ----
    function syncRegions() {
        const shapes = []
        if (shown || slide < glass.height) {
            // (scaled about the glass's centre while arriving)
            const s = arrivalScale, cx = glass.x + glass.width / 2, cy = glass.y + slide + glass.height / 2
            if (arrival > 0.02)
                shapes.push({ x: cx - glass.width * s / 2, y: cy - glass.height * s / 2, width: glass.width * s, height: glass.height * s, radius: radius * s })
        }
        // the menu, previews and name label are glass too (blurred, like the dock)
        for (const it of [menu, previews, label])
            if (it.visible && it.opacity > 0) shapes.push({ x: it.x, y: it.y, width: it.width, height: it.height, radius: it.radius })
        // A strip along the whole bottom edge brings the dock back while hidden, and keeps it up
        // while shown (it also covers the gap under the glass): with the pointer resting on the
        // edge the dock must stay; dropping the strip once shown made it flicker show/hide/show.
        const strip = shown ? Qt.rect(0, win.height - win.edgeGap - 2, win.width, win.edgeGap + 2)
                            : Qt.rect(0, win.height - 2, win.width, 2)
        Shell.setRegions(win, shapes, [strip])
    }
    onSlideChanged: syncRegions()
    onWidthChanged: syncRegions()
    onHeightChanged: syncRegions()

    // ---- trash ----
    property int trashCount: 0
    Timer { interval: 4000; repeat: true; running: Shell.showTrash; triggeredOnStart: true; onTriggered: win.trashCount = Shell.trashCount() }

    // ---- drag & drop onto the dock ----
    property bool dropping: false

    // Hover detection for the whole dock. It must be the PARENT of the glass: as a sibling layer
    // underneath, an icon taking the hover made it think the pointer had left (show/hide bounce).
    Item {
        id: hoverRoot
        anchors.fill: parent
        opacity: Math.min(1, win.arrival / 0.3)
        transform: Scale {
            origin.x: glass.x + glass.width / 2
            origin.y: glass.y + win.slide + glass.height / 2
            xScale: win.arrivalScale
            yScale: win.arrivalScale
        }
        Kirigami.Theme.colorSet: Kirigami.Theme.Window
        Kirigami.Theme.inherit: false
        HoverHandler { id: dockHover; onHoveredChanged: win.updateShown() }

        // dropping an app (.desktop file) anywhere on the dock pins it
        DropArea {
            anchors.fill: parent
            onEntered: drag => { win.dropping = true; win.updateShown() }
            onExited: { win.dropping = false; win.updateShown() }
            onDropped: drop => {
                win.dropping = false
                for (const u of drop.urls) {
                    const s = u.toString()
                    if (s.endsWith(".desktop")) tasks.requestAddLauncher(u)
                }
                win.savePinned(); win.updateShown()
            }
        }

        // ---- the glass ----
        Rectangle {
            id: glass
            // (grows and shrinks with the apps on a spring)
            KodaSpring { id: glassW; to: win.dockW }
            width: glassW.value
            height: win.glassH
            x: Math.round((win.width - width) / 2)
            y: win.height - win.edgeGap - height
            transform: Translate { y: win.slide }
            radius: win.radius
            color: win.glassColor
            border.width: 1
            border.color: Qt.alpha(win.fg, 0.06)
            onXChanged: win.syncRegions()
            onYChanged: win.syncRegions()
            onWidthChanged: win.syncRegions()
            onHeightChanged: win.syncRegions()

            // ---- results, above the search row ----
            Milou.ResultsView {
                id: results
                x: win.gap
                y: win.gap
                width: glass.width - 2 * win.gap
                height: Math.max(0, glass.height - win.rowH - win.gap)
                visible: height > 1
                clip: true
                reversed: true          // best match sits right above the search row
                limit: 6
                queryField: field
                onActivated: win.closeSearch()
            }

            // ---- the row: apps / grid, trash, and the search icon / bar ----
            Item {
                id: row
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: win.rowH

                // magnification: where the pointer is along the row (or -1)
                HoverHandler { id: rowHover }
                readonly property real pointerX: (Shell.magnify && rowHover.hovered && !win.searching && !win.reordering) ? rowHover.point.position.x : -1
                function zoomAt(centerX) {
                    if (pointerX < 0) return 1
                    const d = Math.abs(pointerX - centerX) / (win.slotW * 2.2)
                    return 1 + (Shell.magnifyAmount - 1) * Math.max(0, 1 - d * d)
                }

                // empty dock space: right-click for the dock's own menu
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.RightButton
                    enabled: !win.searching
                    onClicked: mouse => menu.openDock(mapToItem(hoverRoot, mouse.x, 0).x)
                }

                // the 2x2 grid area the apps fly into while searching (no background of its own)
                readonly property real tileSize: win.rowH - 2 * win.gap
                Item { id: tile; x: win.gap; y: win.gap; width: row.tileSize; height: width }
                MouseArea {                // the grid closes the search
                    x: tile.x; y: tile.y; width: tile.width; height: tile.height
                    enabled: win.searching
                    onClicked: win.closeSearch()
                }

                Repeater {
                    id: appRepeater
                    model: tasks
                    delegate: Item {
                        id: app
                        required property int index
                        required property var model
                        readonly property bool inGrid: index < 4
                        readonly property real cell: row.tileSize / 2
                        // in the row
                        readonly property real x0: win.pad + index * win.slotW
                        // in the grid (apps 5+ shrink away into it)
                        readonly property real cx: tile.x + (inGrid ? (index % 2 + 0.5) * cell : row.tileSize / 2)
                        readonly property real cy: tile.y + (inGrid ? (Math.floor(index / 2) + 0.5) * cell : row.tileSize / 2)
                        readonly property real endScale: inGrid ? (cell * 0.92) / win.slotW : 0
                        readonly property real p: win.progress
                        // badge / progress published by the app
                        readonly property string appId: (model.AppId || "").replace(/\.desktop$/, "")
                        readonly property var badge: (Shell.badgeRevision, Shell.badge(appId))
                        readonly property bool wantsAttention: model.IsDemandingAttention === true || badge.urgent === true
                        readonly property int windows: model.IsWindow === true ? Math.max(1, model.ChildCount || 0) : 0
                        // dragging to reorder
                        property bool dragging: false
                        property real dragX: 0

                        // Tell KWin where this app's icon is, for each of its windows: effects like
                        // Magic Lamp minimize windows into it and restore them out of it. Published
                        // only from the dock's resting layout (fully up, not searching or dragging),
                        // so KWin keeps the icon's real place while the dock is hidden.
                        function publishGeometry() {
                            if (windows === 0 || !win.shown || win.slide !== 0 || win.progress > 0 || dragging || win.reordering)
                                return
                            const r = app.mapToItem(null, 0, 0, app.width, app.height)
                            const rect = Qt.rect(Math.round(r.x + win.x), Math.round(r.y + win.y), Math.round(r.width), Math.round(r.height))
                            tasks.requestPublishDelegateGeometry(win.idx(index), rect, app)
                            const children = model.ChildCount || 0
                            for (let c = 0; c < children; c++)
                                tasks.requestPublishDelegateGeometry(win.idx(index, c), rect, app)
                        }
                        Timer { id: publishTimer; interval: 150; onTriggered: app.publishGeometry() }
                        onX0Changed: publishTimer.restart()
                        onWindowsChanged: publishTimer.restart()
                        Component.onCompleted: publishTimer.restart()
                        Connections {
                            target: win
                            function onSlideChanged() { if (win.slide === 0) publishTimer.restart() }
                            function onWidthChanged() { publishTimer.restart() }
                            function onReorderingChanged() { if (!win.reordering) publishTimer.restart() }
                        }

                        width: win.slotW
                        height: win.rowH
                        // (Koda motion: making room while you reorder, and settling when let go, on a
                        // spring; otherwise it follows the magnification and the pointer exactly)
                        KodaSpring { id: appX; enabled: win.reordering && !app.dragging; to: app.dragging ? app.dragX : app.x0 + (app.cx - app.width / 2 - app.x0) * app.p }
                        x: appX.value
                        y: (cy - height / 2) * p
                        scale: dragging ? 1.08 : 1 + (endScale - 1) * p
                        opacity: inGrid ? 1 : 1 - p
                        z: dragging ? 100 : win.nApps - index

                        Rectangle {          // hover / attention: a soft tile behind the icon
                            anchors.centerIn: parent
                            width: win.slotW - 6; height: width
                            radius: Math.round(width * 0.24)
                            color: app.wantsAttention ? Qt.alpha(win.attention, 0.35)
                                 : (appMouse.containsMouse && !win.searching ? win.tint : "transparent")
                            SequentialAnimation on opacity {
                                running: app.wantsAttention; loops: Animation.Infinite
                                NumberAnimation { to: 0.4; duration: 700; easing.type: Easing.InOutSine }
                                NumberAnimation { to: 1.0; duration: 700; easing.type: Easing.InOutSine }
                                onRunningChanged: if (!running) parent.opacity = 1
                            }
                        }
                        Kirigami.Icon {
                            id: appIcon
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.verticalCenter: parent.verticalCenter
                            width: win.iconPx; height: width
                            roundToIconSize: false
                            source: app.model.decoration
                            transformOrigin: Item.Bottom
                            KodaSpring { id: appZoom; preset: "quick"; to: row.zoomAt(app.x + app.width / 2) }
                            scale: appZoom.value

                            Rectangle {      // badge: a count from the app
                                visible: app.badge.countVisible === true && (app.badge.count || 0) > 0
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: -4
                                height: Math.round(win.iconPx * 0.36)
                                width: Math.max(height, badgeText.implicitWidth + height * 0.5)
                                radius: height / 2
                                color: Kirigami.Theme.negativeTextColor
                                PC3.Label {
                                    id: badgeText
                                    anchors.centerIn: parent
                                    text: (app.badge.count || 0) > 99 ? "99+" : String(app.badge.count || 0)
                                    color: "white"
                                    font.pixelSize: Math.round(parent.height * 0.62)
                                    font.weight: Font.DemiBold
                                }
                            }
                            Rectangle {      // progress from the app
                                visible: app.badge.progressVisible === true
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 2
                                width: parent.width * 0.8; height: 4; radius: 2
                                color: Qt.alpha(win.fg, 0.25)
                                Rectangle {
                                    width: parent.width * Math.max(0, Math.min(1, app.badge.progress || 0))
                                    height: parent.height; radius: 2
                                    color: Kirigami.Theme.highlightColor
                                }
                            }
                        }
                        Row {                // one dot per window (up to 3); the active app's dots stretch into pills
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 3
                            spacing: 3
                            Repeater {
                                model: Math.min(app.windows, 3)
                                Rectangle {
                                    readonly property bool active: app.model.IsActive === true
                                    KodaSpring { id: dotW; preset: "quick"; to: parent && parent.active ? (app.windows > 1 ? 8 : 14) : 4 }
                                    width: dotW.value
                                    height: 4; radius: 2
                                    color: win.fg
                                    opacity: active ? 0.95 : 0.5
                                    Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.Bezier; easing.bezierCurve: [0.25, 0.1, 0.25, 1, 1, 1] } }
                                }
                            }
                        }
                        // drop a file on an app: open it with that app
                        DropArea {
                            anchors.fill: parent
                            onEntered: drag => drag.accepted = drag.hasUrls && !drag.urls.every(u => u.toString().endsWith(".desktop"))
                            onDropped: drop => { tasks.requestOpenUrls(win.idx(app.index), drop.urls); drop.accept() }
                        }
                        MouseArea {
                            id: appMouse
                            anchors.fill: parent
                            enabled: !win.searching
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                            property real grabX: 0
                            property bool moved: false
                            onPressed: mouse => { grabX = mouse.x; moved = false }
                            onPositionChanged: mouse => {
                                if (!(pressedButtons & Qt.LeftButton)) return
                                const absX = mapToItem(row, mouse.x, 0).x
                                if (!app.dragging && Math.abs(mouse.x - grabX) > 8) {
                                    app.dragging = true; win.reordering = true; menu.close()
                                }
                                if (!app.dragging) return
                                moved = true
                                app.dragX = absX - grabX
                                const target = Math.max(0, Math.min(win.nApps - 1, Math.round((app.dragX - win.pad) / win.slotW)))
                                if (target !== app.index) tasks.move(app.index, target)
                            }
                            onReleased: {
                                if (app.dragging) {
                                    app.dragging = false; win.reordering = false
                                    win.savePinned(); win.updateShown()
                                }
                            }
                            onClicked: mouse => {
                                if (moved) return
                                if (mouse.button === Qt.RightButton) menu.openApp(app.index, app)
                                else if (mouse.button === Qt.MiddleButton) tasks.requestNewInstance(win.idx(app.index))
                                else { menu.close(); win.activate(app.index, app) }
                            }
                        }
                        // the app's name, shown above the dock after hovering a moment
                        property bool showLabel: appMouse.containsMouse && !win.searching && !menu.visible && !app.dragging
                                                 && !(Shell.previews && app.windows > 0)
                        // hovering an app with windows: thumbnails of them after a moment
                        property bool wantPreview: appMouse.containsMouse && Shell.previews && app.windows > 0
                                                   && !win.searching && !menu.visible && !app.dragging
                        onWantPreviewChanged: if (wantPreview) { previews.hoveredTask = app.index; previewTimer.restart() }
                                              else { if (previews.hoveredTask === app.index) previews.hoveredTask = -1; previewTimer.stop(); previews.leaveSoon() }
                        Timer { id: previewTimer; interval: previews.visible ? 120 : 550; onTriggered: if (app.wantPreview) previews.openFor(app.index, app) }
                        onShowLabelChanged: if (showLabel) labelTimer.restart(); else if (label.forItem === app) label.forItem = null
                        Timer { id: labelTimer; interval: 350; onTriggered: if (app.showLabel) { label.text = app.model.display; label.forItem = app } }
                    }
                }

                // the trash (optional), just before the search icon
                MouseArea {
                    id: trashIcon
                    visible: Shell.showTrash
                    x: win.pad + win.nApps * win.slotW
                    width: win.slotW
                    height: win.rowH
                    enabled: !win.searching
                    hoverEnabled: true
                    onClicked: { menu.close(); Shell.openTrash() }
                    opacity: 1 - Math.min(1, win.progress * 2)
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: win.iconPx; height: width
                        roundToIconSize: false
                        source: win.trashCount > 0 ? "user-trash-full" : "user-trash"
                        active: trashIcon.containsMouse
                        transformOrigin: Item.Bottom
                        KodaSpring { id: trashIconZoom; preset: "quick"; to: row.zoomAt(trashIcon.x + trashIcon.width / 2) }
                        scale: trashIconZoom.value
                    }
                    property bool showLabel: containsMouse && !win.searching && !menu.visible
                    onShowLabelChanged: if (showLabel) { label.text = "Trash"; label.forItem = trashIcon } else if (label.forItem === trashIcon) label.forItem = null
                }

                // the search icon, in the last slot; fades as the bar grows out of it
                MouseArea {
                    id: searchIcon
                    x: win.pad + (win.nApps + (Shell.showTrash ? 1 : 0)) * win.slotW
                    width: win.slotW
                    height: win.rowH
                    enabled: !win.searching
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: mouse => mouse.button === Qt.RightButton ? menu.openDock(mapToItem(hoverRoot, width / 2, 0).x) : win.openSearch()
                    opacity: 1 - Math.min(1, win.progress * 2)
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: win.iconPx; height: width
                        roundToIconSize: false
                        source: "system-search"
                        active: searchIcon.containsMouse
                        transformOrigin: Item.Bottom
                        KodaSpring { id: searchIconZoom; preset: "quick"; to: row.zoomAt(searchIcon.x + searchIcon.width / 2) }
                        scale: searchIconZoom.value
                    }
                }

                // the bar: grows leftwards out of the search icon to just past the grid
                Rectangle {
                    id: bar
                    readonly property real fullLeft: tile.x + row.tileSize + win.gap
                    readonly property real startLeft: searchIcon.x + win.gap
                    x: startLeft + (fullLeft - startLeft) * win.progress
                    y: win.gap
                    height: win.rowH - 2 * win.gap
                    width: row.width - win.gap - x
                    radius: height / 2
                    color: win.tint
                    visible: win.progress > 0
                    opacity: Math.min(1, win.progress * 1.5)
                    clip: true

                    Kirigami.Icon {
                        id: glyph
                        anchors.left: parent.left
                        anchors.leftMargin: Kirigami.Units.largeSpacing
                        anchors.verticalCenter: parent.verticalCenter
                        width: Kirigami.Units.iconSizes.smallMedium; height: width
                        source: "search-symbolic"
                        color: win.fg
                        isMask: true
                        opacity: 0.6
                    }
                    PC3.TextField {
                        id: field
                        anchors.left: glyph.right
                        anchors.leftMargin: Kirigami.Units.smallSpacing
                        anchors.right: parent.right
                        anchors.rightMargin: Kirigami.Units.largeSpacing
                        anchors.verticalCenter: parent.verticalCenter
                        background: Item {}
                        placeholderText: "Where to next?"
                        placeholderTextColor: Qt.alpha(win.fg, 0.45)
                        opacity: Math.max(0, win.progress * 2 - 1)
                        onTextChanged: results.queryString = text
                        Keys.onEscapePressed: win.closeSearch()
                        Keys.onUpPressed: results.decrementCurrentIndex()   // list is reversed: up = next result
                        Keys.onDownPressed: results.incrementCurrentIndex()
                        Keys.onReturnPressed: event => results.runCurrentIndex(event)
                        Keys.onEnterPressed: event => results.runCurrentIndex(event)
                    }
                }
            }
        }

        // ---- the name label (above the glass; drawn only, never takes clicks) ----
        Rectangle {
            id: label
            property Item forItem: null
            property alias text: labelText.text
            visible: forItem !== null && win.shown
            width: labelText.implicitWidth + 2 * Kirigami.Units.largeSpacing
            height: labelText.implicitHeight + Kirigami.Units.smallSpacing * 2
            radius: height / 2
            color: win.glassColor
            border.width: 1
            border.color: Qt.alpha(win.fg, 0.06)
            onVisibleChanged: win.syncRegions()
            onXChanged: if (visible) win.syncRegions()
            onWidthChanged: if (visible) win.syncRegions()
            x: forItem ? Math.round(forItem.mapToItem(hoverRoot, forItem.width / 2, 0).x - width / 2) : 0
            y: glass.y - height - 8 - (Shell.magnify ? win.iconPx * 0.5 : 0)
            PC3.Label { id: labelText; anchors.centerIn: parent }
        }

        // ---- window previews (live thumbnails, as Plasma's task manager shows them) ----
        Rectangle {
            id: previews
            property int taskIndex: -1
            property int hoveredTask: -1
            property var entries: []      // [{ child (or -1 for the task itself), uuid, title }]
            readonly property int thumbW: Math.round(Kirigami.Units.gridUnit * 11)
            readonly property int thumbH: Math.round(thumbW * 0.62)
            visible: false
            width: thumbRow.implicitWidth + 2 * Kirigami.Units.smallSpacing
            height: thumbRow.implicitHeight + 2 * Kirigami.Units.smallSpacing
            radius: Math.round(win.radius * 0.7)
            color: win.glassColor
            border.width: 1
            border.color: Qt.alpha(win.fg, 0.06)
            onVisibleChanged: { win.syncRegions(); win.updateShown() }
            onWidthChanged: if (visible) Qt.callLater(win.syncRegions)
            onXChanged: if (visible) Qt.callLater(win.syncRegions)

            function openFor(i, item) {
                label.forItem = null
                const n = win.windowCount(i)
                const children = win.role(i, TaskManager.AbstractTasksModel.ChildCount) || 0
                const e = []
                for (let c = 0; c < Math.max(1, children) && c < 6; c++) {
                    const child = children > 0 ? c : undefined
                    const ids = win.role(i, TaskManager.AbstractTasksModel.WinIdList, child) || []
                    e.push({ child: children > 0 ? c : -1, uuid: ids.length ? String(ids[0]) : "", title: win.role(i, Qt.DisplayRole, child) || "" })
                }
                if (!n) return
                taskIndex = i
                entries = e
                const cx = item.mapToItem(hoverRoot, item.width / 2, 0).x
                x = Math.round(Math.max(8, Math.min(win.width - width - 8, cx - width / 2)))
                y = Math.round(glass.y - height - 8)
                visible = true
                Qt.callLater(() => { x = Math.round(Math.max(8, Math.min(win.width - width - 8, cx - width / 2))); y = Math.round(glass.y - height - 8); win.syncRegions() })
            }
            function close() { visible = false; taskIndex = -1 }
            function leaveSoon() { previewCloser.restart() }
            Timer { id: previewCloser; interval: 300; onTriggered: if (!previewHover.hovered && previews.hoveredTask < 0) previews.close() }
            HoverHandler { id: previewHover; onHoveredChanged: if (!hovered) previews.leaveSoon() }

            Row {
                id: thumbRow
                x: Kirigami.Units.smallSpacing
                y: Kirigami.Units.smallSpacing
                spacing: Kirigami.Units.smallSpacing
                Repeater {
                    model: previews.entries
                    delegate: Item {
                        id: thumb
                        required property var modelData
                        width: previews.thumbW
                        height: previews.thumbH + titleLabel.implicitHeight + Kirigami.Units.smallSpacing * 2
                        Rectangle {          // hover highlight
                            anchors.fill: parent
                            radius: Math.round(previews.radius * 0.7)
                            color: thumbMouse.containsMouse ? win.tint : "transparent"
                        }
                        Item {
                            id: shot
                            x: Kirigami.Units.smallSpacing; y: Kirigami.Units.smallSpacing
                            width: parent.width - 2 * Kirigami.Units.smallSpacing
                            height: previews.thumbH - Kirigami.Units.smallSpacing
                            PipeWire.PipeWireSourceItem {
                                id: stream
                                anchors.fill: parent
                                nodeId: castRequest.nodeId
                                // (stays visible: the stream only starts playing once it's shown)
                                TaskManager.ScreencastingRequest { id: castRequest; uuid: thumb.modelData.uuid }
                            }
                            Kirigami.Icon {       // until the live thumbnail arrives (or if it can't)
                                anchors.centerIn: parent
                                z: 1
                                width: Kirigami.Units.iconSizes.huge; height: width
                                visible: !stream.ready
                                source: win.role(previews.taskIndex, Qt.DecorationRole) || ""
                            }
                        }
                        PC3.Label {
                            id: titleLabel
                            anchors.top: shot.bottom
                            anchors.topMargin: Kirigami.Units.smallSpacing
                            anchors.left: parent.left; anchors.right: parent.right
                            leftPadding: Kirigami.Units.smallSpacing; rightPadding: Kirigami.Units.smallSpacing
                            text: thumb.modelData.title
                            elide: Text.ElideRight
                            horizontalAlignment: Text.AlignHCenter
                        }
                        MouseArea {
                            id: thumbMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                            onClicked: mouse => {
                                const ix = thumb.modelData.child >= 0 ? win.idx(previews.taskIndex, thumb.modelData.child) : win.idx(previews.taskIndex)
                                if (mouse.button === Qt.MiddleButton) tasks.requestClose(ix)
                                else tasks.requestActivate(ix)
                                previews.close()
                            }
                        }
                        PC3.ToolButton {      // close this window
                            anchors.top: parent.top; anchors.right: parent.right
                            anchors.margins: Kirigami.Units.smallSpacing
                            visible: thumbMouse.containsMouse || hovered
                            icon.name: "window-close"
                            onClicked: {
                                const ix = thumb.modelData.child >= 0 ? win.idx(previews.taskIndex, thumb.modelData.child) : win.idx(previews.taskIndex)
                                tasks.requestClose(ix)
                                previews.close()
                            }
                        }
                    }
                }
            }
        }

        // ---- menus: an app's (actions or its windows) and the dock's own ----
        Rectangle {
            id: menu
            property int taskIndex: -1
            property var entries: []          // [{ text, action }] ; action: a function, or null for a title
            visible: false
            width: Math.max(Kirigami.Units.gridUnit * 9, menuColumn.implicitWidth)
            height: menuColumn.implicitHeight + 2 * Kirigami.Units.smallSpacing
            radius: Math.round(win.radius * 0.6)
            color: win.glassColor
            border.width: 1
            border.color: Qt.alpha(win.fg, 0.08)
            onVisibleChanged: { win.syncRegions(); win.updateShown() }
            onHeightChanged: if (visible) Qt.callLater(win.syncRegions)

            function place(centerX) {
                label.forItem = null; previews.close()
                x = Math.round(Math.max(8, Math.min(win.width - width - 8, centerX - width / 2)))
                y = Math.round(glass.y - height - 8)
                visible = true
                Qt.callLater(() => { y = Math.round(glass.y - height - 8); win.syncRegions() })
            }
            function centerOf(item) { return item.mapToItem(hoverRoot, item.width / 2, 0).x }

            function openApp(i, item) {
                taskIndex = i
                const name = win.role(i, Qt.DisplayRole) || ""
                const pinned = win.role(i, TaskManager.AbstractTasksModel.IsLauncher) || win.role(i, TaskManager.AbstractTasksModel.HasLauncher)
                const n = win.windowCount(i)
                const e = [{ text: name, action: null }]
                for (let c = 0; n > 1 && c < n; c++) {
                    const child = c
                    e.push({ text: "  " + (win.role(i, Qt.DisplayRole, child) || name), action: () => tasks.requestActivate(win.idx(i, child)) })
                }
                if (win.role(i, TaskManager.AbstractTasksModel.CanLaunchNewInstance) !== false)
                    e.push({ text: "New Window", action: () => tasks.requestNewInstance(win.idx(i)) })
                const url = win.role(i, TaskManager.AbstractTasksModel.LauncherUrlWithoutIcon)
                e.push(pinned ? { text: "Unpin from Dock", action: () => { tasks.requestRemoveLauncher(url); win.savePinned() } }
                              : { text: "Pin to Dock", action: () => { tasks.requestAddLauncher(url); win.savePinned() } })
                if (n > 0) e.push({ text: n > 1 ? "Quit (" + n + " windows)" : "Quit", action: () => tasks.requestClose(win.idx(i)) })
                entries = e
                place(centerOf(item))
            }
            function openWindows(i, item) {
                taskIndex = i
                const name = win.role(i, Qt.DisplayRole) || ""
                const e = [{ text: name, action: null }]
                const n = win.windowCount(i)
                for (let c = 0; c < n; c++) {
                    const child = c
                    e.push({ text: win.role(i, Qt.DisplayRole, child) || name, action: () => tasks.requestActivate(win.idx(i, child)) })
                }
                entries = e
                place(centerOf(item))
            }
            function openDock(centerX) {
                taskIndex = -1
                entries = [
                    { text: "searchdock", action: null },
                    { text: "Dock Settings…", action: () => win.openSettings() },
                    { text: Shell.autoHide === "never" ? "Turn Hiding On" : "Turn Hiding Off",
                      action: () => { Shell.autoHide = Shell.autoHide === "never" ? "always" : "never" } }
                ]
                place(centerX)
            }
            function close() { visible = false; taskIndex = -1 }

            Column {
                id: menuColumn
                y: Kirigami.Units.smallSpacing
                width: menu.width
                Repeater {
                    model: menu.entries
                    delegate: PC3.ItemDelegate {
                        required property var modelData
                        width: menuColumn.width
                        leftPadding: Kirigami.Units.largeSpacing
                        rightPadding: Kirigami.Units.largeSpacing * 3
                        text: modelData.text
                        enabled: modelData.action !== null
                        font.weight: modelData.action === null ? Font.DemiBold : Font.Normal
                        opacity: modelData.action === null ? 0.7 : 1
                        onClicked: { const a = modelData.action; menu.close(); if (a) a() }
                    }
                }
            }
        }
        // close the menu shortly after the pointer leaves the dock and menu
        Timer { id: menuCloser; interval: 700; onTriggered: if (!dockHover.hovered) menu.close() }
        Connections { target: dockHover; function onHoveredChanged() { if (!dockHover.hovered && menu.visible) menuCloser.restart(); else menuCloser.stop() } }
    }

    Component.onCompleted: { tasks.syncLaunchers(); overlapCheck.restart(); Qt.callLater(syncRegions) }
}
