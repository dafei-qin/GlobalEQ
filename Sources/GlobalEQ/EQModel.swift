import AppKit
import CoreAudio
import Foundation
import ServiceManagement

enum EngineStatus: Equatable {
    case off
    case running(String)
    case error(String)
}

/// App state: EQ parameters, presets, per-app volume, output device, engine lifecycle and persistence.
final class EQModel: ObservableObject {
    static let customName = "Custom"

    /// Built-in and "Custom" names are stored in English and translated for display.
    var presetDisplayName: String {
        customPresets.contains(where: { $0.name == presetName }) ? presetName : T(presetName)
    }

    @Published var gains: [Double] {
        didSet { parametersChanged() }
    }
    @Published var preamp: Double {
        didSet { parametersChanged() }
    }
    /// Equalizer switch (per-app volume works independently of it)
    @Published var enabled: Bool {
        didSet {
            guard oldValue != enabled else { return }
            defaults.set(enabled, forKey: Keys.enabled)
            engine.processor.setEQActive(enabled)
            reconcileEngine()
        }
    }
    @Published var outputUID: String {
        didSet {
            guard oldValue != outputUID else { return }
            defaults.set(outputUID, forKey: Keys.output)
            scheduleRestart(delay: 0.05)
        }
    }
    @Published private(set) var presetName: String
    @Published private(set) var customPresets: [EQPreset]
    @Published private(set) var devices: [AudioOutputDevice] = []
    @Published private(set) var status: EngineStatus = .off
    @Published private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled

    // Per-app volume
    @Published private(set) var audioApps: [AudioApp] = []
    @Published private(set) var appSettings: [String: AppVolumeSetting]

    private let engine = SystemAudioEngine()
    private let defaults = UserDefaults.standard
    private var applyingPreset = false
    private var restartWork: DispatchWorkItem?
    private var listeners: [PropertyListener] = []
    private var pollTimer: Timer?
    private var groupsByKey: [String: [AudioObjectID]] = [:]
    private var seenPlaying = Set<String>()
    private var failedSignature: String?
    private let selfBundleID = Bundle.main.bundleIdentifier ?? "com.globaleq.app"

    private enum Keys {
        static let gains = "gains", preamp = "preamp", enabled = "enabled"
        static let output = "outputUID", preset = "presetName", custom = "customPresets"
        static let appVolumes = "appVolumes"
    }

