import AppKit
let screens = NSScreen.screens
for s in screens {
    print(s.localizedName, s.frame, s.safeAreaInsets.top)
}
let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "local.notchplay.desktop")
let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String:Any]] ?? []
for w in windows where apps.contains(where: {$0.processIdentifier == w["kCGWindowOwnerPID"] as? pid_t}) {
    print(w["kCGWindowBounds"] ?? "")
}
