package com.noop.ui

import androidx.compose.foundation.clickable
import com.noop.R
import androidx.compose.ui.res.stringResource
import androidx.compose.foundation.Canvas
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

            if (motionSession != null) {
                // Workout motion: the rep count of the set in progress is the hero, heart rate one line under it.
                WorkoutMotionHero(bpm = bpm)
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
            }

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

            // Experimental workout motion (stage 1): renders nothing unless a recording is running.
            WorkoutMotionCard(vm)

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
 * While workout motion records, the live screen's hero: the rep count of the set in progress, huge, with
 * heart rate as one line under it. With no set under way it shows how to start. Twin of the Swift
 * `WorkoutMotionHeroOr`.
 */
@Composable
private fun WorkoutMotionHero(bpm: Int?) {
    val currentSet by WorkoutMotionRecorder.currentSet.collectAsStateWithLifecycle()
    val finishedSets by WorkoutMotionRecorder.finishedSets.collectAsStateWithLifecycle()
    WorkoutMotionHeroContent(currentSet, finishedSets.size, bpm)
}

/** The hero's layout, from plain values so it can be drawn without a recording. */
@Composable
internal fun WorkoutMotionHeroContent(currentSet: WorkoutMotionRecorder.TrackedSet?, finishedCount: Int, bpm: Int?) {
    Column(
        modifier = Modifier.fillMaxWidth().padding(vertical = Metrics.space16),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(Metrics.space8),
    ) {
        val set = currentSet
        if (set != null) {
            Overline(stringResource(R.string.workout_motion_set_number, set.number), color = Palette.textSecondary)
            Text(set.reps.toString(), style = NoopType.number(120f, FontWeight.Bold), color = Palette.textPrimary)
            Overline(stringResource(R.string.workout_motion_reps), color = Palette.textSecondary)
        } else {
            Text("0", style = NoopType.number(120f, FontWeight.Bold), color = Palette.textTertiary,
                modifier = Modifier.clearAndSetSemantics { })
            Text(
                if (finishedCount == 0) stringResource(R.string.workout_motion_start_moving)
                else stringResource(R.string.workout_motion_ready_for_set, finishedCount + 1),
                style = NoopType.title2, color = Palette.textPrimary,
            )
            Text(
                stringResource(R.string.workout_motion_auto_hint),
                style = NoopType.subhead, color = Palette.textSecondary, textAlign = TextAlign.Center,
            )
        }
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(Metrics.space4),
            modifier = Modifier.padding(top = Metrics.space16).semantics(mergeDescendants = true) { },
        ) {
            Text(bpm?.toString() ?: "—", style = NoopType.number(28f), color = Palette.textPrimary)
            Icon(Icons.Filled.Favorite, contentDescription = null, tint = Palette.metricRose,
                modifier = Modifier.size(Metrics.iconSmall))
        }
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
    val likely = (phase as? WorkoutMotionRecorder.Phase.Likely)?.let { library.nameOf(it.exerciseId) }
    var labelling by remember { mutableStateOf<String?>(null) }
    labelling?.let { id -> ExercisePickerDialog(entryId = id, onDismiss = { labelling = null }) }
    WorkoutStatusPillContent(
        phase = phase, likelyName = likely, firstSet = finishedSets.isEmpty(), setUnderWay = currentSet != null,
        onDiscard = { WorkoutMotionRecorder.discardCurrentSet() },
        onLabel = { labelling = it },
        modifier = modifier,
    )
}

/** The pill's layout, from plain values so it can be drawn without a recording. [likelyName] is the
 *  display name for a [WorkoutMotionRecorder.Phase.Likely]. */
