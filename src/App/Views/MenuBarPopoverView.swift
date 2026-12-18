import SwiftUI

struct MenuBarPopoverView: View {
    private enum PopoverTab: String, CaseIterable, Hashable {
        case live
        case pulse
    }

    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var appModel: AppModel
    @ObservedObject var monitorStore: MonitorStore
    @ObservedObject var updateStore: UpdateStore
    @ObservedObject var antigravityUpdateStore: AntigravityUpdateStore
    @ObservedObject var geminiUpdateStore: AntigravityUpdateStore
    @ObservedObject var powerAssertionService: PowerAssertionService
    var onOpenMainWindow: () -> Void
    var onOpenUpdatePopover: () -> Void
    var onClosePopover: () -> Void
    var onQuit: () -> Void

    @State private var selectedTab: PopoverTab = .live
    @State private var systemProxySnapshot: SystemProxySnapshot = SystemProxyReader.readCurrent()

    private var lang: AppLanguage {
        appModel.config.appLanguage
    }

    private var activeProfile: ProxyProfile? {
        appModel.config.profiles.first(where: { $0.id == appModel.config.activeProfileId })
            ?? appModel.config.profiles.first
    }

    private var activeSessionSummary: SessionSummary? {
        let targetId = monitorStore.selectedCascadeId ?? monitorStore.activeContext?.cascadeId
        guard let targetId else { return nil }
        return monitorStore.sessions.first(where: { $0.id == targetId })
    }

