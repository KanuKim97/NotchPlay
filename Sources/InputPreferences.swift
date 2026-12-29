import SwiftUI

struct ShortcutPreferences: View {
    @ObservedObject var inputs:InputSettings
    var body:some View {
        Section {
            ForEach(PlayerCommand.allCases,id:\.self) { command in
                HStack {
                    Text(command.title)
                    Spacer()
                    if inputs.failed.contains(command) {
                        Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange)
                            .help("사용 중인 단축키입니다. 다른 조합을 선택하세요.")
                    }
                    let recording = inputs.recording == command
                    Button { inputs.record(command) } label: {
                        Text(recording ? "키 조합 입력…" : inputs.shortcuts[command]?.label ?? "단축키 추가")
                            .frame(width:108).foregroundStyle(recording ? Color.accentColor : Color.primary)
                    }.accessibilityLabel("\(command.title) 단축키")
                    Button { inputs.assign(nil,to:command) } label: {
                        Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary)
                    }.buttonStyle(.plain).help("단축키 삭제").accessibilityLabel("\(command.title) 단축키 삭제")
                        .disabled(inputs.shortcuts[command] == nil)
                }
            }
        } header: {
            HStack {
                Text("전역 단축키")
                Spacer()
                Button("기본값 복원") { inputs.restoreShortcuts() }.controlSize(.small)
            }
        }
        .onDisappear { inputs.endRecording() }
        .onReceive(NotificationCenter.default.publisher(for:NSWindow.didResignKeyNotification)) { note in
            if let window = note.object as? NSWindow, window === inputs.owner?.preferencesWindow { inputs.endRecording() }
        }
    }
}

struct ShortcutHint:View {
    @ObservedObject var inputs:InputSettings
    var body:some View {
        HStack(spacing:6) {
            Image(systemName:inputs.error == nil ? "keyboard" : "exclamationmark.triangle.fill")
            Text(inputs.error ?? (inputs.recording == nil
                ? "단축키를 클릭한 뒤 키 조합을 누르세요. 다른 앱에서도 동작합니다."
                : "⌃, ⌥, ⌘ 중 하나와 키를 함께 누르세요. Esc 취소 · Delete 삭제"))
                .lineLimit(2)
            Spacer()
        }
        .font(.callout)
        .foregroundStyle(inputs.error == nil ? Color.secondary : Color.red)
        .padding(.horizontal,20).frame(height:40)
    }
}

struct GesturePreferences:View {
    @ObservedObject var inputs:InputSettings
    var body:some View {
        Section {
            Picker("더블 클릭",selection:$inputs.gestures.doubleClick) {
                ForEach(GestureAction.allCases,id:\.self) { Text($0.title).tag($0) }
            }
            Picker("우클릭",selection:$inputs.gestures.rightClick) {
                ForEach(GestureAction.allCases,id:\.self) { Text($0.title).tag($0) }
            }
            Picker("세로 스크롤",selection:$inputs.gestures.scroll) {
                ForEach(AxisAction.allCases,id:\.self) { Text($0.title).tag($0) }
            }
            Picker("두 손가락 핀치",selection:$inputs.gestures.pinch) {
                ForEach(AxisAction.allCases,id:\.self) { Text($0.title).tag($0) }
            }
        } header: {
            HStack {
                Text("마우스 및 트랙패드")
                Spacer()
                Button("기본값 복원") { inputs.gestures = GestureSettings() }.controlSize(.small)
            }
        } footer: {
            Text("로컬 영상이나 노치 바의 빈 곳에서 사용하세요. 크기는 설정된 너비 단계에 맞춰 조절됩니다.")
        }
        Section {
            Picker("영상 위에서 누를 키",selection:$inputs.gestures.modifier) {
                ForEach(GestureModifier.allCases,id:\.self) { Text($0.title).tag($0) }
            }
        } header: { Text("브라우저 PiP 및 YouTube") }
        footer: { Text("선택한 키를 누른 채 영상 위에서 제스처를 사용하세요. 키를 놓으면 브라우저의 재생 버튼과 드래그를 그대로 사용할 수 있습니다.") }
        Section {
            Toggle("스크롤 방향 반전",isOn:$inputs.gestures.reverseScroll).disabled(inputs.gestures.scroll == .none)
            LabeledContent("스크롤 및 핀치 감도") {
                Slider(value:$inputs.gestures.sensitivity,in:0.5...2,step:0.25).frame(width:152)
                Text(inputs.gestures.sensitivity,format:.percent).monospacedDigit().frame(width:46)
            }
        }
    }
}
