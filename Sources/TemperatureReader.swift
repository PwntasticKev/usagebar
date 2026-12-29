import Foundation

/// Hottest chip temperature, from the Apple Silicon die sensors. macOS has no public API for this, so it asks
/// IOKit's HID sensor service. That needs no permissions, and is looked up at runtime so a macOS release
/// (or an Intel Mac) without it just means "no temperature".
enum TemperatureReader {
    private typealias CreateClient = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
    private typealias SetMatching = @convention(c) (CFTypeRef, CFDictionary) -> Int32
    private typealias CopyServices = @convention(c) (CFTypeRef) -> Unmanaged<CFArray>?
    private typealias CopyProperty = @convention(c) (CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?
    private typealias CopyEvent = @convention(c) (CFTypeRef, Int64, Int32, Int64) -> Unmanaged<CFTypeRef>?
    private typealias GetFloat = @convention(c) (CFTypeRef, Int32) -> Double

    private struct API {
        let client: CFTypeRef
        let copyServices: CopyServices
        let copyProperty: CopyProperty
        let copyEvent: CopyEvent
        let getFloat: GetFloat
    }

    // Apple vendor usage page and usage for temperature sensors, and the matching HID event type.
    private static let sensorMatch = ["PrimaryUsagePage": 0xFF00, "PrimaryUsage": 0x0005] as CFDictionary
    private static let temperatureEvent: Int64 = 15
    private static let temperatureField = Int32(temperatureEvent << 16)
    /// Unpowered sensors report values far outside this range (for example −9200).
    private static let plausibleCelsius: ClosedRange<Double> = 1...130

    private static let api: API? = loadAPI()
    private static let sensors: [CFTypeRef] = findSensors()

    /// Whether this Mac has readable die sensors. Decides if the card reserves room for a temperature.
    static let isSupported = cpuCelsius() != nil

    /// Takes several milliseconds, so call it off the main thread.
    static func cpuCelsius() -> Double? {
        guard let api else { return nil }
        return sensors
            .compactMap { sensor -> Double? in
                guard let event = api.copyEvent(sensor, temperatureEvent, 0, 0)?.takeRetainedValue() else { return nil }
                return api.getFloat(event, temperatureField)
            }
            .filter(plausibleCelsius.contains)
            .max()
    }

    /// "PMU tdie…" on M2 and later, "pACC/eACC MTR Temp…" on M1. Skips battery, SSD and calibration sensors.
    private static func isDieSensor(_ name: String) -> Bool {
        name.contains("tdie") || name.contains("ACC MTR Temp")
    }

    private static func findSensors() -> [CFTypeRef] {
        guard let api, let services = api.copyServices(api.client)?.takeRetainedValue() as? [CFTypeRef] else { return [] }
        let named = services.compactMap { service -> (String, CFTypeRef)? in
            guard let name = api.copyProperty(service, "Product" as CFString)?.takeRetainedValue() as? String,
                  isDieSensor(name) else { return nil }
            return (name, service)
        }
        // macOS lists each sensor several times; one of each is enough and keeps reads quick.
        return Array(Dictionary(named, uniquingKeysWith: { first, _ in first }).values)
    }

    private static func loadAPI() -> API? {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY),
              let create = dlsym(handle, "IOHIDEventSystemClientCreate"),
              let setMatching = dlsym(handle, "IOHIDEventSystemClientSetMatching"),
              let copyServices = dlsym(handle, "IOHIDEventSystemClientCopyServices"),
              let copyProperty = dlsym(handle, "IOHIDServiceClientCopyProperty"),
              let copyEvent = dlsym(handle, "IOHIDServiceClientCopyEvent"),
              let getFloat = dlsym(handle, "IOHIDEventGetFloatValue"),
              let client = unsafeBitCast(create, to: CreateClient.self)(kCFAllocatorDefault)?.takeRetainedValue()
        else {
            NSLog("UsageBar: temperature sensors unavailable; the CPU row will show load only")
            return nil
        }
        _ = unsafeBitCast(setMatching, to: SetMatching.self)(client, sensorMatch)
        return API(
            client: client,
            copyServices: unsafeBitCast(copyServices, to: CopyServices.self),
            copyProperty: unsafeBitCast(copyProperty, to: CopyProperty.self),
            copyEvent: unsafeBitCast(copyEvent, to: CopyEvent.self),
            getFloat: unsafeBitCast(getFloat, to: GetFloat.self)
        )
    }
}
