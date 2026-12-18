import AppKit
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

struct AdvancedSettingsView: View {
    @Environment(\.appLanguage) private var lang
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var appModel: AppModel
    @ObservedObject var monitorStore: MonitorStore
    var onHideToMenuBar: () -> Void

    @State private var isNoProxyExpanded = false
    @State private var isMaintenanceExpanded = false
    @State private var isGuardianExpanded = false
    @State private var isBehaviorExpanded = false
    @State private var isQuotaScopeExpanded = false
    @State private var isNotificationPermissionDenied = false
    @State private var showSigningTipPopover = false
    @State private var isHoveringSigningTip = false
    @State private var showStorageCleanupSheet = false
    @State private var reclaimableBytes: Int64?
    @State private var isScanningReclaimable = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                languageCard
                    .disabled(appModel.isAnyOperationBusy)

                chartPaletteCard
                    .disabled(appModel.isAnyOperationBusy)

                behaviorCard
                    .disabled(appModel.isAnyOperationBusy)

                guardianAndNotificationsCard
                    .disabled(appModel.isAnyOperationBusy)

                noProxyCard
                    .disabled(appModel.isAnyOperationBusy)

                maintenanceCard
                    .disabled(appModel.isAnyOperationBusy)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
        }
        .onChange(of: appModel.config.appLanguage) { _ in
            appModel.applyLanguageChange()
        }
        .onChange(of: appModel.config.chartPalette) { _ in
            appModel.savePreferencesOnly()
        }
        .onChange(of: appModel.config.noProxy) { _ in
            appModel.scheduleSaveNoProxy()
        }
        .onChange(of: appModel.config.enableMenuBarMonitor) { _ in
            appModel.savePreferencesOnly()
        }
        .onChange(of: appModel.config.menuBarQuotaMode) { _ in
            appModel.savePreferencesOnly()
        }
        .onChange(of: appModel.config.menuBarIconPosition) { _ in
            appModel.savePreferencesOnly()
        }
        .onChange(of: appModel.config.preventSleepWhileRunning) { _ in
            appModel.savePreferencesOnly()
        }
        .onChange(of: appModel.config.notifyOnTaskComplete) { _ in
            appModel.savePreferencesOnly()
        }
        .onChange(of: appModel.config.notifyOnApprovalNeeded) { _ in
            appModel.savePreferencesOnly()
        }
        .onChange(of: appModel.config.notifyOnQuotaRecovered) { _ in
            appModel.savePreferencesOnly()
        }
        .onChange(of: appModel.config.notifyOnLowQuota) { _ in
            appModel.savePreferencesOnly()
        }
        .onChange(of: appModel.config.notifyOnHighContext) { _ in
            appModel.savePreferencesOnly()
        }
        .onChange(of: appModel.config.notifyOnlyWhenBackground) { _ in
            appModel.savePreferencesOnly()
        }
        .onAppear {
            consumeExpandMaintenanceRequestIfNeeded()
            if isMaintenanceExpanded {
                refreshReclaimableSize()
            }
        }
        .onChange(of: appModel.requestedExpandMaintenanceCard) { _ in
            consumeExpandMaintenanceRequestIfNeeded()
        }
        .onChange(of: isMaintenanceExpanded) { expanded in
            if expanded {
                refreshReclaimableSize()
            }
        }
        .sheet(isPresented: $showStorageCleanupSheet) {
            StorageCleanupSheetView(support: appModel.support) {
                refreshReclaimableSize()
            }
            .environment(\.appLanguage, lang)
        }
    }

    private func consumeExpandMaintenanceRequestIfNeeded() {
        if appModel.requestedExpandMaintenanceCard {
            withAnimation(.easeInOut(duration: 0.18)) {
                isMaintenanceExpanded = true
            }
            appModel.requestedExpandMaintenanceCard = false
        }
    }

    private var languageCard: some View {
        PilotCard(padding: 10) {
            HStack(spacing: 12) {
                Label(L10n.t("界面语言", "Language", lang), systemImage: "globe")
                    .font(.subheadline.weight(.semibold))

                Spacer()

                if appModel.config.appLanguage == .system {
                    Text(L10n.t(
                        zhHans: "跟随系统",
                        zhHant: "跟隨系統",
                        en: "Auto",
                        ru: "Авто",
                        lang
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help(L10n.t(
                        zhHans: "当前跟随系统语言：简体中文（不支持的系统语言默认显示 English）",
                        zhHant: "目前跟隨系統語言：繁體中文（不支援的系統語言預設顯示 English）",
                        en: "Following system language: English (unsupported languages default to English)",
                        ru: "Язык системы: Русский (неподдерживаемые языки по умолчанию — English)",
                        lang
                    ))
                }

                Picker("", selection: $appModel.config.appLanguage) {
                    ForEach(AppLanguage.allCases) { option in
                        Text(option.displayName(in: lang)).tag(option)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 185)
            }
        }
    }

    private var chartPaletteCard: some View {
        let swatches = PilotMorandiPalette.previewSwatches(preset: appModel.config.chartPalette, colorScheme: colorScheme)
        return PilotCard(padding: 10) {
            HStack(spacing: 10) {
                Label(
                    L10n.t(
                        zhHans: "图表配色",
                        zhHant: "圖表配色",
                        en: "Chart Palette",
                        ru: "Палитра графиков",
                        lang
                    ),
                    systemImage: "paintpalette"
                )
                .font(.subheadline.weight(.semibold))

                Spacer()

                HStack(spacing: 4) {
                    ForEach(Array(swatches.enumerated()), id: \.offset) { _, swatch in
                        Circle()
                            .fill(swatch)
                            .frame(width: 8, height: 8)
                            .overlay(
                                Circle()
                                    .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.22 : 0.12), lineWidth: 0.5)
                            )
                    }
                }
                .padding(.trailing, 2)

                Picker("", selection: $appModel.config.chartPalette) {
                    ForEach(ChartPalettePreset.allCases) { option in
                        Text(option.displayName(in: lang)).tag(option)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 185)
            }
            .help(L10n.t(
                zhHans: "应用于热力图、趋势图、占比图、KPI 图标与上下文构成，并同步至应用内插件看板",
                zhHant: "套用於熱力圖、趨勢圖、佔比圖、KPI 圖示與上下文構成，並同步至應用內外掛看板",
                en: "Applies to heatmap, trend, breakdown charts, KPI icons & context breakdown, synced with the in-app plugin dashboard",
                ru: "Применяется к графикам, KPI и составу контекста, синхронизируется с панелью плагина",
                lang
            ))
        }
    }

    private var behaviorCard: some View {
        let menuBarEnabled = appModel.config.enableMenuBarMonitor
        return PilotCard(padding: 10) {
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        isBehaviorExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Label(L10n.t("菜单栏与开机自启", "Menu Bar & Login Item", lang), systemImage: "menubar.rectangle")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)

                        Spacer(minLength: 8)

                        PilotStatusPill(
                            text: menuBarEnabled
                                ? L10n.t(zhHans: "菜单栏已开", zhHant: "選單列已開", en: "Menu Bar On", ru: "Меню вкл.", lang)
                                : L10n.t(zhHans: "菜单栏已关", zhHant: "選單列已關", en: "Menu Bar Off", ru: "Меню выкл.", lang),
                            color: menuBarEnabled ? .green : .secondary,
                            showDot: false
                        )
                        .help(menuBarPreviewText)

                        PilotStatusPill(
                            text: LoginItemManager.compactBadgeText(for: lang),
                            color: appModel.loginItemEnabled ? .green : .secondary,
                            showDot: false
                        )

                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(isBehaviorExpanded ? 90 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isBehaviorExpanded {
                    Divider()

                    HStack(spacing: 10) {
                        Toggle(
                            L10n.t("显示顶部菜单栏图标", "Show Menu Bar Icon", lang),
                            isOn: $appModel.config.enableMenuBarMonitor
                        )
                        .font(.callout)
                        .help(L10n.t(
                            zhHans: "关闭后不显示 macOS 顶部菜单栏小图标；关闭主窗口将直接退出 Pilot。",
                            zhHant: "關閉後不顯示 macOS 頂部選單列小圖示；關閉主視窗將直接結束 Pilot。",
                            en: "Hide the macOS top menu bar icon; closing the main window will quit Pilot.",
                            ru: "Скрыть значок в строке меню macOS; закрытие главного окна завершит Pilot.",
                            lang
                        ))

                        Spacer(minLength: 8)

                        Text(L10n.t(
                            zhHans: "关闭窗口后常驻菜单栏",
                            zhHant: "關閉視窗後常駐選單列",
                            en: "Minimize to menu bar on close",
                            ru: "Сворачивать в меню при закрытии",
                            lang
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    }

                    if appModel.config.enableMenuBarMonitor {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                HStack(spacing: 6) {
                                    Text(L10n.t(
                                        zhHans: "菜单栏显示内容",
                                        zhHant: "選單列顯示內容",
                                        en: "Menu Bar Display",
                                        ru: "Строка меню",
                                        lang
                                    ))
                                    .font(.callout)
                                    .lineLimit(1)

                                    menuBarPreviewCapsule
                                }

                                Spacer(minLength: 8)

                                HStack(spacing: 6) {
                                    Text(L10n.t(
                                        zhHans: "图标位置",
                                        zhHant: "圖示位置",
                                        en: "Icon",
                                        ru: "Значок",
                                        lang
                                    ))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)

                                    menuBarIconPositionPicker
                                }
                            }

                            HStack(spacing: 8) {
                                MenuBarOrderableChipRow(
                                    order: $appModel.config.menuBarDisplayOrder,
                                    isEnabled: { item in
                                        appModel.config.isMenuBarItemEnabled(item)
                                    },
                                    onToggle: { item in
                                        appModel.config.toggleMenuBarItem(item)
                                        appModel.savePreferencesOnly()
                                    },
                                    onOrderCommitted: {
                                        appModel.savePreferencesOnly()
                                    },
                                    lang: lang
                                )

                                Spacer(minLength: 8)

                                Text(L10n.t(
                                    zhHans: "点击开关 · 左右拖拽排序",
                                    zhHant: "點擊開關 · 左右拖曳排序",
                                    en: "Click to toggle · Drag to reorder",
                                    ru: "Клик — вкл/выкл · Тяните",
                                    lang
                                ))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                            }
                        }
                        .padding(.leading, 18)

                        if appModel.config.showMenuBarQuotaPercent {
                            menuBarQuotaScopeSection
                                .padding(.leading, 18)
                        }
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(
                            L10n.t("开机登录时自动启动 Antigravity Pilot", "Launch Antigravity Pilot at login", lang),
                            isOn: Binding(
                                get: { appModel.loginItemEnabled },
                                set: { appModel.setLoginItem($0) }
                            )
                        )
                        .font(.callout)

                        Text(LoginItemManager.statusDescription(for: lang))
                            .font(.caption2)
                            .foregroundStyle(appModel.loginItemEnabled ? .green : .secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.leading, 18)
                    }
                }
            }
        }
    }

    private var menuBarPreviewText: String {
        var parts: [String] = []
        for item in appModel.config.enabledMenuBarDisplayItems {
            switch item {
            case .running:
                parts.append("②")
            case .context:
                parts.append("148K")
            case .quota:
                if monitorStore.liveHub != nil {
                    if let resolved = monitorStore.resolvedMenuBarQuota(config: appModel.config) {
                        switch resolved.windowKind {
                        case .fiveHour:
                            parts.append("5h \(resolved.remainingPercent)%")
                        case .weekly:
                            parts.append("7d \(resolved.remainingPercent)%")
                        case .unknown:
                            parts.append("\(resolved.remainingPercent)%")
                        }
                    }
                } else if !hasExcludedAllCachedPools {
                    parts.append("5h 39%")
                }
            }
        }
        if !parts.isEmpty {
            return parts.joined(separator: "  ")
        }
        return L10n.t(
            zhHans: "仅显示图标",
            zhHant: "僅顯示圖示",
            en: "Icon only",
            ru: "Только значок",
            lang
        )
    }

    private var menuBarPreviewCapsule: some View {
        let iconPos = appModel.config.menuBarIconPosition
        return HStack(spacing: 4) {
            if iconPos == .leading {
                menuBarPreviewIconView
            }

            Text(menuBarPreviewText)
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            if iconPos == .trailing {
                menuBarPreviewIconView
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .background(
            Capsule()
                .fill(Color.primary.opacity(0.05))
        )
    }

    @ViewBuilder
    private var menuBarPreviewIconView: some View {
        if let iconImage = Self.cachedPreviewMenuBarIcon {
            Image(nsImage: iconImage)
                .renderingMode(.template)
                .resizable()
                .interpolation(.high)
                .frame(width: 11, height: 11)
                .foregroundStyle(.secondary)
        } else {
            Image(systemName: "network.badge.shield.half.filled")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }

    private static let cachedPreviewMenuBarIcon: NSImage? = {
        guard let img = Bundle.main.image(forResource: NSImage.Name("menubar-icon")) else {
            return nil
        }
        let copy = img.copy() as? NSImage ?? img
        copy.isTemplate = true
        return copy
    }()

    private var menuBarIconPositionPicker: some View {
        HStack(spacing: 2) {
            ForEach(MenuBarIconPosition.allCases) { position in
                let isSelected = appModel.config.menuBarIconPosition == position
                Button {
                    guard appModel.config.menuBarIconPosition != position else { return }
                    withAnimation(.easeInOut(duration: 0.16)) {
                        appModel.config.menuBarIconPosition = position
                    }
                } label: {
                    Text(position.displayName(in: lang))
                        .font(.caption2.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(
                            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                .strokeBorder(isSelected ? Color.accentColor.opacity(0.32) : Color.clear, lineWidth: 0.8)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
        )
        .help(L10n.t(
            zhHans: "切换 Pilot 图标位于菜单栏显示内容的最左侧或最右侧",
            zhHant: "切換 Pilot 圖示位於選單列顯示內容的最左側或最右側",
            en: "Place the Pilot icon at the far left or far right of the menu bar items",
            ru: "Расположить значок Pilot слева или справа от элементов меню",
            lang
        ))
    }

    private var hasExcludedAllCachedPools: Bool {
        let pools = monitorStore.configurableQuotaPools
        guard !pools.isEmpty else { return false }
        let allKeys = pools.flatMap { pool in
            pool.windowKinds.map { QuotaPoolGroup.scopeKey(poolKey: pool.poolKey, windowKind: $0) }
        }
        guard !allKeys.isEmpty else { return false }
        return allKeys.allSatisfy { !appModel.config.isMenuBarQuotaKeyIncluded($0) }
    }

    private var menuBarQuotaScopeSection: some View {
        let pools = monitorStore.configurableQuotaPools
        let allKeys = pools.flatMap { pool in
            pool.windowKinds.map { QuotaPoolGroup.scopeKey(poolKey: pool.poolKey, windowKind: $0) }
        }
        let selectedCount = allKeys.filter { appModel.config.isMenuBarQuotaKeyIncluded($0) }.count
        let totalCount = allKeys.count
        let hasExcluded = !appModel.config.excludedMenuBarQuotaKeys.isEmpty
        let allExcluded = totalCount > 0 && selectedCount == 0
        let modeLabel = appModel.config.menuBarQuotaMode.displayName(in: lang)
        let summaryText = totalCount > 0 ? "\(modeLabel) · \(selectedCount)/\(totalCount)" : modeLabel

        return VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    isQuotaScopeExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Text(L10n.t(
                        zhHans: "配额监控范围",
                        zhHant: "配額監控範圍",
                        en: "Quota Monitor Scope",
                        ru: "Область квоты",
                        lang
                    ))
                    .font(.callout)
                    .foregroundStyle(.primary)

                    Spacer(minLength: 8)

                    PilotStatusPill(
                        text: summaryText,
                        color: allExcluded ? .orange : .secondary,
                        showDot: false
                    )

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isQuotaScopeExpanded ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isQuotaScopeExpanded {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 10) {
                        Text(L10n.t(
                            zhHans: "配额监控策略",
                            zhHant: "配額監控策略",
                            en: "Quota Strategy",
                            ru: "Режим квоты",
                            lang
                        ))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .help(L10n.t(
                            zhHans: "「跟随当前会话」优先显示当前活动会话所用模型所属配额池；「已选池中最低」始终显示所有已勾选池与窗口中的最低百分比。",
                            zhHant: "「跟隨目前工作階段」優先顯示目前活躍工作階段所用模型所屬配額池；「已選池中最低」始終顯示所有已勾選池與視窗中的最低百分比。",
                            en: "\"Follow active session\" prioritizes the quota pool of your active session's model; \"Lowest in scope\" always shows the lowest percentage across all selected pools and windows.",
                            ru: "«По активной сессии» показывает пул модели текущей сессии; «Минимум из выбранных» всегда показывает минимальный процент среди отмеченных.",
                            lang
                        ))

                        Spacer(minLength: 8)

                        Picker("", selection: $appModel.config.menuBarQuotaMode) {
                            ForEach(MenuBarQuotaMonitorMode.allCases) { mode in
                                Text(mode.displayName(in: lang)).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 185)
                    }

                    HStack(spacing: 8) {
                        Text(L10n.t(
                            zhHans: "监控范围（配额池 × 窗口）",
                            zhHant: "監控範圍（配額池 × 視窗）",
                            en: "Monitored Scope (Pool × Window)",
                            ru: "Область мониторинга (пул × окно)",
                            lang
                        ))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                        Spacer(minLength: 8)

                        if hasExcluded {
                            Button {
                                appModel.config.resetMenuBarQuotaScope()
                                appModel.savePreferencesOnly()
                            } label: {
                                Text(L10n.t(
                                    zhHans: "全部启用",
                                    zhHant: "全部啟用",
                                    en: "Select All",
                                    ru: "Выбрать все",
                                    lang
                                ))
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(Color.accentColor)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if pools.isEmpty {
                        Text(L10n.t(
                            zhHans: "启动 Antigravity 后将自动识别可用配额池（默认监控全部）。",
                            zhHant: "啟動 Antigravity 後將自動識別可用配額池（預設監控全部）。",
                            en: "Available quota pools will be detected automatically once Antigravity runs (all enabled by default).",
                            ru: "Доступные пулы квот определятся автоматически после запуска Antigravity (по умолчанию включены все).",
                            lang
                        ))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(pools) { pool in
                                let poolKeys = pool.windowKinds.map {
                                    QuotaPoolGroup.scopeKey(poolKey: pool.poolKey, windowKind: $0)
                                }
                                let anyIncluded = poolKeys.contains { appModel.config.isMenuBarQuotaKeyIncluded($0) }
                                let allPoolIncluded = poolKeys.allSatisfy { appModel.config.isMenuBarQuotaKeyIncluded($0) }

                                HStack(spacing: 8) {
                                    Button {
                                        appModel.config.setMenuBarQuotaKeys(poolKeys, included: !allPoolIncluded)
                                        appModel.savePreferencesOnly()
                                    } label: {
                                        Text(pool.title)
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(anyIncluded ? .primary : .secondary)
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                    }
                                    .buttonStyle(.plain)

                                    Spacer(minLength: 8)

                                    HStack(spacing: 6) {
                                        ForEach(pool.windowKinds, id: \.rawValue) { kind in
                                            let key = QuotaPoolGroup.scopeKey(poolKey: pool.poolKey, windowKind: kind)
                                            let included = appModel.config.isMenuBarQuotaKeyIncluded(key)
                                            menuBarCheckboxChip(title: kind.shortLabel(lang), isOn: included) {
                                                appModel.config.setMenuBarQuotaKey(key, included: !included)
                                                appModel.savePreferencesOnly()
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        if allExcluded {
                            Text(L10n.t(
                                zhHans: "当前未勾选任何配额项，顶栏将暂不显示配额百分比。",
                                zhHant: "目前未勾選任何配額項，頂列將暫不顯示配額百分比。",
                                en: "No quota items selected; the menu bar will omit the quota percentage.",
                                ru: "Квоты не выбраны — процент квоты в строке меню будет скрыт.",
                                lang
                            ))
                            .font(.caption2)
                            .foregroundStyle(.orange)
                        }
                    }
                }
                .padding(.leading, 12)
                .padding(.top, 2)
            }
        }
    }

    private func menuBarCheckboxChip(
        title: String,
        isOn: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: isOn ? "checkmark.square.fill" : "square")
                    .font(.system(size: 12))
                    .foregroundStyle(isOn ? Color.accentColor : Color.secondary.opacity(0.45))

                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(isOn ? .primary : .secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isOn ? Color.accentColor.opacity(0.08) : Color.primary.opacity(0.03))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(isOn ? Color.accentColor.opacity(0.38) : Color.primary.opacity(0.08), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var enabledGuardianFeatureCount: Int {
        [
            appModel.config.preventSleepWhileRunning,
            appModel.config.notifyOnTaskComplete,
            appModel.config.notifyOnApprovalNeeded,
            appModel.config.notifyOnQuotaRecovered,
            appModel.config.notifyOnLowQuota,
            appModel.config.notifyOnHighContext
        ].filter { $0 }.count
    }

    private var guardianAndNotificationsCard: some View {
        let hasHooks = McpPluginInstaller(support: appModel.support).hasHooksInstalled
        let showBackgroundOption = appModel.config.notifyOnTaskComplete
            || appModel.config.notifyOnApprovalNeeded
            || appModel.config.notifyOnHighContext
        return PilotCard(padding: 10) {
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        isGuardianExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Label(
                            L10n.t(
                                zhHans: "长任务护航与系统通知",
                                zhHant: "長任務護航與系統通知",
                                en: "Guardian & System Notifications",
                                ru: "Защита от сна и уведомления",
                                lang
                            ),
                            systemImage: "bell.badge"
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)

                        Spacer(minLength: 8)

                        PilotStatusPill(
                            text: hasHooks
                                ? L10n.t(
                                    zhHans: "Hooks 已就绪",
                                    zhHant: "Hooks 已就緒",
                                    en: "Hooks Ready",
                                    ru: "Hooks готовы",
                                    lang
                                )
                                : L10n.t(
                                    zhHans: "轮询模式",
                                    zhHant: "輪詢模式",
                                    en: "Polling",
                                    ru: "Опрос",
                                    lang
                                ),
                            color: hasHooks ? .green : .secondary,
                            showDot: false,
                            systemImage: hasHooks ? "bolt.fill" : "clock"
                        )
                        .help(hasHooks
                            ? L10n.t(
                                zhHans: "已部署原生生命周期 hooks.json，任务结束与提问可秒级提醒",
                                zhHant: "已部署原生生命週期 hooks.json，任務結束與提問可秒級提醒",
                                en: "Native lifecycle hooks.json is active for instant task & prompt alerts",
                                ru: "Активны нативные hooks.json для мгновенных уведомлений",
                                lang
                            )
                            : L10n.t(
                                zhHans: "当前通过轮询检测任务状态；在「应用内插件」安装插件后可启用 Hooks 秒级触发",
                                zhHant: "目前透過輪詢偵測任務狀態；在「應用內外掛」安裝外掛後可啟用 Hooks 秒級觸發",
                                en: "Currently polling status; install the In-App Plugin to enable instant Hooks",
                                ru: "Сейчас используется опрос; установите плагин для мгновенных Hooks",
                                lang
                            )
                        )

                        PilotStatusPill(
                            text: "\(enabledGuardianFeatureCount)/6",
                            color: enabledGuardianFeatureCount > 0 ? .green : .secondary,
                            showDot: false
                        )

                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(isGuardianExpanded ? 90 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isGuardianExpanded {
                    Divider()

                    Toggle(
                        L10n.t(
                            zhHans: "运行中自动防休眠（仅阻止系统空闲睡眠，允许屏幕息屏）",
                            zhHant: "執行中自動防休眠（僅阻止系統閒置睡眠，允許螢幕息屏）",
                            en: "Prevent system sleep while sessions run (display may sleep)",
                            ru: "Не давать Mac засыпать во время активных задач",
                            lang
                        ),
                        isOn: $appModel.config.preventSleepWhileRunning
                    )
                    .font(.callout)

                    Toggle(
                        L10n.t(
                            zhHans: "任务完成 / 异常中止时通知（点击切回 Antigravity）",
                            zhHant: "任務完成 / 異常中止時通知（點擊切回 Antigravity）",
                            en: "Notify when a task completes or errors (click focuses Antigravity)",
                            ru: "Уведомлять о завершении или ошибке задачи",
                            lang
                        ),
                        isOn: $appModel.config.notifyOnTaskComplete
                    )
                    .font(.callout)

                    Toggle(
                        L10n.t(
                            zhHans: "Agent 等待回复或审批时通知",
                            zhHant: "Agent 等待回覆或審批時通知",
                            en: "Notify when agent awaits input or approval",
                            ru: "Уведомлять при ожидании ответа или подтверждения",
                            lang
                        ),
                        isOn: $appModel.config.notifyOnApprovalNeeded
                    )
                    .font(.callout)

                    Toggle(
                        L10n.t(
                            zhHans: "共享配额池重置恢复时通知（低水位 ≤20% 恢复至 ≥80%）",
                            zhHant: "共享配額池重置恢復時通知（低水位 ≤20% 恢復至 ≥80%）",
                            en: "Notify when quota pool recovers (from ≤20% back to ≥80%)",
                            ru: "Уведомлять о восстановлении квоты (с ≤20% до ≥80%)",
                            lang
                        ),
                        isOn: $appModel.config.notifyOnQuotaRecovered
                    )
                    .font(.callout)

                    Toggle(
                        L10n.t(
                            zhHans: "共享配额池跌破低水位时预警（≤20%）",
                            zhHant: "共享配額池跌破低水位時預警（≤20%）",
                            en: "Warn when shared quota pool drops low (≤20%)",
                            ru: "Предупреждать при снижении квоты пула (≤20%)",
                            lang
                        ),
                        isOn: $appModel.config.notifyOnLowQuota
                    )
                    .font(.callout)

                    Toggle(
                        L10n.t(
                            zhHans: "会话上下文接近上限时预警（≥80% 或跨过 200K）",
                            zhHant: "工作階段上下文接近上限時預警（≥80% 或跨過 200K）",
                            en: "Warn when session context nears limit (≥80% or crosses 200K)",
                            ru: "Предупреждать при заполнении контекста (≥80% или >200K)",
                            lang
                        ),
                        isOn: $appModel.config.notifyOnHighContext
                    )
                    .font(.callout)

                    if showBackgroundOption || isNotificationPermissionDenied {
                        Divider()

                        HStack(spacing: 10) {
                            if showBackgroundOption {
                                Toggle(
                                    L10n.t(
                                        zhHans: "仅当 Antigravity 不在前台时弹出任务/审批/上下文预警",
                                        zhHant: "僅當 Antigravity 不在前台時彈出任務/審批/上下文預警",
                                        en: "Only notify for tasks/approvals/context alerts when Antigravity is in background",
                                        ru: "Уведомлять о задачах и контексте только когда Antigravity в фоне",
                                        lang
                                    ),
                                    isOn: $appModel.config.notifyOnlyWhenBackground
                                )
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }

                            Spacer(minLength: 8)

                            if isNotificationPermissionDenied {
                                Button(L10n.t(
                                    zhHans: "开启通知权限",
                                    zhHant: "開啟通知權限",
                                    en: "Enable Notifications",
                                    ru: "Включить уведомления",
                                    lang
                                )) {
                                    if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                                        NSWorkspace.shared.open(url)
                                    }
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                }
            }
        }
        .onAppear {
            refreshNotificationPermissionState()
        }
    }

    private func refreshNotificationPermissionState() {
        guard SystemNotificationService.isRunningInAppBundle else {
            isNotificationPermissionDenied = false
            return
        }
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            DispatchQueue.main.async {
                isNotificationPermissionDenied = (settings.authorizationStatus == .denied)
            }
        }
    }

    private var noProxyRuleCount: Int {
        appModel.config.effectiveNoProxy
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .count
    }

    private var noProxyCard: some View {
        PilotCard(padding: 10) {
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        isNoProxyExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Label(L10n.t("NO_PROXY 绕过规则", "NO_PROXY Bypass Rules", lang), systemImage: "arrow.triangle.branch")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)

                        Spacer(minLength: 8)

                        Text(L10n.t(
                            zhHans: "\(noProxyRuleCount) 条规则",
                            zhHant: "\(noProxyRuleCount) 條規則",
                            en: "\(noProxyRuleCount) rules",
                            ru: "\(noProxyRuleCount) правил",
                            lang
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(isNoProxyExpanded ? 90 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isNoProxyExpanded {
                    Divider()

                    HStack(alignment: .center, spacing: 8) {
                        Text(L10n.t(
                            "支持局域网 CIDR（如 192.168.0.0/16）与域名后缀（如 *.local），同时作用于 dylib hook、环境变量与 Chromium 主进程。",
                            "Supports LAN CIDRs (e.g. 192.168.0.0/16) and domain suffixes (e.g. *.local) across dylib hook, env vars, and Chromium.",
                            lang
                        ))
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                        Spacer(minLength: 8)

                        Button(L10n.t("恢复默认", "Reset Defaults", lang)) {
                            appModel.config.noProxy = ProxyConfig.defaultNoProxy
                            appModel.saveNoProxyNow()
                        }
                        .controlSize(.small)
                    }

                    TextField("localhost,127.0.0.1,192.168.0.0/16,*.local", text: $appModel.config.noProxy, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(2...4)
                        .font(.system(.caption, design: .monospaced))
                }
            }
        }
    }

    private var maintenanceCard: some View {
        PilotCard(padding: 10) {
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        isMaintenanceExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Label(L10n.t("通道摘要与副本维护", "Channel Summary & Maintenance", lang), systemImage: "wrench.and.screwdriver")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)

                        Spacer(minLength: 8)

                        if isPersistentSigningActive {
                            PilotStatusPill(
                                text: needsRebuildForSigning
                                    ? L10n.t(zhHans: "固定签名 · 待重建", zhHant: "固定簽章 · 待重建", en: "Persistent · Rebuild", ru: "Подпись · Пересборка", lang)
                                    : L10n.t(zhHans: "固定签名", zhHant: "固定簽章", en: "Persistent Sign", ru: "Пост. подпись", lang),
                                color: needsRebuildForSigning ? .orange : .green,
                                showDot: false
                            )
                        }

                        Text(verbatim: "socks5 :\(appModel.config.hookPort)")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)

                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(isMaintenanceExpanded ? 90 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isMaintenanceExpanded {
                    Divider()

                    persistentSigningSection

                    Divider()

                    PilotRecessedBox(padding: 7) {
                        VStack(alignment: .leading, spacing: 2.5) {
                            Text("dylib Hook: \(appModel.config.redactedHookProxyURL)")
                                .font(.system(.caption, design: .monospaced))
                            Text("Env / Chromium: \(appModel.config.envProxyURL)")
                                .font(.system(.caption, design: .monospaced))
                            Text("\(L10n.t("配置目录", "Config Dir", lang)): \(appModel.support.root.path)")
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }

                    HStack(spacing: 8) {
                        Button(L10n.t("打开配置目录", "Open Config Folder", lang)) {
                            try? appModel.support.ensureRoot()
                            NSWorkspace.shared.open(appModel.support.root)
                        }
                        .controlSize(.small)
                        .fixedSize()

                        if appModel.localSigningStatus.hasKeychainFiles {
                            Button(L10n.t(
                                zhHans: "移除本地证书",
                                zhHant: "移除本機憑證",
                                en: "Remove Local Cert",
                                ru: "Удалить серт.",
                                lang
                            )) {
                                appModel.removeLocalSigningIdentity()
                            }
                            .controlSize(.small)
                            .fixedSize()
                            .disabled(appModel.isConfiguringSigning)
                        }

                        Spacer()

                        Button(L10n.t("强制完整重建副本", "Force Full Rebuild", lang)) {
                            appModel.saveAndStart(
                                forceRebuild: true,
                                terminateRunningFirst: !appModel.runningInstances.isEmpty
                            ) {
                                onHideToMenuBar()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                        .controlSize(.small)
                        .fixedSize()
                    }

                    HStack(spacing: 8) {
                        Button {
                            showStorageCleanupSheet = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "trash")
                                    .font(.caption)
                                Text(L10n.t(
                                    zhHans: "清理缓存",
                                    zhHant: "清理快取",
                                    en: "Clean Cache",
                                    ru: "Очистить кэш",
                                    lang
                                ))
                                .lineLimit(1)
                                if let bytes = reclaimableBytes, bytes > 0 {
                                    Text("·")
                                        .foregroundStyle(.tertiary)
                                    Text(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
                                        .font(.caption2.weight(.semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(.orange)
                                        .lineLimit(1)
                                } else if isScanningReclaimable {
                                    ProgressView()
                                        .controlSize(.mini)
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .fixedSize()
                        .help(L10n.t(
                            zhHans: "安全移入废纸篓清理缓存，可在清理记录中一键还原",
                            zhHant: "安全移入垃圾桶清理快取，可在清理記錄中一鍵還原",
                            en: "Safely clean caches to Trash with one-click restore in the cleanup journal",
                            ru: "Безопасное перемещение кэша в Корзину с восстановлением в один клик",
                            lang
                        ))

                        Menu {
                            Button(L10n.t(
                                zhHans: "导出配置备份…",
                                zhHant: "匯出設定備份…",
                                en: "Export Config Backup…",
                                ru: "Экспорт резервной копии…",
                                lang
                            )) {
                                exportConfigBackup()
                            }

                            Button(L10n.t(
                                zhHans: "导入配置备份…",
                                zhHant: "匯入設定備份…",
                                en: "Import Config Backup…",
                                ru: "Импорт резервной копии…",
                                lang
                            )) {
                                importConfigBackup()
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "externaldrive.badge.timemachine")
                                    .font(.caption)
                                Text(L10n.t(
                                    zhHans: "备份与恢复",
                                    zhHant: "備份與恢復",
                                    en: "Backup & Restore",
                                    ru: "Резерв. копия",
                                    lang
                                ))
                                .font(.system(size: 12))
                                .lineLimit(1)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 8)
                            .frame(height: 20)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(colorScheme == .dark ? Color.white.opacity(0.09) : Color(NSColor.controlBackgroundColor))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.22 : 0.16), lineWidth: 0.75)
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()

                        Spacer()

                        Button {
                            exportRedactedDiagnostics()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "doc.text.magnifyingglass")
                                    .font(.caption)
                                Text(L10n.t(
                                    zhHans: "导出诊断包",
                                    zhHant: "匯出診斷包",
                                    en: "Export Diagnostics",
                                    ru: "Экспорт диагностики",
                                    lang
                                ))
                                .lineLimit(1)
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .fixedSize()
                        .help(L10n.t(
                            zhHans: "导出已脱敏的配置、健康诊断与日志信息包（JSON）",
                            zhHant: "匯出已脫敏的設定、健康診斷與日誌資訊包（JSON）",
                            en: "Export redacted config, health diagnostics, and log summary (JSON)",
                            ru: "Экспорт обезличенной диагностики и логов (JSON)",
                            lang
                        ))
                    }
                }
            }
        }
    }

    private func refreshReclaimableSize() {
        guard !isScanningReclaimable else { return }
        isScanningReclaimable = true
        let support = appModel.support
        let currentLang = lang
        Task.detached(priority: .utility) {
            let items = StorageMaintenanceService.scanAllowlistedItems(support: support, lang: currentLang)
            let total = items.reduce(Int64(0)) { $0 + $1.sizeBytes }
            await MainActor.run {
                self.reclaimableBytes = total
                self.isScanningReclaimable = false
            }
        }
    }

    private static func exportTimestampString() -> String {
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyyMMdd-HHmmss"
        return df.string(from: Date())
    }

    private func exportConfigBackup() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "antigravity-pilot-backup-\(Self.exportTimestampString()).json"
        let currentSupport = appModel.support
        let currentLang = lang
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                do {
                    try StorageMaintenanceService.exportConfigBackup(support: currentSupport, to: url)
                    appModel.showSuccessFeedback(L10n.t(
                        zhHans: "配置备份已导出：\(url.lastPathComponent)",
                        zhHant: "設定備份已匯出：\(url.lastPathComponent)",
                        en: "Config backup exported: \(url.lastPathComponent)",
                        ru: "Резервная копия сохранена: \(url.lastPathComponent)",
                        currentLang
                    ))
                } catch {
                    appModel.showErrorFeedback(error.localizedDescription)
                }
            }
        }
    }

    private func importConfigBackup() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        let currentSupport = appModel.support
        let currentLang = lang
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                do {
                    try StorageMaintenanceService.importConfigBackup(from: url, support: currentSupport)
                    appModel.load()
                    appModel.showSuccessFeedback(L10n.t(
                        zhHans: "配置备份已导入并重新加载",
                        zhHant: "設定備份已匯入並重新載入",
                        en: "Config backup imported and reloaded",
                        ru: "Резервная копия импортирована и применена",
                        currentLang
                    ))
                } catch {
                    appModel.showErrorFeedback(error.localizedDescription)
                }
            }
        }
    }

    private func exportRedactedDiagnostics() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "antigravity-pilot-diagnostics-\(Self.exportTimestampString()).json"
        let currentSupport = appModel.support
        let currentConfig = appModel.config
        let currentHealth = appModel.healthReport
        let currentLang = lang
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                do {
                    try StorageMaintenanceService.exportRedactedDiagnostics(
                        support: currentSupport,
                        config: currentConfig,
                        health: currentHealth,
                        privacyMasked: currentConfig.privacyMaskEnabled,
                        to: url
                    )
                    appModel.showSuccessFeedback(L10n.t(
                        zhHans: "脱敏诊断包已导出：\(url.lastPathComponent)",
                        zhHant: "脫敏診斷包已匯出：\(url.lastPathComponent)",
                        en: "Redacted diagnostics exported: \(url.lastPathComponent)",
                        ru: "Диагностика сохранена: \(url.lastPathComponent)",
                        currentLang
                    ))
                } catch {
                    appModel.showErrorFeedback(error.localizedDescription)
                }
            }
        }
    }

    private var isPersistentSigningActive: Bool {
        appModel.config.signingMode == .localSelfSigned && appModel.localSigningStatus.isReady
    }

    private var needsRebuildForSigning: Bool {
        isPersistentSigningActive
            && FileManager.default.fileExists(atPath: appModel.support.runtimeApp(for: appModel.selectedTarget).path)
            && (appModel.runtimeBundleIsAdHoc || appModel.hotUpdateStatus == .signingIdentityChanged)
    }

    private var persistentSigningSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Toggle(
                    L10n.t(
                        zhHans: "启用本地持久化签名（免重建后重复文件授权）",
                        zhHant: "啟用本機持久化簽章（免重建後重複檔案授權）",
                        en: "Enable persistent local signing (keep folder access on rebuild)",
                        ru: "Постоянная локальная подпись (сохранять доступ к папкам)",
                        lang
                    ),
                    isOn: Binding(
                        get: { isPersistentSigningActive },
                        set: { appModel.setPersistentSigningEnabled($0) }
                    )
                )
                .font(.callout)
                .disabled(appModel.isConfiguringSigning)

                Button {
                    showSigningTipPopover.toggle()
                } label: {
                    Image(systemName: "info.circle")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(
                            showSigningTipPopover
                                ? Color.accentColor
                                : (isHoveringSigningTip ? .primary : .secondary)
                        )
                        .frame(width: 20, height: 20)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    isHoveringSigningTip = hovering
                }
                .help(L10n.t(
                    zhHans: "查看开启需要提供什么信息及优点",
                    zhHant: "查看開啟需要提供什麼資訊及優點",
                    en: "See what authorization is required and its benefits",
                    ru: "Узнать, что требуется и какие преимущества",
                    lang
                ))
                .popover(isPresented: $showSigningTipPopover, arrowEdge: .bottom) {
                    PersistentSigningTipPopover()
                }

                if appModel.isConfiguringSigning {
                    ProgressView()
                        .controlSize(.mini)
                }

                Spacer(minLength: 8)

                PilotStatusPill(
                    text: signingStatusPillText,
                    color: isPersistentSigningActive ? (needsRebuildForSigning ? .orange : .green) : .secondary,
                    showDot: false
                )
            }

            Text(signingSubtitleText)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var signingStatusPillText: String {
        if isPersistentSigningActive {
            return needsRebuildForSigning
                ? L10n.t(zhHans: "待重建生效", zhHant: "待重建生效", en: "Rebuild to Apply", ru: "Нужна пересборка", lang)
                : L10n.t(zhHans: "已生效", zhHant: "已生效", en: "Active", ru: "Активна", lang)
        }
        return L10n.t(zhHans: "临时签名", zhHant: "臨時簽章", en: "Ad-hoc", ru: "Временная", lang)
    }

    private var signingSubtitleText: String {
        switch appModel.localSigningStatus {
        case .ready(let sha1, let cn, let expiresAt):
            let shortSHA = String(sha1.prefix(8))
            let yearText: String = {
                guard let expiresAt else { return "" }
                let fmt = DateFormatter()
                fmt.dateFormat = "yyyy-MM-dd"
                return " · \(fmt.string(from: expiresAt))"
            }()
            if isPersistentSigningActive {
                if needsRebuildForSigning {
                    return L10n.t(
                        zhHans: "证书 \(cn) (\(shortSHA)\(yearText)) 已就绪；请点击下方「强制完整重建副本」或概览主按钮应用到当前副本。",
                        zhHant: "憑證 \(cn) (\(shortSHA)\(yearText)) 已就緒；請點擊下方「強制完整重建副本」或概覽主按鈕套用到目前副本。",
                        en: "Certificate \(cn) (\(shortSHA)\(yearText)) is ready; rebuild the runtime copy once to apply.",
                        ru: "Сертификат \(cn) (\(shortSHA)\(yearText)) готов; пересоберите копию один раз для применения.",
                        lang
                    )
                }
                return L10n.t(
                    zhHans: "当前副本已使用本地证书 \(cn) (\(shortSHA)\(yearText)) 签名，后续重建将保留文件访问权限。",
                    zhHant: "目前副本已使用本機憑證 \(cn) (\(shortSHA)\(yearText)) 簽署，後續重建將保留檔案存取權限。",
                    en: "Signed with \(cn) (\(shortSHA)\(yearText)); future rebuilds preserve file access permissions.",
                    ru: "Подписано \(cn) (\(shortSHA)\(yearText)); пересборки сохраняют доступ к файлам.",
                    lang
                )
            }
            return L10n.t(
                zhHans: "本地证书 (\(shortSHA)) 已保留在配置目录，当前未启用；下次开启无需重新创建。",
                zhHant: "本機憑證 (\(shortSHA)) 已保留在設定目錄，目前未啟用；下次開啟無需重新建立。",
                en: "Local certificate (\(shortSHA)) is kept in config folder but disabled; re-enabling needs no setup.",
                ru: "Локальный сертификат (\(shortSHA)) сохранён, но отключён.",
                lang
            )
        case .untrusted(let sha1):
            let shortSHA = String(sha1.prefix(8))
            return L10n.t(
                zhHans: "本地证书 (\(shortSHA)) 尚未获系统信任；开启开关并验证 Touch ID / 密码即可启用。",
                zhHant: "本機憑證 (\(shortSHA)) 尚未獲系統信任；開啟開關並驗證 Touch ID / 密碼即可啟用。",
                en: "Local certificate (\(shortSHA)) is not trusted yet; enable the toggle and authorize once to use it.",
                ru: "Сертификат (\(shortSHA)) ещё не подтверждён; включите переключатель и подтвердите доверие.",
                lang
            )
        case .notProvisioned:
            return L10n.t(
                zhHans: "默认使用临时 Ad-hoc 签名（无需密码，但每次重建后创建新会话会再次询问文件权限）。",
                zhHant: "預設使用臨時 Ad-hoc 簽章（無需密碼，但每次重建後建立新工作階段會再次詢問檔案權限）。",
                en: "Using default ad-hoc signing (no password needed, but macOS re-prompts folder access after each rebuild).",
                ru: "Используется временная подпись (без пароля, но macOS запрашивает доступ к папкам после каждой пересборки).",
                lang
            )
        }
    }
}

struct PersistentSigningTipPopover: View {
    @Environment(\.appLanguage) private var lang
    var actionTitle: String? = nil
    var onAction: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(
                L10n.t(
                    zhHans: "本地持久化签名说明",
                    zhHant: "本機持久化簽章說明",
                    en: "Persistent Local Signing Guide",
                    ru: "О постоянной локальной подписи",
                    lang
                ),
                systemImage: "checkmark.shield"
            )
            .font(.callout.weight(.semibold))
            .foregroundStyle(.primary)

            Divider()

            VStack(alignment: .leading, spacing: 7) {
                tipSection(
                    title: L10n.t(
                        zhHans: "1. 开启需要提供什么？",
                        zhHant: "1. 開啟需要提供什麼？",
                        en: "1. What you need to provide",
                        ru: "1. Что потребуется",
                        lang
                    ),
                    detail: L10n.t(
                        zhHans: "仅首次开启时，系统会弹出一次 Touch ID 或 Mac 开机密码框，用于信任 Pilot 在独立目录生成的本地代码签名证书；切换证书后的第一次重建还需再点一次「允许访问文件」。不索取 Apple ID，也不修改你的登录钥匙串密码。",
                        zhHant: "僅首次開啟時，系統會彈出一次 Touch ID 或 Mac 開機密碼框，用於信任 Pilot 在獨立目錄產生的本機程式碼簽章憑證；切換憑證後的第一次重建還需再點一次「允許存取檔案」。不索取 Apple ID，也不修改你的登入鑰匙圈密碼。",
                        en: "On first enable, macOS asks once for Touch ID or your Mac password to trust Pilot's isolated code-signing certificate (scoped only to code signing, not HTTPS/SSL). You'll confirm folder access one final time on the first rebuild after switching. No Apple ID or login keychain password changes.",
                        ru: "При первом включении macOS один раз запросит Touch ID или пароль Mac для доверия локальному сертификату подписи кода (не влияет на HTTPS/SSL). После первой пересборки понадобится последний раз разрешить доступ к папке.",
                        lang
                    )
                )

                tipSection(
                    title: L10n.t(
                        zhHans: "2. 开启有什么优点？",
                        zhHant: "2. 開啟有什麼優點？",
                        en: "2. Benefits when enabled",
                        ru: "2. Преимущества",
                        lang
                    ),
                    detail: L10n.t(
                        zhHans: "以后无论原版 Antigravity 升级、Pilot 更新、切换图标还是强制重建副本，macOS 都会认出这是同一个应用，已有项目新建会话时不再重复弹出「请求访问文件」，麦克风与自动化权限也会一并保留。",
                        zhHant: "以後無論原版 Antigravity 升級、Pilot 更新、切換圖示還是強制重建副本，macOS 都會認出這是同一個應用，已有專案新建工作階段時不再重複彈出「請求存取檔案」，麥克風與自動化權限也會一併保留。",
                        en: "Across future Antigravity updates, Pilot updates, icon switches, and full rebuilds, macOS recognizes the same app identity—stopping repeated folder access prompts for existing projects while preserving mic & automation permissions.",
                        ru: "При всех будущих обновлениях Antigravity, Pilot, смене значка и пересборках macOS сохранит идентификацию приложения — повторных запросов доступа к папкам больше не будет.",
                        lang
                    )
                )

                tipSection(
                    title: L10n.t(
                        zhHans: "3. 不开启或取消会怎样？",
                        zhHant: "3. 不開啟或取消會怎樣？",
                        en: "3. If left off or cancelled",
                        ru: "3. Если не включать или отменить",
                        lang
                    ),
                    detail: L10n.t(
                        zhHans: "完全不影响正常使用：保持临时签名，不弹出密码框；若在系统认证框点「取消」，开关会自动恢复关闭状态。",
                        zhHant: "完全不影響正常使用：保持臨時簽章，不彈出密碼框；若在系統認證框點「取消」，開關會自動恢復關閉狀態。",
                        en: "Everything works normally with zero password prompts, though macOS will re-ask for folder access after each rebuild. Cancelling Touch ID reverts the toggle automatically.",
                        ru: "Всё работает штатно без паролей, но macOS будет запрашивать доступ к папкам после каждой пересборки. Отмена Touch ID автоматически выключит тумблер.",
                        lang
                    )
                )
            }

            if let actionTitle, let onAction {
                Divider()

                HStack {
                    Spacer()
                    Button(actionTitle) {
                        onAction()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
        }
        .padding(13)
        .frame(width: 320)
    }

    private func tipSection(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
            Text(detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct MenuBarChipWidthPreferenceKey: PreferenceKey {
    static var defaultValue: [MenuBarDisplayItem: CGFloat] = [:]

    static func reduce(value: inout [MenuBarDisplayItem: CGFloat], nextValue: () -> [MenuBarDisplayItem: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct MenuBarDragGrip: View {
    let opacity: Double

    var body: some View {
        VStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: 1.8) {
                    Circle().frame(width: 2, height: 2)
                    Circle().frame(width: 2, height: 2)
                }
            }
        }
        .foregroundStyle(Color.secondary.opacity(opacity))
        .accessibilityHidden(true)
    }
}

enum MenuBarOrderDragMath {
    static let defaultChipSpacing: CGFloat = 6
    static let defaultSwapHysteresis: CGFloat = 4
    static let defaultFallbackWidth: CGFloat = 76
    static let defaultEdgeOvershoot: CGFloat = 6

    static func width(
        for item: MenuBarDisplayItem,
        widths: [MenuBarDisplayItem: CGFloat],
        fallbackWidth: CGFloat = defaultFallbackWidth
    ) -> CGFloat {
        widths[item] ?? fallbackWidth
    }

    static func totalWidth(
        order: [MenuBarDisplayItem],
        widths: [MenuBarDisplayItem: CGFloat],
        spacing: CGFloat = defaultChipSpacing
    ) -> CGFloat {
        let sumWidths = order.reduce(CGFloat(0)) { $0 + width(for: $1, widths: widths) }
        let sumSpacing = CGFloat(max(0, order.count - 1)) * spacing
        return sumWidths + sumSpacing
    }

    static func slotMinX(
        for target: MenuBarDisplayItem,
        in currentOrder: [MenuBarDisplayItem],
        widths: [MenuBarDisplayItem: CGFloat],
        spacing: CGFloat = defaultChipSpacing
    ) -> CGFloat {
        var x: CGFloat = 0
        for item in currentOrder {
            if item == target {
                return x
            }
            x += width(for: item, widths: widths) + spacing
        }
        return x
    }

    static func slotMidX(
        for target: MenuBarDisplayItem,
        in currentOrder: [MenuBarDisplayItem],
        widths: [MenuBarDisplayItem: CGFloat],
        spacing: CGFloat = defaultChipSpacing
    ) -> CGFloat {
        let minX = slotMinX(for: target, in: currentOrder, widths: widths, spacing: spacing)
        return minX + width(for: target, widths: widths) / 2
    }

    static func clampedMidX(
        rawMidX: CGFloat,
        draggingItem: MenuBarDisplayItem,
        in currentOrder: [MenuBarDisplayItem],
        widths: [MenuBarDisplayItem: CGFloat],
        spacing: CGFloat = defaultChipSpacing,
        edgeOvershoot: CGFloat = defaultEdgeOvershoot
    ) -> CGFloat {
        let totalW = totalWidth(order: currentOrder, widths: widths, spacing: spacing)
        let halfW = width(for: draggingItem, widths: widths) / 2
        let minMid = halfW - edgeOvershoot
        let maxMid = max(minMid, totalW - halfW + edgeOvershoot)
        return min(max(rawMidX, minMid), maxMid)
    }

    static func resolveDragStep(
        order: [MenuBarDisplayItem],
        draggingItem: MenuBarDisplayItem,
        rawMidX: CGFloat,
        widths: [MenuBarDisplayItem: CGFloat],
        spacing: CGFloat = defaultChipSpacing,
        hysteresis: CGFloat = defaultSwapHysteresis,
        edgeOvershoot: CGFloat = defaultEdgeOvershoot
    ) -> (order: [MenuBarDisplayItem], clampedMidX: CGFloat, didSwap: Bool) {
        var current = MenuBarDisplayItem.normalizeOrder(order)
        let clamped = clampedMidX(
            rawMidX: rawMidX,
            draggingItem: draggingItem,
            in: current,
            widths: widths,
            spacing: spacing,
            edgeOvershoot: edgeOvershoot
        )

        var didSwap = false
        for _ in 0..<current.count {
            guard let idx = current.firstIndex(of: draggingItem) else { break }
            let wD = width(for: draggingItem, widths: widths)

            if idx < current.count - 1 {
                let neighbor = current[idx + 1]
                let wN = width(for: neighbor, widths: widths)
                let leftEdge = slotMinX(for: draggingItem, in: current, widths: widths, spacing: spacing)
                let threshold = leftEdge + (wD + wN + spacing) / 2 + hysteresis
                if clamped > threshold {
                    current.swapAt(idx, idx + 1)
                    didSwap = true
                    continue
                }
            }

            if idx > 0 {
                let neighbor = current[idx - 1]
                let wN = width(for: neighbor, widths: widths)
                let leftEdge = slotMinX(for: neighbor, in: current, widths: widths, spacing: spacing)
                let threshold = leftEdge + (wN + wD + spacing) / 2 - hysteresis
                if clamped < threshold {
                    current.swapAt(idx, idx - 1)
                    didSwap = true
                    continue
                }
            }

            break
        }

        return (current, clamped, didSwap)
    }
}

private struct MenuBarOrderableChipRow: View {
    @Environment(\.isEnabled) private var isControlEnabled
    @Binding var order: [MenuBarDisplayItem]
    let isEnabled: (MenuBarDisplayItem) -> Bool
    let onToggle: (MenuBarDisplayItem) -> Void
    let onOrderCommitted: () -> Void
    let lang: AppLanguage

    private let chipSpacing: CGFloat = 6

    @State private var itemWidths: [MenuBarDisplayItem: CGFloat] = [:]
    @State private var draggingItem: MenuBarDisplayItem?
    @State private var dragStartMidX: CGFloat = 0
    @State private var dragDesiredMidX: CGFloat = 0
    @State private var hoveredItem: MenuBarDisplayItem?

    private var tooltipText: String {
        L10n.t(
            zhHans: "点击切换显示状态，左右拖拽可调整在菜单栏中的排列顺序",
            zhHant: "點擊切換顯示狀態，左右拖曳可調整在選單列中的排列順序",
            en: "Click to toggle visibility, or drag left/right to reorder in the menu bar",
            ru: "Нажмите для вкл/выкл или перетащите влево/вправо для изменения порядка",
            lang
        )
    }

    var body: some View {
        let normalizedOrder = MenuBarDisplayItem.normalizeOrder(order)
        HStack(spacing: chipSpacing) {
            ForEach(normalizedOrder) { item in
                chipView(for: item, in: normalizedOrder)
            }
        }
        .overlay(
            MenuBarOrderableTrackOverlay(
                isInteractive: isControlEnabled,
                tooltip: tooltipText,
                hitTestItem: { x in
                    item(at: x, in: MenuBarDisplayItem.normalizeOrder(order))
                },
                onHoverItemChanged: { hovered in
                    hoveredItem = hovered
                },
                onDragStarted: { item in
                    let current = MenuBarDisplayItem.normalizeOrder(order)
                    let startMid = slotMidX(for: item, in: current)
                    draggingItem = item
                    dragStartMidX = startMid
                    dragDesiredMidX = startMid
                },
                onDragDeltaX: { item, deltaX in
                    handleDragDelta(item: item, deltaX: deltaX)
                },
                onDragEnded: { item, didDrag in
                    handleDragEnded(item: item, didDrag: didDrag)
                }
            )
        )
        .onPreferenceChange(MenuBarChipWidthPreferenceKey.self) { widths in
            itemWidths = widths
        }
        .onDisappear {
            draggingItem = nil
            hoveredItem = nil
        }
    }

    private func chipView(for item: MenuBarDisplayItem, in currentOrder: [MenuBarDisplayItem]) -> some View {
        let isOn = isEnabled(item)
        let isDragging = draggingItem == item
        let isHovered = hoveredItem == item
        let currentSlotMid = slotMidX(for: item, in: currentOrder)
        let visualOffsetX: CGFloat = isDragging ? (dragDesiredMidX - currentSlotMid) : 0

        return HStack(spacing: 4) {
            MenuBarDragGrip(opacity: isDragging ? 0.85 : (isHovered ? 0.60 : 0.32))

            Image(systemName: isOn ? "checkmark.square.fill" : "square")
                .font(.system(size: 12))
                .foregroundStyle(isOn ? Color.accentColor : Color.secondary.opacity(0.45))

            Text(item.displayName(in: lang))
                .font(.caption.weight(.medium))
                .foregroundStyle(isOn ? .primary : .secondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3.5)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isOn ? Color.accentColor.opacity(isDragging ? 0.14 : 0.08) : Color.primary.opacity(isDragging ? 0.07 : 0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(
                    isDragging
                        ? Color.accentColor.opacity(0.60)
                        : (isOn ? Color.accentColor.opacity(0.38) : Color.primary.opacity(0.08)),
                    lineWidth: 1
                )
        )
        .contentShape(Rectangle())
        .background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: MenuBarChipWidthPreferenceKey.self,
                    value: [item: proxy.size.width]
                )
            }
        )
        .scaleEffect(isDragging ? 1.04 : 1.0)
        .shadow(color: Color.black.opacity(isDragging ? 0.14 : 0), radius: 5, y: 2)
        .offset(x: visualOffsetX)
        .zIndex(isDragging ? 10 : 0)
    }

    private func handleDragDelta(item: MenuBarDisplayItem, deltaX: CGFloat) {
        if draggingItem != item {
            let current = MenuBarDisplayItem.normalizeOrder(order)
            let startMid = slotMidX(for: item, in: current)
            draggingItem = item
            dragStartMidX = startMid
            dragDesiredMidX = startMid
        }

        let current = MenuBarDisplayItem.normalizeOrder(order)
        let result = MenuBarOrderDragMath.resolveDragStep(
            order: current,
            draggingItem: item,
            rawMidX: dragStartMidX + deltaX,
            widths: itemWidths,
            spacing: chipSpacing
        )

        if result.didSwap {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                order = result.order
                dragDesiredMidX = result.clampedMidX
            }
        } else {
            dragDesiredMidX = result.clampedMidX
        }
    }

    private func handleDragEnded(item: MenuBarDisplayItem, didDrag: Bool) {
        if !didDrag {
            onToggle(item)
        } else {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                draggingItem = nil
            }
            onOrderCommitted()
        }
    }

    private func item(at x: CGFloat, in currentOrder: [MenuBarDisplayItem]) -> MenuBarDisplayItem? {
        var cursorX: CGFloat = 0
        for item in currentOrder {
            let w = width(for: item)
            if x >= cursorX && x <= cursorX + w {
                return item
            }
            cursorX += w + chipSpacing
        }
        return nil
    }

    private func width(for item: MenuBarDisplayItem) -> CGFloat {
        MenuBarOrderDragMath.width(for: item, widths: itemWidths)
    }

    private func slotMidX(for target: MenuBarDisplayItem, in currentOrder: [MenuBarDisplayItem]) -> CGFloat {
        MenuBarOrderDragMath.slotMidX(for: target, in: currentOrder, widths: itemWidths, spacing: chipSpacing)
    }
}

private struct MenuBarOrderableTrackOverlay: NSViewRepresentable {
    let isInteractive: Bool
    let tooltip: String
    let hitTestItem: (CGFloat) -> MenuBarDisplayItem?
    let onHoverItemChanged: (MenuBarDisplayItem?) -> Void
    let onDragStarted: (MenuBarDisplayItem) -> Void
    let onDragDeltaX: (MenuBarDisplayItem, CGFloat) -> Void
    let onDragEnded: (MenuBarDisplayItem, Bool) -> Void

    func makeNSView(context: Context) -> MenuBarTrackInteractionNSView {
        let view = MenuBarTrackInteractionNSView()
        updateCallbacks(on: view)
        return view
    }

    func updateNSView(_ nsView: MenuBarTrackInteractionNSView, context: Context) {
        updateCallbacks(on: nsView)
    }

    private func updateCallbacks(on view: MenuBarTrackInteractionNSView) {
        view.isInteractive = isInteractive
        if view.toolTip != tooltip {
            view.toolTip = tooltip
        }
        view.hitTestItem = hitTestItem
        view.onHoverItemChanged = onHoverItemChanged
        view.onDragStarted = onDragStarted
        view.onDragDeltaX = onDragDeltaX
        view.onDragEnded = onDragEnded
        if !isInteractive {
            view.cancelInteractionIfNeeded()
        }
    }
}

private final class MenuBarTrackInteractionNSView: NSView {
    var isInteractive = true
    var hitTestItem: ((CGFloat) -> MenuBarDisplayItem?)?
    var onHoverItemChanged: ((MenuBarDisplayItem?) -> Void)?
    var onDragStarted: ((MenuBarDisplayItem) -> Void)?
    var onDragDeltaX: ((MenuBarDisplayItem, CGFloat) -> Void)?
    var onDragEnded: ((MenuBarDisplayItem, Bool) -> Void)?

    private var trackingAreaRef: NSTrackingArea?
    private var activeItem: MenuBarDisplayItem?
    private var downPoint: NSPoint = .zero
    private var didDragBeyondThreshold = false
    private var hoveredItem: MenuBarDisplayItem?

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override var acceptsFirstResponder: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    func cancelInteractionIfNeeded() {
        if let item = activeItem {
            activeItem = nil
            let wasDragging = didDragBeyondThreshold
            didDragBeyondThreshold = false
            if wasDragging {
                onDragEnded?(item, true)
            }
        }
        if hoveredItem != nil {
            hoveredItem = nil
            onHoverItemChanged?(nil)
        }
        NSCursor.arrow.set()
    }

    private func updateHover(at localPoint: NSPoint) {
        guard isInteractive, bounds.contains(localPoint) else {
            if hoveredItem != nil {
                hoveredItem = nil
                onHoverItemChanged?(nil)
            }
            if activeItem == nil {
                NSCursor.arrow.set()
            }
            return
        }
        let hit = hitTestItem?(localPoint.x)
        if hit != hoveredItem {
            hoveredItem = hit
            onHoverItemChanged?(hit)
        }
        if activeItem == nil {
            if hit != nil {
                NSCursor.openHand.set()
            } else {
                NSCursor.arrow.set()
            }
        }
    }

    override func mouseEntered(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        updateHover(at: point)
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        updateHover(at: point)
    }

    override func mouseExited(with event: NSEvent) {
        if hoveredItem != nil {
            hoveredItem = nil
            onHoverItemChanged?(nil)
        }
        if activeItem == nil {
            NSCursor.arrow.set()
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard isInteractive else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point), let hit = hitTestItem?(point.x) else {
            activeItem = nil
            didDragBeyondThreshold = false
            return
        }
        activeItem = hit
        downPoint = point
        didDragBeyondThreshold = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard isInteractive, let item = activeItem else { return }
        let point = convert(event.locationInWindow, from: nil)
        let dx = point.x - downPoint.x
        let dy = point.y - downPoint.y

        if !didDragBeyondThreshold {
            guard hypot(dx, dy) >= 4 else { return }
            didDragBeyondThreshold = true
            NSCursor.closedHand.set()
            onDragStarted?(item)
        }
        onDragDeltaX?(item, dx)
    }

    override func mouseUp(with event: NSEvent) {
        guard let item = activeItem else { return }
        let wasDragging = didDragBeyondThreshold
        activeItem = nil
        didDragBeyondThreshold = false
        if isInteractive {
            onDragEnded?(item, wasDragging)
        }
        let point = convert(event.locationInWindow, from: nil)
        updateHover(at: point)
    }
}
