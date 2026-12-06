package com.noop.ui

import com.noop.R
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.AnimationVector1D
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.runtime.key
import android.view.HapticFeedbackConstants
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.material.icons.filled.AddCircle
import androidx.compose.material.icons.filled.DragHandle
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.filled.RemoveCircle
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.zIndex
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalView
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.ChevronLeft
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.noop.data.JournalEntry
import kotlinx.coroutines.launch
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle
import java.time.temporal.ChronoUnit
import java.time.temporal.WeekFields
import java.util.Locale

/**
 * The Journal page: one day's journal at a time, laid out like a daily checklist. A week strip on top
 * marks the days that have entries and picks the day; under it, every journal item is a card with a
 * three-way answer (No · unanswered · Yes) or, for a number, its value and an arrow to set it; "Copy
 * entries from yesterday" fills the day's unanswered yes/no items from the day before.
 *
 * Reads and writes exactly what [JournalLogCard] does (the same v2 catalog, the same "noop-journal"
 * device id, the same wake-day attribution and the same Tomorrow-to-6-days-ago window), so the two are
 * two views of one journal. Editing happens in place: Edit turns the same cards into an editable list
 * where an item can be dragged to reorder or into another group, renamed, retyped, hidden or deleted,
 * and new items added. Twin of the Swift `JournalView`.
 */
