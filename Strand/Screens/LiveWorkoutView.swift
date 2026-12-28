import SwiftUI
import StrandDesign
import StrandAnalytics
import WhoopStore

/// Live workout mode (#238) — the in-exercise screen: a big live heart rate, the current HR zone,
/// elapsed time, and live effort building, all from the SAME live feed and scorers the rest of the
/// app uses (no invented numbers). Presented while a manual workout is active, entered from the
/// Start-workout control on Live. End stops the workout and dismisses.
///
/// Live HR is the smoothed `AppModel.bpm`; the zone is derived from the user's HR-max via the shared
/// `HRZones` model; elapsed time ticks from the workout's start (a TimelineView, no manual Timer);
/// effort is the running `ActiveWorkout.liveStrain` (StrainScorer over the captured window).
struct LiveWorkoutView: View {
    @EnvironmentObject private var model: AppModel
    // PERF (scroll/recompose): this screen deliberately does NOT observe `LiveState` directly. A connected
    // strap publishes `LiveState` ~1 Hz (HR + each R-R packet, plus sensor frames), and an
    // `@EnvironmentObject live` here would invalidate the WHOLE body on every tick — the HR hero, effort
    // gauge, zone rail and stats grid all re-evaluate even though they read from `model` (smoothed bpm +
    // scorers), not `live`. The only region that genuinely needs `live` is the additive sensor readout
    // (speed / cadence / power), so it's extracted into the small `SensorRowIfPresent` leaf below that
    // owns its OWN `@EnvironmentObject live`. A sensor/R-R packet now re-renders just that row, not the
    // hero. (`model.live` is its own ObservableObject, so the leaf's `live` is the one that sees the
    // @Published changes — exactly as the parent's direct observation did before.)
    let onClose: () -> Void

    /// Effort display scale (#268) — routes the live Effort read-out through the shared helper so it
    /// matches every other surface. Display-only; the captured value stays stored 0–100.
    @AppStorage(UnitPrefs.effortScaleKey) private var effortScaleRaw = EffortScale.hundred.rawValue
    private var effortScale: EffortScale { UnitPrefs.resolveEffortScale(effortScaleRaw) }

    /// Keep the screen awake while recording (#703). Opt-in, default off; the toggle lives in Settings.
    /// Read here so we can hold the idle timer off only while this in-exercise screen is up and release it
    /// the moment it leaves, which is exactly the bounded usage Apple asks for. iOS-only (no-op on Mac).
    @AppStorage("workoutKeepScreenOn") private var keepScreenOn = false

    /// Guards the destructive End action behind a confirm (#517) — a stray tap on the compact exit
    /// control must not end the workout instantly with no way back.
    @State private var showEndConfirm = false
    @State private var showDeleteConfirm = false

