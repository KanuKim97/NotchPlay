import AppKit
import Darwin

// Measure the running signed app from another process. One CPU core = 100%.
let mode = CommandLine.arguments[1]
let id = "local.notchplay.desktop"
let apps = NSRunningApplication.runningApplications(withBundleIdentifier:id)
precondition(apps.count == 1)
let pid = apps[0].processIdentifier
var tb = mach_timebase_info_data_t()
mach_timebase_info(&tb)
let scale = Double(tb.numer)/Double(tb.denom)
func sample(_ pid:pid_t) -> rusage_info_v6 {
    var info = rusage_info_v6()
    let result = withUnsafeMutablePointer(to:&info) {
        $0.withMemoryRebound(to:rusage_info_t?.self,capacity:1) { proc_pid_rusage(pid,RUSAGE_INFO_V6,$0) }
    }
    precondition(result == 0,"proc_pid_rusage failed")
    return info
}
func check() {
    let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly,kCGNullWindowID) as? [[String:Any]] ?? []
    let widths = list.compactMap { row -> CGFloat? in
        guard row["kCGWindowOwnerPID"] as? pid_t == pid,let b=row["kCGWindowBounds"] as? [String:CGFloat],(b["Height"] ?? 0)>100 else {return nil}
        return b["Width"]
    }
    precondition(mode == "idle" ? widths.isEmpty : widths == [252],"Unexpected player size/state: \(widths)")
}
func cpu(_ r:rusage_info_v6) -> Double { Double(r.ri_user_time+r.ri_system_time) }
// Calibrate counter units against a short busy interval.
let start = ProcessInfo.processInfo.systemUptime
let c0 = cpu(sample(getpid()))
while ProcessInfo.processInfo.systemUptime-start<0.15 {}
let ticks = (cpu(sample(getpid()))-c0)/150000000
let ns = abs(ticks*scale-1) < abs(ticks-1) ? scale : 1
print("#",mode,"PID",pid,"CPU ns/unit",ns,"calibration",ticks*ns)
sleep(6)
print("run,seconds,cpu_percent,footprint_MiB,rss_MiB,energy_mJ,average_mW,wakeups")
for n in 1...3 {
    check()
    let a = sample(pid), t = ProcessInfo.processInfo.systemUptime
    var mem=0.0, rss=0.0
    for _ in 0..<12 {
        sleep(1)
        let s = sample(pid)
        mem += Double(s.ri_phys_footprint)/1048576
        rss += Double(s.ri_resident_size)/1048576
    }
    let b = sample(pid), dt = ProcessInfo.processInfo.systemUptime-t
    let energy = Double(b.ri_energy_nj-a.ri_energy_nj)/1e6
    check()
    print(String(format:"%d,%.3f,%.4f,%.3f,%.3f,%.4f,%.4f,%llu",n,dt,(cpu(b)-cpu(a))*ns/1e7/dt,mem/12,rss/12,energy,energy/dt,b.ri_interrupt_wkups-a.ri_interrupt_wkups))
}
