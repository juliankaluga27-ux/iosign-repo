import Foundation

/// Minimalny zapis i odczyt formatu Protocol Buffers (bez zewnętrznych bibliotek).
struct ProtoWriter {
    private(set) var bytes: [UInt8] = []

    mutating func varint(_ value: UInt64) {
        var v = value
        while v > 0x7F {
            bytes.append(UInt8(v & 0x7F) | 0x80)
            v >>= 7
        }
        bytes.append(UInt8(v))
    }

    mutating func int(_ field: Int, _ value: Int) {
        guard value != 0 else { return }
        varint(UInt64(field << 3))
        varint(UInt64(bitPattern: Int64(value)))
    }

    mutating func data(_ field: Int, _ value: [UInt8]) {
        varint(UInt64(field << 3 | 2))
        varint(UInt64(value.count))
        bytes += value
    }

    mutating func string(_ field: Int, _ value: String) {
        guard !value.isEmpty else { return }
        data(field, Array(value.utf8))
    }

    static func build(_ body: (inout ProtoWriter) -> Void) -> [UInt8] {
        var writer = ProtoWriter()
        body(&writer)
        return writer.bytes
    }
}

struct ProtoFields {
    enum Value {
        case int(UInt64)
        case data([UInt8])
    }

    private(set) var items: [(field: Int, value: Value)] = []

    init?(_ bytes: [UInt8]) {
        var pos = 0

        func varint() -> UInt64? {
            var result: UInt64 = 0
            var shift: UInt64 = 0
            while pos < bytes.count, shift < 64 {
                let b = bytes[pos]
                pos += 1
                result |= UInt64(b & 0x7F) << shift
                if b & 0x80 == 0 { return result }
                shift += 7
            }
            return nil
        }

        while pos < bytes.count {
            guard let key = varint(), key >> 3 > 0, key >> 3 < 1 << 29 else { return nil }
            let field = Int(key >> 3)
            switch key & 7 {
            case 0:
                guard let v = varint() else { return nil }
                items.append((field, .int(v)))
            case 2:
                guard let n = varint(), n <= UInt64(bytes.count - pos) else { return nil }
                items.append((field, .data(Array(bytes[pos..<pos + Int(n)]))))
                pos += Int(n)
            case 1:
                guard bytes.count - pos >= 8 else { return nil }
                pos += 8
            case 5:
                guard bytes.count - pos >= 4 else { return nil }
                pos += 4
            default:
                return nil
            }
        }
    }

    func int(_ field: Int) -> Int {
        for item in items.reversed() where item.field == field {
            if case .int(let v) = item.value { return Int(truncatingIfNeeded: v) }
        }
        return 0
    }

    func all(_ field: Int) -> [[UInt8]] {
        items.compactMap { item in
            guard item.field == field, case .data(let d) = item.value else { return nil }
            return d
        }
    }

    func data(_ field: Int) -> [UInt8] { all(field).last ?? [] }
    func string(_ field: Int) -> String { String(decoding: data(field), as: UTF8.self) }
}