    private var zoneSet: HRZoneSet { model.profile.hrZoneSet }
    private var zone: Int { model.bpm.map { zoneSet.zoneNumber(forBPM: Double($0)) } ?? 0 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionSpacing) {
                let cards: [AnyView] = [
                    AnyView(header),
                    // While workout motion is recording, the rep count is the hero and heart rate shrinks
                    // to a line under it; otherwise this is the usual TIME and HEART RATE stack. A leaf
                    // that observes only the motion recorder, so its frames re-render the hero alone.
                    AnyView(WorkoutMotionHeroOr(recorder: .shared, fallback: AnyView(
                        VStack(spacing: NoopMetrics.sectionSpacing) {
                            timeBlock
                            heartRateBlock
                        }))
                        .background(WorkoutMotionResume(recorder: .shared))),
                    // While workout motion records the page is the rep count alone, so effort, the zone
                    // rail and the stats grid step aside. They come back when the recording stops.
                    AnyView(HiddenWhileMotionRecording(recorder: .shared, content: AnyView(
                        VStack(spacing: NoopMetrics.sectionSpacing) {
                            effortGauge
                            zoneSection
                            statsGrid
                        }))),
                    // The sets finished so far and what each was, under the rep count, for a scroll down.
                    AnyView(WorkoutSetsListIfRecording(recorder: .shared)),
                    // Live GPS distance + pace (#1195) — a self-gating leaf owning its own recorder
                    // observation, so a GPS fix re-renders only this card. Renders nothing until the first
                    // accepted fix, so non-GPS / denied sessions leave the stack unchanged.
                    AnyView(DistancePaceRowIfPresent(recorder: model.gpsRecorder)),
                ]
                ForEach(Array(cards.enumerated()), id: \.offset) { index, card in
                    card.staggeredAppear(index: index)
                }
                // Live-observing leaf: renders the sensor row (and its entrance stagger) only when a
                // standard fitness sensor is feeding metrics, refreshing on its own packets without
                // re-rendering the HR hero / effort gauge above (scroll-stutter isolation).
                SensorRowIfPresent()
            }
            .screenPadding()
            .padding(.vertical, NoopMetrics.space6)
            .padding(.bottom, NoopMetrics.space8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        #if os(iOS)
        // #697/#horizontal-swipe parity, see ScreenScaffold. This is the full-screen in-exercise
        // tracker, up for the whole workout, so worth the same defensive fix.
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        #endif
        // Floating end / elapsed / sport-type controls sit in the bottom safe area so the scroll
        // content never owns the chrome and the timer can stay screen-centered.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                // The live status of workout motion sits just above the controls, where the eye already
                // goes, so the page never has to be scrolled to see what the strap is picking up.
                WorkoutStatusPillIfRecording(recorder: .shared)
                bottomControlRow
            }
        }
        // A scenic Effort-tinted backdrop behind the whole in-exercise screen, fading to the base — the
        // live workout reads as an Effort-world hero, not a flat panel.
        .background {
            ScenicHeroBackground(domain: .effort)
                .ignoresSafeArea()
        }
        // If the workout ended elsewhere (process restart cleared it), close the screen.
        .onChangeCompat(of: model.activeWorkout == nil) { gone in if gone { onClose() } }
        // Arm the realtime HR stream while the in-exercise screen is up (#681). On a WHOOP 5/MG live HR
        // only flows while the puffin realtime stream is armed; previously only the Live tab armed it, so
        // starting a manual workout straight from Workouts (Live never opened) left `model.bpm == nil` —
        // captureWorkoutSample bailed on every sample and endWorkout silently discarded the empty
        // session. Ref-counted in AppModel, so when this sheet sits over an already-armed Live tab the
        // two balance and neither disarms the other (mirrors Android LiveWorkoutScreen's DisposableEffect
        // requestRealtimeHr/releaseRealtimeHr). Balanced: one start on appear, one stop on disappear.
        .onAppear {
            model.startRealtimeHR()
            // Hold the display awake for the session only if the user opted in (#703).
            if keepScreenOn { ScreenIdle.keepAwake(true) }
        }
        .onDisappear {
            model.stopRealtimeHR()
            // Always release on the way out so the system idle timer resumes. Even if the toggle was
            // flipped off mid-workout, this clears any hold we placed.
            ScreenIdle.keepAwake(false)
        }
        // Confirm before ending (#517): ending still requires an explicit confirm so a stray tap on the
        // compact exit control cannot discard the in-progress recording with no way back.
        .alert("End this workout?",
               isPresented: $showEndConfirm) {
            Button("Cancel", role: .cancel) { }
            Button("End", role: .destructive) {
                model.endWorkout()
                onClose()
            }
        } message: {
            Text("This stops recording and saves what's captured so far. It can't be resumed.")
        }
        .confirmationDialog("Delete", isPresented: $showDeleteConfirm,
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                model.discardWorkout()
                onClose()
            }
            Button("Cancel", role: .cancel) { }
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            HStack(spacing: NoopMetrics.space1) {
                Circle()
                    .fill(StrandPalette.metricRose)
                    .frame(width: 7, height: 7)
                Group {
                    if model.activeWorkout?.isPaused == true { Text("Paused") }
                    else { Text("Recording workout") }
                }
                .textCase(.uppercase)
                .font(StrandFont.overline).tracking(StrandFont.overlineTracking)
                .foregroundStyle(StrandPalette.metricRose)
            }
            .padding(.horizontal, NoopMetrics.space2)
            .padding(.vertical, NoopMetrics.space1)
            .background(NoopPanelSurface(tint: StrandPalette.metricRose, cornerRadius: NoopMetrics.tileRadius))
            .clipShape(Capsule())
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Recording workout"))
    }

    /// Centered elapsed-time stack — same TimelineView source as before; card chrome removed so
    /// TIME sits as a free hero metric above heart rate.
    private var timeBlock: some View {
        Group {
            if let workout = model.activeWorkout {
                VStack(spacing: NoopMetrics.space1) {
                    Text("TIME")
                        .font(StrandFont.overline).tracking(StrandFont.overlineTracking)
                        .foregroundStyle(StrandPalette.textSecondary)
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        Text(Self.elapsed(seconds: workout.elapsed()))
                            .font(StrandFont.number(56)).monospacedDigit()
                            .foregroundStyle(StrandPalette.textPrimary)
                            .contentTransition(.numericText())
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    /// Centered live HR stack — bpm unit sits under the value; the zone capsule moved to `zoneSection`.
    private var heartRateBlock: some View {
        let tint = zone >= 1 ? StrandPalette.hrZoneColor(zone) : StrandPalette.effortColor
        return VStack(spacing: NoopMetrics.space1) {
            Text("HEART RATE")
                .font(StrandFont.overline).tracking(StrandFont.overlineTracking)
                .foregroundStyle(StrandPalette.textSecondary)
            if let bpm = model.bpm {
                CountUpText(value: Double(bpm),
                            format: { "\(Int($0.rounded()))" },
                            font: StrandFont.rounded(72, weight: .semibold),
                            color: tint)
            } else {
                Text("—")
                    .font(StrandFont.rounded(72, weight: .semibold))
                    .foregroundStyle(tint)
            }
            Text("bpm")
                .font(StrandFont.subhead)
                .foregroundStyle(StrandPalette.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    /// Centered Effort stack — same `liveStrain` / Effort-scale conversion and `StrainGauge` intensity
    /// label as before. Card chrome and side-by-side layout removed so the value sits as a free hero
    /// metric between heart rate and the zone rail. Display-only; captured value stays 0–100.
    private var effortGauge: some View {
        let strain = model.activeWorkout?.liveStrain ?? 0
        let displayEffort = UnitFormatter.effortValue(strain, scale: effortScale)
        let maxValue = effortScale == .whoop ? 21.0 : 100.0
        let fraction = min(max(displayEffort / maxValue, 0), 1)
        // VoiceOver needs the selected scale maximum (0–21 / 0–100) even though the visible denominator
        // was removed from the glanceable layout. Reuse the same localized "of %@" caption as Today /
        // Week-in-review, and format the spoken value like the on-screen CountUpText.
        let valueText = effortScale == .whoop
            ? String(format: "%.1f", displayEffort)
            : "\(Int(displayEffort.rounded()))"
        let scaleCaption = String(localized: "of \(UnitFormatter.effortScaleMax(effortScale))")
        let effortAccessibilityLabel = "\(String(localized: "Effort")) \(valueText) \(scaleCaption)"
        return VStack(spacing: NoopMetrics.space1) {
            CountUpText(value: displayEffort,
                        format: { value in
                            effortScale == .whoop
                                ? String(format: "%.1f", value)
                                : "\(Int(value.rounded()))"
                        },
                        font: StrandFont.rounded(56, weight: .semibold),
                        color: StrandPalette.textPrimary)
            .accessibilityLabel(effortAccessibilityLabel)
            .accessibilityValue(Text(StrainGauge.stateLabel(forFraction: fraction)))

            Text("EFFORT BUILDING")
                .font(StrandFont.overline).tracking(StrandFont.overlineTracking)
                .foregroundStyle(StrandPalette.effortColor)
            Text(StrainGauge.stateLabel(forFraction: fraction))
                .font(StrandFont.captionNumber)
                .foregroundStyle(StrandPalette.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    /// Zone status capsule + rail + caption — same zone derivation and copy; capsule sits on the
    /// HR ZONE header row instead of beside the heart-rate value.
    private var zoneSection: some View {
        let tint = zone >= 1 ? StrandPalette.hrZoneColor(zone) : StrandPalette.effortColor
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("HR ZONE")
                    .font(StrandFont.overline).tracking(StrandFont.overlineTracking)
                    .foregroundStyle(StrandPalette.textSecondary)
                Spacer()
                Text(zone >= 1 ? "Zone \(zone) · \(Self.zoneName(zone))" : "Below Zone 1")
                    .font(StrandFont.captionNumber)
                    .foregroundStyle(tint)
                    .multilineTextAlignment(.trailing)
                    .padding(.horizontal, NoopMetrics.space2)
                    .padding(.vertical, NoopMetrics.space1)
                    .background(tint.opacity(0.12), in: Capsule())
            }
            HStack(spacing: 6) {
                ForEach(1...5, id: \.self) { z in
                    let active = z == zone
                    let color = StrandPalette.hrZoneColor(z)
                    RoundedRectangle(cornerRadius: NoopMetrics.chipRadius, style: .continuous)
                        .fill(active ? color : color.opacity(0.18))
                        .frame(height: active ? 44 : 34)
                        .overlay(
                            RoundedRectangle(cornerRadius: NoopMetrics.chipRadius, style: .continuous)
                                .strokeBorder(active ? color : StrandPalette.hairline, lineWidth: 1)
                        )
                        .overlay(
                            Text("Z\(z)")
                                .font(StrandFont.captionNumber)
                                .foregroundStyle(active ? StrandPalette.surfaceBase : StrandPalette.textTertiary)
                        )
                }
            }
            if let band = zoneSet.zones.first(where: { $0.number == zone }) {
                Text("Zone \(zone): \(Int(band.lower))-\(Int(band.upper)) bpm (\(Int(band.lowerPct * 100))-\(Int(band.upperPct * 100))% max HR)")
                    .font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
            } else {
                Text("Warming up. Keep moving to climb into Zone 1.")
                    .font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
            }
        }
    }

    private var statsGrid: some View {
        let w = model.activeWorkout
        return NoopCard(padding: NoopMetrics.cardInnerPadding) {
            HStack(spacing: 0) {
                stat(String(localized: "AVG"), (w?.avgHr ?? 0) > 0 ? "\(w!.avgHr)" : "—",
                     tint: (w?.avgHr ?? 0) > 0 ? StrandPalette.metricRose : StrandPalette.textPrimary)
                statDivider
                stat(String(localized: "PEAK"), (w?.peakHr ?? 0) > 0 ? "\(w!.peakHr)" : "—",
                     tint: (w?.peakHr ?? 0) > 0 ? StrandPalette.metricRose : StrandPalette.textPrimary)
                statDivider
                stat(String(localized: "EFFORT"), UnitFormatter.effortDisplay(w?.liveStrain ?? 0, scale: effortScale),
                     tint: StrandPalette.strainColor(w?.liveStrain ?? 0))
            }
        }
    }

    private func stat(_ title: String, _ value: String, tint: Color = StrandPalette.textPrimary) -> some View {
        VStack(spacing: NoopMetrics.space1) {
            Text(title)
                .font(StrandFont.overline).tracking(StrandFont.overlineTracking)
                .foregroundStyle(StrandPalette.textSecondary)
            Text(value)
                .font(StrandFont.number(28))
                .foregroundStyle(tint)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
    }

    private var statDivider: some View {
        Rectangle()
            .fill(StrandPalette.hairline)
            .frame(width: 1, height: 48)
    }

    // MARK: - Bottom floating controls

    /// Diameter shared by every Liquid Glass circle in the bottom capsule, so the row reads as one
    /// set of controls rather than a mix of sizes.
    ///
    /// It used to justify itself as keeping "the centered timer optically balanced against equal side
    /// chrome". The side chrome has not been equal since #1533 put two circles on the left and one on
    /// the right, and the timer is no longer centred against them — see `bottomControlRow`.
    private static let bottomControlDiameter: CGFloat = 56
    /// Tight inset so the glass circles nest into the capsule ends (stopwatch-bar proportions).
    private static let bottomBarInset: CGFloat = 4

    /// One shared dark floating capsule: discard · pause · elapsed · end.
    ///
    /// Laid out in ONE HStack, so the timer and the controls cannot overlap. #1068 built this as a
    /// ZStack with the timer centred independently — deliberately, "so uneven label widths cannot pull
    /// the time off-center" — and that held while the bar carried one circle per side. #1533 added the
    /// discard and pause controls to the left group, and a centred 40pt timer then began where two
    /// 56pt circles plus their spacing end: `0:02` merely touched the pause button, and anything wider
    /// went under it. A field report of "two timers" was this one half-occluded, read as a duplicate of
    /// the big TIME readout above. `.allowsHitTesting(false)` on the timer was already a tell that it
    /// sat beneath something tappable.
    ///
    /// The trade is deliberate: the timer now sits centred in the space the buttons leave rather than
    /// in the bar, so it reads slightly right of true centre because the left chrome is heavier. That
    /// is the cost of the layout being unable to collide at all. The buttons keep the positions they
    /// have shipped with — moving pause to the right would centre the timer better and would also move
    /// a control under the thumb of everyone already using this screen, which is a worse trade than an
    /// off-centre clock.
    ///
    /// It can still run out of ROOM, and the arithmetic is tighter than it looks: three 56pt circles
    /// and their gaps leave the timer roughly 161pt on a 393pt screen, against about 144pt for a
    /// `1:30:00` at 40pt monospaced. On a 375pt device, or at a larger Dynamic Type, that does not fit,
    /// so the timer scales rather than overflowing the capsule. The alternative considered — padding
    /// the timer clear of the widest group to keep true centring — left it barely 105pt and would have
    /// truncated the same clock outright.
    private var bottomControlRow: some View {
        HStack(spacing: NoopMetrics.space2) {
            deleteWorkoutGlassButton
            pauseWorkoutGlassButton
            Spacer(minLength: NoopMetrics.space2)
            bottomElapsedTimer
                .allowsHitTesting(false)
                // Scaling down is the honest failure when the room runs out: truncating a clock to
                // "1:30:0" would be worse than a smaller one. Same idiom the rest of this file uses.
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                // NO layoutPriority here, deliberately. Raising the timer's priority sizes it BEFORE
                // the three circles, and those are fixed 56pt frames — inflexible, so when the space
                // runs out they do not shrink, they clip. That inverts which element gives way: a
                // half-drawn pause button is worse than a smaller clock, and a clipped control is the
                // failure this whole change exists to remove. At equal priority the inflexible frames
                // are satisfied first and the Text scales into what is left, which is the order wanted.
            Spacer(minLength: NoopMetrics.space2)
            endWorkoutGlassButton
        }
        .padding(Self.bottomBarInset)
        .background {
            NoopPanelSurface(cornerRadius: NoopVisualStyle.pillRadius, elevated: true)
        }
        .padding(.horizontal, NoopMetrics.space4)
        .padding(.top, NoopMetrics.space2)
        .padding(.bottom, NoopMetrics.space3)
    }

    /// Same `activeWorkout.start` + `TimelineView` source as the hero TIME block — plain primary text,
    /// no card / glass / capsule behind it (the shared bar owns the surface).
    private var bottomElapsedTimer: some View {
        Group {
            if let workout = model.activeWorkout {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text(Self.elapsed(seconds: workout.elapsed()))
                        .font(StrandFont.number(40)).monospacedDigit()
                        .foregroundStyle(StrandPalette.textPrimary)
                        .contentTransition(.numericText())
                }
                .accessibilityLabel(Text("Elapsed time"))
                .accessibilityValue(Text(Self.elapsed(seconds: workout.elapsed())))
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var endWorkoutGlassButton: some View {
        Button { showEndConfirm = true } label: {
            Image(systemName: "xmark")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(StrandPalette.textPrimary)
                .frame(width: Self.bottomControlDiameter, height: Self.bottomControlDiameter)
                .contentShape(Circle())
        }
        .nativeLiquidGlassWorkoutControl()
        .accessibilityLabel(Text("End workout"))
        .accessibilityHint(Text("Stops recording and saves what's captured so far"))
    }

    private var pauseWorkoutGlassButton: some View {
        let paused = model.activeWorkout?.isPaused == true
        return Button { model.toggleWorkoutPause() } label: {
            Image(systemName: paused ? "play.fill" : "pause.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(StrandPalette.textPrimary)
                .frame(width: Self.bottomControlDiameter, height: Self.bottomControlDiameter)
                .contentShape(Circle())
        }
        .nativeLiquidGlassWorkoutControl()
        .accessibilityLabel(Text(paused ? "Resume" : "Pause"))
    }

    private var deleteWorkoutGlassButton: some View {
        Button { showDeleteConfirm = true } label: {
            Image(systemName: "trash")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(StrandPalette.statusCritical)
                .frame(width: Self.bottomControlDiameter, height: Self.bottomControlDiameter)
                .contentShape(Circle())
        }
        .nativeLiquidGlassWorkoutControl()
        .accessibilityLabel(Text("Delete"))
    }

    // MARK: - Helpers

    /// Delegates to the shared clock. This carried its own `%d:%02d` with NO hour roll-over, so a
    /// 90-minute session read "90:00" here while Android's live workout screen read "1:30:00" — and,
    /// after the card fix, while the iOS card that opens THIS screen read "1:30:00" too. The math was
    /// already pause-aware (`workout.elapsed()`); only the formatting was the odd one out.
    private static func elapsed(seconds: TimeInterval) -> String {
        ActiveWorkoutClock.clock(Int(seconds))
    }

    private static func zoneName(_ zone: Int) -> String {
        switch zone {
        case 1: return String(localized: "Recovery")
        case 2: return String(localized: "Fat burn")
        case 3: return String(localized: "Aerobic")
        case 4: return String(localized: "Threshold")
        case 5: return String(localized: "Maximum")
        default: return ""
        }
    }
}

// MARK: - Native Liquid Glass workout controls

private extension View {
    /// Platform-owned circular chrome for the live-workout bottom controls. iOS 26 uses the interactive
    /// Liquid Glass button material; macOS and older iOS keep the same circular geometry with the
    /// same native-system material fallback the Home header buttons already use.
    @ViewBuilder
    func nativeLiquidGlassWorkoutControl() -> some View {
        self.nativeLiquidGlassButtonChrome(controlSize: .large) {
            self
                .tapButtonStyle(LiquidPressStyle())
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.16), lineWidth: 0.8))
        }
    }
}

// MARK: - Live-observing leaf (scroll-stutter isolation)

/// Additive readout for a connected standard fitness sensor (a footpod / bike speed-cadence sensor /
/// power meter) feeding RSC/CSC/CPS ALONGSIDE heart rate. Only the fields the sensor actually sent
/// render — each metric is dropped when its value is absent, and the WHOLE block (panel + entrance stagger)
/// is hidden when nothing is present (`live.hasSensorMetrics`), so a plain HR-only workout looks exactly
/// as before. Speed follows the exercise-distance preference; cadence stays per-minute and power in watts.
/// Tinted with the Effort world so it reads as part of the hero, not a competing accent. Nothing
/// here touches HR / zone / effort.
///
/// This is a standalone leaf that owns its OWN `@EnvironmentObject live` (the parent `LiveWorkoutView`
/// no longer observes `LiveState`), so an incoming sensor / R-R packet re-renders only this row, not the
/// HR hero / effort gauge / zone rail above. The gate, layout and `staggeredAppear(index: 5)` are
/// preserved verbatim (index bumped to 7 — 6 after the glanceable layout split TIME / HR / Effort / zone
/// into separate stagger slots, then 7 after the live distance/pace card #1195 took the slot before it),
/// so the rendered output matches the previous inline code.
private struct SensorRowIfPresent: View {
    @EnvironmentObject private var live: LiveState
    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue
    @AppStorage(UnitPrefs.distanceSystemKey) private var distanceSystemRaw = ""
    private var distanceUnitSystem: UnitSystem {
        UnitPrefs.resolveDistance(
            system: UnitSystem(rawValue: unitSystemRaw) ?? .metric,
            override: distanceSystemRaw)
    }

    var body: some View {
        if live.hasSensorMetrics {
            let speed = UnitFormatter.speedFromKilometersPerHour(
                live.sensorSpeedKmh, system: distanceUnitSystem)
            let cadence = LiveState.formatCadence(live.sensorCadence)
            let power = LiveState.formatPowerWatts(live.sensorPowerWatts)
            NoopCard(padding: NoopMetrics.cardInnerPadding, tint: StrandPalette.effortColor) {
                VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                    Text("SENSOR")
                        .font(StrandFont.overline).tracking(StrandFont.overlineTracking)
                        .foregroundStyle(StrandPalette.textSecondary)
                    HStack(spacing: NoopMetrics.gap) {
                        if let speed { stat(String(localized: "SPEED"), speed, tint: StrandPalette.effortColor) }
                        if let cadence { stat(String(localized: "CADENCE"), "\(cadence)/min", tint: StrandPalette.effortColor) }
                        if let power { stat(String(localized: "POWER"), "\(power) W", tint: StrandPalette.effortColor) }
                    }
                }
            }
            .staggeredAppear(index: 7)
        }
    }

    /// Compact sensor value used inside this leaf's shared panel, keeping its high-frequency updates
    /// isolated from the rest of the workout screen.
    private func stat(_ title: String, _ value: String, tint: Color = StrandPalette.textPrimary) -> some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space1) {
            Text(title)
                .font(StrandFont.overline).tracking(StrandFont.overlineTracking)
                .foregroundStyle(StrandPalette.textSecondary)
            Text(value)
                .font(StrandFont.number(26))
                .foregroundStyle(tint)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Live GPS distance + average pace on the active-workout screen, for distance sports (#1195). The main
/// gap this closes: the recorder already computes and publishes `distanceM` / `paceSecPerKm` on every
/// accepted fix, but they were only ever shown in the post-workout detail view — never live.
///
/// A standalone leaf that owns its OWN `@ObservedObject` on the recorder (the parent `LiveWorkoutView`
/// does not observe it), so a GPS fix re-renders only this card — not the HR hero / effort gauge above,
/// the same scroll-stutter isolation as `SensorRowIfPresent`. Self-gates to nothing until the first
/// accepted fix, so a denied-permission or GPS-less (Mac) session shows no empty card. Mirrors Android's
/// gated distance/pace row in `LiveWorkoutScreen`.
private struct DistancePaceRowIfPresent: View {
    @ObservedObject var recorder: GpsWorkoutRecorder
    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue
    @AppStorage(UnitPrefs.distanceSystemKey) private var distanceSystemRaw = ""
    private var distanceUnitSystem: UnitSystem {
        UnitPrefs.resolveDistance(
            system: UnitSystem(rawValue: unitSystemRaw) ?? .metric,
            override: distanceSystemRaw)
    }

    var body: some View {
        // `isRecording` is essential, not just `pointCount > 0`: the recorder is a single long-lived
        // object and `stop()` leaves `pointCount`/`distanceM` intact (only `start()` resets them, and it
        // runs solely for distance sports). Without the `isRecording` guard a non-GPS workout started
        // after a GPS one would show the previous session's stale distance. Together they mean "a GPS
        // recording is live AND has at least one accepted fix" — the Android `gpsEnabled && track` twin.
        if recorder.isRecording, recorder.pointCount > 0 {
            NoopCard(padding: NoopMetrics.cardInnerPadding, tint: StrandPalette.effortColor) {
                HStack(spacing: 0) {
                    // "Distance"/"Pace" are already localized (reused from the detail view); uppercased for
                    // the caps stat grid, exactly as the detail route stats do.
                    stat(String(localized: "Distance").uppercased(),
                         UnitFormatter.distanceFromMeters(recorder.distanceM, system: distanceUnitSystem))
                    statDivider
                    stat(String(localized: "Pace").uppercased(),
                         UnitFormatter.paceFromSecPerKm(recorder.paceSecPerKm, system: distanceUnitSystem))
                }
            }
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(spacing: NoopMetrics.space1) {
            Text(title)
                .font(StrandFont.overline).tracking(StrandFont.overlineTracking)
                .foregroundStyle(StrandPalette.textSecondary)
            Text(value)
                .font(StrandFont.number(28))
                .foregroundStyle(StrandPalette.effortColor)
                .lineLimit(1).minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity)
    }

    private var statDivider: some View {
        Rectangle().fill(StrandPalette.hairline).frame(width: 1, height: 48)
    }
}

/// While workout motion records, the live screen's hero and nearly all of it: the rep count of the set in
/// progress, huge, over a faded line of the strap's motion, with the exercise's name under it. Tapping the
/// name changes it. Before a set starts, a picture of a band stands in for the count. Shows `fallback`,
/// the usual time and heart-rate stack, when nothing is recording. Twin of Android's `WorkoutMotionHero`.
private struct WorkoutMotionHeroOr: View {
    @ObservedObject var recorder: WorkoutMotionRecorder
    let fallback: AnyView
    @ObservedObject private var library = ExerciseLibraryStore.shared
    @State private var naming = false

    var body: some View {
        if recorder.isRecording {
            VStack(spacing: NoopMetrics.space2) {
                if let set = recorder.currentSet {
                    Text("Set \(set.number)")
                        .textCase(.uppercase)
                        .font(StrandFont.overline).tracking(StrandFont.overlineTracking)
                        .foregroundStyle(StrandPalette.textSecondary)
                    Text(verbatim: "\(set.reps)")
                        .font(StrandFont.rounded(140, weight: .bold)).monospacedDigit()
                        .foregroundStyle(StrandPalette.textPrimary)
                        .contentTransition(.numericText())
                        .animation(.easeOut(duration: 0.2), value: set.reps)
                        .frame(maxWidth: .infinity)
                        .background {
                            if !recorder.envelope.isEmpty {
                                WorkoutMotionGraph(points: recorder.envelope,
                                                   capacity: WorkoutMotionRecorder.windowPoints)
                                    .frame(height: 96)
                                    .opacity(0.22)
                                    .accessibilityHidden(true)
                            }
                        }
                        .accessibilityLabel(Text("\(set.reps) reps"))
                    Button { naming = true } label: {
                        if let id = set.exerciseId {
                            Text(verbatim: library.name(of: id))
                                .font(StrandFont.title2)
                                .foregroundStyle(StrandPalette.accent)
                        } else {
                            Text("Tap to name")
                                .font(StrandFont.title2)
                                .foregroundStyle(StrandPalette.textSecondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .lineLimit(1).minimumScaleFactor(0.7)
                } else {
                    // A picture of a band stands in for the count until a set is detected.
                    Image("WorkoutBand")
                        .resizable()
                        .scaledToFit()
                        .frame(height: 180)
                        .padding(.vertical, NoopMetrics.space2)
                        .accessibilityHidden(true)
                    Group {
                        if recorder.finishedSets.isEmpty {
                            Text("Start moving")
                        } else {
                            Text("Ready for set \(recorder.finishedSets.count + 1)")
                        }
                    }
                    .font(StrandFont.title2)
                    .foregroundStyle(StrandPalette.textPrimary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, NoopMetrics.space6)
            .sheet(isPresented: $naming) {
                ExercisePickerSheet(entryId: nil, library: library) { recorder.nameCurrentSet($0) }
            }
        } else {
            fallback
        }
    }
}

/// Shows `content` only while workout motion is not recording. A leaf, so the parent never observes the
/// recorder.
private struct HiddenWhileMotionRecording: View {
    @ObservedObject var recorder: WorkoutMotionRecorder
    let content: AnyView

    var body: some View {
        if !recorder.isRecording { content }
    }
}

/// The live status of workout motion, as one pill above the workout controls: what the strap is picking
/// up right now, from waiting for data, through movement and analysing, to what the set looks like. While
/// a set is under way a trash button throws it away, for a set that was not one. Twin of Android's
/// `WorkoutStatusPill`.
private struct WorkoutStatusPillIfRecording: View {
    @ObservedObject var recorder: WorkoutMotionRecorder
    @ObservedObject private var library = ExerciseLibraryStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Low Power Mode and NOOP's own reduce-motion setting pose the working border still too.
    @ObservedObject private var motion = NoopMotionState.shared
    @State private var labelling: String?

    var body: some View {
        if recorder.isRecording {
            let phase = recorder.phase
            // A tap names the set: the one waiting for its label, or the one that just ended, to change what
            // it was saved as. A gesture rather than a Button, so the trash button inside the pill keeps
            // working while a set is under way.
            let target = Self.entryToName(phase, last: recorder.finishedSets.last)
            pill(phase)
                .contentShape(Rectangle())
                .onTapGesture { if let target { labelling = target } }
                .accessibilityAddTraits(target != nil ? .isButton : [])
                .sheet(isPresented: Binding(get: { labelling != nil }, set: { if !$0 { labelling = nil } })) {
                if let labelling { ExercisePickerSheet(entryId: labelling, library: library) }
            }
        }
    }

    private func pill(_ phase: WorkoutMotionRecorder.Phase) -> some View {
            HStack(spacing: NoopMetrics.space3) {
                Image(systemName: Self.symbol(phase))
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Self.tint(phase))
                    .frame(width: 44, height: 44)
                    .background(Self.tint(phase).opacity(0.16),
                                in: RoundedRectangle(cornerRadius: NoopMetrics.chipRadius, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    title(phase)
                        .font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.textPrimary)
                    Group {
                        switch phase {
                        case .setDone(_, let reps): Text("\(reps) reps")
                        case .unknown: Text("Label it when the set ends")
                        case .unlabelled(let number, _): Text("Tap to label set \(number)")
                        default: EmptyView()
                        }
                    }
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
                if recorder.currentSet != nil {
                    Button { recorder.discardCurrentSet() } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(StrandPalette.textSecondary)
                            .frame(width: 44, height: 44)
                            .background(StrandPalette.textPrimary.opacity(0.08),
                                        in: RoundedRectangle(cornerRadius: NoopMetrics.chipRadius, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Discard this set"))
                }
            }
            .padding(NoopMetrics.space2)
            .background {
                NoopPanelSurface(cornerRadius: NoopMetrics.chipRadius + NoopMetrics.space2, elevated: true)
            }
            .overlay {
                if Self.isWorking(phase) {
                    WorkingBorder(cornerRadius: NoopMetrics.chipRadius + NoopMetrics.space2,
                                  color: StrandPalette.accent, animated: !motion.poseStill(reduceMotion))
                    .id(motion.poseStill(reduceMotion))
                }
            }
            .animation(.easeOut(duration: 0.2), value: phase)
            .accessibilityElement(children: .contain)
            .padding(.horizontal, NoopMetrics.space4)
            .padding(.top, NoopMetrics.space2)
    }

    /// The saved set a tap on the pill names, if any.
    private static func entryToName(_ phase: WorkoutMotionRecorder.Phase,
                                    last: WorkoutMotionRecorder.TrackedSet?) -> String? {
        switch phase {
        case .unlabelled(_, let id): return id
        case .setDone: return last?.libraryId
        default: return nil
        }
    }

    @ViewBuilder private func title(_ phase: WorkoutMotionRecorder.Phase) -> some View {
        switch phase {
        case .waiting: Text("Waiting for motion from your strap")
        case .ready:
            if recorder.finishedSets.isEmpty { Text("Waiting for your first set") } else { Text("Waiting for your next set") }
        case .movement: Text("Movement detected…")
        case .analyzing: Text("Analyzing…")
        // The name is on the hero, where a tap changes it; the pill only says which set is running.
        case .likely: Text("Set \(recorder.currentSet?.number ?? recorder.finishedSets.count + 1)")
        case .unknown, .unlabelled: Text("Couldn't detect")
        case .setDone(let number, _): Text("Set \(number) done")
        }
    }

    private static func isWorking(_ phase: WorkoutMotionRecorder.Phase) -> Bool {
        switch phase {
        case .movement, .analyzing, .likely: return true
        default: return false
        }
    }

    private static func symbol(_ phase: WorkoutMotionRecorder.Phase) -> String {
        switch phase {
        case .waiting: return "antenna.radiowaves.left.and.right"
        case .ready: return "figure.strengthtraining.traditional"
        case .movement: return "waveform.path"
        case .analyzing: return "sparkles"
        case .likely: return "checkmark.seal.fill"
        case .unknown, .unlabelled: return "questionmark.circle"
        case .setDone: return "checkmark.circle.fill"
        }
    }

    private static func tint(_ phase: WorkoutMotionRecorder.Phase) -> Color {
        switch phase {
        case .waiting, .ready: return StrandPalette.textSecondary
        case .movement, .analyzing, .likely, .unknown, .unlabelled: return StrandPalette.accent
        case .setDone: return StrandPalette.statusPositive
        }
    }
}

/// A border that sweeps a bright arc around the pill while the detector is working. Static when the
/// quiet-motion gate is on; the caller rebuilds it when the gate changes so a running sweep stops.
private struct WorkingBorder: View {
    let cornerRadius: CGFloat
    let color: Color
    let animated: Bool
    @State private var angle = 0.0

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(
                AngularGradient(colors: [color.opacity(0.05), color.opacity(0.9), color.opacity(0.05)],
                                center: .center, angle: .degrees(angle)),
                lineWidth: 1.5)
            .onAppear {
                guard animated else { return }
                withAnimation(.linear(duration: 2.4).repeatForever(autoreverses: false)) { angle = 360 }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Re-arms the strap's raw stream after a reconnect while workout motion records. Draws nothing; it is
/// its own leaf because it, and not the parent, observes `LiveState`. Twin of Android's
/// `WorkoutMotionResume`.
private struct WorkoutMotionResume: View {
    @ObservedObject var recorder: WorkoutMotionRecorder
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .onAppear { recorder.resumeIfNeeded(ble: model.ble, bonded: live.bonded) }
            .onChangeCompat(of: live.bonded) { bonded in
                recorder.resumeIfNeeded(ble: model.ble, bonded: bonded)
            }
    }
}

/// While workout motion records, the sets finished so far in a card: each set's exercise, reps and time.
/// Tapping a set renames it. Renders nothing until the first set ends. Twin of Android's
/// `WorkoutSetsList`.
private struct WorkoutSetsListIfRecording: View {
    @ObservedObject var recorder: WorkoutMotionRecorder
    @ObservedObject private var library = ExerciseLibraryStore.shared

    var body: some View {
        if recorder.isRecording, !recorder.finishedSets.isEmpty {
            NoopCard(padding: NoopMetrics.cardInnerPadding) {
                WorkoutFinishedSets(sets: recorder.finishedSets, library: library)
            }
        }
    }
}

/// A finished workout's exercise log for its detail screen: the sets recorded while it ran, laid out as on
/// the live screen, each still tappable to rename. Twin of Android's `WorkoutExerciseLog`.
struct WorkoutExerciseLog: View {
    let entries: [ExerciseLibrary.Entry]
    let library: ExerciseLibraryStore

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            SectionHeader("Exercises")
            NoopCard(padding: NoopMetrics.cardInnerPadding) {
                WorkoutFinishedSets(sets: entries.enumerated().map { index, entry in
                    WorkoutMotionRecorder.TrackedSet(number: index + 1, reps: entry.reps, startMs: entry.startMs,
                                                     endMs: entry.endMs, libraryId: entry.id)
                }, library: library)
            }
        }
    }
}

/// The sets this workout has finished, grouped by exercise: back-to-back sets of one exercise share a
/// block under its name, and each row is that exercise's set number, reps, time and a done check. Tapping
/// the name renames every set in the block; tapping a row renames that set. Twin of Android's
/// `WorkoutFinishedSets`.
private struct WorkoutFinishedSets: View {
    let sets: [WorkoutMotionRecorder.TrackedSet]
    @ObservedObject var library: ExerciseLibraryStore
    @State private var naming: [String]?

    private struct Block: Identifiable {
        let id: Int
        let exerciseId: String?
        var sets: [WorkoutMotionRecorder.TrackedSet]
    }

    /// What a set is saved as: its library entry, which a rename changes, or the live name when the set
    /// was too short to save.
    private func savedName(_ set: WorkoutMotionRecorder.TrackedSet) -> String? {
        if let id = set.libraryId { return library.entry(id)?.exerciseId }
        return set.exerciseId
    }

    private var blocks: [Block] {
        var out: [Block] = []
        for set in sets {
            let name = savedName(set)
            if let last = out.indices.last, out[last].exerciseId == name, name != nil {
                out[last].sets.append(set)
            } else {
                out.append(Block(id: set.number, exerciseId: name, sets: [set]))
            }
        }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.sectionSpacing) {
            ForEach(blocks) { block in
                blockView(block)
            }
        }
        .sheet(isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
            if let ids = naming {
                if ids.count == 1 {
                    ExercisePickerSheet(entryId: ids[0], library: library)
                } else {
                    ExercisePickerSheet(entryId: nil, library: library) { exerciseId in
                        for id in ids { library.name(id, as: exerciseId) }
                    }
                }
            }
        }
    }

    @ViewBuilder private func blockView(_ block: Block) -> some View {
        let ids = block.sets.compactMap(\.libraryId)
        VStack(alignment: .leading, spacing: NoopMetrics.space2) {
            Button { naming = ids } label: {
                Group {
                    if let id = block.exerciseId {
                        Text(verbatim: library.name(of: id)).foregroundStyle(StrandPalette.accent)
                    } else {
                        Text("Tap to name").foregroundStyle(StrandPalette.textSecondary)
                    }
                }
                .font(StrandFont.headline)
                .lineLimit(1)
            }
            .buttonStyle(.plain)
            .disabled(ids.isEmpty)
            HStack {
                Text("SET").frame(width: 40, alignment: .leading)
                Spacer()
                Text("REPS").frame(width: 56, alignment: .trailing)
                Text("TIME").frame(width: 56, alignment: .trailing)
                Color.clear.frame(width: 28, height: 1)
            }
            .font(StrandFont.overline).tracking(StrandFont.overlineTracking)
            .foregroundStyle(StrandPalette.textTertiary)
            ForEach(Array(block.sets.enumerated()), id: \.element.number) { index, set in
                let seconds = max(0, Int(((set.endMs ?? set.startMs) - set.startMs) / 1000))
                Button { if let id = set.libraryId { naming = [id] } } label: {
                    HStack {
                        Text(verbatim: "\(index + 1)").frame(width: 40, alignment: .leading)
                            .foregroundStyle(StrandPalette.textPrimary)
                        Spacer()
                        Text(verbatim: "\(set.reps)").frame(width: 56, alignment: .trailing)
                            .foregroundStyle(StrandPalette.textPrimary)
                        Text(ActiveWorkoutClock.clock(seconds)).frame(width: 56, alignment: .trailing)
                            .foregroundStyle(StrandPalette.textSecondary)
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(StrandPalette.statusPositive)
                            .frame(width: 28, alignment: .trailing)
                    }
                    .font(StrandFont.subhead).monospacedDigit()
                    .padding(.vertical, NoopMetrics.space2)
                    .padding(.horizontal, NoopMetrics.space2)
                    .background(StrandPalette.statusPositive.opacity(0.10),
                                in: RoundedRectangle(cornerRadius: NoopMetrics.chipRadius, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(set.libraryId == nil)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// A line over the motion envelope, newest point at the right edge. The vertical scale has a floor of
/// 0.5 g so a still strap draws a flat line along the bottom instead of magnified noise.
private struct WorkoutMotionGraph: View {
    let points: [Double]
    let capacity: Int

    var body: some View {
        Canvas { context, size in
            guard points.count > 1, capacity > 1 else { return }
            let top = max(0.5, points.max() ?? 0)
            let step = size.width / CGFloat(capacity - 1)
            let start = CGFloat(capacity - points.count) * step
            var path = Path()
            for (index, value) in points.enumerated() {
                let point = CGPoint(x: start + CGFloat(index) * step,
                                    y: size.height * (1 - CGFloat(min(value, top) / top)))
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            context.stroke(path, with: .color(StrandPalette.accent),
                           style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
    }
}
