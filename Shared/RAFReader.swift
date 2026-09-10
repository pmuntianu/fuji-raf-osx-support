import Foundation

/// Reads the uncompressed JPEG preview that every Fujifilm RAF embeds.
///
/// The compressed X-Trans CFA payload is deliberately never touched: in a lossless or lossy RAF only
/// the CFA block is compressed, while the embedded JPEG is stored verbatim. That makes preview
/// generation a seek and a read, with no demosaicing and no third-party RAW library.
enum RAFReader {

    /// RAF files are big-endian and begin with this 16-byte signature.
    private static let signature = Data("FUJIFILMCCD-RAW ".utf8)

    /// Byte offsets of the two header fields we need, verified against a real X-H2 file.
    private static let jpegOffsetField = 84
    private static let jpegLengthField = 88
    private static let headerSize = 128

    enum Failure: Error {
        case notARAF
        case malformedHeader
        case truncated
        case notAJPEG
    }

    /// Returns the bytes of the embedded JPEG preview for `url`.
    static func embeddedJPEG(at url: URL) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        guard let header = try handle.read(upToCount: headerSize),
              header.count == headerSize
        else { throw Failure.truncated }

        guard header.starts(with: signature) else { throw Failure.notARAF }

        guard let offset = header.bigEndianUInt32(at: jpegOffsetField),
              let length = header.bigEndianUInt32(at: jpegLengthField),
              length > 0
        else { throw Failure.malformedHeader }

        // Never trust header arithmetic against a corrupt or hostile file.
        let fileSize = try handle.seekToEnd()
        guard UInt64(offset) + UInt64(length) <= fileSize else { throw Failure.malformedHeader }

        try handle.seek(toOffset: UInt64(offset))
        guard let jpeg = try handle.read(upToCount: Int(length)),
              jpeg.count == Int(length)
        else { throw Failure.truncated }

        guard jpeg.starts(with: [0xFF, 0xD8]) else { throw Failure.notAJPEG }
        return jpeg
    }
}

private extension Data {
    /// Reads a big-endian UInt32 at a byte offset relative to the start of this Data.
    func bigEndianUInt32(at offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= count else { return nil }
        let base = startIndex + offset
        return self[base ..< base + 4].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
    }
}
