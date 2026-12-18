import SwiftUI

enum MainTab: String, CaseIterable, Identifiable {
    case proxy = "代理概览"
    case monitor = "实时监控"
    case usage = "用量与账单"
    case accounts = "账号管理"
    case plugin = "应用内插件"
    case settings = "高级设置"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .proxy: return "network.badge.shield.half.filled"
        case .monitor: return "gauge.with.dots.needle.33percent"
        case .usage: return "chart.bar.xaxis"
        case .accounts: return "person.2.badge.key.fill"
        case .plugin: return "puzzlepiece.extension.fill"
        case .settings: return "slider.horizontal.3"
        }
    }

    var tint: Color {
        switch self {
        case .proxy: return .blue
        case .monitor: return .teal
        case .usage: return .indigo
        case .accounts: return .cyan
        case .plugin: return .purple
        case .settings: return .gray
        }
    }

    func title(_ lang: AppLanguage) -> String {
        switch self {
        case .proxy: return L10n.t("代理概览", "Proxy Overview", lang)
        case .monitor: return L10n.t("实时监控", "Live Monitor", lang)
        case .usage: return L10n.t("用量与账单", "Usage & Billing", lang)
        case .accounts: return L10n.t(zhHans: "账号管理", zhHant: "帳號管理", en: "Accounts", ru: "Аккаунты", lang)
        case .plugin: return L10n.t("应用内插件", "In-App Plugin", lang)
        case .settings: return L10n.t("高级设置", "Settings", lang)
        }
    }

    func subtitle(_ lang: AppLanguage) -> String {
        switch self {
        case .proxy:
            return L10n.t(
                "Antigravity / Gemini 免 TUN 代理、实时健康链路与副本启动",
                "Antigravity & Gemini TUN-free proxy, live health chain & launcher",
                lang
            )
        case .monitor:
            return L10n.t(
                "直连本地 Language Server 查看实时上下文构成与配额池",
                "Inspect live session context & model quota pools via local Language Server",
                lang
            )
        case .usage:
            return L10n.t(
                "20 周 Token 活跃热力图、每日趋势与估算 API 账单",
                "20-week token heatmap, daily trend & estimated API billing",
                lang
            )
        case .accounts:
            return L10n.t(
                zhHans: "Desktop / IDE / CLI / ACP 多账号切换、代理配额拉取与自动轮换",
                zhHant: "Desktop / IDE / CLI / ACP 多帳號切換、代理配額拉取與自動輪換",
                en: "Desktop / IDE / CLI / ACP multi-account vault, proxied 5h/7d quotas & auto-rotation",
                ru: "Мультиаккаунт Desktop / IDE / CLI / ACP, квоты 5ч/7д через прокси и авторотация",
                lang
            )
        case .plugin:
            return L10n.t(
                "将实时监控与账单看板直接嵌入 Antigravity 应用内部",
                "Embed live telemetry & billing dashboard directly inside Antigravity",
                lang
            )
        case .settings:
            return L10n.t(
                "界面语言、NO_PROXY 绕过规则、菜单栏常驻伴侣与副本维护",
                "Language, NO_PROXY bypass rules, menu bar companion & maintenance",
                lang
            )
        }
    }
}

struct MainWindowView: View {
    @ObservedObject var appModel: AppModel
    @ObservedObject var monitorStore: MonitorStore
    @ObservedObject var accountStore: AccountStore
    @ObservedObject var updateStore: UpdateStore
    @ObservedObject var antigravityUpdateStore: AntigravityUpdateStore
    @ObservedObject var geminiUpdateStore: AntigravityUpdateStore
    var onHideToMenuBar: () -> Void

    private static let sidebarCollapsedKey = "pilot.sidebarCollapsed"

    @State private var selectedTab: MainTab = .proxy
    @State private var hoveredTab: MainTab?
    @State private var hoveredHeaderButton: String?
    @State private var showHelpPopover = false
    @State private var showUpdatePopover = false
    @State private var showHeaderUpdatePopover = false
    @State private var showAntigravityUpdatePopover = false
    @State private var showGeminiUpdatePopover = false
    @State private var isHoveringVersion = false
    @State private var isSidebarCollapsed: Bool = UserDefaults.standard.bool(forKey: "pilot.sidebarCollapsed")

