import Foundation
import HomeKit

/// Keeps a live picture of every HomeKit home and turns it into an `HKSnapshot`.
final class HomeBridge: NSObject, HMHomeManagerDelegate, HMHomeDelegate, HMAccessoryDelegate {
    var onChange: (() -> Void)?
    var onEvent: ((HKEvent) -> Void)?

    private let manager = HMHomeManager()
    private var pendingChange: DispatchWorkItem?
    /// Last known value of sensors that raise events, to report changes only.
    private var lastSensorValues: [UUID: Double] = [:]

    override init() {
        super.init()
        manager.delegate = self
    }

    // MARK: Snapshot

    var authorization: String {
        let status = manager.authorizationStatus
        if status.contains(.authorized) { return "granted" }
        if status.contains(.determined) { return "denied" }
        return "pending"
    }

    func snapshot() -> HKSnapshot {
        HKSnapshot(authorization: authorization, homes: manager.homes.map(home))
    }

    private func home(_ home: HMHome) -> HKHome {
        HKHome(id: home.uniqueIdentifier.uuidString,
               name: home.name,
               isPrimary: home.isPrimary,
               rooms: home.rooms.map(\.name),
               accessories: home.accessories.compactMap(accessory),
               scenes: home.actionSets
                   .filter { !$0.actions.isEmpty }
                   .map { HKScene(id: $0.uniqueIdentifier.uuidString, name: $0.name) })
    }

    private func accessory(_ accessory: HMAccessory) -> HKAccessory? {
        let services = accessory.services.compactMap(service)
        guard !services.isEmpty else { return nil }
        return HKAccessory(id: accessory.uniqueIdentifier.uuidString,
                           name: accessory.name,
                           room: accessory.room?.name ?? "",
                           reachable: accessory.isReachable,
                           services: services)
    }

    private func service(_ service: HMService) -> HKService? {
        guard let kind = Self.serviceKinds[service.serviceType] else { return nil }
        let values = service.characteristics.compactMap(value)
        guard !values.isEmpty else { return nil }
        return HKService(id: service.uniqueIdentifier.uuidString, kind: kind, name: service.name, values: values)
    }

    private func value(_ characteristic: HMCharacteristic) -> HKValue? {
        guard let kind = Self.characteristicKinds[characteristic.characteristicType] else { return nil }
        return HKValue(id: characteristic.uniqueIdentifier.uuidString,
                       kind: kind,
                       value: Self.number(characteristic.value),
                       writable: characteristic.properties.contains(HMCharacteristicPropertyWritable),
                       min: characteristic.metadata?.minimumValue?.doubleValue,
                       max: characteristic.metadata?.maximumValue?.doubleValue)
    }

    private static func number(_ value: Any?) -> Double? {
        switch value {
        case let number as NSNumber: return number.doubleValue
        case let bool as Bool: return bool ? 1 : 0
        default: return nil
        }
    }

    // MARK: Commands

    func write(characteristicID: String, value: Double, completion: @escaping (Error?) -> Void) {
        guard let characteristic = findCharacteristic(characteristicID) else {
            completion(HelperError.notFound)
            return
        }
        let converted: Any
        switch characteristic.metadata?.format {
        case HMCharacteristicMetadataFormatBool?: converted = value != 0
        case HMCharacteristicMetadataFormatFloat?: converted = value
        default: converted = Int(value.rounded())
        }
        characteristic.writeValue(converted) { [weak self] error in
            DispatchQueue.main.async {
                completion(error)
                self?.scheduleChange()
            }
        }
    }

    func runScene(_ id: String, completion: @escaping (Error?) -> Void) {
        for home in manager.homes {
            if let set = home.actionSets.first(where: { $0.uniqueIdentifier.uuidString == id }) {
                home.executeActionSet(set) { error in DispatchQueue.main.async { completion(error) } }
                return
            }
        }
        completion(HelperError.notFound)
    }

    func identify(_ id: String, completion: @escaping (Error?) -> Void) {
        let accessory = manager.homes.flatMap(\.accessories).first { $0.uniqueIdentifier.uuidString == id }
        guard let accessory else { completion(HelperError.notFound); return }
        accessory.identify { error in DispatchQueue.main.async { completion(error) } }
    }

    private func findCharacteristic(_ id: String) -> HMCharacteristic? {
        for home in manager.homes {
            for accessory in home.accessories {
                for service in accessory.services {
                    if let match = service.characteristics.first(where: { $0.uniqueIdentifier.uuidString == id }) {
                        return match
                    }
                }
            }
        }
        return nil
    }

    // MARK: Live updates

    /// Subscribes to every characteristic we report and reads its current value.
    private func observeAll() {
        for home in manager.homes {
            home.delegate = self
            for accessory in home.accessories {
                accessory.delegate = self
                for service in accessory.services where Self.serviceKinds[service.serviceType] != nil {
                    for characteristic in service.characteristics
                    where Self.characteristicKinds[characteristic.characteristicType] != nil {
                        let properties = characteristic.properties
                        if properties.contains(HMCharacteristicPropertySupportsEventNotification),
                           !characteristic.isNotificationEnabled {
                            characteristic.enableNotification(true) { _ in }
                        }
                        if properties.contains(HMCharacteristicPropertyReadable) {
                            characteristic.readValue { [weak self] _ in
                                DispatchQueue.main.async {
                                    self?.remember(characteristic)
                                    self?.scheduleChange()
                                }
                            }
                        }
                    }
                }
            }
        }
        scheduleChange()
    }

