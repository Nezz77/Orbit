import SwiftUI

extension Color {
    static let ink = Color(red: 0.069, green: 0.071, blue: 0.085)
    static let orbitAccent = Color.adaptive(light: (0.34, 0.27, 0.82), dark: (0.68, 0.61, 1))
    static let orbitCyan = Color.adaptive(light: (0.00, 0.44, 0.51), dark: (0.37, 0.86, 0.93))
    static let orbitAmber = Color.adaptive(light: (0.55, 0.35, 0.02), dark: (1, 0.73, 0.43))
    static let orbitMint = Color.adaptive(light: (0.08, 0.43, 0.29), dark: (0.49, 0.88, 0.68))
    static let orbitBlue = Color.adaptive(light: (0.12, 0.38, 0.73), dark: (0.53, 0.74, 1))

    private static func adaptive(
        light: (CGFloat, CGFloat, CGFloat),
        dark: (CGFloat, CGFloat, CGFloat)
    ) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
        })
    }
}

struct OrbitBackdrop: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        (scheme == .dark ? Color.ink : Color(nsColor: .windowBackgroundColor))
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

struct OrbitMark: View {
    var size: CGFloat = 34

    var body: some View {
        Image("OrbitBrand")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct OrbitIcon: View {
    let name: String
    let color: Color
    var size: CGFloat = 37

    var body: some View {
        Image(systemName: name)
            .font(.system(size: size * 0.43, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: size * 0.29))
            .accessibilityHidden(true)
    }
}

extension EnvironmentValues {
    @Entry var workspaceSize = CGSize(width: 1120, height: 748)
}

// Change the layout without replacing the controls, text selections or keyboard focus.
struct OrbitStack<Content: View>: View {
    @Environment(\.workspaceSize) private var size
    var below: CGFloat = 800
    var spacing: CGFloat = 16
    var rowSpacing: CGFloat = 12
    var alignment: VerticalAlignment = .center
    @ViewBuilder var content: Content

    var body: some View {
        let layout = size.width < below
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: rowSpacing))
            : AnyLayout(HStackLayout(alignment: alignment, spacing: spacing))
        layout { content }
    }
}

/// Keep groups of buttons and switches intact, wrapping between controls.
struct OrbitWrap: Layout {
    var spacing: CGFloat = 12
    var rowSpacing: CGFloat = 10

    private func layout(width: CGFloat, subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var height: CGFloat = 0
        var used: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                y += height + rowSpacing
                height = 0
                x = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            height = max(height, size.height)
            used = max(used, x + size.width)
            x += size.width + spacing
        }
        return (CGSize(width: used, height: y + height), frames)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        layout(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = layout(width: bounds.width, subviews: subviews)
        for (view, frame) in zip(subviews, result.frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       proposal: ProposedViewSize(frame.size))
        }
    }
}

struct WorkspaceHeader<Action: View>: View {
    @Environment(\.workspaceSize) private var size
    let title: String
    var subtitle: String?
    @ViewBuilder var action: Action

    var body: some View {
        OrbitStack(below: 740, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.system(size: size.width < 740 ? 27 : 33, weight: .semibold))
                    .tracking(-1.05)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 10) { action }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension WorkspaceHeader where Action == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

struct OrbitCard<Content: View>: View {
    var padding: CGFloat = 18
    var interactive: Bool = false
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(interactive ? .regular.interactive() : .regular, in: .rect(cornerRadius: 19))
    }
}

struct OrbitSectionTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 15, weight: .semibold))
            .accessibilityAddTraits(.isHeader)
    }
}

struct OrbitEmptyState: View {
    let symbol: String
    let title: String
    let message: String
    var tint: Color = .orbitAccent

    var body: some View {
        VStack(spacing: 10) {
            OrbitIcon(name: symbol, color: tint, size: 48)
            Text(title)
                .font(.system(size: 15, weight: .semibold))
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 285)
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: 174)
    }
}

struct WorkspaceScroll<Content: View>: View {
    @Environment(\.workspaceSize) private var size
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: size.width < 740 ? 14 : 22) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, size.width < 740 ? 14 : 30)
            .padding(.top, size.width < 740 ? 10 : 20)
            .padding(.bottom, 30)
            .frame(maxWidth: .infinity)
        }
    }
}