    private var lang: AppLanguage {
        appModel.config.appLanguage
    }

    private var hasActionableUpdate: Bool {
        updateStore.hasActionableUpdate(skippedVersion: appModel.config.skippedUpdateVersion)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 204)
                .frame(maxHeight: .infinity)
                .background(VisualEffectBackground(material: .sidebar, blendingMode: .behindWindow))
                .offset(x: isSidebarCollapsed ? -24 : 0)
                .opacity(isSidebarCollapsed ? 0 : 1)
                .frame(width: isSidebarCollapsed ? 0 : 204, alignment: .trailing)
                .clipped()
                .allowsHitTesting(!isSidebarCollapsed)
                .accessibilityHidden(isSidebarCollapsed)

            Divider()
                .opacity(isSidebarCollapsed ? 0 : 1)
                .frame(width: isSidebarCollapsed ? 0 : 1)

            ZStack {
                PilotAmbientBackdrop(tint: selectedTab.tint)

                VStack(spacing: 0) {
                    contentHeader
                    Divider().opacity(0.6)

                    Group {
                        switch selectedTab {
                        case .proxy:
                            ProxyConfigView(
                                appModel: appModel,
                                antigravityUpdateStore: antigravityUpdateStore,
                                geminiUpdateStore: geminiUpdateStore,
                                onHideToMenuBar: onHideToMenuBar,
                                onOpenTab: { selectedTab = $0 }
                            )
                        case .monitor:
                            MonitorDashboardView(appModel: appModel, monitorStore: monitorStore)
                        case .usage:
                            UsageHeatmapView(appModel: appModel, monitorStore: monitorStore)
                        case .accounts:
                            AccountsView(appModel: appModel, accountStore: accountStore)
                        case .plugin:
                            InAppPluginView(appModel: appModel)
                        case .settings:
                            AdvancedSettingsView(appModel: appModel, monitorStore: monitorStore, onHideToMenuBar: onHideToMenuBar)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
            .overlay(alignment: .bottom) {
                feedbackToastOverlay
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
            }
            .animation(.easeInOut(duration: 0.2), value: appModel.errorMessage)
            .animation(.easeInOut(duration: 0.2), value: appModel.bannerSuccessMessage)
        }
        .environment(\.appLanguage, lang)
        .environment(\.chartPalette, appModel.config.chartPalette)
        .environment(\.privacyMaskEnabled, appModel.config.privacyMaskEnabled)
        .frame(width: 820, height: 590)
        .onAppear {
            monitorStore.setInteractiveVisible(true)
        }
        .onChange(of: appModel.requestedTab) { target in
            if let target {
                selectedTab = target
                appModel.requestedTab = nil
            }
        }
        .onChange(of: isSidebarCollapsed) { collapsed in
            UserDefaults.standard.set(collapsed, forKey: Self.sidebarCollapsedKey)
        }
        .onChange(of: updateStore.openPopoverRequestCount) { _ in
            if hasActionableUpdate {
                showHeaderUpdatePopover = true
            } else if isSidebarCollapsed {
                withAnimation(.easeInOut(duration: 0.22)) {
                    isSidebarCollapsed = false
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
                    showUpdatePopover = true
                }
            } else {
                showUpdatePopover = true
            }
            if !updateStore.state.isBusy,
               updateStore.availableVersionBadgeText(skippedVersion: appModel.config.skippedUpdateVersion) == nil {
                updateStore.checkForUpdates(config: appModel.config, userInitiated: true)
            }
        }
        .onChange(of: antigravityUpdateStore.openPopoverRequestCount) { _ in
            if let manifest = antigravityUpdateStore.state.activeManifest,
               appModel.config.skippedAntigravityVersion == manifest.version {
                appModel.config.skippedAntigravityVersion = nil
                appModel.savePreferencesOnly()
            }
            DispatchQueue.main.async {
                showAntigravityUpdatePopover = true
            }
        }
        .onChange(of: geminiUpdateStore.openPopoverRequestCount) { _ in
            if let manifest = geminiUpdateStore.state.activeManifest,
               appModel.config.skippedGeminiVersion == manifest.version {
                appModel.config.skippedGeminiVersion = nil
                appModel.savePreferencesOnly()
            }
            DispatchQueue.main.async {
                showGeminiUpdatePopover = true
            }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Brand header below macOS traffic lights
            HStack(spacing: 10) {
                Image(nsImage: appModel.pilotAppIcon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .shadow(color: .black.opacity(0.16), radius: 3, x: 0, y: 1)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Antigravity Pilot")
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(runtimeDotColor)
                            .frame(width: 6, height: 6)

                        Button {
                            showUpdatePopover.toggle()
                            if showUpdatePopover {
                                switch updateStore.state {
                                case .idle, .failed:
                                    updateStore.checkForUpdates(config: appModel.config, userInitiated: true)
                                default:
                                    break
                                }
                            }
                        } label: {
                            Text("v\(appModel.appVersionText)")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(isHoveringVersion ? .primary : .secondary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(isHoveringVersion || showUpdatePopover ? Color.primary.opacity(0.08) : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            isHoveringVersion = hovering
                        }
                        .help(versionButtonTooltip)
                        .popover(isPresented: $showUpdatePopover, arrowEdge: .trailing) {
                            UpdatePopoverView(appModel: appModel, updateStore: updateStore)
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 36)

            // Navigation items
            VStack(spacing: 4) {
                ForEach(MainTab.allCases) { tab in
                    sidebarItem(tab)
                }
            }
            .padding(.horizontal, 10)

            Spacer()

            // Bottom Mini-Telemetry Card
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    selectedTab = .monitor
                }
            } label: {
                PilotRecessedBox(padding: 10) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(healthDotColor)
                                .frame(width: 7, height: 7)
                            Text(appModel.healthReport.summaryTitle)
                                .font(.caption.weight(.semibold))
                                .fontDesign(.rounded)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer()
                        }

                        HStack(spacing: 5) {
                            if monitorStore.liveHub == nil {
                                Image(systemName: "moon.zzz")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text(L10n.t("等待 Antigravity 运行", "Waiting for Antigravity", lang))
                                    .font(.caption2)
                                    .fontDesign(.rounded)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            } else if monitorStore.activeRunningSessionCount > 0 {
                                PilotMiniArcSpinner(count: monitorStore.activeRunningSessionCount)
                                Text(monitorStore.compactMetricsText ?? L10n.t("运行中", "Running", lang))
                                    .font(.caption2)
                                    .fontDesign(.rounded)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            } else {
                                Image(systemName: "bolt.horizontal.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.teal)
                                Text(monitorStore.compactMetricsText ?? L10n.t("已连接", "Connected", lang))
                                    .font(.caption2)
                                    .fontDesign(.rounded)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 10)
            .help(L10n.t("点击查看实时监控", "Click to view Live Monitor", lang))

            // Bottom action button
            HStack {
                if appModel.config.enableMenuBarMonitor {
                    Button {
                        onHideToMenuBar()
                    } label: {
                        Label(L10n.t("缩入菜单栏", "Minimize to Menu Bar", lang), systemImage: "menubar.arrow.up.rectangle")
                            .font(.caption.weight(.medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                } else {
                    Button {
                        NSApplication.shared.terminate(nil)
                    } label: {
                        Label(L10n.t("退出 Pilot", "Quit Pilot", lang), systemImage: "power")
                            .font(.caption.weight(.medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 14)
        }
    }

    private func sidebarItem(_ tab: MainTab) -> some View {
        let isSelected = selectedTab == tab
        let isHovered = hoveredTab == tab

        return Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                selectedTab = tab
            }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: tab.symbolName)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(isSelected ? .white : tab.tint)
                    .frame(width: 22, height: 22)
                    .background(isSelected ? tab.tint : tab.tint.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                Text(tab.title(lang))
                    .font(.callout.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)

                Spacer()

                if tab == .proxy {
                    proxySidebarBadge
                } else if tab == .accounts, accountStore.totalAccountCount > 0 {
                    Text("\(accountStore.totalAccountCount)")
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.cyan)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.cyan.opacity(0.14)))
                } else if tab == .plugin {
                    pluginSidebarBadge
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isSelected
                            ? Color.primary.opacity(0.09)
                            : (isHovered ? Color.primary.opacity(0.045) : Color.clear)
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredTab = hovering ? tab : (hoveredTab == tab ? nil : hoveredTab)
        }
    }

    @ViewBuilder
    private var proxySidebarBadge: some View {
        if appModel.runtimeStatusKind == .updateNeeded {
            Circle()
                .fill(Color.orange)
                .frame(width: 6.5, height: 6.5)
        }
    }

    @ViewBuilder
    private var pluginSidebarBadge: some View {
        switch appModel.mcpPluginStatus {
        case .updateAvailable:
            Circle()
                .fill(Color.orange)
                .frame(width: 6.5, height: 6.5)
        case .installedCurrent:
            Circle()
                .fill(Color.green)
                .frame(width: 6.5, height: 6.5)
        default:
            EmptyView()
        }
    }

    private var contentHeader: some View {
        let pilotBadge = pilotUpdateHeaderBadge
        let agBadge = antigravityUpdateHeaderBadge
        let gmBadge = geminiUpdateHeaderBadge
        let showAgBadge = agBadge != nil && (selectedTab != .proxy || appModel.selectedTarget == .antigravity)
        let showGmBadge = gmBadge != nil && (selectedTab != .proxy || appModel.selectedTarget == .gemini)
        let hasTrailingActions = pilotBadge != nil || showAgBadge || showGmBadge || selectedTab == .proxy

        return HStack(alignment: .center, spacing: 10) {
            headerIconButton(
                id: "sidebar",
                systemName: "sidebar.left",
                isActive: false,
                symbolSize: 12,
                help: isSidebarCollapsed
                    ? L10n.t("展开侧边栏", "Show Sidebar", lang)
                    : L10n.t("收起侧边栏", "Hide Sidebar", lang)
            ) {
                withAnimation(.easeInOut(duration: 0.22)) {
                    isSidebarCollapsed.toggle()
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(selectedTab.title(lang))
                    .font(.title3.weight(.semibold))
                Text(selectedTab.subtitle(lang))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 8)

            if isSidebarCollapsed {
                HStack(spacing: 3) {
                    ForEach(MainTab.allCases) { tab in
                        let isSelected = selectedTab == tab
                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                selectedTab = tab
                            }
                        } label: {
                            Image(systemName: tab.symbolName)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(isSelected ? .white : tab.tint)
                                .frame(width: 24, height: 22)
                                .background(isSelected ? tab.tint : tab.tint.opacity(0.11))
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help(tab.title(lang))
                    }
                }
                .padding(2)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                )
                .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .trailing)))

                if hasTrailingActions {
                    Rectangle()
                        .fill(Color.primary.opacity(0.12))
                        .frame(width: 1, height: 14)
                }
            }

            if let pilotBadge {
                headerUpdateButton(
                    id: "pilot-update",
                    text: pilotBadge.text,
                    symbol: pilotBadge.symbol,
                    color: pilotBadge.color,
                    isOpen: showHeaderUpdatePopover,
                    help: pilotBadge.help
                ) {
                    showHeaderUpdatePopover.toggle()
                }
                .popover(isPresented: $showHeaderUpdatePopover, arrowEdge: .bottom) {
                    UpdatePopoverView(appModel: appModel, updateStore: updateStore)
                }
            }

            if let agBadge, showAgBadge {
                headerUpdateButton(
                    id: "ag-update",
                    text: agBadge.text,
                    symbol: agBadge.symbol,
                    color: agBadge.color,
                    isOpen: showAntigravityUpdatePopover,
                    help: agBadge.help
                ) {
                    showAntigravityUpdatePopover.toggle()
                }
                .popover(isPresented: $showAntigravityUpdatePopover, arrowEdge: .bottom) {
                    AntigravityUpdatePopoverView(
                        appModel: appModel,
                        antigravityUpdateStore: antigravityUpdateStore,
                        onHideToMenuBar: onHideToMenuBar
                    )
                }
            }

            if let gmBadge, showGmBadge {
                headerUpdateButton(
                    id: "gemini-update",
                    text: gmBadge.text,
                    symbol: gmBadge.symbol,
                    color: gmBadge.color,
                    isOpen: showGeminiUpdatePopover,
                    help: gmBadge.help
                ) {
                    showGeminiUpdatePopover.toggle()
                }
                .popover(isPresented: $showGeminiUpdatePopover, arrowEdge: .bottom) {
                    AntigravityUpdatePopoverView(
                        appModel: appModel,
                        antigravityUpdateStore: geminiUpdateStore,
                        onHideToMenuBar: onHideToMenuBar
                    )
                }
            }

            if selectedTab == .proxy {
                headerIconButton(
                    id: "help",
                    systemName: "questionmark.circle",
                    isActive: showHelpPopover,
                    symbolSize: 12.5,
                    help: L10n.t("查看使用说明", "View tips", lang)
                ) {
                    showHelpPopover.toggle()
                }
                .popover(isPresented: $showHelpPopover, arrowEdge: .bottom) {
                    helpPopover
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 10)
    }

    private var pilotUpdateHeaderBadge: (text: String, symbol: String, color: Color, help: String)? {
        switch updateStore.state {
        case .available(let manifest, _, _, _):
            guard manifest.version != appModel.config.skippedUpdateVersion else { return nil }
            return (
                "Pilot v\(manifest.version)",
                "arrow.up.circle.fill",
                .blue,
                L10n.t(
                    zhHans: "发现 Pilot 新版本 v\(manifest.version)，点击查看更新",
                    zhHant: "發現 Pilot 新版本 v\(manifest.version)，點擊查看更新",
                    en: "Pilot v\(manifest.version) available — click to update",
                    ru: "Доступна версия Pilot v\(manifest.version) — нажмите для обновления",
                    lang
                )
            )
        case .downloading(let manifest, let downloaded, let total, _):
            let pctSuffix = total > 0 ? " \(Int((min(max(Double(downloaded) / Double(total), 0), 1) * 100).rounded()))%" : "…"
            return (
                "Pilot v\(manifest.version)\(pctSuffix)",
                "arrow.down.circle.fill",
                .blue,
                L10n.t(
                    zhHans: "正在下载 Pilot v\(manifest.version)，点击查看进度",
                    zhHant: "正在下載 Pilot v\(manifest.version)，點擊查看進度",
                    en: "Downloading Pilot v\(manifest.version) — click for progress",
                    ru: "Загрузка Pilot v\(manifest.version) — нажмите для прогресса",
                    lang
                )
            )
        case .verifying(let manifest, _), .installing(let manifest):
            return (
                "Pilot v\(manifest.version)…",
                "arrow.triangle.2.circlepath",
                .blue,
                L10n.t(
                    zhHans: "正在更新 Pilot v\(manifest.version)，点击查看状态",
                    zhHant: "正在更新 Pilot v\(manifest.version)，點擊查看狀態",
                    en: "Installing Pilot v\(manifest.version) — click for status",
                    ru: "Установка Pilot v\(manifest.version) — статус",
                    lang
                )
            )
        case .readyForManualInstall(let manifest, _, _):
            return (
                "Pilot v\(manifest.version)",
                "exclamationmark.circle.fill",
                .orange,
                L10n.t(
                    zhHans: "Pilot v\(manifest.version) 需要手动安装，点击打开",
                    zhHant: "Pilot v\(manifest.version) 需要手動安裝，點擊開啟",
                    en: "Pilot v\(manifest.version) requires manual install — click to open",
                    ru: "Для Pilot v\(manifest.version) нужна ручная установка",
                    lang
                )
            )
        case .idle, .checking, .upToDate, .failed:
            return nil
        }
    }

    private var antigravityUpdateHeaderBadge: (text: String, symbol: String, color: Color, help: String)? {
        switch antigravityUpdateStore.state {
        case .available(let installed, let manifest, _, _):
            guard manifest.version != appModel.config.skippedAntigravityVersion else { return nil }
            return (
                "AG \(manifest.version)",
                "arrow.down.circle.fill",
                .teal,
                L10n.t(
                    zhHans: "发现 Antigravity 新版 \(installed) → \(manifest.version)，点击查看或更新",
                    zhHant: "發現 Antigravity 新版 \(installed) → \(manifest.version)，點擊查看或更新",
                    en: "Antigravity \(installed) → \(manifest.version) available — click to update",
                    ru: "Доступен Antigravity \(installed) → \(manifest.version) — нажмите для обновления",
                    lang
                )
            )
        case .downloading(let manifest, let downloaded, let total, _):
            let pctSuffix = total > 0 ? " \(Int((min(max(Double(downloaded) / Double(total), 0), 1) * 100).rounded()))%" : "…"
            return (
                "AG \(manifest.version)\(pctSuffix)",
                "arrow.down.circle.fill",
                .teal,
                L10n.t(
                    zhHans: "正在下载 Antigravity \(manifest.version)，点击查看进度",
                    zhHant: "正在下載 Antigravity \(manifest.version)，點擊查看進度",
                    en: "Downloading Antigravity \(manifest.version) — click for progress",
                    ru: "Загрузка Antigravity \(manifest.version) — нажмите для прогресса",
                    lang
                )
            )
        case .verifying(let manifest, _),
             .replacingAndRebuilding(let manifest, _):
            return (
                "AG \(manifest.version)…",
                "arrow.triangle.2.circlepath",
                .teal,
                L10n.t(
                    zhHans: "正在更新 Antigravity \(manifest.version)，点击查看进度",
                    zhHant: "正在更新 Antigravity \(manifest.version)，點擊查看進度",
                    en: "Updating Antigravity \(manifest.version) — click for progress",
                    ru: "Обновление Antigravity \(manifest.version) — открыть прогресс",
                    lang
                )
            )
        case .readyForManualInstall(let manifest, _, _):
            return (
                "AG \(manifest.version)",
                "exclamationmark.circle.fill",
                .orange,
                L10n.t(
                    zhHans: "Antigravity \(manifest.version) 需要手动安装，点击查看",
                    zhHant: "Antigravity \(manifest.version) 需要手動安裝，點擊查看",
                    en: "Antigravity \(manifest.version) requires manual install — click to view",
                    ru: "Для Antigravity \(manifest.version) нужна ручная установка",
                    lang
                )
            )
        case .idle, .checking, .upToDate, .failed:
            return nil
        }
    }

    private var geminiUpdateHeaderBadge: (text: String, symbol: String, color: Color, help: String)? {
        switch geminiUpdateStore.state {
        case .available(let installed, let manifest, _, _):
            guard manifest.version != appModel.config.skippedGeminiVersion else { return nil }
            return (
                "Gemini \(manifest.shortBadgeVersion)",
                "arrow.down.circle.fill",
                .indigo,
                L10n.t(
                    zhHans: "发现 Gemini 新版 \(installed) → \(manifest.version)，点击查看或更新",
                    zhHant: "發現 Gemini 新版 \(installed) → \(manifest.version)，點擊查看或更新",
                    en: "Gemini \(installed) → \(manifest.version) available — click to update",
                    ru: "Доступен Gemini \(installed) → \(manifest.version) — нажмите для обновления",
                    lang
                )
            )
        case .downloading(let manifest, let downloaded, let total, _):
            let pctSuffix = total > 0 ? " \(Int((min(max(Double(downloaded) / Double(total), 0), 1) * 100).rounded()))%" : "…"
            return (
                "Gemini \(manifest.shortBadgeVersion)\(pctSuffix)",
                "arrow.down.circle.fill",
                .indigo,
                L10n.t(
                    zhHans: "正在下载 Gemini \(manifest.version)，点击查看进度",
                    zhHant: "正在下載 Gemini \(manifest.version)，點擊查看進度",
                    en: "Downloading Gemini \(manifest.version) — click for progress",
                    ru: "Загрузка Gemini \(manifest.version) — нажмите для прогресса",
                    lang
                )
            )
        case .verifying(let manifest, _),
             .replacingAndRebuilding(let manifest, _):
            return (
                "Gemini \(manifest.shortBadgeVersion)…",
                "arrow.triangle.2.circlepath",
                .indigo,
                L10n.t(
                    zhHans: "正在更新 Gemini \(manifest.version)，点击查看进度",
                    zhHant: "正在更新 Gemini \(manifest.version)，點擊查看進度",
                    en: "Updating Gemini \(manifest.version) — click for progress",
                    ru: "Обновление Gemini \(manifest.version) — открыть прогресс",
                    lang
                )
            )
        case .readyForManualInstall(let manifest, _, _):
            return (
                "Gemini \(manifest.shortBadgeVersion)",
                "exclamationmark.circle.fill",
                .orange,
                L10n.t(
                    zhHans: "Gemini \(manifest.version) 需要手动安装，点击查看",
                    zhHant: "Gemini \(manifest.version) 需要手動安裝，點擊查看",
                    en: "Gemini \(manifest.version) requires manual install — click to view",
                    ru: "Для Gemini \(manifest.version) нужна ручная установка",
                    lang
                )
            )
        case .idle, .checking, .upToDate, .failed:
            return nil
        }
    }

    private func headerUpdateButton(
        id: String,
        text: String,
        symbol: String,
        color: Color,
        isOpen: Bool,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        let isHovered = hoveredHeaderButton == id
        return Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                Text(text)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .bold))
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                    .opacity(0.8)
            }
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(color.opacity(isOpen ? 0.22 : (isHovered ? 0.20 : 0.13)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(color.opacity(isOpen || isHovered ? 0.52 : 0.36), lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredHeaderButton = hovering ? id : (hoveredHeaderButton == id ? nil : hoveredHeaderButton)
        }
        .animation(.easeInOut(duration: 0.14), value: isOpen)
        .help(help)
    }

    private func headerIconButton(
        id: String,
        systemName: String,
        isActive: Bool,
        symbolSize: CGFloat,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        let isHovered = hoveredHeaderButton == id
        return Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: symbolSize, weight: .medium))
                .foregroundStyle(isActive ? Color.accentColor : (isHovered ? .primary : .secondary))
                .frame(width: 24, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(
                            isActive
                                ? Color.accentColor.opacity(0.14)
                                : (isHovered ? Color.primary.opacity(0.10) : Color.primary.opacity(0.06))
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(
                            isActive ? Color.accentColor.opacity(0.32) : Color.primary.opacity(0.09),
                            lineWidth: 0.75
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hovering in
            hoveredHeaderButton = hovering ? id : (hoveredHeaderButton == id ? nil : hoveredHeaderButton)
        }
    }

    private var helpPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(L10n.t("Antigravity Pilot 使用提示", "Antigravity Pilot Tips", lang), systemImage: "lightbulb.fill")
                .font(.headline)
                .foregroundStyle(.primary)

            Divider()

            VStack(alignment: .leading, spacing: 7) {
                helpBullet(L10n.t(
                    "Dock 单图标秒开：首次启动 Pilot 后，右键 Dock 上运行中的图标 →「选项 → 在程序坞中保留」，日常即可秒开。",
                    "Keep in Dock: Right-click the running icon in Dock → Options → Keep in Dock for one-click launch.",
                    lang
                ))
                helpBullet(L10n.t(
                    "0.1s 免重建热更新：仅修改代理端口、协议或 NO_PROXY 列表时，将直接写入外置 proxy.env，无需重复复制或重签名。",
                    "0.1s Hot Update: Changing ports, scheme, or NO_PROXY updates external proxy.env directly without copying or re-signing.",
                    lang
                ))
                helpBullet(L10n.t(
                    zhHans: "零注入原版应用：/Applications/Antigravity.app 平时保持只读不改动，仅在点击「一键更新原版并重建」时以 Google 官方签名包原子更新；开启顶部菜单栏图标时，关闭本窗口后监控缩入菜单栏。",
                    zhHant: "零注入原版應用：/Applications/Antigravity.app 平時保持唯讀不改動，僅在點擊「一鍵更新原版並重建」時以 Google 官方簽署套件原子更新；開啟頂部選單列圖示時，關閉本視窗後監控縮入選單列。",
                    en: "Zero-injection source: /Applications/Antigravity.app stays read-only unless you click Update & Rebuild (atomic Google-signed upgrade); when the menu bar icon is enabled, closing this window minimizes monitoring to the menu bar.",
                    ru: "Без вмешательства в оригинал: /Applications/Antigravity.app не изменяется без вашего нажатия «Обновить и пересобрать»; при включённой иконке в меню закрытие окна сворачивает Pilot туда.",
                    lang
                ))
            }
        }
        .padding(14)
        .frame(width: 330)
    }

    private func helpBullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text("•")
                .foregroundStyle(Color.accentColor)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var versionButtonTooltip: String {
        if let ver = updateStore.availableVersionBadgeText(skippedVersion: appModel.config.skippedUpdateVersion) {
            return L10n.t(
                zhHans: "发现新版本 v\(ver)，点击查看并更新",
                zhHant: "發現新版本 v\(ver)，點擊查看並更新",
                en: "Update v\(ver) available — click to view",
                ru: "Доступно обновление v\(ver) — нажмите для просмотра",
                lang
            )
        }
        return L10n.t("点击检查软件更新", "Click to check for updates", lang)
    }

    private var runtimeDotColor: Color {
        switch appModel.runtimeStatusKind {
        case .ready: return .green
        case .updateNeeded: return .orange
        case .notBuilt: return .secondary
        case .missingSource: return .red
        }
    }

    @ViewBuilder
    private var feedbackToastOverlay: some View {
        if let error = appModel.errorMessage {
            feedbackToastCard(message: error, isError: true)
        } else if let success = appModel.bannerSuccessMessage {
            feedbackToastCard(message: success, isError: false)
        }
    }

    private func feedbackToastCard(message: String, isError: Bool) -> some View {
        let accent: Color = isError ? .red : .green
        return HStack(alignment: .center, spacing: 8) {
            Image(systemName: isError ? "exclamationmark.octagon.fill" : "checkmark.circle.fill")
                .font(.callout)
                .foregroundStyle(accent)

            Text(message)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                appModel.dismissFeedback()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(L10n.t("关闭", "Dismiss", lang))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: 520)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.regularMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(accent.opacity(0.08))
                )
        }
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(accent.opacity(0.32), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.14), radius: 10, x: 0, y: 4)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var healthDotColor: Color {
        switch appModel.healthReport.level {
        case .checking: return .secondary
        case .healthy: return .green
        case .degraded: return .orange
        case .failed: return .red
        }
    }
}

private struct PilotMiniArcSpinner: View {
    var count: Int = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isSpinning = false

    private var showBadge: Bool {
        count > 1
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.20), lineWidth: 1.2)
            Circle()
                .trim(from: 0, to: 0.67)
                .stroke(
                    Color.primary.opacity(0.82),
                    style: StrokeStyle(lineWidth: 1.25, lineCap: .round)
                )
                .rotationEffect(.degrees(isSpinning && !reduceMotion ? 360 : 0))
            if showBadge {
                Text(count >= 10 ? "9+" : "\(count)")
                    .font(.system(size: count >= 10 ? 6.5 : 7.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
            }
        }
        .frame(width: showBadge ? 13 : 9, height: showBadge ? 13 : 9)
        .onAppear {
            startIfNeeded()
        }
        .onChange(of: reduceMotion) { newValue in
            if newValue {
                isSpinning = false
            } else {
                startIfNeeded()
            }
        }
    }

    private func startIfNeeded() {
        guard !reduceMotion else {
            isSpinning = false
            return
        }
        isSpinning = false
        withAnimation(.linear(duration: 1.33).repeatForever(autoreverses: false)) {
            isSpinning = true
        }
    }
}

extension View {
    @ViewBuilder
    func applyPulseSymbolEffect(_ active: Bool) -> some View {
        if #available(macOS 14, *), active {
            self.symbolEffect(.pulse)
        } else {
            self
        }
    }
}