@Composable
fun JournalScreen(vm: AppViewModel, onOpenInsights: (() -> Unit)? = null) {
    val ctx = LocalContext.current
    val scope = rememberCoroutineScope()

    var dayOffset by remember { mutableStateOf(0L) }
    // A deep link from the Today journal widget lands on the day it was tapped for, then clears.
    val pendingJournalDay by vm.pendingJournalDayOffset.collectAsStateWithLifecycle()
    LaunchedEffect(pendingJournalDay) {
        pendingJournalDay?.let {
            dayOffset = it.coerceIn(-1L, JOURNAL_BACKFILL_DAYS.toLong())
            vm.requestJournalDay(null)
        }
    }

    var seq by remember { mutableStateOf(0) }
    var answers by remember { mutableStateOf<Map<String, Boolean>>(emptyMap()) }
    var numeric by remember { mutableStateOf<Map<String, Double>>(emptyMap()) }
    var loggedDays by remember { mutableStateOf<Set<String>>(emptySet()) }
    var importedQuestions by remember { mutableStateOf<List<String>>(emptyList()) }
    var catalogItems by remember { mutableStateOf(loadJournalCatalogItems(ctx)) }
    var editing by remember { mutableStateOf(false) }
    var numericItem by remember { mutableStateOf<JournalCatalogItem?>(null) }
    var renaming by remember { mutableStateOf<JournalCatalogItem?>(null) }
    var addingTo by remember { mutableStateOf<JournalGroup?>(null) }

    val today = LocalDate.now()
    val selectedDate = today.minusDays(dayOffset)
    val weekDays = remember(selectedDate) { journalWeekDays(selectedDate) }

    LaunchedEffect(seq, dayOffset) {
        val native = vm.repo.journal(JOURNAL_DEVICE_ID, "0000-01-01", "9999-12-31")
        val key = journalDayKey(dayOffset)
        answers = native.filter { it.day == key }.associate { it.question to it.answeredYes }
        numeric = native.filter { it.day == key && it.numericValue != null }
            .associate { it.question to it.numericValue!! }
        val weekKeys = weekDays.map { it.toString() }.toSet()
        loggedDays = native.map { it.day }.filter { it in weekKeys }.toSet()
        if (importedQuestions.isEmpty()) {
            importedQuestions = vm.repo.journal("my-whoop", "0000-01-01", "9999-12-31")
                .map { it.question }.distinct()
        }
    }

    val items = resolveJournalItems(importedQuestions, catalogItems, includeHidden = false)

    fun saveAnswer(question: String, value: Boolean?) {
        scope.launch {
            val key = journalDayKey(dayOffset)
            if (value == null) {
                vm.repo.deleteJournalEntry(JOURNAL_DEVICE_ID, key, question)
            } else {
                vm.repo.upsertJournal(listOf(JournalEntry(JOURNAL_DEVICE_ID, key, question, value)))
            }
            seq++
        }
    }

    fun saveNumeric(question: String, value: Double?) {
        scope.launch {
            val key = journalDayKey(dayOffset)
            if (value == null) {
                vm.repo.deleteJournalEntry(JOURNAL_DEVICE_ID, key, question)
            } else {
                // A numeric log writes answeredYes=true AND the value (#322), so the effects engine still
                // counts the day as logged.
                vm.repo.upsertJournal(listOf(JournalEntry(JOURNAL_DEVICE_ID, key, question,
                    answeredYes = true, numericValue = value)))
            }
            seq++
        }
    }

    fun applyCatalog(next: List<JournalCatalogItem>) {
        saveJournalCatalogItems(ctx, next)
        catalogItems = next
    }

    val monthTitle = selectedDate.format(DateTimeFormatter.ofPattern("MMM yyyy", Locale.getDefault()))

    val headerButtons: @Composable () -> Unit = {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            if (onOpenInsights != null && !editing) JournalInsightsLink(onOpenInsights)
            JournalEditToggle(editing) { editing = !editing }
        }
    }

    ScreenScaffold(
        title = uiString(R.string.nav_journal),
        subtitle = monthTitle,
        trailing = headerButtons,
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(Metrics.screenRowSpacing)) {
            if (editing) {
                JournalEditList(
                    all = resolveJournalItems(importedQuestions, catalogItems, includeHidden = true),
                    onMove = { q, group, before ->
                        applyCatalog(moveJournalItem(catalogItems, importedQuestions, q, group, before))
                    },
                    onRemove = { q -> applyCatalog(removeJournalItem(catalogItems, q)) },
                    onRestore = { q -> applyCatalog(restoreJournalItem(catalogItems, q)) },
                    onSetKind = { q, kind -> applyCatalog(setJournalItemKind(catalogItems, q, kind)) },
                    onRename = { renaming = it },
                    onAdd = { addingTo = it },
                )
            } else {
                JournalWeekStrip(
                    days = weekDays,
                    today = today,
                    selectedOffset = dayOffset,
                    loggedDays = loggedDays,
                    onSelect = { dayOffset = it },
                )
                JournalEntriesHeader(dayOffset, selectedDate)
                JournalGroup.displayOrder.forEach { group ->
                    val groupItems = items.filter { it.group == group }
                        .sortedWith(compareBy({ it.sortIndex }, { it.display }))
                    if (groupItems.isNotEmpty()) {
                        Column(verticalArrangement = Arrangement.spacedBy(Metrics.gap)) {
                            Text(group.title, style = NoopType.subhead.copy(fontWeight = FontWeight.SemiBold),
                                color = Palette.textSecondary)
                            groupItems.forEach { item ->
                                JournalEntryRow(
                                    item = item,
                                    answer = answers[item.canonical],
                                    value = numeric[item.canonical],
                                    onAnswer = { saveAnswer(item.canonical, it) },
                                    onOpenNumeric = { numericItem = item },
                                )
                            }
                        }
                    }
                }
                JournalCopyFromYesterday {
                    scope.launch {
                        // Fill the day's unanswered yes/no items with the previous day's answers. Items
                        // already answered are left alone, and numbers are not copied.
                        val previousKey = journalDayKey(dayOffset + 1)
                        val key = journalDayKey(dayOffset)
                        val yesNo = items.filter { !it.kind.isNumeric }.map { it.canonical }.toSet()
                        val previous = vm.repo.journal(JOURNAL_DEVICE_ID, previousKey, previousKey)
                            .filter { it.numericValue == null && it.question in yesNo && answers[it.question] == null }
                        if (previous.isNotEmpty()) {
                            vm.repo.upsertJournal(previous.map { JournalEntry(JOURNAL_DEVICE_ID, key, it.question, it.answeredYes) })
                        }
                        seq++
                    }
                }
            }
        }
    }

    renaming?.let { item ->
        val label = journalItemLabel(item)
        JournalNameDialog(
            title = uiString(R.string.journal_rename_item),
            initial = label,
            confirm = uiString(R.string.journal_save),
            onDismiss = { renaming = null },
            onConfirm = { name ->
                if (name != label) applyCatalog(renameJournalItem(catalogItems, item.canonical, name))
                renaming = null
            },
        )
    }

    addingTo?.let { group ->
        JournalNameDialog(
            title = uiString(R.string.journal_add_item),
            initial = "",
            confirm = uiString(R.string.journal_add),
            onDismiss = { addingTo = null },
            onConfirm = { name ->
                if (name.isNotBlank()) applyCatalog(addCustomJournalItem(catalogItems, name, group = group))
                addingTo = null
            },
        )
    }

    numericItem?.let { item ->
        JournalNumericDialog(
            label = journalItemLabel(item),
            unit = item.kind.unitLabel,
            current = numeric[item.canonical],
            onDismiss = { numericItem = null },
            onSave = { v -> saveNumeric(item.canonical, v); numericItem = null },
        )
    }
}

/** The seven days of [selected]'s week, starting on the locale's first weekday. */
internal fun journalWeekDays(selected: LocalDate, locale: Locale = Locale.getDefault()): List<LocalDate> {
    val first: DayOfWeek = WeekFields.of(locale).firstDayOfWeek
    val back = (selected.dayOfWeek.value - first.value + 7) % 7
    val start = selected.minusDays(back.toLong())
    return (0L until 7L).map { start.plusDays(it) }
}

