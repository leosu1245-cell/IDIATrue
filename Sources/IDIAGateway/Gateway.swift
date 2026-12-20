import Foundation
import IDIACore

private let modernVersion = "2026-07-28"
private let legacyVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
// Keep the machine identifier used by existing clients. The title is the display name.
private let info = ["name": "IDIA", "title": "IORA", "version": "2.0"]
private let versionKey = "io.modelcontextprotocol/protocolVersion"
private let clientCapabilitiesKey = "io.modelcontextprotocol/clientCapabilities"
private let localMeta: Object = [versionKey: modernVersion, clientCapabilitiesKey: Object(), "io.modelcontextprotocol/clientInfo": info]

private struct Request {
    let id: Any
    let method: String
    let modern: Bool
    var tool = ""
    var uri: String?
    let deadline = ProcessInfo.processInfo.systemUptime + 60

    func reply(_ result: Object) throws {
        var safe = result
        if modern {
            safe["resultType"] = "complete"
            safe["_meta"] = ["io.modelcontextprotocol/serverInfo": info]
        }
        try sendFrame(["jsonrpc": "2.0", "id": id, "result": safe])
    }
}

final class Gateway {
    private let policy: Policy
    private let ui: GuardInteraction
    private let audit: Audit
    private let folder: LocalFolder?
    private let client = Reader(.standardInput)
    private let child: Downstream?
    private var requests = [Int: Request]()
    private var nextID = 0
    private enum Stage { case new, initializing, initialized, ready }
    private var stage = Stage.new

    init(_ policy: Policy, ui: GuardInteraction = .desktop) throws {
        self.ui = ui
        self.policy = policy
        audit = try Audit(policy.audit)
        folder = try policy.root.map(LocalFolder.init)
        _ = try RuleStore.enabledTerms()
        child = policy.server.isEmpty ? nil : try Downstream(policy)
    }

    private func scanner() throws -> ScannerEngine {
        ScannerEngine(terms: try RuleStore.enabledTerms() + policy.terms)
    }

    private func capabilities(_ advertised: Object?) -> Object {
        var result = Object()
        if advertised == nil || advertised?["tools"] != nil { result["tools"] = Object() }
        if !policy.prefixes.isEmpty, advertised?["resources"] != nil { result["resources"] = Object() }
        return result
    }

    private func handshake(_ request: Request, version: String, advertised: Object? = nil) throws {
        if request.modern {
            try request.reply(["supportedVersions": [modernVersion], "capabilities": capabilities(advertised), "ttlMs": 0])
        } else {
            stage = .initialized
            try request.reply(["protocolVersion": version, "serverInfo": info, "capabilities": capabilities(advertised)])
        }
    }

    private func toolList() -> [Object] {
        func descriptor(_ name: String, _ argument: String, _ description: String) -> Object {
            let schema: Object = ["type": "object", "properties": [argument: ["type": "string"]],
                                  "required": [argument], "additionalProperties": false]
            return ["name": name, "description": description, "inputSchema": schema, "annotations": ["readOnlyHint": true]]
        }
        var list = [descriptor("idia_redact", "text", "Redact sensitive text locally before forwarding it elsewhere.")]
        if folder != nil {
            list.append(descriptor("idia_read_file", "path", "Read a UTF-8 file in the approved folder. Relative path only. Sensitive matches are redacted locally."))
        }
        return list.filter { policy.permits($0["name"] as? String ?? "") }
    }

    private func local(_ request: Request, _ arguments: Object, inspection: inout Inspection?) throws {
        guard arguments.count == 1, let input = inspection else { throw GateError.invalid }
        let sanitized: String
        switch request.tool {
        case "idia_redact":
            guard let text = arguments["text"] as? String else { throw GateError.invalid }
            sanitized = text // already authorized and redacted on the request side
        case "idia_read_file":
            guard let path = arguments["path"] as? String, let folder else { throw GateError.denied }
            let contents = try folder.read(path)
            let output = try Inspection(scanner(), response: true)
            inspection = output
            sanitized = try output.filter.text(contents)
            try output.authorize(method: request.method, tool: request.tool, sanitized: ["text": sanitized],
                                 policy: policy, audit: audit, ui: ui)
        default: throw GateError.denied
        }
        let count = inspection?.count ?? input.count
        try audit.record(request.method, request.tool, count > 0 ? "sanitize" : "allow", count,
                         response: inspection?.response ?? false)
        try request.reply(["content": [["type": "text", "text": sanitized]]])
    }

