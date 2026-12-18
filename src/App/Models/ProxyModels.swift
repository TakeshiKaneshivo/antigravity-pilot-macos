import Darwin
import Foundation

enum RuntimeIconStyle: String, Codable, Equatable, CaseIterable, Sendable {
    case originalWithBadge
    case pilotCat
    case original
}

enum ProxyTargetApp: String, Codable, Equatable, CaseIterable, Identifiable, Sendable {
    case antigravity
    case gemini

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .antigravity: return "Antigravity"
        case .gemini: return "Gemini"
        }
    }

    var runtimeDisplayName: String {
        switch self {
        case .antigravity: return "Antigravity (Pilot)"
        case .gemini: return "Gemini (Pilot)"
        }
    }

    var sourceAppPath: String {
        switch self {
        case .antigravity: return "/Applications/Antigravity.app"
        case .gemini: return "/Applications/Gemini.app"
        }
    }

    var sourceBundleIdentifier: String {
        switch self {
        case .antigravity: return "com.google.antigravity"
        case .gemini: return "com.google.GeminiMacOS"
        }
    }

    var runtimeBundleName: String {
        switch self {
        case .antigravity: return "Antigravity-Pilot.app"
        case .gemini: return "Gemini-Pilot.app"
        }
    }

    var runtimeBundleIdentifier: String {
        switch self {
        case .antigravity: return "com.google.antigravity.pilot.runtime"
        case .gemini: return "com.google.GeminiMacOS.pilot.runtime"
        }
    }

    var realExecutableName: String {
        switch self {
        case .antigravity: return "Antigravity"
        case .gemini: return "Gemini"
        }
    }

    var runtimeIconFileName: String {
        switch self {
        case .antigravity: return "antigravity-pilot.icns"
        case .gemini: return "gemini-pilot.icns"
        }
    }

    var isElectronApp: Bool {
        self == .antigravity
    }

    var defaultDNSModeEnvValue: String {
        switch self {
        case .antigravity: return "fakeip"
        case .gemini: return "nw_proxy"
        }
    }

    static func isAntigravityNativeNoTunSupported(version: String) -> Bool {
        var cleaned = version.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("v") || cleaned.hasPrefix("V") {
            cleaned.removeFirst()
        }
        if let plusIdx = cleaned.firstIndex(of: "+") {
            cleaned = String(cleaned[..<plusIdx])
        }
        if let dashIdx = cleaned.firstIndex(of: "-") {
            cleaned = String(cleaned[..<dashIdx])
        }
        let parts = cleaned.split(separator: ".").compactMap { Int($0) }
        guard !parts.isEmpty else { return false }
        let major = parts[0]
        let minor = parts.count > 1 ? parts[1] : 0
        let patch = parts.count > 2 ? parts[2] : 0
        if major != 2 { return major > 2 }
        if minor != 39 { return minor > 39 }
        return patch >= 0
    }
}

enum RuntimeSigningMode: String, Codable, Equatable, CaseIterable, Sendable {
    case adHoc
    case localSelfSigned
}

enum ChartPalettePreset: String, Codable, Equatable, CaseIterable, Identifiable, Sendable {
    case morandiClassic = "morandi-classic"
    case morandiWarm = "morandi-warm"
    case morandiNordic = "morandi-nordic"
    case systemVibrant = "system-vibrant"

    var id: String { rawValue }

    func displayName(in lang: AppLanguage) -> String {
        switch self {
        case .morandiClassic:
            return L10n.t(zhHans: "经典莫兰迪", zhHant: "經典莫蘭迪", en: "Classic Morandi", ru: "Классический Моранди", lang)
        case .morandiWarm:
            return L10n.t(zhHans: "暖陶画廊", zhHant: "暖陶畫廊", en: "Warm Terracotta", ru: "Тёплая терракота", lang)
        case .morandiNordic:
            return L10n.t(zhHans: "北欧冷雾", zhHant: "北歐冷霧", en: "Nordic Mist", ru: "Северный туман", lang)
        case .systemVibrant:
            return L10n.t(zhHans: "经典原色", zhHant: "經典原色", en: "Classic Vibrant", ru: "Классический яркий", lang)
        }
    }
}

enum MenuBarQuotaMonitorMode: String, Codable, Equatable, CaseIterable, Identifiable, Sendable {
    case followActiveSession = "follow-active-session"
    case tightestSelected = "tightest-selected"

    var id: String { rawValue }

    func displayName(in lang: AppLanguage) -> String {
        switch self {
        case .followActiveSession:
            return L10n.t(
                zhHans: "跟随当前会话",
                zhHant: "跟隨目前工作階段",
                en: "Follow active session",
                ru: "По активной сессии",
                lang
            )
        case .tightestSelected:
            return L10n.t(
                zhHans: "已选池中最低",
                zhHant: "已選池中最低",
                en: "Lowest in scope",
                ru: "Минимум из выбранных",
                lang
            )
        }
    }
}

enum ProxyMode: String, Codable, Equatable, CaseIterable, Identifiable, Sendable {
    case manual
    case followSystem

    var id: String { rawValue }

