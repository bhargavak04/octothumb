import Foundation

// The emulator's messages are protobuf: each field is a number (which field), then its value.
// Field numbers come from .sdk/emulator/lib/emulator_controller.proto.
struct Message {
    private(set) var bytes = Data()

    private mutating func varint(_ value: UInt64) {
        var v = value
        while v > 127 { bytes.append(UInt8(v & 127) | 128); v >>= 7 }
        bytes.append(UInt8(v))
    }
    mutating func int(_ field: Int, _ value: Int) {
        guard value != 0 else { return } // zero is the default, so it isn't sent
        varint(UInt64(field << 3)); varint(UInt64(bitPattern: Int64(value)))
    }
    mutating func data(_ field: Int, _ value: Data) {
        varint(UInt64(field << 3 | 2)); varint(UInt64(value.count)); bytes.append(value)
    }
    mutating func text(_ field: Int, _ value: String) { data(field, Data(value.utf8)) }
    mutating func message(_ field: Int, _ value: Message) { data(field, value.bytes) }
}

// Reads a message into numbers and nested bytes, by field number.
struct Fields {
    var ints: [Int: UInt64] = [:]
    var blobs: [Int: Data] = [:]

    init(_ source: Data) {
        let b = [UInt8](source)
        var i = 0
        func varint() -> UInt64 {
            var value: UInt64 = 0, shift: UInt64 = 0
            while i < b.count {
                let c = b[i]; i += 1
                if shift < 64 { value |= UInt64(c & 127) << shift }
                if c & 128 == 0 { break }
                shift += 7
            }
            return value
        }
        while i < b.count {
            let tag = varint(), field = Int(truncatingIfNeeded: tag >> 3)
            switch tag & 7 {
            case 0: ints[field] = varint()
            case 1: i += 8
            case 5: i += 4
            case 2:
                let n = Int(truncatingIfNeeded: varint())
                guard n >= 0, n <= b.count - i else { return }
                blobs[field] = Data(b[i..<i + n]); i += n
            default: return
            }
        }
    }
}
