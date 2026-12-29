import AppKit

// Stage next to the destination and atomically exchange bundles on APFS.
// The old build stays in the temporary build folder for rollback.
let fm = FileManager.default
let source = URL(fileURLWithPath: CommandLine.arguments[1])
let destination = URL(fileURLWithPath: CommandLine.arguments[2])
let appID = "local.notchplay.desktop"
guard Bundle(url:source)?.bundleIdentifier == appID else { fatalError("Unexpected app bundle") }
let exists = fm.fileExists(atPath:destination.path)
if exists {
    guard Bundle(url:destination)?.bundleIdentifier == appID,
          try destination.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true else {
        fatalError("Unexpected installation at \(destination.path)")
    }
}
try fm.createDirectory(at:destination.deletingLastPathComponent(),withIntermediateDirectories:true)
let staged = destination.deletingLastPathComponent().appendingPathComponent(".NotchPlay-\(UUID().uuidString).app")
try fm.copyItem(at:source,to:staged)
let running = NSRunningApplication.runningApplications(withBundleIdentifier:appID)
for app in running { app.terminate() }
let deadline = Date().addingTimeInterval(6)
while running.contains(where: { !$0.isTerminated }) && Date() < deadline {
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
}
guard running.allSatisfy({ $0.isTerminated }) else {
    try fm.removeItem(at:staged)
    fatalError("NotchPlay를 종료한 뒤 다시 실행하세요.")
}
if exists {
    guard renamex_np(staged.path,destination.path,UInt32(RENAME_SWAP)) == 0 else {
        throw POSIXError(POSIXErrorCode(rawValue:errno) ?? .EIO)
    }
    let previous = source.deletingLastPathComponent().appendingPathComponent("previous.bundle-backup")
    try fm.moveItem(at:staged,to:previous)
} else {
    try fm.moveItem(at:staged,to:destination)
}
