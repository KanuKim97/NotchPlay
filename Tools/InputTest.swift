import AppKit
import Carbon.HIToolbox

@main struct InputTest {
    @MainActor static func main() {
        let nsApp = NSApplication.shared
        nsApp.setActivationPolicy(.accessory)
        nsApp.finishLaunching()
        let app = App()
        app.prefs.owner = app
        let suite = "NotchPlay.InputTest." + UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let settings = InputSettings(defaults:defaults)
        settings.assign(nil,to:.visibility)
        settings.start(app)
        defer { settings.stop() }
        let testKey = Shortcut(code:28,flags:[.command,.control,.option,.shift])
        settings.assign(testKey,to:.visibility)
        precondition(settings.error == nil && settings.shortcuts[.visibility] == testKey)
        let other = HotKeys()
        precondition(!other.replace(.play,with:testKey))
        other.stop()
        app.panel.contentView = app.surface
        app.crown.contentView = Crown(frame:.zero)
        app.panel.hidesOnDeactivate = false
        app.crown.hidesOnDeactivate = false
        app.setupControls()
        app.prefs.animate = false
        app.reveal()
        // Send a Carbon hot-key notification only to this test process.
        var event: EventRef?
        precondition(CreateEvent(nil,OSType(kEventClassKeyboard),UInt32(kEventHotKeyPressed),GetCurrentEventTime(),0,&event) == noErr)
        var id = EventHotKeyID(signature:0x4E504C59,id:1)
        precondition(SetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),MemoryLayout<EventHotKeyID>.size,&id) == noErr)
        precondition(SendEventToEventTarget(event,GetApplicationEventTarget()) == noErr)
        ReleaseEvent(event)
        precondition(!app.panel.isVisible && !app.crown.isVisible)
        settings.assign(nil,to:.visibility)
        precondition(other.replace(.play,with:testKey))
        other.stop()
        print("Carbon registration, collision handling, dispatch, release passed")
        app.reveal()
        app.inputs.gestures = GestureSettings()
        app.prefs.width = 240
        func click(_ count:Int, right:Bool = false) -> Bool {
            let e = NSEvent.mouseEvent(with:right ? .rightMouseDown : .leftMouseDown,location:CGPoint(x:50,y:50),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:app.panel.windowNumber,context:nil,eventNumber:1,clickCount:count,pressure:1)!
            return app.gestures.handle(e,app:app)
        }
        precondition(click(1) && click(2) && app.prefs.width == 480)
        app.inputs.gestures.doubleClick = .none
        precondition(!click(2) && app.prefs.width == 480)
        app.inputs.gestures.rightClick = .compact
        precondition(click(1,right:true) && app.prefs.width == 240)
        app.inputs.gestures.rightClick = .none
        precondition(!click(1,right:true))
        print("Player mouse events and changed gesture mappings passed")
        app.inputs.gestures = GestureSettings()
        app.gestures.start(app)
        defer { app.gestures.stop() }
        func mouseEvent(_ count:Int) {
            let event = NSEvent.mouseEvent(with:.leftMouseDown,location:CGPoint(x:45,y:55),modifierFlags:[],
                timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:app.panel.windowNumber,context:nil,
                eventNumber:count,clickCount:count,pressure:1)!
            nsApp.sendEvent(event)
        }
        mouseEvent(1)
        mouseEvent(2)
        precondition(app.prefs.width == 480 && app.panel.frame.width == 492)
        print("AppKit double-click monitor and player layout passed")
        app.hidePiPFrame()
        app.openPreferences()
        guard let view = app.preferencesWindow?.contentView else { preconditionFailure() }
        for (tab,name) in [(4,"shortcuts"),(5,"gestures")] {
            app.prefs.selectedTab = tab
            RunLoop.main.run(until:Date().addingTimeInterval(0.55))
            view.layoutSubtreeIfNeeded()
            print("Settings",name,view.bounds)
            if CommandLine.arguments.contains("--capture"), let bitmap = view.bitmapImageRepForCachingDisplay(in:view.bounds) {
                view.cacheDisplay(in:view.bounds,to:bitmap)
                try! bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/phase33-\(name).png"))
            }
        }
        app.prefs.selectedTab = 4
        RunLoop.main.run(until:Date().addingTimeInterval(0.3))
        guard let window = app.preferencesWindow else { preconditionFailure() }
        print("Testing key events addressed to settings. Window key status:",window.isKeyWindow)
        app.inputs.assign(nil,to:.visibility)
        app.inputs.start(app)
        defer { app.inputs.stop() }
        func sendKey(_ code:UInt16,flags:NSEvent.ModifierFlags = []) {
            let input = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,
                timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,
                characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:code)!
            nsApp.sendEvent(input)
        }
        app.inputs.record(.forward)
        sendKey(28)
        precondition(app.inputs.error != nil && app.inputs.recording == .forward)
        sendKey(28,flags:[.command,.control,.option,.shift])
        precondition(app.inputs.recording == nil && app.inputs.shortcuts[.forward] == testKey)
        app.inputs.record(.forward)
        sendKey(53)
        precondition(app.inputs.recording == nil && app.inputs.shortcuts[.forward] == testKey)
        app.inputs.record(.forward)
        sendKey(51)
        precondition(app.inputs.recording == nil && app.inputs.shortcuts[.forward] == nil)
        app.inputs.record(.play)
        app.prefs.selectedTab = 5
        RunLoop.main.run(until:Date().addingTimeInterval(0.3))
        precondition(app.inputs.recording == nil)
        print("AppKit shortcut editing, validation, Escape, Delete and tab cancellation passed")
        app.preferencesWindow?.orderOut(nil)
    }
}
