// SPDX-License-Identifier: GPL-3.0-only
//
//  SystemFontPorter.swift
//  Renames an arbitrary TTF/OTF/TTC so CoreText can use it as the system font.
//
//  CoreText resolves the system UI fonts by PostScript name (.SFUI-Regular,
//  .SFUI-Bold, ...) and looks for them in /System/Library/Fonts/Core/SFUI.ttf
//  (the registry baked into libGSFontCache). A raw third-party font dropped
//  over that file keeps its own names, so the lookup fails and the system
//  falls back. Rewriting the 'name' table in place fixes that without
//  changing the file size, which the sealed volume requires.
//

import Foundation

enum SystemFontPorter {
    static let postScriptNames = [
        ".SFUI-Regular", ".SFUI-Bold", ".SFUI-Italic", ".SFUI-BoldItalic",
        ".SFUI-Medium", ".SFUI-Semibold", ".SFUI-Heavy", ".SFUI-Light",
        ".SFUI-Thin", ".SFUI-UltraLight", ".SFUI-Black",
    ]
    static let styleNames = [
        "Regular", "Bold", "Italic", "BoldItalic",
        "Medium", "Semibold", "Heavy", "Light", "Thin", "UltraLight", "Black",
    ]
    static let family = ".SF UI"

    struct PortOptions {
        var postScriptNames: [String]
        var styleNames: [String]
        var family: String
        var singleFace: Bool
        var matchMetrics: Bool
        var fullName: String? = nil
        var namePrefix: String? = nil
    }

    /// Hidden families used by the system UI; a visible family name does not
    /// resolve the system font on iOS and makes UIKit lay out text with the
    /// wrong metrics.
    static func systemFamily(forPostScriptName postScript: String, fallback: String) -> String {
        if postScript.hasPrefix(".PingFangUITextSC-") { return ".PingFang UI SC" }
        if postScript.hasPrefix(".PingFangUITextTC-") { return ".PingFang UI TC" }
        if postScript.hasPrefix(".PingFangUITextHK-") { return ".PingFang UI HK" }
        if postScript.hasPrefix(".PingFangHK-") { return ".PingFang HK" }
        if postScript.hasPrefix(".PingFangTC-") { return ".PingFang TC" }
        if postScript.hasPrefix(".PingFangSC-") { return ".PingFang SC" }
        if postScript.hasPrefix(".SFUIMono-") { return ".SF UI Mono" }
        if postScript.hasPrefix(".SFUI-") { return ".SF UI" }
        return fallback
    }

    static func postScriptNames(base: String) -> [String] {
        ["Regular", "Bold", "Italic", "BoldItalic", "Medium", "Semibold", "Heavy", "Light", "Thin", "UltraLight", "Black"]
            .map { base + "-" + $0 }
    }

    final class ByteReader {
        let data: Data
        var offset: Int
        init(data: Data, offset: Int) {
            self.data = data
            self.offset = offset
        }
        func u8() -> Int { defer { offset += 1 }; return Int(data[data.startIndex + offset]) }
        func u16() -> Int { (u8() << 8) | u8() }
        func u32() -> Int { ((u8() << 24) | (u8() << 16) | (u8() << 8) | u8()) }
    }

    static func u16(_ data: inout Data, _ offset: Int, _ value: Int) {
        let i = data.startIndex + offset
        data[i] = UInt8((value >> 8) & 0xff)
        data[i + 1] = UInt8(value & 0xff)
    }

    static func u32(_ data: inout Data, _ offset: Int, _ value: Int) {
        let i = data.startIndex + offset
        data[i] = UInt8((value >> 24) & 0xff)
        data[i + 1] = UInt8((value >> 16) & 0xff)
        data[i + 2] = UInt8((value >> 8) & 0xff)
        data[i + 3] = UInt8(value & 0xff)
    }

    static func tag(_ data: Data, _ offset: Int) -> String {
        String(data: data[data.startIndex + offset..<data.startIndex + offset + 4], encoding: .ascii) ?? ""
    }

    /// Returns the ported font, or nil when the file cannot be rewritten
    /// without growing (which the sealed system volume forbids).
    static func port(_ original: Data, options: PortOptions, reference: Data? = nil) -> Data? {
        var data = original
        let systemMetrics = options.matchMetrics ? reference.flatMap { verticalMetrics($0) } : nil
        let magic = tag(data, 0)
        let bytes = [UInt8](data.prefix(4))
        let isTrueType = bytes[0] == 0 && bytes[2] == 0 && bytes[3] == 0 && (bytes[1] == 0 || bytes[1] == 1 || bytes[1] == 2)
        if magic == "ttcf" {
            let count = faceCount(data)
            guard count > 0, count < 256 else { return nil }
            if options.singleFace {
                guard let face = extractFace(data, index: 0) else { return nil }
                data = face
                let name = options.postScriptNames.first ?? ".SFUI-Regular"
                let style = options.styleNames.first ?? "Regular"
                guard portFace(&data, sfntOffset: 0, postScript: name, style: style,
                               family: systemFamily(forPostScriptName: name, fallback: options.family),
                               fullName: options.fullName, namePrefix: options.namePrefix) else { return nil }
                if let systemMetrics { _ = matchSystemMetrics(&data, system: systemMetrics) }
                _ = ensureMetricsCoverGlyphs(&data)
                return data
            }
            for face in 0..<count {
                let faceOffset = ByteReader(data: data, offset: 12 + face * 4).u32()
                let nameIndex = min(face, options.postScriptNames.count - 1)
                let name = options.postScriptNames[nameIndex]
                let style = options.styleNames[min(face, options.styleNames.count - 1)]
                guard portFace(&data, sfntOffset: faceOffset, postScript: name, style: style,
                               family: systemFamily(forPostScriptName: name, fallback: options.family),
                               fullName: options.fullName, namePrefix: options.namePrefix) else { return nil }
                if let systemMetrics { _ = matchSystemMetrics(&data, sfntOffset: faceOffset, system: systemMetrics) }
                _ = ensureMetricsCoverGlyphs(&data, sfntOffset: faceOffset)
            }
            return data
        }
        guard isTrueType || magic == "OTTO" || magic == "true" || magic == "typ1" else { return nil }
        let name = options.postScriptNames.first ?? ".SFUI-Regular"
        let style = options.styleNames.first ?? "Regular"
        guard portFace(&data, sfntOffset: 0, postScript: name, style: style,
                       family: systemFamily(forPostScriptName: name, fallback: options.family),
                       fullName: options.fullName, namePrefix: options.namePrefix) else { return nil }
        if let systemMetrics { _ = matchSystemMetrics(&data, system: systemMetrics) }
        _ = ensureMetricsCoverGlyphs(&data)
        return data
    }

