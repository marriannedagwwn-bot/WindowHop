import AppKit
import SwiftUI

/// Recreate the sliding layer when filtering or presentation geometry changes.
/// Ordinary selection changes keep its identity, preserving spring velocity.
struct SwitcherSelectionLayoutID: Hashable {
    let windowIDs: [String]
    let style: String
    let searchActive: Bool
    let cornerRadius: CGFloat
    let geometry: [CGFloat]

    init(windowIDs: [String], style: String, searchActive: Bool,
         cornerRadius: CGFloat, frames: [CGRect]) {
        self.windowIDs = windowIDs
        self.style = style
        self.searchActive = searchActive
        self.cornerRadius = cornerRadius
        geometry = frames.flatMap { [$0.minX, $0.minY, $0.width, $0.height] }
    }
}

/// Neutral, live Liquid Glass material with a crisp top-lit specular rim.
/// The active layer is denser and gently elevated; transparency is replaced
/// only when the user's accessibility setting asks so.
struct SwitcherSelectionBackdrop: View {
    let cornerRadius: CGFloat
    let isDark: Bool
    let selected: Bool
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            if reduceTransparency {
                shape.fill(Color(nsColor: .windowBackgroundColor))
            } else if selected {
                shape.fill(.thickMaterial)
            } else {
                shape.fill(.ultraThinMaterial).opacity(0.45)
            }
            shape.fill(tint)
            shape.strokeBorder(borderGradient, lineWidth: contrast == .increased ? 1.5 : (selected ? 1.0 : 0.7))
        }
        .shadow(color: .black.opacity(selected ? (isDark ? 0.28 : 0.12) : 0), radius: selected ? 8 : 0, y: selected ? 3 : 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var tint: Color {
        if selected {
            return isDark ? .white.opacity(contrast == .increased ? 0.22 : 0.11) :
                .white.opacity(contrast == .increased ? 0.50 : 0.38)
        }
        return isDark ? .white.opacity(0.03) : .black.opacity(0.025)
    }

    private var borderGradient: LinearGradient {
        if contrast == .increased {
            let color = isDark ? Color.white.opacity(0.70) : Color.black.opacity(0.58)
            return LinearGradient(colors: [color, color], startPoint: .top, endPoint: .bottom)
        }
        if selected {
            let top = isDark ? Color.white.opacity(0.36) : Color.white.opacity(0.85)
            let bottom = isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.14)
            return LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
        }
        let edge = isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.06)
        return LinearGradient(colors: [edge, edge.opacity(0.5)], startPoint: .top, endPoint: .bottom)
    }
}

/// Top-lit 1px specular rim for floating Liquid Glass panels.
struct GlassPanelBorder: View {
    let cornerRadius: CGFloat
    let isDark: Bool
    var circular: Bool = true
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let style: RoundedCornerStyle = circular ? .circular : .continuous
        let top = contrast == .increased
            ? (isDark ? Color.white.opacity(0.55) : Color.black.opacity(0.42))
            : (isDark ? Color.white.opacity(0.24) : Color.white.opacity(0.80))
        let bottom = contrast == .increased
            ? (isDark ? Color.white.opacity(0.35) : Color.black.opacity(0.30))
            : (isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.12))
        RoundedRectangle(cornerRadius: cornerRadius, style: style)
            .strokeBorder(LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom),
                          lineWidth: contrast == .increased ? 1.2 : 1.0)
            .allowsHitTesting(false)
    }
}

/// Tactile macOS keycap badge shared across switcher, clipboard, and legend bars.
struct KeycapBadge: View {
    let text: String
    var isDark: Bool = true
    var size: CGFloat = 11
    var highlighted: Bool = false

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .medium, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(highlighted ? .primary : .secondary)
            .padding(.horizontal, text.count <= 1 ? 5.5 : 6.5)
            .frame(minWidth: size + 9, minHeight: size + 8)
            .background(
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .fill(isDark ? Color.white.opacity(highlighted ? 0.14 : 0.08)
                                 : Color.black.opacity(highlighted ? 0.09 : 0.055))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .strokeBorder(isDark ? Color.white.opacity(highlighted ? 0.22 : 0.13)
                                         : Color.black.opacity(highlighted ? 0.15 : 0.10),
                                  lineWidth: 0.6)
            )
    }
}