    private var maskedSessionTitle: String? {
        let raw = (monitorStore.activeContext?.title ?? activeSessionSummary?.title ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        return appModel.config.privacyMaskEnabled ? PrivacyMasker.maskSessionTitle(raw) : raw
    }

    private var maskedWorkspaceName: String? {
        let rawName = activeSessionSummary?.workspaceName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let fallbackPathName = activeSessionSummary?.workspacePath
            .map { URL(fileURLWithPath: $0).lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
        let raw = !rawName.isEmpty ? rawName : fallbackPathName
        guard !raw.isEmpty else { return nil }
        return appModel.config.privacyMaskEnabled ? PrivacyMasker.maskProject(raw) : raw
    }

    private var effectiveHookHostPortText: String {
        let snap: SystemProxySnapshot? = (appModel.config.proxyMode == .followSystem) ? systemProxySnapshot : nil
        let ep = appModel.config.effectiveProxyEndpoint(systemSnapshot: snap)
        return "\(ProxyConfig.formatURLHost(ep.host)):\(ep.hookPort)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            headerRow

            PilotSegmentedControl(
                options: [
                    (L10n.t(zhHans: "实时监控", zhHant: "即時監控", en: "Live", ru: "Монитор", lang), PopoverTab.live),
                    (L10n.t(zhHans: "今日用量", zhHant: "今日用量", en: "Today", ru: "Сегодня", lang), PopoverTab.pulse)
                ],
                selection: $selectedTab
            )

            if selectedTab == .live {
                liveTabContent
            } else {
                pulseTabContent
            }

            actionsRow
        }
        .padding(14)
        .frame(width: 344)
        .environment(\.appLanguage, lang)
        .onAppear {
            if appModel.config.proxyMode == .followSystem {
                systemProxySnapshot = SystemProxyReader.readCurrent()
            }
        }
        .onChange(of: appModel.config.proxyMode) { newMode in
            if newMode == .followSystem {
                systemProxySnapshot = SystemProxyReader.readCurrent()
            }
        }
    }

    private var liveTabContent: some View {
        VStack(alignment: .leading, spacing: 9) {
            proxyStatusBox

            if let notice = antigravityNotice {
                Button {
                    onClosePopover()
                    onOpenMainWindow()
                } label: {
                    PilotRecessedBox(padding: 8) {
                        HStack(spacing: 7) {
                            Image(systemName: notice.symbol)
                                .font(.caption)
                                .foregroundStyle(notice.color)
                            Text(notice.text)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                .buttonStyle(.plain)
            }

            liveContextBox
            quotaBox
            todayUsageBox
        }
    }

    private var proxyStatusBox: some View {
        PilotRecessedBox(padding: 9) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: "network")
                        .font(.caption)
                        .foregroundStyle(healthColor)
                    Text(L10n.t(zhHans: "代理", zhHant: "代理", en: "Proxy", ru: "Прокси", lang))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: true, vertical: false)

                    if appModel.config.proxyMode == .followSystem {
                        Text(L10n.t(
                            zhHans: "跟随系统",
                            zhHant: "跟隨系統",
                            en: "System",
                            ru: "Система",
                            lang
                        ))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    } else if appModel.config.profiles.count > 1 {
                        Menu {
                            ForEach(appModel.config.profiles) { profile in
                                Button {
                                    guard profile.id != appModel.config.activeProfileId else { return }
                                    appModel.config.selectProfile(id: profile.id)
                                    appModel.savePreferencesOnly()
                                    appModel.checkProxyHealth()
                                } label: {
                                    HStack {
                                        Text(profile.name)
                                        if profile.id == appModel.config.activeProfileId {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(activeProfile?.name ?? "Default")
                                    .font(.system(size: 10, weight: .medium))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 8, weight: .semibold))
                            }
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.primary.opacity(0.07)))
                            .frame(maxWidth: 112)
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                    }

                    Spacer(minLength: 6)
                    PilotStatusPill(text: appModel.healthReport.summaryTitle, color: healthColor)
                        .fixedSize(horizontal: true, vertical: false)
                }

                Text(verbatim: effectiveHookHostPortText)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.leading, 18)
            }
        }
    }

    private var headerRow: some View {
        HStack(spacing: 10) {
            Image(nsImage: appModel.pilotAppIcon)
                .resizable()
                .interpolation(.high)
                .frame(width: 26, height: 26)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

            VStack(alignment: .leading, spacing: 1) {
                Text("Antigravity Pilot")
                    .font(.callout.weight(.semibold))
                if monitorStore.liveHub != nil {
                    TimelineView(.periodic(from: .now, by: 5)) { context in
                        let ver = (monitorStore.liveHub?.lsVersion ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        let verSuffix = ver.isEmpty ? "" : " v\(ver)"
                        let base = L10n.t(
                            zhHans: "已连接 LS\(verSuffix)",
                            zhHant: "已連線 LS\(verSuffix)",
                            en: "Connected LS\(verSuffix)",
                            ru: "Подключён LS\(verSuffix)",
                            lang
                        )
                        let updatedSuffix = monitorStore.lastUpdatedShortText(lang: lang, now: context.date)
                            .map { " · \($0)" } ?? ""
                        Text(base + updatedSuffix)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                } else {
                    Text(L10n.t("等待 Antigravity 启动", "Waiting for Antigravity", lang))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if powerAssertionService.isPreventingSleep {
                PilotStatusPill(
                    text: L10n.t(zhHans: "防休眠", zhHant: "防休眠", en: "Awake", ru: "Не спит", lang),
                    color: .orange,
                    showDot: false,
                    systemImage: "cup.and.saucer.fill"
                )
                .help(L10n.t(
                    zhHans: "检测到活跃会话运行中，已自动阻止系统空闲休眠",
                    zhHant: "偵測到活躍工作階段執行中，已自動阻止系統閒置休眠",
                    en: "Preventing system idle sleep while active sessions are running",
                    ru: "Предотвращение перехода в сон во время активных сессий",
                    lang
                ))
            }
            Button {
                if appModel.config.proxyMode == .followSystem {
                    systemProxySnapshot = SystemProxyReader.readCurrent()
                }
                appModel.checkProxyHealth()
                monitorStore.refreshAll(forceHistory: true, forceLive: true)
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.caption)
                    .applyPulseSymbolEffect(monitorStore.isRefreshingLive)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(L10n.t("刷新状态", "Refresh", lang))
        }
    }

    private var antigravityNotice: (symbol: String, color: Color, text: String)? {
        if appModel.runtimeStatusKind == .updateNeeded {
            switch appModel.hotUpdateStatus {
            case .pilotIconUpdated:
                return (
                    "exclamationmark.arrow.circlepath",
                    .orange,
                    L10n.t(
                        zhHans: "新 Pilot 图标可用 · 打开主窗口重建",
                        zhHant: "新 Pilot 圖示可用 · 開啟主視窗重建",
                        en: "New Pilot icon ready · Open window to rebuild",
                        ru: "Новый значок Pilot · Откройте окно для пересборки",
                        lang
                    )
                )
            case .legacyUpdaterPresent:
                return (
                    "exclamationmark.arrow.circlepath",
                    .orange,
                    L10n.t(
                        zhHans: "需一次性重建以停用旧更新器",
                        zhHant: "需一次性重建以停用舊更新器",
                        en: "One-time rebuild needed to disable copy updater",
                        ru: "Нужна разовая пересборка для отключения автообновления копии",
                        lang
                    )
                )
            case .signingIdentityChanged:
                return (
                    "checkmark.shield",
                    .orange,
                    L10n.t(
                        zhHans: "需重建一次应用固定签名 · 打开主窗口",
                        zhHant: "需重建一次套用固定簽章 · 開啟主視窗",
                        en: "Rebuild once to apply persistent signing",
                        ru: "Пересоберите копию для постоянной подписи",
                        lang
                    )
                )
            default:
                return (
                    "exclamationmark.arrow.circlepath",
                    .orange,
                    L10n.t(
                        "原版已更新 · 打开主窗口重建副本",
                        "Antigravity updated · Open window to rebuild",
                        lang
                    )
                )
            }
        }
        return nil
    }

    private var healthColor: Color {
        switch appModel.healthReport.level {
        case .checking: return .secondary
        case .healthy: return .green
        case .degraded: return .orange
        case .failed: return .red
        }
    }

    private var liveContextBox: some View {
        PilotRecessedBox(padding: 10) {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(L10n.t("当前会话上下文", "Active Context", lang))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let ctx = monitorStore.activeContext {
                        Text(ctx.modelDisplayName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                if let ctx = monitorStore.activeContext {
                    if maskedWorkspaceName != nil || maskedSessionTitle != nil {
                        HStack(spacing: 5) {
                            if let ws = maskedWorkspaceName {
                                Text(ws)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(Color.primary.opacity(0.07)))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            if let title = maskedSessionTitle {
                                Text(title)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                        }
                    }

                    let tint: Color = ctx.usageFraction >= 0.85 ? .red : (ctx.usageFraction >= 0.65 ? .orange : .accentColor)
                    PilotLinearBar(fraction: ctx.usageFraction, tint: tint, height: 6)

                    HStack {
                        Text("\(TokenFormatting.compactTokens(ctx.activeContextTokens)) / \(TokenFormatting.compactTokens(ctx.contextLimitTokens))")
                            .font(.system(.caption, design: .rounded).weight(.semibold))
                            .monospacedDigit()
                        Spacer()
                        if let tps = ctx.tokensPerSecond {
                            Text(String(format: "%.1f tok/s", tps))
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Text(L10n.t("暂无活跃会话上下文", "No active session context", lang))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    private var quotaBox: some View {
        let pools = monitorStore.quotaPools
        return PilotRecessedBox(padding: 10) {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text(L10n.t(
                        zhHans: pools.count > 1 ? "模型共享配额池 (\(pools.count))" : "模型共享配额池",
                        zhHant: pools.count > 1 ? "模型共享配額池 (\(pools.count))" : "模型共享配額池",
                        en: pools.count > 1 ? "Model Quota Pools (\(pools.count))" : "Model Quota Pools",
                        ru: pools.count > 1 ? "Пулы квот моделей (\(pools.count))" : "Пулы квот моделей",
                        lang
                    ))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    Spacer()
                }

                if pools.isEmpty {
                    Text(L10n.t("未连接到模型配额服务", "Not connected to quota service", lang))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                } else if pools.count > 3 {
                    ScrollView {
                        quotaPoolRows(pools)
                    }
                    .frame(maxHeight: 165)
                } else {
                    quotaPoolRows(pools)
                }
            }
        }
    }

    private func quotaPoolRows(_ pools: [QuotaPoolGroup]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(pools) { pool in
                let tint: Color = pool.remainingPercent <= 15 ? .red : (pool.remainingPercent <= 35 ? .orange : .green)
                VStack(alignment: .leading, spacing: 3) {
                    if pool.buckets.count >= 2 {
                        Text(pool.title)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        HStack(spacing: 8) {
                            ForEach(pool.buckets.prefix(2)) { bucket in
                                let bTint: Color = bucket.remainingPercent <= 15 ? .red : (bucket.remainingPercent <= 35 ? .orange : .green)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 3) {
                                        Text(bucket.windowKind.popoverLabel(lang))
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(.secondary)
                                        Text(bucket.shortCountdownText(lang))
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(.tertiary)
                                            .lineLimit(1)
                                        Spacer(minLength: 2)
                                        Text("\(bucket.remainingPercent)%")
                                            .font(.system(size: 10.5, design: .rounded).weight(.bold))
                                            .monospacedDigit()
                                            .foregroundStyle(bTint)
                                    }
                                    PilotLinearBar(fraction: bucket.remainingFraction, tint: bTint, height: 4.5)
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                    } else {
                        HStack(spacing: 6) {
                            Text(pool.title)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(pool.resetCountdownText(lang))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        HStack(spacing: 8) {
                            PilotLinearBar(fraction: pool.remainingFraction, tint: tint, height: 5)
                            Text("\(pool.remainingPercent)%")
                                .font(.system(.caption, design: .rounded).weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(tint)
                                .frame(width: 34, alignment: .trailing)
                        }
                    }
                }
            }
        }
    }

    private var todayUsageBox: some View {
        let today = monitorStore.usageHistory.totalsByPeriod[.today]
        return PilotRecessedBox(padding: 9) {
            HStack {
                Text(L10n.t("今日消耗", "Today's Usage", lang))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(TokenFormatting.compactTokens(today?.totalTokens ?? 0)) · \(TokenFormatting.usd(today?.estimatedCostUSD ?? 0))")
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .monospacedDigit()
            }
        }
    }

    private var pulseTabContent: some View {
        let today = monitorStore.usageHistory.totalsByPeriod[.today]
        let buckets = resolvedTodayHourlyBuckets()
        let maxHourlyTokens = max(1, buckets.map(\.totalTokens).max() ?? 0)
        let currentHour = Calendar.current.component(.hour, from: Date())
        let topModels = Array((monitorStore.usageHistory.modelSummariesByPeriod[.today] ?? []).prefix(3))
        let maxModelTokens = max(1, topModels.first?.totalTokens ?? 0)
        let seriesColors = PilotMorandiPalette.chartSeries(preset: appModel.config.chartPalette, colorScheme: colorScheme)

        let avgTTFT = monitorStore.activeContext?.sessionAvgTTFTSec ?? monitorStore.activeContext?.timeToFirstTokenSec
        let avgTPS = monitorStore.activeContext?.sessionAvgTokensPerSecond ?? monitorStore.activeContext?.tokensPerSecond

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                PilotRecessedBox(padding: 9) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L10n.t(
                            zhHans: "今日 Token / 费用",
                            zhHant: "今日 Token / 費用",
                            en: "Today Tokens / Cost",
                            ru: "Токены / Расход",
                            lang
                        ))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(TokenFormatting.compactTokens(today?.totalTokens ?? 0))
                                .font(.system(.callout, design: .rounded).weight(.bold))
                                .monospacedDigit()
                                .lineLimit(1)
                            Text(TokenFormatting.usd(today?.estimatedCostUSD ?? 0))
                                .font(.system(.caption, design: .rounded).weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(PilotMorandiPalette.kpiCost(preset: appModel.config.chartPalette, colorScheme: colorScheme))
                                .lineLimit(1)
                        }

                        Text(L10n.t(
                            zhHans: "\(today?.requestCount ?? 0) 次请求",
                            zhHant: "\(today?.requestCount ?? 0) 次請求",
                            en: "\(today?.requestCount ?? 0) requests",
                            ru: "\(today?.requestCount ?? 0) запросов",
                            lang
                        ))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                    }
                }

                PilotRecessedBox(padding: 9) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L10n.t(
                            zhHans: "缓存命中 / 节省",
                            zhHant: "快取命中 / 節省",
                            en: "Cache Hit / Saved",
                            ru: "Кэш / Экономия",
                            lang
                        ))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(String(format: "%.1f%%", (today?.cacheHitRate ?? 0) * 100))
                                .font(.system(.callout, design: .rounded).weight(.bold))
                                .monospacedDigit()
                                .lineLimit(1)
                            Text(TokenFormatting.usd(today?.cacheSavingsUSD ?? 0))
                                .font(.system(.caption, design: .rounded).weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(PilotMorandiPalette.kpiCache(preset: appModel.config.chartPalette, colorScheme: colorScheme))
                                .lineLimit(1)
                        }

                        Text(L10n.t(
                            zhHans: "较全价输入节省",
                            zhHant: "較全價輸入節省",
                            en: "Saved vs uncached",
                            ru: "Экономия от кэша",
                            lang
                        ))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                    }
                }
            }

            PilotRecessedBox(padding: 9) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(L10n.t(
                            zhHans: "活跃会话平均速率",
                            zhHant: "活躍工作階段平均速率",
                            en: "Session Avg Speed",
                            ru: "Скорость сессии",
                            lang
                        ))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                        Spacer(minLength: 4)

                        if let ws = maskedWorkspaceName {
                            Text(ws)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.primary.opacity(0.07)))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .frame(maxWidth: 110, alignment: .trailing)
                        }
                    }

                    if let title = maskedSessionTitle {
                        Text(title)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }

                    HStack(spacing: 12) {
                        HStack(spacing: 4) {
                            Text("TTFT")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.tertiary)
                            Text(avgTTFT.map { String(format: "%.2fs", $0) } ?? "--")
                                .font(.system(.caption, design: .rounded).weight(.semibold))
                                .monospacedDigit()
                        }

                        HStack(spacing: 4) {
                            Text("TPS")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.tertiary)
                            Text(avgTPS.map { String(format: "%.1f tok/s", $0) } ?? "--")
                                .font(.system(.caption, design: .rounded).weight(.semibold))
                                .monospacedDigit()
                        }

                        Spacer()
                    }
                }
            }

            PilotRecessedBox(padding: 9) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(L10n.t(
                            zhHans: "今日 24h 节律",
                            zhHant: "今日 24h 節律",
                            en: "Today 24h Rhythm",
                            ru: "Ритм за 24ч",
                            lang
                        ))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        Spacer()
                        if let peak = buckets.max(by: { $0.totalTokens < $1.totalTokens }), peak.totalTokens > 0 {
                            Text(String(format: "%02d:00 · %@", peak.hour, TokenFormatting.compactTokens(peak.totalTokens)))
                                .font(.system(size: 10, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.tertiary)
                        }
                    }

                    HStack(alignment: .bottom, spacing: 2.5) {
                        ForEach(buckets) { bucket in
                            let barHeight: CGFloat = bucket.totalTokens > 0
                                ? max(4, CGFloat(bucket.totalTokens) / CGFloat(maxHourlyTokens) * 32)
                                : 2.5
                            let isCurrent = bucket.hour == currentHour
                            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                .fill(
                                    bucket.totalTokens > 0
                                        ? AnyShapeStyle(PilotMorandiPalette.trendBarGradient(
                                            preset: appModel.config.chartPalette,
                                            colorScheme: colorScheme,
                                            isHighlighted: isCurrent
                                        ))
                                        : AnyShapeStyle(Color.primary.opacity(isCurrent ? 0.22 : 0.08))
                                )
                                .frame(maxWidth: .infinity)
                                .frame(height: barHeight)
                                .help(String(
                                    format: "%02d:00 · %@ · %@",
                                    bucket.hour,
                                    TokenFormatting.compactTokens(bucket.totalTokens),
                                    TokenFormatting.usd(bucket.estimatedCostUSD)
                                ))
                        }
                    }
                    .frame(height: 34, alignment: .bottom)

                    HStack {
                        Text("00")
                        Spacer()
                        Text("06")
                        Spacer()
                        Text("12")
                        Spacer()
                        Text("18")
                        Spacer()
                        Text("23")
                    }
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.tertiary)
                }
            }

            PilotRecessedBox(padding: 9) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.t(
                        zhHans: "今日 Top 3 模型",
                        zhHant: "今日 Top 3 模型",
                        en: "Top 3 Models Today",
                        ru: "Топ-3 моделей сегодня",
                        lang
                    ))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                    if topModels.isEmpty {
                        Text(L10n.t(
                            zhHans: "今日暂无模型调用记录",
                            zhHant: "今日暫無模型呼叫記錄",
                            en: "No model usage recorded today",
                            ru: "Сегодня нет вызовов моделей",
                            lang
                        ))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    } else {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(Array(topModels.enumerated()), id: \.element.id) { index, model in
                                let barColor = seriesColors[index % seriesColors.count]
                                let fraction = Double(model.totalTokens) / Double(maxModelTokens)
                                VStack(alignment: .leading, spacing: 2.5) {
                                    HStack(spacing: 5) {
                                        Circle()
                                            .fill(barColor)
                                            .frame(width: 6, height: 6)
                                        Text(model.displayName)
                                            .font(.caption2.weight(.medium))
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                        Spacer(minLength: 4)
                                        Text(TokenFormatting.compactTokens(model.totalTokens))
                                            .font(.system(size: 10.5, design: .rounded).weight(.semibold))
                                            .monospacedDigit()
                                        Text(TokenFormatting.usd(model.estimatedCostUSD))
                                            .font(.system(size: 10, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                    PilotLinearBar(fraction: fraction, tint: barColor, height: 4)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func resolvedTodayHourlyBuckets() -> [HourlyUsageBucket] {
        let precomputed = monitorStore.usageHistory.hourlyBucketsByPeriod[.today] ?? []
        if precomputed.count == 24 {
            return precomputed
        }

        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = .current
        df.dateFormat = "yyyy-MM-dd"
        let todayKey = df.string(from: Date())

        var byHour: [Int: HourlyUsageBucket] = [:]
        for row in monitorStore.usageHistory.cachedRows where row.dateKey == todayKey {
            let hour = max(0, min(23, row.hourOfDay))
            var bucket = byHour[hour] ?? HourlyUsageBucket(hour: hour)
            bucket.inputTokens += row.inputTokens
            bucket.cacheReadTokens += row.cacheReadTokens
            bucket.outputTokens += row.outputTokens
            bucket.requestCount += row.requestCount
            bucket.estimatedCostUSD += row.estimatedCostUSD
            bucket.cacheSavingsUSD += row.cacheSavingsUSD
            byHour[hour] = bucket
        }

        return (0..<24).map { hour in
            byHour[hour] ?? HourlyUsageBucket(hour: hour)
        }
    }

    private var actionsRow: some View {
        HStack(spacing: 8) {
            Button(L10n.t("打开主窗口", "Open Window", lang)) {
                onClosePopover()
                onOpenMainWindow()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

            Button(L10n.t("启动 Pilot", "Launch Pilot", lang)) {
                onClosePopover()
                appModel.launchExistingRuntimeOnly()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(appModel.isAnyOperationBusy || antigravityUpdateStore.state.isBusy || geminiUpdateStore.state.isBusy)

            Spacer()

            Button(L10n.t("退出", "Quit", lang)) {
                onQuit()
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .foregroundStyle(.secondary)
        }
        .padding(.top, 2)
    }
}