    func displayName(in lang: AppLanguage) -> String {
        switch self {
        case .manual:
            return L10n.t(
                zhHans: "手动配置",
                zhHant: "手動設定",
                en: "Manual",
                ru: "Вручную",
                lang
            )
        case .followSystem:
            return L10n.t(
                zhHans: "跟随系统",
                zhHant: "跟隨系統",
                en: "Follow System",
                ru: "Как в системе",
                lang
            )
        }
    }

    func localizedTitle(_ lang: AppLanguage) -> String {
        displayName(in: lang)
    }
}

struct ProxyProfile: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var host: String
    var hookPort: Int
    var envScheme: String
    var envPort: Int
    var noProxy: String
    var socksUsername: String?

    init(
        id: String,
        name: String,
        host: String,
        hookPort: Int,
        envScheme: String,
        envPort: Int,
        noProxy: String = ProxyConfig.defaultNoProxy,
        socksUsername: String? = nil
    ) {
        self.id = id
        self.name = name
        self.host = host
        self.hookPort = hookPort
        self.envScheme = envScheme
        self.envPort = envPort
        let trimmedNoProxy = noProxy.trimmingCharacters(in: .whitespacesAndNewlines)
        self.noProxy = trimmedNoProxy.isEmpty ? ProxyConfig.defaultNoProxy : noProxy
        let trimmedUser = socksUsername?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.socksUsername = (trimmedUser?.isEmpty == false) ? trimmedUser : nil
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case host
        case hookPort
        case envScheme
        case envPort
        case noProxy
        case socksUsername
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedId = (try container.decodeIfPresent(String.self, forKey: .id))?.trimmingCharacters(in: .whitespacesAndNewlines)
        id = (decodedId?.isEmpty == false) ? decodedId! : UUID().uuidString
        let decodedName = (try container.decodeIfPresent(String.self, forKey: .name))?.trimmingCharacters(in: .whitespacesAndNewlines)
        name = (decodedName?.isEmpty == false) ? decodedName! : id
        host = try container.decodeIfPresent(String.self, forKey: .host) ?? "127.0.0.1"
        hookPort = try container.decodeIfPresent(Int.self, forKey: .hookPort) ?? 7890
        envScheme = try container.decodeIfPresent(String.self, forKey: .envScheme) ?? "http"
        envPort = try container.decodeIfPresent(Int.self, forKey: .envPort) ?? 7890
        let decodedNoProxy = try container.decodeIfPresent(String.self, forKey: .noProxy)
        noProxy = (decodedNoProxy?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? decodedNoProxy!
            : ProxyConfig.defaultNoProxy
        let decodedUser = try container.decodeIfPresent(String.self, forKey: .socksUsername)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        socksUsername = (decodedUser?.isEmpty == false) ? decodedUser : nil
    }
}

enum MenuBarDisplayItem: String, Codable, Equatable, CaseIterable, Identifiable, Sendable {
    case running
    case context
    case quota

    var id: String { rawValue }

    static let defaultOrder: [MenuBarDisplayItem] = [.running, .context, .quota]

    static func normalizeOrder(_ raw: [MenuBarDisplayItem]?) -> [MenuBarDisplayItem] {
        var seen = Set<MenuBarDisplayItem>()
        var result: [MenuBarDisplayItem] = []
        for item in raw ?? [] where seen.insert(item).inserted {
            result.append(item)
        }
        for item in defaultOrder where seen.insert(item).inserted {
            result.append(item)
        }
        return result
    }

    func displayName(in lang: AppLanguage) -> String {
        switch self {
        case .running:
            return L10n.t(
                zhHans: "运行状态",
                zhHant: "執行狀態",
                en: "Running",
                ru: "Статус",
                lang
            )
        case .context:
            return L10n.t(
                zhHans: "上下文",
                zhHant: "上下文",
                en: "Context",
                ru: "Контекст",
                lang
            )
        case .quota:
            return L10n.t(
                zhHans: "剩余配额",
                zhHant: "剩餘配額",
                en: "Quota",
                ru: "Квота",
                lang
            )
        }
    }
}

enum MenuBarIconPosition: String, Codable, Equatable, CaseIterable, Identifiable, Sendable {
    case leading
    case trailing

    var id: String { rawValue }

    func displayName(in lang: AppLanguage) -> String {
        switch self {
        case .leading:
            return L10n.t(
                zhHans: "左侧",
                zhHant: "左側",
                en: "Left",
                ru: "Слева",
                lang
            )
        case .trailing:
            return L10n.t(
                zhHans: "右侧",
                zhHant: "右側",
                en: "Right",
                ru: "Справа",
                lang
            )
        }
    }
}

struct ProxyConfig: Codable, Equatable {
    static let defaultNoProxy = "localhost,127.0.0.1,::1,127.0.0.0/8,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16,*.local,<local>"

