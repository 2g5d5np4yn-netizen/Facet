// SPDX-License-Identifier: GPL-3.0-only
//
//  SystemFontTool.swift
//  System font & Emoji manager: local import, CoreText live preview, and remote
//  font repository catalog with pluggable staging/write backend.
//

import CoreText
import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum SystemFontTarget: String, CaseIterable, Identifiable {
    case regular
    case chinese
    case mono
    case italic
    case emoji

    var id: String { rawValue }

    var title: String {
        switch self {
        case .regular: return L("Regular")
        case .chinese: return L("Chinese")
        case .mono: return L("Mono")
        case .italic: return L("Italic")
        case .emoji: return L("Emoji")
        }
    }

    var systemPath: String {
        switch self {
        case .regular: return "/System/Library/Fonts/Core/SFUI.ttf"
        case .chinese:
            // PingFang is the Chinese system font, not SFUI. The CoreUI copy
            // is the one used by the system UI; CorePrivate is the newer
            // FontServices registry location on some iOS 27 builds.
            let paths = [
                "/System/Library/Fonts/CoreUI/PingFang.ttc",
                "/System/Library/PrivateFrameworks/FontServices.framework/CorePrivate/PingFangUI.ttc",
            ]
            return paths.first(where: { FileManager.default.fileExists(atPath: $0) }) ?? paths[0]
        case .mono: return "/System/Library/Fonts/Core/SFUIMono.ttf"
        case .italic: return "/System/Library/Fonts/Core/SFUIItalic.ttf"
        case .emoji: return "/System/Library/Fonts/CoreAddition/AppleColorEmoji-160px.ttc"
        }
    }

    var postScriptBase: String { self == .chinese ? ".PingFangSC" : ".SFUI" }
    var fontFamily: String { self == .chinese ? "PingFang SC" : "SF UI" }
}

struct ImportedLocalFont: Identifiable, Codable, Equatable {
    var id: String { path }
    let name: String
    let path: String
}

struct FontRepoFeed: Decodable, Identifiable {
    var id: String { name }
    let name: String
    let author: String
    let icon: String?
    let fonts: [FontRepoEntry]
    let emojis: [FontRepoEntry]

    enum CodingKeys: String, CodingKey {
        case name = "repo_name"
        case author = "repo_author"
        case icon = "repo_icon"
        case fonts
        case emojis
        case emoji
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        author = try c.decodeIfPresent(String.self, forKey: .author) ?? ""
        icon = try c.decodeIfPresent(String.self, forKey: .icon)
        fonts = try c.decodeIfPresent([FontRepoEntry].self, forKey: .fonts) ?? []
        emojis = try c.decodeIfPresent([FontRepoEntry].self, forKey: .emojis)
            ?? c.decodeIfPresent([FontRepoEntry].self, forKey: .emoji)
            ?? []
    }
}

struct FontRepoEntry: Decodable, Identifiable {
    var id: String { url }
    let name: String
    let url: String
    let format: String?
}

struct FontRepoState: Identifiable {
    let id: String
    let url: String
    var isLoading: Bool
    var error: String?
    var feed: FontRepoFeed?
}

@MainActor
final class SystemFontCatalogStore: ObservableObject {
    static let defaultRepoURL = "https://raw.githubusercontent.com/rooootdev/larafonts/main/fonts.json"
    private static let localFontsKey = "Facet.SystemFonts.local"
    private static let repoURLsKey = "Facet.SystemFonts.repos"

    @Published var localFonts: [ImportedLocalFont] = []
    @Published var repos: [FontRepoState] = []
    @Published var downloadingURLs: Set<String> = []

    private var repoURLs: [String] = []

    init() {
        localFonts = Self.loadLocalFonts()
        repoURLs = Self.loadRepoURLs()
    }

