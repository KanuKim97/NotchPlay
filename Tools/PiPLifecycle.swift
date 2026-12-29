import AppKit
@main struct Lifecycle {
    @MainActor static func main() {
        _ = NSApplication.shared
        let app = App()
        precondition(app.expanded)
        app.place()
        precondition(app.panel.frame.width == 492)
        app.hover(false)
        precondition(app.expanded && app.resize == nil)
        app.dock.watch = Task {}
        app.autoItem.state = .on
        let initial = app.dock.watch
        typealias Window = PiPDock.Window
        func sample(_ id:Int, hidden:Bool = false, offset:CGFloat = 0) -> Window {
            let size = CGSize(width:240,height:120)
            let base = Window(id:id,rect:CGRect(origin:.zero,size:size),pid:-1,layer:3,system:false)
            var origin = app.origin(for:base)
            origin.x += offset
            return Window(id:id,rect:CGRect(origin:origin,size:size),pid:-1,layer:3,system:false,visible:!hidden)
        }
        var t:Double = 10
        func tick(_ windows:[Window]) {
            t += 0.5
            app.updatePiP(windows,trusted:false,now:t)
        }
        for id in 1...4 {
            tick([sample(id)])
            precondition(app.panel.isVisible && app.dock.attached?.id == id)
            tick([sample(id,hidden:true)])
            precondition(!app.panel.isVisible && app.dock.attached?.id == id)
            tick([sample(id)])
            precondition(app.panel.isVisible)
            tick([])
            tick([sample(id,offset:45)])
            tick([sample(id)])
            precondition(app.panel.isVisible && app.dock.ignored.isEmpty)
            tick([]); tick([]); tick([])
            precondition(app.dock.attached == nil && app.dock.watch == initial && app.autoItem.state == .on)
        }
        tick([sample(5)])
        for offset: CGFloat in [50, -2600, 700] {
            app.updatePiP([sample(5,offset:offset)],trusted:false,now:t,mouseDown:true)
            precondition(app.dock.wasDragged && !app.panel.isVisible)
            let home = NSScreen.screens.first(where:{$0.safeAreaInsets.top > 0}) ?? NSScreen.screens[0]
            let point = CGPoint(x:home.frame.midX,y:home.frame.midY)
            app.updatePiP([sample(5,offset:offset)],trusted:false,now:t,dropPoint:point)
            precondition(app.dock.display == DockPlacement.id(home))
            precondition(app.dock.attached?.id == 5 && app.dock.ignored.isEmpty)
            tick([sample(5)])
            precondition(app.panel.isVisible && !app.dock.wasDragged)
        }
        app.releasePiP()
        precondition(app.dock.attached == nil && app.dock.ignored.contains(5))
        tick([sample(5)])
        precondition(app.dock.attached == nil)
        tick([sample(6)])
        precondition(app.dock.attached?.id == 6)
        let sleep = Notification(name:NSWorkspace.willSleepNotification)
        let wake = Notification(name:NSWorkspace.didWakeNotification)
        app.workspaceChanged(sleep)
        for _ in 0..<6 { tick([]) }
        precondition(app.dock.sleeping && app.dock.attached?.id == 6 && !app.panel.isVisible)
        app.workspaceChanged(wake)
        app.recoverWorkspace(now:t)
        for _ in 0..<4 { tick([]) }
        precondition(!app.dock.sleeping && app.dock.attached?.id == 6)
        tick([sample(6)])
        precondition(app.panel.isVisible && app.crown.isVisible)
        app.dock.requestedDisplay = UInt32.max
        app.recoverWorkspace(now:t)
        tick([sample(6)])
        precondition(app.dock.requestedDisplay == UInt32.max && app.dock.display != UInt32.max)
        app.dock.ignored.insert(51)
        app.recoverWorkspace(now:t)
        tick([sample(6,hidden:true),sample(9,offset:500)])
        precondition(!app.panel.isVisible && app.dock.attached?.id == 6 && app.dock.ignored.contains(51))
        tick([sample(6)])
        precondition(app.panel.isVisible && app.crown.isVisible && app.dock.watch == initial)
        app.dock.userHidden = true
        app.hidePiPFrame()
        app.workspaceChanged(sleep)
        app.workspaceChanged(wake)
        app.recoverWorkspace(now:t)
        tick([sample(6,hidden:true)])
        precondition(app.dock.userHidden && !app.panel.isVisible && !app.crown.isVisible)
        app.releasePiP(restore:false)
        precondition(app.dock.requestedDisplay == nil && !app.dock.userHidden && !app.dock.needsRevalidation)
        print("Simulated sleep, wake, Space, unrelated popup, display fallback and hidden state passed")
        print("Focus, visibility, transient loss, close/reopen and drag return and explicit detach checks passed")
    }
}
