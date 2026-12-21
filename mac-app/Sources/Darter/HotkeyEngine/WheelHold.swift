import CoreGraphics
import Foundation

struct WheelHold {
    static let tapDuration: TimeInterval = 0.25
    let session = UUID().uuidString
    private(set) var sequence = 0
    let slider: SliderBinding
    let binding: KeyBinding
    let flags: CGEventFlags
    let started: TimeInterval
    private(set) var didScroll = false
    private(set) var shouldConfirmCrop = false
    private var remainder = 0.0
    private var dragRemainder = 0.0
    private var isCrop: Bool { slider.paramName == "CropAngle" || slider.paramName == "ZoomCrop" }

    static func arrowStep(_ key: UInt16) -> Double? {
        switch key {
        case 123, 125: return -1
        case 124, 126: return 1
        default: return nil
        }
    }

    mutating func markUsed(adjusted: Bool) {
        didScroll = true
        if adjusted { shouldConfirmCrop = isCrop }
    }

    mutating func startDrag() {
        dragRemainder = 0
        markUsed(adjusted: false)
    }

    mutating func dragSteps(_ dx: Double) -> Double {
        dragRemainder += dx
        let steps = (dragRemainder / 16).rounded(.towardZero)
        dragRemainder -= steps * 16
        markUsed(adjusted: steps != 0)
        return steps
    }

    init(slider: SliderBinding, binding: KeyBinding, flags: CGEventFlags,
         started: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        self.slider = slider
        self.binding = binding
        self.flags = flags
        self.started = started
    }

    func shouldReplayTap(now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        !didScroll && now - started < Self.tapDuration
    }

    mutating func beginRequest() -> String {
        sequence += 1
        return "\(session):\(sequence)"
    }

    mutating func reset() {
        didScroll = true
        remainder = 0
        shouldConfirmCrop = isCrop
    }

    mutating func steps(delta: Double, precise: Bool, sensitivity: Double = 1, reversed: Bool = false) -> Double {
        guard delta != 0 else { return 0 }
        didScroll = true
        // Discrete wheels produce one tick regardless of line acceleration.
        // Precise devices report pixels. Keep fractional travel between events.
        let travel = precise ? delta / 20 : (delta > 0 ? 1.0 : -1.0)
        if remainder.sign != travel.sign { remainder = 0 }
        remainder += travel * min(3, max(0.25, sensitivity))
        let steps = remainder.rounded(.towardZero)
        remainder -= steps
        if steps != 0 { shouldConfirmCrop = isCrop }
        return reversed ? -steps : steps
    }
}