    var host: String
    var hookPort: Int
    var envScheme: String
    var envPort: Int
    var runtimeIconStyle: RuntimeIconStyle
    var noProxy: String
    var enableMenuBarMonitor: Bool
    var showMenuBarMetrics: Bool
    var showMenuBarRunningStatus: Bool
    var showMenuBarContextUsage: Bool
    var showMenuBarQuotaPercent: Bool
    var menuBarDisplayOrder: [MenuBarDisplayItem]
    var menuBarIconPosition: MenuBarIconPosition
    var menuBarQuotaMode: MenuBarQuotaMonitorMode
    var excludedMenuBarQuotaKeys: [String]
    var appLanguage: AppLanguage
    var chartPalette: ChartPalettePreset
    var autoCheckUpdates: Bool
    var skippedUpdateVersion: String?
    var skippedAntigravityVersion: String?
    var skippedGeminiVersion: String?
    var preventSleepWhileRunning: Bool
    var notifyOnTaskComplete: Bool
    var notifyOnApprovalNeeded: Bool
    var notifyOnQuotaRecovered: Bool
    var notifyOnlyWhenBackground: Bool
    var signingMode: RuntimeSigningMode
    var privacyMaskEnabled: Bool
    var notifyOnLowQuota: Bool
    var notifyOnHighContext: Bool
    var proxyMode: ProxyMode
    var profiles: [ProxyProfile]
    var activeProfileId: String
    var socksUsername: String
    var selectedTargetApp: ProxyTargetApp
    var geminiRuntimeIconStyle: RuntimeIconStyle

    func iconStyle(for target: ProxyTargetApp) -> RuntimeIconStyle {
        switch target {
        case .antigravity: return runtimeIconStyle
        case .gemini: return geminiRuntimeIconStyle
        }
    }

    mutating func setIconStyle(_ style: RuntimeIconStyle, for target: ProxyTargetApp) {
        switch target {
        case .antigravity: runtimeIconStyle = style
        case .gemini: geminiRuntimeIconStyle = style
        }
    }

    func skippedVersion(for target: ProxyTargetApp) -> String? {
        switch target {
        case .antigravity: return skippedAntigravityVersion
        case .gemini: return skippedGeminiVersion
        }
    }

    mutating func setSkippedVersion(_ version: String?, for target: ProxyTargetApp) {
        switch target {
        case .antigravity: skippedAntigravityVersion = version
        case .gemini: skippedGeminiVersion = version
        }
    }

    var useOriginalIcon: Bool {
        get { runtimeIconStyle == .original }
        set { runtimeIconStyle = newValue ? .original : .originalWithBadge }
    }

    var hasAnyMenuBarContent: Bool {
        showMenuBarRunningStatus || showMenuBarContextUsage || showMenuBarQuotaPercent
    }

    mutating func syncMenuBarMetricsMasterFlag() {
        showMenuBarMetrics = hasAnyMenuBarContent
    }

    mutating func setMenuBarMetricsMaster(_ enabled: Bool) {
        showMenuBarMetrics = enabled
        if !enabled {
            showMenuBarRunningStatus = false
            showMenuBarContextUsage = false
            showMenuBarQuotaPercent = false
        } else if !hasAnyMenuBarContent {
            showMenuBarRunningStatus = true
            showMenuBarContextUsage = true
            showMenuBarQuotaPercent = true
        }
    }

    func isMenuBarItemEnabled(_ item: MenuBarDisplayItem) -> Bool {
        switch item {
        case .running:
            return showMenuBarRunningStatus
        case .context:
            return showMenuBarContextUsage
        case .quota:
            return showMenuBarQuotaPercent
        }
    }

    mutating func toggleMenuBarItem(_ item: MenuBarDisplayItem) {
        switch item {
        case .running:
            showMenuBarRunningStatus.toggle()
        case .context:
            showMenuBarContextUsage.toggle()
        case .quota:
            showMenuBarQuotaPercent.toggle()
        }
        syncMenuBarMetricsMasterFlag()
    }

    var enabledMenuBarDisplayItems: [MenuBarDisplayItem] {
        MenuBarDisplayItem.normalizeOrder(menuBarDisplayOrder).filter { isMenuBarItemEnabled($0) }
    }

    func isMenuBarQuotaKeyIncluded(_ key: String) -> Bool {
        !excludedMenuBarQuotaKeys.contains(key)
    }

    mutating func setMenuBarQuotaKey(_ key: String, included: Bool) {
        setMenuBarQuotaKeys([key], included: included)
    }

    mutating func setMenuBarQuotaKeys(_ keys: [String], included: Bool) {
        var next = Set(excludedMenuBarQuotaKeys)
        for key in keys {
            let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if included {
                next.remove(trimmed)
            } else {
                next.insert(trimmed)
            }
        }
        excludedMenuBarQuotaKeys = next.sorted()
    }

    mutating func resetMenuBarQuotaScope() {
        excludedMenuBarQuotaKeys = []
    }

    static let defaultConfig = ProxyConfig(
        host: "127.0.0.1",
        hookPort: 7890,
        envScheme: "http",
        envPort: 7890,
        runtimeIconStyle: .originalWithBadge,
        noProxy: defaultNoProxy,
        enableMenuBarMonitor: true,
        showMenuBarMetrics: true,
        showMenuBarRunningStatus: true,
        showMenuBarContextUsage: true,
        showMenuBarQuotaPercent: true,
        menuBarDisplayOrder: MenuBarDisplayItem.defaultOrder,
        menuBarIconPosition: .leading,
        menuBarQuotaMode: .followActiveSession,
        excludedMenuBarQuotaKeys: [],
        appLanguage: .system,
        chartPalette: .morandiClassic,
        autoCheckUpdates: true,
        skippedUpdateVersion: nil,
        skippedAntigravityVersion: nil,
        skippedGeminiVersion: nil,
        preventSleepWhileRunning: true,
        notifyOnTaskComplete: true,
        notifyOnApprovalNeeded: true,
        notifyOnQuotaRecovered: true,
        notifyOnlyWhenBackground: true,
        signingMode: .adHoc,
        privacyMaskEnabled: false,
        notifyOnLowQuota: true,
        notifyOnHighContext: false,
        proxyMode: .followSystem,
        profiles: [],
        activeProfileId: "default",
        socksUsername: "",
        selectedTargetApp: .antigravity,
        geminiRuntimeIconStyle: .originalWithBadge
    )

