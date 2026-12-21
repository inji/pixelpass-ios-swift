import Foundation
import Compression
import zlib

class Zlib: Compression {

    // RFC 1950: the second header byte changes with the compression level, so check the header rules, not fixed bytes
    static func isZlibStream(_ data: Data) -> Bool {
        guard data.count >= Constants.headerSize else { return false }
        let cmf = Int(data[data.startIndex])
        let flg = Int(data[data.startIndex + 1])
        let usesPresetDictionary = flg & 0x20 != 0
        return cmf & 0x0F == 8 && cmf >> 4 <= 7 && !usesPresetDictionary && (cmf << 8 | flg) % 31 == 0
    }

    func decompress(_ data: Data) -> Data? {
        guard !data.isEmpty, let inputSize = uInt(exactly: data.count) else { return nil }

        var stream = z_stream()
        guard inflateInit_(&stream, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            return nil
        }
        defer { inflateEnd(&stream) }

        let chunkSize = 32 * 1024
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
        defer { buffer.deallocate() }

        return data.withUnsafeBytes { (input: UnsafeRawBufferPointer) -> Data? in
            stream.next_in = UnsafeMutablePointer(mutating: input.bindMemory(to: UInt8.self).baseAddress)
            stream.avail_in = inputSize
            var output = Data()

            while true {
                stream.next_out = buffer
                stream.avail_out = uInt(chunkSize)
                let status = inflate(&stream, Z_NO_FLUSH)
                guard status == Z_OK || status == Z_STREAM_END else { return nil }

                let count = chunkSize - Int(stream.avail_out)
                guard output.count + count <= Constants.maxDecompressionBufferSize else { return nil }
                output.append(buffer, count: count)

                // Reaching the end also confirms zlib verified the checksum.
                if status == Z_STREAM_END { return output }
            }
        }
    }

    func compress(data: Any) -> Data? {
        var sourceBuffer: [UInt8]

        if let stringData = data as? String {
                sourceBuffer = Array(stringData.utf8)
            } else {
                if let byteArrayData = data as? [UInt8] {
                    sourceBuffer = byteArrayData
                } else {
                    return nil
                }
            }
                
        let destinationBufferSize = sourceBuffer.count + (sourceBuffer.count / Constants.compressionRatioDenominator) + Constants.compressionOverhead
        let destinationBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: destinationBufferSize)
        defer {
            destinationBuffer.deallocate()
        }

        let compressedSize = compression_encode_buffer(destinationBuffer, destinationBufferSize,
                                                       &sourceBuffer, sourceBuffer.count,
                                                       nil,
                                                       COMPRESSION_ZLIB)
        if compressedSize == 0 {
            return nil
        }

        var compressedData = Data(Constants.compressionHeader)
        compressedData.append(Data(bytes: destinationBuffer, count: compressedSize))
        let checksum = Zlib.calculateAdler32(for: Data(sourceBuffer))
        var bigEndianChecksum = checksum.bigEndian
        compressedData.append(Data(bytes: &bigEndianChecksum, count:Constants.checksumSize))

        return compressedData
    }

    private static func calculateAdler32(for data: Data) -> UInt32 {
        var a: UInt32 = 1, b: UInt32 = 0
        for byte in data {
            a = (a + UInt32(byte)) % Constants.adlerBase
            b = (b + a) % Constants.adlerBase
        }

        return (b << 16) | a
    }
}
