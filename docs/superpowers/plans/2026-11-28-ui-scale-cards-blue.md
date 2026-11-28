# UI refresh (native segments, larger type, reference card, blue Charge) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Restyle NOOP on Apple and Android so key numbers are larger, metric cards match the owner's HRV reference card, in-screen tab strips use native controls, and the teal/mint green becomes the Effort blue gradient.

**Architecture:** Change shared design-system tokens and shared components only (`Packages/StrandDesign` on Apple, `com.noop.ui` `Theme.kt` / `PaletteTokens.kt` / `Components.kt` on Android) so every screen inherits the change. Screen files are touched only to pass already-available values into the new optional card parameters.

**Tech Stack:** SwiftUI (macOS 13 / iOS 17), Jetpack Compose + Material3 (Compose BOM 2024.06.00 → material3 1.2.x, which has `SingleChoiceSegmentedButtonRow`).

**Spec:** `docs/superpowers/specs/2026-11-28-ui-scale-cards-blue-design.md`

## Global Constraints

- UI-only. No new computed values, ranges, baselines, conditions on data, navigation, state or persistence. Pills and sparklines show only values a call site already has in scope.
- No emojis or emoji-style glyphs. Icons are SF Symbols (Apple) / Material icons (Android).
- Design tokens only; no hardcoded colours/fonts/spacing in screen files.
- Every changed colour keeps a light AND dark value; light theme must still render.
- Hero ring geometry (240° arc, bead, NOOP wordmark) unchanged. Chart sizes unchanged.
- Swift and Android ship the same change in each task (parity); tabs use each platform's native control.
- Public component signatures stay source-compatible: new parameters are optional with defaults that reproduce the new look, so no call site is forced to change.
- Local environment is Linux: Android is verified locally; Apple targets and `StrandDesign` tests are verified by `app-build.yml` / `swift-packages.yml` on the PR (both must be green on the PR head).

## Review Focus

