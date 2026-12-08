package com.noop.ui

import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.noop.R

/**
 * A screen header's neutral action capsule: Share (the [shareText] line through the system share sheet,
 * hidden while it is null) joined with one more action, the way the Apple screens group two top-bar items.
 * Sleep pairs it with Alarms; the Charge and Effort details pair it with the scoring guide.
 */
@Composable
internal fun HeaderActionPair(
    shareText: String?,
    icon: ImageVector,
    label: String,
    onClick: () -> Unit,
) {
    val context = LocalContext.current
    val shareLabel = stringResource(R.string.coach_share_action)
    Row(
        modifier = Modifier
            .height(44.dp)
            .clip(CircleShape)
            .background(Palette.cardTop)
            .border(1.dp, Palette.cardHighlight, CircleShape),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (shareText != null) {
            Box(
                modifier = Modifier
                    .size(44.dp)
                    .clickable(onClickLabel = shareLabel) {
                        val send = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, shareText)
                        }
                        context.startActivity(Intent.createChooser(send, null))
                    }
                    .semantics { contentDescription = shareLabel },
                contentAlignment = Alignment.Center,
            ) {
                Icon(Icons.Filled.Share, contentDescription = null, tint = Palette.textPrimary, modifier = Modifier.size(Metrics.iconSmall))
            }
            Box(Modifier.width(1.dp).height(20.dp).background(Palette.cardHighlight))
        }
        Box(
            modifier = Modifier
                .size(44.dp)
                .clickable(onClickLabel = label, onClick = onClick)
                .semantics { contentDescription = label },
            contentAlignment = Alignment.Center,
        ) {
            Icon(icon, contentDescription = null, tint = Palette.textPrimary, modifier = Modifier.size(Metrics.iconSmall))
        }
    }
}
