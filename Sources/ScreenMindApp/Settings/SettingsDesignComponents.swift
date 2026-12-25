import ScreenMindCore
import SwiftUI

/// Shared visual design primitives for all 11 Preferences tabs, supporting all 5 built-in themes
/// (Apple Monochrome, Citrus Frost, Liquid Crystal Glass, Mist Frosted Light, Obsidian Smoked Glass)
/// with semantic glass tokens, high-contrast foregrounds, and zero stray system blue.

struct SettingsPaneHeader: View {
    let icon: String
    let title: String
    let subtitle: String
    let palette: ThemePalette

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(palette.textPrimaryColor)
                .frame(width: 32, height: 32)
                .background(palette.cardSurfaceColor)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(palette.cardBorderColor, lineWidth: 1)
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimaryColor)
                    .glassTextShadow(palette)
                Text(subtitle)
                    .font(.system(size: 11.8))
                    .foregroundStyle(palette.textSecondaryColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct SettingsSectionLabel: View {
    let text: String
    let palette: ThemePalette

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(palette.textTertiaryColor)
            .padding(.leading, 4)
            .padding(.bottom, -6)
    }
}

/// Crisp 1pt semantic hairline inside settings cards, replacing opaque system `Divider()` across all 5 themes.
struct SettingsCardDivider: View {
    let palette: ThemePalette

    var body: some View {
        Rectangle()
            .fill(palette.subtleBorderColor)
            .frame(height: 1)
    }
}

struct SettingsGroupedCard<Content: View>: View {
    let palette: ThemePalette
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        VStack(alignment: .leading, spacing: 4) {
            content()
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.cardSurfaceColor)
        .clipShape(shape)
        .overlay(
            shape.stroke(palette.cardBorderColor, lineWidth: 1)
        )
    }
}

/// Crisp, pure-SwiftUI capsule switch immune to macOS `NSSwitch` thumb-missing glitches over
/// `NSVisualEffectView` glass backdrops, with uniform 38×22pt proportions across all Settings panes.
struct ThemedSwitchToggleStyle: ToggleStyle {
    let palette: ThemePalette

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.label
            Button {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                    configuration.isOn.toggle()
                }
            } label: {
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule(style: .continuous)
                        .fill(
                            configuration.isOn
                                ? palette.accentPrimaryColor
                                : (palette.isDarkSurface ? Color.white.opacity(0.20) : Color.black.opacity(0.16))
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .stroke(
                                    configuration.isOn
                                        ? palette.accentPrimaryColor.opacity(0.25)
                                        : palette.subtleBorderColor,
                                    lineWidth: 0.6
                                )
                        )
                    Circle()
                        .fill(Color.white)
                        .frame(width: 18, height: 18)
                        .shadow(color: Color.black.opacity(0.18), radius: 1.5, x: 0, y: 0.8)
                        .padding(2)
                }
                .frame(width: 38, height: 22)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }
}

struct SettingsToggleRow: View {
    let title: String
    let subtitle: String
    let palette: ThemePalette
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.8))
                    .foregroundStyle(palette.textPrimaryColor)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .font(.system(size: 11.2))
                    .foregroundStyle(palette.textSecondaryColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(ThemedSwitchToggleStyle(palette: palette))
        }
        .padding(.vertical, 5)
    }
}

/// Custom theme-aware segmented control replacing macOS system-blue `.pickerStyle(.segmented)`.
/// Renders solid `palette.accentPrimaryColor` with high-contrast `palette.accentForegroundColor` text.
struct SettingsSegmentedControl<Value: Hashable>: View {
    struct Option: Identifiable {
        let value: Value
        let title: String
        var id: Value { value }
    }

    let options: [Option]
    @Binding var selection: Value
    let palette: ThemePalette
    var expandsFullWidth: Bool = false

    @State private var hoveredValue: Value?

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in
                let isSelected = selection == option.value
                let isHovered = hoveredValue == option.value && !isSelected
                Button {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        selection = option.value
                    }
                } label: {
                    Text(option.title)
                        .font(.system(size: 11.8, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? palette.accentForegroundColor : palette.textPrimaryColor)
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .frame(height: 24)
                        .frame(maxWidth: expandsFullWidth ? .infinity : nil)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(
                                    isSelected
                                        ? palette.accentPrimaryColor
                                        : (isHovered ? palette.cardHoverColor : Color.clear)
                                )
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    hoveredValue = hovering ? option.value : (hoveredValue == option.value ? nil : hoveredValue)
                }
            }
        }
        .padding(3)
        .background(palette.controlFillColor)
        .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .stroke(palette.cardBorderColor, lineWidth: 1)
        )
        .fixedSize(horizontal: !expandsFullWidth, vertical: true)
    }
}

/// Theme-aware primary pill button (solid `palette.accentPrimaryColor` + high-contrast `accentForegroundColor`).
struct SettingsPrimaryButton: View {
    let title: String
    let palette: ThemePalette
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(palette.accentForegroundColor)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(height: 26)
                .background(palette.accentPrimaryColor.opacity(disabled ? 0.40 : 1.0))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

/// Theme-aware secondary bordered button adapting cleanly across light, dark, and glass surfaces.
struct SettingsSecondaryButton<Label: View>: View {
    let palette: ThemePalette
    var isDestructive: Bool = false
    var disabled: Bool = false
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            label()
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(
                    (isDestructive ? palette.statusDangerColor : palette.textPrimaryColor)
                        .opacity(disabled ? 0.42 : 1.0)
                )
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(
                    isHovered && !disabled
                        ? palette.cardHoverColor
                        : (palette.isGlass ? palette.controlFillColor : palette.cardSurfaceColor)
                )
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(
                            isDestructive
                                ? palette.statusDangerColor.opacity(0.42)
                                : palette.strongBorderColor,
                            lineWidth: 1
                        )
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { isHovered = $0 }
    }
}

/// Theme-aware inline link button (replaces macOS system-blue `.buttonStyle(.link)`).
struct SettingsLinkButton: View {
    let title: String
    let palette: ThemePalette
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.2, weight: .medium))
                .foregroundStyle(palette.accentInkColor.opacity(isHovered ? 0.72 : 1.0))
                .underline(isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
