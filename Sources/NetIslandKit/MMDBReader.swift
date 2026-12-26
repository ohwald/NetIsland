import Foundation
#if canImport(Darwin)
import Darwin
#endif

public enum MMDBError: Error, Sendable, Equatable {
    case invalidFormat
    case unsupportedRecordSize(Int)
    case corruptData
}

/// Reader for the MaxMind DB v2 binary format (GeoLite2-Country, DB-IP
/// Country Lite, Clash Country.mmdb, ipscope Lite). Pure Foundation + Darwin.
public struct MMDBReader: Sendable {
    fileprivate enum Value {
        case string(String)
        case bytes(Data)
        case uint(UInt64)
        case int(Int64)
        case double(Double)
        case float(Float)
        case bool(Bool)
        case map([String: Value])
        case array([Value])
    }

    public let databaseType: String
    public let ipVersion: Int

    private let data: [UInt8]
    private let nodeCount: Int
    private let recordSize: Int
    private let dataSectionStart: Int

    private static let metadataMarker: [UInt8] = [0xAB, 0xCD, 0xEF] + Array("MaxMind.com".utf8)
    private static let metadataSearchSpan = 128 * 1024

    public init(data: Data) throws {
        let bytes = [UInt8](data)

        guard let markerRange = Self.findMetadataMarker(in: bytes) else {
            throw MMDBError.invalidFormat
        }
        do {
            let metadata = try Self.decodeValue(at: markerRange.upperBound, bytes: bytes, base: markerRange.upperBound)
            guard case .map(let fields) = metadata.0,
                  let nodeCount = Self.uintField(fields, "node_count"),
                  let recordSize = Self.uintField(fields, "record_size"),
                  let ipVersion = Self.uintField(fields, "ip_version"),
                  case .string(let databaseType) = fields["database_type"]
            else {
                throw MMDBError.invalidFormat
            }
            guard recordSize == 24 || recordSize == 28 || recordSize == 32 else {
                throw MMDBError.unsupportedRecordSize(Int(recordSize))
            }
            guard ipVersion == 4 || ipVersion == 6 else {
                throw MMDBError.invalidFormat
            }

            let treeSize = (Int(recordSize) * 2 / 8) * Int(nodeCount)
            let dataSectionStart = treeSize + 16 // 16 null bytes separate tree from data
            guard nodeCount > 0, treeSize >= 0, dataSectionStart <= bytes.count else {
                throw MMDBError.invalidFormat
            }

            self.data = bytes
            self.nodeCount = Int(nodeCount)
            self.recordSize = Int(recordSize)
            self.dataSectionStart = dataSectionStart
            self.ipVersion = Int(ipVersion)
            self.databaseType = databaseType
        } catch let error as MMDBError {
            throw error
        } catch {
            throw MMDBError.corruptData
        }
    }

    public init(fileURL: URL) throws {
        try self.init(data: try Data(contentsOf: fileURL, options: .mappedIfSafe))
    }

    /// ISO 3166-1 alpha-2 country code (uppercased) for an IP string, or nil
    /// when the database has no entry for the address.
    public func countryCode(for ipString: String) -> String? {
        guard let offset = lookupOffset(for: ipString) else { return nil }
        guard let (value, _) = try? Self.decodeValue(at: offset, bytes: data, base: dataSectionStart),
              case .map(let root) = value
        else { return nil }

        for path in ["country.iso_code", "registered_country.iso_code", "geo.country_code"] {
            if let code = Self.stringField(root, path), Self.isCountryCode(code) {
                return code.uppercased()
            }
        }
        return nil
    }

    // MARK: - Metadata

    private static func findMetadataMarker(in bytes: [UInt8]) -> Range<Int>? {
        let searchStart = max(0, bytes.count - metadataSearchSpan)
        let marker = metadataMarker
        var start = bytes.count - marker.count
        while start >= searchStart {
            var match = true
            for j in marker.indices where bytes[start + j] != marker[j] {
                match = false
                break
            }
            if match { return start..<(start + marker.count) }
            start -= 1
        }
        return nil
    }

    private static func uintField(_ map: [String: Value], _ key: String) -> UInt64? {
        if case .uint(let value) = map[key] { return value }
        return nil
    }

    private static func stringField(_ map: [String: Value], _ path: String) -> String? {
        var current = Value.map(map)
        for key in path.split(separator: ".").map(String.init) {
            guard case .map(let inner) = current, let next = inner[key] else { return nil }
            current = next
        }
        if case .string(let s) = current { return s }
        return nil
    }

    private static func isCountryCode(_ s: String) -> Bool {
        s.count == 2 && s.allSatisfy { $0.isASCII && $0.isLetter }
    }

    // MARK: - Tree lookup