    private func forward(_ request: Request, params: Object) throws {
        guard let child, requests.count < 16 else { throw GateError.denied }
        nextID += 1
        requests[nextID] = request
        var safe = params
        if request.modern { safe["_meta"] = localMeta }
        try child.send(["jsonrpc": "2.0", "id": nextID, "method": request.method, "params": safe])
    }

    private func notification(_ method: String, _ params: Object) throws {
        if method == "notifications/initialized", stage == .initialized {
            stage = .ready
            try child?.send(["jsonrpc": "2.0", "method": method])
        } else if method == "notifications/cancelled", validID(params["requestId"]),
                  let id = params["requestId"] as? AnyHashable,
                  let (key, request) = requests.first(where: { $0.value.id as? AnyHashable == id }), request.method != "initialize" {
            requests.removeValue(forKey: key)
            var safe: Object = ["requestId": key]
            if request.modern { safe["_meta"] = localMeta }
            try child?.send(["jsonrpc": "2.0", "method": method, "params": safe])
        }
        // Client notifications may otherwise carry unreviewed data. Drop them.
    }

    private func receiveClient(_ bytes: Data) throws {
        guard let frame = parse(bytes) else { try sendFrame(failure(NSNull(), -32700, "Malformed JSON")); return }
        guard frame["jsonrpc"] as? String == "2.0", let method = frame["method"] as? String,
              frame["result"] == nil, frame["error"] == nil else {
            try sendFrame(failure(NSNull(), -32600, "Invalid request")); return
        }
        let params = frame["params"] as? Object ?? [:]
        guard let id = frame["id"] else { try notification(method, params); return }
        guard validID(id), !requests.values.contains(where: { $0.id as? AnyHashable == id as? AnyHashable }) else {
            try sendFrame(failure(NSNull(), -32600, "Invalid or duplicate request ID")); return
        }
        let meta = params["_meta"] as? Object
        let modern = meta?[versionKey] != nil
        var request = Request(id: id, method: method, modern: modern)
        var inspection: Inspection?
        defer { inspection?.notify(ui) }
        do {
            guard frame["params"] == nil || frame["params"] is Object else { throw GateError.invalid }
            if modern {
                guard let requested = meta?[versionKey] as? String, meta?[clientCapabilitiesKey] is Object else { throw GateError.invalid }
                if requested != modernVersion {
                    try sendFrame(failure(id, -32022, "Unsupported protocol version",
                                          data: ["supported": [modernVersion] + legacyVersions, "requested": requested]))
                    return
                }
            }
            if method == "ping" { try request.reply([:]); return }
            if method == "server/discover" {
                guard modern else { throw GateError.invalid }
                if child == nil { try handshake(request, version: modernVersion) }
                else { try forward(request, params: [:]) }
                return
            }
            if method == "initialize" {
                guard !modern, stage == .new, let proposed = params["protocolVersion"] as? String else { throw GateError.invalid }
                let version = legacyVersions.contains(proposed) ? proposed : legacyVersions[0]
                if child == nil { try handshake(request, version: version) }
                else {
                    try forward(request, params: ["protocolVersion": version, "clientInfo": info, "capabilities": Object()])
                    stage = .initializing
                }
                return
            }
            guard modern || stage == .ready else { throw GateError.invalid }
            let engine = try scanner()
            let input = try Inspection(engine, response: false)
            inspection = input
            var safe = Object()
            switch method {
            case "tools/list", "resources/list":
                if method == "resources/list" && policy.prefixes.isEmpty { throw GateError.denied }
                if let cursor = params["cursor"] {
                    guard let text = cursor as? String, text.utf8.count <= 4096 else { throw GateError.denied }
                    try input.filter.requireUnchanged(text)
                    safe["cursor"] = text
                }
                if child == nil { try request.reply(["tools": toolList()]); return }
            case "resources/read":
                guard let uri = params["uri"] as? String, uri.utf8.count <= 4096 else { throw GateError.denied }
                try input.filter.requireUnchanged(uri)
                guard policy.permitsURI(uri, scanner: engine) else { throw GateError.denied }
                request.uri = uri
                safe["uri"] = uri
            case "tools/call":
                guard let name = params["name"] as? String, policy.permits(name) else { throw GateError.denied }
                if child != nil { try input.filter.requireUnchanged(name) }
                request.tool = name
                guard params["arguments"] == nil || params["arguments"] is Object else { throw GateError.invalid }
                let arguments = params["arguments"] as? Object ?? [:]
                let clean: Object
                if child == nil {
                    let field = name == "idia_redact" ? "text" : "path"
                    guard arguments.count == 1, let value = arguments[field] as? String else { throw GateError.invalid }
                    clean = [field: try input.filter.text(value)]
                } else {
                    guard let safeArguments = try input.filter.clean(arguments) as? Object else { throw GateError.denied }
                    clean = safeArguments
                }
                if child == nil && name == "idia_read_file" && input.count != 0 { throw GateError.denied }
                try input.authorize(method: method, tool: name, sanitized: clean, policy: policy, audit: audit, ui: ui)
                safe = ["name": name, "arguments": clean]
                if child == nil {
                    try local(request, clean, inspection: &inspection)
                    return
                }
            default: throw GateError.unsupported
            }
            try audit.record(method, request.tool, input.count > 0 ? "sanitize" : "allow", input.count)
            try forward(request, params: safe)
        } catch GateError.transport { throw GateError.transport }
          catch GateError.audit { throw GateError.audit }
          catch {
            try audit.record(method, request.tool, "deny", inspection?.count ?? 0, response: inspection?.response ?? false)
            switch error {
            case GateError.unsupported: try sendFrame(failure(id, -32601, "Method not available through IORA"))
            case GateError.invalid: try sendFrame(failure(id, -32602, "Invalid parameters or handshake"))
            default: try sendFrame(failure(id, -33001, "Blocked by IORA. Check policy, file scope, or content type."))
            }
        }
    }