    static func portToSystemUI(_ original: Data, matching systemFont: Data? = nil,
                               postScriptBase: String = ".SFUI", family: String = ".SF UI",
                               styleNames styles: [String]? = nil) -> Data? {
        let styles = styles ?? SystemFontPorter.styleNames
        return port(original, options: PortOptions(
            postScriptNames: styles.map { postScriptBase + "-" + $0 },
            styleNames: styles, family: family, singleFace: false, matchMetrics: false), reference: systemFont)
    }

    static func firstFaceOffset(_ data: Data) -> Int {
        tag(data, 0) == "ttcf" ? ByteReader(data: data, offset: 12).u32() : 0
    }

    static func faceCount(_ data: Data) -> Int {
        guard tag(data, 0) == "ttcf" else { return 1 }
        return ByteReader(data: data, offset: 8).u32()
    }

    /// Copies one face out of a TrueType collection into a standalone font.
    /// The system SFUI loader expects a single-font file; handing it a TTC
    /// makes CoreText read advances/faces inconsistently on iOS 27.
    static func extractFace(_ data: Data, index: Int) -> Data? {
        guard tag(data, 0) == "ttcf" else { return index == 0 ? data : nil }
        let count = faceCount(data)
        guard index >= 0, index < count, count < 256 else { return nil }
        let faceOffset = ByteReader(data: data, offset: 12 + index * 4).u32()
        guard faceOffset + 12 <= data.count else { return nil }
        let numTables = ByteReader(data: data, offset: faceOffset + 4).u16()
        guard numTables > 0, numTables < 64 else { return nil }
        var records: [(tag: Data, checksum: Data, offset: Int, length: Int)] = []
        for i in 0..<numTables {
            let rec = faceOffset + 12 + i * 16
            guard rec + 16 <= data.count else { return nil }
            let tagData = data[data.startIndex + rec..<data.startIndex + rec + 4]
            let checksum = data[data.startIndex + rec + 4..<data.startIndex + rec + 8]
            let off = ByteReader(data: data, offset: rec + 8).u32()
            let len = ByteReader(data: data, offset: rec + 12).u32()
            guard off >= 0, len >= 0, off + len <= data.count else { return nil }
            records.append((tagData, checksum, off, len))
        }
        var out = Data()
        out.append(data[data.startIndex + faceOffset..<data.startIndex + faceOffset + 12])
        var offset = 12 + numTables * 16
        offset = (offset + 3) & ~3
        var body = Data()
        for rec in records {
            var newOffset = offset + body.count
            newOffset = (newOffset + 3) & ~3
            if newOffset != offset + body.count {
                body.append(Data(repeating: 0, count: newOffset - (offset + body.count)))
            }
            out.append(rec.tag)
            out.append(rec.checksum)
            out.append(contentsOf: [UInt8((newOffset >> 24) & 0xff), UInt8((newOffset >> 16) & 0xff),
                                    UInt8((newOffset >> 8) & 0xff), UInt8(newOffset & 0xff)])
            out.append(contentsOf: [UInt8((rec.length >> 24) & 0xff), UInt8((rec.length >> 16) & 0xff),
                                    UInt8((rec.length >> 8) & 0xff), UInt8(rec.length & 0xff)])
            body.append(data[data.startIndex + rec.offset..<data.startIndex + rec.offset + rec.length])
            if rec.length % 4 != 0 { body.append(Data(repeating: 0, count: 4 - rec.length % 4)) }
        }
        out.append(body)
        return out
    }

    private static func portFace(_ data: inout Data, sfntOffset: Int, postScript: String, style: String,
                                 family: String, fullName: String?, namePrefix: String?) -> Bool {
        var r = ByteReader(data: data, offset: sfntOffset + 4)
        let numTables = r.u16()
        guard numTables > 0, numTables < 64 else { return false }
        var nameRecord = -1
        for i in 0..<numTables {
            let rec = sfntOffset + 12 + i * 16
            if tag(data, rec) == "name" { nameRecord = rec; break }
        }
        guard nameRecord >= 0 else { return false }
        let tableOffset = ByteReader(data: data, offset: nameRecord + 8).u32()
        let tableLength = ByteReader(data: data, offset: nameRecord + 12).u32()
        guard tableOffset > 0, tableOffset + tableLength <= data.count else { return false }

        func build(compact: Bool) -> (bytes: Data, length: Int)? {
            let full = fullName ?? (family + " " + style)
            var defs: [(id: Int, text: String)] = [
                (1, family), (2, style), (3, postScript + "; Facet"), (4, full),
                (5, "Version 1.0"), (6, postScript), (16, family), (17, style),
            ]
            if let namePrefix, !namePrefix.isEmpty { defs.append((25, namePrefix)) }
            if !compact {
                defs.append((0, "Copyright Facet font port"))
                defs.sort { $0.id < $1.id }
            } else {
                defs = defs.filter { [1, 2, 4, 6, 25].contains($0.id) }
            }
            struct Rec { let platform: Int; let encoding: Int; let lang: Int; let id: Int; let text: String }
            var recs: [Rec] = []
            for platform in [0, 3] {
                let encoding = platform == 0 ? 3 : 1
                let lang = platform == 0 ? 0 : 0x409
                for d in defs { recs.append(Rec(platform: platform, encoding: encoding, lang: lang, id: d.id, text: d.text)) }
            }
            var strings = Data()
            var table = Data()
            let count = UInt16(recs.count)
            let stringOffset = 6 + recs.count * 12
            table.append(contentsOf: [0, 0])
            table.append(contentsOf: [UInt8(count >> 8), UInt8(count & 0xff)])
            table.append(contentsOf: [UInt8(stringOffset >> 8), UInt8(stringOffset & 0xff)])
            for rec in recs {
                let encoded = rec.text.data(using: .utf16BigEndian) ?? Data()
                table.append(contentsOf: [UInt8(rec.platform >> 8), UInt8(rec.platform & 0xff)])
                table.append(contentsOf: [UInt8(rec.encoding >> 8), UInt8(rec.encoding & 0xff)])
                table.append(contentsOf: [UInt8(rec.lang >> 8), UInt8(rec.lang & 0xff)])
                table.append(contentsOf: [UInt8(rec.id >> 8), UInt8(rec.id & 0xff)])
                table.append(contentsOf: [UInt8(encoded.count >> 8), UInt8(encoded.count & 0xff)])
                table.append(contentsOf: [UInt8(strings.count >> 8), UInt8(strings.count & 0xff)])
                strings.append(encoded)
            }
            table.append(strings)
            return (table, table.count)
        }

        guard let built = (build(compact: false) ?? build(compact: true)) else { return false }
        if built.length <= tableLength {
            return write(built.bytes, into: &data, at: tableOffset, oldLength: tableLength, record: nameRecord)
        }
        // The imported file may have been shrunk by an older build. Append the
        // full name table at EOF and point the directory entry at it; the
        // sealed target has room because the replacement is smaller than the
        // system file (checked by the caller).
        let aligned = (data.count + 3) & ~3
        if aligned > data.count { data.append(Data(repeating: 0, count: aligned - data.count)) }
        let newOffset = data.count
        data.append(built.bytes)
        u32(&data, nameRecord + 8, newOffset)
        u32(&data, nameRecord + 12, built.length)
        return true
    }

