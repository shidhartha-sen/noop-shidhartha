package com.noop.ui

import android.text.format.DateUtils
import android.view.HapticFeedbackConstants
import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.AnchoredDraggableState
import androidx.compose.foundation.gestures.DraggableAnchors
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.anchoredDraggable
import androidx.compose.foundation.gestures.animateTo
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.noop.R
import com.noop.data.CoachConversationSummary
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch
import kotlin.math.roundToInt

/** Where the chat list rests. */
private enum class ChatDrawerValue { Closed, Open }

/**
 * The Coach chat list, as a ChatGPT-style push drawer: the conversation slides right (rounding into a
 * card) to uncover the list underneath, following the finger, and springs open or shut on release.
 * Swift twin: `CoachView.chatScreen` + `CoachDrawerPan`.
 *
 * Built on Compose's own `anchoredDraggable`, the platform's purpose-built API for exactly this (two
 * anchors, a positional threshold and a fling velocity). Compose's gesture system keeps orientations
 * apart, so a horizontal swipe from anywhere moves the drawer while vertical scrolling in the chat is
 * untouched, and a horizontally scrolling row inside the chat (the suggestion chips) keeps its own
 * swipe. It settles open past a third of its width or on a flick over 500 dp/s, the same rule as iOS.
 *
 * [content] receives `openChats`, for the ☰ button.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun CoachChatDrawer(
    vm: CoachViewModel,
    onOpenSettings: () -> Unit,
    content: @Composable (openChats: () -> Unit) -> Unit,
) {
    val density = LocalDensity.current
    val view = LocalView.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val state = remember {
        AnchoredDraggableState(
            initialValue = ChatDrawerValue.Closed,
            positionalThreshold = { distance -> distance * 0.33f },
            velocityThreshold = { with(density) { 500.dp.toPx() } },
            animationSpec = spring(dampingRatio = 0.88f, stiffness = Spring.StiffnessMediumLow),
        )
    }
    val open: () -> Unit = { scope.launch { state.animateTo(ChatDrawerValue.Open) } }
    val close: () -> Unit = { scope.launch { state.animateTo(ChatDrawerValue.Closed) } }

    // One tap each time the list actually opens or shuts (not on the first composition).
    LaunchedEffect(state) {
        snapshotFlow { state.currentValue }.distinctUntilChanged().drop(1).collect { value ->
            if (HapticPrefs.enabled(context, HapticPrefs.TAPS)) {
                view.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
            }
            if (value == ChatDrawerValue.Open) vm.refreshConversations()
        }
    }
    BackHandler(enabled = state.currentValue == ChatDrawerValue.Open) { close() }

    BoxWithConstraints(Modifier.fillMaxSize()) {
        val drawerWidth = min(maxWidth * 0.82f, 360.dp)
        val widthPx = with(density) { drawerWidth.toPx() }
        LaunchedEffect(widthPx) {
            state.updateAnchors(
                DraggableAnchors {
                    ChatDrawerValue.Closed at 0f
                    ChatDrawerValue.Open at widthPx
                },
            )
        }
        val offset = state.offset.takeUnless { it.isNaN() } ?: 0f
        val progress = if (widthPx > 0f) (offset / widthPx).coerceIn(0f, 1f) else 0f

        Box(
            Modifier
                .fillMaxSize()
                .background(Palette.surfaceBase)
                .anchoredDraggable(state, Orientation.Horizontal),
        ) {
            // Only composed while it shows, so the hidden list never takes a touch.
            if (progress > 0f) {
                Box(
                    Modifier
                        .width(drawerWidth)
                        .fillMaxHeight()
                        .graphicsLayer { alpha = progress },
                ) {
                    ChatList(
                        vm = vm,
                        onPicked = close,
                        onOpenSettings = {
                            close()
                            onOpenSettings()
                        },
                    )
                }
            }
            val corner = (28 * progress).dp
            Box(
                Modifier
                    .fillMaxSize()
                    .offset { IntOffset(offset.roundToInt(), 0) }
                    .shadow(elevation = (16 * progress).dp, shape = RoundedCornerShape(corner))
                    .clip(RoundedCornerShape(corner))
                    .background(Palette.surfaceBase),
            ) {
                content(open)
                // While the list shows, the conversation is a tap target that closes it.
                if (progress > 0f) {
                    Box(
                        Modifier
                            .fillMaxSize()
                            .background(Palette.surfaceBase.copy(alpha = 0.25f * progress))
                            .clickable(
                                interactionSource = remember { MutableInteractionSource() },
                                indication = null,
                                onClick = close,
                            ),
                    )
                }
            }
        }
    }
}

/** Search and New chat on top, the chats (newest first, the open one highlighted), Settings at the
 *  bottom. Tap opens a chat; a long-press offers Delete. Swift twin: `CoachView.chatDrawer`. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun ChatList(vm: CoachViewModel, onPicked: () -> Unit, onOpenSettings: () -> Unit) {
    val conversations by vm.conversations.collectAsStateWithLifecycle()
    val current by vm.currentConversationId.collectAsStateWithLifecycle()
    val replyingChat by vm.replyingChat.collectAsStateWithLifecycle()
    var search by remember { mutableStateOf("") }
    val briefTitle = stringResource(R.string.coach_chats_brief_title)
    fun titleOf(chat: CoachConversationSummary) = chat.title.ifEmpty { briefTitle }
    val shown = conversations.filter { search.isBlank() || titleOf(it).contains(search.trim(), ignoreCase = true) }

    Column(
        Modifier
            .fillMaxSize()
            .statusBarsPadding()
            .padding(horizontal = Metrics.space12, vertical = Metrics.space12),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Row(
                Modifier
                    .weight(1f)
                    .clip(RoundedCornerShape(Metrics.cornerPill))
                    .background(Palette.surfaceInset)
                    .padding(horizontal = Metrics.space14, vertical = Metrics.space12),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(Icons.Filled.Search, contentDescription = null, tint = Palette.textTertiary,
                    modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(Metrics.space8))
                Box(Modifier.weight(1f)) {
                    if (search.isEmpty()) {
                        Text(stringResource(R.string.coach_chats_search), style = NoopType.body,
                            color = Palette.textTertiary)
                    }
                    BasicTextField(
                        value = search,
                        onValueChange = { search = it },
                        singleLine = true,
                        textStyle = NoopType.body.copy(color = Palette.textPrimary),
                        cursorBrush = SolidColor(Palette.textPrimary),
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
            }
            Spacer(Modifier.width(Metrics.space8))
            Box(
                Modifier
                    .size(44.dp)
                    .clip(RoundedCornerShape(Metrics.cornerPill))
                    .background(Palette.surfaceInset)
                    .clickable {
                        vm.newConversation()
                        onPicked()
                    },
                contentAlignment = Alignment.Center,
            ) {
                Icon(Icons.Filled.Edit, contentDescription = stringResource(R.string.coach_chats_new),
                    tint = Palette.textPrimary, modifier = Modifier.size(20.dp))
            }
        }

        Text(
            stringResource(R.string.coach_chats),
            style = NoopType.subhead.copy(fontWeight = FontWeight.SemiBold),
            color = Palette.textSecondary,
            modifier = Modifier.padding(start = Metrics.space8, top = Metrics.space24, bottom = Metrics.space8),
        )

        // Rows dissolve under the header and above Settings instead of being cut off.
        LazyColumn(
            Modifier.weight(1f).scrollEdgeFade(top = 16.dp, bottom = 20.dp),
            verticalArrangement = Arrangement.spacedBy(Metrics.space2),
        ) {
            if (shown.isEmpty()) {
                item {
                    Text(stringResource(R.string.coach_chats_empty), style = NoopType.subhead,
                        color = Palette.textTertiary, modifier = Modifier.padding(Metrics.space8))
                }
            }
            items(shown, key = { it.id }) { chat ->
                var menu by remember { mutableStateOf(false) }
                val isCurrent = chat.id == current
                val shape = RoundedCornerShape(Metrics.cornerSm)
                Box {
                    Column(
                        Modifier
                            .fillMaxWidth()
                            .clip(shape)
                            .then(
                                if (isCurrent) {
                                    Modifier.background(Palette.cardFlat).border(1.dp, Palette.hairline, shape)
                                } else {
                                    Modifier
                                },
                            )
                            .combinedClickable(
                                onClick = {
                                    vm.openConversation(chat.id)
                                    onPicked()
                                },
                                onLongClick = { menu = true },
                            )
                            .padding(horizontal = Metrics.space12, vertical = Metrics.space10),
                    ) {
                        Text(titleOf(chat), style = NoopType.body.copy(fontWeight = FontWeight.SemiBold),
                            color = Palette.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(
                            // A chat whose reply is still on its way (the wearer moved away) says so.
                            if (chat.id == replyingChat) stringResource(R.string.coach_chats_replying)
                            else DateUtils.getRelativeTimeSpanString(chat.updatedAt * 1000).toString(),
                            style = NoopType.caption,
                            color = Palette.textSecondary,
                        )
                    }
                    DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                        DropdownMenuItem(
                            text = { Text(stringResource(R.string.coach_chats_delete), color = Palette.statusCritical) },
                            onClick = {
                                menu = false
                                vm.deleteConversation(chat.id)
                            },
                        )
                    }
                }
            }
        }

        Row(
            Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(Metrics.cornerSm))
                .clickable(onClick = onOpenSettings)
                .padding(horizontal = Metrics.space8, vertical = Metrics.space14),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(Icons.Filled.Settings, contentDescription = null, tint = Palette.textPrimary,
                modifier = Modifier.size(22.dp))
            Spacer(Modifier.width(Metrics.space12))
            Text(stringResource(R.string.coach_chats_settings), style = NoopType.headline.copy(fontWeight = FontWeight.SemiBold),
                color = Palette.textPrimary, modifier = Modifier.weight(1f))
            Icon(Icons.Filled.ChevronRight, contentDescription = null, tint = Palette.textTertiary)
        }
    }
}
