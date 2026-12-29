import AppKit

// Notifications are hints. WindowServer and PiPDock still verify ownership,
// geometry and the accessibility identity before moving a window.
@MainActor final class WindowEvents {
    private var observers:[pid_t:AXObserver] = [:]
    private var creationPIDs = Set<pid_t>()
    private var observedWindow:AXUIElement?
    private var windowPID:pid_t?
    private var pending:Task<Void,Never>?
    private let windowEvents = [kAXMovedNotification,kAXResizedNotification,kAXUIElementDestroyedNotification]
    weak var app:App?
    private(set) var notesRunning = false
    private(set) var createdSupported = false

    func refresh(handlers:Set<String>) {
        let running = NSWorkspace.shared.runningApplications.filter {
            guard let id = $0.bundleIdentifier else { return false }
            return id == "com.moeka0819.notchu" || BrowserWindows.accepts(id,handlers:handlers)
        }
        notesRunning = running.contains { $0.bundleIdentifier == "com.moeka0819.notchu" }
        let live = Set(running.map(\.processIdentifier))
        for pid in Set(observers.keys).subtracting(live) { remove(pid) }
        for process in running where observers[process.processIdentifier] == nil {
            let pid = process.processIdentifier
            var result:AXObserver?
            guard AXObserverCreate(pid,{ _,_,notification,_ in
                MainActor.assumeIsolated {
                    guard let app = NSApp.delegate as? App else { return }
                    let name = notification as String
                    if app.playerAnimation != nil && (name == kAXMovedNotification || name == kAXResizedNotification) { return }
                    app.dock.events.signal()
                }
            },&result) == .success, let observer = result else { continue }
            let element = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(element,0.12)
            var names = [kAXWindowCreatedNotification,kAXFocusedWindowChangedNotification]
            if process.bundleIdentifier == "com.moeka0819.notchu" {
                names += [kAXResizedNotification,kAXMovedNotification,kAXUIElementDestroyedNotification]
            }
            var accepted = false
            for name in names {
                if AXObserverAddNotification(observer,element,name as CFString,nil) == .success {
                    if name == kAXWindowCreatedNotification { creationPIDs.insert(pid) }
                    accepted = true
                }
            }
            if accepted {
                observers[pid] = observer
                CFRunLoopAddSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(observer),.commonModes)
            }
        }
        createdSupported = !running.isEmpty && creationPIDs == live
    }

    func follow(_ window:AXUIElement?,pid:pid_t?) {
        if let window, let observedWindow, CFEqual(window,observedWindow) && pid == windowPID { return }
        if let old = observedWindow, let windowPID, let observer = observers[windowPID] {
            for name in windowEvents { AXObserverRemoveNotification(observer,old,name as CFString) }
        }
        observedWindow = nil
        windowPID = nil
        guard let window, let pid, let observer = observers[pid] else { return }
        for name in windowEvents { AXObserverAddNotification(observer,window,name as CFString,nil) }
        observedWindow = window
        windowPID = pid
    }

    private func remove(_ pid:pid_t) {
        creationPIDs.remove(pid)
        if windowPID == pid { follow(nil,pid:nil) }
        if let observer = observers.removeValue(forKey:pid) {
            CFRunLoopRemoveSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(observer),.commonModes)
        }
    }

    func signal() {
        guard let app, app.dock.enabled, !app.dock.sleeping, pending == nil else { return }
        pending = Task { [weak self] in
            // Coalesce the AX move/resize pair and allow newly created windows
            // to publish their title. A second sample confirms the snap.
            for delay in [35,150,320] {
                do { try await Task.sleep(for:.milliseconds(delay)) } catch { return }
                guard let app = self?.app, app.dock.enabled, !app.dock.sleeping else { break }
                app.checkPiP()
                if app.dock.attached != nil && !app.dock.moving && app.panel.isVisible && delay > 35 { break }
            }
            self?.pending = nil
        }
    }

    func stop() {
        pending?.cancel()
        pending = nil
        for pid in Array(observers.keys) { remove(pid) }
        createdSupported = false
    }
}

@MainActor extension App {
    @objc func runningApplicationsChanged(_ notification:Notification) {
        guard dock.enabled, let process = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              let id = process.bundleIdentifier,
              id == "com.moeka0819.notchu" || BrowserWindows.accepts(id, handlers:dock.browsers) else { return }
        dock.nextDiscovery = .distantPast
        dock.events.signal()
    }
}
