import Foundation
import zlib

/// Read and rebuild Office ZIPs in memory. No archive path is ever used as a filesystem path.
/// ZIP64, encrypted members, links and ambiguous directory entries are deliberately unsupported.
struct OfficeArchive: Sendable {
    struct Entry: Sendable {
        let name: String
        var data: Data
    }
    var entries: [Entry]

    init(entries: [Entry]) { self.entries = entries }

    init(_ input: Data) throws {
        // Data slices can retain their parent buffer’s non-zero collection indices.
        let bytes = input.startIndex == 0 ? input : Data(input)
        let bad = DocumentError.unsafeArchive
        guard bytes.count >= 22 else { throw bad }
        let limit = max(bytes.count - 22 - 65_535, 0)
        guard let end = stride(from: bytes.count - 22, through: limit, by: -1).first(where: {
            bytes.u32($0) == 0x06054b50 && $0 + 22 + bytes.u16($0 + 20) == bytes.count
        }), bytes.u32(end + 4) == 0, bytes.u16(end + 8) == bytes.u16(end + 10) else { throw bad }
        var pos = bytes.u32(end + 16)
        let count = bytes.u16(end + 10)
        guard count > 0, count <= 10_000, pos + bytes.u32(end + 12) == end else { throw bad }
        let directoryStart = pos
        var total = 0
        var names = Set<String>()
        var offsets = Set<Int>()
        entries = []
        for _ in 0..<count {
            try Task.checkCancellation()
            guard pos + 46 <= end, bytes.u32(pos) == 0x02014b50 else { throw bad }
            let flags = bytes.u16(pos + 8), method = bytes.u16(pos + 10)
            let crc = bytes.u32(pos + 16), packed = bytes.u32(pos + 20), size = bytes.u32(pos + 24)
            let nameLength = bytes.u16(pos + 28), extra = bytes.u16(pos + 30), note = bytes.u16(pos + 32)
            let fileType = bytes.u16(pos + 40) & 0xf000
            let local = bytes.u32(pos + 42)
            total += size
            guard total <= 500 * 1024 * 1024, packed <= bytes.count,
                  method == 8 || method == 0, flags & ~0x080e == 0, bytes.u16(pos + 34) == 0,
                  [0, 0x8000, 0x4000].contains(fileType), nameLength > 0, nameLength <= 1024,
                  pos + 46 + nameLength + extra + note <= end,
                  let name = String(data: bytes[(pos + 46)..<(pos + 46 + nameLength)], encoding: .utf8),
                  !name.contains("\\"), !name.contains(":"), !name.hasPrefix("/"), !name.contains("//"),
                  name.rangeOfCharacter(from: .controlCharacters) == nil,
                  !name.split(separator: "/").contains(where: { $0 == ".." || $0 == "." }),
                  names.insert(name.lowercased()).inserted, offsets.insert(local).inserted,
                  local + 30 + nameLength <= directoryStart, bytes.u32(local) == 0x04034b50,
                  bytes.u16(local + 6) == flags, bytes.u16(local + 8) == method,
                  bytes.u16(local + 26) == nameLength,
                  bytes[(local + 30)..<(local + 30 + nameLength)] == bytes[(pos + 46)..<(pos + 46 + nameLength)]
            else { throw bad }
            if flags & 8 == 0 {
                guard bytes.u32(local + 14) == crc, bytes.u32(local + 18) == packed,
                      bytes.u32(local + 22) == size else { throw bad }
            }
            let start = local + 30 + nameLength + bytes.u16(local + 28)
            guard start + packed <= directoryStart else { throw bad }
            let payload = bytes.subdata(in: start..<(start + packed))
            let unpacked = try method == 0 ? payload : payload.inflateRaw(size: size)
            guard unpacked.count == size, unpacked.checksum == crc else { throw bad }
            if name.hasSuffix("/") {
                guard size == 0 else { throw bad }
            } else {
                guard fileType != 0x4000 else { throw bad }
                entries.append(Entry(name: name, data: unpacked))
            }
            pos += 46 + nameLength + extra + note
        }
        guard pos == end else { throw bad }
    }

