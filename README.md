<p align="center"><img src="Design/AppIcon.svg" width="160" alt="EasyNotch icon"></p>

# EasyNotch

Turns the MacBook notch into a Dynamic Island. Hover over the notch and it opens into a small control center; in the background it shows live activities like the music that's playing, the volume, charging or your coding agents.

Built for **macOS 26 Tahoe and macOS 27 Golden Gate**, with a Liquid Glass look.

## Features

| | |
|---|---|
| **Now Playing** | Cover, title, progress, shuffle, repeat and controls for Apple Music, Spotify, browsers and every other player, styled after Control Center with colours from the cover. While music plays, the closed notch shows the cover and an equalizer. |
| **Lyrics** | Time-synced lyrics from [LRCLIB](https://lrclib.net), in the player and optionally in the closed notch. |
| **File shelf** | Drag files onto the notch to park them, then drag them out, Quick Look, zip, move, copy or AirDrop them. **Convert** images (JPEG, PNG, HEIC, half size, PDF), PDFs (pages as PNG) and videos (MP4, GIF, audio only). New screenshots land on the shelf automatically. Drag files onto the right third of the open notch to send them with **AirDrop**. |
| **Clipboard history** | The last copied texts, images and files; click to copy again. Search, pin favorites, copy as plain text. Copies from password managers and anything that looks like a password, token or API key are skipped. |
| **Volume & brightness** | Replaces the macOS HUD with a display in the notch. Scroll over the closed notch to change the volume. |
| **Live hints** | Charger, AirPods, low battery, microphone and camera turning on, Focus mode. |
| **Calendar, reminders & weather** | Your next events with a Join button for Zoom, Meet, Teams and Webex, open reminders to check off, **quick add** in plain language ("Fr 14:00 Lerngruppe", "tomorrow 9am dentist"), today's weather (Open-Meteo). Choose which calendars and lists appear. Shortly before an event it shows up in the closed notch ("Lecture · in 8 min"). |
| **Downloads** | Progress of downloads into ~/Downloads in the closed notch. |
| **Home** | Choose and order the modules: music, calendar & weather, to-dos, focus timer, system stats, Bluetooth device batteries (AirPods left/right/case, keyboard, mouse), **deadlines** with a countdown from any calendar (e.g. a subscribed Moodle calendar). |
| **Tools** | Timer and stopwatch, **show timer** for events (countdown to a duration or a clock time, yellow/orange/red near the end, overtime, full screen on a second display), Pomodoro focus timer with **subjects and weekly time per subject** (optionally runs a Shortcut to switch a Focus mode), notes (to Apple Notes) and to-dos, calculator and unit converter (bar ↔ psi, Nm ↔ lb·ft, PS ↔ kW …), quick toggles (dark mode, Night Shift, Wi-Fi, microphone mute, desktop icons, hidden files, display off, eject disks), keep the Mac awake, CPU / memory / disk / network, audio output and **volume per app**, copy text from any screen area, color picker, on-device dictation, camera mirror. |
| **Recording** | Screen recording (lands on the shelf), **live captions** for the microphone or anything the Mac plays, and **lecture recording** with transcript and an AI summary (with your API key, or copied into the Claude app to use your subscription). Everything is transcribed on the Mac. |
| **Plugins** | Executable scripts in the Plugins folder become cards in their own tab: text, values, progress bars, buttons and toggles from JSON output. |
| **Smart Home** | Home Assistant lights, switches, blinds (also **all at once**), scenes and camera snapshots, **camera alerts** (a motion sensor or doorbell pops the camera picture out of the notch), **HomeKit devices and scenes through Shortcuts**, an optional native **HomeKit add-on** (see below), plus your own widgets from a shell command or a URL (server status, scripts …). |
| **Notifications** *(experimental)* | WhatsApp, Messages, Telegram … in the notch, with reply and the banner's own buttons, e.g. accept or decline a call. |
| **Coding agents** | Live status of Claude Code and Codex sessions, and **allow or deny their permission requests right in the notch**. |
| **Usage limits** | Codex 5-hour and weekly limits, Claude Code token usage. |
| **AI chat** | Ask Claude straight from the notch (your own Anthropic API key). |
| **Shortcut & command line** | Open the notch with a global shortcut (default ⌃⌥ Space). `EasyNotch --show <tab>` (or `tools/<section>`), `--hide`, `--timer <minutes>` and `--focus [stop]` work from Shortcuts or the terminal. |
| **Any display** | Works on Macs and displays without a notch too: EasyNotch then draws one into the menu bar. Choose the built-in display, the main display or the one with the pointer. |
| **Settings** | System Settings–style window: Liquid Glass or black with adjustable tint, three panel sizes or any custom size (sliders or a resize handle in the open notch), open on hover or click, close delay, hide in full screen, reorder and hide tabs, and a permissions overview. |
| **Updates** | Checks GitHub once a day and installs a new release with one click (checksum verified). |
| **English & German** | Follows the system language, switchable in Settings. |

## Installation

1. Download `EasyNotch-x.y.dmg` from [Releases](../../releases), open it and drag `EasyNotch.app` to **Applications**.
   Or with [Homebrew](https://brew.sh): `brew tap lucal2211/easynotch https://github.com/lucal2211/EasyNotch && brew install --cask easynotch`
2. The app is not notarized, so macOS blocks the first launch. Try to open it once, click **Done**, then go to *System Settings → Privacy & Security*, click **Open Anyway** next to EasyNotch and confirm with your password. Or run `xattr -dr com.apple.quarantine /Applications/EasyNotch.app` in Terminal.
3. Allow EasyNotch in *Privacy & Security → Accessibility* (volume/brightness display and notifications).
4. Optional: allow Calendar access, connect Claude Code / Codex and add an API key in *Settings → AI*.

Right-click the notch or click the gear icon to open Settings.

## How it works

| Feature | Technique |
|---|---|
| Notch window | Borderless `NSPanel` above the menu bar; notch size from `NSScreen.auxiliaryTopLeftArea/RightArea`. Clicks pass through unless the pointer is over the notch. |
| Now Playing | Since macOS 15.4 MediaRemote only answers Apple processes. EasyNotch bundles [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter), which runs inside `/usr/bin/perl` and streams the system's Now Playing info as JSON. |
| Volume & brightness | A `CGEventTap` catches the media keys; volume via Core Audio, brightness via the private `DisplayServices` framework. |
| Notifications | macOS has no API to read other apps' notifications. EasyNotch reads Notification Center's banners through the Accessibility API and replies through the banner's own Reply action. |
| Coding agents | Hooks in `~/.claude/settings.json` and `~/.codex/hooks.json` run `EasyNotch --hook <agent>`, which forwards the event to the app. A backup of the file is written before any change. |
| Usage | Codex logs its rate limits in `~/.codex/sessions`; Claude Code token counts come from `~/.claude/projects`. Everything is read locally. |
| AI chat | Anthropic Messages API with streaming; the key lives in your keychain. |
| Permission requests | The `PermissionRequest` hook waits up to 55 s for your answer from the notch and returns it to Claude Code; without an answer the normal terminal prompt appears. |
| Lyrics, weather | [LRCLIB](https://lrclib.net) and [Open-Meteo](https://open-meteo.com), both free and keyless. |
| Smart Home | Home Assistant REST API with a long-lived token (keychain); alert sensors are polled every 4 s. HomeKit is only available to Mac Catalyst apps with an entitlement Apple grants to registered Macs of paid developer accounts, so HomeKit tiles run shortcuts (`shortcuts run`). The optional add-on in [`Addons/HomeKitHelper`](Addons/HomeKitHelper) is such a Catalyst app; it streams your Home as JSON over a token-protected connection on 127.0.0.1. |
| Updates | GitHub Releases API; the DMG's SHA-256 from the release notes is checked before the app is swapped. Local `PERSONAL` builds never replace themselves. |
| Text capture, dictation | Vision text recognition and Speech framework, both on-device. |
| Per-app volume | Core Audio process taps: the app's audio is muted at the source and played back at the chosen level through a private aggregate device. Apps at 100 % are left alone. |
| Captions, lectures | `SpeechAnalyzer` on-device transcription; Mac audio through a process tap, microphone through `AVAudioEngine`. Lectures are saved as `.m4a` + `.txt` in *Documents → EasyNotch Recordings*; the summary uses your Anthropic API key. |
| Screen recording | ScreenCaptureKit with `SCRecordingOutput` (HEVC, system audio, optional microphone) to *Movies → EasyNotch*. The notch itself isn't recorded. |
| Downloads | Browsers publish a download's progress for its file (the same progress Finder shows); EasyNotch subscribes to ~/Downloads. |
| File conversion | ImageIO for images, PDFKit for PDFs, `AVAssetExportSession` for MP4/M4A and `AVAssetImageGenerator` for GIFs (up to 15 s, 12 fps, 480 px). Results go next to the original. |
| Screenshots | Watches the screenshot folder (Screenshot app options, Desktop by default) for files macOS flags as screen captures. |
| Plugins | Scripts in `~/Library/Application Support/EasyNotch/Plugins`; the refresh interval can be part of the name (`weather.5m.sh`). See `PluginService.swift` for the JSON format. |

## Building

Open `EasyNotch.xcodeproj` in Xcode 26 or later and press ⌘R. A build phase compiles the vendored media adapter with clang, no CMake needed.

The app is only ad-hoc signed, so after every new build you have to remove and re-add it under Accessibility.

After adding or removing source files, run `Scripts/generate-projects.sh`. `Tests/run.sh` runs the logic tests (calculator, quick add, secret detection, updater, alerts, show timer); CI runs them on every push.

`Scripts/install-dev.sh` builds with the `PERSONAL` flag, which adds integrations that are only meant for my own setup (game server status and control). Release builds don't include them.

## Limitations

- Now Playing, brightness and notifications rely on private or undocumented macOS behaviour and may break with macOS updates.
- Replying to notifications only works while the macOS banner is still on screen. EasyNotch can confirm that the app accepted the text, not that the message was delivered.
- Brightness keys on some Apple silicon keyboards bypass the event tap; macOS then shows its own HUD.
- Codex asks once to trust new hooks (`/hooks` in Codex, or in the Codex app settings).
- Claude Code usage is a local token count, not the official limit percentage.
- Focus mode is only shown if EasyNotch has Full Disk Access (macOS keeps the Focus state there).
- Per-app volume, captions from Mac audio and lecture recordings from Mac audio need the *System Audio Recording* permission.
- Live captions download Apple's speech model for the language once.

## License

MIT. Includes [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD-3-Clause), see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