@Composable
private fun JournalInsightsLink(onOpen: () -> Unit) {
    Row(
        modifier = Modifier
            .clip(RoundedCornerShape(50))
            .background(Palette.pillFill)
            .clickable(onClick = onOpen)
            .padding(horizontal = 14.dp)
            .heightIn(min = 40.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Icon(Icons.Filled.AutoAwesome, contentDescription = null, tint = Palette.textPrimary,
            modifier = Modifier.size(16.dp))
        Text(uiString(R.string.nav_insights), style = NoopType.subhead.copy(fontWeight = FontWeight.SemiBold), color = Palette.textPrimary)
    }
}

@Composable
private fun JournalWeekStrip(
    days: List<LocalDate>,
    today: LocalDate,
    selectedOffset: Long,
    loggedDays: Set<String>,
    onSelect: (Long) -> Unit,
) {
    fun offsetOf(d: LocalDate) = ChronoUnit.DAYS.between(d, today)
    fun allowed(off: Long) = off in -1L..JOURNAL_BACKFILL_DAYS.toLong()

    Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        val prevOff = offsetOf(days.first().minusDays(1))
        val nextOff = offsetOf(days.last().plusDays(1))
        JournalWeekArrow(Icons.Filled.ChevronLeft, uiString(R.string.journal_previous_week), enabled = allowed(prevOff)) { onSelect(prevOff) }
        days.forEach { day ->
            val off = offsetOf(day)
            val ok = allowed(off)
            val selected = off == selectedOffset
            val logged = day.toString() in loggedDays
            Column(
                modifier = Modifier
                    .weight(1f)
                    .clip(RoundedCornerShape(16.dp))
                    .background(if (selected) Palette.surfaceInset else Color.Transparent)
                    .clickable(enabled = ok) { onSelect(off) }
                    .semantics { this.selected = selected }
                    .padding(vertical = 8.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                val alpha = if (ok) 1f else 0.4f
                Text(day.dayOfWeek.getDisplayName(TextStyle.SHORT, Locale.getDefault()),
                    style = NoopType.caption, color = Palette.textTertiary.copy(alpha = Palette.textTertiary.alpha * alpha))
                Text(day.dayOfMonth.toString(),
                    style = NoopType.subhead.copy(fontWeight = FontWeight.SemiBold),
                    color = (if (selected) Palette.accent else Palette.textPrimary).let { it.copy(alpha = it.alpha * alpha) })
                Box(
                    modifier = Modifier
                        .size(26.dp)
                        .clip(CircleShape)
                        .background(if (logged) Palette.accent else Color.Transparent)
                        .border(1.5.dp, if (logged) Palette.accent else Palette.hairline, CircleShape),
                    contentAlignment = Alignment.Center,
                ) {
                    if (logged) {
                        Icon(Icons.Filled.Check, contentDescription = null, tint = Palette.surfaceBase,
                            modifier = Modifier.size(14.dp))
                    }
                }
            }
        }
        JournalWeekArrow(Icons.Filled.ChevronRight, uiString(R.string.journal_next_week), enabled = allowed(nextOff)) { onSelect(nextOff) }
    }
}

@Composable
private fun JournalWeekArrow(icon: ImageVector, label: String, enabled: Boolean, onClick: () -> Unit) {
    Box(
        modifier = Modifier
            .width(22.dp)
            .heightIn(min = 64.dp)
            .clickable(enabled = enabled, onClick = onClick)
            .semantics { contentDescription = label },
        contentAlignment = Alignment.Center,
    ) {
        Icon(icon, contentDescription = null,
            tint = if (enabled) Palette.textSecondary else Palette.textTertiary.copy(alpha = 0.3f),
            modifier = Modifier.size(18.dp))
    }
}

@Composable
private fun JournalEntriesHeader(dayOffset: Long, date: LocalDate) {
    val title = when (dayOffset) {
        -1L -> uiString(R.string.journal_entries_tomorrow)
        0L -> uiString(R.string.journal_entries_today)
        1L -> uiString(R.string.journal_entries_yesterday)
        else -> uiString(R.string.journal_entries_for,
            date.format(DateTimeFormatter.ofPattern("EEEE, MMM d", Locale.getDefault())))
    }
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(title, style = NoopType.headline, color = Palette.textPrimary)
        Text(
            uiString(R.string.journal_entries_note),
            style = NoopType.subhead,
            color = Palette.textSecondary,
        )
    }
}

