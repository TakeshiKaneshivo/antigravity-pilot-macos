import Foundation

enum OAuthClientKind: String, Codable, CaseIterable, Identifiable, Equatable, Sendable {
    case standard = "antigravity"
    case enterpriseGCP = "antigravity_gcp"

    var id: String { rawValue }

    var isGcpTos: Bool {
        self == .enterpriseGCP
    }

    static func resolve(_ raw: String?) -> OAuthClientKind {
        let normalized = (raw ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        if normalized == OAuthClientKind.enterpriseGCP.rawValue
            || normalized == "enterprise"
            || normalized.contains("gcp")
            || normalized.contains("vertex") {
            return .enterpriseGCP
        }
        return .standard
    }
}

struct AccountTokenInfo: Codable, Equatable, Sendable {
    var accessToken: String
    var refreshToken: String
    var expiresIn: Int64?
    var tokenType: String?
    var expiryTimestamp: Int64?
    var projectId: String?
    var idToken: String?
    var oauthClientKey: String?
    var isGcpTos: Bool?

    var normalizedExpirySeconds: Int64 {
        let raw = expiryTimestamp ?? (Int64(Date().timeIntervalSince1970) + (expiresIn ?? 3600))
        return raw > 10_000_000_000 ? raw / 1000 : raw
    }

    var isExpiringSoon: Bool {
        let now = Int64(Date().timeIntervalSince1970)
        return normalizedExpirySeconds <= now + 300
    }
}

struct AccountDeviceProfile: Codable, Equatable, Sendable {
    var machineId: String
    var macMachineId: String
    var devDeviceId: String
    var sqmId: String

    private static let auth0Chars = Array("abcdefghijklmnopqrstuvwxyz0123456789")

    static func generate() -> AccountDeviceProfile {
        var randChars = String()
        randChars.reserveCapacity(32)
        for _ in 0..<32 {
            let idx = Int.random(in: 0..<auth0Chars.count)
            randChars.append(auth0Chars[idx])
        }
        return AccountDeviceProfile(
            machineId: "auth0|user_\(randChars)",
            macMachineId: UUID().uuidString.lowercased(),
            devDeviceId: UUID().uuidString.lowercased(),
            sqmId: "{\(UUID().uuidString.uppercased())}"
        )
    }
}

struct AccountWindowQuota: Codable, Equatable, Sendable {
    var remainingFraction: Double
    var resetTimeEpoch: TimeInterval?

    var clampedFraction: Double {
        min(max(remainingFraction, 0.0), 1.0)
    }

    var percentage: Int {
        Int((clampedFraction * 100.0).rounded())
    }

    var resetDate: Date? {
        resetTimeEpoch.map { Date(timeIntervalSince1970: $0) }
    }

    func compactResetText(now: Date = Date()) -> String {
        guard let resetDate else { return "--" }
        let seconds = Int(resetDate.timeIntervalSince(now))
        if seconds <= 0 { return "0m" }
        let days = seconds / 86400
        let hours = (seconds % 86400) / 3600
        let mins = (seconds % 3600) / 60
        if days > 0 {
            return String(format: "%dd%02dh", days, hours)
        }
        if hours > 0 {
            return String(format: "%dh%02dm", hours, mins)
        }
        return "\(max(1, mins))m"
    }
}

struct AccountPoolQuota: Codable, Equatable, Sendable {
    var window5h: AccountWindowQuota?
    var window7d: AccountWindowQuota?

    var effectiveFraction: Double? {
        switch (window5h?.clampedFraction, window7d?.clampedFraction) {
        case let (a?, b?):
            return min(a, b)
        case let (a?, nil):
            return a
        case let (nil, b?):
            return b
        case (nil, nil):
            return nil
        }
    }

