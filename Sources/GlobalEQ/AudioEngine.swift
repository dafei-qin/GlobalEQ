import CoreAudio
import Foundation

/// An app whose volume is controlled individually (may span several audio processes, e.g. a browser's audio helper).
struct TapGroup {
    let key: String
    let objects: [AudioObjectID]
    let gain: Float
}

/// System-wide audio pipeline built on Core Audio process taps:
/// - Tap 0: global tap that excludes this app and every individually controlled app
/// - Tap 1…n: one tap per controlled app
/// Every tap mutes the original output and joins one private aggregate device (real output device + taps).
/// The IOProc mixes by per-app gain → EQ → writes to the real output device.
final class SystemAudioEngine {
    let processor = EQProcessor()
    private(set) var isRunning = false
    private(set) var deviceName = ""
    private(set) var deviceUID = ""
    private(set) var signature = ""
    /// Slot → app key (slot 0 is the global tap, nil)
    private(set) var slotKeys: [String?] = []

    var onConfigurationChange: (() -> Void)?

    private var tapIDs: [AudioObjectID] = []
    private var aggregateID = CAHelper.unknown
    private var ioProcID: AudioDeviceIOProcID?
    private var rateListener: PropertyListener?

    deinit { stop() }

    func start(preferredUID: String?, groups: [TapGroup], signature: String) throws {
        stop()
        do {
            try startChain(preferredUID: preferredUID, groups: groups)
            self.signature = signature
        } catch {
            stop()
            throw error
        }
    }

    private func makeTap(_ desc: CATapDescription, name: String) throws -> (AudioObjectID, String) {
        desc.name = name
        desc.uuid = UUID()
        desc.isPrivate = true
        desc.muteBehavior = .mutedWhenTapped
        var tap = CAHelper.unknown
        let status = AudioHardwareCreateProcessTap(desc, &tap)
        guard status == noErr else { throw CoreAudioError(message: T("Failed to create system audio tap"), status: status) }
        tapIDs.append(tap)
        return (tap, desc.uuid.uuidString)
    }

