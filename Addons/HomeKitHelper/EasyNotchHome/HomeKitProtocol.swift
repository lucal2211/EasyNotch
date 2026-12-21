import Foundation

// Messages between EasyNotch and the EasyNotch Home add-on (HomeKit helper).
// The same file is compiled into both apps: Addons/HomeKitHelper/EasyNotchHome/HomeKitProtocol.swift
// is a copy (Scripts/sync-homekit-protocol.sh keeps them equal, CI checks it).
//
// Transport: newline-delimited JSON over TCP on 127.0.0.1. The helper writes its port and a random
// token to ~/Library/Application Support/EasyNotch/home-helper.json; every request carries the token.

enum HomeKitProtocol {
    static let version = 1
    static let infoFileName = "home-helper.json"
    static let helperBundleID = "de.luca.easynotch.home"

    static var supportDirectory: URL {
        let home: String
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            home = String(cString: dir)   // the real home, also inside Catalyst apps
        } else {
            home = NSHomeDirectory()
        }
        return URL(fileURLWithPath: home).appendingPathComponent("Library/Application Support/EasyNotch", isDirectory: true)
    }

    static var infoFile: URL { supportDirectory.appendingPathComponent(infoFileName) }
}

struct HKHelperInfo: Codable {
    var port: UInt16
    var token: String
    var version: Int
    var pid: Int32
}

/// Client → helper.
struct HKRequest: Codable {
    enum Command: String, Codable {
        case snapshot, subscribe, write, scene, identify
    }
    var token: String
    var id: Int
    var cmd: Command
    /// Characteristic ID for `write`, action set ID for `scene`, accessory ID for `identify`.
    var target: String?
    var value: Double?
}

/// Helper → client.
struct HKMessage: Codable {
    enum Kind: String, Codable { case snapshot, event, result }
    var type: Kind
    var snapshot: HKSnapshot?
    var event: HKEvent?
    var id: Int?
    var ok: Bool?
    var error: String?
}

struct HKSnapshot: Codable, Equatable {
    /// "granted", "denied" or "pending".
    var authorization: String
    var homes: [HKHome]
}

struct HKHome: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var isPrimary: Bool
    var rooms: [String]
    var accessories: [HKAccessory]
    var scenes: [HKScene]
}

struct HKScene: Codable, Equatable, Identifiable {
    var id: String
    var name: String
}

struct HKAccessory: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var room: String
    var reachable: Bool
    var services: [HKService]
}

struct HKService: Codable, Equatable, Identifiable {
    /// light, switch, outlet, fan, blind, thermostat, lock, garage, temperature, humidity,
    /// motion, contact, occupancy, leak, airPurifier, climate, battery
    var id: String
    var kind: String
    var name: String
    var values: [HKValue]

    func value(_ kind: String) -> HKValue? { values.first { $0.kind == kind } }
}

struct HKValue: Codable, Equatable, Identifiable {
    /// power, brightness, hue, saturation, position, targetPosition, temperature, targetTemperature,
    /// humidity, motion, contact, occupancy, leak, lock, targetLock, door, targetDoor, active, battery
    var id: String
    var kind: String
    var value: Double?
    var writable: Bool
    var min: Double?
    var max: Double?
}

struct HKEvent: Codable, Equatable {
    var accessory: String
    var room: String
    /// motion, contact, occupancy, leak, doorbell
    var kind: String
    var active: Bool
}
