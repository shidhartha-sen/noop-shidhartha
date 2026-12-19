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

9. **Cards are flat.** One fill (`cardFlat`), `NoopMetrics.cardRadius` continuous corners, no border,
   no gradient, no highlight rim, no shadow. Use `NoopCard` / `NoopCard {}` on Android rather than
   painting a card in a screen.
10. **Shadows are for things that float.** A tooltip, a menu or a dragged item may cast one. A card on
    the page never does.
11. **Grouped lists look like Settings.** Rows in a rounded card, each row an icon tile, a `headline`
    title, an optional `subhead` description and a chevron, with hairline dividers between rows. Use
    `SettingsHubGroup` / `SettingsHubRowLabel` (Android `SettingsHubGroup` / `SettingsHubRow`).
12. **Spacing comes from `NoopMetrics` / `Metrics`.** No magic numbers for padding, gaps or radii.

## Controls

13. **Use the platform control.** A range or mode switch is a native segmented control on Apple and the
    Material equivalent on Android, not a hand-drawn pill row.
14. **Controls that set what a page shows stay reachable.** A range control on a long page pins under the
    navigation bar while the page scrolls.
