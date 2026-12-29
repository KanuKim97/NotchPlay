import SwiftUI
import ServiceManagement

@MainActor final class Preferences: ObservableObject {
    enum Change { case size, display, behavior, appearance, animation, notePlacement }
    static let widths = [240, 360, 480, 640]
    private let defaults: UserDefaults
    weak var owner: App?
    @Published var width: Int { didSet { save("videoWidth",width,.size) } }
    @Published var target: UInt32 { didSet { save("targetDisplay",Int(target),.display) } }
    @Published var follow: Bool { didSet { save("followDrop",follow,.behavior) } }
    @Published var hover: Bool { didSet { save("hoverZoom",hover,.size) } }
    @Published var buttons: Bool { didSet { save("showControls",buttons,.appearance) } }
    @Published var hoverControls: Bool { didSet { save("hoverControls",hoverControls,.appearance) } }
    @Published var progress: Bool { didSet { save("progress",progress,.appearance) } }
    @Published var avoidNotes: Bool { didSet { save("avoidNotes",avoidNotes,.notePlacement) } }
    @Published var opacity: Double { didSet { save("opacity",opacity,.appearance) } }
    @Published var passThrough: Bool { didSet { save("passThrough",passThrough,.appearance) } }
    @Published var fullscreen: Bool { didSet { save("fullscreen",fullscreen,.appearance) } }
    @Published var animate: Bool { didSet { save("animate",animate,.animation) } }
    @Published var automatic = false
    @Published var permission = false
    @Published var selectedTab = 0
    @Published var displayName = ""
    @Published var active = "연결 대기 중"
    @Published var screens: [NSScreen] = []
    @Published var login = false
    @Published var approval = false
    @Published var loginError: String?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.integer(forKey:"videoWidth")
        width = Self.widths.contains(saved) ? saved : 480
        target = UInt32(exactly: defaults.integer(forKey:"targetDisplay")) ?? 0
        follow = defaults.object(forKey:"followDrop") as? Bool ?? true
        hover = defaults.bool(forKey:"hoverZoom")
        buttons = defaults.object(forKey:"showControls") as? Bool ?? true
        hoverControls = defaults.object(forKey:"hoverControls") as? Bool ?? true
        progress = defaults.object(forKey:"progress") as? Bool ?? true
        avoidNotes = defaults.object(forKey:"avoidNotes") as? Bool ?? true
        opacity = min(1, max(0.3, defaults.object(forKey:"opacity") as? Double ?? 1))
        passThrough = defaults.bool(forKey:"passThrough")
        fullscreen = defaults.object(forKey:"fullscreen") as? Bool ?? true
        animate = defaults.object(forKey:"animate") as? Bool ?? true
    }

    private func save(_ key:String, _ value:Any, _ change:Change) {
        defaults.set(value,forKey:key)
        owner?.applyPreferences(change)
    }
    var preferredDisplay: UInt32? { target == 0 ? nil : target }

    func syncSystem() {
        permission = AXIsProcessTrusted()
        screens = NSScreen.screens
        let status = SMAppService.mainApp.status
        approval = status == .requiresApproval
        login = status == .enabled || approval
    }

    func setLogin(_ enabled:Bool) {
        loginError = nil
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch { loginError = error.localizedDescription }
        syncSystem()
    }
}

private struct PreferencesView: View {
    static var size:NSSize {
        let height = (NSScreen.main?.visibleFrame.height ?? 750) - 80
        return NSSize(width:min(766,(NSScreen.main?.visibleFrame.width ?? 800)-24),height:min(668,max(480,height)))
    }
    @ObservedObject var prefs: Preferences
    let inputs:InputSettings
    private var tab:Int { prefs.selectedTab }

