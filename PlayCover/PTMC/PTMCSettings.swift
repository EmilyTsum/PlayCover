//
//  PTMCSettings.swift
//  PlayCover
//

import Foundation

enum PTMCCodec: String, Codable, CaseIterable, Equatable {
    case hevc
    case hevc422
    case hevc422AllI = "hevc422_alli"
    case proresLT = "prores_lt"
    case prores422 = "prores_422"
    case proresHQ = "prores_hq"

    var displayName: String {
        switch self {
        case .hevc: return "HEVC (4:2:0)"
        case .hevc422: return "HEVC 4:2:2"
        case .hevc422AllI: return "HEVC 4:2:2 All-I"
        case .proresLT: return "ProRes 422 LT"
        case .prores422: return "ProRes 422"
        case .proresHQ: return "ProRes 422 HQ"
        }
    }

    var isHEVC: Bool {
        self == .hevc || self == .hevc422 || self == .hevc422AllI
    }
}

enum PTMCResolutionMode: String, Codable, CaseIterable, Equatable {
    case source
    case res2160p = "2160p"
    case res1440p = "1440p"
    case res1080p = "1080p"
    case res720p = "720p"
    case custom

    var displayName: String {
        switch self {
        case .source: return "Source (Native)"
        case .res2160p: return "2160p (4K)"
        case .res1440p: return "1440p (QHD)"
        case .res1080p: return "1080p (FHD)"
        case .res720p: return "720p (HD)"
        case .custom: return "Custom"
        }
    }
}

enum PTMCAudioFormat: String, Codable, CaseIterable, Equatable {
    case pcm
    case aac
    case off

    var displayName: String {
        switch self {
        case .pcm: return "Linear PCM (Lossless)"
        case .aac: return "AAC"
        case .off: return "Off"
        }
    }
}

enum PTMCHUDMode: String, Codable, CaseIterable, Equatable {
    case off
    case minimal
    case standard
    case detailed
    case full
    case custom

    var displayName: String {
        switch self {
        case .off: return "Off"
        case .minimal: return "Minimal (FPS)"
        case .standard: return "Compact (Stable)"
        case .detailed: return "Detailed (Stable)"
        case .full: return "Full (All Elements)"
        case .custom: return "Custom"
        }
    }
}

enum PTMCRecordingOverlayMode: String, Codable, CaseIterable, Equatable {
    case off
    case compact
    case detailed

    var displayName: String {
        switch self {
        case .off: return "Off"
        case .compact: return "Compact Pill"
        case .detailed: return "Detailed Card"
        }
    }
}

/// Per-app configuration for in-process Metal capture, Metal HUD, Direct Display, and Game Mode.
struct PTMCSettings: Codable, Equatable {
    var enabled = true
    var autostart = false
    var codec: PTMCCodec = .hevc
    var resolutionMode: PTMCResolutionMode = .source
    var customWidth = 1920
    var customHeight = 1080
    var fps = 60
    var bitrateMbps = 35
    var bufferCount = 4

    var audioFormat: PTMCAudioFormat = .pcm
    var audioBitrateKbps = 256

    var outputDirectory = ""
    var includeMetalHUDInCapture = false

    var hudMode: PTMCHUDMode = .off
    var hudCustomElements = ""
    var hudScale = 0.15
    var recordingOverlayMode: PTMCRecordingOverlayMode = .compact

