import Foundation
import Testing
@testable import NetIslandKit

// MARK: - Test-only MMDB v2 binary builder

/// Builds minimal MaxMind DB v2 binaries. Entries are "address/prefix"
/// strings mapped to pre-encoded data-section blobs; two entries can share a
/// blob to exercise pointer indirection.
private struct TestMMDBBuilder {
    var ipVersion = 6
    var recordSize = 24
    private(set) var entries: [(prefix: String, data: Data)] = []

    mutating func add(_ prefix: String, _ data: Data) {
        entries.append((prefix, data))
    }

    /// Builds the full file: search tree + separator + data section + metadata.
    func build() throws -> Data {
        // 1. Parse entries into bit prefixes (full depth for the ipVersion).
        let depth = ipVersion == 4 ? 32 : 128
        let parsed = entries.map { entry -> (bits: [Bool], data: Data) in
            let parts = entry.prefix.split(separator: "/")
            let address = String(parts[0])
            let length = parts.count > 1 ? Int(parts[1])! : depth
            var bits = Self.addressBits(address, depth: depth)
            // IPv4 prefixes in an IPv6 tree live under ::a.b.c.d: 96 zero
            // bits precede the 32 IPv4 bits, and /n counts within those 32.
            if ipVersion == 6 && !address.contains(":") {
                bits = [Bool](repeating: false, count: 96) + bits
            }
            return (Array(bits.prefix(ipVersion == 6 && !address.contains(":") ? 96 + length : length)), entry.data)
        }

        // 2. Lay out the data section, remembering each blob's offset.
        var dataSection = Data()
        var blobOffsets: [Int] = []
        for entry in parsed {
            blobOffsets.append(dataSection.count)
            dataSection.append(entry.data)
        }

        // 3. Build the search tree. Children: nil = empty (record 0),
        //    leaf != nil = data blob index, otherwise an internal node.
        final class Node {
            var children: [Node?] = [nil, nil]
            var leaf: Int? = nil
            var index = 0
        }
        // The reader starts at node 0, so the root is node 0 and every child
        // node gets the next free index; serialization follows index order.
        let root = Node()
        var nodes: [Node] = [root]
        for (i, entry) in parsed.enumerated() {
            var node = root
            for (d, bit) in entry.bits.enumerated() {
                let side = bit ? 1 : 0
                if d == entry.bits.count - 1 {
                    node.children[side] = Node()
                    node.children[side]!.leaf = i
                    break
                }
                if node.children[side] == nil {
                    let child = Node()
                    child.index = nodes.count
                    node.children[side] = child
                    nodes.append(child)
                }
                node = node.children[side]!
            }
        }

        // 4. Serialize the tree.
        let nodeSize = recordSize * 2 / 8
        let recordBytes = recordSize / 8
        var tree = Data()
        for node in nodes {
            var records: [Int] = []
            for side in 0...1 {
                switch node.children[side] {
                case .none:
                    records.append(0)
                case .some(let child) where child.leaf != nil:
                    records.append(nodes.count + 16 + blobOffsets[child.leaf!])
                case .some(let child):
                    records.append(child.index + 16)
                }
            }
            if recordSize == 28 {
                // [left 24 bits][left low nibble | right high nibble][right 24 bits]
                let left = records[0], right = records[1]
                tree.append(contentsOf: [
                    UInt8((left >> 20) & 0xFF), UInt8((left >> 12) & 0xFF), UInt8((left >> 4) & 0xFF),
                    UInt8(((left & 0x0F) << 4) | ((right >> 24) & 0x0F)),
                    UInt8((right >> 16) & 0xFF), UInt8((right >> 8) & 0xFF), UInt8(right & 0xFF),
                ])
            } else {
                for record in records {
                    for i in stride(from: recordBytes - 1, through: 0, by: -1) {
                        tree.append(UInt8((record >> (i * 8)) & 0xFF))
                    }
                }
            }
        }

        // 5. Metadata.
        let metadata = Self.metadataMap(nodeCount: nodes.count, recordSize: recordSize, ipVersion: ipVersion)

        var out = tree
        out.append(Data(repeating: 0, count: 16)) // null separator
        out.append(dataSection)
        out.append(contentsOf: [0xAB, 0xCD, 0xEF])
        out.append(Data("MaxMind.com".utf8))
        out.append(metadata)
        return out
    }

