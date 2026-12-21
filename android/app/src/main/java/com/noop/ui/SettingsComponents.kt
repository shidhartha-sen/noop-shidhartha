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
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material3.Icon
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.layout.layout
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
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
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(title, style = NoopType.title2, color = Palette.textPrimary)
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
 * A Settings section, drawn as the hub's grouped card: an optional overline naming the section, then
 * one flat rounded card holding the rows at the hub's 16 dp inset, then the explanation underneath as a
 * footnote, the way a grouped system list carries its footer. [icon] is kept for the call sites and
 * the Apple twin's signature; the hub row that opens the page already shows it.
 */
@Suppress("UNUSED_PARAMETER")
@Composable
internal fun SettingsCard(
    icon: ImageVector,
    title: String,
    blurb: String,
    content: @Composable () -> Unit,
) {
    val headerHidden = LocalSettingsSectionHeaderHidden.current
    Column(verticalArrangement = Arrangement.spacedBy(Metrics.space8)) {
        if (!headerHidden) {
            Box(modifier = Modifier.padding(horizontal = Metrics.space16).semantics { heading() }) {
                Overline(title)
            }
        }
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(Metrics.cardRadius))
                .background(Palette.cardFlat)
                .padding(horizontal = Metrics.space16, vertical = Metrics.space8),
            verticalArrangement = Arrangement.spacedBy(Metrics.space12),
        ) {
            content()
        }
        Text(
            blurb,
            style = NoopType.footnote,
            color = Palette.textSecondary,
            modifier = Modifier.padding(horizontal = Metrics.space16),
        )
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
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Metrics.space4)) {
            Text(title, style = NoopType.headline, color = Palette.textPrimary)
            Text(detail, style = NoopType.subhead, color = Palette.textSecondary)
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
internal fun SettingsFormRow(label: String, control: @Composable () -> Unit) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = SettingsRowMetrics.rowMinHeight)
            .padding(vertical = Metrics.space8),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Text(
            label,
            style = NoopType.headline,
            color = Palette.textPrimary,
            modifier = Modifier.weight(1f),
        )
        control()
    }
}

// MARK: - Shared bits

/**
 * The hub's hairline between rows inside a [SettingsCard]: it runs [SettingsRowMetrics.dividerInset] in
 * from both card edges, so it reaches past the card's 16 dp row padding by the difference.
 */
@Composable
internal fun SettingsRowDivider() {
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .layout { measurable, constraints ->
                val reach = (Metrics.space16 - SettingsRowMetrics.dividerInset).roundToPx()
                val placeable = measurable.measure(
                    constraints.copy(
                        minWidth = constraints.maxWidth + 2 * reach,
                        maxWidth = constraints.maxWidth + 2 * reach,
                    ),
                )
                layout(constraints.maxWidth, placeable.height) { placeable.place(-reach, 0) }
            }
            .height(0.5.dp)
            .background(Palette.hairline),
    )
}

@Composable
internal fun SettingsNoteRow(icon: ImageVector, iconTint: Color, text: String) {
    Row(
        horizontalArrangement = Arrangement.spacedBy(10.dp),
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
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        modifier = Modifier.semantics {
            contentDescription = uiString(R.string.l10n_settings_screen_repo_note_0a694b50, repo, note)
        },
    ) {
        Text("›", style = NoopType.headline, color = Palette.accent)
        Text(repo, style = NoopType.mono(12f), color = Palette.textPrimary)
        Text(
            uiString(R.string.l10n_settings_screen_note_a2481d6c, note),
            style = NoopType.footnote,
            color = Palette.textTertiary,
        )
    }
}

// MARK: - Settings hub (ports StrandDesign/SettingsList.swift)

/**
 * The Settings row geometry, measured from the reference card (2026-12-19): a 30 dp tile with a 7 dp
 * corner, a 66 dp row without a description (80 dp with one) and a hairline 12 dp in from both card
 * edges. Twins of NoopMetrics.settingsTile* / settingsRowMinHeight / settingsDividerInset on Apple. Kept
 * here, not in Theme.kt, so the shared card tokens stay with the card surface.
 */
internal object SettingsRowMetrics {
    val tileSize = 30.dp
    val tileRadius = 7.dp
    val rowMinHeight = 66.dp
    val dividerInset = Metrics.space12
}

/**
 * True inside a Settings page that holds a single section, whose page header already names it, so the
 * [SettingsCard] does not print the same title a second time. Twin of Apple's
 * `settingsSectionHeaderHidden` environment value.
 */
internal val LocalSettingsSectionHeaderHidden = staticCompositionLocalOf { false }

/** A grouped card of Settings hub rows. Put a [SettingsHubDivider] between rows. */
@Composable
internal fun SettingsHubGroup(content: @Composable () -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(Metrics.cardRadius))
            .background(Palette.cardFlat),
    ) {
        content()
    }
}

/**
 * One Settings hub row: a filled colour tile (lit slightly lighter at the top) with a white glyph, a
 * headline title, an optional subhead description and a trailing chevron. Tapping it opens the page
 * that holds the section's controls. Measured from the reference card: a 30 dp tile 16 dp in, text
 * 16 dp after it, 80 dp tall with a description and 66 dp without. Twin of Apple's SettingsHubRowLabel.
 */
@Composable
internal fun SettingsHubRow(
    icon: ImageVector,
    tint: Color,
    title: String,
    subtitle: String?,
    onClick: () -> Unit,
) {
    val interaction = remember { MutableInteractionSource() }
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = SettingsRowMetrics.rowMinHeight)
            .liquidPress(interaction)
            .clickable(interactionSource = interaction, indication = null, role = Role.Button, onClick = onClick)
            .padding(horizontal = Metrics.space16, vertical = Metrics.space16),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Metrics.space16),
    ) {
        Box(
            modifier = Modifier
                .size(SettingsRowMetrics.tileSize)
                .clip(RoundedCornerShape(SettingsRowMetrics.tileRadius))
                .background(tint)
                .background(Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.14f), Color.Transparent))),
            contentAlignment = Alignment.Center,
        ) {
            Icon(icon, contentDescription = null, tint = Color.White, modifier = Modifier.size(18.dp))
        }
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Metrics.space4)) {
            Text(title, style = NoopType.headline, color = Palette.textPrimary)
            if (subtitle != null) {
                Text(subtitle, style = NoopType.subhead, color = Palette.textSecondary, maxLines = 2)
            }
        }
        Icon(
            Icons.AutoMirrored.Filled.KeyboardArrowRight,
            contentDescription = null,
            tint = Palette.textTertiary,
            modifier = Modifier.size(22.dp),
        )
    }
}

/** The hairline between two hub rows: it spans the card, inset [SettingsRowMetrics.dividerInset] from both edges. */
@Composable
internal fun SettingsHubDivider() {
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = SettingsRowMetrics.dividerInset)
            .height(Metrics.divider)
            .background(Palette.hairline),
    )
}