    private static let pages = [
        ("PiP 및 화면","pip","영상 크기와 고정할 화면을 선택하세요."),
        ("앱 플레이어","rectangle.on.rectangle","NotchPlay에서 직접 재생하는 영상에 적용됩니다."),
        ("일반","gearshape","로그인 실행과 시스템 권한을 관리하세요."),
        ("컨트롤","slider.horizontal.3","노치에서 사용할 버튼과 표시 방식을 선택하세요."),
        ("단축키","keyboard","다른 앱을 사용하는 중에도 플레이어를 제어하세요."),
        ("제스처","hand.tap","플레이어 위에서 사용할 마우스 동작을 지정하세요.")
    ]
    private func group(_ title:String, _ indices:[Int]) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Text(title).font(.caption.bold()).foregroundStyle(.secondary).padding(.leading,12).padding(.bottom,3)
            ForEach(indices,id: \.self) { index in
                let page = Self.pages[index]
                Button { prefs.selectedTab = index } label: {
                    HStack(spacing:10) {
                        Image(systemName:page.1).frame(width:20)
                        Text(page.0)
                        Spacer()
                    }.padding(.horizontal,10).frame(height:34)
                        .foregroundStyle(tab == index ? Color.white : Color.primary)
                        .background(tab == index ? Color.accentColor : Color.clear,in:RoundedRectangle(cornerRadius:8))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(page.0)
                    .accessibilityAddTraits(tab == index ? .isSelected : [])
            }
        }
    }
    var body: some View {
        HStack(spacing:0) {
            VStack(alignment:.leading,spacing:22) {
                HStack(spacing:5) {
                    Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:44,height:44)
                    Text("NotchPlay").font(.title3.bold())
                }
                group("플레이어",[0,1,3])
                group("입력",[4,5])
                group("시스템",[2])
                Spacer(minLength:0)
                Button { prefs.owner?.openGuide() } label: {
                    Label("시작 가이드",systemImage:"questionmark.circle").padding(.leading,10)
                }.buttonStyle(.plain).foregroundStyle(.secondary)
            }.padding(.vertical,18).padding(.horizontal,12).frame(width:186).background(.regularMaterial)
            Divider()
            detail
        }
        .frame(width:Self.size.width,height:Self.size.height)
        .onChange(of:tab) { _,_ in inputs.endRecording() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in prefs.syncSystem() }
    }

    private var detail: some View {
        VStack(spacing:0) {
            VStack(alignment:.leading,spacing:5) {
                Text(Self.pages[tab].0).font(.title.bold())
                Text(Self.pages[tab].2).foregroundStyle(.secondary)
            }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,22).padding(.top,18)
            Form {
                if tab == 0 {
                    Section {
                        Toggle("브라우저 PiP 자동 부착", isOn:Binding(get:{ prefs.automatic },set:{ enabled in
                            if enabled != prefs.automatic { prefs.owner?.toggleAutoDock() }
                        }))
                        if !prefs.permission {
                            LabeledContent("창 이동 권한 필요") {
                                Button("손쉬운 사용 설정 열기") { prefs.owner?.requestAccessibility() }
                            }
                        }
                        Picker("기본 너비",selection:$prefs.width) {
                            ForEach(Preferences.widths,id:\.self) { value in Text("\(value) pt").tag(value) }
                        }.pickerStyle(.segmented)
                        Toggle("크기 및 위치 애니메이션",isOn:$prefs.animate)
                        Toggle("마우스를 올리면 확대",isOn:$prefs.hover)
                    } header: { Text("플레이어") } footer: {
                        Text("영상 비율은 유지됩니다. 브라우저에 따라 실제 크기가 조금 달라질 수 있습니다.")
                    }
                    Section {
                        Picker("기본 화면",selection:$prefs.target) {
                            Text("자동 (노치 우선)").tag(UInt32(0))
                            ForEach(prefs.screens,id:\.self) { screen in
                                if let id = DockPlacement.id(screen) { Text(screen.localizedName).tag(id) }
                            }
                            if prefs.target != 0 && !prefs.screens.contains(where:{DockPlacement.id($0)==prefs.target}) {
                                Text("연결 해제됨 · 자동 사용").tag(prefs.target)
                            }
                        }
                        Toggle("다른 화면에 놓으면 그 화면으로 이동",isOn:$prefs.follow)
                    } header: { Text("디스플레이") } footer: {
                        Text(prefs.follow ? "PiP를 끌어 놓은 화면의 상단 중앙에 고정합니다." : "PiP를 다른 화면에 놓아도 기본 화면으로 돌아옵니다.")
                    }
                } else if tab == 4 {
                    ShortcutPreferences(inputs:inputs)
                } else if tab == 5 {
                    GesturePreferences(inputs:inputs)
                } else if tab == 3 {
                    Section {
                        Toggle("노치 양쪽에 버튼 표시",isOn:$prefs.buttons)
                        Toggle("마우스를 올릴 때만 버튼 표시",isOn:$prefs.hoverControls).disabled(!prefs.buttons)
                        Toggle("하단에 재생 진행률 표시",isOn:$prefs.progress)
                    } header: { Text("미디어 컨트롤") } footer: {
                        Text("브라우저 PiP는 창에서 제공하는 버튼만 표시합니다. 재생 시간을 알 수 없으면 진행률을 숨깁니다.")
                    }
                    Section {
                        Toggle("GlideNote가 열리면 아래로 이동",isOn:$prefs.avoidNotes)
                    } header: { Text("노치 공유") }
                    Section {
                        Label("음악 모드",systemImage:"music.note")
                        Text("노치의 음표 버튼이나 메뉴 막대에서 전환합니다. 로컬 영상은 소리만 재생하고 브라우저와 YouTube는 작은 영상으로 유지합니다.").foregroundStyle(.secondary)
                    }
                } else if tab == 1 {
                    Section {
                        LabeledContent("불투명도") {
                            Slider(value:$prefs.opacity,in:0.3...1,step:0.05).frame(width:196)
                            Text(prefs.opacity,format:.percent.precision(.fractionLength(0))).monospacedDigit().frame(width:46,alignment:.trailing)
                        }
                        Toggle("영상 아래로 클릭 통과",isOn:$prefs.passThrough)
                        Toggle("전체 화면 앱 위에 표시",isOn:$prefs.fullscreen)
                    } header: { Text("NotchPlay에서 재생하는 영상") } footer: {
                        Text("로컬 영상, YouTube 링크, 창 미러링에 적용합니다. 브라우저의 원본 PiP는 해당 브라우저가 직접 제어합니다.")
                    }
                    if prefs.passThrough {
                        Text("클릭 통과 중에는 메뉴 막대에서 재생을 제어할 수 있습니다.").foregroundStyle(.secondary)
                    }
                } else {
                    Section {
                        LoginOptions(prefs:prefs)
                    } header: { Text("시동") }
                    Section {
                        AccessOptions(prefs:prefs)
                    } header: { Text("권한") }
                    Section {
                        Button("시작 가이드 다시 보기") { prefs.owner?.openGuide() }
                        LabeledContent("버전",value:Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "–")
                    } header: { Text("NotchPlay") }
                }
            }
            .formStyle(.grouped).toggleStyle(.switch).id(tab)
            if tab == 4 { ShortcutHint(inputs:inputs) }
            Divider()
            HStack(spacing:8) {
                Image(systemName:"pip.fill").foregroundStyle(Color.accentColor)
                Text(prefs.active).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(tab == 1 ? "앱 플레이어에만 적용" : "변경 즉시 적용").foregroundStyle(.secondary)
            }.font(.callout).padding(.horizontal,20).frame(height:42)
        }
    }
}

