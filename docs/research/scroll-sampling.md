# Sampling a wheel animation during retargeting

Research note, 2026-12-22. [Chromium’s scroll curve](https://raw.githubusercontent.com/chromium/chromium/main/cc/animation/scroll_offset_animation_curve.cc)
uses the current position and velocity to retarget a running animation.
Its [Bézier value](https://chromium.googlesource.com/chromium/src/+/refs/heads/main/ui/gfx/geometry/cubic_bezier.h)
and [slope](https://chromium.googlesource.com/chromium/src/+/refs/heads/main/ui/gfx/geometry/cubic_bezier.cc)
methods each solve for the curve parameter at the requested time fraction.

For WinMouse, a notch inside a segment can share that work. Solve `X(u) = x`
once at the notch’s time fraction `x`. Progress is `Y(u)` and its slope is
`Y′(u) / X′(u)`. Scale both as in [the reference model](windows-scroll.md#8-target-spec-for-macos).
Keep ordinary display frames position-only. At the segment start, preserve
the inherited slope even when two notches have the same timestamp.

Check [vectors A–D](windows-scroll.md#6-test-vectors-chromium-model-100-px-per-notch)
and compare equal-time notches and segment endpoints against the reference
model. Benchmark identical bursts in optimized builds, timing display samples
separately. A saved solve alone gives no measure of app-wide CPU savings.

## Local check, 2026-12-22

With Swift 6.4.4 and `-O` on arm64, the median of nine alternating runs
of 500,000 notches fell from 617 to 338 ns per notch. The input was one
100-point notch every 30 ms, six negative then seven positive, repeating.
A separate 120 Hz trace with a notch every 36 frames measured 194 and 191 ns
per frame. These timings cover the animation math only.

For each trace, the first 10,000 positions sampled 3 ms after each input
step matched the previous build bit for bit, as did the completion flags
at the step boundaries. For the equal-time regression test, the previous
build returned 91.4650872 points at 100 ms after three positive 100-point
notches at 0, 50 and 50 ms, and settled at 300 points.
