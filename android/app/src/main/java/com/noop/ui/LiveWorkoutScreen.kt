package com.noop.ui

import androidx.compose.foundation.clickable
import com.noop.R
import androidx.compose.ui.res.stringResource
import androidx.compose.foundation.Canvas
import androidx.compose.ui.res.painterResource
import androidx.compose.foundation.Image
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.draw.alpha
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.ui.draw.clip
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.HelpOutline
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.DeleteOutline
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.FitnessCenter
import androidx.compose.material.icons.filled.GraphicEq
import androidx.compose.material.icons.filled.Sensors
import androidx.compose.material.icons.filled.Verified
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.ui.graphics.vector.ImageVector
import com.noop.analytics.ExerciseLibrary
import com.noop.analytics.HrZones
import com.noop.ble.StandardHrSource
import kotlinx.coroutines.delay

/**
 * Live workout mode (#238) — the in-exercise screen: a big live heart rate, the current HR zone,
 * elapsed time, and live effort building, all from the SAME live feed and scorers the rest of the
 * app uses (no invented numbers). Shown full-screen while a manual workout is active, entered from
 * the Start-workout control. End stops the workout and dismisses.
 *
 * Live HR is the smoothed [AppViewModel.bpm]; the zone is derived from the user's HR-max via the
 * shared [HrZones] model; elapsed time ticks from the workout's start; effort is the running
 * [AppViewModel.ActiveWorkout.liveStrain] (StrainScorer over the captured window). Keeps the realtime
 * HR stream on while visible, ref-counted in the ViewModel so it hands off cleanly with Live/Health.
 */