    private func startChain(preferredUID: String?, groups: [TapGroup]) throws {
        let devices = CAHelper.outputDevices()
        var device: AudioOutputDevice?
        if let uid = preferredUID, !uid.isEmpty {
            device = devices.first { $0.uid == uid }
        }
        if device == nil {
            let def = CAHelper.defaultOutputDevice()
            device = devices.first { $0.id == def }
        }
        guard let out = device else { throw CoreAudioError(message: T("No available output device")) }

        var selfObject = CAHelper.processObject(for: getpid())
        if selfObject == CAHelper.unknown {
            Thread.sleep(forTimeInterval: 0.2)
            selfObject = CAHelper.processObject(for: getpid())
        }
        guard selfObject != CAHelper.unknown else {
            throw CoreAudioError(message: T("Unable to locate this process in Core Audio"))
        }

        // 1. Global tap: exclude ourselves (prevents feedback) and every individually controlled app
        let excluded = [selfObject] + groups.flatMap(\.objects)
        let (globalTap, globalUUID) = try makeTap(CATapDescription(stereoGlobalTapButExcludeProcesses: excluded),
                                                 name: "GlobalEQ Global Tap")
        var slotOfTap: [AudioObjectID: Int] = [globalTap: 0]
        var tapUUIDs = [globalUUID]
        var keys: [String?] = [nil]
        var slotGains: [Float] = [1]

        // 2. One tap per controlled app; skip on failure (that app then plays at its original volume)
        for g in groups where !g.objects.isEmpty && keys.count < EQProcessor.maxSlots {
            guard let (tap, uuid) = try? makeTap(CATapDescription(stereoMixdownOfProcesses: g.objects),
                                                 name: "GlobalEQ App Tap \(g.key)") else { continue }
            slotOfTap[tap] = keys.count
            tapUUIDs.append(uuid)
            keys.append(g.key)
            slotGains.append(g.gain)
        }

        // 3. Private aggregate device: real output device + all taps
        let aggDesc: [String: Any] = [
            kAudioAggregateDeviceNameKey: "GlobalEQ Aggregate",
            kAudioAggregateDeviceUIDKey: "com.globaleq.aggregate.\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: out.uid,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: out.uid]],
            kAudioAggregateDeviceTapListKey: tapUUIDs.map {
                [kAudioSubTapUIDKey: $0, kAudioSubTapDriftCompensationKey: true] as [String: Any]
            },
        ]
        var agg = CAHelper.unknown
        var status = AudioHardwareCreateAggregateDevice(aggDesc as CFDictionary, &agg)
        guard status == noErr else { throw CoreAudioError(message: T("Failed to create aggregate device"), status: status) }
        aggregateID = agg

        // 4. Map streams → slots following the actual tap order in the aggregate device
        var tapOfUUID: [String: AudioObjectID] = [:]
        for tap in tapIDs {
            if let u = CAHelper.readString(tap, kAudioTapPropertyUID) { tapOfUUID[u.uppercased()] = tap }
        }
        var order: [AudioObjectID] = CAHelper.readIDs(agg, kAudioAggregateDevicePropertySubTapList).compactMap { sub in
            if slotOfTap[sub] != nil { return sub }
            guard let u = CAHelper.readString(sub, kAudioTapPropertyUID) else { return nil }
            return tapOfUUID[u.uppercased()]
        }
        if Set(order) != Set(tapIDs) || order.count != tapIDs.count { order = tapIDs }
        var streams: [EQProcessor.StreamLayout] = []
        var tapRate = 0.0
        for tap in order {
            guard let slot = slotOfTap[tap] else { continue }
            let fmt = (try? CAHelper.read(tap, kAudioTapPropertyFormat, default: AudioStreamBasicDescription()))
                ?? AudioStreamBasicDescription()
            if tapRate == 0 { tapRate = fmt.mSampleRate }
            let ch = max(1, Int(fmt.mChannelsPerFrame))
            if (fmt.mFormatFlags & kAudioFormatFlagIsNonInterleaved) == 0 {
                streams.append(.init(slot: slot, channelOffset: 0, channels: ch))
            } else {
                for c in 0..<ch { streams.append(.init(slot: slot, channelOffset: c, channels: 1)) }
            }
        }

        let rate = (try? CAHelper.read(agg, kAudioDevicePropertyNominalSampleRate, default: Float64(0))) ?? 0
        processor.configure(sampleRate: rate > 0 ? rate : tapRate, streams: streams, slotGains: slotGains)

        // 5. Real-time callback
        let dsp = processor
        var procID: AudioDeviceIOProcID?
        status = AudioDeviceCreateIOProcIDWithBlock(&procID, agg, nil) { _, inData, _, outData, _ in
            dsp.process(input: inData, output: outData)
        }
        guard status == noErr, let procID else { throw CoreAudioError(message: T("Failed to create audio callback"), status: status) }
        ioProcID = procID

        // 6. Disable the output device's own mic streams (keeps Bluetooth headsets out of low-quality call mode)
        let deviceInputs = CAHelper.streamCount(out.id, scope: kAudioObjectPropertyScopeInput)
        if deviceInputs > 0 { disableInputStreams(count: deviceInputs, keep: streams.count, procID: procID) }

        status = AudioDeviceStart(agg, procID)
        guard status == noErr else { throw CoreAudioError(message: T("Failed to start audio device"), status: status) }

        rateListener = PropertyListener(object: agg, selector: kAudioDevicePropertyNominalSampleRate) { [weak self] in
            self?.onConfigurationChange?()
        }

        isRunning = true
        deviceName = out.name
        deviceUID = out.uid
        slotKeys = keys
    }

    private func disableInputStreams(count: Int, keep: Int, procID: AudioDeviceIOProcID) {
        var addr = CAHelper.address(kAudioDevicePropertyIOProcStreamUsage, scope: kAudioObjectPropertyScopeInput)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(aggregateID, &addr, 0, nil, &size) == noErr, size > 0 else { return }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: 16)
        defer { raw.deallocate() }
        raw.initializeMemory(as: UInt8.self, repeating: 0, count: Int(size))
        raw.storeBytes(of: unsafeBitCast(procID, to: UnsafeMutableRawPointer.self), as: UnsafeMutableRawPointer.self)
        guard AudioObjectGetPropertyData(aggregateID, &addr, 0, nil, &size, raw) == noErr else { return }
        let ptrSize = MemoryLayout<UnsafeMutableRawPointer>.size
        let numStreams = Int(raw.load(fromByteOffset: ptrSize, as: UInt32.self))
        let flags = (raw + ptrSize + 4).assumingMemoryBound(to: UInt32.self)
        // Sub-device input streams come before tap streams; tap streams must stay enabled
        for i in 0..<min(count, max(0, numStreams - keep)) { flags[i] = 0 }
        AudioObjectSetPropertyData(aggregateID, &addr, 0, nil, size, raw)
    }

    func stop() {
        rateListener = nil
        if aggregateID != CAHelper.unknown {
            if let p = ioProcID {
                AudioDeviceStop(aggregateID, p)
                AudioDeviceDestroyIOProcID(aggregateID, p)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        for tap in tapIDs { AudioHardwareDestroyProcessTap(tap) }
        tapIDs = []
        ioProcID = nil
        aggregateID = CAHelper.unknown
        isRunning = false
        deviceName = ""
        deviceUID = ""
        signature = ""
        slotKeys = []
    }
}