    init(
        host: String,
        hookPort: Int,
        envScheme: String,
        envPort: Int,
        runtimeIconStyle: RuntimeIconStyle = .originalWithBadge,
        noProxy: String = ProxyConfig.defaultNoProxy,
        enableMenuBarMonitor: Bool = true,
        showMenuBarMetrics: Bool = true,
        showMenuBarRunningStatus: Bool = true,
        showMenuBarContextUsage: Bool = true,
        showMenuBarQuotaPercent: Bool = true,
        menuBarDisplayOrder: [MenuBarDisplayItem] = MenuBarDisplayItem.defaultOrder,
        menuBarIconPosition: MenuBarIconPosition = .leading,
        menuBarQuotaMode: MenuBarQuotaMonitorMode = .followActiveSession,
        excludedMenuBarQuotaKeys: [String] = [],
        appLanguage: AppLanguage = .system,
        chartPalette: ChartPalettePreset = .morandiClassic,
        autoCheckUpdates: Bool = true,
        skippedUpdateVersion: String? = nil,
        skippedAntigravityVersion: String? = nil,
        skippedGeminiVersion: String? = nil,
        preventSleepWhileRunning: Bool = true,
        notifyOnTaskComplete: Bool = true,
        notifyOnApprovalNeeded: Bool = true,
        notifyOnQuotaRecovered: Bool = true,
        notifyOnlyWhenBackground: Bool = true,
        signingMode: RuntimeSigningMode = .adHoc,
        privacyMaskEnabled: Bool = false,
        notifyOnLowQuota: Bool = true,
        notifyOnHighContext: Bool = false,
        proxyMode: ProxyMode = .followSystem,
        profiles: [ProxyProfile] = [],
        activeProfileId: String = "default",
        socksUsername: String = "",
        selectedTargetApp: ProxyTargetApp = .antigravity,
        geminiRuntimeIconStyle: RuntimeIconStyle = .originalWithBadge
    ) {
        self.host = host
        self.hookPort = hookPort
        self.envScheme = envScheme
        self.envPort = envPort
        self.runtimeIconStyle = runtimeIconStyle
        self.noProxy = noProxy
        self.enableMenuBarMonitor = enableMenuBarMonitor
        self.showMenuBarMetrics = showMenuBarMetrics
        self.showMenuBarRunningStatus = showMenuBarRunningStatus
        self.showMenuBarContextUsage = showMenuBarContextUsage
        self.showMenuBarQuotaPercent = showMenuBarQuotaPercent
        self.menuBarDisplayOrder = MenuBarDisplayItem.normalizeOrder(menuBarDisplayOrder)
        self.menuBarIconPosition = menuBarIconPosition
        self.menuBarQuotaMode = menuBarQuotaMode
        self.excludedMenuBarQuotaKeys = Array(Set(excludedMenuBarQuotaKeys)).sorted()
        self.appLanguage = appLanguage
        self.chartPalette = chartPalette
        self.autoCheckUpdates = autoCheckUpdates
        self.skippedUpdateVersion = skippedUpdateVersion
        self.skippedAntigravityVersion = skippedAntigravityVersion
        self.skippedGeminiVersion = skippedGeminiVersion
        self.preventSleepWhileRunning = preventSleepWhileRunning
        self.notifyOnTaskComplete = notifyOnTaskComplete
        self.notifyOnApprovalNeeded = notifyOnApprovalNeeded
        self.notifyOnQuotaRecovered = notifyOnQuotaRecovered
        self.notifyOnlyWhenBackground = notifyOnlyWhenBackground
        self.signingMode = signingMode
        self.privacyMaskEnabled = privacyMaskEnabled
        self.notifyOnLowQuota = notifyOnLowQuota
        self.notifyOnHighContext = notifyOnHighContext
        self.proxyMode = proxyMode
        self.socksUsername = socksUsername
        self.selectedTargetApp = selectedTargetApp
        self.geminiRuntimeIconStyle = geminiRuntimeIconStyle
        let normalized = Self.normalizedProfiles(
            profiles,
            activeProfileId: activeProfileId,
            host: host,
            hookPort: hookPort,
            envScheme: envScheme,
            envPort: envPort,
            noProxy: noProxy,
            socksUsername: socksUsername
        )
        self.profiles = normalized.profiles
        self.activeProfileId = normalized.activeId
    }

