# Koda motion

Everything in Koda (the bar, the dock, the Overview, the lock and login screens) moves the same
way: on **springs**, physically simulated (`KodaSpring.qml`, the same file in each project). A
spring keeps its velocity: a move interrupted mid-flight bends to its new target instead of
restarting, and a thing let go carries on with the speed it had, then settles. That's what makes
it feel light rather than mechanical.

| | response | damping ratio | for |
|---|---|---|---|
| **standard** | 0.42 s | 0.86 | most movement: sliding, settling, showing and hiding |
| **quick** | 0.28 s | 0.92 | small feedback: hover, press, lift |
| **bouncy** | 0.50 s | 0.72 | things arriving (a new space) |
| **arrival** | 0.65 s | 0.80 | the bar and dock flying in as you log in or unlock: unhurried |

- **Fades**: 0.22 s, cubic-bezier(0.25, 0.1, 0.25, 1).
- **Between whole-screen states** (the lock screen waking, the clock rising, zooming away on
  unlock; sequences that must end at a known moment): ease-in-out, cubic-bezier(0.65, 0, 0.35, 1).
- Where a timed curve has to stand in for a spring (Qt transitions that can't use one):
  0.42 s, cubic-bezier(0.22, 1, 0.36, 1).
- **Scrolling** (our own lists and strips): momentum (`flickDeceleration` 1800,
  `maximumFlickVelocity` 5000) and a rubber band at the ends that springs back on the timed curve.
- Things under a finger or the pointer follow it exactly; the spring takes over when it's let go,
  with the speed it was let go at.
