import AppKit
import SwiftUI

struct ProxyConfigView: View {
    @Environment(\.appLanguage) private var lang
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var appModel: AppModel
    @ObservedObject var antigravityUpdateStore: AntigravityUpdateStore
    @ObservedObject var geminiUpdateStore: AntigravityUpdateStore
    var onHideToMenuBar: () -> Void
    var onOpenTab: (MainTab) -> Void

    private enum AntigravityCheckPopover: Equatable {
        case error
        case upToDateNeedsRebuild
    }

    @State private var showHealthPopover = false
    @State private var activeAntigravityPopover: AntigravityCheckPopover?
    @State private var showProxyDefaultsTipPopover = false
    @State private var isHoveringProxyTip = false
    @State private var showSigningTipPopover = false
    @State private var isHoveringSigningTip = false
    @State private var showGeminiEnginePopover = false
    @State private var showNativeNoTunInfoPopover = false
    @State private var isHoveringNativeNoTunInfo = false
    @State private var pendingUninstallTarget: ProxyTargetApp?
    @State private var lockedIdleButtonTitle: String?

    @State private var systemProxySnapshot: SystemProxySnapshot = SystemProxyReader.readCurrent()
    @State private var shellProxyConflicts: [ShellProxyConflict] = []
    @State private var isShellConflictDismissed = false
    @State private var isRefreshingShellConflicts = false

    @State private var isSocksAuthExpanded = false
    @State private var socksPassword = ""
    @State private var isLoadingPasswordFromStore = false
    @State private var usernameSaveTask: Task<Void, Never>?

    @State private var showNewProfilePopover = false
    @State private var newProfileName = ""
    @State private var showRenameProfilePopover = false
    @State private var renameProfileName = ""
    @State private var didCopyCLI = false
    @State private var cliCopyFlashTask: Task<Void, Never>?

    private var activeTargetUpdateStore: AntigravityUpdateStore {
        appModel.selectedTarget == .gemini ? geminiUpdateStore : antigravityUpdateStore
    }

    private func updateStore(for target: ProxyTargetApp) -> AntigravityUpdateStore {
        target == .gemini ? geminiUpdateStore : antigravityUpdateStore
    }

    private func hasActionableUpdate(for target: ProxyTargetApp) -> Bool {
        updateStore(for: target).hasActionableUpdate(skippedVersion: appModel.config.skippedVersion(for: target))
    }

    private var isBusy: Bool {
        appModel.isWorking || antigravityUpdateStore.state.isBusy || geminiUpdateStore.state.isBusy
    }

    private var activeProfile: ProxyProfile? {
        appModel.config.profiles.first(where: { $0.id == appModel.config.activeProfileId })
            ?? appModel.config.profiles.first
    }

    private var effectiveEndpoint: (host: String, hookPort: Int, envScheme: String, envPort: Int, usedSystemProxy: Bool) {
        let snapshot: SystemProxySnapshot? = (appModel.config.proxyMode == .followSystem) ? systemProxySnapshot : nil
        return appModel.config.effectiveProxyEndpoint(systemSnapshot: snapshot)
    }

    private var effectiveRedactedHookURL: String {
        let ep = effectiveEndpoint
        if ep.usedSystemProxy {
            return ProxyConfig.buildRedactedHookProxyURL(host: ep.host, hookPort: ep.hookPort, username: nil)
        }
        return appModel.config.redactedHookProxyURL
    }

    private var effectiveEnvProxyURL: String {
        let ep = effectiveEndpoint
        return ProxyConfig.buildEnvProxyURL(host: ep.host, envScheme: ep.envScheme, envPort: ep.envPort)
    }

    private var effectiveHookHostPort: String {
        let ep = effectiveEndpoint
        return "\(ProxyConfig.formatURLHost(ep.host)):\(ep.hookPort)"
    }

    private var hasConfiguredSocksAuth: Bool {
        !appModel.config.socksUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !socksPassword.isEmpty
    }

    private var originalRunningInstances: [RunningInstanceInfo] {
        appModel.runningInstances.filter { $0.kind == .original }
    }

    private struct PortPreset: Identifiable {
        let id: String
        let shortTitle: String
        let title: String
        let hookPort: Int
        let envScheme: String
        let envPort: Int
    }

    private let portPresets: [PortPreset] = [
        PortPreset(id: "clash-7890", shortTitle: "Clash 7890", title: "Clash / Mihomo Mixed (7890)", hookPort: 7890, envScheme: "http", envPort: 7890),
        PortPreset(id: "verge-7897", shortTitle: "Verge 7897", title: "Clash Verge (7897)", hookPort: 7897, envScheme: "http", envPort: 7897),
        PortPreset(id: "clash-7891", shortTitle: "Clash 7891", title: "Clash SOCKS5 (7891)", hookPort: 7891, envScheme: "socks5", envPort: 7891),
        PortPreset(id: "surge-6153", shortTitle: "Surge 6153", title: "Surge (6153 / 6152)", hookPort: 6153, envScheme: "http", envPort: 6152),
        PortPreset(id: "v2ray-10808", shortTitle: "v2ray 10808", title: "v2rayN / Xray (10808 / 10809)", hookPort: 10808, envScheme: "http", envPort: 10809),
        PortPreset(id: "singbox-12334", shortTitle: "Sing-box 12334", title: "Hiddify / Sing-box (12334)", hookPort: 12334, envScheme: "http", envPort: 12334),
        PortPreset(id: "socks-1080", shortTitle: "SOCKS 1080", title: "Local SOCKS5 (1080)", hookPort: 1080, envScheme: "socks5", envPort: 1080)
    ]

    private var selectedPreset: PortPreset? {
        portPresets.first(where: {
            $0.hookPort == appModel.config.hookPort
                && $0.envScheme == appModel.config.envScheme
                && $0.envPort == appModel.config.envPort
        })
    }

