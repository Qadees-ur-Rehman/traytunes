import SwiftUI
import ServiceManagement

struct PopoverView: View {
    @ObservedObject var player: Player
    @AppStorage("showTitle") private var showTitle = true
    @AppStorage("notifyOnChange") private var notifyOnChange = true
    @AppStorage("blockAds") private var blockAds = true
    @AppStorage("allowSleep") private var allowSleep = true
    @State private var input = ""
    @State private var scrubbing = false
    @State private var scrubValue = 0.0
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(spacing: 12) {
            header
            seekBar
            transport
            volumeRow
            Divider()
            HStack {
                TextField("Paste a YouTube link, or search…", text: $input)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(load)
                Button("Play", action: load)
            }
            HStack {
                Button("Open YouTube window") { player.showWindow() }
                Button {
                    player.goHome()
                    player.showWindow()
                } label: { Image(systemName: "house") }
                .help("Go to YouTube home (use if the window gets stuck)")
                Spacer()
                sleepMenu
            }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                Toggle("Block ads", isOn: $blockAds)
                    .onChange(of: blockAds) { on in player.setAdBlock(on) }
                Toggle("Show song title in menu bar", isOn: $showTitle)
                Toggle("Notify when the song changes", isOn: $notifyOnChange)
                Toggle("Let Mac sleep when idle (pauses music)", isOn: $allowSleep)
                    .help("When you've been away as long as your Battery/Energy sleep setting, music pauses so the Mac can sleep.")
                Toggle("Start at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { on in
                        try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                    }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                Text("Right-click the icon to play/pause").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .padding(16)
        .frame(width: 330)
    }

    private var header: some View {
        HStack(spacing: 12) {
            AsyncImage(url: player.artworkURL) { img in
                img.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                RoundedRectangle(cornerRadius: 8).fill(.quaternary)
                    .overlay(Image(systemName: "music.note").font(.title2).foregroundStyle(.secondary))
            }
            .frame(width: 64, height: 64)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(player.title).font(.headline).lineLimit(2)
                if !player.artist.isEmpty {
                    Text(player.artist).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var seekBar: some View {
        VStack(spacing: 2) {
            Slider(
                value: Binding(get: { scrubbing ? scrubValue : player.position },
                               set: { scrubValue = $0 }),
                in: 0...max(player.duration, 1),
                onEditingChanged: { editing in
                    if editing { scrubValue = player.position } else { player.seek(to: scrubValue) }
                    scrubbing = editing
                })
            .controlSize(.small)
            .disabled(!player.hasMedia)
            HStack {
                Text(Self.time(scrubbing ? scrubValue : player.position))
                Spacer()
                Text(Self.time(player.duration))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }

    private var transport: some View {
        HStack(spacing: 32) {
            Button { player.previous() } label: { Image(systemName: "backward.fill") }
            Button { player.togglePlay() } label: {
                Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 36))
            }
            Button { player.next() } label: { Image(systemName: "forward.fill") }
        }
        .buttonStyle(.plain)
        .font(.title2)
    }

    private var volumeRow: some View {
        HStack {
            Image(systemName: "speaker.fill").foregroundStyle(.secondary)
            Slider(value: Binding(get: { player.volume }, set: { player.setVolume($0) }), in: 0...1)
                .controlSize(.small)
            Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
        }
    }

    private var sleepMenu: some View {
        Menu {
            ForEach([15, 30, 45, 60, 90], id: \.self) { m in
                Button("\(m) minutes") { player.setSleepTimer(minutes: m) }
            }
            if player.sleepEnd != nil {
                Divider()
                Button("Cancel sleep timer") { player.setSleepTimer(minutes: nil) }
            }
        } label: {
            if let end = player.sleepEnd {
                Label(end.formatted(date: .omitted, time: .shortened), systemImage: "moon.zzz.fill")
            } else {
                Label("Sleep timer", systemImage: "moon.zzz")
            }
        }
        .fixedSize()
    }

    private func load() {
        player.load(input)
        input = ""
    }

    static func time(_ s: Double) -> String {
        guard s.isFinite, s > 0 else { return "0:00" }
        let t = Int(s)
        return t >= 3600
            ? String(format: "%d:%02d:%02d", t / 3600, t % 3600 / 60, t % 60)
            : String(format: "%d:%02d", t / 60, t % 60)
    }
}