@Composable
private fun JournalEntryRow(
    item: JournalCatalogItem,
    answer: Boolean?,
    value: Double?,
    onAnswer: (Boolean?) -> Unit,
    onOpenNumeric: () -> Unit,
) {
    val shape = RoundedCornerShape(18.dp)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 64.dp)
            .clip(shape)
            .background(Palette.cardFlat)
            .border(1.dp, Palette.hairline, shape)
            .padding(horizontal = 16.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(journalItemEmoji(item), fontSize = 22.sp, modifier = Modifier.width(30.dp), textAlign = TextAlign.Center)
        Text(
            journalItemLabel(item),
            style = NoopType.body.copy(fontSize = 17.sp, fontWeight = FontWeight.SemiBold),
            color = Palette.textPrimary,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        if (item.kind.isNumeric) {
            val unit = item.kind.unitLabel.orEmpty()
            val valueText = value?.let { journalFormatNumber(it) } ?: "–"
            Row(
                modifier = Modifier
                    .clickable(onClick = onOpenNumeric)
                    .semantics { contentDescription = listOf(journalItemLabel(item), valueText, unit).filter { it.isNotEmpty() }.joinToString(" ") },
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text(if (unit.isEmpty()) valueText else uiString(R.string.journal_value_with_unit, valueText, unit), style = NoopType.body,
                    color = if (value == null) Palette.textTertiary else Palette.textPrimary)
                Box(
                    modifier = Modifier
                        .size(width = 44.dp, height = 40.dp)
                        .border(1.dp, Palette.hairline, RoundedCornerShape(12.dp)),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(Icons.AutoMirrored.Filled.ArrowForward, contentDescription = null,
                        tint = Palette.textSecondary, modifier = Modifier.size(18.dp))
                }
            }
        } else {
            JournalTriState(answer, onAnswer)
        }
    }
}

/** No · unanswered · Yes, as one segmented control. Tapping a segment sets that answer; the middle one clears it. */
@Composable
private fun JournalTriState(value: Boolean?, onChange: (Boolean?) -> Unit) {
    Row(
        modifier = Modifier
            .clip(RoundedCornerShape(14.dp))
            .background(Palette.surfaceInset)
            .padding(2.dp),
    ) {
        JournalTriSegment(Icons.Filled.Close, uiString(R.string.journal_answer_no), value == false, Palette.statusCritical) { onChange(false) }
        JournalTriSegment(Icons.Filled.Remove, uiString(R.string.journal_answer_unanswered), value == null, Palette.textSecondary) { onChange(null) }
        JournalTriSegment(Icons.Filled.Check, uiString(R.string.journal_answer_yes), value == true, Palette.statusPositive) { onChange(true) }
    }
}

@Composable
private fun JournalTriSegment(icon: ImageVector, label: String, selected: Boolean, tint: Color, onClick: () -> Unit) {
    val shape = RoundedCornerShape(11.dp)
    Box(
        modifier = Modifier
            .size(width = 42.dp, height = 38.dp)
            .clip(shape)
            .then(if (selected) Modifier.background(Palette.cardFlat).border(1.dp, Palette.hairline, shape) else Modifier)
            .clickable(onClick = onClick)
            .semantics { contentDescription = label; this.selected = selected },
        contentAlignment = Alignment.Center,
    ) {
        Icon(icon, contentDescription = null, tint = if (selected) tint else Palette.textTertiary,
            modifier = Modifier.size(18.dp))
    }
}

@Composable
private fun JournalCopyFromYesterday(onClick: () -> Unit) {
    val interaction = remember { MutableInteractionSource() }
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(28.dp))
            .background(Palette.pillFill)
            .clickable(interactionSource = interaction, indication = null, onClick = onClick)
            .liquidPress(interaction)
            .padding(vertical = 16.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Text(uiString(R.string.journal_copy_yesterday),
            style = NoopType.body.copy(fontSize = 17.sp, fontWeight = FontWeight.SemiBold),
            color = Palette.textPrimary)
        Text(uiString(R.string.journal_copy_yesterday_note), style = NoopType.footnote, color = Palette.textTertiary)
    }
}

@Composable
private fun JournalEditToggle(editing: Boolean, onClick: () -> Unit) {
    Box(
        modifier = Modifier
            .clip(RoundedCornerShape(50))
            .background(Palette.pillFill)
            .clickable(onClick = onClick)
            .padding(horizontal = 16.dp)
            .heightIn(min = 40.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            uiString(if (editing) R.string.journal_done else R.string.journal_edit),
            style = NoopType.subhead.copy(fontWeight = FontWeight.SemiBold),
            color = if (editing) Palette.accent else Palette.textPrimary,
        )
    }
}

/** One line of the Journal edit list: a group header, or an item by its canonical key. */
private sealed class JournalEditEntry(val id: String) {
    class Header(val group: JournalGroup) : JournalEditEntry("group:" + group.name)
    class Item(val canonical: String) : JournalEditEntry("item:" + canonical)
}

