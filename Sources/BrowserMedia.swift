import AppKit

struct PlaybackTime: Equatable {
    let current: Double
    let duration: Double
    var fraction: Double { min(1,max(0,current / duration)) }
    init?(_ current:Double, _ duration:Double) {
        guard current.isFinite, duration.isFinite, current >= 0, duration > 0 else { return nil }
        self.current = current
        self.duration = duration
    }

    init?(label:String) {
        func seconds(_ field: Substring) -> Double? {
            let parts = field.trimmingCharacters(in:.whitespacesAndNewlines).split(separator:":",omittingEmptySubsequences:false)
            guard (2...3).contains(parts.count) else { return nil }
            var time = 0.0
            for (index,part) in parts.enumerated() {
                guard let number = Double(part), number >= 0, index == 0 || number < 60 else { return nil }
                time = time * 60 + number
            }
            return time
        }
        let parts = label.split(separator:"/")
        guard parts.count == 2, let current = seconds(parts[0]), let duration = seconds(parts[1]) else { return nil }
        self.init(current,duration)
    }
}

// Read the attached PiP window only. Never dispatch global media keys or
// search the source tab, which may be playing a different video.
@MainActor final class BrowserMedia {
    enum Command { case play, mute, back, forward }
    struct ControlState:Equatable {
        let commands:Set<Command>
        let playing:Bool?
        let muted:Bool?
    }
    var controlState:ControlState { ControlState(commands:Set(buttons.keys),playing:playing,muted:muted) }
    private var buttons: [Command:AXUIElement] = [:]
    private var timeContainer: AXUIElement?
    private var window: AXUIElement?
    private var enhancedApp: AXUIElement?
    private var nextDiscovery: TimeInterval = 0
    private(set) var playing: Bool?
    private(set) var muted: Bool?
    private(set) var time: PlaybackTime?

    private func read(_ item:AXUIElement,_ key:String) -> String {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(item,key as CFString,&value)
        return value as? String ?? ""
    }
    private func name(_ item:AXUIElement) -> String {
        let description = read(item,"AXDescription")
        let label = description.isEmpty ? read(item,"AXTitle") : description
        return label.lowercased().filter { $0.isLetter }
    }

    func connect(_ element:AXUIElement, pid:pid_t) {
        if let window, CFEqual(window,element) { return }
        disconnect()
        window = element
        let id = NSRunningApplication(processIdentifier:pid)?.bundleIdentifier ?? ""
        guard ["app.zen-browser.zen","org.mozilla.firefox","org.mozilla.firefoxdeveloperedition"].contains(id) else { return }
        // Gecko otherwise exposes only standard macOS window buttons.
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.25)
        let key = "AXEnhancedUserInterface" as CFString
        var prior: CFTypeRef?
        if AXUIElementCopyAttributeValue(app,key,&prior) == .success, prior as? Bool == false {
            enhancedApp = app
            AXUIElementSetAttributeValue(app,key,kCFBooleanTrue)
        }
    }

    // Gecko coalesces consecutive AX frame writes while enhanced UI is on.
    // Only release a request we made ourselves. Reconnect after settling.
    func prepareForResize() {
        guard let app = enhancedApp else { return }
        AXUIElementSetAttributeValue(app,"AXEnhancedUserInterface" as CFString,kCFBooleanFalse)
        enhancedApp = nil
        window = nil
    }

    func disconnect() {
        prepareForResize()
        window = nil
        buttons.removeAll()
        timeContainer = nil
        time = nil
        playing = nil
        muted = nil
        nextDiscovery = 0
    }

    static func command(_ name:String) -> Command? {
        switch name {
        case "재생","일시정지","play","pause","playpause","재생일시정지": .play
        case "음소거","음소거해제","mute","unmute": .mute
        case "뒤로","seekbackward","backward","rewind": .back
        case "앞으로","seekforward","forward","fastforward": .forward
        default: nil
        }
    }

    func update() {
        guard let window else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if now >= nextDiscovery {
            buttons.removeAll()
            timeContainer = nil
            var remaining = 56
            func visit(_ item:AXUIElement, parent:AXUIElement? = nil, depth:Int) {
                guard remaining > 0, depth < 10 else { return }
                remaining -= 1
                let role = read(item,"AXRole")
                if role == "AXButton" {
                    if let command = Self.command(name(item)) { buttons[command] = item }
                } else if role == "AXStaticText" {
                    if PlaybackTime(label:read(item,"AXValue")) != nil { timeContainer = parent }
                } else if ["AXWindow","AXGroup","AXToolbar","AXSplitGroup"].contains(role) {
                    var value: CFTypeRef?
                    AXUIElementCopyAttributeValue(item,"AXChildren" as CFString,&value)
                    for child in value as? [AXUIElement] ?? [] { visit(child,parent:item,depth:depth+1) }
                }
            }
            visit(window,depth:0)
            nextDiscovery = now + (buttons.isEmpty ? 3 : 15)
        }
        // Firefox replaces the text node each second. Keep its parent only.
        time = nil
        if let group = timeContainer {
            var children: CFTypeRef?
            AXUIElementCopyAttributeValue(group,"AXChildren" as CFString,&children)
            for child in children as? [AXUIElement] ?? [] where read(child,"AXRole") == "AXStaticText" {
                if let value = PlaybackTime(label:read(child,"AXValue")) { time = value; break }
            }
            if time == nil { nextDiscovery = 0 }
        }
        let label = buttons[.play].map(name)
        playing = switch label {
        case "일시정지","pause": true
        case "재생","play": false
        default: nil
        }
        muted = buttons[.mute].map { ["음소거해제","unmute"].contains(name($0)) }
        if label == "" { nextDiscovery = 0 }
    }

    func supports(_ command:Command) -> Bool { buttons[command] != nil }
    func press(_ command:Command) {
        guard window != nil, let button = buttons[command], Self.command(name(button)) == command else { nextDiscovery = 0; return }
        if AXUIElementPerformAction(button,kAXPressAction as CFString) != .success { nextDiscovery = 0 }
    }
}
