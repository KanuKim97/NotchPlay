import SwiftUI
import AVFoundation
import ServiceManagement
@preconcurrency import ScreenCaptureKit

enum FirstRun {
    static let key = "onboardingCompleted"
    static let stepKey = "onboardingStep"
    static let steps = 0...4

    static func savedStep(_ defaults: UserDefaults) -> Int {
        let step = defaults.integer(forKey:stepKey)
        return !defaults.bool(forKey:key) && steps.contains(step) ? step : 0
    }

    static func saveStep(_ step: Int, in defaults: UserDefaults) {
        // Replaying a completed guide must not enroll the user in onboarding again.
        guard !defaults.bool(forKey:key), steps.contains(step) else { return }
        defaults.set(step,forKey:stepKey)
    }

    static func finish(_ defaults: UserDefaults) {
        defaults.set(true,forKey:key)
        defaults.removeObject(forKey:stepKey)
    }

    static func needsGuide(_ defaults: UserDefaults) -> Bool {
        if let completed = defaults.object(forKey:key) as? Bool { return !completed }
        if defaults.object(forKey:stepKey) != nil { return true }
        let keys = ["autoDock","videoWidth","hoverZoom","targetDisplay","followDrop","showControls",
                    "hoverControls","progress","avoidNotes","opacity","passThrough","fullscreen","animate"]
        let existing = keys.contains { defaults.object(forKey:$0) != nil }
        defaults.set(existing,forKey:key)
        return !existing
    }
}

@MainActor extension App {
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if FirstRun.needsGuide(.standard) { openGuide() }
        return true
    }

    @objc func openGuide() {
        prefs.syncSystem()
        if guideWindow == nil {
            let window = NSWindow(contentViewController:NSHostingController(rootView:Guide(prefs:prefs)))
            window.styleMask = [.titled,.closable]
            window.title = "NotchPlay 시작 가이드"
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            if let bounds = window.screen?.visibleFrame {
                window.setFrameOrigin(NSPoint(x:window.frame.minX,
                    y:max(bounds.minY,bounds.minY + (bounds.height-window.frame.height)*0.25)))
            }
            guideWindow = window
        }
        guideWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
    }

    func previewGuide(_ url: URL? = Bundle.main.url(forResource:"Sunset",withExtension:"mp4")) -> Bool {
        guard let url, !panel.isVisible, player.currentItem == nil, tube == nil,
              !mirroring, dock.attached == nil else { return false }
        player = AVQueuePlayer()
        guidePlayer = player
        player.isMuted = true
        loop = AVPlayerLooper(player:player,templateItem:AVPlayerItem(url:url))
        surface.video.player = player
        player.play()
        reveal()
        return true
    }

    func endPreview() {
        guard guidePlayer === player else { return }
        reset()
        hidePiPFrame()
        visibility.title = "플레이어 표시"
        refresh()
    }
}

extension App: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === guideWindow else { return }
        endPreview()
        guideWindow = nil
    }
}

struct LoginOptions: View {
    @ObservedObject var prefs: Preferences
    var body: some View {
        Toggle("로그인 시 NotchPlay 실행",isOn:Binding(get:{prefs.login},set:prefs.setLogin))
        if prefs.approval {
            Button("로그인 항목에서 승인하기") { SMAppService.openSystemSettingsLoginItems() }
        }
        if let error = prefs.loginError { Text(error).foregroundStyle(.red) }
    }
}

struct AccessOptions: View {
    @ObservedObject var prefs: Preferences
    @State private var capture = false
    @State private var requestingCapture = false
    @AppStorage("requestedScreenCapture") private var requestedCapture = false
    @AppStorage("requestedAccessibility") private var requestedAccessibility = false

    private func openCaptureSettings() {
        NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }

    private func requestCapture() async {
        guard requestingCapture else { return }
        defer { requestingCapture = false }
        // Use the same permission request as PiP discovery. Don't start a stream or retain any windows.
        _ = try? await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
        guard !Task.isCancelled else { return }
        sync()
    }

    private func sync() {
        prefs.syncSystem()
        prefs.owner?.accessItem.isHidden = prefs.permission
        capture = CGPreflightScreenCaptureAccess()
    }

    private func permission(_ title:String, _ detail:String, granted:Bool, requested:Bool, action:@escaping () -> Void) -> some View {
        HStack(spacing:14) {
            VStack(alignment:.leading,spacing:5) {
                HStack {
                    Text(title).bold()
                    Label(granted ? "허용됨" : "미허용",systemImage:granted ? "checkmark.circle.fill" : "minus.circle")
                        .font(.caption).foregroundStyle(granted ? Color.green : Color.secondary)
                }
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            Spacer()
            Button(granted ? "관리…" : requested ? "설정 열기…" : "권한 요청…",action:action)
                .accessibilityLabel(granted || requested ? "\(title) 설정 열기" : "\(title) 권한 요청")
        }
    }

    var body: some View {
        VStack(alignment:.leading,spacing:13) {
            permission("손쉬운 사용","브라우저 PiP 창을 노치로 옮기고 크기를 맞춥니다.",granted:prefs.permission,requested:requestedAccessibility) {
                prefs.owner?.requestAccessibility()
            }
            Toggle("브라우저 PiP 자동 부착",isOn:Binding(get:{prefs.automatic},set:{ enabled in
                if enabled != prefs.automatic { prefs.owner?.toggleAutoDock() }
            })).disabled(!prefs.permission && !prefs.automatic)
            Divider()
            permission("화면 기록","미러링할 PiP 창을 자동으로 찾을 때 사용합니다. 창을 직접 선택할 수도 있습니다.",granted:capture,requested:requestedCapture) {
                if capture || requestedCapture { openCaptureSettings() }
                else {
                    requestedCapture = true
                    requestingCapture = true
                }
            }
            .disabled(requestingCapture)
            .task(id:requestingCapture) { await requestCapture() }
            HStack {
                Text("안내가 뜨지 않으면 ‘설정 열기’를 누르세요.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("상태 새로고침",action:sync).buttonStyle(.link)
            }
        }
        .onAppear(perform:sync)
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in sync() }
    }
}

private struct Guide: View {
    @ObservedObject var prefs: Preferences
    @State private var step = FirstRun.savedStep(.standard)
    @State private var preview = false
    private let titles = ["NotchPlay에 오신 것을 환영합니다","화면 위쪽을 확인하세요","필요한 권한만 선택하세요","플레이어 맞춤 설정","이제 메뉴 막대에서 시작하세요"]
    private let actions = ["체험하기","권한 살펴보기","다음","사용법 보기","완료"]