    /// Returns the absolute data-section offset the address resolves to, or nil.
    private func lookupOffset(for ipString: String) -> Int? {
        var address = [UInt8](repeating: 0, count: 16)
        var isIPv4 = false
        let family = ipString.contains(":") ? AF_INET6 : AF_INET
        let ok = ipString.withCString { pointer in
            inet_pton(family, pointer, &address) == 1
        }
        guard ok else { return nil }

        var v4Bytes: [UInt8]
        if family == AF_INET {
            isIPv4 = true
            v4Bytes = Array(address[0..<4]) // inet_pton writes IPv4 at the start
        } else if address[..<10].allSatisfy({ $0 == 0 }), address[10] == 0xFF, address[11] == 0xFF {
            // IPv4-mapped IPv6 address collapses to its IPv4 part.
            isIPv4 = true
            v4Bytes = Array(address[12..<16])
        } else {
            v4Bytes = []
        }
        if isIPv4 && ipVersion == 4 { return walk(Self.bitsOf(v4Bytes)) }
        if !isIPv4 && ipVersion == 6 { return walk(Self.bitsOf(address)) }
        if isIPv4 && ipVersion == 6 {
            // IPv4 addresses in an IPv6 tree live at ::a.b.c.d (96 zero bits
            // then the IPv4 bits); some databases file them under
            // ::ffff:a.b.c.d instead, so try both.
            let v4 = Self.bitsOf(v4Bytes)
            return walk([Bool](repeating: false, count: 96) + v4)
                ?? walk([Bool](repeating: false, count: 80) + [Bool](repeating: true, count: 16) + v4)
        }
        return nil // IPv6 input against an IPv4-only database
    }

    private static func bitsOf(_ bytes: [UInt8]) -> [Bool] {
        var bits: [Bool] = []
        bits.reserveCapacity(bytes.count * 8)
        for byte in bytes {
            for shift in stride(from: 7, through: 0, by: -1) {
                bits.append((byte >> shift) & 1 == 1)
            }
        }
        return bits
    }

    /// Walks the search tree bit by bit; returns the leaf's data offset or nil.
    /// `bits` always covers the full tree depth (32 or 128).
    private func walk(_ bits: [Bool]) -> Int? {
        var node = 0
        for bit in bits {
            let record = readRecord(node: node, bit: bit)
            if record == 0 || record == 1 || record == 2 { return nil } // empty or reserved
            if record >= nodeCount + 16 {
                return dataSectionStart + record - nodeCount - 16
            }
            node = record - 16
        }
        return nil
    }

    private func readRecord(node: Int, bit: Bool) -> Int {
        let nodeSize = recordSize * 2 / 8
        let base = node * nodeSize + (bit ? nodeSize / 2 : 0)
        guard base >= 0, base + nodeSize <= data.count else { return 0 }
        if recordSize == 28 {
            // 7-byte node: [left 24 bits][left nibble | right nibble][right 24 bits]
            if bit {
                return Int(data[base] & 0x0F) << 24 | Int(data[base + 1]) << 16
                    | Int(data[base + 2]) << 8 | Int(data[base + 3])
            }
            return Int(data[base]) << 20 | Int(data[base + 1]) << 12
                | Int(data[base + 2]) << 4 | Int(data[base + 3] >> 4)
        }
        var value = 0
        let recordBytes = recordSize / 8
        for i in 0..<recordBytes {
            value = (value << 8) | Int(data[base + i])
        }
        return value
    }

    // MARK: - Data section decoder

    /// Decodes one value at `offset` (absolute index into `bytes`); pointers
    /// are relative to `base` (the data section start). Returns the value and
    /// the offset just past it.
    private static func decodeValue(at offset: Int, bytes: [UInt8], base: Int) throws -> (Value, Int) {
        try decodeValue(at: offset, bytes: bytes, base: base, depth: 0)
    }