    func importLocalFont(from url: URL) throws {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = docs.appendingPathComponent("CustomFonts", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)

        let destination = folder.appendingPathComponent(url.lastPathComponent)
        if fm.fileExists(atPath: destination.path) {
            try fm.removeItem(at: destination)
        }
        try fm.copyItem(at: url, to: destination)

        // CoreText only picks the font up as the system font when its faces
        // carry the SF PostScript names, so rewrite the name table on import.
        var name = url.deletingPathExtension().lastPathComponent
        let reference = try? Data(contentsOf: URL(fileURLWithPath: SystemFontTarget.regular.systemPath))
        if let raw = try? Data(contentsOf: destination),
           let ported = SystemFontPorter.portToSystemUI(raw, matching: reference) {
            try ported.write(to: destination, options: .atomic)
            name += " ✓"
        }
        let item = ImportedLocalFont(name: name, path: destination.path)
        localFonts.removeAll { $0.path == item.path }
        localFonts.insert(item, at: 0)
        Self.saveLocalFonts(localFonts)
    }

    /// Fonts imported before the name-table rewrite ship with their own
    /// PostScript names; port them in place once (same file size).
    func portExistingFonts() {
        for font in localFonts where !font.name.hasSuffix("✓") {
            let reference = try? Data(contentsOf: URL(fileURLWithPath: SystemFontTarget.regular.systemPath))
            guard let raw = try? Data(contentsOf: URL(fileURLWithPath: font.path)),
                  let ported = SystemFontPorter.portToSystemUI(raw, matching: reference) else { continue }
            try? ported.write(to: URL(fileURLWithPath: font.path), options: .atomic)
            if let idx = localFonts.firstIndex(where: { $0.path == font.path }) {
                localFonts[idx] = ImportedLocalFont(name: font.name + " ✓", path: font.path)
            }
        }
        Self.saveLocalFonts(localFonts)
    }

    func removeLocalFont(_ font: ImportedLocalFont) {
        try? FileManager.default.removeItem(atPath: font.path)
        localFonts.removeAll { $0.id == font.id }
        Self.saveLocalFonts(localFonts)
    }

    func refreshRepos() async {
        let urls = repoURLs
        repos = urls.map { FontRepoState(id: $0, url: $0, isLoading: true, error: nil, feed: nil) }

        await withTaskGroup(of: (String, Result<FontRepoFeed, Error>).self) { group in
            for urlString in urls {
                group.addTask {
                    do {
                        guard let url = URL(string: urlString) else { throw URLError(.badURL) }
                        let (data, _) = try await URLSession.shared.data(from: url)
                        let feed = try JSONDecoder().decode(FontRepoFeed.self, from: data)
                        return (urlString, .success(feed))
                    } catch {
                        return (urlString, .failure(error))
                    }
                }
            }

            for await (urlString, result) in group {
                guard let idx = repos.firstIndex(where: { $0.url == urlString }) else { continue }
                repos[idx].isLoading = false
                switch result {
                case .success(let feed):
                    repos[idx].feed = feed
                    repos[idx].error = nil
                case .failure(let error):
                    repos[idx].feed = nil
                    repos[idx].error = error.localizedDescription
                }
            }
        }
    }

    func addRepo(_ urlString: String) async {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, URL(string: trimmed) != nil, !repoURLs.contains(trimmed) else { return }
        repoURLs.append(trimmed)
        Self.saveRepoURLs(repoURLs)
        await refreshRepos()
    }

    func removeRepo(_ urlString: String) {
        guard urlString != Self.defaultRepoURL else { return }
        repoURLs.removeAll { $0 == urlString }
        if repoURLs.isEmpty { repoURLs = [Self.defaultRepoURL] }
        Self.saveRepoURLs(repoURLs)
        Task { await refreshRepos() }
    }

    func localCacheURL(for entry: FontRepoEntry, repoName: String, isEmoji: Bool) -> URL? {
        guard let remoteURL = URL(string: entry.url) else { return nil }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let root = docs.appendingPathComponent(isEmoji ? "EmojiRepos" : "FontRepos", isDirectory: true)
            .appendingPathComponent(Self.sanitize(repoName), isDirectory: true)
        return root.appendingPathComponent(remoteURL.lastPathComponent)
    }

