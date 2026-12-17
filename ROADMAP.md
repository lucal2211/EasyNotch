# Roadmap

Checked items are merged on `main`.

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

## 0.3
- [x] Pomodoro focus timer with Shortcuts for Focus modes (`FocusService`)
- [x] Next event in the closed notch
- [x] Notes, sent to Apple Notes (`NotesStore`)
- [x] Color picker (`ColorPickerService`)
- [x] Clipboard skips passwords, tokens and API keys (`SecretDetector`)
- [x] Per-app volume (`AppVolumeService`, `ProcessTap`)
- [x] Screen recording (`ScreenRecorder`)
- [x] Download progress (`DownloadMonitor`)
- [x] Live captions and lecture recording with summary (`TranscriptionService`)
- [x] Agent approvals for Codex
- [x] Script plugins (`PluginService`)
- [x] Local builds only: game server status and control (`GameServerService`, `PERSONAL` flag)

- [x] File converter on the shelf (`FileConverter`)
- [x] Home tab modules and to-dos (`HomeModules`, `TodoStore`)
- [x] Calculator and unit converter (`Calculator`)
- [x] Displays without a notch, display choice
- [x] Screenshots to the shelf (`ScreenshotWatcher`), scroll for volume

## 0.4
- [x] Drop zones (shelf, AirDrop)
- [x] Quick toggles (`QuickToggles`)
- [x] Quick add for events and reminders (`CalendarService.parse`)
- [x] Device batteries (`DeviceBatteryService`)
- [x] Clipboard search, pins, plain text
- [x] Remaining battery time
- [x] Adaptive pointer polling

## Ideas for later
- Translate live captions
