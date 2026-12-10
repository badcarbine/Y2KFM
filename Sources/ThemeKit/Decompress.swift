// StuffIt decompressors: method 13 (LZ77 with Huffman codes, StuffIt 1.5-4)
// and method 15 ("Arsenic": arithmetic coding, move-to-front and the
// Burrows-Wheeler transform, StuffIt 5). Ported from AsmOS, which follows
// The Unarchiver's XADMaster.

public enum DecompressError: Error {
    case damaged
    case unknownMethod(Int)
}

// MARK: - Method 13

/// Bits are read lowest first from each byte.
private struct LSBBits {
    let data: [UInt8]
    var pos: Int

    mutating func bit() -> Int {
        let i = pos >> 3
        let b = i < data.count ? (Int(data[i]) >> (pos & 7)) & 1 : 0
        pos += 1
        return b
    }

    /// n bits, the first one lowest.
    mutating func bits(_ n: Int) -> Int {
        var v = 0
        for i in 0..<n where bit() != 0 { v |= 1 << i }
        return v
    }
}

/// A canonical Huffman code: shorter codes first, then lower symbols.
private struct Canonical {
    var count = [Int](repeating: 0, count: 33)
    var symbols: [Int] = []

    init(lengths: [Int]) {
        for len in 1...32 {
            for (sym, l) in lengths.enumerated() where l == len {
                symbols.append(sym)
                count[len] += 1
            }
        }
    }

    func decode(_ r: inout LSBBits) throws -> Int {
        var code = 0, first = 0, index = 0
        for len in 1...32 {
            code |= r.bit()
            let d = code - first
            if d < count[len] { return symbols[index + d] }
            index += count[len]
            first = (first + count[len]) << 1
            code <<= 1
        }
        throw DecompressError.damaged
    }
}

private func readMeta(_ r: inout LSBBits) throws -> Int {
    var code = 0
    for len in 1...12 {
        code |= r.bit() << (len - 1)
        for i in 0..<37
        where Int(StuffItTables.metaLengths[i]) == len && Int(StuffItTables.metaCodes[i]) == code {
            return i
        }
    }
    throw DecompressError.damaged
}

/// Reads `n` code lengths sent with the meta code.
private func readCode(_ r: inout LSBBits, _ n: Int) throws -> Canonical {
    var lengths = [Int](repeating: 0, count: n)
    var len = 0, sym = 0
    func put(_ times: Int) throws {
        for _ in 0..<times {
            guard sym < n else { throw DecompressError.damaged }
            lengths[sym] = len
            sym += 1
        }
    }
    while sym < n {
        let m = try readMeta(&r)
        switch m {
        case 31: len = -1; try put(1)
        case 32: len += 1; try put(1)
        case 33: len -= 1; try put(1)
        case 34: try put(r.bit() == 0 ? 1 : 2)
        case 35: try put(r.bits(3) + 3)
        case 36: try put(r.bits(6) + 11)
        default: len = m + 1; try put(1)
        }
    }
    return Canonical(lengths: lengths)
}

func unpackMethod13(_ data: [UInt8], outputLength: Int) throws -> [UInt8] {
    guard !data.isEmpty else { throw DecompressError.damaged }
    var r = LSBBits(data: data, pos: 8)
    let selector = Int(data[0])
    let first: Canonical, second: Canonical, offsets: Canonical
    if selector >> 4 == 0 {
        first = try readCode(&r, 321)
        second = selector & 8 != 0 ? first : try readCode(&r, 321)
        offsets = try readCode(&r, (selector & 7) + 10)
    } else {
        let set = selector >> 4
        guard set <= 5 else { throw DecompressError.damaged }
        let t = StuffItTables.sets[set - 1]
        first = Canonical(lengths: t.first.map(Int.init))
        second = Canonical(lengths: t.second.map(Int.init))
        offsets = Canonical(lengths: Array(t.offset.prefix(t.offsetSize)).map(Int.init))
    }
    var out = [UInt8]()
    out.reserveCapacity(outputLength)
    var useSecond = false
    while out.count < outputLength {
        let sym = try (useSecond ? second : first).decode(&r)
        if sym < 0x100 {
            out.append(UInt8(sym))
            useSecond = false
            continue
        }
        useSecond = true
        var length: Int
        if sym < 0x13E {
            length = sym - 0x100 + 3
        } else if sym == 0x13E {
            length = r.bits(10) + 65
        } else if sym == 0x13F {
            length = r.bits(15) + 65
        } else {
            break                   // end of stream
        }
        let o = try offsets.decode(&r)
        let distance: Int
        switch o {
        case 0: distance = 1
        case 1: distance = 2
        case 2...24: distance = (1 << (o - 1)) + r.bits(o - 1) + 1
        default: throw DecompressError.damaged
        }
        while length > 0 && out.count < outputLength {
            let from = out.count - distance
            out.append(from >= 0 ? out[from] : 0)
            length -= 1
        }
    }
    guard out.count == outputLength else { throw DecompressError.damaged }
    return out
}

// MARK: - Method 15 (Arsenic)

private struct ArithModel {
    let first: Int
    let increment: Int
    let limit: Int
    var freq: [Int]
    var total = 0

    init(first: Int, last: Int, increment: Int, limit: Int) {
        self.first = first
        self.increment = increment
        self.limit = limit
        freq = [Int](repeating: 0, count: last - first + 1)
        reset()
    }

