import AppKit

@MainActor extension PiPDock {
    var isMinimized: Bool {
        guard let element else { return false }
        var value:CFTypeRef?
        AXUIElementCopyAttributeValue(element,kAXMinimizedAttribute as CFString,&value)
        return value as? Bool == true
    }

    func parkWindow() -> Bool {
        guard let element, let first = NSScreen.screens.first else { return false }
        let bounds = NSScreen.screens.reduce(CGRect.null) { $0.union($1.frame) }
        var position = CGPoint(x:bounds.maxX+64, y:first.frame.maxY-bounds.minY+64)
        return AXUIElementSetAttributeValue(element,kAXPositionAttribute as CFString,
                                             AXValueCreate(.cgPoint,&position)!) == .success
    }

    func hideWindow() -> Bool {
        guard let element, attached != nil else { return false }
        var settable:DarwinBoolean = false
        if AXUIElementIsAttributeSettable(element,kAXMinimizedAttribute as CFString,&settable) == .success,
           settable.boolValue,
           AXUIElementSetAttributeValue(element,kAXMinimizedAttribute as CFString,kCFBooleanTrue) == .success {
            minimizedByUs = true
        } else if !parkWindow() { return false }
        userHidden = true
        moving = false
        nextRetry = ProcessInfo.processInfo.systemUptime + 0.25
        return true
    }

    func restoreVisibility() {
        restorePanel?.orderOut(nil)
        if minimizedByUs, let element {
            AXUIElementSetAttributeValue(element,kAXMinimizedAttribute as CFString,kCFBooleanFalse)
        } else if let attached { move(attached.rect.origin) }
        minimizedByUs = false
        userHidden = false
        nextRetry = 0
    }

    // Zen keeps a small corner on screen even when the AX move succeeded.
    // A restore control may occupy that exact rectangle, never a larger area.
    static func cornerFrame(window:CGRect, displays:[CGRect], primaryTop:CGFloat) -> CGRect? {
        let frame = CGRect(x:window.minX,y:primaryTop-window.maxY,width:window.width,height:window.height)
        let screens = displays.filter { $0.intersects(frame) }
        guard screens.count == 1, let screen = screens.first else { return nil }
        let part = screen.intersection(frame)
        guard (24...56).contains(part.width), (24...48).contains(part.height),
              part.maxX == screen.maxX, part.minY == screen.minY else { return nil }
        return part
    }
}

@MainActor extension App {
    func updateHiddenWindow(_ window:PiPDock.Window, now:TimeInterval) {
        guard window.visible, let primary = NSScreen.screens.first else {
            dock.restorePanel?.orderOut(nil)
            return
        }
        let displays = NSScreen.screens.map(\.frame)
        let frame = CGRect(x:window.rect.minX,y:primary.frame.maxY-window.rect.maxY,
                           width:window.rect.width,height:window.rect.height)
        if !dock.minimizedByUs, let part = PiPDock.cornerFrame(window:window.rect,displays:displays,
                                                               primaryTop:primary.frame.maxY) {
            if dock.restorePanel == nil {
                let panel = CrownPanel(contentRect:part,styleMask:[.nonactivatingPanel,.borderless],
                                       backing:.buffered,defer:false)
                panel.backgroundColor = .black
                panel.hasShadow = false
                panel.hidesOnDeactivate = false
                panel.animationBehavior = .none
                panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.stationary]
                let icon = NSImage(systemSymbolName:"pip.enter",accessibilityDescription:"플레이어 복원") ?? NSImage()
                let button = NSButton(image:icon,target:self,action:#selector(showHide))
                button.isBordered = false
                button.contentTintColor = .white
                button.toolTip = "노치에 플레이어 복원"
                button.setAccessibilityLabel("노치에 플레이어 복원")
                panel.contentView = button
                dock.restorePanel = panel
            }
            if let panel = dock.restorePanel {
                if panel.frame != part { panel.setFrame(part,display:true) }
                panel.level = NSWindow.Level(rawValue:window.layer+1)
                if !panel.isVisible { panel.orderFrontRegardless() }
            }
            return
        }
        dock.restorePanel?.orderOut(nil)
        guard now >= dock.nextRetry, displays.contains(where:{ $0.intersects(frame) }) else { return }
        // Never leave an unrecognized partial window floating without controls.
        toggleBrowserVisibility()
    }

    func toggleBrowserVisibility() {
        if dock.userHidden {
            let minimized = dock.minimizedByUs
            dock.restoreVisibility()
            dock.display = DockPlacement.current(display:dock.requestedDisplay,browser:true)?.display
            if minimized {
                dock.restoringUntil = ProcessInfo.processInfo.systemUptime + 0.4
                dock.needsRevalidation = true
            } else { resizePiP(animated:false) }
        } else {
            guard dock.element != nil else { NSSound.beep(); return }
            gestures.reset()
            cancelTransition()
            bar.media.prepareForResize()
            guard dock.hideWindow() else { NSSound.beep(); return }
            hidePiPFrame()
            zoomed = false
        }
        dock.events.signal()
        visibility.title = dock.userHidden ? "플레이어 표시" : "플레이어 숨기기"
        refresh()
    }
}