    private func scheduleChange() {
        pendingChange?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.onChange?() }
        pendingChange = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private func remember(_ characteristic: HMCharacteristic) {
        guard Self.eventKinds[characteristic.characteristicType] != nil,
              let value = Self.number(characteristic.value) else { return }
        lastSensorValues[characteristic.uniqueIdentifier] = value
    }

    private func reportEventIfNeeded(_ accessory: HMAccessory, _ characteristic: HMCharacteristic) {
        guard let kind = Self.eventKinds[characteristic.characteristicType],
              let value = Self.number(characteristic.value) else { return }
        let previous = lastSensorValues[characteristic.uniqueIdentifier]
        lastSensorValues[characteristic.uniqueIdentifier] = value
        guard let previous, previous != value else { return }
        // Contact sensors report 0 = closed, 1 = open; the others 1 = detected
        let active = value != 0
        onEvent?(HKEvent(accessory: accessory.name, room: accessory.room?.name ?? "", kind: kind, active: active))
    }

    func homeManagerDidUpdateHomes(_ manager: HMHomeManager) { observeAll() }
    func homeManager(_ manager: HMHomeManager, didUpdate status: HMHomeManagerAuthorizationStatus) { observeAll() }
    func homeManager(_ manager: HMHomeManager, didAdd home: HMHome) { observeAll() }
    func homeManager(_ manager: HMHomeManager, didRemove home: HMHome) { scheduleChange() }
    func home(_ home: HMHome, didAdd accessory: HMAccessory) { observeAll() }
    func home(_ home: HMHome, didRemove accessory: HMAccessory) { scheduleChange() }
    func home(_ home: HMHome, didUpdateNameFor room: HMRoom) { scheduleChange() }
    func home(_ home: HMHome, didAdd actionSet: HMActionSet) { scheduleChange() }
    func home(_ home: HMHome, didRemove actionSet: HMActionSet) { scheduleChange() }
    func home(_ home: HMHome, didUpdate room: HMRoom, for accessory: HMAccessory) { scheduleChange() }
    func accessoryDidUpdateReachability(_ accessory: HMAccessory) { scheduleChange() }
    func accessoryDidUpdateName(_ accessory: HMAccessory) { scheduleChange() }
    func accessoryDidUpdateServices(_ accessory: HMAccessory) { observeAll() }

    func accessory(_ accessory: HMAccessory, service: HMService, didUpdateValueFor characteristic: HMCharacteristic) {
        reportEventIfNeeded(accessory, characteristic)
        scheduleChange()
    }

    // MARK: Type tables

    static let serviceKinds: [String: String] = [
        HMServiceTypeLightbulb: "light",
        HMServiceTypeSwitch: "switch",
        HMServiceTypeOutlet: "outlet",
        HMServiceTypeFan: "fan",
        HMServiceTypeWindowCovering: "blind",
        HMServiceTypeWindow: "blind",
        HMServiceTypeThermostat: "thermostat",
        HMServiceTypeHeaterCooler: "climate",
        HMServiceTypeLockMechanism: "lock",
        HMServiceTypeGarageDoorOpener: "garage",
        HMServiceTypeTemperatureSensor: "temperature",
        HMServiceTypeHumiditySensor: "humidity",
        HMServiceTypeMotionSensor: "motion",
        HMServiceTypeContactSensor: "contact",
        HMServiceTypeOccupancySensor: "occupancy",
        HMServiceTypeLeakSensor: "leak",
        HMServiceTypeAirPurifier: "airPurifier",
    ]

    static let characteristicKinds: [String: String] = [
        HMCharacteristicTypePowerState: "power",
        HMCharacteristicTypeBrightness: "brightness",
        HMCharacteristicTypeHue: "hue",
        HMCharacteristicTypeSaturation: "saturation",
        HMCharacteristicTypeCurrentPosition: "position",
        HMCharacteristicTypeTargetPosition: "targetPosition",
        HMCharacteristicTypeCurrentTemperature: "temperature",
        HMCharacteristicTypeTargetTemperature: "targetTemperature",
        HMCharacteristicTypeCurrentRelativeHumidity: "humidity",
        HMCharacteristicTypeMotionDetected: "motion",
        HMCharacteristicTypeContactState: "contact",
        HMCharacteristicTypeOccupancyDetected: "occupancy",
        HMCharacteristicTypeLeakDetected: "leak",
        HMCharacteristicTypeCurrentLockMechanismState: "lock",
        HMCharacteristicTypeTargetLockMechanismState: "targetLock",
        HMCharacteristicTypeCurrentDoorState: "door",
        HMCharacteristicTypeTargetDoorState: "targetDoor",
        HMCharacteristicTypeActive: "active",
        HMCharacteristicTypeBatteryLevel: "battery",
    ]

    /// Characteristics whose changes are passed on as events (shown in the closed notch).
    static let eventKinds: [String: String] = [
        HMCharacteristicTypeMotionDetected: "motion",
        HMCharacteristicTypeContactState: "contact",
        HMCharacteristicTypeOccupancyDetected: "occupancy",
        HMCharacteristicTypeLeakDetected: "leak",
    ]
}

enum HelperError: LocalizedError {
    case notFound, unauthorized
    var errorDescription: String? {
        switch self {
        case .notFound: return "Not found."
        case .unauthorized: return "Wrong token."
        }
    }
}
