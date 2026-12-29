import AppKit
import AVFoundation
import UniformTypeIdentifiers

// Keep the top strip flush with the display edge.
final class CrownPanel: NSPanel {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

final class Crown: NSView {
    static let radius: CGFloat = 20
    var rounding: CGFloat = 0 {
        didSet { if oldValue != rounding { needsDisplay = true } }
    }
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        let w = bounds.width, h = bounds.height, r = Self.radius
        // Flare into the menu bar at the notch, round inward below a note.
        let edge = 2*r*rounding
        let k = r * 0.55228475
        let path = NSBezierPath()
        path.move(to: NSPoint(x: edge, y: h))
        path.curve(to: NSPoint(x: r, y: h-r),
                   controlPoint1: NSPoint(x: edge + (1-2*rounding)*k, y: h),
                   controlPoint2: NSPoint(x: r, y: h-r+k))
        path.line(to: NSPoint(x: r, y: 0))
        path.line(to: NSPoint(x: w-r, y: 0))
        path.line(to: NSPoint(x: w-r, y: h-r))
        path.curve(to: NSPoint(x: w-edge, y: h),
                   controlPoint1: NSPoint(x: w-r, y: h-r+k),
                   controlPoint2: NSPoint(x: w-edge-(1-2*rounding)*k, y: h))
        path.close()
        NSColor.black.setFill()
        path.fill()
    }
}

final class Surface: NSView {
    weak var embedded: NSView? { didSet { needsLayout = true } }
    weak var preview: CALayer? { didSet { needsLayout = true } }
    var link: (String) -> Void = { _ in }
    let video = AVPlayerLayer()
    var hover: (Bool) -> Void = { _ in }
    var toggle: () -> Void = {}
    var load: (URL) -> Void = { _ in }
    private var tracking: NSTrackingArea?
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.cornerRadius = 19
        layer?.cornerCurve = .continuous
        layer?.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        layer?.masksToBounds = true
        video.cornerRadius = 13
        video.cornerCurve = .continuous
        video.masksToBounds = true
        video.videoGravity = .resizeAspect
        layer?.addSublayer(video)
        registerForDraggedTypes([.fileURL,.URL,.string])
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        video.frame = bounds.insetBy(dx: 6, dy: 6)
        embedded?.frame = video.frame
        preview?.frame = video.frame
        CATransaction.commit()
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited], owner: self)
        addTrackingArea(area)
        tracking = area
    }
    override func mouseEntered(with event: NSEvent) { hover(true) }
    override func mouseExited(with event: NSEvent) { hover(false) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { toggle() }
    private func file(_ sender: NSDraggingInfo) -> URL? {
        let objects = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: [UTType.movie.identifier]])
        return objects?.first as? URL
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if file(sender) != nil { return .copy }
        return droppedLink(sender) == nil ? [] : .copy
    }
    private func droppedLink(_ sender: NSDraggingInfo) -> String? {
        let pb = sender.draggingPasteboard
        guard let text = pb.string(forType:.URL) ?? pb.string(forType:.string), YouTubeLink(text) != nil else { return nil }
        return text
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if let url = file(sender) { load(url) }
        else if let text = droppedLink(sender) { link(text) }
        else { return false }
        return true
    }
}

