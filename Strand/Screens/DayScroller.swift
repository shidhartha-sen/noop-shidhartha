import SwiftUI
import StrandDesign

/// A strip of day pills that scrolls like a picker wheel: it follows the finger, coasts, and settles
/// with one pill under the marker at its centre. The pill under the marker is the selected day, so the
/// highlight moves while the strip scrolls and each day that passes the marker plays a selection tick;
/// where the strip will land is always the highlighted pill. Tapping a pill scrolls it to the marker.
///
/// Fitness and Journal both use it, so the two pages pick a day the same way. Android's twin is
/// `DayScroller` in `com.noop.ui`.
struct DayScroller: View {
    /// One pill. `id` is the day's `yyyy-MM-dd` key.
    struct Day: Identifiable, Equatable {
        enum Mark: Equatable {
            /// A workout that day (Fitness).
            case active
            /// No workout that day (Fitness).
            case rest
            /// At least one journal answer that day (Journal).
            case logged
            /// No journal answer yet (Journal).
            case open
        }

        let id: String
        /// The short weekday, e.g. "M".
        let letter: String
        let dayOfMonth: Int
        let mark: Mark
        /// A day that cannot have anything on it yet, drawn faded.
        var dimmed = false
        let accessibilityLabel: String
    }

    /// Oldest first.
    let days: [Day]
    @Binding var selection: String

    static let pillWidth: CGFloat = 40
    private static let pillSpacing: CGFloat = NoopMetrics.space2

    /// The pill under the marker, as the scroll view reports it while scrolling.
    @State private var centered: String?
    @State private var width: CGFloat = 0

    init(days: [Day], selection: Binding<String>) {
        self.days = days
        self._selection = selection
        self._centered = State(initialValue: selection.wrappedValue)
    }

    var body: some View {
        VStack(spacing: NoopMetrics.space1) {
            // The landing marker: whatever sits under it when the strip stops is the selected day.
            Image(systemName: "arrowtriangle.down.fill")
                .font(StrandFont.caption.weight(.bold))
                .foregroundStyle(StrandPalette.effortColor)
                .accessibilityHidden(true)
            strip
                .background {
                    GeometryReader { geo in
                        Color.clear
                            .onAppear { width = geo.size.width }
                            .onChangeCompat(of: geo.size.width) { width = $0 }
                    }
                }
                // Fade the ends so the strip reads as something that keeps going.
                .mask {
                    LinearGradient(stops: [.init(color: .clear, location: 0),
                                           .init(color: .black, location: 0.12),
                                           .init(color: .black, location: 0.88),
                                           .init(color: .clear, location: 1)],
                                   startPoint: .leading, endPoint: .trailing)
                }
        }
    }

    /// Side margins that let the first and last pill reach the centre.
    private var inset: CGFloat { max(0, (width - Self.pillWidth) / 2) }

    @ViewBuilder private var strip: some View {
        if #available(iOS 17.0, macOS 14.0, *) {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: Self.pillSpacing) {
                    ForEach(days) { day in
                        pillButton(day, highlighted: day.id == (centered ?? selection))
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, inset, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $centered, anchor: .center)
            .sensoryFeedback(.selection, trigger: centered)
            .onChange(of: centered) { _, new in
                if let new, new != selection { selection = new }
            }
            .onChange(of: selection) { _, new in
                if new != centered { withAnimation(.snappy) { centered = new } }
            }
        } else {
            // macOS 13: no scroll-position binding, so the strip scrolls freely and a tap picks the day.
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Self.pillSpacing) {
                        ForEach(days) { day in
                            pillButton(day, highlighted: day.id == selection).id(day.id)
                        }
                    }
                    .padding(.horizontal, inset)
                }
                .onAppear { DispatchQueue.main.async { proxy.scrollTo(selection, anchor: .center) } }
                .onChangeCompat(of: selection) { new in
                    withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(new, anchor: .center) }
                }
            }
        }
    }

    private func pillButton(_ day: Day, highlighted: Bool) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.25)) { selection = day.id }
        } label: {
            pill(day, highlighted: highlighted)
        }
        // Plain, not tapButtonStyle: the strip's own selection tick is the feedback, and a press haptic
        // on top of it would buzz twice for one tap.
        .buttonStyle(.plain)
        .accessibilityLabel(day.accessibilityLabel)
        .accessibilityAddTraits(highlighted ? .isSelected : [])
    }

    private func pill(_ day: Day, highlighted: Bool) -> some View {
        VStack(spacing: NoopMetrics.space1) {
            Text(day.letter)
                .font(StrandFont.caption)
                .foregroundStyle(StrandPalette.textTertiary)
            Text("\(day.dayOfMonth)")
                .font(StrandFont.subhead.weight(.semibold).monospacedDigit())
                .foregroundStyle(day.dimmed ? StrandPalette.textTertiary : StrandPalette.textPrimary)
            mark(day.mark)
                .frame(width: 20, height: 20)
        }
        .padding(.vertical, NoopMetrics.space2)
        .frame(width: Self.pillWidth)
        .background(Capsule().fill(highlighted ? StrandPalette.surfaceRaised : StrandPalette.cardFlat))
        .overlay(Capsule().strokeBorder(highlighted ? StrandPalette.hairlineStrong : .clear, lineWidth: 1))
        .opacity(day.dimmed ? 0.6 : 1)
        .contentShape(Capsule())
    }

    @ViewBuilder private func mark(_ mark: Day.Mark) -> some View {
        switch mark {
        case .active:
            ZStack {
                Circle().fill(StrandPalette.effortColor.opacity(0.18))
                Image(systemName: "figure.run")
                    .font(StrandFont.caption.weight(.semibold))
                    .foregroundStyle(StrandPalette.effortColor)
            }
        case .rest:
            ZStack {
                Circle().strokeBorder(StrandPalette.hairlineStrong, style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5]))
                Image(systemName: "zzz")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(StrandPalette.textTertiary)
            }
        case .logged:
            ZStack {
                Circle().fill(StrandPalette.accent)
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(StrandPalette.surfaceBase)
            }
        case .open:
            Circle().strokeBorder(StrandPalette.hairline, lineWidth: 1.5)
        }
    }
}
