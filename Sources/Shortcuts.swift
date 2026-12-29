import AppKit
import Carbon.HIToolbox

enum PlayerCommand: String, CaseIterable, Codable {
    case visibility, play, compact, music, grow, shrink, back, forward, preferences
    var title: String {
        switch self {
        case .visibility: "플레이어 표시 / 숨기기"
        case .play: "재생 / 일시 정지"
        case .compact: "확대 / 축소"
        case .music: "음악 모드 전환"
        case .grow: "한 단계 크게"
        case .shrink: "한 단계 작게"
        case .back: "뒤로 이동"
        case .forward: "앞으로 이동"
        case .preferences: "설정 열기"
        }
    }
}

struct Shortcut: Codable, Equatable {
    let code: UInt32
    let modifiers: UInt32
    static let names: [UInt32:String] = [
        0:"A",1:"S",2:"D",3:"F",4:"H",5:"G",6:"Z",7:"X",8:"C",9:"V",11:"B",
        12:"Q",13:"W",14:"E",15:"R",16:"Y",17:"T",18:"1",19:"2",20:"3",21:"4",
        22:"6",23:"5",24:"=",25:"9",26:"7",27:"−",28:"8",29:"0",30:"]",31:"O",
        32:"U",33:"[",34:"I",35:"P",36:"↩",37:"L",38:"J",39:"'",40:"K",41:";",
        42:"\\",43:",",44:"/",45:"N",46:"M",47:".",48:"⇥",49:"Space",50:"`",
        122:"F1",120:"F2",99:"F3",118:"F4",96:"F5",97:"F6",98:"F7",100:"F8",
        101:"F9",109:"F10",103:"F11",111:"F12",123:"←",124:"→",125:"↓",126:"↑"
    ]
    static let keys: [(NSEvent.ModifierFlags,Int,String)] = [
        (.control,controlKey,"⌃"),(.option,optionKey,"⌥"),(.shift,shiftKey,"⇧"),(.command,cmdKey,"⌘")
    ]
    init(code:UInt32, flags:NSEvent.ModifierFlags) {
        self.code = code
        modifiers = Self.keys.reduce(0) { $0 | (flags.contains($1.0) ? UInt32($1.1) : 0) }
    }
    var isValid:Bool {
        Self.names[code] != nil && modifiers & UInt32(controlKey | optionKey | cmdKey) != 0
    }
    var label:String {
        Self.keys.filter { modifiers & UInt32($0.1) != 0 }.map { $0.2 }.joined() + (Self.names[code] ?? "?")
    }
}

// Carbon registers only the requested combinations. No global key monitor.
@MainActor final class HotKeys {
    private var handler:EventHandlerRef?
    private var registrations:[PlayerCommand:EventHotKeyRef] = [:]
    private var signature:OSType { 0x4E504C59 } // NPLY
    var pressed: (PlayerCommand) -> Void = { _ in }

    func start() -> Bool {
        if handler != nil { return true }
        var spec = EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(),{ _,event,context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let status = GetEventParameter(event,EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&id)
            guard status == noErr else { return status }
            let keys = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
            return MainActor.assumeIsolated {
                guard id.signature == keys.signature, id.id > 0, Int(id.id) <= PlayerCommand.allCases.count else {
                    return OSStatus(eventNotHandledErr)
                }
                keys.pressed(PlayerCommand.allCases[Int(id.id)-1])
                return noErr
            }
        },1,&spec,Unmanaged.passUnretained(self).toOpaque(),&handler)
        return status == noErr
    }

    func replace(_ command:PlayerCommand, with shortcut:Shortcut?) -> Bool {
        var newKey:EventHotKeyRef?
        if let shortcut {
            guard shortcut.isValid, start(), let index = PlayerCommand.allCases.firstIndex(of:command) else { return false }
            let id = EventHotKeyID(signature:signature,id:UInt32(index+1))
            guard RegisterEventHotKey(shortcut.code,shortcut.modifiers,id,GetApplicationEventTarget(),UInt32(kEventHotKeyExclusive),&newKey) == noErr,
                  newKey != nil else { return false }
        }
        if let old = registrations.removeValue(forKey:command) { UnregisterEventHotKey(old) }
        registrations[command] = newKey
        return true
    }

    func stop() {
        for ref in registrations.values { UnregisterEventHotKey(ref) }
        registrations.removeAll()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }
}

enum GestureAction:String,CaseIterable,Codable {
    case compact, music, play, menu, visibility, none
    var title:String {
        switch self {
        case .compact: PlayerCommand.compact.title
        case .music: PlayerCommand.music.title
        case .play: PlayerCommand.play.title
        case .menu: "빠른 메뉴"
        case .visibility: "플레이어 숨기기"
        case .none: "사용 안 함"
        }
    }
}