@MainActor final class App: NSObject, NSApplicationDelegate {
    let bar = PlayerBar()
    let musicItem = NSMenuItem(title:"음악 모드",action:#selector(toggleMusic),keyEquivalent:"")
    let action = NSButton()
    let audio = NSButton()
    let controlItem = NSMenuItem(title:"재생",action:#selector(toggle),keyEquivalent:" ")
    let secondary = NSMenuItem(title:"음소거",action:#selector(sound),keyEquivalent:"")
    let dock = PiPDock()
    let accessItem = NSMenuItem(title:"손쉬운 사용 권한 요청…",action:#selector(requestAccessibility),keyEquivalent:"")
    let autoItem = NSMenuItem(title:"브라우저 PiP 자동 부착",action:#selector(toggleAutoDock),keyEquivalent:"")
    var pending: Handoff?
    var tube: Tube?
    let mirror = Mirror()
    var mirroring = false
    let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let crown = CrownPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let surface = Surface(frame: .zero)
    let statusMenu = NSMenu()
    let quickPanel = NSPopover()
    let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    var player = AVQueuePlayer()
    var loop: AVPlayerLooper?
    var playerAnimation: PlayerAnimation?
    var resize: Task<Void, Never>?
    var loading: Task<Void, Never>?
    var expanded = true
    let prefs = Preferences()
    let inputs = InputSettings()
    let gestures = PlayerGestures()
    var guideWindow: NSWindow?
    weak var guidePlayer: AVQueuePlayer?
    var preferencesWindow: NSWindow?
    var zoomed = false
    let compactItem = NSMenuItem(title:"작은 화면",action:#selector(toggleCompact),keyEquivalent:"")
    let visibility = NSMenuItem(title: "플레이어 숨기기", action: #selector(showHide), keyEquivalent: "h")
    func applicationDidFinishLaunching(_ notification: Notification) {
        panel.animationBehavior = .none
        crown.animationBehavior = .none
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = surface
        crown.isOpaque = false
        crown.backgroundColor = .clear
        crown.hasShadow = false
        crown.hidesOnDeactivate = false
        crown.ignoresMouseEvents = false
        crown.level = panel.level
        crown.collectionBehavior = panel.collectionBehavior
        let cap = Crown(frame: .zero)
        cap.autoresizingMask = [.width, .height]
        crown.contentView = cap
        let edit = NSMenu()
        let parent = NSMenuItem()
        edit.addItem(parent)
        let commands = NSMenu(title:"편집")
        for (title,selector,key) in [("복사",#selector(NSText.copy(_:)),"c"),("붙여넣기",#selector(NSText.paste(_:)),"v"),("전체 선택",#selector(NSText.selectAll(_:)),"a")] {
            commands.addItem(withTitle:title, action:selector, keyEquivalent:key)
        }
        parent.submenu = commands
        NSApp.mainMenu = edit
        let firstRun = FirstRun.needsGuide(.standard)
        prefs.owner = self
        expanded = prefs.width > 240
        compactItem.state = expanded ? .off : .on
        applyWindowStyle()
        setupControls()
        inputs.start(self)
        gestures.start(self)
        observeWorkspace()
        surface.link = { [weak self] in self?.openLink($0) }
        surface.load = { [weak self] in self?.load($0) }
        surface.toggle = { [weak self] in self?.toggle() }
        surface.hover = { [weak self] in self?.hover($0) }
        status.button?.image = NSImage(systemSymbolName: "play.rectangle.fill", accessibilityDescription: "NotchPlay")
        status.button?.toolTip = "NotchPlay"
        let menu = statusMenu
        menu.autoenablesItems = false
        for item in [
            NSMenuItem(title:"브라우저 연결 설정…",action:#selector(setupBrowser),keyEquivalent:""),
            autoItem, accessItem,
            NSMenuItem(title:"브라우저 PiP 연결…",action:#selector(connectPiP),keyEquivalent:"p"),
            NSMenuItem(title:"YouTube 링크 열기…", action:#selector(enterLink),keyEquivalent:"l"),
            NSMenuItem(title:"창 미러링…", action:#selector(pickWindow),keyEquivalent:"m"),
            NSMenuItem(title: "동영상 열기…", action: #selector(choose), keyEquivalent: "o"),
            NSMenuItem(title: "테스트 영상 재생", action: #selector(demo), keyEquivalent: ""),
            NSMenuItem.separator(),
            controlItem, secondary, compactItem, musicItem,
            visibility, NSMenuItem.separator(),
            NSMenuItem(title:"시작 가이드…", action:#selector(openGuide), keyEquivalent:""),
            NSMenuItem(title:"설정…", action:#selector(openPreferences), keyEquivalent:","),
            NSMenuItem(title: "NotchPlay 종료", action: #selector(quit), keyEquivalent: "q")
        ] {
            item.target = self
            menu.addItem(item)
        }
        accessItem.isHidden = AXIsProcessTrusted()
        installQuickPanel()
        place()
        let auto = UserDefaults.standard.bool(forKey:"autoDock") || CommandLine.arguments.contains("--auto-dock")
        if let request = pending {
            pending = nil
            receiveHandoff(request)
        } else if CommandLine.arguments.contains("--verify") {
            demo()
        } else {
            visibility.title = "플레이어 표시"
            let explicit = ["--settings","--phase2","--auto-dock","--request-accessibility"]
            if firstRun && !CommandLine.arguments.contains(where:explicit.contains) { openGuide() }
        }
        if auto {
            UserDefaults.standard.set(true,forKey:"autoDock")
            startAutoDock()
        }
        if CommandLine.arguments.contains("--settings") { openPreferences() }
        if CommandLine.arguments.contains("--request-accessibility") { requestAccessibility() }
        if CommandLine.arguments.contains("--phase2") { smoke() }
        if CommandLine.arguments.contains("--verify") { verify() }
    }
    var hasNotch = false
    func syncCrown() {
        if hasNotch && panel.isVisible { crown.orderFrontRegardless() }
        else { crown.orderOut(nil) }
    }
    func place(animated: Bool = false) {
        guard let placement = currentPlacement() else { return }
        if let w = dock.attached {
            if playerAnimation == nil { layoutPlayer(video:w.videoSize,placement:placement) }
        } else {
            let video = CGSize(width:playerWidth,height:bar.music && tube == nil ? 0 : playerWidth*9/16)
            transition(to:placement.fitting(video),placement:placement,animated:animated)
        }
    }
    func layoutPlayer(video: CGSize, placement: DockPlacement, rounding: CGFloat? = nil, observedFrame:CGRect? = nil) {
        let top = placement.stripHeight
        (crown.contentView as? Crown)?.rounding = rounding ?? (placement.videoHeightLimit == nil ? 0 : 1)
        layoutBar(width:video.width+12,placement:placement)
        let frame = observedFrame ?? placement.panelFrame(video:video)
        hasNotch = top > 0
        let capFrame = NSRect(x: frame.minX - Crown.radius, y: frame.maxY,
                              width: frame.width + 2 * Crown.radius, height: top)
        panel.setFrame(frame, display:true)
        if hasNotch { crown.setFrame(capFrame,display:true) }
        if crown.isVisible != (hasNotch && panel.isVisible) { syncCrown() }
    }
    @objc func toggleCompact() {
        if bar.music { toggleMusic(); return }
        let small = tube == nil ? 240 : 360
        let large = gestures.lastLarge > small ? gestures.lastLarge : 480
        setManualWidth(Int(playerWidth) <= small ? large : small)
    }
    func hover(_ inside: Bool) {
        guard !bar.music, prefs.hover, dock.attached == nil else { return }
        resize?.cancel()
        resize = Task {
            try? await Task.sleep(for: .milliseconds(inside ? 160 : 480))
            guard !Task.isCancelled, panel.isVisible, dock.attached == nil, prefs.hover else { return }
            setZoom(inside)
        }
    }
    @objc func toggle() {
        if dock.attached != nil {
            if dock.element != nil { toggleCompact() }
            return
        }
        if !panel.isVisible { showHide(); return }
        defer { refresh() }
        if mirroring { mirror.frozen.toggle(); return }
        if let tube { tube.play(![1,3].contains(tube.state)); return }
        if player.rate == 0 { player.play() } else { player.pause() }
    }
    // A file load and a PiP lookup both compete to replace the current source.
    func cancelPendingSource(keepPicker:Bool = false) {
        loading?.cancel()
        loading = nil
        if !keepPicker { mirror.dismissPicker() }
    }
    @objc func showHide() {
        let hiding = dock.attached == nil ? panel.isVisible : !dock.userHidden
        if hiding { cancelPendingSource() }
        if dock.attached != nil { toggleBrowserVisibility(); return }
        if panel.isVisible {
            gestures.reset()
            resize?.cancel()
            if mirroring { reset() }
            tube?.autoStart = false
            tube?.play(false)
            player.pause()
            bar.stop()
            panel.orderOut(nil)
            crown.orderOut(nil)
            zoomed = false
            place()
            visibility.title = "플레이어 표시"
        } else {
            panel.orderFrontRegardless()
            startBar()
            syncCrown()
            if let tube { tube.play(true) }
            else if player.currentItem == nil { demo() }
            else { player.play() }
            visibility.title = "플레이어 숨기기"
        }
        refresh()
    }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func choose() {
        let dialog = NSOpenPanel()
        dialog.allowedContentTypes = [.movie]
        NSApp.activate(ignoringOtherApps: true)
        if dialog.runModal() == .OK, let url = dialog.url { load(url) }
    }
    @objc func demo() { load(Bundle.main.url(forResource: "Sunset", withExtension: "mp4")!) }
    func load(_ url: URL) {
        cancelPendingSource()
        loading = Task {
            guard !Task.isCancelled else { return }
            let asset = AVURLAsset(url: url)
            do {
                let (playable, duration) = try await asset.load(.isPlayable, .duration)
                try Task.checkCancellation()
                let tracks = try await asset.loadTracks(withMediaType: .video)
                guard playable, duration.seconds.isFinite, duration.seconds > 0, !tracks.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
                try Task.checkCancellation()
                loading = nil
                reset()
                player = AVQueuePlayer()
                loop = AVPlayerLooper(player: player, templateItem: AVPlayerItem(asset: asset))
                surface.video.player = player
                player.play()
                reveal()
            } catch {
                guard !Task.isCancelled else { return }
                loading = nil
                let alert = NSAlert()
                alert.messageText = "동영상을 열 수 없습니다"
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        }
    }
    func verify() {
        Task {
            for delay in [2, 3, 9] {
                try? await Task.sleep(for: .seconds(delay))
                let screen = panel.screen
                let report = "screen=\(screen?.localizedName ?? "-") frame=\(screen?.frame ?? .zero) inset=\(screen?.safeAreaInsets.top ?? 0) panel=\(panel.frame) visible=\(panel.occlusionState.contains(.visible)) video=\(surface.video.frame) ready=\(surface.video.isReadyForDisplay) time=\(player.currentTime().seconds) rate=\(player.rate) loops=\(loop?.loopCount ?? -1)\n"
                FileHandle.standardOutput.write(Data(report.utf8))
            }
        }
    }
}
let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.run()
