import Foundation
import Darwin

// A frame is always a single newline-terminated JSON-RPC object.
private let limit = 4 * 1_048_576

final class Reader {
    private var buffer = Data()
    let fd: Int32
    init(_ input: FileHandle) { fd = input.fileDescriptor }

    func consume(_ handler: (Data) throws -> Void) throws -> Bool {
        var bytes = [UInt8](repeating: 0, count: 16_384)
        let n = Darwin.read(fd, &bytes, bytes.count)
        if n < 0 && (errno == EINTR || errno == EAGAIN) { return true }
        guard n >= 0 else { throw GateError.transport }
        if n == 0 { return false }
        var offset = 0
        for i in 0..<n where bytes[i] == 10 {
            buffer.append(contentsOf: bytes[offset..<i])
            guard buffer.count <= limit else { throw GateError.transport }
            try handler(buffer)
            buffer.removeAll(keepingCapacity: true)
            offset = i + 1
        }
        buffer.append(contentsOf: bytes[offset..<n])
        guard buffer.count <= limit else { throw GateError.transport }
        return true
    }
}

func sendFrame(_ object: Object, to fd: Int32 = STDOUT_FILENO) throws {
    var bytes = try JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes])
    guard bytes.count <= limit else { throw GateError.transport }
    bytes.append(10)
    let deadline = ProcessInfo.processInfo.systemUptime + 10
    try bytes.withUnsafeBytes { buffer in
        var sent = 0
        while sent < buffer.count {
            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            guard remaining > 0 else { throw GateError.transport }
            var descriptor = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
            let result = poll(&descriptor, 1, Int32(remaining * 1000))
            if result < 0 && errno == EINTR { continue }
            guard result > 0, descriptor.revents & Int16(POLLOUT) != 0 else { throw GateError.transport }
            // Keep writes below PIPE_BUF to avoid blocking on a stalled peer.
            let count = Darwin.write(fd, buffer.baseAddress?.advanced(by: sent), min(512, buffer.count - sent))
            if count < 0 && (errno == EINTR || errno == EAGAIN) { continue }
            guard count > 0 else { throw GateError.transport }
            sent += count
        }
    }
}

final class Downstream {
    let process = Process()
    private let sender = Pipe(), receiver = Pipe()
    let lines: Reader

    init(_ policy: Policy) throws {
        lines = Reader(receiver.fileHandleForReading)
        process.executableURL = URL(fileURLWithPath: policy.server[0])
        process.arguments = Array(policy.server.dropFirst())
        let source = ProcessInfo.processInfo.environment
        var env = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin", "LANG": "en_US.UTF-8"]
        for key in policy.passEnv { env[key] = source[key] }
        process.environment = env
        process.currentDirectoryURL = URL(fileURLWithPath: "/", isDirectory: true)
        process.standardInput = sender
        process.standardOutput = receiver
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    func send(_ object: Object) throws { try sendFrame(object, to: sender.fileHandleForWriting.fileDescriptor) }

    func shutdown() {
        try? sender.fileHandleForWriting.close()
        for _ in 0..<20 where process.isRunning { usleep(10_000) }
        if process.isRunning { process.terminate() }
        for _ in 0..<20 where process.isRunning { usleep(10_000) }
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
    }
}

func parse(_ bytes: Data) -> Object? {
    guard String(data: bytes, encoding: .utf8) != nil else { return nil }
    return (try? JSONSerialization.jsonObject(with: bytes)) as? Object
}

func validID(_ id: Any?) -> Bool {
    if let text = id as? String { return text.utf8.count <= 512 }
    guard let number = id as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return false }
    return Int64(number.stringValue) != nil
}

func failure(_ id: Any, _ code: Int, _ message: String, data: Object? = nil) -> Object {
    var error: Object = ["code": code, "message": message]
    if let data { error["data"] = data }
    return ["jsonrpc": "2.0", "id": id, "error": error]
}
