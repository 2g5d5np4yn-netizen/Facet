// SPDX-License-Identifier: GPL-3.0-only
import Combine
import Darwin
import Foundation
import UIKit

/// Owns the vendored Terminus kernel read/write session.
///
/// All Terminus calls run on a private serial queue. The target is checked
/// against an exact machine/build profile before anything is initialized.
final class TerminusController: ObservableObject {
    /// The kernel session survives navigation so reopening the console cannot
    /// initialize a second session against the same global Terminus context.
    static let shared = TerminusController()

    enum Phase: Equatable {
        case idle
        case unsupported
        case initializing
        case ready
        case probing
        case shuttingDown
        case failed(String)
    }

    @Published private(set) var phase: Phase
    @Published private(set) var lines: [String] = []
    @Published private(set) var info: KRWInfo?
    @Published private(set) var lastError = ""

    let machine: String
    let build: String
    let profileName: String?

    private let queue = DispatchQueue(label: "com.huami.facet.terminus",
                                      qos: .userInitiated)
    private var busy = false
    private let logURL: URL = {
        let documents = FileManager.default.urls(for: .documentDirectory,
                                                 in: .userDomainMask)[0]
        return documents.appendingPathComponent("Terminus.log")
    }()
    private var logHandle: FileHandle?

    private static let logTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    private static let krwOK: Int32 = 0
    private static let krwSlideStaged: Int32 = 1

    init() {
        let machine = Self.sysctlString("hw.machine")
        let build = Self.sysctlString("kern.osversion")
        self.machine = machine.isEmpty ? "unknown" : machine
        self.build = build.isEmpty ? "unknown" : build

        if let profile = KRWTargetProfileFind(self.machine, self.build) {
            self.profileName = KRWTargetProfileName(profile)
            self.phase = .idle
        } else {
            self.profileName = nil
            self.phase = .unsupported
        }

        let header = "=== Terminus session \(ISO8601DateFormatter().string(from: Date())) target \(self.machine)/\(self.build) ===\n"
        try? header.write(to: self.logURL, atomically: true, encoding: .utf8)
        self.logHandle = try? FileHandle(forWritingTo: self.logURL)
        self.logHandle?.seekToEndOfFile()
    }

    var isSupported: Bool { profileName != nil }

    var targetLine: String {
        "\(machine) / \(build)"
    }

    var statusText: String {
        switch phase {
        case .idle:
            return L("Ready to initialize")
        case .unsupported:
            return L("No exact Terminus profile for this device/build")
        case .initializing:
            return L("Resolving KASLR and preparing KRW…")
        case .ready:
            return L("Kernel read/write is ready")
        case .probing:
            return L("Running read/write probe…")
        case .shuttingDown:
            return L("Closing kernel session…")
        case .failed(let message):
            return message
        }
    }

    var canInitialize: Bool {
        guard !busy, isSupported else { return false }
        switch phase {
        case .idle, .failed:
            return true
        default:
            return false
        }
    }

    var canProbe: Bool {
        !busy && phase == .ready
    }

    var canShutdown: Bool {
        guard !busy else { return false }
        switch phase {
        case .ready, .failed:
            return true
        default:
            return false
        }
    }

    var kernelBase: UInt64? { info?.kernelBase }
    var kernelSlide: UInt64? { info?.kernelSlide }

