import WebKit

/// The microphone inside the keyboard. iOS gives a keyboard no microphone of its own, but a web page in it may record: WebKit does that
/// in its own process, with the permission the person gave the Bulbul app. So a page of one pixel records and hands the sound over here.
/// It needs Full Access, and Lockdown Mode switches it off.
/// Learned from github.com/stephancill/ios-keyboard-dictation and github.com/anomalyco/hex (both MIT).
@MainActor final class Capture: NSObject, WKNavigationDelegate, WKUIDelegate {
    enum Event { case started, sound([Int16]), stopped, failed(String) }
    var on: (Event) -> Void = { _ in }

    private let web: WKWebView
    private var loaded = false, wanted = false, take = 0, beat: Timer?

    init(in host: UIView) {
        let c = WKWebViewConfiguration()
        c.allowsInlineMediaPlayback = true
        c.mediaTypesRequiringUserActionForPlayback = []
        c.websiteDataStore = .nonPersistent()
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: c)
        super.init()
        c.userContentController.add(Weak(self), name: "bulbul")
        web.navigationDelegate = self
        web.uiDelegate = self
        web.isUserInteractionEnabled = false
        web.accessibilityElementsHidden = true
        web.alpha = 0.01  // a hidden page is slowed down by iOS
        host.addSubview(web)
        load()
    }

    private func load() { loaded = false; web.loadHTMLString(Self.page, baseURL: URL(string: "https://keyboard.bulbul.invalid/")) }  // pages may only record on https; nothing is fetched

    func start() {
        wanted = true
        take += 1  // what an earlier, cancelled recording still sends is not for this one
        go()
    }

    private func go() {
        guard loaded else { return }
        web.evaluateJavaScript("start(\(take))")
        beat?.invalidate()
        beat = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { _ = self?.web.evaluateJavaScript("beat()") } }
    }

    /// The last sound still arrives, then .stopped.
    func stop() {
        wanted = false
        beat?.invalidate(); beat = nil
        web.evaluateJavaScript("stop()")
    }

    func close() {
        stop()
        on = { _ in }
        web.loadHTMLString("", baseURL: nil)
        web.configuration.userContentController.removeAllScriptMessageHandlers()
        web.removeFromSuperview()
    }

    func webView(_: WKWebView, didFinish _: WKNavigation!) { loaded = true; if wanted { go() } }
    func webViewWebContentProcessDidTerminate(_: WKWebView) {
        beat?.invalidate(); beat = nil
        if wanted { wanted = false; on(.failed("The recorder was closed by iOS. Tap again.")) } else { on(.stopped) }
        load()
    }
    func webView(_: WKWebView, requestMediaCapturePermissionFor _: WKSecurityOrigin, initiatedByFrame _: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        decisionHandler(type == .microphone ? .grant : .deny)
    }

    fileprivate func got(_ m: Any) {
        guard let m = m as? [String: Any], m["of"] as? Int == take else { return }
        switch m["is"] as? String {
        case "started": on(.started)
        case "stopped": on(.stopped)
        case "sound":
            guard let d = (m["data"] as? String).flatMap({ Data(base64Encoded: $0) }), d.count > 1 else { return }
            var x = [Int16](repeating: 0, count: d.count / 2)
            _ = x.withUnsafeMutableBytes { d.copyBytes(to: $0) }
            on(.sound(Sound.to16k(x, from: m["rate"] as? Double ?? 16000)))
        case "failed":
            wanted = false
            beat?.invalidate(); beat = nil
            on(.failed(m["why"] as? String ?? ""))
        default: break
        }
    }

    // `turn` changes with every start and stop: a stop during a slow start lets go of whatever that start opens afterwards.
    static let page = """
    <!doctype html><meta charset="utf-8"><script>
    let turn = 0, take = 0, stream, ctx, node, last = 0, ending = null;
    const say = m => webkit.messageHandlers.bulbul.postMessage(m);
    const beat = () => { last = Date.now(); };
    const free = (s, c) => { if (s) s.getTracks().forEach(t => t.stop()); if (c) c.close().catch(() => {}); };
    async function start(of) {
      const mine = ++turn; let s, c;
      take = of;
      beat();
      try {
        if (!navigator.mediaDevices || typeof AudioContext === "undefined") throw { name: "NoRecorder" };
        s = await navigator.mediaDevices.getUserMedia({ audio: { channelCount: 1, echoCancellation: false, noiseSuppression: false, autoGainControl: false } });
        if (mine !== turn) return free(s);
        try { c = new AudioContext({ sampleRate: 16000 }); } catch (e) { c = new AudioContext(); }
        await c.resume();
        if (mine !== turn) return free(s, c);
        stream = s; ctx = c;
        node = c.createScriptProcessor(c.sampleRate > 24000 ? 4096 : 1024, 1, 1);
        node.onaudioprocess = e => {
          const x = e.inputBuffer.getChannelData(0), p = new Int16Array(x.length);
          for (let i = 0; i < x.length; i++) p[i] = Math.max(-1, Math.min(1, x[i])) * 32767;
          const b = new Uint8Array(p.buffer); let t = "";
          for (let i = 0; i < b.length; i++) t += String.fromCharCode(b[i]);
          say({ is: "sound", of, rate: c.sampleRate, data: btoa(t) });
          if (ending) ending();
        };
        c.createMediaStreamSource(s).connect(node); node.connect(c.destination);
        s.getAudioTracks()[0].onended = () => stop();
        say({ is: "started", of });
      } catch (e) {
        free(s, c);
        if (mine === turn) say({ is: "failed", of, why: e.name || String(e) });
      }
    }
    async function stop() {
      turn++;
      const of = take, s = stream, c = ctx, n = node; stream = ctx = node = null;
      if (n && c.state === "running") await new Promise(r => { ending = r; setTimeout(r, 300); });  // the end of the last word is still in the buffer
      ending = null;
      if (n) { n.onaudioprocess = null; n.disconnect(); }
      free(s, c);
      say({ is: "stopped", of });
    }
    setInterval(() => { if (stream && Date.now() - last > 3000) stop(); }, 500);  // the keyboard is gone: never listen on
    addEventListener("pagehide", () => free(stream, ctx));
    </script>
    """
}

private final class Weak: NSObject, WKScriptMessageHandler {
    weak var to: Capture?
    init(_ to: Capture) { self.to = to }
    func userContentController(_: WKUserContentController, didReceive m: WKScriptMessage) { to?.got(m.body) }
}
