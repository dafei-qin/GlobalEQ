import AppKit
import CoreAudio
import Foundation

/// Remembered per-app volume setting (key = app bundle ID).
struct AppVolumeSetting: Codable, Equatable {
    var volume: Double
    var muted: Bool
    var name: String
}

/// An app shown in the mixer.
struct AudioApp: Identifiable, Equatable {
    let id: String
    var name: String
    var icon: NSImage
    var isPlaying: Bool
    var isRunning: Bool
    var objects: [AudioObjectID]

    static func == (l: AudioApp, r: AudioApp) -> Bool {
        l.id == r.id && l.name == r.name && l.isPlaying == r.isPlaying && l.isRunning == r.isRunning && l.objects == r.objects
    }
}

struct ResolvedApp {
    let key: String
    let name: String
    let icon: NSImage
}

/// Attributes audio processes to user-visible apps:
/// helpers such as browser audio services or WebKit GPU processes are merged into their parent app.
enum AppResolver {
    private typealias ResponsibleFn = @convention(c) (pid_t) -> pid_t
    private static let responsibleFn: ResponsibleFn? = {
        guard let handle = dlopen(nil, RTLD_NOW),
              let sym = dlsym(handle, "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(sym, to: ResponsibleFn.self)
    }()

    private static var cache: [pid_t: ResolvedApp] = [:]

    static func resolve(pid: pid_t, processBundleID: String) -> ResolvedApp? {
        if let hit = cache[pid] { return hit }
        let r = lookup(pid: pid, bid: processBundleID)
        if let r { cache[pid] = r }
        return r
    }

    static func prune(alive: Set<pid_t>) {
        cache = cache.filter { alive.contains($0.key) }
    }

    private static func lookup(pid: pid_t, bid: String) -> ResolvedApp? {
        // 1. The system's "responsible process" (helper → main app)
        if let fn = responsibleFn {
            let rp = fn(pid)
            if rp > 0, let app = NSRunningApplication(processIdentifier: rp), let r = make(app) { return r }
        }
        // 2. The process itself is a regular app
        if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular, let r = make(app) {
            return r
        }
        guard !bid.isEmpty else { return nil }
        // 3. Bundle ID prefix match (com.google.Chrome.helper → com.google.Chrome)
        let owner = NSWorkspace.shared.runningApplications
            .filter { a in
                guard let b = a.bundleIdentifier, a.activationPolicy == .regular else { return false }
                return bid.hasPrefix(b + ".")
            }
            .max { ($0.bundleIdentifier?.count ?? 0) < ($1.bundleIdentifier?.count ?? 0) }
        if let owner, let r = make(owner) { return r }
        if let app = NSRunningApplication(processIdentifier: pid), let r = make(app) { return r }
        // 4. System processes, etc.
        return ResolvedApp(key: bid, name: displayName(for: bid), icon: icon(forBundleID: bid))
    }

    private static func make(_ app: NSRunningApplication) -> ResolvedApp? {
        guard let b = app.bundleIdentifier else { return nil }
        return ResolvedApp(key: b, name: app.localizedName ?? displayName(for: b), icon: app.icon ?? icon(forBundleID: b))
    }

    static func icon(forBundleID bid: String) -> NSImage {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()
    }

    static func displayName(for bid: String) -> String {
        let known = [
            "com.apple.systemsoundserverd": "System Sounds",
            "com.apple.WebKit.GPU": "Web Content (WebKit)",
            "com.apple.siri": "Siri",
        ]
        if let n = known[bid] { return n }
        return bid.split(separator: ".").last.map(String.init) ?? bid
    }
}
