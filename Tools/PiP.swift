import AppKit
import WebKit
import ScreenCaptureKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let panel = NSPanel(contentRect:NSRect(x:100,y:100,width:384,height:216),styleMask:[.borderless],backing:.buffered,defer:false)
let config = WKWebViewConfiguration()
config.mediaTypesRequiringUserActionForPlayback = []
let view = WKWebView(frame:.zero,configuration:config)
panel.contentView = view
panel.orderFrontRegardless()
let file = URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("Sunset.mp4")
view.loadFileURL(file,allowingReadAccessTo:file)
Task { @MainActor in
    do {
        try await Task.sleep(for:.seconds(2))
        _ = try await view.evaluateJavaScript("var v=document.querySelector('video');v.muted=true;v.play();v.webkitSetPresentationMode('picture-in-picture');void 0")
        try await Task.sleep(for:.seconds(2))
        print(try await view.evaluateJavaScript("v.webkitPresentationMode + ' ' + v.currentTime") ?? "")
        let content = try await SCShareableContent.currentProcess
        for w in content.windows { print(w.windowID,w.frame,w.windowID == panel.windowNumber) }
        _ = try await view.evaluateJavaScript("v.webkitSetPresentationMode('inline')")
    } catch { print(error) }
    app.terminate(nil)
}
app.run()