    // MARK: Encoding helpers

    static func string(_ s: String) -> Data {
        var bytes = Array(s.utf8)
        let size = min(bytes.count, 28)
        bytes.insert(UInt8((2 << 5) | UInt8(size)), at: 0) // type 2
        return Data(bytes)
    }

    static func uint(_ value: Int, bytes: Int) -> Data {
        precondition(bytes == 2 || bytes == 4, "only uint16/uint32 needed")
        let type: UInt8 = bytes == 2 ? 5 : 6
        var out = Data([(type << 5) | UInt8(bytes)])
        for shift in stride(from: (bytes - 1) * 8, through: 0, by: -8) {
            out.append(UInt8((value >> shift) & 0xFF))
        }
        return out
    }

    static func map(_ fields: [(String, Data)]) -> Data {
        var payload = Data()
        for (key, value) in fields {
            payload.append(string(key))
            payload.append(value)
        }
        precondition(fields.count < 29, "small maps only in tests")
        return Data([UInt8((7 << 5) | UInt8(fields.count))]) + payload
    }

    /// Size-0 pointer (11-bit relative offset) into the data section.
    static func pointer(_ offset: Int) -> Data {
        precondition(offset >= 0 && offset <= 0x7FF, "small pointers only in tests")
        return Data([UInt8((1 << 5) | UInt8((offset >> 8) & 0x07)), UInt8(offset & 0xFF)])
    }

    static func addressBits(_ address: String, depth: Int) -> [Bool] {
        var bytes = [UInt8](repeating: 0, count: 16)
        let family = address.contains(":") ? AF_INET6 : AF_INET
        let ok = address.withCString { pointer in
            inet_pton(family, pointer, &bytes) == 1
        }
        precondition(ok, "bad test address \(address)")
        let used = family == AF_INET ? 4 : 16
        var bits: [Bool] = []
        for byte in bytes[..<used] {
            for shift in stride(from: 7, through: 0, by: -1) {
                bits.append((byte >> shift) & 1 == 1)
            }
        }
        return Array(bits.prefix(depth))
    }

    private static func metadataMap(nodeCount: Int, recordSize: Int, ipVersion: Int) -> Data {
        Self.map([
            ("binary_format_major_version", Self.uint(2, bytes: 2)),
            ("binary_format_minor_version", Self.uint(0, bytes: 2)),
            ("record_size", Self.uint(recordSize, bytes: 2)),
            ("node_count", Self.uint(nodeCount, bytes: 4)),
            ("ip_version", Self.uint(ipVersion, bytes: 2)),
            ("database_type", Self.string("DBIP-Country-Lite")),
        ])
    }
}

// MARK: - Tests

@Suite struct MMDBReaderTests {
    private func countryLeaf(_ code: String) -> Data {
        TestMMDBBuilder.map([("country", TestMMDBBuilder.map([("iso_code", TestMMDBBuilder.string(code))]))])
    }

    @Test func twentyFourBitIPv6TreeResolvesIPv4Addresses() throws {
        var builder = TestMMDBBuilder()
        builder.add("8.8.8.0/24", countryLeaf("us"))
        builder.add("114.114.114.0/24", countryLeaf("CN"))

        let reader = try MMDBReader(data: builder.build())
        #expect(reader.ipVersion == 6)
        #expect(reader.databaseType == "DBIP-Country-Lite")
        #expect(reader.countryCode(for: "8.8.8.8") == "US") // lowercased in DB, uppercased out
        #expect(reader.countryCode(for: "114.114.114.114") == "CN")
        #expect(reader.countryCode(for: "9.9.9.9") == nil)
    }

