import Foundation

// Logic tests that need no app around them. Run with Tests/run.sh (also in CI).

var failures = 0
var passed = 0

func check(_ condition: @autoclosure () -> Bool, _ message: String, line: Int = #line) {
    if condition() {
        passed += 1
    } else {
        failures += 1
        print("✗ line \(line): \(message)")
    }
}

// MARK: Calculator

func calc(_ input: String) -> String? { Calculator.evaluate(input).map(Calculator.format) }

check(calc("2+3*4") == "14", "precedence: \(calc("2+3*4") ?? "nil")")
check(calc("-2^2") == "-4", "unary minus binds weaker than power: \(calc("-2^2") ?? "nil")")
check(calc("(1+2)*3") == "9", "parentheses")
check(calc("sqrt(16)") == "4", "sqrt: \(calc("sqrt(16)") ?? "nil")")
check(calc("1/0") == nil || calc("1/0")?.contains("∞") == true, "division by zero doesn't crash")
check(calc("5 km in m")?.contains("5") == true, "unit conversion: \(calc("5 km in m") ?? "nil")")
check(calc("hello") == nil, "plain text is no result")

// MARK: Secret detector

check(SecretDetector.looksLikeSecret("sk-ant-api03-abcdefghijklmnopqrstuvwxyz012345"), "Anthropic key")
check(SecretDetector.looksLikeSecret("ghp_abcdefghijklmnopqrstuvwxyz0123456789"), "GitHub token")
check(SecretDetector.looksLikeSecret("AKIAIOSFODNN7EXAMPLE"), "AWS key")
check(!SecretDetector.looksLikeSecret("Hallo, wie geht's?"), "normal sentence")
check(!SecretDetector.looksLikeSecret("https://github.com/lucal2211/EasyNotch/releases"), "URL")
check(!SecretDetector.looksLikeSecret("/Users/luca/Documents/Maschinenbau/Uebung3.pdf"), "path")

// MARK: Quick entry

let calendar = Calendar.current
do {
    // German weekday abbreviations are only expanded on German systems (GitHub's runners are English)
    let isGerman = Locale.current.language.languageCode?.identifier == "de"
    let entry = QuickEntryParser.parse(isGerman ? "Fr 14:00 Lerngruppe" : "Fri 14:00 Lerngruppe")
    check(entry.title == "Lerngruppe", "title without date: \(entry.title)")
    check(entry.hasTime, "has a time")
    if let date = entry.date {
        check(calendar.component(.weekday, from: date) == 6, "Friday")
        check(calendar.component(.hour, from: date) == 14, "14:00")
    } else {
        check(false, "Fr 14:00 has a date")
    }
}
do {
    let entry = QuickEntryParser.parse("Zahnarzt am 22.12. um 9 Uhr")
    check(entry.title == "Zahnarzt", "title: \(entry.title)")
    check(entry.date.map { calendar.component(.hour, from: $0) } == 9, "9 Uhr")
}
do {
    let entry = QuickEntryParser.parse("Geschenke kaufen")
    check(entry.date == nil && entry.title == "Geschenke kaufen", "no date stays a title")
}

// MARK: Updater

check(Updater.isNewer("0.10", than: "0.9"), "0.10 > 0.9")
check(Updater.isNewer("1.0", than: "0.9.9"), "1.0 > 0.9.9")
check(!Updater.isNewer("1.0", than: "1"), "1.0 == 1")
check(!Updater.isNewer("0.4", than: "0.5"), "0.4 < 0.5")
let notes = "Fixes.\n\nSHA-256 (DMG): `291548357276c106734bf070fa8632889c2cad91f87e91bdb905ea82d6bad64b`"
check(Updater.sha256(in: notes) == "291548357276c106734bf070fa8632889c2cad91f87e91bdb905ea82d6bad64b", "checksum from notes")
check(Updater.sha256(in: "no checksum") == nil, "no checksum")

// MARK: Home Assistant alerts

let rules = AlertRules.parse("binary_sensor.garage_motion > camera.garage\nevent.doorbell\nnot valid\nbinary_sensor.door > light.x")
check(rules.count == 3, "three valid rules: \(rules)")
check(rules.first == AlertRules.Rule(sensor: "binary_sensor.garage_motion", camera: "camera.garage"), "sensor with camera")
check(rules.dropFirst().first?.camera == nil, "rule without camera")
check(rules.last?.camera == nil, "non-camera target is ignored")
check(AlertRules.isTrigger(entity: "binary_sensor.x", old: "off", new: "on"), "off → on triggers")
check(!AlertRules.isTrigger(entity: "binary_sensor.x", old: "on", new: "off"), "on → off doesn't")
check(!AlertRules.isTrigger(entity: "binary_sensor.x", old: nil, new: "on"), "first reading doesn't")
check(!AlertRules.isTrigger(entity: "binary_sensor.x", old: "unavailable", new: "unavailable"), "unavailable doesn't")
check(AlertRules.isTrigger(entity: "event.doorbell", old: "2026-12-21T10:00", new: "2026-12-21T10:05"), "doorbell event")

// MARK: Show timer

check(ShowTimerService.format(65) == "01:05", "format 65 s: \(ShowTimerService.format(65))")
check(ShowTimerService.format(3_725) == "1:02:05", "format with hours: \(ShowTimerService.format(3_725))")
check(ShowTimerService.format(-30) == "+00:30", "overtime: \(ShowTimerService.format(-30))")
let show = ShowTimerService()
show.startCountdown(minutes: 10, label: "Set 1")
check(show.level() == .normal, "10 min left is normal")
show.add(minutes: -6)
check(show.level() == .warning, "4 min left is a warning")
show.add(minutes: -3.5)
check(show.level() == .alarm, "30 s left is an alarm")
show.add(minutes: -1)
check(show.level() == .overtime, "past the end is overtime")
show.stop()
check(!show.isActive, "stopped")

// MARK: HomeKit protocol

let message = HKMessage(type: .snapshot, snapshot: HKSnapshot(authorization: "granted", homes: [
    HKHome(id: "h", name: "Zuhause", isPrimary: true, rooms: ["Küche"], accessories: [
        HKAccessory(id: "a", name: "Lampe", room: "Küche", reachable: true, services: [
            HKService(id: "s", kind: "light", name: "Lampe", values: [
                HKValue(id: "p", kind: "power", value: 1, writable: true, min: nil, max: nil),
            ]),
        ]),
    ], scenes: [HKScene(id: "sc", name: "Abend")]),
]))
let encoded = try JSONEncoder().encode(message)
let decoded = try JSONDecoder().decode(HKMessage.self, from: encoded)
check(decoded.snapshot == message.snapshot, "snapshot survives encoding")
check(decoded.snapshot?.homes.first?.accessories.first?.services.first?.value("power")?.value == 1, "value lookup")

print("\(passed) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
