# TrayTunes

**A tiny native macOS menu bar player for YouTube.** Play music videos and playlists from your menu bar. It has an animated tray icon, a scrolling song title, media keys, Control Center "Now Playing", a sleep timer, and built-in ad blocking.

Written in Swift with AppKit, SwiftUI and WebKit. It is not Electron, so it uses little memory and battery. Works on **Intel and Apple Silicon** Macs running **macOS 13 Ventura or newer**.

<p align="center">
  <img src="docs/menubar.gif" alt="Animated menu bar icon with scrolling song title" width="450"><br>
  <em>The tray icon animates while music plays, and long titles scroll.</em>
</p>

<p align="center">
  <img src="docs/panel.png" alt="TrayTunes control panel" width="360"><br>
  <em>Click the icon to open the control panel.</em>
</p>

---

## Features

| | |
|---|---|
| 🎵 **Menu bar player** | Album art, title and channel, seek bar, previous / play-pause / next, and volume, all in a popover. |
| 📊 **Animated tray icon** | Equalizer bars bounce while playing and rest when paused. Adapts to light and dark menu bars. |
| 🏷️ **Scrolling title** | The current song scrolls next to the icon (you can turn this off). |
| 🖱️ **Right-click = play/pause** | Toggle playback without opening anything. |
| ⌨️ **Media keys** | F7 / F8 / F9 (⏮ ⏯ ⏭) control playback. |
| 🎛️ **Now Playing** | The track shows in Control Center with artwork and seeking. |
| 🔗 **Paste & play** | Paste any YouTube video or playlist link, or type a search. |
| 🛡️ **Ad blocking** | Blocks ad servers, strips ads from the player, hides ad tiles, and auto-skips anything that slips through (can be turned off). |
| 🔔 **Song-change notifications** | A small banner when the track changes (can be turned off). |
| 🌙 **Sleep timer** | Pause after 15 / 30 / 45 / 60 / 90 minutes. |
| 😴 **Lets your Mac sleep** | Pauses when you have been idle as long as your Mac's sleep setting, so the laptop can still sleep. |
| 🚀 **Start at login** | One checkbox. |
| 💾 **Remembers where you were** | Reopens your last YouTube page on launch, paused until you press play. |
| 👤 **Your account** | Sign in once to get your playlists, likes and recommendations. |

---

## Install

There is no download yet, so build it yourself. It takes about a minute and needs **no paid Apple Developer account**.

**Requirements:** macOS 13+ and Xcode (or the Xcode Command Line Tools: `xcode-select --install`).

```bash
git clone https://github.com/Qadees-ur-Rehman/traytunes.git
cd traytunes
./build.sh
open build/TubeBar.app
```

To keep it, drag `build/TubeBar.app` into **/Applications**. The "Start at login" option works most reliably from there.

> The app is ad-hoc signed for your own Mac. If you copy the built app to another Mac, Gatekeeper will block it. Right-click the app → **Open** the first time, or build it on that Mac.

---

## How to use

1. Click the **bars icon** in the menu bar.
2. Click **Open YouTube…**, sign in to Google if you want your playlists, and play something. Or just paste a link into the box and press **Play**.
3. Close the YouTube window. **The music keeps playing**, and from now on you control everything from the menu bar.

| Action | How |
|---|---|
| Open the controls | Left-click the icon |
| Play / pause | Right-click the icon, press ⏯ (F8), or use the panel |
| Next / previous | ⏭ / ⏮ keys, or the panel |
| Play a link | Paste a YouTube video or playlist URL into the box and press **Play** |
| Search | Type anything that isn't a link and press **Play**; the YouTube window opens with the results |
| Window stuck or blank | Click the 🏠 button to go back to YouTube's home page |
| Quit | **Quit** button in the panel, or ⌘Q while the YouTube window is focused |

---

## How it works

TrayTunes runs the **real youtube.com** inside a WebKit view (the same engine as Safari) in a window you can hide. Small JavaScript bridges read the current track and drive playback. The native side turns that into a menu bar UI.

```
┌────────────── Menu bar ──────────────┐
│  StatusIcon  ── animated bars + title │
│  PopoverView ── SwiftUI control panel │
└──────────────┬───────────────────────┘
               │ play / pause / seek / volume
       ┌───────▼────────┐   polls state every 0.5s
       │     Player     │◄──────────────────────────┐
       │  (WKWebView)   │── injects JS bridge ──► youtube.com
       └───────┬────────┘── injects AdBlock JS ──►
               │
       ┌───────▼────────┐
       │   NowPlaying   │── Control Center + media keys (MediaPlayer)
       └────────────────┘
```

