import AppKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject var model: EQModel
    @State private var savingPreset = false
    @State private var newPresetName = ""
    @AppStorage("selectedTab") private var tab = 0
    @AppStorage(L10n.defaultsKey) private var language = AppLanguage.system.rawValue

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            Picker("", selection: $tab) {
                Text(T("Equalizer")).tag(0)
                Text(T("App Volume")).tag(1)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Group {
                if tab == 0 { eqSection } else { MixerView() }
            }
            .frame(height: 360, alignment: .top)
            Divider()
            outputRow
            footer
        }
        .padding(16)
        .frame(width: 620)
        // Rebuild the whole view tree when the language changes so every string is re-translated.
        .id(language)
        .onChange(of: language) { AppDelegate.shared?.languageDidChange() }
    }

    private var eqSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            presetBar
            ResponseCurveView(gains: model.gains, preamp: model.preamp)
                .frame(height: 110)
                .opacity(model.enabled ? 1 : 0.45)
            bands
                .frame(height: 200)
                .disabled(!model.enabled)
                .opacity(model.enabled ? 1 : 0.45)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "slider.vertical.3")
                .font(.title2)
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text("GlobalEQ").font(.headline)
                statusText
            }
            Spacer()
            Toggle(T("Equalizer"), isOn: $model.enabled)
                .toggleStyle(.switch)
                .help(T("Turn the system-wide equalizer on or off (app volumes are unaffected)"))
        }
    }

    private var statusText: some View {
        HStack(spacing: 5) {
            Circle().frame(width: 7, height: 7).foregroundStyle(statusColor)
            Text(statusLabel)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }

    private var statusColor: Color {
        switch model.status {
        case .off: return .gray
        case .running: return .green
        case .error: return .red
        }
    }

    private var statusLabel: String {
        switch model.status {
        case .off: return T("Idle (system audio passes through untouched)")
        case .running(let name): return T("Processing → %@", name) + (model.enabled ? "" : T(" (EQ off, app volumes only)"))
        case .error(let msg): return msg
        }
    }

    // MARK: Presets

    private var presetBar: some View {
        HStack(spacing: 8) {
            Text(T("Preset")).foregroundStyle(.secondary)
            Menu {
                Section(T("Built-in")) {
                    ForEach(BuiltInPresets.all) { p in
                        Button(T(p.name)) { model.apply(p) }
                    }
                }
                if !model.customPresets.isEmpty {
                    Section(T("My Presets")) {
                        ForEach(model.customPresets) { p in
                            Button(p.name) { model.apply(p) }
                        }
                    }
                    Menu(T("Delete My Preset")) {
                        ForEach(model.customPresets) { p in
                            Button(p.name, role: .destructive) { model.deleteCustomPreset(p) }
                        }
                    }
                }
            } label: {
                Text(model.presetDisplayName)
            }
            .frame(width: 170)

            if savingPreset {
                TextField(T("Preset name"), text: $newPresetName)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 140)
                    .onSubmit(commitSave)
                Button(T("Save"), action: commitSave)
                Button(T("Cancel")) { savingPreset = false }
            } else {
                Button(T("Save as Preset…")) {
                    newPresetName = ""
                    savingPreset = true
                }
            }
            Spacer()
            Button(T("Reset")) { model.resetFlat() }
        }
        .controlSize(.small)
    }

    private func commitSave() {
        model.saveCustomPreset(named: newPresetName)
        savingPreset = false
    }

    // MARK: Sliders

    private var bands: some View {
        HStack(alignment: .top, spacing: 0) {
            BandColumn(label: T("Preamp"), value: $model.preamp, accent: .orange)
            Divider().padding(.horizontal, 4)
            ForEach(0..<EQProcessor.bandCount, id: \.self) { i in
                BandColumn(label: Self.freqLabel(EQProcessor.frequencies[i]),
                           value: Binding(get: { model.gains[i] }, set: { model.setGain($0, band: i) }),
                           accent: .accentColor)
            }
        }
    }

    static func freqLabel(_ f: Double) -> String {
        f >= 1000 ? "\(Int(f / 1000))k" : "\(Int(f))"
    }

    // MARK: Output & footer

    private var outputRow: some View {
        HStack {
            Text(T("Output")).foregroundStyle(.secondary)
            Picker("", selection: $model.outputUID) {
                Text(T("System Default Output")).tag("")
                Divider()
                ForEach(model.devices) { d in
                    Text(d.name).tag(d.uid)
                }
            }
            .labelsHidden()
            .frame(maxWidth: 260)
            Spacer()
            Image(systemName: "globe").foregroundStyle(.secondary)
            Picker("", selection: $language) {
                ForEach(AppLanguage.allCases) { lang in
                    Text(lang.displayName).tag(lang.rawValue)
                }
            }
            .labelsHidden()
            .frame(width: 140)
            .help(T("Language"))
        }
        .controlSize(.small)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Toggle(T("Launch at Login"), isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                .toggleStyle(.checkbox)
            Button(T("Audio Capture Permission…")) { model.openAudioCapturePrivacy() }
                .help(T("If there is no sound, allow GlobalEQ in Privacy & Security › Screen & System Audio Recording"))
            Spacer()
            Text(T("Double-click a slider to reset it")).font(.caption2).foregroundStyle(.tertiary)
            Button(T("Quit")) { NSApp.terminate(nil) }
        }
        .controlSize(.small)
    }
}

