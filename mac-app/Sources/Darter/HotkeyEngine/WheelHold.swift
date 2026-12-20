import CoreGraphics
import Foundation

struct WheelHold {
    static let tapDuration: TimeInterval = 0.25
    let slider: SliderBinding
    let binding: KeyBinding
    let flags: CGEventFlags
    let started: TimeInterval
    private(set) var didScroll = false
    private(set) var shouldConfirmCrop = false
    private var remainder = 0.0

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

    mutating func steps(delta: Double, precise: Bool) -> Double {
        didScroll = true
        // Ignore line acceleration on detented wheels. Trackpads emit many
        // small pixel deltas, so accumulate travel before sending an edit.
        if !precise {
            shouldConfirmCrop = slider.paramName == "CropAngle"
            return delta > 0 ? 1 : -1
        }
        if remainder.sign != delta.sign { remainder = 0 }
        remainder += delta
        let steps = (remainder / 20).rounded(.towardZero)
        remainder -= steps * 20
        if steps != 0 { shouldConfirmCrop = slider.paramName == "CropAngle" }
        return steps
    }
}