@MainActor extension App {
    @objc func openPreferences() {
        prefs.syncSystem()
        prefs.automatic = dock.enabled
        updateStatus()
        if preferencesWindow == nil {
            let content = NSHostingController(rootView:PreferencesView(prefs:prefs,inputs:inputs))
            let window = NSWindow(contentViewController:content)
            window.styleMask = [.titled,.closable,.miniaturizable]
            window.title = "NotchPlay 설정"
            window.isReleasedWhenClosed = false
            window.center()
            window.setFrameAutosaveName("NotchPlayPreferences")
            window.setContentSize(PreferencesView.size)
            preferencesWindow = window
        }
        if let window = preferencesWindow, let bounds = window.screen?.visibleFrame,
           panel.isVisible, window.frame.intersects(panel.frame) {
            let top = panel.frame.minY - 12
            var frame = window.frame
            if top - frame.height >= bounds.minY {
                frame.origin.y = top - frame.height
            } else if panel.frame.maxX + 12 + frame.width <= bounds.maxX {
                frame.origin.x = panel.frame.maxX + 12
            } else {
                frame.origin.y = bounds.minY
            }
            window.setFrame(frame,display:false)
        }
        NSApp.activate(ignoringOtherApps:true)
        preferencesWindow?.makeKeyAndOrderFront(nil)
    }

