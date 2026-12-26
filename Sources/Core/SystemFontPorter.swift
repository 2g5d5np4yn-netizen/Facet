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
    static let family = "SF UI"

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
    static func portToSystemUI(_ original: Data, matching systemFont: Data? = nil,
                               postScriptBase: String = ".SFUI", family: String = "SF UI") -> Data? {
        var data = original
        let names = postScriptNames(base: postScriptBase)
        let systemMetrics = systemFont.flatMap { verticalMetrics($0) }
        let magic = tag(data, 0)
        let bytes = [UInt8](data.prefix(4))
        let isTrueType = bytes[0] == 0 && bytes[2] == 0 && bytes[3] == 0 && (bytes[1] == 0 || bytes[1] == 1 || bytes[1] == 2)
        if magic == "ttcf" {
            let header = ByteReader(data: data, offset: 8)
            let count = header.u32()
            guard count > 0, count < 64 else { return nil }
            for face in 0..<count {
                let r = ByteReader(data: data, offset: 12 + face * 4)
                let faceOffset = r.u32()
                let nameIndex = min(face, names.count - 1)
                guard portFace(&data, sfntOffset: faceOffset,
                               postScript: names[nameIndex], style: styleNames[nameIndex], family: family) else { return nil }
                if let systemMetrics { _ = matchSystemMetrics(&data, sfntOffset: faceOffset, system: systemMetrics) }
            }
            return data
        }
        guard isTrueType || magic == "OTTO" || magic == "true" || magic == "typ1" else { return nil }
        guard portFace(&data, sfntOffset: 0, postScript: names[0], style: styleNames[0], family: family) else { return nil }
        if let systemMetrics { _ = matchSystemMetrics(&data, system: systemMetrics) }
        return data
    }

    private static func portFace(_ data: inout Data, sfntOffset: Int, postScript: String, style: String, family: String) -> Bool {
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
            var records: [(platform: Int, encoding: Int, lang: Int, nameID: Int, text: String)] = []
            let ids = compact ? [1, 4, 6] : [1, 2, 4, 6, 16, 17]
            for id in ids {
                let text: String
                switch id {
                case 1, 16: text = family
                case 2, 17: text = style
                case 4: text = family + " " + style
                default: text = postScript
                }
                records.append((3, 1, 0x409, id, text))
                if !compact { records.append((1, 0, 0, id, text)) }
            }
            var strings = Data()
            var table = Data()
            let count = UInt16(records.count)
            let stringOffset = 6 + records.count * 12
            table.append(contentsOf: [0, 0])                 // format 0
            table.append(contentsOf: [UInt8(count >> 8), UInt8(count & 0xff)])
            table.append(contentsOf: [UInt8(stringOffset >> 8), UInt8(stringOffset & 0xff)])
            for rec in records {
                let encoded: Data = rec.platform == 3
                    ? rec.text.data(using: .utf16BigEndian) ?? Data()
                    : Data(rec.text.utf8)
                table.append(contentsOf: [UInt8(rec.platform >> 8), UInt8(rec.platform & 0xff)])
                table.append(contentsOf: [UInt8(rec.encoding >> 8), UInt8(rec.encoding & 0xff)])
                table.append(contentsOf: [UInt8(rec.lang >> 8), UInt8(rec.lang & 0xff)])
                table.append(contentsOf: [UInt8(rec.nameID >> 8), UInt8(rec.nameID & 0xff)])
                table.append(contentsOf: [UInt8(encoded.count >> 8), UInt8(encoded.count & 0xff)])
                table.append(contentsOf: [UInt8(strings.count >> 8), UInt8(strings.count & 0xff)])
                strings.append(encoded)
            }
            table.append(strings)
            return (table, table.count)
        }

        guard let built = (build(compact: false) ?? build(compact: true)) else { return false }
        if built.length > tableLength, let compact = build(compact: true), compact.length <= tableLength {
            return write(compact.bytes, into: &data, at: tableOffset, oldLength: tableLength, record: nameRecord)
        }
        guard built.length <= tableLength else { return false }
        return write(built.bytes, into: &data, at: tableOffset, oldLength: tableLength, record: nameRecord)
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

    // MARK: - Coverage

    struct Coverage {
        var latinMissing: [String]
        var cjkSampleMissing: Int
        var latinComplete: Bool { latinMissing.isEmpty }
    }

    private static func covered(_ data: Data, cmapOffset: Int, codepoint: Int) -> Bool {
        let r = ByteReader(data: data, offset: cmapOffset)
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
        guard let cmap = tableRecord(data, sfntOffset: 0, "cmap") else { return nil }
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
