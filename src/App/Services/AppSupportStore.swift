import Darwin
import Foundation

struct AppSupport {
    let sourceApp: URL
    let geminiSourceApp: URL
    private let customRoot: URL?
    private let customPluginsRoot: URL?

    init(
        sourceApp: URL = URL(fileURLWithPath: "/Applications/Antigravity.app"),
        geminiSourceApp: URL = URL(fileURLWithPath: "/Applications/Gemini.app"),
        rootOverride: URL? = nil,
        pluginsRoot: URL? = nil
    ) {
        self.sourceApp = sourceApp
        self.geminiSourceApp = geminiSourceApp
        self.customRoot = rootOverride
        self.customPluginsRoot = pluginsRoot
    }

    func sourceApp(for target: ProxyTargetApp) -> URL {
        switch target {
        case .antigravity: return sourceApp
        case .gemini: return geminiSourceApp
        }
    }

    func runtimeApp(for target: ProxyTargetApp) -> URL {
        runtimeRoot.appendingPathComponent(target.runtimeBundleName, isDirectory: true)
    }

    func entitlementsURL(for target: ProxyTargetApp) -> URL {
        switch target {
        case .antigravity: return root.appendingPathComponent("antigravity-pilot.entitlements.plist")
        case .gemini: return root.appendingPathComponent("gemini-pilot.entitlements.plist")
        }
    }

    var root: URL {
        customRoot ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Antigravity Pilot", isDirectory: true)
    }

