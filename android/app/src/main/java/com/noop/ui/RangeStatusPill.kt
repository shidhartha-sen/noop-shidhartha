package com.noop.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Warning
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp

/** Where a reading sits against a range the caller already holds. The pill never decides this itself. */
enum class RangeStatus { Within, Elevated, Low }

/** Icon tint for [RangeStatus]: green check inside the range, amber warning outside it. */
fun rangeStatusIconTint(status: RangeStatus): Color =
    if (status == RangeStatus.Within) Palette.statusPositive else Palette.statusWarning

/**
 * The reference metric card's status pill (2026-11-28 UI refresh): a capsule on the inset surface with a
 * leading check / warning icon and the caller's range text ("within 66 – 71", "elevated > 51").
 * Twin of StrandDesign `RangeStatusPill`.
 */
@Composable
fun RangeStatusPill(text: String, status: RangeStatus, modifier: Modifier = Modifier) {
    Row(
        modifier = modifier
            // The app-wide pill style: solid green inside the range, amber outside, white icon + text.
            .background(rangeStatusIconTint(status), RoundedCornerShape(50))
            .padding(horizontal = Metrics.space8, vertical = Metrics.space4)
            .semantics(mergeDescendants = true) { contentDescription = text },
        horizontalArrangement = Arrangement.spacedBy(Metrics.space4),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(
            imageVector = if (status == RangeStatus.Within) Icons.Rounded.Check else Icons.Rounded.Warning,
            contentDescription = null,
            tint = Palette.onDarkPrimary,
            modifier = Modifier.size(13.dp),
        )
        Text(text, style = NoopType.caption, color = Palette.onDarkPrimary, maxLines = 1)
    }
}