@Composable
internal fun WorkoutStatusPillContent(
    phase: WorkoutMotionRecorder.Phase,
    likelyName: String?,
    firstSet: Boolean,
    setUnderWay: Boolean,
    onDiscard: () -> Unit,
    onLabel: (String) -> Unit = {},
    modifier: Modifier = Modifier,
) {
    val p = phase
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
        is WorkoutMotionRecorder.Phase.Likely -> stringResource(R.string.workout_motion_likely, likelyName ?: p.exerciseId)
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
            .clickable(enabled = p is WorkoutMotionRecorder.Phase.Unlabelled) {
                (p as? WorkoutMotionRecorder.Phase.Unlabelled)?.let { onLabel(it.entryId) }
            }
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

/**
 * The sets this workout has finished, with the last 10 seconds of `Whoop5RawImu.motionEnvelope` above
 * them. Renders nothing unless a motion recording is running. Also re-arms the strap's raw stream after a
 * reconnect. Twin of the Swift `WorkoutMotionCardIfRecording`.
 */
@Composable
private fun WorkoutMotionCard(vm: AppViewModel) {
    val context = LocalContext.current
    val sessionId by WorkoutMotionRecorder.sessionId.collectAsStateWithLifecycle()
    val envelope by WorkoutMotionRecorder.envelope.collectAsStateWithLifecycle()
    val finishedSets by WorkoutMotionRecorder.finishedSets.collectAsStateWithLifecycle()
    val live by vm.live.collectAsStateWithLifecycle()
    LaunchedEffect(live.bonded) {
        WorkoutMotionRecorder.resumeIfNeeded(context.applicationContext, vm.ble, live.bonded)
    }
    if (sessionId == null) return
    NoopCard {
        Column(verticalArrangement = Arrangement.spacedBy(Metrics.space8)) {
            Overline(stringResource(R.string.workout_motion_title), color = Palette.textSecondary)
            if (envelope.isNotEmpty()) {
                val line = Palette.accent
                Canvas(modifier = Modifier.fillMaxWidth().height(48.dp).clearAndSetSemantics { }) {
                    val capacity = WorkoutMotionRecorder.WINDOW_POINTS
                    if (envelope.size < 2) return@Canvas
                    // Floor of 0.5 g so a still strap draws a flat line instead of magnified noise.
                    val top = maxOf(0.5, envelope.maxOrNull() ?: 0.0)
                    val step = size.width / (capacity - 1)
                    val start = (capacity - envelope.size) * step
                    val path = Path()
                    envelope.forEachIndexed { index, value ->
                        val x = start + index * step
                        val y = size.height * (1f - (minOf(value, top) / top).toFloat())
                        if (index == 0) path.moveTo(x, y) else path.lineTo(x, y)
                    }
                    drawPath(path, color = line,
                        style = Stroke(width = 2.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
                }
            }
            if (finishedSets.isEmpty()) {
                Text(
                    stringResource(R.string.workout_motion_caption),
                    style = NoopType.footnote, color = Palette.textTertiary,
                )
            } else {
                WorkoutFinishedSets(finishedSets)
            }
        }
    }
}

/** The sets this workout has finished, as a small table: set number, reps and how long the set took.
 *  Twin of the Swift `WorkoutFinishedSets`. */
@Composable
private fun WorkoutFinishedSets(sets: List<WorkoutMotionRecorder.TrackedSet>) {
    val digits = NoopType.subhead.copy(fontFeatureSettings = "tnum")
    val context = LocalContext.current
    val library = remember { ExerciseLibraryStore.from(context) }
    val entries by library.entries.collectAsStateWithLifecycle()
    var naming by remember { mutableStateOf<String?>(null) }
    naming?.let { id -> ExercisePickerDialog(entryId = id, onDismiss = { naming = null }) }
    Column(verticalArrangement = Arrangement.spacedBy(Metrics.space8)) {
        Row(modifier = Modifier.fillMaxWidth()) {
            Overline(stringResource(R.string.workout_motion_set_header), color = Palette.textTertiary,
                modifier = Modifier.weight(1f))
            Box(Modifier.width(56.dp), contentAlignment = Alignment.CenterEnd) {
                Overline(stringResource(R.string.workout_motion_reps), color = Palette.textTertiary)
            }
            Box(Modifier.width(56.dp), contentAlignment = Alignment.CenterEnd) {
                Overline(stringResource(R.string.workout_motion_time), color = Palette.textTertiary)
            }
        }
        sets.forEach { set ->
            val seconds = maxOf(0L, ((set.endMs ?: set.startMs) - set.startMs) / 1000L)
            val libraryId = set.libraryId
            Row(
                modifier = Modifier.fillMaxWidth()
                    .clickable(enabled = libraryId != null) { naming = libraryId }
                    .semantics(mergeDescendants = true) { },
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(stringResource(R.string.workout_motion_set_number, set.number),
                        style = digits, color = Palette.textPrimary)
                    if (libraryId != null) {
                        val named = entries.firstOrNull { it.id == libraryId }?.exerciseId
                        val guess = set.suggestion
                        when {
                            named != null -> Text(library.nameOf(named), style = NoopType.footnote, color = Palette.accent)
                            guess != null && guess.confident -> Text(
                                stringResource(R.string.exercise_looks_like, library.nameOf(guess.exerciseId)),
                                style = NoopType.footnote, color = Palette.textSecondary,
                            )
                            else -> Text(stringResource(R.string.exercise_tap_to_name), style = NoopType.footnote, color = Palette.textSecondary)
                        }
                    }
                }
                Text(set.reps.toString(), style = digits, color = Palette.textPrimary,
                    modifier = Modifier.width(56.dp), textAlign = TextAlign.End)
                Text(elapsedClock(seconds),
                    style = digits, color = Palette.textSecondary,
                    modifier = Modifier.width(56.dp), textAlign = TextAlign.End)
            }
        }
    }
}
