import Foundation
import Security

struct ResolvedSigningIdentity: Equatable, Sendable {
    let sha1: String
    let commonName: String
    let keychainPath: String
    let passphrase: String
}

enum LocalSigningStatus: Equatable, Sendable {
    case notProvisioned
    case untrusted(sha1: String)
    case ready(sha1: String, commonName: String, expiresAt: Date?)

    var isReady: Bool {
        if case .ready = self { return true }
        return false
    }

    var sha1: String? {
        switch self {
        case .notProvisioned:
            return nil
        case .untrusted(let sha1):
            return sha1
        case .ready(let sha1, _, _):
            return sha1
        }
    }

    var hasKeychainFiles: Bool {
        switch self {
        case .notProvisioned:
            return false
        case .untrusted, .ready:
            return true
        }
    }
}

enum SigningIdentityError: LocalizedError {
    case userCancelled
    case commandFailed(String)
    case preflightFailed(String)

    var errorDescription: String? {
        switch self {
        case .userCancelled:
            return L10n.t(
                zhHans: "已取消本地签名证书信任，将继续使用默认临时签名。",
                zhHant: "已取消本機簽章憑證信任，將繼續使用預設臨時簽章。",
                en: "Cancelled trusting the local signing certificate. Keeping default ad-hoc signing.",
                ru: "Доверие локальному сертификату отменено. Используется временная ad-hoc подпись."
            )
        case .commandFailed(let detail):
            return L10n.t(
                zhHans: "配置本地签名证书失败：\(detail)",
                zhHant: "設定本機簽章憑證失敗：\(detail)",
                en: "Failed to configure local signing certificate: \(detail)",
                ru: "Не удалось настроить локальный сертификат подписи: \(detail)"
            )
        case .preflightFailed(let detail):
            return L10n.t(
                zhHans: "本地签名证书预检未通过：\(detail)",
                zhHant: "本機簽章憑證預檢未通過：\(detail)",
                en: "Local signing certificate preflight check failed: \(detail)",
                ru: "Предварительная проверка локального сертификата не пройдена: \(detail)"
            )
        }
    }
}

struct SigningIdentityManager {
    static let localSignerCommonName = "Antigravity Pilot Local Signer"

    let support: AppSupport
    private let fileManager = FileManager.default

    init(support: AppSupport = AppSupport()) {
        self.support = support
    }

    @discardableResult
    func unlockKeychainIfPresent() -> String? {
        let kc = support.signingKeychainURL
        let passURL = support.signingPassphraseURL
        guard fileManager.fileExists(atPath: kc.path),
              let rawPass = try? String(contentsOf: passURL, encoding: .utf8) else {
            return nil
        }
        let pass = rawPass.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pass.isEmpty else { return nil }
        let res = runCommand("/usr/bin/security", ["unlock-keychain", "-p", pass, kc.path])
        return res.status == 0 ? pass : nil
    }

    func inspectStatus() -> LocalSigningStatus {
        let kc = support.signingKeychainURL
        let passURL = support.signingPassphraseURL
        guard fileManager.fileExists(atPath: kc.path),
              fileManager.fileExists(atPath: passURL.path) else {
            return .notProvisioned
        }

        _ = unlockKeychainIfPresent()

        let validOut = runCommand("/usr/bin/security", ["find-identity", "-v", "-p", "codesigning", kc.path])
        if validOut.status == 0,
           let sha1 = parseIdentitySHA1(from: validOut.output, commonName: Self.localSignerCommonName) {
            let expiresAt = readCertificateExpiration(at: support.signingCertificateURL)
            return .ready(sha1: sha1, commonName: Self.localSignerCommonName, expiresAt: expiresAt)
        }

        let anyOut = runCommand("/usr/bin/security", ["find-identity", kc.path])
        if anyOut.status == 0,
           let sha1 = parseIdentitySHA1(from: anyOut.output, commonName: Self.localSignerCommonName) {
            return .untrusted(sha1: sha1)
        }

        if let certSHA1 = readCertificateSHA1(at: support.signingCertificateURL) {
            return .untrusted(sha1: certSHA1)
        }

        return .notProvisioned
    }

    func resolveReadyIdentity() -> ResolvedSigningIdentity? {
        guard case .ready(let sha1, let commonName, _) = inspectStatus(),
              let pass = unlockKeychainIfPresent() else {
            return nil
        }
        return ResolvedSigningIdentity(
            sha1: sha1,
            commonName: commonName,
            keychainPath: support.signingKeychainURL.path,
            passphrase: pass
        )
    }

