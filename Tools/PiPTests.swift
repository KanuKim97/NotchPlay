import AppKit

@main struct PiPTests {
    @MainActor static func main() {
        var request = PiPDock.SizeRequest(CGSize(width:480,height:270))
        let stale = CGSize(width:240,height:135)
        precondition(request.check(stale,now:0) == .retry)
        precondition(request.check(CGSize(width:244,height:138),now:0.1) == .wait)
        precondition(request.check(CGSize(width:480,height:269),now:0.15) == .settle)
        var clamped = PiPDock.SizeRequest(CGSize(width:640,height:360))
        for t in 0..<3 { precondition(clamped.check(stale,now:Double(t)) == .retry) }
        precondition(clamped.check(stale,now:3) == .settle)
        print("Delayed PiP size, rounding and bounded retries passed")
        let inputSuite = "NotchPlay.InputTest." + UUID().uuidString
        let isolated = UserDefaults(suiteName:inputSuite)!
        defer { isolated.removePersistentDomain(forName:inputSuite) }
        let inputs = InputSettings(defaults:isolated)
        precondition(inputs.shortcuts[.visibility]?.label == "⌃⌥⌘P")
        let key = Shortcut(code:124,flags:[.control,.option])
        inputs.assign(key,to:.forward)
        inputs.assign(key,to:.back)
        precondition(inputs.error != nil && inputs.shortcuts[.back] == nil)
        inputs.assign(Shortcut(code:4,flags:[.shift]),to:.forward)
        precondition(inputs.error != nil && inputs.shortcuts[.forward] == key)
        inputs.gestures.modifier = .shift
        inputs.gestures.doubleClick = .music
        inputs.gestures.pinch = .none
        inputs.gestures.scroll = .seek
        let reloaded = InputSettings(defaults:isolated)
        precondition(reloaded.shortcuts[.forward] == key && reloaded.gestures == inputs.gestures)
        reloaded.restoreShortcuts()
        precondition(InputSettings(defaults:isolated).shortcuts == InputSettings.initial)
        reloaded.assign(nil,to:.visibility)
        precondition(InputSettings(defaults:isolated).shortcuts.isEmpty)
        var steps = GestureSteps()
        precondition(steps.step(delta:0.08,threshold:0.14,timestamp:1) == nil)
        precondition(steps.step(delta:0.07,threshold:0.14,timestamp:1.05) == 1)
        precondition(steps.step(delta:0.16,threshold:0.14,timestamp:1.08) == nil)
        precondition(steps.step(delta:-0.18,threshold:0.14,timestamp:1.22) == -1)
        precondition(steps.step(delta:0.1,threshold:0.14,timestamp:2) == nil)
        precondition(steps.step(delta:0.1,threshold:0.14,timestamp:3) == nil)
        print("Shortcut validation, input persistence, reset and gesture thresholds passed")
        for name in ["화면 속 화면","Picture-in-Picture","Picture in Picture","Picture in picture","Bild-in-Bild","画中画"] {
            precondition(PiPDock.isPiP(title:name,identifier:"",role:""))
        }
        for name in ["","YouTube","Picture in Picture – YouTube","새 탭","Meet","화면 속 화면 설정"] {
            precondition(!PiPDock.isPiP(title:name,identifier:"",role:"AXStandardWindow"))
        }
        precondition(PiPDock.isPiP(title:"",identifier:"PictureInPictureWindow",role:""))
        let fixtures = [
            ("com.google.Chrome","Picture-in-Picture - Google Chrome","",""),
            ("com.microsoft.edgemac","화면 속 화면 – Microsoft Edge","",""),
            ("org.mozilla.firefox","Picture-in-Picture — Mozilla Firefox","",""),
            ("org.mozilla.firefoxdeveloperedition","","PictureInPictureWindow",""),
            ("app.zen-browser.zen","화면 속 화면","",""),
            ("org.chromium.Chromium","","","AXPictureInPicture"),
            ("com.apple.Safari","화면 속 화면 모드","","")
        ]
        for (id,title,identifier,role) in fixtures {
            precondition(BrowserWindows.accepts(id,handlers:[]))
            precondition(BrowserWindows.matches(title:title,identifier:identifier,role:role))
            precondition(!BrowserWindows.matches(title:"Watch YouTube - Google Chrome",identifier:"",role:"AXStandardWindow"))
        }
        precondition(!BrowserWindows.accepts("local.unrelated.App",handlers:[]))
        precondition(BrowserWindows.accepts("local.Browser",handlers:["local.browser"]))
        precondition(BrowserWindows.accepts("com.apple.PIPAgent",handlers:[]))
        print("Mock browser identity and window metadata passed for Chrome, Edge, Firefox, Zen and Safari")
        let zen = PiPDock.Window(id:1,rect:CGRect(x:0,y:0,width:240,height:120),pid:1,layer:3,system:false)
        let safari = PiPDock.Window(id:2,rect:CGRect(x:0,y:0,width:377,height:193),pid:2,layer:19,system:true)
        precondition(zen.videoSize == zen.rect.size)
        precondition(safari.videoSize == CGSize(width:329,height:185))
        precondition(PiPDock.near(zen.rect,zen.rect.offsetBy(dx:1,dy:1)))
        precondition(!PiPDock.near(zen.rect,zen.rect.offsetBy(dx:50,dy:20)))
        let display = CGRect(x:0,y:0,width:2560,height:1440)
        let clipped = CGRect(x:2520,y:1408,width:240,height:135)
        precondition(PiPDock.cornerFrame(window:clipped,displays:[display],primaryTop:1440) == CGRect(x:2520,y:0,width:40,height:32))
        precondition(PiPDock.cornerFrame(window:clipped,displays:[display,display.offsetBy(dx:2560,dy:0)],primaryTop:1440) == nil)
        precondition(PiPDock.cornerFrame(window:zen.rect,displays:[display],primaryTop:1440) == nil)
        let dock = PiPDock()
        let idle = dock.pollInterval(visible:false,avoidNotes:true)
        precondition(idle > 500)
        dock.attached = zen
        let steady = dock.pollInterval(visible:true,avoidNotes:true)
        dock.moving = true
        precondition(dock.pollInterval(visible:true,avoidNotes:true) < steady)
        dock.sleeping = true
        precondition(dock.pollInterval(visible:true,avoidNotes:true) > idle)
        dock.sleeping = false
        dock.detach(restore:false)
        precondition(dock.pollInterval(visible:false,avoidNotes:true) == idle)
        print("Idle, moving, sleep and detached scan intervals passed")
        dock.original = CGRect(x:0,y:0,width:480,height:270)
        precondition(dock.targetVideoSize(for:zen,width:640) == CGSize(width:640,height:360))
        dock.original = safari.rect
        precondition(dock.targetVideoSize(for:safari,width:480) == CGSize(width:480,height:270))
        let small = CGSize(width:240,height:135)
        let large = CGSize(width:640,height:360)
        let curve = PlayerTransition(start:small,end:large)
        let reverse = PlayerTransition(start:large,end:small)
        precondition(curve.size(at:-0.1) == small && curve.size(at:1.1) == large)
        let placement = DockPlacement(display:1,center:756,notchWidth:180,top:982,stripHeight:32,primaryTop:982)
        precondition(PlaybackTime(label:"00:10 / 01:40")?.fraction == 0.1)
        precondition(PlaybackTime(label:"1:02:03 / 2:04:06")?.fraction == 0.5)
        precondition(PlaybackTime(label:"LIVE") == nil)
        precondition(PlaybackTime(label:"0:00 / 0:00") == nil)
        precondition(PlaybackTime(label:"1:70 / 2:00") == nil)
        precondition(BrowserMedia.command("일시정지") == .play)
        precondition(BrowserMedia.command("재생속도") == nil)
        precondition(BrowserMedia.command("닫기") == nil)
        precondition(BrowserMedia.command("unmute") == .mute)
        var notes = GlideNote()
        notes.frames = [CGRect(x:632,y:0,width:249,height:62)]
        precondition(notes.avoidingOverlap(placement).top == placement.top)
        notes.frames += [CGRect(x:520,y:0,width:472,height:320)]
        let below = notes.avoidingOverlap(placement)
        precondition(below.top == 656 && below.browserOrigin(zen).y == 364)
        let canvas = CGRect(x:396,y:0,width:720,height:742)
        let viewport = CGRect(x:528,y:52,width:464,height:268)
        notes.frames = [GlideNote.noteFrame(outer:canvas,editor:viewport)]
        let actual = notes.avoidingOverlap(placement)
        precondition(placement.primaryTop-actual.top-viewport.maxY == 6)
        precondition(actual.fitting(large) == large)
        precondition(GlideNote.noteFrame(outer:canvas,editor:nil).height == 320)
        precondition(GlideNote.noteFrame(outer:canvas,editor:viewport.insetBy(dx:0,dy:-30)).height == 350)
        notes.frames = [canvas]
        let tall = notes.avoidingOverlap(placement)
        let fitted = tall.fitting(CGSize(width:480,height:270))
        precondition(fitted == CGSize(width:327,height:184))
        precondition(tall.panelFrame(video:fitted).minY == 6)
        precondition(placement.fitting(large) == large)
        notes.frames = [CGRect(x:520,y:500,width:472,height:320)]
        precondition(notes.avoidingOverlap(placement).top == placement.top)
        print("Playback timing, media button matching and note avoidance passed")
        let slide = PlayerTransition(start:large,end:large,startTop:placement.panelTop,endTop:actual.panelTop)
        precondition(slide.panelTop(at:0) == 950 && slide.panelTop(at:1) == 624)
        precondition(slide.panelTop(at:0.5) == 787)
        let reversal = PlayerTransition(start:large,end:large,startTop:slide.panelTop(at:0.35),endTop:placement.panelTop)
        precondition(reversal.panelTop(at:0) == slide.panelTop(at:0.35) && reversal.panelTop(at:1) == 950)
        let shrink = PlayerTransition(start:large,end:fitted,startTop:placement.panelTop,endTop:tall.panelTop)
        for step in 0...60 {
            let t = CGFloat(step)/60
            precondition(shrink.panelTop(at:t) - shrink.size(at:t).height >= 18)
        }
        var last = small
        for step in 0...60 {
            let t = CGFloat(step)/60
            let video = curve.size(at:t)
            precondition(video.width >= last.width && video.height >= last.height)
            precondition(video == reverse.size(at:1-t))
            let frame = placement.panelFrame(video:video)
            precondition(frame.maxY == 950 && abs(frame.midX-756) <= 0.5)
            let origin = placement.browserOrigin(video:video,padding:safari.padding)
            precondition(origin.y == 34 && origin.x + 24 == frame.minX + 6)
            for padding in [safari.padding,zen.padding] {
                let browser = CGRect(origin:placement.browserOrigin(video:video,padding:padding),
                    size:CGSize(width:video.width+padding.width,height:video.height+padding.height))
                if padding == .zero {
                    precondition(browser.minY == 38 && abs(browser.midX-placement.center) <= 0.5)
                    precondition(browser.width + 12 == frame.width && browser.height + 12 == frame.height)
                }
                precondition(placement.observedPanelFrame(browser:browser,padding:padding) == frame)
                let actual = browser.offsetBy(dx:3,dy:-8)
                precondition(placement.observedPanelFrame(browser:actual,padding:padding) == frame.offsetBy(dx:3,dy:8))
            }
            last = video
        }
        let suite = "NotchPlay.tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let settings = Preferences(defaults:defaults)
        precondition(settings.width == 480 && settings.animate)
        settings.width = 640
        settings.animate = false
        settings.hover = true
        let restored = Preferences(defaults:defaults)
        precondition(restored.width == 640 && !restored.animate && restored.hover)
        defaults.set(-1,forKey:"videoWidth")
        precondition(Preferences(defaults:defaults).width == 480)
        print("Width interpolation, notch alignment, aspect ratio and preference persistence passed")
        dock.watch = Task { }
        for window in [zen,zen,safari,safari] {
            dock.attached = window
            dock.original = window.rect
            dock.detach(restore:false)
            precondition(dock.attached == nil && dock.original == nil && dock.enabled)
        }
        print("PiP identification, geometry and repeated detach checks passed")
    }
}
