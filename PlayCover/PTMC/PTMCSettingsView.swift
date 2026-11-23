//
//  PTMCSettingsView.swift
//  PlayCover
//

import AppKit
import SwiftUI

struct PTMCSettingsView: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                captureSection
                Divider()
                hudSection
                Divider()
                displayPerformanceSection
                Text(
                    "Start/Stop Recording and HUD controls can be toggled via Capture & HUD menu (Cmd+Shift+R)."
                )
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding()
        }
        .onAppear {
            PTMCLaunchBridge.pullRuntimeHUDChangesIfNewer(into: settings)
        }
        .onChange(of: settings.settings.ptmc) { _ in
            PTMCLaunchBridge.syncRuntimeConfigNow(settings: settings)
        }
        .onChange(of: settings.settings.resolution) { _ in
            PTMCLaunchBridge.syncRuntimeConfigNow(settings: settings)
        }
    }

    private var captureSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Metal Capture")
                .font(.headline)

            HStack {
                Toggle("Enable In-Process Metal Capture", isOn: $settings.settings.ptmc.enabled)
                Spacer()
                Toggle("Auto-Start on Launch", isOn: $settings.settings.ptmc.autostart)
                    .disabled(!settings.settings.ptmc.enabled)
            }

            HStack {
                Text("Codec:")
                Spacer()
                Picker("", selection: $settings.settings.ptmc.codec) {
                    ForEach(PTMCCodec.allCases, id: \.self) { codec in
                        Text(codec.displayName).tag(codec)
                    }
                }
                .frame(width: 220)
            }

            HStack {
                Text("Capture Resolution:")
                Spacer()
                Picker("", selection: $settings.settings.ptmc.resolutionMode) {
                    ForEach(PTMCResolutionMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .frame(width: 220)
            }

            if settings.settings.ptmc.resolutionMode == .custom {
                HStack {
                    Text("Custom Size:")
                    Spacer()
                    TextField("Width", value: $settings.settings.ptmc.customWidth, formatter: integerFormatter)
                        .frame(width: 80)
                    Text("x")
                    TextField("Height", value: $settings.settings.ptmc.customHeight, formatter: integerFormatter)
                        .frame(width: 80)
                }
            }

            HStack {
                Text("Target FPS:")
                Spacer()
                Picker("", selection: $settings.settings.ptmc.fps) {
                    Text("30 fps").tag(30)
                    Text("60 fps").tag(60)
                    Text("120 fps").tag(120)
                }
                .frame(width: 220)
            }

            if settings.settings.ptmc.codec.isHEVC {
                HStack {
                    Text("HEVC Bitrate (\(settings.settings.ptmc.bitrateMbps) Mbps):")
                    Spacer()
                    Slider(
                        value: Binding(
                            get: { Double(settings.settings.ptmc.bitrateMbps) },
                            set: { settings.settings.ptmc.bitrateMbps = Int($0.rounded()) }
                        ),
                        in: 10...200,
                        step: 5
                    )
                    .frame(width: 220)
                }
            }

            HStack {
                Text("In-Process Audio:")
                Spacer()
                Picker("", selection: $settings.settings.ptmc.audioFormat) {
                    ForEach(PTMCAudioFormat.allCases, id: \.self) { format in
                        Text(format.displayName).tag(format)
                    }
                }
                .frame(width: 220)
            }

            HStack {
                Text("Output Folder:")
                Spacer()
                Text(settings.settings.ptmc.resolvedOutputDirectory)
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundColor(.secondary)
                Button("Choose...") {
                    chooseOutputDirectory()
                }
                if !settings.settings.ptmc.outputDirectory.isEmpty {
                    Button("Reset") {
                        settings.settings.ptmc.outputDirectory = ""
                    }
                }
            }

            HStack {
                Text("Recording HUD Overlay:")
                Spacer()
                Picker("", selection: $settings.settings.ptmc.recordingOverlayMode) {
                    ForEach(PTMCRecordingOverlayMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .frame(width: 220)
            }

            VStack(alignment: .leading, spacing: 2) {
                Toggle(
                    "Include Metal HUD in Recording",
                    isOn: $settings.settings.ptmc.includeMetalHUDInCapture
                )
                Text("Uses post-present capture so Metal HUD records cleanly without flicker.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    private var hudSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Metal HUD")
                .font(.headline)

            HStack {
                Text("HUD Preset:")
                Spacer()
                Picker("", selection: $settings.settings.ptmc.hudMode) {
                    ForEach(PTMCHUDMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .frame(width: 220)
                .onChange(of: settings.settings.ptmc.hudMode) { newMode in
                    settings.settings.metalHUD = (newMode != .off)
                }
            }

            if settings.settings.ptmc.hudMode == .custom {
                HStack {
                    Text("Custom Elements:")
                    Spacer()
                    TextField("e.g. device,layersize,fps,gputime,thermal",
                              text: $settings.settings.ptmc.hudCustomElements)
                        .frame(width: 280)
                }
            }

            if settings.settings.ptmc.hudMode != .off {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(String(
                            format: "HUD Width (%.0f%% / %.2f):",
                            settings.settings.ptmc.hudScale * 100.0,
                            settings.settings.ptmc.hudScale
                        ))
                        Spacer()
                        Slider(value: $settings.settings.ptmc.hudScale, in: 0.05...0.40, step: 0.01)
                            .frame(width: 220)
                    }
                    Text("Scales both Metal HUD and Recording Overlay width (Apple default 0.20, min 300px).")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
    }

    private var displayPerformanceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Display & Performance")
                .font(.headline)

            VStack(alignment: .leading, spacing: 2) {
                Toggle("Direct Display (Opaque + FramebufferOnly when Idle)",
                       isOn: $settings.settings.ptmc.directDisplay)
                Text("Best in Direct Fullscreen (Ctrl+Cmd+D) at native panel scale; Composited while recording.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            VStack(alignment: .leading, spacing: 2) {
                Toggle("macOS Game Mode (LSSupportsGameMode + Games Category)",
                       isOn: $settings.settings.ptmc.gameMode)
                Text("Activates automatically in macOS Full Screen (Ctrl+Cmd+F); toggleable via the menu bar icon.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            HStack {
                Toggle("Disable Display Sync During Capture",
                       isOn: $settings.settings.ptmc.disableDisplaySync)
                Spacer()
                Picker("Spoof Max FPS:", selection: $settings.settings.ptmc.spoofMaxFPS) {
                    Text("Off").tag(0)
                    Text("60 Hz").tag(60)
                    Text("120 Hz").tag(120)
                }
                .frame(width: 190)
            }
        }
    }

    private func chooseOutputDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: settings.settings.ptmc.resolvedOutputDirectory)
        if panel.runModal() == .OK, let selected = panel.url {
            settings.settings.ptmc.outputDirectory = selected.path
        }
    }

    private var integerFormatter: NumberFormatter {
        let formatter = NumberFormatter()
        formatter.numberStyle = .none
        formatter.minimum = 2
        formatter.maximum = 16384
        return formatter
    }
}
