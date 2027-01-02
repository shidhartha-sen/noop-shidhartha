package com.noop.ui

import android.annotation.SuppressLint
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ShowChart
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.FitnessCenter
import androidx.compose.material.icons.filled.Link
import androidx.compose.material.icons.filled.LinkOff
import androidx.compose.material.icons.filled.LocalFireDepartment
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.noop.R
import com.noop.analytics.ExerciseCatalog
import com.noop.analytics.ExerciseLook
import com.noop.data.LiftMuscle
import com.noop.lift.LiftFormat

// The pieces the lifting screens share: round buttons and pills, the exercise card with its set rows, number
// boxes, and the pop-up menu. Colours are `FitnessStyle`, type is the app's own. Apple twin: `LiftComponents.swift`.

/** The bundled exercise names, for pictures and equipment labels. */
internal val LocalExerciseCatalog = staticCompositionLocalOf<List<ExerciseCatalog.Entry>> { emptyList() }

internal object LiftMeasure {
    val cardRadius = 26.dp
    val cardPadding = 15.dp
    val rowHeight = 37.dp
    val boxRadius = 10.dp
    val pill = 53.dp
    val round = 44.dp
}

internal fun Modifier.lift(shape: androidx.compose.ui.graphics.Shape, height: Dp = 6.dp): Modifier =
    if (Palette.isLight) shadow(height, shape, ambientColor = Color(0x22203040), spotColor = Color(0x33203040)) else this

private val semibold = FontWeight.SemiBold

/** The grey line under a name, and the labels beside numbers. */
internal val liftDetail get() = NoopType.number(14f, FontWeight.Medium)

// MARK: - Buttons

private const val ICON_SHARE = 0.56f

/** A white circle with one icon: close, menu. */
@Composable
internal fun LiftRoundButton(
    icon: ImageVector, label: String, modifier: Modifier = Modifier, size: Dp = LiftMeasure.round,
    fill: Color = FitnessStyle.card, tint: Color = FitnessStyle.textPrimary, enabled: Boolean = true, onClick: () -> Unit,
) {
    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .size(size)
            .lift(CircleShape)
            .clip(CircleShape)
            .background(fill)
            .border(Metrics.divider, FitnessStyle.cardEdge, CircleShape)
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .semantics { contentDescription = label },
    ) {
        Icon(icon, null, tint = if (enabled) tint else tint.copy(alpha = 0.3f), modifier = Modifier.size(size * ICON_SHARE))
    }
}

