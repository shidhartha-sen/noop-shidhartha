package com.noop.ui

import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchColors
import androidx.compose.material3.SwitchDefaults
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback

/**
 * The app's switch: Material's [Switch] plus a light haptic tick when the wearer flips it, matching the
 * native iOS switch, which ticks on its own. Same parameters as the Material call it wraps, so call sites
 * swap one name and nothing else. The tick fires only for a real flip; a disabled or read-only switch
 * (`onCheckedChange = null`) stays silent.
 */
@Composable
fun HapticSwitch(
    checked: Boolean,
    onCheckedChange: ((Boolean) -> Unit)?,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    colors: SwitchColors = SwitchDefaults.colors(),
) {
    val haptic = LocalHapticFeedback.current
    Switch(
        checked = checked,
        onCheckedChange = onCheckedChange?.let { change ->
            { value: Boolean ->
                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                change(value)
            }
        },
        modifier = modifier,
        enabled = enabled,
        colors = colors,
    )
}