enum AxisAction:String,CaseIterable,Codable {
    case size, seek, none
    var title:String {
        switch self {
        case .size: "크기 조절"
        case .seek: "앞뒤 이동"
        case .none: "사용 안 함"
        }
    }
}

enum GestureModifier:String,CaseIterable,Codable {
    case option, shift, command, off
    var title:String {
        switch self {
        case .option: "⌥ Option"
        case .shift: "⇧ Shift"
        case .command: "⌘ Command"
        case .off: "사용 안 함"
        }
    }
    var flag:NSEvent.ModifierFlags {
        switch self {
        case .option: .option
        case .shift: .shift
        case .command: .command
        case .off: []
        }
    }
}

struct GestureSettings: Codable, Equatable {
    var doubleClick:GestureAction = .compact
    var rightClick:GestureAction = .menu
    var scroll:AxisAction = .size
    var pinch:AxisAction = .size
    var modifier:GestureModifier = .option
    var reverseScroll = false
    var sensitivity = 1.0
    var enabled:Bool { doubleClick != .none || rightClick != .none || scroll != .none || pinch != .none }
}

@MainActor final class InputSettings:ObservableObject {
    static let initial:[PlayerCommand:Shortcut] = [.visibility:Shortcut(code:35,flags:[.control,.option,.command])]
    private let defaults: UserDefaults
    private let hotKeys = HotKeys()
    private var monitor:Any?
    weak var owner:App?
    @Published private(set) var shortcuts: [PlayerCommand:Shortcut]
    @Published private(set) var failed = Set<PlayerCommand>()
    @Published private(set) var recording:PlayerCommand?
    @Published var error:String?
    @Published var gestures:GestureSettings {
        didSet {
            defaults.set(try? JSONEncoder().encode(gestures),forKey:"gestureSettings")
            owner?.gestures.reset()
            owner?.updateGesturePanel()
        }
    }

    init(defaults:UserDefaults = .standard) {
        self.defaults = defaults
        let decoder = JSONDecoder()
        shortcuts = defaults.data(forKey:"playerShortcuts").flatMap {try? decoder.decode([PlayerCommand:Shortcut].self,from:$0)} ?? Self.initial
        gestures = defaults.data(forKey:"gestureSettings").flatMap {try? decoder.decode(GestureSettings.self,from:$0)} ?? GestureSettings()
    }

    var needsMediaControls:Bool {
        gestures.enabled || shortcuts.keys.contains { [.play,.back,.forward].contains($0) }
    }

    func start(_ app:App) {
        owner = app
        hotKeys.pressed = { [weak self] command in
            guard let self else { return }
            if let recording, owner?.preferencesWindow?.isKeyWindow == true, let key = shortcuts[command] { assign(key,to:recording) }
            else { owner?.performCommand(command) }
        }
        for (command,shortcut) in shortcuts {
            if !hotKeys.replace(command,with:shortcut) { failed.insert(command) }
        }
    }

    func record(_ command:PlayerCommand) {
        let cancel = recording == command
        endRecording()
        guard !cancel else { return }
        recording = command
        monitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            guard let self, let recording, let target = owner?.preferencesWindow,
                  event.window === target || (event.window == nil && target.isKeyWindow) else { return event }
            if event.isARepeat { return nil }
            switch event.keyCode {
            case 53: endRecording()
            case 51,117: assign(nil,to:recording)
            default: assign(Shortcut(code:UInt32(event.keyCode),flags:event.modifierFlags),to:recording)
            }
            return nil
        }
    }

    func endRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = nil
        error = nil
    }

    func assign(_ key:Shortcut?,to command:PlayerCommand) {
        if let key {
            guard key.isValid else { error = "⌃, ⌥, ⌘ 중 하나와 문자, 숫자 또는 방향키를 함께 누르세요."; return }
            if let duplicate = shortcuts.first(where:{$0.key != command && $0.value == key}) {
                error = "‘\(duplicate.key.title)’에 이미 지정된 단축키입니다."
                return
            }
        }
        if shortcuts[command] != key || failed.contains(command) {
            if owner != nil && !hotKeys.replace(command,with:key) {
                error = "이 조합을 등록할 수 없습니다. 다른 키를 선택하세요."
                return
            }
            failed.remove(command)
            shortcuts[command] = key
            defaults.set(try? JSONEncoder().encode(shortcuts),forKey:"playerShortcuts")
        }
        endRecording()
    }

    func restoreShortcuts() {
        endRecording()
        for command in PlayerCommand.allCases where Self.initial[command] == nil { assign(nil,to:command) }
        for (command,shortcut) in Self.initial { assign(shortcut,to:command) }
    }
    func stop() { endRecording(); hotKeys.stop() }
}
