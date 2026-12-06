import Foundation
import SystemConfiguration

struct SystemProxySnapshot: Equatable, Sendable {
    var socksHost: String?
    var socksPort: Int?
    var httpHost: String?
    var httpPort: Int?
    var isSocksEnabled: Bool
    var isHttpEnabled: Bool

    init(
        socksHost: String? = nil,
        socksPort: Int? = nil,
        httpHost: String? = nil,
        httpPort: Int? = nil,
        isSocksEnabled: Bool = false,
        isHttpEnabled: Bool = false
    ) {
        self.socksHost = socksHost
        self.socksPort = socksPort
        self.httpHost = httpHost
        self.httpPort = httpPort
        self.isSocksEnabled = isSocksEnabled
        self.isHttpEnabled = isHttpEnabled
    }

    var hasHttpOnlyWarning: Bool {
        isHttpEnabled && !isSocksEnabled
    }

    var resolved: (host: String, hookPort: Int, envScheme: String, envPort: Int)? {
        guard isSocksEnabled,
              let rawHost = socksHost?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawHost.isEmpty,
              let sPort = socksPort,
              (1...65535).contains(sPort) else {
            return nil
        }

        let normalizedHost = rawHost.caseInsensitiveCompare("localhost") == .orderedSame
            ? "127.0.0.1"
            : rawHost

        if isHttpEnabled, let hPort = httpPort, (1...65535).contains(hPort) {
            return (host: normalizedHost, hookPort: sPort, envScheme: "http", envPort: hPort)
        }

        return (host: normalizedHost, hookPort: sPort, envScheme: "socks5", envPort: sPort)
    }
}

struct ShellProxyConflict: Identifiable, Equatable, Sendable {
    let filePath: String
    let lineNumber: Int
    let variableName: String
    let rawValue: String

    var id: String {
        "\(filePath):\(lineNumber):\(variableName)"
    }
}

enum SystemProxyReader {
    private static let shellRCFiles = [
        ".zshrc",
        ".zprofile",
        ".bashrc",
        ".bash_profile",
    ]

    private static let conflictVariableNames = [
        "HTTP_PROXY",
        "HTTPS_PROXY",
        "ALL_PROXY",
        "http_proxy",
        "https_proxy",
        "all_proxy",
    ]

    static func readCurrent() -> SystemProxySnapshot {
        guard let proxies = SCDynamicStoreCopyProxies(nil) as? [String: Any] else {
            return SystemProxySnapshot()
        }
        return parse(proxiesDictionary: proxies)
    }

    static func parse(proxiesDictionary proxies: [String: Any]) -> SystemProxySnapshot {
        let socksEnabled = boolValue(proxies[kSCPropNetProxiesSOCKSEnable as String])
        let socksHost = trimmedNonEmptyString(proxies[kSCPropNetProxiesSOCKSProxy as String])
        let socksPort = intValue(proxies[kSCPropNetProxiesSOCKSPort as String])

        let httpDirectEnabled = boolValue(proxies[kSCPropNetProxiesHTTPEnable as String])
        let httpsFallbackEnabled = boolValue(proxies[kSCPropNetProxiesHTTPSEnable as String])

        let httpEnabled: Bool
        let httpHost: String?
        let httpPort: Int?

        if httpDirectEnabled {
            httpEnabled = true
            httpHost = trimmedNonEmptyString(proxies[kSCPropNetProxiesHTTPProxy as String])
            httpPort = intValue(proxies[kSCPropNetProxiesHTTPPort as String])
        } else if httpsFallbackEnabled {
            httpEnabled = true
            httpHost = trimmedNonEmptyString(proxies[kSCPropNetProxiesHTTPSProxy as String])
            httpPort = intValue(proxies[kSCPropNetProxiesHTTPSPort as String])
        } else {
            httpEnabled = false
            httpHost = trimmedNonEmptyString(proxies[kSCPropNetProxiesHTTPProxy as String])
                ?? trimmedNonEmptyString(proxies[kSCPropNetProxiesHTTPSProxy as String])
            httpPort = intValue(proxies[kSCPropNetProxiesHTTPPort as String])
                ?? intValue(proxies[kSCPropNetProxiesHTTPSPort as String])
        }

        return SystemProxySnapshot(
            socksHost: socksHost,
            socksPort: socksPort,
            httpHost: httpHost,
            httpPort: httpPort,
            isSocksEnabled: socksEnabled,
            isHttpEnabled: httpEnabled
        )
    }

    static func detectShellProxyConflicts(
        homeDir: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [ShellProxyConflict] {
        var conflicts: [ShellProxyConflict] = []

        for fileName in shellRCFiles {
            let fileURL = homeDir.appendingPathComponent(fileName)
            guard let content = try? String(contentsOf: fileURL, encoding: .utf8) else {
                continue
            }

            let lines = content.components(separatedBy: .newlines)
            for (index, line) in lines.enumerated() {
                if let match = parseConflictLine(line) {
                    conflicts.append(
                        ShellProxyConflict(
                            filePath: fileURL.path,
                            lineNumber: index + 1,
                            variableName: match.variableName,
                            rawValue: match.rawValue
                        )
                    )
                }
            }
        }

        return conflicts
    }

    private static func parseConflictLine(_ line: String) -> (variableName: String, rawValue: String)? {
        var trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else {
            return nil
        }

        if trimmed.hasPrefix("export") {
            let afterExport = trimmed.dropFirst("export".count)
            guard let first = afterExport.first, first.isWhitespace else {
                return nil
            }
            trimmed = String(afterExport).trimmingCharacters(in: .whitespaces)
        }

        for name in conflictVariableNames {
            let prefix = "\(name)="
            guard trimmed.hasPrefix(prefix) else {
                continue
            }

            let rhsRaw = String(trimmed.dropFirst(prefix.count))
            let cleaned = stripInlineShellComment(rhsRaw).trimmingCharacters(in: .whitespaces)
            let unquoted = stripMatchingQuotes(cleaned)
            guard !unquoted.isEmpty else {
                return nil
            }
            return (variableName: name, rawValue: cleaned)
        }

        return nil
    }

    private static func stripInlineShellComment(_ text: String) -> String {
        var inSingleQuote = false
        var inDoubleQuote = false
        var escaped = false

        for idx in text.indices {
            let ch = text[idx]
            if escaped {
                escaped = false
                continue
            }
            if ch == "\\" && !inSingleQuote {
                escaped = true
                continue
            }
            if ch == "'" && !inDoubleQuote {
                inSingleQuote.toggle()
            } else if ch == "\"" && !inSingleQuote {
                inDoubleQuote.toggle()
            } else if ch == "#" && !inSingleQuote && !inDoubleQuote {
                return String(text[..<idx])
            }
        }

        return text
    }

    private static func stripMatchingQuotes(_ text: String) -> String {
        guard text.count >= 2 else { return text }
        if (text.hasPrefix("\"") && text.hasSuffix("\"")) ||
            (text.hasPrefix("'") && text.hasSuffix("'")) {
            return String(text.dropFirst().dropLast())
        }
        return text
    }

    private static func boolValue(_ raw: Any?) -> Bool {
        if let number = raw as? NSNumber {
            return number.intValue != 0
        }
        if let boolVal = raw as? Bool {
            return boolVal
        }
        return false
    }

    private static func intValue(_ raw: Any?) -> Int? {
        if let intVal = raw as? Int {
            return intVal
        }
        if let number = raw as? NSNumber {
            return number.intValue
        }
        return nil
    }

    private static func trimmedNonEmptyString(_ raw: Any?) -> String? {
        guard let str = raw as? String else { return nil }
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