    @discardableResult
    func createLocalKeychainAndCertificate(passphraseOverride: String? = nil) throws -> (sha1: String, certURL: URL) {
        try support.ensureRoot()
        let signingDir = support.signingDirectory
        try fileManager.createDirectory(at: signingDir, withIntermediateDirectories: true)
        try? fileManager.setAttributes([.posixPermissions: NSNumber(value: Int16(0o700))], ofItemAtPath: signingDir.path)

        let passphrase: String
        if let passphraseOverride, !passphraseOverride.isEmpty {
            passphrase = passphraseOverride
        } else {
            passphrase = Self.generateRandomPassphrase()
        }

        let passURL = support.signingPassphraseURL
        try (passphrase + "\n").write(to: passURL, atomically: true, encoding: .utf8)
        try fileManager.setAttributes([.posixPermissions: NSNumber(value: Int16(0o600))], ofItemAtPath: passURL.path)

        let tempDir = fileManager.temporaryDirectory
            .appendingPathComponent("ag-pilot-sign-gen-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: tempDir) }

        let cfgURL = tempDir.appendingPathComponent("openssl.cnf")
        let keyURL = tempDir.appendingPathComponent("signer.key")
        let crtURL = tempDir.appendingPathComponent("signer.crt")
        let p12URL = tempDir.appendingPathComponent("signer.p12")
        let cerURL = support.signingCertificateURL
        let kcURL = support.signingKeychainURL

        let cfgText = """
        [ req ]
        distinguished_name = req_dn
        x509_extensions = ext_codesign
        prompt = no

        [ req_dn ]
        CN = \(Self.localSignerCommonName)

        [ ext_codesign ]
        basicConstraints = critical, CA:false
        keyUsage = critical, digitalSignature
        extendedKeyUsage = critical, codeSigning
        subjectKeyIdentifier = hash
        """
        try cfgText.write(to: cfgURL, atomically: true, encoding: .utf8)

        let reqRes = runCommand("/usr/bin/openssl", [
            "req", "-x509", "-newkey", "rsa:2048", "-nodes",
            "-keyout", keyURL.path,
            "-out", crtURL.path,
            "-days", "7300",
            "-config", cfgURL.path
        ])
        guard reqRes.status == 0 else {
            throw SigningIdentityError.commandFailed("openssl req: \(reqRes.output)")
        }

        try? fileManager.removeItem(at: cerURL)
        let derRes = runCommand("/usr/bin/openssl", [
            "x509", "-in", crtURL.path, "-outform", "DER", "-out", cerURL.path
        ])
        guard derRes.status == 0 else {
            throw SigningIdentityError.commandFailed("openssl x509: \(derRes.output)")
        }

        let p12Res = runCommand("/usr/bin/openssl", [
            "pkcs12", "-export",
            "-out", p12URL.path,
            "-inkey", keyURL.path,
            "-in", crtURL.path,
            "-passout", "pass:\(passphrase)"
        ])
        guard p12Res.status == 0 else {
            throw SigningIdentityError.commandFailed("openssl pkcs12: \(p12Res.output)")
        }

        try? fileManager.removeItem(at: kcURL)

        let createRes = runCommand("/usr/bin/security", ["create-keychain", "-p", passphrase, kcURL.path])
        guard createRes.status == 0 else {
            throw SigningIdentityError.commandFailed("create-keychain: \(createRes.output)")
        }

        _ = runCommand("/usr/bin/security", ["set-keychain-settings", kcURL.path])

        let unlockRes = runCommand("/usr/bin/security", ["unlock-keychain", "-p", passphrase, kcURL.path])
        guard unlockRes.status == 0 else {
            throw SigningIdentityError.commandFailed("unlock-keychain: \(unlockRes.output)")
        }

        let importRes = runCommand("/usr/bin/security", [
            "import", p12URL.path,
            "-k", kcURL.path,
            "-P", passphrase,
            "-T", "/usr/bin/codesign"
        ])
        guard importRes.status == 0 else {
            throw SigningIdentityError.commandFailed("security import: \(importRes.output)")
        }

        let partRes = runCommand("/usr/bin/security", [
            "set-key-partition-list",
            "-S", "apple-tool:,apple:,codesign:",
            "-s",
            "-k", passphrase,
            kcURL.path
        ])
        guard partRes.status == 0 else {
            throw SigningIdentityError.commandFailed("set-key-partition-list: \(partRes.output)")
        }

        guard let sha1 = readCertificateSHA1(at: cerURL) else {
            throw SigningIdentityError.commandFailed("Unable to read SHA-1 fingerprint of generated certificate")
        }

        return (sha1, cerURL)
    }

    func provisionAndTrustLocalSigner() throws -> ResolvedSigningIdentity {
        if let existing = resolveReadyIdentity() {
            try preflightVerifyIdentity(existing)
            return existing
        }

        let currentStatus = inspectStatus()
        let certURL: URL
        if case .untrusted = currentStatus,
           fileManager.fileExists(atPath: support.signingCertificateURL.path),
           unlockKeychainIfPresent() != nil {
            certURL = support.signingCertificateURL
        } else {
            certURL = try createLocalKeychainAndCertificate().certURL
        }

        let trustRes = runCommand("/usr/bin/security", [
            "add-trusted-cert",
            "-r", "trustRoot",
            "-p", "codeSign",
            certURL.path
        ])
        if trustRes.status != 0 {
            let lower = trustRes.output.lowercased()
            if lower.contains("cancel") || lower.contains("-128") || lower.contains("errsecusercanceled") || lower.contains("authorization") {
                throw SigningIdentityError.userCancelled
            }
            throw SigningIdentityError.commandFailed("add-trusted-cert: \(trustRes.output)")
        }

        guard let resolved = resolveReadyIdentity() else {
            throw SigningIdentityError.commandFailed("Certificate was added to trust settings, but identity is not yet ready in keychain.")
        }

        try preflightVerifyIdentity(resolved)
        return resolved
    }

    func preflightVerifyIdentity(_ identity: ResolvedSigningIdentity) throws {
        let tempDir = fileManager.temporaryDirectory
            .appendingPathComponent("ag-pilot-preflight-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: tempDir) }

        let entURL = tempDir.appendingPathComponent("entitlements.plist")
        let entPlist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "https://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
          <key>com.apple.security.cs.allow-dyld-environment-variables</key><true/>
          <key>com.apple.security.cs.allow-jit</key><true/>
          <key>com.apple.security.cs.disable-library-validation</key><true/>
        </dict>
        </plist>
        """
        try entPlist.write(to: entURL, atomically: true, encoding: .utf8)

        ensureKeychainInSearchList(keychainPath: identity.keychainPath)
        _ = runCommand("/usr/bin/security", ["unlock-keychain", "-p", identity.passphrase, identity.keychainPath])

        let bundledLauncher = Bundle.main.resourceURL?.appendingPathComponent("AntigravityProxyLauncher")
        if let bundledLauncher, fileManager.fileExists(atPath: bundledLauncher.path) {
            let probeURL = tempDir.appendingPathComponent("AntigravityProxyLauncher")
            try fileManager.copyItem(at: bundledLauncher, to: probeURL)
            try? fileManager.setAttributes([.posixPermissions: NSNumber(value: Int16(0o755))], ofItemAtPath: probeURL.path)

            let signRes = runCommand("/usr/bin/codesign", [
                "--force",
                "--keychain", identity.keychainPath,
                "--sign", identity.sha1,
                "--timestamp=none",
                "--options", "runtime",
                "--entitlements", entURL.path,
                probeURL.path
            ])
            guard signRes.status == 0 else {
                throw SigningIdentityError.preflightFailed("codesign: \(signRes.output)")
            }

            let execRes = runCommand(
                probeURL.path,
                [],
                environment: ["AG_PROXY_LAUNCHER_DRY_RUN": "1"]
            )
            guard execRes.status == 0 else {
                throw SigningIdentityError.preflightFailed("probe execution exited with \(execRes.status): \(execRes.output)")
            }
            return
        }

        guard let fallbackBin = Bundle.main.executableURL, fileManager.fileExists(atPath: fallbackBin.path) else {
            throw SigningIdentityError.preflightFailed("Missing probe binary for codesign preflight")
        }
        let probeURL = tempDir.appendingPathComponent(fallbackBin.lastPathComponent)
        try fileManager.copyItem(at: fallbackBin, to: probeURL)
        let signRes = runCommand("/usr/bin/codesign", [
            "--force",
            "--keychain", identity.keychainPath,
            "--sign", identity.sha1,
            "--timestamp=none",
            "--options", "runtime",
            "--entitlements", entURL.path,
            probeURL.path
        ])
        guard signRes.status == 0 else {
            throw SigningIdentityError.preflightFailed("codesign: \(signRes.output)")
        }
        let verifyRes = runCommand("/usr/bin/codesign", ["--verify", "--strict", probeURL.path])
        guard verifyRes.status == 0 else {
            throw SigningIdentityError.preflightFailed("codesign verify: \(verifyRes.output)")
        }
    }

    func ensureKeychainInSearchList(keychainPath: String? = nil) {
        let targetRaw = keychainPath ?? support.signingKeychainURL.path
        let normalizedTarget = URL(fileURLWithPath: targetRaw).standardizedFileURL.path
        guard fileManager.fileExists(atPath: normalizedTarget) else { return }

        var list = userKeychainSearchList()
        if !list.contains(where: { URL(fileURLWithPath: $0).standardizedFileURL.path == normalizedTarget }) {
            list.append(normalizedTarget)
            _ = runCommand("/usr/bin/security", ["list-keychains", "-d", "user", "-s"] + list)
        }
    }

    func removeKeychainFromSearchList(keychainPath: String? = nil) {
        let targetRaw = keychainPath ?? support.signingKeychainURL.path
        let normalizedTarget = URL(fileURLWithPath: targetRaw).standardizedFileURL.path
        let list = userKeychainSearchList()
        let filtered = list.filter { URL(fileURLWithPath: $0).standardizedFileURL.path != normalizedTarget }
        if filtered.count != list.count && !filtered.isEmpty {
            _ = runCommand("/usr/bin/security", ["list-keychains", "-d", "user", "-s"] + filtered)
        }
    }

    private func userKeychainSearchList() -> [String] {
        let res = runCommand("/usr/bin/security", ["list-keychains", "-d", "user"])
        guard res.status == 0 else { return [] }
        return res.output
            .split(whereSeparator: \.isNewline)
            .map { raw in
                var item = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if item.hasPrefix("\"") && item.hasSuffix("\"") && item.count >= 2 {
                    item = String(item.dropFirst().dropLast())
                }
                return item
            }
            .filter { !$0.isEmpty }
    }

    func removeLocalSigner() throws {
        removeKeychainFromSearchList()
        if fileManager.fileExists(atPath: support.signingDirectory.path) {
            try fileManager.removeItem(at: support.signingDirectory)
        }
    }

    static func isBundleAdHoc(_ appURL: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: appURL.path) else { return true }
        let res = runCommandStatic("/usr/bin/codesign", ["-dvvv", appURL.path])
        return res.output.contains("Signature=adhoc")
    }

    func readCertificateSHA1(at cerURL: URL) -> String? {
        guard fileManager.fileExists(atPath: cerURL.path) else { return nil }
        var res = runCommand("/usr/bin/openssl", ["x509", "-inform", "DER", "-in", cerURL.path, "-noout", "-fingerprint", "-sha1"])
        if res.status != 0 {
            res = runCommand("/usr/bin/openssl", ["x509", "-in", cerURL.path, "-noout", "-fingerprint", "-sha1"])
        }
        guard res.status == 0,
              let eqIdx = res.output.firstIndex(of: "=") else {
            return nil
        }
        let hex = res.output[res.output.index(after: eqIdx)...]
            .uppercased()
            .filter { ("0"..."9").contains($0) || ("A"..."F").contains($0) }
        return hex.count == 40 ? hex : nil
    }

    private func readCertificateExpiration(at cerURL: URL) -> Date? {
        guard fileManager.fileExists(atPath: cerURL.path) else { return nil }
        var res = runCommand("/usr/bin/openssl", ["x509", "-inform", "DER", "-in", cerURL.path, "-noout", "-enddate"])
        if res.status != 0 {
            res = runCommand("/usr/bin/openssl", ["x509", "-in", cerURL.path, "-noout", "-enddate"])
        }
        guard res.status == 0,
              let eqIdx = res.output.firstIndex(of: "=") else {
            return nil
        }
        let raw = res.output[res.output.index(after: eqIdx)...]
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: " ", omittingEmptySubsequences: true)
            .joined(separator: " ")
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "MMM d HH:mm:ss yyyy zzz"
        return fmt.date(from: raw)
    }

    private func parseIdentitySHA1(from output: String, commonName: String) -> String? {
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.contains("\"\(commonName)\"") else { continue }
            for token in line.split(separator: " ") {
                let candidate = String(token).uppercased()
                if candidate.count == 40,
                   candidate.allSatisfy({ ("0"..."9").contains($0) || ("A"..."F").contains($0) }) {
                    return candidate
                }
            }
        }
        return nil
    }

    private static func generateRandomPassphrase() -> String {
        var bytes = [UInt8](repeating: 0, count: 24)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status == errSecSuccess {
            return bytes.map { String(format: "%02x", $0) }.joined()
        }
        return UUID().uuidString.replacingOccurrences(of: "-", with: "") + UUID().uuidString.replacingOccurrences(of: "-", with: "")
    }

    private func runCommand(
        _ executable: String,
        _ arguments: [String],
        environment: [String: String]? = nil
    ) -> (status: Int32, output: String) {
        Self.runCommandStatic(executable, arguments, environment: environment)
    }

    private static func runCommandStatic(
        _ executable: String,
        _ arguments: [String],
        environment: [String: String]? = nil
    ) -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let environment {
            var merged = ProcessInfo.processInfo.environment
            for (k, v) in environment {
                merged[k] = v
            }
            process.environment = merged
        }

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        do {
            try process.run()
        } catch {
            return (-1, error.localizedDescription)
        }

        try? outPipe.fileHandleForWriting.close()
        try? errPipe.fileHandleForWriting.close()
        let group = DispatchGroup()
        var errData = Data()
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        process.waitUntilExit()

        let outStr = String(data: outData, encoding: .utf8) ?? ""
        let errStr = String(data: errData, encoding: .utf8) ?? ""
        let combined = [outStr, errStr]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        return (process.terminationStatus, combined)
    }
}
