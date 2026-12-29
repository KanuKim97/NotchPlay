import AppKit

// One eased fraction drives size, vertical position and the top corner curves.
struct PlayerTransition {
    let start: CGSize
    let end: CGSize
    var startTop: CGFloat = 0
    var endTop: CGFloat = 0

    var duration: TimeInterval {
        let travel = abs(endTop-startTop)
        if travel > 0 { return min(0.40, 0.20 + travel * 0.00045) }
        return abs(end.width-start.width) > 240 ? 0.36 : 0.28
    }

    func fraction(_ progress: CGFloat) -> CGFloat {
        let t = min(1,max(0,progress))
        return t*t*(3 - 2*t)
    }

    func size(at progress: CGFloat) -> CGSize {
        let eased = fraction(progress)
        return CGSize(width:(start.width + (end.width-start.width)*eased).rounded(),
                      height:(start.height + (end.height-start.height)*eased).rounded())
    }

    func panelTop(at progress: CGFloat) -> CGFloat {
        (startTop + (endTop-startTop)*fraction(progress)).rounded()
    }
}

@MainActor struct PlayerAnimation {
    let link: CADisplayLink
    let curve: PlayerTransition
    let placement: DockPlacement
    let startRounding: CGFloat
    let began: CFTimeInterval
    var lastRequest:CGRect?
    var zenApp: AXUIElement?
}

@MainActor extension App {
    func cancelTransition() {
        playerAnimation?.link.invalidate()
        playerAnimation = nil
    }

    func transition(to end: CGSize, placement: DockPlacement, animated: Bool) {
        cancelTransition()
        let curve = PlayerTransition(start:panel.frame.insetBy(dx:6,dy:6).size,end:end,
                                     startTop:panel.frame.maxY,endTop:placement.panelTop)
        guard animated, prefs.animate, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              panel.isVisible, curve.start != end || curve.startTop != curve.endTop else {
            renderPlayer(size:end,placement:placement,forceResize:true)
            return
        }
        let link = panel.displayLink(target:self,selector:#selector(advancePlayer(_:)))
        if dock.attached != nil {
            link.preferredFrameRateRange = CAFrameRateRange(minimum:30,maximum:60,preferred:60)
        }
        playerAnimation = PlayerAnimation(link:link,curve:curve,placement:placement,
                                          startRounding:(crown.contentView as? Crown)?.rounding ?? 0,
                                          began:CACurrentMediaTime())
        if let w = dock.attached {
            playerAnimation?.zenApp = dock.zenApplication(for:w)
        }
        link.add(to:.main,forMode:.common)
        // A display can stop delivering frames during sleep or screen changes.
        // Only finish the same transition, never a newer gesture's animation.
        Task { [weak self, weak link] in
            try? await Task.sleep(for:.seconds(curve.duration + 0.1))
            guard let self, let link, self.playerAnimation?.link === link else { return }
            self.cancelTransition()
            self.renderPlayer(size:end,placement:placement,forceResize:true)
        }
    }

    @objc private func advancePlayer(_ link:CADisplayLink) {
        guard let animation = playerAnimation, animation.link === link else { link.invalidate(); return }
        let curve = animation.curve
        let progress = (link.targetTimestamp-animation.began)/curve.duration
        var placement = animation.placement
        placement.top = curve.panelTop(at:progress) + placement.stripHeight
        let endRounding: CGFloat = placement.videoHeightLimit == nil ? 0 : 1
        let rounding = animation.startRounding + (endRounding-animation.startRounding)*curve.fraction(progress)
        renderPlayer(size:curve.size(at:progress),placement:placement,rounding:rounding)
        if progress >= 1 { cancelTransition() }
        // The normal PiP poll reconciles any final browser rounding.
    }

    private func renderPlayer(size:CGSize, placement:DockPlacement, rounding:CGFloat? = nil, forceResize:Bool = false) {
        let previous = panel.frame.insetBy(dx:6,dy:6).size
        var frame = placement.panelFrame(video:size)
        if let w = dock.attached {
            let origin = placement.browserOrigin(video:size,padding:w.padding)
            let requested = CGRect(origin:origin,size:CGSize(width:size.width+w.padding.width,height:size.height+w.padding.height))
            let last = playerAnimation?.lastRequest
            // WindowServer can still report the previous frame after a Zen
            // write. Use the same animation sample for both surfaces.
            let synchronized = !forceResize && playerAnimation?.zenApp != nil
            if forceResize || last != requested {
                let changesSize = forceResize || (last?.size ?? w.rect.size) != requested.size
                // Zen constrains growth to the available space below the window.
                let moveFirst = changesSize && origin.y < (last ?? w.rect).minY && size.height > previous.height
                let zen = playerAnimation.map { $0.zenApp } ?? dock.zenApplication(for:w)
                dock.withImmediateFrameWrites(zen) {
                    if moveFirst { dock.move(origin) }
                    if changesSize { dock.resize(requested.size) }
                    if !moveFirst || forceResize { dock.move(origin) }
                    if synchronized {
                        drawPanel(frame,placement:placement,rounding:rounding,forceResize:false)
                    }
                }
                playerAnimation?.lastRequest = requested
            }
            if synchronized { return }
            // AX writes may be coalesced or clamped by the browser. During
            // animation follow the actual window, including its accepted size.
            if !forceResize, let bounds = w.onScreenBounds(),
               let observed = placement.observedPanelFrame(browser:bounds,padding:w.padding) {
                frame = observed
            }
        }

        drawPanel(frame,placement:placement,rounding:rounding,forceResize:forceResize)
    }

    private func drawPanel(_ frame:CGRect,placement:DockPlacement,rounding:CGFloat?,forceResize:Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if !forceResize, panel.frame.size == frame.size, crown.frame.height == placement.stripHeight {
            if panel.frame.origin != frame.origin {
                panel.setFrameOrigin(frame.origin)
                crown.setFrameOrigin(CGPoint(x:frame.minX-Crown.radius,y:frame.maxY))
            }
            if let rounding { (crown.contentView as? Crown)?.rounding = rounding }
            return
        }
        layoutPlayer(video:frame.insetBy(dx:6,dy:6).size,placement:placement,rounding:rounding,observedFrame:frame)
    }
}

extension PiPDock {
    func zenApplication(for window:Window) -> AXUIElement? {
        guard NSRunningApplication(processIdentifier:window.pid)?.bundleIdentifier == "app.zen-browser.zen",
              !NSWorkspace.shared.isVoiceOverEnabled else { return nil }
        let app = AXUIElementCreateApplication(window.pid)
        AXUIElementSetMessagingTimeout(app,0.1)
        return app
    }

