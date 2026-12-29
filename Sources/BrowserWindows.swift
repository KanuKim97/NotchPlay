import AppKit

// Launch Services may not advertise a browser until it has handled a URL.
enum BrowserWindows {
    static let systemID = "com.apple.pipagent"
    private static let known:Set<String> = [
        "com.apple.safari", "com.apple.safaritechnologypreview",
        "com.google.chrome", "com.google.chrome.beta", "com.google.chrome.canary",
        "com.microsoft.edgemac", "com.microsoft.edgemac.beta", "com.microsoft.edgemac.dev",
        "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly",
        "app.zen-browser.zen", "com.brave.browser", "org.chromium.chromium"
    ]
    static func accepts(_ owner:String, handlers:Set<String>) -> Bool {
        let id = owner.lowercased()
        return id == systemID || known.contains(id) || handlers.contains(id)
    }

    private static func normalize(_ value:String) -> String {
        value.lowercased().filter { $0.isLetter || $0.isNumber }
    }
    private static let titles:Set<String> = [
        "pictureinpicture","화면속화면","화면속화면모드","pip모드","bildinbild",
        "imagenenimagen","ピクチャインピクチャ","画中画","子母畫面","imageenimage",
        "картинкавкартинке","화면내화면"
    ]
    private static let suffixes:Set<String> = [
        "googlechrome","microsoftedge","mozillafirefox","firefox","zenbrowser","zen","safari"
    ]
    static func matches(title:String,identifier:String,role:String) -> Bool {
        let id = normalize(identifier)
        if id.contains("pictureinpicture") || normalize(role).contains("pictureinpicture")
            || ["pipwindow","videopipwindow","pipoverlaywindow"].contains(id) { return true }
        if titles.contains(normalize(title)) { return true }
        // Only strip a named browser suffix. Never infer PiP from a video title.
        for separator in [" — "," – "," - "] {
            let parts = title.components(separatedBy:separator)
            if parts.count == 2 && titles.contains(normalize(parts[0])) && suffixes.contains(normalize(parts[1])) { return true }
        }
        return false
    }
}

@MainActor extension PiPDock {
    static func isPiP(title:String,identifier:String,role:String) -> Bool {
        BrowserWindows.matches(title:title,identifier:identifier,role:role)
    }

    func find(_ w:Window) -> AXUIElement? {
        let app = AXUIElementCreateApplication(w.pid)
        AXUIElementSetMessagingTimeout(app,0.22)
        func attribute(_ item:AXUIElement,_ key:String) -> CFTypeRef? {
            var value:CFTypeRef?
            AXUIElementCopyAttributeValue(item,key as CFString,&value)
            return value
        }
        func matches(_ item:AXUIElement) -> Bool {
            var p = CGPoint.zero, size = CGSize.zero
            guard let pos = attribute(item,kAXPositionAttribute), let dim = attribute(item,kAXSizeAttribute),
                  CFGetTypeID(pos) == AXValueGetTypeID(), CFGetTypeID(dim) == AXValueGetTypeID(),
                  AXValueGetValue(pos as! AXValue,.cgPoint,&p), AXValueGetValue(dim as! AXValue,.cgSize,&size),
                  Self.near(CGRect(origin:p,size:size),w.rect) else { return false }
            if w.system { return true }
            return Self.isPiP(title:attribute(item,kAXTitleAttribute) as? String ?? "",
                              identifier:attribute(item,kAXIdentifierAttribute) as? String ?? "",
                              role:attribute(item,kAXSubroleAttribute) as? String ?? "")
        }
        let windows = attribute(app,kAXWindowsAttribute) as? [AXUIElement] ?? []
        if let match = windows.first(where:matches) { return match }
        // Gecko and Chromium sometimes publish the floating window to AX hit
        // testing before it appears in AXWindows. Restrict the lookup to its PID.
        var hit:AXUIElement?
        guard w.visible, AXUIElementCopyElementAtPosition(app,Float(w.rect.midX),Float(w.rect.midY),&hit) == .success,
              let hit else { return nil }
        if attribute(hit,kAXRoleAttribute) as? String == kAXWindowRole, matches(hit) { return hit }
        guard let parent = attribute(hit,kAXWindowAttribute), CFGetTypeID(parent) == AXUIElementGetTypeID() else { return nil }
        let window = parent as! AXUIElement
        var owner:pid_t = 0
        guard AXUIElementGetPid(window,&owner) == .success, owner == w.pid else { return nil }
        return matches(window) ? window : nil
    }
}
