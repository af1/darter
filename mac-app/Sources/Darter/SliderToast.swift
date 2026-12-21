import AppKit
import SwiftUI

final class ToastState: ObservableObject {
    @Published var reading: SliderReading?
}

struct SliderReadout: View {
    let options: ToastOptions
    let name: String
    @ObservedObject var state: ToastState
    var preview = false

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(state.reading?.isMask == true ? "Mask · " + name : name).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.75)
                Spacer()
                if preview {
                    Text("+0.35").monospacedDigit()
                } else if let reading = state.reading {
                    Text(reading.label).monospacedDigit()
                } else {
                    Image(systemName: "slider.horizontal.3")
                }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.28)).frame(height: 3)
                    if let fraction = preview ? 0.535 : state.reading?.fraction {
                        let x = (geo.size.width - 10) * fraction
                        Capsule().fill(.white).frame(width: x + 5, height: 3)
                        Circle().fill(.white).frame(width: 10, height: 10).offset(x: x)
                    }
                }
                .frame(height: 10)
            }
            .frame(height: 10)
            .accessibilityHidden(true)
        }
        .font(.system(size: 16 * options.size))
        .foregroundStyle(.white)
        .frame(width: 240 * options.size)
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
        .background(.black.opacity(options.opacity), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .fixedSize()
    }
}

/// A click-through panel keeps keyboard focus and wheel events in Lightroom.
final class SliderToast {
    private let state = ToastState()

    func update(_ reading: SliderReading) {
        guard reading.sequence > (state.reading?.sequence ?? 0) else { return }
        state.reading = reading
    }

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

    func show(_ name: String, pid: pid_t, options: ToastOptions) {
        guard !panel.isVisible, let screen = Self.lightroomScreen(pid: pid) ?? NSScreen.main else { return }
        let label = SliderReadout(options: options, name: name, state: state)
        let view = NSHostingView(rootView: label)
        let size = view.fittingSize
        let frame = screen.visibleFrame
        panel.contentView = view
        panel.setFrame(NSRect(x: (frame.midX - size.width / 2).rounded(),
                              y: min(frame.maxY - size.height, max(frame.minY, frame.minY + frame.height * options.verticalPosition - size.height / 2)).rounded(),
                              width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
        state.reading = nil
    }

    // AX uses a top-left origin on the primary display. AppKit uses bottom-left.
    static func lightroomScreen(pid: pid_t) -> NSScreen? {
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
