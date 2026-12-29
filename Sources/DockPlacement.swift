import AppKit

// Panel coordinates use AppKit's bottom-left origin. The browser window uses
// Quartz coordinates, measured down from the top of the primary display.
struct DockPlacement {
    let display: CGDirectDisplayID
    let center: CGFloat
    let notchWidth: CGFloat
    var top: CGFloat
    let stripHeight: CGFloat
    let primaryTop: CGFloat
    var visibleBottom: CGFloat = 0
    var videoHeightLimit: CGFloat?

    func fitting(_ video: CGSize) -> CGSize {
        guard let limit = videoHeightLimit, video.height > limit else { return video }
        return CGSize(width:(video.width * limit / video.height).rounded(.down),height:limit)
    }

    @MainActor static func id(_ screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    @MainActor static func current(display: CGDirectDisplayID?, browser: Bool) -> Self? {
        let screens = NSScreen.screens
        guard let primary = screens.first else { return nil }
        let screen = screens.first { display != nil && id($0) == display }
            ?? screens.first { $0.safeAreaInsets.top > 0 } ?? primary
        let left = screen.auxiliaryTopLeftArea?.maxX
        let right = screen.auxiliaryTopRightArea?.minX
        let physical = screen.safeAreaInsets.top
        let virtualHeight: CGFloat = 32
        return Self(display: id(screen) ?? 0,
                    center: (left.flatMap { l in right.map { (l + $0) / 2 } } ?? screen.frame.midX).rounded(),
                    notchWidth: left.flatMap { l in right.map { $0 - l } } ?? 180,
                    top: physical > 0 ? screen.frame.maxY : screen.visibleFrame.maxY,
                    stripHeight: physical > 0 ? physical : virtualHeight,
                    primaryTop: primary.frame.maxY, visibleBottom:screen.visibleFrame.minY)
    }

    var panelTop: CGFloat { top - stripHeight }

    func panelFrame(video: CGSize) -> CGRect {
        CGRect(x:(center-video.width/2).rounded()-6,y:panelTop-video.height-12,
               width:video.width+12,height:video.height+12)
    }

    // Inverse of browserOrigin, including the transparent Safari controls.
    func observedPanelFrame(browser:CGRect, padding:CGSize) -> CGRect? {
        let video = browser.insetBy(dx:padding.width/2,dy:padding.height/2)
        guard video.width > 0, video.height > 0, !video.isNull else { return nil }
        return CGRect(x:video.minX-6,y:primaryTop-video.maxY-6,
                      width:video.width+12,height:video.height+12)
    }

    func browserOrigin(_ window: PiPDock.Window) -> CGPoint {
        browserOrigin(video:window.videoSize,padding:window.padding)
    }

    func browserOrigin(video: CGSize, padding: CGSize) -> CGPoint {
        let panel = panelFrame(video:video)
        return CGPoint(x:panel.minX+6-padding.width/2,
                       y:primaryTop-panel.maxY+6-padding.height/2)
    }
}