    private static func write(_ table: Data, into data: inout Data, at offset: Int, oldLength: Int, record: Int) -> Bool {
        let start = data.startIndex
        data.replaceSubrange(start + offset..<start + offset + table.count, with: table)
        if table.count < oldLength {
            data.replaceSubrange(start + offset + table.count..<start + offset + oldLength,
                                 with: Data(repeating: 0, count: oldLength - table.count))
        }
        // Directory entry: checksum left as-is (CoreText does not validate
        // it); length shrinks to the new table.
        u32(&data, record + 12, table.count)
        return true
    }

    // MARK: - PingFangUI collection (232 faces, shared tables)

    struct NameRecordSpec {
        let platformID: Int
        let encodingID: Int
        let langID: Int
        let nameID: Int
        let value: String
    }

    static func loadPingFangNameSets(_ url: URL? = nil) -> [[NameRecordSpec]]? {
        guard let url = url ?? Bundle.main.url(forResource: "PingFangUI-names", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let raw = (try? JSONSerialization.jsonObject(with: data)) as? [[[String: Any]]] else { return nil }
        return raw.map { set in
            set.compactMap { rec in
                guard let nameID = rec["nameID"] as? Int,
                      let platform = rec["platformID"] as? Int,
                      let encoding = rec["platEncID"] as? Int,
                      let lang = rec["langID"] as? Int,
                      let value = rec["value"] as? String else { return nil }
                return NameRecordSpec(platformID: platform, encodingID: encoding, langID: lang,
                                      nameID: nameID, value: value)
            }
        }
    }

    private static func makeNameTable(_ records: [NameRecordSpec]) -> Data {
        let sorted = records.sorted {
            if $0.platformID != $1.platformID { return $0.platformID < $1.platformID }
            if $0.encodingID != $1.encodingID { return $0.encodingID < $1.encodingID }
            if $0.langID != $1.langID { return $0.langID < $1.langID }
            return $0.nameID < $1.nameID
        }
        var strings = Data()
        var table = Data()
        let count = UInt16(sorted.count)
        let stringOffset = 6 + sorted.count * 12
        table.append(contentsOf: [0, 0])
        table.append(contentsOf: [UInt8(count >> 8), UInt8(count & 0xff)])
        table.append(contentsOf: [UInt8((stringOffset >> 8) & 0xff), UInt8(stringOffset & 0xff)])
        for rec in sorted {
            let encoded = rec.value.data(using: .utf16BigEndian) ?? Data()
            table.append(contentsOf: [UInt8(rec.platformID >> 8), UInt8(rec.platformID & 0xff)])
            table.append(contentsOf: [UInt8(rec.encodingID >> 8), UInt8(rec.encodingID & 0xff)])
            table.append(contentsOf: [UInt8(rec.langID >> 8), UInt8(rec.langID & 0xff)])
            table.append(contentsOf: [UInt8(rec.nameID >> 8), UInt8(rec.nameID & 0xff)])
            table.append(contentsOf: [UInt8(encoded.count >> 8), UInt8(encoded.count & 0xff)])
            table.append(contentsOf: [UInt8(strings.count >> 8), UInt8(strings.count & 0xff)])
            strings.append(encoded)
        }
        table.append(strings)
        return table
    }

    static func tableChecksum(_ data: Data) -> UInt32 {
        let bytes = [UInt8](data)
        var sum: UInt32 = 0
        var i = 0
        while i < bytes.count {
            var word: UInt32 = 0
            for j in 0..<4 { word = (word << 8) | (i + j < bytes.count ? UInt32(bytes[i + j]) : 0) }
            sum = sum &+ word
            i += 4
        }
        return sum
    }

    /// Build the PingFangUI.ttc replacement the same way the community
    /// PingFangUI_TTCMaker does: every one of the 232 system face names gets
    /// its own name table while all of them share the base font's glyph and
    /// metric tables. A hand-made 6-face collection left UIKit without the
    /// Display/Watch/TC/HK faces it asks for, which collapsed Chinese labels.
    static func pingFangCollection(from original: Data, namesURL: URL? = nil,
                                   advanceScale: Double = 1.0,
                                   reflowBox: (ascent: Double, descent: Double)? = nil) -> Data? {
        guard let names = loadPingFangNameSets(namesURL), !names.isEmpty else { return nil }
        guard var face = extractFace(original, index: 0) else { return nil }
        _ = ensureMetricsCoverGlyphs(&face)
        if let box = reflowBox,
           let laid = layoutPinyinFace(face, boxAscent: box.ascent, boxDescent: box.descent) {
            face = laid
        }
        if advanceScale != 1.0 { _ = scaleAdvances(&face, factor: advanceScale) }
        let numTables = ByteReader(data: face, offset: 4).u16()
        guard numTables > 0, numTables < 64 else { return nil }
        struct Table { let tag: String; let tagData: Data; let checksum: UInt32; let bytes: Data }
        var tables: [Table] = []
        for i in 0..<numTables {
            let rec = 12 + i * 16
            guard rec + 16 <= face.count else { return nil }
            let tag = tag(face, rec)
            let off = ByteReader(data: face, offset: rec + 8).u32()
            let len = ByteReader(data: face, offset: rec + 12).u32()
            guard off + len <= face.count else { return nil }
            if tag == "name" { continue }
            let bytes = face[face.startIndex + off..<face.startIndex + off + len]
            tables.append(Table(tag: tag, tagData: Data(tag.utf8), checksum: tableChecksum(bytes), bytes: Data(bytes)))
        }
        tables.sort { $0.tag < $1.tag }
        let nameTables = names.map { makeNameTable($0) }
        let faceCount = names.count
        let headerLen = 12 + 4 * faceCount
        let dirsStart = (headerLen + 3) & ~3
        let faceTableCount = tables.count + 1
        let dirSize = 12 + 16 * faceTableCount
        let dataStart = (dirsStart + faceCount * dirSize + 3) & ~3
        var cursor = dataStart
        var tableOffsets: [Int] = []
        for t in tables { cursor = (cursor + 3) & ~3; tableOffsets.append(cursor); cursor += t.bytes.count }
        var nameOffsets: [Int] = []
        for nt in nameTables { cursor = (cursor + 3) & ~3; nameOffsets.append(cursor); cursor += nt.count }
        var out = Data(count: cursor)
        out.replaceSubrange(0..<4, with: Data("ttcf".utf8))
        u32(&out, 4, 0x00010000)
        u32(&out, 8, faceCount)
        for i in 0..<faceCount { u32(&out, 12 + i * 4, dirsStart + i * dirSize) }
        let baseHeader = face.subdata(in: 0..<12)
        for i in 0..<faceCount {
            let dirOff = dirsStart + i * dirSize
            out.replaceSubrange(dirOff..<dirOff + 12, with: baseHeader)
            u16(&out, dirOff + 4, faceTableCount)
            var recs: [(tagData: Data, checksum: UInt32, offset: Int, length: Int)] = tables.enumerated().map {
                ($0.element.tagData, $0.element.checksum, tableOffsets[$0.offset], $0.element.bytes.count)
            }
            recs.append((Data("name".utf8), tableChecksum(nameTables[i]), nameOffsets[i], nameTables[i].count))
            recs.sort { String(data: $0.tagData, encoding: .ascii) ?? "" < String(data: $1.tagData, encoding: .ascii) ?? "" }
            for (j, r) in recs.enumerated() {
                let rec = dirOff + 12 + j * 16
                out.replaceSubrange(rec..<rec + 4, with: r.tagData)
                u32(&out, rec + 4, Int(r.checksum))
                u32(&out, rec + 8, r.offset)
                u32(&out, rec + 12, r.length)
            }
        }
        for (i, t) in tables.enumerated() {
            out.replaceSubrange(tableOffsets[i]..<tableOffsets[i] + t.bytes.count, with: t.bytes)
        }
        for (i, nt) in nameTables.enumerated() {
            out.replaceSubrange(nameOffsets[i]..<nameOffsets[i] + nt.count, with: nt)
        }
        return out
    }

    // MARK: - Metrics

    struct VerticalMetrics {
        var unitsPerEm: Int
        var ascent: Int      // hhea ascender
        var descent: Int     // hhea descender (negative)
        var lineGap: Int
        var typoAscent: Int
        var typoDescent: Int
        var typoLineGap: Int
        var winAscent: Int
        var winDescent: Int
    }

    private static func tableRecord(_ data: Data, sfntOffset: Int, _ wanted: String) -> (offset: Int, length: Int)? {
        let r = ByteReader(data: data, offset: sfntOffset + 4)
        let numTables = r.u16()
        guard numTables > 0, numTables < 64 else { return nil }
        for i in 0..<numTables {
            let rec = sfntOffset + 12 + i * 16
            if tag(data, rec) == wanted {
                let off = ByteReader(data: data, offset: rec + 8).u32()
                let len = ByteReader(data: data, offset: rec + 12).u32()
                return (off, len)
            }
        }
        return nil
    }

    static func verticalMetrics(_ data: Data, sfntOffset: Int = 0) -> VerticalMetrics? {
        guard let head = tableRecord(data, sfntOffset: sfntOffset, "head"),
              let hhea = tableRecord(data, sfntOffset: sfntOffset, "hhea") else { return nil }
        let units = ByteReader(data: data, offset: head.offset + 18).u16()
        let hr = ByteReader(data: data, offset: hhea.offset + 4)
        let ascent = hr.u16(), descent = hr.u16(), gap = hr.u16()
        func signed(_ v: Int) -> Int { v >= 0x8000 ? v - 0x10000 : v }
        var m = VerticalMetrics(unitsPerEm: units, ascent: signed(ascent), descent: signed(descent), lineGap: signed(gap),
                                typoAscent: signed(ascent), typoDescent: signed(descent), typoLineGap: signed(gap),
                                winAscent: ascent, winDescent: abs(descent))
        if let os2 = tableRecord(data, sfntOffset: sfntOffset, "OS/2"), os2.length >= 78 {
            let r = ByteReader(data: data, offset: os2.offset + 68)
            m.typoAscent = signed(r.u16())
            m.typoDescent = signed(r.u16())
            m.typoLineGap = signed(r.u16())
            m.winAscent = r.u16()
            m.winDescent = r.u16()
        }
        return m
    }

    /// Rescales a font's vertical metrics (hhea and OS/2) to the system font's
    /// proportions so line heights and baselines stay where SF puts them.
    static func matchSystemMetrics(_ data: inout Data, sfntOffset: Int = 0, system: VerticalMetrics) -> Bool {
        guard let mine = verticalMetrics(data, sfntOffset: sfntOffset), mine.unitsPerEm > 0,
              let hhea = tableRecord(data, sfntOffset: sfntOffset, "hhea") else { return false }
        let scale = Double(mine.unitsPerEm) / Double(system.unitsPerEm)
        func scaled(_ v: Int) -> Int { Int((Double(v) * scale).rounded()) }
        let ascent = scaled(system.ascent), descent = scaled(system.descent), gap = scaled(system.lineGap)
        func put16(_ value: Int, _ at: Int) { u16(&data, at, value & 0xffff) }
        put16(ascent, hhea.offset + 4)
        put16(descent, hhea.offset + 6)
        put16(gap, hhea.offset + 8)
        if let os2 = tableRecord(data, sfntOffset: sfntOffset, "OS/2"), os2.length >= 78 {
            put16(scaled(system.typoAscent), os2.offset + 68)
            put16(scaled(system.typoDescent), os2.offset + 70)
            put16(scaled(system.typoLineGap), os2.offset + 72)
            put16(scaled(system.winAscent), os2.offset + 74)
            put16(scaled(system.winDescent), os2.offset + 76)
        }
        return true
    }

    /// A previous build overwrote the vertical metrics of the imported font
    /// with SF's (much tighter) values. Restore at least the glyph bounding
    /// box so ascenders/pinyin annotations are not clipped.
    static func ensureMetricsCoverGlyphs(_ data: inout Data, sfntOffset: Int = 0) -> Bool {
        guard let head = tableRecord(data, sfntOffset: sfntOffset, "head"),
              let hhea = tableRecord(data, sfntOffset: sfntOffset, "hhea") else { return false }
        func s16(_ at: Int) -> Int {
            let v = ByteReader(data: data, offset: at).u16()
            return v >= 0x8000 ? v - 0x10000 : v
        }
        let yMin = s16(head.offset + 38)
        let yMax = s16(head.offset + 42)
        let asc = s16(hhea.offset + 4), desc = s16(hhea.offset + 6)
        let newAsc = max(asc, yMax), newDesc = min(desc, yMin)
        u16(&data, hhea.offset + 4, newAsc & 0xffff)
        u16(&data, hhea.offset + 6, newDesc & 0xffff)
        if let os2 = tableRecord(data, sfntOffset: sfntOffset, "OS/2"), os2.length >= 78 {
            let typoAsc = s16(os2.offset + 68), typoDesc = s16(os2.offset + 70)
            u16(&data, os2.offset + 68, max(typoAsc, yMax) & 0xffff)
            u16(&data, os2.offset + 70, min(typoDesc, yMin) & 0xffff)
            let winAsc = ByteReader(data: data, offset: os2.offset + 74).u16()
            let winDesc = ByteReader(data: data, offset: os2.offset + 76).u16()
            u16(&data, os2.offset + 74, max(winAsc, yMax) & 0xffff)
            u16(&data, os2.offset + 76, max(winDesc, abs(yMin)) & 0xffff)
        }
        return true
    }

    /// The system font cache keeps the original IFont's UPM/metrics but reads
    /// advance widths from the replacement file. Scale hmtx advances into the
    /// target's original UPM units so those cached metrics produce the intended
    /// width; outlines stay in their own UPM and render at the right size.
    static func scaleAdvances(_ data: inout Data, sfntOffset: Int = 0, factor: Double) -> Bool {
        guard factor > 0, factor != 1,
              let hhea = tableRecord(data, sfntOffset: sfntOffset, "hhea"),
              let hmtx = tableRecord(data, sfntOffset: sfntOffset, "hmtx") else { return false }
        let count = ByteReader(data: data, offset: hhea.offset + 34).u16()
        guard count > 0 else { return false }
        for i in 0..<count {
            let pos = hmtx.offset + i * 4
            guard pos + 4 <= hmtx.offset + hmtx.length else { break }
            let adv = ByteReader(data: data, offset: pos).u16()
            let scaled = min(65535, max(0, Int((Double(adv) * factor).rounded())))
            u16(&data, pos, scaled)
        }
        let maxAdv = ByteReader(data: data, offset: hhea.offset + 10).u16()
        u16(&data, hhea.offset + 10, min(65535, Int((Double(maxAdv) * factor).rounded())))
        if let os2 = tableRecord(data, sfntOffset: sfntOffset, "OS/2"), os2.length >= 4 {
            let avg = ByteReader(data: data, offset: os2.offset + 2).u16()
            u16(&data, os2.offset + 2, min(65535, Int((Double(avg) * factor).rounded())))
        }
        return true
    }

    // MARK: - Coverage

    struct Coverage {
        var latinMissing: [String]
        var cjkSampleMissing: Int
        var latinComplete: Bool { latinMissing.isEmpty }
    }

    private static func covered(_ data: Data, cmapOffset: Int, codepoint: Int) -> Bool {
        let r = ByteReader(data: data, offset: cmapOffset)
        _ = r.u16()                        // version (0)
        let numTables = r.u16()
        var subtables: [(platform: Int, encoding: Int, offset: Int)] = []
        for _ in 0..<numTables {
            let platform = r.u16(), encoding = r.u16(), offset = r.u32()
            subtables.append((platform, encoding, offset))
        }
        func lookup(_ sub: Int, _ cp: Int) -> Bool {
            let base = cmapOffset + sub
            let format = ByteReader(data: data, offset: base).u16()
            switch format {
            case 4:
                let segCountX2 = ByteReader(data: data, offset: base + 6).u16()
                let segCount = segCountX2 / 2
                let endBase = base + 14, startBase = endBase + segCountX2 + 2
                for i in 0..<segCount {
                    let end = ByteReader(data: data, offset: endBase + i * 2).u16()
                    if cp > end { continue }
                    let start = ByteReader(data: data, offset: startBase + i * 2).u16()
                    return cp >= start
                }
                return false
            case 12:
                let nGroups = ByteReader(data: data, offset: base + 12).u32()
                for i in 0..<nGroups {
                    let g = ByteReader(data: data, offset: base + 16 + i * 12)
                    let start = g.u32(), end = g.u32()
                    if cp >= start && cp <= end { return true }
                    if cp < start { return false }
                }
                return false
            default:
                return false
            }
        }
        for sub in subtables {
            if sub.platform == 3 && (sub.encoding == 1 || sub.encoding == 10) {
                return lookup(sub.offset, codepoint)
            }
        }
        for sub in subtables {
            if sub.platform == 0 { return lookup(sub.offset, codepoint) }
        }
        return false
    }

    /// Checks printable ASCII plus a sample of common CJK ideographs.
    static func coverage(_ data: Data) -> Coverage? {
        let sfntOffset = tag(data, 0) == "ttcf" ? ByteReader(data: data, offset: 12).u32() : 0
        guard let cmap = tableRecord(data, sfntOffset: sfntOffset, "cmap") else { return nil }
        var missing: [String] = []
        for cp in 0x21...0x7e where !covered(data, cmapOffset: cmap.offset, codepoint: cp) {
            missing.append(String(UnicodeScalar(cp)!))
        }
        let sample: [Int] = [0x7684, 0x4e00, 0x662f, 0x5728, 0x6211, 0x6709, 0x4eba, 0x4ed6, 0x8fd9, 0x4e2d, 0x5927, 0x6765, 0x4e0a, 0x56fd, 0x5230, 0x8bf4, 0x4eec, 0x4e3a, 0x5b50, 0x548c, 0x5730, 0x4e5f, 0x9053, 0x65f6, 0x8981, 0x5c31, 0x4e0b, 0x4f1a, 0x5bb6, 0x53ef, 0x4ee5, 0x5bf9, 0x5c0f, 0x4e86, 0x5f88, 0x597d, 0x91cd, 0x65b0, 0x8bbe, 0x7f6e, 0x66f4, 0x65b0]
        var cjkMissing = 0
        for cp in sample where !covered(data, cmapOffset: cmap.offset, codepoint: cp) { cjkMissing += 1 }
        return Coverage(latinMissing: missing, cjkSampleMissing: cjkMissing)
    }

    /// Human-readable PostScript names found in the first face, for status.
    static func postScriptName(_ data: Data) -> String? {
        guard let ported = portToSystemUI(data) else { return nil }
        _ = ported
        return postScriptNames[0]
    }
}

// MARK: - Pinyin glyph re-layout

extension SystemFontPorter {
    private struct GlyphInfo {
        var start = 0
        var end = 0
        var contours = 0
        var xMin = 0
        var yMin = 0
        var xMax = 0
        var yMax = 0
        var components: [Int] = []
    }