/** The screens' wide buttons: black for the main one, white for the one beside it. */
@Composable
internal fun LiftPill(
    label: String, modifier: Modifier = Modifier, icon: ImageVector? = null, solid: Boolean = false,
    enabled: Boolean = true, fill: Color = if (solid) FitnessStyle.solid else FitnessStyle.card,
    tint: Color = if (solid) FitnessStyle.onSolid else FitnessStyle.textPrimary, onClick: () -> Unit,
) {
    val shape = RoundedCornerShape(LiftMeasure.pill / 2)
    Row(
        horizontalArrangement = Arrangement.spacedBy(Metrics.space8, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
        modifier = modifier
            .alpha(if (enabled) 1f else 0.4f)
            .height(LiftMeasure.pill)
            .lift(shape)
            .clip(shape)
            .background(fill)
            .then(if (solid) Modifier else Modifier.border(Metrics.divider, FitnessStyle.cardEdge, shape))
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .padding(horizontal = Metrics.space16),
    ) {
        icon?.let { Icon(it, null, tint = tint, modifier = Modifier.size(20.dp)) }
        Text(label, style = NoopType.body.copy(fontWeight = semibold), color = tint, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** The small square controls in an exercise card's corner. */
@Composable
internal fun LiftCorner(icon: ImageVector, label: String, on: Boolean = false, onClick: () -> Unit) {
    val shape = RoundedCornerShape(FitnessStyle.controlRadius)
    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .size(FitnessStyle.controlSize)
            .clip(shape)
            .background(if (on) FitnessStyle.solid else FitnessStyle.card)
            .then(if (on) Modifier else Modifier.border(Metrics.divider, FitnessStyle.border, shape))
            .clickable(role = Role.Button, onClick = onClick)
            .semantics { contentDescription = label },
    ) {
        Icon(icon, null, tint = if (on) FitnessStyle.onSolid else FitnessStyle.textPrimary, modifier = Modifier.size(18.dp))
    }
}

// MARK: - Menus

/** A pop-up menu on a rounded white card. Used beside the button that opens it. */
@Composable
internal fun LiftMenu(open: Boolean, onDismiss: () -> Unit, content: @Composable ColumnScope.() -> Unit) {
    MaterialTheme(
        colorScheme = MaterialTheme.colorScheme.copy(surface = FitnessStyle.card, surfaceContainer = FitnessStyle.card, surfaceTint = Color.Transparent),
        shapes = MaterialTheme.shapes.copy(extraSmall = RoundedCornerShape(LiftMeasure.cardRadius)),
    ) {
        DropdownMenu(
            expanded = open, onDismissRequest = onDismiss,
            modifier = Modifier.background(FitnessStyle.card).widthIn(min = 236.dp).padding(horizontal = Metrics.space8), content = content,
        )
    }
}

@Composable
internal fun LiftMenuRow(
    icon: ImageVector, label: String, detail: String? = null, tint: Color = FitnessStyle.textPrimary,
    enabled: Boolean = true, onClick: () -> Unit,
) {
    DropdownMenuItem(
        enabled = enabled,
        text = {
            Column {
                Text(label, style = NoopType.body, color = if (enabled) tint else FitnessStyle.textTertiary)
                detail?.let { Text(it, style = NoopType.footnote, color = FitnessStyle.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis) }
            }
        },
        leadingIcon = { Icon(icon, null, tint = if (enabled) tint else FitnessStyle.textTertiary) },
        onClick = onClick,
    )
}

// MARK: - Exercise picture and names

/** The picture a typed exercise name has, or 0. */
@SuppressLint("DiscouragedApi")
@Composable
private fun exerciseImage(name: String): Int {
    val context = LocalContext.current
    val catalog = LocalExerciseCatalog.current
    return remember(name, catalog) {
        ExerciseLook.entry(name, catalog)?.id?.takeIf { it in ExerciseLook.pictured }
            ?.let { context.resources.getIdentifier("exercise_" + it.replace('-', '_'), "drawable", context.packageName) } ?: 0
    }
}

/** The bordered tile beside an exercise name. A name without a picture gets a dumbbell. */
@Composable
internal fun LiftPicture(name: String, size: Dp = 40.dp, linked: Boolean = false) {
    val image = exerciseImage(name)
    val shape = RoundedCornerShape(FitnessStyle.controlRadius)
    Box {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier.size(size).clip(shape).background(if (Palette.isLight) FitnessStyle.card else Color(0xFFE9EAEE))
                .border(Metrics.divider, FitnessStyle.border, shape),
        ) {
            if (image != 0) {
                Image(painterResource(image), null, Modifier.size(size - 6.dp))
            } else {
                Icon(Icons.Filled.FitnessCenter, null, tint = FitnessStyle.textTertiary, modifier = Modifier.size(size * 0.5f))
            }
        }
        if (linked) {
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier.align(Alignment.BottomEnd).offset(5.dp, 5.dp).size(17.dp).clip(CircleShape).background(FitnessStyle.card),
            ) { Icon(Icons.Filled.Link, null, tint = FitnessStyle.superset, modifier = Modifier.size(14.dp)) }
        }
    }
}

/** "Machine", "Barbell": what the catalog says an exercise uses. Null for a name it does not know. */
@Composable
internal fun equipmentLabel(name: String): String? {
    val catalog = LocalExerciseCatalog.current
    val equipment = remember(name, catalog) { ExerciseLook.entry(name, catalog)?.equipment } ?: return null
    return equipmentName(equipment)
}

@Composable
internal fun equipmentName(token: String): String? = when (token) {
    "barbell" -> R.string.lift_equipment_barbell
    "dumbbell" -> R.string.lift_equipment_dumbbell
    "body only" -> R.string.lift_equipment_bodyweight
    "cable" -> R.string.lift_equipment_cable
    "machine" -> R.string.lift_equipment_machine
    "kettlebells" -> R.string.lift_equipment_kettlebell
    "bands" -> R.string.lift_equipment_bands
    "medicine ball" -> R.string.lift_equipment_medicine_ball
    "exercise ball" -> R.string.lift_equipment_exercise_ball
    "e-z curl bar" -> R.string.lift_equipment_ez_bar
    else -> null
}?.let { uiString(it) }

/** "Machine • 3 sets", or the sets alone for an exercise the catalog does not know. */
@Composable
internal fun exerciseLine(name: String, sets: Int): String =
    listOfNotNull(equipmentLabel(name), uiPlural(R.plurals.fitness_sets_count, sets, sets.toString())).joinToString(" • ")

@Composable
internal fun muscleName(muscle: LiftMuscle): String = uiString(
    when (muscle) {
        LiftMuscle.chest -> R.string.lift_muscle_chest
        LiftMuscle.frontDelts -> R.string.lift_muscle_front_delts
        LiftMuscle.sideDelts -> R.string.lift_muscle_side_delts
        LiftMuscle.rearDelts -> R.string.lift_muscle_rear_delts
        LiftMuscle.triceps -> R.string.lift_muscle_triceps
        LiftMuscle.lats -> R.string.lift_muscle_lats
        LiftMuscle.upperBack -> R.string.lift_muscle_upper_back
        LiftMuscle.traps -> R.string.lift_muscle_traps
        LiftMuscle.biceps -> R.string.lift_muscle_biceps
        LiftMuscle.forearms -> R.string.lift_muscle_forearms
        LiftMuscle.quads -> R.string.lift_muscle_quads
        LiftMuscle.hamstrings -> R.string.lift_muscle_hamstrings
        LiftMuscle.glutes -> R.string.lift_muscle_glutes
        LiftMuscle.adductors -> R.string.lift_muscle_adductors
        LiftMuscle.abductors -> R.string.lift_muscle_abductors
        LiftMuscle.calves -> R.string.lift_muscle_calves
        LiftMuscle.abs -> R.string.lift_muscle_abs
        LiftMuscle.obliques -> R.string.lift_muscle_obliques
        LiftMuscle.lowerBack -> R.string.lift_muscle_lower_back
        LiftMuscle.neck -> R.string.lift_muscle_neck
    },
)

// MARK: - The exercise card

/** An exercise's picture, name and line, with its controls at the right edge. */
@Composable
internal fun LiftCardHead(
    name: String, detail: String, linked: Boolean = false, large: Boolean = true, trailing: @Composable RowScope.() -> Unit = {},
) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Metrics.space8)) {
        LiftPicture(name, linked = linked)
        Column(Modifier.weight(1f).padding(start = Metrics.space4).semantics(mergeDescendants = true) {}) {
            Text(
                name, style = (if (large) NoopType.headline else NoopType.subhead).copy(fontWeight = semibold),
                color = FitnessStyle.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis,
            )
            Text(detail, style = if (large) liftDetail else NoopType.footnote.copy(fontWeight = FontWeight.Medium), color = FitnessStyle.textTertiary, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        trailing()
    }
}

/** The white card on its see-through back, which carries the two footer buttons. [glass] lets the page's colour through the card too. */
@Composable
internal fun LiftCard(
    linked: Boolean = false, radius: Dp = LiftMeasure.cardRadius, bottom: Dp = 16.dp, glass: Boolean = false, footer: (@Composable RowScope.() -> Unit)? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    val shape = RoundedCornerShape(radius)
    Column(
        Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(if (glass) FitnessStyle.glass.copy(alpha = FitnessStyle.glass.alpha * 0.5f) else FitnessStyle.cardBack)
            .border(Metrics.divider, if (linked) FitnessStyle.superset else FitnessStyle.cardEdge, shape),
    ) {
        Column(
            modifier = Modifier.fillMaxWidth().then(if (glass) Modifier else Modifier.lift(shape, 3.dp)).clip(shape).background(if (glass) FitnessStyle.glass else FitnessStyle.card).padding(horizontal = LiftMeasure.cardPadding).padding(top = Metrics.space16, bottom = bottom),
            content = content,
        )
        footer?.let {
            Row(Modifier.fillMaxWidth().height(52.dp), verticalAlignment = Alignment.CenterVertically, content = it)
        }
    }
}

@Composable
internal fun RowScope.LiftFooterButton(icon: ImageVector, label: String, enabled: Boolean = true, onClick: () -> Unit) {
    Row(
        horizontalArrangement = Arrangement.spacedBy(Metrics.space4, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier.weight(1f).height(52.dp).clickable(enabled = enabled, role = Role.Button, onClick = onClick),
    ) {
        val color = if (enabled) FitnessStyle.textSecondary else FitnessStyle.restDay
        Icon(icon, null, tint = color, modifier = Modifier.size(Metrics.iconSmall))
        Text(label, style = liftDetail, color = color, maxLines = 1)
    }
}

/** "Progression | + Add set", or "Unlink | + Add set" in a superset. */
@Composable
internal fun RowScope.LiftFooter(linked: Boolean, canAdd: Boolean, onProgression: () -> Unit, onUnlink: () -> Unit, onAdd: () -> Unit) {
    if (linked) {
        LiftFooterButton(Icons.Filled.LinkOff, uiString(R.string.lift_unlink), onClick = onUnlink)
    } else {
        LiftFooterButton(Icons.AutoMirrored.Filled.ShowChart, uiString(R.string.lift_progression), onClick = onProgression)
    }
    Box(Modifier.width(Metrics.divider).height(18.dp).background(FitnessStyle.divider))
    LiftFooterButton(Icons.Filled.Add, uiString(R.string.lift_add_set), enabled = canAdd, onClick = onAdd)
}

/** The round link between two cards, which joins them into a superset. Linked cards stand close, and part by their own footer. */
@Composable
internal fun LiftLink(linked: Boolean, onLink: () -> Unit) {
    if (linked) return Spacer(Modifier.height(Metrics.space12))
    Box(Modifier.fillMaxWidth().height(80.dp), contentAlignment = Alignment.Center) {
        Box(Modifier.fillMaxWidth(0.9f).height(Metrics.divider).background(fading(FitnessStyle.divider)))
        LiftRoundButton(Icons.Filled.Link, uiString(R.string.lift_link), Modifier.rotate(-45f), size = 40.dp, tint = FitnessStyle.textTertiary, onClick = onLink)
    }
}

private fun fading(color: Color): Brush = Brush.horizontalGradient(listOf(color.copy(alpha = 0f), color, color, color.copy(alpha = 0f)))

// MARK: - Set rows

internal enum class SetLook { NEXT, WAITING, DONE }

/** A set's number, or a flame for a warm-up. Tapping it changes which of the two it is. */
@Composable
internal fun LiftSetNumber(number: Int, warmup: Boolean, look: SetLook, size: Dp = LiftMeasure.rowHeight, filled: Boolean = false, onToggle: (() -> Unit)? = null) {
    val label = if (warmup) uiString(R.string.lift_warmup_set) else uiString(R.string.lift_set_number, number)
    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .size(size)
            .clip(CircleShape)
            .background(if (look == SetLook.DONE) FitnessStyle.doneFill else if (filled) FitnessStyle.inputFill else Color.Transparent)
            .then(
                if (look == SetLook.DONE || (filled && !warmup)) Modifier else Modifier.border(
                    if (look == SetLook.NEXT) Metrics.divider * 1.15f else Metrics.divider,
                    if (warmup) FitnessStyle.warmup else if (look == SetLook.NEXT) FitnessStyle.textPrimary else FitnessStyle.border, CircleShape,
                ),
            )
            .then(if (onToggle == null) Modifier else Modifier.clickable(role = Role.Button, onClickLabel = uiString(R.string.lift_toggle_warmup), onClick = onToggle))
            .semantics { contentDescription = label },
    ) {
        if (warmup) {
            Icon(Icons.Filled.LocalFireDepartment, null, tint = FitnessStyle.warmup, modifier = Modifier.size(size * 0.5f))
        } else {
            Text(
                number.toString(), style = NoopType.number(if (size < LiftMeasure.rowHeight) 15f else 16f, FontWeight.Medium),
                color = when (look) {
                    SetLook.DONE -> FitnessStyle.doneText
                    SetLook.NEXT -> FitnessStyle.textPrimary
                    SetLook.WAITING -> FitnessStyle.textSecondary
                },
            )
        }
    }
}

/**
 * A number that can be typed into in place. The whole text is selected on tap, so typing replaces it, and
 * [onChange] gets every keystroke, so nothing typed is lost when the screen closes. Blank gives the planned
 * number back.
 */
@Composable
internal fun LiftNumberBox(
    text: String, unit: String?, label: String, modifier: Modifier = Modifier, look: SetLook = SetLook.WAITING,
    decimal: Boolean = false, color: Color = if (look == SetLook.DONE) FitnessStyle.doneText else FitnessStyle.textPrimary,
    style: androidx.compose.ui.text.TextStyle = NoopType.number(16f), spread: Boolean = false, onChange: (String) -> Unit,
) {
    val focus = remember { FocusRequester() }
    val manager = LocalFocusManager.current
    var editing by remember { mutableStateOf<TextFieldValue?>(null) }
    Row(
        horizontalArrangement = if (spread) Arrangement.SpaceBetween else Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically,
        modifier = modifier
            .then(if (spread) Modifier.padding(horizontal = Metrics.space14) else Modifier)
            .clickable(remember { MutableInteractionSource() }, null, role = Role.Button) { focus.requestFocus() }
            .semantics { contentDescription = label },
    ) {
        // The unseen copy gives the field its width, so the number and its unit stay together in the middle.
        Box {
        Text(editing?.text ?: text, style = style, maxLines = 1, softWrap = false, modifier = Modifier.alpha(0f).padding(horizontal = 2.dp).widthIn(min = 10.dp).clearAndSetSemantics {})
        BasicTextField(
            value = editing ?: TextFieldValue(text),
            onValueChange = { next ->
                if (editing == null) return@BasicTextField
                val clean = next.text.filter { it.isDigit() || it == ':' || (decimal && (it == '.' || it == ',')) }.take(7)
                val changed = clean != editing?.text
                editing = next.copy(text = clean)
                if (changed) onChange(clean)
            },
            textStyle = style.copy(color = color, textAlign = TextAlign.Center),
            cursorBrush = SolidColor(FitnessStyle.superset),
            singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = if (decimal) KeyboardType.Decimal else KeyboardType.Number, imeAction = ImeAction.Done),
            keyboardActions = KeyboardActions(onDone = { manager.clearFocus() }),
            modifier = Modifier
                .matchParentSize()
                .focusRequester(focus)
                .onFocusChanged { editing = if (it.isFocused) TextFieldValue(text, TextRange(0, text.length)) else null },
        )
        }
        unit?.let {
            Text(" " + it, style = liftDetail, color = if (look == SetLook.DONE) FitnessStyle.doneText else FitnessStyle.textTertiary, maxLines = 1)
        }
    }
}

