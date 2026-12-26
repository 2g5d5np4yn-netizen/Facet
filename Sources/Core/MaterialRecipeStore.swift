// SPDX-License-Identifier: GPL-3.0-only
//
//  MaterialRecipeStore.swift
//  Generates .materialrecipe / .visualstyleset binary plists (preserving exact
//  target byte size when available) and holds desktop UI surface presets.
//

import Foundation
import SwiftUI
import UIKit

enum MaterialSurfaceTarget: String, CaseIterable, Identifiable {
    case dock
    case folder
    case folderBlur
    case ccModules
    case ccBackground
    case appSwitcher
    case notifications
    case notificationShadow
    case appLibrary

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dock: return L("Dock")
        case .folder: return L("Folder Background")
        case .folderBlur: return L("Folder Expanded Blur")
        case .ccModules: return L("Control Center Modules")
        case .ccBackground: return L("Control Center Background")
        case .appSwitcher: return L("App Switcher Backdrop")
        case .notifications: return L("Notification Banner")
        case .notificationShadow: return L("Notification Shadow")
        case .appLibrary: return L("App Library Pod")
        }
    }

    var systemIcon: String {
        switch self {
        case .dock: return "dock.rectangle"
        case .folder: return "folder"
        case .folderBlur: return "folder.circle"
        case .ccModules: return "switch.2"
        case .ccBackground: return "square.grid.2x2"
        case .appSwitcher: return "apps.iphone"
        case .notifications: return "platter.filled.top.iphone"
        case .notificationShadow: return "shadow"
        case .appLibrary: return "square.stack"
        }
    }

    var alphaMultiplier: Double {
        switch self {
        case .ccModules: return 0.8
        case .ccBackground, .notificationShadow, .notifications, .folder, .folderBlur: return 1.0
        case .dock, .appSwitcher, .appLibrary: return 0.3
        }
    }

    var targetPaths: [String] {
        switch self {
        case .dock:
            return [
                "/System/Library/PrivateFrameworks/CoreMaterial.framework/dockDark.materialrecipe",
                "/System/Library/PrivateFrameworks/CoreMaterial.framework/dockLight.materialrecipe",
            ]
        case .folder:
            return [
                "/System/Library/PrivateFrameworks/SpringBoardHome.framework/folderDark.materialrecipe",
                "/System/Library/PrivateFrameworks/SpringBoardHome.framework/folderLight.materialrecipe",
            ]
        case .folderBlur:
            return [
                "/System/Library/PrivateFrameworks/SpringBoardHome.framework/folderExpandedBackgroundHome.materialrecipe",
                "/System/Library/PrivateFrameworks/SpringBoardHome.framework/homeScreenOverlay.materialrecipe",
            ]
        case .ccModules:
            return ["/System/Library/PrivateFrameworks/CoreMaterial.framework/modules.materialrecipe"]
        case .ccBackground:
            return ["/System/Library/PrivateFrameworks/CoreMaterial.framework/modulesBackground.materialrecipe"]
        case .appSwitcher:
            return [
                "/System/Library/PrivateFrameworks/SpringBoard.framework/homeScreenBackdrop-application.materialrecipe",
                "/System/Library/PrivateFrameworks/SpringBoard.framework/homeScreenBackdrop-switcher.materialrecipe",
            ]
        case .notifications:
            return [
                "/System/Library/PrivateFrameworks/CoreMaterial.framework/plattersDark.materialrecipe",
                "/System/Library/PrivateFrameworks/CoreMaterial.framework/platters.materialrecipe",
            ]
        case .notificationShadow:
            return [
                "/System/Library/PrivateFrameworks/PlatterKit.framework/platterVibrantShadowDark.visualstyleset",
                "/System/Library/PrivateFrameworks/PlatterKit.framework/platterVibrantShadowLight.visualstyleset",
            ]
        case .appLibrary:
            return [
                "/System/Library/PrivateFrameworks/SpringBoardHome.framework/podBackgroundViewDark.visualstyleset",
                "/System/Library/PrivateFrameworks/SpringBoardHome.framework/podBackgroundViewLight.visualstyleset",
            ]
        }
    }
}

enum MaterialRecipeBuilder {
    enum BuilderError: LocalizedError {
        case serializationFailed
        case sizeMismatch(expected: Int, actual: Int)

        var errorDescription: String? {
            switch self {
            case .serializationFailed:
                return L("Unable to serialize material recipe property list")
            case .sizeMismatch(let expected, let actual):
                return String(format: L("Size mismatch (expected %d bytes, built %d bytes)"), expected, actual)
            }
        }
    }

    static func buildRecipe(
        for target: MaterialSurfaceTarget,
        color: Color,
        blurRadius: Double,
        matchingSize: Int?
    ) throws -> Data {
        let uiColor = UIColor(color)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        uiColor.getRed(&r, green: &g, blue: &b, alpha: &a)

        var plist: [String: Any] = [
            "baseMaterial": [
                "tinting": [
                    "tintAlpha": Double(a) * target.alphaMultiplier,
                    "tintColor": [
                        "red": Double(r),
                        "green": Double(g),
                        "blue": Double(b),
                        "alpha": 1.0,
                    ],
                ],
                "materialFiltering": [
                    "blurRadius": Int(round(blurRadius)),
                ],
            ]
        ]

        if target == .ccModules {
            plist["styles"] = [
                "fill": "moduleFill",
                "stroke": "moduleStroke",
            ]
            plist["materialSettingsVersion"] = 2
        }

        if let expectedSize = matchingSize, expectedSize > 0 {
            return try padBinaryPlist(plist, toExactSize: expectedSize)
        }

        guard let data = try? PropertyListSerialization.data(
            fromPropertyList: plist,
            format: .binary,
            options: 0
        ) else {
            throw BuilderError.serializationFailed
        }
        return data
    }

