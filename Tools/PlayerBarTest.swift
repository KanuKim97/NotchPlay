import AppKit
import AVFoundation

@main struct PlayerBarTest {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let app = App()
        let surface = app.surface
        app.panel.hidesOnDeactivate = false
        app.crown.hidesOnDeactivate = false
        app.panel.animationBehavior = .none
        app.crown.animationBehavior = .none
        app.panel.contentView = surface
        app.crown.contentView = Crown(frame:.zero)
        app.setupControls()
        precondition(app.bar.task == nil)
        app.player = AVQueuePlayer(url:URL(fileURLWithPath:"Sunset.mp4"))
        app.player.isMuted = true
        surface.video.player = app.player
        app.player.play()
        app.reveal()
        try await Task.sleep(for:.seconds(1.3))
        precondition(app.bar.task != nil && app.bar.timeline.playback != nil)
        let width = app.panel.frame.width
        let time = app.player.currentTime().seconds
        app.toggleMusic()
        try await Task.sleep(for:.milliseconds(700))
        precondition(app.bar.music && app.panel.frame.height == 12 && app.crown.isVisible,
                     "music \(app.bar.music), panel \(app.panel.frame), crown \(app.crown.isVisible), animation \(app.playerAnimation != nil)")
        precondition(app.player.rate > 0 && app.player.currentTime().seconds > time)
        app.toggleMusic()
        try await Task.sleep(for:.milliseconds(600))
        precondition(!app.bar.music && app.panel.frame.width == width && app.panel.frame.height > 12)
        app.mediaSkip(app.bar.forward)
        try await Task.sleep(for:.milliseconds(400))
        precondition(app.player.currentTime().seconds > time + 5)
        app.prefs.owner = app
        app.status.button?.title = "NP"
        app.installQuickPanel()
        app.quickPanel.animates = false
        app.openStatus()
        try await Task.sleep(for:.milliseconds(300))
        let view = app.quickPanel.contentViewController?.view
        precondition(app.quickPanel.isShown && view?.window?.isVisible == true)
        precondition(view?.fittingSize.width == 332, "layout: \(String(describing:view?.fittingSize))")
        app.openStatus()
        try await Task.sleep(for:.milliseconds(300))
        precondition(!app.quickPanel.isShown && app.quickPanel.contentViewController == nil)
        precondition(app.player.rate > 0 && app.panel.isVisible)
        print("Popover presentation, teardown and continued playback passed")
        let initial = app.prefs.width
        app.performGesture(.compact)
        try await Task.sleep(for:.milliseconds(550))
        precondition(app.prefs.width == 240 && app.panel.frame.width == 252)
        app.performAxis(.size,direction:1)
        try await Task.sleep(for:.milliseconds(550))
        precondition(app.prefs.width == 360 && app.panel.frame.width == 372)
        app.setManualWidth(initial)
        try await Task.sleep(for:.milliseconds(550))
        app.performCommand(.visibility)
        precondition(app.bar.task == nil)
        precondition(!app.panel.isVisible && !app.crown.isVisible && app.player.rate == 0)
        app.performCommand(.visibility)
        try await Task.sleep(for:.milliseconds(250))
        precondition(app.panel.isVisible && app.crown.isVisible && app.player.rate > 0)
        precondition(app.bar.task != nil)
        print("Gesture sizing and shortcut hide/restore passed")
        app.reset()
        precondition(app.bar.timeline.playback == nil)
        print("Local playback, timeline, audio-only collapse, restore and 5-second seek passed")
    }
}