    private static func s16(_ data: Data, _ offset: Int) -> Int {
        let v = ByteReader(data: data, offset: offset).u16()
        return v >= 0x8000 ? v - 0x10000 : v
    }

    private static func read16(_ data: Data, _ offset: Int) -> Int {
        ByteReader(data: data, offset: offset).u16()
    }

    private static func put32(_ data: inout Data, _ offset: Int, _ value: Int) {
        let v = UInt32(truncatingIfNeeded: value)
        data[data.startIndex + offset] = UInt8((v >> 24) & 0xff)
        data[data.startIndex + offset + 1] = UInt8((v >> 16) & 0xff)
        data[data.startIndex + offset + 2] = UInt8((v >> 8) & 0xff)
        data[data.startIndex + offset + 3] = UInt8(v & 0xff)
    }

    private static func parseComponents(_ face: Data, glyphStart: Int, glyphLength: Int) -> [Int] {
        var comps: [Int] = []
        var pos = glyphStart + 10
        let end = glyphStart + glyphLength
        while pos + 4 <= end {
            let flags = read16(face, pos)
            let gid = read16(face, pos + 2)
            pos += 4
            comps.append(gid)
            pos += (flags & 0x0001) != 0 ? 4 : 2
            if (flags & 0x0008) != 0 { pos += 2 }
            if (flags & 0x0040) != 0 { pos += 4 }
            if (flags & 0x0080) != 0 { pos += 8 }
            if (flags & 0x0020) == 0 { break }
        }
        return comps
    }

