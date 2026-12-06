import Foundation

struct FlexibleInt: Codable, Hashable {
    let value: Int

    init(_ value: Int) {
        self.value = value
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let intVal = try? container.decode(Int.self) {
            value = intVal
        } else if let strVal = try? container.decode(String.self),
                  let parsed = Int(strVal.trimmingCharacters(in: .whitespacesAndNewlines)) {
            value = parsed
        } else if let dblVal = try? container.decode(Double.self) {
            value = Int(dblVal)
        } else {
            value = 0
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value)
    }
}

struct DaemonHubInfo: Codable, Equatable {
    let pid: Int32
    let httpsPort: Int?
    let httpPort: Int?
    let lsVersion: String?
    let csrfToken: String
}

enum SubscriptionTierKind: String, Codable, Equatable {
    case free
    case pro
    case ultra
    case unknown

    var monthlyReferenceUSD: Double? {
        switch self {
        case .pro: return 20.0
        case .ultra: return 249.99
        case .free, .unknown: return nil
        }
    }

    var shortBadgeLabel: String? {
        switch self {
        case .free: return "Free"
        case .pro: return "Pro"
        case .ultra: return "Ultra"
        case .unknown: return nil
        }
    }

    static func infer(tierId: String, tierName: String, planName: String) -> SubscriptionTierKind {
        let combined = "\(tierId) \(tierName) \(planName)".lowercased()
        if combined.contains("ultra") {
            return .ultra
        }
        if combined.contains("pro") {
            return .pro
        }
        if combined.contains("free") || combined.contains("individual") || combined.contains("starter") || combined.contains("standard") {
            return .free
        }
        return .unknown
    }
}

struct StoredSubscriptionTier: Codable, Equatable {
    let tierId: String
    let tierName: String
    let tierKind: SubscriptionTierKind
    let monthlyReferenceUSD: Double?
    let updatedAtISO: String

    static func load(from url: URL) -> StoredSubscriptionTier? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(StoredSubscriptionTier.self, from: data)
    }

    static func save(_ tier: StoredSubscriptionTier, to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(tier) {
            try? data.write(to: url, options: .atomic)
        }
    }
}

struct UserProfileInfo: Equatable {
    let name: String
    let email: String
    let tierName: String
    let tierId: String
    let tierKind: SubscriptionTierKind
    let monthlyReferenceUSD: Double?

    init(
        name: String,
        email: String,
        tierName: String,
        tierId: String = "",
        tierKind: SubscriptionTierKind? = nil
    ) {
        self.name = name
        self.email = email
        self.tierName = tierName
        self.tierId = tierId
        let resolvedKind = tierKind ?? SubscriptionTierKind.infer(tierId: tierId, tierName: tierName, planName: tierName)
        self.tierKind = resolvedKind
        self.monthlyReferenceUSD = resolvedKind.monthlyReferenceUSD
    }

    func toStoredTier(updatedAt: Date = Date()) -> StoredSubscriptionTier? {
        guard tierKind != .unknown || !tierName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        return StoredSubscriptionTier(
            tierId: tierId,
            tierName: tierName,
            tierKind: tierKind,
            monthlyReferenceUSD: monthlyReferenceUSD,
            updatedAtISO: iso.string(from: updatedAt)
        )
    }
}

struct ModelQuotaItem: Identifiable, Equatable {
    let id: String
    let label: String
    let modelId: String
    let remainingFraction: Double?
    let resetTime: Date?
    let resetTimeISO: String?
    let tagTitle: String?
}

enum QuotaWindowKind: String, Codable, Equatable {
    case fiveHour = "5h"
    case weekly = "weekly"
    case unknown = "unknown"

    func shortLabel(_ lang: AppLanguage) -> String {
        switch self {
        case .fiveHour:
            return L10n.t(zhHans: "5小时", zhHant: "5小時", en: "5h", ru: "5ч", lang)
        case .weekly:
            return L10n.t(zhHans: "每周", zhHant: "每週", en: "Weekly", ru: "Неделя", lang)
        case .unknown:
            return L10n.t(zhHans: "配额", zhHant: "配額", en: "Quota", ru: "Квота", lang)
        }
    }

    func popoverLabel(_ lang: AppLanguage) -> String {
        switch self {
        case .fiveHour:
            return "5h"
        case .weekly:
            return L10n.t(zhHans: "周", zhHant: "週", en: "Wk", ru: "Нед", lang)
        case .unknown:
            return L10n.t(zhHans: "池", zhHant: "池", en: "Pool", ru: "Пул", lang)
        }
    }
}

struct QuotaWindowBucket: Identifiable, Equatable, Codable {
    let id: String
    let windowKind: QuotaWindowKind
    let displayName: String
    let remainingFraction: Double
    let resetTime: Date?
    let resetTimeISO: String?
    let description: String?

    var remainingPercent: Int {
        Int((min(max(remainingFraction, 0), 1) * 100).rounded())
    }

    func resetCountdownText(_ lang: AppLanguage) -> String {
        QuotaCountdownFormatter.full(resetTime: resetTime, lang: lang)
    }

    func shortCountdownText(_ lang: AppLanguage) -> String {
        QuotaCountdownFormatter.compact(resetTime: resetTime, lang: lang)
    }
}

enum QuotaCountdownFormatter {
    static func full(resetTime: Date?, lang: AppLanguage) -> String {
        guard let resetTime else {
            return L10n.t("未知重置时间", "Reset time unknown", lang)
        }
        let diff = Int(resetTime.timeIntervalSinceNow)
        if diff <= 0 {
            return L10n.t("即将重置", "Resetting soon", lang)
        }
        let hours = diff / 3600
        let mins = (diff % 3600) / 60
        if hours >= 24 {
            let days = hours / 24
            let remHours = hours % 24
            return L10n.t(
                zhHans: "\(days)天 \(remHours)小时后重置",
                zhHant: "\(days)天 \(remHours)小時後重置",
                en: "Resets in \(days)d \(remHours)h",
                ru: "Сброс через \(days)д \(remHours)ч",
                lang
            )
        }
        if hours > 0 {
            return L10n.t(
                zhHans: "\(hours)小时 \(mins)分后重置",
                zhHant: "\(hours)小時 \(mins)分後重置",
                en: "Resets in \(hours)h \(mins)m",
                ru: "Сброс через \(hours)ч \(mins)м",
                lang
            )
        }
        return L10n.t(
            zhHans: "\(max(1, mins))分钟后重置",
            zhHant: "\(max(1, mins))分鐘後重置",
            en: "Resets in \(max(1, mins))m",
            ru: "Сброс через \(max(1, mins))м",
            lang
        )
    }

    static func compact(resetTime: Date?, lang: AppLanguage) -> String {
        guard let resetTime else {
            return "--"
        }
        let diff = Int(resetTime.timeIntervalSinceNow)
        if diff <= 0 {
            return L10n.t(zhHans: "即将", zhHant: "即將", en: "Soon", ru: "Скоро", lang)
        }
        let hours = diff / 3600
        let mins = (diff % 3600) / 60
        if hours >= 24 {
            let days = hours / 24
            let remHours = hours % 24
            return L10n.t(
                zhHans: "\(days)天\(remHours)时",
                zhHant: "\(days)天\(remHours)時",
                en: "\(days)d \(remHours)h",
                ru: "\(days)д \(remHours)ч",
                lang
            )
        }
        if hours > 0 {
            return L10n.t(
                zhHans: "\(hours)时\(mins)分",
                zhHant: "\(hours)時\(mins)分",
                en: "\(hours)h \(mins)m",
                ru: "\(hours)ч \(mins)м",
                lang
            )
        }
        return L10n.t(
            zhHans: "\(max(1, mins))分",
            zhHant: "\(max(1, mins))分",
            en: "\(max(1, mins))m",
            ru: "\(max(1, mins))м",
            lang
        )
    }
}

struct QuotaPoolGroup: Identifiable, Equatable {
    let id: String
    let title: String
    let remainingFraction: Double
    let resetTime: Date?
    let models: [ModelQuotaItem]
    let buckets: [QuotaWindowBucket]
    let poolDescription: String?

    init(
        id: String,
        title: String,
        remainingFraction: Double,
        resetTime: Date?,
        models: [ModelQuotaItem],
        buckets: [QuotaWindowBucket] = [],
        poolDescription: String? = nil
    ) {
        self.id = id
        self.title = title
        self.buckets = buckets
        self.poolDescription = poolDescription
        self.models = models
        if let tightest = buckets.min(by: { $0.remainingFraction < $1.remainingFraction }) {
            self.remainingFraction = tightest.remainingFraction
            self.resetTime = tightest.resetTime ?? resetTime
        } else {
            self.remainingFraction = remainingFraction
            self.resetTime = resetTime
        }
    }

    var tightestBucket: QuotaWindowBucket? {
        buckets.min(by: { $0.remainingFraction < $1.remainingFraction })
    }

    var tightestWindowKind: QuotaWindowKind {
        tightestBucket?.windowKind ?? .unknown
    }

    var remainingPercent: Int {
        Int((min(max(remainingFraction, 0), 1) * 100).rounded())
    }

    var resetCountdownText: String {
        resetCountdownText(L10n.current)
    }

    func resetCountdownText(_ lang: AppLanguage) -> String {
        QuotaCountdownFormatter.full(resetTime: resetTime, lang: lang)
    }
}

struct StoredQuotaPoolDescriptor: Codable, Equatable, Identifiable {
    var id: String { poolKey }
    let poolKey: String
    let title: String
    let windowKinds: [QuotaWindowKind]

    static func load(from url: URL) -> [StoredQuotaPoolDescriptor] {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([StoredQuotaPoolDescriptor].self, from: data) else {
            return []
        }
        return decoded
    }

    static func save(_ descriptors: [StoredQuotaPoolDescriptor], to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(descriptors) {
            try? data.write(to: url, options: .atomic)
        }
    }
}

struct ResolvedMenuBarQuota: Equatable {
    let poolKey: String
    let poolTitle: String
    let windowKind: QuotaWindowKind
    let remainingFraction: Double
    let resetTime: Date?
    let matchedActiveSession: Bool

    var remainingPercent: Int {
        Int((min(max(remainingFraction, 0), 1) * 100).rounded())
    }

    func resetCountdownText(_ lang: AppLanguage) -> String {
        QuotaCountdownFormatter.full(resetTime: resetTime, lang: lang)
    }
}

extension QuotaPoolGroup {
    static func canonicalPoolKey(title: String) -> String {
        let low = title.lowercased()
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if low.contains("argon") && !low.contains("gemini models") { return "gemini-argon" }
        if low.contains("carbon") && !low.contains("gemini models") { return "gemini-carbon" }
        if low.contains("claude") || low.contains("gpt") || low.contains("3p") { return "third-party-claude-gpt" }
        if low.contains("gemini") { return "gemini" }
        return "pool:\(low)"
    }

    var stablePoolKey: String {
        Self.canonicalPoolKey(title: title)
    }

    static func scopeKey(poolKey: String, windowKind: QuotaWindowKind) -> String {
        "\(poolKey)|\(windowKind.rawValue)"
    }

    var availableWindowKinds: [QuotaWindowKind] {
        if buckets.isEmpty { return [.unknown] }
        var seen = Set<QuotaWindowKind>()
        var ordered: [QuotaWindowKind] = []
        for b in buckets where seen.insert(b.windowKind).inserted {
            ordered.append(b.windowKind)
        }
        return ordered.isEmpty ? [.unknown] : ordered
    }

    func toStoredDescriptor() -> StoredQuotaPoolDescriptor {
        StoredQuotaPoolDescriptor(
            poolKey: stablePoolKey,
            title: title,
            windowKinds: availableWindowKinds
        )
    }
}

struct SessionSummary: Identifiable, Equatable {
    let id: String
    let title: String
    let stepCount: Int
    let lastModifiedTime: Date?
    let status: String
    let workspaceName: String?
    let workspacePath: String?
    let branchName: String?
    let parentConversationId: String?
    let rootConversationId: String?
    let nestingDepth: Int
    let agentRole: String?

