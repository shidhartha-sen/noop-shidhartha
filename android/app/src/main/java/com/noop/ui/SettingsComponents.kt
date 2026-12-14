package com.noop.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material3.Icon
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.noop.R

// MARK: - Advanced disclosure (S3, ports SettingsView's SettingsDisclosureGroup)

/**
 * A collapsible group that tucks the lower-frequency settings sections behind one tap. It is NOT a
 * section card itself (the cards it wraps keep their own [SettingsSection] chrome). It's a header row
 * plus a default-collapsed reveal, modelled on the Test Centre "Advanced" group. Nothing is removed:
 * collapsed simply means the wrapped sections aren't composed until the row is tapped open. A custom
 * header (not Material's ExposedDropdown / accordion) keeps it on NOOP's near-black instrument look.
 */
@Composable
internal fun SettingsDisclosureGroup(
    title: String,
    subtitle: String,
    expanded: Boolean,
    onToggle: () -> Unit,
    content: @Composable () -> Unit,
) {
    val chevronRotation by animateFloatAsState(
        targetValue = if (expanded) 0f else -90f,
        label = uiString(R.string.l10n_settings_screen_advancedchevron_f22dfa01),
    )
    val disclosureStateDescription = uiString(
        if (expanded) R.string.settings_disclosure_expanded else R.string.settings_disclosure_collapsed,
    )
    val headerInteraction = remember { MutableInteractionSource() }
    Column(verticalArrangement = Arrangement.spacedBy(Metrics.screenRowSpacing)) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .liquidPress(headerInteraction)
                .clip(RoundedCornerShape(Metrics.cornerSm))
                .clickable(
                    interactionSource = headerInteraction,
                    indication = null,
                    onClick = onToggle,
                )
                .semantics {
                    contentDescription = title
                    stateDescription = disclosureStateDescription
                },
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(Metrics.space12),
        ) {
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Metrics.space2)) {
                Text(title, style = NoopType.headline, color = Palette.textPrimary)
                Text(subtitle, style = NoopType.subhead, color = Palette.textSecondary)
            }
            Icon(
                Icons.Filled.KeyboardArrowDown,
                contentDescription = null,
                tint = Palette.textTertiary,
                modifier = Modifier.size(22.dp).rotate(chevronRotation),
            )
        }
        if (expanded) {
            content()
        }
    }
}

// MARK: - Section card (ports SettingsView's private SettingsSection)

/**
 * How much larger Settings text renders than the rest of the app, multiplied onto the wearer's own font
 * scale (on top of the app-wide [APP_TEXT_SCALE]). Matches the iOS rows, whose 17 pt body sits one
 * Dynamic Type step up like the rest of the app.
 */
internal const val SETTINGS_TEXT_SCALE = 1.13f

/**
 * A grouped settings section: a sentence-case heading (a small tinted icon square + the title) sits on
 * the page, and the blurb plus the section's rows sit inside one flat card below it. Colour lives in the
 * icon only; the card itself carries no tint, wash or overline.
 */
@Composable
internal fun SettingsCard(
    icon: ImageVector,
    title: String,
    blurb: String,
    content: @Composable () -> Unit,
) {
    Column(verticalArrangement = Arrangement.spacedBy(Metrics.space10)) {
        SettingsSectionHeading(icon = icon, title = title)
        NoopCard(padding = Metrics.cardPadding) {
            Column(verticalArrangement = Arrangement.spacedBy(Metrics.space12)) {
                if (blurb.isNotBlank()) {
                    Text(blurb, style = NoopType.subhead, color = Palette.textSecondary)
                }
                content()
            }
        }
    }
}

/** The sentence-case heading above a settings card: a tinted icon square and the section title. */
@Composable
internal fun SettingsSectionHeading(icon: ImageVector, title: String, tint: Color = Palette.accent) {
    Row(
        modifier = Modifier.fillMaxWidth().padding(horizontal = Metrics.space4),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Metrics.space10),
    ) {
        SettingsIconBadge(icon = icon, tint = tint)
        Text(title, style = NoopType.headline, color = Palette.textPrimary)
    }
}

/**
 * A leading icon in a small rounded square: the icon in its metric colour over a faint wash of the same
 * colour. The one place a settings row carries colour.
 */
@Composable
internal fun SettingsIconBadge(icon: ImageVector, tint: Color = Palette.accent, size: Dp = 30.dp) {
    Box(
        modifier = Modifier
            .size(size)
            .clip(RoundedCornerShape(Metrics.cornerChip))
            .background(tint.copy(alpha = StrandAlpha.selectedFill)),
        contentAlignment = Alignment.Center,
    ) {
        Icon(icon, contentDescription = null, tint = tint, modifier = Modifier.size(size * 0.56f))
    }
}

/**
 * A plain sentence-case label in secondary ink: the replacement for the old ALL-CAPS overline inside
 * this area's cards. Same call shape as [Overline] so call sites swap one-for-one.
 */
@Composable
internal fun SettingsLabel(text: String, modifier: Modifier = Modifier, color: Color = Palette.textSecondary) {
    Text(text = text, style = NoopType.subhead, color = color, modifier = modifier)
}

/**
 * One settings list row: a tinted icon square, a sentence-case title (plus an optional detail line), a
 * trailing value in secondary ink, and a quiet tertiary chevron only when [onClick] navigates somewhere.
 */