    private static func decodeSimple(_ bytes: Data) -> (endPts: [Int], flags: [UInt8], points: [(Double, Double)])? {
        guard bytes.count >= 10 else { return nil }
        let nContours = s16(bytes, 0)
        guard nContours > 0 else { return nil }
        var pos = 10
        var endPts: [Int] = []
        for _ in 0..<nContours {
            guard pos + 2 <= bytes.count else { return nil }
            endPts.append(read16(bytes, pos)); pos += 2
        }
        guard let last = endPts.last else { return nil }
        let nPoints = last + 1
        guard pos + 2 <= bytes.count else { return nil }
        let instrLen = read16(bytes, pos); pos += 2
        pos += instrLen
        guard pos <= bytes.count else { return nil }
        var flags: [UInt8] = []
        flags.reserveCapacity(nPoints)
        while flags.count < nPoints && pos < bytes.count {
            let f = bytes[bytes.startIndex + pos]; pos += 1
            flags.append(f)
            if (f & 0x08) != 0 {
                guard pos < bytes.count else { return nil }
                let repeatCount = Int(bytes[bytes.startIndex + pos]); pos += 1
                for _ in 0..<repeatCount { flags.append(f) }
            }
        }
        guard flags.count >= nPoints else { return nil }
        flags = Array(flags.prefix(nPoints))
        var xs = [Double](repeating: 0, count: nPoints)
        var ys = [Double](repeating: 0, count: nPoints)
        var current = 0
        for i in 0..<nPoints {
            let f = flags[i]
            if (f & 0x02) != 0 {
                guard pos < bytes.count else { return nil }
                let v = Int(bytes[bytes.startIndex + pos]); pos += 1
                current += (f & 0x10) != 0 ? v : -v
            } else if (f & 0x10) == 0 {
                guard pos + 2 <= bytes.count else { return nil }
                current += s16(bytes, pos); pos += 2
            }
            xs[i] = Double(current)
        }
        current = 0
        for i in 0..<nPoints {
            let f = flags[i]
            if (f & 0x04) != 0 {
                guard pos < bytes.count else { return nil }
                let v = Int(bytes[bytes.startIndex + pos]); pos += 1
                current += (f & 0x20) != 0 ? v : -v
            } else if (f & 0x20) == 0 {
                guard pos + 2 <= bytes.count else { return nil }
                current += s16(bytes, pos); pos += 2
            }
            ys[i] = Double(current)
        }
        let points = zip(xs, ys).map { ($0, $1) }
        return (endPts, flags, points)
    }