    init(
        id: String,
        title: String,
        stepCount: Int,
        lastModifiedTime: Date?,
        status: String,
        workspaceName: String? = nil,
        workspacePath: String? = nil,
        branchName: String? = nil,
        parentConversationId: String? = nil,
        rootConversationId: String? = nil,
        nestingDepth: Int = 0,
        agentRole: String? = nil
    ) {
        self.id = id
        self.title = title
        self.stepCount = stepCount
        self.lastModifiedTime = lastModifiedTime
        self.status = status
        self.workspaceName = workspaceName
        self.workspacePath = workspacePath
        self.branchName = branchName
        self.parentConversationId = parentConversationId
        self.rootConversationId = rootConversationId
        self.nestingDepth = nestingDepth
        self.agentRole = agentRole
    }

    var isRunning: Bool {
        status.uppercased().contains("RUNNING")
    }

    var isSubagent: Bool {
        nestingDepth > 0 || (parentConversationId?.isEmpty == false && parentConversationId != id)
    }
}

enum ContextBreakdownCategory: String, CaseIterable, Codable, Equatable {
    case systemPrompt
    case systemTools
    case mcpTools
    case skills
    case userRules
    case userMessages
    case assistantResponses
    case toolResults
    case subagents
    case compaction

    var colorIndex: Int {
        switch self {
        case .userMessages: return 0
        case .assistantResponses: return 1
        case .toolResults: return 2
        case .systemPrompt: return 3
        case .systemTools: return 4
        case .mcpTools: return 5
        case .skills: return 6
        case .userRules: return 7
        case .subagents: return 8
        case .compaction: return 9
        }
    }

    func localizedTitle(_ lang: AppLanguage) -> String {
        switch self {
        case .systemPrompt:
            return L10n.t(zhHans: "系统提示词", zhHant: "系統提示詞", en: "System Prompt", ru: "Сист. промпт", lang)
        case .systemTools:
            return L10n.t(zhHans: "系统工具", zhHant: "系統工具", en: "System Tools", ru: "Сист. инстр.", lang)
        case .mcpTools:
            return L10n.t(zhHans: "MCP 工具", zhHant: "MCP 工具", en: "MCP Tools", ru: "MCP инстр.", lang)
        case .skills:
            return L10n.t(zhHans: "Skills 技能", zhHant: "Skills 技能", en: "Skills", ru: "Навыки", lang)
        case .userRules:
            return L10n.t(zhHans: "用户规则", zhHant: "使用者規則", en: "User Rules", ru: "Правила", lang)
        case .userMessages:
            return L10n.t(zhHans: "用户消息", zhHant: "使用者訊息", en: "User Messages", ru: "Сообщения", lang)
        case .assistantResponses:
            return L10n.t(zhHans: "模型回复", zhHant: "模型回覆", en: "Model Reply", ru: "Ответы ИИ", lang)
        case .toolResults:
            return L10n.t(zhHans: "工具结果", zhHant: "工具結果", en: "Tool Results", ru: "Вывод инстр.", lang)
        case .subagents:
            return L10n.t(zhHans: "子代理", zhHant: "子代理", en: "Subagents", ru: "Субагенты", lang)
        case .compaction:
            return L10n.t(zhHans: "压缩摘要", zhHant: "壓縮摘要", en: "Compaction", ru: "Сжатие", lang)
        }
    }
}

struct ContextBreakdownItem: Identifiable, Equatable, Codable {
    var id: String { category.rawValue }
    let category: ContextBreakdownCategory
    let tokens: Int
    let fraction: Double
}

enum StepAnomalyKind: String, Codable, Equatable {
    case rateLimit = "rate_limit"
    case timeout = "timeout"
    case capacity = "capacity"
    case disconnect = "disconnect"
    case upstream = "upstream"
    case modelOutput = "model_output"
    case safety = "safety"
    case canceled = "canceled"
    case other = "other"

    func localizedLabel(_ lang: AppLanguage) -> String {
        switch self {
        case .rateLimit:
            return L10n.t(zhHans: "限流 429", zhHant: "限流 429", en: "Rate Limit", ru: "Лимит 429", lang)
        case .timeout:
            return L10n.t(zhHans: "超时", zhHant: "逾時", en: "Timeout", ru: "Таймаут", lang)
        case .capacity:
            return L10n.t(zhHans: "过载 503", zhHant: "過載 503", en: "Capacity", ru: "Перегрузка", lang)
        case .disconnect:
            return L10n.t(zhHans: "断连", zhHant: "斷線", en: "Disconnect", ru: "Разрыв", lang)
        case .upstream:
            return L10n.t(zhHans: "服务端 5xx", zhHant: "伺服器 5xx", en: "Upstream 5xx", ru: "Ошибка 5xx", lang)
        case .modelOutput:
            return L10n.t(zhHans: "输出异常", zhHant: "輸出異常", en: "Output Error", ru: "Сбой вывода", lang)
        case .safety:
            return L10n.t(zhHans: "安全拦截", zhHant: "安全攔截", en: "Safety", ru: "Фильтр", lang)
        case .canceled:
            return L10n.t(zhHans: "已取消", zhHant: "已取消", en: "Canceled", ru: "Отменено", lang)
        case .other:
            return L10n.t(zhHans: "重试异常", zhHant: "重試異常", en: "Retry Error", ru: "Повтор", lang)
        }
    }
}

struct SessionStepItem: Identifiable, Equatable {
    let id: Int
    let stepNumber: Int
    let modelId: String
    let modelDisplayName: String
    let inputTokens: Int
    let cacheReadTokens: Int
    let outputTokens: Int
    let thinkingOutputTokens: Int
    let responseOutputTokens: Int
    let timeToFirstTokenSec: Double?
    let streamingDurationSec: Double?
    let tokensPerSecond: Double?
    let estimatedCostUSD: Double
    let isCompactionStep: Bool
    let retryCount: Int
    let anomalyKind: StepAnomalyKind?
    let anomalyExcerpt: String?

    var activeContextTokens: Int {
        inputTokens + cacheReadTokens
    }
}

struct SessionModelUsageTrace: Identifiable, Equatable {
    var id: String { modelId }
    let modelId: String
    let modelDisplayName: String
    let stepCount: Int
    let peakContextTokens: Int
    let estimatedCostUSD: Double
}

struct SessionContextSnapshot: Equatable {
    let cascadeId: String
    let title: String
    let modelId: String
    let modelDisplayName: String
    let inputTokens: Int
    let cacheReadTokens: Int
    let outputTokens: Int
    let thinkingOutputTokens: Int
    let responseOutputTokens: Int
    let contextLimitTokens: Int
    let timeToFirstTokenSec: Double?
    let streamingDurationSec: Double?
    let updatedAt: Date
    let contextBreakdown: [ContextBreakdownItem]
    let sessionStepCount: Int
    let sessionAvgTokensPerSecond: Double?
    let sessionAvgTTFTSec: Double?
    let sessionTotalCostUSD: Double
    let anomalyStepCount: Int
    let recentSteps: [SessionStepItem]
    let compactionCount: Int
    let modelTraces: [SessionModelUsageTrace]

    init(
        cascadeId: String,
        title: String,
        modelId: String,
        modelDisplayName: String,
        inputTokens: Int,
        cacheReadTokens: Int,
        outputTokens: Int,
        thinkingOutputTokens: Int,
        responseOutputTokens: Int,
        contextLimitTokens: Int,
        timeToFirstTokenSec: Double?,
        streamingDurationSec: Double?,
        updatedAt: Date,
        contextBreakdown: [ContextBreakdownItem] = [],
        sessionStepCount: Int = 1,
        sessionAvgTokensPerSecond: Double? = nil,
        sessionAvgTTFTSec: Double? = nil,
        sessionTotalCostUSD: Double = 0,
        anomalyStepCount: Int = 0,
        recentSteps: [SessionStepItem] = [],
        compactionCount: Int = 0,
        modelTraces: [SessionModelUsageTrace] = []
    ) {
        self.cascadeId = cascadeId
        self.title = title
        self.modelId = modelId
        self.modelDisplayName = modelDisplayName
        self.inputTokens = inputTokens
        self.cacheReadTokens = cacheReadTokens
        self.outputTokens = outputTokens
        self.thinkingOutputTokens = thinkingOutputTokens
        self.responseOutputTokens = responseOutputTokens
        self.contextLimitTokens = contextLimitTokens
        self.timeToFirstTokenSec = timeToFirstTokenSec
        self.streamingDurationSec = streamingDurationSec
        self.updatedAt = updatedAt
        self.contextBreakdown = contextBreakdown
        self.sessionStepCount = sessionStepCount
        self.sessionAvgTokensPerSecond = sessionAvgTokensPerSecond
        self.sessionAvgTTFTSec = sessionAvgTTFTSec
        self.sessionTotalCostUSD = sessionTotalCostUSD
        self.anomalyStepCount = anomalyStepCount
        self.recentSteps = recentSteps
        self.compactionCount = compactionCount
        self.modelTraces = modelTraces
    }

    var activeContextTokens: Int {
        inputTokens + cacheReadTokens
    }

    var totalTurnTokens: Int {
        activeContextTokens + outputTokens
    }

    var usageFraction: Double {
        guard contextLimitTokens > 0 else { return 0 }
        return min(1.0, Double(activeContextTokens) / Double(contextLimitTokens))
    }

    var cacheHitRatio: Double {
        guard activeContextTokens > 0 else { return 0 }
        return Double(cacheReadTokens) / Double(activeContextTokens)
    }

    var tokensPerSecond: Double? {
        guard let dur = streamingDurationSec, dur > 0.05, outputTokens > 0 else { return nil }
        return Double(outputTokens) / dur
    }
}

enum UsagePeriod: String, CaseIterable, Identifiable {
    case today = "今日"
    case days7 = "近 7 天"
    case days30 = "近 30 天"
    case all = "全部"

    var id: String { rawValue }

    func localizedTitle(_ lang: AppLanguage) -> String {
        switch self {
        case .today: return L10n.t("今日", "Today", lang)
        case .days7: return L10n.t("近 7 天", "7 Days", lang)
        case .days30: return L10n.t("近 30 天", "30 Days", lang)
        case .all: return L10n.t("全部", "All", lang)
        }
    }
}

enum UsageClientSource: String, Codable, Equatable, CaseIterable {
    case desktop
    case cli
    case geminiCLI = "gemini_cli"

    func localizedTitle(_ lang: AppLanguage) -> String {
        switch self {
        case .desktop:
            return L10n.t(zhHans: "桌面端", zhHant: "桌面端", en: "Desktop", ru: "Десктоп", lang)
        case .cli:
            return L10n.t(zhHans: "CLI", zhHant: "CLI", en: "CLI", ru: "CLI", lang)
        case .geminiCLI:
            return L10n.t(zhHans: "Gemini CLI", zhHant: "Gemini CLI", en: "Gemini CLI", ru: "Gemini CLI", lang)
        }
    }
}

enum UsageSourceFilter: String, CaseIterable, Identifiable {
    case all
    case desktop
    case cli
    case geminiCLI = "gemini_cli"

    var id: String { rawValue }

    func localizedTitle(_ lang: AppLanguage) -> String {
        switch self {
        case .all:
            return L10n.t(zhHans: "全部来源", zhHant: "全部來源", en: "All Sources", ru: "Все источники", lang)
        case .desktop:
            return L10n.t(zhHans: "桌面端", zhHant: "桌面端", en: "Desktop", ru: "Десктоп", lang)
        case .cli:
            return L10n.t(zhHans: "Antigravity CLI", zhHant: "Antigravity CLI", en: "Antigravity CLI", ru: "Antigravity CLI", lang)
        case .geminiCLI:
            return L10n.t(zhHans: "Gemini CLI", zhHant: "Gemini CLI", en: "Gemini CLI", ru: "Gemini CLI", lang)
        }
    }

    func matches(_ source: UsageClientSource) -> Bool {
        switch self {
        case .all: return true
        case .desktop: return source == .desktop
        case .cli: return source == .cli
        case .geminiCLI: return source == .geminiCLI
        }
    }
}

enum UsageCycleScope: Equatable {
    case period(UsagePeriod)
    case quota5h(windowStart: Date, windowEnd: Date)
    case quotaWeekly(windowStart: Date, windowEnd: Date)
}