    var effectivePercentage: Int? {
        effectiveFraction.map { Int(($0 * 100.0).rounded()) }
    }
}

struct AccountQuotaSnapshot: Codable, Equatable, Sendable {
    var gemini: AccountPoolQuota
    var claude: AccountPoolQuota
    var subscriptionTier: SubscriptionTierKind
    var rawTier: String?
    var isForbidden: Bool
    var forbiddenReason: String?
    var lastUpdatedEpoch: TimeInterval

    var lastUpdated: Date {
        Date(timeIntervalSince1970: lastUpdatedEpoch)
    }

    /// Compares actual quota and tier data while ignoring `lastUpdatedEpoch` to avoid redundant disk writes.
    func hasSameQuotaData(as other: AccountQuotaSnapshot?) -> Bool {
        guard let other else { return false }
        return gemini == other.gemini
            && claude == other.claude
            && subscriptionTier == other.subscriptionTier
            && rawTier == other.rawTier
            && isForbidden == other.isForbidden
            && forbiddenReason == other.forbiddenReason
    }
}

struct ManagedAccount: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var email: String
    var name: String?
    var disabled: Bool
    var disabledReason: String?
    var token: AccountTokenInfo
    var deviceProfile: AccountDeviceProfile
    var quota: AccountQuotaSnapshot?
    var createdAtEpoch: TimeInterval
    var lastUsedEpoch: TimeInterval?

    var displayTier: SubscriptionTierKind {
        quota?.subscriptionTier ?? .unknown
    }

    var tierBadgeText: String {
        if let raw = quota?.rawTier?.uppercased() {
            if raw.contains("ULTRA") || raw.contains("HELIUM") { return "Ultra" }
            if raw.contains("ENTERPRISE") || raw.contains("PAYGO") { return "Enterprise" }
            if raw.contains("PLUS") { return "Plus" }
            if raw.contains("PRO") || raw.contains("PREMIUM") || raw.contains("STANDARD") { return "Pro" }
            if raw.contains("FREE") { return "Free" }
        }
        switch displayTier {
        case .ultra: return "Ultra"
        case .pro: return "Pro"
        case .free: return "Free"
        case .unknown: return "Standard"
        }
    }

    var geminiEffectivePercent: Int? {
        quota?.gemini.effectivePercentage
    }

    var claudeEffectivePercent: Int? {
        quota?.claude.effectivePercentage
    }

    var isHealthyReady: Bool {
        guard !disabled, quota?.isForbidden != true else { return false }
        if let g = geminiEffectivePercent {
            return g >= 25
        }
        return true
    }

    var isLowQuotaWarning: Bool {
        guard !disabled, quota?.isForbidden != true else { return false }
        if let g = geminiEffectivePercent, g < 25 {
            return true
        }
        return false
    }

    static func isSafeAccountId(_ id: String) -> Bool {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed == id,
              trimmed.count <= 128,
              trimmed != ".",
              trimmed != "..",
              !trimmed.contains(".."),
              !trimmed.contains("/"),
              !trimmed.contains("\\") else {
            return false
        }
        return !trimmed.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }
}

struct AccountIndexEntry: Codable, Equatable, Sendable {
    var id: String
    var email: String
    var name: String?
    var disabled: Bool
    var createdAtEpoch: TimeInterval
    var lastUsedEpoch: TimeInterval?
}

struct AccountIndexFile: Codable, Equatable, Sendable {
    var version: String = "2.0"
    var accounts: [AccountIndexEntry] = []
    var currentAccountId: String?
    var currentAppAccountId: String?
    var currentIdeAccountId: String?
    var currentAgyAccountId: String?
    var currentAcpAccountId: String?

    func activeAccountId(for host: AccountTargetHost) -> String? {
        switch host {
        case .app: return currentAppAccountId ?? currentAccountId
        case .ide: return currentIdeAccountId
        case .agy: return currentAgyAccountId
        case .plugin: return currentAcpAccountId
        case .all: return currentAccountId ?? currentAppAccountId
        }
    }

