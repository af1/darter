import AppKit
import SwiftUI

/// A click-through panel keeps keyboard focus and wheel events in Lightroom.
final class SliderToast {
    private let panel: NSPanel = {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.animationBehavior = .none
        return panel
    }()

    func show(_ name: String, pid: pid_t) {
        guard !panel.isVisible, let screen = Self.lightroomScreen(pid: pid) ?? NSScreen.main else { return }
        let label = Label(name, systemImage: "slider.horizontal.3")
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .fixedSize()
        let view = NSHostingView(rootView: label)
        let size = view.fittingSize
        let frame = screen.visibleFrame
        panel.contentView = view
        panel.setFrame(NSRect(x: (frame.midX - size.width / 2).rounded(),
                              y: (frame.minY + frame.height * 0.22 - size.height / 2).rounded(),
                              width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }

    // AX uses a top-left origin on the primary display. AppKit uses bottom-left.
    private static func lightroomScreen(pid: pid_t) -> NSScreen? {
        let screens = NSScreen.screens
        guard screens.count > 1, let primary = screens.first else { return screens.first }
        let app = AXUIElementCreateApplication(pid)
        var window: CFTypeRef?
        var position: CFTypeRef?
        var size: CFTypeRef?
        var origin = CGPoint.zero
        var dimensions = CGSize.zero
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window, CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
        let element = window as! AXUIElement
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &position) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &size) == .success,
              let position, let size, CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID(),
              AXValueGetValue(position as! AXValue, .cgPoint, &origin),
              AXValueGetValue(size as! AXValue, .cgSize, &dimensions) else { return nil }
        let center = CGPoint(x: origin.x + dimensions.width / 2,
                             y: primary.frame.maxY - origin.y - dimensions.height / 2)
        return screens.first { $0.frame.contains(center) }
    }
}
