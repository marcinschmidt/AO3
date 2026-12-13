import Foundation

/// Minimal ZIP writer (stored entries, no compression).
///
/// Enough for EPUB: the OCF spec requires `mimetype` to be the first,
/// uncompressed entry; storing the rest uncompressed is also valid.
struct ZipWriter {
    private var body = Data()
    private var centralDirectory = Data()
    private var entryCount: UInt16 = 0

    mutating func add(path: String, contents: Data) {
        let name = Data(path.utf8)
        let crc = CRC32.checksum(contents)
        let size = UInt32(contents.count)
        let offset = UInt32(body.count)
        let (time, date) = Self.dosTimestamp

        // Local file header
        body.appendLE(UInt32(0x04034b50))
        body.appendLE(UInt16(20))        // version needed
        body.appendLE(UInt16(0x0800))    // flags: UTF-8 names
        body.appendLE(UInt16(0))         // method: stored
        body.appendLE(time)
        body.appendLE(date)
        body.appendLE(crc)
        body.appendLE(size)              // compressed size
        body.appendLE(size)              // uncompressed size
        body.appendLE(UInt16(name.count))
        body.appendLE(UInt16(0))         // extra field length
        body.append(name)
        body.append(contents)

        // Central directory header
        centralDirectory.appendLE(UInt32(0x02014b50))
        centralDirectory.appendLE(UInt16(20))     // version made by
        centralDirectory.appendLE(UInt16(20))     // version needed
        centralDirectory.appendLE(UInt16(0x0800))
        centralDirectory.appendLE(UInt16(0))
        centralDirectory.appendLE(time)
        centralDirectory.appendLE(date)
        centralDirectory.appendLE(crc)
        centralDirectory.appendLE(size)
        centralDirectory.appendLE(size)
        centralDirectory.appendLE(UInt16(name.count))
        centralDirectory.appendLE(UInt16(0))      // extra
        centralDirectory.appendLE(UInt16(0))      // comment
        centralDirectory.appendLE(UInt16(0))      // disk number
        centralDirectory.appendLE(UInt16(0))      // internal attributes
        centralDirectory.appendLE(UInt32(0))      // external attributes
        centralDirectory.appendLE(offset)
        centralDirectory.append(name)
        entryCount += 1
    }

    func finalize() -> Data {
        var data = body
        let directoryOffset = UInt32(data.count)
        data.append(centralDirectory)
        data.appendLE(UInt32(0x06054b50))
        data.appendLE(UInt16(0))
        data.appendLE(UInt16(0))
        data.appendLE(entryCount)
        data.appendLE(entryCount)
        data.appendLE(UInt32(centralDirectory.count))
        data.appendLE(directoryOffset)
        data.appendLE(UInt16(0))
        return data
    }

    /// Fixed timestamp (2020-01-01 00:00) keeps output reproducible.
    private static let dosTimestamp: (UInt16, UInt16) = (0, UInt16(((2020 - 1980) << 9) | (1 << 5) | 1))
}

enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { index in
        var c = UInt32(index)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }
}

private extension Data {
    mutating func appendLE<T: FixedWidthInteger>(_ value: T) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of: &little) { append(contentsOf: $0) }
    }
}
