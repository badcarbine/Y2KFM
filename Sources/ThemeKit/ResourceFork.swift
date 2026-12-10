// A classic Mac resource fork: resources by type ('cicn', 'ppat', ...) and ID.

public struct Resource {
    public let type: String
    public let id: Int
    public let name: String
    public let data: [UInt8]
}

public struct ResourceFork {
    public private(set) var resources: [String: [Int: Resource]] = [:]

    static func looksLikeFork(_ b: [UInt8]) -> Bool {
        guard b.count >= 30 else { return false }
        let dOff = b.u32(0), mOff = b.u32(4), dLen = b.u32(8), mLen = b.u32(12)
        return dOff >= 16 && mOff >= 16 && dOff + dLen <= b.count && mLen >= 28 && mOff + mLen <= b.count
    }

    public init(_ b: [UInt8]) throws {
        guard ResourceFork.looksLikeFork(b) else { throw ArchiveError.damaged }
        let dOff = b.u32(0), mOff = b.u32(4)
        let typeList = mOff + b.u16(mOff + 24)
        let nameList = mOff + b.u16(mOff + 26)
        let nTypes = b.s16(typeList) + 1
        for t in 0..<max(0, nTypes) {
            let e = typeList + 2 + t * 8
            let type = b.fourCC(e)
            let count = b.u16(e + 4) + 1
            let refList = typeList + b.u16(e + 6)
            var byID: [Int: Resource] = [:]
            for r in 0..<count {
                let ref = refList + r * 12
                guard ref + 12 <= b.count else { break }
                let id = b.s16(ref)
                let nameOff = b.s16(ref + 2)
                let off = dOff + (b.u32(ref + 4) & 0xFF_FFFF)
                let len = b.u32(off)
                guard off + 4 + len <= b.count else { continue }
                let name = nameOff >= 0 ? pascalString(b, nameList + nameOff) : ""
                byID[id] = Resource(type: type, id: id, name: name, data: b.slice(off + 4, len))
            }
            resources[type, default: [:]].merge(byID) { a, _ in a }
        }
    }

    public subscript(type: String, id: Int) -> Resource? {
        resources[type]?[id]
    }

    public func has(_ type: String, _ id: Int) -> Bool {
        resources[type]?[id] != nil
    }

    public func ids(_ type: String) -> [Int] {
        (resources[type]?.keys).map { Array($0).sorted() } ?? []
    }
}