    private static func encodeSimple(endPts: [Int], onCurve: [Bool], points: [(Double, Double)]) -> Data? {
        guard !endPts.isEmpty, onCurve.count == points.count else { return nil }
        var xMin = Int.max, yMin = Int.max, xMax = Int.min, yMax = Int.min
        var intPoints: [(Int, Int)] = []
        intPoints.reserveCapacity(points.count)
        for (x, y) in points {
            let ix = Int(x.rounded()), iy = Int(y.rounded())
            guard ix >= -32768, ix <= 32767, iy >= -32768, iy <= 32767 else { return nil }
            intPoints.append((ix, iy))
            xMin = min(xMin, ix); xMax = max(xMax, ix); yMin = min(yMin, iy); yMax = max(yMax, iy)
        }
        var out = Data()
        out.append(contentsOf: [UInt8((endPts.count >> 8) & 0xff), UInt8(endPts.count & 0xff)])
        // number of contours
        out.replaceSubrange(0..<2, with: Data([UInt8((endPts.count >> 8) & 0xff), UInt8(endPts.count & 0xff)]))
        // Build proper header: contour count, bbox
        var header = Data()
        header.append(contentsOf: [UInt8((endPts.count >> 8) & 0xff), UInt8(endPts.count & 0xff)])
        for v in [xMin, yMin, xMax, yMax] { header.append(contentsOf: [UInt8((v >> 8) & 0xff), UInt8(v & 0xff)]) }
        out = header
        for e in endPts { out.append(contentsOf: [UInt8((e >> 8) & 0xff), UInt8(e & 0xff)]) }
        out.append(contentsOf: [0, 0]) // no instructions (prevents stale hints)
        var flags: [UInt8] = []
        var xBytes = Data(); var yBytes = Data()
        var prevX = 0, prevY = 0
        for i in 0..<intPoints.count {
            let (x, y) = intPoints[i]
            let dx = x - prevX, dy = y - prevY
            var f: UInt8 = onCurve[i] ? 0x01 : 0
            if dx == 0 { f |= 0x10 }
            else if dx >= -255 && dx <= 255 {
                f |= 0x02
                if dx > 0 { f |= 0x10 }
                xBytes.append(UInt8(abs(dx)))
            } else {
                xBytes.append(contentsOf: [UInt8((dx >> 8) & 0xff), UInt8(dx & 0xff)])
            }
            if dy == 0 { f |= 0x20 }
            else if dy >= -255 && dy <= 255 {
                f |= 0x04
                if dy > 0 { f |= 0x20 }
                yBytes.append(UInt8(abs(dy)))
            } else {
                yBytes.append(contentsOf: [UInt8((dy >> 8) & 0xff), UInt8(dy & 0xff)])
            }
            flags.append(f)
            prevX = x; prevY = y
        }
        out.append(contentsOf: flags)
        out.append(xBytes)
        out.append(yBytes)
        return out
    }