// MARK: - Single band

struct BandColumn: View {
    let label: String
    @Binding var value: Double
    var accent: Color

    var body: some View {
        VStack(spacing: 6) {
            Text(String(format: "%+.1f", value))
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(abs(value) < 0.05 ? .secondary : .primary)
            VerticalSlider(value: $value, range: -12...12, accent: accent)
                .frame(width: 30)
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct VerticalSlider: View {
    @Binding var value: Double
    var range: ClosedRange<Double>
    var accent: Color

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let knob: CGFloat = 14
            let usable = h - knob
            let span = range.upperBound - range.lowerBound
            let norm = (min(max(value, range.lowerBound), range.upperBound) - range.lowerBound) / span
            let y = knob / 2 + usable * (1 - norm)
            let zeroY = knob / 2 + usable * (1 - (0 - range.lowerBound) / span)

            ZStack(alignment: .top) {
                Capsule()
                    .fill(Color.secondary.opacity(0.22))
                    .frame(width: 4, height: usable)
                    .offset(y: knob / 2)
                Rectangle()
                    .fill(Color.secondary.opacity(0.5))
                    .frame(width: 12, height: 1)
                    .offset(y: zeroY)
                Capsule()
                    .fill(accent)
                    .frame(width: 4, height: max(0, abs(y - zeroY)))
                    .offset(y: min(y, zeroY))
                Circle()
                    .fill(Color.white)
                    .overlay(Circle().stroke(Color.black.opacity(0.15), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
                    .frame(width: knob, height: knob)
                    .offset(y: y - knob / 2)
            }
            .frame(width: geo.size.width, height: h, alignment: .top)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { g in
                    let n = 1 - min(max((g.location.y - knob / 2) / usable, 0), 1)
                    let v = range.lowerBound + n * span
                    value = (v * 2).rounded() / 2
                }
            )
            .simultaneousGesture(TapGesture(count: 2).onEnded { value = 0 })
        }
    }
}

// MARK: - Frequency response curve

struct ResponseCurveView: View {
    let gains: [Double]
    let preamp: Double
    private let sampleRate = 48000.0
    private let dbRange = 18.0

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let midY = h / 2
            func x(_ f: Double) -> CGFloat { CGFloat(log10(f / 20) / log10(20000.0 / 20)) * w }
            func y(_ db: Double) -> CGFloat { midY - CGFloat(max(-dbRange, min(dbRange, db)) / dbRange) * (midY - 4) }

            // Grid
            for db in [-12.0, -6, 0, 6, 12] {
                var p = Path()
                p.move(to: CGPoint(x: 0, y: y(db)))
                p.addLine(to: CGPoint(x: w, y: y(db)))
                ctx.stroke(p, with: .color(.secondary.opacity(db == 0 ? 0.45 : 0.15)), lineWidth: 1)
                ctx.draw(Text(db == 0 ? "0 dB" : String(format: "%+.0f", db)).font(.system(size: 8)).foregroundColor(.secondary),
                         at: CGPoint(x: 4, y: y(db) - 6), anchor: .leading)
            }
            for f in [50.0, 100, 200, 500, 1000, 2000, 5000, 10000] {
                var p = Path()
                p.move(to: CGPoint(x: x(f), y: 0))
                p.addLine(to: CGPoint(x: x(f), y: h))
                ctx.stroke(p, with: .color(.secondary.opacity(0.12)), lineWidth: 1)
                ctx.draw(Text(f >= 1000 ? "\(Int(f / 1000))k" : "\(Int(f))").font(.system(size: 8)).foregroundColor(.secondary),
                         at: CGPoint(x: x(f) + 2, y: h - 6), anchor: .leading)
            }

            // Curve
            let coeffs = EQProcessor.frequencies.enumerated().map { i, f in
                EQProcessor.peakingCoefficients(freq: f, gainDB: gains[i], q: EQProcessor.q, sampleRate: sampleRate)
            }
            let steps = 240
            var curve = Path()
            var fill = Path()
            fill.move(to: CGPoint(x: 0, y: midY))
            for s in 0...steps {
                let f = 20 * pow(1000.0, Double(s) / Double(steps))
                let db = preamp + coeffs.reduce(0) { $0 + EQProcessor.magnitudeDB($1, freq: f, sampleRate: sampleRate) }
                let pt = CGPoint(x: x(f), y: y(db))
                if s == 0 { curve.move(to: pt) } else { curve.addLine(to: pt) }
                fill.addLine(to: pt)
            }
            fill.addLine(to: CGPoint(x: w, y: midY))
            fill.closeSubpath()
            ctx.fill(fill, with: .color(.accentColor.opacity(0.15)))
            ctx.stroke(curve, with: .color(.accentColor), lineWidth: 2)
        }
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}
