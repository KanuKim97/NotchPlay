import AppKit

@MainActor final class PiPDock {
    struct Window {
        let id: Int
        let rect: CGRect
        let pid: pid_t
        let layer: Int
        let system: Bool
        var visible = true
        // PIPAgent includes transparent controls outside the visible video.
        var padding: CGSize { system ? CGSize(width:48,height:8) : .zero }
        var videoSize: CGSize {
            CGSize(width:rect.width-padding.width,height:rect.height-padding.height)
        }
    }
    var notes = GlideNote()
    var attached: Window?
    var original: CGRect?
    var heightLimit: CGFloat?
    var sourceRatio: CGFloat?

    // Reusing the rounded result of each resize gradually changes the aspect ratio.
    func targetVideoSize(for window: Window, width: CGFloat) -> CGSize {
        let initial = original?.size ?? window.rect.size
        let ratio = sourceRatio ?? ((initial.height-window.padding.height)/(initial.width-window.padding.width))
        return CGSize(width:width,height:(width*ratio).rounded())
    }
    var watch: Task<Void,Never>?
    var element: AXUIElement?
    var ignored = Set<Int>()
    // Keep a disconnected destination separate from the temporary fallback.
    var requestedDisplay: CGDirectDisplayID?
    var display: CGDirectDisplayID?
    var lastPrimaryTop:CGFloat?
    var sleeping = false
    var needsRevalidation = false
    var recoveryUntil:TimeInterval = 0
    var restoringUntil:TimeInterval = 0
    private var missingSince:TimeInterval?

    func allowTransition(until deadline:TimeInterval) {
        recoveryUntil = deadline
        missingSince = nil
        missingSamples = 0
        nextRetry = 0
        dragStart = nil
        dropPoint = nil
        wasDragged = false
    }

    func shouldReleaseMissing(now:TimeInterval) -> Bool {
        if missingSince == nil { missingSince = now }
        missingSamples += 1
        // Keep the previous screen and music mode during an episode handoff.
        let handoff = element == nil ? 0.0 : 2.5
        return missingSamples >= 3 && now >= recoveryUntil && now - (missingSince ?? now) >= handoff
    }

    func sawWindow() {
        missingSince = nil
        missingSamples = 0
    }
    private var monitor: Any?
    private var dragStart: CGPoint?
    private var dropPoint: CGPoint?
    var wasDragged = false
    var missingSamples = 0
    var nextRetry: TimeInterval = 0
    // WindowServer may report an old or intermediate frame after the last AX write.
    struct SizeRequest {
        let video: CGSize
        private var retries = 0
        private var next: TimeInterval = 0
        init(_ video:CGSize) { self.video = video }
        enum Action { case retry, wait, settle }
        mutating func check(_ actual:CGSize, now:TimeInterval) -> Action {
            if abs(actual.width-video.width) <= 2 && abs(actual.height-video.height) <= 2 { return .settle }
            guard now >= next else { return .wait }
            guard retries < 3 else { return .settle }
            retries += 1
            next = now + 0.22 * Double(retries)
            return .retry
        }
    }
    var requestedSize: SizeRequest?
    var moving = false
    var restorePanel:CrownPanel?
    var userHidden = false
    var minimizedByUs = false
    var enabled: Bool { watch != nil }
    let events = WindowEvents()
    var browsers = Set<String>()
    var nextDiscovery = Date.distantPast

    func pollInterval(visible:Bool,avoidNotes:Bool) -> Int {
        if sleeping { return 5000 }
        if moving || missingSamples > 0 || needsRevalidation || wasDragged { return 150 }
        if visible && avoidNotes && events.notesRunning { return notes.frames.contains(where: { $0.height >= 90 }) ? 180 : 400 }
        if attached != nil { return userHidden ? 900 : 600 }
        return events.createdSupported ? 2000 : 750
    }

