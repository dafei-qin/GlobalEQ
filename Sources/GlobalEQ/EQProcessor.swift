import CoreAudio
import Foundation
import os

/// Real-time mixer + 10-band parametric equalizer.
/// Each tap maps to a "slot" (slot 0 = everything else, the rest = individually controlled apps).
/// Slots are mixed with their own gains, then run through the shared EQ. Lock-free and allocation-free on the audio thread.
final class EQProcessor {
    static let frequencies: [Double] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let bandCount = frequencies.count
    static let q = 1.41
    static let maxChannels = 8
    static let maxFrames = 16384
    static let maxSlots = 64
    static let maxStreams = 128

    // Pending parameters: written on the main thread, consumed on the audio thread
    private let lock: UnsafeMutablePointer<os_unfair_lock>
    private let pendingCoeffs: UnsafeMutablePointer<Double>
    private var pendingPreamp: Float = 1
    private var pendingEQActive = true
    private var coeffsDirty = true
    private let pendingSlotGains: UnsafeMutablePointer<Float>
    private var gainsDirty = false

    // Audio-thread state
    private let coeffs: UnsafeMutablePointer<Double>
    private let state: UnsafeMutablePointer<Double>
    private let scratch: UnsafeMutablePointer<Float>
    private let slotTarget: UnsafeMutablePointer<Float>
    private let slotCurrent: UnsafeMutablePointer<Float>
    private var eqActive = true
    private var preampTarget: Float = 1
    private var preampCurrent: Float = 1

    // Stream layout (only modified while the IOProc is stopped)
    private let streamSlot: UnsafeMutablePointer<Int>
    private let streamOffset: UnsafeMutablePointer<Int>
    private var streamCount = 0
    private var slotCount = 1
    private var channelCount = 2
    private(set) var sampleRate: Double = 48000

    // Main-thread cache
    private var gainsDB = [Double](repeating: 0, count: EQProcessor.bandCount)
    private var preampDB = 0.0
    private var eqEnabled = true

    init() {
        lock = .allocate(capacity: 1)
        lock.initialize(to: os_unfair_lock())
        pendingCoeffs = .allocate(capacity: Self.bandCount * 5)
        coeffs = .allocate(capacity: Self.bandCount * 5)
        for b in 0..<Self.bandCount {
            (coeffs + b * 5).initialize(from: [1, 0, 0, 0, 0], count: 5)
            (pendingCoeffs + b * 5).initialize(from: [1, 0, 0, 0, 0], count: 5)
        }
        state = .allocate(capacity: Self.maxChannels * Self.bandCount * 2)
        state.initialize(repeating: 0, count: Self.maxChannels * Self.bandCount * 2)
        scratch = .allocate(capacity: Self.maxChannels * Self.maxFrames)
        scratch.initialize(repeating: 0, count: Self.maxChannels * Self.maxFrames)
        pendingSlotGains = .allocate(capacity: Self.maxSlots)
        pendingSlotGains.initialize(repeating: 1, count: Self.maxSlots)
        slotTarget = .allocate(capacity: Self.maxSlots)
        slotTarget.initialize(repeating: 1, count: Self.maxSlots)
        slotCurrent = .allocate(capacity: Self.maxSlots)
        slotCurrent.initialize(repeating: 1, count: Self.maxSlots)
        streamSlot = .allocate(capacity: Self.maxStreams)
        streamSlot.initialize(repeating: 0, count: Self.maxStreams)
        streamOffset = .allocate(capacity: Self.maxStreams)
        streamOffset.initialize(repeating: 0, count: Self.maxStreams)
    }

    deinit {
        lock.deallocate(); pendingCoeffs.deallocate(); coeffs.deallocate()
        state.deallocate(); scratch.deallocate()
        pendingSlotGains.deallocate(); slotTarget.deallocate(); slotCurrent.deallocate()
        streamSlot.deallocate(); streamOffset.deallocate()
    }

    // MARK: - Main-thread API

    struct StreamLayout {
        let slot: Int
        let channelOffset: Int
        let channels: Int
    }

