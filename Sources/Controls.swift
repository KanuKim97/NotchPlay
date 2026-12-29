import AppKit
import ScreenCaptureKit

@MainActor extension App {
    func setupControls() {
        for button in barButtons {
            button.alphaValue = 0
            button.isBordered = false
            button.imagePosition = .imageOnly
            button.contentTintColor = .white
            button.target = self
            crown.contentView?.addSubview(button)
        }
        setupBar()
        action.action = #selector(toggle)
        audio.action = #selector(sound)
        mirror.selected = { [weak self] filter in self?.startMirror(filter) }
        mirror.failed = { [weak self] message in
            guard let self else { return }
            if mirroring { reset(); demo() }
            alert("창 미러링이 중단되었습니다",message)
        }
        refresh()
    }
    func refresh() {
        configureBar()
        updateStatus()
        compactItem.isHidden = dock.attached != nil
        if dock.attached != nil {
            controlItem.title = expanded ? "PiP 축소" : "PiP 확대"
            controlItem.isEnabled = dock.element != nil
            action.image = NSImage(systemSymbolName:dock.element == nil ? "pip.fill" : expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",accessibilityDescription:controlItem.title)
            action.isEnabled = controlItem.isEnabled
            action.toolTip = controlItem.title
            secondary.title = "브라우저 PiP 분리"
            audio.image = NSImage(systemSymbolName:"pip.exit",accessibilityDescription:secondary.title)
            audio.contentTintColor = .white
            audio.toolTip = secondary.title
            audio.isEnabled = true
            status.button?.toolTip = "NotchPlay · 브라우저 PiP"
            return
        }
        audio.isEnabled = true
        let running = mirroring ? !mirror.frozen : tube.map { [1,3].contains($0.state) } ?? (player.rate != 0)
        let label = mirroring ? (running ? "미리보기 정지" : "미리보기 재개") : (running ? "일시 정지" : "재생")
        action.image = NSImage(systemSymbolName: running ? "pause.fill" : "play.fill", accessibilityDescription:label)
        action.toolTip = label
        action.isEnabled = tube?.state != -9
        let icon = mirroring ? "stop.fill" : tube != nil ? "safari" : (player.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
        let title = mirroring ? "미러링 종료" : tube != nil ? "브라우저에서 열기" : "음소거 전환"
        audio.image = NSImage(systemSymbolName:icon,accessibilityDescription:title)
        audio.toolTip = title
        audio.contentTintColor = mirroring ? .systemRed : .white
        controlItem.title = label
        controlItem.isEnabled = action.isEnabled
        secondary.title = title
        status.button?.toolTip = "NotchPlay · " + (mirroring ? "미러링" : tube != nil ? "YouTube" : "로컬 영상")
    }
    @objc func sound() {
        if dock.attached != nil { releasePiP(); return }
        if mirroring { reset(); demo() }
        else if let tube {
            Task {
                let seconds = await tube.position()
                guard self.tube === tube else { return }
                tube.autoStart = false
                tube.play(false)
                NSWorkspace.shared.open(URL(string:"https://www.youtube.com/watch?v=\(tube.link.id)&t=\(seconds)s")!)
            }
        }
        else { player.isMuted.toggle() }
        refresh()
    }
    func reset(keepPicker: Bool = false) {
        cancelPendingSource(keepPicker:keepPicker)
        guidePlayer = nil
        gestures.reset()
        cancelTransition()
        bar.reset()
        if dock.attached != nil { releasePiP() }
        resize?.cancel()
        zoomed = false
        expanded = prefs.width > 240
        player.pause()
        loop = nil
        player.removeAllItems()
        surface.video.player = nil
        tube?.close()
        tube = nil
        surface.embedded?.removeFromSuperview()
        surface.embedded = nil
        surface.preview = nil
        if mirroring { mirror.stop(keepPicker:keepPicker) }
        mirroring = false
    }
    func reveal() {
        applyWindowStyle()
        place()
        panel.orderFrontRegardless()
        startBar()
        syncCrown()
        visibility.title = "플레이어 숨기기"
        refresh()
    }
    func alert(_ title:String, _ detail:String) {
        let box = NSAlert()
        box.messageText = title
        box.informativeText = detail
        NSApp.activate(ignoringOtherApps:true)
        box.runModal()
    }
    @objc func enterLink() {
        NSApp.activate(ignoringOtherApps:true)
        let box = NSAlert()
        box.messageText = "YouTube 링크 열기"
        let field = NSTextField(frame:NSRect(x:0,y:0,width:360,height:26))
        field.placeholderString = "https://youtu.be/…"
        box.accessoryView = field
        box.window.initialFirstResponder = field
        box.addButton(withTitle:"열기")
        box.addButton(withTitle:"취소")
        if box.runModal() == .alertFirstButtonReturn { openLink(field.stringValue) }
    }
    func openLink(_ text:String) {
        guard let link = YouTubeLink(text) else {
            alert("YouTube 주소를 확인해 주세요","동영상, Shorts 또는 라이브 링크를 입력하세요.")
            return
        }
        presentTube(link)
    }
    func presentTube(_ link:YouTubeLink, request:Handoff? = nil) {
        reset()
        let source = Tube(link, request:request)
        tube = source
        source.update = { [weak self] in self?.refresh() }
        if request != nil && CommandLine.arguments.contains("--verify-handoff") {
            Task { [weak source] in
                for _ in 0..<16 {
                    try? await Task.sleep(for:.seconds(1))
                    guard let source, self.tube === source else { return }
                    let time = await source.position()
                    let flags = try? await source.view.evaluateJavaScript("[p?.isMuted?.(), p?.getVolume?.(), p?.getPlaybackRate?.()].join(',')") as? String
                    let report = "state=\(source.state) time=\(time) muted,volume,rate=\(flags ?? "-")\n"
                    FileHandle.standardOutput.write(Data(report.utf8))
                }
            }
        }
        let container = NSView(frame:surface.video.frame)
        container.wantsLayer = true
        container.layer?.cornerRadius = surface.video.cornerRadius
        container.layer?.cornerCurve = surface.video.cornerCurve
        container.layer?.masksToBounds = true
        source.view.frame = container.bounds
        source.view.autoresizingMask = [.width,.height]
        container.addSubview(source.view)
        surface.addSubview(container)
        surface.embedded = container
        reveal()
    }
    @objc func pickWindow() {
        cancelPendingSource()
        mirror.pick()
    }
    func discoverPiP(using lookup: @escaping @MainActor () async -> SCContentFilter?) {
        cancelPendingSource()
        loading = Task {
            guard !Task.isCancelled else { return }
            let filter = await lookup()
            guard !Task.isCancelled else { return }
            loading = nil
            if let filter { startMirror(filter) }
            else { mirror.pick() }
        }
    }
    func startMirror(_ filter: SCContentFilter) {
        reset(keepPicker:true)
        mirroring = true
        surface.preview = mirror.layer
        mirror.layer.videoGravity = .resizeAspect
        mirror.layer.cornerRadius = surface.video.cornerRadius
        mirror.layer.cornerCurve = surface.video.cornerCurve
        mirror.layer.masksToBounds = true
        surface.layer?.addSublayer(mirror.layer)
        reveal()
        mirror.start(filter)
    }
}
