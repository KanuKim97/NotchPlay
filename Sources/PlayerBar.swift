import AppKit
import AVFoundation

final class Timeline: NSView {
    var playback: PlaybackTime? {
        didSet { if oldValue != playback { needsDisplay = true } }
    }
    override func hitTest(_ point:NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect:NSRect) {
        guard let playback else { return }
        let path = NSBezierPath(roundedRect:bounds,xRadius:1.5,yRadius:1.5)
        NSColor.white.withAlphaComponent(0.23).setFill()
        path.fill()
        path.addClip()
        NSColor.systemTeal.setFill()
        NSRect(x:0,y:0,width:bounds.width*playback.fraction,height:bounds.height).fill()
    }
}

@MainActor final class PlayerBar {
    let media = BrowserMedia()
    let timeline = Timeline()
    let play = NSButton(), mute = NSButton(), back = NSButton(), forward = NSButton(), mini = NSButton()
    var visible = false
    var music = false
    var nextSample:TimeInterval = 0
    var task:Task<Void,Never>?
    var buttons:[NSButton] { [play,mute,back,forward,mini] }
    func stop() { task?.cancel(); task = nil }
    func reset() {
        media.disconnect()
        nextSample = 0
        timeline.playback = nil
        music = false
    }
}

@MainActor extension App {
    var barButtons: [NSButton] { [action,audio] + bar.buttons }
    func setupBar() {
        bar.timeline.wantsLayer = true
        bar.timeline.layer?.zPosition = 1
        surface.addSubview(bar.timeline)
        bar.play.action = #selector(mediaPlay)
        bar.mute.action = #selector(mediaMute)
        bar.back.action = #selector(mediaSkip(_:))
        bar.forward.action = #selector(mediaSkip(_:))
        bar.mini.action = #selector(toggleMusic)
    }

