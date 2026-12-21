import XCTest
@testable import Darter

final class SliderFeatureTests: XCTestCase {
    private func hold() -> WheelHold {
        let slider = AppConfig.default.sliders[0]
        return WheelHold(slider: slider, binding: slider.wheelKey!, flags: [])
    }

    func testIndependentStepsAndSettingsRoundTrip() throws {
        var config = AppConfig.default
        config.wheelSensitivity = 0.5
        config.trackpadSensitivity = 2
        config.reverseScroll = true
        var slider = config.sliders[0]
        slider.amount = 75
        slider.setStep(55, mode: .dualKey)
        XCTAssertEqual(slider.step(for: .mouseWheel), 75)
        slider.setStep(200, mode: .mouseWheel)
        slider.setStep(1, mode: .mouseWheel, relative: true)
        XCTAssertEqual(slider.step(for: .dualKey), 55)
        XCTAssertEqual(slider.relativeStep(for: .dualKey), 3)
        XCTAssertEqual(slider.relativeStep(for: .mouseWheel), 1)
        config.sliders[0] = slider
        XCTAssertEqual(try JSONDecoder().decode(AppConfig.self, from: JSONEncoder().encode(config)), config)
    }

    func testMigrationPreservesKeysAndAddsUnboundSliders() throws {
        var config = AppConfig.default
        config.sliders = Array(config.sliders.prefix(8))
        config.sliders[0].wheelKey = KeyBinding(keyCode: KeyCode.h)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(config)) as? [String: Any])
        for key in ["wheelSensitivity", "trackpadSensitivity", "reverseScroll"] { json.removeValue(forKey: key) }
        let data = try JSONSerialization.data(withJSONObject: json)
        let updated = ConfigStore.normalized(try JSONDecoder().decode(AppConfig.self, from: data))
        XCTAssertEqual(updated.wheelSensitivity, 1)
        XCTAssertEqual(updated.trackpadSensitivity, 1)
        XCTAssertFalse(updated.reverseScroll)
        XCTAssertEqual(Array(updated.sliders.prefix(8)), config.sliders)
        XCTAssertEqual(updated.sliders.dropFirst(8).prefix(6).map(\.paramName), ["Whites","Blacks","Vibrance","Texture","Clarity","Dehaze"])
        XCTAssertTrue(updated.sliders.dropFirst(8).prefix(6).allSatisfy { $0.wheelKey == nil && $0.decreaseKey == nil && $0.increaseKey == nil })
    }

    func testSensitivityDirectionAndReset() {
        var h = hold()
        XCTAssertEqual(h.steps(delta: 2, precise: false, sensitivity: 0.5), 0)
        XCTAssertEqual(h.steps(delta: 2, precise: false, sensitivity: 0.5), 1)
        XCTAssertEqual(h.steps(delta: 10, precise: true, sensitivity: 2, reversed: true), -1)
        XCTAssertEqual(h.steps(delta: -1, precise: false, sensitivity: 3, reversed: true), 3)
        var reset = hold()
        reset.reset()
        XCTAssertFalse(reset.shouldReplayTap(now: reset.started + 0.01))
        XCTAssertFalse(reset.shouldConfirmCrop)
    }

    func testRepliesMatchHoldAndShowCorrectUnits() throws {
        var h = hold()
        let id = h.beginRequest()
        let raw = "\(id)\tTemperature\t5400\t2000\t50000\n"
        let reading = try XCTUnwrap(SliderReading(raw, hold: h))
        XCTAssertEqual(reading.label, "5400 K")
        XCTAssertEqual(reading.fraction, 3400.0 / 48000, accuracy: 0.00001)
        XCTAssertNil(SliderReading(raw, hold: hold()))
        XCTAssertNil(SliderReading(String(raw.dropLast()), hold: h))
        XCTAssertNil(SliderReading("\(id)\tTint\t5\t-100\t100\n", hold: h))
        XCTAssertNil(SliderReading("\(id)\tTemperature\tnan\t0\t1\n", hold: h))
        let relative = try XCTUnwrap(SliderReading("\(id)\tTemperature\t0\t-100\t100\n", hold: h))
        XCTAssertEqual(relative.fraction, 0.5)
        XCTAssertFalse(relative.label.contains("K"))
    }

    func testFileObserverReceivesPluginStyleWrites() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let received = expectation(description: "slider response")
        let line = "1234:1\tExposure\t0.5\t-5\t5\n"
        let watcher = try XCTUnwrap(SliderFeedback(url: url) { if $0 == line { received.fulfill() } })
        let file = try FileHandle(forWritingTo: url)
        try file.truncate(atOffset: 0)
        try file.write(contentsOf: Data(line.utf8))
        try file.close()
        withExtendedLifetime(watcher) { wait(for: [received], timeout: 2) }
    }
}
