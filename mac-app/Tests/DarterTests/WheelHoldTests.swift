import XCTest
@testable import Darter

final class WheelHoldTests: XCTestCase {
    private let temperature = AppConfig.default.sliders[0]
    private let key = KeyBinding(keyCode: KeyCode.q)

    func testOnlyUnscrolledQuickTapReplays() {
        var hold = WheelHold(slider: temperature, binding: key, flags: [], started: 1)
        XCTAssertTrue(hold.shouldReplayTap(now: 1.1))
        XCTAssertFalse(hold.shouldReplayTap(now: 1.3))
        XCTAssertEqual(hold.steps(delta: 3, precise: true), 0)
        XCTAssertFalse(hold.shouldReplayTap(now: 1.1))
    }

    func testWheelStepsIgnoreAccelerationAndTrackpadAccumulates() {
        var hold = WheelHold(slider: temperature, binding: key, flags: [])
        XCTAssertEqual(hold.steps(delta: 4, precise: false), 1)
        XCTAssertEqual(hold.steps(delta: -3, precise: false), -1)
        XCTAssertEqual(hold.steps(delta: 18, precise: true), 0)
        XCTAssertEqual(hold.steps(delta: 7, precise: true), 1)
        XCTAssertEqual(hold.steps(delta: -21, precise: true), -1)
    }

    func testCropConfirmationRequiresActualCropStep() throws {
        let crop = try XCTUnwrap(AppConfig.default.sliders.first { $0.paramName == "CropAngle" })
        var hold = WheelHold(slider: crop, binding: try XCTUnwrap(crop.wheelKey), flags: [])
        XCTAssertFalse(hold.shouldConfirmCrop)
        XCTAssertEqual(hold.steps(delta: 5, precise: true), 0)
        XCTAssertFalse(hold.shouldConfirmCrop)
        XCTAssertEqual(hold.steps(delta: 15, precise: true), 1)
        XCTAssertEqual(hold.steps(delta: 1, precise: true), 0)
        XCTAssertTrue(hold.shouldConfirmCrop)
        var other = WheelHold(slider: temperature, binding: key, flags: [])
        XCTAssertEqual(other.steps(delta: 1, precise: false), 1)
        XCTAssertFalse(other.shouldConfirmCrop)
    }

    func testScaleUsesCurrentModifiers() {
        XCTAssertEqual(HotkeyMatcher.wheelScale(config: .default, binding: key, flags: .maskShift), 2.5)
        XCTAssertEqual(HotkeyMatcher.wheelScale(config: .default, binding: key, flags: .maskAlternate), 0.5)
        XCTAssertNil(HotkeyMatcher.wheelScale(config: .default, binding: key, flags: .maskCommand))
        XCTAssertNil(HotkeyMatcher.wheelScale(config: .default, binding: key, flags: [.maskShift, .maskAlternate]))
    }

    func testLegacyConfigAndClearedKeyRoundTrip() throws {
        var legacy = AppConfig.default
        legacy.tools[0].key = key
        for i in legacy.sliders.indices { legacy.sliders[i].wheelKey = nil }
        let data = try JSONEncoder().encode(legacy)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "sliderMode")
        var config = try JSONDecoder().decode(AppConfig.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(config.sliderMode, .dualKey)
        XCTAssertNil(config.sliders[0].wheelKey)
        XCTAssertEqual(config.sliders[1].wheelKey, KeyBinding(keyCode: KeyCode.a))
        config.sliderMode = .mouseWheel
        config.sliders[1].wheelKey = nil
        XCTAssertEqual(try JSONDecoder().decode(AppConfig.self, from: JSONEncoder().encode(config)), config)
    }
}