    func updateStatus() {
        let label: String
        var display = ""
        if dock.userHidden { label = "브라우저 PiP 숨김" }
        else if let w=dock.attached {
            let browser = NSRunningApplication(processIdentifier:w.pid)?.localizedName ?? "브라우저"
            let screen = NSScreen.screens.first { DockPlacement.id($0) == dock.display }
            display = screen?.localizedName ?? ""
            label = "\(browser) PiP · \(Int(w.videoSize.width)) × \(Int(w.videoSize.height)) pt · \(screen?.localizedName ?? "")"
        } else if panel.isVisible {
            label = (mirroring ? "창 미러링" : tube != nil ? "YouTube" : "로컬 영상") + " · \(Int(playerWidth)) pt"
        } else { label = dock.enabled ? "브라우저 PiP 대기 중" : "플레이어 숨김" }
        let status = bar.music ? "음악 모드 · " + label : label
        if prefs.displayName != display { prefs.displayName = display }
        if prefs.active != status { prefs.active = status }
    }

    var playerWidth: CGFloat {
        if bar.music { return tube != nil ? 360 : dock.attached != nil ? 240 : 320 }
        let base = CGFloat(prefs.width)
        let zoom = zoomed ? max(480,base*1.25) : base
        return max(tube == nil ? 0 : 360, zoom)
    }

    func applyPreferences(_ change: Preferences.Change) {
        if change == .size {
            bar.music = false
            resize?.cancel()
            zoomed = false
            expanded = prefs.width > 240
            compactItem.state = expanded ? .off : .on
        }
        if change == .display || (change == .behavior && !prefs.follow) {
            if dock.attached != nil {
                dock.requestedDisplay = prefs.preferredDisplay
                dock.display = DockPlacement.current(display:dock.requestedDisplay,browser:true)?.display
                if playerAnimation != nil { resizePiP(animated:false) }
                dock.nextRetry = 0
                hidePiPFrame()
                checkPiP()
            } else { place() }
        }
        if change == .size {
            if dock.attached != nil {
                if dock.element != nil { resizePiP() }
            } else { place(animated:panel.isVisible && prefs.animate) }
        }
        if change == .notePlacement && panel.isVisible {
            if dock.attached != nil { resizePiP() } else { place(animated:true) }
        }
        if change == .animation && !prefs.animate && playerAnimation != nil {
            if dock.attached != nil { resizePiP() } else { place() }
        }
        if change == .appearance && panel.isVisible && playerAnimation == nil { place() }
        applyWindowStyle()
        refresh()
    }

    func applyWindowStyle() {
        let native = dock.attached != nil
        panel.alphaValue = native ? 1 : prefs.opacity
        crown.alphaValue = panel.alphaValue
        panel.ignoresMouseEvents = native || prefs.passThrough
        crown.ignoresMouseEvents = !prefs.buttons
        for window in [panel,crown] {
            var behavior = window.collectionBehavior
            if native || prefs.fullscreen { behavior.insert(.fullScreenAuxiliary) }
            else { behavior.remove(.fullScreenAuxiliary) }
            if window.collectionBehavior != behavior { window.collectionBehavior = behavior }
        }
    }

    func setZoom(_ value:Bool) {
        guard !bar.music, !gestures.manualSize, value != zoomed else { return }
        zoomed = value
        if dock.attached != nil { resizePiP() }
        else { place(animated:prefs.animate) }
        updateStatus()
    }
}
