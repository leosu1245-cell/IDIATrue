import Foundation
import IDIACore

/// Apply the same local scanner to both sides of a call. Unknown binary and
/// addressing fields cannot be edited without changing their meaning.
struct Filter {
    let scanner: ScannerEngine
    private(set) var count = 0
    private var nodes = 0
    private static let secretKeys: Set<String> = [
        "password", "passwd", "pwd", "passphrase", "secret", "apikey", "accesskey", "token", "authtoken",
        "accesstoken", "refreshtoken", "clientsecret", "privatekey", "authorization", "cookie", "setcookie",
        "xapikey", "apitoken", "xauthtoken", "proxyauthorization", "secretaccesskey", "sessionid",
        "bearer", "ssn", "creditcard", "cardnumber", "idnumber", "密码", "密碼", "身份证号", "身份證號"
    ]
    private static let opaqueKeys: Set<String> = ["blob", "base64", "binary", "filebytes", "imagedata", "b64json", "bytes"]

    init(_ scanner: ScannerEngine) { self.scanner = scanner }

    // If joining adjacent text parts would reveal a new identifier, no one part
    // is safe to forward independently. Reject instead of redistributing tokens.
    private mutating func checkBoundaries(_ parts: [String]) throws {
        guard parts.count > 1 else { return }
        guard parts.reduce(0, { $0 + $1.utf8.count }) <= 1_048_576 else { throw GateError.denied }
        var boundaries = [Int]()
        var offset = 0
        for part in parts.dropLast() {
            offset += part.utf16.count
            boundaries.append(offset)
        }
        var index = 0
        for hit in scanner.scan(parts.joined()) {
            while index < boundaries.count && boundaries[index] <= hit.range.location { index += 1 }
            if index < boundaries.count && boundaries[index] < NSMaxRange(hit.range) {
                count += 1
                throw GateError.denied
            }
        }
    }

    // Keys, addresses and cursors cannot safely be rewritten. Count the actual
    // hits before rejecting them so that the denial is visible in the audit.
    mutating func requireUnchanged(_ value: String) throws {
        let hits = scanner.scan(value)
        count += hits.count
        if !hits.isEmpty { throw GateError.denied }
    }

    mutating func text(_ value: String, depth: Int = 0) throws -> String {
        guard value.utf8.count <= 1_048_576, !value.contains("\0") else { throw GateError.denied }
        // A tool can serialize its structured output again into a text content
        // block. Inspect keys there as well, including escaped JSON sequences.
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if (trimmed.hasPrefix("{") || trimmed.hasPrefix("[")),
           let nested = try? JSONSerialization.jsonObject(with: Data(trimmed.utf8)) {
            let before = count
            let safe = try clean(nested, depth: depth + 1)
            if before != count {
                let bytes = try JSONSerialization.data(withJSONObject: safe, options: [.withoutEscapingSlashes, .sortedKeys])
                return String(decoding: bytes, as: UTF8.self)
            }
        }
        let findings = scanner.scan(value)
        count += findings.count
        guard count <= 10_000 else { throw GateError.denied }
        return redact(value, findings: findings)
    }

