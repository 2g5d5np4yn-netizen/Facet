// SPDX-License-Identifier: GPL-3.0-only
import Combine
import Darwin
import Foundation
import UIKit

/// Read-only bring-up probe for the Terminus-backed VFS layer.
/// Launch with `--krw-file-selftest`. Every line is flushed to
/// `Documents/KRWFile-progress.log` before the next kernel read so a fault can
/// still be attributed after a reboot.
final class KRWFileSelfTest {
    static let shared = KRWFileSelfTest()

    private var cancellables = Set<AnyCancellable>()
    private var started = false
    private var testStarted = false
    private var finished = false
    private var sandboxMode = false
    private var fgMode = false
    private var managerMode = false
    private var readCarMode = false
    private var growMode = false
    private var otaMode = false
    private var fontProbeMode = false
    private var sysMode = false
    private var managerWriteStarted = false
    private let queue = DispatchQueue(label: "com.huami.facet.krwfile.selftest")
    private let logLock = NSLock()
    private var output = ""
    private var progressHandle: FileHandle?
    private var progressURL: URL?

    func startIfRequested() {
        let arguments = ProcessInfo.processInfo.arguments
        let fileMode = arguments.contains("--krw-file-selftest")
        let fg = arguments.contains("--krw-fg-selftest")
        let manager = arguments.contains("--krw-manager-selftest")
        let readCar = arguments.contains("--krw-readcar-selftest")
        let grow = arguments.contains("--krw-grow-selftest")
        let ota = arguments.contains("--krw-ota-selftest")
        let fontProbe = arguments.contains("--krw-fontprobe-selftest")
        let sys = arguments.contains("--krw-sys-selftest")
        let sandboxMode = arguments.contains("--krw-sandbox-selftest") || fg || sys
        guard fileMode || sandboxMode || manager || readCar || grow || ota || fontProbe else {
            return
        }
        self.fontProbeMode = fontProbe
        self.growMode = grow
        self.otaMode = ota
        self.readCarMode = readCar
        self.sandboxMode = sandboxMode
        self.fgMode = fg
        self.sysMode = sys
        self.managerMode = manager
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.start()
        }
    }

    private func start() {
        guard !started else { return }
        started = true
        beginProgressLog()
        if managerMode {
            startManagerTest()
            return
        }
        if readCarMode {
            startReadCarTest()
            return
        }
        if growMode {
            startGrowTest()
            return
        }
        if otaMode {
            startActivationProbe { probe in probe.otaProbe() }
            return
        }
        if fontProbeMode {
            startActivationProbe { probe in probe.fontProbe() }
            return
        }
        append("Terminus init requested")
        let controller = TerminusController.shared
        guard controller.isSupported else {
            finish("unsupported target", controller: controller)
            return
        }
        controller.$phase
            .receive(on: RunLoop.main)
            .sink { [weak self] phase in
                guard let self = self else { return }
                switch phase {
                case .ready:
                    guard !self.testStarted else { return }
                    self.testStarted = true
                    self.runProbe(controller: controller)
                case .failed(let message):
                    self.finish("Terminus init failed: \(message)", controller: controller)
                default:
                    break
                }
            }
            .store(in: &cancellables)
        controller.initialize()
    }

    private func runProbe(controller: TerminusController) {
        append("Terminus ready; starting read-only vm_map probe")
        queue.async { [weak self] in
            guard let self = self else { return }
            FacetKRWFileSetLogHandler { message in
                self.append("C: " + message)
            }
            let durable = NSTemporaryDirectory() + "KRWFile-c.log"
            unlink(durable)
            FacetKRWFileSetDurableLog(durable)

            var lines: [String] = []
            lines.append("target=\(controller.targetLine)")
            lines.append("profile=\(controller.profileName ?? "none")")

            if self.sandboxMode {
                var failure: NSString?
                let tokens = FacetKRWIssueSandboxTokens(["/", "/private/var"], &failure)
                if let failure {
                    lines.append("tokenFailure=\(failure)")
                }
                lines.append("tokenCount=\(tokens?.count ?? 0)")
                var consumed = 0
                if let tokens {
                    for path in tokens.keys.sorted() {
                        if let token = tokens[path], hd_consume_token(token) >= 0 {
                            consumed += 1
                            lines.append("consumed=\(path)")
                        } else {
                            lines.append("consumeFailed=\(path)")
                        }
                    }
                }
                let rootFD = open("/", O_RDONLY | O_DIRECTORY)
                lines.append("rootOpen=\(rootFD >= 0 ? "ok" : "errno \(errno)")")
                if rootFD >= 0 { close(rootFD) }
                let mobileFD = open("/private/var/mobile", O_RDONLY | O_DIRECTORY)
                lines.append("mobileOpen=\(mobileFD >= 0 ? "ok" : "errno \(errno)")")
                if mobileFD >= 0 { close(mobileFD) }
                if self.fgMode, consumed > 0 {
                    self.testDescriptorWritable { line in
                        lines.append(line)
                        self.append(line)
                    }
                }
                if self.sysMode, consumed > 0 {
                    self.testSystemOverwrite { line in
                        lines.append(line)
                        self.append(line)
                    }
                }
                let rootNames = (try? FileManager.default.contentsOfDirectory(atPath: "/"))?.count ?? -1
                lines.append("rootEntries=\(rootNames)")
                let targets = [
                    "/System/Library/Fonts/Core/SFUI.ttf",
                    "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches/com.apple.MobileGestalt.plist",
                    "/private/var/db/com.apple.xpc.launchd/disabled.plist",
                    "/private/var/mobile/Library/Preferences"
                ]
                for target in targets {
                    let rfd = open(target, O_RDONLY)
                    let rdesc = rfd >= 0 ? "ok" : "errno \(errno)"
                    if rfd >= 0 { close(rfd) }
                    let wfd = open(target, O_WRONLY)
                    let wdesc = wfd >= 0 ? "ok" : "errno \(errno)"
                    if wfd >= 0 { close(wfd) }
                    lines.append("path=\(target) read=\(rdesc) write=\(wdesc)")
                }
                let probePath = "/private/var/mobile/.facet_sbx_probe"
                let pfd = open(probePath, O_WRONLY | O_CREAT | O_TRUNC, 0644)
                let pdesc = pfd >= 0 ? "ok" : "errno \(errno)"
                if pfd >= 0 { close(pfd); unlink(probePath) }
                lines.append("mobileWrite=\(pdesc)")

                lines.append("end=\(FacetKRWFileEnd())")
                lines.append("sandboxConsumed=\(consumed)")
                for line in lines { self.append(line) }
                self.finish(lines.joined(separator: "\n"), controller: controller)
                return
            }

            let prepare = FacetKRWFilePrepare()
            lines.append(String(format: "prepare=%d proc=0x%016llx task=0x%016llx",
                                prepare,
                                FacetKRWFileOurProc(),
                                FacetKRWFileOurTask()))
            if prepare != 0 {
                lines.append("error=" + FacetKRWFileLastError())
            } else {
                lines.append("fileEnd=\(FacetKRWFileEnd())")
            }
            for line in lines { self.append(line) }
            self.finish(lines.joined(separator: "\n"), controller: controller)
        }
    }

    private func beginProgressLog() {
        let url = FileManager.default.urls(for: .documentDirectory,
                                          in: .userDomainMask)[0]
            .appendingPathComponent("KRWFile-progress.log")
        progressURL = url
        FileManager.default.createFile(atPath: url.path, contents: nil)
        progressHandle = try? FileHandle(forWritingTo: url)
        _ = try? progressHandle?.seekToEnd()
    }

    /// Opens a root-owned system file read-only, flips FWRITE on its fileglob and
    /// writes the identical bytes back, so the file is unchanged on success.
    private func testDescriptorWritable(report: (String) -> Void) {
        let path = "/private/var/db/com.apple.xpc.launchd/disabled.plist"
        // fd+5 is dereferenced by the read carrier, so keep 8 live copies.
        var copies: [Int32] = []
        for _ in 0..<8 { let f = open(path, O_RDONLY); if f >= 0 { copies.append(f) } }
        var base: Int32 = -1
        if let lowest = copies.min() {
            if (lowest..<lowest + Int32(6)).allSatisfy({ copies.contains($0) }) { base = lowest }
        }
        report("fgOpen=\(copies) base=\(base)")
        guard base >= 0 else { copies.forEach { close($0) }; return }
        let fd = base
        var closeAll = true
        defer { if closeAll { copies.forEach { close($0) } } }
        var st = stat()
        fstat(fd, &st)
        report("fgOwner=\(st.st_uid) mode=\(String(st.st_mode & 0o777, radix: 8)) size=\(st.st_size)")
        guard st.st_uid == 0 else { report("fgSkip=not root owned"); return }
        guard let original = Self.readAll(fd: fd, size: Int(st.st_size)) else {
            report("fgSkip=read failed"); return
        }
        let rc = FacetKRWFileMakeDescriptorWritable(Int32(fd))
        report("fgMakeWritable=\(rc) error=\(FacetKRWFileLastError())")
        guard rc == 0 else { return }
        report("fgStep=writing \(original.count) bytes")
        lseek(fd, 0, SEEK_SET)
        var written = 0
        let ok = original.withUnsafeBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return true }
            while written < original.count {
                let n = write(fd, base + written, original.count - written)
                if n <= 0 { return false }
                written += n
            }
            return true
        }
        report("fgStep=write returned \(ok) errno \(errno) bytes \(written)")
        fsync(fd)
        report("fgWrite=\(ok ? "ok" : "errno \(errno)") bytes=\(written)")
        let checkFD = open(path, O_RDONLY)
        if checkFD >= 0 {
            let check = Self.readAll(fd: checkFD, size: Int(st.st_size))
            report("fgVerify=\(check == original ? "unchanged" : "DIFFERENT")")
            close(checkFD)
        }
        report("fgStep=restoring FREAD-only before close")
        let restoreRC = FacetKRWFileRestoreDescriptor(Int32(fd))
        report("fgRestore=\(restoreRC) error=\(FacetKRWFileLastError())")
        if restoreRC != 0 {
            // Closing with FWRITE still set would panic on v_writecount.
            report("fgStep=keeping descriptors open (restore failed)")
            closeAll = false
        }
    }

    private static func readAll(fd: Int32, size: Int) -> Data? {
        lseek(fd, 0, SEEK_SET)
        var buffer = [UInt8](repeating: 0, count: size)
        var offset = 0
        while offset < size {
            let n = buffer.withUnsafeMutableBytes { raw in read(fd, raw.baseAddress! + offset, size - offset) }
            if n <= 0 { return nil }
            offset += n
        }
        return Data(buffer)
    }

    private static let durablePath = NSTemporaryDirectory() + "KRWFile-c.log"
    private static var durableFD: Int32 = -1

    /// Written synchronously with fsync so the line survives a kernel panic.
    private func appendDurable(_ line: String) {
        if Self.durableFD < 0 {
            Self.durableFD = open(Self.durablePath, O_WRONLY | O_CREAT | O_APPEND, 0644)
        }
        guard Self.durableFD >= 0, let data = ("swift: " + line + "\n").data(using: .utf8) else { return }
        data.withUnsafeBytes { raw in _ = write(Self.durableFD, raw.baseAddress, raw.count) }
        fsync(Self.durableFD)
    }

    /// End-to-end: the production activation path (KRWAccessManager) and the
    /// real tool backend, writing a root-owned system file with identical bytes.
    /// Read-only: what do the accent .car files really contain right now?
    private func startReadCarTest() {
        KRWAccessManager.shared.$state
            .receive(on: RunLoop.main)
            .sink { [weak self] state in
                guard let self else { return }
                self.append("state=\(state)")
                if state == .sandboxEscaped, !self.managerWriteStarted {
                    self.managerWriteStarted = true
                    for appearance in [CarColorParser.Appearance.dark, .light] {
                        let path = appearance.systemPath
                        if let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
                           let entries = try? CarColorParser.parse(data) {
                            let line = entries.map { "\($0.name)=\($0.hexString)" }.joined(separator: " ")
                            self.append("\(appearance.rawValue): \(line)")
                        } else {
                            self.append("\(appearance.rawValue): unreadable")
                        }
                    }
                    self.finish("readcar done", controller: TerminusController.shared)
                } else if case .failed = state {
                    self.finish("activation failed", controller: TerminusController.shared)
                }
            }
            .store(in: &cancellables)
        KRWAccessManager.shared.activate()
    }

    /// Does a replaced system font stay in the page cache after the write?
    private func fontProbe() {
        let registry = ToolBackendRegistry.shared
        let target = "/System/Library/Fonts/Core/SFUI.ttf"
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = docs.appendingPathComponent("CustomFonts", isDirectory: true)
        let candidates = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        guard let fontURL = candidates.first(where: { ["ttf", "ttc", "otf"].contains($0.pathExtension.lowercased()) }) else {
            append("no local font imported in Documents"); self.finish("no font", controller: TerminusController.shared); return
        }
        guard let payload = try? Data(contentsOf: fontURL) else {
            self.finish("font unreadable", controller: TerminusController.shared); return
        }
        let magic = payload.prefix(4)
        append("writing \(fontURL.lastPathComponent) \(payload.count) bytes, magic=\(magic.map { String(format: "%02x", $0) }.joined())")
        let result = KRWSystemToolBackend.writeDirectly(payload, to: target)
        append("write=\(result.ok) \(result.message)")
        for dir in ["/private/var/mobile/Library/Caches", "/private/var/mobile/Library", "/private/var/db", "/private/var/Library/Caches", "/System/Library/Fonts", "/System/Library/Fonts/Core"] {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
            let hits = names.filter { $0.lowercased().contains("font") || $0.lowercased().contains("coretext") || $0.lowercased().contains("ctfont") }
            append("dir \(dir): \(hits)")
        }
        let f = FileManager.default
        for dir in ["/System/Cryptexes/OS/System/Library/Fonts", "/System/Cryptexes/OS/System/Library/Fonts/Core", "/System/Cryptexes/OS/System/Library/Fonts/CoreAddition"] {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
            append("cryptex \(dir): \(names.prefix(12))")
        }
        for dir in ["/System/Library/Fonts/CoreUI", "/System/Library/PrivateFrameworks/FontServices.framework/CorePrivate"] {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
            append("fonts \(dir): \(names.filter { $0.lowercased().contains("pingfang") })")
        }
        for p in ["/System/Library/Fonts/CoreUI/PingFang.ttc", "/System/Library/PrivateFrameworks/FontServices.framework/CorePrivate/PingFangUI.ttc", "/System/Library/PrivateFrameworks/FontServices.framework/CorePrivate/PingFang.ttc", "/System/Cryptexes/OS/System/Library/Fonts/Core/SFUI.ttf", "/System/Library/Fonts/Core/SFUI.ttf", "/private/var/mobile/Library/Caches/com.apple.FontRegistry", "/private/var/mobile/Library/Caches/com.apple.CoreText", "/private/var/db/com.apple.FontRegistry", "/System/Library/Fonts/FontRanges.plist", "/System/Library/Fonts/Core/SFUI.ttf"] {
            var st = stat()
            append("stat \(p): \(stat(p, &st) == 0 ? "size=\(st.st_size) uid=\(st.st_uid)" : "none")")
        }
        for delay in [0, 5, 20] {
            if delay > 0 { sleep(UInt32(delay)) }
            let handle = FileHandle(forReadingAtPath: target)
            let head = (try? handle?.read(upToCount: 16)) ?? Data() ?? Data()
            handle?.closeFile()
            append("t+\(delay)s head=\(head.map { String(format: "%02x", $0) }.joined()) matches=\(head.starts(with: magic))")
        }
        self.finish("fontprobe done", controller: TerminusController.shared)
    }

    private func startActivationProbe(_ body: @escaping (KRWFileSelfTest) -> Void) {
        KRWAccessManager.shared.$state
            .receive(on: RunLoop.main)
            .sink { [weak self] state in
                guard let self else { return }
                if state == .sandboxEscaped, !self.managerWriteStarted {
                    self.managerWriteStarted = true
                    self.queue.async { body(self) }
                } else if case .failed = state {
                    self.finish("activation failed", controller: TerminusController.shared)
                }
            }
            .store(in: &cancellables)
        KRWAccessManager.shared.activate()
    }

    /// Does an edit of launchd's disabled.plist land, and does it survive?
    private func otaProbe() {
        let registry = ToolBackendRegistry.shared
        let path = SystemOTATool.disabledPlistPath
        var lines: [String] = []
        let wfd = open(path, O_WRONLY)
        lines.append("openW=\(wfd >= 0 ? "ok" : "errno \(errno)")")
        if wfd >= 0 { close(wfd) }
        guard let original = registry.readFile(at: path),
              var plist = try? PropertyListSerialization.propertyList(from: original, options: [], format: nil) as? [String: Any],
              let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0) else {
            self.append("ota: read failed"); self.finish(lines.joined(separator: " | "), controller: TerminusController.shared); return
        }
        let key = "com.huami.facet.probe"
        plist[key] = true
        guard let modified = try? PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0) else { return }
        let r = registry.stageOrWrite(data: modified, targetPath: path, label: "probe")
        lines.append("write=\(r.ok) \(r.message)")
        for delay in [1, 3, 8, 20] {
            sleep(UInt32(delay))
            let now = registry.readFile(at: path) ?? Data()
            let parsed = (try? PropertyListSerialization.propertyList(from: now, options: [], format: nil)) as? [String: Any]
            lines.append("t+\(delay)s probe=\(parsed?[key] as? Bool ?? false) size=\(now.count)")
        }
        let restore = registry.stageOrWrite(data: original, targetPath: path, label: "restore")
        lines.append("restore=\(restore.ok)")
        self.finish(lines.joined(separator: " | "), controller: TerminusController.shared)
    }

    /// Can a sealed-volume file be extended through an unlocked descriptor,
    /// and shrunk back again? Uses a font nothing renders.
    private func startGrowTest() {
        KRWAccessManager.shared.$state
            .receive(on: RunLoop.main)
            .sink { [weak self] state in
                guard let self else { return }
                if state == .sandboxEscaped, !self.managerWriteStarted {
                    self.managerWriteStarted = true
                    self.growTest()
                } else if case .failed = state {
                    self.finish("activation failed", controller: TerminusController.shared)
                }
            }
            .store(in: &cancellables)
        KRWAccessManager.shared.activate()
    }

    private func growTest() {
        queue.async { [weak self] in
            guard let self else { return }
            let path = "/System/Library/Fonts/Core/SFUIMono.ttf"
            let (handle, err) = KRWUnlockedDescriptor.open(path, system: true)
            guard let handle else {
                self.finish("grow open failed: \(err ?? "")", controller: TerminusController.shared); return
            }
            var lines: [String] = []
            let fd = handle.fd
            var st = stat(); fstat(fd, &st)
            let size = Int(st.st_size)
            lines.append("size=\(size)")
            var byte: UInt8 = 0x42
            let w = pwrite(fd, &byte, 1, off_t(Int64(size + 1)))
            fstat(fd, &st)
            lines.append("pwrite@size+1=\(w) errno=\(w < 0 ? errno : 0) newSize=\(st.st_size)")
            let t = ftruncate(fd, off_t(Int64(size)))
            fstat(fd, &st)
            lines.append("ftruncateBack=\(t) errno=\(t != 0 ? errno : 0) newSize=\(st.st_size)")
            handle.closeAll()
            self.finish(lines.joined(separator: " | "), controller: TerminusController.shared)
        }
    }

    private func startManagerTest() {
        append("manager test: activating KRWAccessManager")
        let durable = NSTemporaryDirectory() + "KRWFile-c.log"
        unlink(durable)
        KRWAccessManager.shared.$state
            .receive(on: RunLoop.main)
            .sink { [weak self] state in
                guard let self else { return }
                self.append("state=\(state) msg=\(KRWAccessManager.shared.lastMessage)")
                if state == .sandboxEscaped, !self.managerWriteStarted {
                    self.managerWriteStarted = true
                    self.managerWriteTest()
                } else if case .failed = state {
                    self.finish("manager failed: \(KRWAccessManager.shared.lastMessage)", controller: TerminusController.shared)
                }
            }
            .store(in: &cancellables)
        KRWAccessManager.shared.activate()
    }

    private func managerWriteTest() {
        queue.async { [weak self] in
            guard let self else { return }
            let registry = ToolBackendRegistry.shared
            let path = "/private/var/db/com.apple.xpc.launchd/disabled.plist"
            guard let original = registry.readFile(at: path) else {
                self.finish("manager read failed (backend=\(registry.displayName))", controller: TerminusController.shared)
                return
            }
            var paddingOK = false
            let grown = KRWSystemToolBackend.padded(original, toSize: original.count + 48)
            paddingOK = (try? PropertyListSerialization.propertyList(from: grown, format: nil)) != nil
            let result = registry.stageOrWrite(data: original, targetPath: path, label: "manager-selftest")
            // Sealed root volume through the production backend as well.
            let fontPath = "/System/Library/Fonts/Core/SFUI.ttf"
            var sealed = "skipped"
            if let font = registry.readFile(at: fontPath) {
                let r = registry.stageOrWrite(data: font, targetPath: fontPath, label: "manager-sealed-selftest")
                sealed = "\(r.ok) \(r.message)"
            }
            self.finish("managerRead=\(original.count) paddingOK=\(paddingOK) managerWrite=\(result.ok) \(result.message) | sealed=\(sealed)", controller: TerminusController.shared)
        }
    }

    /// Sealed /System volume: unlock a system font, map it shared-writable,
    /// write the identical bytes back through the page cache, then restore.
    private func testSystemOverwrite(report: (String) -> Void) {
        let path = "/System/Library/Fonts/Core/SFUI.ttf"
        var copies: [Int32] = []
        for _ in 0..<8 { let f = open(path, O_RDONLY); if f >= 0 { copies.append(f) } }
        guard let lowest = copies.min(),
              (lowest..<lowest + Int32(6)).allSatisfy({ copies.contains($0) }) else {
            report("sysOpen=failed copies=\(copies) errno=\(errno)")
            copies.forEach { close($0) }
            return
        }
        var closeAll = true
        defer { if closeAll { copies.forEach { close($0) } } }
        let fd = lowest
        var st = stat()
        fstat(fd, &st)
        report("sysOpen=\(copies) size=\(st.st_size)")
        let unlockRC = FacetKRWFileUnlockSystemDescriptor(Int32(fd))
        report("sysUnlock=\(unlockRC) error=\(FacetKRWFileLastError())")
        guard unlockRC == 0 else { closeAll = false; return }
        guard let map = mmap(nil, Int(st.st_size), PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0),
              map != MAP_FAILED else {
            report("sysMmap=failed errno=\(errno)")
            let rc = FacetKRWFileRestoreSystemDescriptor(Int32(fd))
            report("sysRestore=\(rc)")
            closeAll = rc == 0
            return
        }
        let page = UnsafeRawPointer(map).assumingMemoryBound(to: UInt8.self)
        let before = Data(bytes: page, count: 4096)
        report("sysStep=memcpy identical first page")
        let copy = [UInt8](before)
        copy.withUnsafeBufferPointer { src in _ = memcpy(UnsafeMutableRawPointer(mutating: page), src.baseAddress!, copy.count) }
        let msyncRC = msync(map, Int(st.st_size), MS_SYNC)
        report("sysStep=msync returned \(msyncRC) errno=\(errno)")
        munmap(map, Int(st.st_size))
        let checkFD = open(path, O_RDONLY)
        var verify = "n/a"
        if checkFD >= 0 {
            var buffer = [UInt8](repeating: 0, count: 4096)
            _ = buffer.withUnsafeMutableBytes { raw in read(checkFD, raw.baseAddress!, 4096) }
            verify = Data(buffer) == before ? "unchanged" : "DIFFERENT"
            close(checkFD)
        }
        report("sysVerify=\(verify)")
        let restoreRC = FacetKRWFileRestoreSystemDescriptor(Int32(fd))
        report("sysRestore=\(restoreRC) error=\(FacetKRWFileLastError())")
        if restoreRC != 0 { closeAll = false }
    }

    private func append(_ line: String) {
        logLock.lock()
        defer { logLock.unlock() }
        appendDurable(line)
        output += line + "\n"
        guard let data = (line + "\n").data(using: .utf8) else { return }
        if #available(iOS 13.4, *) {
            try? progressHandle?.write(contentsOf: data)
            try? progressHandle?.synchronize()
        } else {
            progressHandle?.write(data)
        }
        FileHandle.standardError.write(data)
        try? FileHandle.standardError.synchronize()
        NSLog("KRWFileSelfTest: %@", line)
    }

    private func finish(_ status: String, controller: TerminusController) {
        guard !finished else { return }
        finished = true
        append("\n--- status ---\n" + status)
        append("--- terminus logs ---\n" + controller.lines.joined(separator: "\n"))
        logLock.lock()
        let data = Data(output.utf8)
        let finalURL = (progressURL?.deletingLastPathComponent()
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0])
            .appendingPathComponent("KRWFile-selftest.log")
        try? data.write(to: finalURL, options: .atomic)
        try? progressHandle?.close()
        progressHandle = nil
        logLock.unlock()
    }
}
