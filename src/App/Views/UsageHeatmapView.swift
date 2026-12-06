import Charts
import SwiftUI

enum UsageBreakdownDimension: String, CaseIterable, Identifiable {
    case model
    case project
    case session
    case tool

    var id: String { rawValue }

    func localizedTitle(_ lang: AppLanguage) -> String {
        switch self {
        case .model:
            return L10n.t(zhHans: "按模型", zhHant: "按模型", en: "By Model", ru: "Модели", lang)
        case .project:
            return L10n.t(zhHans: "按项目", zhHant: "按專案", en: "By Project", ru: "Проекты", lang)
        case .session:
            return L10n.t(zhHans: "按会话", zhHant: "按工作階段", en: "By Session", ru: "Сессии", lang)
        case .tool:
            return L10n.t(zhHans: "按工具", zhHant: "按工具", en: "By Tool", ru: "Инстр.", lang)
        }
    }
}

private enum DailyChartMode: String, CaseIterable, Identifiable {
    case daily
    case hourly

    var id: String { rawValue }

    func localizedTitle(_ lang: AppLanguage) -> String {
        switch self {
        case .daily:
            return L10n.t(zhHans: "每日趋势", zhHant: "每日趨勢", en: "Daily", ru: "По дням", lang)
        case .hourly:
            return L10n.t(zhHans: "24h 节律", zhHant: "24h 節律", en: "24h Rhythm", ru: "24ч ритм", lang)
        }
    }
}

enum UsageBreakdownSort: String, CaseIterable, Identifiable {
    case cost
    case tokens

    var id: String { rawValue }

    func compactLabel(_ lang: AppLanguage) -> String {
        switch self {
        case .cost:
            return L10n.t(zhHans: "费用", zhHant: "費用", en: "Cost", ru: "Цена", lang)
        case .tokens:
            return L10n.t(zhHans: "Token", zhHant: "Token", en: "Tokens", ru: "Токены", lang)
        }
    }

    func tooltip(_ lang: AppLanguage) -> String {
        switch self {
        case .cost:
            return L10n.t(
                zhHans: "按估算费用排行",
                zhHant: "按估算費用排行",
                en: "Rank by estimated cost",
                ru: "Сортировать по стоимости",
                lang
            )
        case .tokens:
            return L10n.t(
                zhHans: "按 Token 总量排行",
                zhHant: "按 Token 總量排行",
                en: "Rank by total tokens",
                ru: "Сортировать по токенам",
                lang
            )
        }
    }
}

private struct BreakdownChartEntry: Identifiable {
    let id: String
    let displayName: String
    let totalTokens: Int
    let estimatedCostUSD: Double
    let cacheSavingsUSD: Double
    let cacheHitPercent: Int
    let sessionCount: Int?
    let over200kRequestCount: Int
    let over200kPremiumUSD: Double
}

