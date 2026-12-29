import AppKit
import AVFoundation

@main struct OnboardingTest {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        precondition(FirstRun.needsGuide(defaults))
        precondition(FirstRun.savedStep(defaults) == 0)
        defaults.set(360,forKey:"videoWidth")
        for step in [1, 2, 3, 2, 4] {
            FirstRun.saveStep(step, in:defaults)
            let reopened = UserDefaults(suiteName:suite)!
            precondition(FirstRun.needsGuide(reopened))
            precondition(FirstRun.savedStep(reopened) == step)
        }
        FirstRun.finish(defaults)
        precondition(!FirstRun.needsGuide(defaults))
        precondition(defaults.object(forKey:FirstRun.stepKey) == nil)
        FirstRun.saveStep(2, in:defaults)
        precondition(!FirstRun.needsGuide(defaults) && FirstRun.savedStep(defaults) == 0)
        defaults.removePersistentDomain(forName:suite)
        defaults.set(2,forKey:FirstRun.stepKey)
        defaults.set(true,forKey:"autoDock")
        precondition(FirstRun.needsGuide(defaults) && FirstRun.savedStep(defaults) == 2)
        for invalid in [-1, 5, 100] {
            defaults.set(invalid,forKey:FirstRun.stepKey)
            precondition(FirstRun.savedStep(defaults) == 0)
        }
        defaults.removePersistentDomain(forName:suite)
        defaults.set(false,forKey:"autoDock")
        precondition(!FirstRun.needsGuide(defaults))
        print("First launch, step recovery, back, completion, replay, invalid steps and migration passed")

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
