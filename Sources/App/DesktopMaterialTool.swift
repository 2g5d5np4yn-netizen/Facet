// SPDX-License-Identifier: GPL-3.0-only
//
//  DesktopMaterialTool.swift
//  Desktop material tinting (.materialrecipe fixed-size builder) and UI surface presets.
//

import SwiftUI

struct DesktopMaterialTool: View {
    enum Mode: String, CaseIterable, Identifiable {
        case tinting
        case presets

        var id: String { rawValue }

        var title: String {
            switch self {
            case .tinting: return L("Material Tinting")
            case .presets: return L("UI Presets")
            }
        }
    }

    @EnvironmentObject private var model: AppModel
    @ObservedObject private var registry = ToolBackendRegistry.shared
    @ObservedObject private var krwAccess = KRWAccessManager.shared

    @State private var mode: Mode = .tinting
    @State private var selectedTarget: MaterialSurfaceTarget = .dock
    @State private var tintColor: Color = .blue
    @State private var blurRadius: Double = 30
    @State private var enabledPresetIDs: Set<String> = []
    @State private var statusMessage: String?
    @State private var stagedURL: URL?
    @State private var isApplying = false

    var body: some View {
        List {
            Section {
                Picker(L("Mode"), selection: $mode) {
                    ForEach(Mode.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
            }

            if mode == .tinting {
                tintingSections
            } else {
                presetSections
            }

            if isApplying {
                HStack(spacing: 8) { ProgressView(); Text(L("Applying…")) }
            }
            if let statusMessage {
                Section(L("Status")) {
                    Text(statusMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if let stagedURL {
                        ShareLink(item: stagedURL) {
                            Label(L("Share Generated Recipe"), systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }

            Section {
                Button {
                    model.respring()
                } label: {
                    Label(L("Refresh SpringBoard"), systemImage: "arrow.clockwise")
                }
            }
        }
        .navigationTitle(L("Desktop Material & UI Presets"))
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var tintingSections: some View {
        Section(L("Material Element")) {
            Picker(L("Target"), selection: $selectedTarget) {
                ForEach(MaterialSurfaceTarget.allCases) { target in
                    Label(target.title, systemImage: target.systemIcon).tag(target)
                }
            }

            ColorPicker(L("Tint Color"), selection: $tintColor, supportsOpacity: true)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L("Blur Radius"))
                    Spacer()
                    Text("\(Int(blurRadius))")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Slider(value: $blurRadius, in: 0...150, step: 1)
            }

            VStack(alignment: .leading, spacing: 4) {
                ForEach(selectedTarget.targetPaths, id: \.self) { path in
                    Text(path)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }

        Section {
            Button {
                applyMaterialChange()
            } label: {
                Label(L("Apply Material Changes"), systemImage: "paintbrush")
            }
        } footer: {
            Text(L("Preserves the exact original .materialrecipe byte size whenever readable; changes revert after reboot. Under iOS 26/27 Liquid Glass, Dock / Folder / Control Center surfaces prioritize glass rendering until Reduce Transparency is enabled."))
        }
    }

    @ViewBuilder
    private var presetSections: some View {
        ForEach(UIMaterialPresetCatalog.sections) { section in
            Section {
                ForEach(section.presets) { preset in
                    Toggle(isOn: Binding(
                        get: { enabledPresetIDs.contains(preset.id) },
                        set: { active in
                            if active {
                                enabledPresetIDs.insert(preset.id)
                            } else {
                                enabledPresetIDs.remove(preset.id)
                            }
                        }
                    )) {
                        Label(preset.title, systemImage: preset.icon)
                    }
                }
            } header: {
                Label(section.title, systemImage: section.icon)
            }
        }

        Section {
            Button {
                applySelectedPresets()
            } label: {
                Label(
                    String(format: L("Apply %d Selected Presets"), enabledPresetIDs.count),
                    systemImage: "checkmark.circle"
                )
            }
            .disabled(enabledPresetIDs.isEmpty)

            Button(role: .destructive) {
                enabledPresetIDs.removeAll()
                statusMessage = L("Cleared selected presets")
            } label: {
                Label(L("Reset Selection"), systemImage: "arrow.uturn.backward")
            }
            .disabled(enabledPresetIDs.isEmpty)
        }
    }

    private func applyMaterialChange() {
        isApplying = true
        statusMessage = nil
        let target = selectedTarget
        let tint = tintColor
        let blur = blurRadius
        DispatchQueue.global(qos: .userInitiated).async {
        var messages: [String] = []
        var lastURL: URL?

        for path in selectedTarget.targetPaths {
            let expectedSize = registry.readFile(at: path)?.count
            do {
                let data = try MaterialRecipeBuilder.buildRecipe(
                    for: target,
                    color: tint,
                    blurRadius: blur,
                    matchingSize: expectedSize
                )
                let res = registry.stageOrWrite(
                    data: data,
                    targetPath: path,
                    label: "material-\(selectedTarget.rawValue)"
                )
                messages.append(res.message)
                if let url = res.stagedURL { lastURL = url }
            } catch {
                messages.append(error.localizedDescription)
            }
        }

        let summary = messages.joined(separator: "\n")
        DispatchQueue.main.async {
            isApplying = false
            statusMessage = summary
            stagedURL = lastURL
        }
        }
    }

    private func applySelectedPresets() {
        let selected = UIMaterialPresetCatalog.sections
            .flatMap(\.presets)
            .filter { enabledPresetIDs.contains($0.id) }

        var payloadLines: [String] = []
        for preset in selected {
            payloadLines.append("[\(preset.id)] \(preset.title)")
            for path in preset.paths {
                payloadLines.append("  -> \(path)")
            }
        }
        let manifest = Data(payloadLines.joined(separator: "\n").utf8)
        // Presets are a design manifest only; keep it as a local document.
        let result = LocalStagingToolBackend().stageOrWrite(
            data: manifest,
            targetPath: "DesktopUIPresets.txt",
            label: "ui-presets"
        )
        statusMessage = result.message
        stagedURL = result.stagedURL
    }
}