    @Test func twentyEightBitTreeResolvesIPv6Address() throws {
        var builder = TestMMDBBuilder()
        builder.recordSize = 28
        builder.add("2001:4860:4860::/48", countryLeaf("JP"))

        let reader = try MMDBReader(data: builder.build())
        #expect(reader.countryCode(for: "2001:4860:4860::8888") == "JP")
        #expect(reader.countryCode(for: "2606:4700::6810:8525") == nil)
    }

    @Test func thirtyTwoBitTreeResolvesIPv6Address() throws {
        var builder = TestMMDBBuilder()
        builder.recordSize = 32
        builder.add("2606:4700::/32", countryLeaf("US"))

        let reader = try MMDBReader(data: builder.build())
        #expect(reader.countryCode(for: "2606:4700:4700::1111") == "US")
    }

    @Test func ipv4DatabaseResolvesMappedIPv6AndRejectsIPv6() throws {
        var builder = TestMMDBBuilder()
        builder.ipVersion = 4
        builder.add("8.8.8.0/24", countryLeaf("US"))

        let reader = try MMDBReader(data: builder.build())
        #expect(reader.countryCode(for: "8.8.8.8") == "US")
        #expect(reader.countryCode(for: "::ffff:8.8.8.8") == "US")
        #expect(reader.countryCode(for: "2001:db8::1") == nil)
    }

    @Test func pointerIndirectionSharedCountryMap() throws {
        var builder = TestMMDBBuilder()
        // The shared country map sits at data-section offset 0; both leaves
        // reference it through a pointer instead of embedding a copy.
        let shared = countryLeaf("DE")
        builder.add("77.0.0.0/8", shared)
        builder.add("78.0.0.0/8", TestMMDBBuilder.pointer(0))

        let reader = try MMDBReader(data: builder.build())
        #expect(reader.countryCode(for: "77.1.2.3") == "DE")
        #expect(reader.countryCode(for: "78.9.8.7") == "DE")
        #expect(reader.countryCode(for: "79.0.0.1") == nil)
    }

    @Test func registeredCountryFallbackWhenCountryAbsent() throws {
        var builder = TestMMDBBuilder()
        builder.add("101.6.0.0/16", TestMMDBBuilder.map([
            ("registered_country", TestMMDBBuilder.map([("iso_code", TestMMDBBuilder.string("cn"))])),
        ]))

        let reader = try MMDBReader(data: builder.build())
        #expect(reader.countryCode(for: "101.6.4.1") == "CN")
    }

    @Test func geoCountryCodeFallback() throws {
        var builder = TestMMDBBuilder()
        builder.add("186.0.0.0/8", TestMMDBBuilder.map([
            ("geo", TestMMDBBuilder.map([("country_code", TestMMDBBuilder.string("br"))])),
        ]))

        let reader = try MMDBReader(data: builder.build())
        #expect(reader.countryCode(for: "186.1.2.3") == "BR")
    }

    @Test func countryTakesPriorityOverFallbacks() throws {
        var builder = TestMMDBBuilder()
        builder.add("1.0.0.0/8", TestMMDBBuilder.map([
            ("country", TestMMDBBuilder.map([("iso_code", TestMMDBBuilder.string("AU"))])),
            ("registered_country", TestMMDBBuilder.map([("iso_code", TestMMDBBuilder.string("ZZ"))])),
        ]))

        let reader = try MMDBReader(data: builder.build())
        #expect(reader.countryCode(for: "1.2.3.4") == "AU")
    }