struct HourlyUsageBucket: Identifiable, Equatable, Codable {
    var id: Int { hour }
    let hour: Int
    var inputTokens: Int
    var cacheReadTokens: Int
    var outputTokens: Int
    var requestCount: Int
    var estimatedCostUSD: Double
    var cacheSavingsUSD: Double

    init(
        hour: Int,
        inputTokens: Int = 0,
        cacheReadTokens: Int = 0,
        outputTokens: Int = 0,
        requestCount: Int = 0,
        estimatedCostUSD: Double = 0,
        cacheSavingsUSD: Double = 0
    ) {
        self.hour = hour
        self.inputTokens = inputTokens
        self.cacheReadTokens = cacheReadTokens
        self.outputTokens = outputTokens
        self.requestCount = requestCount
        self.estimatedCostUSD = estimatedCostUSD
        self.cacheSavingsUSD = cacheSavingsUSD
    }

    var totalTokens: Int {
        inputTokens + cacheReadTokens + outputTokens
    }

    var promptTokens: Int {
        inputTokens + cacheReadTokens
    }

    var cacheHitRate: Double {
        promptTokens > 0 ? Double(cacheReadTokens) / Double(promptTokens) : 0
    }
}

struct ToolUsageSummary: Identifiable, Equatable, Codable {
    var id: String { toolName }
    let toolName: String
    let category: String
    var callCount: Int
    var share: Double

    static func categorize(_ toolName: String) -> String {
        let low = toolName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if low.hasPrefix("mcp_") || low.contains("::") {
            return "mcp"
        }
        if low.contains("command") || low.contains("shell") || low == "bash" || low == "exec" || low.contains("terminal") {
            return "shell"
        }
        if low.contains("grep") || low.contains("find") || low.contains("search") || low.contains("glob") || low.contains("ripgrep") {
            return "search"
        }
        if low.contains("file") || low.contains("read_") || low.contains("write_") || low.contains("edit_") || low.contains("list_dir") || low.contains("replace") {
            return "file"
        }
        if low.contains("url") || low.contains("fetch") || low.contains("browser") || low.contains("web") {
            return "web"
        }
        if low.contains("subagent") || low.contains("swarm") || low.contains("ask_question") || low.contains("schedule") || low.contains("task") {
            return "agent"
        }
        return "other"
    }
}

struct ProjectDrilldownDetail: Equatable {
    let projectKey: String
    let displayName: String
    let models: [ModelUsageSummary]
    let sessions: [SessionUsageSummary]
    let totalTokens: Int
    let estimatedCostUSD: Double
    let cacheSavingsUSD: Double
    let cacheHitRate: Double
    let over200kRequestCount: Int
    let requestCount: Int
}

struct QuotaValueEstimate: Identifiable, Equatable {
    enum Confidence: Equatable {
        case insufficientSample
        case roughEstimate
        case normal
    }

    let id: String
    let poolKey: String
    let poolTitle: String
    let windowKind: QuotaWindowKind
    let remainingFraction: Double
    let usedFraction: Double
    let windowCostUSD: Double
    let windowTokens: Int
    let windowRequestCount: Int
    let cacheHitRate: Double
    let projectedFullCostUSD: Double?
    let projectedFullTokens: Int?
    let confidence: Confidence
}

struct DailyUsageBucket: Identifiable, Equatable, Codable {
    var id: String { dateKey }
    let dateKey: String // YYYY-MM-DD (local timezone)
    var inputTokens: Int
    var cacheReadTokens: Int
    var outputTokens: Int
    var requestCount: Int
    var estimatedCostUSD: Double
    var cacheSavingsUSD: Double
    var over200kRequestCount: Int
    var over200kTokens: Int
    var over200kPremiumUSD: Double

    init(
        dateKey: String,
        inputTokens: Int,
        cacheReadTokens: Int,
        outputTokens: Int,
        requestCount: Int,
        estimatedCostUSD: Double,
        cacheSavingsUSD: Double = 0,
        over200kRequestCount: Int = 0,
        over200kTokens: Int = 0,
        over200kPremiumUSD: Double = 0
    ) {
        self.dateKey = dateKey
        self.inputTokens = inputTokens
        self.cacheReadTokens = cacheReadTokens
        self.outputTokens = outputTokens
        self.requestCount = requestCount
        self.estimatedCostUSD = estimatedCostUSD
        self.cacheSavingsUSD = cacheSavingsUSD
        self.over200kRequestCount = over200kRequestCount
        self.over200kTokens = over200kTokens
        self.over200kPremiumUSD = over200kPremiumUSD
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dateKey = try c.decode(String.self, forKey: .dateKey)
        inputTokens = try c.decode(Int.self, forKey: .inputTokens)
        cacheReadTokens = try c.decode(Int.self, forKey: .cacheReadTokens)
        outputTokens = try c.decode(Int.self, forKey: .outputTokens)
        requestCount = try c.decode(Int.self, forKey: .requestCount)
        estimatedCostUSD = try c.decode(Double.self, forKey: .estimatedCostUSD)
        cacheSavingsUSD = try c.decodeIfPresent(Double.self, forKey: .cacheSavingsUSD) ?? 0
        over200kRequestCount = try c.decodeIfPresent(Int.self, forKey: .over200kRequestCount) ?? 0
        over200kTokens = try c.decodeIfPresent(Int.self, forKey: .over200kTokens) ?? 0
        over200kPremiumUSD = try c.decodeIfPresent(Double.self, forKey: .over200kPremiumUSD) ?? 0
    }

    var totalTokens: Int {
        inputTokens + cacheReadTokens + outputTokens
    }

    var promptTokens: Int {
        inputTokens + cacheReadTokens
    }

    var cacheHitRate: Double {
        promptTokens > 0 ? Double(cacheReadTokens) / Double(promptTokens) : 0
    }

    var over200kRequestRate: Double {
        requestCount > 0 ? Double(over200kRequestCount) / Double(requestCount) : 0
    }

    var grossCostBeforeCacheUSD: Double {
        estimatedCostUSD + cacheSavingsUSD
    }
}

struct ModelUsageSummary: Identifiable, Equatable {
    var id: String { modelKey }
    let modelKey: String
    let displayName: String
    let inputTokens: Int
    let cacheReadTokens: Int
    let outputTokens: Int
    let requestCount: Int
    let estimatedCostUSD: Double
    let cacheSavingsUSD: Double
    let over200kRequestCount: Int
    let over200kTokens: Int
    let over200kPremiumUSD: Double

    init(
        modelKey: String,
        displayName: String,
        inputTokens: Int,
        cacheReadTokens: Int,
        outputTokens: Int,
        requestCount: Int,
        estimatedCostUSD: Double,
        cacheSavingsUSD: Double = 0,
        over200kRequestCount: Int = 0,
        over200kTokens: Int = 0,
        over200kPremiumUSD: Double = 0
    ) {
        self.modelKey = modelKey
        self.displayName = displayName
        self.inputTokens = inputTokens
        self.cacheReadTokens = cacheReadTokens
        self.outputTokens = outputTokens
        self.requestCount = requestCount
        self.estimatedCostUSD = estimatedCostUSD
        self.cacheSavingsUSD = cacheSavingsUSD
        self.over200kRequestCount = over200kRequestCount
        self.over200kTokens = over200kTokens
        self.over200kPremiumUSD = over200kPremiumUSD
    }

    var totalTokens: Int {
        inputTokens + cacheReadTokens + outputTokens
    }

    var promptTokens: Int {
        inputTokens + cacheReadTokens
    }

    var cacheHitRate: Double {
        promptTokens > 0 ? Double(cacheReadTokens) / Double(promptTokens) : 0
    }

    var over200kRequestRate: Double {
        requestCount > 0 ? Double(over200kRequestCount) / Double(requestCount) : 0
    }

    var grossCostBeforeCacheUSD: Double {
        estimatedCostUSD + cacheSavingsUSD
    }
}

struct ProjectUsageSummary: Identifiable, Equatable {
    var id: String { projectKey }
    let projectKey: String
    let displayName: String
    let inputTokens: Int
    let cacheReadTokens: Int
    let outputTokens: Int
    let requestCount: Int
    let sessionCount: Int
    let estimatedCostUSD: Double
    let cacheSavingsUSD: Double
    let over200kRequestCount: Int
    let over200kTokens: Int
    let over200kPremiumUSD: Double

    init(
        projectKey: String,
        displayName: String,
        inputTokens: Int,
        cacheReadTokens: Int,
        outputTokens: Int,
        requestCount: Int,
        sessionCount: Int,
        estimatedCostUSD: Double,
        cacheSavingsUSD: Double = 0,
        over200kRequestCount: Int = 0,
        over200kTokens: Int = 0,
        over200kPremiumUSD: Double = 0
    ) {
        self.projectKey = projectKey
        self.displayName = displayName
        self.inputTokens = inputTokens
        self.cacheReadTokens = cacheReadTokens
        self.outputTokens = outputTokens
        self.requestCount = requestCount
        self.sessionCount = sessionCount
        self.estimatedCostUSD = estimatedCostUSD
        self.cacheSavingsUSD = cacheSavingsUSD
        self.over200kRequestCount = over200kRequestCount
        self.over200kTokens = over200kTokens
        self.over200kPremiumUSD = over200kPremiumUSD
    }

    var totalTokens: Int {
        inputTokens + cacheReadTokens + outputTokens
    }

    var promptTokens: Int {
        inputTokens + cacheReadTokens
    }

    var cacheHitRate: Double {
        promptTokens > 0 ? Double(cacheReadTokens) / Double(promptTokens) : 0
    }

    var over200kRequestRate: Double {
        requestCount > 0 ? Double(over200kRequestCount) / Double(requestCount) : 0
    }

    var grossCostBeforeCacheUSD: Double {
        estimatedCostUSD + cacheSavingsUSD
    }
}

struct SessionUsageSummary: Identifiable, Equatable {
    var id: String { "\(clientSource.rawValue)|\(cascadeId)" }
    let cascadeId: String
    let title: String
    let projectName: String?
    let clientSource: UsageClientSource
    let inputTokens: Int
    let cacheReadTokens: Int
    let outputTokens: Int
    let requestCount: Int
    let estimatedCostUSD: Double
    let cacheSavingsUSD: Double
    let over200kRequestCount: Int
    let over200kTokens: Int
    let over200kPremiumUSD: Double
    let lastDateKey: String

    init(
        cascadeId: String,
        title: String,
        projectName: String?,
        clientSource: UsageClientSource,
        inputTokens: Int,
        cacheReadTokens: Int,
        outputTokens: Int,
        requestCount: Int,
        estimatedCostUSD: Double,
        cacheSavingsUSD: Double = 0,
        over200kRequestCount: Int = 0,
        over200kTokens: Int = 0,
        over200kPremiumUSD: Double = 0,
        lastDateKey: String
    ) {
        self.cascadeId = cascadeId
        self.title = title
        self.projectName = projectName
        self.clientSource = clientSource
        self.inputTokens = inputTokens
        self.cacheReadTokens = cacheReadTokens
        self.outputTokens = outputTokens
        self.requestCount = requestCount
        self.estimatedCostUSD = estimatedCostUSD
        self.cacheSavingsUSD = cacheSavingsUSD
        self.over200kRequestCount = over200kRequestCount
        self.over200kTokens = over200kTokens
        self.over200kPremiumUSD = over200kPremiumUSD
        self.lastDateKey = lastDateKey
    }

    var totalTokens: Int {
        inputTokens + cacheReadTokens + outputTokens
    }

    var promptTokens: Int {
        inputTokens + cacheReadTokens
    }

    var cacheHitRate: Double {
        promptTokens > 0 ? Double(cacheReadTokens) / Double(promptTokens) : 0
    }

    var over200kRequestRate: Double {
        requestCount > 0 ? Double(over200kRequestCount) / Double(requestCount) : 0
    }

    var grossCostBeforeCacheUSD: Double {
        estimatedCostUSD + cacheSavingsUSD
    }
}

