import Foundation
import CryptoKit
import IDIACore
import IDIAFiles

/// A browser may provide document bytes, never a local path to read or write.
/// This implementation is shared by Native Messaging and SafariServices.
enum BrowserReview {
    typealias Object = [String: Any]
    static let maxFileBytes = 12 * 1024 * 1024
    static let maxOutputBytes = 16 * 1024 * 1024
    static func error(_ code: String) -> Object { ["ok": false, "code": code] }

    static func handle(_ message: Object) -> Object {
        guard let action = message["action"] as? String else { return error("request") }
        do {
            let extra = message["sessionTerms"] as? [String] ?? []
            guard extra.count <= 32, extra.allSatisfy({ !$0.isEmpty && $0.utf16.count <= 160 }) else {
                return error("request")
            }
            let terms = try RuleStore.enabledTerms() + extra
            switch action {
            case "ping":
                return ["ok": true, "version": "2.0.0", "rules": terms.count]
            case "text":
                guard let text = message["text"] as? String, text.utf16.count <= 200_000 else {
                    return error("size")
                }
                return list(ScannerEngine(terms: terms).scan(text), in: text)
            case "scan", "protect":
                guard let ext = message["ext"] as? String,
                      DocumentEngine.supportedExtensions.contains(ext),
                      let base64 = message["data"] as? String, base64.utf8.count <= maxFileBytes * 4 / 3,
                      let input = Data(base64Encoded: base64), !input.isEmpty, input.count <= maxFileBytes
                else { return error("format") }
                let file = try DocumentEngine.scan(data: input, filename: "review." + ext, terms: terms)
                guard file.findings.count <= 1500 else { return error("size") }
                // Verify that the reviewed content, order, ranges and enabled rules survived the second scan.
                var sha = SHA256()
                sha.update(data: input)
                sha.update(data: Data(ext.utf8))
                sha.update(data: try JSONEncoder().encode(terms.sorted()))
                sha.update(data: Data(file.text.utf8))
                for finding in file.findings {
                    sha.update(data: try JSONEncoder().encode([finding.kind, finding.value,
                        String(finding.range.location), String(finding.range.length)]))
                }
                let digest = Data(sha.finalize()).base64EncodedString()
                if action == "scan" {
                    var reply = list(file.findings, in: file.text)
                    reply["digest"] = digest
                    reply["warnings"] = file.warnings
                    #if !IDIA_SAFARI
                    reply["recoverySupported"] = RecoveryAttachment.supported.contains(file.outputExtension)
                    #endif
                    return reply
                }
                guard (message["digest"] as? String) == digest,
                      let indexes = message["selected"] as? [Int], Set(indexes).count == indexes.count,
                      indexes.allSatisfy({ file.findings.indices.contains($0) }) else { return error("changed") }
                let selected = indexes.map { file.findings[$0] }
                var result = try file.sanitized(selecting: Set(selected.map(\.id)))
                guard message["recovery"] == nil || message["recovery"] is Bool else { return error("request") }
                let recovery = message["recovery"] as? Bool ?? false
                if recovery {
                    #if IDIA_SAFARI
                    return error("recoveryFormat")
                    #else
                    guard RecoveryAttachment.supported.contains(file.outputExtension) else { return error("recoveryFormat") }
                    guard let filename = message["filename"] as? String, !filename.isEmpty, filename.utf8.count <= 1024,
                          !filename.contains("/"), !filename.contains("\\"), !filename.contains(":"),
                          filename.rangeOfCharacter(from: .controlCharacters) == nil,
                          (filename as NSString).pathExtension.lowercased() == ext else { return error("format") }
                    // Seal with the application's public key. The host does not retrieve private Keychain material.
                    let record = RecoveryRecord(filename: filename, original: file.originalData, selected: selected)
                    guard let blob = try? Recovery.sealForApp(record) else { return error("recoveryKey") }
                    result = try RecoveryAttachment.attach(blob, to: result, ext: file.outputExtension)
                    #endif
                }
                guard !result.isEmpty, result.count <= maxOutputBytes else { return error("size") }
                return ["ok": true, "ext": file.outputExtension, "data": result.base64EncodedString(), "recoveryIncluded": recovery]
            default: return error("request")
            }
        } catch {
            // No original text or paths in diagnostics to the browser.
            return self.error("blocked")
        }
    }

    private static func list(_ findings: [Finding], in text: String) -> Object {
        guard findings.count <= 1500 else { return error("size") }
        let source = text as NSString
        var result = [Object]()
        for item in findings {
            guard item.range.location >= 0, item.range.length > 0,
                  NSMaxRange(item.range) <= source.length,
                  source.substring(with: item.range) == item.value else { return error("blocked") }
            let preview = String(item.value.prefix(90)) + (item.value.count > 90 ? "…" : "")
            result.append(["kind": item.kind, "value": preview, "token": item.token,
                           "start": item.range.location, "length": item.range.length])
        }
        return ["ok": true, "findings": result]
    }
}