/**
 * The Journal list in edit mode: each group's header (with a + to add an item), then its items as the
 * same cards with a remove button, a menu (rename, group, type) and a drag handle. Dragging a handle
 * moves the row with the finger while the others slide out of its way; passing a group header moves the
 * item into that group. Every group shows, empty ones included. Hidden built-in items are listed last
 * with a way back. Twin of the Swift `JournalView.editList`.
 */
@Composable
private fun JournalEditList(
    all: List<JournalCatalogItem>,
    onMove: (canonical: String, group: JournalGroup, before: String?) -> Unit,
    onRemove: (String) -> Unit,
    onRestore: (String) -> Unit,
    onSetKind: (String, JournalKind) -> Unit,
    onRename: (JournalCatalogItem) -> Unit,
    onAdd: (JournalGroup) -> Unit,
) {
    val view = LocalView.current
    val scope = rememberCoroutineScope()
    val density = androidx.compose.ui.platform.LocalDensity.current
    val spacingPx = with(density) { Metrics.gap.toPx() }
    val latestMove by rememberUpdatedState(onMove)

    val visible = all.filter { !it.hidden }
    val byKey = visible.associateBy { it.canonical }
    val base: List<JournalEditEntry> = JournalGroup.displayOrder.flatMap { group ->
        listOf<JournalEditEntry>(JournalEditEntry.Header(group)) +
            visible.filter { it.group == group }
                .sortedWith(compareBy({ it.sortIndex }, { it.display }))
                .map { JournalEditEntry.Item(it.canonical) }
    }
    val latestBase by rememberUpdatedState(base)

    val heights = remember { mutableStateMapOf<String, Int>() }
    // Settle offsets for rows that just slid past the dragged one: each starts where the row was and
    // animates to its new slot, so the list visibly rearranges.
    val nudges = remember { mutableStateMapOf<String, Animatable<Float, AnimationVector1D>>() }
    var draft by remember { mutableStateOf<List<JournalEditEntry>?>(null) }
    var dragging by remember { mutableStateOf<String?>(null) }
    var dragDelta by remember { mutableStateOf(0f) }
    var dragShift by remember { mutableStateOf(0f) }

    fun nudge(id: String, from: Float) {
        val anim = nudges.getOrPut(id) { Animatable(0f) }
        scope.launch {
            anim.snapTo(from)
            anim.animateTo(0f, spring(dampingRatio = 0.86f, stiffness = Spring.StiffnessMediumLow))
        }
    }

    fun reorder() {
        val list = draft?.toMutableList() ?: return
        val id = dragging ?: return
        var idx = list.indexOfFirst { it.id == id }
        if (idx < 0) return
        var moved = false
        while (true) {
            val offset = dragDelta - dragShift
            if (offset > 0 && idx + 1 < list.size) {
                val step = (heights[list[idx + 1].id] ?: 0) + spacingPx
                if (step <= 0f || offset <= step / 2) break
                val passed = list[idx + 1].id
                list[idx] = list[idx + 1].also { list[idx + 1] = list[idx] }
                idx += 1
                dragShift += step
                nudge(passed, step)
                moved = true
            } else if (offset < 0 && idx - 1 >= 1) {   // never above the first group's header
                val step = (heights[list[idx - 1].id] ?: 0) + spacingPx
                if (step <= 0f || -offset <= step / 2) break
                val passed = list[idx - 1].id
                list[idx] = list[idx - 1].also { list[idx - 1] = list[idx] }
                idx -= 1
                dragShift -= step
                nudge(passed, -step)
                moved = true
            } else {
                break
            }
        }
        if (moved) {
            draft = list
            view.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
        }
    }

    fun finish() {
        val list = draft
        val canonical = dragging?.removePrefix("item:")
        if (list != null && canonical != null) {
            val idx = list.indexOfFirst { it.id == dragging }
            val group = list.take(idx).filterIsInstance<JournalEditEntry.Header>().lastOrNull()?.group
            val before = (list.getOrNull(idx + 1) as? JournalEditEntry.Item)?.canonical
            if (group != null) latestMove(canonical, group, before)
        }
        val settle = dragDelta - dragShift
        dragging?.let { nudge(it, settle) }
        draft = null
        dragging = null
        dragDelta = 0f
        dragShift = 0f
    }

    Column(verticalArrangement = Arrangement.spacedBy(Metrics.screenRowSpacing)) {
        Text(uiString(R.string.journal_edit_hint), style = NoopType.subhead, color = Palette.textSecondary)
        Column(verticalArrangement = Arrangement.spacedBy(Metrics.gap)) {
            (draft ?: base).forEach { entry ->
                key(entry.id) {
                    val isDragged = entry.id == dragging
                    val measure = Modifier
                        .onGloballyPositioned { heights[entry.id] = it.size.height }
                        .zIndex(if (isDragged) 1f else 0f)
                        .graphicsLayer {
                            translationY = if (isDragged) dragDelta - dragShift else nudges[entry.id]?.value ?: 0f
                            shadowElevation = if (isDragged) 16f else 0f
                            scaleX = if (isDragged) 1.03f else 1f
                            scaleY = if (isDragged) 1.03f else 1f
                        }
                    when (entry) {
                        is JournalEditEntry.Header -> JournalEditHeader(entry.group, measure) { onAdd(entry.group) }
                        is JournalEditEntry.Item -> byKey[entry.canonical]?.let { item ->
                            JournalEditRow(
                                item = item,
                                highlighted = false,
                                modifier = measure,
                                handleModifier = Modifier.pointerInput(item.canonical) {
                                    detectDragGestures(
                                        onDragStart = {
                                            dragging = entry.id
                                            draft = latestBase
                                            dragDelta = 0f
                                            dragShift = 0f
                                            view.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                                        },
                                        onDrag = { change, amount ->
                                            change.consume()
                                            dragDelta += amount.y
                                            reorder()
                                        },
                                        onDragEnd = { finish() },
                                        onDragCancel = { finish() },
                                    )
                                },
                                onRemove = { onRemove(item.canonical) },
                                onRename = { onRename(item) },
                                onSetKind = { onSetKind(item.canonical, it) },
                                onMoveToGroup = { g -> onMove(item.canonical, g, null) },
                            )
                        }
                    }
                }
            }
        }
        val hidden = all.filter { it.hidden }
        if (hidden.isNotEmpty()) {
            Column(verticalArrangement = Arrangement.spacedBy(Metrics.gap)) {
                Text(uiString(R.string.journal_hidden), style = NoopType.subhead.copy(fontWeight = FontWeight.SemiBold),
                    color = Palette.textSecondary)
                hidden.forEach { item ->
                    JournalRowCard {
                        JournalCircleButton(Icons.Filled.AddCircle, uiString(R.string.journal_restore), Palette.statusPositive) {
                            onRestore(item.canonical)
                        }
                        Text(journalItemEmoji(item), fontSize = 22.sp)
                        Text(
                            journalItemLabel(item),
                            style = NoopType.body.copy(fontSize = 17.sp, fontWeight = FontWeight.SemiBold),
                            color = Palette.textTertiary,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f),
                        )
                    }
                }
            }
        }
    }
}