    mutating func clean(_ value: Any, depth: Int = 0, schema: Bool = false) throws -> Any {
        nodes += 1
        guard depth <= 32, nodes <= 20_000 else { throw GateError.denied }
        if let data = value as? Object {
            if !schema {
                if let type = data["type"] as? String, ["image", "audio", "video", "file", "binary"].contains(type.lowercased()) {
                    throw GateError.denied
                }
                if let encoding = data["encoding"] as? String, encoding.lowercased().hasPrefix("base64") { throw GateError.denied }
                if data["mimeType"] != nil && data["data"] != nil { throw GateError.denied }
            }
            var output = Object()
            for (key, element) in data {
                guard key.utf8.count <= 512 else { throw GateError.denied }
                try requireUnchanged(key)
                let normalized = key.lowercased().filter { $0.isLetter || $0.isNumber }
                if schema && ["examples", "default", "$comment"].contains(key) { continue }
                if schema && ["$ref", "$dynamicRef"].contains(key),
                   (element as? String)?.hasPrefix("#") != true { throw GateError.denied }
                if !schema, Self.opaqueKeys.contains(normalized) { throw GateError.denied }
                if !schema, Self.secretKeys.contains(normalized) {
                    count += 1
                    output[key] = "[IDIA_SECRET]"
                } else {
                    output[key] = try clean(element, depth: depth + 1, schema: schema)
                }
            }
            return output
        }
        if let array = value as? [Any] {
            try checkBoundaries(array.compactMap { item in
                if let string = item as? String { return string }
                return (item as? Object)?["text"] as? String
            })
            return try array.map { try clean($0, depth: depth + 1, schema: schema) }
        }
        if let string = value as? String {
            if string.lowercased().hasPrefix("data:") && string.lowercased().contains(";base64,") { throw GateError.denied }
            return try text(string, depth: depth)
        }
        if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
            let raw = number.stringValue
            let protected = try text(raw)
            if protected != raw { return protected }
        }
        return value
    }

    mutating func result(_ raw: Object, method: String, policy: Policy, uri: String?) throws -> Object {
        guard raw["resultType"] == nil || raw["resultType"] as? String == "complete" else { throw GateError.denied }
        var output = Object()
        switch method {
        case "tools/list":
            guard let tools = raw["tools"] as? [Object] else { throw GateError.invalid }
            var visible = [Object]()
            for item in tools {
                guard let name = item["name"] as? String, policy.permits(name), scanner.scan(name).isEmpty,
                      let shape = item["inputSchema"] as? Object, shape["type"] as? String == "object" else { continue }
                var tool: Object = ["name": name, "inputSchema": try clean(shape, schema: true)]
                if let description = item["description"] as? String { tool["description"] = try text(description) }
                if let title = item["title"] as? String { tool["title"] = try text(title) }
                visible.append(tool)
            }
            output["tools"] = visible
        case "tools/call":
            guard let parts = raw["content"] as? [Object] else { throw GateError.invalid }
            try checkBoundaries(parts.compactMap { $0["text"] as? String })
            output["content"] = try parts.map { part -> Object in
                guard part["type"] as? String == "text", let string = part["text"] as? String else { throw GateError.denied }
                return ["type": "text", "text": try clean(string)]
            }
            if let structured = raw["structuredContent"] as? Object { output["structuredContent"] = try clean(structured) }
            if let isError = raw["isError"] as? Bool { output["isError"] = isError }
        case "resources/list":
            guard let entries = raw["resources"] as? [Object] else { throw GateError.invalid }
            var visible = [Object]()
            for entry in entries {
                guard let reference = entry["uri"] as? String, policy.permitsURI(reference, scanner: scanner),
                      let name = entry["name"] as? String else { continue }
                var safe: Object = ["uri": reference, "name": try text(name)]
                if let description = entry["description"] as? String { safe["description"] = try text(description) }
                visible.append(safe)
            }
            output["resources"] = visible
        case "resources/read":
            guard let items = raw["contents"] as? [Object] else { throw GateError.invalid }
            try checkBoundaries(items.compactMap { $0["text"] as? String })
            output["contents"] = try items.map { item -> Object in
                guard let target = item["uri"] as? String, target == uri, policy.permitsURI(target, scanner: scanner),
                      let value = item["text"] as? String, item["blob"] == nil else { throw GateError.denied }
                return ["uri": target, "text": try clean(value), "mimeType": "text/plain"]
            }
        default: throw GateError.unsupported
        }
        if method.hasSuffix("/list"), let cursor = raw["nextCursor"] as? String {
            guard cursor.utf8.count <= 4096 else { throw GateError.denied }
            try requireUnchanged(cursor)
            output["nextCursor"] = cursor
        }
        return output
    }
}