    // With enhanced UI active, Zen animates the size and position writes
    // independently. Scope suppression to one synchronous frame, never a
    // whole gesture, and restore the incoming state before yielding.
    func withImmediateFrameWrites(_ app:AXUIElement?, _ write:()->Void) {
        let key = "AXEnhancedUserInterface" as CFString
        var value:CFTypeRef?
        guard let app, AXUIElementCopyAttributeValue(app,key,&value) == .success,
              value as? Bool == true,
              AXUIElementSetAttributeValue(app,key,kCFBooleanFalse) == .success else {
            write()
            return
        }
        defer {
            if AXUIElementSetAttributeValue(app,key,kCFBooleanTrue) != .success {
                AXUIElementSetMessagingTimeout(app,0.25)
                AXUIElementSetAttributeValue(app,key,kCFBooleanTrue)
            }
        }
        write()
    }
}

extension PiPDock.Window {
    func onScreenBounds() -> CGRect? {
        guard let number = CGWindowID(exactly:id),
              let list = CGWindowListCopyWindowInfo(.optionIncludingWindow,number) as? [[String:Any]],
              let row = list.first, row["kCGWindowOwnerPID"] as? pid_t == pid,
              row["kCGWindowNumber"] as? Int == id, row["kCGWindowIsOnscreen"] as? Bool == true,
              let b = row["kCGWindowBounds"] as? [String:CGFloat],
              let x = b["X"], let y = b["Y"], let width = b["Width"], let height = b["Height"],
              width >= 100, height >= 60 else { return nil }
        return CGRect(x:x,y:y,width:width,height:height)
    }
}