    private enum CodingKeys: String, CodingKey {
        case host
        case hookPort
        case envScheme
        case envPort
        case runtimeIconStyle
        case useOriginalIcon
        case noProxy
        case enableMenuBarMonitor
        case showMenuBarMetrics
        case showMenuBarRunningStatus
        case showMenuBarContextUsage
        case showMenuBarQuotaPercent
        case menuBarDisplayOrder
        case menuBarIconPosition
        case menuBarQuotaMode
        case excludedMenuBarQuotaKeys
        case appLanguage
        case chartPalette
        case autoCheckUpdates
        case skippedUpdateVersion
        case skippedAntigravityVersion
        case skippedGeminiVersion
        case preventSleepWhileRunning
        case notifyOnTaskComplete
        case notifyOnApprovalNeeded
        case notifyOnQuotaRecovered
        case notifyOnlyWhenBackground
        case signingMode
        case privacyMaskEnabled
        case notifyOnLowQuota
        case notifyOnHighContext
        case proxyMode
        case profiles
        case activeProfileId
        case socksUsername
        case selectedTargetApp
        case geminiRuntimeIconStyle
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        host = try container.decode(String.self, forKey: .host)
        hookPort = try container.decode(Int.self, forKey: .hookPort)
        envScheme = try container.decode(String.self, forKey: .envScheme)
        envPort = try container.decode(Int.self, forKey: .envPort)
        if let style = try container.decodeIfPresent(RuntimeIconStyle.self, forKey: .runtimeIconStyle) {
            runtimeIconStyle = style
        } else {
            let legacyOriginal = try container.decodeIfPresent(Bool.self, forKey: .useOriginalIcon) ?? false
            runtimeIconStyle = legacyOriginal ? .original : .originalWithBadge
        }
        let decodedNoProxy = try container.decodeIfPresent(String.self, forKey: .noProxy)
        noProxy = (decodedNoProxy?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? decodedNoProxy!
            : ProxyConfig.defaultNoProxy
        enableMenuBarMonitor = try container.decodeIfPresent(Bool.self, forKey: .enableMenuBarMonitor) ?? true
        let legacyMetrics = try container.decodeIfPresent(Bool.self, forKey: .showMenuBarMetrics) ?? true
        showMenuBarRunningStatus = try container.decodeIfPresent(Bool.self, forKey: .showMenuBarRunningStatus) ?? legacyMetrics
        showMenuBarContextUsage = try container.decodeIfPresent(Bool.self, forKey: .showMenuBarContextUsage) ?? legacyMetrics
        showMenuBarQuotaPercent = try container.decodeIfPresent(Bool.self, forKey: .showMenuBarQuotaPercent) ?? legacyMetrics
        showMenuBarMetrics = showMenuBarRunningStatus || showMenuBarContextUsage || showMenuBarQuotaPercent
        let rawOrder = try? container.decodeIfPresent([MenuBarDisplayItem].self, forKey: .menuBarDisplayOrder)
        menuBarDisplayOrder = MenuBarDisplayItem.normalizeOrder(rawOrder)
        menuBarIconPosition = (try? container.decodeIfPresent(MenuBarIconPosition.self, forKey: .menuBarIconPosition)) ?? .leading
        menuBarQuotaMode = (try? container.decodeIfPresent(MenuBarQuotaMonitorMode.self, forKey: .menuBarQuotaMode)) ?? .followActiveSession
        let rawExcluded = (try? container.decodeIfPresent([String].self, forKey: .excludedMenuBarQuotaKeys)) ?? []
        excludedMenuBarQuotaKeys = Array(Set(rawExcluded)).sorted()
        appLanguage = try container.decodeIfPresent(AppLanguage.self, forKey: .appLanguage) ?? .system
        chartPalette = (try? container.decodeIfPresent(ChartPalettePreset.self, forKey: .chartPalette)) ?? .morandiClassic
        autoCheckUpdates = try container.decodeIfPresent(Bool.self, forKey: .autoCheckUpdates) ?? true
        skippedUpdateVersion = try container.decodeIfPresent(String.self, forKey: .skippedUpdateVersion)
        skippedAntigravityVersion = try container.decodeIfPresent(String.self, forKey: .skippedAntigravityVersion)
        skippedGeminiVersion = try container.decodeIfPresent(String.self, forKey: .skippedGeminiVersion)
        preventSleepWhileRunning = try container.decodeIfPresent(Bool.self, forKey: .preventSleepWhileRunning) ?? true
        notifyOnTaskComplete = try container.decodeIfPresent(Bool.self, forKey: .notifyOnTaskComplete) ?? true
        notifyOnApprovalNeeded = try container.decodeIfPresent(Bool.self, forKey: .notifyOnApprovalNeeded) ?? true
        notifyOnQuotaRecovered = try container.decodeIfPresent(Bool.self, forKey: .notifyOnQuotaRecovered) ?? true
        notifyOnlyWhenBackground = try container.decodeIfPresent(Bool.self, forKey: .notifyOnlyWhenBackground) ?? true
        signingMode = (try? container.decodeIfPresent(RuntimeSigningMode.self, forKey: .signingMode)) ?? .adHoc
        privacyMaskEnabled = try container.decodeIfPresent(Bool.self, forKey: .privacyMaskEnabled) ?? false
        notifyOnLowQuota = try container.decodeIfPresent(Bool.self, forKey: .notifyOnLowQuota) ?? true
        notifyOnHighContext = try container.decodeIfPresent(Bool.self, forKey: .notifyOnHighContext) ?? false
        proxyMode = (try? container.decodeIfPresent(ProxyMode.self, forKey: .proxyMode)) ?? .followSystem
        socksUsername = try container.decodeIfPresent(String.self, forKey: .socksUsername) ?? ""
        selectedTargetApp = (try? container.decodeIfPresent(ProxyTargetApp.self, forKey: .selectedTargetApp)) ?? .antigravity
        geminiRuntimeIconStyle = (try? container.decodeIfPresent(RuntimeIconStyle.self, forKey: .geminiRuntimeIconStyle)) ?? .originalWithBadge
        let decodedProfiles = (try? container.decodeIfPresent([ProxyProfile].self, forKey: .profiles)) ?? []
        let decodedActiveId = (try? container.decodeIfPresent(String.self, forKey: .activeProfileId)) ?? "default"
        let normalized = Self.normalizedProfiles(
            decodedProfiles,
            activeProfileId: decodedActiveId,
            host: host,
            hookPort: hookPort,
            envScheme: envScheme,
            envPort: envPort,
            noProxy: noProxy,
            socksUsername: socksUsername
        )
        profiles = normalized.profiles
        activeProfileId = normalized.activeId
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(host, forKey: .host)
        try container.encode(hookPort, forKey: .hookPort)
        try container.encode(envScheme, forKey: .envScheme)
        try container.encode(envPort, forKey: .envPort)
        try container.encode(runtimeIconStyle, forKey: .runtimeIconStyle)
        try container.encode(useOriginalIcon, forKey: .useOriginalIcon)
        try container.encode(noProxy, forKey: .noProxy)
        try container.encode(enableMenuBarMonitor, forKey: .enableMenuBarMonitor)
        try container.encode(hasAnyMenuBarContent, forKey: .showMenuBarMetrics)
        try container.encode(showMenuBarRunningStatus, forKey: .showMenuBarRunningStatus)
        try container.encode(showMenuBarContextUsage, forKey: .showMenuBarContextUsage)
        try container.encode(showMenuBarQuotaPercent, forKey: .showMenuBarQuotaPercent)
        try container.encode(MenuBarDisplayItem.normalizeOrder(menuBarDisplayOrder), forKey: .menuBarDisplayOrder)
        try container.encode(menuBarIconPosition, forKey: .menuBarIconPosition)
        try container.encode(menuBarQuotaMode, forKey: .menuBarQuotaMode)
        try container.encode(excludedMenuBarQuotaKeys, forKey: .excludedMenuBarQuotaKeys)
        try container.encode(appLanguage, forKey: .appLanguage)
        try container.encode(chartPalette, forKey: .chartPalette)
        try container.encode(autoCheckUpdates, forKey: .autoCheckUpdates)
        try container.encodeIfPresent(skippedUpdateVersion, forKey: .skippedUpdateVersion)
        try container.encodeIfPresent(skippedAntigravityVersion, forKey: .skippedAntigravityVersion)
        try container.encodeIfPresent(skippedGeminiVersion, forKey: .skippedGeminiVersion)
        try container.encode(preventSleepWhileRunning, forKey: .preventSleepWhileRunning)
        try container.encode(notifyOnTaskComplete, forKey: .notifyOnTaskComplete)
        try container.encode(notifyOnApprovalNeeded, forKey: .notifyOnApprovalNeeded)
        try container.encode(notifyOnQuotaRecovered, forKey: .notifyOnQuotaRecovered)
        try container.encode(notifyOnlyWhenBackground, forKey: .notifyOnlyWhenBackground)
        try container.encode(signingMode, forKey: .signingMode)
        try container.encode(privacyMaskEnabled, forKey: .privacyMaskEnabled)
        try container.encode(notifyOnLowQuota, forKey: .notifyOnLowQuota)
        try container.encode(notifyOnHighContext, forKey: .notifyOnHighContext)
        try container.encode(proxyMode, forKey: .proxyMode)
        try container.encode(profiles, forKey: .profiles)
        try container.encode(activeProfileId, forKey: .activeProfileId)
        try container.encode(socksUsername, forKey: .socksUsername)
        try container.encode(selectedTargetApp, forKey: .selectedTargetApp)
        try container.encode(geminiRuntimeIconStyle, forKey: .geminiRuntimeIconStyle)
    }

