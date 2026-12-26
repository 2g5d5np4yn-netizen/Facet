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
    static let hostsPath = "/etc/hosts"
    static let hostsBegin = "# facet-ota-block begin"
    static let hostsEnd = "# facet-ota-block end"
    /// Apple update catalogue, firmware download and recovery domains
    /// (github.com/563617356/bolockota). Resolving them to 0.0.0.0 makes the
    /// device fail every update check; effective immediately, survives reboot.
    static let blockedDomains = [
        "gdmf.apple.com", "gdmf-ados.apple.com", "mesu.apple.com", "gsra.apple.com",
        "xp.apple.com", "updates.cdn-apple.com", "updates-http.cdn-apple.com",
        "appldnld.apple.com", "secure-appldnld.apple.com", "swcdn.apple.com",
        "swscan.apple.com", "swdist.apple.com", "swdownload.apple.com", "skl.apple.com",
        "oscdn.apple.com", "osrecovery.apple.com", "wkms-public.apple.com", "gg.apple.com",
        "gs.apple.com", "ig.apple.com", "configuration.apple.com", "gnf-mdn.apple.com",
        "gnf-mr.apple.com", "swpost.apple.com",
    ]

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
    @State private var hostsBlocked: Bool?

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
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Block update servers (hosts)"))
                            .font(.body.weight(.medium))
                        Text(Self.hostsPath)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(hostsBlocked == nil ? L("Unknown") : (hostsBlocked! ? L("Blocked") : L("Off")))
                        .font(.subheadline)
                        .foregroundStyle(hostsBlocked == true ? .orange : .secondary)
                }
                Button {
                    applyHostsBlock(true)
                } label: {
                    Label(L("Block OTA servers now"), systemImage: "network.badge.shield.half.filled")
                }
                Button {
                    applyHostsBlock(false)
                } label: {
                    Label(L("Remove server block"), systemImage: "network")
                }
                if isApplying || krwAccess.busy {
                    HStack(spacing: 8) { ProgressView(); Text(L("Applying…")) }
                }
                if let statusMessage {
                    Text(statusMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text(L("DNS block (effective immediately)"))
            } footer: {
                Text(L("Points Apple's update, firmware-download and recovery domains at 0.0.0.0 in /etc/hosts. Software Update then reports it cannot check for updates. Survives reboot; remove the block before updating via iTunes/Finder is not needed for USB restores."))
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

            } header: {
                Text(L("Disable OTA daemons (takes effect after reboot)"))
            } footer: {
                Text(L("Writes the OTA daemon entries into launchd's disabled.plist. launchd keeps its own copy in memory and may rewrite the file before a reboot, so use the DNS block for an immediate effect and this for the daemon-level disable after reboot."))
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
        if let hosts = registry.readFile(at: Self.hostsPath),
           let text = String(data: hosts, encoding: .utf8) {
            hostsBlocked = text.contains(Self.hostsBegin) && text.contains("mesu.apple.com")
        } else {
            hostsBlocked = nil
        }
        guard let data = registry.readFile(at: Self.disabledPlistPath),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return
        }
        for idx in daemons.indices {
            daemons[idx].isDisabled = (plist[daemons[idx].label] as? Bool) ?? false
        }
    }

    private func applyHostsBlock(_ block: Bool) {
        var text = (registry.readFile(at: Self.hostsPath)).flatMap { String(data: $0, encoding: .utf8) }
            ?? "127.0.0.1 localhost\n255.255.255.255 broadcasthost\n::1 localhost\n"
        // Remove any previous block first so the operation is idempotent.
        if let start = text.range(of: Self.hostsBegin),
           let end = text.range(of: Self.hostsEnd, range: start.upperBound..<text.endIndex) {
            text.removeSubrange(start.lowerBound..<end.upperBound)
        }
        if block {
            var block = "\n" + Self.hostsBegin + "\n"
            for domain in Self.blockedDomains {
                block += "0.0.0.0 \(domain)\n"
            }
            block += Self.hostsEnd + "\n"
            text += block
        }
        guard let data = text.data(using: .utf8) else { return }
        isApplying = true
        statusMessage = nil
        registry.stageOrWriteAsync(data: data, targetPath: Self.hostsPath,
                                   label: block ? "ota-hosts-block" : "ota-hosts-restore") { result in
            isApplying = false
            statusMessage = result.message
            reloadFromSystem()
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
                reloadFromSystem()
            }
        } catch {
            statusMessage = L("Failed: ") + error.localizedDescription
        }
    }
}
