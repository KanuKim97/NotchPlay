import SwiftUI
import AVFoundation

extension App: NSPopoverDelegate {
    func installQuickPanel() {
        quickPanel.behavior = .transient
        quickPanel.delegate = self
        status.button?.target = self
        status.button?.action = #selector(openStatus)
        status.button?.sendAction(on:[.leftMouseUp,.rightMouseUp])
    }

    @objc func openStatus() {
        guard let button = status.button else { return }
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            quickPanel.close()
            statusMenu.popUp(positioning:nil,at:NSPoint(x:0,y:button.bounds.maxY),in:button)
        } else if quickPanel.isShown {
            quickPanel.performClose(nil)
        } else {
            prefs.syncSystem()
            accessItem.isHidden = prefs.permission
            refresh()
            quickPanel.contentViewController = NSHostingController(rootView:QuickPanel(prefs:prefs))
            quickPanel.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
            quickPanel.contentViewController?.view.window?.makeKey()
            bar.nextSample = 0
        }
    }

    func popoverDidClose(_ notification: Notification) {
        if !quickPanel.isShown { quickPanel.contentViewController = nil }
    }
}

private struct QuickPanel: View {
    @ObservedObject var prefs: Preferences

    private func run(_ action:(App)->Void) {
        guard let app = prefs.owner else { return }
        app.quickPanel.close()
        action(app)
    }

    private func icon(_ title:String,_ symbol:String,selected:Bool = false,action:@escaping ()->Void) -> some View {
        Button(action:action) {
            Image(systemName:symbol).font(.system(size:15,weight:.medium))
                .frame(width:32,height:32)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(selected ? Color.accentColor : Color.primary.opacity(0.065),in:Circle())
        }.buttonStyle(.plain).help(title).accessibilityLabel(title)
    }

