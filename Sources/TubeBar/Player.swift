import AppKit
import WebKit

/// Hosts the real YouTube / YouTube Music site in a WKWebView and drives it with JavaScript.
@MainActor
final class Player: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    @Published private(set) var title = "Nothing playing"
    @Published private(set) var artist = ""
    @Published private(set) var artworkURL: URL?
    @Published private(set) var isPlaying = false
    @Published private(set) var hasMedia = false
    @Published private(set) var position: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var volume: Double = 1
    @Published private(set) var sleepEnd: Date?

    /// Live playback time (not @Published, so it doesn't redraw SwiftUI twice a second).
    private(set) var currentTime: Double = 0
    /// True while the control panel is open; only then do we publish fast-changing values.
    var uiVisible = false {
        didSet { if uiVisible { position = currentTime } }
    }
    private var pollCount = 0

    var onPlayingChanged: ((Bool) -> Void)?
    var onTrackChanged: ((String, String) -> Void)?
    var onTick: (() -> Void)?

    let webView: WKWebView
    let window: NSWindow

    private var pollTimer: Timer?
    private var trackKey = ""
    private var activity: NSObjectProtocol?
    private var lastSavedURL = ""
    /// Saved page may autoplay on launch — keep it paused until the user does something.
    private var holdAutoplay = true

    private var adRules: WKContentRuleList?

    static let home = URL(string: "https://www.youtube.com")!
    static let safariUA =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Safari/605.1.15"

    override init() {
        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = []

        let frame = NSRect(x: 0, y: 0, width: 1100, height: 750)
        webView = WKWebView(frame: frame, configuration: config)
        webView.customUserAgent = Self.safariUA
        webView.allowsBackForwardNavigationGestures = true

        window = NSWindow(contentRect: frame,
                          styleMask: [.titled, .closable, .resizable, .miniaturizable],
                          backing: .buffered, defer: false)
        super.init()

        window.title = "TubeBar"
        window.contentView = webView
        window.isReleasedWhenClosed = false
        window.center()
        window.setFrameAutosaveName("TubeBarBrowser")
        webView.navigationDelegate = self
        webView.uiDelegate = self
        window.delegate = self
    }

    // Nobody sees the video while the window is hidden, so stream the lowest video quality
    // (audio quality is unaffected) — saves CPU/GPU, battery and bandwidth.
    func windowWillClose(_ notification: Notification) { js("__tb.setLowQuality(true)") }
    func windowDidMiniaturize(_ notification: Notification) { js("__tb.setLowQuality(true)") }
    func windowDidDeminiaturize(_ notification: Notification) { js("__tb.setLowQuality(false)") }

    func start() {
        Task {
            await installScripts()
            let saved = UserDefaults.standard.string(forKey: "lastURL").flatMap(URL.init(string:))
            webView.load(URLRequest(url: saved ?? Self.home))
            pollTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.poll() }
            }
        }
    }

    /// Turn ad blocking on/off; reloads the page so it takes effect.
    func setAdBlock(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: "blockAds")
        Task {
            await installScripts()
            webView.reload()
        }
    }

    private func installScripts() async {
        let ucc = webView.configuration.userContentController
        ucc.removeAllUserScripts()
        ucc.removeAllContentRuleLists()
        ucc.addUserScript(WKUserScript(source: Self.bridgeJS, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        guard AdBlock.enabled else { return }
        ucc.addUserScript(WKUserScript(source: AdBlock.script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        if adRules == nil {
            adRules = try? await WKContentRuleListStore.default()
                .compileContentRuleList(forIdentifier: "TubeBarAds", encodedContentRuleList: AdBlock.rules)
        }
        if let adRules { ucc.add(adRules) }
    }

    // MARK: - Controls

    func togglePlay() {
        guard hasMedia else { showWindow(); return }
        isPlaying ? pause() : play()
    }
    func play() { userActed(); js("__tb.play()"); setPlaying(true) }
    func pause() { userActed(); js("__tb.pause()"); setPlaying(false) }
    func next() { userActed(); js("__tb.next()") }
    func previous() { userActed(); js("__tb.prev()") }
    func seek(to t: Double) { position = t; currentTime = t; js("__tb.seek(\(t))") }
    func setVolume(_ v: Double) { volume = v; js("__tb.volume(\(v))") }

    func setSleepTimer(minutes: Int?) {
        sleepEnd = minutes.map { Date().addingTimeInterval(Double($0) * 60) }
    }

    func showWindow() {
        userActed()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        js("__tb.setLowQuality(false)")
    }

    /// Accepts a YouTube / YT Music link, or plain text which becomes a YouTube search.
    func load(_ input: String) {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return }
        userActed()
        if let u = URL(string: s), let host = u.host?.lowercased(),
           host.hasSuffix("youtube.com") || host == "youtu.be" {
            webView.load(URLRequest(url: Self.playable(u)))
        } else {
            var c = URLComponents(string: "https://www.youtube.com/results")!
            c.queryItems = [URLQueryItem(name: "search_query", value: s)]
            webView.load(URLRequest(url: c.url!))
            showWindow() // search results need a click to pick something
        }
    }

    /// A bare playlist page doesn't start playing — turn it into a "watch" URL that does.
    static func playable(_ u: URL) -> URL {
        guard u.path == "/playlist",
              let list = URLComponents(url: u, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "list" })?.value
        else { return u }
        let host = u.host?.lowercased() == "music.youtube.com" ? "music.youtube.com" : "www.youtube.com"
        var m = URLComponents(string: "https://\(host)/watch")!
        m.queryItems = [URLQueryItem(name: "list", value: list)]
        return m.url!
    }

    // MARK: - Polling page state

    private func poll() {
        pollCount += 1
        // Panel closed: once a second is plenty. Panel open: twice a second for a smooth seek bar.
        guard uiVisible || pollCount % 2 == 0 else { return }
        webView.evaluateJavaScript("window.__tb ? window.__tb.state() : null") { [weak self] result, _ in
            MainActor.assumeIsolated {
                guard let self, let d = result as? [String: Any] else { return }
                self.apply(d)
            }
        }
        if let end = sleepEnd, Date() >= end {
            sleepEnd = nil
            pause()
        }
        if let url = webView.url, Self.isYouTube(url) {
            let u = url.absoluteString
            if u != lastSavedURL {
                lastSavedURL = u
                UserDefaults.standard.set(u, forKey: "lastURL")
            }
        }
    }

    private func apply(_ d: [String: Any]) {
        let media = d["hasVideo"] as? Bool ?? false
        let playing = d["playing"] as? Bool ?? false

        if playing && holdAutoplay {
            js("__tb.pause()")
            return
        }
        if media != hasMedia { hasMedia = media }
        setPlaying(playing)

        // Only assign @Published values when they change — every assignment redraws the UI.
        currentTime = d["time"] as? Double ?? 0
        if uiVisible { position = currentTime }
        let dur = d["dur"] as? Double ?? 0
        if dur != duration { duration = dur }
        let vol = d["vol"] as? Double ?? volume
        if abs(vol - volume) > 0.005 { volume = vol }

        let t = (d["title"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        let a = d["artist"] as? String ?? ""
        let newTitle = media && !t.isEmpty ? t : "Nothing playing"
        let newArtist = media ? a : ""
        let art = (d["art"] as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
        if art != artworkURL { artworkURL = art }

        let key = newTitle + "|" + newArtist
        if key != trackKey {
            trackKey = key
            title = newTitle
            artist = newArtist
            if media { onTrackChanged?(newTitle, newArtist) }
        }
        onTick?()
    }

    private func setPlaying(_ p: Bool) {
        guard p != isPlaying else { return }
        isPlaying = p
        if p {
            // Keep App Nap away while playing, but still let the Mac go to sleep.
            activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep, reason: "Playing music")
        } else if let a = activity {
            ProcessInfo.processInfo.endActivity(a)
            activity = nil
        }
        onPlayingChanged?(p)
    }

    private func userActed() { holdAutoplay = false }

    private func js(_ s: String) {
        webView.evaluateJavaScript("window.__tb && \(s)", completionHandler: nil)
    }

    static func isYouTube(_ url: URL) -> Bool {
        guard let h = url.host?.lowercased() else { return false }
        return h == "youtube.com" || h.hasSuffix(".youtube.com")
    }

    func goHome() {
        userActed()
        webView.load(URLRequest(url: Self.home))
    }

    // MARK: - WKNavigationDelegate

    /// Google sometimes inserts an optional interstitial after sign-in (gds.google.com) that renders
    /// blank in an embedded browser. Skip straight to where it was going to send us.
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url,
              url.host?.lowercased() == "gds.google.com",
              let next = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "continue" })?.value,
              let nextURL = URL(string: next)
        else { return .allow }
        webView.load(URLRequest(url: nextURL))
        return .cancel
    }

    // MARK: - WKUIDelegate: open target=_blank links (e.g. Google sign-in) in the same view

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
        return nil
    }

    // MARK: - Page bridge

    static let bridgeJS = #"""
    (function () {
      if (window.__tb || !/(^|\.)youtube\.com$/.test(location.hostname)) return;
      const q = (s) => document.querySelector(s);
      const video = () => q('#movie_player video') || q('video.html5-main-video') || q('video');
      const ytPlayer = () => document.getElementById('movie_player');
      const click = (sels) => { for (const s of sels) { const b = q(s); if (b) { b.click(); return true; } } return false; };
      window.__tb = {
        lowQ: true, // the window starts hidden
        setLowQuality(on) { this.lowQ = on; this.applyQuality(true); },
        applyQuality(force) {
          const p = ytPlayer();
          if (!p || !p.setPlaybackQualityRange || !p.getPlaybackQuality) return;
          if (this.lowQ) {
            if (force || p.getPlaybackQuality() !== 'tiny') p.setPlaybackQualityRange('tiny', 'tiny');
          } else if (force) {
            p.setPlaybackQualityRange('tiny', 'highres'); // back to automatic
          }
        },
        play()  { const v = video(); if (v) v.play(); },
        pause() { const v = video(); if (v) v.pause(); },
        next() {
          if (click(['ytmusic-player-bar .next-button', '.ytp-next-button'])) return;
          const p = ytPlayer(); if (p && p.nextVideo) p.nextVideo();
        },
        prev() {
          const v = video();
          if (v && v.currentTime > 3) { v.currentTime = 0; return; }
          if (click(['ytmusic-player-bar .previous-button', '.ytp-prev-button'])) return;
          if (v) v.currentTime = 0;
        },
        seek(t) {
          const p = ytPlayer();
          if (p && p.seekTo) p.seekTo(t, true); else { const v = video(); if (v) v.currentTime = t; }
        },
        volume(x) {
          const p = ytPlayer();
          if (p && p.setVolume) { p.setVolume(Math.round(x * 100)); if (p.unMute) p.unMute(); }
          else { const v = video(); if (v) v.volume = x; }
        },
        state() {
          try { this.applyQuality(false); } catch (e) {} // each new video resets quality
          const v = video();
          const m = navigator.mediaSession && navigator.mediaSession.metadata;
          let art = '';
          if (m && m.artwork && m.artwork.length) art = m.artwork[m.artwork.length - 1].src;
          const p = ytPlayer();
          const vol = p && p.getVolume ? p.getVolume() / 100 : (v ? v.volume : 1);
          return {
            hasVideo: !!(v && v.src),
            title: (m && m.title) ? m.title : (document.title || '').replace(/ - YouTube( Music)?$/, ''),
            artist: (m && m.artist) ? m.artist : '',
            art: art,
            playing: !!(v && !v.paused && !v.ended),
            time: v ? (v.currentTime || 0) : 0,
            dur: (v && isFinite(v.duration)) ? v.duration : 0,
            vol: vol
          };
        }
      };
    })();
    """#
}