@Composable
fun LiveWorkoutScreen(vm: AppViewModel, onClose: () -> Unit) {
    val context = LocalContext.current
    val profile = remember { ProfileStore.from(context.applicationContext) }
    // Effort display scale (#268) — routes the live Effort read-out so it matches every other surface.
    val effortScale = UnitPrefs.effortScale(context)
    val unitSystem = UnitPrefs.distanceSystem(context)
    val bpm by vm.bpm.collectAsStateWithLifecycle()
    val activeWorkout by vm.activeWorkout.collectAsStateWithLifecycle()
    // Additive: instantaneous speed/cadence/power from a connected standard fitness sensor (RSC/CSC/CPS),
    // read ALONGSIDE HR by the SourceCoordinator's isolated StandardHrSource. Empty (all-null) when no such
    // sensor is feeding, so the readout below hides entirely — a plain HR-only workout looks unchanged. HR
    // / zone / effort above are untouched.
    // Workout motion: while it records, the rep count becomes the hero and a status pill sits above the
    // bottom edge. Null when nothing is recording, which leaves the screen exactly as before.
    val motionSession by WorkoutMotionRecorder.sessionId.collectAsStateWithLifecycle()
    val sensor by remember(context) {
        (context.applicationContext as com.noop.NoopApplication).sourceCoordinator.sensorMetrics
    }.collectAsStateWithLifecycle()

    // Keep the live HR stream on for the duration of the workout screen (ref-counted with Live/Health).
    DisposableEffect(Unit) {
        vm.requestRealtimeHr()
        onDispose { vm.releaseRealtimeHr() }
    }

    // Keep the screen awake while recording (#703). Opt-in, default off; the toggle lives in Settings.
    // Read the same pref key the iOS @AppStorage uses ("workoutKeepScreenOn") and flag the view's window
    // only while this screen is up, clearing it on the way out so normal screen-timeout resumes. Mirrors
    // iOS calling ScreenIdle.keepAwake(true) on appear and false on disappear.
    val view = LocalView.current
    DisposableEffect(Unit) {
        val on = NoopPrefs.of(context).getBoolean("workoutKeepScreenOn", false)
        if (on) view.keepScreenOn = true
        onDispose { view.keepScreenOn = false }
    }

    val w = activeWorkout
    // If the workout ended elsewhere (e.g. process restart cleared it), close out.
    LaunchedEffect(w == null) { if (w == null) onClose() }
    if (w == null) return

    val zoneSet = remember(profile.hrMax, profile.hrZoneThresholds) { profile.hrZoneSet }
    val zone = bpm?.let { zoneSet.zoneNumber(it.toDouble()) } ?: 0

    // Guards the destructive End action behind a confirm (#517) — a stray tap on the full-width
    // button used to end the workout instantly with no way back.
    var showEndConfirm by remember { mutableStateOf(false) }
    var showDeleteConfirm by remember { mutableStateOf(false) }

    var nowMs by remember { mutableStateOf(System.currentTimeMillis()) }
    LaunchedEffect(w.startMs) {
        while (true) { nowMs = System.currentTimeMillis(); delay(1000) }
    }
    val elapsedS = ActiveWorkoutClock.activeElapsedSeconds(
        startMs = w.startMs, pausedAtMs = w.pausedAtMs,
        pausedDurationMs = w.pausedDurationMs, nowMs = nowMs,
    )

    // A scenic Effort-tinted backdrop behind the whole in-exercise screen — the live workout reads as
    // an Effort-world hero, not a flat panel.
    Box(modifier = Modifier.fillMaxSize().background(Palette.surfaceBase)) {
        ScenicHeroBackground(modifier = Modifier.matchParentSize(), domain = DomainTheme.Effort)
        // #845: the in-exercise content is fixed-height (HR hero + effort gauge + zone rail + stat row +
        // End button). On a tall, content-dense screen it ran PAST the available height: the old layout was a
        // plain fillMaxSize Column with a weighted Spacer pushing End down, so when content overflowed the
        // Spacer collapsed to nothing and the bottom Avg/Peak/Effort stat row got squeezed against the edge
        // with its values clipped. Make the column scrollable so the whole stack stays fully readable when it
        // doesn't fit, and add navigationBarsPadding so the bottom row/button clear the Android 15 gesture
        // inset. When everything DOES fit there's nothing to scroll, so it looks unchanged.
        // The page scrolls; the workout-motion status pill, when recording, stays pinned under it so what the
        // strap is picking up is always in view.
        Column(modifier = Modifier.fillMaxSize().navigationBarsPadding()) {
        Column(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(28.dp),
            verticalArrangement = Arrangement.spacedBy(20.dp),
        ) {
            // Header — sport name on the left, a recording-status capsule on the right (glanceable
            // hierarchy parity with the iOS live-workout redesign; the elapsed clock moved to its own
            // centered TIME hero below).
            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                Text(
                    w.sport.name, style = NoopType.title1, color = Palette.textPrimary,
                    maxLines = 1, overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    modifier = Modifier
                        .background(Palette.metricRose.copy(alpha = 0.12f), RoundedCornerShape(50))
                        .padding(horizontal = 10.dp, vertical = 5.dp),
                ) {
                    Box(Modifier.size(7.dp).clip(CircleShape).background(Palette.metricRose))
                    Overline(
                        if (w.pausedAtMs != null) uiString(R.string.workout_action_paused)
                        else uiString(R.string.workout_action_recording),
                        color = Palette.metricRose,
                    )
                }
            }

            // Re-arms the strap's raw stream after a reconnect while workout motion records. Draws nothing.
            WorkoutMotionResume(vm)
            if (motionSession != null) {
                // Workout motion: the page is the rep count of the set in progress and little else. Effort,
                // the zone rail and the stats grid step aside until the recording stops.
                WorkoutMotionHero()
            } else {
            // Centered TIME hero — the elapsed clock, promoted out of the header into the glanceable stack.
            Column(
                modifier = Modifier.fillMaxWidth(),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(2.dp),
            ) {
                Overline("Time", color = Palette.textSecondary)
                Text(
                    // elapsedClock, not a local %d:%02d — that one had no hour roll-over, so this hero
                    // read "90:00" for a 90-minute session while every card that opens this screen read
                    // "1:30:00". The iOS twin had the identical local formatter and is fixed alongside.
                    elapsedClock(elapsedS),
                    style = NoopType.number(56f), color = Palette.textPrimary,
                )
            }

            // Centered live-HR hero — tinted to the current zone; the zone label sits on the zone rail below.
            HeroHeartRate(bpm = bpm, zone = zone)

            // The accumulating Effort — same liveStrain source and 0–21 / 0–100 scale, rendered as a centered
            // free metric to sit alongside TIME and HEART RATE. Keeps the "of N" scale the iOS redesign dropped.
            EffortGauge(liveStrain = w.liveStrain, effortScale = effortScale)

            // Zone section — the zone label capsule on the header row, the five-segment rail, and the band.
            ZoneRail(zone = zone, zoneSet = zoneSet)

            // Live stats grid — avg / peak / effort, from the captured window.
            Row(horizontalArrangement = Arrangement.spacedBy(Metrics.gap), modifier = Modifier.fillMaxWidth()) {
                StatTile(modifier = Modifier.weight(1f), label = uiString(R.string.l10n_live_workout_screen_avg_cdc93143), value = if (w.avgHr > 0) "${w.avgHr}" else "—",
                    accent = if (w.avgHr > 0) Palette.metricRose else Palette.textPrimary)
                StatTile(modifier = Modifier.weight(1f), label = uiString(R.string.l10n_live_workout_screen_peak_c83dbbd3), value = if (w.peakHr > 0) "${w.peakHr}" else "—",
                    accent = if (w.peakHr > 0) Palette.metricRose else Palette.textPrimary)
                StatTile(modifier = Modifier.weight(1f), label = uiString(R.string.l10n_live_workout_screen_effort_8c974bc6), value = UnitFormatter.effortDisplay(w.liveStrain, effortScale),
                    accent = Palette.strainColor(w.liveStrain))
            }
            }

            // The sets finished so far and what each was, under the rep count, for a scroll down.
            WorkoutSetsList()

            // Live GPS distance + average pace for distance sports (#1195). The values are already computed
            // and published on every accepted fix (mirrored from GpsSession into ActiveWorkout) — this only
            // surfaces them live, where before they appeared solely in the post-workout detail. Hidden until
            // the first accepted fix, so a denied-permission session shows no empty tiles. Reuses the already
            // localized "Distance"/"Pace" labels. Mirrors the iOS DistancePaceRowIfPresent leaf.
            if (w.gpsEnabled && w.track.isNotEmpty()) {
                Row(horizontalArrangement = Arrangement.spacedBy(Metrics.gap), modifier = Modifier.fillMaxWidth()) {
                    StatTile(modifier = Modifier.weight(1f), label = uiString(R.string.l10n_live_screen_distance_42320809),
                        value = UnitFormatter.distanceFromMeters(w.distanceM, unitSystem), accent = Palette.effortColor)
                    StatTile(modifier = Modifier.weight(1f), label = uiString(R.string.l10n_live_screen_pace_7a9a6226),
                        value = UnitFormatter.paceFromSecPerKm(w.paceSecPerKm, unitSystem), accent = Palette.effortColor)
                }
            }

            // Additive sensor readout — only renders when a connected standard fitness sensor is feeding.
            SensorRow(sensor)

            // #845: a fixed gap before End instead of a weighted Spacer. A weight needs a bounded height to
            // share out, but the column is now scrollable (unbounded), so a weighted Spacer can't size and
            // the End button would no longer be separated from the stats. A constant gap keeps the spacing
            // and the button stays reachable by scrolling when the content overflows.
            Spacer(Modifier.height(12.dp))

            Row(horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.fillMaxWidth()) {
                Button(
                    onClick = { vm.toggleWorkoutPause() }, modifier = Modifier.weight(1f),
                    contentPadding = PaddingValues(vertical = 14.dp),
                ) { Text(if (w.pausedAtMs != null) uiString(R.string.workout_action_resume) else uiString(R.string.workout_action_pause), style = NoopType.headline) }
                Button(
                    onClick = { showDeleteConfirm = true }, modifier = Modifier.weight(1f),
                    contentPadding = PaddingValues(vertical = 14.dp),
                    colors = ButtonDefaults.buttonColors(containerColor = Palette.statusCritical),
                ) { Text(uiString(R.string.workout_action_delete), style = NoopType.headline) }
                Button(
                    onClick = { showEndConfirm = true }, modifier = Modifier.weight(1f),
                    contentPadding = PaddingValues(vertical = 14.dp),
                ) { Text(uiString(R.string.workout_action_end), style = NoopType.headline) }
            }
        }
        WorkoutStatusPill(modifier = Modifier.padding(horizontal = Metrics.space16, vertical = Metrics.space12))
        }
    }

    // Confirm before ending (#517): a stray tap on "End workout" used to stop the session and
    // discard the in-progress recording with no way back.
    if (showEndConfirm) {
        AlertDialog(
            onDismissRequest = { showEndConfirm = false },
            containerColor = Palette.surfaceOverlay,
            title = {
                Text(
                    uiString(R.string.l10n_live_workout_screen_end_this_workout_4869c76a),
                    style = NoopType.title2, color = Palette.textPrimary,
                )
            },
            text = {
                Text(
                    uiString(R.string.l10n_live_workout_screen_this_stops_recording_and_saves_what_3e17a23e),
                    style = NoopType.subhead, color = Palette.textSecondary,
                )
            },
            confirmButton = {
                TextButton(onClick = { showEndConfirm = false; vm.endWorkout(); onClose() }) {
                    Text(
                        uiString(R.string.l10n_live_workout_screen_end_workout_3e8d6238),
                        style = NoopType.body, color = Palette.statusCritical,
                    )
                }
            },
            dismissButton = {
                TextButton(onClick = { showEndConfirm = false }) {
                    Text(
                        uiString(R.string.l10n_live_workout_screen_cancel_77dfd213),
                        style = NoopType.body, color = Palette.textSecondary,
                    )
                }
            },
        )
    }

    if (showDeleteConfirm) {
        AlertDialog(
            onDismissRequest = { showDeleteConfirm = false },
            containerColor = Palette.surfaceOverlay,
            title = { Text(uiString(R.string.workout_delete_title), style = NoopType.title2, color = Palette.textPrimary) },
            text = { Text(uiString(R.string.workout_delete_message), style = NoopType.subhead, color = Palette.textSecondary) },
            confirmButton = {
                TextButton(onClick = { showDeleteConfirm = false; vm.discardWorkout(); onClose() }) {
                    Text(uiString(R.string.workout_action_delete), style = NoopType.body, color = Palette.statusCritical)
                }
            },
            dismissButton = {
                TextButton(onClick = { showDeleteConfirm = false }) {
                    Text(uiString(R.string.l10n_live_workout_screen_cancel_77dfd213), style = NoopType.body, color = Palette.textSecondary)
                }
            },
        )
    }
}

