import Foundation

enum PrivacyMasker {
    /// Deterministically masks an email address while retaining domain hints (e.g., `a***@g***.com`).
    static func maskEmail(_ email: String) -> String {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let parts = trimmed.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else {
            return maskToken(trimmed)
        }
        let local = String(parts[0])
        let domain = String(parts[1])
        let maskedLocal = maskToken(local)
        let domainParts = domain.split(separator: ".", omittingEmptySubsequences: false)
        let maskedDomain: String
        if domainParts.count >= 2 {
            let head = maskToken(String(domainParts[0]))
            let tail = domainParts.dropFirst().joined(separator: ".")
            maskedDomain = "\(head).\(tail)"
        } else {
            maskedDomain = maskToken(domain)
        }
        return "\(maskedLocal)@\(maskedDomain)"
    }

    /// Deterministically masks a user display name (e.g., `J*** D***`).
    static func maskName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let words = trimmed.split(whereSeparator: { $0.isWhitespace })
        if words.count > 1 {
            return words.map { maskToken(String($0)) }.joined(separator: " ")
        }
        return maskToken(trimmed)
    }

    /// Deterministically masks a project or workspace name using a stable short hash label.
    static func maskProject(_ project: String) -> String {
        let trimmed = project.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return "Project-\(stableShortHash(trimmed))"
    }

    /// Deterministically masks a session title using a stable short hash label.
    static func maskSessionTitle(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return "Session-\(stableShortHash(trimmed))"
    }

    /// Deterministically masks user home directories and `/Users/<name>` segments in file paths.
    static func maskPath(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        var result = trimmed
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let normalizedHome = home.hasSuffix("/") ? String(home.dropLast()) : home
        if !normalizedHome.isEmpty && result.hasPrefix(normalizedHome) {
            result = "~" + String(result.dropFirst(normalizedHome.count))
        }
        result = result.replacingOccurrences(
            of: #"/Users/[^/]+"#,
            with: "/Users/***",
            options: .regularExpression
        )
        result = result.replacingOccurrences(
            of: #"/home/[^/]+"#,
            with: "/home/***",
            options: .regularExpression
        )
        return result
    }

    /// Redacts known email, home path, and inline email/user-path patterns from diagnostic text.
    static func maskDiagnosticText(
        _ text: String,
        email: String? = nil,
        homePath: String? = nil
    ) -> String {
        guard !text.isEmpty else { return "" }
        var out = text

        let resolvedHome: String = {
            if let home = homePath?.trimmingCharacters(in: .whitespacesAndNewlines), !home.isEmpty {
                return home
            }
            return FileManager.default.homeDirectoryForCurrentUser.path
        }()
        let normalizedHome = resolvedHome.hasSuffix("/") ? String(resolvedHome.dropLast()) : resolvedHome
        if !normalizedHome.isEmpty {
            out = out.replacingOccurrences(of: normalizedHome, with: "~")
        }

        out = out.replacingOccurrences(
            of: #"/Users/[^/\s\"']+"#,
            with: "/Users/***",
            options: .regularExpression
        )
        out = out.replacingOccurrences(
            of: #"/home/[^/\s\"']+"#,
            with: "/home/***",
            options: .regularExpression
        )

        if let email = email?.trimmingCharacters(in: .whitespacesAndNewlines), !email.isEmpty {
            out = out.replacingOccurrences(of: email, with: maskEmail(email))
        }

        if let regex = try? NSRegularExpression(pattern: #"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#) {
            let ns = out as NSString
            let matches = regex.matches(in: out, range: NSRange(location: 0, length: ns.length))
            for match in matches.reversed() {
                let matchedEmail = (out as NSString).substring(with: match.range)
                out = (out as NSString).replacingCharacters(in: match.range, with: maskEmail(matchedEmail))
            }
        }

        return out
    }

    private static func maskToken(_ token: String) -> String {
        guard !token.isEmpty else { return "" }
        let chars = Array(token)
        if chars.count == 1 {
            return "*"
        }
        if chars.count == 2 {
            return "\(chars[0])*"
        }
        return "\(chars[0])***"
    }

    private static func stableShortHash(_ value: String) -> String {
        var hash: UInt32 = 2_166_136_261
        for byte in value.utf8 {
            hash ^= UInt32(byte)
            hash &*= 16_777_619
        }
        return String(format: "%04X", hash & 0xFFFF)
    }
}

#if canImport(SwiftUI)
import SwiftUI

private struct PrivacyMaskEnabledEnvironmentKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension EnvironmentValues {
    var privacyMaskEnabled: Bool {
        get { self[PrivacyMaskEnabledEnvironmentKey.self] }
        set { self[PrivacyMaskEnabledEnvironmentKey.self] = newValue }
    }
}
#endif