    func download(_ entry: FontRepoEntry, repoName: String, isEmoji: Bool) async throws -> URL {
        guard let remoteURL = URL(string: entry.url),
              let destURL = localCacheURL(for: entry, repoName: repoName, isEmoji: isEmoji) else {
            throw URLError(.badURL)
        }
        if FileManager.default.fileExists(atPath: destURL.path) {
            return destURL
        }
        downloadingURLs.insert(entry.url)
        defer { downloadingURLs.remove(entry.url) }

        let (tempURL, _) = try await URLSession.shared.download(from: remoteURL)
        let fm = FileManager.default
        try fm.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: destURL.path) {
            try fm.removeItem(at: destURL)
        }
        try fm.moveItem(at: tempURL, to: destURL)
        return destURL
    }

    static func previewFont(at path: String, size: CGFloat = 17) -> Font {
        let url = URL(fileURLWithPath: path)
        if let data = try? Data(contentsOf: url) as CFData,
           let provider = CGDataProvider(data: data),
           let cgFont = CGFont(provider) {
            let ctFont = CTFontCreateWithGraphicsFont(cgFont, size, nil, nil)
            return Font(ctFont as UIFont)
        }
        return .system(size: size)
    }

    private static func sanitize(_ name: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        return String(name.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
    }

    private static func loadLocalFonts() -> [ImportedLocalFont] {
        guard let data = UserDefaults.standard.data(forKey: localFontsKey),
              let items = try? JSONDecoder().decode([ImportedLocalFont].self, from: data) else {
            return []
        }
        let existing = items.filter { FileManager.default.fileExists(atPath: $0.path) }
        if existing.count != items.count { saveLocalFonts(existing) }
        return existing
    }

    private static func saveLocalFonts(_ items: [ImportedLocalFont]) {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: localFontsKey)
        }
    }

    private static func loadRepoURLs() -> [String] {
        if let data = UserDefaults.standard.data(forKey: repoURLsKey),
           let urls = try? JSONDecoder().decode([String].self, from: data),
           !urls.isEmpty {
            return urls
        }
        return [defaultRepoURL]
    }

    private static func saveRepoURLs(_ urls: [String]) {
        if let data = try? JSONEncoder().encode(urls) {
            UserDefaults.standard.set(data, forKey: repoURLsKey)
        }
    }
}

