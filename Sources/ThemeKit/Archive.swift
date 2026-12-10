// Finding Kaleidoscope schemes in the files they were shared as:
// StuffIt 1.5-4 ("SIT!") and StuffIt 5 archives, BinHex 4.0 (.hqx),
// MacBinary, AppleSingle/AppleDouble, or a bare resource fork, nested in
// any order (a .sit.hqx is BinHex around StuffIt).

public enum ArchiveError: Error, CustomStringConvertible {
    case notAScheme
    case damaged
    case encrypted
    case unknownMethod(Int)

    public var description: String {
        switch self {
        case .notAScheme: return "No Kaleidoscope scheme was found in that file."
        case .damaged: return "The file is damaged or incomplete."
        case .encrypted: return "The scheme is in a password-protected archive."
        case .unknownMethod(let m): return "The archive uses StuffIt compression method \(m), which Y2KFM can't unpack."
        }
    }
}

/// A scheme found in a file: its name and its resource fork.
public struct SchemeFile {
    public let name: String
    public let fork: [UInt8]
}

public enum SchemeArchive {
    /// Every scheme in the file (an archive can hold several).
    public static func schemes(in bytes: [UInt8], fileName: String = "") throws -> [SchemeFile] {
        var found: [SchemeFile] = []
        var firstError: Error?
        try unwrap(bytes, name: fileName, depth: 0, into: &found, error: &firstError)
        if found.isEmpty { throw firstError ?? ArchiveError.notAScheme }
        return found
    }

    private static func unwrap(_ b: [UInt8], name: String, depth: Int,
                               into found: inout [SchemeFile], error: inout Error?) throws {
        guard depth < 6 else { return }
        if b.count >= 22, b.fourCC(0) == "SIT!", b.fourCC(10) == "rLau" {
            scanSIT1(b, into: &found, error: &error)
            return
        }
        if b.count >= 100, b.fourCC(0) == "Stuf", b.fourCC(4) == "fIt ", b.fourCC(8) == "(c)1" {
            scanSIT5(b, into: &found, error: &error)
            return
        }
        let magic = b.u32(0)
        if b.count >= 26, magic == 0x0005_1600 || magic == 0x0005_1607 {
            try appleSingle(b, name: name, depth: depth, into: &found, error: &error)
            return
        }
        if let mb = macBinary(b) {
            if ResourceFork.looksLikeFork(mb.rsrc) {
                found.append(SchemeFile(name: mb.name, fork: mb.rsrc))
            } else if !mb.data.isEmpty {
                try unwrap(mb.data, name: mb.name, depth: depth + 1, into: &found, error: &error)
            }
            return
        }
        if let hqx = BinHex.decode(b) {
            if ResourceFork.looksLikeFork(hqx.rsrc) {
                found.append(SchemeFile(name: hqx.name, fork: hqx.rsrc))
            } else if !hqx.data.isEmpty {
                try unwrap(hqx.data, name: hqx.name, depth: depth + 1, into: &found, error: &error)
            }
            return
        }
        if ResourceFork.looksLikeFork(b) {
            found.append(SchemeFile(name: name, fork: b))
        }
    }

    private static func unpack(_ packed: [UInt8], method: Int, length: Int) throws -> [UInt8] {
        switch method {
        case 0:
            guard packed.count >= length else { throw ArchiveError.damaged }
            return Array(packed.prefix(length))
        case 13: return try unpackMethod13(packed, outputLength: length)
        case 15: return try unpackArsenic(packed, outputLength: length)
        default: throw ArchiveError.unknownMethod(method)
        }
    }

    private static func add(_ packed: [UInt8], method: Int, length: Int, name: String,
                            into found: inout [SchemeFile], error: inout Error?) {
        do {
            let fork = try unpack(packed, method: method, length: length)
            guard ResourceFork.looksLikeFork(fork) else { throw ArchiveError.damaged }
            found.append(SchemeFile(name: name, fork: fork))
        } catch let e {
            if error == nil { error = (e is ArchiveError) ? e : ArchiveError.damaged }
        }
    }

    // StuffIt 1.5-4: a 22-byte header, then 112-byte entry headers
    private static func scanSIT1(_ b: [UInt8], into found: inout [SchemeFile], error: inout Error?) {
        var p = 22
        while p + 112 <= b.count {
            let rMethod = b.u8(p), dMethod = b.u8(p + 1)
            if rMethod & 0xF0 == 0x20 || dMethod & 0xF0 == 0x20 {   // folder start / end
                p += 112
                continue
            }
            let rPacked = b.u32(p + 92), dPacked = b.u32(p + 96)
            let rStart = p + 112
            guard rStart + rPacked <= b.count else { break }
            if b.fourCC(p + 66) == "Colr" {
                let name = macRoman(b.slice(p + 3, min(b.u8(p + 2), 63)))
                if rMethod & 0x10 != 0 {
                    if error == nil { error = ArchiveError.encrypted }
                } else if b.u32(p + 84) > 0 {
                    add(b.slice(rStart, rPacked), method: rMethod & 0x0F, length: b.u32(p + 84),
                        name: name, into: &found, error: &error)
                }
            }
            p = rStart + rPacked + dPacked
        }
    }