struct UsageSnapshotRow: Equatable {
    let cascadeId: String
    let clientSource: UsageClientSource
    let dateKey: String
    let hourOfDay: Int
    let minTimestampEpoch: Double
    let maxTimestampEpoch: Double
    let modelKey: String
    let modelDisplayName: String
    let projectKey: String
    let projectDisplayName: String
    let sessionTitle: String
    let isOver200k: Bool
    let inputTokens: Int
    let cacheReadTokens: Int
    let outputTokens: Int
    let requestCount: Int
    let estimatedCostUSD: Double
    let cacheSavingsUSD: Double
    let over200kPremiumUSD: Double
    let toolCalls: [String: Int]

    init(
        cascadeId: String,
        clientSource: UsageClientSource,
        dateKey: String,
        hourOfDay: Int = 0,
        minTimestampEpoch: Double = 0,
        maxTimestampEpoch: Double = 0,
        modelKey: String,
        modelDisplayName: String,
        projectKey: String,
        projectDisplayName: String,
        sessionTitle: String,
        isOver200k: Bool = false,
        inputTokens: Int,
        cacheReadTokens: Int,
        outputTokens: Int,
        requestCount: Int,
        estimatedCostUSD: Double,
        cacheSavingsUSD: Double = 0,
        over200kPremiumUSD: Double = 0,
        toolCalls: [String: Int] = [:]
    ) {
        self.cascadeId = cascadeId
        self.clientSource = clientSource
        self.dateKey = dateKey
        self.hourOfDay = max(0, min(23, hourOfDay))
        self.minTimestampEpoch = minTimestampEpoch
        self.maxTimestampEpoch = maxTimestampEpoch
        self.modelKey = modelKey
        self.modelDisplayName = modelDisplayName
        self.projectKey = projectKey
        self.projectDisplayName = projectDisplayName
        self.sessionTitle = sessionTitle
        self.isOver200k = isOver200k
        self.inputTokens = inputTokens
        self.cacheReadTokens = cacheReadTokens
        self.outputTokens = outputTokens
        self.requestCount = requestCount
        self.estimatedCostUSD = estimatedCostUSD
        self.cacheSavingsUSD = cacheSavingsUSD
        self.over200kPremiumUSD = over200kPremiumUSD
        self.toolCalls = toolCalls
    }

    var totalTokens: Int {
        inputTokens + cacheReadTokens + outputTokens
    }

    var promptTokens: Int {
        inputTokens + cacheReadTokens
    }
}

struct UsageHistorySnapshot: Equatable {
    let dailyBuckets: [DailyUsageBucket] // sorted ascending by dateKey
    let modelSummariesByPeriod: [UsagePeriod: [ModelUsageSummary]]
    let projectSummariesByPeriod: [UsagePeriod: [ProjectUsageSummary]]
    let sessionSummariesByPeriod: [UsagePeriod: [SessionUsageSummary]]
    let totalsByPeriod: [UsagePeriod: DailyUsageBucket]
    let scannedFilesCount: Int
    let desktopArchiveCount: Int
    let cliArchiveCount: Int
    let geminiCLIArchiveCount: Int
    let scannedAt: Date
    let cachedRows: [UsageSnapshotRow]
    let hourlyBucketsByPeriod: [UsagePeriod: [HourlyUsageBucket]]
    let toolSummariesByPeriod: [UsagePeriod: [ToolUsageSummary]]
    let projectDrilldownsByPeriod: [UsagePeriod: [String: ProjectDrilldownDetail]]

    init(
        dailyBuckets: [DailyUsageBucket],
        modelSummariesByPeriod: [UsagePeriod: [ModelUsageSummary]],
        projectSummariesByPeriod: [UsagePeriod: [ProjectUsageSummary]] = [:],
        sessionSummariesByPeriod: [UsagePeriod: [SessionUsageSummary]] = [:],
        totalsByPeriod: [UsagePeriod: DailyUsageBucket],
        scannedFilesCount: Int,
        desktopArchiveCount: Int? = nil,
        cliArchiveCount: Int = 0,
        geminiCLIArchiveCount: Int = 0,
        scannedAt: Date,
        cachedRows: [UsageSnapshotRow] = [],
        hourlyBucketsByPeriod: [UsagePeriod: [HourlyUsageBucket]] = [:],
        toolSummariesByPeriod: [UsagePeriod: [ToolUsageSummary]] = [:],
        projectDrilldownsByPeriod: [UsagePeriod: [String: ProjectDrilldownDetail]] = [:]
    ) {
        self.dailyBuckets = dailyBuckets
        self.modelSummariesByPeriod = modelSummariesByPeriod
        self.projectSummariesByPeriod = projectSummariesByPeriod
        self.sessionSummariesByPeriod = sessionSummariesByPeriod
        self.totalsByPeriod = totalsByPeriod
        self.scannedFilesCount = scannedFilesCount
        self.desktopArchiveCount = desktopArchiveCount ?? scannedFilesCount
        self.cliArchiveCount = cliArchiveCount
        self.geminiCLIArchiveCount = geminiCLIArchiveCount
        self.scannedAt = scannedAt
        self.cachedRows = cachedRows
        self.hourlyBucketsByPeriod = hourlyBucketsByPeriod
        self.toolSummariesByPeriod = toolSummariesByPeriod
        self.projectDrilldownsByPeriod = projectDrilldownsByPeriod
    }

    static let empty = UsageHistorySnapshot(
        dailyBuckets: [],
        modelSummariesByPeriod: [:],
        projectSummariesByPeriod: [:],
        sessionSummariesByPeriod: [:],
        totalsByPeriod: [:],
        scannedFilesCount: 0,
        desktopArchiveCount: 0,
        cliArchiveCount: 0,
        geminiCLIArchiveCount: 0,
        scannedAt: Date(),
        cachedRows: [],
        hourlyBucketsByPeriod: [:],
        toolSummariesByPeriod: [:],
        projectDrilldownsByPeriod: [:]
    )

    func filtered(by source: UsageSourceFilter) -> UsageHistorySnapshot {
        if source == .all {
            return self
        }
        let matchingRows = cachedRows.filter { source.matches($0.clientSource) }
        let dCount = source == .desktop ? desktopArchiveCount : 0
        let cCount = source == .cli ? cliArchiveCount : 0
        let gCount = source == .geminiCLI ? geminiCLIArchiveCount : 0
        return Self.build(
            from: matchingRows,
            scannedFilesCount: dCount + cCount + gCount,
            desktopArchiveCount: dCount,
            cliArchiveCount: cCount,
            geminiCLIArchiveCount: gCount,
            scannedAt: scannedAt
        )
    }

    func quotaWindowSummary(start: Date, end: Date, source: UsageSourceFilter) -> UsageHistorySnapshot {
        guard start <= end else {
            return Self.build(
                from: [],
                scannedFilesCount: 0,
                desktopArchiveCount: 0,
                cliArchiveCount: 0,
                geminiCLIArchiveCount: 0,
                scannedAt: scannedAt
            )
        }
        let startEpoch = start.timeIntervalSince1970
        let endEpoch = end.timeIntervalSince1970
        let matchingRows = cachedRows.filter { row in
            guard source.matches(row.clientSource) else { return false }
            guard row.maxTimestampEpoch > 0 && row.minTimestampEpoch > 0 else { return false }
            return row.maxTimestampEpoch >= startEpoch && row.minTimestampEpoch <= endEpoch
        }
        let dCount = (source == .all || source == .desktop) ? desktopArchiveCount : 0
        let cCount = (source == .all || source == .cli) ? cliArchiveCount : 0
        let gCount = (source == .all || source == .geminiCLI) ? geminiCLIArchiveCount : 0
        return Self.build(
            from: matchingRows,
            scannedFilesCount: dCount + cCount + gCount,
            desktopArchiveCount: dCount,
            cliArchiveCount: cCount,
            geminiCLIArchiveCount: gCount,
            scannedAt: scannedAt
        )
    }

    func estimateQuotaValues(
        pools: [QuotaPoolGroup],
        source: UsageSourceFilter,
        now: Date = Date()
    ) -> [QuotaValueEstimate] {
        let poolKeysPresent = Set(pools.map(\.stablePoolKey))
        var estimates: [QuotaValueEstimate] = []

        for pool in pools {
            let poolKey = pool.stablePoolKey
            let normalizedPoolModels: Set<String> = Set(pool.models.flatMap { item -> [String] in
                let mid = item.modelId.trimmingCharacters(in: .whitespacesAndNewlines)
                let lbl = item.label.trimmingCharacters(in: .whitespacesAndNewlines)
                var keys: [String] = []
                if !mid.isEmpty {
                    keys.append(mid.lowercased())
                    keys.append(PricingCatalog.normalizeModelKey(mid).lowercased())
                }
                if !lbl.isEmpty {
                    keys.append(lbl.lowercased())
                    keys.append(PricingCatalog.normalizeModelKey(lbl).lowercased())
                }
                return keys
            })

            for bucket in pool.buckets {
                let windowDuration: TimeInterval
                switch bucket.windowKind {
                case .fiveHour:
                    windowDuration = 5 * 3600
                case .weekly:
                    windowDuration = 7 * 86400
                case .unknown:
                    continue
                }
                guard let resetTime = bucket.resetTime else { continue }
                let windowStart = resetTime.addingTimeInterval(-windowDuration)
                let windowEnd = resetTime
                let startEpoch = windowStart.timeIntervalSince1970
                let endEpoch = windowEnd.timeIntervalSince1970

                let remaining = min(1.0, max(0.0, bucket.remainingFraction))
                let used = max(0.0, 1.0 - remaining)

                var costUSD = 0.0
                var inputTok = 0
                var cacheTok = 0
                var outputTok = 0
                var reqCount = 0

                for row in cachedRows {
                    guard source.matches(row.clientSource) else { continue }
                    guard row.maxTimestampEpoch > 0 && row.minTimestampEpoch > 0 else { continue }
                    guard row.maxTimestampEpoch >= startEpoch && row.minTimestampEpoch <= endEpoch else { continue }
                    guard Self.pool(
                        poolKey: poolKey,
                        poolKeysPresent: poolKeysPresent,
                        normalizedPoolModels: normalizedPoolModels,
                        matchesModelKey: row.modelKey
                    ) else { continue }

                    costUSD += row.estimatedCostUSD
                    inputTok += row.inputTokens
                    cacheTok += row.cacheReadTokens
                    outputTok += row.outputTokens
                    reqCount += row.requestCount
                }

                let totalTok = inputTok + cacheTok + outputTok
                let promptTok = inputTok + cacheTok
                let hitRate = promptTok > 0 ? Double(cacheTok) / Double(promptTok) : 0

                let confidence: QuotaValueEstimate.Confidence
                let projectedCost: Double?
                let projectedTokens: Int?
                if used < 0.05 || reqCount == 0 {
                    confidence = .insufficientSample
                    projectedCost = nil
                    projectedTokens = nil
                } else if used < 0.15 {
                    confidence = .roughEstimate
                    projectedCost = costUSD / used
                    projectedTokens = Int((Double(totalTok) / used).rounded())
                } else {
                    confidence = .normal
                    projectedCost = costUSD / used
                    projectedTokens = Int((Double(totalTok) / used).rounded())
                }

                estimates.append(QuotaValueEstimate(
                    id: "\(poolKey)|\(bucket.windowKind.rawValue)|\(bucket.id)",
                    poolKey: poolKey,
                    poolTitle: pool.title,
                    windowKind: bucket.windowKind,
                    remainingFraction: remaining,
                    usedFraction: used,
                    windowCostUSD: costUSD,
                    windowTokens: totalTok,
                    windowRequestCount: reqCount,
                    cacheHitRate: hitRate,
                    projectedFullCostUSD: projectedCost,
                    projectedFullTokens: projectedTokens,
                    confidence: confidence
                ))
            }
        }

        return estimates
    }

    private static func pool(
        poolKey: String,
        poolKeysPresent: Set<String>,
        normalizedPoolModels: Set<String>,
        matchesModelKey modelKey: String
    ) -> Bool {
        let low = modelKey.lowercased()
        switch poolKey {
        case "gemini-argon":
            return low.contains("argon")
        case "gemini-carbon":
            return low.contains("carbon")
        case "third-party-claude-gpt":
            return low.contains("claude") || low.contains("gpt")
        case "gemini":
            if low.contains("claude") || low.contains("gpt") { return false }
            if poolKeysPresent.contains("gemini-argon") && low.contains("argon") { return false }
            if poolKeysPresent.contains("gemini-carbon") && low.contains("carbon") { return false }
            return low.contains("gemini") || normalizedPoolModels.contains(low)
        default:
            return normalizedPoolModels.contains(low)
        }
    }