    func initialize() {
        guard canInitialize else { return }
        busy = true
        lastError = ""
        info = nil
        phase = .initializing
        setIdleTimerDisabled(true)
        append("Terminus: target \(targetLine), profile \(profileName ?? "none")")
        append("Terminus: initializing (KASLR + ANE carrier)")

        queue.async { [weak self] in
            let logger: (String) -> Void = { line in
                DispatchQueue.main.async {
                    self?.append("Terminus: \(line)")
                }
            }

            var status = krw_init(logger)
            if status == Self.krwSlideStaged {
                DispatchQueue.main.async {
                    self?.append("Terminus: slide cached for this boot; continuing")
                }
                status = krw_init(logger)
            }

            if status == Self.krwOK && krw_is_ready() {
                let current = krw_info()
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.busy = false
                    self.info = current
                    self.lastError = ""
                    self.phase = .ready
                    self.setIdleTimerDisabled(false)
                    self.append(String(format:
                        "Terminus: ready base=0x%016llx slide=0x%016llx capabilities=0x%llx",
                        current.kernelBase, current.kernelSlide,
                        current.capabilities))
                }
            } else {
                let error = krw_last_error()
                let description = error.isEmpty ? "status \(status)" : error
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.busy = false
                    self.lastError = description
                    self.phase = .failed(description)
                    self.setIdleTimerDisabled(false)
                    self.append("Terminus: initialize FAILED — \(description)")
                }
            }
        }
    }

    func runProbe() {
        guard canProbe else { return }
        busy = true
        phase = .probing
        setIdleTimerDisabled(true)
        append("Terminus: read/write probe started")
        queue.async { [weak self] in
            let status = krw_run_probe()
            let current = krw_info()
            let ready = krw_is_ready()
            if status == Self.krwOK {
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.busy = false
                    self.info = current
                    self.lastError = ""
                    self.phase = .ready
                    self.setIdleTimerDisabled(false)
                    self.append("Terminus: read/write probe PASS")
                }
            } else {
                let error = krw_last_error()
                let description = error.isEmpty ? "status \(status)" : error
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.busy = false
                    self.lastError = description
                    self.phase = ready ? .ready : .failed(description)
                    self.setIdleTimerDisabled(false)
                    self.append("Terminus: read/write probe FAILED — \(description)")
                }
            }
        }
    }

    func shutdown() {
        guard canShutdown else { return }
        busy = true
        phase = .shuttingDown
        setIdleTimerDisabled(true)
        append("Terminus: closing kernel session")
        queue.async { [weak self] in
            let status = krw_deinit()
            let error = krw_last_error()
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.busy = false
                self.info = nil
                self.setIdleTimerDisabled(false)
                if status == Self.krwOK {
                    self.lastError = ""
                    self.phase = .idle
                    self.append("Terminus: session closed")
                } else {
                    let description = error.isEmpty ? "status \(status)" : error
                    self.lastError = description
                    self.phase = .failed(description)
                    self.append("Terminus: close FAILED — \(description)")
                }
            }
        }
    }

    /// Queues behind initialization/probe work and always tears down the
    /// global context. Unlike the manual Shutdown button, background cleanup
    /// must not be skipped merely because an initialization is still busy.
    func shutdownForBackground(completion: @escaping () -> Void) {
        append("Terminus: parking kernel session for background")
        queue.async { [weak self] in
            let status = krw_deinit()
            let error = krw_last_error()
            DispatchQueue.main.async {
                guard let self else { completion(); return }
                self.busy = false
                self.info = nil
                self.phase = self.isSupported ? .idle : .unsupported
                self.lastError = status == Self.krwOK ? "" : error
                self.setIdleTimerDisabled(false)
                self.append("Terminus: background park completed status=\(status)")
                completion()
            }
        }
    }

    private func append(_ line: String) {
        lines.append(line)
        let stamped = "[\(Self.logTime.string(from: Date()))] \(line)\n"
        NSLog("[Terminus] %@", line)
        if let handle = logHandle,
           let data = stamped.data(using: .utf8) {
            do {
                try handle.write(contentsOf: data)
                try handle.synchronize()
            } catch {
                // File logging is diagnostic only; the console still has the line.
            }
        }
    }

    private func setIdleTimerDisabled(_ disabled: Bool) {
        let apply = { UIApplication.shared.isIdleTimerDisabled = disabled }
        if Thread.isMainThread {
            apply()
        } else {
            DispatchQueue.main.async(execute: apply)
        }
    }

    private static func sysctlString(_ name: String) -> String {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 1 else {
            return ""
        }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else {
            return ""
        }
        return String(cString: buffer)
    }
}