    func encoded() throws -> Data {
        var output = Data(), directory = Data()
        var total = 0
        for entry in entries {
            try Task.checkCancellation()
            let name = Data(entry.name.utf8), bytes = entry.data
            total += bytes.count
            guard total <= 500 * 1024 * 1024 else { throw DocumentError.tooLarge }
            let compressed = try bytes.deflateRaw()
            let packed = compressed.count < bytes.count ? compressed : bytes
            var common = Data()
            common.put16(20)
            common.put16(0x0800)
            common.put16(packed.count < bytes.count ? 8 : 0)
            common.put16(0)
            common.put16(33) // 1980-01-01
            common.put32(bytes.checksum)
            common.put32(packed.count)
            common.put32(bytes.count)
            common.put16(name.count)
            common.put16(0)
            directory.put32(0x02014b50)
            directory.put16(20)
            directory.append(common)
            directory.append(Data(count: 10))
            directory.put32(output.count)
            directory.append(name)
            output.put32(0x04034b50)
            output.append(common)
            output.append(name)
            output.append(packed)
        }
        let offset = output.count
        output.append(directory)
        output.put32(0x06054b50)
        output.put32(0)
        output.put16(entries.count)
        output.put16(entries.count)
        output.put32(directory.count)
        output.put32(offset)
        output.put16(0)
        return output
    }
}

private extension Data {
    func u16(_ offset: Int) -> Int {
        withUnsafeBytes { Int(UInt16(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt16.self))) }
    }
    func u32(_ offset: Int) -> Int {
        withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self))) }
    }
    mutating func put16(_ value: Int) {
        Swift.withUnsafeBytes(of: UInt16(value).littleEndian) { append(contentsOf: $0) }
    }
    mutating func put32(_ value: Int) {
        Swift.withUnsafeBytes(of: UInt32(value).littleEndian) { append(contentsOf: $0) }
    }
    var checksum: Int {
        withUnsafeBytes { Int(crc32(0, $0.bindMemory(to: Bytef.self).baseAddress, uInt(count))) }
    }
    func inflateRaw(size: Int) throws -> Data {
        var stream = z_stream()
        guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK
        else { throw DocumentError.unsafeArchive }
        defer { inflateEnd(&stream) }
        var result = Data(count: size + 1)
        let status = withUnsafeBytes { input in
            result.withUnsafeMutableBytes { output in
                stream.next_in = UnsafeMutablePointer(mutating: input.bindMemory(to: Bytef.self).baseAddress)
                stream.avail_in = uInt(input.count)
                stream.next_out = output.bindMemory(to: Bytef.self).baseAddress
                stream.avail_out = uInt(output.count)
                return inflate(&stream, Z_FINISH)
            }
        }
        guard status == Z_STREAM_END, stream.total_out == size, stream.avail_in == 0 else {
            throw DocumentError.unsafeArchive
        }
        result.removeLast()
        return result
    }
    func deflateRaw() throws -> Data {
        if isEmpty { return Data() }
        var stream = z_stream()
        guard deflateInit2_(&stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY,
                            ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw DocumentError.unsafeArchive }
        defer { deflateEnd(&stream) }
        var result = Data(count: Int(deflateBound(&stream, uLong(count))))
        let status = withUnsafeBytes { input in
            result.withUnsafeMutableBytes { output in
                stream.next_in = UnsafeMutablePointer(mutating: input.bindMemory(to: Bytef.self).baseAddress)
                stream.avail_in = uInt(input.count)
                stream.next_out = output.bindMemory(to: Bytef.self).baseAddress
                stream.avail_out = uInt(output.count)
                return deflate(&stream, Z_FINISH)
            }
        }
        guard status == Z_STREAM_END else { throw DocumentError.unsafeArchive }
        result.count = Int(stream.total_out)
        return result
    }
}