    /// Call before starting the IOProc.
    func configure(sampleRate: Double, streams: [StreamLayout], slotGains: [Float]) {
        self.sampleRate = sampleRate > 0 ? sampleRate : 48000
        streamCount = min(streams.count, Self.maxStreams)
        slotCount = max(1, min(slotGains.count, Self.maxSlots))
        var maxCh = 1
        for i in 0..<streamCount {
            streamSlot[i] = min(streams[i].slot, slotCount - 1)
            streamOffset[i] = streams[i].channelOffset
            maxCh = max(maxCh, streams[i].channelOffset + streams[i].channels)
        }
        channelCount = min(maxCh, Self.maxChannels)
        for s in 0..<slotCount {
            let g = slotGains.indices.contains(s) ? slotGains[s] : 1
            slotTarget[s] = g; slotCurrent[s] = g; pendingSlotGains[s] = g
        }
        gainsDirty = false
        state.update(repeating: 0, count: Self.maxChannels * Self.bandCount * 2)
        eqActive = eqEnabled
        preampCurrent = eqEnabled ? Float(pow(10, preampDB / 20)) : 1
        recompute()
    }

    func update(gains: [Double], preamp: Double) {
        gainsDB = gains
        preampDB = preamp
        recompute()
    }

    func setEQActive(_ active: Bool) {
        eqEnabled = active
        recompute()
    }

    func setSlotGains(_ gains: [Float]) {
        os_unfair_lock_lock(lock)
        for (i, g) in gains.prefix(Self.maxSlots).enumerated() { pendingSlotGains[i] = g }
        gainsDirty = true
        os_unfair_lock_unlock(lock)
    }

    private func recompute() {
        os_unfair_lock_lock(lock)
        for (b, f) in Self.frequencies.enumerated() {
            let c = Self.peakingCoefficients(freq: f, gainDB: gainsDB[b], q: Self.q, sampleRate: sampleRate)
            for i in 0..<5 { pendingCoeffs[b * 5 + i] = c[i] }
        }
        pendingPreamp = Float(pow(10, preampDB / 20))
        pendingEQActive = eqEnabled
        coeffsDirty = true
        os_unfair_lock_unlock(lock)
    }

    // MARK: - DSP math

    /// Returns normalized RBJ peaking coefficients [b0, b1, b2, a1, a2].
    static func peakingCoefficients(freq: Double, gainDB: Double, q: Double, sampleRate: Double) -> [Double] {
        guard abs(gainDB) > 0.001, freq < sampleRate * 0.45 else { return [1, 0, 0, 0, 0] }
        let a = pow(10, gainDB / 40)
        let w0 = 2 * Double.pi * freq / sampleRate
        let alpha = sin(w0) / (2 * q)
        let cosw = cos(w0)
        let a0 = 1 + alpha / a
        return [(1 + alpha * a) / a0, (-2 * cosw) / a0, (1 - alpha * a) / a0, (-2 * cosw) / a0, (1 - alpha / a) / a0]
    }

    static func magnitudeDB(_ c: [Double], freq: Double, sampleRate: Double) -> Double {
        let w = 2 * Double.pi * freq / sampleRate
        let c1 = cos(w), c2 = cos(2 * w), s1 = sin(w), s2 = sin(2 * w)
        let nr = c[0] + c[1] * c1 + c[2] * c2, ni = -(c[1] * s1 + c[2] * s2)
        let dr = 1 + c[3] * c1 + c[4] * c2, di = -(c[3] * s1 + c[4] * s2)
        let mag = sqrt((nr * nr + ni * ni) / max(dr * dr + di * di, 1e-20))
        return 20 * log10(max(mag, 1e-10))
    }

    @inline(__always) private static func softClip(_ x: Float) -> Float {
        let t: Float = 0.95
        let a = abs(x)
        if a <= t { return x }
        let y = t + (1 - t) * tanhf((a - t) / (1 - t))
        return x < 0 ? -y : y
    }

    // MARK: - Audio thread

