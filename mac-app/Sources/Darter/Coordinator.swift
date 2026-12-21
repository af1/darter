import Cocoa
import UniformTypeIdentifiers

/// Ties together config persistence, the global hotkey tap, the status bar
/// item, and the settings window.
final class Coordinator {
    private let configStore = ConfigStore()
    private let eventTap = EventTapManager()
    private let frontmostTracker = FrontmostAppTracker()
    private var statusItemController: StatusItemController?
    private var settingsWindowController: SettingsWindowController?

    /// Single source of truth for config. Every change funnels through here,
    /// and didSet fans it out to disk, the status item, and the settings
    /// window's view model -- so no consumer can hold a stale copy. (A
    /// settings view model that only snapshotted config at creation once
    /// caused a bound key to silently not work until app restart, and could
    /// commit its stale snapshot back over newer changes.)
    private(set) var config: AppConfig {
        didSet {
            guard config != oldValue else { return }
            cancelHolds()
            configStore.save(config)
            statusItemController?.refresh()
            settingsWindowController?.syncConfig(config)
        }
    }

    var isMasterEnabled: Bool { config.masterEnabled }

    init() {
        config = configStore.load()
    }

    func start() {
        statusItemController = StatusItemController(coordinator: self)

        eventTap.onKeyDown = { [weak self] keyCode, shift, option, command, control, isAutorepeat in
            self?.handleKeyDown(keyCode: keyCode, shiftHeld: shift, optionHeld: option,
                                commandHeld: command, controlHeld: control, isAutorepeat: isAutorepeat) ?? false
        }
        eventTap.onKeyUp = { [weak self] keyCode in
            self?.stopArrowNavigation(keyCode: keyCode)
            guard let self else { return false }
            if self.guideKey == keyCode {
                self.guideKey = nil
                self.guide?.hide()
                return true
            }
            if self.adjustmentArrows.remove(keyCode) != nil { return true }
            if let crop = self.cropHold, crop.code == keyCode {
                self.cropHold = nil
                if ProcessInfo.processInfo.systemUptime - crop.started >= WheelHold.tapDuration {
                    self.performCropAction(.confirm, after: 0.15)
                }
                return true
            }
            return self.releaseWheelKey(keyCode)
        }
        frontmostTracker.onActivation = { [weak self] in self?.cancelHolds() }
        eventTap.onInterrupted = { [weak self] in self?.cancelHolds() }
        eventTap.onDragStart = { [weak self] event in self?.startDrag(event) ?? false }
        eventTap.onDrag = { [weak self] event in self?.continueDrag(event) }
        eventTap.onMiddleClick = { [weak self] flags in
            self?.resetHeldSlider(flags: flags) ?? false
        }
        sliderFeedback = SliderFeedback { [weak self] line in
            guard let self, let hold = self.wheelHold,
                  let reading = SliderReading(line, hold: hold) else { return }
            self.sliderToast?.update(reading)
        }
        eventTap.onScroll = { [weak self] event in
            self?.handleScroll(event) ?? false
        }
        eventTap.start()
    }

    func stop() {
        cancelHolds()
        eventTap.stop()
    }

    // MARK: Arrow-key photo navigation
    //
    // In paced mode, plain left/right arrows are swallowed while Lightroom is
    // frontmost and replayed as discrete synthesized presses on our own
    // timer. Reason: Lightroom's held-arrow scrolling runs on an internal
    // repeat that queues navigation faster than it can render, so releasing
    // the key left it scrolling for many seconds (20s measured). Throttling
    // the forwarded OS autorepeats couldn't fix it -- the flood is internal
    // to Lightroom once it believes the key is held. Never letting it see a
    // held key is what bounds it; releasing stops our timer with at most one
    // press in flight.
    //
    // The rate is only safe up to what Lightroom can actually render;
    // anything beyond that queues and reappears as overscroll, which is why
    // it's user-configurable rather than fixed.
    //
    // Modified arrows (Shift-extend selection etc.) pass through untouched,
    // as do up/down.

    /// How long an arrow must stay held before continuous scrolling begins.
    private static let navHoldStartDelay: TimeInterval = 0.4
    private var navTimer: Timer?
    private var navHeldKeyCode: UInt16?