    private func finish() {
        FirstRun.finish(.standard)
        prefs.owner?.guideWindow?.close()
    }

    private func go(_ next:Int) {
        guard FirstRun.steps.contains(next) else { return }
        FirstRun.saveStep(next, in:.standard)
        if step == 1 { prefs.owner?.endPreview() }
        if next == 1 { preview = prefs.owner?.previewGuide() == true }
        if next == 3 { prefs.syncSystem() }
        withAnimation(.easeInOut(duration:0.18)) { step = next }
    }

    @ViewBuilder private var page: some View {
        switch step {
        case 0:
            Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:108,height:108)
            Text("작업을 이어가면서 화면 상단의 작은 플레이어로\n동영상과 브라우저 PiP를 감상하세요.").multilineTextAlignment(.center)
            Text("추가 권한 없이 무음 샘플 영상으로 시작합니다.").foregroundStyle(.secondary)
        case 1:
            Image(systemName:"arrow.up.to.line.compact").font(.system(size:42)).foregroundStyle(Color.accentColor)
            Text(preview ? "12초 무음 영상이 반복 재생됩니다." : "기존 플레이어를 그대로 유지합니다.").font(.headline)
            Text("영상 위에 포인터를 올려 재생 컨트롤을 확인하세요.\n노치가 없는 화면에서는 상단 중앙에 표시됩니다.").multilineTextAlignment(.center)
            if preview { Text("다음 단계로 이동하면 체험 영상이 종료됩니다.").foregroundStyle(.secondary) }
        case 2:
            Text("두 권한 모두 선택 사항입니다. 로컬 영상은 그대로 재생할 수 있습니다.")
            AccessOptions(prefs:prefs).padding(16).background(.background,in:RoundedRectangle(cornerRadius:14))
        case 3:
            VStack(alignment:.leading,spacing:16) {
                Text("기본 너비").bold()
                Picker("기본 너비",selection:$prefs.width) {
                    ForEach(Preferences.widths,id:\.self) { Text("\($0) pt").tag($0) }
                }.labelsHidden().pickerStyle(.segmented)
                Toggle("포인터를 올리면 확대",isOn:$prefs.hover)
                Divider()
                LoginOptions(prefs:prefs)
            }.padding(18).background(.background,in:RoundedRectangle(cornerRadius:14))
            Text("변경한 설정은 즉시 저장됩니다.").foregroundStyle(.secondary)
        default:
            VStack(alignment:.leading,spacing:20) {
                Label("메뉴 막대의 재생 아이콘을 누르면 파일이나 링크를 열 수 있습니다.",systemImage:"play.rectangle.fill")
                Label(prefs.automatic && prefs.permission ? "브라우저에서 PiP 버튼을 누르면 영상이 자동으로 붙습니다." : "자동 부착은 설정 → 일반에서 손쉬운 사용을 허용한 뒤 켜세요.",systemImage:"pip.enter")
                Label("단축키와 제스처는 설정에서 바꿀 수 있습니다.",systemImage:"keyboard")
            }.labelStyle(.titleAndIcon).padding(16)
            Text("메뉴에서 ‘시작 가이드’를 다시 열 수 있습니다.").foregroundStyle(.secondary)
        }
    }

    var body: some View {
        VStack(spacing:14) {
            HStack(spacing:5) {
                ForEach(0..<titles.count,id:\.self) { i in
                    Capsule().fill(i <= step ? Color.accentColor : Color.secondary.opacity(0.18)).frame(height:4)
                }
            }.accessibilityElement(children:.ignore).accessibilityLabel("\(step+1) / 5")
            Text(titles[step]).font(.title.bold()).padding(.top,8)
            ScrollView {
                VStack(spacing:16) { page }.frame(maxWidth:.infinity,minHeight:265).padding(4).id(step)
            }
            Divider()
            HStack {
                if step < FirstRun.steps.upperBound { Button("건너뛰기", action:finish).buttonStyle(.plain).foregroundStyle(.secondary) }
                Spacer()
                if step > 0 { Button("이전") { go(step-1) } }
                Button(actions[step]) {
                    if step == FirstRun.steps.upperBound { finish() } else { go(step+1) }
                }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }.controlSize(.large)
        }.toggleStyle(.switch).padding(24).frame(width:530,height:min(474,(NSScreen.main?.visibleFrame.height ?? 600)-40))
        .onAppear {
            if step == 1 && !preview { preview = prefs.owner?.previewGuide() == true }
        }
    }
}
