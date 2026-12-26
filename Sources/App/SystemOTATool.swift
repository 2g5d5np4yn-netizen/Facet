// SPDX-License-Identifier: GPL-3.0-only
//
//  SystemOTATool.swift
//  Inspects and generates launchd disabled.plist configuration for iOS OTA daemons.
//

import SwiftUI

struct OTADaemonInfo: Identifiable {
    let id: String
    let label: String
    let subtitle: String
    var isDisabled: Bool?
}

struct SystemOTATool: View {
    static let disabledPlistPath = "/private/var/db/com.apple.xpc.launchd/disabled.plist"

    private static let defaultDaemons: [OTADaemonInfo] = [
        OTADaemonInfo(id: "com.apple.mobile.softwareupdated", label: "com.apple.mobile.softwareupdated", subtitle: "Software Update Daemon", isDisabled: nil),
        OTADaemonInfo(id: "com.apple.OTATaskingAgent", label: "com.apple.OTATaskingAgent", subtitle: "OTA Tasking Agent", isDisabled: nil),
        OTADaemonInfo(id: "com.apple.softwareupdateservicesd", label: "com.apple.softwareupdateservicesd", subtitle: "Software Update Services", isDisabled: nil),
        OTADaemonInfo(id: "com.apple.mobile.NRDUpdated", label: "com.apple.mobile.NRDUpdated", subtitle: "RecoveryOS Update Daemon", isDisabled: nil),
    ]

    @ObservedObject private var registry = ToolBackendRegistry.shared
    @ObservedObject private var krwAccess = KRWAccessManager.shared
    @State private var daemons: [OTADaemonInfo] = defaultDaemons
    @State private var isApplying = false
    @State private var statusMessage: String?
    @State private var stagedURL: URL?

    private var summaryStatus: (text: String, color: Color) {
        let states = daemons.compactMap(\.isDisabled)
        guard !states.isEmpty else { return (L("Unknown"), .secondary) }
        if states.allSatisfy({ $0 }) { return (L("Disabled"), .orange) }
        if states.allSatisfy({ !$0 }) { return (L("Enabled"), .green) }
        return (L("Partial"), .yellow)
    }

    var body: some View {
        List {
            Section(L("Status")) {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.down.circle")
                        .font(.title3)
                        .foregroundStyle(.blue)
                    Text(L("System OTA Updates"))
                        .font(.body.weight(.medium))
                    Spacer()
                    Text(summaryStatus.text)
                        .font(.subheadline)
                        .foregroundStyle(summaryStatus.color)
                }

                Text(Self.disabledPlistPath)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            Section {
                Button {
                    applyOTADisabled(true)
                } label: {
                    Label(L("Disable System OTA Updates"), systemImage: "nosign")
                }

                Button {
                    applyOTADisabled(false)
                } label: {
                    Label(L("Restore System OTA Updates"), systemImage: "arrow.counterclockwise")
                }

                if isApplying || krwAccess.busy {
                HStack(spacing: 8) { ProgressView(); Text(L("Applying…")) }
            }
            if let statusMessage {
                    Text(statusMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if let stagedURL {
                    ShareLink(item: stagedURL) {
                        Label(L("Share disabled.plist"), systemImage: "square.and.arrow.up")
                    }
                }
            } header: {
                Text(L("Actions"))
            } footer: {
                Text(L("Writes iOS OTA daemon entries into launchd's disabled.plist. A reboot is required for changes to take effect."))
            }

            Section(L("OTA Update Daemons")) {
                ForEach(daemons) { daemon in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(daemon.label)
                                .font(.subheadline.monospaced())
                            Text(daemon.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(stateBadge(daemon.isDisabled))
                            .font(.caption.monospaced())
                            .foregroundStyle(stateColor(daemon.isDisabled))
                    }
                }
            }
        }
        .navigationTitle(L("System OTA Updates"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(action: reloadFromSystem) {
                    Image(systemName: "arrow.clockwise")
                }
            }
        }
        .onAppear(perform: reloadFromSystem)
        .onReceive(KRWAccessManager.shared.$state) { state in
            if case .sandboxEscaped = state { reloadFromSystem() }
        }
    }

    private func stateBadge(_ disabled: Bool?) -> String {
        guard let disabled else { return "—" }
        return disabled ? L("Disabled") : L("Enabled")
    }

    private func stateColor(_ disabled: Bool?) -> Color {
        guard let disabled else { return .secondary }
        return disabled ? .orange : .green
    }

    private func reloadFromSystem() {
        guard let data = registry.readFile(at: Self.disabledPlistPath),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return
        }
        for idx in daemons.indices {
            daemons[idx].isDisabled = (plist[daemons[idx].label] as? Bool) ?? false
        }
    }

    private func applyOTADisabled(_ disabled: Bool) {
        var plist: [String: Any] = [:]
        if let existing = registry.readFile(at: Self.disabledPlistPath),
           let parsed = try? PropertyListSerialization.propertyList(from: existing, options: [], format: nil) as? [String: Any] {
            plist = parsed
        }

        for idx in daemons.indices {
            daemons[idx].isDisabled = disabled
            if disabled {
                plist[daemons[idx].label] = true
            } else {
                plist.removeValue(forKey: daemons[idx].label)
            }
        }

        do {
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
            isApplying = true
            registry.stageOrWriteAsync(
                data: data,
                targetPath: Self.disabledPlistPath,
                label: disabled ? "ota-disable" : "ota-enable"
            ) { result in
                isApplying = false
                statusMessage = result.message
                stagedURL = result.stagedURL
            }
        } catch {
            statusMessage = L("Failed: ") + error.localizedDescription
        }
    }
}