/** A group's title in the edit list, with a + that adds an item to that group. */
@Composable
private fun JournalEditHeader(group: JournalGroup, modifier: Modifier, onAdd: () -> Unit) {
    Row(
        modifier = modifier.fillMaxWidth().padding(top = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(group.title, style = NoopType.subhead.copy(fontWeight = FontWeight.SemiBold),
            color = Palette.textSecondary, modifier = Modifier.weight(1f))
        Box(
            modifier = Modifier
                .size(width = 40.dp, height = 32.dp)
                .clickable(onClick = onAdd)
                .semantics { contentDescription = uiString(R.string.journal_add_item) },
            contentAlignment = Alignment.Center,
        ) {
            Icon(Icons.Filled.Add, contentDescription = null, tint = Palette.textSecondary, modifier = Modifier.size(18.dp))
        }
    }
}

/** The card every Journal row sits on, so the answer view and the edit view read as one list. */
@Composable
private fun JournalRowCard(
    modifier: Modifier = Modifier,
    highlighted: Boolean = false,
    content: @Composable androidx.compose.foundation.layout.RowScope.() -> Unit,
) {
    val shape = RoundedCornerShape(18.dp)
    Row(
        modifier = modifier
            .fillMaxWidth()
            .heightIn(min = 64.dp)
            .clip(shape)
            .background(Palette.cardFlat)
            .border(if (highlighted) 2.dp else 1.dp, if (highlighted) Palette.accent else Palette.hairline, shape)
            .padding(horizontal = 16.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        content = content,
    )
}

@Composable
private fun JournalCircleButton(icon: ImageVector, label: String, tint: Color, onClick: () -> Unit) {
    Box(
        modifier = Modifier
            .size(32.dp)
            .clip(CircleShape)
            .clickable(onClick = onClick)
            .semantics { contentDescription = label },
        contentAlignment = Alignment.Center,
    ) {
        Icon(icon, contentDescription = null, tint = tint, modifier = Modifier.size(24.dp))
    }
}

@Composable
private fun JournalEditRow(
    item: JournalCatalogItem,
    highlighted: Boolean,
    modifier: Modifier,
    handleModifier: Modifier,
    onRemove: () -> Unit,
    onRename: () -> Unit,
    onSetKind: (JournalKind) -> Unit,
    onMoveToGroup: (JournalGroup) -> Unit,
) {
    var menuOpen by remember { mutableStateOf(false) }
    var groupMenuOpen by remember { mutableStateOf(false) }
    JournalRowCard(modifier = modifier, highlighted = highlighted) {
        JournalCircleButton(
            Icons.Filled.RemoveCircle,
            uiString(if (item.custom) R.string.journal_delete else R.string.journal_hide),
            Palette.statusCritical,
            onRemove,
        )
        Row(
            modifier = Modifier.weight(1f).clickable(onClick = onRename),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text(journalItemEmoji(item), fontSize = 22.sp)
            Text(
                journalItemLabel(item),
                style = NoopType.body.copy(fontSize = 17.sp, fontWeight = FontWeight.SemiBold),
                color = Palette.textPrimary,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
        }
        Box {
            Box(
                modifier = Modifier
                    .size(width = 36.dp, height = 40.dp)
                    .clickable { menuOpen = true }
                    .semantics { contentDescription = uiString(R.string.journal_edit_items) },
                contentAlignment = Alignment.Center,
            ) {
                Icon(Icons.Filled.MoreHoriz, contentDescription = null, tint = Palette.textSecondary,
                    modifier = Modifier.size(20.dp))
            }
            DropdownMenu(expanded = menuOpen, onDismissRequest = { menuOpen = false }) {
                DropdownMenuItem(
                    text = { Text(uiString(R.string.l10n_journal_log_rename_94ac9a58)) },
                    onClick = { menuOpen = false; onRename() },
                )
                DropdownMenuItem(
                    text = { Text(uiString(R.string.l10n_journal_log_group_995a11e5)) },
                    onClick = { menuOpen = false; groupMenuOpen = true },
                )
                DropdownMenuItem(
                    text = {
                        Text(uiString(if (item.kind.isNumeric) R.string.journal_change_to_yes_no
                            else R.string.journal_change_to_number))
                    },
                    onClick = {
                        menuOpen = false
                        onSetKind(if (item.kind.isNumeric) JournalKind.Bool else JournalKind.Numeric(null))
                    },
                )
            }
            DropdownMenu(expanded = groupMenuOpen, onDismissRequest = { groupMenuOpen = false }) {
                JournalGroup.displayOrder.forEach { g ->
                    DropdownMenuItem(
                        text = { Text(g.title) },
                        enabled = g != item.group,
                        onClick = { groupMenuOpen = false; onMoveToGroup(g) },
                    )
                }
            }
        }
        Box(
            modifier = handleModifier.size(width = 28.dp, height = 40.dp),
            contentAlignment = Alignment.Center,
        ) {
            Icon(Icons.Filled.DragHandle, contentDescription = null, tint = Palette.textTertiary,
                modifier = Modifier.size(22.dp))
        }
    }
}

/** A one-field name dialog, used to rename an item and to add one. */
@Composable
private fun JournalNameDialog(
    title: String,
    initial: String,
    confirm: String,
    onDismiss: () -> Unit,
    onConfirm: (String) -> Unit,
) {
    var text by remember { mutableStateOf(initial) }
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = Palette.cardFlat,
        title = { Text(title, style = NoopType.headline, color = Palette.textPrimary) },
        text = {
            OutlinedTextField(
                value = text,
                onValueChange = { text = it },
                singleLine = true,
                textStyle = NoopType.body,
                colors = journalFieldColors(),
                shape = RoundedCornerShape(12.dp),
                modifier = Modifier.fillMaxWidth(),
            )
        },
        confirmButton = {
            Text(confirm, color = Palette.accent, style = NoopType.body.copy(fontWeight = FontWeight.SemiBold),
                modifier = Modifier.clickable { onConfirm(text.trim()) }.padding(8.dp))
        },
        dismissButton = {
            Text(uiString(R.string.journal_cancel), color = Palette.textSecondary, style = NoopType.body,
                modifier = Modifier.clickable(onClick = onDismiss).padding(8.dp))
        },
    )
}

/** Sets a numeric journal item for the day: a number field with − and + steps, Save and Clear. */
@Composable
private fun JournalNumericDialog(
    label: String,
    unit: String?,
    current: Double?,
    onDismiss: () -> Unit,
    onSave: (Double?) -> Unit,
) {
    var text by remember { mutableStateOf(current?.let { journalFormatNumber(it) } ?: "") }
    fun step(delta: Double) {
        val base = text.replace(',', '.').toDoubleOrNull() ?: 0.0
        text = journalFormatNumber((base + delta).coerceAtLeast(0.0))
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = Palette.cardFlat,
        title = { Text(label, style = NoopType.headline, color = Palette.textPrimary) },
        text = {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                JournalStepButton(Icons.Filled.Remove, uiString(R.string.journal_decrease)) { step(-1.0) }
                OutlinedTextField(
                    value = text,
                    onValueChange = { text = it },
                    placeholder = { Text("–", color = Palette.textTertiary) },
                    singleLine = true,
                    textStyle = NoopType.headline.copy(textAlign = TextAlign.Center),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    colors = journalFieldColors(),
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.weight(1f),
                )
                unit?.takeIf { it.isNotEmpty() }?.let {
                    Text(it, style = NoopType.body, color = Palette.textSecondary)
                }
                JournalStepButton(Icons.Filled.Add, uiString(R.string.journal_increase)) { step(1.0) }
            }
        },
        confirmButton = {
            Text(uiString(R.string.journal_save), color = Palette.accent, style = NoopType.body.copy(fontWeight = FontWeight.SemiBold),
                modifier = Modifier
                    .clickable {
                        text.replace(',', '.').toDoubleOrNull()?.let { onSave(it.coerceAtLeast(0.0)) } ?: onDismiss()
                    }
                    .padding(8.dp))
        },
        dismissButton = {
            Text(uiString(R.string.journal_clear), color = Palette.textSecondary, style = NoopType.body,
                modifier = Modifier.clickable { onSave(null) }.padding(8.dp))
        },
    )
}

@Composable
private fun JournalStepButton(icon: ImageVector, label: String, onClick: () -> Unit) {
    Box(
        modifier = Modifier
            .size(44.dp)
            .clickable(onClick = onClick)
            .semantics { contentDescription = label },
        contentAlignment = Alignment.Center,
    ) {
        Icon(icon, contentDescription = null, tint = Palette.textPrimary, modifier = Modifier.size(20.dp))
    }
}

// MARK: - Item presentation (display only; mirrors Swift JournalItemStyle)

/** Short labels for the starter questions (a rename wins over these). Display only, never stored. */
private val STARTER_JOURNAL_LABELS: Map<String, String> = mapOf(
    "Did you drink any alcohol?" to "Alcohol",
    "Did you have caffeine late in the day?" to "Late caffeine",
    "Did you view a screen in bed?" to "Device in bed",
    "Did you eat close to bedtime?" to "Late meal",
    "Did you feel stressed?" to "Felt stressed",
    "Did you use a sauna?" to "Sauna",
    "Did you share your bed?" to "Shared bed",
    "Did you feel sick or ill?" to "Felt sick or ill",
    "Did you take magnesium?" to "Magnesium",
    "Did you read before bed?" to "Read before bed",
)

internal fun journalItemLabel(item: JournalCatalogItem): String =
    item.displayName?.takeIf { it.isNotEmpty() } ?: STARTER_JOURNAL_LABELS[item.canonical] ?: item.canonical

private val JOURNAL_EMOJI_TABLE: List<Pair<List<String>, String>> = listOf(
    listOf("alcohol", "drink", "wine", "beer") to "🍷",
    listOf("caffeine", "coffee", "tea") to "☕️",
    listOf("screen", "device", "phone") to "📱",
    listOf("meal", "eat", "food", "dinner", "snack") to "🍽️",
    listOf("stress", "anxious", "anxiety") to "😣",
    listOf("sauna", "hot tub", "bath") to "🧖",
    listOf("share", "partner") to "🛏️",
    listOf("sick", "ill", "cold", "flu") to "🤒",
    listOf("magnesium", "supplement", "vitamin", "zinc", "melatonin", "creatine") to "💊",
    listOf("read", "book") to "📖",
    listOf("sugar", "sweet", "dessert") to "🍬",
    listOf("water", "hydrat") to "💧",
    listOf("mood", "happy") to "😊",
    listOf("nap") to "😴",
    listOf("sun", "daylight", "outside") to "☀️",
    listOf("meditat", "mindful", "breath") to "🧘",
    listOf("keto", "diet", "fast") to "🥑",
    listOf("carb", "bread") to "🥖",
    listOf("workout", "exercise", "run", "gym", "train", "walk") to "🏃",
    listOf("sex", "intima") to "❤️",
    listOf("travel", "flight", "jet") to "✈️",
)

/** An emoji picked from keywords in the item's wording; a pencil when nothing matches. */
internal fun journalItemEmoji(item: JournalCatalogItem): String {
    val text = (item.displayName ?: item.canonical).lowercase(Locale.ROOT)
    return JOURNAL_EMOJI_TABLE.firstOrNull { (keys, _) -> keys.any { text.contains(it) } }?.second ?: "📝"
}

internal fun journalFormatNumber(v: Double): String =
    if (v == Math.rint(v) && !v.isInfinite()) v.toLong().toString() else String.format(Locale.ROOT, "%.1f", v)
