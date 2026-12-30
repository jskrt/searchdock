# Koda motion

Everything in Koda (the bar, the dock, the Overview, the lock and login screens) moves the same
way: on **springs**, physically simulated (`KodaSpring.qml`, the same file in each project). A
spring keeps its velocity: a move interrupted mid-flight bends to its new target instead of
restarting, and a thing let go carries on with the speed it had, then settles. That's what makes
it feel light rather than mechanical.

| | response | damping ratio | for |
|---|---|---|---|
| **standard** | 0.36 s | 1.0 | most movement: sliding, settling, showing and hiding; arrives and stops |
| **quick** | 0.24 s | 1.0 | small feedback: hover, press, lift |
| **bouncy** | 0.45 s | 0.85 | things arriving (a new space): the slightest settle |
| **arrival** | 0.60 s | 0.92 | the bar and dock flying in as you log in or unlock: unhurried |

- **Fades**: 0.22 s, cubic-bezier(0.25, 0.1, 0.25, 1).
- **Between whole-screen states** (the lock screen waking, the clock rising, zooming away on
  unlock; sequences that must end at a known moment): ease-in-out, cubic-bezier(0.65, 0, 0.35, 1).
- Where a timed curve has to stand in for a spring (Qt transitions that can't use one):
  0.42 s, cubic-bezier(0.22, 1, 0.36, 1).
- **Scrolling** (our own lists and strips): momentum that stops soon (`flickDeceleration` 3000,
  `maximumFlickVelocity` 3500) and a rubber band at the ends that springs back on the timed curve.
- Gestures track the fingers about one to one (not faster: that reads as slippery); a quick
  flick commits. Things under a finger or the pointer follow it exactly; the spring takes over when it's let go,
  with the speed it was let go at.
