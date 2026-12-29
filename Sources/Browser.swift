import AppKit
import ScreenCaptureKit

@MainActor extension App {
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.last, let request = Handoff(url) else { return }
        receiveHandoff(request)
    }

    func receiveHandoff(_ request:Handoff) {
        if statusMenu.items.isEmpty { pending = request; return }
        guard maySwitchForHandoff(confirm: confirmPiPRestore) else { return }
        presentTube(request.link, request:request)
    }

    // Resetting playback also restores minimized or parked browser windows.
    // A modal prompt can run the event loop, so consent only covers this attachment.
    func maySwitchForHandoff(confirm: () -> Bool) -> Bool {
        guard dock.userHidden else { return true }
        guard let window = dock.attached, NSApp.modalWindow == nil else { return false }
        let element = dock.element
        guard confirm() else { return false }
        return dock.userHidden && dock.attached?.id == window.id &&
            dock.attached?.pid == window.pid && dock.element === element
    }

    private func confirmPiPRestore() -> Bool {
        let alert = NSAlert()
        alert.messageText = "숨겨 둔 브라우저 PiP를 다시 표시할까요?"
        alert.informativeText = "새 영상으로 전환하면 기존 PiP 창이 화면에 다시 나타납니다. 취소하면 기존 창이 숨겨진 상태로 유지됩니다."
        alert.addButton(withTitle:"취소")
        alert.addButton(withTitle:"PiP 표시 후 전환")
        NSApp.activate(ignoringOtherApps:true)
        return alert.runModal() == .alertSecondButtonReturn
    }

    @objc func setupBrowser() {
        let workspace = NSWorkspace.shared
        guard let url = URL(string:Handoff.scheme + "://play"),
              let owner = workspace.urlForApplication(toOpen:url),
              owner.resolvingSymlinksInPath().standardizedFileURL.path ==
                Bundle.main.bundleURL.resolvingSymlinksInPath().standardizedFileURL.path else {
            browserSetupError("이 앱이 연결 주소를 열도록 설정되지 않았습니다. 중복 설치된 앱을 확인한 뒤 다시 시도하세요.")
            return
        }
        guard let template = Bundle.main.url(forResource:"NotchPlay-Setup",withExtension:"html"),
              let html = try? String(contentsOf:template,encoding:.utf8),
              html.contains("__PUBLIC_KEY__"),
              let key = HandoffKey.lookup(create:true),
              let encoded = HandoffKey.publicKey(key) else {
            browserSetupError("연결용 키 또는 설정 파일을 준비하지 못했습니다. 키체인을 확인하고 다시 시도하세요.")
            return
        }
        do {
            let cache = try FileManager.default.url(for:.cachesDirectory,in:.userDomainMask,
                                                    appropriateFor:nil,create:true)
            let folder = cache.appendingPathComponent(Handoff.scheme,isDirectory:true)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,
                                                    attributes:[.posixPermissions:0o700])
            let page = folder.appendingPathComponent(template.lastPathComponent)
            try html.replacingOccurrences(of:"__PUBLIC_KEY__",with:encoded)
                .write(to:page,atomically:true,encoding:.utf8)
            if !workspace.open(page) {
                browserSetupError("HTML 파일을 열 기본 브라우저를 확인하세요.")
            }
        } catch {
            browserSetupError("이 Mac의 브라우저 연결 설정 파일을 저장할 수 없습니다.")
        }
    }

    private func browserSetupError(_ message:String) {
        alert("브라우저 연결을 설정하지 못했습니다",message)
    }

    @objc func connectPiP() {
        // Without preexisting access, ask the system for just one user-selected window.
        guard CGPreflightScreenCaptureAccess() else { pickWindow(); return }
        discoverPiP {
            let handlers = NSWorkspace.shared.urlsForApplications(toOpen:URL(string:"https://example.com")!)
            let browserIDs = Set(handlers.compactMap { Bundle(url:$0)?.bundleIdentifier?.lowercased() })
            let list = try? await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
            guard !Task.isCancelled else { return nil }
            let candidates = list?.windows.filter {
                let owner = $0.owningApplication?.bundleIdentifier.lowercased() ?? ""
                return BrowserWindows.accepts(owner,handlers:browserIDs) &&
                (owner == BrowserWindows.systemID || BrowserWindows.matches(title:$0.title ?? "",identifier:"",role:"")) &&
                $0.windowLayer > 0 &&
                $0.frame.width >= 100 && $0.frame.height >= 60
            } ?? []
            guard candidates.count == 1, let window = candidates.first else { return nil }
            return SCContentFilter(desktopIndependentWindow:window)
        }
    }
}
