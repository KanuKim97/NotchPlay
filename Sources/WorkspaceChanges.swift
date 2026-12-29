import AppKit

// WindowServer can briefly return no windows (or pre-sleep coordinates)
// while a display is waking or macOS is changing Spaces.
@MainActor extension App {
    func observeWorkspace() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(self,selector:#selector(runningApplicationsChanged(_:)),name:name,object:nil)
        }
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.activeSpaceDidChangeNotification] {
            center.addObserver(self,selector:#selector(workspaceChanged(_:)),name:name,object:nil)
        }
    }

    @objc func workspaceChanged(_ notification:Notification) {
        switch notification.name {
        case NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification:
            bar.stop()
            dock.sleeping = true
            dock.restorePanel?.orderOut(nil)
            resize?.cancel()
            gestures.reset()
            cancelTransition()
            if dock.attached != nil {
                bar.media.disconnect()
                hidePiPFrame()
            }
            return
        case NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification:
            dock.sleeping = false
            dock.nextDiscovery = .distantPast
        default: break
        }
        recoverWorkspace(now:ProcessInfo.processInfo.systemUptime)
    }

    func applicationDidChangeScreenParameters(_ notification:Notification) {
        recoverWorkspace(now:ProcessInfo.processInfo.systemUptime)
    }

    func recoverWorkspace(now:TimeInterval) {
        prefs.screens = NSScreen.screens
        guard !dock.sleeping else { return }
        dock.allowTransition(until:now+3)
        dock.events.signal()
        if panel.isVisible { startBar() }
        resize?.cancel()
        gestures.reset()
        cancelTransition()
        if dock.attached != nil {
            bar.media.disconnect()
            // Re-acquire the external window after the next valid sample.
            // A manually hidden PiP must stay hidden, including across wake.
            if dock.userHidden {
                if !dock.minimizedByUs && dock.parkWindow() { dock.nextRetry = now+0.35 }
            } else {
                if let next = DockPlacement.current(display:dock.requestedDisplay,browser:true),
                   next.display != dock.display || next.primaryTop != dock.lastPrimaryTop {
                    hidePiPFrame()
                }
                dock.needsRevalidation = true
            }
        } else {
            place()
            if panel.isVisible { panel.orderFrontRegardless(); syncCrown() }
        }
    }
}