/** The outlined box a set's weight or reps sit in. */
@Composable
internal fun Modifier.setBox(look: SetLook, size: Dp = LiftMeasure.rowHeight): Modifier {
    val shape = RoundedCornerShape(LiftMeasure.boxRadius)
    return height(size).clip(shape).then(
        when (look) {
            SetLook.DONE -> Modifier.background(FitnessStyle.doneFill)
            SetLook.NEXT -> Modifier.border(Metrics.divider * 1.15f, FitnessStyle.textPrimary, shape)
            SetLook.WAITING -> Modifier.border(Metrics.divider, FitnessStyle.border, shape)
        },
    )
}

/** What a weight box does with typed text: kilograms, or null for blank. Twin of the iOS box. */
internal fun typedKilograms(text: String, units: UnitSystem): Double? =
    LiftFormat.number(text)?.takeIf { it >= 0 }?.let { LiftFormat.kilograms(it, units) }

internal fun weightText(kg: Double?, units: UnitSystem): String = kg?.let { LiftFormat.trim(LiftFormat.display(it, units)) } ?: "—"

// MARK: - Tables of numbers

/** One line of a read-only table: a template before it starts, a summary, or an earlier workout. */
internal data class LiftTableRow(val warmup: Boolean, val weightKg: Double?, val reps: Int?, val rest: String? = null)