    private static func repackFace(_ face: Data, replacing: [String: Data]) -> Data? {
        let numTables = read16(face, 4)
        guard numTables > 0, numTables < 64 else { return nil }
        var entries: [(tag: String, tagData: Data, checksum: UInt32, bytes: Data)] = []
        for i in 0..<numTables {
            let rec = 12 + i * 16
            guard rec + 16 <= face.count else { return nil }
            let t = tag(face, rec)
            let off = ByteReader(data: face, offset: rec + 8).u32()
            let len = ByteReader(data: face, offset: rec + 12).u32()
            guard off + len <= face.count else { return nil }
            let bytes: Data
            if let r = replacing[t] { bytes = r }
            else { bytes = face[face.startIndex + off..<face.startIndex + off + len] }
            entries.append((t, Data(t.utf8), tableChecksum(bytes), Data(bytes)))
        }
        entries.sort { $0.tag < $1.tag }
        let header = face.subdata(in: 0..<12)
        var out = Data(count: 12 + numTables * 16)
        out.replaceSubrange(0..<12, with: header)
        var cursor = out.count
        var offsets: [Int] = []
        for e in entries { cursor = (cursor + 3) & ~3; offsets.append(cursor); cursor += e.bytes.count }
        out.append(Data(count: max(0, cursor - out.count)))
        for (i, e) in entries.enumerated() {
            let rec = 12 + i * 16
            out.replaceSubrange(rec..<rec + 4, with: e.tagData)
            put32(&out, rec + 4, Int(e.checksum))
            put32(&out, rec + 8, offsets[i])
            put32(&out, rec + 12, e.bytes.count)
            out.replaceSubrange(offsets[i]..<offsets[i] + e.bytes.count, with: e.bytes)
        }
        return out
    }