    private func source(_ title:String,_ symbol:String,_ action:@escaping (App)->Void) -> some View {
        Button { run(action) } label: {
            VStack(spacing:7) {
                Image(systemName:symbol).font(.system(size:17)).foregroundStyle(Color.accentColor).frame(height:20)
                Text(title).font(.callout)
            }.frame(maxWidth:.infinity).frame(height:63)
             .background(.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:11))
        }.buttonStyle(.plain).accessibilityLabel(title)
    }

    private func clock(_ seconds:Double) -> String {
        String(format:"%d:%02d",Int(seconds)/60,Int(seconds)%60)
    }

    @ViewBuilder private func transport(_ app:App) -> some View {
        let native = app.dock.attached != nil
        let media = app.bar.media
        let visible = app.panel.isVisible
        let playing = native ? media.playing : app.mirroring ? !app.mirror.frozen :
            app.tube.map { [1,3].contains($0.state) } ?? (app.player.rate != 0)
        let muted = native ? media.muted : app.player.isMuted
        let time = app.bar.timeline.playback
        VStack(spacing:12) {
            HStack {
                Image(systemName:visible ? "pip.fill" : "pip").foregroundStyle(Color.accentColor)
                VStack(alignment:.leading,spacing:3) {
                    if let window = app.dock.attached, !app.dock.userHidden {
                        let name = NSRunningApplication(processIdentifier:window.pid)?.localizedName ?? "브라우저"
                        Text(app.bar.music ? "\(name) PiP · 음악 모드" : "\(name) PiP")
                            .font(.callout.weight(.semibold))
                        let size = "\(Int(window.videoSize.width)) × \(Int(window.videoSize.height)) pt"
                        Text(prefs.displayName.isEmpty ? size : "\(size) · \(prefs.displayName)")
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    } else {
                        Text(prefs.active).font(.callout.weight(.medium))
                    }
                }.fixedSize(horizontal:false,vertical:true).layoutPriority(1)
                Spacer()
                if visible || native || app.tube != nil || app.player.currentItem != nil {
                    icon(visible ? "플레이어 숨기기" : "플레이어 표시",visible ? "eye" : "eye.slash") { app.showHide() }
                }
            }
            if visible {
                HStack(spacing:16) {
                    icon("음악 모드","music.note",selected:app.bar.music) { app.toggleMusic() }
                        .disabled(!app.musicItem.isEnabled)
                    icon(native ? "뒤로" : "5초 뒤로",native ? "gobackward" : "gobackward.5") { app.mediaSkip(app.bar.back) }
                        .disabled(app.mirroring || (native && !media.supports(.back)))
                    icon(playing == true ? "일시 정지" : "재생",playing == true ? "pause.fill" : playing == false ? "play.fill" : "playpause.fill",selected:true) {
                        if native { app.mediaPlay() } else { app.toggle() }
                    }.disabled(native ? !media.supports(.play) : !app.controlItem.isEnabled)
                    icon(native ? "앞으로" : "5초 앞으로",native ? "goforward" : "goforward.5") { app.mediaSkip(app.bar.forward) }
                        .disabled(app.mirroring || (native && !media.supports(.forward)))
                    if app.mirroring || app.tube != nil {
                        icon(app.secondary.title,app.mirroring ? "stop.fill" : "safari") { run { $0.sound() } }
                    } else {
                        icon(muted == true ? "음소거 해제" : "음소거",muted == true ? "speaker.slash.fill" : "speaker.wave.2.fill") {
                            if native { app.mediaMute() } else { app.sound() }
                        }.disabled(native && !media.supports(.mute))
                    }
                }
                if let time {
                    HStack {
                        Text(clock(time.current))
                        ProgressView(value:time.fraction).progressViewStyle(.linear)
                        Text(clock(time.duration))
                    }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            } else if !native && app.tube == nil && app.player.currentItem == nil {
                Button("테스트 영상 재생") { app.demo() }.buttonStyle(.link)
            }
        }.padding(12).background(Color.accentColor.opacity(0.09),in:RoundedRectangle(cornerRadius:14))
    }

    var body: some View {
        VStack(spacing:14) {
            HStack {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:32,height:32)
                Text("NotchPlay").font(.headline)
                Spacer()
                icon("설정","gearshape") { run { $0.openPreferences() } }
                Menu {
                    Button("브라우저 연결 설정…") { run { $0.setupBrowser() } }
                    Button("창 미러링…") { run { $0.pickWindow() } }
                    Button("테스트 영상 재생") { run { $0.demo() } }
                    if prefs.owner?.dock.attached != nil {
                        Button("브라우저 PiP 분리") { run { $0.releasePiP() } }
                    }
                    Divider()
                    Button("시작 가이드…") { run { $0.openGuide() } }
                    Button("NotchPlay 종료") { run { $0.quit() } }
                } label: { Image(systemName:"ellipsis.circle").font(.title2) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("더 보기")
            }
            if let app = prefs.owner {
                TimelineView(.periodic(from:.now,by:0.5)) { _ in transport(app) }
            }
            HStack(spacing:8) {
                source("동영상","folder") { $0.choose() }
                source("YouTube","play.rectangle") { $0.enterLink() }
                source("PiP 연결","pip.enter") { $0.connectPiP() }
            }
            Divider()
            Toggle("브라우저 PiP 자동 부착",isOn:Binding(get:{prefs.automatic},set:{ value in
                if value != prefs.automatic {
                    if value && !prefs.permission { run { $0.prefs.selectedTab = 2; $0.openPreferences() } }
                    else { prefs.owner?.toggleAutoDock() }
                }
            })).toggleStyle(.switch).controlSize(.small)
            Picker("기본 너비",selection:$prefs.width) {
                ForEach(Preferences.widths,id:\.self) { Text("\($0)").tag($0) }
            }.pickerStyle(.segmented).help("기본 너비 (pt)")
        }.padding(16).frame(width:332).fixedSize(horizontal:false,vertical:true)
    }
}
