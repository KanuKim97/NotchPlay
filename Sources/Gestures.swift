import AppKit

struct GestureSteps {
    private var amount:CGFloat = 0
    private var last:TimeInterval = -.infinity
    private var emitted:TimeInterval = -.infinity
    mutating func step(delta:CGFloat, threshold:CGFloat, timestamp:TimeInterval) -> Int? {
        guard delta.isFinite, delta != 0, threshold > 0 else { return nil }
        if timestamp-last > 0.25 || amount*delta < 0 { amount = 0 }
        last = timestamp
        amount += delta
        guard abs(amount) >= threshold, timestamp-emitted >= 0.13 else { return nil }
        amount = 0
        emitted = timestamp
        return delta > 0 ? 1 : -1
    }
}

private final class GestureSurface:NSView {
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
}

@MainActor final class PlayerGestures {
    let overlay = NSPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    var pendingClick:Task<Void,Never>?
    private var wheel = GestureSteps()
    private var pinch = GestureSteps()
    private var monitors:[Any] = []
    var manualSize = false
    var lastLarge = 480

    func reset() {
        pendingClick?.cancel()
        pendingClick = nil
        wheel = GestureSteps()
        pinch = GestureSteps()
        manualSize = false
        overlay.orderOut(nil)
    }

    func start(_ app:App) {
        overlay.animationBehavior = .none
        overlay.isOpaque = false
        overlay.backgroundColor = NSColor.black.withAlphaComponent(0.01)
        overlay.hasShadow = false
        overlay.hidesOnDeactivate = false
        overlay.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.stationary]
        overlay.contentView = GestureSurface()
        let mask:NSEvent.EventTypeMask = [.scrollWheel,.magnify,.leftMouseDown,.rightMouseDown,.flagsChanged]
        if let local = NSEvent.addLocalMonitorForEvents(matching:mask, handler:{ [weak app] event in
            guard let app else { return event }
            if event.type == .flagsChanged { app.updateGesturePanel(); return event }
            return app.gestures.handle(event,app:app) ? nil : event
        }) { monitors.append(local) }
        if let flags = NSEvent.addGlobalMonitorForEvents(matching:.flagsChanged, handler:{ [weak app] _ in
            app?.updateGesturePanel()
        }) { monitors.append(flags) }
    }

    func stop() {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors.removeAll()
        reset()
    }

    func handle(_ event:NSEvent,app:App) -> Bool {
        let config = app.inputs.gestures
        guard app.panel.isVisible,config.enabled else { return false }
        let video = event.window === app.panel && app.dock.attached == nil && app.tube == nil && !app.prefs.passThrough
        let crown = event.window === app.crown
        guard video || crown || event.window === overlay else { return false }
        switch event.type {
        case .leftMouseDown:
            if crown, let view = app.crown.contentView, view.hitTest(event.locationInWindow) is NSButton { return false }
            if event.clickCount == 1 {
                pendingClick?.cancel()
                if video && config.doubleClick != .none {
                    pendingClick = Task { [weak app] in
                        do { try await Task.sleep(for:.seconds(NSEvent.doubleClickInterval)) } catch { return }
                        guard let app,app.panel.isVisible,app.dock.attached == nil,app.tube == nil else { return }
                        app.toggle()
                    }
                    return true
                }
                return false
            }
            guard event.clickCount == 2, config.doubleClick != .none else { return false }
            pendingClick?.cancel()
            app.performGesture(config.doubleClick)
        case .rightMouseDown:
            guard config.rightClick != .none else { return false }
            app.performGesture(config.rightClick)
        case .scrollWheel:
            guard config.scroll != .none,abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX) else { return false }
            guard event.momentumPhase.isEmpty else { return true }
            if event.phase.contains(.began) { wheel = GestureSteps() }
            let threshold:CGFloat = event.hasPreciseScrollingDeltas ? 45/config.sensitivity : 1
            if let direction = wheel.step(delta:event.scrollingDeltaY,threshold:threshold,timestamp:event.timestamp) {
                app.performAxis(config.scroll,direction:config.reverseScroll ? -direction : direction)
            }
        case .magnify:
            guard config.pinch != .none else { return false }
            if event.phase.contains(.began) { pinch = GestureSteps() }
            if let direction = pinch.step(delta:event.magnification,threshold:0.14/config.sensitivity,timestamp:event.timestamp) {
                app.performAxis(config.pinch,direction:direction)
            }
        default: return false
        }
        return true
    }
}

