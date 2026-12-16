import ScreenMindCore
import SwiftUI

/// Shared visual design primitives for all 11 Preferences tabs, ensuring strict alignment with
/// both `Apple Monochrome` (#1D1D1F) and `Citrus Frost` (#EA580C) themes with zero stray system blue.

struct SettingsPaneHeader: View {
    let icon: String
    let title: String
    let subtitle: String
    let palette: ThemePalette

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color(hex: palette.textPrimaryHex))
                .frame(width: 32, height: 32)
                .background(Color(hex: palette.bgWindowHex))
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(Color.black.opacity(0.10), lineWidth: 1)
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                Text(subtitle)
                    .font(.system(size: 11.8))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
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
            .foregroundStyle(Color(hex: palette.textSecondaryHex))
            .padding(.leading, 4)
            .padding(.bottom, -6)
    }
}

struct SettingsGroupedCard<Content: View>: View {
    let palette: ThemePalette
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            content()
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: palette.bgWindowHex))
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        )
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
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .font(.system(size: 11.2))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Color(hex: palette.accentPrimaryHex))
        }
        .padding(.vertical, 5)
    }
}

/// Custom theme-aware segmented control replacing macOS system-blue `.pickerStyle(.segmented)`.
/// Renders solid `palette.accentPrimaryHex` (#1D1D1F black in Apple Monochrome, #EA580C in Citrus Frost)
/// with crisp white text for the active segment.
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
                        .foregroundStyle(isSelected ? .white : Color(hex: palette.textPrimaryHex))
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .frame(height: 24)
                        .frame(maxWidth: expandsFullWidth ? .infinity : nil)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(
                                    isSelected
                                        ? Color(hex: palette.accentPrimaryHex)
                                        : (isHovered ? Color.black.opacity(0.06) : Color.clear)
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
        .background(Color(hex: palette.bgCanvasHex))
        .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .stroke(Color.black.opacity(0.09), lineWidth: 1)
        )
        .fixedSize(horizontal: !expandsFullWidth, vertical: true)
    }
}

/// Theme-aware primary pill button (solid `palette.accentPrimaryHex` + crisp white text).
struct SettingsPrimaryButton: View {
    let title: String
    let palette: ThemePalette
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(height: 26)
                .background(Color(hex: palette.accentPrimaryHex).opacity(disabled ? 0.40 : 1.0))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

/// Theme-aware secondary bordered button matching macOS Aqua monochrome aesthetics (zero system blue).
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
                    (isDestructive ? Color(hex: palette.statusDangerHex) : Color(hex: palette.textPrimaryHex))
                        .opacity(disabled ? 0.42 : 1.0)
                )
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(
                    isHovered && !disabled
                        ? Color(hex: palette.bgCanvasHex)
                        : Color(hex: palette.bgWindowHex)
                )
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(
                            isDestructive
                                ? Color(hex: palette.statusDangerHex).opacity(0.35)
                                : Color.black.opacity(0.14),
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
                .foregroundStyle(Color(hex: palette.accentPrimaryHex).opacity(isHovered ? 0.72 : 1.0))
                .underline(isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