/**
 * Additive readout for a connected standard fitness sensor (a footpod / bike speed-cadence sensor / power
 * meter) feeding RSC/CSC/CPS ALONGSIDE heart rate. Only the fields the sensor actually sent render — each
 * tile is dropped when its value is absent, and the whole row is hidden when nothing is present, so a plain
 * HR-only workout looks exactly as before. Speed follows the exercise-distance preference; cadence stays
 * per-minute and power in watts. Reuses the same metric tile as the HR stats grid; tinted with the Effort
 * world so it reads as part of the hero. Nothing here touches HR / zone / effort.
 */
@Composable
private fun SensorRow(sensor: StandardHrSource.SensorMetrics) {
    val unitSystem = UnitPrefs.distanceSystem(LocalContext.current)
    val speed = UnitFormatter.speedFromKilometersPerHour(sensor.speedKmh, unitSystem)
    val cadence = StandardHrSource.formatCadence(sensor.cadence)
    val power = StandardHrSource.formatPowerWatts(sensor.powerWatts)
    if (speed == null && cadence == null && power == null) return
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Overline("Sensor")
        Row(horizontalArrangement = Arrangement.spacedBy(Metrics.gap), modifier = Modifier.fillMaxWidth()) {
            if (speed != null) {
                StatTile(modifier = Modifier.weight(1f), label = uiString(R.string.l10n_live_workout_screen_speed_2d2cb022), value = speed, accent = Palette.effortColor)
            }
            if (cadence != null) {
                StatTile(modifier = Modifier.weight(1f), label = uiString(R.string.l10n_live_workout_screen_cadence_68af11f0), value = "$cadence/min", accent = Palette.effortColor)
            }
            if (power != null) {
                StatTile(modifier = Modifier.weight(1f), label = uiString(R.string.l10n_live_workout_screen_power_7548ab52), value = "$power W", accent = Palette.effortColor)
            }
        }
    }
}

