# Roadmap

Work in progress for EasyNotch 0.2. Checked items are merged on `main`.

## Fixes
- [x] Liquid Glass looked flat when the notch opened on hover (window not active)

## Quick features
- [ ] Timer and stopwatch, shown in the closed notch while running (`TimerService`)
- [ ] Global shortcut to open the notch (`HotKeyService`)
- [ ] Live hints: microphone / camera on, low battery, Focus mode (`DeviceActivityService`)
- [ ] Weather from Open-Meteo (`WeatherService`)
- [ ] Keep the Mac awake (`KeepAwakeService`)
- [ ] System stats: CPU, memory, disk, network (`SystemStatsService`)
- [ ] Shelf: Quick Look, zip, move/copy to folder
- [ ] Now Playing: shuffle and repeat

## Medium features
- [ ] Synced lyrics from LRCLIB (`LyricsService`)
- [ ] Reminders next to the calendar
- [ ] Switch audio output (`AudioDevices`)
- [ ] Copy text from a screen area (`TextRecognizer`)
- [ ] Camera mirror
- [ ] Home Assistant entities and camera snapshots

## Big features
- [ ] Approve Claude Code permission requests from the notch
- [ ] Calls and notification actions (accept / decline)
- [ ] On-device dictation (`DictationService`)
- [ ] Custom widgets (shell command or URL)

## Wiring
- [ ] Tabs: Tools and Smart, wider expanded panel
- [ ] Persistent activities in the closed notch (timer, lyrics)
- [ ] Settings for all new features, German strings, README
