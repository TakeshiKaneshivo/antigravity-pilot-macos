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

    func ensureRoot() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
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