    private static func normalizedProfiles(
        _ rawProfiles: [ProxyProfile],
        activeProfileId: String,
        host: String,
        hookPort: Int,
        envScheme: String,
        envPort: Int,
        noProxy: String,
        socksUsername: String
    ) -> (profiles: [ProxyProfile], activeId: String) {
        let trimmedUser = socksUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        if rawProfiles.isEmpty {
            let seeded = ProxyProfile(
                id: "default",
                name: "Default",
                host: host,
                hookPort: hookPort,
                envScheme: envScheme,
                envPort: envPort,
                noProxy: noProxy,
                socksUsername: trimmedUser.isEmpty ? nil : trimmedUser
            )
            return ([seeded], "default")
        }
        let resolvedActive = rawProfiles.contains(where: { $0.id == activeProfileId })
            ? activeProfileId
            : rawProfiles[0].id
        return (rawProfiles, resolvedActive)
    }

    mutating func syncActiveProfileFromTopLevelFields() {
        let trimmedUser = socksUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        let profileUser: String? = trimmedUser.isEmpty ? nil : trimmedUser
        let normalizedNoProxy = noProxy.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? Self.defaultNoProxy
            : noProxy

        if let index = profiles.firstIndex(where: { $0.id == activeProfileId }) {
            profiles[index].host = host
            profiles[index].hookPort = hookPort
            profiles[index].envScheme = envScheme
            profiles[index].envPort = envPort
            profiles[index].noProxy = normalizedNoProxy
            profiles[index].socksUsername = profileUser
            return
        }

        let targetId = activeProfileId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "default"
            : activeProfileId
        let profileName = (targetId == "default") ? "Default" : targetId
        profiles.append(
            ProxyProfile(
                id: targetId,
                name: profileName,
                host: host,
                hookPort: hookPort,
                envScheme: envScheme,
                envPort: envPort,
                noProxy: normalizedNoProxy,
                socksUsername: profileUser
            )
        )
        activeProfileId = targetId
    }

