import AppKit

@main struct HiddenHandoff {
    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let app = App()
        let dock = app.dock
        func window(_ id:Int, _ pid:pid_t) -> PiPDock.Window {
            .init(id:id, rect:.zero, pid:pid, layer:3, system:false)
        }
        precondition(app.maySwitchForHandoff { fatalError("Unexpected prompt") })
        for minimized in [false,true] {
            dock.attached = window(1,42)
            precondition(app.maySwitchForHandoff { fatalError("Visible PiP") })
            dock.userHidden = true
            dock.minimizedByUs = minimized
            var prompts = 0
            precondition(!app.maySwitchForHandoff { prompts += 1; return false })
            precondition(prompts == 1 && dock.attached?.id == 1 && dock.userHidden)
            precondition(dock.minimizedByUs == minimized)
            precondition(app.maySwitchForHandoff { prompts += 1; return true })
            precondition(prompts == 2 && dock.userHidden)
            // A different window or process must not inherit the previous consent.
            precondition(!app.maySwitchForHandoff {
                dock.attached = window(2,42)
                return true
            })
            precondition(!app.maySwitchForHandoff {
                dock.attached = window(2,43)
                return true
            })
            precondition(!app.maySwitchForHandoff {
                dock.detach(restore:true)
                return true
            })
            precondition(!dock.userHidden && !dock.minimizedByUs && dock.attached == nil)
        }
        print("Hidden PiP handoff consent, cancellation, stale consent and explicit detach passed")
    }
}
