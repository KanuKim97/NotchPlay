import AppKit
// Only moves a test window created by this executable's child process.
@main struct PiPWindowTest {
    @MainActor static func main() {
        do { try run() } catch { print(error);exit(1) }
    }
    @MainActor static var fixture:NSWindow?
    @MainActor static func showFixture() {
        let win = NSWindow(contentRect: NSRect(x:80,y:140,width:214,height:120),
                           styleMask:[.titled,.resizable,.miniaturizable],backing:.buffered,defer:false)
        win.title = "Picture-in-Picture"
        win.level = .floating
        win.backgroundColor = .black
        fixture = win
        win.orderFrontRegardless()
    }
    @MainActor static func run() throws {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        if CommandLine.arguments.contains("--fixture") {
            showFixture()
            FileHandle.standardInput.readabilityHandler = { input in
                input.readabilityHandler = nil
                guard !input.availableData.isEmpty else { return }
                DispatchQueue.main.async {
                    for old in NSApp.windows where old.title == "Picture-in-Picture" { old.orderOut(nil) }
                    showFixture()
                }
            }
            DispatchQueue.main.asyncAfter(deadline:.now()+45){ NSApp.terminate(nil) }
            application.run()
            return
        }
        guard AXIsProcessTrusted() else { print("Window test requires AX permission"); exit(2) }
        let app = App()
        let child = Process()
        child.executableURL = Bundle.main.executableURL!
        child.arguments = ["--fixture"]
        let commands = Pipe()
        child.standardInput = commands
        try child.run()
        defer { if child.isRunning { child.terminate() } }
        typealias W = PiPDock.Window
        func readWindow() throws -> W {
            let rows = CGWindowListCopyWindowInfo(.optionOnScreenOnly,kCGNullWindowID) as? [[String:Any]] ?? []
            guard let row = rows.first(where: { $0["kCGWindowOwnerPID"] as? pid_t == child.processIdentifier && $0["kCGWindowLayer"] as? Int == 3 }),
                  let id = row["kCGWindowNumber"] as? Int, let b = row["kCGWindowBounds"] as? [String:CGFloat]
            else { throw TestError.missingFixture }
            return W(id:id, rect:CGRect(x:b["X"]!,y:b["Y"]!,width:b["Width"]!,height:b["Height"]!),pid:child.processIdentifier,layer:3,system:false)
        }
        func tick(_ down:Bool = false, drop:CGPoint? = nil) throws {
            RunLoop.main.run(until:Date().addingTimeInterval(0.25))
            let w = try readWindow()
            print(w.id, w.rect)
            app.updatePiP([w],trusted:true,now:ProcessInfo.processInfo.systemUptime,mouseDown:down,dropPoint:drop)
        }
        // WindowServer can return a transient frame during a snap or Dock
        // animation. Require two consecutive exact samples within a deadline.
        func settled(_ target:CGRect, id:Int) throws -> W {
            let deadline = Date().addingTimeInterval(3)
            var matches = 0
            while Date() < deadline {
                do {
                    try tick()
                    let sample = try readWindow()
                    matches = sample.id == id && sample.rect == target && app.panel.isVisible && app.crown.isVisible ? matches+1 : 0
                    if matches == 2 { return sample }
                } catch TestError.missingFixture { matches = 0 }
            }
            throw TestError.didNotReturn
        }
        let ready = Date().addingTimeInterval(3)
        while (try? readWindow()) == nil, Date() < ready { usleep(100000) }
        for _ in 0..<4 { try tick() }
        let original = try readWindow()
        guard original.rect.width == 480, original.rect.origin == app.origin(for:original), app.panel.isVisible else { throw TestError.missingAttachment }
        let screens = NSScreen.screens
        let primary = screens[0]
        let home = screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? primary
        let other = screens.first(where: { $0 != home })
        let route = other.map { [home, $0, $0, home] } ?? [home]
        for (step, screen) in route.enumerated() {
            let drop = CGPoint(x:screen.frame.midX-80,y:screen.frame.midY+30)
            let p = CGPoint(x:drop.x-100,y:primary.frame.maxY-drop.y-80)
            app.dock.move(p)
            try tick(true)
            let held = try readWindow()
            guard held.rect.origin == p && !app.panel.isVisible else { throw TestError.movedEarly }
            try tick(drop: step == 1 ? nil : drop)
            let top = screen.safeAreaInsets.top > 0 ? screen.frame.maxY : screen.visibleFrame.maxY
            let strip = screen.safeAreaInsets.top > 0 ? screen.safeAreaInsets.top : 32
            let expected = CGPoint(x:screen.frame.midX-original.rect.width/2,y:primary.frame.maxY-top+strip+6)
            let result = try settled(CGRect(origin:expected,size:original.rect.size),id:original.id)
            print("Expected",expected,"Panel",app.panel.frame,"Crown",app.crown.frame)
            guard result.rect.origin == expected, result.rect.size == original.rect.size,
                  app.panel.isVisible, app.crown.isVisible, app.dock.ignored.isEmpty,
                  app.panel.frame.midX == screen.frame.midX,
                  app.crown.frame.midX == screen.frame.midX,
                  app.crown.frame.maxY == top, app.panel.frame.maxY == top-strip,
                  app.panel.frame.minX+6 == result.rect.minX else { throw TestError.didNotReturn }
        }
        if app.currentPlacement() != nil {
            // Feed the same window geometry as an expanded GlideNote on the
            // built-in screen. The PiP fixture is a real, independent window.
            let note = CGRect(x:home.frame.midX-236,y:primary.frame.maxY-app.currentPlacement()!.top,width:472,height:320)
            func checkTravel(to notes:[CGRect]) throws {
                let from = app.panel.frame.maxY
                app.dock.notes.frames = notes
                try tick()
                let target = app.currentPlacement()!.panelTop
                var samples = Set<CGFloat>()
                let deadline = Date().addingTimeInterval(1)
                while app.playerAnimation != nil && Date() < deadline {
                    RunLoop.main.run(until:Date().addingTimeInterval(0.012))
                    guard app.panel.isVisible, app.crown.isVisible,
                          app.crown.frame.minY == app.panel.frame.maxY else { throw TestError.didNotReturn }
                    let y = app.panel.frame.maxY
                    if y > min(from,target), y < max(from,target) { samples.insert(y) }
                }
                if app.prefs.animate && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                    guard samples.count >= 4 else { throw TestError.noAnimation }
                }
                print("Travel intermediate positions",samples.count)
                try tick()
            }
            try checkTravel(to:[note])
            let lowered = try readWindow()
            guard app.panel.isVisible, lowered.rect.minY == note.maxY+6+32+6,
                  app.crown.frame.maxY == primary.frame.maxY-note.maxY-6 else { throw TestError.didNotReturn }
            try checkTravel(to:[])
            let returned = try readWindow()
            guard app.panel.isVisible, returned.rect == original.rect else { throw TestError.didNotReturn }
            print("Expanded note simulation: real window moved below note and returned")
            if app.prefs.animate && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                app.dock.notes.frames = [note]
                try tick()
                RunLoop.main.run(until:Date().addingTimeInterval(0.14))
                let partial = app.panel.frame.maxY
                guard partial < home.frame.maxY-home.safeAreaInsets.top, app.playerAnimation != nil else { throw TestError.noAnimation }
                app.dock.notes.frames = []
                app.updatePiP([try readWindow()],trusted:true,now:ProcessInfo.processInfo.systemUptime)
                guard app.panel.frame.maxY == partial, app.playerAnimation?.curve.startTop == partial else { throw TestError.noAnimation }
                RunLoop.main.run(until:Date().addingTimeInterval(0.55))
                try tick()
                let restored = try readWindow()
                guard restored.rect == original.rect, app.panel.isVisible, app.crown.isVisible else { throw TestError.didNotReturn }
                print("Interrupted slide reversed from the current position")
            }
        }
        // Same window, new episode: simulate an aspect-ratio change by the browser.
        app.dock.resize(CGSize(width:427,height:240))
        for _ in 0..<4 { try tick() }
        let switched = try readWindow()
        guard switched.id == original.id, switched.rect.size == CGSize(width:480,height:270),
              app.panel.isVisible, app.crown.isVisible,
              app.panel.frame.width == switched.rect.width + 12 else { throw TestError.didNotReturn }
        print("Same-window aspect-ratio change retained both panels")
        let previousDisplay = app.dock.display
        app.bar.music = true
        let gap = ProcessInfo.processInfo.systemUptime
        for i in 0..<7 { app.updatePiP([],trusted:true,now:gap+Double(i)*0.2) }
        guard app.dock.attached?.id == switched.id, !app.panel.isVisible else {throw TestError.missingAttachment}

        try commands.fileHandleForWriting.write(contentsOf:Data([1]))
        for _ in 0..<4 { try tick() }
        let replaced = try readWindow()
        guard replaced.id != switched.id, app.dock.attached?.id == replaced.id,
              app.dock.display == previousDisplay, app.bar.music, app.panel.isVisible, app.crown.isVisible,
              replaced.rect.origin == app.origin(for:replaced) else { throw TestError.didNotReturn }
        print("Replacement window reattached on the same display with both panels visible")
        app.performCommand(.visibility)
        RunLoop.main.run(until:Date().addingTimeInterval(0.8))
        guard app.dock.userHidden, !app.panel.isVisible, !app.crown.isVisible,
              (try? readWindow()) == nil else { throw TestError.didNotHide }
        app.updatePiP([],trusted:true,now:ProcessInfo.processInfo.systemUptime)
        app.performCommand(.visibility)
        let shown = try settled(replaced.rect,id:replaced.id)
        guard !app.dock.userHidden, shown.id == replaced.id, shown.rect == replaced.rect,
              app.panel.isVisible,app.crown.isVisible else { throw TestError.didNotReturn }
        print("Window hide and restore retained the same window and position")
        print("Window snap and display transfer passed on",screens.count,"display(s)")
    }
    enum TestError: Error { case didNotHide, missingFixture, missingAttachment, movedEarly, didNotReturn, noAnimation }
}
