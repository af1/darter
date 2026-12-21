import Foundation

struct SliderBinding: Codable, Identifiable, Equatable {
    var id: String { paramName }
    var displayName: String
    /// Must match a key in the Lightroom plugin's CommandHandler.PARAM_MAP.
    var paramName: String
    var amount: Double
    /// Step used for non-raw files (JPG/TIFF/PSD/PNG). Only meaningful for
    /// white-balance sliders: Temperature/Tint are absolute (Kelvin) on raw
    /// files but a relative -100…100 scale on non-raw ones, where the raw
    /// step is far too large. nil means "same amount regardless of format".
    var relativeAmount: Double? = nil
    // Legacy profiles have one amount. Snapshot it on the first edit to
    // either mode so subsequent changes never affect the other layout.
    var wheelAmount: Double?
    var wheelRelativeAmount: Double?

    func step(for mode: SliderMode) -> Double {
        mode == .mouseWheel ? wheelAmount ?? amount : amount
    }

    func relativeStep(for mode: SliderMode) -> Double? {
        mode == .mouseWheel ? wheelRelativeAmount ?? relativeAmount : relativeAmount
    }

    mutating func setStep(_ value: Double, mode: SliderMode, relative: Bool = false) {
        guard value.isFinite, value > 0 else { return }
        if relative {
            if wheelRelativeAmount == nil { wheelRelativeAmount = relativeAmount }
            if mode == .mouseWheel { wheelRelativeAmount = value } else { relativeAmount = value }
        } else {
            if wheelAmount == nil { wheelAmount = amount }
            if mode == .mouseWheel { wheelAmount = value } else { amount = value }
        }
    }

    var wheelKey: KeyBinding? = nil
    var decreaseKey: KeyBinding?
    var increaseKey: KeyBinding?
}
