// SPDX-License-Identifier: GPL-3.0-only
//
//  HiddenSpringBoardTool.swift
//  SpringBoard hidden plist browser and quick toggles exposed once
//  Terminus has activated system file access.
//

import SwiftUI

private struct HiddenSpringBoardToggle: Identifiable {
    let id: String
    let title: String
    let detail: String
    let key: String
    let path: String
}

private final class HiddenSpringBoardModel: ObservableObject {
    @Published var values: [String: Bool] = [:]
    @Published var status = ""
    @Published var busy = false

    let toggles: [HiddenSpringBoardToggle] = [
        HiddenSpringBoardToggle(
            id: "touches", title: "Show Touches",
            detail: "Draws a dot wherever you touch the screen.",
            key: "BKDigitizerVisualizeTouches",
            path: "/var/Managed Preferences/mobile/com.apple.backboardd.plist"),
        HiddenSpringBoardToggle(
            id: "build", title: "Show Build Version",
            detail: "Shows the iOS build number in the status bar.",
            key: "UIStatusBarShowBuildVersion",
            path: "/var/Managed Preferences/mobile/.GlobalPreferences.plist"),
        HiddenSpringBoardToggle(
            id: "metalhud", title: "Metal HUD in All Apps",
            detail: "Shows the Metal frame-rate overlay in Metal apps.",
            key: "MetalForceHudEnabled",
            path: "/var/Managed Preferences/mobile/.GlobalPreferences.plist"),
        HiddenSpringBoardToggle(
            id: "lowbatt", title: "Disable Low Battery Alerts",
            detail: "No more 20% / 10% battery pop-ups.",
            key: "SBHideLowPowerAlerts",
            path: "/var/Managed Preferences/mobile/com.apple.springboard.plist"),
        HiddenSpringBoardToggle(
            id: "breadcrumbs", title: "Disable Breadcrumbs",
            detail: "No back-to-app chip in the status bar.",
            key: "SBNeverBreadcrumb",
            path: "/var/Managed Preferences/mobile/com.apple.springboard.plist"),
        HiddenSpringBoardToggle(
            id: "lockafterrespring", title: "Disable Lock After Respring",
            detail: "The device stays unlocked after SpringBoard restarts.",
            key: "SBDontLockAfterCrash",
            path: "/var/Managed Preferences/mobile/com.apple.springboard.plist"),
        HiddenSpringBoardToggle(
            id: "pastesound", title: "Play Sound on Paste",
            detail: "Plays a sound whenever an app reads the clipboard.",
            key: "PlaySoundOnPaste",
            path: "/var/Managed Preferences/mobile/com.apple.Pasteboard.plist"),
        HiddenSpringBoardToggle(
            id: "pastenotify", title: "System Paste Notifications",
            detail: "Shows a banner whenever an app pastes.",
            key: "AnnounceAllPastes",
            path: "/var/Managed Preferences/mobile/com.apple.Pasteboard.plist"),
        HiddenSpringBoardToggle(
            id: "appstoredbg", title: "App Store Debug Gesture",
            detail: "Enables the App Store's hidden debug gesture.",
            key: "debugGestureEnabled",
            path: "/var/Managed Preferences/mobile/com.apple.AppStore.plist"),
        HiddenSpringBoardToggle(
            id: "notesdbg", title: "Notes Debug Mode",
            detail: "Enables Notes' debug mode.",
            key: "DebugModeEnabled",
            path: "/var/Managed Preferences/mobile/com.apple.mobilenotes.plist"),
    ]

    private let managedRoot = "/var/Managed Preferences/mobile"

    func load() {
        var next: [String: Bool] = [:]
        for toggle in toggles {
            next[toggle.id] = readValue(toggle) ?? false
        }
        values = next
    }

    private func readValue(_ toggle: HiddenSpringBoardToggle) -> Bool? {
        let direct = ([toggle.path, managedRoot + "/" + (toggle.path as NSString).lastPathComponent]
            .compactMap { try? Data(contentsOf: URL(fileURLWithPath: $0)) }
            .first { !$0.isEmpty })
        guard let data = direct,
              let obj = try? PropertyListSerialization.propertyList(
                from: data, options: [], format: nil),
              let dict = obj as? [String: Any],
              let value = dict[toggle.key] else { return nil }
        if let bool = value as? Bool { return bool }
        if let number = value as? NSNumber { return number.boolValue }
        return nil
    }