    private var selectedPresetId: String {
        selectedPreset?.id ?? "custom"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                topTargetAndWarningBar

                if !shellProxyConflicts.isEmpty && !isShellConflictDismissed {
                    shellConflictBanner
                }

                heroLaunchCard

                EqualHeightTwoColumnLayout(spacing: 12, trailingWidth: 256) {
                    proxySettingsCard
                        .disabled(isBusy)

                    iconStyleCard
                        .disabled(isBusy)
                }

                quickActionsStrip
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 7)
        }
        .onAppear {
            refreshSystemProxySnapshot()
            loadPasswordForActiveProfile(autoExpandIfConfigured: true)
            refreshShellProxyConflicts(resetDismiss: false)
        }
        .alert(
            uninstallAlertTitle,
            isPresented: Binding(
                get: { pendingUninstallTarget != nil },
                set: { if !$0 { pendingUninstallTarget = nil } }
            ),
            presenting: pendingUninstallTarget
        ) { target in
            Button(
                L10n.t(
                    zhHans: "移入废纸篓并卸载",
                    zhHant: "移入垃圾桶並解除安裝",
                    en: "Move Copy to Trash",
                    ru: "Переместить копию в Корзину",
                    lang
                ),
                role: .destructive
            ) {
                pendingUninstallTarget = nil
                appModel.uninstallRuntimeCopy(for: target)
            }
            Button(L10n.t("取消", "Cancel", lang), role: .cancel) {
                pendingUninstallTarget = nil
            }
        } message: { target in
            Text(L10n.t(
                zhHans: "仅将隔离副本 ~/Library/Application Support/Antigravity Pilot/Runtime/\(target.runtimeBundleName) 移入系统废纸篓。\n\n原版 \(target.sourceAppPath)、账号登录态、历史记录以及 Pilot 配置与监控功能均不受影响。如副本正在运行，将先优雅退出。",
                zhHant: "僅將隔離副本 ~/Library/Application Support/Antigravity Pilot/Runtime/\(target.runtimeBundleName) 移入系統垃圾桶。\n\n原版 \(target.sourceAppPath)、帳號登入狀態、歷史紀錄以及 Pilot 設定與監控功能均不受影響。如副本正在執行，將先優雅結束。",
                en: "Only moves the isolated copy ~/Library/Application Support/Antigravity Pilot/Runtime/\(target.runtimeBundleName) to Trash.\n\nOriginal \(target.sourceAppPath), sign-in sessions, history, and Pilot settings/monitoring stay completely untouched. If the copy is running, it will be quit gracefully first.",
                ru: "В Корзину будет перемещена только изолированная копия ~/Library/Application Support/Antigravity Pilot/Runtime/\(target.runtimeBundleName).\n\nОригинальное приложение \(target.sourceAppPath), сессии, история и настройки Pilot останутся нетронутыми. Если копия запущена, она будет аккуратно закрыта.",
                lang
            ))
        }
        .onDisappear {
            usernameSaveTask?.cancel()
            cliCopyFlashTask?.cancel()
        }
        .onChange(of: appModel.config.proxyMode) { newMode in
            if newMode == .followSystem {
                refreshSystemProxySnapshot()
            } else {
                loadPasswordForActiveProfile(autoExpandIfConfigured: false)
            }
            appModel.savePreferencesOnly()
            appModel.scheduleProxyHealthCheck()
        }
        .onChange(of: appModel.config.activeProfileId) { _ in
            loadPasswordForActiveProfile(autoExpandIfConfigured: false)
        }
        .onChange(of: appModel.config.host) { _ in
            appModel.config.syncActiveProfileFromTopLevelFields()
            appModel.scheduleProxyHealthCheck()
        }
        .onChange(of: appModel.config.hookPort) { _ in
            appModel.config.syncActiveProfileFromTopLevelFields()
            appModel.scheduleProxyHealthCheck()
        }
        .onChange(of: appModel.config.envScheme) { _ in
            appModel.config.syncActiveProfileFromTopLevelFields()
            appModel.scheduleProxyHealthCheck()
        }
        .onChange(of: appModel.config.envPort) { _ in
            appModel.config.syncActiveProfileFromTopLevelFields()
            appModel.scheduleProxyHealthCheck()
        }
        .onChange(of: appModel.config.socksUsername) { _ in
            appModel.config.syncActiveProfileFromTopLevelFields()
            scheduleUsernameSaveAndHealthCheck()
        }
        .onChange(of: socksPassword) { newPassword in
            guard !isLoadingPasswordFromStore else { return }
            savePasswordForActiveProfile(newPassword)
            appModel.scheduleProxyHealthCheck()
        }
        .onChange(of: appModel.config.runtimeIconStyle) { _ in
            appModel.refreshRuntimeStatus()
        }
        .onChange(of: appModel.config.geminiRuntimeIconStyle) { _ in
            appModel.refreshRuntimeStatus()
        }
        .onChange(of: antigravityUpdateStore.state) { newState in
            guard appModel.selectedTarget == .antigravity else { return }
            handleTargetUpdateStateChange(newState)
        }
        .onChange(of: antigravityUpdateStore.manualUpToDateEventCount) { _ in
            guard appModel.selectedTarget == .antigravity else { return }
            handleTargetManualUpToDate()
        }
        .onChange(of: geminiUpdateStore.state) { newState in
            guard appModel.selectedTarget == .gemini else { return }
            handleTargetUpdateStateChange(newState)
        }
        .onChange(of: geminiUpdateStore.manualUpToDateEventCount) { _ in
            guard appModel.selectedTarget == .gemini else { return }
            handleTargetManualUpToDate()
        }
        .onChange(of: appModel.selectedTarget) { _ in
            activeAntigravityPopover = nil
        }
        .onChange(of: appModel.isWorking) { working in
            if working {
                if lockedIdleButtonTitle == nil {
                    lockedIdleButtonTitle = idlePrimaryButtonTitle
                }
            } else {
                lockedIdleButtonTitle = nil
            }
        }
    }

    private var shouldShowOriginalRunningWarning: Bool {
        guard !originalRunningInstances.isEmpty else { return false }
        if appModel.selectedTarget == .antigravity && appModel.isAntigravityNativeNoTunSupported {
            return false
        }
        return true
    }

    private var topTargetAndWarningBar: some View {
        HStack(alignment: .center, spacing: 8) {
            targetSwitcherControl
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(2)

            Spacer(minLength: 4)

            if shouldShowOriginalRunningWarning {
                compactRunningWarningPill
                    .layoutPriority(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var targetSwitcherControl: some View {
        HStack(spacing: 2) {
            ForEach(ProxyTargetApp.allCases) { target in
                let isSelected = appModel.selectedTarget == target
                let showUpdateDot = !isSelected && hasActionableUpdate(for: target)
                let updateDotColor: Color = target == .gemini ? .indigo : .teal
                Button {
                    if !isSelected {
                        withAnimation(.easeOut(duration: 0.14)) {
                            appModel.selectTarget(target)
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(nsImage: PilotIconCache.baked(
                            appModel.originalAppIcon(for: target),
                            key: "switcher-\(target.rawValue)",
                            side: 15,
                            cornerRadius: 3.5,
                            shadowBlur: 1.5,
                            shadowYOffset: 0.5,
                            shadowAlpha: 0.12
                        ))
                        .frame(width: 15 + PilotIconCache.margin * 2, height: 15 + PilotIconCache.margin * 2)
                        .padding(-PilotIconCache.margin)

                        Text(target.displayName)
                            .font(.caption.weight(isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? .primary : .secondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)

                        if showUpdateDot {
                            Circle()
                                .fill(updateDotColor)
                                .frame(width: 5.5, height: 5.5)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isSelected ? targetSwitcherSelectedFill : Color.clear)
                            .shadow(
                                color: Color.black.opacity(isSelected ? 0.12 : 0),
                                radius: 1,
                                x: 0,
                                y: 0.5
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(
                                isSelected ? Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.10) : Color.clear,
                                lineWidth: 0.75
                            )
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(isBusy)
                .help(switcherHelpText(for: target, hasUpdate: showUpdateDot))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2.5)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.065))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08), lineWidth: 0.75)
        )
    }

    private var targetSwitcherSelectedFill: Color {
        colorScheme == .dark ? Color(NSColor.controlBackgroundColor) : Color.white
    }

    private var compactRunningWarningPill: some View {
        let sep = (lang.resolved == .zhHans || lang.resolved == .zhHant) ? "、" : ", "
        let pidList = originalRunningInstances
            .map { "PID \($0.id)" }
            .joined(separator: sep)
        let targetName = appModel.selectedTarget.displayName
        let fullWarning = L10n.t(
            zhHans: "检测到原版 \(targetName) 正在运行（未走代理）· \(pidList)",
            zhHant: "偵測到原版 \(targetName) 正在執行（未走代理）· \(pidList)",
            en: "Original \(targetName) Is Running (No Proxy) · \(pidList)",
            ru: "Запущен оригинальный \(targetName) (без прокси) · \(pidList)",
            lang
        )
        let compactWarning = L10n.t(
            zhHans: "原版 \(targetName) 运行中（未走代理）",
            zhHant: "原版 \(targetName) 執行中（未走代理）",
            en: "Original \(targetName) Running (No Proxy)",
            ru: "Запущен оригинал \(targetName) (без прокси)",
            lang
        )
        return HStack(spacing: 5) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption2)
                .foregroundStyle(.orange)
                .fixedSize()

            Text(compactWarning)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary.opacity(0.9))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4.5)
        .background(
            Capsule()
                .fill(Color.orange.opacity(colorScheme == .dark ? 0.16 : 0.10))
        )
        .overlay(
            Capsule()
                .strokeBorder(Color.orange.opacity(colorScheme == .dark ? 0.36 : 0.28), lineWidth: 0.75)
        )
        .help(fullWarning)
    }

    private var heroRuntimeTitle: String {
        switch appModel.selectedTarget {
        case .antigravity:
            return L10n.t(
                zhHans: "Antigravity Pilot 副本",
                zhHant: "Antigravity Pilot 副本",
                en: "Antigravity Pilot",
                ru: "Antigravity Pilot",
                lang
            )
        case .gemini:
            return L10n.t(
                zhHans: "Gemini Pilot 副本",
                zhHant: "Gemini Pilot 副本",
                en: "Gemini Pilot",
                ru: "Gemini Pilot",
                lang
            )
        }
    }

    private var showAntigravityNativeNoTunFooter: Bool {
        appModel.selectedTarget == .antigravity
            && !appModel.antigravitySourceVersion.isEmpty
            && appModel.isAntigravityNativeNoTunSupported
    }

    private var heroLaunchCard: some View {
        PilotCard(padding: 10, accentTint: heroAccentTint) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 10) {
                    Image(nsImage: PilotIconCache.baked(
                        appModel.previewIcon,
                        key: "preview-\(appModel.selectedTarget.rawValue)-\(appModel.activeIconStyle.rawValue)",
                        side: 42,
                        cornerRadius: 9.5,
                        shadowBlur: 5,
                        shadowYOffset: 1.5,
                        shadowAlpha: 0.14
                    ))
                    .frame(width: 42 + PilotIconCache.margin * 2, height: 42 + PilotIconCache.margin * 2)
                    .padding(-PilotIconCache.margin)
                    .id("\(appModel.selectedTarget.rawValue)-\(appModel.activeIconStyle.rawValue)")
                    .animation(.easeInOut(duration: 0.15), value: "\(appModel.selectedTarget.rawValue)-\(appModel.activeIconStyle.rawValue)")

                    VStack(alignment: .leading, spacing: 2.5) {
                        HStack(spacing: 6) {
                            Text(heroRuntimeTitle)
                                .font(.headline.weight(.semibold))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .minimumScaleFactor(0.9)
                            PilotStatusPill(
                                text: appModel.hotUpdateStatus.pillTitle(lang),
                                color: hotUpdatePillColor,
                                showDot: false,
                                systemImage: appModel.canHotUpdate ? "bolt.fill" : "shippingbox"
                            )
                            .fixedSize(horizontal: true, vertical: false)
                            .help(appModel.hotUpdateStatus.detailReason(lang, target: appModel.selectedTarget))
                        }
                        if appModel.isWorking {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(Color.accentColor)
                                    .frame(width: 6, height: 6)
                                    .fixedSize()
                                Text(appModel.status)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(Color.accentColor)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                        } else {
                            HStack(spacing: 5) {
                                Text(appModel.runtimeSummary)
                                    .font(.caption)
                                    .foregroundStyle(runtimeSummaryColor)
                                    .lineLimit(1)
                                    .truncationMode(.tail)

                                antigravityCheckButton

                                if appModel.runtimeStatusKind != .missingSource {
                                    Text("·")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                        .fixedSize()
                                    heroSigningBadge
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .layoutPriority(0)

                    HStack(spacing: 6) {
                        Button {
                            lockedIdleButtonTitle = idlePrimaryButtonTitle
                            appModel.saveAndStart(
                                forceRebuild: false,
                                terminateRunningFirst: !appModel.runningInstances.isEmpty
                            ) {
                                onHideToMenuBar()
                            }
                        } label: {
                            ZStack {
                                HStack(spacing: 5) {
                                    Image(systemName: appModel.canHotUpdate ? "bolt.fill" : "play.fill")
                                        .font(.caption.weight(.semibold))
                                    Text(lockedIdleButtonTitle ?? idlePrimaryButtonTitle)
                                        .fontWeight(.semibold)
                                        .lineLimit(1)
                                }
                                .opacity(appModel.isWorking ? 0 : 1)

                                if appModel.isWorking {
                                    HStack(spacing: 6) {
                                        ProgressView()
                                            .controlSize(.small)
                                        Text(workingPrimaryButtonTitle)
                                            .fontWeight(.semibold)
                                            .lineLimit(1)
                                    }
                                }
                            }
                            .frame(minWidth: 108)
                            .padding(.horizontal, 4)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .fixedSize(horizontal: true, vertical: false)
                        .disabled(isBusy)

                        if appModel.hasInstalledRuntimeCopy {
                            Menu {
                                Button {
                                    appModel.revealRuntimeCopyInFinder()
                                } label: {
                                    Label(
                                        L10n.t(
                                            zhHans: "在 Finder 中显示副本",
                                            zhHant: "在 Finder 中顯示副本",
                                            en: "Reveal Copy in Finder",
                                            ru: "Показать копию в Finder",
                                            lang
                                        ),
                                        systemImage: "folder"
                                    )
                                }

                                Button {
                                    appModel.saveAndStart(
                                        forceRebuild: true,
                                        terminateRunningFirst: !appModel.runningInstances.isEmpty
                                    ) {
                                        onHideToMenuBar()
                                    }
                                } label: {
                                    Label(
                                        L10n.t(
                                            zhHans: "强制完整重建副本",
                                            zhHant: "強制完整重建副本",
                                            en: "Force Full Rebuild",
                                            ru: "Полная пересборка копии",
                                            lang
                                        ),
                                        systemImage: "arrow.triangle.2.circlepath"
                                    )
                                }

                                Divider()

                                Button(role: .destructive) {
                                    pendingUninstallTarget = appModel.selectedTarget
                                } label: {
                                    Label(
                                        L10n.t(
                                            zhHans: "卸载代理副本…",
                                            zhHant: "解除安裝代理副本…",
                                            en: "Uninstall Copy…",
                                            ru: "Удалить копию…",
                                            lang
                                        ),
                                        systemImage: "trash"
                                    )
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 28, height: 28)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.055))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.11), lineWidth: 0.75)
                                    )
                            }
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                            .fixedSize()
                            .disabled(isBusy)
                            .help(L10n.t(
                                zhHans: "副本操作（显示 / 强制重建 / 卸载副本）",
                                zhHant: "副本操作（顯示 / 強制重建 / 解除安裝副本）",
                                en: "Copy actions (Reveal / Force Rebuild / Uninstall Copy)",
                                ru: "Действия с копией (Finder / Пересборка / Удаление)",
                                lang
                            ))
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(2)
                }

                Divider()

                HStack(spacing: 10) {
                    PilotHealthChainView(report: appModel.healthReport, config: appModel.config)

                    HStack(spacing: 4) {
                        Button {
                            appModel.checkProxyHealth()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11.5, weight: .medium))
                                .applyPulseSymbolEffect(appModel.healthReport.level == .checking)
                        }
                        .buttonStyle(PilotSubtleButtonStyle(size: .icon))
                        .help(L10n.t("立即重测三阶代理健康", "Re-run 3-stage proxy health probe", lang))

                        Button {
                            let willOpen = !showHealthPopover
                            showHealthPopover = willOpen
                            if willOpen {
                                appModel.checkProxyHealth()
                            }
                        } label: {
                            Image(systemName: "info.circle")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .buttonStyle(
                            PilotSubtleButtonStyle(
                                size: .icon,
                                tint: showHealthPopover ? .accentColor : nil,
                                isActive: showHealthPopover
                            )
                        )
                        .help(L10n.t("查看三阶诊断详情", "View 3-stage diagnostic details", lang))
                        .popover(isPresented: $showHealthPopover, arrowEdge: .bottom) {
                            healthDetailPopover
                        }
                    }
                }

                if showAntigravityNativeNoTunFooter {
                    antigravityNativeNoTunFooterStrip
                }
            }
        }
    }

    private var uninstallAlertTitle: String {
        let name = pendingUninstallTarget?.displayName ?? appModel.selectedTarget.displayName
        return L10n.t(
            zhHans: "卸载 \(name) 代理副本？",
            zhHant: "解除安裝 \(name) 代理副本？",
            en: "Uninstall \(name) Runtime Copy?",
            ru: "Удалить копию \(name)?",
            lang
        )
    }

    private var antigravityNativeNoTunFooterStrip: some View {
        let ver = appModel.antigravitySourceVersion
        return HStack(spacing: 7) {
            Button {
                showNativeNoTunInfoPopover.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(
                            (showNativeNoTunInfoPopover || isHoveringNativeNoTunInfo)
                                ? Color.accentColor
                                : Color.accentColor.opacity(0.92)
                        )
                        .scaleEffect(isHoveringNativeNoTunInfo ? 1.08 : 1.0)
                        .animation(.easeOut(duration: 0.12), value: isHoveringNativeNoTunInfo)
                        .fixedSize()

                    Text(L10n.t(
                        zhHans: "Antigravity \(ver) 已原生支持不开 TUN 走系统代理",
                        zhHant: "Antigravity \(ver) 已原生支援不開 TUN 走系統代理",
                        en: "Antigravity \(ver) natively supports system proxy without TUN",
                        ru: "Antigravity \(ver) нативно работает с системным прокси без TUN",
                        lang
                    ))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.primary.opacity(isHoveringNativeNoTunInfo ? 1.0 : 0.88))
                    .lineLimit(1)
                    .truncationMode(.tail)
                }
                .padding(.vertical, 1)
                .padding(.horizontal, 3)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(
                            (showNativeNoTunInfoPopover || isHoveringNativeNoTunInfo)
                                ? Color.accentColor.opacity(colorScheme == .dark ? 0.18 : 0.12)
                                : Color.clear
                        )
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                isHoveringNativeNoTunInfo = hovering
            }
            .help(L10n.t(
                zhHans: "点击查看原生免 TUN 说明与继续使用 Pilot 的适用场景",
                zhHant: "點擊查看原生免 TUN 說明與繼續使用 Pilot 的適用場景",
                en: "Click to learn why native proxy is supported and when to keep using Pilot",
                ru: "Нажмите, чтобы узнать подробности о нативном прокси и сценариях Pilot",
                lang
            ))
            .popover(isPresented: $showNativeNoTunInfoPopover, arrowEdge: .bottom) {
                antigravityNativeNoTunInfoPopover
            }

            Spacer(minLength: 4)

            Button {
                showNativeNoTunInfoPopover = false
                withAnimation(.easeOut(duration: 0.14)) {
                    appModel.selectTarget(.gemini)
                }
            } label: {
                HStack(spacing: 3) {
                    Text(L10n.t(
                        zhHans: "切去 Gemini",
                        zhHant: "切去 Gemini",
                        en: "Switch to Gemini",
                        ru: "К Gemini",
                        lang
                    ))
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 8.5, weight: .bold))
                }
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color.accentColor.opacity(0.13))
                )
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .disabled(isBusy)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.accentColor.opacity(colorScheme == .dark ? 0.12 : 0.075))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(colorScheme == .dark ? 0.28 : 0.20), lineWidth: 0.75)
        )
    }

    private var antigravityNativeNoTunInfoPopover: some View {
        let ver = appModel.antigravitySourceVersion
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "info.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                Text(L10n.t(
                    zhHans: "Antigravity \(ver) 原生免 TUN 说明",
                    zhHant: "Antigravity \(ver) 原生免 TUN 說明",
                    en: "Antigravity \(ver) Native Proxy Notice",
                    ru: "Нативный прокси в Antigravity \(ver)",
                    lang
                ))
                .font(.subheadline.weight(.semibold))
            }

            Text(L10n.t(
                zhHans: "自 Antigravity 2.39.0 起，官方已原生支持直接跟随 macOS 系统代理。如果只需要「不开 TUN 连网」，直接运行原版 Antigravity 即可，无需必须通过代理副本启动。",
                zhHant: "自 Antigravity 2.39.0 起，官方已原生支援直接跟隨 macOS 系統代理。若只需要「不開 TUN 連網」，直接執行原版 Antigravity 即可，無需必須透過代理副本啟動。",
                en: "Starting with Antigravity 2.39.0, the official app natively follows the macOS system proxy. If you only need TUN-free connectivity, you can run the original Antigravity directly without a proxied runtime copy.",
                ru: "Начиная с Antigravity 2.39.0, приложение нативно использует системный прокси macOS. Если нужен только доступ без TUN, можно запускать оригинальный Antigravity без прокси-копии.",
                lang
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.t(
                    zhHans: "如果你仍有以下需求，可继续使用 Antigravity Pilot：",
                    zhHant: "若你仍有以下需求，可繼續使用 Antigravity Pilot：",
                    en: "Keep using Antigravity Pilot if you still need:",
                    ru: "Продолжайте использовать Antigravity Pilot, если вам нужны:",
                    lang
                ))
                .font(.caption.weight(.semibold))

                nativeNoTunBullet(
                    title: L10n.t(
                        zhHans: "独立手动代理 / 多套方案",
                        zhHant: "獨立手動代理 / 多套方案",
                        en: "Independent manual proxy & profiles",
                        ru: "Отдельный ручной прокси и профили",
                        lang
                    ),
                    detail: L10n.t(
                        zhHans: "不改动系统全局代理，支持独立 SOCKS5 端口、RFC 1929 账密与自定义 NO_PROXY。",
                        zhHant: "不改動系統全域代理，支援獨立 SOCKS5 連接埠、RFC 1929 帳密與自訂 NO_PROXY。",
                        en: "Custom SOCKS5 ports, RFC 1929 auth, and NO_PROXY rules without changing system proxy.",
                        ru: "Свой SOCKS5-порт, авторизация RFC 1929 и NO_PROXY без изменения системного прокси.",
                        lang
                    )
                )
                nativeNoTunBullet(
                    title: L10n.t(
                        zhHans: "菜单栏实时监控 & 长任务防休眠",
                        zhHant: "選單列即時監控 & 長任務防休眠",
                        en: "Menu bar live metrics & sleep guard",
                        ru: "Индикаторы в строке меню и защита от сна",
                        lang
                    ),
                    detail: L10n.t(
                        zhHans: "常驻显示上下文 / 5h & 7d 配额，Agent 运行期间自动阻止系统休眠（允许息屏）。",
                        zhHant: "常駐顯示上下文 / 5h & 7d 配額，Agent 執行期間自動阻止系統休眠（允許息屏）。",
                        en: "Always-on context & 5h/7d quota stats with automatic idle-sleep prevention while running.",
                        ru: "Контекст и квоты 5h/7d в строке меню + защита от сна во время работы агента.",
                        lang
                    )
                )
                nativeNoTunBullet(
                    title: L10n.t(
                        zhHans: "原生系统通知与账单看板",
                        zhHant: "原生系統通知與帳單看板",
                        en: "Native notifications & usage billing",
                        ru: "Уведомления macOS и учёт расходов",
                        lang
                    ),
                    detail: L10n.t(
                        zhHans: "任务完成/异常、等待审批、低配额/高上下文提醒，以及 0 Token 刷新的应用内看板。",
                        zhHant: "任務完成/異常、等待審批、低配額/高上下文提醒，以及 0 Token 重新整理的應用內看板。",
                        en: "Task/approval/quota/context alerts plus the 0-token in-app MCP dashboard.",
                        ru: "Уведомления о задачах, квотах и контексте, а также встроенная панель MCP (0 токенов).",
                        lang
                    )
                )
                nativeNoTunBullet(
                    title: L10n.t(
                        zhHans: "独立 Dock 图标区分",
                        zhHant: "獨立 Dock 圖示區分",
                        en: "Distinct Dock icon styles",
                        ru: "Отдельная иконка в Dock",
                        lang
                    ),
                    detail: L10n.t(
                        zhHans: "保留角标或 Pilot 猫咪图标样式以便区分。",
                        zhHant: "保留角標或 Pilot 貓咪圖示樣式以便區分。",
                        en: "Keep Badged or Pilot icon styling on the runtime copy.",
                        ru: "Стиль со значком или иконкой Pilot для отличия от оригинала.",
                        lang
                    )
                )
            }
            .padding(9)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.04))
            )

            HStack(spacing: 8) {
                Text(L10n.t(
                    zhHans: "仅用监控/通知时，可随时卸载代理副本，不影响原版应用。",
                    zhHant: "僅用監控/通知時，可隨時解除安裝代理副本，不影響原版應用。",
                    en: "If you only use monitoring/alerts, you can safely uninstall the copy anytime.",
                    ru: "Если нужен только мониторинг, копию можно безопасно удалить в любой момент.",
                    lang
                ))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

                if appModel.hasInstalledRuntimeCopy {
                    Spacer(minLength: 4)
                    Button {
                        showNativeNoTunInfoPopover = false
                        pendingUninstallTarget = .antigravity
                    } label: {
                        Text(L10n.t(
                            zhHans: "去卸载副本",
                            zhHant: "去解除安裝副本",
                            en: "Uninstall Copy",
                            ru: "Удалить копию",
                            lang
                        ))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.red)
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                }
            }
        }
        .padding(14)
        .frame(width: 390)
    }

    private func nativeNoTunBullet(title: String, detail: String) -> some View {
        let sep = (lang.resolved == .zhHans || lang.resolved == .zhHant) ? "：" : ": "
        return HStack(alignment: .top, spacing: 6) {
            Text("•")
                .font(.caption.weight(.bold))
                .foregroundStyle(Color.accentColor)
            (Text(title).font(.caption.weight(.semibold)) + Text(sep).font(.caption) + Text(detail).font(.caption).foregroundColor(.secondary))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var proxySettingsCard: some View {
        PilotCard(padding: 10, fillHeight: true) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Label(L10n.t("核心代理配置", "Core Proxy Settings", lang), systemImage: "network")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    Button {
                        showProxyDefaultsTipPopover.toggle()
                    } label: {
                        Image(systemName: "info.circle")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(
                                showProxyDefaultsTipPopover
                                    ? Color.accentColor
                                    : (isHoveringProxyTip ? .primary : .secondary)
                            )
                            .frame(width: 20, height: 20)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in
                        isHoveringProxyTip = hovering
                    }
                    .help(L10n.t(
                        zhHans: "默认配置说明：多数情况直接使用默认即可",
                        zhHant: "預設設定說明：多數情況直接使用預設即可",
                        en: "Default settings tip: works out of the box for most setups",
                        ru: "Подсказка: обычно достаточно настроек по умолчанию",
                        lang
                    ))
                    .popover(isPresented: $showProxyDefaultsTipPopover, arrowEdge: .bottom) {
                        proxyDefaultsTipPopover
                    }
                }

                PilotSegmentedControl(
                    options: [
                        (L10n.t(zhHans: "跟随系统代理", zhHant: "跟隨系統代理", en: "macOS System", ru: "Системный", lang), ProxyMode.followSystem),
                        (L10n.t(zhHans: "手动配置", zhHant: "手動設定", en: "Manual", ru: "Вручную", lang), ProxyMode.manual)
                    ],
                    selection: $appModel.config.proxyMode
                )

                if appModel.config.proxyMode == .followSystem {
                    followSystemProxySection
                } else {
                    manualProxySection
                }

                HStack(spacing: 5) {
                    Image(systemName: "link")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.tertiary)
                    Text(effectiveRedactedHookURL)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    Spacer(minLength: 4)
                    cliCopyInlineButton
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.primary.opacity(0.035))
                )
            }
            .frame(maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var followSystemProxySection: some View {
        VStack(alignment: .leading, spacing: 7) {
            PilotRecessedBox(padding: 9) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(systemSnapshotStatusColor)
                            .frame(width: 6.5, height: 6.5)
                        Text(L10n.t(
                            zhHans: "macOS 系统代理快照",
                            zhHant: "macOS 系統代理快照",
                            en: "macOS System Proxy",
                            ru: "Системный прокси macOS",
                            lang
                        ))
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)

                        Spacer(minLength: 4)

                        Button {
                            refreshSystemProxySnapshot()
                            appModel.checkProxyHealth()
                        } label: {
                            HStack(spacing: 3.5) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .applyPulseSymbolEffect(appModel.healthReport.level == .checking)
                                Text(L10n.t(
                                    zhHans: "刷新",
                                    zhHant: "重新整理",
                                    en: "Refresh",
                                    ru: "Обновить",
                                    lang
                                ))
                                .font(.caption2.weight(.medium))
                                .lineLimit(1)
                            }
                        }
                        .buttonStyle(PilotSubtleButtonStyle(size: .compact))
                        .fixedSize()
                        .help(L10n.t(
                            zhHans: "重新读取 macOS 系统代理并重测连通性",
                            zhHant: "重新讀取 macOS 系統代理並重測連線",
                            en: "Re-read macOS system proxy and probe health",
                            ru: "Перечитать системный прокси macOS и проверить связь",
                            lang
                        ))
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        systemProxyEndpointRow(
                            label: "SOCKS5",
                            enabled: systemProxySnapshot.isSocksEnabled,
                            host: systemProxySnapshot.socksHost,
                            port: systemProxySnapshot.socksPort
                        )
                        systemProxyEndpointRow(
                            label: "HTTP/S",
                            enabled: systemProxySnapshot.isHttpEnabled,
                            host: systemProxySnapshot.httpHost,
                            port: systemProxySnapshot.httpPort
                        )
                    }
                }
            }

            if systemProxySnapshot.hasHttpOnlyWarning {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Text(L10n.t(
                        zhHans: "系统代理仅开启了 HTTP/HTTPS，未启用 SOCKS5。dylib 钩子需 SOCKS5 才能接管主网络，当前将回退到手动地址。",
                        zhHant: "系統代理僅開啟了 HTTP/HTTPS，未啟用 SOCKS5。dylib 鉤子需 SOCKS5 才能接管主網路，目前將回退至手動位址。",
                        en: "macOS System Proxy has HTTP/HTTPS enabled without SOCKS5. The dylib hook requires SOCKS5; falling back to manual host/port.",
                        ru: "В системном прокси macOS включён только HTTP/HTTPS без SOCKS5. Хуку dylib нужен SOCKS5; используется ручной адрес.",
                        lang
                    ))
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.orange.opacity(0.10))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.orange.opacity(0.24), lineWidth: 1)
                )
            } else if systemProxySnapshot.resolved == nil {
                Text(L10n.t(
                    zhHans: "当前未检测到已启用的 macOS SOCKS5 系统代理，将回退使用手动地址 \(appModel.config.displayHookHostPort)。",
                    zhHant: "目前未偵測到已啟用的 macOS SOCKS5 系統代理，將回退使用手動位址 \(appModel.config.displayHookHostPort)。",
                    en: "No active macOS SOCKS5 proxy detected. Falling back to manual endpoint \(appModel.config.displayHookHostPort).",
                    ru: "Активный системный SOCKS5 прокси macOS не найден. Используется ручной адрес \(appModel.config.displayHookHostPort).",
                    lang
                ))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            let noProxyRuleCount = appModel.config.noProxy
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .count

            HStack(spacing: 6) {
                Text("NO_PROXY")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: true, vertical: false)

                Text(L10n.t(
                    zhHans: "\(noProxyRuleCount) 条规则",
                    zhHant: "\(noProxyRuleCount) 條規則",
                    en: noProxyRuleCount == 1 ? "1 rule" : "\(noProxyRuleCount) rules",
                    ru: "Правил: \(noProxyRuleCount)",
                    lang
                ))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.primary.opacity(0.06)))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

                Spacer(minLength: 4)

                Button {
                    onOpenTab(.settings)
                } label: {
                    HStack(spacing: 3) {
                        Text(L10n.t(zhHans: "编辑", zhHant: "編輯", en: "Edit", ru: "Изменить", lang))
                            .font(.caption2.weight(.medium))
                            .lineLimit(1)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8.5, weight: .semibold))
                            .opacity(0.75)
                    }
                }
                .buttonStyle(PilotSubtleButtonStyle(size: .compact))
                .fixedSize()
            }
            .help(appModel.config.noProxy)
        }
    }

    private func systemProxyEndpointRow(label: String, enabled: Bool, host: String?, port: Int?) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 50, alignment: .leading)
            if enabled, let host, !host.isEmpty, let port, (1...65535).contains(port) {
                Text(verbatim: "\(ProxyConfig.formatURLHost(ProxyConfig.normalizeHost(host))):\(port)")
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else {
                Text(L10n.t(zhHans: "未启用", zhHant: "未啟用", en: "Disabled", ru: "Выкл.", lang))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
        }
    }

    private var systemSnapshotStatusColor: Color {
        if systemProxySnapshot.resolved != nil {
            return .green
        }
        if systemProxySnapshot.hasHttpOnlyWarning {
            return .orange
        }
        return .secondary
    }

    private var manualProxySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            proxyProfileBar

            VStack(spacing: 6) {
                configFieldRow(L10n.t("代理 Host", "Proxy Host", lang)) {
                    PilotTextField(placeholder: "127.0.0.1", text: $appModel.config.host)
                }

                configFieldRow(L10n.t("SOCKS5 端口", "SOCKS5 Port", lang)) {
                    PilotPortTextField(placeholder: "7890", value: $appModel.config.hookPort)
                }

                configFieldRow(L10n.t("ENV 协议", "ENV Scheme", lang)) {
                    PilotSegmentedControl(
                        options: [("http", "http"), ("socks5", "socks5")],
                        selection: $appModel.config.envScheme
                    )
                }

                configFieldRow(L10n.t("ENV 端口", "ENV Port", lang)) {
                    PilotPortTextField(placeholder: "7890", value: $appModel.config.envPort)
                }
            }

            Divider()

            configFieldRow(L10n.t("常用预设", "Presets", lang)) {
                PilotPresetMenuButton(
                    options: portPresets.map {
                        PilotPresetMenuButton.Option(id: $0.id, shortTitle: $0.shortTitle, fullTitle: $0.title)
                    },
                    selectedId: selectedPresetId,
                    customTitle: L10n.t("自定义", "Custom", lang)
                ) { newId in
                    if let preset = portPresets.first(where: { $0.id == newId }) {
                        appModel.config.hookPort = preset.hookPort
                        appModel.config.envScheme = preset.envScheme
                        appModel.config.envPort = preset.envPort
                        appModel.config.syncActiveProfileFromTopLevelFields()
                    }
                }
            }

            socksAuthDisclosureSection
        }
    }

    private var profileControlFill: Color {
        colorScheme == .dark ? Color.white.opacity(0.09) : Color(NSColor.controlBackgroundColor)
    }

    private var profileControlStroke: Color {
        Color.primary.opacity(colorScheme == .dark ? 0.22 : 0.16)
    }

    private var cliCopyInlineButton: some View {
        Button {
            copyCLIProxyCommand()
            withAnimation(.easeInOut(duration: 0.15)) {
                didCopyCLI = true
            }
            cliCopyFlashTask?.cancel()
            cliCopyFlashTask = Task {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.15)) {
                    didCopyCLI = false
                }
            }
        } label: {
            HStack(spacing: 3.5) {
                Image(systemName: didCopyCLI ? "checkmark" : "terminal")
                    .font(.system(size: 9.5, weight: .semibold))
                Text(
                    didCopyCLI
                        ? L10n.t(zhHans: "已复制", zhHant: "已複製", en: "Copied", ru: "Скопир.", lang)
                        : L10n.t(zhHans: "复制 CLI", zhHant: "複製 CLI", en: "Copy CLI", ru: "Копир. CLI", lang)
                )
                .font(.caption2.weight(.medium))
                .lineLimit(1)
            }
        }
        .buttonStyle(
            PilotSubtleButtonStyle(
                size: .compact,
                tint: didCopyCLI ? .green : nil,
                isActive: didCopyCLI
            )
        )
        .fixedSize()
        .help(L10n.t(
            zhHans: "复制终端 export 环境变量命令（HTTP_PROXY / HTTPS_PROXY / ALL_PROXY / NO_PROXY）用于 agy CLI",
            zhHant: "複製終端機 export 環境變數指令（HTTP_PROXY / HTTPS_PROXY / ALL_PROXY / NO_PROXY）用於 agy CLI",
            en: "Copy terminal export env vars (HTTP_PROXY / HTTPS_PROXY / ALL_PROXY / NO_PROXY) for agy CLI",
            ru: "Скопировать команду export (HTTP_PROXY / HTTPS_PROXY / ALL_PROXY / NO_PROXY) для agy CLI",
            lang
        ))
    }

    private var proxyProfileBar: some View {
        configFieldRow(L10n.t(
            zhHans: "配置方案",
            zhHant: "設定方案",
            en: "Profile",
            ru: "Профиль",
            lang
        )) {
            HStack(spacing: 4) {
                Menu {
                    ForEach(appModel.config.profiles) { profile in
                        Button {
                            switchToProfile(id: profile.id)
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
                    HStack(spacing: 6) {
                        Text(activeProfile?.name ?? "Default")
                            .font(.callout)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity)
                    .frame(height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(profileControlFill)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(profileControlStroke, lineWidth: 0.75)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(maxWidth: .infinity)

                Button {
                    newProfileName = ""
                    showNewProfilePopover = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 22, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(profileControlFill)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(profileControlStroke, lineWidth: 0.75)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)
                .fixedSize()
                .help(L10n.t(
                    zhHans: "基于当前配置新建方案",
                    zhHant: "基於目前設定新增方案",
                    en: "Create profile from current settings",
                    ru: "Создать профиль из текущих настроек",
                    lang
                ))
                .popover(isPresented: $showNewProfilePopover, arrowEdge: .bottom) {
                    newProfilePopover
                }

                Menu {
                    Button {
                        renameProfileName = activeProfile?.name ?? ""
                        showRenameProfilePopover = true
                    } label: {
                        Label(L10n.t(
                            zhHans: "重命名当前方案…",
                            zhHant: "重新命名目前方案…",
                            en: "Rename Profile…",
                            ru: "Переименовать профиль…",
                            lang
                        ), systemImage: "pencil")
                    }

                    Divider()

                    Button(role: .destructive) {
                        deleteActiveProfile()
                    } label: {
                        Label(L10n.t(
                            zhHans: "删除当前方案",
                            zhHant: "刪除目前方案",
                            en: "Delete Profile",
                            ru: "Удалить профиль",
                            lang
                        ), systemImage: "trash")
                    }
                    .disabled(appModel.config.profiles.count <= 1)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 22, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(profileControlFill)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(profileControlStroke, lineWidth: 0.75)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(L10n.t(
                    zhHans: "重命名或删除配置方案",
                    zhHant: "重新命名或刪除設定方案",
                    en: "Rename or delete profile",
                    ru: "Переименовать или удалить профиль",
                    lang
                ))
                .popover(isPresented: $showRenameProfilePopover, arrowEdge: .bottom) {
                    renameProfilePopover
                }
            }
        }
    }

    private var socksAuthDisclosureSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    isSocksAuthExpanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "key")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(L10n.t(
                        zhHans: "SOCKS5 认证（可选）",
                        zhHant: "SOCKS5 驗證（可選）",
                        en: "SOCKS5 Auth (Optional)",
                        ru: "SOCKS5 авторизация (опц.)",
                        lang
                    ))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                    if !isSocksAuthExpanded && hasConfiguredSocksAuth {
                        Text(L10n.t(
                            zhHans: "已配置",
                            zhHant: "已設定",
                            en: "Set",
                            ru: "Задано",
                            lang
                        ))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.accentColor.opacity(0.12)))
                    }

                    Spacer(minLength: 4)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isSocksAuthExpanded ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isSocksAuthExpanded {
                VStack(spacing: 5) {
                    configFieldRow(L10n.t(
                        zhHans: "用户名",
                        zhHant: "使用者名稱",
                        en: "Username",
                        ru: "Логин",
                        lang
                    )) {
                        PilotTextField(
                            placeholder: L10n.t(zhHans: "留空禁用认证", zhHant: "留空停用驗證", en: "Optional", ru: "Необязательно", lang),
                            text: $appModel.config.socksUsername
                        )
                    }

                    configFieldRow(L10n.t(
                        zhHans: "密码",
                        zhHant: "密碼",
                        en: "Password",
                        ru: "Пароль",
                        lang
                    )) {
                        PilotSecureField(
                            placeholder: L10n.t(zhHans: "仅存钥匙串", zhHant: "僅存鑰匙圈", en: "Keychain only", ru: "Только в Keychain", lang),
                            text: $socksPassword
                        )
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(.top, 2)
    }

    private var newProfilePopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.t(
                zhHans: "新建代理配置方案",
                zhHant: "新增代理設定方案",
                en: "New Proxy Profile",
                ru: "Новый профиль прокси",
                lang
            ))
            .font(.callout.weight(.semibold))

            TextField(
                L10n.t(zhHans: "例如：公司网络 / 机场", zhHant: "例如：公司網路 / 節點", en: "e.g. Work / Home", ru: "Например: Работа / Дом", lang),
                text: $newProfileName
            )
            .textFieldStyle(.roundedBorder)
            .onSubmit {
                createProfileFromCurrentSettings()
            }

            HStack {
                Spacer()
                Button(L10n.t(zhHans: "取消", zhHant: "取消", en: "Cancel", ru: "Отмена", lang)) {
                    showNewProfilePopover = false
                }
                .controlSize(.small)

                Button(L10n.t(zhHans: "创建", zhHant: "建立", en: "Create", ru: "Создать", lang)) {
                    createProfileFromCurrentSettings()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(12)
        .frame(width: 240)
    }

    private var renameProfilePopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.t(
                zhHans: "重命名配置方案",
                zhHant: "重新命名設定方案",
                en: "Rename Proxy Profile",
                ru: "Переименовать профиль",
                lang
            ))
            .font(.callout.weight(.semibold))

            TextField(
                L10n.t(zhHans: "方案名称", zhHant: "方案名稱", en: "Profile Name", ru: "Имя профиля", lang),
                text: $renameProfileName
            )
            .textFieldStyle(.roundedBorder)
            .onSubmit {
                commitRenameActiveProfile()
            }

            HStack {
                Spacer()
                Button(L10n.t(zhHans: "取消", zhHant: "取消", en: "Cancel", ru: "Отмена", lang)) {
                    showRenameProfilePopover = false
                }
                .controlSize(.small)

                Button(L10n.t(zhHans: "保存", zhHant: "儲存", en: "Save", ru: "Сохранить", lang)) {
                    commitRenameActiveProfile()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(renameProfileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(12)
        .frame(width: 240)
    }

    private func configFieldRow<Control: View>(_ title: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(width: 96, alignment: .leading)
                .lineLimit(1)
            control()
                .frame(maxWidth: .infinity)
        }
    }

    private var proxyDefaultsTipPopover: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(
                L10n.t(
                    zhHans: "默认配置说明",
                    zhHant: "預設設定說明",
                    en: "Default Configuration Tip",
                    ru: "Подсказка по настройке",
                    lang
                ),
                systemImage: "lightbulb.fill"
            )
            .font(.callout.weight(.semibold))
            .foregroundStyle(.primary)

            Divider()

            Text(
                L10n.t(
                    zhHans: "默认配置（127.0.0.1:7890）已适配 Clash / Mihomo 等常见代理工具的默认端口，大多数情况下无需修改即可直接使用。如使用其他代理软件或自定义端口，可在下方「常用预设」中一键切换，或按实际端口手动填写。",
                    zhHant: "預設設定（127.0.0.1:7890）已適配 Clash / Mihomo 等常見代理工具的預設連接埠，大多數情況下無需修改即可直接使用。如使用其他代理軟體或自訂連接埠，可在下方「常用預設」中一鍵切換，或依實際連接埠手動填寫。",
                    en: "The defaults (127.0.0.1:7890) work out of the box for most Clash / Mihomo setups—no changes needed. If you use another proxy client or a custom port, pick one from Presets below or enter your actual port.",
                    ru: "Настройки по умолчанию (127.0.0.1:7890) сразу подходят для большинства клиентов Clash / Mihomo — обычно менять их не нужно. Для других клиентов или портов выберите вариант в «Пресеты» ниже или укажите свой порт.",
                    lang
                )
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(13)
        .frame(width: 280)
    }

    private var iconStyleCard: some View {
        let target = appModel.selectedTarget
        let activeStyle = appModel.activeIconStyle
        let keyPrefix = target.rawValue
        return PilotCard(padding: 10, fillHeight: true) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Label(L10n.t("应用图标样式", "App Icon Style", lang), systemImage: "app.badge")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(target.displayName)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }

                VStack(spacing: 5) {
                    iconPreviewRow(
                        cacheKey: "\(keyPrefix)-option-badged",
                        title: L10n.t(
                            zhHans: "角标",
                            zhHant: "角標",
                            en: "Badged",
                            ru: "Со значком",
                            lang
                        ),
                        badge: L10n.t(
                            zhHans: "推荐",
                            zhHant: "推薦",
                            en: "Rec.",
                            ru: "Рек.",
                            lang
                        ),
                        caption: L10n.t(
                            zhHans: "三者零撞脸",
                            zhHant: "三者零撞臉",
                            en: "Distinct from both",
                            ru: "Не путается с другими",
                            lang
                        ),
                        image: appModel.badgedRuntimeIcon(for: target),
                        selected: activeStyle == .originalWithBadge
                    ) {
                        appModel.activeIconStyle = .originalWithBadge
                    }

                    iconPreviewRow(
                        cacheKey: "\(keyPrefix)-option-original",
                        title: L10n.t(
                            zhHans: "原版",
                            zhHant: "原版",
                            en: "Original",
                            ru: "Оригинал",
                            lang
                        ),
                        caption: target == .gemini
                            ? L10n.t(
                                zhHans: "保持 Gemini 原汁原味",
                                zhHant: "保持 Gemini 原汁原味",
                                en: "Classic Gemini look",
                                ru: "Классический вид Gemini",
                                lang
                            )
                            : L10n.t(
                                zhHans: "保持官方原汁原味",
                                zhHant: "保持官方原汁原味",
                                en: "Classic Antigravity look",
                                ru: "Классический вид",
                                lang
                            ),
                        image: appModel.originalAppIcon(for: target),
                        selected: activeStyle == .original
                    ) {
                        appModel.activeIconStyle = .original
                    }

                    iconPreviewRow(
                        cacheKey: "\(keyPrefix)-option-pilot-cat",
                        title: target == .gemini ? "Gemini Pilot" : "Pilot",
                        caption: target == .gemini
                            ? L10n.t(
                                zhHans: "彩虹抱星猫",
                                zhHant: "彩虹抱星貓",
                                en: "Star-holding Pilot cat",
                                ru: "Кот со звездой Gemini",
                                lang
                            )
                            : L10n.t(
                                zhHans: "与 Pilot 同款图标",
                                zhHant: "與 Pilot 同款圖示",
                                en: "Same icon as Pilot",
                                ru: "Как значок Pilot",
                                lang
                            ),
                        image: appModel.pilotRuntimeIcon(for: target),
                        selected: activeStyle == .pilotCat
                    ) {
                        appModel.activeIconStyle = .pilotCat
                    }
                }

                Text(L10n.t(
                    zhHans: "仅影响代理副本，Pilot 本身图标不变。",
                    zhHant: "僅影響代理副本，Pilot 本身圖示不變。",
                    en: "Runtime copy only; Pilot keeps its icon.",
                    ru: "Только для копии; у Pilot свой значок.",
                    lang
                ))
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            }
            .frame(maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func iconPreviewRow(
        cacheKey: String,
        title: String,
        badge: String? = nil,
        caption: String,
        image: NSImage,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(nsImage: PilotIconCache.baked(
                    image,
                    key: cacheKey,
                    side: 32,
                    cornerRadius: 8,
                    shadowBlur: 3,
                    shadowYOffset: 1,
                    shadowAlpha: 0.10
                ))
                .frame(width: 32 + PilotIconCache.margin * 2, height: 32 + PilotIconCache.margin * 2)
                .padding(-PilotIconCache.margin)

                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 5) {
                        Text(title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(selected ? .primary : .secondary)
                            .lineLimit(1)

                        if let badge {
                            Text(badge)
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(Color.accentColor)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(
                                    Capsule()
                                        .fill(Color.accentColor.opacity(0.12))
                                )
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }

                    Text(caption)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13.5))
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary.opacity(0.35))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.10) : Color.primary.opacity(0.03))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: selected ? 1.5 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var quickActionsStrip: some View {
        if appModel.selectedTarget == .gemini {
            geminiEngineInfoStrip
        } else {
            PilotCard(padding: 8.5) {
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "puzzlepiece.extension.fill")
                            .font(.callout)
                            .foregroundStyle(.purple)
                            .frame(width: 26, height: 26)
                            .background(Color.purple.opacity(0.14))
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                        VStack(alignment: .leading, spacing: 1) {
                            Text(L10n.t("Antigravity 应用内看板", "In-App Dashboard Plugin", lang))
                                .font(.callout.weight(.medium))
                                .lineLimit(1)
                            Text(pluginSummaryText)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 6)

                    if case .notInstalled = appModel.mcpPluginStatus {
                        Button(L10n.t("一键安装", "Install", lang)) {
                            appModel.installOrUpdateMcpPlugin()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .fixedSize(horizontal: true, vertical: false)
                        .disabled(appModel.isUpdatingMcpPlugin || isBusy)
                    } else {
                        Button {
                            onOpenTab(.plugin)
                        } label: {
                            HStack(spacing: 3) {
                                Text(L10n.t(zhHans: "管理", zhHant: "管理", en: "Manage", ru: "Настроить", lang))
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9, weight: .semibold))
                                    .opacity(0.75)
                            }
                        }
                        .buttonStyle(PilotSubtleButtonStyle(size: .regular))
                        .fixedSize()
                    }
                }
            }
        }
    }

    private var geminiEngineInfoStrip: some View {
        PilotCard(padding: 8.5) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.callout)
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 26, height: 26)
                        .background(Color.accentColor.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                    VStack(alignment: .leading, spacing: 1) {
                        Text(L10n.t(
                            zhHans: "Gemini 免 TUN 代理引擎 · 零侵入用户态",
                            zhHant: "Gemini 免 TUN 代理引擎 · 零侵入使用者空間",
                            en: "Gemini TUN-Free Engine · Zero-Intrusion User-Space",
                            ru: "Движок Gemini без TUN · Пользовательский режим",
                            lang
                        ))
                        .font(.callout.weight(.medium))
                        .lineLimit(1)

                        Text(L10n.t(
                            zhHans: "通过 Network.framework 进程级 SOCKS5 上下文注入（零改动原版 / 免 Root）",
                            zhHant: "透過 Network.framework 程序級 SOCKS5 上下文注入（零改動原版 / 免 Root）",
                            en: "Process-wide Network.framework SOCKS5 context injection (source untouched, zero root)",
                            ru: "Инъекция контекста SOCKS5 в Network.framework (оригинал не изменён, без Root)",
                            lang
                        ))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    }
                }

                Spacer(minLength: 6)

                Button {
                    showGeminiEnginePopover.toggle()
                } label: {
                    HStack(spacing: 3) {
                        Text(L10n.t(zhHans: "说明", zhHant: "說明", en: "Info", ru: "Инфо", lang))
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .opacity(0.75)
                    }
                }
                .buttonStyle(PilotSubtleButtonStyle(size: .regular))
                .fixedSize()
                .popover(isPresented: $showGeminiEnginePopover, arrowEdge: .top) {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(
                            L10n.t(
                                zhHans: "Gemini 非侵入免 TUN 代理说明",
                                zhHant: "Gemini 非侵入免 TUN 代理說明",
                                en: "Gemini Zero-Intrusion Proxy Details",
                                ru: "О прокси Gemini без TUN",
                                lang
                            ),
                            systemImage: "sparkles"
                        )
                        .font(.callout.weight(.semibold))

                        Divider()

                        Text(L10n.t(
                            zhHans: "• 原版 /Applications/Gemini.app 保持 100% 只读不修改，也不触碰原版 TCC 或钥匙串条目。\n• 隔离副本构建在用户空间 ~/Library/Application Support/Antigravity Pilot/Runtime/Gemini-Pilot.app。\n• 通过 macOS 14+ 官方 Network.framework 默认隐私上下文（NW_DEFAULT_PRIVACY_CONTEXT）为整个 Gemini 进程注入 SOCKS5 代理，并配合 POSIX 钩子覆盖底层套接字，无需管理员权限或 TUN 模式。",
                            zhHant: "• 原版 /Applications/Gemini.app 保持 100% 唯讀不修改，也不觸碰原版 TCC 或鑰匙圈項目。\n• 隔離副本建置於使用者空間 ~/Library/Application Support/Antigravity Pilot/Runtime/Gemini-Pilot.app。\n• 透過 macOS 14+ 官方 Network.framework 預設隱私上下文為整個 Gemini 程序注入 SOCKS5 代理，無需管理員權限或 TUN 模式。",
                            en: "• /Applications/Gemini.app stays 100% read-only; original TCC and Keychain entries are never touched.\n• Isolated copy lives under ~/Library/Application Support/Antigravity Pilot/Runtime/Gemini-Pilot.app.\n• Injects SOCKS5 via macOS 14+ Network.framework default privacy context + POSIX connect hook with zero root privileges or TUN mode.",
                            ru: "• Оригинальный /Applications/Gemini.app не изменяется; записи TCC и Keychain не затрагиваются.\n• Изолированная копия хранится в ~/Library/Application Support/Antigravity Pilot/Runtime/Gemini-Pilot.app.\n• Прокси SOCKS5 внедряется через Network.framework (NW_DEFAULT_PRIVACY_CONTEXT) и POSIX-хук без прав root и режима TUN.",
                            lang
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(13)
                    .frame(width: 320)
                }
            }
        }
    }

    private var isPersistentSigningEnabledAndReady: Bool {
        appModel.config.signingMode == .localSelfSigned && appModel.localSigningStatus.isReady
    }

    private var needsRebuildForSigning: Bool {
        isPersistentSigningEnabledAndReady
            && FileManager.default.fileExists(atPath: appModel.support.runtimeApp(for: appModel.selectedTarget).path)
            && (appModel.runtimeBundleIsAdHoc || appModel.hotUpdateStatus == .signingIdentityChanged)
    }

    private var heroSigningBadge: some View {
        let iconName: String = {
            if isPersistentSigningEnabledAndReady {
                return needsRebuildForSigning ? "exclamationmark.shield.fill" : "checkmark.shield.fill"
            }
            return "shield"
        }()
        let iconColor: Color = {
            if isPersistentSigningEnabledAndReady {
                return needsRebuildForSigning ? .orange : .green
            }
            return isHoveringSigningTip ? .primary : .secondary
        }()
        let textColor: Color = {
            if isPersistentSigningEnabledAndReady {
                return needsRebuildForSigning ? .orange : .green
            }
            return isHoveringSigningTip ? .primary : .secondary
        }()
        let labelText: String = {
            if isPersistentSigningEnabledAndReady {
                return needsRebuildForSigning
                    ? L10n.t(zhHans: "待重建生效", zhHant: "待重建生效", en: "Rebuild Needed", ru: "Пересборка", lang)
                    : L10n.t(zhHans: "固定签名", zhHant: "固定簽章", en: "Persistent", ru: "Пост. подпись", lang)
            }
            return L10n.t(zhHans: "临时签名", zhHant: "臨時簽章", en: "Ad-hoc", ru: "Врем. подпись", lang)
        }()

        return Button {
            showSigningTipPopover.toggle()
        } label: {
            HStack(spacing: 3) {
                Image(systemName: iconName)
                    .foregroundStyle(iconColor)
                Text(labelText)
                    .foregroundStyle(textColor)
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .font(.caption2.weight(.medium))
            .fixedSize(horizontal: true, vertical: false)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHoveringSigningTip = hovering
        }
        .help(L10n.t(
            zhHans: "查看副本签名状态、开启固定签名的优点与所需验证",
            zhHant: "查看副本簽章狀態、開啟固定簽章的優點與所需驗證",
            en: "View runtime signing status, benefits, and setup requirements",
            ru: "Статус подписи копии, преимущества и требования",
            lang
        ))
        .popover(isPresented: $showSigningTipPopover, arrowEdge: .bottom) {
            PersistentSigningTipPopover(
                actionTitle: isPersistentSigningEnabledAndReady
                    ? L10n.t(zhHans: "前往高级设置管理 ›", zhHant: "前往進階設定管理 ›", en: "Manage in Settings ›", ru: "Настройки подписи ›", lang)
                    : L10n.t(zhHans: "前往高级设置开启 ›", zhHant: "前往進階設定開啟 ›", en: "Enable in Settings ›", ru: "Включить в настройках ›", lang),
                onAction: {
                    showSigningTipPopover = false
                    appModel.requestOpenMaintenanceSettings()
                }
            )
        }
    }

    private var pluginSummaryText: String {
        switch appModel.mcpPluginStatus {
        case .notInstalled:
            return L10n.t("未安装（支持边栏全屏 + 对话辅助面板）", "Not installed (sidebar view + aux pane)", lang)
        case .installedCurrent(let ver):
            return L10n.t(
                zhHans: "已安装 v\(ver) · 自动发现生效中",
                zhHant: "已安裝 v\(ver) · 自動探索生效中",
                en: "Installed v\(ver) · Auto-discovery active",
                ru: "Установлен v\(ver) · Автообнаружение активно",
                lang
            )
        case .updateAvailable(_, let bundled):
            return L10n.t(
                zhHans: "有新版本 v\(bundled) 可更新",
                zhHant: "有新版本 v\(bundled) 可更新",
                en: "Update available: v\(bundled)",
                ru: "Доступно обновление: v\(bundled)",
                lang
            )
        case .unavailable:
            return L10n.t("当前构建包未包含 MCP 产物", "MCP assets not bundled in this build", lang)
        }
    }

    private var healthDetailPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L10n.t("三阶代理健康诊断", "3-Stage Proxy Diagnostics", lang))
                    .font(.headline)
                Spacer()
                Button(L10n.t("重测", "Re-test", lang)) {
                    appModel.checkProxyHealth()
                }
                .controlSize(.small)
            }

            Divider()

            healthStepRow(
                title: L10n.t(
                    zhHans: "1. 本地 TCP 端口 (\(effectiveHookHostPort))",
                    zhHant: "1. 本機 TCP 連接埠 (\(effectiveHookHostPort))",
                    en: "1. Local TCP Port (\(effectiveHookHostPort))",
                    ru: "1. Локальный TCP порт (\(effectiveHookHostPort))",
                    lang
                ),
                passed: appModel.healthReport.tcpReachable
            )
            healthStepRow(
                title: L10n.t("2. SOCKS5 协议握手 (05 01 00)", "2. SOCKS5 Handshake (05 01 00)", lang),
                passed: appModel.healthReport.socks5HandshakeOK
            )
            healthStepRow(
                title: L10n.t("3. 代理外网连通 (generate_204)", "3. Internet via Proxy (generate_204)", lang),
                passed: appModel.healthReport.internetReachable
            )
            healthStepRow(
                title: L10n.t(
                    zhHans: "环境变量端口 (\(effectiveEnvProxyURL))",
                    zhHant: "環境變數連接埠 (\(effectiveEnvProxyURL))",
                    en: "ENV Proxy Port (\(effectiveEnvProxyURL))",
                    ru: "Порт ENV прокси (\(effectiveEnvProxyURL))",
                    lang
                ),
                passed: appModel.healthReport.envPortReachable
            )

            Text(appModel.healthReport.detailMessage)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(width: 325)
    }

    private func healthStepRow(title: String, passed: Bool?) -> some View {
        HStack(spacing: 8) {
            if let passed {
                Image(systemName: passed ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .foregroundStyle(passed ? .green : .red)
            } else {
                Image(systemName: "circle.dotted")
                    .foregroundStyle(.secondary)
            }
            Text(title)
                .font(.callout)
            Spacer()
        }
    }

    private func handleTargetUpdateStateChange(_ newState: AntigravityUpdateState) {
        if case .failed = newState {
            activeAntigravityPopover = .error
        } else {
            switch newState {
            case .checking, .available, .downloading, .verifying, .replacingAndRebuilding:
                activeAntigravityPopover = nil
            default:
                if activeAntigravityPopover == .error {
                    activeAntigravityPopover = nil
                }
            }
        }
    }

    private func handleTargetManualUpToDate() {
        appModel.refreshRuntimeStatus()
        if appModel.runtimeStatusKind == .updateNeeded || appModel.runtimeStatusKind == .notBuilt {
            activeAntigravityPopover = .upToDateNeedsRebuild
        }
    }

    private func switcherHelpText(for target: ProxyTargetApp, hasUpdate: Bool) -> String {
        guard hasUpdate, let manifest = updateStore(for: target).state.activeManifest else {
            return ""
        }
        return L10n.t(
            zhHans: "发现 \(target.displayName) 新版 \(manifest.version)，点击切换查看",
            zhHant: "發現 \(target.displayName) 新版 \(manifest.version)，點擊切換查看",
            en: "\(target.displayName) \(manifest.version) available — click to switch",
            ru: "Доступен \(target.displayName) \(manifest.version) — нажмите для переключения",
            lang
        )
    }

    @ViewBuilder
    private var antigravityCheckButton: some View {
        let store = activeTargetUpdateStore
        let target = appModel.selectedTarget
        let availableTint: Color = target == .gemini ? .indigo : .blue
        HStack(spacing: 0) {
            switch store.state {
            case .downloading, .verifying, .replacingAndRebuilding:
                EmptyView()
            case .checking:
                ProgressView()
                    .controlSize(.mini)
            default:
                if appModel.runtimeStatusKind != .missingSource {
                    Button {
                        if case .failed = store.state {
                            activeAntigravityPopover = (activeAntigravityPopover == .error ? nil : .error)
                        } else if case .available(_, let manifest, _, _) = store.state {
                            if appModel.config.skippedVersion(for: target) == manifest.version {
                                appModel.config.setSkippedVersion(nil, for: target)
                                appModel.savePreferencesOnly()
                            }
                            store.requestOpenUpdatePopover()
                        } else if case .readyForManualInstall = store.state {
                            store.requestOpenUpdatePopover()
                        } else {
                            appModel.refreshRuntimeStatus()
                            if appModel.config.skippedVersion(for: target) != nil {
                                appModel.config.setSkippedVersion(nil, for: target)
                                appModel.savePreferencesOnly()
                            }
                            store.checkForUpdates(config: appModel.config, userInitiated: true)
                        }
                    } label: {
                        HStack(spacing: 3) {
                            switch store.state {
                            case .upToDate where appModel.runtimeStatusKind == .ready:
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                                Text(L10n.t("已是最新", "Up to Date", lang))
                                    .foregroundStyle(.green)
                            case .upToDate:
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                                Text(L10n.t(
                                    zhHans: "原版最新",
                                    zhHant: "原版最新",
                                    en: "Source Latest",
                                    ru: "Оригинал нов.",
                                    lang
                                ))
                                .foregroundStyle(.green)
                            case .available:
                                Image(systemName: "arrow.down.circle.fill")
                                    .foregroundStyle(availableTint)
                            case .failed:
                                Image(systemName: "exclamationmark.circle.fill")
                                    .foregroundStyle(.red)
                            default:
                                Image(systemName: "arrow.clockwise.circle")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .font(.caption2.weight(.medium))
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.plain)
                    .disabled(isBusy)
                    .help(antigravityCheckButtonHelp)
                }
            }
        }
        .popover(
            isPresented: Binding(
                get: { activeAntigravityPopover != nil },
                set: { presented in
                    if !presented {
                        activeAntigravityPopover = nil
                    }
                }
            ),
            arrowEdge: .bottom
        ) {
            switch activeAntigravityPopover {
            case .error:
                antigravityErrorPopover
            case .upToDateNeedsRebuild:
                antigravityUpToDatePopover
            case nil:
                EmptyView()
            }
        }
    }

    private var antigravityCheckButtonHelp: String {
        let name = appModel.selectedTarget.displayName
        switch activeTargetUpdateStore.state {
        case .failed:
            return L10n.t("\(name) 更新失败", "\(name) Update Failed", lang)
        case .available(_, let manifest, _, _):
            return L10n.t(
                zhHans: "发现 \(name) 新版 \(manifest.version)（点击查看或更新）",
                zhHant: "發現 \(name) 新版 \(manifest.version)（點擊查看或更新）",
                en: "\(name) \(manifest.version) available (click to view or update)",
                ru: "Доступен \(name) \(manifest.version) (нажмите для обновления)",
                lang
            )
        case .upToDate(let installedVersion, _, _):
            if appModel.runtimeStatusKind == .ready {
                return L10n.t(
                    zhHans: "原版 \(name) \(installedVersion) 已是官方最新（点击重新检查）",
                    zhHant: "原版 \(name) \(installedVersion) 已是官方最新（點擊重新檢查）",
                    en: "Original \(name) \(installedVersion) is up to date (click to re-check)",
                    ru: "Оригинал \(name) \(installedVersion) актуален (нажмите для повторной проверки)",
                    lang
                )
            }
            return L10n.t(
                zhHans: "原版 \(name) \(installedVersion) 已是官方最新，但代理副本仍需重建同步（点击重新检查）",
                zhHant: "原版 \(name) \(installedVersion) 已是官方最新，但代理副本仍需重建同步（點擊重新檢查）",
                en: "Original \(name) \(installedVersion) is up to date, but the runtime copy needs a rebuild (click to re-check)",
                ru: "Оригинал \(name) \(installedVersion) актуален, но копию нужно пересобрать (нажмите для проверки)",
                lang
            )
        default:
            return L10n.t("检查 \(name) 官方更新", "Check for \(name) updates", lang)
        }
    }

    private var antigravityUpToDatePopover: some View {
        let name = appModel.selectedTarget.displayName
        let installedVersion: String = {
            if case .upToDate(let version, _, _) = activeTargetUpdateStore.state {
                return version
            }
            return ""
        }()
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text(L10n.t(
                    zhHans: "原版 \(name) 已是最新",
                    zhHant: "原版 \(name) 已是最新",
                    en: "\(name) Source Is Up to Date",
                    ru: "Оригинал \(name) актуален",
                    lang
                ))
                .font(.callout.weight(.semibold))
            }

            Text(L10n.t(
                zhHans: "原版 \(name) \(installedVersion) 已是官方最新版本。如需将代理副本同步至最新原版，请点击下方按钮重建副本并启动。",
                zhHant: "原版 \(name) \(installedVersion) 已是官方最新版本。如需將代理副本同步至最新原版，請點擊下方按鈕重建副本並啟動。",
                en: "Original \(name) \(installedVersion) is already the latest official release. Click below to rebuild and sync the runtime copy.",
                ru: "Оригинальный \(name) \(installedVersion) уже обновлён до последней версии. Нажмите ниже, чтобы пересобрать и синхронизировать копию.",
                lang
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Spacer()
                Button(L10n.t("关闭", "Dismiss", lang)) {
                    activeAntigravityPopover = nil
                }
                .controlSize(.small)
                .buttonStyle(.bordered)

                Button(idlePrimaryButtonTitle) {
                    activeAntigravityPopover = nil
                    lockedIdleButtonTitle = idlePrimaryButtonTitle
                    appModel.saveAndStart(
                        forceRebuild: false,
                        terminateRunningFirst: !appModel.runningInstances.isEmpty
                    ) {
                        onHideToMenuBar()
                    }
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .disabled(isBusy)
            }
        }
        .padding(12)
        .frame(width: 285)
    }

    private var antigravityErrorPopover: some View {
        let name = appModel.selectedTarget.displayName
        let store = activeTargetUpdateStore
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                Text(L10n.t("\(name) 更新失败", "\(name) Update Failed", lang))
                    .font(.callout.weight(.semibold))
            }

            if case .failed(let message, _) = store.state {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }

            HStack(spacing: 8) {
                Spacer()
                Button(L10n.t("关闭", "Dismiss", lang)) {
                    activeAntigravityPopover = nil
                    store.dismissFailure()
                }
                .controlSize(.small)
                .buttonStyle(.bordered)

                Button(L10n.t("重试", "Retry", lang)) {
                    activeAntigravityPopover = nil
                    store.checkForUpdates(config: appModel.config, userInitiated: true)
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(12)
        .frame(width: 280)
    }

    private var hotUpdatePillColor: Color {
        switch appModel.hotUpdateStatus {
        case .hotUpdateReady:
            return .green
        case .missingSourceApp, .runtimeNotBuilt:
            return .secondary
        case .runtimeIncomplete, .proxyBinaryUpdated, .legacyUpdaterPresent,
             .sourceVersionChanged, .iconStyleChanged, .pilotIconUpdated, .signingIdentityChanged, .signatureInvalid:
            return .orange
        }
    }

    private var heroAccentTint: Color {
        switch appModel.healthReport.level {
        case .healthy: return .green
        case .degraded: return .orange
        case .failed: return .red
        case .checking: return .blue
        }
    }

    private var runtimeSummaryColor: Color {
        switch appModel.runtimeStatusKind {
        case .ready: return .green
        case .updateNeeded: return .orange
        case .notBuilt: return .secondary
        case .missingSource: return .red
        }
    }

    private var workingPrimaryButtonTitle: String {
        L10n.t(
            zhHans: "处理中…",
            zhHant: "處理中…",
            en: "Working…",
            ru: "Обработка…",
            lang
        )
    }

    private var idlePrimaryButtonTitle: String {
        if !appModel.runningInstances.isEmpty {
            return appModel.canHotUpdate
                ? L10n.t(
                    zhHans: "退出并热重启",
                    zhHant: "結束並熱重啟",
                    en: "Quit & Restart",
                    ru: "Перезапуск",
                    lang
                )
                : L10n.t(
                    zhHans: "退出并重建",
                    zhHant: "結束並重建",
                    en: "Quit & Rebuild",
                    ru: "Пересобрать",
                    lang
                )
        }
        return appModel.canHotUpdate
            ? L10n.t(
                zhHans: "保存并启动",
                zhHant: "儲存並啟動",
                en: "Save & Launch",
                ru: "Запустить",
                lang
            )
            : L10n.t(
                zhHans: "重建并启动",
                zhHant: "重建並啟動",
                en: "Build & Launch",
                ru: "Собрать",
                lang
            )
    }

    private var shellConflictBanner: some View {
        let sep = (lang.resolved == .zhHans || lang.resolved == .zhHant) ? "、" : ", "
        let summaryList = shellProxyConflicts.prefix(3).map { conflict in
            let file = URL(fileURLWithPath: conflict.filePath).lastPathComponent
            return "\(file):\(conflict.lineNumber) (\(conflict.variableName))"
        }.joined(separator: sep)
        let extraSuffix = shellProxyConflicts.count > 3 ? " +\(shellProxyConflicts.count - 3)" : ""
        let fullTooltip = shellProxyConflicts.map { conflict in
            let file = URL(fileURLWithPath: conflict.filePath).lastPathComponent
            return "\(file):\(conflict.lineNumber) — \(conflict.variableName)=\(conflict.rawValue)"
        }.joined(separator: "\n")

        return PilotCard(padding: 9, accentTint: .orange) {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)

                VStack(alignment: .leading, spacing: 1) {
                    Text(L10n.t(
                        zhHans: "检测到 Shell 配置文件存在代理环境变量冲突",
                        zhHant: "偵測到 Shell 設定檔存在代理環境變數衝突",
                        en: "Shell Profile Proxy Conflict Detected",
                        ru: "Конфликт прокси в профиле Shell",
                        lang
                    ))
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)

                    Text(summaryList + extraSuffix)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .help(fullTooltip)

                Spacer(minLength: 6)

                Button {
                    refreshShellProxyConflicts(resetDismiss: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption2)
                        .applyPulseSymbolEffect(isRefreshingShellConflicts)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(isRefreshingShellConflicts)
                .help(L10n.t(
                    zhHans: "重新扫描 Shell 配置文件",
                    zhHant: "重新掃描 Shell 設定檔",
                    en: "Re-scan shell profile files",
                    ru: "Повторно проверить файлы профиля Shell",
                    lang
                ))

                Button {
                    isShellConflictDismissed = true
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption2)
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .foregroundStyle(.secondary)
                .help(L10n.t(zhHans: "暂不提示", zhHant: "暫不提示", en: "Dismiss", ru: "Скрыть", lang))
            }
        }
    }

    private func refreshSystemProxySnapshot() {
        systemProxySnapshot = SystemProxyReader.readCurrent()
    }

    private func refreshShellProxyConflicts(resetDismiss: Bool) {
        guard !isRefreshingShellConflicts else { return }
        isRefreshingShellConflicts = true
        if resetDismiss {
            isShellConflictDismissed = false
        }
        Task {
            let detected = await Task.detached(priority: .utility) {
                SystemProxyReader.detectShellProxyConflicts()
            }.value
            shellProxyConflicts = detected
            isRefreshingShellConflicts = false
        }
    }

    private func loadPasswordForActiveProfile(autoExpandIfConfigured: Bool) {
        isLoadingPasswordFromStore = true
        let loaded = ProxyCredentialStore.loadPassword(forProfileId: appModel.config.activeProfileId) ?? ""
        socksPassword = loaded
        isLoadingPasswordFromStore = false
        if autoExpandIfConfigured && (!appModel.config.socksUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !loaded.isEmpty) {
            isSocksAuthExpanded = true
        }
    }

    private func savePasswordForActiveProfile(_ password: String) {
        do {
            try ProxyCredentialStore.savePassword(password, forProfileId: appModel.config.activeProfileId)
        } catch {
            appModel.showErrorFeedback(error.localizedDescription)
        }
    }

    private func scheduleUsernameSaveAndHealthCheck() {
        usernameSaveTask?.cancel()
        usernameSaveTask = Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            appModel.savePreferencesOnly()
            appModel.checkProxyHealth()
        }
    }

    private func switchToProfile(id: String) {
        guard id != appModel.config.activeProfileId else { return }
        appModel.config.syncActiveProfileFromTopLevelFields()
        appModel.config.selectProfile(id: id)
        loadPasswordForActiveProfile(autoExpandIfConfigured: false)
        appModel.savePreferencesOnly()
        appModel.scheduleProxyHealthCheck()
    }

    private func createProfileFromCurrentSettings() {
        let trimmed = newProfileName.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmed.isEmpty
            ? L10n.t(
                zhHans: "方案 \(appModel.config.profiles.count + 1)",
                zhHant: "方案 \(appModel.config.profiles.count + 1)",
                en: "Profile \(appModel.config.profiles.count + 1)",
                ru: "Профиль \(appModel.config.profiles.count + 1)",
                lang
            )
            : trimmed
        appModel.config.syncActiveProfileFromTopLevelFields()
        let trimmedUser = appModel.config.socksUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        let newProfile = ProxyProfile(
            id: UUID().uuidString,
            name: resolvedName,
            host: appModel.config.host,
            hookPort: appModel.config.hookPort,
            envScheme: appModel.config.envScheme,
            envPort: appModel.config.envPort,
            noProxy: appModel.config.noProxy,
            socksUsername: trimmedUser.isEmpty ? nil : trimmedUser
        )
        appModel.config.profiles.append(newProfile)
        appModel.config.activeProfileId = newProfile.id
        if !socksPassword.isEmpty {
            savePasswordForActiveProfile(socksPassword)
        }
        showNewProfilePopover = false
        appModel.savePreferencesOnly()
        appModel.scheduleProxyHealthCheck()
    }

    private func commitRenameActiveProfile() {
        let trimmed = renameProfileName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = appModel.config.profiles.firstIndex(where: { $0.id == appModel.config.activeProfileId }) else {
            return
        }
        appModel.config.profiles[idx].name = trimmed
        showRenameProfilePopover = false
        appModel.savePreferencesOnly()
    }

    private func deleteActiveProfile() {
        guard appModel.config.profiles.count > 1,
              let idx = appModel.config.profiles.firstIndex(where: { $0.id == appModel.config.activeProfileId }) else {
            return
        }
        let deletedId = appModel.config.profiles[idx].id
        appModel.config.profiles.remove(at: idx)
        ProxyCredentialStore.deletePassword(forProfileId: deletedId)
        if let fallback = appModel.config.profiles.first {
            appModel.config.selectProfile(id: fallback.id)
        }
        loadPasswordForActiveProfile(autoExpandIfConfigured: false)
        appModel.savePreferencesOnly()
        appModel.scheduleProxyHealthCheck()
    }

    private func copyCLIProxyCommand() {
        let snapshot: SystemProxySnapshot? = (appModel.config.proxyMode == .followSystem)
            ? SystemProxyReader.readCurrent()
            : nil
        if let snapshot {
            systemProxySnapshot = snapshot
        }
        let resolved = snapshot?.resolved
        let cmd = appModel.config.cliProxyExportCommand(
            systemHost: resolved?.host,
            systemHookPort: resolved?.hookPort,
            systemEnvScheme: resolved?.envScheme,
            systemEnvPort: resolved?.envPort
        )
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(cmd, forType: .string)
        let usesAuthPlaceholder = appModel.config.proxyMode == .manual
            && !appModel.config.socksUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if usesAuthPlaceholder {
            appModel.showSuccessFeedback(L10n.t(
                zhHans: "已复制 CLI 代理命令（密码已用 <PASSWORD> 占位）。",
                zhHant: "已複製 CLI 代理指令（密碼已用 <PASSWORD> 佔位）。",
                en: "Copied CLI proxy command (password replaced with <PASSWORD>).",
                ru: "Команда CLI прокси скопирована (пароль заменён на <PASSWORD>).",
                lang
            ))
        } else {
            appModel.showSuccessFeedback(L10n.t(
                zhHans: "已复制 agy CLI 代理导出命令到剪贴板。",
                zhHant: "已複製 agy CLI 代理匯出指令到剪貼簿。",
                en: "Copied agy CLI proxy export command to clipboard.",
                ru: "Команда экспорта прокси agy CLI скопирована в буфер обмена.",
                lang
            ))
        }
    }
}

private struct PilotSecureField: NSViewRepresentable {
    let placeholder: String
    @Binding var text: String

    @Environment(\.isEnabled) private var isEnabled

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeNSView(context: Context) -> NSSecureTextField {
        let field = NSSecureTextField(frame: .zero)
        field.placeholderString = placeholder
        field.isBezeled = true
        field.bezelStyle = .roundedBezel
        field.isEditable = true
        field.isSelectable = true
        field.usesSingleLineMode = true
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.lineBreakMode = .byClipping
        field.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        field.stringValue = text
        field.isEnabled = isEnabled
        context.coordinator.lastSyncedText = text
        return field
    }

    func updateNSView(_ nsView: NSSecureTextField, context: Context) {
        context.coordinator.text = $text
        if nsView.placeholderString != placeholder {
            nsView.placeholderString = placeholder
        }
        if nsView.isEnabled != isEnabled {
            nsView.isEnabled = isEnabled
        }
        if text != context.coordinator.lastSyncedText || (nsView.currentEditor() == nil && nsView.stringValue != text) {
            nsView.stringValue = text
            context.coordinator.lastSyncedText = text
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSSecureTextField, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 160, height: 22)
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var text: Binding<String>
        var lastSyncedText = ""

        init(text: Binding<String>) {
            self.text = text
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            let next = field.stringValue
            lastSyncedText = next
            if text.wrappedValue != next {
                text.wrappedValue = next
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:))
                || commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                control.window?.makeFirstResponder(nil)
                return true
            }
            return false
        }
    }
}