@Composable
internal fun SettingsListRow(
    icon: ImageVector,
    title: String,
    modifier: Modifier = Modifier,
    tint: Color = Palette.accent,
    detail: String? = null,
    value: String? = null,
    onClick: (() -> Unit)? = null,
    trailing: (@Composable () -> Unit)? = null,
) {
    val interaction = remember { MutableInteractionSource() }
    Row(
        modifier = modifier
            .fillMaxWidth()
            .heightIn(min = 52.dp)
            .then(
                if (onClick != null) {
                    Modifier
                        .liquidPress(interaction)
                        .clickable(interactionSource = interaction, indication = null, onClick = onClick)
                } else {
                    Modifier
                },
            )
            .padding(vertical = Metrics.space8),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Metrics.space12),
    ) {
        SettingsIconBadge(icon = icon, tint = tint)
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Metrics.space2)) {
            Text(title, style = NoopType.body, color = Palette.textPrimary)
            if (!detail.isNullOrBlank()) {
                Text(detail, style = NoopType.footnote, color = Palette.textTertiary)
            }
        }
        if (value != null) {
            Text(value, style = NoopType.body, color = Palette.textSecondary, maxLines = 1)
        }
        trailing?.invoke()
        if (onClick != null) {
            Icon(
                Icons.AutoMirrored.Filled.KeyboardArrowRight,
                contentDescription = null,
                tint = Palette.textTertiary,
                modifier = Modifier.size(Metrics.iconSmall),
            )
        }
    }
}

// MARK: - Labelled toggle row (title + detail + trailing Switch)

/**
 * A title + explanatory detail on the left with a trailing [Switch], matching the in-section toggle idiom
 * the Strap/Health Connect sections already use. Used by the v5 Health & wellness group so every opt-in
 * reads consistently. The switch colours mirror the rest of Settings (gold track when on).
 */
@Composable
internal fun SettingsToggleRow(
    title: String,
    detail: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
    icon: ImageVector? = null,
    tint: Color = Palette.accent,
) {
    Row(
        modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Metrics.space12),
    ) {
        // The leading tinted icon square, as on every settings list row.
        if (icon != null) SettingsIconBadge(icon = icon, tint = tint)
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Metrics.space2)) {
            Text(title, style = NoopType.body, color = Palette.textPrimary)
            Text(detail, style = NoopType.footnote, color = Palette.textTertiary)
        }
        HapticSwitch(
            checked = checked,
            onCheckedChange = onCheckedChange,
            colors = SwitchDefaults.colors(
                checkedThumbColor = Palette.surfaceBase,
                checkedTrackColor = Palette.accent,
                uncheckedThumbColor = Palette.textSecondary,
                uncheckedTrackColor = Palette.surfaceInset,
                uncheckedBorderColor = Palette.hairline,
            ),
        )
    }
}

// MARK: - Two-column form row (ports SettingsView's private FormRow)

/**
 * Label on the left, control on the right — the two-column form feel.
 *
 * KEEP THE CONTROL NARROW. Only the label is weighted, so Compose measures [control] FIRST against the
 * full row width and the label gets whatever is left. A control that wants the whole width (e.g. a
 * full-sentence helper text stacked under a stepper) starves the label to ~0 width, where it wraps one
 * character per line — rendering blank while inflating the row into a screen of dead space. Put
 * sentence-length copy in a sibling `Text` BELOW the row instead (see the Step-calibration and Waist
 * rows in SettingsScreen); a SHORT right-aligned sub-value under the control (e.g. "Auto · 173 bpm") is
 * fine.
 */
@Composable
internal fun SettingsFormRow(
    label: String,
    icon: ImageVector? = null,
    tint: Color = Palette.accent,
    control: @Composable () -> Unit,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 60.dp)
            .padding(vertical = Metrics.space8),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Metrics.space12),
    ) {
        // The leading tinted icon square, as on every settings list row.
        if (icon != null) SettingsIconBadge(icon = icon, tint = tint)
        Text(
            label,
            style = NoopType.body,
            color = Palette.textPrimary,
            modifier = Modifier.weight(1f),
        )
        control()
    }
}

// MARK: - Shared bits

@Composable
internal fun SettingsRowDivider() {
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .height(0.5.dp)
            .background(Palette.hairline),
    )
}

@Composable
internal fun SettingsNoteRow(icon: ImageVector, iconTint: Color, text: String) {
    Row(
        horizontalArrangement = Arrangement.spacedBy(Metrics.space10),
        verticalAlignment = Alignment.Top,
    ) {
        Icon(icon, contentDescription = null, tint = iconTint, modifier = Modifier.size(16.dp))
        Text(text, style = NoopType.footnote, color = Palette.textSecondary)
    }
}

@Composable
internal fun SettingsAttributionRow(repo: String, note: String) {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Metrics.space8),
        modifier = Modifier.semantics {
            contentDescription = uiString(R.string.l10n_settings_screen_repo_note_0a694b50, repo, note)
        },
    ) {
        Box(
            Modifier
                .size(Metrics.space6)
                .clip(RoundedCornerShape(Metrics.cornerPill))
                .background(Palette.accent),
        )
        Text(repo, style = NoopType.mono(12f), color = Palette.textPrimary)
        Text(
            uiString(R.string.l10n_settings_screen_note_a2481d6c, note),
            style = NoopType.footnote,
            color = Palette.textTertiary,
        )
    }
}
