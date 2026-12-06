import AppKit
import SwiftUI

private enum StepFilterMode: String, CaseIterable, Identifiable {
    case all
    case anomalyOrRetry
    case lowCache
    case over200k

    var id: String { rawValue }

    func localizedTitle(_ lang: AppLanguage) -> String {
        switch self {
        case .all:
            return L10n.t(zhHans: "全部", zhHant: "全部", en: "All", ru: "Все", lang)
        case .anomalyOrRetry:
            return L10n.t(zhHans: "异常/重试", zhHant: "異常/重試", en: "Anomaly/Retry", ru: "Сбои/Повт.", lang)
        case .lowCache:
            return L10n.t(zhHans: "低缓存 <50%", zhHant: "低快取 <50%", en: "Low Cache <50%", ru: "Кэш <50%", lang)
        case .over200k:
            return ">200K"
        }
    }

    func matches(_ step: SessionStepItem) -> Bool {
        switch self {
        case .all:
            return true
        case .anomalyOrRetry:
            return step.anomalyKind != nil || step.retryCount > 0
        case .lowCache:
            guard step.activeContextTokens > 0 else { return false }
            return (Double(step.cacheReadTokens) / Double(step.activeContextTokens)) < 0.50
        case .over200k:
            return step.activeContextTokens > 200_000
        }
    }
}