struct UsageHeatmapView: View {
    @Environment(\.appLanguage) private var lang
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.chartPalette) private var chartPalettePreset
    @Environment(\.privacyMaskEnabled) private var envPrivacyMaskEnabled
    @ObservedObject var appModel: AppModel
    @ObservedObject var monitorStore: MonitorStore

    @State private var selectedPeriod: UsagePeriod = .days30
    @State private var cycleScope: UsageCycleScope = .period(.days30)
    @State private var sourceFilter: UsageSourceFilter = .all
    @State private var dailyChartMode: DailyChartMode = .daily
    @State private var breakdownDimension: UsageBreakdownDimension = .model
    @State private var breakdownSort: UsageBreakdownSort = .cost
    @State private var hoveredBreakdownId: String?
    @State private var selectedDateKey: String?
    @State private var chartHoverDateKey: String?
    @State private var chartHoverHour: Int?
    @State private var selectedProjectDrilldownKey: String?
    @State private var showQuotaEstimatePopover = false

    private var isPrivacyMasked: Bool {
        appModel.config.privacyMaskEnabled || envPrivacyMaskEnabled
    }

    private var chartPalette: [Color] {
        PilotMorandiPalette.chartSeries(preset: chartPalettePreset, colorScheme: colorScheme)
    }

    private var sourceScopedHistory: UsageHistorySnapshot {
        monitorStore.usageHistory.filtered(by: sourceFilter)
    }

    private var activeHistory: UsageHistorySnapshot {
        switch cycleScope {
        case .period:
            return sourceScopedHistory
        case .quota5h(let start, let end), .quotaWeekly(let start, let end):
            return monitorStore.usageHistory.quotaWindowSummary(start: start, end: end, source: sourceFilter)
        }
    }

    private var activePeriodKey: UsagePeriod {
        switch cycleScope {
        case .period(let p):
            return p
        case .quota5h, .quotaWeekly:
            return .all
        }
    }

    private var isQuotaCycleActive: Bool {
        switch cycleScope {
        case .period:
            return false
        case .quota5h, .quotaWeekly:
            return true
        }
    }

    private var liveFiveHourWindow: (start: Date, end: Date)? {
        let buckets = monitorStore.quotaPools.flatMap(\.buckets).filter { $0.windowKind == .fiveHour && $0.resetTime != nil }
        guard let best = buckets.min(by: { $0.remainingFraction < $1.remainingFraction }),
              let end = best.resetTime else {
            return nil
        }
        return (end.addingTimeInterval(-5 * 3600), end)
    }

    private var liveWeeklyWindow: (start: Date, end: Date)? {
        let buckets = monitorStore.quotaPools.flatMap(\.buckets).filter { $0.windowKind == .weekly && $0.resetTime != nil }
        guard let best = buckets.min(by: { $0.remainingFraction < $1.remainingFraction }),
              let end = best.resetTime else {
            return nil
        }
        return (end.addingTimeInterval(-7 * 86400), end)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            headerControls
            kpiGrid

            HStack(alignment: .top, spacing: 10) {
                heatmapCard
                    .frame(width: 304)
                dailyChartCard
                    .frame(maxWidth: .infinity)
            }
            .frame(height: 168)

            breakdownCard
                .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var currentTotal: DailyUsageBucket {
        activeHistory.totalsByPeriod[activePeriodKey]
            ?? DailyUsageBucket(dateKey: "", inputTokens: 0, cacheReadTokens: 0, outputTokens: 0, requestCount: 0, estimatedCostUSD: 0, cacheSavingsUSD: 0)
    }

    private var currentModels: [ModelUsageSummary] {
        activeHistory.modelSummariesByPeriod[activePeriodKey] ?? []
    }

    private var currentProjects: [ProjectUsageSummary] {
        activeHistory.projectSummariesByPeriod[activePeriodKey] ?? []
    }

    private var currentSessions: [SessionUsageSummary] {
        activeHistory.sessionSummariesByPeriod[activePeriodKey] ?? []
    }

    private var currentTools: [ToolUsageSummary] {
        activeHistory.toolSummariesByPeriod[activePeriodKey] ?? []
    }

    private var currentHourlyBuckets: [HourlyUsageBucket] {
        activeHistory.hourlyBucketsByPeriod[activePeriodKey] ?? []
    }

    private var displayedModelEntries: [BreakdownChartEntry] {
        let items = currentModels.map {
            BreakdownChartEntry(
                id: $0.modelKey,
                displayName: $0.displayName,
                totalTokens: $0.totalTokens,
                estimatedCostUSD: $0.estimatedCostUSD,
                cacheSavingsUSD: $0.cacheSavingsUSD,
                cacheHitPercent: Int(($0.cacheHitRate * 100).rounded()),
                sessionCount: nil,
                over200kRequestCount: $0.over200kRequestCount,
                over200kPremiumUSD: $0.over200kPremiumUSD
            )
        }
        return collapseTop5(sortEntries(items))
    }

    private func maskedProjectName(_ rawName: String, projectKey: String) -> String {
        if projectKey == "__unassigned__" {
            return L10n.t(
                zhHans: "未绑定工作区",
                zhHant: "未綁定工作區",
                en: "Unassigned Workspace",
                ru: "Без проекта",
                lang
            )
        }
        return isPrivacyMasked ? PrivacyMasker.maskProject(rawName) : rawName
    }

    private func maskedSessionTitle(_ rawTitle: String) -> String {
        isPrivacyMasked ? PrivacyMasker.maskSessionTitle(rawTitle) : rawTitle
    }

    private var displayedProjectEntries: [BreakdownChartEntry] {
        let items = currentProjects.map { p in
            let name = maskedProjectName(p.displayName, projectKey: p.projectKey)
            return BreakdownChartEntry(
                id: p.projectKey,
                displayName: name,
                totalTokens: p.totalTokens,
                estimatedCostUSD: p.estimatedCostUSD,
                cacheSavingsUSD: p.cacheSavingsUSD,
                cacheHitPercent: Int((p.cacheHitRate * 100).rounded()),
                sessionCount: p.sessionCount,
                over200kRequestCount: p.over200kRequestCount,
                over200kPremiumUSD: p.over200kPremiumUSD
            )
        }
        return collapseTop5(sortEntries(items))
    }

    private var sortedCurrentSessions: [SessionUsageSummary] {
        switch breakdownSort {
        case .cost:
            return currentSessions.sorted {
                if abs($0.estimatedCostUSD - $1.estimatedCostUSD) > 1e-9 {
                    return $0.estimatedCostUSD > $1.estimatedCostUSD
                }
                return $0.totalTokens > $1.totalTokens
            }
        case .tokens:
            return currentSessions.sorted { $0.totalTokens > $1.totalTokens }
        }
    }

    private func sortEntries(_ items: [BreakdownChartEntry]) -> [BreakdownChartEntry] {
        switch breakdownSort {
        case .cost:
            return items.sorted {
                if abs($0.estimatedCostUSD - $1.estimatedCostUSD) > 1e-9 {
                    return $0.estimatedCostUSD > $1.estimatedCostUSD
                }
                return $0.totalTokens > $1.totalTokens
            }
        case .tokens:
            return items.sorted { $0.totalTokens > $1.totalTokens }
        }
    }

    private func collapseTop5(_ items: [BreakdownChartEntry]) -> [BreakdownChartEntry] {
        guard items.count > 6 else { return items }
        let top5 = Array(items.prefix(5))
        let rest = items.dropFirst(5)
        let others = BreakdownChartEntry(
            id: "__others__",
            displayName: L10n.t(
                zhHans: "其他 (\(rest.count))",
                zhHant: "其他 (\(rest.count))",
                en: "Others (\(rest.count))",
                ru: "Прочие (\(rest.count))",
                lang
            ),
            totalTokens: rest.reduce(0) { $0 + $1.totalTokens },
            estimatedCostUSD: rest.reduce(0) { $0 + $1.estimatedCostUSD },
            cacheSavingsUSD: rest.reduce(0) { $0 + $1.cacheSavingsUSD },
            cacheHitPercent: 0,
            sessionCount: nil,
            over200kRequestCount: rest.reduce(0) { $0 + $1.over200kRequestCount },
            over200kPremiumUSD: rest.reduce(0) { $0 + $1.over200kPremiumUSD }
        )
        return top5 + [others]
    }

    private func compactPeriodLabel(_ period: UsagePeriod) -> String {
        switch period {
        case .today:
            return L10n.t(zhHans: "今日", zhHant: "今日", en: "Today", ru: "Сег.", lang)
        case .days7:
            return L10n.t(zhHans: "7天", zhHant: "7天", en: "7D", ru: "7д", lang)
        case .days30:
            return L10n.t(zhHans: "30天", zhHant: "30天", en: "30D", ru: "30д", lang)
        case .all:
            return L10n.t(zhHans: "全部", zhHant: "全部", en: "All", ru: "Все", lang)
        }
    }

    private var activeCycleTitle: String {
        switch cycleScope {
        case .period(let p):
            return p.localizedTitle(lang)
        case .quota5h:
            return L10n.t(zhHans: "5h 周期", zhHant: "5h 週期", en: "5h Cycle", ru: "Цикл 5ч", lang)
        case .quotaWeekly:
            return L10n.t(zhHans: "每周周期", zhHant: "每週週期", en: "Weekly", ru: "Неделя", lang)
        }
    }

    private func archiveCount(for filter: UsageSourceFilter) -> Int {
        let hist = monitorStore.usageHistory
        switch filter {
        case .all:
            return max(hist.scannedFilesCount, hist.desktopArchiveCount + hist.cliArchiveCount + hist.geminiCLIArchiveCount)
        case .desktop:
            return hist.desktopArchiveCount
        case .cli:
            return hist.cliArchiveCount
        case .geminiCLI:
            return hist.geminiCLIArchiveCount
        }
    }

    private func sourceMenuTitle(_ filter: UsageSourceFilter) -> String {
        switch filter {
        case .all:
            return L10n.t(zhHans: "全部来源", zhHant: "全部來源", en: "All Sources", ru: "Все источники", lang)
        case .desktop:
            return "Desktop"
        case .cli:
            return "agy CLI"
        case .geminiCLI:
            return "Gemini CLI"
        }
    }

    private func sourcePillTitle(_ filter: UsageSourceFilter) -> String {
        let c = archiveCount(for: filter)
        switch filter {
        case .all:
            return L10n.t(zhHans: "全部来源 (\(c))", zhHant: "全部來源 (\(c))", en: "All (\(c))", ru: "Все (\(c))", lang)
        case .desktop:
            return "Desktop (\(c))"
        case .cli:
            return "agy CLI (\(c))"
        case .geminiCLI:
            return "Gemini CLI (\(c))"
        }
    }

    private var headerControls: some View {
        let periodBinding = Binding<UsagePeriod?>(
            get: {
                if case .period(let p) = cycleScope { return p }
                return nil
            },
            set: { newPeriod in
                if let p = newPeriod {
                    selectedPeriod = p
                    cycleScope = .period(p)
                }
            }
        )
        let quotaMenuLabel: String = {
            switch cycleScope {
            case .period:
                return L10n.t(zhHans: "配额周期", zhHant: "配額週期", en: "Quota Cycle", ru: "Цикл квот", lang)
            case .quota5h:
                return L10n.t(zhHans: "5h 周期", zhHant: "5h 週期", en: "5h Cycle", ru: "5ч цикл", lang)
            case .quotaWeekly:
                return L10n.t(zhHans: "每周周期", zhHant: "每週週期", en: "Weekly", ru: "Неделя", lang)
            }
        }()
        let quotaTint: Color = isQuotaCycleActive ? .accentColor : .secondary

        return HStack(spacing: 6) {
            Picker("", selection: periodBinding) {
                ForEach(UsagePeriod.allCases) { period in
                    Text(compactPeriodLabel(period)).tag(Optional(period))
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.small)
            .frame(width: 224)

            HStack(spacing: 3) {
                Menu {
                    Button {
                        if let w = liveFiveHourWindow {
                            cycleScope = .quota5h(windowStart: w.start, windowEnd: w.end)
                        }
                    } label: {
                        HStack {
                            Text(L10n.t(zhHans: "当前 5h 周期", zhHant: "目前 5h 週期", en: "Current 5h Cycle", ru: "Текущий 5ч цикл", lang))
                            if case .quota5h = cycleScope {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                    .disabled(liveFiveHourWindow == nil)

                    Button {
                        if let w = liveWeeklyWindow {
                            cycleScope = .quotaWeekly(windowStart: w.start, windowEnd: w.end)
                        }
                    } label: {
                        HStack {
                            Text(L10n.t(zhHans: "当前每周周期", zhHant: "目前每週週期", en: "Current Weekly Cycle", ru: "Текущий нед. цикл", lang))
                            if case .quotaWeekly = cycleScope {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                    .disabled(liveWeeklyWindow == nil)

                    Divider()

                    Button {
                        showQuotaEstimatePopover = true
                    } label: {
                        Label(
                            L10n.t(
                                zhHans: "100% 满额等效估算…",
                                zhHant: "100% 滿額等效估算…",
                                en: "100% Full Quota Estimate…",
                                ru: "Оценка 100% квоты…",
                                lang
                            ),
                            systemImage: "gauge.with.dots.needle.67percent"
                        )
                    }

                    if isQuotaCycleActive {
                        Divider()
                        Button {
                            cycleScope = .period(selectedPeriod)
                        } label: {
                            Label(
                                L10n.t(zhHans: "退出周期筛选", zhHant: "退出週期篩選", en: "Clear Quota Cycle", ru: "Сбросить цикл", lang),
                                systemImage: "xmark.circle"
                            )
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(quotaMenuLabel)
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                    }
                    .foregroundStyle(quotaTint)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()

                if isQuotaCycleActive {
                    Button {
                        cycleScope = .period(selectedPeriod)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.accentColor.opacity(0.85))
                    }
                    .buttonStyle(.plain)
                    .help(L10n.t(zhHans: "退出配额周期筛选", zhHant: "退出配額週期篩選", en: "Exit quota cycle filter", ru: "Сбросить фильтр цикла", lang))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(Capsule().fill(quotaTint.opacity(isQuotaCycleActive ? 0.14 : 0.08)))
            .overlay(
                Capsule()
                    .strokeBorder(quotaTint.opacity(isQuotaCycleActive ? 0.30 : 0.18), lineWidth: 1)
            )
            .popover(isPresented: $showQuotaEstimatePopover, arrowEdge: .bottom) {
                quotaEstimatePopover
            }

            Spacer(minLength: 4)

            Menu {
                ForEach(UsageSourceFilter.allCases) { filter in
                    Button {
                        sourceFilter = filter
                    } label: {
                        HStack {
                            Text("\(sourceMenuTitle(filter)) (\(archiveCount(for: filter)))")
                            if sourceFilter == filter {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.caption2.weight(.semibold))
                    Text(sourcePillTitle(sourceFilter))
                        .font(.caption.weight(.medium))
                        .fontDesign(.rounded)
                        .monospacedDigit()
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                }
                .foregroundStyle(sourceFilter == .all ? Color.secondary : Color.accentColor)
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(
                    Capsule().fill((sourceFilter == .all ? Color.secondary : Color.accentColor).opacity(0.11))
                )
                .overlay(
                    Capsule()
                        .strokeBorder((sourceFilter == .all ? Color.secondary : Color.accentColor).opacity(0.24), lineWidth: 1)
                )
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(L10n.t(
                zhHans: "按日志来源筛选用量",
                zhHant: "按日誌來源篩選用量",
                en: "Filter usage by client source",
                ru: "Фильтр по источнику",
                lang
            ))

            Button {
                appModel.config.privacyMaskEnabled.toggle()
                appModel.savePreferencesOnly()
            } label: {
                Image(systemName: isPrivacyMasked ? "eye.slash.fill" : "eye")
                    .font(.caption)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(isPrivacyMasked ? .accentColor : nil)
            .keyboardShortcut("m", modifiers: [.command, .shift])
            .help(L10n.t(
                zhHans: "切换隐私脱敏 (⌘⇧M)",
                zhHant: "切換隱私遮罩 (⌘⇧M)",
                en: "Toggle privacy mask (⌘⇧M)",
                ru: "Маскировка данных (⌘⇧M)",
                lang
            ))

            Button {
                monitorStore.refreshHistory()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.caption)
                    .applyPulseSymbolEffect(monitorStore.isRefreshingHistory)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(monitorStore.isRefreshingHistory)
            .help(L10n.t("重新扫描会话用量", "Rescan session transcripts", lang))
        }
    }

    @ViewBuilder
    private var quotaEstimatePopover: some View {
        let estimates = monitorStore.usageHistory.estimateQuotaValues(
            pools: monitorStore.quotaPools,
            source: sourceFilter
        )

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "gauge.with.dots.needle.67percent")
                    .foregroundStyle(Color.accentColor)
                Text(L10n.t(
                    zhHans: "100% 满额等效 API 价值估算",
                    zhHant: "100% 滿額等效 API 價值估算",
                    en: "100% Full Quota Equivalent Value",
                    ru: "Эквивалент 100% квоты по API",
                    lang
                ))
                .font(.subheadline.weight(.semibold))
                Spacer()
                Text(sourceMenuTitle(sourceFilter))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if estimates.isEmpty {
                Text(L10n.t(
                    zhHans: "暂无可用的 5h 或每周官方配额窗口数据（需先连接运行中的 Antigravity）。",
                    zhHant: "暫無可用的 5h 或每週官方配額視窗資料（需先連線執行中的 Antigravity）。",
                    en: "No active 5h or weekly quota window data available (connect to running Antigravity first).",
                    ru: "Нет активных данных окон 5ч или недели (сначала подключитесь к Antigravity).",
                    lang
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(estimates) { est in
                            let usedPct = Int((est.usedFraction * 100).rounded())
                            let hitPct = Int((est.cacheHitRate * 100).rounded())
                            PilotRecessedBox(padding: 9) {
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(spacing: 6) {
                                        Text(est.poolTitle)
                                            .font(.caption.weight(.semibold))
                                            .lineLimit(1)
                                        Text(est.windowKind.shortLabel(lang))
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1.5)
                                            .background(Capsule().fill(Color.accentColor.opacity(0.14)))
                                            .foregroundStyle(Color.accentColor)
                                        Spacer()
                                        Text("Cache \(hitPct)%")
                                            .font(.system(size: 9.5, weight: .medium, design: .rounded))
                                            .monospacedDigit()
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1.5)
                                            .background(Capsule().fill(Color.teal.opacity(0.14)))
                                            .foregroundStyle(.teal)
                                    }

                                    HStack(spacing: 8) {
                                        Text(L10n.t(
                                            zhHans: "已用 \(usedPct)% · 窗口消耗 \(TokenFormatting.usd(est.windowCostUSD)) · \(TokenFormatting.compactTokens(est.windowTokens))",
                                            zhHant: "已用 \(usedPct)% · 視窗消耗 \(TokenFormatting.usd(est.windowCostUSD)) · \(TokenFormatting.compactTokens(est.windowTokens))",
                                            en: "Used \(usedPct)% · Spent \(TokenFormatting.usd(est.windowCostUSD)) · \(TokenFormatting.compactTokens(est.windowTokens))",
                                            ru: "Исп. \(usedPct)% · Потрачено \(TokenFormatting.usd(est.windowCostUSD)) · \(TokenFormatting.compactTokens(est.windowTokens))",
                                            lang
                                        ))
                                        .font(.caption2)
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                        Spacer()
                                    }

                                    switch est.confidence {
                                    case .insufficientSample:
                                        Text(L10n.t(
                                            zhHans: "样本不足（已用 <5% 或暂无调用），暂不外推 100% 满额价值",
                                            zhHant: "樣本不足（已用 <5% 或暫無呼叫），暫不外推 100% 滿額價值",
                                            en: "Insufficient sample (<5% used or 0 calls) — full-quota extrapolation withheld",
                                            ru: "Мало данных (<5% или 0 вызовов) — оценка 100% скрыта",
                                            lang
                                        ))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    case .roughEstimate:
                                        HStack(spacing: 6) {
                                            Text(L10n.t(
                                                zhHans: "粗略估算 (<15%)",
                                                zhHant: "粗略估算 (<15%)",
                                                en: "Rough est. (<15%)",
                                                ru: "Прибл. (<15%)",
                                                lang
                                            ))
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1.5)
                                            .background(Capsule().fill(Color.orange.opacity(0.16)))
                                            .foregroundStyle(.orange)
                                            if let projCost = est.projectedFullCostUSD, let projTok = est.projectedFullTokens {
                                                Text("≈ \(TokenFormatting.usd(projCost)) · \(TokenFormatting.compactTokens(projTok))")
                                                    .font(.system(.caption, design: .rounded).weight(.bold))
                                                    .monospacedDigit()
                                            }
                                        }
                                    case .normal:
                                        if let projCost = est.projectedFullCostUSD, let projTok = est.projectedFullTokens {
                                            HStack(spacing: 6) {
                                                Text(L10n.t(
                                                    zhHans: "100% 满额等效：",
                                                    zhHant: "100% 滿額等效：",
                                                    en: "100% Equivalent:",
                                                    ru: "Эквивалент 100%:",
                                                    lang
                                                ))
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                                Text("≈ \(TokenFormatting.usd(projCost)) · \(TokenFormatting.compactTokens(projTok))")
                                                    .font(.system(.caption, design: .rounded).weight(.bold))
                                                    .monospacedDigit()
                                                    .foregroundStyle(.primary)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .frame(maxHeight: 280)
            }

            Text(L10n.t(
                zhHans: "按当前窗口实际消耗 ÷ 已用配额比例线性外推，受缓存命中率影响。",
                zhHant: "按目前視窗實際消耗 ÷ 已用配額比例線性外推，受快取命中率影響。",
                en: "Linearly extrapolated from window spend ÷ used quota fraction; depends on cache hit rate.",
                ru: "Линейная экстраполяция по расходу окна ÷ доле квоты; зависит от кэша.",
                lang
            ))
            .font(.system(size: 10))
            .foregroundStyle(.tertiary)
        }
        .padding(14)
        .frame(width: 390)
    }

    private func compactBadgeUSD(_ value: Double) -> String {
        if value >= 100 {
            return String(format: "$%.0f", value)
        }
        if value >= 10 {
            return String(format: "$%.1f", value)
        }
        return String(format: "$%.2f", value)
    }

    private var kpiGrid: some View {
        let total = currentTotal
        let promptTotal = total.inputTokens + total.cacheReadTokens
        let cacheRate = promptTotal > 0 ? Int((Double(total.cacheReadTokens) / Double(promptTotal) * 100).rounded()) : 0

        let cacheSubtitle = L10n.t(
            zhHans: "命中 \(TokenFormatting.compactTokens(total.cacheReadTokens))",
            zhHant: "命中 \(TokenFormatting.compactTokens(total.cacheReadTokens))",
            en: "Cached \(TokenFormatting.compactTokens(total.cacheReadTokens))",
            ru: "Кэш \(TokenFormatting.compactTokens(total.cacheReadTokens))",
            lang
        )
        let cacheBadge: String? = total.cacheSavingsUSD >= 0.005 ? "-\(compactBadgeUSD(total.cacheSavingsUSD))" : nil
        let cacheTooltip: String = {
            if total.cacheSavingsUSD >= 0.005 {
                let saved = TokenFormatting.usd(total.cacheSavingsUSD)
                let gross = TokenFormatting.usd(total.grossCostBeforeCacheUSD)
                let discountPct = total.grossCostBeforeCacheUSD > 0
                    ? Int((total.cacheSavingsUSD / total.grossCostBeforeCacheUSD * 100).rounded())
                    : 0
                return L10n.t(
                    zhHans: "缓存命中省 \(saved) · 未缓存原价 \(gross)（节省 \(discountPct)%）",
                    zhHant: "快取命中省 \(saved) · 未快取原價 \(gross)（節省 \(discountPct)%）",
                    en: "Cache saved \(saved) · Gross without cache \(gross) (\(discountPct)% off)",
                    ru: "Кэш сэкономил \(saved) · Без кэша \(gross) (-\(discountPct)%)",
                    lang
                )
            }
            return cacheSubtitle
        }()

        let overReqs = total.over200kRequestCount
        let overRatePct = total.requestCount > 0 ? Int((Double(overReqs) / Double(total.requestCount) * 100).rounded()) : 0
        let callsBadge: String? = overReqs > 0 ? (overRatePct > 0 ? ">200K \(overRatePct)%" : ">200K") : nil
        let callsSubtitle: String = {
            if total.over200kPremiumUSD >= 0.005 {
                return ">200K +\(TokenFormatting.usd(total.over200kPremiumUSD))"
            }
            if overReqs > 0 {
                return "\(overReqs) >200K"
            }
            return L10n.t(
                zhHans: "\(activeCycleTitle) PLANNER 轮次",
                zhHant: "\(activeCycleTitle) PLANNER 輪次",
                en: "\(activeCycleTitle) turns",
                ru: "\(activeCycleTitle) шагов",
                lang
            )
        }()
        let callsTooltip: String = {
            if overReqs > 0 {
                let tokStr = TokenFormatting.compactTokens(total.over200kTokens)
                let premStr = TokenFormatting.usd(total.over200kPremiumUSD)
                return L10n.t(
                    zhHans: "超 200K 上下文请求 \(overReqs) 次（占比 \(overRatePct)% · \(tokStr)），阶梯溢价 +\(premStr)。建议在长会话及时使用 /compact。",
                    zhHant: "超 200K 上下文請求 \(overReqs) 次（佔比 \(overRatePct)% · \(tokStr)），階梯溢價 +\(premStr)。建議在長工作階段及時使用 /compact。",
                    en: "\(overReqs) calls >200K (\(overRatePct)% · \(tokStr)), tiered premium +\(premStr). Tip: run /compact in long sessions.",
                    ru: "Запросов >200K: \(overReqs) (\(overRatePct)% · \(tokStr)), доплата +\(premStr). Совет: используйте /compact.",
                    lang
                )
            }
            return L10n.t(
                zhHans: "当前周期无超过 200K 上下文的请求（无阶梯溢价）",
                zhHant: "目前週期無超過 200K 上下文的請求（無階梯溢價）",
                en: "No >200K prompt calls in this period (zero tiered premium)",
                ru: "Нет запросов >200K за период (без доплат)",
                lang
            )
        }()

        let tierInfo = monitorStore.effectiveSubscriptionTier
        let costSubtitle: String = {
            if let monthlyUSD = tierInfo.monthlyReferenceUSD, monthlyUSD > 0 {
                let ratio = total.estimatedCostUSD / monthlyUSD
                switch tierInfo.tierKind {
                case .ultra:
                    return String(
                        format: L10n.t(
                            zhHans: "≈ %.1fx $249.99 Ultra 月费",
                            zhHant: "≈ %.1fx $249.99 Ultra 月費",
                            en: "≈ %.1fx $249.99 Ultra/mo",
                            ru: "≈ %.1fx $249.99 Ultra/мес",
                            lang
                        ),
                        ratio
                    )
                case .pro:
                    return String(
                        format: L10n.t(
                            zhHans: "≈ %.1fx $20 Pro 月费",
                            zhHant: "≈ %.1fx $20 Pro 月費",
                            en: "≈ %.1fx $20 Pro/mo",
                            ru: "≈ %.1fx $20 Pro/мес",
                            lang
                        ),
                        ratio
                    )
                case .free, .unknown:
                    break
                }
            }
            if tierInfo.tierKind == .free {
                return L10n.t(
                    zhHans: "Free 档 · 参考 API 单价",
                    zhHant: "Free 檔 · 參考 API 單價",
                    en: "Free tier · API reference",
                    ru: "Free · оценка по API",
                    lang
                )
            }
            return L10n.t(
                zhHans: "参考 API 公开单价",
                zhHant: "參考 API 公開單價",
                en: "Est. via public API pricing",
                ru: "Оценка по тарифам API",
                lang
            )
        }()

        return Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            GridRow {
                PilotMetricTile(
                    title: L10n.t("总消耗 Token", "Total Tokens", lang),
                    value: TokenFormatting.compactTokens(total.totalTokens),
                    subtitle: L10n.t(
                        zhHans: "入 \(TokenFormatting.compactTokens(total.inputTokens)) · 出 \(TokenFormatting.compactTokens(total.outputTokens))",
                        zhHant: "入 \(TokenFormatting.compactTokens(total.inputTokens)) · 出 \(TokenFormatting.compactTokens(total.outputTokens))",
                        en: "In \(TokenFormatting.compactTokens(total.inputTokens)) · Out \(TokenFormatting.compactTokens(total.outputTokens))",
                        ru: "Вх \(TokenFormatting.compactTokens(total.inputTokens)) · Вых \(TokenFormatting.compactTokens(total.outputTokens))",
                        lang
                    ),
                    icon: "sparkles",
                    tint: PilotMorandiPalette.kpiTokens(preset: chartPalettePreset, colorScheme: colorScheme),
                    compact: true
                )
                PilotMetricTile(
                    title: L10n.t("缓存命中率", "Cache Hit Rate", lang),
                    value: "\(cacheRate)%",
                    subtitle: cacheSubtitle,
                    icon: "bolt.fill",
                    tint: PilotMorandiPalette.kpiCache(preset: chartPalettePreset, colorScheme: colorScheme),
                    compact: true,
                    valueBadge: cacheBadge,
                    valueBadgeTint: .green,
                    tooltip: cacheTooltip
                )
                PilotMetricTile(
                    title: L10n.t("模型调用次数", "Model Calls", lang),
                    value: "\(total.requestCount)",
                    subtitle: callsSubtitle,
                    icon: "arrow.triangle.2.circlepath",
                    tint: PilotMorandiPalette.kpiCalls(preset: chartPalettePreset, colorScheme: colorScheme),
                    compact: true,
                    valueBadge: callsBadge,
                    valueBadgeTint: .orange,
                    tooltip: callsTooltip
                )
                PilotMetricTile(
                    title: L10n.t("估算 API 账单", "Est. API Cost", lang),
                    value: TokenFormatting.usd(total.estimatedCostUSD),
                    subtitle: costSubtitle,
                    icon: "dollarsign.circle.fill",
                    tint: PilotMorandiPalette.kpiCost(preset: chartPalettePreset, colorScheme: colorScheme),
                    compact: true
                )
            }
        }
    }

    private var heatmapCard: some View {
        let grid = HeatmapLayout.build20Weeks(buckets: sourceScopedHistory.dailyBuckets)
        let activeBucket = selectedDateKey.flatMap { key in
            sourceScopedHistory.dailyBuckets.first(where: { $0.dateKey == key })
        }

        return PilotCard(padding: 10, fillHeight: true) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Label(L10n.t("近 20 周热力图", "20-Week Heatmap", lang), systemImage: "calendar")
                        .font(.caption.weight(.semibold))
                    Spacer()
                    HStack(spacing: 3) {
                        Text(L10n.t("低", "Less", lang))
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                        ForEach(0..<5, id: \.self) { level in
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(heatmapColor(level: level))
                                .frame(width: 8, height: 8)
                        }
                        Text(L10n.t("高", "More", lang))
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(alignment: .top, spacing: 5) {
                    VStack(spacing: 0) {
                        Text(L10n.t("一", "M", lang)).frame(height: 12)
                        Spacer(minLength: 0)
                        Text(L10n.t("三", "W", lang)).frame(height: 12)
                        Spacer(minLength: 0)
                        Text(L10n.t("五", "F", lang)).frame(height: 12)
                        Spacer(minLength: 13)
                    }
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .frame(width: 16, height: 92)

                    GeometryReader { geo in
                        let cols = grid.weeks.count
                        let rows = 7
                        let spacing: CGFloat = 2
                        let cellSize = min(11.5, max(7, (geo.size.width - CGFloat(cols - 1) * spacing) / CGFloat(cols)))
                        let totalW = CGFloat(cols) * cellSize + CGFloat(cols - 1) * spacing
                        let originX = max(0, (geo.size.width - totalW) / 2)

                        Canvas { context, _ in
                            for (colIdx, week) in grid.weeks.enumerated() {
                                for (rowIdx, cell) in week.enumerated() {
                                    guard let cell else { continue }
                                    let x = originX + CGFloat(colIdx) * (cellSize + spacing)
                                    let y = CGFloat(rowIdx) * (cellSize + spacing)
                                    let rect = CGRect(x: x, y: y, width: cellSize, height: cellSize)
                                    let rounded = Path(roundedRect: rect, cornerRadius: 2.5)
                                    context.fill(rounded, with: .color(heatmapColor(level: cell.level)))
                                    if cell.dateKey == selectedDateKey {
                                        context.stroke(rounded, with: .color(.primary), lineWidth: 1.3)
                                    }
                                }
                            }
                        }
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onEnded { value in
                                    let col = Int(floor((value.location.x - originX) / (cellSize + spacing)))
                                    let row = Int(floor(value.location.y / (cellSize + spacing)))
                                    if col >= 0, col < cols, row >= 0, row < rows,
                                       let cell = grid.weeks[col][row] {
                                        selectedDateKey = cell.dateKey
                                    }
                                }
                        )
                    }
                    .frame(height: 92)
                }

                Spacer(minLength: 0)

                HStack(spacing: 4) {
                    if let activeBucket {
                        Text(L10n.t(
                            zhHans: "\(activeBucket.dateKey)：\(TokenFormatting.compactTokens(activeBucket.totalTokens)) · \(activeBucket.requestCount)次 · \(TokenFormatting.usd(activeBucket.estimatedCostUSD))",
                            zhHant: "\(activeBucket.dateKey)：\(TokenFormatting.compactTokens(activeBucket.totalTokens)) · \(activeBucket.requestCount)次 · \(TokenFormatting.usd(activeBucket.estimatedCostUSD))",
                            en: "\(activeBucket.dateKey): \(TokenFormatting.compactTokens(activeBucket.totalTokens)) · \(activeBucket.requestCount) req · \(TokenFormatting.usd(activeBucket.estimatedCostUSD))",
                            ru: "\(activeBucket.dateKey): \(TokenFormatting.compactTokens(activeBucket.totalTokens)) · \(activeBucket.requestCount) вызов. · \(TokenFormatting.usd(activeBucket.estimatedCostUSD))",
                            lang
                        ))
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    } else {
                        Text(L10n.t("点击方格查看单日明细", "Click a cell for day details", lang))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(L10n.t("本地自然日", "Local day", lang))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
            }
        }
    }

    private func heatmapColor(level: Int) -> Color {
        PilotMorandiPalette.heatmapColor(level: level, preset: chartPalettePreset, colorScheme: colorScheme)
    }

    private var dailyChartCard: some View {
        let recent = Array(activeHistory.dailyBuckets.suffix(14))
        let hourly = currentHourlyBuckets

        return PilotCard(padding: 10, fillHeight: true) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    HStack(spacing: 2) {
                        ForEach(DailyChartMode.allCases) { mode in
                            let selected = dailyChartMode == mode
                            Button {
                                if !selected {
                                    withAnimation(.easeOut(duration: 0.12)) {
                                        dailyChartMode = mode
                                    }
                                }
                            } label: {
                                Text(mode.localizedTitle(lang))
                                    .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? .primary : .secondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(
                                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                            .fill(selected ? (colorScheme == .dark ? Color.white.opacity(0.18) : Color.white) : Color.clear)
                                            .shadow(color: Color.black.opacity(selected ? 0.12 : 0), radius: 0.5, x: 0, y: 0.5)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(2)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.07))
                    )

                    Spacer(minLength: 4)

                    if dailyChartMode == .daily {
                        if let hovered = chartHoverDateKey.flatMap({ k in recent.first(where: { $0.dateKey == k }) }) {
                            Text("\(String(hovered.dateKey.suffix(5))) · \(TokenFormatting.compactTokens(hovered.totalTokens)) · \(TokenFormatting.usd(hovered.estimatedCostUSD))")
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        } else {
                            Text(L10n.t("悬停查看当日", "Hover for details", lang))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    } else {
                        if let h = chartHoverHour, let hb = hourly.first(where: { $0.hour == h }) {
                            Text(String(format: "%02d:00 · %@ · %@", hb.hour, TokenFormatting.compactTokens(hb.totalTokens), TokenFormatting.usd(hb.estimatedCostUSD)))
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        } else {
                            Text(L10n.t(
                                zhHans: "24 小时活跃分布",
                                zhHant: "24 小時活躍分佈",
                                en: "Hourly activity",
                                ru: "Активность по часам",
                                lang
                            ))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                }

                if dailyChartMode == .daily {
                    if recent.isEmpty {
                        Text(L10n.t("暂无近 14 日用量记录", "No usage data in the last 14 days", lang))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        baseDailyChart(recent: recent)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else {
                    if hourly.isEmpty {
                        Text(L10n.t(
                            zhHans: "所选周期暂无 24 小时节律数据",
                            zhHant: "所選週期暫無 24 小時節律資料",
                            en: "No hourly activity data in this period",
                            ru: "Нет данных по часам за период",
                            lang
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        baseHourlyChart(buckets: hourly)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func baseHourlyChart(buckets: [HourlyUsageBucket]) -> some View {
        let hourLabels = ["00", "06", "12", "18", "23"]
        let chart = Chart(buckets) { bucket in
            let label = String(format: "%02d", bucket.hour)
            BarMark(
                x: .value("Hour", label),
                y: .value("Tokens", bucket.totalTokens)
            )
            .foregroundStyle(
                PilotMorandiPalette.trendBarGradient(
                    preset: chartPalettePreset,
                    colorScheme: colorScheme,
                    isHighlighted: chartHoverHour == bucket.hour
                )
            )
            .cornerRadius(2.5)
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { val in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 2]))
                AxisValueLabel {
                    if let n = val.as(Int.self) {
                        Text(TokenFormatting.compactTokensShort(n))
                            .font(.system(size: 9.5))
                            .monospacedDigit()
                            .fixedSize()
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: hourLabels) { val in
                AxisValueLabel {
                    if let s = val.as(String.self) {
                        Text(s)
                            .font(.system(size: 9.5))
                            .monospacedDigit()
                    }
                }
            }
        }

        if #available(macOS 14, *) {
            chart.chartXSelection(value: Binding(
                get: { chartHoverHour.map { String(format: "%02d", $0) } },
                set: { str in
                    chartHoverHour = str.flatMap { Int($0) }
                }
            ))
        } else {
            chart
        }
    }

    private func sparseAxisLabels(for recent: [DailyUsageBucket]) -> [String] {
        let labels = recent.map { String($0.dateKey.suffix(5)) }
        guard labels.count > 4 else { return labels }
        let candidateIndices = [0, labels.count / 3, (labels.count * 2) / 3, labels.count - 1]
        var seen = Set<String>()
        var result: [String] = []
        for idx in candidateIndices where idx >= 0 && idx < labels.count {
            let lbl = labels[idx]
            if seen.insert(lbl).inserted {
                result.append(lbl)
            }
        }
        return result
    }

    @ViewBuilder
    private func baseDailyChart(recent: [DailyUsageBucket]) -> some View {
        let xLabels = sparseAxisLabels(for: recent)
        let chart = Chart(recent) { day in
            BarMark(
                x: .value("Date", String(day.dateKey.suffix(5))),
                y: .value("Tokens", day.totalTokens)
            )
            .foregroundStyle(
                PilotMorandiPalette.trendBarGradient(
                    preset: chartPalettePreset,
                    colorScheme: colorScheme,
                    isHighlighted: chartHoverDateKey == day.dateKey
                )
            )
            .cornerRadius(3)
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { val in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 2]))
                AxisValueLabel {
                    if let n = val.as(Int.self) {
                        Text(TokenFormatting.compactTokensShort(n))
                            .font(.system(size: 9.5))
                            .monospacedDigit()
                            .fixedSize()
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: xLabels) { val in
                AxisValueLabel {
                    if let s = val.as(String.self) {
                        Text(s)
                            .font(.system(size: 9.5))
                            .monospacedDigit()
                    }
                }
            }
        }

        if #available(macOS 14, *) {
            chart.chartXSelection(value: Binding(
                get: { chartHoverDateKey.map { String($0.suffix(5)) } },
                set: { short in
                    chartHoverDateKey = short.flatMap { s in recent.first(where: { $0.dateKey.hasSuffix(s) })?.dateKey }
                }
            ))
        } else {
            chart
        }
    }

    private var hoveredBreakdownDetailText: String? {
        guard let hoveredBreakdownId else { return nil }
        switch breakdownDimension {
        case .model:
            if let item = displayedModelEntries.first(where: { $0.id == hoveredBreakdownId }) {
                return formatBreakdownHoverDetail(item)
            }
        case .project:
            if let item = displayedProjectEntries.first(where: { $0.id == hoveredBreakdownId }) {
                return formatBreakdownHoverDetail(item)
            }
        case .session:
            if let s = sortedCurrentSessions.first(where: { $0.id == hoveredBreakdownId }) {
                let cachePct = Int((s.cacheHitRate * 100).rounded())
                var parts: [String] = [maskedSessionTitle(s.title)]
                if s.cacheSavingsUSD >= 0.005 {
                    parts.append("Cache \(cachePct)% (-\(TokenFormatting.usd(s.cacheSavingsUSD)))")
                } else {
                    parts.append("Cache \(cachePct)%")
                }
                if s.over200kRequestCount > 0 {
                    let prem = s.over200kPremiumUSD >= 0.005 ? " (+\(TokenFormatting.usd(s.over200kPremiumUSD)))" : ""
                    parts.append(">200K \(s.over200kRequestCount)\(prem)")
                }
                return parts.joined(separator: " · ")
            }
        case .tool:
            if let tool = currentTools.first(where: { $0.id == hoveredBreakdownId }) {
                let pctText = String(format: "%.1f%%", tool.share * 100)
                return L10n.t(
                    zhHans: "\(tool.toolName) · \(tool.category) · \(tool.callCount) 次 (\(pctText))",
                    zhHant: "\(tool.toolName) · \(tool.category) · \(tool.callCount) 次 (\(pctText))",
                    en: "\(tool.toolName) · \(tool.category) · \(tool.callCount) calls (\(pctText))",
                    ru: "\(tool.toolName) · \(tool.category) · \(tool.callCount) вызов. (\(pctText))",
                    lang
                )
            }
        }
        return nil
    }

    private func formatBreakdownHoverDetail(_ item: BreakdownChartEntry) -> String {
        var parts: [String] = [item.displayName]
        if let sc = item.sessionCount {
            parts.append(L10n.t(zhHans: "\(sc)会话", zhHant: "\(sc)工作階段", en: "\(sc) sess", ru: "\(sc) сес.", lang))
        }
        if item.cacheSavingsUSD >= 0.005 {
            if item.id == "__others__" {
                parts.append(L10n.t(
                    zhHans: "省 \(TokenFormatting.usd(item.cacheSavingsUSD))",
                    zhHant: "省 \(TokenFormatting.usd(item.cacheSavingsUSD))",
                    en: "Saved \(TokenFormatting.usd(item.cacheSavingsUSD))",
                    ru: "Эк. \(TokenFormatting.usd(item.cacheSavingsUSD))",
                    lang
                ))
            } else {
                parts.append("Cache \(item.cacheHitPercent)% (-\(TokenFormatting.usd(item.cacheSavingsUSD)))")
            }
        }
        if item.over200kRequestCount > 0 {
            let prem = item.over200kPremiumUSD >= 0.005 ? " (+\(TokenFormatting.usd(item.over200kPremiumUSD)))" : ""
            parts.append(">200K \(item.over200kRequestCount)\(prem)")
        }
        return parts.joined(separator: " · ")
    }

    private var breakdownCard: some View {
        PilotCard(padding: 11, fillHeight: true) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Picker("", selection: $breakdownDimension) {
                        ForEach(UsageBreakdownDimension.allCases) { dim in
                            Text(dim.localizedTitle(lang)).tag(dim)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                    .fixedSize()

                    Picker("", selection: $breakdownSort) {
                        ForEach(UsageBreakdownSort.allCases) { s in
                            Text(s.compactLabel(lang)).tag(s)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                    .fixedSize()
                    .opacity(breakdownDimension == .tool ? 0.45 : 1)
                    .disabled(breakdownDimension == .tool)
                    .help(breakdownSort.tooltip(lang))

                    Spacer(minLength: 6)

                    Text(hoveredBreakdownDetailText ?? L10n.t(
                        zhHans: breakdownDimension == .project ? "点击项目行可下钻查看明细" : "悬停行查看省钱与 >200K 明细",
                        zhHant: breakdownDimension == .project ? "點擊專案行可下鑽查看明細" : "懸停行查看省錢與 >200K 明細",
                        en: breakdownDimension == .project ? "Click project row to drill down" : "Hover row for savings & >200K",
                        ru: breakdownDimension == .project ? "Нажмите проект для деталей" : "Наведите для деталей и >200K",
                        lang
                    ))
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(hoveredBreakdownDetailText == nil ? .tertiary : .secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                switch breakdownDimension {
                case .model:
                    donutBreakdownBody(
                        entries: displayedModelEntries,
                        emptyText: L10n.t("所选周期暂无模型调用记录。", "No model usage recorded in this period.", lang),
                        isProjectClickable: false
                    )
                case .project:
                    if let projKey = selectedProjectDrilldownKey,
                       let detail = activeHistory.projectDrilldownsByPeriod[activePeriodKey]?[projKey] {
                        projectDrilldownView(detail)
                    } else {
                        donutBreakdownBody(
                            entries: displayedProjectEntries,
                            emptyText: L10n.t(
                                zhHans: "所选周期暂无项目用量记录。",
                                zhHant: "所選週期暫無專案用量紀錄。",
                                en: "No project usage recorded in this period.",
                                ru: "За выбранный период нет данных по проектам.",
                                lang
                            ),
                            isProjectClickable: true
                        )
                    }
                case .session:
                    sessionBreakdownBody(sessions: Array(sortedCurrentSessions.prefix(20)))
                case .tool:
                    toolBreakdownBody(tools: Array(currentTools.prefix(20)))
                }
            }
        }
        .onChange(of: breakdownDimension) { dim in
            hoveredBreakdownId = nil
            if dim != .project {
                selectedProjectDrilldownKey = nil
            }
        }
        .onChange(of: sourceFilter) { _ in
            hoveredBreakdownId = nil
        }
    }

    private func metricWeight(for item: BreakdownChartEntry, useCostMetric: Bool) -> Double {
        if useCostMetric {
            return max(0.0001, item.estimatedCostUSD)
        }
        return Double(max(1, item.totalTokens))
    }

    @ViewBuilder
    private func donutBreakdownBody(entries: [BreakdownChartEntry], emptyText: String, isProjectClickable: Bool) -> some View {
        let useCostMetric = (breakdownSort == .cost) && entries.contains(where: { $0.estimatedCostUSD > 0 })
        let maxWeight = max(0.0001, entries.map { metricWeight(for: $0, useCostMetric: useCostMetric) }.max() ?? 1)
        if entries.isEmpty {
            Text(emptyText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        } else {
            HStack(alignment: .center, spacing: 16) {
                if #available(macOS 14, *) {
                    Chart(entries) { item in
                        SectorMark(
                            angle: .value("Metric", metricWeight(for: item, useCostMetric: useCostMetric)),
                            innerRadius: .ratio(0.60),
                            angularInset: 1.5
                        )
                        .foregroundStyle(by: .value("Item", item.displayName))
                    }
                    .chartForegroundStyleScale(
                        domain: entries.map(\.displayName),
                        range: Array(chartPalette.prefix(entries.count))
                    )
                    .chartLegend(.hidden)
                    .frame(width: 104, height: 104)
                }

                VStack(spacing: 6) {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { idx, item in
                        let rowColor = chartPalette[idx % chartPalette.count]
                        let isHovered = hoveredBreakdownId == item.id
                        let canDrilldown = isProjectClickable
                            && item.id != "__others__"
                            && activeHistory.projectDrilldownsByPeriod[activePeriodKey]?[item.id] != nil
                        HStack(spacing: 8) {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(rowColor)
                                    .frame(width: 7, height: 7)
                                Text(item.displayName)
                                    .font(.caption.weight(isHovered ? .semibold : .medium))
                                    .lineLimit(1)
                                if item.over200kRequestCount > 0 {
                                    Circle()
                                        .fill(Color.orange)
                                        .frame(width: 5, height: 5)
                                }
                                if canDrilldown {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 8.5, weight: .semibold))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .frame(width: 136, alignment: .leading)

                            PilotLinearBar(
                                fraction: metricWeight(for: item, useCostMetric: useCostMetric) / maxWeight,
                                tint: rowColor,
                                height: 5.5
                            )

                            Text(TokenFormatting.compactTokens(item.totalTokens))
                                .font(.system(.caption, design: .rounded).weight(breakdownSort == .tokens ? .semibold : .regular))
                                .monospacedDigit()
                                .frame(width: 54, alignment: .trailing)

                            Text(TokenFormatting.usd(item.estimatedCostUSD))
                                .font(.system(.caption, design: .rounded).weight(breakdownSort == .cost ? .semibold : .regular))
                                .monospacedDigit()
                                .frame(width: 56, alignment: .trailing)
                        }
                        .padding(.vertical, 1)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(isHovered ? Color.primary.opacity(0.05) : Color.clear)
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if canDrilldown {
                                selectedProjectDrilldownKey = item.id
                            }
                        }
                        .onHover { hovering in
                            if hovering {
                                hoveredBreakdownId = item.id
                            } else if hoveredBreakdownId == item.id {
                                hoveredBreakdownId = nil
                            }
                        }
                        .help(formatBreakdownHoverDetail(item))
                    }
                }
            }
            .frame(maxHeight: .infinity, alignment: .center)
        }
    }

    @ViewBuilder
    private func projectDrilldownView(_ detail: ProjectDrilldownDetail) -> some View {
        let projectName = maskedProjectName(detail.displayName, projectKey: detail.projectKey)
        let cachePct = Int((detail.cacheHitRate * 100).rounded())
        let overRatePct = detail.requestCount > 0
            ? Int((Double(detail.over200kRequestCount) / Double(detail.requestCount) * 100).rounded())
            : 0
        let maxModelTokens = max(1, detail.models.map(\.totalTokens).max() ?? 1)

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    selectedProjectDrilldownKey = nil
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10, weight: .semibold))
                        Text(L10n.t(
                            zhHans: "返回项目排行",
                            zhHant: "返回專案排行",
                            en: "Back to Projects",
                            ru: "Назад к проектам",
                            lang
                        ))
                        .font(.caption.weight(.medium))
                    }
                    .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)

                Text("· \(projectName)")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)

                Spacer(minLength: 4)

                HStack(spacing: 6) {
                    Text("\(TokenFormatting.compactTokens(detail.totalTokens)) · \(TokenFormatting.usd(detail.estimatedCostUSD))")
                        .font(.system(.caption2, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                    Text("Cache \(cachePct)%")
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(Color.teal.opacity(0.14)))
                        .foregroundStyle(.teal)
                    if detail.over200kRequestCount > 0 {
                        Text(">200K \(overRatePct)%")
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Color.orange.opacity(0.16)))
                            .foregroundStyle(.orange)
                    }
                }
            }

            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(L10n.t(zhHans: "模型分布", zhHant: "模型分佈", en: "Models", ru: "Модели", lang))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)

                    if detail.models.isEmpty {
                        Text("--").font(.caption2).foregroundStyle(.tertiary)
                    } else {
                        ScrollView {
                            VStack(spacing: 5) {
                                ForEach(Array(detail.models.enumerated()), id: \.element.id) { idx, model in
                                    let rowColor = chartPalette[idx % chartPalette.count]
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 5) {
                                            Circle().fill(rowColor).frame(width: 6, height: 6)
                                            Text(model.displayName)
                                                .font(.caption2.weight(.medium))
                                                .lineLimit(1)
                                            Spacer(minLength: 4)
                                            Text(TokenFormatting.usd(model.estimatedCostUSD))
                                                .font(.system(.caption2, design: .rounded).weight(.semibold))
                                                .monospacedDigit()
                                        }
                                        PilotLinearBar(
                                            fraction: Double(model.totalTokens) / Double(maxModelTokens),
                                            tint: rowColor,
                                            height: 4
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
                .frame(width: 210)

                Divider()

                VStack(alignment: .leading, spacing: 5) {
                    Text(L10n.t(
                        zhHans: "关联会话 (\(detail.sessions.count))",
                        zhHant: "關聯工作階段 (\(detail.sessions.count))",
                        en: "Sessions (\(detail.sessions.count))",
                        ru: "Сессии (\(detail.sessions.count))",
                        lang
                    ))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)

                    if detail.sessions.isEmpty {
                        Text("--").font(.caption2).foregroundStyle(.tertiary)
                    } else {
                        ScrollView {
                            VStack(spacing: 4) {
                                ForEach(detail.sessions) { sess in
                                    HStack(spacing: 6) {
                                        Text(maskedSessionTitle(sess.title))
                                            .font(.caption2)
                                            .lineLimit(1)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        if sess.clientSource != .desktop {
                                            Text(sess.clientSource.localizedTitle(lang))
                                                .font(.system(size: 8.5, weight: .semibold))
                                                .padding(.horizontal, 4)
                                                .padding(.vertical, 1)
                                                .background(Capsule().fill(Color.primary.opacity(0.07)))
                                                .foregroundStyle(.secondary)
                                        }
                                        if sess.over200kRequestCount > 0 {
                                            Text("200K")
                                                .font(.system(size: 8.5, weight: .semibold))
                                                .padding(.horizontal, 4)
                                                .padding(.vertical, 1)
                                                .background(Capsule().fill(Color.orange.opacity(0.16)))
                                                .foregroundStyle(.orange)
                                        }
                                        Text(TokenFormatting.compactTokens(sess.totalTokens))
                                            .font(.system(.caption2, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                        Text(TokenFormatting.usd(sess.estimatedCostUSD))
                                            .font(.system(.caption2, design: .rounded).weight(.semibold))
                                            .monospacedDigit()
                                            .frame(width: 48, alignment: .trailing)
                                    }
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .frame(maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func toolBreakdownBody(tools: [ToolUsageSummary]) -> some View {
        let maxCalls = max(1, tools.map(\.callCount).max() ?? 1)
        if tools.isEmpty {
            Text(L10n.t(
                zhHans: "所选周期暂无工具调用记录。",
                zhHant: "所選週期暫無工具呼叫紀錄。",
                en: "No tool calls recorded in this period.",
                ru: "За выбранный период нет вызовов инструментов.",
                lang
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        } else {
            ScrollView {
                VStack(spacing: 5) {
                    ForEach(Array(tools.enumerated()), id: \.element.id) { idx, tool in
                        let rowColor = chartPalette[idx % chartPalette.count]
                        let isHovered = hoveredBreakdownId == tool.id
                        HStack(spacing: 8) {
                            Text(tool.toolName)
                                .font(.system(.caption, design: .monospaced).weight(isHovered ? .semibold : .medium))
                                .lineLimit(1)
                                .frame(width: 155, alignment: .leading)

                            Text(tool.category)
                                .font(.system(size: 9.5, weight: .semibold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(rowColor.opacity(0.16))
                                .foregroundStyle(rowColor)
                                .clipShape(Capsule())
                                .frame(width: 56, alignment: .center)

                            PilotLinearBar(
                                fraction: Double(tool.callCount) / Double(maxCalls),
                                tint: rowColor,
                                height: 5
                            )

                            Text(L10n.t(
                                zhHans: "\(tool.callCount) 次",
                                zhHant: "\(tool.callCount) 次",
                                en: "\(tool.callCount)",
                                ru: "\(tool.callCount)",
                                lang
                            ))
                            .font(.system(.caption, design: .rounded).weight(.semibold))
                            .monospacedDigit()
                            .frame(width: 48, alignment: .trailing)

                            Text(String(format: "%.1f%%", tool.share * 100))
                                .font(.system(.caption, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 46, alignment: .trailing)
                        }
                        .padding(.vertical, 1.5)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(isHovered ? Color.primary.opacity(0.05) : Color.clear)
                        )
                        .contentShape(Rectangle())
                        .onHover { hovering in
                            if hovering {
                                hoveredBreakdownId = tool.id
                            } else if hoveredBreakdownId == tool.id {
                                hoveredBreakdownId = nil
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func sessionBreakdownBody(sessions: [SessionUsageSummary]) -> some View {
        let useCostMetric = (breakdownSort == .cost) && sessions.contains(where: { $0.estimatedCostUSD > 0 })
        let maxWeight = max(0.0001, sessions.map { useCostMetric ? max(0.0001, $0.estimatedCostUSD) : Double(max(1, $0.totalTokens)) }.max() ?? 1)
        if sessions.isEmpty {
            Text(L10n.t("所选周期暂无会话调用记录。", "No session usage recorded in this period.", lang))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        } else {
            ScrollView {
                VStack(spacing: 5) {
                    ForEach(Array(sessions.enumerated()), id: \.element.id) { idx, item in
                        let rowColor = chartPalette[idx % chartPalette.count]
                        let isHovered = hoveredBreakdownId == item.id
                        let rowWeight = useCostMetric ? max(0.0001, item.estimatedCostUSD) : Double(max(1, item.totalTokens))
                        HStack(spacing: 8) {
                            Text(maskedSessionTitle(item.title))
                                .font(.caption.weight(isHovered ? .semibold : .medium))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            if let project = item.projectName, !project.isEmpty {
                                let displayProject = isPrivacyMasked ? PrivacyMasker.maskProject(project) : project
                                Text(displayProject)
                                    .font(.system(size: 10))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(Color.primary.opacity(0.06))
                                    .foregroundStyle(.secondary)
                                    .clipShape(Capsule())
                                    .lineLimit(1)
                            }

                            if item.over200kRequestCount > 0 {
                                Text("200K")
                                    .font(.system(size: 9, weight: .semibold))
                                    .padding(.horizontal, 4.5)
                                    .padding(.vertical, 1.5)
                                    .background(Color.orange.opacity(0.16))
                                    .foregroundStyle(.orange)
                                    .clipShape(Capsule())
                            }

                            if item.clientSource != .desktop {
                                Text(item.clientSource.localizedTitle(lang))
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(rowColor.opacity(0.18))
                                    .foregroundStyle(rowColor)
                                    .clipShape(Capsule())
                            }

                            PilotLinearBar(
                                fraction: rowWeight / maxWeight,
                                tint: rowColor,
                                height: 4.5
                            )
                            .frame(width: 68)

                            Text(TokenFormatting.compactTokens(item.totalTokens))
                                .font(.system(.caption, design: .rounded).weight(breakdownSort == .tokens ? .semibold : .regular))
                                .monospacedDigit()
                                .frame(width: 52, alignment: .trailing)

                            Text(TokenFormatting.usd(item.estimatedCostUSD))
                                .font(.system(.caption, design: .rounded).weight(breakdownSort == .cost ? .semibold : .regular))
                                .monospacedDigit()
                                .frame(width: 54, alignment: .trailing)
                        }
                        .padding(.vertical, 1)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(isHovered ? Color.primary.opacity(0.05) : Color.clear)
                        )
                        .contentShape(Rectangle())
                        .onHover { hovering in
                            if hovering {
                                hoveredBreakdownId = item.id
                            } else if hoveredBreakdownId == item.id {
                                hoveredBreakdownId = nil
                            }
                        }
                    }
                }
            }
        }
    }
}

private enum HeatmapLayout {
    struct Cell {
        let dateKey: String
        let level: Int
    }

    struct GridData {
        let weeks: [[Cell?]]
    }

    private static let dayFormatter: DateFormatter = {
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = .current
        df.dateFormat = "yyyy-MM-dd"
        return df
    }()

    static func build20Weeks(buckets: [DailyUsageBucket]) -> GridData {
        let map = Dictionary(uniqueKeysWithValues: buckets.map { ($0.dateKey, $0.totalTokens) })
        let nonZero = buckets.map(\.totalTokens).filter { $0 > 0 }.sorted()
        let q1 = nonZero.isEmpty ? 1 : nonZero[nonZero.count / 4]
        let q2 = nonZero.isEmpty ? 1 : nonZero[nonZero.count / 2]
        let q3 = nonZero.isEmpty ? 1 : nonZero[(nonZero.count * 3) / 4]

        let cal = Calendar(identifier: .gregorian)
        let df = dayFormatter

        let today = cal.startOfDay(for: Date())
        let weekday = cal.component(.weekday, from: today) // 1=Sun ... 7=Sat
        let daysFromMonday = (weekday + 5) % 7
        let currentMonday = cal.date(byAdding: .day, value: -daysFromMonday, to: today) ?? today
        let startMonday = cal.date(byAdding: .weekOfYear, value: -19, to: currentMonday) ?? currentMonday

        var weeks: [[Cell?]] = []
        for w in 0..<20 {
            var col: [Cell?] = []
            for d in 0..<7 {
                guard let date = cal.date(byAdding: .day, value: w * 7 + d, to: startMonday) else {
                    col.append(nil)
                    continue
                }
                if date > today {
                    col.append(nil)
                    continue
                }
                let key = df.string(from: date)
                let tokens = map[key] ?? 0
                let level: Int
                if tokens <= 0 {
                    level = 0
                } else if tokens <= q1 {
                    level = 1
                } else if tokens <= q2 {
                    level = 2
                } else if tokens <= q3 {
                    level = 3
                } else {
                    level = 4
                }
                col.append(Cell(dateKey: key, level: level))
            }
            weeks.append(col)
        }
        return GridData(weeks: weeks)
    }
}