struct SystemFontTool: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var registry = ToolBackendRegistry.shared
    @ObservedObject private var krwAccess = KRWAccessManager.shared
    @StateObject private var catalog = SystemFontCatalogStore()

    @State private var target: SystemFontTarget = .regular
    @State private var showingImporter = false
    @State private var showingRepoSheet = false
    @State private var statusBanner: String?
    @State private var stagedURL: URL?
    @State private var isApplying = false
    @State private var targetSize: Int64 = 0

    private func refreshTargetSize() {
        var st = stat()
        targetSize = stat(target.systemPath, &st) == 0 ? Int64(st.st_size) : 0
    }

    private static let fontTypes: [UTType] = {
        var types: [UTType] = [.font]
        if let ttc = UTType(filenameExtension: "ttc") { types.append(ttc) }
        if let otf = UTType(filenameExtension: "otf") { types.append(otf) }
        return types
    }()

    var body: some View {
        List {
            if !krwAccess.isActive {
                Section {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text(L("Waiting for system file access; the real colors load automatically once active."))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Button(L("Retry activation")) { KRWAccessManager.shared.activate() }
                        .font(.footnote)
                }
            }

            Section {
                Picker(L("Target"), selection: $target) {
                    ForEach(SystemFontTarget.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                Text(target.systemPath)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                LabeledContent(L("Current size"), value: ByteCountFormatter.string(fromByteCount: targetSize, countStyle: .file))
            } header: {
                Text(L("① Choose the system font to replace"))
            } footer: {
                Text(L("The replacement must not be larger than the original: the sealed system volume is rewritten in place and cannot grow."))
            }

            Section {
                Button {
                    showingImporter = true
                } label: {
                    Label(L("Import Local Font (.ttf / .ttc / .otf)"), systemImage: "plus.circle")
                }

                ForEach(catalog.localFonts) { font in
                    localFontRow(font)
                    .swipeActions {
                        Button(role: .destructive) {
                            catalog.removeLocalFont(font)
                        } label: {
                            Label(L("Delete"), systemImage: "trash")
                        }
                    }
                }
            } header: {
                Text(L("② Import a font, ③ tap Replace"))
            } footer: {
                Text(L("Imported fonts are stored in the app's Documents folder. Tap Replace to write the selected one over the target system font; the change is live immediately and reverts on reboot."))
            }

            ForEach(catalog.repos) { repo in
                Section {
                    if repo.isLoading {
                        HStack {
                            Text(L("Loading font source…"))
                                .foregroundStyle(.secondary)
                            Spacer()
                            ProgressView()
                        }
                    } else if let error = repo.error {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L("Failed to load font source"))
                                .font(.subheadline)
                            Text(error)
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    } else if let feed = repo.feed {
                        let items = target == .emoji ? feed.emojis : feed.fonts
                        if items.isEmpty {
                            Text(L("No matching entries in this source"))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(items) { entry in
                                repoRow(entry: entry, repoName: feed.name, isEmoji: target == .emoji)
                            }
                        }
                    }
                } header: {
                    Text(repo.feed?.name ?? repo.url)
                        .textCase(nil)
                }
            }

            if isApplying || krwAccess.busy {
                HStack(spacing: 8) { ProgressView(); Text(L("Applying…")) }
            }
            if let statusBanner {
                Section(L("Status")) {
                    Text(statusBanner)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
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
        .navigationTitle(L("System Font Replacement"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showingRepoSheet = true
                } label: {
                    Image(systemName: "shippingbox")
                }
            }
        }
        .task {
            catalog.portExistingFonts()
            refreshTargetSize()
            if catalog.repos.isEmpty {
                await catalog.refreshRepos()
            }
        }
        .onChange(of: target) { _ in refreshTargetSize() }
        .onReceive(KRWAccessManager.shared.$state) { state in
            if case .sandboxEscaped = state { refreshTargetSize() }
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: Self.fontTypes,
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                do {
                    try catalog.importLocalFont(from: url)
                    statusBanner = String(format: L("Imported font: %@"), url.lastPathComponent)
                } catch {
                    statusBanner = L("Failed: ") + error.localizedDescription
                }
            case .failure(let error):
                statusBanner = L("Failed: ") + error.localizedDescription
            }
        }
        .sheet(isPresented: $showingRepoSheet) {
            FontRepoManagerSheet(catalog: catalog)
        }
    }

    @ViewBuilder
    private func repoRow(entry: FontRepoEntry, repoName: String, isEmoji: Bool) -> some View {
        let localURL = catalog.localCacheURL(for: entry, repoName: repoName, isEmoji: isEmoji)
        let isCached = localURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        let isDownloading = catalog.downloadingURLs.contains(entry.url)

        Button {
            if isCached, let localURL {
                applyFont(
                    url: localURL,
                    name: entry.name,
                    targetPath: isEmoji ? SystemFontTarget.emoji.systemPath : target.systemPath
                )
            } else {
                Task {
                    do {
                        let downloaded = try await catalog.download(entry, repoName: repoName, isEmoji: isEmoji)
                        statusBanner = String(format: L("Downloaded %@"), downloaded.lastPathComponent)
                    } catch {
                        statusBanner = L("Download failed: ") + error.localizedDescription
                    }
                }
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name)
                        .font(isCached && !isEmoji && localURL != nil
                            ? SystemFontCatalogStore.previewFont(at: localURL!.path, size: 17)
                            : .body)
                        .foregroundStyle(.primary)
                    Text(isCached ? L("Downloaded · Tap to apply") : L("Tap to download"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isDownloading {
                    ProgressView()
                } else if isCached {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Image(systemName: "icloud.and.arrow.down")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func localFontRow(_ font: ImportedLocalFont) -> some View {
        let fontSize = (try? FileManager.default.attributesOfItem(atPath: font.path)[.size] as? Int64) ?? 0
        let fits = targetSize <= 0 || fontSize <= targetSize
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(font.name)
                    .font(SystemFontCatalogStore.previewFont(at: font.path, size: 17))
                    .foregroundStyle(.primary)
                Text(L("AaBbCc 123456 字体预览"))
                    .font(SystemFontCatalogStore.previewFont(at: font.path, size: 13))
                    .foregroundStyle(.secondary)
                Text(ByteCountFormatter.string(fromByteCount: fontSize, countStyle: .file))
                    .font(.caption)
                    .foregroundStyle(fits ? Color.secondary : Color.red)
                if let raw = try? Data(contentsOf: URL(fileURLWithPath: font.path)),
                   let cov = SystemFontPorter.coverage(raw) {
                    Text(cov.cjkSampleMissing == 0 ? L("Latin + Chinese glyphs") : L("Latin only; Chinese falls back to the system font"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if !cov.latinComplete {
                        Text(L("Missing characters") + ": " + cov.latinMissing.joined())
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
            }
            Spacer()
            Button {
                applyFont(url: URL(fileURLWithPath: font.path), name: font.name, targetPath: target.systemPath)
            } label: {
                Label(L("Replace"), systemImage: "arrow.down.doc.fill")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(!krwAccess.isActive || isApplying || krwAccess.busy || !fits)
        }
    }

    private func applyFont(url: URL, name: String, targetPath: String) {
        isApplying = true
        statusBanner = nil
        var source = url
        if let raw = try? Data(contentsOf: url),
           let reference = try? Data(contentsOf: URL(fileURLWithPath: targetPath)),
           let ported = SystemFontPorter.portToSystemUI(raw, matching: reference,
                                                        postScriptBase: target.postScriptBase,
                                                        family: target.fontFamily) {
            let processed = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("facet-font-" + url.lastPathComponent)
            try? ported.write(to: processed, options: .atomic)
            source = processed
        }
        registry.stageOrWriteFileAsync(sourceURL: source, targetPath: targetPath, label: "font-\(name)") { result in
            isApplying = false
            var extra = ""
            if result.ok {
                // The file in the page cache is the new font now; the
                // long-running font daemons keep the old tables cached, so
                // ask them to restart (allowed only if they run as mobile).
                for daemon in ["fontd", "com.apple.fontd", "CoreTextServicesD"] {
                    let rc = SystemOTATool.runCommand("/usr/bin/killall", [daemon])
                    if rc == 0 { extra += " killed \(daemon)" }
                }
            }
            statusBanner = result.message + extra
        }
    }
}

private struct FontRepoManagerSheet: View {
    @ObservedObject var catalog: SystemFontCatalogStore
    @Environment(\.dismiss) private var dismiss
    @State private var showingAddAlert = false
    @State private var newURL = ""

    var body: some View {
        NavigationStack {
            List {
                Section(L("Font Repositories")) {
                    ForEach(catalog.repos) { repo in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(repo.feed?.name ?? repo.url)
                                    .font(.headline)
                                if let author = repo.feed?.author, !author.isEmpty {
                                    Text(author)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Text(repo.url)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if repo.isLoading {
                                ProgressView()
                            }
                        }
                        .swipeActions {
                            if repo.url != SystemFontCatalogStore.defaultRepoURL {
                                Button(role: .destructive) {
                                    catalog.removeRepo(repo.url)
                                } label: {
                                    Label(L("Delete"), systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(L("Font Repositories"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Done")) { dismiss() }
                }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button {
                        Task { await catalog.refreshRepos() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    Button {
                        newURL = ""
                        showingAddAlert = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .alert(L("Add Font Repository"), isPresented: $showingAddAlert) {
                TextField("https://…/fonts.json", text: $newURL)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                Button(L("Add")) {
                    Task { await catalog.addRepo(newURL) }
                }
                Button(L("Cancel"), role: .cancel) {}
            }
        }
    }
}
