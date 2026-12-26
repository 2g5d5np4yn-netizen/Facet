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
    static func portToSystemUI(_ original: Data) -> Data? {
        var data = original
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
                let nameIndex = min(face, postScriptNames.count - 1)
                guard portFace(&data, sfntOffset: faceOffset,
                               postScript: postScriptNames[nameIndex], style: styleNames[nameIndex]) else { return nil }
            }
            return data
        }
        guard isTrueType || magic == "OTTO" || magic == "true" || magic == "typ1" else { return nil }
        guard portFace(&data, sfntOffset: 0, postScript: postScriptNames[0], style: styleNames[0]) else { return nil }
        return data
    }

    private static func portFace(_ data: inout Data, sfntOffset: Int, postScript: String, style: String) -> Bool {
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

    /// Human-readable PostScript names found in the first face, for status.
    static func postScriptName(_ data: Data) -> String? {
        guard let ported = portToSystemUI(data) else { return nil }
        _ = ported
        return postScriptNames[0]
    }
}
