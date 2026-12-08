<p align="center"><img src="Design/AppIcon.svg" width="160" alt="EasyNotch icon"></p>

# EasyNotch

Turns the MacBook notch into a Dynamic Island. Hover over the notch and it opens into a small control center; in the background it shows live activities like the music that's playing, the volume, charging or your coding agents.

Built for **macOS 26 Tahoe and macOS 27 Golden Gate**, with a Liquid Glass look.

## Features

| | |
|---|---|
| **Now Playing** | Cover, title, progress and controls for Apple Music, Spotify, browsers and every other player. While music plays, the closed notch shows the cover and an equalizer. |
| **File shelf** | Drag files onto the notch to park them, drag them out again, or send them via AirDrop. |
| **Clipboard history** | The last 30 copied texts, images and files; click to copy again. Password managers' entries are skipped. |
| **Volume & brightness** | Replaces the macOS HUD with a display in the notch. |
| **Battery, charging, headphones** | Charger plugged in, AirPods connected and the battery level. |
| **Calendar** | Your next events, including Google/Exchange accounts added to macOS. |
| **Notifications** *(experimental)* | WhatsApp, Messages, Telegram … in the notch, with reply. |
| **Coding agents** | Live status of Claude Code and Codex sessions: working, waiting for you, done. |
| **Usage limits** | Codex 5-hour and weekly limits, Claude Code token usage. |
| **AI chat** | Ask Claude straight from the notch (your own Anthropic API key). |
| **English & German** | Follows the system language, switchable in Settings. |

## Installation

1. Download `EasyNotch-x.y.dmg` from [Releases](../../releases), open it and drag `EasyNotch.app` to **Applications**.
2. The app is not notarized. On first launch: right-click → **Open**, or click "Open Anyway" in *System Settings → Privacy & Security*.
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

## Building

Open `EasyNotch.xcodeproj` in Xcode 26 or later and press ⌘R. A build phase compiles the vendored media adapter with clang, no CMake needed.

The app is only ad-hoc signed, so after every new build you have to remove and re-add it under Accessibility.

## Limitations

- Now Playing, brightness and notifications rely on private or undocumented macOS behaviour and may break with macOS updates.
- Replying to notifications only works while the macOS banner is still on screen. EasyNotch can confirm that the app accepted the text, not that the message was delivered.
- Brightness keys on some Apple silicon keyboards bypass the event tap; macOS then shows its own HUD.
- Codex asks once to trust new hooks (`/hooks` in Codex, or in the Codex app settings).
- Claude Code usage is a local token count, not the official limit percentage.

## License

MIT. Includes [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD-3-Clause), see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
