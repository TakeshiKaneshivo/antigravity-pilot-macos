import AppKit
import SwiftUI
import UniformTypeIdentifiers

private enum AccountsSubTab: String, CaseIterable, Identifiable {
    case accounts
    case daemon

    var id: String { rawValue }
}

private enum AccountFilterKind: String, CaseIterable, Identifiable {
    case all
    case ok
    case low

    var id: String { rawValue }
}

private enum AccountSortKind: String, CaseIterable, Identifiable {
    case activeFirst
    case geminiDesc
    case claudeDesc

    var id: String { rawValue }
}

private enum AddAccountSheetTab: String, CaseIterable, Identifiable {
    case oauth
    case refreshToken
    case backup

    var id: String { rawValue }
}

struct AccountsView: View {
    @Environment(\.appLanguage) private var lang
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.privacyMaskEnabled) private var envPrivacyMaskEnabled
    @ObservedObject var appModel: AppModel
    @ObservedObject var accountStore: AccountStore

    @State private var subTab: AccountsSubTab = .accounts
    @State private var selectedHost: AccountTargetHost = .app
    @State private var filterKind: AccountFilterKind = .all
    @State private var sortKind: AccountSortKind = .activeFirst
    @State private var searchQuery: String = ""
    @State private var showAddSheet = false
    @State private var pendingDeleteAccount: ManagedAccount?

    private var isPrivacyMasked: Bool {
        appModel.config.privacyMaskEnabled || envPrivacyMaskEnabled
    }

    private var filteredAccounts: [ManagedAccount] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = accountStore.accounts.filter { acc in
            switch filterKind {
            case .all: break
            case .ok:
                if !acc.isHealthyReady { return false }
            case .low:
                if !acc.isLowQuotaWarning && !acc.disabled && acc.quota?.isForbidden != true { return false }
            }
            if !q.isEmpty {
                let matchEmail = acc.email.lowercased().contains(q)
                let matchTier = acc.tierBadgeText.lowercased().contains(q)
                if !matchEmail && !matchTier { return false }
            }
            return true
        }

        return base.sorted { lhs, rhs in
            switch sortKind {
            case .activeFirst:
                let la = accountStore.isActiveAccount(lhs, for: selectedHost)
                let ra = accountStore.isActiveAccount(rhs, for: selectedHost)
                if la != ra { return la }
                return (lhs.geminiEffectivePercent ?? -1) > (rhs.geminiEffectivePercent ?? -1)
            case .geminiDesc:
                return (lhs.geminiEffectivePercent ?? -1) > (rhs.geminiEffectivePercent ?? -1)
            case .claudeDesc:
                return (lhs.claudeEffectivePercent ?? -1) > (rhs.claudeEffectivePercent ?? -1)
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                topSegmentedAndActionStrip

                if let banner = accountStore.statusBanner {
                    PilotCard(padding: 9, accentTint: banner.isError ? .orange : .green) {
                        HStack(spacing: 8) {
                            Image(systemName: banner.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(banner.isError ? .orange : .green)
                            Text(banner.text)
                                .font(.caption)
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                            Spacer(minLength: 4)
                            Button {
                                accountStore.statusBanner = nil
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if subTab == .accounts {
                    accountsSubTabContent
                } else {
                    daemonSubTabContent
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 10)
            .padding(.bottom, 14)
        }
        .onAppear {
            accountStore.refreshHostStatus()
        }
        .sheet(isPresented: $showAddSheet) {
            AddAccountSheetView(accountStore: accountStore, isPresented: $showAddSheet)
                .environment(\.appLanguage, lang)
        }
        .alert(
            L10n.t(
                zhHans: "移除账号",
                zhHant: "移除帳號",
                en: "Remove Account",
                ru: "Удалить аккаунт",
                lang
            ),
            isPresented: Binding(
                get: { pendingDeleteAccount != nil },
                set: { if !$0 { pendingDeleteAccount = nil } }
            ),
            presenting: pendingDeleteAccount
        ) { target in
            Button(L10n.t("取消", "Cancel", lang), role: .cancel) {
                pendingDeleteAccount = nil
            }
            Button(L10n.t("删除", "Delete", lang), role: .destructive) {
                accountStore.deleteAccount(id: target.id)
                pendingDeleteAccount = nil
            }
        } message: { target in
            let email = isPrivacyMasked ? PrivacyMasker.maskEmail(target.email) : target.email
            Text(L10n.t(
                zhHans: "确定要从 Pilot 账号库中移除 \(email) 吗？此操作不会注销或删除 Google 账号本身。",
                zhHant: "確定要從 Pilot 帳號庫中移除 \(email) 嗎？此操作不會登出或刪除 Google 帳號本身。",
                en: "Remove \(email) from Pilot's local account vault? This does not delete your Google account.",
                ru: "Удалить \(email) из локального хранилища Pilot? Сам аккаунт Google не пострадает.",
                lang
            ))
        }
    }

    // MARK: - Top Row: Scheme 3 Sub-Tabs + Actions ([+ OAuth 添加] [导入本机] [全部])

    private var topSegmentedAndActionStrip: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                subTabButton(
                    .accounts,
                    title: L10n.t(zhHans: "账号与宿主", zhHant: "帳號與宿主", en: "Accounts", ru: "Аккаунты", lang),
                    systemImage: "person.2",
                    showActiveDot: false
                )
                subTabButton(
                    .daemon,
                    title: L10n.t(zhHans: "自动轮换与守护", zhHant: "自動輪換與守護", en: "Auto-Rotate", ru: "Авторотация", lang),
                    systemImage: "arrow.triangle.2.circlepath",
                    showActiveDot: accountStore.automationConfig.autoSwitchEnabled
                )
            }
            .padding(2)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.09), lineWidth: 1)
            )

            Spacer(minLength: 6)

            if subTab == .accounts {
                // 1. Left: + OAuth 添加
                Button {
                    showAddSheet = true
                } label: {
                    Label(
                        L10n.t(zhHans: "OAuth 添加", zhHant: "OAuth 新增", en: "Add OAuth", ru: "Добавить OAuth", lang),
                        systemImage: "plus"
                    )
                    .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                // 2. Middle: 导入本机
                Button {
                    accountStore.importFromLocalClient()
                } label: {
                    HStack(spacing: 4) {
                        if accountStore.isImportingLocal {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "square.and.arrow.down")
                                .font(.caption2.weight(.medium))
                        }
                        Text(L10n.t(zhHans: "导入本机", zhHant: "匯入本機", en: "Import Local", ru: "Импорт", lang))
                            .font(.caption.weight(.medium))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(accountStore.isImportingLocal)

                // 3. Right: 刷新全部
                Button {
                    accountStore.refreshAllQuotas()
                } label: {
                    HStack(spacing: 4) {
                        if accountStore.isRefreshingAll {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.caption2.weight(.medium))
                        }
                        Text(L10n.t(zhHans: "全部", zhHant: "全部", en: "All", ru: "Все", lang))
                            .font(.caption.weight(.medium))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(accountStore.isRefreshingAll || accountStore.accounts.isEmpty)
            } else {
                Button {
                    accountStore.checkAutoRotateNow()
                } label: {
                    HStack(spacing: 4) {
                        if accountStore.isDaemonChecking {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.caption2.weight(.medium))
                        }
                        Text(L10n.t(zhHans: "立即巡检", zhHant: "立即巡檢", en: "Check Now", ru: "Проверить", lang))
                            .font(.caption.weight(.medium))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(accountStore.isDaemonChecking || accountStore.accounts.isEmpty)
            }
        }
    }

    private func subTabButton(
        _ tab: AccountsSubTab,
        title: String,
        systemImage: String,
        showActiveDot: Bool
    ) -> some View {
        let selected = subTab == tab
        return Button {
            withAnimation(.easeInOut(duration: 0.14)) {
                subTab = tab
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.semibold))
                Text(title)
                    .font(.caption.weight(selected ? .semibold : .medium))
                if showActiveDot {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 5.5, height: 5.5)
                }
            }
            .foregroundStyle(selected ? Color.accentColor : Color.secondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.14) : Color.clear)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Sub-Tab 1: Accounts & 4 Hosts (Desktop / IDE / CLI / ACP / 全部)

    private var accountsSubTabContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            hostTargetStrip
            kpiSummaryStrip
            filterAndSearchBar

            if accountStore.accounts.isEmpty {
                emptyStateCard
            } else if filteredAccounts.isEmpty {
                PilotCard(padding: 18) {
                    HStack {
                        Spacer()
                        Text(L10n.t(
                            zhHans: "没有匹配的账号",
                            zhHant: "沒有符合條件的帳號",
                            en: "No matching accounts",
                            ru: "Подходящих аккаунтов нет",
                            lang
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        Spacer()
                    }
                }
            } else {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    LazyVStack(spacing: 8) {
                        ForEach(filteredAccounts) { account in
                            accountRowCard(account, now: context.date)
                        }
                    }
                }
            }
        }
    }

    private var hostTargetStrip: some View {
        HStack(spacing: 6) {
            ForEach(AccountTargetHost.allCases) { host in
                let selected = selectedHost == host
                let isRunning: Bool = (host != .all) && accountStore.activeHosts.entry(for: host).isRunning
                Button {
                    selectedHost = host
                } label: {
                    HStack(spacing: 5) {
                        if isRunning {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 5.5, height: 5.5)
                        }
                        Text(host.displayLabel(lang))
                            .font(.caption.weight(selected ? .semibold : .medium))
                    }
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background(
                        Capsule().fill(
                            selected
                                ? Color.accentColor.opacity(0.14)
                                : Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.04)
                        )
                    )
                    .overlay(
                        Capsule().strokeBorder(
                            selected ? Color.accentColor.opacity(0.35) : Color.primary.opacity(0.08),
                            lineWidth: 1
                        )
                    )
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 6)

            let ver = accountStore.installedAntigravityVersion
            let verPart = ver.isEmpty ? "" : " v\(ver)"
            Text(L10n.t(
                zhHans: "目标：\(selectedHost.displayLabel(lang))\(selectedHost == .app ? verPart : "")",
                zhHant: "目標：\(selectedHost.displayLabel(lang))\(selectedHost == .app ? verPart : "")",
                en: "Target: \(selectedHost.displayLabel(lang))\(selectedHost == .app ? verPart : "")",
                ru: "Цель: \(selectedHost.displayLabel(lang))\(selectedHost == .app ? verPart : "")",
                lang
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }

    // MARK: - Top 3 KPI Summary Cards

    private var kpiSummaryStrip: some View {
        HStack(spacing: 10) {
            PilotCard(padding: 11) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(L10n.t(zhHans: "账号资产", zhHant: "帳號資產", en: "Account Assets", ru: "Аккаунты", lang))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Image(systemName: "person.2")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(accountStore.totalAccountCount)")
                            .font(.title2.weight(.bold))
                            .fontDesign(.rounded)
                            .monospacedDigit()
                        Text(L10n.t(zhHans: "总计", zhHant: "總計", en: "total", ru: "всего", lang))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("\(accountStore.activeHealthyCount) OK")
                            .font(.caption.weight(.semibold))
                            .fontDesign(.monospaced)
                            .foregroundStyle(.green)
                    }
                    Text(L10n.t(
                        zhHans: "充足 \(accountStore.okReadyCount) · 偏低 \(accountStore.lowWarningCount) · 异常 \(accountStore.forbiddenCount)",
                        zhHant: "充足 \(accountStore.okReadyCount) · 偏低 \(accountStore.lowWarningCount) · 異常 \(accountStore.forbiddenCount)",
                        en: "OK \(accountStore.okReadyCount) · Low \(accountStore.lowWarningCount) · Err \(accountStore.forbiddenCount)",
                        ru: "ОК \(accountStore.okReadyCount) · Мало \(accountStore.lowWarningCount) · Ош \(accountStore.forbiddenCount)",
                        lang
                    ))
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)

            PilotCard(padding: 11) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        Circle().fill(Color.blue).frame(width: 6.5, height: 6.5)
                        Text(L10n.t(zhHans: "Gemini 池均值", zhHant: "Gemini 池均值", en: "Gemini Pool Avg", ru: "Пул Gemini", lang))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer()
                        Image(systemName: "checkmark.shield")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(accountStore.geminiPoolAveragePercent)%")
                            .font(.title2.weight(.bold))
                            .fontDesign(.rounded)
                            .monospacedDigit()
                        Text(L10n.t(zhHans: "\(accountStore.geminiReadyCount) 就绪", zhHant: "\(accountStore.geminiReadyCount) 就緒", en: "\(accountStore.geminiReadyCount) ready", ru: "\(accountStore.geminiReadyCount) гот.", lang))
                            .font(.caption)
                            .fontDesign(.monospaced)
                            .foregroundStyle(.secondary)
                    }
                    Text(L10n.t(
                        zhHans: "\(accountStore.lowWarningCount) 个账号预警 · 5h/7d",
                        zhHant: "\(accountStore.lowWarningCount) 個帳號預警 · 5h/7d",
                        en: "\(accountStore.lowWarningCount) warning · 5h/7d",
                        ru: "Внимание: \(accountStore.lowWarningCount) · 5ч/7д",
                        lang
                    ))
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)

            PilotCard(padding: 11) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        Circle().fill(Color.purple).frame(width: 6.5, height: 6.5)
                        Text(L10n.t(zhHans: "Claude 池均值", zhHant: "Claude 池均值", en: "Claude Pool Avg", ru: "Пул Claude", lang))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer()
                        Image(systemName: "sparkles")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(accountStore.claudePoolAveragePercent)%")
                            .font(.title2.weight(.bold))
                            .fontDesign(.rounded)
                            .monospacedDigit()
                        Text(L10n.t(zhHans: "\(accountStore.claudeReadyCount) 就绪", zhHant: "\(accountStore.claudeReadyCount) 就緒", en: "\(accountStore.claudeReadyCount) ready", ru: "\(accountStore.claudeReadyCount) гот.", lang))
                            .font(.caption)
                            .fontDesign(.monospaced)
                            .foregroundStyle(.secondary)
                    }
                    let claudeLow = max(0, accountStore.totalAccountCount - accountStore.claudeReadyCount)
                    Text(L10n.t(
                        zhHans: "\(claudeLow) 个偏低 · 5h/7d",
                        zhHant: "\(claudeLow) 個偏低 · 5h/7d",
                        en: "\(claudeLow) low · 5h/7d",
                        ru: "Мало: \(claudeLow) · 5ч/7д",
                        lang
                    ))
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Filter & Search Bar

    private var filterAndSearchBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                filterPill(.all, title: L10n.t(zhHans: "全部 \(accountStore.totalAccountCount)", zhHant: "全部 \(accountStore.totalAccountCount)", en: "All \(accountStore.totalAccountCount)", ru: "Все \(accountStore.totalAccountCount)", lang))
                filterPill(.ok, title: L10n.t(zhHans: "充足 \(accountStore.okReadyCount)", zhHant: "充足 \(accountStore.okReadyCount)", en: "OK \(accountStore.okReadyCount)", ru: "ОК \(accountStore.okReadyCount)", lang))
                filterPill(.low, title: L10n.t(zhHans: "偏低 \(accountStore.lowWarningCount + accountStore.forbiddenCount)", zhHant: "偏低 \(accountStore.lowWarningCount + accountStore.forbiddenCount)", en: "Low \(accountStore.lowWarningCount + accountStore.forbiddenCount)", ru: "Мало \(accountStore.lowWarningCount + accountStore.forbiddenCount)", lang))
            }

            Spacer(minLength: 6)

            PilotTextField(
                placeholder: L10n.t(zhHans: "搜索邮箱...", zhHant: "搜尋信箱...", en: "Search email...", ru: "Поиск email...", lang),
                text: $searchQuery
            )
            .frame(width: 130)

            Picker("", selection: $sortKind) {
                Text(L10n.t(zhHans: "当前优先", zhHant: "目前優先", en: "Active First", ru: "Активный", lang))
                    .tag(AccountSortKind.activeFirst)
                Text(L10n.t(zhHans: "Gemini 高→低", zhHant: "Gemini 高→低", en: "Gemini High", ru: "Gemini ↓", lang))
                    .tag(AccountSortKind.geminiDesc)
                Text(L10n.t(zhHans: "Claude 高→低", zhHant: "Claude 高→低", en: "Claude High", ru: "Claude ↓", lang))
                    .tag(AccountSortKind.claudeDesc)
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .controlSize(.small)
            .frame(width: 108)
        }
    }

    private func filterPill(_ kind: AccountFilterKind, title: String) -> some View {
        let selected = filterKind == kind
        return Button {
            filterKind = kind
        } label: {
            Text(title)
                .font(.caption.weight(selected ? .semibold : .medium))
                .monospacedDigit()
                .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 3.5)
                .background(
                    Capsule().fill(
                        selected
                            ? Color.accentColor.opacity(0.14)
                            : Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.04)
                    )
                )
                .overlay(
                    Capsule().strokeBorder(
                        selected ? Color.accentColor.opacity(0.35) : Color.primary.opacity(0.08),
                        lineWidth: 1
                    )
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Strict Single-Row 3-Column Capsule Account Card (A1-a Upgraded)

    private func accountRowCard(_ account: ManagedAccount, now: Date) -> some View {
        let isActiveForSelected = accountStore.isActiveAccount(account, for: selectedHost)
        let activeBadges = accountStore.activeHostBadges(for: account)
        let isBusy = accountStore.refreshingAccountIds.contains(account.id)
            || accountStore.switchingAccountId == account.id
        let accent: Color? = isActiveForSelected ? .green : (account.disabled ? .red : nil)
        let displayEmail = isPrivacyMasked ? PrivacyMasker.maskEmail(account.email) : account.email

        return PilotCard(padding: 10, accentTint: accent) {
            HStack(alignment: .center, spacing: 10) {
                // LEFT: Minimal dot account block + active host micro-badges
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(accountStatusDotColor(account: account, isActive: isActiveForSelected))
                            .frame(width: 7, height: 7)
                        Text(displayEmail)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(displayEmail)
                    }

                    HStack(spacing: 4) {
                        tierBadge(account.tierBadgeText)
                        if account.disabled {
                            Text(L10n.t(zhHans: "异常", zhHant: "異常", en: "Disabled", ru: "Ошибка", lang))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.red)
                                .lineLimit(1)
                                .help(account.disabledReason ?? "")
                        } else if !activeBadges.isEmpty {
                            ForEach(activeBadges.prefix(2), id: \.self) { host in
                                hostMicroBadge(host.badgeLabel)
                            }
                            if activeBadges.count > 2 {
                                hostMicroBadge("+\(activeBadges.count - 2)")
                                    .help(activeBadges.map(\.badgeLabel).joined(separator: ", "))
                            }
                        } else {
                            Text(relativeUpdatedText(account.quota?.lastUpdated, now: now))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(.leading, 13)
                }
                .frame(width: 150, alignment: .leading)

                // MIDDLE: 2×2 Wide Quota Matrix (Left Gemini 5h/7d | Right Claude 5h/7d)
                HStack(alignment: .center, spacing: 10) {
                    modelQuotaColumn(title: "Gemini", dotColor: .blue, pool: account.quota?.gemini, now: now)
                    Divider().frame(height: 44).opacity(0.6)
                    modelQuotaColumn(title: "Claude", dotColor: .purple, pool: account.quota?.claude, now: now)
                }
                .frame(maxWidth: .infinity)

                // RIGHT: Single "..." Dropdown Menu (SF Symbols Icon + Text)
                accountEllipsisMenu(account: account, isActiveForSelected: isActiveForSelected, isBusy: isBusy)
                    .frame(width: 28, alignment: .trailing)
            }
        }
    }

    private func modelQuotaColumn(title: String, dotColor: Color, pool: AccountPoolQuota?, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Circle().fill(dotColor).frame(width: 5.5, height: 5.5)
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.primary)
            }
            quotaTrackRow(label: "5h", window: pool?.window5h, now: now)
            quotaTrackRow(label: "7d", window: pool?.window7d, now: now)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func quotaTrackRow(label: String, window: AccountWindowQuota?, now: Date) -> some View {
        let frac = window?.clampedFraction ?? 0
        let pctText = window.map { "\($0.percentage)%" } ?? "--"
        let resetText = window?.compactResetText(now: now) ?? "--"
        let barColor = window.map { quotaColor(for: $0.percentage) } ?? Color.secondary.opacity(0.35)

        return HStack(spacing: 5) {
            Text(label)
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 16, alignment: .leading)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08))
                    if window != nil {
                        Capsule()
                            .fill(barColor)
                            .frame(width: max(2, geo.size.width * CGFloat(frac)))
                    }
                }
            }
            .frame(height: 5)

            Text(pctText)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(window != nil ? barColor : .secondary)
                .frame(width: 28, alignment: .trailing)

            Text(resetText)
                .font(.system(size: 10, weight: .regular, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .trailing)
        }
        .frame(height: 13)
    }

    private func accountEllipsisMenu(account: ManagedAccount, isActiveForSelected: Bool, isBusy: Bool) -> some View {
        let hostLabel = selectedHost.displayLabel(lang)
        let isAlreadyExclusiveActive = (selectedHost != .all) && isActiveForSelected

        return Menu {
            if isAlreadyExclusiveActive {
                Button {} label: {
                    Label(
                        L10n.t(
                            zhHans: "\(hostLabel) 使用中",
                            zhHant: "\(hostLabel) 使用中",
                            en: "Active on \(hostLabel)",
                            ru: "Активен (\(hostLabel))",
                            lang
                        ),
                        systemImage: "checkmark.circle.fill"
                    )
                }
                .disabled(true)
            } else {
                Button {
                    accountStore.switchAccount(account, target: selectedHost, mode: .auto)
                } label: {
                    Label(
                        L10n.t(
                            zhHans: "选用至 \(hostLabel)",
                            zhHant: "選用至 \(hostLabel)",
                            en: "Use on \(hostLabel)",
                            ru: "Выбрать для \(hostLabel)",
                            lang
                        ),
                        systemImage: "checkmark.circle"
                    )
                }
                .disabled(accountStore.isSwitching)
            }

            if selectedHost != .all {
                Button {
                    accountStore.switchAccount(account, target: .all, mode: .auto)
                } label: {
                    Label(
                        L10n.t(zhHans: "同步至全部", zhHant: "同步至全部", en: "Sync to All", ru: "Синхр. со всеми", lang),
                        systemImage: "arrow.triangle.2.circlepath"
                    )
                }
                .disabled(accountStore.isSwitching)
            }

            Button {
                Task { _ = await accountStore.refreshQuota(for: account.id) }
            } label: {
                Label(
                    L10n.t(zhHans: "刷新额度", zhHant: "重新整理額度", en: "Refresh Quota", ru: "Обновить квоту", lang),
                    systemImage: "arrow.clockwise"
                )
            }
            .disabled(accountStore.refreshingAccountIds.contains(account.id))

            Button {
                accountStore.switchAccount(account, target: selectedHost, mode: .forceRestart)
            } label: {
                Label(
                    L10n.t(zhHans: "强制重启切换", zhHant: "強制重啟切換", en: "Force Restart Switch", ru: "Переключить с перезапуском", lang),
                    systemImage: "bolt.fill"
                )
            }
            .disabled(accountStore.isSwitching)

            Button {
                accountStore.regenerateDeviceProfile(for: account.id)
            } label: {
                Label(
                    L10n.t(zhHans: "重置设备指纹", zhHant: "重設裝置指紋", en: "Regenerate Device ID", ru: "Сбросить ID устройства", lang),
                    systemImage: "key.horizontal"
                )
            }

            Divider()

            Button(role: .destructive) {
                pendingDeleteAccount = account
            } label: {
                Label(
                    L10n.t(zhHans: "删除账号", zhHant: "刪除帳號", en: "Delete Account", ru: "Удалить аккаунт", lang),
                    systemImage: "trash"
                )
            }
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                    )
                if isBusy {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: "ellipsis")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                }
            }
            .frame(width: 26, height: 26)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L10n.t(zhHans: "账号操作", zhHant: "帳號操作", en: "Account Actions", ru: "Действия", lang))
    }

    // MARK: - Sub-Tab 2: Auto-Rotate & Daemon (Default OFF Optional Toggles, Zero Emoji)

    private var daemonSubTabContent: some View {
        let cfg = accountStore.automationConfig

        return VStack(alignment: .leading, spacing: 10) {
            // Card 1: Exhaustion Auto-Rotation (Default OFF)
            PilotCard(padding: 13) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.t(
                                zhHans: "开启额度耗尽自动轮换（默认关闭）",
                                zhHant: "開啟額度耗盡自動輪換（預設關閉）",
                                en: "Enable Quota-Exhaustion Auto-Rotation (Off by Default)",
                                ru: "Автопереключение при исчерпании квоты (выкл. по умолч.)",
                                lang
                            ))
                            .font(.callout.weight(.semibold))
                            Text(L10n.t(
                                zhHans: "当运行中宿主的活跃账号配额低于阈值或失效时，按所选策略自动切换至最优备选账号",
                                zhHant: "當執行中宿主的活躍帳號配額低於閾值或失效時，按所選策略自動切換至最優備選帳號",
                                en: "Automatically switches a running host to the best standby account when quota falls below the threshold.",
                                ru: "Автоматически переключает запущенный хост на лучший резервный аккаунт при снижении квоты.",
                                lang
                            ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { cfg.autoSwitchEnabled },
                            set: { enabled in
                                accountStore.updateAutomationConfig { $0.autoSwitchEnabled = enabled }
                            }
                        ))
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .controlSize(.small)
                    }

                    Divider().opacity(0.6)

                    VStack(alignment: .leading, spacing: 9) {
                        // Monitored hosts selector
                        HStack(spacing: 8) {
                            Text(L10n.t(zhHans: "生效宿主", zhHant: "生效宿主", en: "Monitored Hosts", ru: "Хосты", lang))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            HStack(spacing: 6) {
                                ForEach(AccountTargetHost.individualHosts) { host in
                                    let on = cfg.autoSwitchTargets.contains(host)
                                    Button {
                                        accountStore.updateAutomationConfig { next in
                                            if let idx = next.autoSwitchTargets.firstIndex(of: host) {
                                                next.autoSwitchTargets.remove(at: idx)
                                            } else {
                                                next.autoSwitchTargets.append(host)
                                            }
                                        }
                                    } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                                .font(.caption2)
                                            Text(host.displayLabel(lang))
                                                .font(.caption.weight(.medium))
                                        }
                                        .foregroundStyle(on ? Color.accentColor : Color.secondary)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .fill(on ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.05))
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .strokeBorder(on ? Color.accentColor.opacity(0.35) : Color.primary.opacity(0.09), lineWidth: 1)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        // Threshold / Strategy / Pool
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(L10n.t(zhHans: "触发阈值", zhHant: "觸發閾值", en: "Threshold", ru: "Порог", lang))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Picker("", selection: Binding(
                                    get: { cfg.exhaustionThresholdPct },
                                    set: { val in accountStore.updateAutomationConfig { $0.exhaustionThresholdPct = val } }
                                )) {
                                    Text("<= 5%").tag(5)
                                    Text("<= 10%").tag(10)
                                    Text("<= 15%").tag(15)
                                    Text("<= 20%").tag(20)
                                }
                                .pickerStyle(.menu)
                                .labelsHidden()
                                .controlSize(.small)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(L10n.t(zhHans: "选号策略", zhHant: "選號策略", en: "Strategy", ru: "Стратегия", lang))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Picker("", selection: Binding(
                                    get: { cfg.strategy },
                                    set: { val in accountStore.updateAutomationConfig { $0.strategy = val } }
                                )) {
                                    ForEach(AccountSwitchStrategy.allCases) { s in
                                        Text(s.localizedTitle(lang)).tag(s)
                                    }
                                }
                                .pickerStyle(.menu)
                                .labelsHidden()
                                .controlSize(.small)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(L10n.t(zhHans: "偏好模型池", zhHant: "偏好模型池", en: "Model Pool", ru: "Пул моделей", lang))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Picker("", selection: Binding(
                                    get: { cfg.poolPreference },
                                    set: { val in accountStore.updateAutomationConfig { $0.poolPreference = val } }
                                )) {
                                    ForEach(AccountPoolPreference.allCases) { p in
                                        Text(p.localizedTitle(lang)).tag(p)
                                    }
                                }
                                .pickerStyle(.menu)
                                .labelsHidden()
                                .controlSize(.small)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        HStack {
                            Text(L10n.t(
                                zhHans: "自动轮换完成时发送 macOS 系统通知",
                                zhHant: "自動輪換完成時傳送 macOS 系統通知",
                                en: "Send macOS notification on auto-rotation",
                                ru: "Отправлять уведомление macOS при ротации",
                                lang
                            ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { cfg.desktopNotification },
                                set: { val in accountStore.updateAutomationConfig { $0.desktopNotification = val } }
                            ))
                            .toggleStyle(.switch)
                            .labelsHidden()
                            .controlSize(.small)
                        }
                    }
                    .opacity(cfg.autoSwitchEnabled ? 1.0 : 0.48)
                    .disabled(!cfg.autoSwitchEnabled)

                    PilotRecessedBox(padding: 8) {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "info.circle")
                                .font(.caption)
                                .foregroundStyle(.orange)
                            Text(L10n.t(
                                zhHans: "Antigravity Desktop >= 2.40.0 触发自动轮换时需重启客户端窗口；如不想打断当前会话，可仅勾选 IDE / CLI 或保持关闭。",
                                zhHant: "Antigravity Desktop >= 2.40.0 觸發自動輪換時需重啟用戶端視窗；如不想中斷目前工作階段，可僅勾選 IDE / CLI 或保持關閉。",
                                en: "Antigravity Desktop >= 2.40.0 requires restarting the app window on rotation. Select IDE / CLI only or keep disabled to avoid interrupting active Desktop sessions.",
                                ru: "Antigravity Desktop >= 2.40.0 требует перезапуска окна при смене. Оставьте выключенным или выберите только IDE / CLI.",
                                lang
                            ))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            // Card 2: Silent Quota Polling & CLI Sync (Default OFF)
            PilotCard(padding: 13) {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.t(
                                zhHans: "定时静默配额轮询（默认关闭）",
                                zhHant: "定時靜默配額輪詢（預設關閉）",
                                en: "Scheduled Silent Quota Polling (Off by Default)",
                                ru: "Фоновый опрос квот (выкл. по умолч.)",
                                lang
                            ))
                            .font(.callout.weight(.semibold))
                            Text(L10n.t(
                                zhHans: "后台按间隔经代理刷新配额，关闭时不产生额外后台请求",
                                zhHant: "背景按間隔經代理重新整理配額，關閉時不產生額外背景請求",
                                en: "Periodically refreshes quotas through your proxy; zero background traffic when disabled.",
                                ru: "Периодически обновляет квоты через прокси; при выключении фоновый трафик отсутствует.",
                                lang
                            ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { cfg.quotaPollingEnabled },
                            set: { val in accountStore.updateAutomationConfig { $0.quotaPollingEnabled = val } }
                        ))
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .controlSize(.small)
                    }

                    HStack(spacing: 12) {
                        HStack(spacing: 6) {
                            Text(L10n.t(zhHans: "轮询间隔", zhHant: "輪詢間隔", en: "Interval", ru: "Интервал", lang))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Picker("", selection: Binding(
                                get: { cfg.pollIntervalMinutes },
                                set: { val in accountStore.updateAutomationConfig { $0.pollIntervalMinutes = val } }
                            )) {
                                Text("15 min").tag(15)
                                Text("30 min").tag(30)
                                Text("60 min").tag(60)
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            .controlSize(.small)
                            .frame(width: 84)
                        }

                        Spacer()

                        HStack(spacing: 6) {
                            Text(L10n.t(zhHans: "仅轮询活跃账号", zhHant: "僅輪詢活躍帳號", en: "Active accounts only", ru: "Только активные", lang))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Toggle("", isOn: Binding(
                                get: { cfg.pollActiveOnly },
                                set: { val in accountStore.updateAutomationConfig { $0.pollActiveOnly = val } }
                            ))
                            .toggleStyle(.switch)
                            .labelsHidden()
                            .controlSize(.small)
                        }
                    }
                    .opacity(cfg.quotaPollingEnabled ? 1.0 : 0.48)
                    .disabled(!cfg.quotaPollingEnabled)

                    Divider().opacity(0.6)

                    HStack {
                        Text(L10n.t(
                            zhHans: "手动切换 Desktop / IDE 时同步切换 CLI 凭据",
                            zhHant: "手動切換 Desktop / IDE 時同步切換 CLI 憑證",
                            en: "Also sync CLI credentials when switching Desktop or IDE",
                            ru: "Синхронизировать CLI при переключении Desktop / IDE",
                            lang
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { cfg.syncCliOnSwitch },
                            set: { val in accountStore.updateAutomationConfig { $0.syncCliOnSwitch = val } }
                        ))
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .controlSize(.small)
                    }
                }
            }

            // Card 3: Recent Daemon & Switch Logs
            PilotCard(padding: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.t(zhHans: "最近守护与切换记录", zhHant: "最近守護與切換紀錄", en: "Recent Activity Log", ru: "Журнал событий", lang))
                        .font(.caption.weight(.semibold))
                    if accountStore.rotationLogs.isEmpty {
                        Text(L10n.t(
                            zhHans: "暂无切换或巡检记录。",
                            zhHant: "暫無切換或巡檢紀錄。",
                            en: "No switch or poll events recorded yet.",
                            ru: "Записей пока нет.",
                            lang
                        ))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    } else {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(accountStore.rotationLogs.prefix(8)) { entry in
                                HStack(spacing: 6) {
                                    Text(formatLogTime(entry.timestampEpoch))
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                    Text(entry.message)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(entry.category == "error" ? .orange : .primary)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Empty State

    private var emptyStateCard: some View {
        PilotCard(padding: 20) {
            VStack(spacing: 10) {
                Image(systemName: "person.2.badge.key.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(.cyan)
                Text(L10n.t(
                    zhHans: "尚未添加 Antigravity 账号",
                    zhHant: "尚未新增 Antigravity 帳號",
                    en: "No Antigravity Accounts Yet",
                    ru: "Аккаунты Antigravity пока не добавлены",
                    lang
                ))
                .font(.callout.weight(.semibold))
                Text(L10n.t(
                    zhHans: "点击上方「+ OAuth 添加」通过浏览器登录，或点击「导入本机」读取现有 Desktop / IDE / CLI / ACP 登录态。共用同一套账号库，无需重复验证。",
                    zhHant: "點擊上方「+ OAuth 新增」透過瀏覽器登入，或點擊「匯入本機」讀取現有 Desktop / IDE / CLI / ACP 登入態。共用同一套帳號庫，無需重複驗證。",
                    en: "Click '+ Add OAuth' to sign in via browser, or 'Import Local' to import existing Desktop / IDE / CLI / ACP credentials. All hosts share the same account vault.",
                    ru: "Нажмите «+ Добавить OAuth» или «Импорт» для загрузки существующих аккаунтов Desktop / IDE / CLI / ACP.",
                    lang
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 430)
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Formatting Helpers

    private func accountStatusDotColor(account: ManagedAccount, isActive: Bool) -> Color {
        if isActive { return .green }
        if account.disabled || account.quota?.isForbidden == true { return .red }
        if account.isLowQuotaWarning { return .orange }
        return .secondary.opacity(0.55)
    }

    private func quotaColor(for percent: Int) -> Color {
        if percent >= 50 { return .green }
        if percent >= 20 { return .orange }
        return .red
    }

    private func tierBadge(_ tier: String) -> some View {
        let color: Color
        switch tier.lowercased() {
        case "ultra": color = .blue
        case "pro", "plus", "enterprise": color = .green
        default: color = .secondary
        }
        return Text(tier)
            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
            .foregroundStyle(color)
            .padding(.horizontal, 4.5)
            .padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(color.opacity(0.14)))
            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(color.opacity(0.26), lineWidth: 0.7))
    }

    private func hostMicroBadge(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
            .foregroundStyle(.green)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.green.opacity(0.14)))
            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color.green.opacity(0.28), lineWidth: 0.7))
    }

    private func relativeUpdatedText(_ date: Date?, now: Date = Date()) -> String {
        guard let date else {
            return L10n.t(zhHans: "未刷新", zhHant: "未更新", en: "Unfetched", ru: "Нет данных", lang)
        }
        let secs = Int(now.timeIntervalSince(date))
        if secs < 60 { return L10n.t(zhHans: "刚刚", zhHant: "剛剛", en: "Just now", ru: "Только что", lang) }
        let mins = secs / 60
        if mins < 60 { return L10n.t(zhHans: "\(mins)m 前", zhHant: "\(mins)m 前", en: "\(mins)m ago", ru: "\(mins)м назад", lang) }
        let hours = mins / 60
        return L10n.t(zhHans: "\(hours)h 前", zhHant: "\(hours)h 前", en: "\(hours)h ago", ru: "\(hours)ч назад", lang)
    }

    private func formatLogTime(_ epoch: TimeInterval) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: Date(timeIntervalSince1970: epoch))
    }
}

