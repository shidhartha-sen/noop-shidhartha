# NOOP design rules

Journal sets the visual identity. In a Journal entry you can scan the subject on the left,
read the answer on the right and change it in place. The same order should make sense
when editing a profile, choosing an alert or opening a workout.

Fitness shows how to group related information. Today is a dashboard with its own composition.
Keep the logo, existing palette, native navigation and the user's theme preferences.

## Choose the layout by task

| Task | Start from | Keep distinctive |
| --- | --- | --- |
| Record an answer | Journal entry | Leading symbol, clear question and trailing answer. Highlight the active entry. |
| Choose a destination | Settings hub | One surface per group. Keep the icon tile and chevron. |
| Edit a setting | Journal entry | Replace the chevron with the control. Let long help text wrap. |
| Explore sessions | Fitness | Group related sessions under a short heading. Put the date beside the session it describes. |
| Check the day | Today | Keep the backdrop, three scores, customizable order and live data. |
| Read a metric | Metric explorer | Lead with the reading, unit and date. Follow with range, chart, history and guidance. |
| Review a workout | Fitness session detail | Keep the activity and date together. Give charts enough room for selection. |

## Typography

1. **One typeface per platform.** Use the platform sans. Keep system icons and Journal emoji.
2. **Use named styles.** Apple uses StrandFont. Android uses NoopType. Define new text sizes
   in those systems. Respect Dynamic Type and Android’s existing app and system font scaling.
   Icon dimensions belong to the component.
3. **Match the role.** A page title uses the page scaffold. A section can use title2.
   Row titles use headline (17 semibold), supporting copy uses subhead (15), explanatory
   notes use footnote (13), and chart axes use caption (12). Use body (17) for prose.
4. **Keep a row readable.** Align the title with the start of its supporting text.
   Use labelGap between them. Reserve overline for short category labels.
5. **Keep values stable.** Use tabular figures. A compact stat uses statValue (34).
   A chart header can use a larger value. Keep precision, range and unit formatting in
   the metric's formatter.
6. **Show the unit once.** Put it beside the reading in secondary ink with unitGap.
   Preserve units on standalone readings that would otherwise be ambiguous.
7. **Give color a job.** Primary text carries the value or action. Secondary text provides
   context. Reserve tertiary text for less prominent annotations. Preserve metric and
   warning colors. Include words or symbols wherever color carries meaning.
8. **Say each fact once.** Omit the section label when the page title already names its
   only section. Distinguish missing readings from zero.

## Surfaces and spacing

9. **Use flat cards.** NoopCard and StrandCard provide the standard cardFlat surface
   and cardRadius (28). Use surfaceBase behind the page and surfaceInset for nested fields.
   Keep gradients on existing dashboard artwork and gauges. Leave reading cards unoutlined.
10. **Reserve shadows for floating content.** A menu, tooltip or dragged item may lift
    above the page. Use spacing to group resting cards.
11. **Use Journal's control surface.** Apply noopControlSurface once around a standalone
    input or a group of controls. The outline uses hairline. A selected Journal entry
    gets a stronger accent outline. SettingsHubGroup owns the surface for its children.
    Use inset dividers between grouped rows.
12. **Use spacing by relationship.** Use NoopMetrics on Apple and Metrics on Android.
    Apply noopRowInsets inside an entry or navigation row. When the containing form
    supplies the horizontal inset, use the row minimum and vertical padding only.

| Relationship | Token | pt / dp |
| --- | --- | --- |
| Title to supporting line | labelGap | 4 |
| Number to unit | unitGap | 4 |
| Icon to label or adjacent content | gap | 12 |
| Entry vertical inset | rowPadding | 12 |
| Compact stat inset | statPadding | 14 |
| Entry horizontal inset and standard card padding | cardPadding | 16 |
| Top-level scroll rows | screenRowSpacing | 20 |
| Major sections | sectionGap | 26 Apple, 28 Android |
| Entry minimum height | rowMinHeight | 64 |

Keep platform gutters, compact sheet layouts and chart dimensions independent of these
row values. A minimum height allows extra lines. Never force a long answer into a fixed box.

## Controls and review

13. **Keep native controls.** Use platform switches, pickers and segmented controls.
    Keep the whole navigation row tappable. Give an editable control its own accessible label.
14. **Keep range controls reachable** while scrolling through long histories.

Check a populated entry, a missing reading, a long localized title and enlarged text in
both themes. Follow the action from its tab through detail, edit, save and return.
Run Tools/design_lint.py and the native SurfaceTokens tests when changing shared values.
The lint checks rules 1, 2, 9 and 10. Reduce Tools/design_lint_baseline.txt when removing
existing violations. See [Contributing](CONTRIBUTING.md) for build and review guidance.
