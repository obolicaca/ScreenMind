import AppKit
import CaptureEngine
import ScreenMindCore
import SwiftUI

/// Compact 18-curated-color + macOS system `NSColorPanel` + HEX input popover (FR-02.2).
struct ColorPalettePopoverView: View {
    let selectedColor: AnnotationRGBA
    let palette: ThemePalette
    let onSelect: (AnnotationRGBA) -> Void
    let onDismiss: () -> Void

    @State private var hexInput: String = ""

    private let columns = Array(repeating: GridItem(.fixed(20), spacing: 6), count: 6)

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("调色板")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                Spacer()
                Button {
                    openSystemColorPanel()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "eyedropper.halffull")
                            .font(.system(size: 10.5))
                        Text("系统取色")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(palette.textPrimaryColor)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(palette.controlFillColor)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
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
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 82)
                    .onSubmit {
                        applyHexInput()
                    }

                Button("应用") {
                    applyHexInput()
                }
                .font(.system(size: 10.5, weight: .medium))
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(10)
        .frame(width: 176)
        .background(palette.isGlass ? palette.chromeTintColor : Color(hex: palette.bgWindowHex))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(palette.outerBorderColor, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
        .preferredColorScheme(palette.isDarkSurface ? .dark : .light)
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
private final class SystemColorPanelBridge: NSObject {
    static let shared = SystemColorPanelBridge()
    private var handler: ((NSColor) -> Void)?

    func bind(_ handler: @escaping (NSColor) -> Void) {
        self.handler = handler
        let panel = NSColorPanel.shared
        panel.setTarget(self)
        panel.setAction(#selector(colorDidChange(_:)))
    }

    @objc private func colorDidChange(_ sender: NSColorPanel) {
        handler?(sender.color)
    }
}