    mutating func reset() {
        for i in freq.indices { freq[i] = increment }
        total = increment * freq.count
    }
}

private struct Arith {
    static let bits = 26
    static let one = 1 << (bits - 1)
    static let half = 1 << (bits - 2)

    let data: [UInt8]
    var pos = 0
    var range = one
    var code = 0

    init(_ data: [UInt8]) {
        self.data = data
        for _ in 0..<Arith.bits { code = code << 1 | bit() }
    }

    /// Bits are read highest first.
    mutating func bit() -> Int {
        let i = pos >> 3
        let b = i < data.count ? (Int(data[i]) >> (7 - (pos & 7))) & 1 : 0
        pos += 1
        return b
    }

    mutating func symbol(_ m: inout ArithModel) -> Int {
        let scale = range / m.total
        let target = code / scale
        var cum = 0, i = 0
        let last = m.freq.count - 1
        while i < last && cum + m.freq[i] <= target {
            cum += m.freq[i]
            i += 1
        }
        code -= scale * cum
        if i == last {
            range -= scale * cum
        } else {
            range = m.freq[i] * scale
        }
        while range <= Arith.half {
            range <<= 1
            code = code << 1 | bit()
        }
        m.freq[i] += m.increment
        m.total += m.increment
        if m.total > m.limit {
            var t = 0
            for k in m.freq.indices {
                m.freq[k] = (m.freq[k] + 1) >> 1
                t += m.freq[k]
            }
            m.total = t
        }
        return i + m.first
    }

    /// n symbols as one number, the first lowest.
    mutating func bitString(_ m: inout ArithModel, _ n: Int) -> Int {
        var v = 0
        for i in 0..<n where symbol(&m) != 0 { v |= 1 << i }
        return v
    }
}

func unpackArsenic(_ data: [UInt8], outputLength: Int) throws -> [UInt8] {
    var a = Arith(data)
    var initial = ArithModel(first: 0, last: 1, increment: 1, limit: 256)
    var selector = ArithModel(first: 0, last: 10, increment: 8, limit: 1024)
    let mtfSpecs = [(2, 3, 8), (4, 7, 4), (8, 15, 4), (16, 31, 4), (32, 63, 2), (64, 127, 2), (128, 255, 1)]
    var mtfModels = mtfSpecs.map { ArithModel(first: $0.0, last: $0.1, increment: $0.2, limit: 1024) }

    guard a.bitString(&initial, 8) == 0x41, a.bitString(&initial, 8) == 0x73 else {
        throw DecompressError.damaged
    }
    let blockBits = a.bitString(&initial, 4) + 9
    let blockSize = 1 << blockBits
    var block = [UInt8](repeating: 0, count: blockSize)
    var transform = [Int](repeating: 0, count: blockSize)
    var out = [UInt8]()
    out.reserveCapacity(outputLength)

    while out.count < outputLength {
        selector.reset()
        for i in mtfModels.indices { mtfModels[i].reset() }
        if a.symbol(&initial) != 0 { break }        // end of stream
        let randomised = a.symbol(&initial) != 0
        var index = a.bitString(&initial, blockBits)
        var mtf = (0..<256).map { UInt8($0) }
        var n = 0
        var sym = a.symbol(&selector)
        blockLoop: while true {
            if sym < 2 {                            // a run of the front byte
                var weight = 1, run = 0
                while sym < 2 {
                    run += sym == 0 ? weight : 2 * weight
                    guard run <= blockSize else { throw DecompressError.damaged }
                    weight <<= 1
                    sym = a.symbol(&selector)
                }
                guard n + run <= blockSize else { throw DecompressError.damaged }
                for _ in 0..<run { block[n] = mtf[0]; n += 1 }
                continue blockLoop
            }
            if sym == 10 { break }
            let k = sym == 2 ? 1 : a.symbol(&mtfModels[sym - 3])
            guard n < blockSize, k < 256 else { throw DecompressError.damaged }
            let b = mtf[k]
            mtf.remove(at: k)
            mtf.insert(b, at: 0)
            block[n] = b
            n += 1
            sym = a.symbol(&selector)
        }
        guard index < n else { throw DecompressError.damaged }

        // inverse Burrows-Wheeler transform
        var count = [Int](repeating: 0, count: 256)
        for i in 0..<n { count[Int(block[i])] += 1 }
        var cum = [Int](repeating: 0, count: 256)
        var s = 0
        for i in 0..<256 { cum[i] = s; s += count[i]; count[i] = 0 }
        for i in 0..<n {
            let b = Int(block[i])
            transform[cum[b] + count[b]] = i
            count[b] += 1
        }

        // walk it, undoing the randomisation and the run lengths
        var last = 0x100, repeats = 0
        var randIndex = 0
        var nextRand = Int(StuffItTables.arsenicRandom[0])
        var i = 0
        while i < n && out.count < outputLength {
            index = transform[index]
            var b = Int(block[index])
            if randomised && i == nextRand {
                b ^= 1
                randIndex = (randIndex + 1) & 255
                nextRand += Int(StuffItTables.arsenicRandom[randIndex])
            }
            i += 1
            if repeats == 4 {
                repeats = 0
                for _ in 0..<b where out.count < outputLength { out.append(UInt8(last)) }
                continue
            }
            if b == last {
                repeats += 1
            } else {
                repeats = 1
                last = b
            }
            out.append(UInt8(b))
        }
    }
    guard out.count == outputLength else { throw DecompressError.damaged }
    return out
}
