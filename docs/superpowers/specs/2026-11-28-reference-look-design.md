# Reference look: charcoal glass, floating gauges, rolling numbers

Date: 2026-11-28. Branch: `ui/scale-cards-blue` (extends PR #1 on the fork).

## Intent

The user supplied four phone screenshots (Home, a vitals grid, Journal, Fitness) and named them the
standard every NOOP screen should match: "the background and the container cards just look better
... looks like liquid glass, which is what I want". This pass brings the shared look across, plus three
specific Today changes the user asked for. UI only: no logic, no data, no new computation.

## Approaches

1. **Shared look only (picked).** Change tokens and shared components (canvas, card surface, type,
   tab bar tint, number motion), so every screen inherits the look at once. Low risk, one pass.
   Screen layouts are untouched, except the Today hero that the user named explicitly.
2. Shared look plus re-laying out Today, Health and Trends to the screenshots' arrangement. Several times
   the work and edges into structure. Not picked.
3. Rebuild Today first as a pilot, then roll out. Slowest. Not picked.

The user picked 1 and will direct further per-screen changes themselves.

## What changes

### Colours (dark theme; light theme unchanged)
Sampled from the screenshots:
- **Canvas:** `#1F2023`. This reverts the pure-black canvas from cacb5c08. The scenic gradient ends and the
  Android window background follow the canvas.
- **Card fill:** `#33353C`, with a 1px lit top edge `#373940` fading to a faint edge on the sides and bottom.
  This gives the soft "glass" lift, and it replaces the flat `#232323` card.
- **Inset/list row fill:** `#2E3037`.
- Accent stays the Effort blue. Status green and amber are unchanged. No teal and no emojis, even though
  the reference has both.

### Today hero gauges
- The three gauges (Charge, Effort, Rest) leave their card and sit directly on the canvas. The label sits
  under each gauge in secondary grey.
- They are about 20–25% bigger. Apple `heroRingDiameter` clamp moves from [82, 98] to [100, 122], with the
  Liquid Today `HeroScoreCell` vessel scaled to match. Android `HeroRingColumn` gets the matching size.
- The ring drawing itself is unchanged; the user earlier asked to keep the ring as it is.

### Rolling numbers and haptics
- Hero gauge numbers and metric-card values roll up from 0 on first appearance and roll between values
  on change. The gauge arc sweeps in step. Apple uses the existing `.numericText` / count-up path; Android
  uses the existing `CountUpText`.
- Haptics: light ticks while the number rolls (rate-limited to about 1 every 60ms, for at most the roll
  duration), then one firmer tap when it lands. They fire once per appearance or value change, not on every
  recomposition. Apple uses `sensoryFeedback` (the helpers in `LiquidPrimitives`); Android uses
  `HapticFeedback` / `performHapticFeedback`.
- Reduce Motion: values and arcs appear instantly, with no haptics.
- macOS has no haptics, so the animation only runs there.

### Metric cards
- They keep the reference-card layout from the earlier pass (icon and label, big value, range pill) on the
  new card surface.
- "No data" values render large in tertiary grey.
- A trailing arrow (`chevron.right` / `arrow.forward`) shows top-right when the card is tappable. It is
  derived from whether the card already has a destination, never added as a new destination.

### Glass chrome
- iOS already uses the native `TabView` (floating glass on iOS 26), so it gets tint only.
- Android `GlassBottomBar` gets the charcoal-glass tint and a lit edge to match.
- Headers stay as they are, apart from the canvas colour.

## Constraints
- Design tokens only. Swift/Android parity in the same commits. i18n audit, doc-comment lint and parity
  governance must stay green.
- No change to what any number means, where it comes from, or when a gauge counts as empty.
- Apple code is verified only by CI (`app-build.yml`, `swift-packages`), because there is no local toolchain.

## Left to the builder
- The exact lit-edge gradient stops and the glow opacity, tuned to read like the screenshots.
- Haptic intensities within "light tick, firmer landing".
- Whether the Android tick uses `TextHandleMove` / `SegmentTick` or a `VibrationEffect` primitive,
  depending on API level.
