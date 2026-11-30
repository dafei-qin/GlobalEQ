import CoreAudio
import Foundation

struct CoreAudioError: LocalizedError {
    let message: String
    var status: OSStatus = noErr

    var errorDescription: String? {
        status == noErr ? message : "\(message) (OSStatus \(status) \(fourCC(status)))"
    }

    private func fourCC(_ s: OSStatus) -> String {
        let n = UInt32(bitPattern: s)
        let bytes = [UInt8((n >> 24) & 0xFF), UInt8((n >> 16) & 0xFF), UInt8((n >> 8) & 0xFF), UInt8(n & 0xFF)]
        guard bytes.allSatisfy({ $0 >= 32 && $0 < 127 }) else { return "" }
        return "'" + String(decoding: bytes, as: UTF8.self) + "'"
    }
}

struct AudioOutputDevice: Identifiable, Hashable {
    let id: AudioObjectID
    let uid: String
    let name: String
}

enum CAHelper {
    static let system = AudioObjectID(kAudioObjectSystemObject)
    static let unknown = AudioObjectID(kAudioObjectUnknown)

    static func address(_ selector: AudioObjectPropertySelector,
                        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func read<T>(_ object: AudioObjectID,
                        _ selector: AudioObjectPropertySelector,
                        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                        default initial: T) throws -> T {
        var addr = address(selector, scope: scope)
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(object, &addr, 0, nil, &size, $0)
        }
        guard status == noErr else { throw CoreAudioError(message: L10n.translate("Failed to read audio property"), status: status) }
        return value
    }

    static func readIDs(_ object: AudioObjectID,
                        _ selector: AudioObjectPropertySelector,
                        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
        var addr = address(selector, scope: scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    static func readString(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var addr = address(selector)
        var ref: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &ref)
        guard status == noErr, let ref else { return nil }
        return ref.takeRetainedValue() as String
    }

    static func streamCount(_ device: AudioObjectID, scope: AudioObjectPropertyScope) -> Int {
        readIDs(device, kAudioDevicePropertyStreams, scope: scope).count
    }

    static func defaultOutputDevice() -> AudioObjectID {
        (try? read(system, kAudioHardwarePropertyDefaultOutputDevice, default: unknown)) ?? unknown
    }

    static func outputDevices() -> [AudioOutputDevice] {
        readIDs(system, kAudioHardwarePropertyDevices).compactMap { id in
            guard streamCount(id, scope: kAudioObjectPropertyScopeOutput) > 0,
                  let uid = readString(id, kAudioDevicePropertyDeviceUID),
                  !uid.hasPrefix("com.globaleq.") else { return nil }
            let name = readString(id, kAudioObjectPropertyName) ?? uid
            return AudioOutputDevice(id: id, uid: uid, name: name)
        }
    }

    struct AudioProcess {
        let object: AudioObjectID
        let pid: pid_t
        let bundleID: String
        let isRunningOutput: Bool
    }

    /// Lists all client processes registered with Core Audio (macOS 14+).
    static func audioProcesses() -> [AudioProcess] {
        readIDs(system, kAudioHardwarePropertyProcessObjectList).compactMap { obj in
            guard let pid = try? read(obj, kAudioProcessPropertyPID, default: pid_t(-1)), pid > 0 else { return nil }
            let bid = readString(obj, kAudioProcessPropertyBundleID) ?? ""
            let out = ((try? read(obj, kAudioProcessPropertyIsRunningOutput, default: UInt32(0))) ?? 0) != 0
            return AudioProcess(object: obj, pid: pid, bundleID: bid, isRunningOutput: out)
        }
    }

    static func processObject(for pid: pid_t) -> AudioObjectID {
        var addr = address(kAudioHardwarePropertyTranslatePIDToProcessObject)
        var qualifier = pid
        var object = unknown
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(system, &addr, UInt32(MemoryLayout<pid_t>.size), &qualifier, &size, &object)
        return status == noErr ? object : unknown
    }
}

/// Owns a Core Audio property listener and removes it on deinit.
final class PropertyListener {
    private let object: AudioObjectID
    private var addr: AudioObjectPropertyAddress
    private let block: AudioObjectPropertyListenerBlock

    init?(object: AudioObjectID, selector: AudioObjectPropertySelector,
          scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
          handler: @escaping () -> Void) {
        self.object = object
        self.addr = CAHelper.address(selector, scope: scope)
        self.block = { _, _ in handler() }
        guard AudioObjectAddPropertyListenerBlock(object, &addr, DispatchQueue.main, block) == noErr else { return nil }
    }

    deinit {
        AudioObjectRemovePropertyListenerBlock(object, &addr, DispatchQueue.main, block)
    }
}