    var legacyRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Antigravity Proxy", isDirectory: true)
    }

    var runtimeRoot: URL {
        root.appendingPathComponent("Runtime", isDirectory: true)
    }

    var runtimeApp: URL {
        runtimeRoot.appendingPathComponent("Antigravity-Pilot.app", isDirectory: true)
    }

    var legacyRuntimeApp: URL {
        legacyRoot
            .appendingPathComponent("Runtime", isDirectory: true)
            .appendingPathComponent("Antigravity-Proxy.app", isDirectory: true)
    }

    var configURL: URL {
        root.appendingPathComponent("config.json")
    }

    var legacyConfigURL: URL {
        legacyRoot.appendingPathComponent("config.json")
    }

    var externalProxyEnvURL: URL {
        root.appendingPathComponent("proxy.env")
    }

    var pilotPIDURL: URL {
        root.appendingPathComponent("pilot.pid")
    }

    var usageCacheURL: URL {
        root.appendingPathComponent("usage_cache.json")
    }

    var customPricingURL: URL {
        root.appendingPathComponent("custom_pricing.json")
    }

    var syncedPricingCatalogURL: URL {
        root.appendingPathComponent("synced_pricing_catalog.json")
    }

    var pricingSyncStateURL: URL {
        root.appendingPathComponent("pricing_sync_state.json")
    }

    var lastKnownTierURL: URL {
        root.appendingPathComponent("last_known_tier.json")
    }

    var lastKnownQuotaPoolsURL: URL {
        root.appendingPathComponent("last_known_quota_pools.json")
    }

    var hookEventsURL: URL {
        root.appendingPathComponent("hook_events.jsonl")
    }

    var quotaNotificationStateURL: URL {
        root.appendingPathComponent("quota_notification_state.json")
    }

    var cleanupJournalURL: URL {
        root.appendingPathComponent("cleanup_journal.json")
    }

    var proactiveAlertStateURL: URL {
        root.appendingPathComponent("proactive_alert_state.json")
    }

    var updatesDirectory: URL {
        root.appendingPathComponent("Updates", isDirectory: true)
    }

    var antigravityUpdatesDirectory: URL {
        updatesDirectory.appendingPathComponent("Antigravity", isDirectory: true)
    }

    var geminiUpdatesDirectory: URL {
        updatesDirectory.appendingPathComponent("Gemini", isDirectory: true)
    }

    func updatesDirectory(for target: ProxyTargetApp) -> URL {
        switch target {
        case .antigravity: return antigravityUpdatesDirectory
        case .gemini: return geminiUpdatesDirectory
        }
    }

    var antigravitySharedPendingZipURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches/com.google.antigravity/pending/Antigravity.zip")
    }

    var runtimeShipItCacheDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches/com.google.antigravity.pilot.runtime.ShipIt", isDirectory: true)
    }

    var pluginsRoot: URL {
        customPluginsRoot ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".gemini/config/plugins", isDirectory: true)
    }

    var mcpPluginDirectory: URL {
        pluginsRoot.appendingPathComponent("antigravity-pilot", isDirectory: true)
    }

    var signingDirectory: URL {
        root.appendingPathComponent("Signing", isDirectory: true)
    }

    var signingKeychainURL: URL {
        signingDirectory.appendingPathComponent("pilot-codesign.keychain-db")
    }

    var signingPassphraseURL: URL {
        signingDirectory.appendingPathComponent(".keychain-pass")
    }

    var signingCertificateURL: URL {
        signingDirectory.appendingPathComponent("pilot-codesign.cer")
    }

    var accountsDirectory: URL {
        root.appendingPathComponent("Accounts", isDirectory: true)
    }

    var accountsIndexURL: URL {
        accountsDirectory.appendingPathComponent("index.json")
    }

    var accountAutomationConfigURL: URL {
        accountsDirectory.appendingPathComponent("automation.json")
    }

    var accountUnifiedTemplateURL: URL {
        accountsDirectory.appendingPathComponent("unified_template.json")
    }

    var accountBackupsDirectory: URL {
        root.appendingPathComponent("AccountBackups", isDirectory: true)
    }

    func ensureRoot() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    static func ensurePrivateDirectory(_ dir: URL) throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
    }

    /// Atomically writes sensitive file content with 0600 permissions from creation (eliminating TOCTOU window).
    /// Pass `restrictParentDirectory: false` when exporting to user-selected external folders (e.g. Desktop/Downloads).
    static func atomicWriteSecure(_ data: Data, to url: URL, restrictParentDirectory: Bool = true) throws {
        let parent = url.deletingLastPathComponent()
        if restrictParentDirectory {
            try ensurePrivateDirectory(parent)
        } else {
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        }

        let tmpURL = parent.appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        let fd = open(tmpURL.path, O_WRONLY | O_CREAT | O_EXCL, S_IRUSR | S_IWUSR)
        guard fd >= 0 else {
            throw NSError(
                domain: NSPOSIXErrorDomain,
                code: Int(errno),
                userInfo: [NSLocalizedDescriptionKey: "Failed to create secure temp file: \(tmpURL.path)"]
            )
        }

        var writeError: Error?
        data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var remaining = rawBuf.count
            var offset = 0
            while remaining > 0 {
                let written = Darwin.write(fd, base.advanced(by: offset), remaining)
                if written < 0 {
                    if errno == EINTR { continue }
                    writeError = NSError(
                        domain: NSPOSIXErrorDomain,
                        code: Int(errno),
                        userInfo: [NSLocalizedDescriptionKey: "Failed to write secure file: \(url.lastPathComponent)"]
                    )
                    break
                }
                offset += written
                remaining -= written
            }
        }
        _ = Darwin.fsync(fd)
        _ = Darwin.close(fd)

        if let writeError {
            try? FileManager.default.removeItem(at: tmpURL)
            throw writeError
        }

        if Darwin.rename(tmpURL.path, url.path) != 0 {
            let errCode = Int(errno)
            try? FileManager.default.removeItem(at: tmpURL)
            throw NSError(
                domain: NSPOSIXErrorDomain,
                code: errCode,
                userInfo: [NSLocalizedDescriptionKey: "Failed to atomically move file to \(url.path)"]
            )
        }
        _ = Darwin.chmod(url.path, S_IRUSR | S_IWUSR)
    }

    func loadConfig() throws -> ProxyConfig {
        if let data = try? Data(contentsOf: configURL) {
            return try JSONDecoder().decode(ProxyConfig.self, from: data)
        }
        let legacyData = try Data(contentsOf: legacyConfigURL)
        let migrated = try JSONDecoder().decode(ProxyConfig.self, from: legacyData)
        try? saveConfig(migrated)
        return migrated
    }

    func saveConfig(_ config: ProxyConfig) throws {
        try ensureRoot()
        let data = try JSONEncoder().encode(config)
        try data.write(to: configURL, options: .atomic)
    }
}
