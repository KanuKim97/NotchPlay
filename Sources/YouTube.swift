import WebKit

@MainActor final class Tube: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    let view: WKWebView
    var state = -1
    var time: PlaybackTime?
    var update: () -> Void = {}
    let link: YouTubeLink
    var autoStart: Bool
    init(_ link: YouTubeLink, request: Handoff? = nil) {
        autoStart = request?.play ?? false
        var settings = ""
        if let request {
            settings = """
            p.setVolume(\(request.volume));
            if (\(request.muted)) p.mute(); else p.unMute();
            if (p.getAvailablePlaybackRates().includes(\(request.rate))) p.setPlaybackRate(\(request.rate));
            """
        }
        self.link = link
        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = []
        view = WKWebView(frame: .zero, configuration: config)
        super.init()
        view.navigationDelegate = self
        view.underPageBackgroundColor = .black
        config.userContentController.add(self, name:"events")
        let origin = "https://" + (Bundle.main.bundleIdentifier ?? "local.notchplay.desktop")
        let html = """
        <!doctype html><meta name="viewport" content="width=device-width,initial-scale=1">
        <style>body,html,#player{width:100%;height:100%;margin:0;background:black;color:white;overflow:hidden}
        body{display:grid;place-items:center;font:14px system-ui}</style>
        <div id="player"></div><script>
        const send=n=>window.webkit.messageHandlers.events.postMessage(n);
        let p,ready=false;
        function fail(n){
          if(ready && n===0)return;
          document.body.textContent='재생할 수 없습니다 ('+n+'). 메뉴에서 YouTube로 열어 주세요.';
          send(-9);
        }
        setTimeout(()=>fail(0),18000);
        setInterval(()=>{ if(ready && p.getDuration) send([p.getCurrentTime(),p.getDuration()]); },500);
        function onYouTubeIframeAPIReady(){
          p=new YT.Player('player',{videoId:'\(link.id)',width:'100%',height:'100%',
            playerVars:{origin:'\(origin)',playsinline:1,controls:1,fs:0,start:\(link.start)},
            events:{onReady:e=>{ready=true;\(settings)send(5)},onStateChange:e=>send(e.data),onError:e=>fail(e.data)}});
        }
        </script><script src="https://www.youtube.com/iframe_api"></script>
        """
        view.loadHTMLString(html, baseURL: URL(string: origin + "/"))
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame else { return }
        if let times = message.body as? [Double], times.count == 2 {
            time = PlaybackTime(times[0],times[1])
            return
        }
        guard let n = message.body as? Int else { return }
        state = n
        if n == 5 && autoStart {
            autoStart = false
            play(true)
        }
        if n == -9 { autoStart = false }
        update()
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        if action.targetFrame?.isMainFrame == true && action.navigationType == .linkActivated {
            decisionHandler(.cancel)
            if let url = action.request.url, url.scheme == "https" { NSWorkspace.shared.open(url) }
        } else { decisionHandler(.allow) }
    }
    func skip(_ seconds:Int) {
        view.evaluateJavaScript("if (ready) p.seekTo(Math.max(0,p.getCurrentTime()+\(seconds)),true)",completionHandler:nil)
    }
    func play(_ playing: Bool) {
        view.evaluateJavaScript(playing ? "p?.playVideo?.()" : "p?.pauseVideo?.()",completionHandler:nil)
    }
    func position() async -> Int {
        let t = try? await view.evaluateJavaScript("p?.getCurrentTime?.()") as? Double
        guard let t, t.isFinite, t > 0, t < 864000 else { return link.start }
        return Int(t)
    }
    func close() {
        view.configuration.userContentController.removeScriptMessageHandler(forName:"events")
        view.stopLoading()
        view.removeFromSuperview()
        view.loadHTMLString("", baseURL:nil)
    }
}