    static func build(
        from rows: [UsageSnapshotRow],
        scannedFilesCount: Int,
        desktopArchiveCount: Int,
        cliArchiveCount: Int,
        geminiCLIArchiveCount: Int = 0,
        scannedAt: Date = Date(),
        referenceDate: Date = Date()
    ) -> UsageHistorySnapshot {
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = .current
        df.dateFormat = "yyyy-MM-dd"

        let cal = Calendar.current
        let todayKey = df.string(from: referenceDate)
        let cutoff7Key = df.string(from: cal.date(byAdding: .day, value: -6, to: referenceDate) ?? referenceDate)
        let cutoff30Key = df.string(from: cal.date(byAdding: .day, value: -29, to: referenceDate) ?? referenceDate)

        var dailyMap: [String: DailyUsageBucket] = [:]
        var periodModelMaps: [UsagePeriod: [String: ModelUsageSummary]] = [
            .today: [:], .days7: [:], .days30: [:], .all: [:]
        ]
        var periodProjectMaps: [UsagePeriod: [String: (summary: ProjectUsageSummary, sessionIds: Set<String>)]] = [
            .today: [:], .days7: [:], .days30: [:], .all: [:]
        ]
        var periodSessionMaps: [UsagePeriod: [String: SessionUsageSummary]] = [
            .today: [:], .days7: [:], .days30: [:], .all: [:]
        ]
        var periodTotals: [UsagePeriod: DailyUsageBucket] = [
            .today: DailyUsageBucket(dateKey: todayKey, inputTokens: 0, cacheReadTokens: 0, outputTokens: 0, requestCount: 0, estimatedCostUSD: 0, cacheSavingsUSD: 0),
            .days7: DailyUsageBucket(dateKey: cutoff7Key, inputTokens: 0, cacheReadTokens: 0, outputTokens: 0, requestCount: 0, estimatedCostUSD: 0, cacheSavingsUSD: 0),
            .days30: DailyUsageBucket(dateKey: cutoff30Key, inputTokens: 0, cacheReadTokens: 0, outputTokens: 0, requestCount: 0, estimatedCostUSD: 0, cacheSavingsUSD: 0),
            .all: DailyUsageBucket(dateKey: "all", inputTokens: 0, cacheReadTokens: 0, outputTokens: 0, requestCount: 0, estimatedCostUSD: 0, cacheSavingsUSD: 0)
        ]
        var periodHourlyMaps: [UsagePeriod: [Int: HourlyUsageBucket]] = [
            .today: [:], .days7: [:], .days30: [:], .all: [:]
        ]
        var periodToolCounts: [UsagePeriod: [String: Int]] = [
            .today: [:], .days7: [:], .days30: [:], .all: [:]
        ]
        var periodDrilldownAccum: [UsagePeriod: [String: DrilldownAccumulator]] = [
            .today: [:], .days7: [:], .days30: [:], .all: [:]
        ]

        for row in rows {
            let rowTotalTokens = row.totalTokens
            let rowOver200kReq = row.isOver200k ? row.requestCount : 0
            let rowOver200kTok = row.isOver200k ? rowTotalTokens : 0
            let rowOver200kPrem = row.isOver200k ? row.over200kPremiumUSD : 0.0

            if var day = dailyMap[row.dateKey] {
                day.inputTokens += row.inputTokens
                day.cacheReadTokens += row.cacheReadTokens
                day.outputTokens += row.outputTokens
                day.requestCount += row.requestCount
                day.estimatedCostUSD += row.estimatedCostUSD
                day.cacheSavingsUSD += row.cacheSavingsUSD
                day.over200kRequestCount += rowOver200kReq
                day.over200kTokens += rowOver200kTok
                day.over200kPremiumUSD += rowOver200kPrem
                dailyMap[row.dateKey] = day
            } else {
                dailyMap[row.dateKey] = DailyUsageBucket(
                    dateKey: row.dateKey,
                    inputTokens: row.inputTokens,
                    cacheReadTokens: row.cacheReadTokens,
                    outputTokens: row.outputTokens,
                    requestCount: row.requestCount,
                    estimatedCostUSD: row.estimatedCostUSD,
                    cacheSavingsUSD: row.cacheSavingsUSD,
                    over200kRequestCount: rowOver200kReq,
                    over200kTokens: rowOver200kTok,
                    over200kPremiumUSD: rowOver200kPrem
                )
            }

            let sessionMapKey = "\(row.clientSource.rawValue)|\(row.cascadeId.lowercased())"
            let projectNameForSession: String? = row.projectKey == "__unassigned__" ? nil : row.projectDisplayName

            for period in UsagePeriod.allCases {
                let matches: Bool
                switch period {
                case .today: matches = row.dateKey == todayKey
                case .days7: matches = row.dateKey >= cutoff7Key
                case .days30: matches = row.dateKey >= cutoff30Key
                case .all: matches = true
                }
                guard matches else { continue }

                if var tot = periodTotals[period] {
                    tot.inputTokens += row.inputTokens
                    tot.cacheReadTokens += row.cacheReadTokens
                    tot.outputTokens += row.outputTokens
                    tot.requestCount += row.requestCount
                    tot.estimatedCostUSD += row.estimatedCostUSD
                    tot.cacheSavingsUSD += row.cacheSavingsUSD
                    tot.over200kRequestCount += rowOver200kReq
                    tot.over200kTokens += rowOver200kTok
                    tot.over200kPremiumUSD += rowOver200kPrem
                    periodTotals[period] = tot
                }

                // Hourly bucket
                var hourlyMap = periodHourlyMaps[period] ?? [:]
                let hour = max(0, min(23, row.hourOfDay))
                if var hb = hourlyMap[hour] {
                    hb.inputTokens += row.inputTokens
                    hb.cacheReadTokens += row.cacheReadTokens
                    hb.outputTokens += row.outputTokens
                    hb.requestCount += row.requestCount
                    hb.estimatedCostUSD += row.estimatedCostUSD
                    hb.cacheSavingsUSD += row.cacheSavingsUSD
                    hourlyMap[hour] = hb
                } else {
                    hourlyMap[hour] = HourlyUsageBucket(
                        hour: hour,
                        inputTokens: row.inputTokens,
                        cacheReadTokens: row.cacheReadTokens,
                        outputTokens: row.outputTokens,
                        requestCount: row.requestCount,
                        estimatedCostUSD: row.estimatedCostUSD,
                        cacheSavingsUSD: row.cacheSavingsUSD
                    )
                }
                periodHourlyMaps[period] = hourlyMap

                // Tool calls
                if !row.toolCalls.isEmpty {
                    var tMap = periodToolCounts[period] ?? [:]
                    for (tool, count) in row.toolCalls where count > 0 {
                        tMap[tool, default: 0] += count
                    }
                    periodToolCounts[period] = tMap
                }

                // Model breakdown
                var modelMap = periodModelMaps[period] ?? [:]
                modelMap[row.modelKey] = accumulateModel(
                    existing: modelMap[row.modelKey],
                    row: row,
                    over200kReq: rowOver200kReq,
                    over200kTok: rowOver200kTok,
                    over200kPrem: rowOver200kPrem
                )
                periodModelMaps[period] = modelMap

                // Project breakdown
                var projMap = periodProjectMaps[period] ?? [:]
                if var existingProj = projMap[row.projectKey] {
                    existingProj.sessionIds.insert(sessionMapKey)
                    let s = existingProj.summary
                    existingProj.summary = ProjectUsageSummary(
                        projectKey: row.projectKey,
                        displayName: row.projectDisplayName,
                        inputTokens: s.inputTokens + row.inputTokens,
                        cacheReadTokens: s.cacheReadTokens + row.cacheReadTokens,
                        outputTokens: s.outputTokens + row.outputTokens,
                        requestCount: s.requestCount + row.requestCount,
                        sessionCount: existingProj.sessionIds.count,
                        estimatedCostUSD: s.estimatedCostUSD + row.estimatedCostUSD,
                        cacheSavingsUSD: s.cacheSavingsUSD + row.cacheSavingsUSD,
                        over200kRequestCount: s.over200kRequestCount + rowOver200kReq,
                        over200kTokens: s.over200kTokens + rowOver200kTok,
                        over200kPremiumUSD: s.over200kPremiumUSD + rowOver200kPrem
                    )
                    projMap[row.projectKey] = existingProj
                } else {
                    projMap[row.projectKey] = (
                        ProjectUsageSummary(
                            projectKey: row.projectKey,
                            displayName: row.projectDisplayName,
                            inputTokens: row.inputTokens,
                            cacheReadTokens: row.cacheReadTokens,
                            outputTokens: row.outputTokens,
                            requestCount: row.requestCount,
                            sessionCount: 1,
                            estimatedCostUSD: row.estimatedCostUSD,
                            cacheSavingsUSD: row.cacheSavingsUSD,
                            over200kRequestCount: rowOver200kReq,
                            over200kTokens: rowOver200kTok,
                            over200kPremiumUSD: rowOver200kPrem
                        ),
                        Set([sessionMapKey])
                    )
                }
                periodProjectMaps[period] = projMap

                // Session breakdown
                var sessMap = periodSessionMaps[period] ?? [:]
                sessMap[sessionMapKey] = accumulateSession(
                    existing: sessMap[sessionMapKey],
                    row: row,
                    projectName: projectNameForSession,
                    over200kReq: rowOver200kReq,
                    over200kTok: rowOver200kTok,
                    over200kPrem: rowOver200kPrem
                )
                periodSessionMaps[period] = sessMap

                // Project drilldown
                var drillMap = periodDrilldownAccum[period] ?? [:]
                var drill = drillMap[row.projectKey] ?? DrilldownAccumulator(
                    projectKey: row.projectKey,
                    displayName: row.projectDisplayName
                )
                drill.models[row.modelKey] = accumulateModel(
                    existing: drill.models[row.modelKey],
                    row: row,
                    over200kReq: rowOver200kReq,
                    over200kTok: rowOver200kTok,
                    over200kPrem: rowOver200kPrem
                )
                drill.sessions[sessionMapKey] = accumulateSession(
                    existing: drill.sessions[sessionMapKey],
                    row: row,
                    projectName: projectNameForSession,
                    over200kReq: rowOver200kReq,
                    over200kTok: rowOver200kTok,
                    over200kPrem: rowOver200kPrem
                )
                drill.inputTokens += row.inputTokens
                drill.cacheReadTokens += row.cacheReadTokens
                drill.outputTokens += row.outputTokens
                drill.estimatedCostUSD += row.estimatedCostUSD
                drill.cacheSavingsUSD += row.cacheSavingsUSD
                drill.over200kRequestCount += rowOver200kReq
                drill.requestCount += row.requestCount
                drillMap[row.projectKey] = drill
                periodDrilldownAccum[period] = drillMap
            }
        }

        let sortedDays = dailyMap.values.sorted { $0.dateKey < $1.dateKey }
        var sortedModelsByPeriod: [UsagePeriod: [ModelUsageSummary]] = [:]
        var sortedProjectsByPeriod: [UsagePeriod: [ProjectUsageSummary]] = [:]
        var sortedSessionsByPeriod: [UsagePeriod: [SessionUsageSummary]] = [:]
        var hourlyBucketsByPeriod: [UsagePeriod: [HourlyUsageBucket]] = [:]
        var toolSummariesByPeriod: [UsagePeriod: [ToolUsageSummary]] = [:]
        var projectDrilldownsByPeriod: [UsagePeriod: [String: ProjectDrilldownDetail]] = [:]

        for period in UsagePeriod.allCases {
            let modelVals = periodModelMaps[period].map { Array($0.values) } ?? []
            sortedModelsByPeriod[period] = modelVals.sorted { $0.totalTokens > $1.totalTokens }

            let projVals = periodProjectMaps[period].map { $0.values.map(\.summary) } ?? []
            sortedProjectsByPeriod[period] = mergeTopByCostAndTokens(
                projVals,
                costOf: \.estimatedCostUSD,
                tokensOf: \.totalTokens,
                idOf: \.projectKey,
                eachCap: 30,
                maxTotal: 50
            )

            let sessVals = periodSessionMaps[period].map { Array($0.values) } ?? []
            sortedSessionsByPeriod[period] = mergeTopByCostAndTokens(
                sessVals,
                costOf: \.estimatedCostUSD,
                tokensOf: \.totalTokens,
                idOf: \.id,
                eachCap: 30,
                maxTotal: 50
            )

            let totalReqInPeriod = periodTotals[period]?.requestCount ?? 0
            if totalReqInPeriod > 0 {
                let hMap = periodHourlyMaps[period] ?? [:]
                hourlyBucketsByPeriod[period] = (0..<24).map { hour in
                    hMap[hour] ?? HourlyUsageBucket(hour: hour)
                }
            } else {
                hourlyBucketsByPeriod[period] = []
            }

            let tCounts = periodToolCounts[period] ?? [:]
            let totalToolCalls = tCounts.values.reduce(0, +)
            if totalToolCalls > 0 {
                toolSummariesByPeriod[period] = tCounts
                    .map { (toolName, count) in
                        ToolUsageSummary(
                            toolName: toolName,
                            category: ToolUsageSummary.categorize(toolName),
                            callCount: count,
                            share: Double(count) / Double(totalToolCalls)
                        )
                    }
                    .sorted {
                        if $0.callCount != $1.callCount { return $0.callCount > $1.callCount }
                        return $0.toolName < $1.toolName
                    }
            } else {
                toolSummariesByPeriod[period] = []
            }

            let drillAccumMap = periodDrilldownAccum[period] ?? [:]
            var drillBuilt: [String: ProjectDrilldownDetail] = [:]
            for (projKey, acc) in drillAccumMap {
                let promptTok = acc.inputTokens + acc.cacheReadTokens
                let hitRate = promptTok > 0 ? Double(acc.cacheReadTokens) / Double(promptTok) : 0
                let models = Array(acc.models.values).sorted { $0.totalTokens > $1.totalTokens }
                let sessions = mergeTopByCostAndTokens(
                    Array(acc.sessions.values),
                    costOf: \.estimatedCostUSD,
                    tokensOf: \.totalTokens,
                    idOf: \.id,
                    eachCap: 30,
                    maxTotal: 50
                )
                drillBuilt[projKey] = ProjectDrilldownDetail(
                    projectKey: projKey,
                    displayName: acc.displayName,
                    models: models,
                    sessions: sessions,
                    totalTokens: acc.inputTokens + acc.cacheReadTokens + acc.outputTokens,
                    estimatedCostUSD: acc.estimatedCostUSD,
                    cacheSavingsUSD: acc.cacheSavingsUSD,
                    cacheHitRate: hitRate,
                    over200kRequestCount: acc.over200kRequestCount,
                    requestCount: acc.requestCount
                )
            }
            projectDrilldownsByPeriod[period] = drillBuilt
        }

        return UsageHistorySnapshot(
            dailyBuckets: sortedDays,
            modelSummariesByPeriod: sortedModelsByPeriod,
            projectSummariesByPeriod: sortedProjectsByPeriod,
            sessionSummariesByPeriod: sortedSessionsByPeriod,
            totalsByPeriod: periodTotals,
            scannedFilesCount: scannedFilesCount,
            desktopArchiveCount: desktopArchiveCount,
            cliArchiveCount: cliArchiveCount,
            geminiCLIArchiveCount: geminiCLIArchiveCount,
            scannedAt: scannedAt,
            cachedRows: rows,
            hourlyBucketsByPeriod: hourlyBucketsByPeriod,
            toolSummariesByPeriod: toolSummariesByPeriod,
            projectDrilldownsByPeriod: projectDrilldownsByPeriod
        )
    }