    func set(_ toggle: HiddenSpringBoardToggle, on: Bool) {
        guard !busy else { return }
        busy = true
        status = "Writing \(toggle.title)…"
        let snapshot = values
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let result = self.write(toggle, on: on)
            DispatchQueue.main.async {
                self.busy = false
                if result.ok {
                    self.values[toggle.id] = on
                    self.status = "\(toggle.title): \(on ? "enabled" : "removed"). Refresh SpringBoard to apply."
                } else {
                    self.values = snapshot
                    self.status = "\(toggle.title) failed: \(result.message)"
                }
            }
        }
    }

    private func write(_ toggle: HiddenSpringBoardToggle,
                       on: Bool) -> ToolOperationResult {
        let candidates = [toggle.path,
                          managedRoot + "/" + (toggle.path as NSString).lastPathComponent,
                          "/private" + toggle.path]
        guard let existing = candidates.first(where: {
            FileManager.default.fileExists(atPath: $0)
        }) else {
            return ToolOperationResult(ok: false,
                message: "\(toggle.path) was not found in this sandbox")
        }
        var dict: [String: Any] = [:]
        if let data = try? Data(contentsOf: URL(fileURLWithPath: existing)),
           !data.isEmpty,
           let obj = try? PropertyListSerialization.propertyList(
            from: data, options: [], format: nil),
           let parsed = obj as? [String: Any] {
            dict = parsed
        } else if FileManager.default.fileExists(atPath: existing) {
            return ToolOperationResult(ok: false,
                message: "\(existing) is not a dictionary plist")
        }
        if on {
            dict[toggle.key] = true
        } else {
            dict.removeValue(forKey: toggle.key)
        }
        guard let output = try? PropertyListSerialization.data(
            fromPropertyList: dict, format: .binary, options: 0) else {
            return ToolOperationResult(ok: false,
                message: "could not encode \(toggle.key)")
        }
        return KRWSystemToolBackend.writeDirectly(output, to: existing)
    }
}

struct HiddenSpringBoardTool: View {
    @StateObject private var model = HiddenSpringBoardModel()
    @ObservedObject private var access = KRWAccessManager.shared

    private let directories: [(title: String, path: String, icon: String)] = [
        ("SpringBoard", "/private/var/mobile/Library/SpringBoard", "sparkles.rectangle.stack"),
        ("SpringBoard Preferences", "/private/var/mobile/Library/Preferences", "slider.horizontal.3"),
        ("Managed Preferences", "/var/Managed Preferences/mobile", "doc.badge.gearshape"),
        ("SpringBoardHome", "/private/var/mobile/Library/SpringBoardHome", "square.grid.2x2"),
        ("SpringBoard Cache", "/private/var/mobile/Library/Caches/com.apple.springboard", "internaldrive"),
        ("BackBoard", "/private/var/mobile/Library/BackBoard", "keyboard"),
    ]

    var body: some View {
        KRWAccessGate {
            List {
                Section {
                    ForEach(directories, id: \.path) { dir in
                        NavigationLink {
                            RootFileBrowserTool(initialPath: dir.path)
                        } label: {
                            Label(dir.title, systemImage: dir.icon)
                        }
                    }
                } header: {
                    Text("Hidden SpringBoard Plists")
                } footer: {
                    Text("System file access is already active on this page, so these normally sandboxed SpringBoard and Managed Preferences locations can be opened read-only in the browser. Edits use Facet's verified in-place writer.")
                }

                Section {
                    Button {
                        model.load()
                    } label: {
                        Label("Refresh Values", systemImage: "arrow.clockwise")
                    }
                    .disabled(model.busy)
                    if model.busy {
                        ProgressView()
                    }
                    if !model.status.isEmpty {
                        Text(model.status)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Hidden Preference Toggles")
                }

                Section {
                    ForEach(model.toggles) { toggle in
                        Toggle(isOn: Binding(
                            get: { model.values[toggle.id] ?? false },
                            set: { model.set(toggle, on: $0) }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(toggle.title)
                                Text(toggle.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .disabled(model.busy || !access.isActive)
                    }
                } header: {
                    Text("SpringBoard & System Switches")
                } footer: {
                    Text("Off removes the key so iOS returns to its default. Most switches need Refresh SpringBoard or a daemon restart to take effect.")
                }
            }
        }
        .navigationTitle("SpringBoard Plists & Hidden Settings")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.load() }
    }
}
