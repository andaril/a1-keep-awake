import Foundation
import IOKit

/// Клиент IOHID живёт только во время опроса. Список служб читаем заново:
/// датчики могут пропадать после сна и появляться после пробуждения.
final class Temperature {
    private var client: CFTypeRef?

    func read() -> [String: Double] {
        guard let api = HID.shared else { return [:] }
        if client == nil {
            guard let connection = api.create(nil)?.takeRetainedValue() else { return [:] }
            _ = api.match(connection, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
            client = connection
        }
        guard let connection = client,
            let list = api.services(connection)?.takeRetainedValue() as? [CFTypeRef]
        else {
            client = nil
            return [:]
        }

        // Старшие 16 бит поля температуры содержат тип события IOHID.
        let temperatureEvent: Int64 = 15
        let temperatureField = Int32(temperatureEvent << 16)
        var readings = [String: Double]()
        for sensor in list {
            guard let name = api.property(sensor, "Product" as CFString)?.takeRetainedValue() as? String,
                let sample = api.event(sensor, temperatureEvent, 0, 0)?.takeRetainedValue()
            else { continue }
            let degrees = api.value(sample, temperatureField)
            guard (10...125).contains(degrees) else { continue }
            // При совпадении имён порог должен учитывать самый горячий датчик.
            readings[name] = max(readings[name] ?? 0, degrees)
        }
        // После перезапуска системной службы заново подключаемся при следующем опросе.
        if readings.isEmpty { client = nil }
        return readings
    }
}

// Неофициальные функции могут отсутствовать в другой версии macOS.
// Получаем указатели один раз, при первом включении экспериментальных датчиков.
private struct HID {
    static let shared = HID()
    typealias Ref = Unmanaged<CFTypeRef>
    let create: @convention(c) (CFAllocator?) -> Ref?
    let match: @convention(c) (CFTypeRef, CFDictionary) -> Int32
    let services: @convention(c) (CFTypeRef) -> Unmanaged<CFArray>?
    let property: @convention(c) (CFTypeRef, CFString) -> Ref?
    let event: @convention(c) (CFTypeRef, Int64, Int32, Int64) -> Ref?
    let value: @convention(c) (CFTypeRef, Int32) -> Double

    private init?() {
        let handle = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
        guard let create = dlsym(handle, "IOHIDEventSystemClientCreate"),
            let match = dlsym(handle, "IOHIDEventSystemClientSetMatching"),
            let services = dlsym(handle, "IOHIDEventSystemClientCopyServices"),
            let property = dlsym(handle, "IOHIDServiceClientCopyProperty"),
            let event = dlsym(handle, "IOHIDServiceClientCopyEvent"),
            let value = dlsym(handle, "IOHIDEventGetFloatValue")
        else { return nil }
        self.create = unsafeBitCast(create, to: type(of: self.create))
        self.match = unsafeBitCast(match, to: type(of: self.match))
        self.services = unsafeBitCast(services, to: type(of: self.services))
        self.property = unsafeBitCast(property, to: type(of: self.property))
        self.event = unsafeBitCast(event, to: type(of: self.event))
        self.value = unsafeBitCast(value, to: type(of: self.value))
    }
}
