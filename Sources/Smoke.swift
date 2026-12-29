import AppKit
import ScreenCaptureKit
import AVFoundation
import WebKit

@MainActor extension App {
    func smoke() {
        Task {
            func log(_ value:String) { FileHandle.standardOutput.write(Data((value+"\n").utf8)) }
            func wait(_ n:Int) async { try? await Task.sleep(for:.seconds(n)) }
            func energy() -> Double {
                var usage = rusage_info_v6()
                let result = withUnsafeMutablePointer(to:&usage) {
                    $0.withMemoryRebound(to:rusage_info_t?.self,capacity:1) { proc_pid_rusage(getpid(),RUSAGE_INFO_V6,$0) }
                }
                return result == 0 ? Double(usage.ri_energy_nj)/1e6 : -1
            }
            await wait(2)
            let base = energy()
            await wait(3)
            log("local mJ \(energy()-base)")
            log("local \(surface.video.isReadyForDisplay) left \(action.frame) hidden \(action.isHidden)")
            action.performClick(nil)
            log("pause \(player.rate)")
            action.performClick(nil)
            if #available(macOS 14.4, *) {
                let window = NSWindow(contentRect:NSRect(x:100,y:100,width:384,height:216),styleMask:[.borderless],backing:.buffered,defer:false)
                let source = AVPlayer(url:Bundle.main.url(forResource:"Sunset",withExtension:"mp4")!)
                window.contentView?.wantsLayer = true
                window.contentView?.layer = AVPlayerLayer(player:source)
                window.orderFrontRegardless()
                source.play()
                await wait(1)
                if let content = try? await SCShareableContent.currentProcess, let w = content.windows.first(where: { $0.windowID == window.windowNumber }) {
                    startMirror(SCContentFilter(desktopIndependentWindow:w))
                    let before = energy()
                    await wait(3)
                    log("mirror mJ \(energy()-before)")
                    log("mirror frames \(mirror.frames) status \(mirror.layer.sampleBufferRenderer.status.rawValue)")
                    window.orderOut(nil)
                    await wait(2)
                    log("ordered out \(mirror.frames)")
                    reset()
                } else { log("no test window") }
                window.orderOut(nil)
                source.pause()
            }
            openLink("https://youtu.be/M7lc1UVf-VE")
            for _ in 0..<10 {
                await wait(1)
                if tube?.state == 5 || tube?.state == -9 { break }
            }
            log("web \(tube?.state ?? -100)")
            _ = try? await tube?.view.evaluateJavaScript("p?.mute?.();p?.playVideo?.()")
            await wait(10)
            log("play \(tube?.state ?? -100)")
            if let result = try? await tube?.view.evaluateJavaScript("document.body.innerText + ' time=' + p?.getCurrentTime?.()") { log(String(describing:result)) }
            showHide()
            await wait(1)
            log("hidden \(tube?.state ?? -100)")
            showHide()
            await wait(1)
            log("shown \(tube?.state ?? -100)")
            demo()
        }
    }
}
