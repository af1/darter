import AppKit
import SwiftUI

struct ShortcutRows {
    struct Row {
        let name: String
        let keys: String
    }
    let sliders: [Row]
    let tools: [Row]
    let presets: [Row]

    init(_ config: AppConfig) {
        sliders = config.sliders.compactMap { slider in
            if config.sliderMode == .mouseWheel {
                guard let key = slider.wheelKey else { return nil }
                return Row(name: slider.displayName, keys: key.label)
            }
            guard slider.decreaseKey != nil || slider.increaseKey != nil else { return nil }
            return Row(name: slider.displayName, keys: (slider.decreaseKey?.label ?? "–") + "   /   " + (slider.increaseKey?.label ?? "–"))
        }
        tools = config.tools.compactMap { tool in
            tool.key.map { Row(name: tool.displayName, keys: $0.label) }
        } + [Row(name: "Toggle Darter", keys: config.masterToggleKey.label)]
        presets = config.presetSlots.compactMap { slot in
            guard slot.hasPreset, let name = slot.presetName else { return nil }
            return Row(name: name, keys: slot.shortcutLabel)
        }
    }
}

private struct GuideView: View {
    let rows: ShortcutRows
    let wheel: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Darter Shortcuts").font(.title2.bold())
            HStack(alignment: .top, spacing: 24) {
                column(wheel ? "Hold to adjust" : "Decrease / Increase", rows.sliders)
                column("Tools", rows.tools)
                if !rows.presets.isEmpty { column("Presets", rows.presets) }
            }
            if wheel {
                Text("Scroll, drag horizontally or use arrows to adjust. Middle-click to reset.")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(24).background(.black.opacity(0.9), in: RoundedRectangle(cornerRadius: 18))
        .foregroundStyle(.white).environment(\.colorScheme, .dark).fixedSize()
    }

    private func column(_ title: String, _ items: [ShortcutRows.Row]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).foregroundStyle(.secondary)
            ForEach(items, id: \.keys) { row in
                HStack {
                    Text(row.name).lineLimit(1)
                    Spacer()
                    Text(row.keys).font(.system(.body, design: .monospaced).weight(.semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
                }
            }
        }.frame(width: 222)
    }
}

final class ShortcutGuide {
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: true)

    func show(_ config: AppConfig, pid: pid_t) {
        guard let screen = SliderToast.lightroomScreen(pid: pid) ?? NSScreen.main else { return }
        let view = NSHostingView(rootView: GuideView(rows: ShortcutRows(config), wheel: config.sliderMode == .mouseWheel))
        let size = view.fittingSize
        let frame = screen.visibleFrame
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.animationBehavior = .none
        panel.contentView = view
        panel.setFrame(NSRect(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2,
                              width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
    }

    func hide() { panel.orderOut(nil) }
}