    func process(input: UnsafePointer<AudioBufferList>, output: UnsafeMutablePointer<AudioBufferList>) {
        let outList = UnsafeMutableAudioBufferListPointer(output)
        let inList = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))

        if os_unfair_lock_trylock(lock) {
            if coeffsDirty {
                coeffs.update(from: pendingCoeffs, count: Self.bandCount * 5)
                preampTarget = pendingPreamp
                if pendingEQActive && !eqActive {
                    state.update(repeating: 0, count: Self.maxChannels * Self.bandCount * 2)
                }
                eqActive = pendingEQActive
                coeffsDirty = false
            }
            if gainsDirty {
                slotTarget.update(from: pendingSlotGains, count: slotCount)
                gainsDirty = false
            }
            os_unfair_lock_unlock(lock)
        }

        for ob in outList {
            if let d = ob.mData { memset(d, 0, Int(ob.mDataByteSize)) }
        }

        // Tap streams sit at the end of the aggregate device's input stream list
        let inCount = inList.count
        guard streamCount > 0, inCount >= streamCount else { return }
        let first = inCount - streamCount

        var frames = Self.maxFrames
        for i in first..<inCount {
            let b = inList[i]
            let nc = Int(b.mNumberChannels)
            guard b.mData != nil, nc > 0 else { continue }
            frames = min(frames, Int(b.mDataByteSize) / (4 * nc))
        }
        guard frames > 0 else { return }

        let inCh = channelCount
        for ch in 0..<inCh { memset(scratch + ch * Self.maxFrames, 0, frames * 4) }

        // 1. Mix by slot gain (ramped linearly across the buffer to avoid clicks)
        let invFrames = 1 / Float(frames)
        for s in 0..<streamCount {
            let b = inList[first + s]
            let nc = Int(b.mNumberChannels)
            guard let data = b.mData, nc > 0 else { continue }
            let slot = streamSlot[s]
            let g0 = slotCurrent[slot], g1 = slotTarget[slot]
            if g0 == 0 && g1 == 0 { continue }
            let step = (g1 - g0) * invFrames
            let src = data.assumingMemoryBound(to: Float.self)
            let off = streamOffset[s]
            for c in 0..<nc {
                let ch = off + c
                guard ch < inCh else { break }
                let dst = scratch + ch * Self.maxFrames
                var g = g0
                var idx = c
                for f in 0..<frames {
                    dst[f] += src[idx] * g
                    g += step
                    idx += nc
                }
            }
        }
        for s in 0..<slotCount { slotCurrent[s] = slotTarget[s] }

        // 2. EQ + preamp + soft clipper
        let pTarget = eqActive ? preampTarget : 1
        let pStart = preampCurrent
        let pStep = (pTarget - pStart) * invFrames
        for ch in 0..<inCh {
            let buf = scratch + ch * Self.maxFrames
            if eqActive {
                for b in 0..<Self.bandCount {
                    let k = coeffs + b * 5
                    let b0 = k[0], b1 = k[1], b2 = k[2], a1 = k[3], a2 = k[4]
                    if b0 == 1 && b1 == 0 && b2 == 0 && a1 == 0 && a2 == 0 { continue }
                    let st = state + (ch * Self.bandCount + b) * 2
                    var z1 = st[0], z2 = st[1]
                    for i in 0..<frames {
                        let x = Double(buf[i])
                        let y = b0 * x + z1
                        z1 = b1 * x - a1 * y + z2
                        z2 = b2 * x - a2 * y
                        buf[i] = Float(y)
                    }
                    if !z1.isFinite || !z2.isFinite { z1 = 0; z2 = 0 }
                    st[0] = z1; st[1] = z2
                }
            }
            var g = pStart
            for i in 0..<frames {
                buf[i] = Self.softClip(buf[i] * g)
                g += pStep
            }
        }
        preampCurrent = pTarget

        // 3. Write to the output device (downmix for mono devices)
        var totalOut = 0
        for ob in outList { totalOut += Int(ob.mNumberChannels) }
        var globalCh = 0
        for ob in outList {
            let nc = Int(ob.mNumberChannels)
            guard let d = ob.mData, nc > 0 else { globalCh += nc; continue }
            let dst = d.assumingMemoryBound(to: Float.self)
            let n = min(frames, Int(ob.mDataByteSize) / (4 * nc))
            for c in 0..<nc {
                if totalOut == 1 && inCh >= 2 {
                    let l = scratch, r = scratch + Self.maxFrames
                    for f in 0..<n { dst[f] = (l[f] + r[f]) * 0.5 }
                } else if globalCh < inCh {
                    let src = scratch + globalCh * Self.maxFrames
                    var idx = c
                    for f in 0..<n { dst[idx] = src[f]; idx += nc }
                }
                globalCh += 1
            }
        }
    }
}
