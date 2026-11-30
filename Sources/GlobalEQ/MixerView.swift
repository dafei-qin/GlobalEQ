import AppKit
import SwiftUI

/// Like the Windows Volume Mixer: one slider per app that plays audio; settings are remembered per app.
struct MixerView: View {
    @EnvironmentObject var model: EQModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(T("Settings are remembered per app and reapplied automatically. Above 100% boosts the signal."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if !model.appSettings.isEmpty {
                    Button(T("Reset All to 100%")) { model.resetAllApps() }
                        .controlSize(.small)
                }
            }
            if model.audioApps.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "speaker.wave.2")
                        .font(.largeTitle)
                        .foregroundStyle(.tertiary)
                    Text(T("No apps are playing audio"))
                        .foregroundStyle(.secondary)
                    Text(T("Apps show up here once they play sound"))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.audioApps) { app in
                            AppVolumeRow(app: app)
                            if app.id != model.audioApps.last?.id { Divider().padding(.leading, 50) }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
            }
        }
    }
}

struct AppVolumeRow: View {
    @EnvironmentObject var model: EQModel
    let app: AudioApp

    private var volume: Double { model.volume(for: app.id) }
    private var muted: Bool { model.isMuted(app.id) }
    private var remembered: Bool { model.appSettings[app.id] != nil }

    private var subtitle: String {
        let state = T(app.isPlaying ? "Playing" : (app.isRunning ? "Running" : "Not running"))
        return remembered ? "\(state) · \(T("Remembered"))" : state
    }

    private var speakerIcon: String {
        if muted || volume == 0 { return "speaker.slash.fill" }
        if volume < 0.34 { return "speaker.wave.1.fill" }
        if volume < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: app.icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 28, height: 28)
                .opacity(app.isRunning ? 1 : 0.45)

            VStack(alignment: .leading, spacing: 2) {
                Text(T(app.name)).lineLimit(1)
                HStack(spacing: 4) {
                    if app.isPlaying {
                        Circle().frame(width: 6, height: 6).foregroundStyle(.green)
                    }
                    Text(subtitle).font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(width: 150, alignment: .leading)

            Button { model.toggleMute(app) } label: {
                Image(systemName: speakerIcon)
                    .frame(width: 20)
                    .foregroundStyle(muted ? Color.red : Color.primary)
            }
            .buttonStyle(.borderless)
            .help(T(muted ? "Unmute" : "Mute"))

            Slider(value: Binding(get: { volume }, set: { model.setAppVolume($0, for: app) }), in: 0...1.5)
                .opacity(muted ? 0.4 : 1)

            Text(muted ? T("Muted") : "\(Int((volume * 100).rounded()))%")
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(volume > 1 && !muted ? Color.orange : Color.primary)
                .frame(width: 44, alignment: .trailing)

            Button { model.forgetApp(app.id) } label: {
                Image(systemName: "arrow.counterclockwise")
            }
            .buttonStyle(.borderless)
            .disabled(!remembered)
            .opacity(remembered ? 1 : 0.25)
            .help(T("Reset to 100% and forget this app's setting"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
    }
}