    func windows(trusted:Bool,trackNotes:Bool) -> [Window] {
        if Date() >= nextDiscovery {
            let handlers = NSWorkspace.shared.urlsForApplications(toOpen:URL(string:"https://example.com")!)
            browsers = Set(handlers.compactMap { Bundle(url:$0)?.bundleIdentifier?.lowercased() })
            if trusted { events.refresh(handlers:browsers) }
            nextDiscovery = Date().addingTimeInterval(60)
        }
        if let current = attached, !needsRevalidation, !userHidden, ignored.isEmpty,
           (!trackNotes || !events.notesRunning), let frame = current.onScreenBounds() {
            notes.frames.removeAll(keepingCapacity:true)
            return [Window(id:current.id,rect:frame,pid:current.pid,layer:current.layer,system:current.system)]
        }
        let list = CGWindowListCopyWindowInfo([.optionAll,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
        if trackNotes { notes.update(list) } else { notes.frames.removeAll(keepingCapacity:true) }
        return list.compactMap { w in
            guard let layer = w["kCGWindowLayer"] as? Int, layer > 0,
                  let b = w["kCGWindowBounds"] as? [String:CGFloat],
                  let x=b["X"], let y=b["Y"], let width=b["Width"], let height=b["Height"],
                  width >= 100, height >= 60, let id=w["kCGWindowNumber"] as? Int,
                  let pid=w["kCGWindowOwnerPID"] as? pid_t,
                  let owner=NSRunningApplication(processIdentifier:pid)?.bundleIdentifier else { return nil }
            let system = owner.lowercased() == BrowserWindows.systemID
            guard BrowserWindows.accepts(owner,handlers:browsers) else { return nil }
            return Window(id:id,rect:CGRect(x:x,y:y,width:width,height:height),pid:pid,layer:layer,system:system,visible:w["kCGWindowIsOnscreen"] as? Bool ?? false)
        }
    }
    static func near(_ a:CGRect,_ b:CGRect) -> Bool {
        abs(a.minX-b.minX)<=2 && abs(a.minY-b.minY)<=2 && abs(a.width-b.width)<=2 && abs(a.height-b.height)<=2
    }
    func resize(_ desired:CGSize) {
        guard let element else { return }
        var size = desired
        AXUIElementSetAttributeValue(element,kAXSizeAttribute as CFString,AXValueCreate(.cgSize,&size)!)
    }
    func move(_ origin:CGPoint) {
        guard let element else { return }
        var p = origin
        AXUIElementSetAttributeValue(element,kAXPositionAttribute as CFString,AXValueCreate(.cgPoint,&p)!)
    }
    // Capture the actual release point, including drags shorter than a poll.
    func observeDrops() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.leftMouseUp]) { [weak self] event in
            guard let self, !userHidden, let attached, let primary = NSScreen.screens.first else { return }
            let location = NSEvent.mouseLocation
            if event.type == .leftMouseDown {
                let point = CGPoint(x:location.x,y:primary.frame.maxY-location.y)
                dragStart = attached.rect.contains(point) ? location : nil
            } else {
                defer { dragStart = nil }
                if let start = dragStart, hypot(start.x-location.x,start.y-location.y) > 5 {
                    dropPoint = location
                    events.signal()
                }
            }
        }
    }

    func resolveDrop(window: Window, pointer: CGPoint?, follow:Bool) {
        guard wasDragged || dropPoint != nil || pointer != nil else { return }
        defer { dropPoint = nil; wasDragged = false }
        guard follow else { return }
        let screens = NSScreen.screens
        guard let primary = screens.first else { return }
        let center = CGPoint(x:window.rect.midX, y:primary.frame.maxY-window.rect.midY)
        let location = pointer ?? dropPoint ?? center
        if let destination = screens.first(where:{ $0.frame.contains(location) }) ??
            screens.first(where:{ $0.frame.contains(center) }) {
            requestedDisplay = DockPlacement.id(destination)
            display = requestedDisplay
            nextRetry = 0
        }
    }

    func detach(restore:Bool) {
        events.follow(nil,pid:nil)
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        display = nil
        requestedDisplay = nil
        lastPrimaryTop = nil
        needsRevalidation = false
        allowTransition(until:0)
        restoringUntil = 0
        if userHidden { restoreVisibility() }
        if restore, let original { resize(original.size); move(original.origin) }
        attached = nil
        element = nil
        original = nil
        heightLimit = nil
        sourceRatio = nil
        requestedSize = nil
        moving = false
    }
}