    // Native mode: how often we poll physical key state to notice the
    // release, and a hard ceiling so a missed release can never strand the
    // tap suspended.
    private static let navKeyStatePollInterval: TimeInterval = 0.025
    private static let navSuspendMaxDuration: TimeInterval = 10
    private var navSuspendTimer: Timer?

    /// Native mode: let the arrow through untouched and suspend our tap for
    /// the duration of the hold, so Lightroom sees exactly the event stream
    /// it would with Darter not running. Returns false always (we never
    /// swallow in this mode).
    ///
    /// Trade-off: while suspended we're blind, so other Darter shortcuts
    /// are inert until ~25ms after the arrow is released. Holding an arrow
    /// while reaching for Q/W isn't a real workflow, so this is acceptable.
    private func beginNativeArrowHold(keyCode: UInt16) -> Bool {
        guard !eventTap.isSuspended else { return false }
        eventTap.suspend()

        let deadline = ProcessInfo.processInfo.systemUptime + Self.navSuspendMaxDuration
        navSuspendTimer?.invalidate()
        // CGEventSource.keyState reads physical key state from the HID layer:
        // no event tap needed (we're suspended), and it doesn't touch
        // Lightroom's main thread the way an AX query would.
        navSuspendTimer = Timer.scheduledTimer(withTimeInterval: Self.navKeyStatePollInterval, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            let stillHeld = CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(keyCode))
            let lightroomStillFrontmost = self.frontmostTracker.bundleID == HotkeyMatcher.lightroomBundleID
            let timedOut = ProcessInfo.processInfo.systemUptime > deadline
            if !stillHeld || !lightroomStillFrontmost || timedOut {
                timer.invalidate()
                self.navSuspendTimer = nil
                self.eventTap.resume()
            }
        }
        return false
    }

    /// Hold-scroll pace from settings (photos per second -> seconds between
    /// commands), clamped defensively.
    private var navRepeatInterval: TimeInterval {
        1.0 / min(max(config.arrowNavPhotosPerSecond, 0.5), 50)
    }

    private func handleArrowNavigation(keyCode: UInt16, isAutorepeat: Bool, frontmostPID: pid_t?) -> Bool {
        if isAutorepeat {
            // Native mode never sees repeats (the tap is suspended for the
            // whole hold). Paced mode swallows repeats only for a hold we
            // own; if the initial press passed through (e.g. cursor movement
            // in a text field), its repeats must pass through too.
            return config.arrowNavMode == .paced && navHeldKeyCode == keyCode
        }

        // Typing context (search field, keyword box, Raycast overlay):
        // arrows move the cursor -- keep out entirely.
        if let pid = frontmostPID, FocusedElementChecker.shouldPassThrough(lightroomPID: pid) {
            return false
        }

        if config.arrowNavMode == .native {
            return beginNativeArrowHold(keyCode: keyCode)
        }

        guard let pid = frontmostPID else { return false }
        navHeldKeyCode = keyCode

        // Swallow the real press and replay it as a discrete one. The press
        // itself can't be passed through: Lightroom would then see a key
        // held with no keyUp and start its own internal repeat, which is
        // what queues navigation faster than it renders and keeps scrolling
        // long after release.
        stepPhoto(keyCode: keyCode, pid: pid)

        navTimer?.invalidate()
        // Like OS key repeat: one photo on the press, and continuous scroll
        // only starts after the key has been held a moment -- otherwise a
        // quick tap could slip in an extra fire or two before keyUp.
        navTimer = Timer.scheduledTimer(withTimeInterval: Self.navHoldStartDelay, repeats: false) { [weak self] _ in
            guard let self, self.navHeldKeyCode == keyCode else { return }
            self.navTimer = Timer.scheduledTimer(withTimeInterval: self.navRepeatInterval, repeats: true) { [weak self] timer in
                // Safety: if the release was missed (app switch mid-hold),
                // stop as soon as Lightroom is no longer frontmost.
                guard let self, self.frontmostTracker.bundleID == HotkeyMatcher.lightroomBundleID,
                      self.navHeldKeyCode == keyCode else {
                    timer.invalidate()
                    self?.navTimer = nil
                    self?.navHeldKeyCode = nil
                    return
                }
                self.stepPhoto(keyCode: keyCode, pid: pid)
            }
        }
        return true
    }

    /// One photo step, as a discrete synthesized arrow press.
    ///
    /// Deliberately NOT the SDK route (LrSelection.nextPhoto via a
    /// lightroom:// URL): that round-trips through Launch Services, the
    /// plugin's URL handler and a Lua async task, which is both slower and
    /// doesn't use Lightroom's own navigation path -- it feels unlike simply
    /// tapping the key. A synthesized keyDown+keyUp pair goes straight to
    /// Lightroom's event queue and is indistinguishable from a real tap.
    ///
    /// Discrete presses are also what keeps this bounded: Lightroom's runaway
    /// queue only builds while it believes a key is *held*, and each pair
    /// completes too quickly for its internal repeat to start.
    private func stepPhoto(keyCode: UInt16, pid: pid_t) {
        // Deliberately no expectSyntheticKey() here. postToPid delivers
        // straight to Lightroom and bypasses this session tap, so the
        // suppression window buys nothing -- and opening one repeatedly
        // during a hold is actively harmful, since it can match a real
        // autorepeat and pass it through (see EventTapManager.handle).
        KeySynthesizer.postKey(CGKeyCode(keyCode), toPid: pid)
    }

    func stopArrowNavigation(keyCode: UInt16) {
        guard keyCode == navHeldKeyCode else { return }
        navHeldKeyCode = nil
        navTimer?.invalidate()
        navTimer = nil
    }

    private var cropHold: (code: UInt16, started: TimeInterval)?
    private var pendingCrop: UUID?

    private var guide: ShortcutGuide?
    private var guideKey: UInt16?
    private var adjustmentArrows = Set<UInt16>()
    private var dragSession: String?
    private var lastDragX: CGFloat = 0

    private func cancelHolds() {
        if guideKey != nil { guide?.hide(); guideKey = nil }
        dragSession = nil
        wheelHold = nil
        cropHold = nil
        pendingCrop = nil
    }

    private enum CropAction { case confirm, rotate, straighten }
    private let cropQueue = DispatchQueue(label: "com.andrew.darter.crop", qos: .userInitiated)

    /// Walk the AX tree off the event tap's run loop. A new key, focus
    /// change or configuration change invalidates the pending action.
    private func performCropAction(_ action: CropAction, after delay: TimeInterval = 0) {
        guard let pid = frontmostTracker.processID else { return }
        let request = UUID()
        pendingCrop = request
        cropQueue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let button = LightroomUIAutomation.locateAutoStraightenButton(pid: pid) else { return }
            DispatchQueue.main.async {
                guard let self, self.pendingCrop == request,
                      self.frontmostTracker.bundleID == HotkeyMatcher.lightroomBundleID,
                      self.frontmostTracker.processID == pid,
                      !FocusedElementChecker.shouldPassThrough(lightroomPID: pid) else { return }
                self.pendingCrop = nil
                guard LightroomUIAutomation.isAutoStraightenButton(button) else { return }
                switch action {
                case .confirm:
                    KeySynthesizer.postKey(KeyCode.returnKey, toPid: pid)
                case .rotate:
                    EventTapManager.expectSyntheticKey(KeyCode.x)
                    KeySynthesizer.postKey(KeyCode.x, toPid: pid)
                case .straighten:
                    AXUIElementPerformAction(button, kAXPressAction as CFString)
                }
            }
        }
    }

    // MARK: Hold and scroll

    private var sliderFeedback: SliderFeedback?
    private var sliderToast: SliderToast?
    private var wheelHold: WheelHold? {
        didSet {
            if oldValue != nil && wheelHold == nil { sliderToast?.hide() }
        }
    }

    private func scheduleToast(for hold: WheelHold, delay: TimeInterval) {
        guard config.toast.visible else { return }
        // Keep window creation and display queries out of the synchronous tap.
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.wheelHold?.session == hold.session,
                  let pid = self.frontmostTracker.processID else { return }
            if self.sliderToast == nil { self.sliderToast = SliderToast() }
            self.sliderToast?.show(hold.slider.displayName, pid: pid, options: self.config.toast)
            if self.wheelHold?.sequence == 0, let token = self.wheelHold?.beginRequest() {
                LightroomURLSender.requestSlider(hold.slider.paramName, request: token)
            }
        }
    }

    private func releaseWheelKey(_ code: UInt16) -> Bool {
        guard let hold = wheelHold, hold.binding.keyCode == code else { return false }
        wheelHold = nil
        if hold.shouldConfirmCrop {
            performCropAction(.confirm, after: 0.15)
        } else if hold.shouldReplayTap(), frontmostTracker.bundleID == HotkeyMatcher.lightroomBundleID,
           let pid = frontmostTracker.processID, !FocusedElementChecker.shouldPassThrough(lightroomPID: pid) {
            // PID-targeted events bypass the session tap, as in arrow navigation.
            KeySynthesizer.postKey(code, toPid: pid, flags: hold.flags)
        }
        return true
    }

    private func resetHeldSlider(flags: CGEventFlags) -> Bool {
        guard var hold = wheelHold, frontmostTracker.bundleID == HotkeyMatcher.lightroomBundleID,
              let pid = frontmostTracker.processID,
              HotkeyMatcher.wheelScale(config: config, binding: hold.binding, flags: flags) != nil,
              !FocusedElementChecker.shouldPassThrough(lightroomPID: pid) else { return false }
        hold.reset()
        let token = hold.beginRequest()
        wheelHold = hold
        scheduleToast(for: hold, delay: 0)
        LightroomURLSender.requestSlider(hold.slider.paramName, request: token, reset: true)
        return true
    }

    private func handleScroll(_ event: CGEvent) -> Bool {
        guard let hold = wheelHold, frontmostTracker.bundleID == HotkeyMatcher.lightroomBundleID,
              let pid = frontmostTracker.processID, let scroll = NSEvent(cgEvent: event),
              scroll.scrollingDeltaY != 0, abs(scroll.scrollingDeltaY) >= abs(scroll.scrollingDeltaX),
              let scale = HotkeyMatcher.wheelScale(config: config, binding: hold.binding, flags: event.flags)
        else { return false }
        guard scroll.momentumPhase.isEmpty else { return hold.didScroll }
        guard !FocusedElementChecker.shouldPassThrough(lightroomPID: pid) else {
            wheelHold = nil
            return false
        }
        let direction = scroll.isDirectionInvertedFromDevice ? -1.0 : 1.0
        guard let steps = wheelHold?.steps(delta: scroll.scrollingDeltaY * direction,
                                           precise: scroll.hasPreciseScrollingDeltas,
                                           sensitivity: scroll.hasPreciseScrollingDeltas ? config.trackpadSensitivity : config.wheelSensitivity,
                                           reversed: config.reverseScroll) else { return false }
        if !hold.didScroll { scheduleToast(for: hold, delay: 0) }
        sendSteps(steps, scale: scale)
        return true
    }

    private func sendSteps(_ steps: Double, scale: Double) {
        guard steps != 0, let hold = wheelHold else { return }
        let factor = steps * scale
        LightroomURLSender.send(paramName: hold.slider.paramName, delta: hold.slider.step(for: .mouseWheel) * factor,
                                relativeDelta: hold.slider.relativeStep(for: .mouseWheel).map { $0 * factor },
                                request: config.toast.visible ? wheelHold?.beginRequest() : nil)
    }

    private func adjustmentScale(_ flags: CGEventFlags) -> Double? {
        guard let hold = wheelHold, frontmostTracker.bundleID == HotkeyMatcher.lightroomBundleID,
              let pid = frontmostTracker.processID,
              let scale = HotkeyMatcher.wheelScale(config: config, binding: hold.binding, flags: flags),
              !FocusedElementChecker.shouldPassThrough(lightroomPID: pid) else { return nil }
        return scale
    }

    private func startDrag(_ event: CGEvent) -> Bool {
        guard let hold = wheelHold, adjustmentScale(event.flags) != nil,
              let pid = frontmostTracker.processID else { return false }
        // Let clicks on another app, the Dock or the menu bar pass through.
        let number = NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0)
        guard number > 0, let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(number)) as? [[String: Any]],
              info.first?[kCGWindowOwnerPID as String] as? pid_t == pid else { return false }
        lastDragX = event.location.x
        dragSession = hold.session
        wheelHold?.startDrag()
        scheduleToast(for: hold, delay: 0)
        return true
    }

    private func continueDrag(_ event: CGEvent) {
        guard let session = dragSession, wheelHold?.session == session else { return }
        let dx = event.location.x - lastDragX
        lastDragX = event.location.x
        guard let steps = wheelHold?.dragSteps(dx), steps != 0,
              let scale = adjustmentScale(event.flags) else { return }
        sendSteps(steps, scale: scale)
    }

    private func handleKeyDown(keyCode: UInt16, shiftHeld: Bool, optionHeld: Bool, commandHeld: Bool, controlHeld: Bool, isAutorepeat: Bool) -> Bool {
        if isAutorepeat, wheelHold?.binding.keyCode == keyCode || cropHold?.code == keyCode || guideKey == keyCode { return true }
        if !isAutorepeat { adjustmentArrows.remove(keyCode) }
        if let hold = wheelHold, let step = WheelHold.arrowStep(keyCode) {
            var flags: CGEventFlags = []
            if shiftHeld { flags.insert(.maskShift) }
            if optionHeld { flags.insert(.maskAlternate) }
            if controlHeld { flags.insert(.maskControl) }
            if commandHeld { flags.insert(.maskCommand) }
            if let scale = adjustmentScale(flags) {
                adjustmentArrows.insert(keyCode)
                wheelHold?.markUsed(adjusted: true)
                if !hold.didScroll { scheduleToast(for: hold, delay: 0) }
                sendSteps(step, scale: scale)
                return true
            }
        }
        if isAutorepeat && adjustmentArrows.contains(keyCode) { return true }
        if !isAutorepeat { cancelHolds() }
        // Cached, not NSWorkspace.frontmostApplication: this runs on EVERY
        // keystroke inside the synchronous tap, and the workspace call was
        // slow enough that held key-repeat (e.g. arrow-key photo navigation)
        // backed up and kept firing after release.
        let frontmostPID = frontmostTracker.processID
        let frontmostIsLightroom = frontmostTracker.bundleID == HotkeyMatcher.lightroomBundleID

        // Plain left/right arrows: take over navigation (see MARK above).
        // Gated on masterEnabled so Shift+Esc returns arrows to Lightroom's
        // native handling along with everything else.
        if frontmostIsLightroom, config.masterEnabled, keyCode == 123 || keyCode == 124,
           !shiftHeld, !optionHeld, !commandHeld, !controlHeld {
            return handleArrowNavigation(keyCode: keyCode, isAutorepeat: isAutorepeat, frontmostPID: frontmostPID)
        }

        guard let action = HotkeyMatcher.match(
            config: config,
            keyCode: keyCode,
            shiftHeld: shiftHeld,
            optionHeld: optionHeld,
            commandHeld: commandHeld,
            controlHeld: controlHeld,
            frontmostBundleID: frontmostTracker.bundleID
        ) else {
            return false
        }

        // A hyper-key remapper downstream of our tap strips nothing but adds
        // its modifiers after we've seen the event, so a hyper chord looks
        // like a bare keypress here. Reading live modifier state tells them
        // apart. Checked only for keys that already matched, so ordinary
        // typing never pays for it.
        if ModifierState.hasHiddenModifiers(shift: shiftHeld, option: optionHeld,
                                            command: commandHeld, control: controlHeld) {
            return false
        }

        // Only checked once we're already about to intercept a key -- an
        // Accessibility query per keystroke would slow down ordinary typing,
        // but for the small set of bound keys it's worth the round trip.
        // Catches both a text field inside Lightroom (keyword box, filter
        // bar, Help search) and an overlay launcher floating over it
        // (Raycast/Spotlight), which NSWorkspace still reports as Lightroom
        // being frontmost.
        if let pid = frontmostPID,
           FocusedElementChecker.shouldPassThrough(lightroomPID: pid) {
            return false
        }

        switch action {
        case .holdSlider(let slider):
            guard !isAutorepeat, let key = slider.wheelKey else { return false }
            var flags: CGEventFlags = []
            if shiftHeld { flags.insert(.maskShift) }
            if optionHeld { flags.insert(.maskAlternate) }
            if controlHeld { flags.insert(.maskControl) }
            let hold = WheelHold(slider: slider, binding: key, flags: flags)
            wheelHold = hold
            scheduleToast(for: hold, delay: WheelHold.tapDuration)
        case .adjustSlider(let paramName, let delta, let relativeDelta):
            LightroomURLSender.send(paramName: paramName, delta: delta, relativeDelta: relativeDelta)
        case .activateTool("ShortcutGuide"):
            guard !isAutorepeat, let pid = frontmostPID else { return true }
            guideKey = keyCode
            DispatchQueue.main.async { [weak self] in
                guard let self, self.guideKey == keyCode else { return }
                if self.guide == nil { self.guide = ShortcutGuide() }
                self.guide?.show(self.config, pid: pid)
            }
        case .activateTool("Crop"):
            guard !isAutorepeat else { return true }
            cropHold = (keyCode, ProcessInfo.processInfo.systemUptime)
            LightroomURLSender.sendTool(toolName: "Crop")
        case .activateTool(let toolName) where toolName == "AutoStraighten":
            LightroomURLSender.sendTool(toolName: "Crop")
            // Give Lightroom time to render the panel before locating Auto.
            performCropAction(.straighten, after: 0.3)
        case .activateTool(let toolName) where toolName == "RotateCropAspect":
            performCropAction(.rotate)
        case .activateTool(let toolName) where toolName == "WhiteBalancePicker":
            // No SDK hook; synthesize Lightroom's native W. Safe from any
            // module -- W natively jumps to Develop and arms the eyedropper.
            synthesizeNativeKey(KeyCode.w, pid: frontmostPID)
        case .activateTool(let toolName) where toolName == "InfoOverlay":
            // No SDK hook; synthesize Lightroom's native I (cycles the
            // loupe info overlay).
            synthesizeNativeKey(KeyCode.i, pid: frontmostPID)
        case .activateTool(let toolName):
            LightroomURLSender.sendTool(toolName: toolName)
        case .applyPreset(let folder, let name):
            LightroomURLSender.applyPreset(folder: folder, name: name)
        case .toggleMasterEnabled:
            config.masterEnabled.toggle()
        }
        return true
    }

    /// For actions with no SDK hook but a native Lightroom shortcut: post
    /// that key to Lightroom, after telling the tap the next occurrence is
    /// ours (the key may itself be bound in our config -- e.g. the
    /// synthesized W for the white-balance picker is Temperature-increase
    /// here).
    private func synthesizeNativeKey(_ keyCode: UInt16, pid: pid_t?) {
        guard let pid else { return }
        DispatchQueue.main.async {
            EventTapManager.expectSyntheticKey(keyCode)
            KeySynthesizer.postKey(CGKeyCode(keyCode), toPid: pid)
        }
    }

    func updateConfig(_ newConfig: AppConfig) {
        config = newConfig
    }

    func toggleMasterEnabledFromMenu() {
        config.masterEnabled.toggle()
    }

    func openSettings() {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController(coordinator: self)
        }
        // Re-sync in case anything changed since the window was last shown
        // (the controller and its view model are cached for the app's life).
        settingsWindowController?.syncConfig(config)
        settingsWindowController?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func exportSettings() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Darter Settings.json"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try encoder.encode(config).write(to: url)
        } catch {
            showAlert(title: "Export Failed", message: error.localizedDescription)
        }
    }

    func importSettings() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let data = try Data(contentsOf: url)
            let imported = try JSONDecoder().decode(AppConfig.self, from: data)
            // Same normalization as the startup load, so a file exported
            // from an older version picks up migrations and new defaults.
            updateConfig(ConfigStore.normalized(imported))
        } catch {
            showAlert(title: "Import Failed",
                      message: "That file doesn't look like Darter settings.\n\n\(error.localizedDescription)")
        }
    }

    func loadStarterProfile(_ profile: StarterProfile) {
        let alert = NSAlert()
        alert.messageText = "Load the “\(profile.name)” layout?"
        alert.informativeText = "This replaces your slider and tool key bindings, step sizes, and modifiers. Your preset shortcuts (⌘1–0) are kept."
        alert.addButton(withTitle: "Load")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        // A layout profile shouldn't wipe personal choices that aren't about
        // the layout -- keep the user's Lightroom preset assignments and
        // their on/off state.
        var newConfig = profile.config
        newConfig.presetSlots = config.presetSlots
        newConfig.masterEnabled = config.masterEnabled
        updateConfig(ConfigStore.normalized(newConfig))
    }

    private func showAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.runModal()
    }
}
