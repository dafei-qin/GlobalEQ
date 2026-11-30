import Foundation

struct EQPreset: Codable, Hashable, Identifiable {
    var id: String { name }
    var name: String
    var gains: [Double]
    var preamp: Double
}

/// Bands: 32 64 125 250 500 1k 2k 4k 8k 16k (based on iTunes / Apple Music / eqMac presets).
enum BuiltInPresets {
    static let flatName = "Flat"

    static let all: [EQPreset] = [
        p(flatName,          [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        p("Bass Booster",    [5.5, 4.3, 3.4, 2.4, 1.1, 0, 0, 0, 0, 0], -4),
        p("Bass Reducer",    [-5.5, -4.3, -3.4, -2.4, -1.1, 0, 0, 0, 0, 0]),
        p("Treble Booster",  [0, 0, 0, 0, 0, 1.1, 2.4, 3.4, 4.3, 5.5], -4),
        p("Treble Reducer",  [0, 0, 0, 0, 0, -1.1, -2.4, -3.4, -4.3, -5.5]),
        p("Vocal Booster",   [-1.5, -3, -3, 1.5, 3.5, 3.5, 3, 1.5, 0, -1.5], -3),
        p("Loudness",        [6, 4, 0, 0, -2, 0, -1, -5, 5, 1], -4),
        p("Pop",             [-1.5, -1, 0, 2, 4, 4, 2, 0, -1, -1.5], -3),
        p("Rock",            [5, 4, 3, 1.5, -0.5, -1, 0.5, 2.5, 3.5, 4.5], -4),
        p("Jazz",            [4, 3, 1.5, 2.25, -1.5, -1.5, 0, 1.5, 3, 3.75], -3),
        p("Classical",       [4.75, 3.75, 3, 2.5, -1.5, -1.5, 0, 2.25, 3.25, 3.75], -3),
        p("Electronic",      [4.25, 3.75, 1.25, 0, -2, 2.25, 1, 1.25, 4.25, 4.75], -4),
        p("Hip-Hop",         [5, 4.25, 1.5, 3, -1, -1, 1.5, -0.5, 2, 3], -4),
        p("R&B",             [2.6, 7, 5.6, 1.3, -2.2, -1.5, 2.3, 2.6, 3, 3.5], -5),
        p("Dance",           [3.5, 6.5, 5, 0, 2, 3.5, 5, 4.5, 3.5, 0], -5),
        p("Acoustic",        [5, 5, 4, 1, 2, 2, 3.5, 4, 3.5, 2], -4),
        p("Laptop Speakers", [0, 3.5, 4.5, 3, 0.5, -1, 0, 1.5, 2.5, 1], -3),
        p("Late Night",      [-4, -3, -1.5, 0, 1, 2, 2, 1, 0, -1]),
    ]

    private static func p(_ name: String, _ gains: [Double], _ preamp: Double = 0) -> EQPreset {
        EQPreset(name: name, gains: gains, preamp: preamp)
    }
}
