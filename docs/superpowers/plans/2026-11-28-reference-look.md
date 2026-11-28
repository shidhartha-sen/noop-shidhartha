# Reference Look Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Bring the approved reference look (charcoal canvas, lit glass cards, bigger floating Today gauges,
rolling numbers with haptics) to Apple and Android.

**Architecture:** Change tokens and shared surfaces first, so every screen inherits the look. Then make the
two Today changes the user named: the gauges move out of their card and grow, and the numbers roll up with
haptics. The haptic timing is one pure helper per platform, pinned by twin tests.

**Tech Stack:** SwiftUI (StrandDesign, Strand app), Jetpack Compose (android `com.noop.ui`).

**Spec:** `docs/superpowers/specs/2026-11-28-reference-look-design.md`. The browser preview at
https://claude.ai/artifact/2S8wax11HBqVhbJpGRadpX was approved ("looks right").

## Global Constraints
- UI only. No change to what a number means, its source, or when a gauge counts as empty.
- Design tokens only. Swift and Kotlin change in the same commit. Light theme values are unchanged.
- Dark values: canvas `#1F2023`; card `#33353C`, lit top `#373940`, bottom `#303238`; inset/list row `#2E3037`.
- No emojis, no teal. Accent stays the Effort blue.
- Reduce Motion: no roll and no haptics; values show at once.
- Gates: Android `testFullDebugUnitTest` (JAVA_HOME=/usr/lib/jvm/java-21-openjdk), `Tools/i18n_audit.py --ci main`,
  `Tools/doc_comment_lint.py`, and the Tools Python suite. Apple code is verified by CI only.

## Review Focus
1. Three gauges rolling at once must produce ONE haptic stream, not three. The driver lives on the hero row.
2. Value changes after appearance (a sync landing) roll again with haptics, but re-renders with the same value
   must not buzz.
3. An empty gauge (no score) must not tick.
4. Bigger gauges must not overflow narrow phones. The Android `coerceAtMost(col)` guard stays.
5. Removing the hero card must keep the Rest source badge visible. It used to straddle the card border, so
   the offset must be re-anchored.

---

### Task 1: Charcoal canvas and lit glass card tokens

**Files:**
- Modify: `Packages/StrandDesign/Sources/StrandDesign/NoopVisualStyle.swift`: `canvas`, `cardFlat`, `inset`,
  plus new `cardTop`, `cardBottom`, `cardHighlight`.
- Modify: `Packages/StrandDesign/Sources/StrandDesign/Palette.swift`: scenic dark ends become `#1F2023`.
- Modify: `Packages/StrandDesign/Sources/StrandDesign/Components.swift`: `NoopPanelSurface` gets a vertical
  gradient `cardTop → cardFlat (22%) → cardBottom`, a 1px inner top highlight (`cardHighlight`), and the
  `cardEdge` stroke.
- Modify: `android/.../ui/PaletteTokens.kt` with the same values: `surfaceBase`, `surfaceInset`, `cardFlat`,
  plus new `cardTop`, `cardBottom` and `cardHighlight` fields in both token sets. Also scenic, and
  `res/values/colors.xml` `surface_base`.
- Modify: Android `frostedCardSurface` gets the same gradient and highlight.
- Test: `PaletteBlueChargeTests.swift` / `PaletteBlueChargeTest.kt`.

**Interfaces:** Produces `NoopVisualStyle.cardTop/cardBottom/cardHighlight` and `Palette.cardTop/cardBottom/cardHighlight`.
- Dark values: `cardTop` `#373940`, `cardBottom` `#303238`, `cardHighlight` `#FFFFFF17`.
- Light values: `cardTop` `#FFFFFF`, `cardBottom` `#FFFFFF`, `cardHighlight` `#FFFFFF00`.

- [ ] Change the tests first, then watch the Android one fail:
  - `darkCanvasIsCharcoal` (renamed from `darkCanvasIsBlack`): `surfaceBase == 0xFF1F2023`, scenic both `0xFF1F2023`.
  - `cardIsLitGlass`: `cardFlat == 0xFF33353C`, `cardTop == 0xFF373940`, `cardBottom == 0xFF303238`,
    `surfaceInset == 0xFF2E3037`.
- [ ] Implement, run the Android suite to green, commit `style(design): charcoal canvas and lit glass cards`.

### Task 2: Today gauges float, bigger

**Files:**
- `Strand/Liquid/LiquidTodayView.swift`:
  - `heroCard` drops its `NoopPanelSurface` background.
  - The Rest `SourceBadge` offset re-anchors above the gauge.
  - `HeroScoreCell.vesselDiameter` goes from 96 to 118.
  - The label font steps up to `StrandFont.headline`.
