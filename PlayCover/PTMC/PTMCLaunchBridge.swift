//
//  PTMCLaunchBridge.swift
//  PlayCover
//

import AppKit
import CoreFoundation
import Foundation

/// Bridges PlayCover per-app settings to PlayTools' runtime plist, environment, sandbox, and Info.plist.
enum PTMCLaunchBridge {
    private static let hudMinimalElements = "fps,gputime"
    private static let hudStandardElements =
        "device,layersize,fps,fpsgraph,gputime,presentdelay,memory,thermal,gamemode"
    private static let hudDetailedElements =
        "device,layersize,layerscale,memory,refreshrate,thermal,gamemode,framenumber,fps,fpsgraph," +
        "gputime,presentdelay,frameinterval,frameintervalgraph,frameintervalhistogram,shaders"
    private static let hudFullElements =
        "device,layersize,layerscale,memory,refreshrate,thermal,gamemode,framenumber,fps,fpsgraph," +
        "gputime,presentdelay,frameinterval,frameintervalgraph,frameintervalhistogram," +
        "shaders,metalcpu,gputimeline,disk,toplabeledcommandbuffers,toplabeledencoders"

    private static let lsRegisterPath =
        "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

    private static var isPullingRuntime = false

    static var configDirectory: URL {
        PlayTools.playCoverContainer.appendingPathComponent("PTMC Config")
    }

    static var statusDirectory: URL {
        PlayTools.playCoverContainer.appendingPathComponent("PTMC Status")
    }

    /// Resolves effective HUD mode, keeping compatibility with legacy `metalHUD` boolean.
    static func effectiveHUDMode(for settingsData: AppSettingsData) -> PTMCHUDMode {
        if settingsData.ptmc.hudMode != .off {
            return settingsData.ptmc.hudMode
        }
        return settingsData.metalHUD ? .standard : .off
    }

    static func effectiveHUDMode(for app: PlayApp) -> PTMCHUDMode {
        effectiveHUDMode(for: app.settings.settings)
    }

    static func hudElements(for mode: PTMCHUDMode, customElements: String) -> String {
        switch mode {
        case .off:
            return ""
        case .minimal:
            return hudMinimalElements
        case .standard:
            return hudStandardElements
        case .detailed:
            return hudDetailedElements
        case .full:
            return hudFullElements
        case .custom:
            let trimmed = customElements.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? hudDetailedElements : trimmed
        }
    }

    /// Writes runtime PTMC plist, ensures capture dir, syncs HUD defaults, and updates Game Mode/notch Info.plist.
    static func prepareForLaunch(app: PlayApp) throws {
        try writeRuntimeConfig(for: app.settings.settings)
        try syncInfoPlistFlagsIfNeeded(app: app)
    }

    /// Immediately persists settings to `PTMC Config/<bundleID>.plist` and notifies any running game instance.
    static func syncRuntimeConfigNow(settings: AppSettings) {
        guard !isPullingRuntime, !settings.settings.bundleIdentifier.isEmpty else {
            return
        }
        do {
            try writeRuntimeConfig(for: settings.settings)
            postDarwinNotification(name: "io.playcover.ptmc.configChanged.\(settings.settings.bundleIdentifier)")
        } catch {
            Log.shared.error(error)
        }
    }

    /// Pulls in-game HUD or overlay mode changes from `PTMC Config/<bundleID>.plist` when newer than App Settings.
    static func pullRuntimeHUDChangesIfNewer(into settings: AppSettings) {
        let bundleID = settings.settings.bundleIdentifier
        guard !bundleID.isEmpty else { return }
        let plistURL = configDirectory.appendingPathComponent("\(bundleID).plist")
        let fm = FileManager.default
        guard let plistAttrs = try? fm.attributesOfItem(atPath: plistURL.path),
              let plistMTime = plistAttrs[.modificationDate] as? Date else {
            return
        }
        let appMTime = (try? fm.attributesOfItem(atPath: settings.settingsUrl.path)[.modificationDate] as? Date)
            ?? Date.distantPast
        guard plistMTime > appMTime else {
            return
        }
        guard let data = try? Data(contentsOf: plistURL),
              let raw = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = raw as? [String: Any] else {
            return
        }

        isPullingRuntime = true
        defer { isPullingRuntime = false }

        if let rawHUD = (dict["hudMode"] as? String)?.lowercased(),
           let parsedHUD = PTMCHUDMode(rawValue: rawHUD),
           settings.settings.ptmc.hudMode != parsedHUD {
            settings.settings.ptmc.hudMode = parsedHUD
            settings.settings.metalHUD = (parsedHUD != .off)
        }
        if let rawOverlay = (dict["recordingOverlayMode"] as? String)?.lowercased(),
           let parsedOverlay = PTMCRecordingOverlayMode(rawValue: rawOverlay),
           settings.settings.ptmc.recordingOverlayMode != parsedOverlay {
            settings.settings.ptmc.recordingOverlayMode = parsedOverlay
        }
    }

    /// Refreshes LaunchServices registration after alias creation so macOS Game Mode recognizes Info.plist flags.
    static func refreshLaunchServicesIfNeeded(app: PlayApp) {
        guard app.settings.settings.ptmc.gameMode else {
            return
        }
        registerWithLaunchServices(urls: [app.url, app.aliasURL])
    }

