import AppKit

struct GlideNote {
    var frames: [CGRect] = []
    private var lastEditors: [(outer:CGRect,editor:CGRect?)] = []
    private var nextLookup: TimeInterval = 0

    @MainActor mutating func update(_ list:[[String:Any]]) {
        frames.removeAll(keepingCapacity:true)
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier:"com.moeka0819.notchu").first?.processIdentifier else {
            lastEditors.removeAll()
            return
        }
        var candidates: [CGRect] = []
        for row in list where row["kCGWindowOwnerPID"] as? pid_t == pid && row["kCGWindowIsOnscreen"] as? Bool == true {
            guard let b = row["kCGWindowBounds"] as? [String:CGFloat],
                  let x=b["X"], let y=b["Y"], let width=b["Width"], let height=b["Height"] else { continue }
            let frame = CGRect(x:x,y:y,width:width,height:height)
            if height >= 90, width >= 200, row["kCGWindowLayer"] as? Int == NSWindow.Level.statusBar.rawValue {
                candidates.append(frame)
            } else if height < 90 { frames.append(frame) }
        }
        guard !candidates.isEmpty else {
            lastEditors.removeAll()
            nextLookup = 0
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if now >= nextLookup || lastEditors.map(\.outer) != candidates {
            var measured: [(outer:CGRect,editor:CGRect?)] = candidates.map { ($0,nil) }
            if AXIsProcessTrusted() {
                let app = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(app,0.08)
                for window in Self.elements(app,kAXWindowsAttribute) {
                    guard let outer = Self.rect(window), let index = candidates.firstIndex(where:{PiPDock.near(outer,$0)}),
                          let editor = Self.editor(in:window,outer:candidates[index]) else { continue }
                    measured[index].editor = editor
                }
            }
            lastEditors = measured
            nextLookup = now + 0.4
        }
        for entry in lastEditors {
            frames.append(Self.noteFrame(outer:entry.outer,editor:entry.editor))
        }
    }

    // Only inspect roles and geometry. The note text and its value are private.
    private static func attribute(_ item:AXUIElement,_ key:String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(item,key as CFString,&result) == .success else { return nil }
        return result
    }

    private static func elements(_ item:AXUIElement,_ key:String) -> [AXUIElement] {
        attribute(item,key) as? [AXUIElement] ?? []
    }

    private static func rect(_ item:AXUIElement) -> CGRect? {
        var origin = CGPoint.zero, size = CGSize.zero
        guard let pos = attribute(item,kAXPositionAttribute), let dim = attribute(item,kAXSizeAttribute),
              CFGetTypeID(pos) == AXValueGetTypeID(), CFGetTypeID(dim) == AXValueGetTypeID(),
              AXValueGetValue(pos as! AXValue,.cgPoint,&origin),
              AXValueGetValue(dim as! AXValue,.cgSize,&size) else { return nil }
        return CGRect(origin:origin,size:size)
    }

    private static func editor(in window:AXUIElement,outer:CGRect) -> CGRect? {
        var level = elements(window,kAXChildrenAttribute)
        for _ in 0..<3 {
            var groups: [AXUIElement] = []
            for item in level.prefix(24) {
                switch attribute(item,kAXRoleAttribute) as? String {
                case kAXScrollAreaRole:
                    if let r = rect(item), r.width >= 160, r.height >= 38,
                       r.midX > outer.minX, r.midX < outer.maxX, outer.contains(r),
                       abs(r.midX-outer.midX) < 50 { return r }
                case kAXGroupRole: groups += elements(item,kAXChildrenAttribute)
                default: break
                }
            }
            level = groups
        }
        return nil
    }

    // The transparent resize canvas stays 720×742 even for a 472×320 note.
    // The scroll viewport ends exactly at the bottom of the painted panel.
    static func noteFrame(outer:CGRect,editor:CGRect?) -> CGRect {
        var result = outer
        if let editor, outer.contains(editor), editor.maxY-outer.minY >= 90 {
            result.size.height = (editor.maxY-outer.minY).rounded(.up)
        } else if outer.width == 720 && outer.height == 742 {
            // The editor can be absent for a poll during the opening animation.
            result.size.height = 320
        }
        return result
    }

    func topWindow(on placement:DockPlacement) -> CGRect? {
        frames.filter { abs($0.minY - (placement.primaryTop-placement.top)) <= 6 &&
            abs($0.midX-placement.center) < 45 }.max { $0.height < $1.height }
    }

    func avoidingOverlap(_ placement:DockPlacement) -> DockPlacement {
        guard let frame = topWindow(on:placement), frame.height >= 90, frame.width >= 200 else { return placement }
        let top = placement.primaryTop-frame.maxY-6
        // Reserve the control strip, both black insets and a bottom margin.
        let available = floor(top-placement.visibleBottom-32-12-6)
        return DockPlacement(display:placement.display,center:placement.center,notchWidth:placement.notchWidth,
                             top:top,stripHeight:32,primaryTop:placement.primaryTop,
                             visibleBottom:placement.visibleBottom,videoHeightLimit:max(1,available))
    }
}

@MainActor extension App {
    func currentPlacement() -> DockPlacement? {
        guard let base = DockPlacement.current(display:dock.display ?? prefs.preferredDisplay,browser:dock.attached != nil) else { return nil }
        return prefs.avoidNotes ? dock.notes.avoidingOverlap(base) : base
    }
}