    func startBar() {
        guard bar.task == nil, panel.isVisible, !dock.sleeping else { return }
        bar.task = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                guard panel.isVisible, !dock.sleeping else { bar.task = nil; return }
                updateBar()
                let interval = dock.attached != nil || !dock.notes.frames.isEmpty ? 125 : 250
                do { try await Task.sleep(for:.milliseconds(interval),tolerance:.milliseconds(12)) }
                catch { return }
            }
        }
    }

    func updateBar() {
        updateGesturePanel()
        let mouse = NSEvent.mouseLocation
        let now = ProcessInfo.processInfo.systemUptime
        let over = panel.frame.contains(mouse) || (crown.isVisible && crown.frame.contains(mouse))
        if !over { gestures.manualSize = false }
        if dock.attached != nil && dock.element != nil && !dock.moving && prefs.hover && !bar.music {
            setZoom(over)
        }
        let show = prefs.buttons && (!prefs.hoverControls || over || bar.music)
        // Allow the pointer to reach GlideNote through the unused camera area.
        let passCenter = prefs.avoidNotes && !dock.notes.frames.isEmpty && abs(mouse.x-crown.frame.midX) < 80
        crown.ignoresMouseEvents = (!show && !inputs.gestures.enabled) || passCenter
        if bar.visible != show {
            bar.visible = show
            NSAnimationContext.runAnimationGroup { context in
                context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.16
                for button in barButtons { button.animator().alphaValue = show ? 1 : 0 }
            }
        }
        if dock.attached == nil && prefs.avoidNotes {
            if !dock.enabled && now >= bar.nextSample {
                let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
                dock.notes.update(list)
            }
            let targetTop = playerAnimation?.placement.panelTop ?? panel.frame.maxY
            if let placement = currentPlacement(), abs(targetTop-placement.panelTop) > 1 { place(animated:true) }
        }
        guard now >= bar.nextSample, playerAnimation == nil, !dock.moving else { return }
        bar.nextSample = now + 0.45
        if let w = dock.attached, let element = dock.element, prefs.buttons || prefs.progress || inputs.needsMediaControls || quickPanel.isShown {
            bar.media.connect(element,pid:w.pid)
            let old = bar.media.controlState
            bar.media.update()
            bar.timeline.playback = bar.media.time
            if old != bar.media.controlState { configureBar() }
        } else if let tube {
            bar.timeline.playback = tube.time
        } else if prefs.progress || quickPanel.isShown, let item = player.currentItem {
            bar.timeline.playback = PlaybackTime(player.currentTime().seconds,item.duration.seconds)
        } else {
            bar.media.disconnect()
            bar.timeline.playback = nil
        }
        bar.timeline.isHidden = !prefs.progress || bar.timeline.playback == nil
    }

    func configureBar() {
        let native = dock.attached != nil
        func symbol(_ button:NSButton,_ name:String,_ title:String) {
            guard button.toolTip != title else { return }
            button.toolTip = title
            button.image = NSImage(systemSymbolName:name,accessibilityDescription:title)
            button.setAccessibilityLabel(title)
        }
        let playing = bar.media.playing
        symbol(bar.play,playing == true ? "pause.fill" : playing == false ? "play.fill" : "playpause.fill",
               playing == true ? "일시 정지" : playing == false ? "재생" : "재생 또는 일시 정지")
        symbol(bar.mute,bar.media.muted == true ? "speaker.slash.fill" : "speaker.wave.2.fill",
               bar.media.muted == true ? "음소거 해제" : "음소거")
        symbol(bar.back,native ? "gobackward" : "gobackward.5",native ? "뒤로" : "5초 뒤로")
        symbol(bar.forward,native ? "goforward" : "goforward.5",native ? "앞으로" : "5초 앞으로")
        symbol(bar.mini,bar.music ? "rectangle.expand.vertical" : "music.note",
               bar.music ? "영상 크기 복원" : "음악 모드")
        musicItem.state = bar.music ? .on : .off
        musicItem.isEnabled = panel.isVisible && !mirroring && (!native || dock.element != nil)
        if let placement = currentPlacement() { layoutBar(width:panel.frame.width,placement:placement) }
    }

    func layoutBar(width:CGFloat,placement:DockPlacement) {
        let gap = placement.notchWidth
        let center = Crown.radius + width/2
        let count = max(0,Int((width-gap-4)/56))
        let native = dock.attached != nil
        var left:[NSButton] = [action]
        var right:[NSButton] = [audio]
        if !mirroring {
            let hasPlay = native && bar.media.supports(.play)
            let canSkip = !native || (bar.media.supports(.back) && bar.media.supports(.forward))
            let primary = hasPlay ? bar.play : action
            left = count >= 3 && canSkip ? [bar.back,primary,bar.forward] : [primary]
            if native && hasPlay && count > left.count && !bar.music { left.insert(action,at:0) }
            if !native || dock.element != nil {
                right = [bar.mini]
                if native && bar.media.supports(.mute) && count >= 3 { right.append(bar.mute) }
                if count >= 2 { right.append(audio) }
                else if !bar.music { right = [audio] }
            }
        }
        let shown = prefs.buttons && count > 0 ? left + right : []
        for button in barButtons { button.isHidden = !shown.contains(button) }
        for (buttons,sign) in [(left,CGFloat(-1)),(right,CGFloat(1))] {
            let midpoint = center + sign * (gap+width)/4
            for (index,button) in buttons.enumerated() {
                let x = midpoint + (CGFloat(index)-CGFloat(buttons.count-1)/2)*28
                button.frame = NSRect(x:(x-13).rounded(),y:(placement.stripHeight-26)/2,width:26,height:26)
            }
        }
        bar.timeline.frame = CGRect(x:22,y:1.5,width:max(0,width-44),height:3)
        bar.timeline.isHidden = !prefs.progress || bar.timeline.playback == nil
    }

    @objc func mediaPlay() { bar.media.press(.play); bar.nextSample = 0 }
    @objc func mediaMute() { bar.media.press(.mute); bar.nextSample = 0 }
    @objc func mediaSkip(_ sender:NSButton) {
        let forward = sender === bar.forward
        if dock.attached != nil { bar.media.press(forward ? .forward : .back) }
        else if let tube { tube.skip(forward ? 5 : -5) }
        else if let item = player.currentItem, item.duration.seconds.isFinite {
            let target = min(item.duration.seconds,max(0,player.currentTime().seconds + (forward ? 5 : -5)))
            player.seek(to:CMTime(seconds:target,preferredTimescale:600))
        }
        bar.nextSample = 0
    }

    @objc func toggleMusic() {
        guard panel.isVisible, !mirroring, dock.attached == nil || dock.element != nil else { return }
        resize?.cancel()
        zoomed = false
        bar.music.toggle()
        if dock.attached != nil { resizePiP() } else { place(animated:true) }
        refresh()
    }
}