    private func receiveChild(_ bytes: Data) throws {
        guard let frame = parse(bytes), frame["jsonrpc"] as? String == "2.0" else { throw GateError.transport }
        if frame["method"] != nil {
            // No roots, elicitation, sampling or server-originated requests; suppress narrative notifications.
            if let id = frame["id"], validID(id) {
                try child?.send(failure(id, -32601, "Server requests not permitted by IORA"))
            }
            return
        }
        guard validID(frame["id"]), let key = frame["id"] as? Int else { throw GateError.transport }
        guard let request = requests.removeValue(forKey: key) else { return } // cancelled or stale
        if frame["error"] != nil {
            if request.method == "initialize" { stage = .new }
            try audit.record(request.method, request.tool, "error", response: true)
            try sendFrame(failure(request.id, request.method == "server/discover" ? -32601 : -33002,
                                  "Downstream request failed. Error details withheld by IORA."))
            return
        }
        guard let raw = frame["result"] as? Object else { throw GateError.transport }
        var inspection: Inspection?
        defer { inspection?.notify(ui) }
        do {
            if request.method == "initialize" || request.method == "server/discover" {
                guard let capabilities = raw["capabilities"] as? Object else { throw GateError.invalid }
                if request.modern {
                    guard (raw["supportedVersions"] as? [String])?.contains(modernVersion) == true else { throw GateError.invalid }
                    try handshake(request, version: modernVersion, advertised: capabilities)
                } else {
                    guard let version = raw["protocolVersion"] as? String, legacyVersions.contains(version) else { throw GateError.invalid }
                    try handshake(request, version: version, advertised: capabilities)
                }
                return
            }
            let output = try Inspection(scanner(), response: true)
            inspection = output
            let result = try output.filter.result(raw, method: request.method, policy: policy, uri: request.uri)
            try output.authorize(method: request.method, tool: request.tool, sanitized: result,
                                 policy: policy, audit: audit, ui: ui)
            try audit.record(request.method, request.tool, output.count > 0 ? "sanitize" : "allow", output.count, response: true)
            try request.reply(result)
        } catch GateError.transport { throw GateError.transport }
          catch GateError.audit { throw GateError.audit }
          catch {
            if request.method == "initialize" { stage = .new }
            try audit.record(request.method, request.tool, "deny", inspection?.count ?? 0, response: true)
            try sendFrame(failure(request.id, -33003, "IORA blocked an uninspectable or out-of-scope result."))
        }
    }

    func run() throws {
        defer { child?.shutdown() }
        while true {
            if requests.values.contains(where: { $0.deadline < ProcessInfo.processInfo.systemUptime }) {
                for pending in requests.values {
                    try audit.record(pending.method, pending.tool, "error", response: true)
                    try sendFrame(failure(pending.id, -33004, "Downstream timeout. The operation may have started."))
                }
                throw GateError.transport
            }
            var readers = [pollfd(fd: client.fd, events: Int16(POLLIN), revents: 0)]
            if let child { readers.append(pollfd(fd: child.lines.fd, events: Int16(POLLIN), revents: 0)) }
            let n = poll(&readers, nfds_t(readers.count), requests.isEmpty ? -1 : 500)
            if n < 0 && errno == EINTR { continue }
            guard n >= 0 else { throw GateError.transport }
            if readers[0].revents != 0, try !client.consume(receiveClient) { return }
            if let child, readers[1].revents != 0, try !child.lines.consume(receiveChild) { throw GateError.transport }
        }
    }
}