    mutating func setActiveAccountId(_ id: String?, for host: AccountTargetHost) {
        switch host {
        case .app:
            currentAppAccountId = id
            currentAccountId = id
        case .ide:
            currentIdeAccountId = id
        case .agy:
            currentAgyAccountId = id
        case .plugin:
            currentAcpAccountId = id
        case .all:
            currentAccountId = id
            currentAppAccountId = id
            currentIdeAccountId = id
            currentAgyAccountId = id
            currentAcpAccountId = id
        }
    }
}

enum AccountTargetHost: String, Codable, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case app = "app"
    case ide = "ide"
    case agy = "agy"
    case plugin = "plugin"
    case all = "all"

    var id: String { rawValue }

    static let individualHosts: [AccountTargetHost] = [.app, .ide, .agy, .plugin]

    func displayLabel(_ lang: AppLanguage) -> String {
        switch self {
        case .app: return "Desktop"
        case .ide: return "IDE"
        case .agy: return "CLI"
        case .plugin: return "ACP"
        case .all:
            return L10n.t(zhHans: "全部", zhHant: "全部", en: "All", ru: "Все", lang)
        }
    }

    var badgeLabel: String {
        switch self {
        case .app: return "Desktop"
        case .ide: return "IDE"
        case .agy: return "CLI"
        case .plugin: return "ACP"
        case .all: return "All"
        }
    }
}

struct ActiveHostEntry: Equatable, Sendable {
    var host: AccountTargetHost
    var isRunning: Bool
    var activeEmail: String?
    var activeAccountId: String?
    var version: String?
}

struct ActiveHostsSnapshot: Equatable, Sendable {
    var app: ActiveHostEntry = ActiveHostEntry(host: .app, isRunning: false)
    var ide: ActiveHostEntry = ActiveHostEntry(host: .ide, isRunning: false)
    var agy: ActiveHostEntry = ActiveHostEntry(host: .agy, isRunning: false)
    var plugin: ActiveHostEntry = ActiveHostEntry(host: .plugin, isRunning: false)

    func entry(for host: AccountTargetHost) -> ActiveHostEntry {
        switch host {
        case .app: return app
        case .ide: return ide
        case .agy: return agy
        case .plugin: return plugin
        case .all: return app
        }
    }

    func activeHosts(for account: ManagedAccount) -> [AccountTargetHost] {
        var result: [AccountTargetHost] = []
        for host in AccountTargetHost.individualHosts {
            let e = entry(for: host)
            if let id = e.activeAccountId, id == account.id {
                result.append(host)
            } else if let email = e.activeEmail,
                      !email.isEmpty,
                      email.caseInsensitiveCompare(account.email) == .orderedSame {
                result.append(host)
            }
        }
        return result
    }
}

enum AccountSwitchStrategy: String, Codable, CaseIterable, Identifiable, Equatable, Sendable {
    case maxQuota = "max-quota"
    case expiringSoon = "expiring-soon"
    case tierFirst = "tier-first"
    case leastUsed = "least-used"

    var id: String { rawValue }

    func localizedTitle(_ lang: AppLanguage) -> String {
        switch self {
        case .maxQuota:
            return L10n.t(zhHans: "最高剩余配额", zhHant: "最高剩餘配額", en: "Max Quota", ru: "Макс. квота", lang)
        case .expiringSoon:
            return L10n.t(zhHans: "即将重置优先", zhHant: "即將重置優先", en: "Expiring Soon", ru: "Скорый сброс", lang)
        case .tierFirst:
            return L10n.t(zhHans: "高档位优先", zhHant: "高檔位優先", en: "Highest Tier", ru: "Высший тариф", lang)
        case .leastUsed:
            return L10n.t(zhHans: "最久未使用", zhHant: "最久未使用", en: "Least Used", ru: "Давно не исп.", lang)
        }
    }
}

