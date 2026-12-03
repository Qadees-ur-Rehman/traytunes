import AppKit

/// Menu bar icon: animated equalizer bars while playing, plus an optional scrolling song title.
@MainActor
final class StatusIcon {
    private let item: NSStatusItem
    private var timer: Timer?
    private var phase = 0.0
    private var playing = false
    private var fullTitle = ""
    private var marquee = 0
    private var ticks = 0
    private let maxChars = 22
    private static let idle: [CGFloat] = [0.35, 0.65, 0.45, 0.25]
    private static let speeds = [2.6, 3.7, 3.1, 4.3]

    init(item: NSStatusItem) {
        self.item = item
        item.button?.imagePosition = .imageLeading
        item.button?.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        draw(Self.idle)
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshTitle() }
        }
    }

    func setPlaying(_ p: Bool) {
        guard p != playing else { return }
        playing = p
        timer?.invalidate()
        timer = nil
        if p {
            timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
        } else {
            draw(Self.idle)
        }
        refreshTitle()
    }

    func setTrack(_ title: String) {
        fullTitle = title
        marquee = 0
        refreshTitle()
    }

    private func tick() {
        phase += 0.15
        ticks += 1
        let levels = (0..<4).map { i -> CGFloat in
            let wave = abs(sin(phase * Self.speeds[i] + Double(i) * 1.3))
            return CGFloat(0.2 + 0.8 * wave * Double.random(in: 0.75...1))
        }
        draw(levels)
        if ticks % 2 == 0 {
            marquee += 1
            refreshTitle()
        }
    }

    private func draw(_ levels: [CGFloat]) {
        let img = NSImage(size: NSSize(width: 18, height: 16), flipped: false) { rect in
            NSColor.black.setFill()
            let w: CGFloat = 3, gap: CGFloat = 1.5
            let total = CGFloat(levels.count) * w + CGFloat(levels.count - 1) * gap
            var x = (rect.width - total) / 2
            for l in levels {
                let h = max(2, l * (rect.height - 2))
                NSBezierPath(roundedRect: NSRect(x: x, y: 1, width: w, height: h), xRadius: 1, yRadius: 1).fill()
                x += w + gap
            }
            return true
        }
        img.isTemplate = true // adapts to light/dark menu bar
        item.button?.image = img
    }

    private func refreshTitle() {
        guard let b = item.button else { return }
        let text = titleText()
        if b.title != text { b.title = text } // avoid needless menu bar relayouts
    }

    private func titleText() -> String {
        let show = UserDefaults.standard.object(forKey: "showTitle") as? Bool ?? true
        guard show, !fullTitle.isEmpty else { return "" }
        if fullTitle.count <= maxChars { return " " + fullTitle }
        if !playing { return " " + fullTitle.prefix(maxChars - 1) + "…" }
        let loop = Array(fullTitle + "   •   ")
        let start = marquee % loop.count
        return " " + String((0..<maxChars).map { loop[(start + $0) % loop.count] })
    }
}
