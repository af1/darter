import XCTest
@testable import Darter

final class InteractionTests: XCTestCase {
    func testDragAndArrowDirections() {
        let slider = AppConfig.default.sliders[0]
        var hold = WheelHold(slider: slider, binding: slider.wheelKey!, flags: [])
        hold.startDrag()
        XCTAssertFalse(hold.shouldReplayTap(now: hold.started + 0.01))
        XCTAssertEqual(hold.dragSteps(4), 0)
        XCTAssertEqual(hold.dragSteps(12), 1)
        XCTAssertEqual(hold.dragSteps(-33), -2)
        hold.startDrag()
        XCTAssertEqual(hold.dragSteps(-15), 0)
        XCTAssertEqual(WheelHold.arrowStep(123), -1)
        XCTAssertEqual(WheelHold.arrowStep(125), -1)
        XCTAssertEqual(WheelHold.arrowStep(124), 1)
        XCTAssertEqual(WheelHold.arrowStep(126), 1)
        XCTAssertNil(WheelHold.arrowStep(KeyCode.e))
    }

    func testCropConfirmationAfterDragAndArrows() throws {
        let slider = try XCTUnwrap(AppConfig.default.sliders.first { $0.paramName == "ZoomCrop" })
        var hold = WheelHold(slider: slider, binding: slider.wheelKey!, flags: [])
        hold.startDrag()
        XCTAssertFalse(hold.shouldConfirmCrop)
        XCTAssertEqual(hold.dragSteps(16), 1)
        XCTAssertTrue(hold.shouldConfirmCrop)
        var arrow = WheelHold(slider: slider, binding: slider.wheelKey!, flags: [])
        arrow.markUsed(adjusted: true)
        XCTAssertTrue(arrow.shouldConfirmCrop)
    }

    func testGuideAndMigrationRespectExistingAssignments() {
        var config = AppConfig.default
        config.sliders.removeAll { $0.paramName == "ZoomCrop" }
        config.tools.removeAll { $0.toolName == "ShortcutGuide" }
        config.sliders[0].wheelKey = KeyBinding(keyCode: KeyCode.g)
        config.sliders[0].increaseKey = KeyBinding(keyCode: KeyCode.slash)
        config = ConfigStore.normalized(config)
        XCTAssertNil(config.sliders.first { $0.paramName == "ZoomCrop" }?.wheelKey)
        XCTAssertNil(config.tools.first { $0.toolName == "ShortcutGuide" }?.key)
        XCTAssertEqual(ShortcutRows(config).sliders.first?.keys, "Q   /   /")
        config.sliderMode = .mouseWheel
        XCTAssertEqual(ShortcutRows(config).sliders.first?.keys, "G")
        XCTAssertTrue(ShortcutRows(config).presets.isEmpty)
    }

    func testOverlayPreferencesAndMaskReplies() throws {
        var config = AppConfig.default
        config.toast = ToastOptions(visible: false, verticalPosition: 0.75, size: 1.25, opacity: 0.55)
        XCTAssertEqual(try JSONDecoder().decode(AppConfig.self, from: JSONEncoder().encode(config)), config)
        let slider = config.sliders[2]
        var hold = WheelHold(slider: slider, binding: slider.wheelKey!, flags: [])
        let token = hold.beginRequest()
        let reading = try XCTUnwrap(SliderReading("\(token)\tlocal_Exposure\t0.35\t-4\t4\n", hold: hold))
        XCTAssertTrue(reading.isMask)
        XCTAssertEqual(reading.label, "+0.35")
        XCTAssertNil(SliderReading("\(token)\tlocal_Tint\t1\t-100\t100\n", hold: hold))
    }
}