@Composable
private fun EffortGauge(liveStrain: Double, effortScale: EffortScale) {
    val outOf = if (effortScale == EffortScale.WHOOP) 21.0 else 100.0
    val value = UnitFormatter.effortValue(liveStrain, effortScale)
    // A centered free metric to sit alongside TIME and HEART RATE (glanceable parity with the iOS
    // live-workout redesign). The value counts up; the scale denominator stays visible below — a bare
    // number on the WHOOP 0–21 scale is ambiguous without "of 21", so unlike the iOS change we keep it.
    // mergeDescendants: read "Effort building, <value>, of N" as one TalkBack utterance (the CountUpText
    // otherwise reads on its own), matching the iOS effort VoiceOver label without new strings.
    Column(
        modifier = Modifier.fillMaxWidth().semantics(mergeDescendants = true) {},
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        Overline("Strain building", color = Palette.effortColor)
        CountUpText(
            value = value,
            format = { v ->
                if (effortScale == EffortScale.WHOOP) String.format(java.util.Locale.US, "%.1f", v)
                else v.toInt().toString()
            },
            style = NoopType.number(56f),
            color = Palette.textPrimary,
        )
        Text(
            uiString(R.string.l10n_live_workout_screen_of_c5e92da0, outOf.toInt()),
            style = NoopType.captionNumber, color = Palette.textSecondary,
        )
    }
}

@Composable
private fun HeroHeartRate(bpm: Int?, zone: Int) {
    val tint = when {
        bpm == null -> Palette.textSecondary
        zone >= 1 -> Palette.hrZoneColor(zone)
        else -> Palette.effortColor
    }
    // Centered free metric — no card chrome, matching the TIME and EFFORT heroes. The zone label moved
    // to the zone-rail header row below, so the heart rate reads as one clean value.
    Column(
        modifier = Modifier.fillMaxWidth(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        Overline("Heart rate", color = Palette.textSecondary)
        Text(bpm?.toString() ?: "—", style = NoopType.number(72f), color = tint)
        Text("bpm", style = NoopType.subhead, color = Palette.textSecondary)
    }
}

@Composable
private fun ZoneRail(zone: Int, zoneSet: com.noop.analytics.HrZoneSet) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        // Header row: the section label with the current-zone capsule on the right (moved off the HR hero).
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
            Overline("HR zone")
            Spacer(Modifier.weight(1f))
            val capsuleTint = if (zone >= 1) Palette.hrZoneColor(zone) else Palette.effortColor
            Text(
                if (zone >= 1) "Zone $zone · ${zoneName(zone)}" else "Below Zone 1",
                style = NoopType.captionNumber,
                color = capsuleTint,
                modifier = Modifier
                    .background(capsuleTint.copy(alpha = 0.12f), RoundedCornerShape(50))
                    .padding(horizontal = 10.dp, vertical = 4.dp),
            )
        }
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.fillMaxWidth()) {
            (1..5).forEach { z ->
                val active = z == zone
                val color = Palette.hrZoneColor(z)
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .height(if (active) 44.dp else 34.dp)
                        .background(
                            if (active) color else color.copy(alpha = 0.18f),
                            RoundedCornerShape(Metrics.cornerChip),
                        )
                        .border(
                            1.dp,
                            if (active) color else Palette.hairline,
                            RoundedCornerShape(Metrics.cornerChip),
                        ),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        uiString(R.string.l10n_live_workout_screen_z_z_d3991a28, z),
                        style = NoopType.captionNumber,
                        color = if (active) Palette.surfaceBase else Palette.textTertiary,
                    )
                }
            }
        }
        // The bpm band of the current zone, so the rail reads as concrete, not abstract.
        val band = zoneSet.zones.firstOrNull { it.number == zone }
        Text(
            if (band != null)
                "Zone $zone: ${band.lower.toInt()} - ${band.upper.toInt()} bpm (${(band.lowerPct * 100).toInt()} - ${(band.upperPct * 100).toInt()}% max HR)"
            else "Warming up - keep moving to climb into Zone 1.",
            style = NoopType.footnote,
            color = Palette.textTertiary,
        )
    }
}

