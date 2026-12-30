/*
    Koda motion: a spring, the way everything in Koda moves (the bar, the dock, the Overview, the
    lock screen…). Physically simulated, like SwiftUI's springs: it keeps its velocity, so a move
    interrupted mid-flight bends to its new target instead of restarting, and a thing let go
    carries on with the speed it had.

        KodaSpring { id: s; to: targetValue }      … x: s.value

    response: seconds for one swing (lower = quicker); dampingRatio: 1 = no overshoot, lower =
    a little bounce. The presets are Koda's motion (the same everywhere; see MOTION.md):
        standard  0.36 s, 1.0    most movement: arrives and stops (intentional, not floaty)
        quick     0.24 s, 1.0    small feedback (hover, press)
        bouncy    0.45 s, 0.85   things arriving: the slightest settle

    SPDX-FileCopyrightText: 2026 Jaskeerat Sethi
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick

QtObject {
    id: spring

    property string preset: "standard"
    property real response: preset === "quick" ? 0.24 : preset === "bouncy" ? 0.45 : 0.36
    property real dampingRatio: preset === "quick" ? 1.0 : preset === "bouncy" ? 0.85 : 1.0

    property real to: 0
    property var initial: undefined     // where it starts (else at `to`)
    property real value: 0
    property real velocity: 0          // units per second
    // off: follows `to` at once (e.g. while a finger or the pointer is moving it)
    property bool enabled: true
    // on: it never goes past where it's going (it arrives and stops, even when let go moving fast)
    property bool noOvershoot: false
    readonly property bool moving: driver.running

    // jump there, no movement
    function snap(v) { driver.stop(); value = v; velocity = 0 }
    // start moving towards `to` (from wherever `value` and `velocity` are now)
    function go() { if (value !== to || velocity !== 0) driver.start() }

    // following directly (a finger, the pointer): it also measures how fast, so when it's let go
    // it carries on with that speed
    property real lastTo: 0
    property double lastToAt: 0
    onToChanged: {
        if (enabled) { go(); return }
        const now = Date.now()
        const dt = (now - lastToAt) / 1000
        if (lastToAt > 0 && dt > 0 && dt < 0.1)
            velocity = 0.6 * velocity + 0.4 * (to - lastTo) / dt
        else
            velocity = 0
        lastTo = to
        lastToAt = now
        driver.stop()
        value = to
    }
    onEnabledChanged: {
        if (!enabled) { snap(to); lastToAt = 0; return }
        go()   // (let go: on from here, with the speed it had)
    }
    Component.onCompleted: snap(initial !== undefined ? initial : to)

    property FrameAnimation driver: FrameAnimation {
        running: false
        onTriggered: {
            const w = 2 * Math.PI / spring.response
            const k = w * w, c = 2 * spring.dampingRatio * w
            const dt = Math.min(frameTime, 0.05)
            const n = Math.max(1, Math.ceil(dt / 0.004))
            const h = dt / n
            let x = spring.value, v = spring.velocity
            for (let i = 0; i < n; ++i) {
                const a = -k * (x - spring.to) - c * v
                v += a * h
                x += v * h
            }
            if (spring.noOvershoot && ((spring.value - spring.to) === 0 ? x !== spring.to : (x - spring.to) * (spring.value - spring.to) < 0)) {
                x = spring.to
                v = 0
            }
            if (Math.abs(x - spring.to) < 0.02 && Math.abs(v) < 0.5) {
                x = spring.to
                v = 0
                stop()
            }
            spring.value = x
            spring.velocity = v
        }
    }
}
