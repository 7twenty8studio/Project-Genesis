import SwiftUI

/// A supporter's seal: gold for Founders, copper for Supporters (VRS-26).
struct SupporterSeal: View {
    let level: SupporterLevel
    var size: CGFloat = 20

    var body: some View {
        Image(level.sealImage)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityLabel(level.title)
            .accessibilityIdentifier("supporter.seal.\(level.rawValue)")
    }
}

/// The seals a supporter shows, side by side, gold first (a Founder who
/// also tipped may show both).
struct SupporterSeals: View {
    let levels: [SupporterLevel]
    var size: CGFloat = 20

    var body: some View {
        HStack(spacing: max(2, size * 0.15)) {
            ForEach(levels, id: \.self) { level in
                SupporterSeal(level: level, size: size)
            }
        }
    }
}

/// The small gold seal on Leather Bound's swatch while it's locked: it comes
/// with the Founder's pass, not Premium.
struct FounderBadge: View {
    var body: some View {
        Image(SupporterLevel.founder.sealImage)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: 16, height: 16)
            .accessibilityLabel("For Founders")
    }
}