    static func padBinaryPlist(_ plist: [String: Any], toExactSize targetSize: Int) throws -> Data {
        var working = plist
        guard var data = try? PropertyListSerialization.data(
            fromPropertyList: working,
            format: .binary,
            options: 0
        ) else {
            throw BuilderError.serializationFailed
        }
        if data.count == targetSize { return data }
        if data.count > targetSize {
            throw BuilderError.sizeMismatch(expected: targetSize, actual: data.count)
        }

        var padLength = max(1, targetSize - data.count)
        for step in 0..<200 {
            working["MdC"] = String(repeating: "#", count: max(1, padLength))
            guard let candidate = try? PropertyListSerialization.data(
                fromPropertyList: working,
                format: .binary,
                options: 0
            ) else {
                throw BuilderError.serializationFailed
            }
            data = candidate
            if data.count == targetSize { return data }
            if step < 6 {
                padLength = max(1, padLength + (targetSize - data.count))
            } else {
                padLength += (data.count < targetSize) ? 1 : -1
                if padLength < 1 { break }
            }
        }
        return data
    }
}

struct UIMaterialPreset: Identifiable, Hashable {
    let id: String
    let title: String
    let icon: String
    let paths: [String]
}

struct UIMaterialPresetSection: Identifiable {
    let id: String
    let title: String
    let icon: String
    let presets: [UIMaterialPreset]
}

enum UIMaterialPresetCatalog {
    static var sections: [UIMaterialPresetSection] {
        [
            UIMaterialPresetSection(
                id: "home",
                title: L("Home Screen"),
                icon: "house",
                presets: [
                    UIMaterialPreset(
                        id: "hide_dock_bg",
                        title: L("Hide Dock Background"),
                        icon: "dock.rectangle",
                        paths: MaterialSurfaceTarget.dock.targetPaths
                    ),
                    UIMaterialPreset(
                        id: "clear_folder_bg",
                        title: L("Clear Folder Backgrounds"),
                        icon: "folder",
                        paths: MaterialSurfaceTarget.folder.targetPaths
                    ),
                    UIMaterialPreset(
                        id: "clear_app_library_bg",
                        title: L("Clear App Library Background"),
                        icon: "square.dashed",
                        paths: ["/System/Library/PrivateFrameworks/SpringBoardHome.framework/coplanarLeadingTrailingBackgroundBlur.materialrecipe"]
                    ),
                    UIMaterialPreset(
                        id: "clear_spotlight_bg",
                        title: L("Clear Spotlight Background"),
                        icon: "magnifyingglass",
                        paths: [
                            "/System/Library/PrivateFrameworks/SpringBoardHome.framework/knowledgeBackgroundDarkZoomed.descendantrecipe",
                            "/System/Library/PrivateFrameworks/SpringBoardHome.framework/knowledgeBackgroundZoomed.descendantrecipe",
                        ]
                    ),
                ]
            ),
            UIMaterialPresetSection(
                id: "lock",
                title: L("Lock Screen"),
                icon: "lock",
                presets: [
                    UIMaterialPreset(
                        id: "clear_passcode_bg",
                        title: L("Clear Passcode Background"),
                        icon: "ellipsis.rectangle",
                        paths: ["/System/Library/PrivateFrameworks/CoverSheet.framework/dashBoardPasscodeBackground.materialrecipe"]
                    ),
                    UIMaterialPreset(
                        id: "hide_home_bar",
                        title: L("Hide Home Bar"),
                        icon: "line.3.horizontal",
                        paths: ["/System/Library/PrivateFrameworks/MaterialKit.framework/Assets.car"]
                    ),
                ]
            ),
            UIMaterialPresetSection(
                id: "overlays",
                title: L("Alerts & Overlays"),
                icon: "platter.filled.top.iphone",
                presets: [
                    UIMaterialPreset(
                        id: "clear_notif_bg",
                        title: L("Clear Notification & Widget Backgrounds"),
                        icon: "platter.filled.top.iphone",
                        paths: MaterialSurfaceTarget.notifications.targetPaths
                    ),
                    UIMaterialPreset(
                        id: "clear_switcher_bg",
                        title: L("Clear App Switcher Blur"),
                        icon: "switch.programmable",
                        paths: MaterialSurfaceTarget.appSwitcher.targetPaths
                    ),
                    UIMaterialPreset(
                        id: "clear_cc_bg",
                        title: L("Clear Control Center Background"),
                        icon: "square.grid.2x2",
                        paths: MaterialSurfaceTarget.ccBackground.targetPaths
                    ),
                ]
            ),
            UIMaterialPresetSection(
                id: "sounds",
                title: L("Sound Effects"),
                icon: "speaker.wave.2",
                presets: [
                    UIMaterialPreset(
                        id: "mute_charge",
                        title: L("Disable Charge Sound"),
                        icon: "bolt",
                        paths: ["/System/Library/Audio/UISounds/connect_power.caf"]
                    ),
                    UIMaterialPreset(
                        id: "mute_low_battery",
                        title: L("Disable Low Battery Sound"),
                        icon: "battery.25",
                        paths: ["/System/Library/Audio/UISounds/low_power.caf"]
                    ),
                    UIMaterialPreset(
                        id: "mute_payment",
                        title: L("Disable Payment Sounds"),
                        icon: "creditcard",
                        paths: [
                            "/System/Library/Audio/UISounds/payment_success.caf",
                            "/System/Library/Audio/UISounds/payment_failure.caf",
                        ]
                    ),
                ]
            ),
        ]
    }
}
