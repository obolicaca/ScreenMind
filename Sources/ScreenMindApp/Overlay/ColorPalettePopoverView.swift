import AppKit
import CaptureEngine
import ScreenMindCore
import SwiftUI

/// Compact 18-curated-color + macOS system `NSColorPanel` + HEX input popover (FR-02.2).
struct ColorPalettePopoverView: View {
    let selectedColor: AnnotationRGBA
    let palette: ThemePalette
    var language: AppLanguage = .zhHans
    let onSelect: (AnnotationRGBA) -> Void
    let onDismiss: () -> Void

    @State private var hexInput: String = ""

    private let columns = Array(repeating: GridItem(.fixed(20), spacing: 6), count: 6)

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(L10n.text("调色板", "Palette", language: language))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.textSecondaryColor)
                Spacer()
                Button {
                    openSystemColorPanel()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "eyedropper.halffull")
                            .font(.system(size: 10.5))
                        Text(L10n.text("系统取色", "System Picker", language: language))
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(palette.textPrimaryColor)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(palette.controlFillColor)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(palette.cardBorderColor, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(AnnotationPalette.curatedColors, id: \.self) { color in
                    let isSelected = color.hexString == selectedColor.hexString
                    Button {
                        hexInput = color.hexString
                        onSelect(color)
                    } label: {
                        Circle()
                            .fill(Color(nsColor: color.nsColor))
                            .frame(width: 18, height: 18)
                            .overlay(
                                Circle().stroke(
                                    isSelected ? palette.accentPrimaryColor : palette.strongBorderColor,
                                    lineWidth: isSelected ? 2 : 1
                                )
                            )
                            .padding(1)
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 6) {
                Text("HEX")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.textSecondaryColor)

                TextField("#E30000", text: $hexInput)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(palette.textPrimaryColor)
                    .padding(.horizontal, 6)
                    .frame(width: 78, height: 22)
                    .background(palette.controlFillColor)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(palette.cardBorderColor, lineWidth: 1))
                    .onSubmit {
                        applyHexInput()
                    }

                Button {
                    applyHexInput()
                } label: {
                    Text(L10n.text("应用", "Apply", language: language))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.accentForegroundColor)
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(palette.accentPrimaryColor)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(10)
        .frame(width: 182)
        .themedPopoverChrome(palette: palette)
        .onAppear {
            hexInput = selectedColor.hexString
        }
    }

    private func applyHexInput() {
        if let parsed = AnnotationRGBA(hexString: hexInput) {
            onSelect(parsed)
            onDismiss()
        }
    }

    private func openSystemColorPanel() {
        let panel = NSColorPanel.shared
        panel.color = selectedColor.nsColor
        panel.showsAlpha = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 5)
        panel.orderFront(nil)
        SystemColorPanelBridge.shared.bind { nsColor in
            guard let rgb = nsColor.usingColorSpace(.sRGB) else { return }
            let picked = AnnotationRGBA(
                red: Double(rgb.redComponent),
                green: Double(rgb.greenComponent),
                blue: Double(rgb.blueComponent),
                alpha: 1.0
            )
            onSelect(picked)
        }
    }
}

@MainActor
final class SystemColorPanelBridge: NSObject {
    static let shared = SystemColorPanelBridge()
    private var handler: ((NSColor) -> Void)?

    func bind(_ handler: @escaping (NSColor) -> Void) {
        self.handler = handler
        let panel = NSColorPanel.shared
        panel.setTarget(self)
        panel.setAction(#selector(colorDidChange(_:)))
    }

    func unbind(closePanel: Bool = false) {
        handler = nil
        let panel = NSColorPanel.shared
        panel.setTarget(nil)
        panel.setAction(nil)
        panel.level = .floating
        if closePanel {
            panel.orderOut(nil)
        }
    }

    @objc private func colorDidChange(_ sender: NSColorPanel) {
        handler?(sender.color)
    }
}