    private struct DrilldownAccumulator {
        let projectKey: String
        let displayName: String
        var models: [String: ModelUsageSummary] = [:]
        var sessions: [String: SessionUsageSummary] = [:]
        var inputTokens: Int = 0
        var cacheReadTokens: Int = 0
        var outputTokens: Int = 0
        var estimatedCostUSD: Double = 0
        var cacheSavingsUSD: Double = 0
        var over200kRequestCount: Int = 0
        var requestCount: Int = 0
    }

    private static func accumulateModel(
        existing: ModelUsageSummary?,
        row: UsageSnapshotRow,
        over200kReq: Int,
        over200kTok: Int,
        over200kPrem: Double
    ) -> ModelUsageSummary {
        if let existing {
            return ModelUsageSummary(
                modelKey: row.modelKey,
                displayName: row.modelDisplayName,
                inputTokens: existing.inputTokens + row.inputTokens,
                cacheReadTokens: existing.cacheReadTokens + row.cacheReadTokens,
                outputTokens: existing.outputTokens + row.outputTokens,
                requestCount: existing.requestCount + row.requestCount,
                estimatedCostUSD: existing.estimatedCostUSD + row.estimatedCostUSD,
                cacheSavingsUSD: existing.cacheSavingsUSD + row.cacheSavingsUSD,
                over200kRequestCount: existing.over200kRequestCount + over200kReq,
                over200kTokens: existing.over200kTokens + over200kTok,
                over200kPremiumUSD: existing.over200kPremiumUSD + over200kPrem
            )
        }
        return ModelUsageSummary(
            modelKey: row.modelKey,
            displayName: row.modelDisplayName,
            inputTokens: row.inputTokens,
            cacheReadTokens: row.cacheReadTokens,
            outputTokens: row.outputTokens,
            requestCount: row.requestCount,
            estimatedCostUSD: row.estimatedCostUSD,
            cacheSavingsUSD: row.cacheSavingsUSD,
            over200kRequestCount: over200kReq,
            over200kTokens: over200kTok,
            over200kPremiumUSD: over200kPrem
        )
    }

    private static func accumulateSession(
        existing: SessionUsageSummary?,
        row: UsageSnapshotRow,
        projectName: String?,
        over200kReq: Int,
        over200kTok: Int,
        over200kPrem: Double
    ) -> SessionUsageSummary {
        if let existing {
            return SessionUsageSummary(
                cascadeId: row.cascadeId.lowercased(),
                title: row.sessionTitle,
                projectName: projectName,
                clientSource: row.clientSource,
                inputTokens: existing.inputTokens + row.inputTokens,
                cacheReadTokens: existing.cacheReadTokens + row.cacheReadTokens,
                outputTokens: existing.outputTokens + row.outputTokens,
                requestCount: existing.requestCount + row.requestCount,
                estimatedCostUSD: existing.estimatedCostUSD + row.estimatedCostUSD,
                cacheSavingsUSD: existing.cacheSavingsUSD + row.cacheSavingsUSD,
                over200kRequestCount: existing.over200kRequestCount + over200kReq,
                over200kTokens: existing.over200kTokens + over200kTok,
                over200kPremiumUSD: existing.over200kPremiumUSD + over200kPrem,
                lastDateKey: max(existing.lastDateKey, row.dateKey)
            )
        }
        return SessionUsageSummary(
            cascadeId: row.cascadeId.lowercased(),
            title: row.sessionTitle,
            projectName: projectName,
            clientSource: row.clientSource,
            inputTokens: row.inputTokens,
            cacheReadTokens: row.cacheReadTokens,
            outputTokens: row.outputTokens,
            requestCount: row.requestCount,
            estimatedCostUSD: row.estimatedCostUSD,
            cacheSavingsUSD: row.cacheSavingsUSD,
            over200kRequestCount: over200kReq,
            over200kTokens: over200kTok,
            over200kPremiumUSD: over200kPrem,
            lastDateKey: row.dateKey
        )
    }

    static func mergeTopByCostAndTokens<T>(
        _ items: [T],
        costOf: (T) -> Double,
        tokensOf: (T) -> Int,
        idOf: (T) -> String,
        eachCap: Int,
        maxTotal: Int
    ) -> [T] {
        let byCost = items.sorted {
            let c0 = costOf($0)
            let c1 = costOf($1)
            if abs(c0 - c1) > 1e-9 { return c0 > c1 }
            return tokensOf($0) > tokensOf($1)
        }
        let byTokens = items.sorted { tokensOf($0) > tokensOf($1) }

        var seen = Set<String>()
        var merged: [T] = []
        for item in byCost.prefix(eachCap) {
            if seen.insert(idOf(item)).inserted {
                merged.append(item)
            }
        }
        for item in byTokens.prefix(eachCap) {
            if merged.count >= maxTotal { break }
            if seen.insert(idOf(item)).inserted {
                merged.append(item)
            }
        }
        return Array(merged.prefix(maxTotal))
    }
}

struct ModelCatalogEntry: Equatable {
    let modelSlug: String
    let placeholderId: String
    let displayName: String
    let maxTokens: Int
    let maxOutputTokens: Int?
    let tagTitle: String?
}

struct PricingRule: Codable, Equatable {
    let effectiveFrom: String?
    let effectiveTo: String?
    let maxPromptTokens: Int?
    let minPromptTokens: Int?
    let inputPerMillion: Double
    let outputPerMillion: Double
    let cacheReadPerMillion: Double
}

struct ExternalPricingPhase: Codable, Equatable {
    let from: String?
    let until: String?
    let input: Double?
    let cache: Double?
    let output: Double?
}

struct ExternalPricingTier: Codable, Equatable {
    let maxPromptTokens: Int?
    let minPromptTokens: Int?
    let input: Double?
    let cache: Double?
    let output: Double?
}

struct ExternalPricingEntry: Codable, Equatable {
    let input: Double
    let cache: Double
    let output: Double
    let short: String?
    let family: String?
    let phases: [ExternalPricingPhase]?
    let tiers: [ExternalPricingTier]?
}

struct ExternalPlaceholderEntry: Codable, Equatable {
    let modelId: String
    let label: String?
}

struct ExternalPricingCatalog: Codable, Equatable {
    let schemaVersion: Int?
    let catalogVersion: String?
    let updatedAt: String?
    let pricing: [String: ExternalPricingEntry]
    let placeholders: [String: ExternalPlaceholderEntry]?

    var isValid: Bool {
        guard !pricing.isEmpty else { return false }
        for entry in pricing.values {
            guard entry.input.isFinite, entry.input >= 0,
                  entry.cache.isFinite, entry.cache >= 0,
                  entry.output.isFinite, entry.output >= 0 else {
                return false
            }
            if let phases = entry.phases {
                for p in phases {
                    if let v = p.input, (!v.isFinite || v < 0) { return false }
                    if let v = p.cache, (!v.isFinite || v < 0) { return false }
                    if let v = p.output, (!v.isFinite || v < 0) { return false }
                }
            }
            if let tiers = entry.tiers {
                for t in tiers {
                    if let v = t.input, (!v.isFinite || v < 0) { return false }
                    if let v = t.cache, (!v.isFinite || v < 0) { return false }
                    if let v = t.output, (!v.isFinite || v < 0) { return false }
                }
            }
        }
        return true
    }
}

enum PricingCatalog {
    static let proSubscriptionMonthlyUSD: Double = 20.0

    struct ResolvedPricingSource {
        let customRules: [String: [PricingRule]]
        let syncedEntries: [String: ExternalPricingEntry]
        let bundledEntries: [String: ExternalPricingEntry]
        let syncedPlaceholders: [String: ExternalPlaceholderEntry]
        let bundledPlaceholders: [String: ExternalPlaceholderEntry]
        let modelCatalog: [String: ModelCatalogEntry]

        static let empty = ResolvedPricingSource(
            customRules: [:],
            syncedEntries: [:],
            bundledEntries: [:],
            syncedPlaceholders: [:],
            bundledPlaceholders: [:],
            modelCatalog: [:]
        )

        static func load(
            customPricingURL: URL? = AppSupport().customPricingURL,
            syncedCatalogURL: URL? = AppSupport().syncedPricingCatalogURL,
            bundledCatalogURL: URL? = PricingCatalog.defaultBundledCatalogURL(),
            modelCatalog: [String: ModelCatalogEntry] = [:]
        ) -> ResolvedPricingSource {
            let custom = PricingCatalog.loadCustomRules(from: customPricingURL)
            let synced = PricingCatalog.loadExternalCatalog(from: syncedCatalogURL)
            let bundled = PricingCatalog.loadExternalCatalog(from: bundledCatalogURL)
            return ResolvedPricingSource(
                customRules: custom,
                syncedEntries: Self.lowercaseMap(synced?.pricing ?? [:]),
                bundledEntries: Self.lowercaseMap(bundled?.pricing ?? [:]),
                syncedPlaceholders: Self.uppercaseMap(synced?.placeholders ?? [:]),
                bundledPlaceholders: Self.uppercaseMap(bundled?.placeholders ?? [:]),
                modelCatalog: modelCatalog
            )
        }

