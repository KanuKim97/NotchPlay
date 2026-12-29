import AppKit
import AVFoundation

@main struct OnboardingTest {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        precondition(FirstRun.needsGuide(defaults))
        defaults.set(360,forKey:"videoWidth")
        precondition(FirstRun.needsGuide(defaults))
        defaults.set(true,forKey:FirstRun.key)
        precondition(!FirstRun.needsGuide(defaults))
        defaults.removePersistentDomain(forName:suite)
        defaults.set(false,forKey:"autoDock")
        precondition(!FirstRun.needsGuide(defaults))
        print("First launch, interrupted setup, completion and legacy migration passed")

        let app = App()
        app.panel.contentView = app.surface
        app.crown.contentView = Crown(frame:.zero)
        app.panel.animationBehavior = .none
        app.setupControls()
        let url = URL(fileURLWithPath:"Sunset.mp4")
        precondition(app.previewGuide(url))
        try await Task.sleep(for:.seconds(1.5))
        precondition(app.panel.isVisible && app.player.isMuted && app.player.currentTime().seconds > 0)
        precondition(app.surface.video.isReadyForDisplay)
        app.endPreview()
        precondition(!app.panel.isVisible && app.player.currentItem == nil && app.bar.task == nil)
        precondition(app.previewGuide(url))
        app.load(url)
        try await Task.sleep(for:.seconds(1))
        precondition(app.guidePlayer == nil && !app.previewGuide(url))
        app.showHide()
        precondition(!app.previewGuide(url))
        app.endPreview()
        precondition(app.player.currentItem != nil && !app.panel.isVisible)
        app.reset()
        print("Muted playback, rendered frame, teardown and replacement protection passed")
    }
}
