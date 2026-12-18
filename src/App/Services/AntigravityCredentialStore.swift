import Darwin
import Foundation
import SQLite3

enum AntigravityCredentialError: LocalizedError {
    case unifiedKeychainMissing
    case unifiedKeychainUnsupportedFormat(String)
    case keychainCommandFailed(String)
    case keychainTimeout
    case sqliteOpenFailed(String)
    case sqliteExecFailed(String)

    var errorDescription: String? {
        switch self {
        case .unifiedKeychainMissing:
            return "Antigravity antigravity-unified-session marker is present but its unified Keychain credential is unavailable; please sign in once in Antigravity App to rebuild unified credentials."
        case .unifiedKeychainUnsupportedFormat(let detail):
            return "Unsupported unified Keychain credential format: \(detail)"
        case .keychainCommandFailed(let msg):
            return "macOS Keychain operation failed: \(msg)"
        case .keychainTimeout:
            return "macOS Keychain operation timed out (check if a Keychain prompt is waiting)."
        case .sqliteOpenFailed(let msg):
            return "Failed to open Antigravity state.vscdb: \(msg)"
        case .sqliteExecFailed(let msg):
            return "Failed to update Antigravity state.vscdb: \(msg)"
        }
    }
}

/// Manages read-only credential discovery, first-time backup, and full-chain desktop credential injection
/// for Antigravity Desktop (macOS Keychain, SQLite state.vscdb, storage.json, app_storage.json,
/// jetski-standalone-oauth-token, and 2.34+ stale session cache cleanup).
enum AntigravityCredentialStore {
    private static let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    // MARK: - Version & Unified Session Predicates

    static func compareVersion(_ lhs: String, _ rhs: String) -> ComparisonResult {
        func parseParts(_ v: String) -> [Int] {
            let clean = v.trimmingCharacters(in: .whitespacesAndNewlines)
                .split(separator: "-", maxSplits: 1)
                .first
                .map(String.init) ?? ""
            return clean.split(separator: ".").map { part in
                let digits = part.prefix { $0.isNumber }
                return Int(digits) ?? 0
            }
        }
        let a = parseParts(lhs)
        let b = parseParts(rhs)
        let count = max(a.count, b.count)
        for i in 0..<count {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av < bv { return .orderedAscending }
            if av > bv { return .orderedDescending }
        }
        return .orderedSame
    }

    static func supportsClassicAppHotSwitch(version: String?) -> Bool {
        guard let version = version?.trimmingCharacters(in: .whitespacesAndNewlines), !version.isEmpty else {
            return false
        }
        return compareVersion(version, "2.40.0") == .orderedAscending
    }

    static func usesUnifiedAppKeychain(version: String) -> Bool {
        compareVersion(version, "2.40.0") != .orderedAscending
    }

    static func requiresUnifiedAppKeychain(version: String?, markerExists: Bool) -> Bool {
        guard markerExists else { return false }
        if let version = version?.trimmingCharacters(in: .whitespacesAndNewlines), !version.isEmpty {
            return usesUnifiedAppKeychain(version: version)
        }
        return true
    }

    // MARK: - Standard Desktop Paths