- `Strand/Liquid/LiquidPrimitives.swift`: `LiquidScoreGauge.homeHeroDiameter` stays 96 so the centre numeral
  scales with the bigger gauge (26 → about 32pt). Fix its comment.
- `Strand/Screens/TodayView.swift`: `heroRingDiameter` becomes `min(122, max(100, (rowWidth - 44) / 2.9))`.
- `android/.../ui/TodayScreen.kt`:
  - The HERO section drops the `heroFill`/`heroBorder` background and border.
  - The ring clamp becomes `((maxWidth - ringGap * 2) / 2.7f).coerceIn(110.dp, 136.dp).coerceAtMost(col)`.
  - `HeroScoreVessel` `numberSp` becomes `coerceIn(20f, 36f)`.
- Tests: `StrandTests/TodayHeroRingLayoutTests.swift` (clamp 100/122; formula at 345). The Android ring clamp
  is inline and untested, so it gets no new test (ruling: layout-only).

- [ ] Update the Swift tests to the new clamp, implement both platforms, Android suite green, commit
  `style(today): bigger hero gauges on the canvas`.

### Task 3: Rolling-number haptics

**Files:**
- Create: `Packages/StrandDesign/Sources/StrandDesign/RollHaptics.swift`. Code:
  `public enum RollHaptics { public static func tickTimesMs(durationMs: Int, intervalMs: Int = 60) -> [Int] }`.
  It returns tick offsets `intervalMs, 2*intervalMs, …` strictly less than `durationMs`, and an empty array for
  a non-positive duration or interval. It also defines `public static let landingDelayMs`, equal to the roll
  duration the caller passes. Callers fire a firmer tap at `durationMs`.
- Create: `android/.../ui/RollHaptics.kt`, `object RollHaptics { fun tickTimesMs(durationMs: Int, intervalMs: Int = 60): List<Int> }`,
  as the twin.
- Tests: `RollHapticsTests.swift`, `RollHapticsTest.kt`.
  - `tickTimesMs(900) == [60,120,…,840]` (14 ticks).
  - `tickTimesMs(0) == []`.
  - `tickTimesMs(100, 60) == [60]`.
- Wire Apple: a `rollHaptics(trigger:durationMs:enabled:)` view modifier in `LiquidPrimitives.swift`. On a
  trigger change, a `Task` steps a tick counter that drives `.sensoryFeedback(.selection)`, then bumps a landing
  counter that drives `.impact(weight: .medium)`. It does nothing under `accessibilityReduceMotion`, before
  iOS 17 / macOS 14, or when `enabled` is false.
  - Apply it to the hero row in `LiquidTodayView.heroCard` and `TodayView.scoreHeroRow`.
  - The trigger is the tuple of the three scores (as an Equatable string). It is enabled when any score is
    non-nil.
- Wire Android: in `ScoreHeroRow`, add a `LaunchedEffect(charge, effort, rest)` that walks `tickTimesMs(900)`
  with `delay`, calling `haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)`, then
  `HapticFeedbackType.LongPress` on landing. It is skipped under `rememberReduceMotion()` or when all scores
  are null.
- Apple roll duration: `LiquidScoreGauge.rollTo` already animates for 0.9s, which matches 900ms.

- [ ] Write the tests, watch them fail, implement, then green. Commit `feat(motion): haptic ticks while hero numbers roll`.

### Task 4: Metric cards: muted empty value and an arrow when tappable

**Files:** `Components.swift` `StatTile`, Android `StatTile`, `HealthView.LiquidVitalTile`, Android `VitalTile`.
- An empty value ("No data", "–") renders in `textTertiary` at the same large size.
- A trailing `arrow.right` (Apple) or `Icons.AutoMirrored.Rounded.ArrowForward` (Android) shows top-right, in
  tertiary, only when the tile already sits inside a link or has an `onClick`. The Swift `StatTile` gets
  `showsChevron: Bool = false`, set true at existing NavigationLink call sites. The Android `StatTile` gets the
  same parameter.
- Vital tile values roll: Android already uses `CountUpText`; on Apple, add `.contentTransition(.numericText())`
  with `.animation(.easeOut(duration: 0.9), value:)`.
- No new strings, so i18n is unaffected.

- [ ] Implement, Android suite green, commit `style(design): muted empty values and card arrows`.

### Task 5: Glass tab bar tint (Android)

- `AppRoot.GlassBottomBar`:
  - The fill becomes `Palette.cardTop` at the existing `barAlpha`.
  - The border becomes `Palette.cardHighlight` at 1dp.
- iOS is unchanged, because the native TabView already draws glass.
- [ ] Implement, Android suite green, commit `style(android): charcoal glass bottom bar`.

### Finish
- Run the gates, push to `ui/scale-cards-blue` (PR #1), and update the preview if anything diverged.