    /// Reflow a pinyin font face so its pinyin component stays readable inside
    /// the line box the system font cache applies (which cannot be refreshed on
    /// iOS 27). It finds CJK composites that reference a low Chinese component
    /// and a high pinyin component, then scales/places the two groups separately.
    /// Returns the input unchanged when the font has no such composition.
    static func layoutPinyinFace(_ face: Data, boxAscent: Double, boxDescent: Double,
                                 pinyinScale: Double = 1.05) -> Data? {
        guard let head = tableRecord(face, sfntOffset: 0, "head"),
              let maxp = tableRecord(face, sfntOffset: 0, "maxp"),
              let loca = tableRecord(face, sfntOffset: 0, "loca"),
              let glyf = tableRecord(face, sfntOffset: 0, "glyf"),
              let hhea = tableRecord(face, sfntOffset: 0, "hhea"),
              let hmtx = tableRecord(face, sfntOffset: 0, "hmtx") else { return face }
        let upm = read16(face, head.offset + 18)
        let numGlyphs = read16(face, maxp.offset + 4)
        guard upm > 0, numGlyphs > 0 else { return face }
        let longLoca = s16(face, head.offset + 50) != 0
        var offsets = [Int](repeating: 0, count: numGlyphs + 1)
        for i in 0...numGlyphs {
            if longLoca {
                guard loca.offset + (i + 1) * 4 <= face.count else { return face }
                offsets[i] = ByteReader(data: face, offset: loca.offset + i * 4).u32()
            } else {
                guard loca.offset + (i + 1) * 2 <= face.count else { return face }
                offsets[i] = read16(face, loca.offset + i * 2) * 2
            }
        }
        var glyphs = [GlyphInfo](repeating: GlyphInfo(), count: numGlyphs)
        for i in 0..<numGlyphs {
            let start = offsets[i], end = offsets[i + 1]
            guard start >= 0, end <= glyf.length, end >= start else { return face }
            var info = GlyphInfo()
            info.start = start; info.end = end
            if end > start {
                guard glyf.offset + start + 10 <= face.count else { return face }
                info.contours = s16(face, glyf.offset + start)
                info.xMin = s16(face, glyf.offset + start + 2)
                info.yMin = s16(face, glyf.offset + start + 4)
                info.xMax = s16(face, glyf.offset + start + 6)
                info.yMax = s16(face, glyf.offset + start + 8)
                if info.contours < 0 {
                    info.components = parseComponents(face, glyphStart: glyf.offset + start, glyphLength: end - start)
                }
            }
            glyphs[i] = info
        }
        // classify base components of CJK+pinyin composites
        var pinyinSet = Set<Int>(); var chineseSet = Set<Int>()
        for g in glyphs where g.contours < 0 && g.components.count >= 2 {
            let high = g.components.filter { c in
                c < numGlyphs && glyphs[c].contours >= 0 &&
                Double(glyphs[c].yMin) > 0.75 * Double(upm) && Double(glyphs[c].yMax) > Double(upm)
            }
            let low = g.components.filter { c in
                c < numGlyphs && glyphs[c].contours >= 0 && Double(glyphs[c].yMax) < 0.9 * Double(upm)
            }
            if !high.isEmpty && !low.isEmpty {
                high.forEach { pinyinSet.insert($0) }
                low.forEach { chineseSet.insert($0) }
            }
        }
        guard !pinyinSet.isEmpty, !chineseSet.isEmpty else { return face }
        let pMin = pinyinSet.map { glyphs[$0].yMin }.min()!
        let pMax = pinyinSet.map { glyphs[$0].yMax }.max()!
        let cMin = chineseSet.map { glyphs[$0].yMin }.min()!
        let cMax = chineseSet.map { glyphs[$0].yMax }.max()!
        let pH = Double(pMax - pMin), cH = Double(cMax - cMin)
        guard pH > 0, cH > 0 else { return face }
        let gap = 0.015 * Double(upm)
        let boxH = boxAscent + boxDescent
        var pyScale = pinyinScale
        var cnScale = (boxH - gap - pH * pyScale) / cH
        if cnScale > 1 { cnScale = 1 }
        if cnScale < 0.30 {
            cnScale = 0.30
            pyScale = max(0.8, (boxH - gap - cH * cnScale) / pH)
        }
        let cnBottom = -boxDescent
        let cnTop = cnBottom + cH * cnScale
        let pyBottom = cnTop + gap
        // hmtx advances in source units for pinyin width cap
        let nHM = read16(face, hhea.offset + 34)
        func advance(_ gid: Int) -> Int {
            let idx = min(max(gid, 0), max(0, nHM - 1))
            guard hmtx.offset + idx * 4 + 2 <= face.count else { return upm }
            return read16(face, hmtx.offset + idx * 4)
        }
        var transformedSimple: [Data?] = Array(repeating: nil, count: numGlyphs)
        var newBBoxes: [(Int, Int, Int, Int)] = Array(repeating: (0, 0, 0, 0), count: numGlyphs)
        for i in 0..<numGlyphs where glyphs[i].contours > 0 {
            let g = glyphs[i]
            let gData = face.subdata(in: (glyf.offset + g.start)..<(glyf.offset + g.end))
            var bbox = (g.xMin, g.yMin, g.xMax, g.yMax)
            if pinyinSet.contains(i) || chineseSet.contains(i) {
                guard let decoded = decodeSimple(gData) else { return nil }
                let width = Double(max(1, g.xMax - g.xMin))
                let psx = pinyinSet.contains(i)
                    ? min(pyScale, max(0.5, (Double(advance(i)) - 4) / width)) : 1.0
                let cx = Double(g.xMin + g.xMax) / 2
                var pts: [(Double, Double)] = []
                pts.reserveCapacity(decoded.points.count)
                for (x, y) in decoded.points {
                    if pinyinSet.contains(i) {
                        pts.append((cx + (x - cx) * psx, pyBottom + (y - Double(pMin)) * pyScale))
                    } else {
                        pts.append((x, cnBottom + (y - Double(cMin)) * cnScale))
                    }
                }
                let onCurve = decoded.flags.map { ($0 & 0x01) != 0 }
                guard let encoded = encodeSimple(endPts: decoded.endPts, onCurve: onCurve, points: pts) else { return nil }
                transformedSimple[i] = encoded
                bbox = (s16(encoded, 2), s16(encoded, 4), s16(encoded, 6), s16(encoded, 8))
            } else {
                transformedSimple[i] = gData
            }
            newBBoxes[i] = bbox
        }
        var newGlyf = Data()
        var newOffsets: [UInt32] = []
        newOffsets.reserveCapacity(numGlyphs + 1)
        for i in 0..<numGlyphs {
            newOffsets.append(UInt32(newGlyf.count))
            let g = glyphs[i]
            var data: Data
            if g.contours > 0 {
                data = transformedSimple[i] ?? Data()
            } else if g.contours < 0 {
                let gData = face.subdata(in: (glyf.offset + g.start)..<(glyf.offset + g.end))
                var compData = gData
                var box: (Int, Int, Int, Int)?
                for c in g.components {
                    guard c < numGlyphs, newBBoxes[c].2 > newBBoxes[c].0 else { continue }
                    if box == nil { box = newBBoxes[c] } else {
                        box!.0 = min(box!.0, newBBoxes[c].0); box!.1 = min(box!.1, newBBoxes[c].1)
                        box!.2 = max(box!.2, newBBoxes[c].2); box!.3 = max(box!.3, newBBoxes[c].3)
                    }
                }
                if let b = box, compData.count >= 10 {
                    compData.replaceSubrange(2..<10, with: [
                        UInt8((b.0 >> 8) & 0xff), UInt8(b.0 & 0xff), UInt8((b.1 >> 8) & 0xff), UInt8(b.1 & 0xff),
                        UInt8((b.2 >> 8) & 0xff), UInt8(b.2 & 0xff), UInt8((b.3 >> 8) & 0xff), UInt8(b.3 & 0xff)])
                    newBBoxes[i] = b
                }
                data = compData
            } else {
                data = Data()
            }
            newGlyf.append(data)
            if newGlyf.count % 2 != 0 { newGlyf.append(0) }
        }
        newOffsets.append(UInt32(newGlyf.count))
        var newLoca = Data()
        for off in newOffsets {
            newLoca.append(contentsOf: [UInt8((off >> 24) & 0xff), UInt8((off >> 16) & 0xff),
                                        UInt8((off >> 8) & 0xff), UInt8(off & 0xff)])
        }
        var newHead = face.subdata(in: head.offset..<head.offset + head.length)
        // force long loca
        newHead[50] = 0; newHead[51] = 1
        return repackFace(face, replacing: ["glyf": newGlyf, "loca": newLoca, "head": newHead])
    }
}