    static func defaultHomeDirectory() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
    }

    static func hostFolderCandidates(_ hostFolder: String) -> [String] {
        var names = [hostFolder]
        let defaults: [String] = hostFolder.contains("IDE")
            ? ["Antigravity IDE", "antigravity-ide", "antigravity_ide", "AntigravityIDE"]
            : ["Antigravity", "antigravity"]
        for name in defaults where !names.contains(name) {
            names.append(name)
        }
        return names
    }

    static func hostAppSupportDirectory(hostFolder: String = "Antigravity", homeDir: URL = defaultHomeDirectory()) -> URL {
        let base = homeDir.appendingPathComponent("Library/Application Support", isDirectory: true)
        for folder in hostFolderCandidates(hostFolder) {
            let candidate = base.appendingPathComponent(folder, isDirectory: true)
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return base.appendingPathComponent(hostFolder, isDirectory: true)
    }

    static func desktopAppSupportDirectory(homeDir: URL = defaultHomeDirectory()) -> URL {
        hostAppSupportDirectory(hostFolder: "Antigravity", homeDir: homeDir)
    }

    static func hostGlobalStorageDirectory(hostFolder: String = "Antigravity", homeDir: URL = defaultHomeDirectory()) -> URL {
        hostAppSupportDirectory(hostFolder: hostFolder, homeDir: homeDir)
            .appendingPathComponent("User/globalStorage", isDirectory: true)
    }

    static func desktopGlobalStorageDirectory(homeDir: URL = defaultHomeDirectory()) -> URL {
        hostGlobalStorageDirectory(hostFolder: "Antigravity", homeDir: homeDir)
    }

    static func hostStateDBURL(hostFolder: String = "Antigravity", homeDir: URL = defaultHomeDirectory()) -> URL {
        hostGlobalStorageDirectory(hostFolder: hostFolder, homeDir: homeDir)
            .appendingPathComponent("state.vscdb")
    }

    static func desktopStateDBURL(homeDir: URL = defaultHomeDirectory()) -> URL {
        hostStateDBURL(hostFolder: "Antigravity", homeDir: homeDir)
    }

    static func hostStorageJSONURL(hostFolder: String = "Antigravity", homeDir: URL = defaultHomeDirectory()) -> URL {
        hostGlobalStorageDirectory(hostFolder: hostFolder, homeDir: homeDir)
            .appendingPathComponent("storage.json")
    }

    static func desktopStorageJSONURL(homeDir: URL = defaultHomeDirectory()) -> URL {
        hostStorageJSONURL(hostFolder: "Antigravity", homeDir: homeDir)
    }

    static func hostAppStorageJSONURL(hostFolder: String = "Antigravity", homeDir: URL = defaultHomeDirectory()) -> URL {
        hostAppSupportDirectory(hostFolder: hostFolder, homeDir: homeDir)
            .appendingPathComponent("app_storage.json")
    }

    static func desktopAppStorageJSONURL(homeDir: URL = defaultHomeDirectory()) -> URL {
        hostAppStorageJSONURL(hostFolder: "Antigravity", homeDir: homeDir)
    }

    static func effectiveIsGcpTos(for account: ManagedAccount) -> Bool {
        let lower = account.email.lowercased()
        let personalSuffixes = ["@gmail.com", "@outlook.com", "@hotmail.com", "@qq.com", "@163.com"]
        if personalSuffixes.contains(where: { lower.hasSuffix($0) }) {
            return false
        }
        return account.token.isGcpTos ?? false
    }

    static func geminiDirectory(homeDir: URL = defaultHomeDirectory()) -> URL {
        homeDir.appendingPathComponent(".gemini", isDirectory: true)
    }

    static func jetskiStandaloneTokenURL(homeDir: URL = defaultHomeDirectory()) -> URL {
        geminiDirectory(homeDir: homeDir).appendingPathComponent("jetski-standalone-oauth-token")
    }

    static func unifiedSessionMarkerExists(homeDir: URL = defaultHomeDirectory()) -> Bool {
        FileManager.default.fileExists(
            atPath: geminiDirectory(homeDir: homeDir).appendingPathComponent("antigravity-unified-session").path
        )
    }

    // MARK: - First-Time Safety Backup

    static func backupDesktopCredentialsIfNeeded(
        support: AppSupport,
        homeDir: URL = defaultHomeDirectory()
    ) {
        let fm = FileManager.default
        let backupsRoot = support.accountBackupsDirectory
        if let existing = try? fm.contentsOfDirectory(atPath: backupsRoot.path),
           existing.contains(where: { !$0.hasPrefix(".") }) {
            return
        }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate, .withTime, .withDashSeparatorInDate]
        let stamp = formatter.string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let snapshotDir = backupsRoot.appendingPathComponent("initial-\(stamp)", isDirectory: true)
        try? AppSupport.ensurePrivateDirectory(snapshotDir)

        let desktopDB = desktopStateDBURL(homeDir: homeDir)
        let ideDB = hostStateDBURL(hostFolder: "Antigravity IDE", homeDir: homeDir)
        let filesToCopy: [(URL, String)] = [
            (desktopDB, "state.vscdb"),
            (URL(fileURLWithPath: desktopDB.path + "-wal"), "state.vscdb-wal"),
            (URL(fileURLWithPath: desktopDB.path + "-shm"), "state.vscdb-shm"),
            (desktopStorageJSONURL(homeDir: homeDir), "storage.json"),
            (desktopAppStorageJSONURL(homeDir: homeDir), "app_storage.json"),
            (jetskiStandaloneTokenURL(homeDir: homeDir), "jetski-standalone-oauth-token"),
            (ideDB, "ide-state.vscdb"),
            (URL(fileURLWithPath: ideDB.path + "-wal"), "ide-state.vscdb-wal"),
            (URL(fileURLWithPath: ideDB.path + "-shm"), "ide-state.vscdb-shm"),
        ]
        for (src, name) in filesToCopy where fm.fileExists(atPath: src.path) {
            let dst = snapshotDir.appendingPathComponent(name)
            if let data = try? Data(contentsOf: src) {
                try? AppSupport.atomicWriteSecure(data, to: dst)
            }
        }
    }

    // MARK: - Keychain Operations (stdin pipe, never exposes tokens in argv)

    private struct CommandOutput {
        let status: Int32
        let stdout: Data
        let stderr: Data
    }

    private static func runSecurityCommand(
        arguments: [String],
        stdinData: Data? = nil,
        timeoutSeconds: TimeInterval = 10.0
    ) throws -> CommandOutput {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let stdinPipe: Pipe? = stdinData != nil ? Pipe() : nil
        if let stdinPipe {
            process.standardInput = stdinPipe
        } else {
            process.standardInput = FileHandle.nullDevice
        }

        let sem = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in sem.signal() }

        try process.run()

        if let stdinPipe, let stdinData {
            stdinPipe.fileHandleForWriting.write(stdinData)
            try? stdinPipe.fileHandleForWriting.close()
        }

        var outData = Data()
        var errData = Data()
        let ioGroup = DispatchGroup()
        ioGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            ioGroup.leave()
        }
        ioGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            ioGroup.leave()
        }

        if sem.wait(timeout: .now() + timeoutSeconds) == .timedOut {
            let pid = process.processIdentifier
            if pid > 0 {
                Darwin.kill(pid, SIGKILL)
            }
            throw AntigravityCredentialError.keychainTimeout
        }
        _ = ioGroup.wait(timeout: .now() + 2.0)

        return CommandOutput(status: process.terminationStatus, stdout: outData, stderr: errData)
    }

    private static func escapeSecurityInteractiveArg(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
    }

    static func formatRFC3339UTC(epochSeconds: Int64) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(epochSeconds))
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    static func buildUnifiedAppPayload(existingRaw: String, account: ManagedAccount) throws -> String {
        let trimmed = existingRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = "go-keyring-base64:"
        let hadPrefix = trimmed.hasPrefix(prefix)
        let jsonString: String
        if hadPrefix {
            let b64 = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let decoded = Data(base64Encoded: b64),
                  let str = String(data: decoded, encoding: .utf8) else {
                throw AntigravityCredentialError.unifiedKeychainUnsupportedFormat("invalid go-keyring-base64 data")
            }
            jsonString = str
        } else {
            jsonString = trimmed
        }

        guard let jsonData = jsonString.data(using: .utf8),
              var root = try JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            throw AntigravityCredentialError.unifiedKeychainUnsupportedFormat("root is not a JSON object")
        }
        guard var tokenObj = root["token"] as? [String: Any] else {
            throw AntigravityCredentialError.unifiedKeychainUnsupportedFormat("missing token object")
        }

        let expirySecs = account.token.normalizedExpirySeconds
        tokenObj["access_token"] = account.token.accessToken
        tokenObj["refresh_token"] = account.token.refreshToken
        tokenObj["token_type"] = "Bearer"
        tokenObj["expiry"] = formatRFC3339UTC(epochSeconds: expirySecs)
        tokenObj["expires_in"] = 3599

        root["token"] = tokenObj
        root["id_token_email"] = account.email
        if let idToken = account.token.idToken {
            root["id_token"] = idToken
        } else {
            root["id_token"] = NSNull()
        }

        let updatedData = try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
        guard let updatedJSON = String(data: updatedData, encoding: .utf8) else {
            throw AntigravityCredentialError.unifiedKeychainUnsupportedFormat("failed to serialize JSON")
        }
        if hadPrefix {
            return prefix + Data(updatedJSON.utf8).base64EncodedString()
        }
        return updatedJSON
    }

    /// Strips all secret token/email fields from a unified Keychain payload while preserving
    /// non-secret client metadata (`go-keyring-base64:` prefix, `writer_id`, `auth_method`, extra keys).
    static func extractUnifiedTemplatePayload(from existingRaw: String) throws -> String {
        let trimmed = existingRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = "go-keyring-base64:"
        let hadPrefix = trimmed.hasPrefix(prefix)
        let jsonString: String
        if hadPrefix {
            let b64 = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let decoded = Data(base64Encoded: b64),
                  let str = String(data: decoded, encoding: .utf8) else {
                throw AntigravityCredentialError.unifiedKeychainUnsupportedFormat("invalid go-keyring-base64 data")
            }
            jsonString = str
        } else {
            jsonString = trimmed
        }

        guard let jsonData = jsonString.data(using: .utf8),
              var root = try JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              var tokenObj = root["token"] as? [String: Any] else {
            throw AntigravityCredentialError.unifiedKeychainUnsupportedFormat("missing root/token object")
        }

        tokenObj["access_token"] = ""
        tokenObj["refresh_token"] = ""
        tokenObj["expiry"] = ""
        root["token"] = tokenObj
        root["id_token_email"] = ""
        root["id_token"] = NSNull()

        let sanitizedData = try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
        guard let sanitizedJSON = String(data: sanitizedData, encoding: .utf8) else {
            throw AntigravityCredentialError.unifiedKeychainUnsupportedFormat("failed to serialize template")
        }
        return hadPrefix ? (prefix + Data(sanitizedJSON.utf8).base64EncodedString()) : sanitizedJSON
    }

    private struct UnifiedTemplateCacheFile: Codable {
        var version: Int = 1
        var rawTemplate: String

        enum CodingKeys: String, CodingKey {
            case version
            case rawTemplate = "raw_template"
        }
    }

    static func loadUnifiedTemplate(from url: URL) -> String? {
        guard let data = try? Data(contentsOf: url),
              let cached = try? JSONDecoder().decode(UnifiedTemplateCacheFile.self, from: data) else {
            return nil
        }
        let trimmed = cached.rawTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func saveUnifiedTemplate(from existingRaw: String, to url: URL) {
        guard let sanitized = try? extractUnifiedTemplatePayload(from: existingRaw) else { return }
        let file = UnifiedTemplateCacheFile(version: 1, rawTemplate: sanitized)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(file) else { return }
        try? AppSupport.atomicWriteSecure(data, to: url)
    }

    /// Checks whether a macOS Keychain item exists using metadata lookup only (no `-w`, never triggers password prompt).
    static func keychainEntryExists(service: String, account: String, keychainURL: URL? = nil) throws -> Bool {
        var args = ["find-generic-password", "-s", service, "-a", account]
        if let keychainURL {
            args.append(keychainURL.path)
        }
        let output = try runSecurityCommand(arguments: args, timeoutSeconds: 8.0)
        if output.status == 0 {
            return true
        }
        if output.status == 44 {
            return false
        }
        throw AntigravityCredentialError.keychainCommandFailed("find-generic-password metadata exited with \(output.status)")
    }

    /// Replaces a macOS Keychain item with an open ACL (`-A`) via `delete` + `add -U ... -A`.
    /// On macOS, `add-generic-password -U` on an existing item preserves its old restrictive ACL (ignoring `-A`);
    /// deleting first (which never reads the secret and never prompts) and recreating fresh ensures `-A` takes effect
    /// so subsequent switches and Antigravity launches do not trigger repeated password prompts.
    static func replaceKeychainEntryWithOpenACL(
        service: String,
        account: String,
        value: String,
        keychainURL: URL? = nil,
        timeoutSeconds: TimeInterval = 12.0
    ) throws {
        var deleteArgs = ["delete-generic-password", "-s", service, "-a", account]
        if let keychainURL {
            deleteArgs.append(keychainURL.path)
        }
        _ = try? runSecurityCommand(arguments: deleteArgs, timeoutSeconds: 8.0)

        let escapedService = escapeSecurityInteractiveArg(service)
        let escapedAccount = escapeSecurityInteractiveArg(account)
        let escapedValue = escapeSecurityInteractiveArg(value)
        let pathClause = keychainURL.map { " \"\(escapeSecurityInteractiveArg($0.path))\"" } ?? ""
        let cmdLine = "add-generic-password -U -s \"\(escapedService)\" -a \"\(escapedAccount)\" -w \"\(escapedValue)\" -A\(pathClause)\n"
        let output = try runSecurityCommand(arguments: ["-i"], stdinData: Data(cmdLine.utf8), timeoutSeconds: timeoutSeconds)
        let errText = String(data: output.stderr, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if output.status != 0 || errText.lowercased().contains("error") {
            throw AntigravityCredentialError.keychainCommandFailed("write \(service)/\(account) failed (status \(output.status)): \(errText)")
        }
    }

    static func syncUnifiedAppKeychain(
        account: ManagedAccount,
        appVersion: String?,
        homeDir: URL = defaultHomeDirectory(),
        keychainURL: URL? = nil,
        markerExistsOverride: Bool? = nil,
        templateURL: URL? = nil
    ) throws {
        let markerExists = markerExistsOverride ?? unifiedSessionMarkerExists(homeDir: homeDir)
        let requiresUnified = requiresUnifiedAppKeychain(version: appVersion, markerExists: markerExists)
        let resolvedTemplateURL: URL? = templateURL ?? (keychainURL == nil ? AppSupport().accountUnifiedTemplateURL : nil)

        func readUnified() throws -> String? {
            var args = ["find-generic-password", "-s", "gemini", "-a", "antigravity-unified", "-w"]
            if let keychainURL {
                args.append(keychainURL.path)
            }
            let output = try runSecurityCommand(arguments: args)
            if output.status == 0 {
                return String(data: output.stdout, encoding: .utf8)
            }
            if output.status == 44 {
                return nil
            }
            throw AntigravityCredentialError.keychainCommandFailed("find-generic-password exited with \(output.status)")
        }

        // 1. Metadata-only existence check (no `-w` -> zero Keychain password prompt).
        let exists = try keychainEntryExists(service: "gemini", account: "antigravity-unified", keychainURL: keychainURL)
        guard exists else {
            if requiresUnified {
                throw AntigravityCredentialError.unifiedKeychainMissing
            }
            return
        }

        // 2. Use cached non-secret envelope template when available so future switches never read
        // the old Keychain secret (even if Antigravity refreshed tokens and reset the ACL).
        let baseRaw: String
        if let resolvedTemplateURL,
           let cachedTemplate = loadUnifiedTemplate(from: resolvedTemplateURL) {
            baseRaw = cachedTemplate
        } else {
            guard let oldRaw = try readUnified() else {
                if requiresUnified {
                    throw AntigravityCredentialError.unifiedKeychainMissing
                }
                return
            }
            if let resolvedTemplateURL {
                saveUnifiedTemplate(from: oldRaw, to: resolvedTemplateURL)
            }
            baseRaw = oldRaw
        }

        // 3. Build complete new payload in memory BEFORE touching Keychain, then replace with open ACL (`-A`).
        let updated = try buildUnifiedAppPayload(existingRaw: baseRaw, account: account)
        try replaceKeychainEntryWithOpenACL(
            service: "gemini",
            account: "antigravity-unified",
            value: updated,
            keychainURL: keychainURL
        )

        // 4. Verify readback against the newly created `-A` item (zero prompt).
        guard let verifiedRaw = try readUnified(),
              verifiedRaw.trimmingCharacters(in: .whitespacesAndNewlines) == updated else {
            throw AntigravityCredentialError.keychainCommandFailed("unified credential verification mismatch after write")
        }
    }

    static func writeLegacySystemKeychain(
        account: ManagedAccount,
        keychainURL: URL? = nil
    ) throws {
        let expiryStr = formatRFC3339UTC(epochSeconds: account.token.normalizedExpirySeconds)
        var payload: [String: Any] = [
            "token": [
                "access_token": account.token.accessToken,
                "token_type": "Bearer",
                "refresh_token": account.token.refreshToken,
                "expiry": expiryStr,
                "expires_in": 3599
            ],
            "auth_method": "consumer",
            "id_token_email": account.email
        ]
        if let idToken = account.token.idToken {
            payload["id_token"] = idToken
        } else {
            payload["id_token"] = NSNull()
        }

        let jsonData = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        let fullValue = "go-keyring-base64:" + jsonData.base64EncodedString()

        try replaceKeychainEntryWithOpenACL(
            service: "gemini",
            account: "antigravity",
            value: fullValue,
            keychainURL: keychainURL
        )
    }

    static func extractEmailFromJWT(_ jwt: String) -> String? {
        let parts = jwt.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var base64 = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = base64.count % 4
        if remainder > 0 {
            base64 += String(repeating: "=", count: 4 - remainder)
        }
        guard let data = Data(base64Encoded: base64),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let email = (obj["email"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !email.isEmpty,
              email.contains("@") else {
            return nil
        }
        return email
    }

    static func parseCredentialPayload(_ raw: String) -> (refreshToken: String?, email: String?)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let jsonStr: String
        let prefix = "go-keyring-base64:"
        if trimmed.hasPrefix(prefix) {
            let b64 = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let decoded = Data(base64Encoded: b64),
                  let str = String(data: decoded, encoding: .utf8) else {
                return nil
            }
            jsonStr = str
        } else {
            jsonStr = trimmed
        }

        guard let data = jsonStr.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let tokenObj = obj["token"] as? [String: Any]
        let rtRaw = (tokenObj?["refresh_token"] as? String) ?? (obj["refresh_token"] as? String)
        let rt = rtRaw?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanRT = (rt?.isEmpty == false) ? rt : nil

        var cleanEmail: String? = nil
        for candidate in [obj["id_token_email"] as? String, obj["email"] as? String] {
            if let s = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                cleanEmail = s
                break
            }
        }
        if cleanEmail == nil {
            let jwt = (obj["id_token"] as? String) ?? (tokenObj?["id_token"] as? String)
            if let jwt {
                cleanEmail = extractEmailFromJWT(jwt)
            }
        }

        if cleanRT == nil && cleanEmail == nil {
            return nil
        }
        return (cleanRT, cleanEmail)
    }

    static func readKeychainEntry(service: String, account: String, keychainURL: URL? = nil) -> (refreshToken: String?, email: String?)? {
        var args = ["find-generic-password", "-s", service, "-a", account, "-w"]
        if let keychainURL {
            args.append(keychainURL.path)
        }
        guard let output = try? runSecurityCommand(arguments: args, timeoutSeconds: 5.0),
              output.status == 0,
              let raw = String(data: output.stdout, encoding: .utf8) else {
            return nil
        }
        return parseCredentialPayload(raw)
    }

    static func readSystemKeychainCredential(keychainURL: URL? = nil) -> (refreshToken: String?, email: String?)? {
        readKeychainEntry(service: "gemini", account: "antigravity-unified", keychainURL: keychainURL)
            ?? readKeychainEntry(service: "gemini", account: "antigravity", keychainURL: keychainURL)
    }

    // MARK: - SQLite state.vscdb Injection & Read

    static func injectSQLiteState(dbURL: URL, account: ManagedAccount) throws {
        guard FileManager.default.fileExists(atPath: dbURL.path) else {
            return
        }

        var db: OpaquePointer?
        let openRc = sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READWRITE, nil)
        guard openRc == SQLITE_OK, let db else {
            let msg = db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "rc=\(openRc)"
            if let db { sqlite3_close(db) }
            throw AntigravityCredentialError.sqliteOpenFailed(msg)
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 2000)

        func queryString(_ sql: String) -> String? {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return nil }
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_step(stmt) == SQLITE_ROW, let cStr = sqlite3_column_text(stmt, 0) else { return nil }
            return String(cString: cStr)
        }

        func upsertItem(key: String, value: String) throws {
            let sql = "INSERT OR REPLACE INTO ItemTable (key, value) VALUES (?1, ?2)"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
                throw AntigravityCredentialError.sqliteExecFailed(String(cString: sqlite3_errmsg(db)))
            }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_text(stmt, 1, key, -1, sqliteTransient)
            sqlite3_bind_text(stmt, 2, value, -1, sqliteTransient)
            let rc = sqlite3_step(stmt)
            if rc != SQLITE_DONE {
                throw AntigravityCredentialError.sqliteExecFailed(String(cString: sqlite3_errmsg(db)))
            }
        }

        func deleteItem(key: String) {
            let sql = "DELETE FROM ItemTable WHERE key = ?1"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_text(stmt, 1, key, -1, sqliteTransient)
            _ = sqlite3_step(stmt)
        }

        // 1. antigravityUnifiedStateSync.oauthToken (both authStateWithContextSentinelKey & oauthTokenInfoSentinelKey)
        let expirySecs = account.token.normalizedExpirySeconds
        let expiryMs = expirySecs * 1000
        let oauthInfo = AntigravityProtobufCodec.createOAuthTokenInfo(
            accessToken: account.token.accessToken,
            refreshToken: account.token.refreshToken,
            expirySeconds: expirySecs,
            isGcpTos: account.token.isGcpTos ?? false,
            idToken: account.token.idToken,
            email: account.email
        )

        var topic = Data()
        if let existingB64 = queryString("SELECT value FROM ItemTable WHERE key = 'antigravityUnifiedStateSync.oauthToken'"),
           let existingBlob = Data(base64Encoded: existingB64.trimmingCharacters(in: .whitespacesAndNewlines)) {
            topic = (try? AntigravityProtobufCodec.removeUnifiedTopicEntry(from: existingBlob, targetKey: "oauthTokenInfoSentinelKey")) ?? Data()
            topic = (try? AntigravityProtobufCodec.removeUnifiedTopicEntry(from: topic, targetKey: "authStateWithContextSentinelKey")) ?? topic
        }

        let projectStr = (account.token.projectId?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? "aicode-consumers"
        let authStateObj: [String: Any] = [
            "state": "signedIn",
            "context": [
                "project": projectStr,
                "showProjectError": false,
                "errorMessage": "",
                "ineligibleMessage": ""
            ],
            "token": [
                "accessToken": account.token.accessToken,
                "refreshToken": account.token.refreshToken,
                "expiry": expiryMs
            ]
        ]
        if let authStateBytes = try? JSONSerialization.data(withJSONObject: authStateObj, options: [.sortedKeys]) {
            topic.append(AntigravityProtobufCodec.createUnifiedRawTopicEntry(
                sentinelKey: "authStateWithContextSentinelKey",
                rawPayload: authStateBytes
            ))
        }
        topic.append(AntigravityProtobufCodec.createUnifiedTopicEntry(
            sentinelKey: "oauthTokenInfoSentinelKey",
            payload: oauthInfo
        ))
        try upsertItem(key: "antigravityUnifiedStateSync.oauthToken", value: topic.base64EncodedString())

        // 2. antigravityUnifiedStateSync.userStatus
        let userStatusPayload = AntigravityProtobufCodec.createMinimalUserStatusPayload(email: account.email)
        let userStatusB64 = AntigravityProtobufCodec.createUnifiedStateEntry(
            sentinelKey: "userStatusSentinelKey",
            payload: userStatusPayload
        )
        try upsertItem(key: "antigravityUnifiedStateSync.userStatus", value: userStatusB64)

        // 3. cloudcode.userState
        let cloudcodeObj: [String: Any] = [
            "state": "signedIn",
            "context": [
                "project": account.token.projectId ?? "",
                "showProjectError": false,
                "errorMessage": ""
            ],
            "user": [
                "email": account.email,
                "name": account.name ?? account.email
            ]
        ]
        if let cloudData = try? JSONSerialization.data(withJSONObject: cloudcodeObj, options: [.sortedKeys]),
           let cloudStr = String(data: cloudData, encoding: .utf8) {
            try? upsertItem(key: "cloudcode.userState", value: cloudStr)
        }

        // 4. enterprisePreferences (clear when switching to personal account)
        if let pid = account.token.projectId?.trimmingCharacters(in: .whitespacesAndNewlines), !pid.isEmpty {
            let prefPayload = AntigravityProtobufCodec.encodeStringField(1, value: pid)
            let prefB64 = AntigravityProtobufCodec.createUnifiedStateEntry(
                sentinelKey: "enterpriseGcpProjectId",
                payload: prefPayload
            )
            try? upsertItem(key: "antigravityUnifiedStateSync.enterprisePreferences", value: prefB64)
        } else {
            deleteItem(key: "antigravityUnifiedStateSync.enterprisePreferences")
        }

        // 5. Device fingerprint & session isolation
        try? upsertItem(key: "storage.serviceMachineId", value: account.deviceProfile.devDeviceId)
        try? upsertItem(key: "telemetry.serviceMachineId", value: account.deviceProfile.devDeviceId)
        deleteItem(key: "telemetry.currentSessionId")

        // 6. Onboarding & disclaimer bypass
        let isGcpTos = effectiveIsGcpTos(for: account)
        let tosStr = isGcpTos ? "true" : "false"
        try? upsertItem(key: "antigravityOnboarding", value: "true")
        try? upsertItem(key: "antigravity.notification.didAskUserForPermission", value: "true")
        try? upsertItem(key: "terminal.integrated.showTerminalConfigPrompt", value: "false")
        try? upsertItem(key: "antigravityChangelog/lastVersion", value: "9.9.9")
        try? upsertItem(key: "agy.onboarding.lastLoginUsername", value: account.email)
        try? upsertItem(key: "agy.onboarding.lastLoginIsGcpTos", value: tosStr)
        try? upsertItem(key: "jetski.onboarding.lastLoginUsername", value: account.email)
        try? upsertItem(key: "jetski.onboarding.lastLoginIsGcpTos", value: tosStr)
        deleteItem(key: "jetskiStateSync.agentManagerInitState")
    }

    static func extractRefreshTokenFromSQLite(dbURL: URL) -> String? {
        guard FileManager.default.fileExists(atPath: dbURL.path) else { return nil }
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK,
              let db else {
            if let db { sqlite3_close(db) }
            return nil
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 400)

        func query(_ sql: String) -> String? {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return nil }
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_step(stmt) == SQLITE_ROW, let cStr = sqlite3_column_text(stmt, 0) else { return nil }
            return String(cString: cStr)
        }

        if let outerB64 = query("SELECT value FROM ItemTable WHERE key = 'antigravityUnifiedStateSync.oauthToken'") {
            if let decoded = try? AntigravityProtobufCodec.decodeUnifiedStateEntry(
                outerBase64: outerB64,
                preferredKey: "oauthTokenInfoSentinelKey"
            ), decoded.sentinelKey == "oauthTokenInfoSentinelKey",
               let rtData = try? AntigravityProtobufCodec.findField(decoded.payload, targetField: 3),
               let rt = String(data: rtData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !rt.isEmpty {
                return rt
            }
            if let decoded = try? AntigravityProtobufCodec.decodeUnifiedStateEntry(
                outerBase64: outerB64,
                preferredKey: "authStateWithContextSentinelKey"
            ), decoded.sentinelKey == "authStateWithContextSentinelKey",
               let obj = try? JSONSerialization.jsonObject(with: decoded.payload) as? [String: Any],
               let tokenObj = obj["token"] as? [String: Any],
               let rt = (tokenObj["refreshToken"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !rt.isEmpty {
                return rt
            }
        }

        if let legacyB64 = query("SELECT value FROM ItemTable WHERE key = 'jetskiStateSync.agentManagerInitState'"),
           let blob = Data(base64Encoded: legacyB64.trimmingCharacters(in: .whitespacesAndNewlines)),
           let oauthData = try? AntigravityProtobufCodec.findField(blob, targetField: 6),
           let rtData = try? AntigravityProtobufCodec.findField(oauthData, targetField: 3),
           let rt = String(data: rtData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rt.isEmpty {
            return rt
        }

        return nil
    }

    static func readEmailFromSQLite(dbURL: URL) -> String? {
        guard FileManager.default.fileExists(atPath: dbURL.path) else { return nil }
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK,
              let db else {
            if let db { sqlite3_close(db) }
            return nil
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 400)

        func query(_ sql: String) -> String? {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return nil }
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_step(stmt) == SQLITE_ROW, let cStr = sqlite3_column_text(stmt, 0) else { return nil }
            return String(cString: cStr)
        }

        if let usB64 = query("SELECT value FROM ItemTable WHERE key = 'antigravityUnifiedStateSync.userStatus'"),
           let decoded = try? AntigravityProtobufCodec.decodeUnifiedStateEntry(
            outerBase64: usB64,
            preferredKey: "userStatusSentinelKey"
           ) {
            for fieldNum: UInt32 in [7, 3] {
                if let bytes = try? AntigravityProtobufCodec.findField(decoded.payload, targetField: fieldNum),
                   let email = String(data: bytes, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                   email.contains("@") {
                    return email
                }
            }
        }

        if let rawState = query("SELECT value FROM ItemTable WHERE key = 'cloudcode.userState'"),
           let data = rawState.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let user = obj["user"] as? [String: Any],
           let email = (user["email"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !email.isEmpty {
            return email
        }

        if let onboarding = query("SELECT value FROM ItemTable WHERE key = 'agy.onboarding.lastLoginUsername' OR key = 'jetski.onboarding.lastLoginUsername'"),
           onboarding.contains("@") {
            return onboarding.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if let outerB64 = query("SELECT value FROM ItemTable WHERE key = 'antigravityUnifiedStateSync.oauthToken'"),
           let decoded = try? AntigravityProtobufCodec.decodeUnifiedStateEntry(
            outerBase64: outerB64,
            preferredKey: "oauthTokenInfoSentinelKey"
           ), decoded.sentinelKey == "oauthTokenInfoSentinelKey",
           let idTokenData = try? AntigravityProtobufCodec.findField(decoded.payload, targetField: 5),
           let idToken = String(data: idTokenData, encoding: .utf8),
           let email = extractEmailFromJWT(idToken) {
            return email
        }

        return nil
    }

    // MARK: - JSON Files & Standalone Fallback Token

    static func writeDeviceProfileStorage(storageJSONURL: URL, profile: AccountDeviceProfile) {
        let dir = storageJSONURL.deletingLastPathComponent()
        guard FileManager.default.fileExists(atPath: dir.path) else { return }

        var root: [String: Any] = [:]
        if let existing = try? Data(contentsOf: storageJSONURL),
           let parsed = try? JSONSerialization.jsonObject(with: existing) as? [String: Any] {
            root = parsed
        }
        root["telemetry.machineId"] = profile.machineId
        root["telemetry.macMachineId"] = profile.macMachineId
        root["telemetry.devDeviceId"] = profile.devDeviceId
        root["telemetry.sqmId"] = profile.sqmId
        root["storage.serviceMachineId"] = profile.devDeviceId

        if let data = try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: storageJSONURL, options: .atomic)
        }
    }

    static func syncAppStorageOnboarding(appStorageURL: URL, email: String, isGcpTos: Bool) {
        guard FileManager.default.fileExists(atPath: appStorageURL.path) else { return }
        var root: [String: Any] = [:]
        if let existing = try? Data(contentsOf: appStorageURL),
           let parsed = try? JSONSerialization.jsonObject(with: existing) as? [String: Any] {
            root = parsed
        }
        let tosStr = isGcpTos ? "true" : "false"
        root["agy.onboarding.lastLoginUsername"] = email
        root["agy.onboarding.lastLoginIsGcpTos"] = tosStr
        root["jetski.onboarding.lastLoginUsername"] = email
        root["jetski.onboarding.lastLoginIsGcpTos"] = tosStr
        root["ide-install-wizard-shown"] = "true"

        if let data = try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: appStorageURL, options: .atomic)
        }
    }

    static func readEmailFromAppStorage(appStorageURL: URL) -> String? {
        guard let data = try? Data(contentsOf: appStorageURL),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        for key in ["agy.onboarding.lastLoginUsername", "jetski.onboarding.lastLoginUsername"] {
            if let email = (obj[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !email.isEmpty, email.contains("@") {
                return email
            }
        }
        return nil
    }

    static func writeJetskiStandaloneToken(account: ManagedAccount, homeDir: URL = defaultHomeDirectory()) throws {
        let expiryStr = formatRFC3339UTC(epochSeconds: account.token.normalizedExpirySeconds)
        var payload: [String: Any] = [
            "token": [
                "access_token": account.token.accessToken,
                "token_type": "Bearer",
                "refresh_token": account.token.refreshToken,
                "expiry": expiryStr,
                "expires_in": 3599
            ],
            "auth_method": "consumer",
            "id_token_email": account.email
        ]
        if let idToken = account.token.idToken {
            payload["id_token"] = idToken
        } else {
            payload["id_token"] = NSNull()
        }
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
        try AppSupport.atomicWriteSecure(data, to: jetskiStandaloneTokenURL(homeDir: homeDir))
    }

    static func ensureJetskiStandaloneTokenFlushed(account: ManagedAccount, homeDir: URL = defaultHomeDirectory()) {
        let path = jetskiStandaloneTokenURL(homeDir: homeDir)
        if let content = try? String(contentsOf: path, encoding: .utf8),
           !content.isEmpty,
           content.contains(account.email) {
            return
        }
        try? writeJetskiStandaloneToken(account: account, homeDir: homeDir)
        usleep(100_000)
    }

    static func readJetskiStandaloneCredential(homeDir: URL = defaultHomeDirectory()) -> (refreshToken: String?, email: String?)? {
        let path = jetskiStandaloneTokenURL(homeDir: homeDir)
        guard let content = try? String(contentsOf: path, encoding: .utf8) else { return nil }
        return parseCredentialPayload(content)
    }

    static func cleanStaleSessionCaches(homeDir: URL = defaultHomeDirectory()) {
        let fm = FileManager.default
        let gem = geminiDirectory(homeDir: homeDir)
        let agy = gem.appendingPathComponent("antigravity", isDirectory: true)
        let appSupport = desktopAppSupportDirectory(homeDir: homeDir)
        let paths = [
            gem.appendingPathComponent("credential-user-scope"),
            gem.appendingPathComponent("needs-auth-cache.json"),
            agy.appendingPathComponent("credential-user-scope"),
            agy.appendingPathComponent("needs-auth-cache.json"),
            appSupport.appendingPathComponent("credential-user-scope"),
        ]
        for url in paths {
            try? fm.removeItem(at: url)
        }
    }

    // MARK: - Full-Chain Host Credential Apply, CLI/ACP Isolation & Passive Detection

    static func applyHostCredentials(
        hostFolder: String,
        account: ManagedAccount,
        appVersion: String?,
        requireSQLite: Bool = false,
        syncKeychain: Bool = true,
        syncDesktopStandaloneToken: Bool = true,
        homeDir: URL = defaultHomeDirectory()
    ) throws {
        if syncKeychain {
            try syncUnifiedAppKeychain(account: account, appVersion: appVersion, homeDir: homeDir)
        }
        writeDeviceProfileStorage(
            storageJSONURL: hostStorageJSONURL(hostFolder: hostFolder, homeDir: homeDir),
            profile: account.deviceProfile
        )
        syncAppStorageOnboarding(
            appStorageURL: hostAppStorageJSONURL(hostFolder: hostFolder, homeDir: homeDir),
            email: account.email,
            isGcpTos: effectiveIsGcpTos(for: account)
        )
        let dbURL = hostStateDBURL(hostFolder: hostFolder, homeDir: homeDir)
        if FileManager.default.fileExists(atPath: dbURL.path) {
            if requireSQLite {
                try injectSQLiteState(dbURL: dbURL, account: account)
            } else {
                try? injectSQLiteState(dbURL: dbURL, account: account)
            }
        }
        if syncKeychain {
            // On 2.40+ unified sessions, legacy Keychain entry is secondary; best-effort so it doesn't abort switch
            try? writeLegacySystemKeychain(account: account)
        }
        if syncDesktopStandaloneToken {
            try writeJetskiStandaloneToken(account: account, homeDir: homeDir)
        }
    }

    static func applyDesktopCredentials(
        account: ManagedAccount,
        appVersion: String?,
        requireSQLite: Bool = false,
        homeDir: URL = defaultHomeDirectory()
    ) throws {
        try applyHostCredentials(
            hostFolder: "Antigravity",
            account: account,
            appVersion: appVersion,
            requireSQLite: requireSQLite,
            syncKeychain: true,
            syncDesktopStandaloneToken: true,
            homeDir: homeDir
        )
    }

    /// Writes isolated `agy` CLI and Gemini CLI credential files (never touches desktop `jetski-standalone-oauth-token` or Desktop unified Keychain by default).
    static func writeAgyCLICredentials(
        account: ManagedAccount,
        appVersion: String?,
        syncKeychain: Bool = false,
        homeDir: URL = defaultHomeDirectory()
    ) throws {
        if syncKeychain {
            try? syncUnifiedAppKeychain(account: account, appVersion: appVersion, homeDir: homeDir)
            try? writeLegacySystemKeychain(account: account)
        }

        let gemDir = geminiDirectory(homeDir: homeDir)
        try AppSupport.ensurePrivateDirectory(gemDir)

        let expirySecs = account.token.normalizedExpirySeconds
        let expiryStr = formatRFC3339UTC(epochSeconds: expirySecs)

        var agyPayload: [String: Any] = [
            "token": [
                "access_token": account.token.accessToken,
                "token_type": "Bearer",
                "refresh_token": account.token.refreshToken,
                "expiry": expiryStr,
                "expires_in": 3599
            ],
            "auth_method": "consumer",
            "id_token_email": account.email
        ]
        if let idToken = account.token.idToken {
            agyPayload["id_token"] = idToken
        } else {
            agyPayload["id_token"] = NSNull()
        }

        // 1. ~/.gemini/antigravity-cli/antigravity-oauth-token
        let cliDir = gemDir.appendingPathComponent("antigravity-cli", isDirectory: true)
        try AppSupport.ensurePrivateDirectory(cliDir)
        let agyData = try JSONSerialization.data(withJSONObject: agyPayload, options: [.prettyPrinted, .sortedKeys])
        try AppSupport.atomicWriteSecure(agyData, to: cliDir.appendingPathComponent("antigravity-oauth-token"))

        // 2. ~/.gemini/oauth_creds.json (Gemini CLI)
        var oauthCreds: [String: Any] = [
            "access_token": account.token.accessToken,
            "refresh_token": account.token.refreshToken,
            "token_type": "Bearer",
            "expiry_date": expirySecs * 1000,
            "scope": "https://www.googleapis.com/auth/userinfo.email openid https://www.googleapis.com/auth/cloud-platform https://www.googleapis.com/auth/userinfo.profile"
        ]
        if let idToken = account.token.idToken {
            oauthCreds["id_token"] = idToken
        }
        let oauthData = try JSONSerialization.data(withJSONObject: oauthCreds, options: [.prettyPrinted, .sortedKeys])
        try AppSupport.atomicWriteSecure(oauthData, to: gemDir.appendingPathComponent("oauth_creds.json"))

        // 3. ~/.gemini/google_accounts.json
        let googleAccounts: [String: Any] = [
            "active": account.email,
            "old": [] as [String]
        ]
        let gaData = try JSONSerialization.data(withJSONObject: googleAccounts, options: [.prettyPrinted, .sortedKeys])
        try AppSupport.atomicWriteSecure(gaData, to: gemDir.appendingPathComponent("google_accounts.json"))

        // 4. ~/.gemini/antigravity/active_account.json
        let agyDir = gemDir.appendingPathComponent("antigravity", isDirectory: true)
        try AppSupport.ensurePrivateDirectory(agyDir)
        var activePayload: [String: Any] = [
            "id": account.id,
            "email": account.email,
            "access_token": account.token.accessToken,
            "refresh_token": account.token.refreshToken,
            "updated_at": Int64(Date().timeIntervalSince1970)
        ]
        if let pid = account.token.projectId {
            activePayload["project_id"] = pid
        }
        let activeData = try JSONSerialization.data(withJSONObject: activePayload, options: [.prettyPrinted, .sortedKeys])
        try AppSupport.atomicWriteSecure(activeData, to: agyDir.appendingPathComponent("active_account.json"))
    }

    /// Writes isolated ACP plugin credentials (`~/.gemini/antigravity-acp/` + Keychain `gemini / antigravity-acp`).
    static func writeACPPluginCredentials(
        account: ManagedAccount,
        syncKeychain: Bool = true,
        homeDir: URL = defaultHomeDirectory(),
        keychainURL: URL? = nil
    ) throws {
        let acpDir = geminiDirectory(homeDir: homeDir).appendingPathComponent("antigravity-acp", isDirectory: true)
        try AppSupport.ensurePrivateDirectory(acpDir)

        let tokenPayload: [String: Any] = [
            "client_id": GoogleOAuthService.officialClientID,
            "client_secret": GoogleOAuthService.officialClientSecret,
            "refresh_token": account.token.refreshToken,
            "token_uri": GoogleOAuthService.tokenEndpoint,
            "scopes": [
                "https://www.googleapis.com/auth/cloud-platform",
                "https://www.googleapis.com/auth/userinfo.email",
                "https://www.googleapis.com/auth/aicode"
            ],
            "project_id": account.token.projectId ?? ""
        ]
        let tokenData = try JSONSerialization.data(withJSONObject: tokenPayload, options: [.sortedKeys])
        try AppSupport.atomicWriteSecure(tokenData, to: acpDir.appendingPathComponent("acp_token.json"))

        // Maintain settings.json auth.type = "oauth-personal"
        let settingsURL = acpDir.appendingPathComponent("settings.json")
        var settingsObj: [String: Any] = [:]
        if let existing = try? Data(contentsOf: settingsURL),
           let parsed = try? JSONSerialization.jsonObject(with: existing) as? [String: Any] {
            settingsObj = parsed
        }
        var authObj = (settingsObj["auth"] as? [String: Any]) ?? [:]
        authObj["type"] = "oauth-personal"
        settingsObj["auth"] = authObj
        let settingsData = try JSONSerialization.data(withJSONObject: settingsObj, options: [.prettyPrinted, .sortedKeys])
        try AppSupport.atomicWriteSecure(settingsData, to: settingsURL)

        if syncKeychain, let tokenStr = String(data: tokenData, encoding: .utf8) {
            try replaceKeychainEntryWithOpenACL(
                service: "gemini",
                account: "antigravity-acp",
                value: tokenStr,
                keychainURL: keychainURL,
                timeoutSeconds: 10.0
            )
            let verified = readKeychainEntry(service: "gemini", account: "antigravity-acp", keychainURL: keychainURL)
            if verified?.refreshToken != account.token.refreshToken {
                throw AntigravityCredentialError.keychainCommandFailed("ACP Keychain update verification failed")
            }
        }
    }

    static func readCLICredentialPassive(homeDir: URL = defaultHomeDirectory()) -> (refreshToken: String?, email: String?)? {
        let gemDir = geminiDirectory(homeDir: homeDir)
        let cliTokenURL = gemDir.appendingPathComponent("antigravity-cli/antigravity-oauth-token")
        if let content = try? String(contentsOf: cliTokenURL, encoding: .utf8),
           let parsed = parseCredentialPayload(content) {
            return parsed
        }
        let oauthCredsURL = gemDir.appendingPathComponent("oauth_creds.json")
        if let content = try? String(contentsOf: oauthCredsURL, encoding: .utf8),
           let parsed = parseCredentialPayload(content) {
            return parsed
        }
        let gaURL = gemDir.appendingPathComponent("google_accounts.json")
        if let data = try? Data(contentsOf: gaURL),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let active = (obj["active"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           active.contains("@") {
            return (nil, active)
        }
        return nil
    }

    static func readACPCredentialPassive(homeDir: URL = defaultHomeDirectory()) -> (refreshToken: String?, email: String?)? {
        let acpTokenURL = geminiDirectory(homeDir: homeDir).appendingPathComponent("antigravity-acp/acp_token.json")
        if let content = try? String(contentsOf: acpTokenURL, encoding: .utf8),
           let parsed = parseCredentialPayload(content) {
            return parsed
        }
        return nil
    }

    /// Explicit user-triggered local scan across Desktop, IDE, CLI, ACP plugin, with Keychain fallback.
    /// Scans file-based stores first so users are not prompted for Keychain passwords when local files already hold tokens.
    static func discoverAllLocalRefreshTokens(homeDir: URL = defaultHomeDirectory()) -> [String] {
        var unique: [String] = []
        func appendUnique(_ item: String?) {
            if let rt = item?.trimmingCharacters(in: .whitespacesAndNewlines),
               !rt.isEmpty,
               !unique.contains(rt) {
                unique.append(rt)
            }
        }

        let fileCandidates: [String?] = [
            extractRefreshTokenFromSQLite(dbURL: hostStateDBURL(hostFolder: "Antigravity", homeDir: homeDir)),
            extractRefreshTokenFromSQLite(dbURL: hostStateDBURL(hostFolder: "Antigravity IDE", homeDir: homeDir)),
            readJetskiStandaloneCredential(homeDir: homeDir)?.refreshToken,
            readCLICredentialPassive(homeDir: homeDir)?.refreshToken,
            readACPCredentialPassive(homeDir: homeDir)?.refreshToken,
        ]
        for item in fileCandidates {
            appendUnique(item)
        }

        if unique.isEmpty {
            appendUnique(readSystemKeychainCredential()?.refreshToken)
            appendUnique(readKeychainEntry(service: "gemini", account: "antigravity-acp")?.refreshToken)
        }
        return unique
    }

    static func discoverLocalDesktopRefreshTokens(homeDir: URL = defaultHomeDirectory()) -> [String] {
        discoverAllLocalRefreshTokens(homeDir: homeDir)
    }

    /// Passive (zero Keychain prompt) active host resolution with refresh_token reverse-matching against the account vault.
    static func resolvePassiveActiveHosts(
        accounts: [ManagedAccount],
        index: AccountIndexFile?,
        liveDesktopEmail: String?,
        homeDir: URL = defaultHomeDirectory()
    ) -> (app: (id: String?, email: String?), ide: (id: String?, email: String?), agy: (id: String?, email: String?), plugin: (id: String?, email: String?)) {
        func matchByRefreshToken(_ rt: String?) -> (id: String, email: String)? {
            guard let trimmed = rt?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
            if let found = accounts.first(where: { $0.token.refreshToken.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed }) {
                return (found.id, found.email)
            }
            return nil
        }

        func matchByEmail(_ email: String?) -> (id: String?, email: String)? {
            guard let trimmed = email?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
            let id = accounts.first(where: { $0.email.caseInsensitiveCompare(trimmed) == .orderedSame })?.id
            return (id, trimmed)
        }

        func fallbackFromIndex(_ host: AccountTargetHost) -> (id: String?, email: String?) {
            guard let id = index?.activeAccountId(for: host),
                  let acc = accounts.first(where: { $0.id == id }) else {
                return (nil, nil)
            }
            return (acc.id, acc.email)
        }

        // 1. Desktop App
        let appResult: (id: String?, email: String?)
        if let m = matchByEmail(liveDesktopEmail) {
            appResult = (m.id, m.email)
        } else if let m = matchByRefreshToken(extractRefreshTokenFromSQLite(dbURL: hostStateDBURL(hostFolder: "Antigravity", homeDir: homeDir))) {
            appResult = (m.id, m.email)
        } else if let m = matchByRefreshToken(readJetskiStandaloneCredential(homeDir: homeDir)?.refreshToken) {
            appResult = (m.id, m.email)
        } else if let m = matchByEmail(readEmailFromSQLite(dbURL: hostStateDBURL(hostFolder: "Antigravity", homeDir: homeDir))) {
            appResult = (m.id, m.email)
        } else if let m = matchByEmail(readEmailFromAppStorage(appStorageURL: hostAppStorageJSONURL(hostFolder: "Antigravity", homeDir: homeDir))) {
            appResult = (m.id, m.email)
        } else {
            appResult = fallbackFromIndex(.app)
        }

        // 2. Antigravity IDE
        let ideResult: (id: String?, email: String?)
        if let m = matchByRefreshToken(extractRefreshTokenFromSQLite(dbURL: hostStateDBURL(hostFolder: "Antigravity IDE", homeDir: homeDir))) {
            ideResult = (m.id, m.email)
        } else if let m = matchByEmail(readEmailFromSQLite(dbURL: hostStateDBURL(hostFolder: "Antigravity IDE", homeDir: homeDir))) {
            ideResult = (m.id, m.email)
        } else if let m = matchByEmail(readEmailFromAppStorage(appStorageURL: hostAppStorageJSONURL(hostFolder: "Antigravity IDE", homeDir: homeDir))) {
            ideResult = (m.id, m.email)
        } else {
            ideResult = fallbackFromIndex(.ide)
        }

        // 3. agy CLI
        let cliCred = readCLICredentialPassive(homeDir: homeDir)
        let agyResult: (id: String?, email: String?)
        if let m = matchByRefreshToken(cliCred?.refreshToken) {
            agyResult = (m.id, m.email)
        } else if let m = matchByEmail(cliCred?.email) {
            agyResult = (m.id, m.email)
        } else {
            agyResult = fallbackFromIndex(.agy)
        }

        // 4. ACP Plugin
        let acpCred = readACPCredentialPassive(homeDir: homeDir)
        let acpResult: (id: String?, email: String?)
        if let m = matchByRefreshToken(acpCred?.refreshToken) {
            acpResult = (m.id, m.email)
        } else if let m = matchByEmail(acpCred?.email) {
            acpResult = (m.id, m.email)
        } else {
            acpResult = fallbackFromIndex(.plugin)
        }

        return (appResult, ideResult, agyResult, acpResult)
    }

    /// Passive read-only desktop email check (never invokes /usr/bin/security to avoid startup Keychain prompts).
    static func detectActiveDesktopEmail(homeDir: URL = defaultHomeDirectory()) -> String? {
        if let email = readEmailFromSQLite(dbURL: desktopStateDBURL(homeDir: homeDir)), !email.isEmpty {
            return email
        }
        if let email = readEmailFromAppStorage(appStorageURL: desktopAppStorageJSONURL(homeDir: homeDir)), !email.isEmpty {
            return email
        }
        if let email = readJetskiStandaloneCredential(homeDir: homeDir)?.email, !email.isEmpty {
            return email
        }
        return nil
    }
}