        private static func lowercaseMap<V>(_ src: [String: V]) -> [String: V] {
            var out: [String: V] = [:]
            out.reserveCapacity(src.count)
            for (k, v) in src {
                out[k.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] = v
            }
            return out
        }

        private static func uppercaseMap<V>(_ src: [String: V]) -> [String: V] {
            var out: [String: V] = [:]
            out.reserveCapacity(src.count)
            for (k, v) in src {
                out[k.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()] = v
            }
            return out
        }
    }

    static func defaultBundledCatalogURL(resourceBaseURL: URL? = Bundle.main.resourceURL) -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []
        if let base = resourceBaseURL {
            candidates.append(base.appendingPathComponent("pricing-catalog.json"))
        }
        let execURL = URL(fileURLWithPath: CommandLine.arguments.first ?? "").resolvingSymlinksInPath()
        let execDir = execURL.deletingLastPathComponent()
        candidates.append(execDir.appendingPathComponent("pricing-catalog.json"))
        candidates.append(execDir.deletingLastPathComponent().appendingPathComponent("assets/pricing-catalog.json"))
        candidates.append(URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("pricing-catalog.json"))
        return candidates.first { fm.fileExists(atPath: $0.path) }
    }

    static func loadExternalCatalog(from url: URL?) -> ExternalPricingCatalog? {
        guard let url, let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(ExternalPricingCatalog.self, from: data),
              decoded.isValid else {
            return nil
        }
        return decoded
    }

    static let builtInRules: [String: [PricingRule]] = [
        "gemini-4-neon": [
            PricingRule(effectiveFrom: nil, effectiveTo: nil, maxPromptTokens: nil, minPromptTokens: nil,
                        inputPerMillion: 3.00, outputPerMillion: 15.00, cacheReadPerMillion: 0.15)
        ],
        "gemini-4-carbon": [
            PricingRule(effectiveFrom: nil, effectiveTo: "2026-11-30", maxPromptTokens: nil, minPromptTokens: nil,
                        inputPerMillion: 2.00, outputPerMillion: 10.00, cacheReadPerMillion: 0.10),
            PricingRule(effectiveFrom: "2026-12-01", effectiveTo: nil, maxPromptTokens: nil, minPromptTokens: nil,
                        inputPerMillion: 4.00, outputPerMillion: 20.00, cacheReadPerMillion: 0.20)
        ],
        "gemini-4-argon": [
            PricingRule(effectiveFrom: nil, effectiveTo: "2026-11-30", maxPromptTokens: nil, minPromptTokens: nil,
                        inputPerMillion: 2.00, outputPerMillion: 10.00, cacheReadPerMillion: 0.10),
            PricingRule(effectiveFrom: "2026-12-01", effectiveTo: nil, maxPromptTokens: nil, minPromptTokens: nil,
                        inputPerMillion: 4.00, outputPerMillion: 20.00, cacheReadPerMillion: 0.20)
        ],
        "gemini-4-hydrogen": [
            PricingRule(effectiveFrom: nil, effectiveTo: nil, maxPromptTokens: nil, minPromptTokens: nil,
                        inputPerMillion: 1.50, outputPerMillion: 7.50, cacheReadPerMillion: 0.075)
        ],
        "gemini-4-helix": [
            PricingRule(effectiveFrom: nil, effectiveTo: nil, maxPromptTokens: nil, minPromptTokens: nil,
                        inputPerMillion: 0.30, outputPerMillion: 2.50, cacheReadPerMillion: 0.015)
        ],
        "gemini-3.8-flash": [
            PricingRule(effectiveFrom: nil, effectiveTo: "2026-12-31", maxPromptTokens: nil, minPromptTokens: nil,
                        inputPerMillion: 0.75, outputPerMillion: 3.75, cacheReadPerMillion: 0.075),
            PricingRule(effectiveFrom: "2027-01-01", effectiveTo: nil, maxPromptTokens: nil, minPromptTokens: nil,
                        inputPerMillion: 1.50, outputPerMillion: 7.50, cacheReadPerMillion: 0.15)
        ],
        "gemini-3.8-flash-low": [
            PricingRule(effectiveFrom: nil, effectiveTo: nil, maxPromptTokens: nil, minPromptTokens: nil,
                        inputPerMillion: 0.30, outputPerMillion: 2.50, cacheReadPerMillion: 0.03)
        ],
        "gemini-3.5-flash-lite": [
            PricingRule(effectiveFrom: nil, effectiveTo: nil, maxPromptTokens: nil, minPromptTokens: nil,
                        inputPerMillion: 0.30, outputPerMillion: 2.50, cacheReadPerMillion: 0.03)
        ],
        "gemini-3.1-pro": [
            PricingRule(effectiveFrom: nil, effectiveTo: nil, maxPromptTokens: 200_000, minPromptTokens: nil,
                        inputPerMillion: 2.00, outputPerMillion: 12.00, cacheReadPerMillion: 0.20),
            PricingRule(effectiveFrom: nil, effectiveTo: nil, maxPromptTokens: nil, minPromptTokens: 200_001,
                        inputPerMillion: 4.00, outputPerMillion: 18.00, cacheReadPerMillion: 0.40)
        ],
        "gemini-2.5-pro": [
            PricingRule(effectiveFrom: nil, effectiveTo: nil, maxPromptTokens: 200_000, minPromptTokens: nil,
                        inputPerMillion: 1.25, outputPerMillion: 10.00, cacheReadPerMillion: 0.125),
            PricingRule(effectiveFrom: nil, effectiveTo: nil, maxPromptTokens: nil, minPromptTokens: 200_001,
                        inputPerMillion: 2.50, outputPerMillion: 15.00, cacheReadPerMillion: 0.25)
        ],
        "claude-opus-5.5": [
            PricingRule(effectiveFrom: nil, effectiveTo: nil, maxPromptTokens: nil, minPromptTokens: nil,
                        inputPerMillion: 4.00, outputPerMillion: 20.00, cacheReadPerMillion: 0.20)
        ],
        "claude-opus": [
            PricingRule(effectiveFrom: nil, effectiveTo: nil, maxPromptTokens: nil, minPromptTokens: nil,
                        inputPerMillion: 5.00, outputPerMillion: 25.00, cacheReadPerMillion: 0.50)
        ],
        "claude-sonnet-5.5": [
            PricingRule(effectiveFrom: nil, effectiveTo: nil, maxPromptTokens: nil, minPromptTokens: nil,
                        inputPerMillion: 2.00, outputPerMillion: 10.00, cacheReadPerMillion: 0.10)
        ],
        "claude-sonnet": [
            PricingRule(effectiveFrom: nil, effectiveTo: nil, maxPromptTokens: nil, minPromptTokens: nil,
                        inputPerMillion: 3.00, outputPerMillion: 15.00, cacheReadPerMillion: 0.30)
        ],
        "claude-haiku-5.5": [
            PricingRule(effectiveFrom: nil, effectiveTo: nil, maxPromptTokens: nil, minPromptTokens: nil,
                        inputPerMillion: 0.10, outputPerMillion: 0.50, cacheReadPerMillion: 0.01)
        ],
        "claude-haiku": [
            PricingRule(effectiveFrom: nil, effectiveTo: nil, maxPromptTokens: nil, minPromptTokens: nil,
                        inputPerMillion: 1.00, outputPerMillion: 5.00, cacheReadPerMillion: 0.10)
        ],
        "gpt-oss-120b": [
            PricingRule(effectiveFrom: nil, effectiveTo: nil, maxPromptTokens: nil, minPromptTokens: nil,
                        inputPerMillion: 0.80, outputPerMillion: 2.40, cacheReadPerMillion: 0.10)
        ]
    ]

    static func loadCustomRules(from url: URL?) -> [String: [PricingRule]] {
        guard let url, let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([String: [PricingRule]].self, from: data) else {
            return [:]
        }
        var normalized: [String: [PricingRule]] = [:]
        for (rawKey, rules) in decoded {
            let trimmedLower = rawKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !trimmedLower.isEmpty {
                normalized[trimmedLower] = rules
            }
            let canonical = normalizeModelKey(rawKey)
            if normalized[canonical] == nil {
                normalized[canonical] = rules
            }
        }
        return normalized
    }

    static func resolvePlaceholder(_ rawModel: String, source: ResolvedPricingSource = .empty) -> (modelSlug: String, label: String?)? {
        let trimmed = rawModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let upper = trimmed.uppercased()
        if let entry = source.modelCatalog[upper] ?? source.modelCatalog[trimmed] {
            return (entry.modelSlug, entry.displayName)
        }
        if let ph = source.syncedPlaceholders[upper] {
            return (ph.modelId, ph.label)
        }
        if let ph = source.bundledPlaceholders[upper] {
            return (ph.modelId, ph.label)
        }
        return nil
    }

    static func normalizeModelKey(_ rawModel: String, source: ResolvedPricingSource = .empty) -> String {
        let trimmed = rawModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedSlug = resolvePlaceholder(trimmed, source: source)?.modelSlug ?? trimmed
        let low = resolvedSlug.lowercased()
        if low.isEmpty { return "gemini-3.8-flash" }
        if low.contains("neon") { return "gemini-4-neon" }
        if low.contains("carbon") || low == "gemini-pro-orchestrator" { return "gemini-4-carbon" }
        if low.contains("argon") { return "gemini-4-argon" }
        if low.contains("hydrogen") || low == "gemini-flash-worker-agy" { return "gemini-4-hydrogen" }
        if low.contains("helix") { return "gemini-4-helix" }
        if (low.contains("3.8") || low.contains("3.7") || low.contains("3.6")) && low.contains("flash") && low.contains("low") {
            return "gemini-3.8-flash-low"
        }
        if low.contains("3.8") && low.contains("flash") { return "gemini-3.8-flash" }
        if low.contains("3.5") && low.contains("flash") { return "gemini-3.5-flash-lite" }
        if low.contains("3.1") && low.contains("pro") { return "gemini-3.1-pro" }
        if low.contains("2.5") && low.contains("pro") { return "gemini-2.5-pro" }
        if low.contains("opus") {
            return (low.contains("5-5") || low.contains("5.5")) ? "claude-opus-5.5" : "claude-opus"
        }
        if low.contains("sonnet") {
            return (low.contains("5-5") || low.contains("5.5") || low.contains("sonnet-5")) ? "claude-sonnet-5.5" : "claude-sonnet"
        }
        if low.contains("haiku") {
            return (low.contains("5-5") || low.contains("5.5")) ? "claude-haiku-5.5" : "claude-haiku"
        }
        if low.contains("gpt-oss") { return "gpt-oss-120b" }
        if low.contains("flash") { return "gemini-3.8-flash" }
        if low.contains("claude") { return "claude-sonnet" }
        return low
    }

    static func displayName(for modelKey: String, source: ResolvedPricingSource = .empty) -> String {
        if let ph = resolvePlaceholder(modelKey, source: source), let lbl = ph.label, !lbl.isEmpty {
            return lbl
        }
        switch modelKey {
        case "gemini-4-neon": return "Gemini 4 Neon"
        case "gemini-4-carbon": return "Gemini 4 Carbon"
        case "gemini-4-argon": return "Gemini 4 Argon"
        case "gemini-4-hydrogen": return "Gemini 4 Hydrogen"
        case "gemini-4-helix": return "Gemini 4 Helix"
        case "gemini-3.8-flash": return "Gemini 3.8 Flash"
        case "gemini-3.8-flash-low": return "Gemini 3.8 Flash (Low)"
        case "gemini-3.5-flash-lite": return "Gemini 3.5 Flash Lite"
        case "gemini-3.1-pro": return "Gemini 3.1 Pro"
        case "gemini-2.5-pro": return "Gemini 2.5 Pro"
        case "claude-opus-5.5": return "Claude Opus 5.5"
        case "claude-opus": return "Claude Opus"
        case "claude-sonnet-5.5": return "Claude Sonnet 5.5"
        case "claude-sonnet": return "Claude Sonnet"
        case "claude-haiku-5.5": return "Claude Haiku 5.5"
        case "claude-haiku": return "Claude Haiku"
        case "gpt-oss-120b": return "GPT-OSS 120B"
        default: return modelKey
        }
    }

    static func contextLimit(for rawModel: String, modelCatalog: [String: ModelCatalogEntry] = [:]) -> Int {
        let trimmed = rawModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let upper = trimmed.uppercased()
        let lower = trimmed.lowercased()
        if let entry = modelCatalog[upper] ?? modelCatalog[lower] ?? modelCatalog[trimmed],
           entry.maxTokens > 0 {
            return entry.maxTokens
        }
        if lower.contains("claude") {
            if lower.contains("5-5") || lower.contains("5.5") {
                return 1_000_000
            }
            return 200_000
        }
        return 1_000_000
    }

    private static let fallbackRule = PricingRule(
        effectiveFrom: nil,
        effectiveTo: nil,
        maxPromptTokens: nil,
        minPromptTokens: nil,
        inputPerMillion: 0.75,
        outputPerMillion: 3.75,
        cacheReadPerMillion: 0.075
    )

    private static func adjustExclusiveUntilDateKey(_ rawUntil: String) -> String {
        let prefix = String(rawUntil.prefix(10))
        guard rawUntil.contains("T00:00:00") else {
            return prefix
        }
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "yyyy-MM-dd"
        if let d = df.date(from: prefix),
           let prev = df.calendar.date(byAdding: .day, value: -1, to: d) {
            return df.string(from: prev)
        }
        return prefix
    }

    private static func convertExternalEntry(_ entry: ExternalPricingEntry) -> [PricingRule] {
        var rules: [PricingRule] = []
        let phases = entry.phases ?? []
        let tiers = entry.tiers ?? []

        if !phases.isEmpty && !tiers.isEmpty {
            for p in phases {
                let fromKey = p.from.map { String($0.prefix(10)) }
                let toKey = p.until.map { adjustExclusiveUntilDateKey($0) }
                for t in tiers {
                    rules.append(PricingRule(
                        effectiveFrom: fromKey,
                        effectiveTo: toKey,
                        maxPromptTokens: t.maxPromptTokens,
                        minPromptTokens: t.minPromptTokens,
                        inputPerMillion: t.input ?? p.input ?? entry.input,
                        outputPerMillion: t.output ?? p.output ?? entry.output,
                        cacheReadPerMillion: t.cache ?? p.cache ?? entry.cache
                    ))
                }
            }
        } else if !tiers.isEmpty {
            for t in tiers {
                rules.append(PricingRule(
                    effectiveFrom: nil,
                    effectiveTo: nil,
                    maxPromptTokens: t.maxPromptTokens,
                    minPromptTokens: t.minPromptTokens,
                    inputPerMillion: t.input ?? entry.input,
                    outputPerMillion: t.output ?? entry.output,
                    cacheReadPerMillion: t.cache ?? entry.cache
                ))
            }
        } else if !phases.isEmpty {
            for p in phases {
                let fromKey = p.from.map { String($0.prefix(10)) }
                let toKey = p.until.map { adjustExclusiveUntilDateKey($0) }
                rules.append(PricingRule(
                    effectiveFrom: fromKey,
                    effectiveTo: toKey,
                    maxPromptTokens: nil,
                    minPromptTokens: nil,
                    inputPerMillion: p.input ?? entry.input,
                    outputPerMillion: p.output ?? entry.output,
                    cacheReadPerMillion: p.cache ?? entry.cache
                ))
            }
        }
        if rules.isEmpty {
            rules.append(PricingRule(
                effectiveFrom: nil,
                effectiveTo: nil,
                maxPromptTokens: nil,
                minPromptTokens: nil,
                inputPerMillion: entry.input,
                outputPerMillion: entry.output,
                cacheReadPerMillion: entry.cache
            ))
        }
        return rules
    }

    private static func resolveCandidateRules(
        rawModel: String,
        source: ResolvedPricingSource,
        promptTotal: Int
    ) -> [PricingRule] {
        let resolvedSlug = resolvePlaceholder(rawModel, source: source)?.modelSlug ?? rawModel
        let trimmedLower = resolvedSlug.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let rawLower = rawModel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normKey = normalizeModelKey(rawModel, source: source)

        // 1. User custom_pricing.json always wins
        if let customExact = source.customRules[trimmedLower] ?? source.customRules[rawLower], !customExact.isEmpty {
            return customExact
        }
        if let custom = source.customRules[normKey], !custom.isEmpty {
            return custom
        }

        // 2. Preserve Pilot's >200K tier rules when an external entry lacks tiers
        let syncedMatch = source.syncedEntries[trimmedLower] ?? source.syncedEntries[rawLower] ?? source.syncedEntries[normKey]
        let bundledMatch = source.bundledEntries[trimmedLower] ?? source.bundledEntries[rawLower] ?? source.bundledEntries[normKey]

        if let synced = syncedMatch {
            let hasSyncedTiers = (synced.tiers?.isEmpty == false)
            if !hasSyncedTiers && promptTotal > 200_000 {
                if let bundled = bundledMatch, let bundledTiers = bundled.tiers, !bundledTiers.isEmpty {
                    return convertExternalEntry(bundled)
                }
                if let builtIn = builtInRules[normKey], builtIn.contains(where: { $0.minPromptTokens != nil }) {
                    return builtIn
                }
            }
            return convertExternalEntry(synced)
        }

        // 3. Bundled pricing-catalog.json (preserve >200K tiers if bundled entry lacks tiers)
        if let bundled = bundledMatch {
            let hasBundledTiers = (bundled.tiers?.isEmpty == false)
            if !hasBundledTiers && promptTotal > 200_000,
               let builtIn = builtInRules[normKey], builtIn.contains(where: { $0.minPromptTokens != nil }) {
                return builtIn
            }
            return convertExternalEntry(bundled)
        }

        // 4. Built-in Swift fallback rules
        if let builtIn = builtInRules[normKey], !builtIn.isEmpty {
            return builtIn
        }
        if let defaultBuiltIn = builtInRules["gemini-3.8-flash"], !defaultBuiltIn.isEmpty {
            return defaultBuiltIn
        }
        return [fallbackRule]
    }

    static func estimateCostUSD(
        model rawModel: String,
        inputTokens: Int,
        cacheReadTokens: Int,
        outputTokens: Int,
        dateKey: String,
        customRules: [String: [PricingRule]] = [:],
        promptTokensForTier: Int? = nil
    ) -> Double {
        let source = ResolvedPricingSource(
            customRules: customRules,
            syncedEntries: [:],
            bundledEntries: [:],
            syncedPlaceholders: [:],
            bundledPlaceholders: [:],
            modelCatalog: [:]
        )
        return estimateCostAndSavingsUSD(
            model: rawModel,
            inputTokens: inputTokens,
            cacheReadTokens: cacheReadTokens,
            outputTokens: outputTokens,
            dateKey: dateKey,
            source: source,
            promptTokensForTier: promptTokensForTier
        ).costUSD
    }

    struct CostEstimateBreakdown: Equatable {
        let costUSD: Double
        let cacheSavingsUSD: Double
        let over200kPremiumUSD: Double
    }

    private static func matchRule(
        in candidateRules: [PricingRule],
        dateKey: String,
        promptTotal: Int
    ) -> PricingRule {
        candidateRules.first { rule in
            if let from = rule.effectiveFrom, dateKey < from { return false }
            if let to = rule.effectiveTo, !to.isEmpty {
                // "until" from phases is exclusive upper bound if ISO, or inclusive YYYY-MM-DD in built-in rules
                if dateKey > to { return false }
            }
            if let maxP = rule.maxPromptTokens, promptTotal > maxP { return false }
            if let minP = rule.minPromptTokens, promptTotal < minP { return false }
            return true
        } ?? candidateRules.first ?? fallbackRule
    }

    private static func computeCost(
        rule: PricingRule,
        inputTokens: Int,
        cacheReadTokens: Int,
        outputTokens: Int
    ) -> (costUSD: Double, cacheSavingsUSD: Double) {
        let inp = Double(max(0, inputTokens))
        let cache = Double(max(0, cacheReadTokens))
        let out = Double(max(0, outputTokens))

        let inpCost = (inp / 1_000_000.0) * rule.inputPerMillion
        let cacheCost = (cache / 1_000_000.0) * rule.cacheReadPerMillion
        let outCost = (out / 1_000_000.0) * rule.outputPerMillion
        let savings = max(0, (cache / 1_000_000.0) * (rule.inputPerMillion - rule.cacheReadPerMillion))
        return (inpCost + cacheCost + outCost, savings)
    }

    static func estimateCostBreakdownUSD(
        model rawModel: String,
        inputTokens: Int,
        cacheReadTokens: Int,
        outputTokens: Int,
        dateKey: String,
        source: ResolvedPricingSource,
        promptTokensForTier: Int? = nil
    ) -> CostEstimateBreakdown {
        let promptTotal = promptTokensForTier ?? (inputTokens + cacheReadTokens)
        let candidateRules = resolveCandidateRules(rawModel: rawModel, source: source, promptTotal: promptTotal)
        let matched = matchRule(in: candidateRules, dateKey: dateKey, promptTotal: promptTotal)
        let actual = computeCost(
            rule: matched,
            inputTokens: inputTokens,
            cacheReadTokens: cacheReadTokens,
            outputTokens: outputTokens
        )

        var over200kPremiumUSD = 0.0
        if promptTotal > 200_000 {
            let baseRules = resolveCandidateRules(rawModel: rawModel, source: source, promptTotal: 200_000)
            let baseMatched = matchRule(in: baseRules, dateKey: dateKey, promptTotal: 200_000)
            let baseCost = computeCost(
                rule: baseMatched,
                inputTokens: inputTokens,
                cacheReadTokens: cacheReadTokens,
                outputTokens: outputTokens
            ).costUSD
            over200kPremiumUSD = max(0, actual.costUSD - baseCost)
        }

        return CostEstimateBreakdown(
            costUSD: actual.costUSD,
            cacheSavingsUSD: actual.cacheSavingsUSD,
            over200kPremiumUSD: over200kPremiumUSD
        )
    }

    static func estimateCostAndSavingsUSD(
        model rawModel: String,
        inputTokens: Int,
        cacheReadTokens: Int,
        outputTokens: Int,
        dateKey: String,
        source: ResolvedPricingSource,
        promptTokensForTier: Int? = nil
    ) -> (costUSD: Double, cacheSavingsUSD: Double) {
        let breakdown = estimateCostBreakdownUSD(
            model: rawModel,
            inputTokens: inputTokens,
            cacheReadTokens: cacheReadTokens,
            outputTokens: outputTokens,
            dateKey: dateKey,
            source: source,
            promptTokensForTier: promptTokensForTier
        )
        return (breakdown.costUSD, breakdown.cacheSavingsUSD)
    }
}

enum TokenFormatting {
    static func compactTokens(_ count: Int) -> String {
        if count >= 1_000_000_000 {
            return String(format: "%.2fB", Double(count) / 1_000_000_000.0)
        }
        if count >= 1_000_000 {
            return String(format: "%.2fM", Double(count) / 1_000_000.0)
        }
        if count >= 1_000 {
            return String(format: "%.1fK", Double(count) / 1_000.0)
        }
        return "\(count)"
    }

    static func compactTokensShort(_ count: Int) -> String {
        if count >= 1_000_000_000 {
            return String(format: "%.1fB", Double(count) / 1_000_000_000.0)
        }
        if count >= 1_000_000 {
            return String(format: "%.1fM", Double(count) / 1_000_000.0)
        }
        if count >= 1_000 {
            return "\(Int((Double(count) / 1_000.0).rounded()))K"
        }
        return "\(count)"
    }

    static func usd(_ value: Double) -> String {
        if value < 0.01 && value > 0 {
            return String(format: "$%.4f", value)
        }
        return String(format: "$%.2f", value)
    }
}
