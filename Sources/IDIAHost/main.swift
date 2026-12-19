import Foundation

// Native messaging is local and length-prefixed, using host byte order.
// Only a single request is served. Large replies are split below the 1 MiB browser limit.
private let input = FileHandle.standardInput
private let output = FileHandle.standardOutput

private func readExactly(_ size: Int) throws -> Data {
    var buffer = Data()
    while buffer.count < size {
        guard let chunk = try input.read(upToCount: size - buffer.count), !chunk.isEmpty else {
            throw CocoaError(.fileReadCorruptFile)
        }
        buffer.append(chunk)
    }
    return buffer
}

private func send(_ data: Data) throws {
    var size = UInt32(data.count)
    try withUnsafeBytes(of: &size) { try output.write(contentsOf: Data($0)) }
    try output.write(contentsOf: data)
}

private func respond(_ object: [String: Any]) throws {
    let body = try JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes])
    let limit = 640 * 1024
    if body.count < limit {
        try send(body)
        return
    }
    for start in stride(from: 0, to: body.count, by: limit) {
        let end = min(body.count, start + limit)
        let part: [String: Any] = ["chunk": body[start..<end].base64EncodedString(), "done": end == body.count]
        try send(JSONSerialization.data(withJSONObject: part, options: [.withoutEscapingSlashes]))
    }
}

do {
    let count = Int(try readExactly(4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
    guard count > 0, count <= 22 * 1024 * 1024,
          let object = try JSONSerialization.jsonObject(with: readExactly(count)) as? [String: Any]
    else { throw CocoaError(.fileReadCorruptFile) }
    try respond(BrowserReview.handle(object))
} catch {
    try? respond(BrowserReview.error("request"))
}