private fun zoneName(zone: Int): String = when (zone) {
    1 -> "Recovery"
    2 -> "Fat burn"
    3 -> "Aerobic"
    4 -> "Threshold"
    5 -> "Maximum"
    else -> ""
}

/**
 * While workout motion records, the live screen's hero and nearly all of it: the rep count of the set in
 * progress, huge, over a faded line of the strap's motion, with the exercise's name under it. Tapping the
 * name changes it. Before a set starts, a picture of a band stands in for the count. Twin of the Swift
 * `WorkoutMotionHeroOr`.
 */
@Composable
private fun WorkoutMotionHero() {
    val context = LocalContext.current
    val currentSet by WorkoutMotionRecorder.currentSet.collectAsStateWithLifecycle()
    val finishedSets by WorkoutMotionRecorder.finishedSets.collectAsStateWithLifecycle()
    val envelope by WorkoutMotionRecorder.envelope.collectAsStateWithLifecycle()
    val library = remember { ExerciseLibraryStore.from(context) }
    var naming by remember { mutableStateOf(false) }
    if (naming) {
        ExercisePickerDialog(entryId = null, onDismiss = { naming = false },
            onChoose = { WorkoutMotionRecorder.nameCurrentSet(it); naming = false })
    }
    WorkoutMotionHeroContent(
        currentSet = currentSet,
        finishedCount = finishedSets.size,
        envelope = envelope,
        exerciseName = currentSet?.exerciseId?.let { library.nameOf(it) },
        onName = { naming = true },
    )
}

/** The hero's layout, from plain values so it can be drawn without a recording. */
@Composable
internal fun WorkoutMotionHeroContent(
    currentSet: WorkoutMotionRecorder.TrackedSet?,
    finishedCount: Int,
    envelope: List<Double>,
    exerciseName: String?,
    onName: () -> Unit,
) {
    Column(
        modifier = Modifier.fillMaxWidth().padding(vertical = Metrics.space24),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(Metrics.space8),
    ) {
        val set = currentSet
        if (set != null) {
            Overline(stringResource(R.string.workout_motion_set_number, set.number), color = Palette.textSecondary)
            Box(contentAlignment = Alignment.Center, modifier = Modifier.fillMaxWidth()) {
                if (envelope.size > 1) {
                    MotionLine(envelope, Modifier.fillMaxWidth().height(96.dp).alpha(0.22f))
                }
                Text(set.reps.toString(), style = NoopType.number(140f, FontWeight.Bold), color = Palette.textPrimary)
            }
            Text(
                exerciseName ?: stringResource(R.string.exercise_tap_to_name),
                style = NoopType.title2,
                color = if (exerciseName != null) Palette.accent else Palette.textSecondary,
                maxLines = 1, overflow = TextOverflow.Ellipsis,
                modifier = Modifier.clip(RoundedCornerShape(Metrics.cornerSm)).clickable(onClick = onName)
                    .padding(horizontal = Metrics.space8, vertical = Metrics.space4),
            )
        } else {
            // A picture of a band stands in for the count until a set is detected. Twin of the Swift hero.
            Image(painterResource(R.drawable.workout_band), contentDescription = null,
                modifier = Modifier.height(180.dp).padding(vertical = Metrics.space8))
            Text(
                if (finishedCount == 0) stringResource(R.string.workout_motion_start_moving)
                else stringResource(R.string.workout_motion_ready_for_set, finishedCount + 1),
                style = NoopType.title2, color = Palette.textPrimary,
            )
        }
    }
}

/** The motion envelope as one line, newest point at the right edge. The vertical scale has a floor of
 *  0.5 g so a still strap draws a flat line instead of magnified noise. Twin of Swift `WorkoutMotionGraph`. */