    mutating func selectProfile(id: String) {
        guard let profile = profiles.first(where: { $0.id == id }) else {
            return
        }
        activeProfileId = profile.id
        host = profile.host
        hookPort = profile.hookPort
        envScheme = profile.envScheme
        envPort = profile.envPort
        noProxy = profile.noProxy.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? Self.defaultNoProxy
            : profile.noProxy
        socksUsername = profile.socksUsername ?? ""
    }

    static func normalizeHost(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("["), trimmed.hasSuffix("]"), trimmed.count >= 2 {
            trimmed = String(trimmed.dropFirst().dropLast())
        }
        if trimmed.caseInsensitiveCompare("localhost") == .orderedSame {
            return "127.0.0.1"
        }
        return trimmed
    }

    static func isValidNumericIP(_ host: String) -> Bool {
        let normalized = normalizeHost(host)
        guard !normalized.isEmpty else { return false }
        var addr4 = in_addr()
        if inet_pton(AF_INET, normalized, &addr4) == 1 {
            return true
        }
        var addr6 = in6_addr()
        return inet_pton(AF_INET6, normalized, &addr6) == 1
    }

    private static let rfc3986Unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    static func percentEncodeUserInfo(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: rfc3986Unreserved) ?? value
    }

    static func formatURLHost(_ rawHost: String) -> String {
        let h = normalizeHost(rawHost)
        return h.contains(":") ? "[\(h)]" : h
    }

    static func buildHookProxyURL(
        host: String,
        hookPort: Int,
        username: String?,
        password: String?
    ) -> String {
        let hostPort = "\(formatURLHost(host)):\(hookPort)"
        let trimmedUser = username?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmedUser.isEmpty else {
            return "socks5://\(hostPort)"
        }
        let encodedUser = percentEncodeUserInfo(trimmedUser)
        if let password, !password.isEmpty {
            let encodedPass = percentEncodeUserInfo(password)
            return "socks5://\(encodedUser):\(encodedPass)@\(hostPort)"
        }
        return "socks5://\(encodedUser)@\(hostPort)"
    }

    static func buildRedactedHookProxyURL(
        host: String,
        hookPort: Int,
        username: String?
    ) -> String {
        let hostPort = "\(formatURLHost(host)):\(hookPort)"
        let trimmedUser = username?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmedUser.isEmpty else {
            return "socks5://\(hostPort)"
        }
        let encodedUser = percentEncodeUserInfo(trimmedUser)
        return "socks5://\(encodedUser):***@\(hostPort)"
    }

    static func buildEnvProxyURL(host: String, envScheme: String, envPort: Int) -> String {
        "\(envScheme)://\(formatURLHost(host)):\(envPort)"
    }

    var normalizedHost: String {
        Self.normalizeHost(host)
    }

    var urlFormattedHost: String {
        Self.formatURLHost(host)
    }

    var displayHookHostPort: String {
        "\(urlFormattedHost):\(hookPort)"
    }

    var displayEnvHostPort: String {
        "\(urlFormattedHost):\(envPort)"
    }

    var hookProxyURL: String {
        hookProxyURL(password: nil)
    }

    func hookProxyURL(password: String?) -> String {
        Self.buildHookProxyURL(
            host: host,
            hookPort: hookPort,
            username: socksUsername,
            password: password
        )
    }

    var redactedHookProxyURL: String {
        Self.buildRedactedHookProxyURL(
            host: host,
            hookPort: hookPort,
            username: socksUsername
        )
    }

    var envProxyURL: String {
        Self.buildEnvProxyURL(host: host, envScheme: envScheme, envPort: envPort)
    }

