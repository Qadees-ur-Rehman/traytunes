import AppKit
import IOKit.ps

/// While media plays, WebKit (like Safari or Spotify) holds a "prevent idle sleep" assertion.
/// To let the Mac still sleep on its normal schedule, we pause playback once the user has been
/// idle for as long as the system's own sleep setting (System Settings → Battery / Energy).
/// Pausing makes WebKit release the assertion, and macOS then sleeps normally.
/// Lid-close and Apple menu → Sleep are never blocked in the first place.
@MainActor
final class SleepGuard {
    private let player: Player
    private var timer: Timer?
    private var minutesBySource: [String: Int] = [:]
    private var lastRead = Date.distantPast

    static var enabled: Bool { UserDefaults.standard.object(forKey: "allowSleep") as? Bool ?? true }

    init(player: Player) {
        self.player = player
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        timer?.tolerance = 5
        let src = Self.powerSource()
        NSLog("TrayTunes SleepGuard: on %@, Mac sleeps after %d min idle (0 = never)", src, idleSleepMinutes() ?? -1)
    }

    private func check() {
        guard Self.enabled, player.isPlaying,
              let minutes = idleSleepMinutes(), minutes > 0 else { return }
        let anyInput = CGEventType(rawValue: ~0)!
        let idle = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: anyInput)
        if idle >= Double(minutes * 60) {
            NSLog("TrayTunes SleepGuard: idle %.0fs ≥ %d min — pausing so the Mac can sleep", idle, minutes)
            player.pause()
        }
    }

    /// The system's idle-sleep time for the current power source, in minutes (0 = never).
    private func idleSleepMinutes() -> Int? {
        if Date().timeIntervalSince(lastRead) > 60 {
            minutesBySource = Self.readSleepSettings()
            lastRead = Date()
        }
        return minutesBySource[Self.powerSource()]
    }

    /// "AC Power", "Battery Power" or "UPS Power".
    static func powerSource() -> String {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        return IOPSGetProvidingPowerSourceType(info).takeUnretainedValue() as String
    }

    /// Parses `pmset -g custom` (the configured values — `pmset -g` shows 0 while sleep is being prevented).
    /// The Mac never system-sleeps before the display does, so the effective time is max(sleep, displaysleep).
    static func readSleepSettings() -> [String: Int] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        p.arguments = ["-g", "custom"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return [:] }
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()

        var result: [String: Int] = [:]
        var section = "", sleep = 0, display = 0
        func flush() {
            guard !section.isEmpty else { return }
            result[section] = sleep == 0 ? 0 : max(sleep, display)
        }
        for line in text.split(separator: "\n") {
            if line.hasSuffix(":") {
                flush()
                section = String(line.dropLast()); sleep = 0; display = 0
                continue
            }
            let parts = line.split(separator: " ")
            guard parts.count >= 2, let v = Int(parts[1]) else { continue }
            if parts[0] == "sleep" { sleep = v }
            if parts[0] == "displaysleep" { display = v }
        }
        flush()
        return result
    }
}