@Composable
private fun MotionLine(envelope: List<Double>, modifier: Modifier) {
    val line = Palette.accent
    Canvas(modifier = modifier.clearAndSetSemantics { }) {
        val capacity = WorkoutMotionRecorder.WINDOW_POINTS
        if (envelope.size < 2) return@Canvas
        val top = maxOf(0.5, envelope.maxOrNull() ?: 0.0)
        val step = size.width / (capacity - 1)
        val start = (capacity - envelope.size) * step
        val path = Path()
        envelope.forEachIndexed { index, value ->
            val x = start + index * step
            val y = size.height * (1f - (minOf(value, top) / top).toFloat())
            if (index == 0) path.moveTo(x, y) else path.lineTo(x, y)
        }
        drawPath(path, color = line, style = Stroke(width = 2.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
    }
}

/**
 * The live status of workout motion, pinned under the page: what the strap is picking up right now, from
 * waiting for data, through movement and analysing, to what the set looks like. While a set is under way a
 * delete button throws it away, for a set that was not one. Renders nothing unless a recording is running.
 * Twin of the Swift `WorkoutStatusPillIfRecording`.
 */
@Composable
private fun WorkoutStatusPill(modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val sessionId by WorkoutMotionRecorder.sessionId.collectAsStateWithLifecycle()
    val phase by WorkoutMotionRecorder.phase.collectAsStateWithLifecycle()
    val currentSet by WorkoutMotionRecorder.currentSet.collectAsStateWithLifecycle()
    val finishedSets by WorkoutMotionRecorder.finishedSets.collectAsStateWithLifecycle()
    val library = remember { ExerciseLibraryStore.from(context) }
    if (sessionId == null) return
    var labelling by remember { mutableStateOf<String?>(null) }
    labelling?.let { id -> ExercisePickerDialog(entryId = id, onDismiss = { labelling = null }) }
    WorkoutStatusPillContent(
        phase = phase, setNumber = currentSet?.number ?: (finishedSets.size + 1),
        lastSetEntryId = finishedSets.lastOrNull()?.libraryId,
        firstSet = finishedSets.isEmpty(), setUnderWay = currentSet != null,
        onDiscard = { WorkoutMotionRecorder.discardCurrentSet() },
        onLabel = { labelling = it },
        modifier = modifier,
    )
}

/** The pill's layout, from plain values so it can be drawn without a recording. [setNumber] is the set a
 *  [WorkoutMotionRecorder.Phase.Likely] names, whose exercise is on the hero instead, and [lastSetEntryId]
 *  the saved set a tap renames while [WorkoutMotionRecorder.Phase.SetDone] shows. */
@Composable
internal fun WorkoutStatusPillContent(
    phase: WorkoutMotionRecorder.Phase,
    setNumber: Int,
    lastSetEntryId: String?,
    firstSet: Boolean,
    setUnderWay: Boolean,
    onDiscard: () -> Unit,
    onLabel: (String) -> Unit = {},
    modifier: Modifier = Modifier,
) {
    val p = phase
    // A tap names the set: the one waiting for its label, or the one that just ended, to change what it was
    // saved as. Twin of Swift `WorkoutStatusPillIfRecording.entryToName`.
    val tapTarget = when (p) {
        is WorkoutMotionRecorder.Phase.Unlabelled -> p.entryId
        is WorkoutMotionRecorder.Phase.SetDone -> lastSetEntryId
        else -> null
    }
    val working = p is WorkoutMotionRecorder.Phase.Movement || p is WorkoutMotionRecorder.Phase.Analyzing ||
        p is WorkoutMotionRecorder.Phase.Likely
    val tint = when (p) {
        is WorkoutMotionRecorder.Phase.Movement, is WorkoutMotionRecorder.Phase.Analyzing,
        is WorkoutMotionRecorder.Phase.Likely, is WorkoutMotionRecorder.Phase.Unknown,
        is WorkoutMotionRecorder.Phase.Unlabelled -> Palette.accent
        is WorkoutMotionRecorder.Phase.SetDone -> Palette.statusPositive
        else -> Palette.textSecondary
    }
    val icon: ImageVector = when (p) {
        is WorkoutMotionRecorder.Phase.Waiting -> Icons.Filled.Sensors
        is WorkoutMotionRecorder.Phase.Ready -> Icons.Filled.FitnessCenter
        is WorkoutMotionRecorder.Phase.Movement -> Icons.Filled.GraphicEq
        is WorkoutMotionRecorder.Phase.Analyzing -> Icons.Filled.AutoAwesome
        is WorkoutMotionRecorder.Phase.Likely -> Icons.Filled.Verified
        is WorkoutMotionRecorder.Phase.Unknown, is WorkoutMotionRecorder.Phase.Unlabelled ->
            Icons.AutoMirrored.Filled.HelpOutline
        is WorkoutMotionRecorder.Phase.SetDone -> Icons.Filled.CheckCircle
    }
    val title = when (p) {
        is WorkoutMotionRecorder.Phase.Waiting -> stringResource(R.string.workout_motion_waiting)
        is WorkoutMotionRecorder.Phase.Ready -> stringResource(
            if (firstSet) R.string.workout_motion_waiting_set else R.string.workout_motion_waiting_next,
        )
        is WorkoutMotionRecorder.Phase.Movement -> stringResource(R.string.workout_motion_movement)
        is WorkoutMotionRecorder.Phase.Analyzing -> stringResource(R.string.workout_motion_analyzing)
        is WorkoutMotionRecorder.Phase.Likely -> stringResource(R.string.workout_motion_set_number, setNumber)
        is WorkoutMotionRecorder.Phase.SetDone -> stringResource(R.string.workout_motion_set_done, p.number)
        is WorkoutMotionRecorder.Phase.Unknown, is WorkoutMotionRecorder.Phase.Unlabelled ->
            stringResource(R.string.workout_motion_not_detected)
    }
    val subtitle = when (p) {
        is WorkoutMotionRecorder.Phase.SetDone ->
            LocalContext.current.resources.getQuantityString(R.plurals.exercise_reps_count, p.reps, p.reps)
        is WorkoutMotionRecorder.Phase.Unknown -> stringResource(R.string.workout_motion_label_when_done)
        is WorkoutMotionRecorder.Phase.Unlabelled -> stringResource(R.string.workout_motion_tap_to_label, p.number)
        else -> null
    }
    // A slow pulse on the border while the detector is working. Posed still (no frame loop at all) under
    // battery saver, Remove animations, or NOOP's own reduce-motion setting.
    val pulse = if (working && !rememberPoseStill()) {
        rememberInfiniteTransition().animateFloat(
            initialValue = 0.25f, targetValue = 0.9f,
            animationSpec = infiniteRepeatable(tween(1_200, easing = LinearEasing), RepeatMode.Reverse),
        ).value
    } else {
        0.9f
    }
    val shape = RoundedCornerShape(Metrics.cornerSm + Metrics.space8)
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Metrics.space12),
        modifier = modifier
            .fillMaxWidth()
            .clip(shape)
            .background(Palette.surfaceRaised)
            .border(1.5.dp, if (working) Palette.accent.copy(alpha = pulse) else Palette.hairline, shape)
            .clickable(enabled = tapTarget != null) { tapTarget?.let(onLabel) }
            .padding(Metrics.space8),
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier.size(44.dp).clip(RoundedCornerShape(Metrics.cornerSm))
                .background(tint.copy(alpha = 0.16f)),
        ) { Icon(icon, contentDescription = null, tint = tint, modifier = Modifier.size(22.dp)) }
        Column(modifier = Modifier.weight(1f)) {
            Text(title, style = NoopType.headline, color = Palette.textPrimary, maxLines = 1,
                overflow = TextOverflow.Ellipsis)
            if (subtitle != null) Text(subtitle, style = NoopType.footnote, color = Palette.textSecondary)
        }
        if (setUnderWay) {
            IconButton(
                onClick = onDiscard,
                modifier = Modifier.size(44.dp).clip(RoundedCornerShape(Metrics.cornerSm))
                    .background(Palette.textPrimary.copy(alpha = 0.08f)),
            ) {
                Icon(Icons.Filled.DeleteOutline, contentDescription = stringResource(R.string.workout_motion_discard_set),
                    tint = Palette.textSecondary)
            }
        }
    }
}