@MainActor extension App {
    // Browser-owned windows keep normal click, drag and playback behavior.
    // Route gestures through a temporary non-activating panel only while held.
    func updateGesturePanel() {
        let config = inputs.gestures
        let overlay = gestures.overlay
        let needsOverlay = dock.attached != nil || (tube != nil && !prefs.passThrough)
        let flags = NSEvent.modifierFlags.intersection([.command,.control,.option,.shift])
        guard needsOverlay, panel.isVisible, config.enabled, config.modifier != .off,
              flags == config.modifier.flag, inputs.recording == nil else {
            if overlay.isVisible { overlay.orderOut(nil) }
            return
        }
        let frame = panel.frame.insetBy(dx:6,dy:6)
        guard frame.height > 0 else { return }
        if overlay.frame != frame { overlay.setFrame(frame,display:false) }
        let level = NSWindow.Level(rawValue:max(panel.level.rawValue+2,NSWindow.Level.statusBar.rawValue))
        if overlay.level != level { overlay.level = level }
        if !overlay.isVisible { overlay.orderFrontRegardless() }
    }

    func performAxis(_ action:AxisAction,direction:Int) {
        switch action {
        case .size: performCommand(direction > 0 ? .grow : .shrink)
        case .seek: performCommand(direction > 0 ? .forward : .back)
        case .none: break
        }
    }
    func performGesture(_ action:GestureAction) {
        switch action {
        case .compact: performCommand(.compact)
        case .music: performCommand(.music)
        case .play: performCommand(.play)
        case .visibility: performCommand(.visibility)
        case .menu: showQuickMenu()
        case .none: break
        }
    }
    func supports(_ command:PlayerCommand) -> Bool {
        if command == .preferences { return true }
        if command == .visibility { return dock.attached == nil || dock.element != nil }
        guard panel.isVisible else { return false }
        switch command {
        case .play: return dock.attached == nil ? tube?.state != -9 : bar.media.supports(.play)
        case .forward,.back: return !mirroring && (dock.attached == nil || bar.media.supports(command == .forward ? .forward : .back))
        case .music: return !mirroring && (dock.attached == nil || dock.element != nil)
        default: return dock.attached == nil || dock.element != nil
        }
    }
    func performCommand(_ command:PlayerCommand) {
        guard supports(command) else { NSSound.beep(); return }
        switch command {
        case .visibility: showHide()
        case .play: if dock.attached != nil { mediaPlay() } else { toggle() }
        case .music: toggleMusic()
        case .compact: toggleCompact()
        case .grow,.shrink:
            let widths = Preferences.widths.filter { tube == nil || $0 >= 360 }
            let current = Int(playerWidth)
            let next = command == .grow ? widths.first { $0 > current } : widths.last { $0 < current }
            if let next { setManualWidth(next) }
        case .back,.forward: mediaSkip(command == .forward ? bar.forward : bar.back)
        case .preferences: openPreferences()
        }
    }

    func setManualWidth(_ width:Int) {
        if prefs.width > 240 { gestures.lastLarge = prefs.width }
        else if zoomed { gestures.lastLarge = 480 }
        gestures.manualSize = true
        prefs.width = width
    }

    @objc private func quickAction(_ sender:NSMenuItem) {
        if let value = sender.representedObject as? String,let command = PlayerCommand(rawValue:value) {
            performCommand(command)
        } else if Preferences.widths.contains(sender.tag) { setManualWidth(sender.tag) }
    }

    func showQuickMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ command:PlayerCommand) {
            let item = menu.addItem(withTitle:command.title,action:#selector(quickAction(_:)),keyEquivalent:"")
            item.target = self
            item.representedObject = command.rawValue
            item.isEnabled = supports(command)
            if command == .music { item.state = bar.music ? .on : .off }
        }
        add(.play); add(.back); add(.forward)
        menu.addItem(.separator())
        let size = NSMenu()
        for width in Preferences.widths where tube == nil || width >= 360 {
            let item = size.addItem(withTitle:"\(width) pt",action:#selector(quickAction(_:)),keyEquivalent:"")
            item.target = self
            item.tag = width
            item.state = prefs.width == width ? .on : .off
        }
        let parent = menu.addItem(withTitle:"기본 너비",action:nil,keyEquivalent:"")
        parent.submenu = size
        parent.isEnabled = supports(.compact)
        add(.compact); add(.music); add(.visibility)
        menu.addItem(.separator())
        add(.preferences)
        menu.popUp(positioning:nil,at:NSEvent.mouseLocation,in:nil)
    }
}