enum AccountPoolPreference: String, Codable, CaseIterable, Identifiable, Equatable, Sendable {
    case balanced = "balanced"
    case gemini = "gemini"
    case claude = "claude"

    var id: String { rawValue }

    func localizedTitle(_ lang: AppLanguage) -> String {
        switch self {
        case .balanced:
            return L10n.t(zhHans: "均衡 (G & C)", zhHant: "均衡 (G & C)", en: "Balanced (G & C)", ru: "Баланс (G & C)", lang)
        case .gemini:
            return L10n.t(zhHans: "优先 Gemini", zhHant: "優先 Gemini", en: "Prefer Gemini", ru: "Приоритет Gemini", lang)
        case .claude:
            return L10n.t(zhHans: "优先 Claude", zhHant: "優先 Claude", en: "Prefer Claude", ru: "Приоритет Claude", lang)
        }
    }
}

struct AccountAutomationConfig: Codable, Equatable, Sendable {
    /// Background auto-rotation switch (defaults to OFF / opt-in).
    var autoSwitchEnabled: Bool = false
    /// Hosts monitored by auto-rotation when enabled.
    var autoSwitchTargets: [AccountTargetHost] = [.app, .ide]
    /// Bottleneck quota percentage threshold (0...100, default <= 5%).
    var exhaustionThresholdPct: Int = 5
    var strategy: AccountSwitchStrategy = .maxQuota
    var poolPreference: AccountPoolPreference = .balanced
    var desktopNotification: Bool = true

    /// Background silent quota polling switch (defaults to OFF / opt-in).
    /// Scheduled silent quota polling (defaults to ON, 15 min interval, active accounts only).
    var quotaPollingEnabled: Bool = true
    var pollIntervalMinutes: Int = 15
    var pollActiveOnly: Bool = true

    /// When manually switching Desktop or IDE, optionally sync agy CLI credentials (defaults to OFF).
    var syncCliOnSwitch: Bool = false

    func targetsSet() -> Set<AccountTargetHost> {
        Set(autoSwitchTargets.filter { $0 != .all })
    }
}

struct AccountRotationLogEntry: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let timestampEpoch: TimeInterval
    let category: String // "poll" | "auto" | "manual" | "error"
    let message: String

    init(id: String = UUID().uuidString, timestampEpoch: TimeInterval = Date().timeIntervalSince1970, category: String, message: String) {
        self.id = id
        self.timestampEpoch = timestampEpoch
        self.category = category
        self.message = message
    }
}

enum AccountSwitchMode: String, Codable, Equatable, Sendable {
    case auto
    case forceRestart
}

struct AccountBackupRecord: Codable, Equatable, Sendable {
    var email: String
    var refreshToken: String
    var name: String?
    var oauthClientKey: String?

    enum CodingKeys: String, CodingKey {
        case email
        case refreshToken = "refresh_token"
        case name
        case oauthClientKey = "oauth_client_key"
    }
}

struct AccountBackupEnvelope: Codable, Equatable, Sendable {
    var version: String?
    var exportedAt: TimeInterval?
    var accounts: [AccountBackupRecord]

    enum CodingKeys: String, CodingKey {
        case version
        case exportedAt = "exported_at"
        case accounts
    }
}