struct MonitorDashboardView: View {
    @Environment(\.appLanguage) private var lang
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.chartPalette) private var chartPalettePreset
    @Environment(\.privacyMaskEnabled) private var envPrivacyMaskEnabled
    @ObservedObject var appModel: AppModel
    @ObservedObject var monitorStore: MonitorStore

    @State private var expandedPoolIds: Set<String> = []
    @State private var isBreakdownExpanded = true
    @State private var isModelTracesExpanded = false
    @State private var isStepsExpanded = false
    @State private var showAllSteps = false
    @State private var stepFilterMode: StepFilterMode = .all

    private var isPrivacyMasked: Bool {
        appModel.config.privacyMaskEnabled || envPrivacyMaskEnabled
    }

    var body: some View {
        GeometryReader { viewport in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let err = monitorStore.lastLiveError {
                        headerStrip
                        PilotCard(padding: 11, accentTint: .orange) {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange)
                                Text(L10n.t(
                                    zhHans: "本地监控刷新异常：\(err)",
                                    zhHant: "本機監控重新整理異常：\(err)",
                                    en: "Local monitor refresh error: \(err)",
                                    ru: "Ошибка обновления монитора: \(err)",
                                    lang
                                ))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    if monitorStore.liveHub == nil {
                        if monitorStore.lastLiveError == nil {
                            headerStrip
                        }
                        emptyRunningState
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            if monitorStore.lastLiveError == nil {
                                headerStrip
                                    .padding(.bottom, 10)
                            }
                            contextCard
                            Spacer(minLength: 12)
                            quotaSection
                        }
                        .frame(
                            minHeight: monitorStore.lastLiveError == nil
                                ? max(0, viewport.size.height - 22)
                                : nil,
                            alignment: .top
                        )

                        if let ctx = monitorStore.activeContext, !ctx.recentSteps.isEmpty {
                            stepsCard(ctx)
                        }
                    }
                }
                .padding(.horizontal, 22)
                .padding(.top, 10)
                .padding(.bottom, 12)
            }
        }
    }

    private var headerStrip: some View {
        HStack(spacing: 8) {
            if let hub = monitorStore.liveHub {
                let ver = hub.lsVersion ?? L10n.t("未知", "Unknown", lang)
                PilotStatusPill(
                    text: L10n.t(
                        zhHans: "已连接 LS v\(ver) · PID \(hub.pid)",
                        zhHant: "已連線 LS v\(ver) · PID \(hub.pid)",
                        en: "Connected LS v\(ver) · PID \(hub.pid)",
                        ru: "Подключён LS v\(ver) · PID \(hub.pid)",
                        lang
                    ),
                    color: .green,
                    showDot: true
                )
                if monitorStore.activeRunningSessionCount > 0 {
                    let count = monitorStore.activeRunningSessionCount
                    PilotStatusPill(
                        text: L10n.t(
                            zhHans: "\(count) 运行中",
                            zhHant: "\(count) 執行中",
                            en: "\(count) running",
                            ru: "\(count) активн.",
                            lang
                        ),
                        color: .teal,
                        showDot: true
                    )
                }
            } else {
                PilotStatusPill(
                    text: L10n.t("未检测到运行中的 Antigravity", "Antigravity is not running", lang),
                    color: .secondary,
                    showDot: false,
                    systemImage: "moon.zzz"
                )
            }

            Spacer()

            if let profile = monitorStore.userProfile, !profile.email.isEmpty {
                let displayEmail = isPrivacyMasked ? PrivacyMasker.maskEmail(profile.email) : profile.email
                PilotStatusPill(
                    text: "\(displayEmail) · \(profile.tierName)",
                    color: .teal,
                    showDot: false
                )
                .contextMenu {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(profile.email, forType: .string)
                    } label: {
                        Label(
                            L10n.t(
                                zhHans: "复制原始邮箱",
                                zhHant: "複製原始信箱",
                                en: "Copy Unmasked Email",
                                ru: "Скопировать email",
                                lang
                            ),
                            systemImage: "doc.on.doc"
                        )
                    }
                }
            }

            PilotPrivacyToggleButton(
                scope: .monitor,
                isPrivacyMasked: isPrivacyMasked
            ) {
                appModel.config.privacyMaskEnabled.toggle()
                appModel.savePreferencesOnly()
            }

            Button {
                monitorStore.refreshLive(force: true)
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11.5, weight: .medium))
                    .applyPulseSymbolEffect(monitorStore.isRefreshingLive)
            }
            .buttonStyle(PilotSubtleButtonStyle(size: .icon))
            .help(L10n.t("刷新实时监控", "Refresh live monitor", lang))
        }
    }

    private var emptyRunningState: some View {
        PilotCard(padding: 28, accentTint: .teal) {
            VStack(spacing: 14) {
                Image(systemName: "sparkles.tv")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(.teal)
                    .frame(width: 60, height: 60)
                    .background(Color.teal.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))

                Text(L10n.t("Antigravity 当前未运行", "Antigravity Is Not Running", lang))
                    .font(.headline)

                Text(L10n.t(
                    "启动 Antigravity（或 Pilot 代理副本）后，这里将自动读取 ~/.gemini/antigravity/daemon/ 并直连本地回环服务展示上下文窗口与模型配额。",
                    "After launching Antigravity (or Pilot runtime), this view reads ~/.gemini/antigravity/daemon/ and connects to the local loopback service to show live context & model quotas.",
                    lang
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)

                Button {
                    appModel.launchExistingRuntimeOnly()
                } label: {
                    Label(L10n.t("启动 Antigravity Pilot", "Launch Antigravity Pilot", lang), systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        }
    }

    private func sessionPickerTitle(_ session: SessionSummary) -> String {
        let runningDot = session.isRunning ? "● " : ""
        let displayTitle = isPrivacyMasked ? PrivacyMasker.maskSessionTitle(session.title) : session.title
        if session.isSubagent {
            let role = session.agentRole ?? L10n.t(zhHans: "子代理", zhHant: "子代理", en: "Subagent", ru: "Субагент", lang)
            let isShortFallback = session.title.caseInsensitiveCompare(String(session.id.prefix(8))) == .orderedSame
            if isShortFallback && session.agentRole != nil {
                return "\(runningDot)↳ \(role)"
            }
            return "\(runningDot)↳ [\(role)] \(displayTitle)"
        }
        if let ws = session.workspaceName, !ws.isEmpty {
            let displayWs = isPrivacyMasked ? PrivacyMasker.maskProject(ws) : ws
            return "\(runningDot)[\(displayWs)] \(displayTitle)"
        }
        return "\(runningDot)\(displayTitle)"
    }

    private var contextCard: some View {
        PilotCard(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Label(L10n.t("当前会话上下文", "Active Session Context", lang), systemImage: "cpu")
                        .font(.subheadline.weight(.semibold))
                    if let ctx = monitorStore.activeContext, ctx.compactionCount > 0 {
                        PilotStatusPill(
                            text: L10n.t(
                                zhHans: "压缩 ×\(ctx.compactionCount)",
                                zhHant: "壓縮 ×\(ctx.compactionCount)",
                                en: "Compact ×\(ctx.compactionCount)",
                                ru: "Сжатие ×\(ctx.compactionCount)",
                                lang
                            ),
                            color: .purple,
                            showDot: false
                        )
                    }
                    Spacer()
                    if !monitorStore.sessions.isEmpty {
                        let topSessions = Array(monitorStore.sessions.prefix(16))
                        let displayedSessions: [SessionSummary] = {
                            if let pinnedId = monitorStore.pinnedCascadeId,
                               !topSessions.contains(where: { $0.id == pinnedId }),
                               let extra = monitorStore.sessions.first(where: { $0.id == pinnedId }) {
                                return topSessions + [extra]
                            }
                            return topSessions
                        }()
                        let autoTitle: String = {
                            let base = L10n.t("自动（最新会话）", "Auto (Latest)", lang)
                            if let first = monitorStore.sessions.first {
                                let firstTitle = isPrivacyMasked ? PrivacyMasker.maskSessionTitle(first.title) : first.title
                                return "\(base) · \(firstTitle)"
                            }
                            return base
                        }()
                        let validPinnedSelection = monitorStore.pinnedCascadeId.flatMap { pid in
                            displayedSessions.contains(where: { $0.id == pid }) ? pid : nil
                        } ?? ""
                        Picker(
                            "",
                            selection: Binding(
                                get: { validPinnedSelection },
                                set: { monitorStore.selectSession($0.isEmpty ? nil : $0) }
                            )
                        ) {
                            Text(autoTitle).tag("")
                            ForEach(displayedSessions) { session in
                                Text(sessionPickerTitle(session)).tag(session.id)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 280)
                    }
                }

                if let ctx = monitorStore.activeContext {
                    let displayContextTitle = isPrivacyMasked ? PrivacyMasker.maskSessionTitle(ctx.title) : ctx.title
                    HStack(spacing: 16) {
                        PilotRingGauge(
                            fraction: ctx.usageFraction,
                            tint: contextTint(ctx.usageFraction),
                            size: 54,
                            lineWidth: 5.5
                        )

                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(ctx.modelDisplayName)
                                    .font(.callout.weight(.semibold))
                                    .help(displayContextTitle)
                                Spacer()
                                Text("\(TokenFormatting.compactTokens(ctx.activeContextTokens)) / \(TokenFormatting.compactTokens(ctx.contextLimitTokens))")
                                    .font(.system(.callout, design: .rounded).weight(.semibold))
                                    .monospacedDigit()
                                    .contentTransition(.numericText())
                            }

                            GeometryReader { geo in
                                let limit = max(1, ctx.contextLimitTokens)
                                let cacheW = geo.size.width * min(1, Double(ctx.cacheReadTokens) / Double(limit))
                                let inputW = geo.size.width * min(1 - min(1, Double(ctx.cacheReadTokens) / Double(limit)), Double(ctx.inputTokens) / Double(limit))
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(Color.primary.opacity(0.08))
                                        .frame(height: 8)
                                    HStack(spacing: 1.5) {
                                        if cacheW > 0 {
                                            Rectangle()
                                                .fill(Color.accentColor.opacity(0.75))
                                                .frame(width: cacheW)
                                        }
                                        if inputW > 0 {
                                            Rectangle()
                                                .fill(Color.orange)
                                                .frame(width: inputW)
                                        }
                                    }
                                    .frame(height: 8)
                                    .clipShape(Capsule())

                                    if ctx.contextLimitTokens > 200_000 {
                                        let ratio = CGFloat(200_000) / CGFloat(ctx.contextLimitTokens)
                                        let markerX = min(max(0, geo.size.width * ratio), max(0, geo.size.width - 1))
                                        Color.clear
                                            .frame(width: 9, height: 12)
                                            .overlay(
                                                Rectangle()
                                                    .fill(Color.primary.opacity(0.65))
                                                    .frame(width: 1, height: 12)
                                            )
                                            .offset(x: markerX - 4)
                                            .help(L10n.t(
                                                zhHans: "200K 长上下文阶梯计价分界线（超过 200K 后部分模型触发高阶费率，可用 /compact 压缩）",
                                                zhHant: "200K 長上下文階梯計價分界線（超過 200K 後部分模型觸發高階費率，可用 /compact 壓縮）",
                                                en: "200K long-context tiered pricing line (higher rates may apply above 200K; use /compact)",
                                                ru: "Порог 200K длинного контекста (выше возможен повышенный тариф; используйте /compact)",
                                                lang
                                            ))
                                    }
                                }
                            }
                            .frame(height: 12)

                            HStack(spacing: 12) {
                                legendDot(
                                    color: Color.accentColor.opacity(0.75),
                                    text: L10n.t(
                                        zhHans: "缓存命中 \(TokenFormatting.compactTokens(ctx.cacheReadTokens))",
                                        zhHant: "快取命中 \(TokenFormatting.compactTokens(ctx.cacheReadTokens))",
                                        en: "Cached \(TokenFormatting.compactTokens(ctx.cacheReadTokens))",
                                        ru: "Кэш \(TokenFormatting.compactTokens(ctx.cacheReadTokens))",
                                        lang
                                    )
                                )
                                legendDot(
                                    color: .orange,
                                    text: L10n.t(
                                        zhHans: "新增输入 \(TokenFormatting.compactTokens(ctx.inputTokens))",
                                        zhHant: "新增輸入 \(TokenFormatting.compactTokens(ctx.inputTokens))",
                                        en: "New In \(TokenFormatting.compactTokens(ctx.inputTokens))",
                                        ru: "Вход \(TokenFormatting.compactTokens(ctx.inputTokens))",
                                        lang
                                    )
                                )
                                legendDot(
                                    color: .green,
                                    text: L10n.t(
                                        zhHans: "输出 \(TokenFormatting.compactTokens(ctx.outputTokens))",
                                        zhHant: "輸出 \(TokenFormatting.compactTokens(ctx.outputTokens))",
                                        en: "Output \(TokenFormatting.compactTokens(ctx.outputTokens))",
                                        ru: "Выход \(TokenFormatting.compactTokens(ctx.outputTokens))",
                                        lang
                                    )
                                )
                            }
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }
                    }

                    Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                        GridRow {
                            compactMetricTile(
                                title: L10n.t("缓存命中率", "Cache Hit Rate", lang),
                                value: "\(Int((ctx.cacheHitRatio * 100).rounded()))%",
                                subtitle: L10n.t(
                                    zhHans: "思/答 \(TokenFormatting.compactTokensShort(ctx.thinkingOutputTokens))/\(TokenFormatting.compactTokensShort(ctx.responseOutputTokens))",
                                    zhHant: "思/答 \(TokenFormatting.compactTokensShort(ctx.thinkingOutputTokens))/\(TokenFormatting.compactTokensShort(ctx.responseOutputTokens))",
                                    en: "Thk/Rep \(TokenFormatting.compactTokensShort(ctx.thinkingOutputTokens))/\(TokenFormatting.compactTokensShort(ctx.responseOutputTokens))",
                                    ru: "Мыс/Отв \(TokenFormatting.compactTokensShort(ctx.thinkingOutputTokens))/\(TokenFormatting.compactTokensShort(ctx.responseOutputTokens))",
                                    lang
                                )
                            )
                            compactMetricTile(
                                title: L10n.t("首字延迟 (TTFT)", "TTFT", lang),
                                value: ctx.timeToFirstTokenSec.map { String(format: "%.2f s", $0) } ?? "--",
                                subtitle: ctx.sessionAvgTTFTSec.map {
                                    L10n.t(
                                        zhHans: String(format: "均 %.2f s", $0),
                                        zhHant: String(format: "均 %.2f s", $0),
                                        en: String(format: "Avg %.2f s", $0),
                                        ru: String(format: "Ср. %.2f s", $0),
                                        lang
                                    )
                                }
                            )
                            compactMetricTile(
                                title: L10n.t("输出速度", "Output Speed", lang),
                                value: ctx.tokensPerSecond.map { String(format: "%.1f tok/s", $0) } ?? "--",
                                subtitle: ctx.sessionAvgTokensPerSecond.map {
                                    L10n.t(
                                        zhHans: String(format: "均 %.1f t/s", $0),
                                        zhHant: String(format: "均 %.1f t/s", $0),
                                        en: String(format: "Avg %.1f t/s", $0),
                                        ru: String(format: "Ср. %.1f t/s", $0),
                                        lang
                                    )
                                }
                            )
                            compactMetricTile(
                                title: L10n.t(zhHans: "本会话费用", zhHant: "本工作階段費用", en: "Session Cost", ru: "Цена сессии", lang),
                                value: TokenFormatting.usd(ctx.sessionTotalCostUSD),
                                subtitle: L10n.t(
                                    zhHans: "共 \(ctx.sessionStepCount) 步",
                                    zhHant: "共 \(ctx.sessionStepCount) 步",
                                    en: "\(ctx.sessionStepCount) steps",
                                    ru: "\(ctx.sessionStepCount) шаг.",
                                    lang
                                )
                            )
                        }
                    }

                    if !ctx.contextBreakdown.isEmpty {
                        contextBreakdownSection(ctx.contextBreakdown)
                    }
                    if ctx.modelTraces.count >= 2 {
                        modelTracesSection(ctx.modelTraces)
                    }
                } else {
                    Text(L10n.t("当前选定会话暂无模型调用记录。", "No model usage recorded in the selected session.", lang))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                }
            }
        }
    }

    private func contextBreakdownSection(_ items: [ContextBreakdownItem]) -> some View {
        let palette = PilotMorandiPalette.contextBreakdownColors(preset: chartPalettePreset, colorScheme: colorScheme)
        let topSummary = items.prefix(3).map { item in
            "\(item.category.localizedTitle(lang)) \(Int((item.fraction * 100).rounded()))%"
        }.joined(separator: " · ")

        return VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                HStack(spacing: 1) {
                    ForEach(items) { item in
                        let w = max(2, geo.size.width * item.fraction)
                        Rectangle()
                            .fill(palette[item.category.colorIndex % palette.count])
                            .frame(width: w)
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 6)

            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    isBreakdownExpanded.toggle()
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: isBreakdownExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                    Text(L10n.t(
                        zhHans: "上下文构成",
                        zhHant: "上下文構成",
                        en: "Context Breakdown",
                        ru: "Состав контекста",
                        lang
                    ))
                    .font(.caption2.weight(.semibold))
                    if !isBreakdownExpanded && !topSummary.isEmpty {
                        Text("· \(topSummary)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

            if isBreakdownExpanded {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 12),
                        GridItem(.flexible(), spacing: 12),
                        GridItem(.flexible(), spacing: 12)
                    ],
                    spacing: 3.5
                ) {
                    ForEach(items) { item in
                        HStack(spacing: 5) {
                            Circle()
                                .fill(palette[item.category.colorIndex % palette.count])
                                .frame(width: 6, height: 6)
                            Text(item.category.localizedTitle(lang))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.88)
                            Spacer(minLength: 3)
                            Text("\(TokenFormatting.compactTokens(item.tokens)) · \(Int((item.fraction * 100).rounded()))%")
                                .font(.system(.caption2, design: .rounded).weight(.medium))
                                .monospacedDigit()
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                }
                .padding(.top, 1)
            }
        }
        .padding(.top, 0)
    }

    private func modelTracesSection(_ traces: [SessionModelUsageTrace]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        isModelTracesExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isModelTracesExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                        Text(L10n.t(
                            zhHans: "曾用模型 (\(traces.count))",
                            zhHant: "曾用模型 (\(traces.count))",
                            en: "Models Used (\(traces.count))",
                            ru: "Модели (\(traces.count))",
                            lang
                        ))
                        .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(traces) { trace in
                            let peakStr = TokenFormatting.compactTokensShort(trace.peakContextTokens)
                            let chipText = L10n.t(
                                zhHans: "\(trace.modelDisplayName) (\(trace.stepCount)步·峰\(peakStr))",
                                zhHant: "\(trace.modelDisplayName) (\(trace.stepCount)步·峰\(peakStr))",
                                en: "\(trace.modelDisplayName) (\(trace.stepCount)·pk \(peakStr))",
                                ru: "\(trace.modelDisplayName) (\(trace.stepCount)·пик \(peakStr))",
                                lang
                            )
                            Text(chipText)
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.primary.opacity(0.06)))
                                .lineLimit(1)
                        }
                    }
                }
            }

            if isModelTracesExpanded {
                PilotRecessedBox(padding: 8) {
                    VStack(spacing: 4) {
                        ForEach(traces) { trace in
                            HStack(spacing: 8) {
                                Text(trace.modelDisplayName)
                                    .font(.caption2.weight(.medium))
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                Text(L10n.t(
                                    zhHans: "\(trace.stepCount) 步",
                                    zhHant: "\(trace.stepCount) 步",
                                    en: "\(trace.stepCount) steps",
                                    ru: "\(trace.stepCount) шаг.",
                                    lang
                                ))
                                .font(.system(.caption2, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 56, alignment: .trailing)

                                Text(L10n.t(
                                    zhHans: "峰 \(TokenFormatting.compactTokensShort(trace.peakContextTokens))",
                                    zhHant: "峰 \(TokenFormatting.compactTokensShort(trace.peakContextTokens))",
                                    en: "Peak \(TokenFormatting.compactTokensShort(trace.peakContextTokens))",
                                    ru: "Пик \(TokenFormatting.compactTokensShort(trace.peakContextTokens))",
                                    lang
                                ))
                                .font(.system(.caption2, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 76, alignment: .trailing)

                                Text(TokenFormatting.usd(trace.estimatedCostUSD))
                                    .font(.system(.caption2, design: .rounded).weight(.semibold))
                                    .monospacedDigit()
                                    .frame(width: 56, alignment: .trailing)
                            }
                        }
                    }
                }
            }
        }
        .padding(.top, 0)
    }

    private func compactMetricTile(title: String, value: String, subtitle: String? = nil) -> some View {
        PilotRecessedBox(padding: 5) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(value)
                    .font(.system(.callout, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
        }
    }

    private func legendDot(color: Color, text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text)
        }
    }

    private func contextTint(_ fraction: Double) -> Color {
        if fraction >= 0.85 { return .red }
        if fraction >= 0.65 { return .orange }
        return .accentColor
    }

    private var quotaSection: some View {
        PilotCard(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(
                        L10n.t(
                            zhHans: "模型共享配额池（\(monitorStore.quotaPools.count) 组）",
                            zhHant: "模型共享配額池（\(monitorStore.quotaPools.count) 組）",
                            en: "Shared Model Quota Pools (\(monitorStore.quotaPools.count))",
                            ru: "Пулы квот моделей (\(monitorStore.quotaPools.count))",
                            lang
                        ),
                        systemImage: "square.stack.3d.up"
                    )
                    .font(.subheadline.weight(.semibold))
                    Spacer()
                }

                if monitorStore.quotaPools.isEmpty {
                    Text(L10n.t("暂未获取到模型配额信息。", "No model quota information available yet.", lang))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                } else {
                    VStack(spacing: 7) {
                        ForEach(monitorStore.quotaPools) { pool in
                            quotaPoolCard(pool)
                        }
                    }
                }
            }
        }
    }

    private func quotaPoolCard(_ pool: QuotaPoolGroup) -> some View {
        let isExpanded = expandedPoolIds.contains(pool.id)
        let tint: Color = pool.remainingPercent <= 15 ? .red : (pool.remainingPercent <= 35 ? .orange : .green)

        return PilotRecessedBox(padding: 9) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(pool.title)
                        .font(.callout.weight(.medium))
                    Spacer()
                    if pool.buckets.count < 2 {
                        Text(pool.resetCountdownText(lang))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("\(pool.remainingPercent)%")
                            .font(.system(.callout, design: .rounded).weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(tint)
                            .frame(width: 44, alignment: .trailing)
                    } else if pool.models.count > 1 {
                        Button {
                            if isExpanded {
                                expandedPoolIds.remove(pool.id)
                            } else {
                                expandedPoolIds.insert(pool.id)
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(L10n.t(
                                    zhHans: "包含 \(pool.models.count) 个模型档位",
                                    zhHant: "包含 \(pool.models.count) 個模型檔位",
                                    en: "Includes \(pool.models.count) model tiers",
                                    ru: "Моделей в пуле: \(pool.models.count)",
                                    lang
                                ))
                                .font(.caption2)
                                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                                    .font(.caption2)
                            }
                            .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if pool.buckets.count >= 2 {
                    HStack(spacing: 12) {
                        ForEach(pool.buckets.prefix(2)) { bucket in
                            let bTint: Color = bucket.remainingPercent <= 15 ? .red : (bucket.remainingPercent <= 35 ? .orange : .green)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 4) {
                                    Text(bucket.windowKind.shortLabel(lang))
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    Spacer(minLength: 4)
                                    Text(bucket.shortCountdownText(lang))
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                        .lineLimit(1)
                                    Text("\(bucket.remainingPercent)%")
                                        .font(.system(.caption, design: .rounded).weight(.bold))
                                        .monospacedDigit()
                                        .foregroundStyle(bTint)
                                }
                                PilotLinearBar(fraction: bucket.remainingFraction, tint: bTint, height: 6)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                } else {
                    PilotLinearBar(fraction: pool.remainingFraction, tint: tint, height: 6.5)
                }

                if pool.buckets.count < 2 && pool.models.count > 1 {
                    Button {
                        if isExpanded {
                            expandedPoolIds.remove(pool.id)
                        } else {
                            expandedPoolIds.insert(pool.id)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                                .font(.caption2)
                            Text(L10n.t(
                                zhHans: "包含 \(pool.models.count) 个模型档位",
                                zhHant: "包含 \(pool.models.count) 個模型檔位",
                                en: "Includes \(pool.models.count) model tiers",
                                ru: "Моделей в пуле: \(pool.models.count)",
                                lang
                            ))
                                .font(.caption2)
                        }
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                if isExpanded && pool.models.count > 1 {
                    Text(pool.models.map(\.label).joined(separator: " · "))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func stepsCard(_ ctx: SessionContextSnapshot) -> some View {
        let filteredSteps = ctx.recentSteps.filter { stepFilterMode.matches($0) }
        let visibleSteps = showAllSteps ? filteredSteps : Array(filteredSteps.prefix(20))
        let avgText = ctx.sessionAvgTokensPerSecond.map { String(format: "%.1f tok/s", $0) } ?? "--"

        return PilotCard(padding: 13) {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        isStepsExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isStepsExpanded ? "chevron.down" : "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Label(
                            L10n.t(
                                zhHans: "调用步骤明细（\(ctx.sessionStepCount) 步 · 均速 \(avgText) · \(TokenFormatting.usd(ctx.sessionTotalCostUSD))）",
                                zhHant: "呼叫步驟明細（\(ctx.sessionStepCount) 步 · 均速 \(avgText) · \(TokenFormatting.usd(ctx.sessionTotalCostUSD))）",
                                en: "Step Details (\(ctx.sessionStepCount) steps · Avg \(avgText) · \(TokenFormatting.usd(ctx.sessionTotalCostUSD)))",
                                ru: "Шаги вызовов (\(ctx.sessionStepCount) · Ср. \(avgText) · \(TokenFormatting.usd(ctx.sessionTotalCostUSD)))",
                                lang
                            ),
                            systemImage: "list.bullet.rectangle"
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)

                        Spacer()

                        if ctx.anomalyStepCount > 0 {
                            PilotStatusPill(
                                text: L10n.t(
                                    zhHans: "\(ctx.anomalyStepCount) 异常",
                                    zhHant: "\(ctx.anomalyStepCount) 異常",
                                    en: "\(ctx.anomalyStepCount) anomaly",
                                    ru: "\(ctx.anomalyStepCount) сбоев",
                                    lang
                                ),
                                color: .orange,
                                showDot: false
                            )
                        }
                    }
                }
                .buttonStyle(.plain)

                if isStepsExpanded {
                    HStack(spacing: 6) {
                        ForEach(StepFilterMode.allCases) { mode in
                            let matchCount = ctx.recentSteps.filter { mode.matches($0) }.count
                            let isSelected = stepFilterMode == mode
                            Button {
                                stepFilterMode = mode
                                showAllSteps = false
                            } label: {
                                Text("\(mode.localizedTitle(lang)) (\(matchCount))")
                                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(
                                        Capsule().fill(isSelected ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.05))
                                    )
                                    .overlay(
                                        Capsule().strokeBorder(
                                            isSelected ? Color.accentColor.opacity(0.35) : Color.primary.opacity(0.08),
                                            lineWidth: 0.75
                                        )
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                    }

                    VStack(spacing: 4) {
                        HStack(spacing: 6) {
                            Text("#").frame(width: 28, alignment: .leading)
                            Text(L10n.t("模型", "Model", lang)).frame(maxWidth: .infinity, alignment: .leading)
                            Text(L10n.t(zhHans: "上下文", zhHant: "上下文", en: "Context", ru: "Контекст", lang)).frame(width: 62, alignment: .trailing)
                            Text(L10n.t(zhHans: "输出", zhHant: "輸出", en: "Output", ru: "Выход", lang)).frame(width: 56, alignment: .trailing)
                            Text(L10n.t(zhHans: "TTFT / 速率", zhHant: "TTFT / 速率", en: "TTFT / TPS", ru: "TTFT / Скор.", lang)).frame(width: 96, alignment: .trailing)
                            Text(L10n.t(zhHans: "费用", zhHant: "費用", en: "Cost", ru: "Цена", lang)).frame(width: 54, alignment: .trailing)
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 6)

                        Divider()

                        if visibleSteps.isEmpty {
                            Text(L10n.t(
                                zhHans: "当前筛选条件下暂无匹配步骤。",
                                zhHant: "目前篩選條件下暫無相符步驟。",
                                en: "No steps match the selected filter.",
                                ru: "Нет шагов по выбранному фильтру.",
                                lang
                            ))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 8)
                        } else {
                            ForEach(visibleSteps) { step in
                                stepRow(step)
                            }
                        }

                        if filteredSteps.count > 20 && !showAllSteps {
                            Button {
                                showAllSteps = true
                            } label: {
                                Text(L10n.t(
                                    zhHans: "显示全部 \(filteredSteps.count) 步",
                                    zhHant: "顯示全部 \(filteredSteps.count) 步",
                                    en: "Show all \(filteredSteps.count) steps",
                                    ru: "Показать все \(filteredSteps.count) шагов",
                                    lang
                                ))
                                .font(.caption2)
                                .foregroundStyle(Color.accentColor)
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 4)
                        }
                    }
                }
            }
        }
    }

    private func stepRow(_ step: SessionStepItem) -> some View {
        let stripColor: Color = step.anomalyKind != nil ? .orange : (step.isCompactionStep ? .purple : .clear)
        let ttftStr = step.timeToFirstTokenSec.map { String(format: "%.1fs", $0) } ?? "--"
        let tpsStr = step.tokensPerSecond.map { String(format: "%.0f", $0) } ?? "--"

        return HStack(spacing: 6) {
            Rectangle()
                .fill(stripColor)
                .frame(width: 2.5, height: 16)
                .clipShape(Capsule())

            Text("\(step.stepNumber)")
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 24, alignment: .leading)

            HStack(spacing: 4) {
                Text(step.modelDisplayName)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                if step.isCompactionStep {
                    Text(L10n.t(zhHans: "压缩", zhHant: "壓縮", en: "Compact", ru: "Сжатие", lang))
                        .font(.system(size: 9, weight: .semibold))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.purple.opacity(0.14))
                        .foregroundStyle(.purple)
                        .clipShape(Capsule())
                }
                if let kind = step.anomalyKind {
                    Text(kind.localizedLabel(lang))
                        .font(.system(size: 9, weight: .semibold))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.orange.opacity(0.16))
                        .foregroundStyle(.orange)
                        .clipShape(Capsule())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(TokenFormatting.compactTokens(step.activeContextTokens))
                .font(.system(.caption2, design: .rounded))
                .monospacedDigit()
                .frame(width: 62, alignment: .trailing)

            Text(TokenFormatting.compactTokens(step.outputTokens))
                .font(.system(.caption2, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 56, alignment: .trailing)

            Text("\(ttftStr) · \(tpsStr)/s")
                .font(.system(.caption2, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 96, alignment: .trailing)

            Text(TokenFormatting.usd(step.estimatedCostUSD))
                .font(.system(.caption2, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .frame(width: 54, alignment: .trailing)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 3)
        .background(
            step.anomalyKind != nil
                ? Color.orange.opacity(0.06)
                : (step.isCompactionStep ? Color.purple.opacity(0.05) : Color.clear)
        )
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .help(step.anomalyExcerpt ?? "")
    }
}
