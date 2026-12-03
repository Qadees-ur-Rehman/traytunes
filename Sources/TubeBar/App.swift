import AppKit
import SwiftUI
import UserNotifications

@main
enum TubeBarMain {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory) // menu bar only, no Dock icon
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private var icon: StatusIcon!
    private var nowPlaying: NowPlaying!
    private var sleepGuard: SleepGuard!
    private let player = Player()
    private let popover = NSPopover()

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        icon = StatusIcon(item: statusItem)
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: PopoverView(player: player))

        nowPlaying = NowPlaying(player: player)
        sleepGuard = SleepGuard(player: player)
        player.onPlayingChanged = { [weak self] playing in
            self?.icon.setPlaying(playing)
            self?.nowPlaying.update(force: true)
        }
        player.onTrackChanged = { [weak self] title, artist in
            self?.icon.setTrack(title)
            self?.nowPlaying.update(force: true)
            self?.notifyTrack(title: title, artist: artist)
        }
        player.onTick = { [weak self] in self?.nowPlaying.update() }

        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert]) { _, _ in }

        player.start()
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            player.togglePlay()
            return
        }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        }
    }

    func popoverWillShow(_ notification: Notification) { player.uiVisible = true }
    func popoverDidClose(_ notification: Notification) { player.uiVisible = false }

    private func notifyTrack(title: String, artist: String) {
        let enabled = UserDefaults.standard.object(forKey: "notifyOnChange") as? Bool ?? true
        guard enabled, player.isPlaying, !popover.isShown else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = artist.isEmpty ? "Now playing" : artist
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "track", content: content, trigger: nil))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner])
    }

    /// Menu-bar-only apps have no menu, so Cmd+C/V/X/A/W wouldn't work without this hidden one.
    private func installMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit TubeBar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)

        NSApp.mainMenu = main
    }
}