@MainActor extension App {
    @objc func toggleAutoDock() {
        if dock.enabled {
            UserDefaults.standard.set(false,forKey:"autoDock")
            dock.watch?.cancel()
            dock.watch = nil
            dock.events.stop()
            autoItem.state = .off
            prefs.automatic = false
            releasePiP()
            dock.ignored.removeAll()
            updateStatus()
            return
        }
        guard AXIsProcessTrusted() else {
            requestAccessibility()
            return
        }
        UserDefaults.standard.set(true,forKey:"autoDock")
        startAutoDock()
    }
    @objc func requestAccessibility() {
        // Let macOS present its own first-request alert before offering a direct Settings link.
        if AXIsProcessTrusted() || UserDefaults.standard.bool(forKey:"requestedAccessibility") {
            NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
            return
        }
        UserDefaults.standard.set(true,forKey:"requestedAccessibility")
        let options = ["AXTrustedCheckOptionPrompt":true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }
    func startAutoDock() {
        guard !dock.enabled else { return }
        autoItem.state = .on
        prefs.automatic = true
        updateStatus()
        dock.events.app = self
        dock.nextDiscovery = .distantPast
        dock.watch = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if !dock.sleeping {
                    let trusted = AXIsProcessTrusted()
                    if prefs.permission != trusted {
                        prefs.permission = trusted
                        dock.nextDiscovery = .distantPast
                        if !trusted { dock.events.stop() }
                    }
                    if accessItem.isHidden != trusted { accessItem.isHidden = trusted }
                    let title = trusted ? "브라우저 PiP 자동 부착" : "브라우저 PiP 자동 부착 (권한 필요)"
                    if autoItem.title != title { autoItem.title = title }
                    checkPiP(trusted:trusted)
                }
                let interval = dock.pollInterval(visible:panel.isVisible,avoidNotes:prefs.avoidNotes)
                do { try await Task.sleep(for:.milliseconds(interval),tolerance:.milliseconds(interval/10)) }
                catch { break }
            }
        }
    }
    func origin(for w: PiPDock.Window) -> CGPoint {
        currentPlacement()?.browserOrigin(w) ?? w.rect.origin
    }
    func resizePiP(animated: Bool = true) {
        guard !dock.sleeping, !dock.userHidden, let w = dock.attached, dock.element != nil,
              let placement = currentPlacement() else { return }
        bar.media.prepareForResize()
        dock.heightLimit = placement.videoHeightLimit
        var target = placement.fitting(dock.targetVideoSize(for:w,width:playerWidth))
        // During a move, keep the browser's accepted size if it only differs
        // by rounding. Repeated AX size writes can cause a visible wobble.
        if animated && abs(target.width-w.videoSize.width) <= 2 && abs(target.height-w.videoSize.height) <= 2 {
            target = w.videoSize
        }
        dock.requestedSize = PiPDock.SizeRequest(target)
        if !animated { hidePiPFrame() }
        dock.moving = true
        dock.nextRetry = 0
        transition(to:target,placement:placement,animated:animated)
        dock.events.signal()
    }
    func checkPiP(trusted: Bool = AXIsProcessTrusted()) {
        guard !dock.sleeping else { return }
        updatePiP(dock.windows(trusted:trusted,trackNotes:prefs.avoidNotes && (panel.isVisible || dock.attached != nil)), trusted: trusted, now: ProcessInfo.processInfo.systemUptime, mouseDown: NSEvent.pressedMouseButtons & 1 != 0)
        dock.events.follow(dock.element,pid:dock.attached?.pid)
    }

    func hidePiPFrame() {
        bar.stop()
        gestures.overlay.orderOut(nil)
        cancelTransition()
        if panel.isVisible { panel.orderOut(nil) }
        if crown.isVisible { crown.orderOut(nil) }
    }

    func updatePiP(_ windows: [PiPDock.Window], trusted: Bool, now: TimeInterval, mouseDown: Bool = false, dropPoint: CGPoint? = nil) {
        guard !dock.sleeping, !NSScreen.screens.isEmpty else { return }
        if now >= dock.recoveryUntil { dock.ignored.formIntersection(windows.map(\.id)) }
        if let attached = dock.attached {
            let current = windows.first(where: { $0.id == attached.id && $0.pid == attached.pid })
            if dock.userHidden {
                if dock.minimizedByUs && dock.isMinimized { return }
                if let current {
                    dock.sawWindow()
                    updateHiddenWindow(current,now:now)
                    return
                }
            }
            // The Dock reports intermediate rectangles while unminimizing.
            if now < dock.restoringUntil { return }
            guard let w = current else {
                dock.restorePanel?.orderOut(nil)
                // WindowServer can omit a window during a Space transition.
                hidePiPFrame()
                if mouseDown { return }
                if trusted && attachReplacement(in:windows, for:attached) { return }
                if dock.shouldReleaseMissing(now:now) { releasePiP(restore:false,ignore:false) }
                return
            }
            dock.sawWindow()
            guard w.visible else {
                hidePiPFrame()
                if trusted && !mouseDown && attachReplacement(in:windows, for:attached) { return }
                // A browser popup on the active Space is not evidence of a closed PiP.
                if trusted && !mouseDown && now >= dock.recoveryUntil {
                    for other in windows where other.visible && other.pid != w.pid && !dock.ignored.contains(other.id) {
                        guard let element = dock.find(other) else { continue }
                        releasePiP(restore:false,ignore:false)
                        attach(other,element:element)
                        return
                    }
                }
                return
            }
            if !trusted && dock.element != nil {
                cancelTransition()
                bar.media.disconnect()
                dock.element = nil
                dock.requestedSize = nil
                refresh()
            }
            if dock.needsRevalidation && !mouseDown {
                guard let placement = DockPlacement.current(display:dock.requestedDisplay,browser:true) else { return }
                dock.display = placement.display
                dock.lastPrimaryTop = placement.primaryTop
                if trusted {
                    guard let live = dock.find(w) else {
                        // AX can temporarily omit windows from the inactive Space.
                        // Keep drawing a known PiP only at its verified location.
                        let aligned = PiPDock.near(w.rect,CGRect(origin:origin(for:w),size:attached.rect.size))
                        if aligned {
                            if dock.element != nil { dock.element = nil; refresh() }
                            if !panel.isVisible || !panel.isOnActiveSpace || !crown.isVisible { reveal() }
                        } else { hidePiPFrame() }
                        return
                    }
                    dock.element = live
                }
                dock.needsRevalidation = false
                dock.moving = false
                if dock.element != nil {
                    let ratio = w.videoSize.height / w.videoSize.width
                    if abs(ratio-attached.videoSize.height/attached.videoSize.width) > 0.015 {
                        dock.sourceRatio = ratio
                    }
                    dock.attached = w
                    if dock.requestedSize == nil, PiPDock.near(w.rect,attached.rect), w.rect.origin == origin(for:w),
                       dock.heightLimit == currentPlacement()?.videoHeightLimit, panel.isVisible {
                        reveal()
                    } else { resizePiP(animated:false) }
                    refresh()
                    return
                }
            }
            // Intermediate sizes are intentional. Do not classify them as drags.
            if let animation = playerAnimation {
                if trusted, let placement = currentPlacement(), placement.display == animation.placement.display,
                   placement.videoHeightLimit != animation.placement.videoHeightLimit {
                    resizePiP()
                }
                return
            }
            if trusted && dock.element == nil && !mouseDown {
                dock.element = dock.find(w)
                if dock.element != nil {
                    expanded = prefs.width > 240
                    dock.attached = w
                    resizePiP(animated:false)
                    refresh()
                    return
                }
            }
            let previousDisplay = dock.display
            if !mouseDown { dock.resolveDrop(window:w, pointer:dropPoint, follow:prefs.follow) }
            if let placement = DockPlacement.current(display:dock.display, browser:true) {
                dock.display = placement.display
            }
            // Zen can change aspect ratio in the same PiP window when the
            // source changes. Restoring the old rectangle would never settle.
            if trusted, !mouseDown, dock.element != nil, let placement = currentPlacement() {
                let ratio = w.videoSize.height / w.videoSize.width
                let previousRatio = attached.videoSize.height / attached.videoSize.width
                let newSource = !dock.moving && previousDisplay == dock.display && abs(ratio-previousRatio) > 0.015
                if newSource {
                    dock.sourceRatio = ratio
                    bar.media.disconnect()
                    dock.element = dock.find(w) ?? dock.element
                }
                if newSource || dock.heightLimit != placement.videoHeightLimit {
                    dock.attached = w
                    resizePiP(animated:!newSource && previousDisplay == dock.display && panel.isVisible)
                    return
                }
            }
            if trusted, !mouseDown, dock.element != nil, let placement = currentPlacement(),
               let target = dock.requestedSize?.video,
               let decision = dock.requestedSize?.check(w.videoSize,now:now) {
                switch decision {
                case .wait: return
                case .retry:
                    // Retry the final size alone, outside Gecko's animated write burst.
                    bar.media.prepareForResize()
                    if let live = dock.find(w) { dock.element = live }
                    dock.withImmediateFrameWrites(dock.zenApplication(for:w)) {
                        dock.resize(CGSize(width:target.width+w.padding.width,height:target.height+w.padding.height))
                        dock.move(placement.browserOrigin(video:target,padding:w.padding))
                    }
                    dock.moving = true
                    return
                case .settle:
                    dock.requestedSize = nil
                }
            }
            let reference = dock.moving ? w : attached
            let desired = CGRect(origin:origin(for:reference),size:reference.rect.size)
            if mouseDown {
                if !PiPDock.near(w.rect,desired) {
                    dock.wasDragged = true
                    hidePiPFrame()
                }
                return
            }
            // Use the last settled size while the browser crosses display scales.
            if !PiPDock.near(w.rect,desired) {
                hidePiPFrame()
                guard trusted, now >= dock.nextRetry else { return }
                dock.wasDragged = false
                bar.media.prepareForResize()
                if let live = dock.find(w) { dock.element = live }
                if abs(w.rect.width-desired.width) > 2 || abs(w.rect.height-desired.height) > 2 {
                    dock.resize(desired.size)
                    // Reconcile with the size the browser actually accepts.
                    dock.moving = true
                }
                dock.move(desired.origin)
                dock.nextRetry = now + 0.6
                return
            }
            dock.nextRetry = 0
            dock.wasDragged = false
            let changed = previousDisplay != dock.display || dock.moving || w.rect.size != attached.rect.size || w.layer != attached.layer
            if dock.sourceRatio == nil { dock.sourceRatio = w.videoSize.height / w.videoSize.width }
            dock.moving = false
            dock.attached = w
            panel.level = NSWindow.Level(rawValue:w.layer-1)
            if changed || !panel.isVisible || !panel.isOnActiveSpace ||
               (hasNotch && (!crown.isVisible || !crown.isOnActiveSpace)) { reveal() }
            if !bar.music && prefs.hover && dock.element != nil && !changed {
                let inside = panel.frame.contains(NSEvent.mouseLocation) || crown.frame.contains(NSEvent.mouseLocation)
                setZoom(inside)
            }
            return
        }
        guard !mouseDown else { return }
        for w in windows where w.visible && !dock.ignored.contains(w.id) {
            let element = trusted ? dock.find(w) : nil
            // A browser may restore its own PiP to the notch. Without AX access,
            // only draw the surrounding UI at a matching saved position.
            let inPlace = PiPDock.near(w.rect,CGRect(origin:origin(for:w),size:w.rect.size))
            let knownSize = Preferences.widths.contains { abs(CGFloat($0)-w.videoSize.width) <= 2 }
            guard element != nil || (!trusted && inPlace && knownSize && (w.layer == 3 || w.system)) else { continue }
            attach(w,element:element)
            return
        }
    }

    // When a new episode replaces the window, keep the selected display
    // and listening mode without restoring the outgoing browser window.
    private func attachReplacement(in windows:[PiPDock.Window], for old:PiPDock.Window) -> Bool {
        for w in windows where w.visible && w.pid == old.pid && w.id != old.id && !dock.ignored.contains(w.id) {
            guard let element = dock.find(w) else { continue }
            let display = dock.requestedDisplay
            let music = bar.music
            let hidden = dock.userHidden
            releasePiP(restore:false,ignore:false)
            attach(w,element:element,preferredDisplay:display,music:music)
            if hidden { toggleBrowserVisibility() }
            return true
        }
        return false
    }

    private func attach(_ w:PiPDock.Window, element:AXUIElement?, preferredDisplay:CGDirectDisplayID? = nil, music:Bool = false) {
        reset()
        dock.element = element
        dock.original = w.rect
        dock.attached = w
        bar.music = music
        dock.requestedDisplay = preferredDisplay ?? prefs.preferredDisplay
        let placement = DockPlacement.current(display:dock.requestedDisplay,browser:true)
        dock.display = placement?.display
        dock.lastPrimaryTop = placement?.primaryTop
        dock.observeDrops()
        expanded = prefs.width > 240
        panel.level = NSWindow.Level(rawValue:w.layer-1)
        panel.ignoresMouseEvents = true
        if element != nil { resizePiP(animated:false) }
        else { expanded = w.videoSize.width == 480; reveal() }
    }
    // Ending one PiP session must never cancel the user's auto-attach preference.
    func releasePiP(restore:Bool = true,ignore:Bool = true) {
        guard let attached = dock.attached else { return }
        gestures.reset()
        cancelTransition()
        if ignore { dock.ignored.insert(attached.id) }
        bar.reset()
        dock.detach(restore:restore)
        panel.ignoresMouseEvents = false
        panel.level = .statusBar
        zoomed = false
        expanded = prefs.width > 240
        applyWindowStyle()
        bar.stop()
        panel.orderOut(nil)
        crown.orderOut(nil)
        visibility.title = "플레이어 표시"
        refresh()
    }
    func applicationWillTerminate(_ notification:Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        dock.watch?.cancel()
        dock.events.stop()
        bar.stop()
        cancelTransition()
        inputs.stop()
        gestures.stop()
        bar.reset()
        dock.detach(restore:true)
    }
}
