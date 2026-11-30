import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - BrandMark — the NOOP logo mark
//
// 2026-11-29: the app's logo is the blue open ring with a white core (`Resources/NoopLogo.png`, a
// transparent cut-out of the app-icon artwork). This view shows it at any size, for onboarding,
// "about", the sidebar, reports and empty states. It used to draw a navy tile with a gold ring in code.

/// The NOOP logo artwork, loaded once from the package bundle. A loose PNG rather than an asset catalog
/// so it also loads under `swift test`, which does not compile asset catalogs.
public enum NoopLogo {
    public static let image: Image? = {
        guard let url = Bundle.module.url(forResource: "NoopLogo", withExtension: "png") else { return nil }
        #if canImport(UIKit)
        return UIImage(contentsOfFile: url.path).map { Image(uiImage: $0) }
        #elseif canImport(AppKit)
        return NSImage(contentsOf: url).map { Image(nsImage: $0) }
        #else
        return nil
        #endif
    }()
}

public struct BrandMark: View {

    /// Edge length of the square mark.
    public var size: CGFloat

    public init(size: CGFloat = 120) {
        self.size = size
    }

    public var body: some View {
        Group {
            if let logo = NoopLogo.image {
                logo.resizable().interpolation(.high).scaledToFit()
            } else {
                // Only if the bundle resource were missing: a plain ring and core in the logo colours.
                ZStack {
                    Circle().trim(from: 0, to: 0.8)
                        .stroke(StrandPalette.accent, style: StrokeStyle(lineWidth: size * 0.16, lineCap: .round))
                        .rotationEffect(.degrees(-60))
                        .padding(size * 0.12)
                    Circle().fill(Color.white).frame(width: size * 0.26, height: size * 0.26)
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("NOOP"))
        .accessibilityAddTraits(.isImage)
    }
}

#if DEBUG
#Preview("BrandMark — sizes") {
    VStack(spacing: 40) {
        BrandMark(size: 120)
        HStack(spacing: 28) {
            BrandMark(size: 72)
            BrandMark(size: 44)
            BrandMark(size: 28)
        }
    }
    .padding(48)
    .frame(width: 420, height: 460)
    .background(StrandPalette.surfaceBase)
    .preferredColorScheme(.dark)
}
#endif