    // StuffIt 5: entries start with 0xA5A5A5A5
    private static func scanSIT5(_ b: [UInt8], into found: inout [SchemeFile], error: inout Error?) {
        var p = 0
        while p + 64 <= b.count {
            guard b.u32(p) == 0xA5A5_A5A5 else { p += 1; continue }
            let flags = b.u8(p + 9)
            if flags & 0x60 != 0 {                  // folder or encrypted
                if flags & 0x20 != 0, error == nil { error = ArchiveError.encrypted }
                p += 4
                continue
            }
            var q = p + b.u16(p + 6)                // past the header
            guard q + 64 <= b.count, b.u16(q) & 1 != 0 else { p += 4; continue }
            let type = b.fourCC(q + 4)
            q += b.u8(p + 4) == 1 ? 14 + 22 : 14 + 18
            let rLength = b.u32(q), rPacked = b.u32(q + 4)
            let method = b.u8(q + 12)
            let start = q + 14 + b.u8(q + 13)
            let end = start + rPacked
            guard end <= b.count else { p += 4; continue }
            if type == "Colr", rLength > 0 {
                let name = macRoman(b.slice(p + 48, b.u16(p + 30)))
                add(b.slice(start, rPacked), method: method, length: rLength,
                    name: name, into: &found, error: &error)
            }
            let next = end + b.u32(p + 38)          // the packed data fork follows
            guard next <= b.count, next > p else { break }
            p = next
        }
    }

    private static func appleSingle(_ b: [UInt8], name: String, depth: Int,
                                    into found: inout [SchemeFile], error: inout Error?) throws {
        var rsrc: [UInt8]?, data: [UInt8]?
        let n = b.u16(24)
        for i in 0..<n {
            let e = 26 + i * 12
            guard e + 12 <= b.count else { break }
            let id = b.u32(e), off = b.u32(e + 4), len = b.u32(e + 8)
            guard off + len <= b.count else { continue }
            if id == 2 { rsrc = b.slice(off, len) }
            if id == 1 { data = b.slice(off, len) }
        }
        if let r = rsrc, ResourceFork.looksLikeFork(r) {
            found.append(SchemeFile(name: name, fork: r))
        } else if let d = data, !d.isEmpty {
            try unwrap(d, name: name, depth: depth + 1, into: &found, error: &error)
        }
    }

    private static func macBinary(_ b: [UInt8]) -> (name: String, data: [UInt8], rsrc: [UInt8])? {
        guard b.count >= 128, b[0] == 0, (1...63).contains(b.u8(1)), b[74] == 0, b[82] == 0 else {
            return nil
        }
        let dLen = b.u32(83), rLen = b.u32(87)
        let rOff = 128 + (dLen + 127) / 128 * 128
        guard 128 + dLen <= b.count, rOff + rLen <= b.count else { return nil }
        return (macRoman(b.slice(2, b.u8(1))), b.slice(128, dLen), b.slice(rOff, rLen))
    }
}

/// BinHex 4.0
enum BinHex {
    private static let alphabet = Array("!\"#$%&'()*+,-012345689@ABCDEFGHIJKLMNPQRSTUVXYZ[`abcdefhijklmpqr".utf8)

    static func decode(_ text: [UInt8]) -> (name: String, data: [UInt8], rsrc: [UInt8])? {
        let tag = Array("(This file must be converted with BinHex".utf8)
        guard let t = find(tag, in: text, before: 4096) else { return nil }
        var p = t + tag.count
        while p < text.count && text[p] != UInt8(ascii: ":") { p += 1 }
        p += 1
        var lookup = [Int](repeating: -1, count: 256)
        for (i, c) in alphabet.enumerated() { lookup[Int(c)] = i }

        var out = [UInt8]()
        var acc = 0, nbits = 0
        var last = -1, afterMarker = false
        while p < text.count {
            let c = text[p]
            p += 1
            if c == UInt8(ascii: ":") { break }
            if c <= 32 { continue }
            let v = lookup[Int(c)]
            guard v >= 0 else { return nil }
            acc = acc << 6 | v
            nbits += 6
            guard nbits >= 8 else { continue }
            nbits -= 8
            let byte = (acc >> nbits) & 0xFF
            acc &= (1 << nbits) - 1
            if afterMarker {
                afterMarker = false
                if byte == 0 {
                    out.append(0x90)
                    last = 0x90
                } else {
                    guard last >= 0 else { return nil }
                    for _ in 0..<(byte - 1) { out.append(UInt8(last)) }
                }
            } else if byte == 0x90 {
                afterMarker = true
            } else {
                out.append(UInt8(byte))
                last = byte
            }
        }
        // header: name, version, type, creator, flags, data length, rsrc length, CRC
        guard out.count >= 22 else { return nil }
        let nlen = Int(out[0])
        let h = nlen + 2
        guard h + 20 <= out.count else { return nil }
        let dLen = out.u32(h + 10), rLen = out.u32(h + 14)
        let dOff = h + 20, rOff = dOff + dLen + 2
        guard rOff + rLen <= out.count else { return nil }
        return (macRoman(out.slice(1, nlen)), out.slice(dOff, dLen), out.slice(rOff, rLen))
    }

    private static func find(_ needle: [UInt8], in hay: [UInt8], before limit: Int) -> Int? {
        guard hay.count >= needle.count else { return nil }
        let last = min(hay.count - needle.count, limit)
        var i = 0
        while i <= last {
            if hay[i] == needle[0] && Array(hay[i..<i + needle.count]) == needle { return i }
            i += 1
        }
        return nil
    }
}