@Composable
internal fun LiftHeadings(rest: Boolean, gap: Dp, numberWidth: Dp) {
    val units = UnitPrefs.system(LocalContext.current)
    Row(horizontalArrangement = Arrangement.spacedBy(gap), modifier = Modifier.fillMaxWidth()) {
        LiftHeading(uiString(R.string.lift_head_set), Modifier.width(numberWidth))
        LiftHeading(UnitFormatter.massUnit(units).uppercase(), Modifier.weight(1f))
        LiftHeading(uiString(R.string.lift_head_reps), Modifier.weight(1f))
        if (rest) LiftHeading(uiString(R.string.lift_head_rest), Modifier.weight(1f))
    }
}

@Composable
private fun LiftHeading(text: String, modifier: Modifier) {
    Text(text, style = NoopType.caption.copy(fontWeight = semibold), color = FitnessStyle.textTertiary, textAlign = TextAlign.Center, maxLines = 1, modifier = modifier)
}

/** Grey boxes under SET, KG, REPS and REST. */
@Composable
internal fun LiftTable(rows: List<LiftTableRow>, rest: Boolean) {
    val units = UnitPrefs.system(LocalContext.current)
    Column(verticalArrangement = Arrangement.spacedBy(Metrics.space8)) {
        LiftHeadings(rest, Metrics.space8, 30.dp)
        rows.forEachIndexed { i, row ->
            val number = rows.take(i + 1).count { !it.warmup }
            Row(horizontalArrangement = Arrangement.spacedBy(Metrics.space8), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.width(30.dp), contentAlignment = Alignment.Center) { LiftSetNumber(number, row.warmup, SetLook.WAITING, 30.dp, filled = true) }
                LiftCell(weightText(row.weightKg, units), null, Modifier.weight(1f))
                LiftCell(row.reps?.toString() ?: "—", uiString(R.string.lift_reps), Modifier.weight(1f))
                if (rest) LiftCell(row.rest ?: "—:—", null, Modifier.weight(1f))
            }
        }
    }
}