enum AccountBackupParser {
    static func parse(text: String) throws -> [AccountBackupRecord] {
        let stripped = stripMarkdownCodeFences(text)
        guard !stripped.isEmpty else {
            throw NSError(
                domain: "AntigravityPilot.AccountBackup",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "JSON input is empty."]
            )
        }
        return try parse(data: Data(stripped.utf8))
    }

    static func parse(data: Data) throws -> [AccountBackupRecord] {
        let normalizedData: Data
        if let rawText = String(data: data, encoding: .utf8) {
            let cleaned = stripMarkdownCodeFences(rawText)
            normalizedData = Data(cleaned.utf8)
        } else {
            normalizedData = data
        }

        let decoder = JSONDecoder()
        if let envelope = try? decoder.decode(AccountBackupEnvelope.self, from: normalizedData) {
            let clean = sanitize(envelope.accounts)
            if !clean.isEmpty { return clean }
        }
        if let list = try? decoder.decode([AccountBackupRecord].self, from: normalizedData) {
            let clean = sanitize(list)
            if !clean.isEmpty { return clean }
        }
        if let single = try? decoder.decode(AccountBackupRecord.self, from: normalizedData) {
            let clean = sanitize([single])
            if !clean.isEmpty { return clean }
        }

        // Lenient JSONSerialization fallback: supports missing `email`, camelCase keys,
        // and nested `token.refresh_token` (Antigravity-Manager per-account file format).
        if let jsonObj = try? JSONSerialization.jsonObject(with: normalizedData) {
            let lenient = sanitize(extractLenientRecords(from: jsonObj))
            if !lenient.isEmpty {
                return lenient
            }
        }

        throw NSError(
            domain: "AntigravityPilot.AccountBackup",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Unrecognized account backup JSON format."]
        )
    }

    private static func stripMarkdownCodeFences(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("\u{FEFF}") {
            text.removeFirst()
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if text.hasPrefix("```") {
            if let newlineIdx = text.firstIndex(of: "\n") {
                text = String(text[text.index(after: newlineIdx)...])
            }
            if let closeRange = text.range(of: "```", options: .backwards) {
                text = String(text[..<closeRange.lowerBound])
            }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }

    private static func extractLenientRecords(from jsonObject: Any) -> [AccountBackupRecord] {
        if let array = jsonObject as? [[String: Any]] {
            return array.compactMap(extractRecord(from:))
        }
        if let dict = jsonObject as? [String: Any] {
            for containerKey in ["accounts", "items", "data"] {
                if let nested = dict[containerKey] as? [[String: Any]] {
                    let parsed = nested.compactMap(extractRecord(from:))
                    if !parsed.isEmpty { return parsed }
                }
            }
            if let single = extractRecord(from: dict) {
                return [single]
            }
        }
        return []
    }

    private static func extractRecord(from dict: [String: Any]) -> AccountBackupRecord? {
        let tokenDict = dict["token"] as? [String: Any]
        let refreshToken = firstNonEmptyString([
            dict["refresh_token"],
            dict["refreshToken"],
            tokenDict?["refresh_token"],
            tokenDict?["refreshToken"]
        ])
        guard let refreshToken else { return nil }

        let email = firstNonEmptyString([
            dict["email"],
            tokenDict?["email"],
            tokenDict?["id_token_email"]
        ]) ?? ""
        let name = firstNonEmptyString([
            dict["name"],
            dict["display_name"],
            dict["displayName"]
        ])
        let oauthClientKey = firstNonEmptyString([
            dict["oauth_client_key"],
            dict["oauthClientKey"],
            tokenDict?["oauth_client_key"],
            tokenDict?["oauthClientKey"]
        ])
        return AccountBackupRecord(
            email: email,
            refreshToken: refreshToken,
            name: name,
            oauthClientKey: oauthClientKey
        )
    }

    private static func firstNonEmptyString(_ candidates: [Any?]) -> String? {
        for item in candidates {
            if let str = item as? String {
                let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }

    private static func sanitize(_ records: [AccountBackupRecord]) -> [AccountBackupRecord] {
        var seen = Set<String>()
        var result: [AccountBackupRecord] = []
        for item in records {
            let rt = item.refreshToken.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rt.isEmpty, seen.insert(rt).inserted else { continue }
            result.append(AccountBackupRecord(
                email: item.email.trimmingCharacters(in: .whitespacesAndNewlines),
                refreshToken: rt,
                name: item.name?.trimmingCharacters(in: .whitespacesAndNewlines),
                oauthClientKey: item.oauthClientKey?.trimmingCharacters(in: .whitespacesAndNewlines)
            ))
        }
        return result
    }
}
