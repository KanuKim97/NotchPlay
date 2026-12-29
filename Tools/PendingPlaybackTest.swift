import AppKit
import AVFoundation
import ScreenCaptureKit

@main struct PendingPlaybackTest {
    @MainActor static func main() async {
        _ = NSApplication.shared
        let app = App()
        for panel in [app.panel,app.crown] {
            panel.animationBehavior = .none
            panel.hidesOnDeactivate = false
            panel.alphaValue = 0
            panel.ignoresMouseEvents = true
        }
        app.panel.contentView = app.surface
        app.crown.contentView = Crown(frame:.zero)
        app.setupControls()
        let movie = URL(fileURLWithPath:"Sunset.mp4")
        let original = AVQueuePlayer(url:movie)
        original.isMuted = true
        app.player = original
        app.reveal()

        // Hide before validation has a chance to commit a new player.
        app.load(movie)
        let cancelled = app.loading!
        app.showHide()
        await cancelled.value
        precondition(cancelled.isCancelled && app.loading == nil)
        precondition(app.player === original && original.rate == 0)
        precondition(!app.panel.isVisible && !app.crown.isVisible)

        // Explicit playback requested after Hide is still allowed.
        app.load(movie)
        await app.loading!.value
        precondition(app.panel.isVisible && app.player !== original && app.loop != nil)
        let active = app.player

        // Discovery may finish even when cancellation cannot interrupt the OS call.
        // No real window capture or picker is required for this test.
        for match in [true,false] {
            var release:CheckedContinuation<Void,Never>?
            app.discoverPiP {
                await withCheckedContinuation { release = $0 }
                return match ? SCContentFilter() : nil
            }
            let lookup = app.loading!
            while release == nil { await Task.yield() }
            app.showHide()
            release!.resume()
            await lookup.value
            precondition(lookup.isCancelled && app.loading == nil)
            precondition(!app.mirroring && app.player === active)
            precondition(!app.panel.isVisible && !app.crown.isVisible)
            // AVQueuePlayer can still report its requested rate until the first
            // item becomes ready. Panel visibility above must change immediately.
            for _ in 0..<100 {
                if active.currentItem?.status == .readyToPlay && active.rate == 0 { break }
                try? await Task.sleep(for:.milliseconds(10))
            }
            precondition(active.currentItem?.status == .readyToPlay && active.rate == 0)
            precondition(!app.panel.isVisible && !app.crown.isVisible)
            app.showHide()
        }

        // A queued picker callback must not restart a stopped session.
        app.showHide()
        app.mirror.contentSharingPicker(.shared,didUpdateWith:SCContentFilter(),for:nil)
        await Task.yield()
        precondition(!app.mirroring && !app.panel.isVisible)

        // A new request wins even if an earlier lookup finishes last.
        var release:CheckedContinuation<Void,Never>?
        app.discoverPiP {
            await withCheckedContinuation { release = $0 }
            return SCContentFilter()
        }
        let stale = app.loading!
        while release == nil { await Task.yield() }
        app.load(movie)
        await app.loading!.value
        release!.resume()
        await stale.value
        precondition(stale.isCancelled && app.panel.isVisible && !app.mirroring)
        precondition(app.player !== active && app.loading == nil)
        app.showHide()
        app.reset()
        print("Pending file, delayed PiP discovery, picker invalidation and fresh playback passed")
    }
}
