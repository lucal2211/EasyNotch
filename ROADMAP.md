# Roadmap

EasyNotch 0.2. Checked items are merged on `main`.

## Fixes
- [x] Liquid Glass looked flat when the notch opened on hover (window not active)

## Quick features
- [x] Timer and stopwatch, shown in the closed notch while running (`TimerService`)
- [x] Global shortcut to open the notch (`HotKeyService`)
- [x] Live hints: microphone / camera on, low battery, Focus mode (`DeviceActivityService`)
- [x] Weather from Open-Meteo (`WeatherService`)
- [x] Keep the Mac awake (`KeepAwakeService`)
- [x] System stats: CPU, memory, disk, network (`SystemStatsService`)
- [x] Shelf: Quick Look, zip, move/copy to folder
- [x] Now Playing: shuffle and repeat

## Medium features
- [x] Synced lyrics from LRCLIB (`LyricsService`)
- [x] Reminders next to the calendar
- [x] Switch audio output (`AudioDevices`)
- [x] Copy text from a screen area (`TextRecognizer`)
- [x] Camera mirror
- [x] Home Assistant entities and camera snapshots

## Big features
- [x] Approve Claude Code permission requests from the notch
- [x] Calls and notification actions (accept / decline)
- [x] On-device dictation (`DictationService`)
- [x] Custom widgets (shell command or URL)

## Wiring
- [x] Tabs: Tools and Smart, wider expanded panel
- [x] Persistent activities in the closed notch (timer, lyrics)
- [x] Settings for all new features, German strings, README

## Not tested on a real setup yet
- Home Assistant (needs a server and token)
- Call buttons and notification actions (need real banners)
- Codex hooks format

## Ideas for later
- Per-app volume (Core Audio process taps)
- Live captions for system audio
- Agent approvals for Codex