| File | What it does |
|---|---|
| [`App.swift`](Sources/TubeBar/App.swift) | App entry, menu bar item, popover, notifications, hidden Edit menu (so ⌘C/⌘V work) |
| [`Player.swift`](Sources/TubeBar/Player.swift) | Hosts YouTube in a `WKWebView`, the JS bridge, polling, controls, sleep timer, sign-in fixes |
| [`StatusIcon.swift`](Sources/TubeBar/StatusIcon.swift) | Draws the animated equalizer icon and the scrolling title |
| [`PopoverView.swift`](Sources/TubeBar/PopoverView.swift) | The SwiftUI control panel |
| [`NowPlaying.swift`](Sources/TubeBar/NowPlaying.swift) | Control Center "Now Playing" info and media key handling |
| [`AdBlock.swift`](Sources/TubeBar/AdBlock.swift) | Content-blocking rules plus an in-page script that removes and skips ads |
| [`build.sh`](build.sh) | Builds with Swift Package Manager, assembles and signs `TubeBar.app` |

**Ad blocking** works in layers:
1. WebKit content rules block known ad and tracking hosts (`doubleclick.net`, `googlesyndication.com`, YouTube ad endpoints).
2. A script that runs before YouTube's own code removes ad entries (`adPlacements`, `playerAds`, `adSlots`) from the player data.
3. CSS hides banner, feed and companion ads.
4. Fallback: if a video ad still plays, it's muted, fast-forwarded, and the Skip button is pressed. The "ad blockers are not allowed" popup is removed.

---

## Performance

Measured on an Intel Mac (macOS 15). The figures cover the app plus all its WebKit helper processes, with music playing in the background (window hidden, panel closed):

| | CPU (of one core) | Memory |
|---|---|---|
| Playing | ~12% | ~450 MB |
| Paused | ~5–7% | ~370 MB |

How it stays light:
- **Low video quality while hidden.** When the YouTube window is closed, the video stream drops to the lowest quality (audio quality is unchanged), which saves CPU, GPU, battery and data. Opening the window switches back to automatic quality.
- **No UI work while the panel is closed.** Playback state is polled once a second, and the SwiftUI panel only re-renders while it's open.
- **Lightweight icon animation.** About 7 fps, and only while music plays. The menu bar title is redrawn only when it changes.
- **Lets your Mac sleep.** While music plays, WebKit asks macOS not to idle-sleep (as Safari and Spotify do). With **"Let Mac sleep when idle"** on (the default), TrayTunes pauses the music once you have been away as long as your Battery/Energy sleep setting, so the Mac sleeps on its normal schedule. Closing the lid or choosing Apple menu → Sleep always works.

---

## Troubleshooting

- **Blank white window after signing in.** Click 🏠. Google's optional post-login screens are skipped automatically, but this gets you unstuck if a new one appears.
- **Google says "This browser may not be secure".** Try signing in again, or sign in with a passkey or code.
- **Ads or the anti-adblock popup are back.** YouTube changes things often. Update the selectors in `AdBlock.swift` (pull requests welcome).
- **Next / previous stopped working.** YouTube renamed a button. Update the selectors in `Player.swift` → `bridgeJS`.
- **Media keys skip two tracks.** WebKit may also be handling them. Open an issue.
- **No notifications.** Allow them in System Settings → Notifications → TubeBar.

---

## Roadmap

- [ ] Global keyboard shortcuts
- [ ] Shuffle / repeat buttons
- [ ] "Stop after this song" sleep option
- [ ] Prebuilt, notarized download in Releases
- [ ] Rename the bundle to `TrayTunes.app`

---

## Disclaimer

TrayTunes is an independent hobby project. It is **not affiliated with, endorsed by, or sponsored by YouTube or Google**. "YouTube" is a trademark of Google LLC. The ad-blocking feature may conflict with YouTube's Terms of Service. It can be turned off in the panel, and if you want to support creators, consider YouTube Premium. Use at your own discretion.

---

Made by [Qadees ur Rehman](https://github.com/Qadees-ur-Rehman) on an Intel Mac.
