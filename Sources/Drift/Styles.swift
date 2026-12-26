import SwiftUI

extension Color {
    static let ink = Color(red: 0.069, green: 0.071, blue: 0.085)
    static let raised = Color.white.opacity(0.056)
    static let line = Color.white.opacity(0.092)
    static let soft = Color(red: 0.65, green: 0.65, blue: 0.70)
    static let lavender = Color(red: 0.732, green: 0.67, blue: 1)
    static let lilac = Color(red: 0.676, green: 0.59, blue: 1)
}

struct DriftMark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for y in [0.0, 0.238, 0.476] {
            path.move(to: CGPoint(x: 0.055, y: 0.394 + y))
            path.addCurve(to: CGPoint(x: 0.945, y: 0.128 + y),
                          control1: CGPoint(x: 0.36, y: -0.112 + y), control2: CGPoint(x: 0.61, y: 0.521 + y))
        }
        return path.applying(.init(scaleX: rect.width, y: rect.height))
    }
}

struct SoftButton: ButtonStyle {
    var primary = false
    var radius: CGFloat = 10
    @Environment(\.isEnabled) var enabled
    @State private var hovered = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(primary ? Color(red: 0.12, green: 0.084, blue: 0.207) : Color.white)
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(primary ? Color.lavender : Color.raised)
                    .overlay {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(Color.white.opacity(hovered ? 0.11 : 0))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.line)
                    }
            }
            .opacity(!enabled ? 0.45 : configuration.isPressed ? 0.68 : 1)
            .contentShape(RoundedRectangle(cornerRadius: radius))
            .onHover { hovered = $0 }
    }
}

struct Heart: View {
    @ObservedObject var model: DriftModel
    let item: Wallpaper
    var size: CGFloat = 18
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var active: Bool { model.library.favorites.contains(item.id) }
    var body: some View {
        Button { model.favorite(item) } label: {
            Image(systemName: "heart")
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(active ? Color.pink : .white.opacity(0.88))
                .overlay {
                    Image(systemName: "heart.fill")
                        .font(.system(size: size, weight: .medium))
                        .foregroundStyle(.pink.gradient)
                        .mask {
                            Circle().scaleEffect(1.7)
                                .offset(y: active ? 0 : size * 1.6)
                        }
                }
                .animation(reduced ? nil : .easeInOut(duration: 0.28), value: active)
                .keyframeAnimator(initialValue: 1.0, trigger: active) { [reduced] icon, scale in
                    icon.scaleEffect(reduced ? 1 : scale)
                } keyframes: { _ in
                    LinearKeyframe(0.88, duration: 0.07)
                    SpringKeyframe(1.18, duration: 0.14)
                    SpringKeyframe(1, duration: 0.2)
                }
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(active ? "Remove from Favorites" : "Add to Favorites")
        .accessibilityLabel(active ? "Remove from Favorites" : "Add to Favorites")
    }
}

struct Rule: View {
    var body: some View { Rectangle().fill(Color.line).frame(height: 1) }
}