    /// Environment overrides injected into the launched app for early Metal HUD and display initialization.
    static func launchEnvironment(for app: PlayApp) -> [String: String] {
        let ptmc = app.settings.settings.ptmc
        let hudMode = effectiveHUDMode(for: app)
        var env: [String: String] = [
            "PTMC_DIRECT_DISPLAY": ptmc.directDisplay ? "1" : "0",
            "PTMC_HUD_MODE": hudMode.rawValue,
            "PTMC_RECORDING_HUD": ptmc.recordingOverlayMode.rawValue
        ]

        if hudMode != .off {
            let elements = hudElements(for: hudMode, customElements: ptmc.hudCustomElements)
            let effectiveScale = (ptmc.hudScale >= 0.05 && ptmc.hudScale <= 1.0) ? ptmc.hudScale : 0.15
            env["MTL_HUD_ENABLED"] = "1"
            env["MTL_HUD_ALIGNMENT"] = "topright"
            env["MTL_HUD_DISABLE_MENU_BAR"] = "0"
            env["MTL_HUD_SCALE"] = String(format: "%.2f", effectiveScale)
            if !elements.isEmpty {
                env["MTL_HUD_ELEMENTS"] = elements
            }
        }
        return env
    }

    /// Minimal App Sandbox exception rules required for PTMC runtime config, status, and output folder access.
    static func sandboxRules(for app: PlayApp) -> [String] {
        let ptmc = app.settings.settings.ptmc
        let cfg = escapeSBPL(configDirectory.path)
        let status = escapeSBPL(statusDirectory.path)
        let output = escapeSBPL(ptmc.resolvedOutputDirectory)
        return [
            "(allow file* file-read* file-write* file-read-metadata (subpath \"\(cfg)\"))",
            "(allow file* file-read* file-write* file-read-metadata (subpath \"\(status)\"))",
            "(allow file* file-read* file-write* file-read-metadata (subpath \"\(output)\"))"
        ]
    }

    /// Returns native Mac screen points (`width x height`) and `backingScaleFactor` for Match Mac Display mode.
    static func nativeMacDisplayResolution() -> (width: Int, height: Int, scale: Double) {
        let readBlock: () -> (Int, Int, Double) = {
            guard let screen = NSScreen.main ?? NSScreen.screens.first else {
                return (1920, 1080, 2.0)
            }
            let width = max(640, Int(screen.frame.width.rounded()))
            let height = max(480, Int(screen.frame.height.rounded()))
            let scale = max(1.0, Double(screen.backingScaleFactor))
            return (width, height, scale)
        }
        if Thread.isMainThread {
            return readBlock()
        }
        return DispatchQueue.main.sync(execute: readBlock)
    }

    private static func writeRuntimeConfig(for settingsData: AppSettingsData) throws {
        let fm = FileManager.default
        let ptmc = settingsData.ptmc
        let hudMode = effectiveHUDMode(for: settingsData)
        let bundleID = settingsData.bundleIdentifier
        guard !bundleID.isEmpty else { return }

        try fm.createDirectory(at: configDirectory, withIntermediateDirectories: true)
        try fm.createDirectory(at: statusDirectory, withIntermediateDirectories: true)
        try fm.createDirectory(
            at: URL(fileURLWithPath: ptmc.resolvedOutputDirectory),
            withIntermediateDirectories: true
        )

        let plistURL = configDirectory.appendingPathComponent("\(bundleID).plist")
        let dict = ptmc.plistDictionary(
            effectiveHUDMode: hudMode,
            matchMacDisplay: settingsData.resolution == 7
        )
        let plistData = try PropertyListSerialization.data(
            fromPropertyList: dict,
            format: .xml,
            options: 0
        )
        try plistData.write(to: plistURL, options: .atomic)
        try? Shell.setMetalHUD(bundleID, enabled: hudMode != .off)
    }

    private static func syncInfoPlistFlagsIfNeeded(app: PlayApp) throws {
        let ptmc = app.settings.settings.ptmc
        var changed = false

        if ptmc.gameMode {
            if app.info[bool: "LSSupportsGameMode"] != true {
                app.info[bool: "LSSupportsGameMode"] = true
                changed = true
            }
            if app.info[bool: "GCSupportsGameMode"] != true {
                app.info[bool: "GCSupportsGameMode"] = true
                changed = true
            }
            if app.info.applicationCategoryType != .games {
                app.info.applicationCategoryType = .games
                changed = true
            }
        } else {
            if app.info[bool: "LSSupportsGameMode"] == true {
                app.info[bool: "LSSupportsGameMode"] = false
                changed = true
            }
            if app.info[bool: "GCSupportsGameMode"] == true {
                app.info[bool: "GCSupportsGameMode"] = false
                changed = true
            }
        }

        // Disable macOS notch letterbox compatibility mode when Direct Display is enabled.
        if ptmc.directDisplay {
            if app.info[bool: "NSPrefersDisplaySafeAreaCompatibilityMode"] != false {
                app.info[bool: "NSPrefersDisplaySafeAreaCompatibilityMode"] = false
                changed = true
            }
        }

        if changed {
            try app.info.write()
            try Shell.signApp(app.executable)
            registerWithLaunchServices(urls: [app.url, app.aliasURL])
        }
    }

    private static func postDarwinNotification(name: String) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(center, CFNotificationName(name as CFString), nil, nil, true)
    }

    private static func registerWithLaunchServices(urls: [URL]) {
        guard FileManager.default.isExecutableFile(atPath: lsRegisterPath) else {
            return
        }
        for url in urls where FileManager.default.fileExists(atPath: url.path) {
            _ = try? Shell.run(lsRegisterPath, "-f", url.path)
        }
    }

    private static func escapeSBPL(_ path: String) -> String {
        return path
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}