    private static func decodeValue(at offset: Int, bytes: [UInt8], base: Int, depth: Int) throws -> (Value, Int) {
        guard depth <= 16 else { throw MMDBError.corruptData }
        guard offset >= 0, offset < bytes.count else { throw MMDBError.corruptData }

        let control = bytes[offset]
        let type = control >> 5
        var cursor = offset + 1

        if type == 1 { // pointer
            let size = (control >> 3) & 0x3
            let head = Int(control & 0x07)
            var pointer = 0
            switch size {
            case 0:
                pointer = (head << 8) | Int(try byte(bytes, cursor)); cursor += 1
            case 1:
                pointer = (head << 15) | Int(try byte(bytes, cursor)) << 7 | Int(try byte(bytes, cursor + 1)) + 8192
                cursor += 2
            case 2:
                pointer = (head << 23) | Int(try byte(bytes, cursor)) << 15 | Int(try byte(bytes, cursor + 1)) << 7
                    | Int(try byte(bytes, cursor + 2)) + 526336
                cursor += 3
            default:
                pointer = 0
                for shift in stride(from: 24, through: 0, by: -8) {
                    pointer |= Int(try byte(bytes, cursor)) << shift
                    cursor += 1
                }
            }
            let target = base + pointer
            guard target >= 0, target < bytes.count else { throw MMDBError.corruptData }
            let (value, _) = try decodeValue(at: target, bytes: bytes, base: base, depth: depth + 1)
            return (value, cursor)
        }

        // Extended type: zero in the top bits, real type in the next byte (+7).
        var resolvedType = Int(type)
        if resolvedType == 0 {
            resolvedType = Int(try byte(bytes, cursor)) + 7
            cursor += 1
        }

        var payloadSize = Int(control & 0x1F)
        if payloadSize > 28 {
            switch payloadSize {
            case 29:
                payloadSize = Int(try byte(bytes, cursor)) + 29
                cursor += 1
            case 30:
                payloadSize = Int(try byte(bytes, cursor)) << 8 | Int(try byte(bytes, cursor + 1)) + 285
                cursor += 2
            default: // 31
                payloadSize = Int(try byte(bytes, cursor)) << 16 | Int(try byte(bytes, cursor + 1)) << 8
                    | Int(try byte(bytes, cursor + 2)) + 65821
                cursor += 3
            }
        }

        func range(_ length: Int) throws -> Range<Int> {
            let end = cursor + length
            guard cursor >= 0, end <= bytes.count else { throw MMDBError.corruptData }
            return cursor..<end
        }

        switch resolvedType {
        case 2: // UTF-8 string
            let span = try range(payloadSize)
            guard let s = String(bytes: bytes[span], encoding: .utf8) else {
                throw MMDBError.corruptData
            }
            return (.string(s), span.upperBound)
        case 3: // double
            let span = try range(8)
            var raw: UInt64 = 0
            for b in bytes[span] { raw = raw << 8 | UInt64(b) }
            return (.double(Double(bitPattern: raw)), span.upperBound)
        case 4: // bytes
            let span = try range(payloadSize)
            return (.bytes(Data(bytes[span])), span.upperBound)
        case 5, 6, 9: // uint16, uint32, uint64
            let span = try range(resolvedType == 5 ? 2 : (resolvedType == 6 ? 4 : 8))
            var value: UInt64 = 0
            for b in bytes[span] { value = value << 8 | UInt64(b) }
            return (.uint(value), span.upperBound)
        case 8: // int32
            let span = try range(4)
            var value: UInt64 = 0
            for b in bytes[span] { value = value << 8 | UInt64(b) }
            return (.int(Int64(bitPattern: UInt64(Int64(truncatingIfNeeded: value << 32) >> 32))), span.upperBound)
        case 10: // uint128 (low 64 bits suffice for metadata fields)
            let span = try range(16)
            var value: UInt64 = 0
            for b in bytes[span] { value = value << 8 | UInt64(b) }
            return (.uint(value), span.upperBound)
        case 7: // map
            var map: [String: Value] = [:]
            var at = cursor
            for _ in 0..<payloadSize {
                let (key, next) = try decodeValue(at: at, bytes: bytes, base: base, depth: depth + 1)
                guard case .string(let keyString) = key else { throw MMDBError.corruptData }
                let (value, after) = try decodeValue(at: next, bytes: bytes, base: base, depth: depth + 1)
                map[keyString] = value
                at = after
            }
            return (.map(map), at)
        case 11: // array
            var items: [Value] = []
            items.reserveCapacity(payloadSize)
            var at = cursor
            for _ in 0..<payloadSize {
                let (item, after) = try decodeValue(at: at, bytes: bytes, base: base, depth: depth + 1)
                items.append(item)
                at = after
            }
            return (.array(items), at)
        case 12: // data cache container: contents follow inline
            return try decodeValue(at: cursor, bytes: bytes, base: base, depth: depth + 1)
        case 13: // end marker
            return (.bytes(Data()), cursor)
        case 14: // boolean
            return (.bool(payloadSize == 1), cursor)
        case 15: // float
            let span = try range(4)
            var raw: UInt32 = 0
            for b in bytes[span] { raw = raw << 8 | UInt32(b) }
            return (.float(Float(bitPattern: raw)), span.upperBound)
        default:
            throw MMDBError.corruptData
        }
    }

    private static func byte(_ bytes: [UInt8], _ index: Int) throws -> UInt8 {
        guard index >= 0, index < bytes.count else { throw MMDBError.corruptData }
        return bytes[index]
    }
}
