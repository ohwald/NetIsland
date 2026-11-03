import SwiftUI

/// Settings > Appearance: the accent color. Light and dark mode follow the Mac.
struct AppearanceSettings: View {
    @Bindable private var store = ThemeStore.shared

    var body: some View {
        Section {
            AccentPreview()
                .padding(.vertical, Space.xs)
            LabeledContent("Accent color") {
                VStack(alignment: .trailing, spacing: Space.xs) {
                    HStack(spacing: Space.sm) {
                        ForEach(Theme.all) { theme in
                            AccentSwatch(theme: theme, selected: store.themeID == theme.id) {
                                store.themeID = theme.id
                            }
                        }
                    }
                    Text(store.theme.name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// The island in the chosen accent: the collapsed black island with its
/// speed readout and the graph line tinted with the accent. Drawn, not real
/// controls: the preview is a picture, so it never grays out.
private struct AccentPreview: View {
    private let shape = RoundedRectangle(cornerRadius: Radius.md, style: .continuous)

    var body: some View {
        VStack(spacing: Space.md) {
            ZStack {
                UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: Radius.islandBottom,
                                       bottomTrailingRadius: Radius.islandBottom, topTrailingRadius: 0)
                    .fill(Surface.island)
                HStack(spacing: Space.sm) {
                    Text("↓").foregroundStyle(Surface.islandSecondary)
                    Text("18.4")
                    Text("↑").foregroundStyle(Surface.islandSecondary)
                    Text("1.2")
                    Text("MB/s").foregroundStyle(Surface.islandSecondary)
                }
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(Surface.islandText)
            }
            .frame(width: 220, height: 40)
            HStack(spacing: Space.sm) {
                Circle().fill(Palette.accentText).frame(width: 8, height: 8)
                Capsule().fill(Palette.accent).frame(height: Space.xs)
                Circle().fill(Palette.accentText).frame(width: 8, height: 8)
            }
        }
        .padding(Space.lg)
        .frame(maxWidth: .infinity)
        .background(.background, in: shape)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.separator, lineWidth: 1))
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview of the accent color on the island")
    }
}

/// One color dot, like the accent row in System Settings.
private struct AccentSwatch: View {
    let theme: Theme
    let selected: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            Circle()
                .fill(fill)
                .frame(width: 16, height: 16)
                .overlay {
                    if selected {
                        Circle().fill(theme.onAccent).frame(width: 6, height: 6) // grid: ok
                    }
                }
                .overlay(Circle().strokeBorder(.primary.opacity(0.15), lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(theme.name)
        .accessibilityLabel(theme.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var fill: AnyShapeStyle {
        if let tint = theme.tint {
            AnyShapeStyle(tint)
        } else {
            AnyShapeStyle(AngularGradient(colors: [.red, .orange, .yellow, .green, .blue, .purple, .pink, .red],
                                          center: .center))
        }
    }
}