@Composable
private fun LiftCell(text: String, unit: String?, modifier: Modifier) {
    Row(
        horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically,
        modifier = modifier.height(33.dp).clip(RoundedCornerShape(LiftMeasure.boxRadius)).background(FitnessStyle.inputFill),
    ) {
        Text(text, style = NoopType.number(15f), color = FitnessStyle.textPrimary, maxLines = 1)
        unit?.let { Text(" " + it, style = liftDetail, color = FitnessStyle.textTertiary, maxLines = 1, overflow = TextOverflow.Ellipsis) }
    }
}

// MARK: - The sheet they all stand on

/** A tall sheet with round top corners, over the app. [glow] is the colour the page takes towards its foot. */
@Composable
internal fun LiftSheet(glow: Color = FitnessStyle.sheet, page: Color = FitnessStyle.sheet, content: @Composable BoxScope.() -> Unit) {
    val shape = RoundedCornerShape(topStart = 32.dp, topEnd = 32.dp)
    Box(
        modifier = Modifier
            .fillMaxSize()
            .clip(shape)
            .background(Brush.verticalGradient(0f to page, 0.45f to page, 1f to glow))
            // The app behind it is covered, so taps end here.
            .clickable(remember { MutableInteractionSource() }, null) {},
        content = content,
    )
}
