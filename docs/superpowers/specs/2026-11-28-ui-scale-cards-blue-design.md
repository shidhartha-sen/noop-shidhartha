# UI refresh: native tabs, larger type, reference metric card, blue Charge

Date: 2026-11-28. Status: approved.

## Intent

Screens feel cluttered and optimised for fitting things in rather than for reading. Key numbers
(percentages especially) are too small, there is unused space, and graphs should be more apparent.
The owner supplied a reference metric card (HRV: grey icon + label, huge white value with small unit,
status pill "elevated > 51") and a flat charcoal card-fill sample, and wants the teal/mint green
replaced with the blue gradient already used by the Effort ring.

## Scope (exactly four changes)

1. **Native tab controls.** The iOS bottom bar is already a native `TabView` (no change). Replace the
   custom in-screen `SegmentedPillControl` with SwiftUI `Picker(...).pickerStyle(.segmented)` on its 17
   call sites (Trends, Stress, Live, Workouts, Compare, Insights, InsightsHub, IntelligenceView,
   LabBook, AppleHealth, TrendsReport, XiaomiBand, Breathing, MarkerEditor, MetricExplorer,
   FullDayChart, OnboardingWizard). Android: the Material segmented-button equivalent.
2. **Larger typography.** Scale the shared type tokens (`StrandFont` / Android `Metrics`/type) rather
   than per-screen sizes. Card hero values 26pt -> ~44pt; percentages and secondary figures scale to
   match. Labels stay small and grey.
3. **Reference metric card.** Restyle the shared card (`StatTile`/`NoopCard` and the Android twin):
   flat neutral charcoal fill (from the sample, ~#222-#232323 in dark) instead of the tinted navy wash;
   SF Symbol / Material line icon + grey label; big white value + small grey unit; status pill (amber
   warning or green check + range text). A sparkline under the pill wherever the screen already passes
   history.
4. **Blue replaces teal.** Charge (recovery) tokens currently mint/teal (`#03E095` family) take the
   Effort blue gradient. Ring geometry (240-degree arc, bead, wordmark) unchanged.

## Non-goals / anti-goals

- No logic changes: no new computed values, ranges, baselines, conditions, navigation or state. Pills
  and sparklines render only data the screen already has.
- No emojis anywhere; icons are SF Symbols / Material.
- Hero ring shape, chart sizes and overall screen layouts stay as they are.
- No new layouts beyond the card restyle.

## Constraints

- Design tokens only (`StrandPalette`/`StrandFont`; Android `Palette`/`Metrics`).
- Swift/Android feature parity for items 2-4; item 1 uses each platform's native control.
- Light theme keeps working: every changed colour token keeps a light and dark value.
- App-target Swift must compile for both `Strand` (macOS) and `NOOPiOS`.

## Approaches considered

- **Token-level restyle (chosen):** change shared tokens and shared components so every screen
  inherits the change; touch screens only where they hand-roll their own pieces. Smallest diff, consistent.
- Per-screen rewrite: maximum control but ~265 files, high regression risk, contradicts "that's all".
- New parallel component set: duplicates the design system and leaves two looks in the app.

## Left to the builder

Exact type ramp values, icon choice per metric, and the precise charcoal hex, within the above.
