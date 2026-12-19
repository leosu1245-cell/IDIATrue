import Foundation
import Darwin

signal(SIGPIPE, SIG_IGN)
let args = Array(CommandLine.arguments.dropFirst())
if args == ["--help"] || args == ["-h"] {
    print(usage)
    exit(0)
}
do {
    let gateway = try Gateway(Policy(args))
    try gateway.run()
} catch {
    // Never print arguments, paths, server stderr, arbitrary errors or untrusted JSON.
    let reason: String
    switch error {
    case GateError.audit: reason = "Cannot write private audit log. Check the path and owner-only permissions."
    case GateError.transport: reason = "Transport closed or message size limit exceeded."
    default: reason = "Invalid policy, local rules, folder or server. Run idia-mcp --help."
    }
    FileHandle.standardError.write(Data("IDIA: \(reason)\n".utf8))
    exit(1)
}