/** Re-arms the strap's raw stream after a reconnect while workout motion records. Draws nothing. Twin of the
 *  Swift `WorkoutMotionResume`. */
@Composable
private fun WorkoutMotionResume(vm: AppViewModel) {
    val context = LocalContext.current
    val live by vm.live.collectAsStateWithLifecycle()
    LaunchedEffect(live.bonded) {
        WorkoutMotionRecorder.resumeIfNeeded(context.applicationContext, vm.ble, live.bonded)
    }
}

/** While workout motion records, the sets finished so far in a card: each set's exercise, reps and time.
 *  Tapping a set renames it. Renders nothing until the first set ends. Twin of the Swift
 *  `WorkoutSetsListIfRecording`. */
@Composable
private fun WorkoutSetsList() {
    val sessionId by WorkoutMotionRecorder.sessionId.collectAsStateWithLifecycle()
    val finishedSets by WorkoutMotionRecorder.finishedSets.collectAsStateWithLifecycle()
    if (sessionId == null || finishedSets.isEmpty()) return
    NoopCard { WorkoutFinishedSets(finishedSets) }
}

/** A finished workout's exercise log for its detail sheet: the sets recorded while it ran, laid out as on the
 *  live screen, each still tappable to rename. Renders nothing when there are none. Twin of the Swift
 *  `WorkoutExerciseLog`. */