    init() {
        let savedGains = defaults.array(forKey: Keys.gains) as? [Double]
        gains = (savedGains?.count == EQProcessor.bandCount) ? savedGains! : Array(repeating: 0, count: EQProcessor.bandCount)
        preamp = defaults.double(forKey: Keys.preamp)
        enabled = defaults.object(forKey: Keys.enabled) as? Bool ?? true
        outputUID = defaults.string(forKey: Keys.output) ?? ""
        presetName = defaults.string(forKey: Keys.preset) ?? BuiltInPresets.flatName
        if let data = defaults.data(forKey: Keys.custom),
           let list = try? JSONDecoder().decode([EQPreset].self, from: data) {
            customPresets = list
        } else {
            customPresets = []
        }
        if let data = defaults.data(forKey: Keys.appVolumes),
           let map = try? JSONDecoder().decode([String: AppVolumeSetting].self, from: data) {
            appSettings = map
        } else {
            appSettings = [:]
        }

        engine.processor.update(gains: gains, preamp: preamp)
        engine.processor.setEQActive(enabled)
        engine.onConfigurationChange = { [weak self] in self?.scheduleRestart() }
        refreshDevices()
        installSystemListeners()
        refreshAudioApps()   // starts the engine if needed

        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refreshAudioApps() }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer

        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            self?.engine.stop()
        }
    }

    // MARK: - EQ parameters & presets

    private func parametersChanged() {
        engine.processor.update(gains: gains, preamp: preamp)
        defaults.set(gains, forKey: Keys.gains)
        defaults.set(preamp, forKey: Keys.preamp)
        if !applyingPreset, presetName != Self.customName {
            presetName = Self.customName
            defaults.set(presetName, forKey: Keys.preset)
        }
    }

    func apply(_ preset: EQPreset) {
        applyingPreset = true
        gains = preset.gains
        preamp = preset.preamp
        applyingPreset = false
        presetName = preset.name
        defaults.set(presetName, forKey: Keys.preset)
    }

    func resetFlat() {
        if let flat = BuiltInPresets.all.first { apply(flat) }
    }

    func setGain(_ value: Double, band: Int) {
        gains[band] = value
    }

    func saveCustomPreset(named raw: String) {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != Self.customName else { return }
        let preset = EQPreset(name: name, gains: gains, preamp: preamp)
        customPresets.removeAll { $0.name == name }
        customPresets.append(preset)
        persistCustomPresets()
        presetName = name
        defaults.set(presetName, forKey: Keys.preset)
    }

    func deleteCustomPreset(_ preset: EQPreset) {
        customPresets.removeAll { $0.name == preset.name }
        persistCustomPresets()
        if presetName == preset.name {
            presetName = Self.customName
            defaults.set(presetName, forKey: Keys.preset)
        }
    }

    private func persistCustomPresets() {
        if let data = try? JSONEncoder().encode(customPresets) {
            defaults.set(data, forKey: Keys.custom)
        }
    }

    // MARK: - Per-app volume

    func volume(for key: String) -> Double { appSettings[key]?.volume ?? 1 }
    func isMuted(_ key: String) -> Bool { appSettings[key]?.muted ?? false }

    func setAppVolume(_ value: Double, for app: AudioApp) {
        var s = appSettings[app.id] ?? AppVolumeSetting(volume: 1, muted: false, name: app.name)
        s.volume = abs(value - 1) < 0.03 ? 1 : max(0, min(1.5, value))
        s.name = app.name
        if s.volume > 0 { s.muted = false }
        appSettings[app.id] = s
        persistAppSettings()
        reconcileEngine()
    }

    func toggleMute(_ app: AudioApp) {
        var s = appSettings[app.id] ?? AppVolumeSetting(volume: 1, muted: false, name: app.name)
        s.muted.toggle()
        s.name = app.name
        appSettings[app.id] = s
        persistAppSettings()
        reconcileEngine()
    }

    /// Reset to 100% and forget the saved setting.
    func forgetApp(_ key: String) {
        appSettings[key] = nil
        persistAppSettings()
        refreshAudioApps()
    }

    func resetAllApps() {
        appSettings = [:]
        persistAppSettings()
        refreshAudioApps()
    }

    private func appGain(_ key: String) -> Float {
        guard let s = appSettings[key] else { return 1 }
        return s.muted ? 0 : Float(s.volume)
    }

    private func persistAppSettings() {
        if let data = try? JSONEncoder().encode(appSettings) {
            defaults.set(data, forKey: Keys.appVolumes)
        }
    }

    /// Scans audio processes, groups them by app, refreshes the list and syncs the audio pipeline.
    func refreshAudioApps() {
        let myPID = getpid()
        let procs = CAHelper.audioProcesses()
        AppResolver.prune(alive: Set(procs.map(\.pid)))

        var map: [String: AudioApp] = [:]
        for p in procs where p.pid != myPID {
            guard let r = AppResolver.resolve(pid: p.pid, processBundleID: p.bundleID), r.key != selfBundleID else { continue }
            var e = map[r.key] ?? AudioApp(id: r.key, name: r.name, icon: r.icon, isPlaying: false, isRunning: true, objects: [])
            e.objects.append(p.object)
            if p.isRunningOutput { e.isPlaying = true }
            map[r.key] = e
        }
        groupsByKey = map.mapValues { $0.objects.sorted() }
        for (k, e) in map where e.isPlaying { seenPlaying.insert(k) }
        seenPlaying = seenPlaying.filter { map[$0] != nil }

        var list = map.values
            .filter { $0.isPlaying || seenPlaying.contains($0.id) || appSettings[$0.id] != nil }
            .map { app -> AudioApp in var a = app; a.objects.sort(); return a }
        for (k, s) in appSettings where map[k] == nil {
            list.append(AudioApp(id: k, name: s.name, icon: AppResolver.icon(forBundleID: k),
                                 isPlaying: false, isRunning: false, objects: []))
        }
        list.sort {
            if $0.isRunning != $1.isRunning { return $0.isRunning }
            if $0.isPlaying != $1.isPlaying { return $0.isPlaying }
            return $0.name.localizedCompare($1.name) == .orderedAscending
        }
        if list != audioApps { audioApps = list }

        reconcileEngine()
    }

    // MARK: - Engine

    /// Decides whether the engine should run and whether taps need rebuilding, based on the EQ switch and remembered apps.
    private func reconcileEngine(force: Bool = false) {
        let groups = appSettings.keys.sorted().compactMap { k -> TapGroup? in
            guard let objs = groupsByKey[k], !objs.isEmpty else { return nil }
            return TapGroup(key: k, objects: objs, gain: appGain(k))
        }
        guard enabled || !groups.isEmpty else {
            if engine.isRunning || status != .off { stopEngine() }
            failedSignature = nil
            return
        }
        let sig = groups.map { "\($0.key)=" + $0.objects.map { String($0) }.joined(separator: ",") }.joined(separator: ";")

        if !force && engine.isRunning && sig == engine.signature {
            engine.processor.setSlotGains(engine.slotKeys.map { $0.map(appGain) ?? 1 })
            return
        }
        if !force && !engine.isRunning && failedSignature == sig { return }

        restartWork?.cancel()
        do {
            try engine.start(preferredUID: outputUID.isEmpty ? nil : outputUID, groups: groups, signature: sig)
            failedSignature = nil
            status = .running(engine.deviceName)
        } catch {
            failedSignature = sig
            status = .error(error.localizedDescription)
        }
    }

    private func stopEngine() {
        restartWork?.cancel()
        engine.stop()
        status = .off
    }

    private func scheduleRestart(delay: TimeInterval = 0.4) {
        restartWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.reconcileEngine(force: true) }
        restartWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    // MARK: - Device & process listeners

    private func installSystemListeners() {
        if let l = PropertyListener(object: CAHelper.system, selector: kAudioHardwarePropertyDevices, handler: { [weak self] in
            self?.devicesChanged()
        }) { listeners.append(l) }
        if let l = PropertyListener(object: CAHelper.system, selector: kAudioHardwarePropertyDefaultOutputDevice, handler: { [weak self] in
            guard let self, self.engine.isRunning, self.outputUID.isEmpty else { return }
            self.scheduleRestart()
        }) { listeners.append(l) }
        if let l = PropertyListener(object: CAHelper.system, selector: kAudioHardwarePropertyProcessObjectList, handler: { [weak self] in
            self?.refreshAudioApps()
        }) { listeners.append(l) }
    }

    private func refreshDevices() {
        devices = CAHelper.outputDevices()
    }

    private func devicesChanged() {
        refreshDevices()
        if engine.isRunning, !devices.contains(where: { $0.uid == engine.deviceUID }) {
            scheduleRestart()
        } else if !engine.isRunning, case .error = status {
            scheduleRestart()
        }
    }

    // MARK: - System

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            status = .error(T("Failed to update Launch at Login: %@", error.localizedDescription))
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func openAudioCapturePrivacy() {
        let urls = [
            "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture",
        ]
        for s in urls {
            if let url = URL(string: s), NSWorkspace.shared.open(url) { return }
        }
    }
}