    var directDisplay = false
    var gameMode = false
    var disableDisplaySync = false
    var forceSDRDisplay = false
    var spoofMaxFPS = 0

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        autostart = try container.decodeIfPresent(Bool.self, forKey: .autostart) ?? false
        codec = try container.decodeIfPresent(PTMCCodec.self, forKey: .codec) ?? .hevc
        resolutionMode = try container.decodeIfPresent(PTMCResolutionMode.self, forKey: .resolutionMode) ?? .source
        customWidth = try container.decodeIfPresent(Int.self, forKey: .customWidth) ?? 1920
        customHeight = try container.decodeIfPresent(Int.self, forKey: .customHeight) ?? 1080
        fps = try container.decodeIfPresent(Int.self, forKey: .fps) ?? 60
        bitrateMbps = try container.decodeIfPresent(Int.self, forKey: .bitrateMbps) ?? 35
        bufferCount = try container.decodeIfPresent(Int.self, forKey: .bufferCount) ?? 4
        audioFormat = try container.decodeIfPresent(PTMCAudioFormat.self, forKey: .audioFormat) ?? .pcm
        audioBitrateKbps = try container.decodeIfPresent(Int.self, forKey: .audioBitrateKbps) ?? 256
        outputDirectory = try container.decodeIfPresent(String.self, forKey: .outputDirectory) ?? ""
        includeMetalHUDInCapture = try container.decodeIfPresent(
            Bool.self, forKey: .includeMetalHUDInCapture
        ) ?? false
        hudMode = try container.decodeIfPresent(PTMCHUDMode.self, forKey: .hudMode) ?? .off
        hudCustomElements = try container.decodeIfPresent(String.self, forKey: .hudCustomElements) ?? ""
        let decodedScale = try container.decodeIfPresent(Double.self, forKey: .hudScale) ?? 0.15
        hudScale = (decodedScale >= 0.05 && decodedScale <= 0.40) ? decodedScale : 0.15
        recordingOverlayMode = try container.decodeIfPresent(
            PTMCRecordingOverlayMode.self, forKey: .recordingOverlayMode
        ) ?? .compact
        directDisplay = try container.decodeIfPresent(Bool.self, forKey: .directDisplay) ?? false
        gameMode = try container.decodeIfPresent(Bool.self, forKey: .gameMode) ?? false
        disableDisplaySync = try container.decodeIfPresent(Bool.self, forKey: .disableDisplaySync) ?? false
        forceSDRDisplay = try container.decodeIfPresent(Bool.self, forKey: .forceSDRDisplay) ?? false
        spoofMaxFPS = try container.decodeIfPresent(Int.self, forKey: .spoofMaxFPS) ?? 0
    }

    /// Resolves the destination folder for `.mov` captures, defaulting to `~/Movies/PlayCover Captures`.
    var resolvedOutputDirectory: String {
        let trimmed = outputDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return (trimmed as NSString).expandingTildeInPath
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Movies")
            .appendingPathComponent("PlayCover Captures")
            .path
    }

    /// Serializes settings into the exact runtime plist schema read by `PTMCConfig.m`.
    func plistDictionary(effectiveHUDMode: PTMCHUDMode, matchMacDisplay: Bool) -> [String: Any] {
        return [
            "enabled": enabled,
            "autostart": autostart,
            "codec": codec.rawValue,
            "resolutionMode": resolutionMode.rawValue,
            "customWidth": customWidth,
            "customHeight": customHeight,
            "fps": fps,
            "bitrate": max(1, bitrateMbps) * 1_000_000,
            "bufferCount": max(2, min(12, bufferCount)),
            "audioEnabled": audioFormat != .off,
            "audioFormat": audioFormat.rawValue,
            "audioBitrate": max(64, audioBitrateKbps) * 1_000,
            "outputDirectory": resolvedOutputDirectory,
            "includeMetalHUDInCapture": includeMetalHUDInCapture,
            "disableDisplaySync": disableDisplaySync,
            "forceSDRDisplay": forceSDRDisplay,
            "spoofMaxFPS": spoofMaxFPS,
            "hudMode": effectiveHUDMode.rawValue,
            "hudElements": hudCustomElements,
            "hudScale": hudScale,
            "recordingOverlayMode": recordingOverlayMode.rawValue,
            "directDisplay": directDisplay,
            "matchMacDisplay": matchMacDisplay
        ]
    }
}