// MARK: - Add Account Sheet (OAuth / Manual Callback / Refresh Token / JSON Backup)

private struct AddAccountSheetView: View {
    @Environment(\.appLanguage) private var lang
    @ObservedObject var accountStore: AccountStore
    @Binding var isPresented: Bool

    @State private var selectedTab: AddAccountSheetTab = .oauth
    @State private var clientKind: OAuthClientKind = .standard
    @State private var manualOAuthInput: String = ""
    @State private var refreshTokenInput: String = ""
    @State private var localError: String?
    @State private var isSubmitting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(L10n.t(
                    zhHans: "添加 Antigravity 账号",
                    zhHant: "新增 Antigravity 帳號",
                    en: "Add Antigravity Account",
                    ru: "Добавить аккаунт Antigravity",
                    lang
                ))
                .font(.headline)
                Spacer()
                Button {
                    accountStore.cancelOAuthLogin()
                    isPresented = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            Picker("", selection: $selectedTab) {
                Text(L10n.t(zhHans: "浏览器 OAuth", zhHant: "瀏覽器 OAuth", en: "Browser OAuth", ru: "OAuth браузер", lang))
                    .tag(AddAccountSheetTab.oauth)
                Text("Refresh Token")
                    .tag(AddAccountSheetTab.refreshToken)
                Text(L10n.t(zhHans: "JSON 备份", zhHant: "JSON 備份", en: "JSON Backup", ru: "Резервная копия", lang))
                    .tag(AddAccountSheetTab.backup)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if let localError {
                Text(localError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(3)
            }

            switch selectedTab {
            case .oauth:
                oauthTabContent
            case .refreshToken:
                refreshTokenTabContent
            case .backup:
                backupTabContent
            }

            Spacer(minLength: 0)

            HStack {
                Spacer()
                Button(L10n.t("关闭", "Dismiss", lang)) {
                    accountStore.cancelOAuthLogin()
                    isPresented = false
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(18)
        .frame(width: 440, height: 320)
        .onChange(of: accountStore.lastOAuthCompletedNonce) { _ in
            if isPresented {
                isPresented = false
            }
        }
    }

    private var oauthTabContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L10n.t(zhHans: "账号类型", zhHant: "帳號類型", en: "Account Type", ru: "Тип аккаунта", lang))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("", selection: $clientKind) {
                    Text(L10n.t(zhHans: "个人标准版", zhHant: "個人標準版", en: "Personal Standard", ru: "Личный", lang))
                        .tag(OAuthClientKind.standard)
                    Text(L10n.t(zhHans: "企业 / GCP", zhHant: "企業 / GCP", en: "Enterprise / GCP", ru: "Корп. / GCP", lang))
                        .tag(OAuthClientKind.enterpriseGCP)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 220)
            }

            if accountStore.isOAuthInProgress {
                PilotRecessedBox(padding: 10) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text(L10n.t(
                                zhHans: "正在等待浏览器完成 Google 授权回调...",
                                zhHant: "正在等待瀏覽器完成 Google 授權回呼...",
                                en: "Waiting for Google OAuth browser callback...",
                                ru: "Ожидание ответа Google OAuth из браузера...",
                                lang
                            ))
                            .font(.caption.weight(.medium))
                            Spacer()
                            if let authURL = accountStore.activeOAuthURL {
                                Button(L10n.t(zhHans: "复制链接", zhHant: "複製連結", en: "Copy URL", ru: "Копировать", lang)) {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(authURL, forType: .string)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }

                        Text(L10n.t(
                            zhHans: "如回调页未自动跳转，可粘贴完整回调 URL 或授权码：",
                            zhHant: "若回呼頁未自動跳轉，可貼上完整回呼 URL 或授權碼：",
                            en: "If callback did not redirect automatically, paste callback URL or code:",
                            ru: "Если перенаправление не сработало, вставьте URL или код:",
                            lang
                        ))
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                        HStack(spacing: 6) {
                            PilotTextField(placeholder: "http://127.0.0.1:.../oauth-callback?code=...", text: $manualOAuthInput)
                            Button(L10n.t(zhHans: "提交", zhHant: "提交", en: "Submit", ru: "Отправить", lang)) {
                                submitManualCallback()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(manualOAuthInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }
            } else {
                Text(L10n.t(
                    zhHans: "将在系统浏览器打开 Google 授权页，授权完成后自动回传至本机回环端口，并经由 Pilot 代理换取令牌与拉取配额。",
                    zhHant: "將在系統瀏覽器開啟 Google 授權頁，授權完成後自動回傳至本機迴環埠，並經由 Pilot 代理換取權杖與拉取配額。",
                    en: "Opens Google sign-in in your browser and exchanges the token via Pilot's local proxy without requiring TUN mode.",
                    ru: "Откроет вход Google в браузере и обменяет токен через прокси Pilot без режима TUN.",
                    lang
                ))
                .font(.caption)
                .foregroundStyle(.secondary)

                Button {
                    localError = nil
                    accountStore.startOAuthLogin(clientKind: clientKind)
                } label: {
                    Label(
                        L10n.t(zhHans: "打开浏览器开始 OAuth 登录", zhHant: "開啟瀏覽器開始 OAuth 登入", en: "Open Browser for OAuth Sign-In", ru: "Войти через браузер (OAuth)", lang),
                        systemImage: "safari"
                    )
                    .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
            }
        }
    }

    private var refreshTokenTabContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.t(
                zhHans: "粘贴已有的 Google OAuth Refresh Token（以 1// 开头），自动识别账号邮箱与双池额度。",
                zhHant: "貼上已有的 Google OAuth Refresh Token（以 1// 開頭），自動識別帳號信箱與雙池額度。",
                en: "Paste an existing Google OAuth refresh token (starts with 1//) to import account profile & quotas.",
                ru: "Вставьте существующий Google OAuth refresh token (начинается с 1//).",
                lang
            ))
            .font(.caption)
            .foregroundStyle(.secondary)

            PilotTextField(placeholder: "1//0...", text: $refreshTokenInput)

            HStack {
                Picker("", selection: $clientKind) {
                    Text(L10n.t(zhHans: "个人标准版", zhHant: "個人標準版", en: "Standard", ru: "Личный", lang))
                        .tag(OAuthClientKind.standard)
                    Text("GCP")
                        .tag(OAuthClientKind.enterpriseGCP)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 170)

                Spacer()

                Button {
                    submitRefreshToken()
                } label: {
                    if isSubmitting {
                        ProgressView().controlSize(.mini)
                    } else {
                        Text(L10n.t(zhHans: "验证并添加", zhHant: "驗證並新增", en: "Verify & Add", ru: "Добавить", lang))
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(isSubmitting || refreshTokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private var backupTabContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.t(
                zhHans: "兼容导入或导出 Antigravity-Manager 备份 JSON（{\"accounts\": [{\"email\", \"refresh_token\"}]}）。",
                zhHant: "相容匯入或匯出 Antigravity-Manager 備份 JSON（{\"accounts\": [{\"email\", \"refresh_token\"}]}）。",
                en: "Import or export Antigravity-Manager compatible JSON backups ({\"accounts\": [{\"email\", \"refresh_token\"}]}).",
                ru: "Импорт и экспорт JSON-копий, совместимых с Antigravity-Manager.",
                lang
            ))
            .font(.caption)
            .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Button {
                    pickAndImportBackup()
                } label: {
                    Label(
                        L10n.t(zhHans: "导入 JSON 备份...", zhHant: "匯入 JSON 備份...", en: "Import JSON Backup...", ru: "Импорт JSON...", lang),
                        systemImage: "square.and.arrow.down"
                    )
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button {
                    exportBackupPanel()
                } label: {
                    Label(
                        L10n.t(zhHans: "导出 JSON 备份...", zhHant: "匯出 JSON 備份...", en: "Export JSON Backup...", ru: "Экспорт JSON...", lang),
                        systemImage: "square.and.arrow.up"
                    )
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(accountStore.accounts.isEmpty)
            }
        }
    }

    private func submitManualCallback() {
        localError = nil
        let raw = manualOAuthInput
        Task {
            do {
                try await accountStore.submitManualOAuthInput(raw)
                manualOAuthInput = ""
            } catch {
                localError = error.localizedDescription
            }
        }
    }

    private func submitRefreshToken() {
        localError = nil
        isSubmitting = true
        let rt = refreshTokenInput
        let key = clientKind.rawValue
        Task {
            defer { isSubmitting = false }
            do {
                let acc = try await accountStore.addOrUpdateAccount(refreshToken: rt, preferredClientKey: key)
                refreshTokenInput = ""
                accountStore.showBanner(
                    L10n.t(zhHans: "已添加账号：\(acc.email)", zhHant: "已新增帳號：\(acc.email)", en: "Added account: \(acc.email)", ru: "Добавлен: \(acc.email)", lang),
                    isError: false
                )
                isPresented = false
            } catch {
                localError = error.localizedDescription
            }
        }
    }

    private func pickAndImportBackup() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            Task {
                let imported = await accountStore.importBackupJSON(from: url)
                if imported > 0 {
                    isPresented = false
                }
            }
        }
    }

    private func exportBackupPanel() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "antigravity-pilot-accounts-backup.json"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let data = try accountStore.exportBackupJSONData()
                try AppSupport.atomicWriteSecure(data, to: url, restrictParentDirectory: false)
                accountStore.showBanner(
                    L10n.t(zhHans: "已导出账号备份（0600 权限）", zhHant: "已匯出帳號備份（0600 權限）", en: "Exported account backup (0600)", ru: "Резервная копия сохранена (0600)", lang),
                    isError: false
                )
                isPresented = false
            } catch {
                localError = error.localizedDescription
            }
        }
    }
}