@Composable
internal fun WorkoutExerciseLog(startTs: Long, endTs: Long) {
    val context = LocalContext.current
    val library = remember { ExerciseLibraryStore.from(context) }
    val entries by library.entries.collectAsStateWithLifecycle()
    val sets = remember(entries, startTs, endTs) {
        ExerciseLibrary.during(startTs * 1000, endTs * 1000, entries).mapIndexed { index, e ->
            WorkoutMotionRecorder.TrackedSet(index + 1, e.reps, e.startMs, e.endMs, libraryId = e.id)
        }
    }
    if (sets.isEmpty()) return
    CardDivider()
    Overline(stringResource(R.string.workout_exercises_title))
    WorkoutFinishedSets(sets)
}

/** The sets this workout has finished, grouped by exercise: back-to-back sets of one exercise share a block
 *  under its name, and each row is that exercise's set number, reps, time and a done check. Tapping the name
 *  renames every set in the block; tapping a row renames that set. Twin of the Swift `WorkoutFinishedSets`. */
@Composable
private fun WorkoutFinishedSets(sets: List<WorkoutMotionRecorder.TrackedSet>) {
    val digits = NoopType.subhead.copy(fontFeatureSettings = "tnum")
    val context = LocalContext.current
    val library = remember { ExerciseLibraryStore.from(context) }
    val entries by library.entries.collectAsStateWithLifecycle()
    var naming by remember { mutableStateOf<List<String>?>(null) }
    naming?.let { ids ->
        if (ids.size == 1) {
            ExercisePickerDialog(entryId = ids[0], onDismiss = { naming = null })
        } else {
            ExercisePickerDialog(entryId = null, onDismiss = { naming = null }, onChoose = { exerciseId ->
                ids.forEach { library.name(it, exerciseId) }
                naming = null
            })
        }
    }
    // What a set is saved as: its library entry, which a rename changes, or the live name when the set was
    // too short to save.
    fun savedName(set: WorkoutMotionRecorder.TrackedSet): String? =
        if (set.libraryId != null) entries.firstOrNull { it.id == set.libraryId }?.exerciseId else set.exerciseId
    val blocks = mutableListOf<Pair<String?, MutableList<WorkoutMotionRecorder.TrackedSet>>>()
    sets.forEach { set ->
        val name = savedName(set)
        val last = blocks.lastOrNull()
        if (last != null && name != null && last.first == name) last.second.add(set) else blocks.add(name to mutableListOf(set))
    }
    val done = Palette.statusPositive
    Column(verticalArrangement = Arrangement.spacedBy(Metrics.space16)) {
        blocks.forEach { (exerciseId, blockSets) ->
            val ids = blockSets.mapNotNull { it.libraryId }
            Column(verticalArrangement = Arrangement.spacedBy(Metrics.space4)) {
                Text(
                    exerciseId?.let { library.nameOf(it) } ?: stringResource(R.string.exercise_tap_to_name),
                    style = NoopType.headline,
                    color = if (exerciseId != null) Palette.accent else Palette.textSecondary,
                    maxLines = 1, overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.clickable(enabled = ids.isNotEmpty()) { naming = ids },
                )
                Row(modifier = Modifier.fillMaxWidth()) {
                    Overline(stringResource(R.string.workout_motion_set_header), color = Palette.textTertiary,
                        modifier = Modifier.weight(1f))
                    Box(Modifier.width(56.dp), contentAlignment = Alignment.CenterEnd) {
                        Overline(stringResource(R.string.workout_motion_reps), color = Palette.textTertiary)
                    }
                    Box(Modifier.width(56.dp), contentAlignment = Alignment.CenterEnd) {
                        Overline(stringResource(R.string.workout_motion_time), color = Palette.textTertiary)
                    }
                    Spacer(Modifier.width(28.dp))
                }
                blockSets.forEachIndexed { index, set ->
                    val seconds = maxOf(0L, ((set.endMs ?: set.startMs) - set.startMs) / 1000L)
                    val libraryId = set.libraryId
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier.fillMaxWidth()
                            .clip(RoundedCornerShape(Metrics.cornerSm))
                            .background(done.copy(alpha = 0.10f))
                            .clickable(enabled = libraryId != null) { naming = listOfNotNull(libraryId) }
                            .padding(horizontal = Metrics.space8, vertical = Metrics.space8)
                            .semantics(mergeDescendants = true) { },
                    ) {
                        Text((index + 1).toString(), style = digits, color = Palette.textPrimary, modifier = Modifier.weight(1f))
                        Text(set.reps.toString(), style = digits, color = Palette.textPrimary,
                            modifier = Modifier.width(56.dp), textAlign = TextAlign.End)
                        Text(elapsedClock(seconds), style = digits, color = Palette.textSecondary,
                            modifier = Modifier.width(56.dp), textAlign = TextAlign.End)
                        Box(Modifier.width(28.dp), contentAlignment = Alignment.CenterEnd) {
                            Icon(Icons.Filled.CheckCircle, contentDescription = null, tint = done,
                                modifier = Modifier.size(Metrics.iconSmall))
                        }
                    }
                }
            }
        }
    }
}