    @Test func malformedInputThrowsCleanly() {
        #expect(throws: MMDBError.invalidFormat) {
            try MMDBReader(data: Data("not a database at all".utf8))
        }
        #expect(throws: MMDBError.invalidFormat) {
            try MMDBReader(data: Data())
        }
    }

    @Test func truncatedMetadataThrowsCleanly() throws {
        var builder = TestMMDBBuilder()
        builder.add("1.0.0.0/8", countryLeaf("US"))
        var truncated = try builder.build()
        truncated.removeLast(4) // cut metadata's final field
        #expect(throws: MMDBError.corruptData) {
            try MMDBReader(data: truncated)
        }
    }

    @Test func treeLargerThanFileThrowsCleanly() throws {
        var builder = TestMMDBBuilder()
        builder.add("1.0.0.0/8", countryLeaf("US"))
        let full = try builder.build()
        // Inflate node_count in the metadata so the tree no longer fits in
        // the remaining bytes (metadata itself stays intact).
        var bytes = [UInt8](full)
        let uint32Type = UInt8(6 << 5) | 4
        var index = bytes.count - 1
        while index >= 4 {
            if bytes[index] == uint32Type {
                bytes[index + 1] = 0xFF
                bytes[index + 2] = 0xFF
                bytes[index + 3] = 0xFF
                bytes[index + 4] = 0xFF
                break
            }
            index -= 1
        }
        #expect(throws: MMDBError.invalidFormat) {
            try MMDBReader(data: Data(bytes))
        }
    }

    @Test func unsupportedRecordSizeThrows() throws {
        // Handcraft a raw file whose metadata advertises record_size = 21.
        let metadata = TestMMDBBuilder.map([
            ("record_size", TestMMDBBuilder.uint(21, bytes: 2)),
            ("node_count", TestMMDBBuilder.uint(1, bytes: 4)),
            ("ip_version", TestMMDBBuilder.uint(4, bytes: 2)),
            ("database_type", TestMMDBBuilder.string("Test")),
        ])
        var raw = Data(repeating: 0, count: 24) // pseudo tree + separator
        raw.append(contentsOf: [0xAB, 0xCD, 0xEF])
        raw.append(Data("MaxMind.com".utf8))
        raw.append(metadata)

        #expect(throws: MMDBError.unsupportedRecordSize(21)) {
            try MMDBReader(data: raw)
        }
    }

    @Test func badIpVersionThrows() throws {
        var builder = TestMMDBBuilder()
        builder.add("1.0.0.0/8", countryLeaf("US"))
        let full = try builder.build()
        // Patch the metadata's ip_version uint16 payload from 6 to 5: the
        // ip_version field is the 4th map field; locate its type byte.
        let patched = try patchLastUInt16Field(in: full, from: 6, to: 5)
        #expect(throws: MMDBError.invalidFormat) {
            try MMDBReader(data: patched)
        }
    }

    @Test func pointerCycleStopsAtDepthGuard() throws {
        var builder = TestMMDBBuilder()
        // A size-0 pointer whose target is itself: only the depth guard ends it.
        let cycle = TestMMDBBuilder.pointer(0)
        builder.add("5.5.5.0/24", cycle)

        let reader = try MMDBReader(data: builder.build())
        #expect(reader.countryCode(for: "5.5.5.5") == nil)
    }

    @Test func unknownIPv4AgainstIPv6TreeReturnsNil() throws {
        var builder = TestMMDBBuilder()
        builder.add("::ffff:8.8.8.0/120", countryLeaf("US")) // filed under ::ffff:
        let reader = try MMDBReader(data: builder.build())
        #expect(reader.countryCode(for: "8.8.8.8") == "US") // via ::ffff: fallback
        #expect(reader.countryCode(for: "8.8.4.4") == nil)
    }

    // MARK: Helpers

    /// Finds the last uint16 field (type 5) whose payload equals `from` and
    /// rewrites it to `to`. Test-only metadata surgery.
    private func patchLastUInt16Field(in data: Data, from: Int, to: Int) throws -> Data {
        var bytes = [UInt8](data)
        let typeByte = UInt8(5 << 5) | 2
        var index = bytes.count - 1
        while index >= 1 {
            if bytes[index] == typeByte, index + 2 < bytes.count,
               (Int(bytes[index + 1]) << 8 | Int(bytes[index + 2])) == from {
                bytes[index + 2] = UInt8(to)
                return Data(bytes)
            }
            index -= 1
        }
        throw MMDBError.invalidFormat
    }
}