1. **Light theme** — the new flat card fill and blue Charge ramp must look intentional in light mode, not just dark. Pin the light hexes in the token tests (Tasks 1, 3).
2. **Large values in narrow tiles** — a 44pt value like "1,234 kcal" or "0:57" in a two-column tile must shrink (existing `minimumScaleFactor` / `AutoSizeValue`), never truncate to "1…". Keep those paths; add a test on `shouldShrinkValue` threshold at the new size (Task 2).
3. **Disabled segments (#943)** — `SegmentedPillControl` callers passing `isEnabled` must still show the dimmed, non-tappable segment. Native segmented `Picker` cannot disable one segment, so that path keeps the custom control (Task 5).
4. **Classic chart style** — `chartStyle == .classic` keeps its own red→green ramps; only the Titanium/default path changes. Test both branches (Task 1).
5. **Dynamic Type / font scale** — bumped sizes must still scale and not overlap at the largest accessibility sizes on the Today grid; check manually in the iOS simulator via CI screenshots or on device and note it in the PR.

---

### Task 1: Blue replaces teal/mint

**Files:**
- Modify: `Packages/StrandDesign/Sources/StrandDesign/Palette.swift:196-200` (recovery ramp), `:257` (`statusPositive`), `:279-284` (charge tokens)
- Modify: `Packages/StrandDesign/Sources/StrandDesign/NoopVisualStyle.swift` (the `mint` / `mintGlow` world used by `AccentColor.mint`)
- Modify: `android/app/src/main/java/com/noop/ui/PaletteTokens.kt:113-119` (dark active set) and the light active set (~`:148`)
- Test: `Packages/StrandDesign/Tests/StrandDesignTests/PaletteBlueChargeTests.swift` (create), `android/app/src/test/java/com/noop/ui/PaletteBlueChargeTest.kt` (create)

**Interfaces:**
- Produces: unchanged token names; new values. Charge = Effort blue ramp: `chargeColor/Deep/Bright/Glow` take the current `effortColor/Deep/Bright/Glow` hexes (Titanium: light `#2A78C8/#1E5B96/#5AA0E0`, dark `#4090E0/#2A6FB0/#74B6F0`). Titanium `recoveryStops` become a 3-stop blue ramp `effortDeep → effortColor → effortBright` at 0.0 / 0.5 / 1.0. `statusPositive` becomes a true green for the pill check: light `#248A3D`, dark `#30D158`. The `mint` accent world takes the Effort blue (light `#2A78C8`, dark `#4090E0`).
- Classic (`isClassic`) branches are untouched.

- [ ] **Step 1: Write failing tests.** Kotlin `PaletteBlueChargeTest`: with the default (non-classic) dark tokens, `assertEquals(Color(0xFF4090E0), darkTokens.chargeColor)`, `assertEquals(darkTokens.effortBright, darkTokens.chargeBright)`, `assertEquals(Color(0xFF30D158), darkTokens.statusPositive)`, and `assertFalse(allActiveColors(darkTokens).contains(Color(0xFF03E095)))`; same three equalities for the light set with the light hexes above. Swift `PaletteBlueChargeTests`: compare `Color.sRGBComponents(hex:)` of the dark/light hexes the tokens are declared with (expose nothing new — assert on the hex string constants if tokens are `Color`, by moving the hex literals into `static let` string constants next to them).
- [ ] **Step 2: Run** `cd android && ./gradlew testFullDebugUnitTest --tests "com.noop.ui.PaletteBlueChargeTest"` → FAIL on chargeColor.
- [ ] **Step 3: Change the token values** listed in Interfaces on both platforms. Update the file-header comments that describe Charge as green/gold.
- [ ] **Step 4: Run** the same Gradle command → PASS; then `./gradlew testFullDebugUnitTest` → all PASS (fix any test that pinned `0xFF03E095` by updating its expected literal, not its logic).
- [ ] **Step 5: Relabel the accent option.** If Settings shows the `mint` accent as "Mint", change only its display string to "Blue" in `Localizable.xcstrings` and Android `strings.xml` (+ existing translations' entries). Enum case names and stored values stay `mint` (backup contract).
- [ ] **Step 6: Commit** `style(design): replace teal/mint Charge with the Effort blue ramp`

### Task 2: Larger typography

**Files:**
- Modify: `Packages/StrandDesign/Sources/StrandDesign/Typography.swift:44-62, 100-110`
- Modify: `Packages/StrandDesign/Sources/StrandDesign/Components.swift:14` (`NoopMetrics.tileHeight`), `:235` (StatTile value size)
- Modify: `android/app/src/main/java/com/noop/ui/Theme.kt:422` (`Metrics.tileHeight`), `:467-510` (`NoopType`), `Components.kt:580` (StatTile value)
- Test: `android/app/src/test/java/com/noop/ui/TypeScaleTest.kt` (create)

**Interfaces:**
- Produces: `StrandFont.numberScale: CGFloat = 1.3` and `NoopType.NUMBER_SCALE = 1.3f`, applied inside `StrandFont.number(_:weight:)` / `NoopType.number(size, weight)` so all ~105 numeric call sites grow at once. StatTile value literal becomes `34` on both, which renders at 34 × 1.3 ≈ 44pt. `tileHeight`: Swift 96 → 132, Android 108 → 140. Text styles step up one notch: `title1 .title → .largeTitle`, `title2 .title2 → .title`, `headline .headline → .title3`, `body .body` unchanged, `caption`/`overline` unchanged (labels stay small). Android `NoopType` equivalents get the same +1 notch (`title1 28→34sp`, `title2 22→28sp`, `headline 17→20sp`).

- [ ] **Step 1: Write failing test** `TypeScaleTest`: `assertEquals(34f * 1.3f, NoopType.number(34f).fontSize.value, 0.01f)` and `assertEquals(140f, Metrics.tileHeight.value)`; plus `assertTrue(shouldShrinkValue("1,234 kcal", /* new tile width */ ...))` using the existing helper's current signature at the new 44sp size.
- [ ] **Step 2: Run** `./gradlew testFullDebugUnitTest --tests "com.noop.ui.TypeScaleTest"` → FAIL.
- [ ] **Step 3: Apply the values in Interfaces** on both platforms.
- [ ] **Step 4: Run** the test → PASS, then the full unit suite → PASS.
- [ ] **Step 5: Commit** `style(design): scale numeric type and tile height up`

### Task 3: Reference card surface (flat charcoal)

**Files:**
- Modify: `Packages/StrandDesign/Sources/StrandDesign/StrandCard.swift` (`FrostedCardSurface`), `Palette.swift:326-327` (`cardFillTop/Bottom`)
- Modify: `android/app/src/main/java/com/noop/ui/Components.kt:121-186` (`CardAppearance`, `frostedCardSurface`)
- Test: extend `PaletteBlueChargeTest.kt` / `PaletteBlueChargeTests.swift`

**Interfaces:**
- Produces: new token `StrandPalette.cardFlat = Color(light: "#FFFFFF", dark: "#232323")` / Android `Palette.cardFlat` (same hexes). `FrostedCardSurface` and `frostedCardSurface` fill with `cardFlat` only: no gradient, no tint wash, no shadow; `tint` parameter is kept for source compatibility and ignored. Corner radius stays `NoopMetrics.cardRadius`. macOS hover border unchanged.

- [ ] **Step 1: Failing test:** `assertEquals(Color(0xFF232323), darkTokens.cardFlat)`, `assertEquals(Color(0xFFFFFFFF), lightTokens.cardFlat)`.
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement** per Interfaces. **Step 4: Run** full suite → PASS.
- [ ] **Step 5: Commit** `style(design): flat charcoal card surface`

### Task 4: Reference metric card (icon, unit, status pill, sparkline)

**Files:**
- Modify: `Packages/StrandDesign/Sources/StrandDesign/Components.swift:196-280` (`StatTile`); create `Packages/StrandDesign/Sources/StrandDesign/RangeStatusPill.swift`
- Modify: `android/app/src/main/java/com/noop/ui/Components.kt:548-616` (`StatTile`); create `android/app/src/main/java/com/noop/ui/RangeStatusPill.kt`
- Modify (wiring only): the Today key-metric grid and Health vitals grid on both platforms — the call sites that already hold a typical-range / baseline string for the metric (find with `grep -rn "TypicalRangeBar\|typicalRange\|baseline" Strand/Screens android/app/src/main/java/com/noop/ui/*Screen.kt`)
- Test: `android/app/src/test/java/com/noop/ui/RangeStatusPillTest.kt` (create)

**Interfaces:**
- Produces (Swift): `public enum RangeStatus { case within, elevated, low }`; `public struct RangeStatusPill: View { public init(text: String, status: RangeStatus) }` — capsule, `surfaceInset` fill, leading SF Symbol (`checkmark` tinted `statusPositive` for `.within`; `exclamationmark.triangle.fill` tinted `statusWarning` otherwise), text `StrandFont.caption` `textSecondary`. `StatTile` gains optional `icon: String? = nil` (SF Symbol shown before the label, `textTertiary`), `unit: String? = nil` (rendered after the value at `StrandFont.subhead` `textTertiary`, baseline-aligned), `status: (text: String, status: RangeStatus)? = nil` (pill under the value). Value colour defaults to `textPrimary` (white); `accent` keeps tinting only the sparkline.
- Produces (Kotlin): `enum class RangeStatus { Within, Elevated, Low }`; `@Composable fun RangeStatusPill(text: String, status: RangeStatus, modifier: Modifier = Modifier)` with Material `Icons.Rounded.Check` / `Icons.Rounded.Warning`; `StatTile(..., icon: ImageVector? = null, unit: String? = null, statusText: String? = null, status: RangeStatus? = null, sparkline: List<Double>? = null)`. Pure helper `fun rangeStatusIconTint(status: RangeStatus): Color` for the test.
- Wiring rule: a call site passes `status` ONLY if it already computes/holds both the range text and whether the value is inside it (e.g. an existing in-range flag or `TypicalRangeBar` input). No new comparisons. Pass `sparkline` only where the screen already holds the series.

- [ ] **Step 1: Failing test** `RangeStatusPillTest`: `assertEquals(Palette.statusPositive, rangeStatusIconTint(RangeStatus.Within))`, `assertEquals(Palette.statusWarning, rangeStatusIconTint(RangeStatus.Elevated))`, `assertEquals(Palette.statusWarning, rangeStatusIconTint(RangeStatus.Low))`.
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement** both components per Interfaces. **Step 4: Run** → PASS.
- [ ] **Step 5: Wire** icon + unit on every Today/Health StatTile (split the existing value string only where the screen already formats value and unit separately; otherwise leave `unit` nil), and status/sparkline per the wiring rule. Run full Android suite and `./gradlew compileFullDebugKotlin` → PASS.
- [ ] **Step 6: Commit** `style(design): reference metric card with range pill`

### Task 5: Native segmented controls

**Files:**
- Modify: `Packages/StrandDesign/Sources/StrandDesign/Components.swift:405-540` (`SegmentedPillControl` body only)
- Modify: `android/app/src/main/java/com/noop/ui/Components.kt:637-743` (`SegmentedPillControl` body only)

**Interfaces:**
- Consumes/produces: signatures of `SegmentedPillControl` unchanged on both platforms, so its 17 Swift and ~20 Kotlin call sites are untouched.
- Swift body: when every item satisfies `isEnabled`, render `Picker("", selection: $selection) { ForEach(items, id: \.self) { Text(label($0)).tag($0) } }.pickerStyle(.segmented).labelsHidden()`, honouring `fillsAvailableWidth` with `.frame(maxWidth: .infinity)`. When any item is disabled, keep the existing custom rendering (Review Focus 3).
- Kotlin body: same split; enabled path uses `SingleChoiceSegmentedButtonRow { items.forEachIndexed { i, item -> SegmentedButton(selected = item == selection, onClick = { onSelect(item) }, shape = SegmentedButtonDefaults.itemShape(i, items.size)) { Text(label(item)) } } }` with colours from `Palette` (`activeContainerColor = Palette.accent`). Opt-in `@OptIn(ExperimentalMaterial3Api::class)`.

- [ ] **Step 1: Implement** both bodies. **Step 2: Run** `./gradlew compileFullDebugKotlin testFullDebugUnitTest` → PASS.
- [ ] **Step 3: Commit** `style(design): native segmented controls where every segment is enabled`

### Task 6: Verification and PR

- [ ] **Step 1:** `cd android && ./gradlew --no-build-cache --rerun-tasks assembleFullDebug testFullDebugUnitTest` → BUILD SUCCESSFUL.
- [ ] **Step 2:** `python3 Tools/i18n_audit.py --ci` and `python3 Tools/doc_comment_lint.py` → pass (Task 1 Step 5 copy change; new doc comments placed above declarations, not between a neighbour's doc block and its declaration).
- [ ] **Step 3:** `grep -rnP "[\x{1F300}-\x{1FAFF}\x{2600}-\x{27BF}]" Packages/StrandDesign/Sources android/app/src/main/java/com/noop/ui/RangeStatusPill.kt` → no matches (no emojis).
- [ ] **Step 4:** Open the PR (one concern: design restyle, `Refs` the spec). Confirm `app-build.yml` (Strand + NOOPiOS) and `swift-packages.yml` are green on the head with a non-zero check roster; the PR body states Apple targets were verified by CI only (Linux host) and lists the light-theme and Dynamic Type checks done.