    func effectiveProxyEndpoint(
        systemHost: String? = nil,
        systemHookPort: Int? = nil,
        systemEnvScheme: String? = nil,
        systemEnvPort: Int? = nil
    ) -> (host: String, hookPort: Int, envScheme: String, envPort: Int, usedSystemProxy: Bool) {
        if proxyMode == .followSystem,
           let rawSysHost = systemHost?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawSysHost.isEmpty,
           let sysHookPort = systemHookPort, (1...65535).contains(sysHookPort),
           let sysEnvPort = systemEnvPort, (1...65535).contains(sysEnvPort) {
            let normalizedSysHost = Self.normalizeHost(rawSysHost)
            let rawScheme = systemEnvScheme?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? "socks5"
            let resolvedScheme = (rawScheme == "http" || rawScheme == "socks5") ? rawScheme : "socks5"
            return (
                host: normalizedSysHost,
                hookPort: sysHookPort,
                envScheme: resolvedScheme,
                envPort: sysEnvPort,
                usedSystemProxy: true
            )
        }
        return (
            host: normalizedHost,
            hookPort: hookPort,
            envScheme: envScheme,
            envPort: envPort,
            usedSystemProxy: false
        )
    }

    func cliProxyExportCommand(
        systemHost: String? = nil,
        systemHookPort: Int? = nil,
        systemEnvScheme: String? = nil,
        systemEnvPort: Int? = nil
    ) -> String {
        let endpoint = effectiveProxyEndpoint(
            systemHost: systemHost,
            systemHookPort: systemHookPort,
            systemEnvScheme: systemEnvScheme,
            systemEnvPort: systemEnvPort
        )
        let envURL = Self.buildEnvProxyURL(
            host: endpoint.host,
            envScheme: endpoint.envScheme,
            envPort: endpoint.envPort
        )
        let hookHostPort = "\(Self.formatURLHost(endpoint.host)):\(endpoint.hookPort)"
        let trimmedUser = endpoint.usedSystemProxy ? "" : socksUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        let hookExportURL: String
        if trimmedUser.isEmpty {
            hookExportURL = "socks5://\(hookHostPort)"
        } else {
            let encodedUser = Self.percentEncodeUserInfo(trimmedUser)
            hookExportURL = "socks5://\(encodedUser):<PASSWORD>@\(hookHostPort)"
        }
        let noProxyValue = effectiveNoProxy
        let escapeSingleQuotes: (String) -> String = { raw in
            raw.replacingOccurrences(of: "'", with: "'\\''")
        }
        return [
            "export HTTP_PROXY='\(escapeSingleQuotes(envURL))'",
            "HTTPS_PROXY='\(escapeSingleQuotes(envURL))'",
            "ALL_PROXY='\(escapeSingleQuotes(hookExportURL))'",
            "NO_PROXY='\(escapeSingleQuotes(noProxyValue))'"
        ].joined(separator: " ")
    }

    var effectiveNoProxy: String {
        let trimmed = noProxy
            .split(whereSeparator: { $0 == "\n" || $0 == "\r" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: ",")
        return trimmed.isEmpty ? ProxyConfig.defaultNoProxy : trimmed
    }
}

enum BuilderError: LocalizedError {
    case missingSourceApp(String)
    case missingResource(String)
    case invalidPort(String)
    case commandFailed(String)
    case asarFormat(String)

    var errorDescription: String? {
        switch self {
        case .missingSourceApp(let path):
            return L10n.t(
                zhHans: "找不到原版应用：\(path)",
                zhHant: "找不到原版應用：\(path)",
                en: "Original app not found: \(path)",
                ru: "Оригинальное приложение не найдено: \(path)"
            )
        case .missingResource(let name):
            return L10n.t(
                zhHans: "Builder App 缺少资源：\(name)",
                zhHant: "Builder App 缺少資源：\(name)",
                en: "Missing resource in Builder App: \(name)",
                ru: "В Builder App отсутствует ресурс: \(name)"
            )
        case .invalidPort(let message):
            return message
        case .commandFailed(let message):
            return message
        case .asarFormat(let message):
            return L10n.t(
                zhHans: "app.asar patch 失败：\(message)",
                zhHant: "app.asar patch 失敗：\(message)",
                en: "app.asar patch failed: \(message)",
                ru: "Ошибка патча app.asar: \(message)"
            )
        }
    }
}

enum RuntimeStatusKind {
    case ready
    case updateNeeded
    case notBuilt
    case missingSource
}

enum BuildApplyOutcome {
    case fastHotUpdated
    case fullRebuilt
}

enum ProxyHealthLevel: Equatable {
    case checking
    case healthy
    case degraded
    case failed
}

struct ProxyHealthReport: Equatable {
    let tcpReachable: Bool
    let socks5HandshakeOK: Bool
    let envPortReachable: Bool
    let internetReachable: Bool?
    let latencyMs: Int?
    let level: ProxyHealthLevel
    let summaryTitle: String
    let detailMessage: String
    let checkedAt: Date

    static var checking: ProxyHealthReport {
        checking(lang: L10n.current)
    }

    static func checking(lang: AppLanguage = L10n.current) -> ProxyHealthReport {
        ProxyHealthReport(
            tcpReachable: false,
            socks5HandshakeOK: false,
            envPortReachable: false,
            internetReachable: nil,
            latencyMs: nil,
            level: .checking,
            summaryTitle: L10n.t("检测中...", "Checking...", lang),
            detailMessage: L10n.t(
                "正在执行本地端口、SOCKS5 握手与出网验证...",
                "Probing local port, SOCKS5 handshake, and internet connectivity...",
                lang
            ),
            checkedAt: Date()
        )
    }
}
