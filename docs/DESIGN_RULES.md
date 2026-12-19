# Design rules

These are the rules every screen follows, on Apple and Android alike. They are short on purpose: a rule
here is something a reviewer can check by looking at a diff. [`CONTRIBUTING.md`](CONTRIBUTING.md#the-design-system-is-the-law)
covers the tokens and components themselves; this page says how to use them.

The Journal and Settings pages are the reference. When a screen and those pages disagree, the screen is
wrong.

## Type

The hierarchy, top to bottom: the page's hero value, the screen title, section titles, card and row
titles, body copy, secondary lines, then captions. Each step down is smaller or lighter, never both
louder and lower.

1. **One typeface.** SF Pro on Apple, the platform sans on Android. No `design: .rounded`, no other
   family.
2. **Named styles only.** Use `StrandFont` / `NoopType`; never a `.system(size:)` or `fontSize = N.sp`
   for text in a screen. Icon glyph sizes are not text and are exempt.
3. **The scale.** The same sizes on both platforms, in pt and sp. Apple's own text styles carry them, so
   Dynamic Type still scales them.

   | Style | Size | Use |
   |---|---|---|
   | `title1` | 34 bold | Screen title |
   | `title2` | 22 semibold | Section title, a short featured value such as "4–8 weeks" |
   | `headline` | 17 semibold | Card title, row title, tip title |
   | `body` | 17 | Paragraphs, row values |
   | `subhead` | 15 | The line under a title, secondary copy |
   | `footnote` | 13 | Captions, notes, legends, disclaimers |
   | `caption` | 12 | Axis labels, chips |
   | `overline` | 12 semibold, capitals, tracked | Section labels, through `strandOverline()` / `Overline()` |

4. **A title leads by weight, not by size.** A title over its description is `headline` in
   `textPrimary` over `subhead` in `textSecondary`. Do not reach for a bigger style to make a title stand
   out.
5. **Numbers are tabular and render at the size asked for.** Use `StrandFont.number(_:)`,
   `bodyNumber`, `captionNumber` or `display(_:)`. There is no multiplier. The sizes in use are:
   `display` 72 for a gauge, 44 for a page's hero value, 34 for a tile value, 22 for an inline stat,
   and `bodyNumber` beside body text.
6. **A unit appears once.** It sits beside the hero number, smaller and in `textSecondary`. Axis labels,
   legends and lists under it carry the number alone.
7. **Text colour has three levels.** `textPrimary` for titles and values, `textSecondary` for
   descriptions, `textTertiary` for captions and axis labels. A state word, such as "Moderate", takes the
   colour of the metric's chart line, never a second accent.
8. **Say a fact once.** A caption does not repeat what a control beside it already shows, and a header
   does not add a second line restating the first (the "Two readouts" rule in `AGENTS.md`).

## Surfaces

The surface tokens are the baseline every screen builds on. They have the same values on Apple
(`StrandPalette` / `NoopMetrics`) and Android (`Palette` / `Metrics`), in both themes, and
`SurfaceTokensTests` / `SurfaceTokensTest` pin them.

| Token | Dark | Light | Use |
|---|---|---|---|
| `surfaceBase` | `#1F2023` | `#F3F4F6` | The page background behind everything |
| `cardFlat` | `#33353C` | `#FFFFFF` | The one resting card fill: `NoopCard`, Journal, Settings groups |
| `surfaceInset` | `#2E3037` | `#E8E9ED` | A control or well inside a card: a field, a segmented track, a selected row |
| `hairline` | `#373A44` | `#D8DAE0` | Dividers between rows, and an outline only where a shape has no fill |
| `cardRadius` | 28 | 28 | Every card's corner, continuous on Apple |
| `cardPadding` | 16 | 16 | Inside every card |

9. **Cards are flat.** One `cardFlat` fill, `cardRadius` corners, no border, no gradient, no highlight
   rim, no shadow. Use `NoopCard` (Apple `NoopCard` / `StrandCard`, Android `NoopCard`) instead of
   painting a card in a screen; when a shape has to be drawn by hand, fill it with `cardFlat`.
   - Do: `NoopCard { … }`.
   - Don't: `.background(LinearGradient(…), in: RoundedRectangle(cornerRadius: NoopMetrics.cardRadius))`,
     or `surfaceRaised` as a card fill. `surfaceRaised` is for sheets, menus and buttons.
10. **Shadows are for things that float.** A tooltip, a menu, a sheet or a dragged item may cast one
    (`NoopPanelSurface(elevated: true)`). A card on the page never does, and neither does its content.
    - Do: an elevated tooltip over a chart.
    - Don't: `.shadow(…)` on a card or a row to make it stand out; use spacing and type instead.
11. **Grouped lists look like Settings.** Rows in a `cardFlat` card, each row an icon tile, a `headline`
    title, an optional `subhead` description and a chevron, with `hairline` dividers inset under the text.
    Use `SettingsHubGroup` / `SettingsHubRowLabel` (Android `SettingsHubGroup` / `SettingsHubRow`).
12. **Spacing and radii come from `NoopMetrics` / `Metrics`.** No magic numbers for padding, gaps or
    corners. A card inside a card is not a card: use `surfaceInset` with `tileRadius` / `cornerSm`.

`Tools/design_lint.py` enforces rules 1, 2, 9 and 10 on every pull request (the "Design rules" step in
`source-hygiene.yml`). Existing sites are grandfathered per file in `Tools/design_lint_baseline.txt`;
the gate fails only on new ones. Lower an entry when you fix a site; raise one only with a reason in the
pull request.

## Controls

13. **Use the platform control.** A range or mode switch is a native segmented control on Apple and the
    Material equivalent on Android, not a hand-drawn pill row.
14. **Controls that set what a page shows stay reachable.** A range control on a long page pins under the
    navigation bar while the page scrolls.
