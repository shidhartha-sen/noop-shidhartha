import SwiftUI

// MARK: - Soft scroll edges
//
// Content in a scrolling list dissolves where it meets the top and bottom of its space instead of
// being cut off by a hard line. On iOS 26 the system's own soft scroll edge effect (the blur Apple
// draws under bars) is switched on as well. Android twin: `Modifier.scrollEdgeFade` (Components.kt).

public extension View {
    /// Fade this scroll view's content out over `top` and `bottom` points at its ends. With
    /// `ignoresSafeArea` (the default, for full-screen scrolls) the fade sits at the physical screen
    /// edges, under the status bar and the tab bar; without it, at the view's own edges (a list inside
    /// a panel). Only the content fades: apply it to the scroll view before its background.
    func scrollEdgeFade(top: CGFloat = 56, bottom: CGFloat = 40, ignoresSafeArea: Bool = true) -> some View {
        self
            .mask {
                ScrollEdgeFadeMask(top: top, bottom: bottom)
                    .ignoresSafeArea(edges: ignoresSafeArea ? .all : [])
            }
            .softScrollEdges()
    }

    /// iOS 26's own soft scroll edge effect on every edge; nothing elsewhere.
    @ViewBuilder
    private func softScrollEdges() -> some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            self.scrollEdgeEffectStyle(.soft, for: .all)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

/// Opaque in the middle, fading to clear over `top` and `bottom` points at the ends (a mask: only its
/// alpha matters).
private struct ScrollEdgeFadeMask: View {
    let top: CGFloat
    let bottom: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                .frame(height: top)
            Rectangle().fill(.black)
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: bottom)
        }
    }
}
