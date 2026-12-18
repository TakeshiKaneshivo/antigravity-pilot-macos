import AppKit
import Combine
import CoreText
import CryptoKit
import Darwin
import SQLite3
import SwiftUI

@main
enum AppEntry {
    static func main() {
        if CommandLine.arguments.contains("--smoke-test") {
            SmokeTestRunner.runAndExit()
        } else if CommandLine.arguments.contains("--notify-runtime-update") {
            SystemNotificationService.runHeadlessRuntimeUpdateNotificationAndExit(arguments: CommandLine.arguments)
        } else {
            AntigravityProxyApp.main()
        }
    }
}

struct AntigravityProxyApp: App {
    @NSApplicationDelegateAdaptor(BuilderAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup("Antigravity Pilot", id: "main") {
            MainWindowView(
                appModel: appDelegate.appModel,
                monitorStore: appDelegate.monitorStore,
                accountStore: appDelegate.accountStore,
                updateStore: appDelegate.updateStore,
                antigravityUpdateStore: appDelegate.antigravityUpdateStore,
                geminiUpdateStore: appDelegate.geminiUpdateStore,
                onHideToMenuBar: {
                    appDelegate.hideMainWindowToMenuBar()
                }
            )
            .onAppear {
                appDelegate.registerMainWindowIfNeeded()
            }
        }
        .windowResizability(.contentSize)
    }
}

@MainActor
final class BuilderAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let appModel = AppModel()
    let monitorStore = MonitorStore()
    lazy var accountStore = AccountStore(appModel: appModel, monitorStore: monitorStore)
    let updateStore = UpdateStore()
    let antigravityUpdateStore = AntigravityUpdateStore(target: .antigravity)
    let geminiUpdateStore = AntigravityUpdateStore(target: .gemini)
    let powerAssertionService = PowerAssertionService()
    private let notificationService = SystemNotificationService.shared
    private var statusBarController: StatusBarController?
    private weak var mainWindow: NSWindow?
    private var mainWindowMouseDownMonitor: Any?
    private var hasClearedInitialWindowFocus = false
    private var cancellables = Set<AnyCancellable>()
    private var lastConsumedHookEpoch: Double = Date().timeIntervalSince1970
    private var lastReopenOpenedMainWindowAt: Date?
    private var wakeObserver: NSObjectProtocol?
    private var wakeCheckTask: Task<Void, Never>?
    private var lastProxyHealthLevel: ProxyHealthLevel = .checking

    func applicationDidFinishLaunching(_ notification: Notification) {
        appModel.load()
        monitorStore.start()
        accountStore.load()
        accountStore.startAutoRotateDaemon()
        let appSupport = appModel.support
        notificationService.configure(
            onOpenMainWindow: { [weak self] in
                self?.showMainWindow()
            },
            onOpenMonitorTab: { [weak self] in
                self?.appModel.requestOpenTab(.monitor)
                self?.showMainWindow()
            },
            onOpenUpdatePopover: { [weak self] in
                self?.showMainWindow()
                self?.updateStore.requestOpenUpdatePopover()
            },
            onOpenProxyTab: { [weak self] in
                guard let self else { return }
                self.appModel.requestOpenTab(.proxy)
                self.appModel.selectTarget(.antigravity)
                self.showMainWindow()
                self.antigravityUpdateStore.requestOpenUpdatePopover()
            },
            onOpenGeminiUpdate: { [weak self] in
                guard let self else { return }
                self.appModel.requestOpenTab(.proxy)
                self.appModel.selectTarget(.gemini)
                self.showMainWindow()
                self.geminiUpdateStore.requestOpenUpdatePopover()
            },
            onWillFocusAntigravity: { [weak self] in
                guard let self else { return }
                if self.appModel.config.enableMenuBarMonitor,
                   let reopenedAt = self.lastReopenOpenedMainWindowAt,
                   Date().timeIntervalSince(reopenedAt) < 1.2 {
                    self.lastReopenOpenedMainWindowAt = nil
                    self.hideMainWindowToMenuBar()
                }
            }
        )
        SystemNotificationService.writePIDFile(at: appSupport.pilotPIDURL)
        notificationService.startDarwinListener { [weak self] in
            guard let self else { return }
            self.appModel.refreshRuntimeStatus()
            self.notificationService.postRuntimeUpdateNeeded(language: self.appModel.config.appLanguage)
        }
        notificationService.startHookEventDarwinListener { [weak self] in
            self?.handleHookEvents()
        }
        if FileManager.default.fileExists(atPath: appSupport.runtimeApp(for: .antigravity).path)
            || FileManager.default.fileExists(atPath: appSupport.runtimeApp(for: .gemini).path)
            || appModel.config.autoCheckUpdates
            || appModel.config.notifyOnTaskComplete
            || appModel.config.notifyOnApprovalNeeded
            || appModel.config.notifyOnQuotaRecovered
            || appModel.config.notifyOnLowQuota
            || appModel.config.notifyOnHighContext {
            notificationService.requestAuthorizationIfNeeded()
        }

        monitorStore.excludedQuotaKeysProvider = { [weak self] in
            Set(self?.appModel.config.excludedMenuBarQuotaKeys ?? [])
        }
        monitorStore.onQuotaRecovered = { [weak self] event in
            guard let self else { return }
            self.notificationService.postQuotaRecovered(
                poolTitle: event.poolTitle,
                windowKind: event.windowKind,
                remainingPercent: event.remainingPercent,
                config: self.appModel.config
            )
        }
        monitorStore.onLowQuotaAlert = { [weak self] event in
            guard let self else { return }
            self.notificationService.postLowQuotaAlert(
                poolTitle: event.poolTitle,
                windowKind: event.windowKind,
                remainingPercent: event.remainingPercent,
                resetTime: event.resetTime,
                config: self.appModel.config
            )
        }
        monitorStore.onHighContextAlert = { [weak self] event in
            guard let self else { return }
            self.notificationService.postHighContextAlert(
                cascadeId: event.cascadeId,
                title: event.title,
                kind: event.kind,
                activeContextTokens: event.activeContextTokens,
                contextLimitTokens: event.contextLimitTokens,
                usagePercent: event.usagePercent,
                config: self.appModel.config
            )
        }
        monitorStore.onSessionCompletedFallback = { [weak self] session in
            guard let self else { return }
            self.notificationService.postTaskFinished(
                conversationId: session.id,
                title: session.title,
                workspaceName: session.workspaceName,
                isError: false,
                errorDetail: nil,
                config: self.appModel.config
            )
        }
        monitorStore.onSessionApprovalFallback = { [weak self] session in
            guard let self else { return }
            self.notificationService.postApprovalNeeded(
                conversationId: session.id,
                title: session.title,
                workspaceName: session.workspaceName,
                detail: nil,
                config: self.appModel.config
            )
        }
        if FileManager.default.fileExists(atPath: appSupport.externalProxyEnvURL.path),
           let currentPilotPath = RuntimeBuilder.currentPilotAppPath(),
           RuntimeBuilder.readEnvValue(key: "AG_PILOT_APP_PATH", from: appSupport.externalProxyEnvURL) != currentPilotPath {
            try? RuntimeBuilder.writeExternalProxyEnv(config: appModel.config, support: appSupport)
        }
        let bundleURL = Bundle.main.bundleURL
        Task.detached(priority: .utility) {
            if AppUpdateService.refreshBundleIconCacheIfChanged(bundleURL: bundleURL, support: appSupport) {
                await MainActor.run {
                    NSWorkspace.shared.noteFileSystemChanged(bundleURL.path)
                }
            }
        }
        updateStore.onUpdateAvailable = { [weak self] manifest in
            guard let self else { return }
            self.notificationService.postPilotUpdateAvailable(
                version: manifest.version,
                skippedVersion: self.appModel.config.skippedUpdateVersion,
                lang: self.appModel.config.appLanguage
            )
        }
        antigravityUpdateStore.onUpdateAvailable = { [weak self] installedVersion, manifest in
            guard let self else { return }
            self.notificationService.postAntigravityUpdateAvailable(
                installedVersion: installedVersion,
                newVersion: manifest.version,
                skippedVersion: self.appModel.config.skippedAntigravityVersion,
                lang: self.appModel.config.appLanguage
            )
        }
        geminiUpdateStore.onUpdateAvailable = { [weak self] installedVersion, manifest in
            guard let self else { return }
            self.notificationService.postGeminiUpdateAvailable(
                installedVersion: installedVersion,
                newVersion: manifest.version,
                skippedVersion: self.appModel.config.skippedGeminiVersion,
                lang: self.appModel.config.appLanguage
            )
        }
        updateStore.startAutoCheckSchedule { [weak self] in
            self?.appModel.config ?? .defaultConfig
        }
        antigravityUpdateStore.startAutoCheckSchedule { [weak self] in
            self?.appModel.config ?? .defaultConfig
        }
        geminiUpdateStore.startAutoCheckSchedule { [weak self] in
            self?.appModel.config ?? .defaultConfig
        }
        let initialConfig = appModel.config
        let monitorRef = monitorStore
        Task.detached(priority: .background) {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            let updated = await PricingSyncService.syncIfNeeded(config: initialConfig, support: appSupport)
            if updated {
                await MainActor.run {
                    monitorRef.refreshHistory(queueIfBusy: true)
                }
            }
        }

        statusBarController = StatusBarController(
            appModel: appModel,
            monitorStore: monitorStore,
            updateStore: updateStore,
            antigravityUpdateStore: antigravityUpdateStore,
            geminiUpdateStore: geminiUpdateStore,
            powerAssertionService: powerAssertionService,
            onOpenMainWindow: { [weak self] in self?.showMainWindow() },
            onOpenUpdatePopover: { [weak self] in
                self?.showMainWindow()
                self?.updateStore.requestOpenUpdatePopover()
            },
            onQuit: { NSApplication.shared.terminate(nil) }
        )
        statusBarController?.updateVisibilityAndTitle()

        appModel.$config
            .receive(on: DispatchQueue.main)
            .sink { [weak self] config in
                guard let self else { return }
                self.statusBarController?.updateVisibilityAndTitle()
                self.powerAssertionService.sync(
                    enabled: config.preventSleepWhileRunning,
                    activeRunningCount: self.monitorStore.activeRunningSessionCount
                )
                if !config.enableMenuBarMonitor {
                    NSApp.setActivationPolicy(.regular)
                }
            }
            .store(in: &cancellables)

        monitorStore.$activeRunningSessionCount
            .receive(on: DispatchQueue.main)
            .sink { [weak self] runningCount in
                guard let self else { return }
                self.powerAssertionService.sync(
                    enabled: self.appModel.config.preventSleepWhileRunning,
                    activeRunningCount: runningCount
                )
            }
            .store(in: &cancellables)

        monitorStore.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.statusBarController?.updateVisibilityAndTitle()
                }
            }
            .store(in: &cancellables)

        appModel.$healthReport
            .receive(on: DispatchQueue.main)
            .sink { [weak self] report in
                guard let self else { return }
                let prev = self.lastProxyHealthLevel
                self.lastProxyHealthLevel = report.level
                if prev != .healthy && report.level == .healthy {
                    self.triggerDueUpdateChecks(forceRetryIfFailed: true)
                }
            }
            .store(in: &cancellables)

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.wakeCheckTask?.cancel()
                self.wakeCheckTask = Task { @MainActor [weak self] in
                    let delayNs = UInt64(UpdateCheckPolicy.wakeDelaySeconds * 1_000_000_000)
                    try? await Task.sleep(nanoseconds: delayNs)
                    guard !Task.isCancelled, let self else { return }
                    self.triggerDueUpdateChecks()
                }
            }
        }

        registerMainWindowIfNeeded()
    }

    private func triggerDueUpdateChecks(forceRetryIfFailed: Bool = false) {
        let cfg = appModel.config
        updateStore.checkIfDue(config: cfg, forceRetryIfFailed: forceRetryIfFailed)
        antigravityUpdateStore.checkIfDue(config: cfg, forceRetryIfFailed: forceRetryIfFailed)
        geminiUpdateStore.checkIfDue(config: cfg, forceRetryIfFailed: forceRetryIfFailed)
    }

    private func handleHookEvents() {
        let result = PilotHookProcessor.drainUnconsumedEvents(
            from: appModel.support.hookEventsURL,
            sinceEpoch: lastConsumedHookEpoch
        )
        if result.latestEpoch > lastConsumedHookEpoch {
            lastConsumedHookEpoch = result.latestEpoch
        }
        guard !result.events.isEmpty else { return }
        let config = appModel.config
        let sessionById = Dictionary(
            monitorStore.sessions.map { ($0.id.lowercased(), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var cachedLocalMetadata: [String: LocalSessionMetadata]?
        let resolveLocalMetadata: () -> [String: LocalSessionMetadata] = {
            if let cachedLocalMetadata {
                return cachedLocalMetadata
            }
            let loaded = LocalSessionIndexReader.loadMetadata()
            cachedLocalMetadata = loaded
            return loaded
        }

        for ev in result.events {
            let matchedSession = ev.conversationId.isEmpty ? nil : sessionById[ev.conversationId.lowercased()]
            let title = matchedSession?.title ?? ev.summary
            let ws = matchedSession?.workspaceName ?? ev.workspaceName
            switch ev.kind {
            case .taskCompleted, .taskErrored:
                let metadata = (matchedSession == nil && !ev.conversationId.isEmpty)
                    ? resolveLocalMetadata()
                    : [:]
                if PilotHookProcessor.shouldSuppressTaskNotification(
                    conversationId: ev.conversationId,
                    sessions: monitorStore.sessions,
                    localMetadata: metadata
                ) {
                    continue
                }
                notificationService.postTaskFinished(
                    conversationId: ev.conversationId,
                    title: title,
                    workspaceName: ws,
                    isError: ev.kind == .taskErrored,
                    errorDetail: ev.kind == .taskErrored ? ev.errorDetail : nil,
                    config: config
                )
            case .approvalNeeded:
                notificationService.postApprovalNeeded(
                    conversationId: ev.conversationId,
                    title: title,
                    workspaceName: ws,
                    detail: ev.summary,
                    config: config
                )
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if SystemNotificationService.isExternalFocusPending() {
            return false
        }
        let wasVisible = mainWindow?.isVisible == true && mainWindow?.isMiniaturized == false
        if !wasVisible {
            lastReopenOpenedMainWindowAt = Date()
        }
        showMainWindow()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !appModel.config.enableMenuBarMonitor
    }

    func applicationWillTerminate(_ notification: Notification) {
        accountStore.stopAutoRotateDaemon()
        wakeCheckTask?.cancel()
        wakeCheckTask = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        powerAssertionService.releaseIfNeeded()
        notificationService.stopDarwinListener()
        SystemNotificationService.removePIDFileIfOwned(at: appModel.support.pilotPIDURL)
        if let monitor = mainWindowMouseDownMonitor {
            NSEvent.removeMonitor(monitor)
            mainWindowMouseDownMonitor = nil
        }
    }

    private func findAndConfigureMainWindow() -> NSWindow? {
        if let existing = mainWindow {
            installMainWindowFocusDismissMonitorIfNeeded()
            return existing
        }
        for window in NSApplication.shared.windows where !(window is NSPanel) {
            if window.className.contains("NSStatusBar") { continue }
            self.mainWindow = window
            window.delegate = self
            window.styleMask.insert(.fullSizeContentView)
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.initialFirstResponder = nil
            installMainWindowFocusDismissMonitorIfNeeded()
            clearAutomaticTextFieldFocus(in: window)
            return window
        }
        return nil
    }

    private func clearAutomaticTextFieldFocus(in window: NSWindow) {
        DispatchQueue.main.async { [weak window] in
            guard let window else { return }
            if window.firstResponder is NSTextView || window.firstResponder is NSTextField {
                window.makeFirstResponder(nil)
            }
        }
    }

    private func installMainWindowFocusDismissMonitorIfNeeded() {
        guard mainWindowMouseDownMonitor == nil else { return }
        mainWindowMouseDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            guard let self, let window = event.window, window === self.mainWindow else {
                return event
            }

            let activeControl: NSView?
            if let textView = window.firstResponder as? NSTextView {
                activeControl = (textView.delegate as? NSView) ?? textView
            } else if let textField = window.firstResponder as? NSTextField {
                activeControl = textField
            } else {
                activeControl = nil
            }

            guard let activeControl else {
                return event
            }

            let localPoint = activeControl.convert(event.locationInWindow, from: nil)
            if activeControl.bounds.contains(localPoint) {
                return event
            }

            let hitView = window.contentView?.superview?.hitTest(event.locationInWindow)
                ?? window.contentView?.hitTest(event.locationInWindow)
            var cursor = hitView
            while let current = cursor {
                if let targetField = current as? NSTextField, targetField.isEditable, targetField.isEnabled {
                    return event
                }
                if let targetTextView = current as? NSTextView, targetTextView.isEditable {
                    return event
                }
                cursor = current.superview
            }

            window.makeFirstResponder(nil)
            return event
        }
    }

    func registerMainWindowIfNeeded() {
        DispatchQueue.main.async { [weak self] in
            _ = self?.findAndConfigureMainWindow()
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if appModel.config.enableMenuBarMonitor {
            hideMainWindowToMenuBar()
            return false
        }
        return true
    }

    func hideMainWindowToMenuBar() {
        let window = findAndConfigureMainWindow()
        window?.orderOut(nil)
        monitorStore.setInteractiveVisible(statusBarController?.isPopoverShown == true)
        NSApp.setActivationPolicy(.accessory)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if !hasClearedInitialWindowFocus {
            hasClearedInitialWindowFocus = true
            if let window = (notification.object as? NSWindow) ?? mainWindow {
                clearAutomaticTextFieldFocus(in: window)
            }
        }
        triggerDueUpdateChecks()
    }

    func showMainWindow() {
        let wasVisible = mainWindow?.isVisible == true && mainWindow?.isMiniaturized == false
        NSApp.setActivationPolicy(.regular)
        statusBarController?.closePopover()
        monitorStore.setInteractiveVisible(true)
        appModel.clearSuccessFeedbackIfNeeded()
        appModel.refreshRuntimeStatus()
        appModel.refreshRunningInstances()
        triggerDueUpdateChecks()

        if let window = findAndConfigureMainWindow() ?? NSApplication.shared.windows.first(where: { !($0 is NSPanel) && !$0.className.contains("NSStatusBar") }) {
            mainWindow = window
            window.delegate = self
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
            if !wasVisible {
                clearAutomaticTextFieldFocus(in: window)
            }
        }
        NSApp.activate(ignoringOtherApps: true)
    }
}

@MainActor
final class StatusBarController: NSObject, NSPopoverDelegate, NSMenuDelegate {
    struct OrderedStatusBarLayout: Equatable {
        let items: [MenuBarDisplayItem]
        let badgeKey: Int
        let contextText: String?
        let quotaRemainingPercent: Int?
        let quotaWindowKind: QuotaWindowKind
        let iconPosition: MenuBarIconPosition

        var cacheKey: String {
            let itemKeys = items.map(\.rawValue).joined(separator: ",")
            return "\(iconPosition.rawValue)|\(itemKeys)|\(badgeKey)|\(contextText ?? "")|\(quotaRemainingPercent.map(String.init) ?? "")|\(quotaWindowKind.rawValue)"
        }
    }

    private enum SpinnerRenderMode: Equatable {
        case none
        case leadingStandard(badgeKey: Int)
        case orderedComposite(OrderedStatusBarLayout)
    }

    nonisolated private static let spinnerFrameCount = 16
    private static let spinnerFrameInterval: TimeInterval = 1.0 / 12.0
    nonisolated static let singleSpinnerImageSize = NSSize(width: 32, height: 18)
    nonisolated static let badgedSpinnerImageSize = NSSize(width: 36, height: 18)
    private static var cachedBaseIcon: NSImage?
    private static var cachedSpinnerFrames: [Int: [NSImage]] = [:]
    private static var cachedOrderedCompositeKey: String?
    private static var cachedOrderedCompositeFrames: [NSImage] = []

    private let appModel: AppModel
    private let monitorStore: MonitorStore
    private let updateStore: UpdateStore
    private let onOpenMainWindow: () -> Void
    private let onOpenUpdatePopover: () -> Void
    private let onQuit: () -> Void

    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var contextMenu: NSMenu?
    nonisolated(unsafe) private var spinnerTimer: Timer?
    private var spinnerFrameIndex: Int = 0
    private var isShowingSpinner: Bool = false
    private var activeSpinnerCount: Int = 0
    private var activeSpinnerMode: SpinnerRenderMode = .none
    private var lastAttributedTitleKey: String?
    nonisolated(unsafe) private var pendingSingleClickWorkItem: DispatchWorkItem?
    nonisolated(unsafe) private var globalPopoverMonitor: Any?
    nonisolated(unsafe) private var localPopoverMonitor: Any?

    var isPopoverShown: Bool {
        popover.isShown
    }

    private var hasVisibleMainWindow: Bool {
        NSApplication.shared.windows.contains {
            !($0 is NSPanel) && !$0.className.contains("NSStatusBar") && $0.isVisible && !$0.isMiniaturized
        }
    }

    deinit {
        spinnerTimer?.invalidate()
        pendingSingleClickWorkItem?.cancel()
        if let global = globalPopoverMonitor {
            NSEvent.removeMonitor(global)
        }
        if let local = localPopoverMonitor {
            NSEvent.removeMonitor(local)
        }
    }

    init(
        appModel: AppModel,
        monitorStore: MonitorStore,
        updateStore: UpdateStore,
        antigravityUpdateStore: AntigravityUpdateStore,
        geminiUpdateStore: AntigravityUpdateStore,
        powerAssertionService: PowerAssertionService,
        onOpenMainWindow: @escaping () -> Void,
        onOpenUpdatePopover: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.appModel = appModel
        self.monitorStore = monitorStore
        self.updateStore = updateStore
        self.onOpenMainWindow = onOpenMainWindow
        self.onOpenUpdatePopover = onOpenUpdatePopover
        self.onQuit = onQuit
        super.init()

        popover.behavior = .applicationDefined
        popover.animates = true
        popover.delegate = self
        let hostingController = NSHostingController(
            rootView: MenuBarPopoverView(
                appModel: appModel,
                monitorStore: monitorStore,
                updateStore: updateStore,
                antigravityUpdateStore: antigravityUpdateStore,
                geminiUpdateStore: geminiUpdateStore,
                powerAssertionService: powerAssertionService,
                onOpenMainWindow: onOpenMainWindow,
                onOpenUpdatePopover: onOpenUpdatePopover,
                onClosePopover: { [weak self] in self?.closePopover() },
                onQuit: onQuit
            )
        )
        hostingController.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hostingController
    }

    func updateVisibilityAndTitle() {
        if !appModel.config.enableMenuBarMonitor {
            stopSpinnerTimer()
            isShowingSpinner = false
            activeSpinnerCount = 0
            activeSpinnerMode = .none
            lastAttributedTitleKey = nil
            cancelPendingSingleClick()
            closePopover()
            if let item = statusItem {
                NSStatusBar.system.removeStatusItem(item)
                statusItem = nil
            }
            return
        }

        if statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            if let button = item.button {
                button.image = Self.makeStatusBarImage()
                button.imagePosition = .imageLeading
                button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
                button.target = self
                button.action = #selector(handleStatusButtonClick(_:))
                button.sendAction(on: [.leftMouseDown, .rightMouseUp])
            }
            statusItem = item
            lastAttributedTitleKey = nil
        }

        guard let button = statusItem?.button else { return }
        let config = appModel.config
        let isLive = monitorStore.liveHub != nil
        let runningCount = (isLive && config.showMenuBarRunningStatus) ? monitorStore.activeRunningSessionCount : 0
        let contextTokens = (isLive && config.showMenuBarContextUsage) ? monitorStore.activeContext?.activeContextTokens : nil
        let resolvedQuota = (isLive && config.showMenuBarQuotaPercent) ? monitorStore.resolvedMenuBarQuota(config: config) : nil
        let quotaPercent = resolvedQuota?.remainingPercent
        let quotaWindowKind = resolvedQuota?.windowKind ?? .unknown
        let order = MenuBarDisplayItem.normalizeOrder(config.menuBarDisplayOrder)
        let iconPosition = config.menuBarIconPosition

        let visibleItems: [MenuBarDisplayItem] = order.filter { item in
            switch item {
            case .running:
                return isLive && config.showMenuBarRunningStatus && runningCount > 0
            case .context:
                return isLive && config.showMenuBarContextUsage && contextTokens != nil
            case .quota:
                return isLive && config.showMenuBarQuotaPercent && quotaPercent != nil
            }
        }

        let targetTooltip = monitorStore.menuBarTooltip(lang: config.appLanguage, config: config)
        if button.toolTip != targetTooltip {
            button.toolTip = targetTooltip
        }

        let orderSignature = order.map(\.rawValue).joined(separator: ",")
        let quotaPoolKey = resolvedQuota?.poolKey ?? ""

        if visibleItems.contains(.running) {
            let badgeKey = Self.normalizedSpinnerBadgeKey(for: runningCount)
            if iconPosition == .leading && visibleItems.first == .running {
                let targetAttributedTitle = Self.makeMenuBarAttributedTitle(
                    contextTokens: contextTokens,
                    quotaRemainingPercent: quotaPercent,
                    quotaWindowKind: quotaWindowKind,
                    includeContext: config.showMenuBarContextUsage,
                    includeQuota: config.showMenuBarQuotaPercent,
                    order: order,
                    iconPosition: .leading
                )
                let targetImagePosition: NSControl.ImagePosition = targetAttributedTitle.length == 0 ? .imageOnly : .imageLeading
                if button.imagePosition != targetImagePosition {
                    button.imagePosition = targetImagePosition
                }
                let titleKey = "std|\(isLive)|\(iconPosition.rawValue)|\(orderSignature)|\(targetAttributedTitle.string)|\(quotaWindowKind.rawValue)|\(quotaPoolKey)"
                if lastAttributedTitleKey != titleKey {
                    button.attributedTitle = targetAttributedTitle
                    lastAttributedTitleKey = titleKey
                }
                let targetMode = SpinnerRenderMode.leadingStandard(badgeKey: badgeKey)
                if !isShowingSpinner || activeSpinnerMode != targetMode {
                    if !isShowingSpinner {
                        spinnerFrameIndex = 0
                    }
                    isShowingSpinner = true
                    activeSpinnerCount = badgeKey
                    activeSpinnerMode = targetMode
                    button.image = Self.spinnerStatusBarImage(frameIndex: spinnerFrameIndex, runningCount: badgeKey)
                }
                startSpinnerTimerIfNeeded()
            } else {
                if button.imagePosition != .imageOnly {
                    button.imagePosition = .imageOnly
                }
                let layout = OrderedStatusBarLayout(
                    items: visibleItems,
                    badgeKey: badgeKey,
                    contextText: contextTokens.map { TokenFormatting.compactTokensShort($0) },
                    quotaRemainingPercent: quotaPercent,
                    quotaWindowKind: quotaWindowKind,
                    iconPosition: iconPosition
                )
                let titleKey = "comp|\(layout.cacheKey)|\(quotaPoolKey)"
                if lastAttributedTitleKey != titleKey {
                    button.attributedTitle = NSAttributedString(string: "")
                    lastAttributedTitleKey = titleKey
                }
                let targetMode = SpinnerRenderMode.orderedComposite(layout)
                if !isShowingSpinner || activeSpinnerMode != targetMode {
                    if !isShowingSpinner {
                        spinnerFrameIndex = 0
                    }
                    isShowingSpinner = true
                    activeSpinnerCount = badgeKey
                    activeSpinnerMode = targetMode
                    button.image = Self.orderedSpinnerStatusBarImage(frameIndex: spinnerFrameIndex, layout: layout)
                }
                startSpinnerTimerIfNeeded()
            }
        } else {
            let targetAttributedTitle = isLive
                ? Self.makeMenuBarAttributedTitle(
                    contextTokens: contextTokens,
                    quotaRemainingPercent: quotaPercent,
                    quotaWindowKind: quotaWindowKind,
                    includeContext: config.showMenuBarContextUsage,
                    includeQuota: config.showMenuBarQuotaPercent,
                    order: order,
                    iconPosition: iconPosition
                )
                : NSAttributedString(string: "")
            let targetImagePosition: NSControl.ImagePosition = targetAttributedTitle.length == 0
                ? .imageOnly
                : (iconPosition == .leading ? .imageLeading : .imageTrailing)
            if button.imagePosition != targetImagePosition {
                button.imagePosition = targetImagePosition
            }
            let titleKey = "idle|\(isLive)|\(iconPosition.rawValue)|\(orderSignature)|\(targetAttributedTitle.string)|\(quotaWindowKind.rawValue)|\(quotaPoolKey)"
            if lastAttributedTitleKey != titleKey {
                button.attributedTitle = targetAttributedTitle
                lastAttributedTitleKey = titleKey
            }
            stopSpinnerTimer()
            if isShowingSpinner || activeSpinnerMode != .none || button.image == nil {
                isShowingSpinner = false
                activeSpinnerCount = 0
                activeSpinnerMode = .none
                button.image = Self.makeStatusBarImage()
            }
        }
    }

    nonisolated static func makeMenuBarAttributedTitle(
        contextTokens: Int?,
        quotaRemainingPercent: Int?,
        quotaWindowKind: QuotaWindowKind,
        includeContext: Bool,
        includeQuota: Bool,
        order: [MenuBarDisplayItem] = MenuBarDisplayItem.defaultOrder,
        iconPosition: MenuBarIconPosition = .leading
    ) -> NSAttributedString {
        let contextText = (includeContext ? contextTokens : nil).map { TokenFormatting.compactTokensShort($0) }
        let quotaPct = includeQuota ? quotaRemainingPercent : nil
        let mainFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        let prefixFont = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .medium)

        let orderedChunks: [NSAttributedString] = MenuBarDisplayItem.normalizeOrder(order).compactMap { item in
            switch item {
            case .running:
                return nil
            case .context:
                guard let contextText else { return nil }
                return NSAttributedString(string: contextText, attributes: [.font: mainFont])
            case .quota:
                guard let pct = quotaPct else { return nil }
                let chunk = NSMutableAttributedString()
                switch quotaWindowKind {
                case .fiveHour:
                    chunk.append(NSAttributedString(
                        string: "5h ",
                        attributes: [.font: prefixFont, .foregroundColor: NSColor.secondaryLabelColor]
                    ))
                case .weekly:
                    chunk.append(NSAttributedString(
                        string: "7d ",
                        attributes: [.font: prefixFont, .foregroundColor: NSColor.secondaryLabelColor]
                    ))
                case .unknown:
                    break
                }
                chunk.append(NSAttributedString(string: "\(pct)%", attributes: [.font: mainFont]))
                return chunk
            }
        }

        guard !orderedChunks.isEmpty else {
            return NSAttributedString(string: "")
        }

        let result = NSMutableAttributedString()
        if iconPosition == .leading {
            result.append(NSAttributedString(string: " ", attributes: [.font: mainFont]))
        }
        for (idx, chunk) in orderedChunks.enumerated() {
            if idx > 0 {
                result.append(NSAttributedString(string: "  ", attributes: [.font: mainFont]))
            }
            result.append(chunk)
        }
        if iconPosition == .trailing {
            result.append(NSAttributedString(string: " ", attributes: [.font: mainFont]))
        }
        return result
    }

    nonisolated private static func normalizedSpinnerBadgeKey(for runningCount: Int) -> Int {
        if runningCount <= 1 { return 0 }
        if runningCount >= 10 { return 10 }
        return runningCount
    }

    private static func makeStatusBarImage() -> NSImage? {
        if let cached = cachedBaseIcon {
            return cached
        }
        let image: NSImage?
        if let bundleImage = Bundle.main.image(forResource: NSImage.Name("menubar-icon")) {
            bundleImage.size = NSSize(width: 18, height: 18)
            bundleImage.isTemplate = true
            bundleImage.accessibilityDescription = "Antigravity Pilot"
            image = bundleImage
        } else {
            image = NSImage(systemSymbolName: "network.badge.shield.half.filled", accessibilityDescription: "Antigravity Pilot")
        }
        cachedBaseIcon = image
        return image
    }

    private static func spinnerStatusBarImage(frameIndex: Int, runningCount: Int = 1) -> NSImage {
        let badgeKey = normalizedSpinnerBadgeKey(for: runningCount)
        if let frames = cachedSpinnerFrames[badgeKey], !frames.isEmpty {
            let normalized = ((frameIndex % frames.count) + frames.count) % frames.count
            return frames[normalized]
        }
        let base = makeStatusBarImage()
        let frames = (0..<spinnerFrameCount).map { idx in
            renderSpinnerStatusBarImage(baseImage: base, frameIndex: idx, runningCount: runningCount)
        }
        cachedSpinnerFrames[badgeKey] = frames
        let normalized = ((frameIndex % frames.count) + frames.count) % frames.count
        return frames[normalized]
    }

    nonisolated static func renderSpinnerStatusBarImage(baseImage: NSImage?, frameIndex: Int, runningCount: Int = 1) -> NSImage {
        let showBadge = runningCount >= 2
        let size = showBadge ? badgedSpinnerImageSize : singleSpinnerImageSize
        let out = NSImage(size: size)
        let normalized = ((frameIndex % spinnerFrameCount) + spinnerFrameCount) % spinnerFrameCount
        let startAngle = CGFloat.pi / 2 - CGFloat(normalized) * (2 * CGFloat.pi / CGFloat(spinnerFrameCount))
        let sweep = CGFloat(240.0 * .pi / 180.0)
        let center = showBadge ? CGPoint(x: 28.0, y: 9.0) : CGPoint(x: 26.5, y: 9.0)
        let radius: CGFloat = showBadge ? 6.0 : 4.0

        for scale in [2, 3] {
            let pxW = Int(size.width) * scale
            let pxH = Int(size.height) * scale
            guard let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: pxW,
                pixelsHigh: pxH,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            ), let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
                continue
            }
            rep.size = size

            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = ctx
            let cg = ctx.cgContext
            cg.scaleBy(x: CGFloat(scale), y: CGFloat(scale))

            if let baseImage {
                baseImage.draw(
                    in: NSRect(x: 0, y: 0, width: 18, height: 18),
                    from: .zero,
                    operation: .sourceOver,
                    fraction: 1.0
                )
            }

            cg.setLineWidth(showBadge ? 1.1 : 1.15)
            cg.setStrokeColor(NSColor.black.withAlphaComponent(0.22).cgColor)
            cg.addArc(center: center, radius: radius, startAngle: 0, endAngle: 2 * CGFloat.pi, clockwise: false)
            cg.strokePath()

            cg.setLineWidth(showBadge ? 1.25 : 1.3)
            cg.setLineCap(.round)
            cg.setStrokeColor(NSColor.black.cgColor)
            cg.addArc(
                center: center,
                radius: radius,
                startAngle: startAngle,
                endAngle: startAngle - sweep,
                clockwise: true
            )
            cg.strokePath()

            if showBadge {
                let badgeText = runningCount >= 10 ? "9+" : "\(runningCount)"
                let fontSize: CGFloat = runningCount >= 10 ? 7.0 : 8.5
                let font = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .bold)
                let attr = NSAttributedString(
                    string: badgeText,
                    attributes: [.font: font, .foregroundColor: NSColor.black]
                )
                let line = CTLineCreateWithAttributedString(attr)
                let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
                cg.textMatrix = .identity
                cg.textPosition = CGPoint(x: center.x - bounds.midX, y: center.y - bounds.midY)
                CTLineDraw(line, cg)
            }

            NSGraphicsContext.restoreGraphicsState()
            out.addRepresentation(rep)
        }

        out.isTemplate = true
        out.accessibilityDescription = "Antigravity Pilot"
        return out
    }

    private static func orderedSpinnerStatusBarImage(frameIndex: Int, layout: OrderedStatusBarLayout) -> NSImage {
        let key = layout.cacheKey
        if cachedOrderedCompositeKey == key, !cachedOrderedCompositeFrames.isEmpty {
            let normalized = ((frameIndex % cachedOrderedCompositeFrames.count) + cachedOrderedCompositeFrames.count) % cachedOrderedCompositeFrames.count
            return cachedOrderedCompositeFrames[normalized]
        }
        let base = makeStatusBarImage()
        let frames = (0..<spinnerFrameCount).map { idx in
            renderOrderedStatusBarImage(
                baseImage: base,
                frameIndex: idx,
                items: layout.items,
                runningCount: layout.badgeKey,
                contextText: layout.contextText,
                quotaRemainingPercent: layout.quotaRemainingPercent,
                quotaWindowKind: layout.quotaWindowKind,
                iconPosition: layout.iconPosition
            )
        }
        cachedOrderedCompositeKey = key
        cachedOrderedCompositeFrames = frames
        let normalized = ((frameIndex % frames.count) + frames.count) % frames.count
        return frames[normalized]
    }

    nonisolated static func renderOrderedStatusBarImage(
        baseImage: NSImage?,
        frameIndex: Int,
        items: [MenuBarDisplayItem],
        runningCount: Int = 1,
        contextText: String?,
        quotaRemainingPercent: Int?,
        quotaWindowKind: QuotaWindowKind,
        iconPosition: MenuBarIconPosition
    ) -> NSImage {
        enum Segment {
            case baseIcon
            case spinner
            case textLine(CTLine, width: CGFloat)

            var isBaseIcon: Bool {
                if case .baseIcon = self { return true }
                return false
            }
            var isSpinner: Bool {
                if case .spinner = self { return true }
                return false
            }
        }

        let mainFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        let prefixFont = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .medium)
        let showBadge = runningCount >= 2
        let spinnerWidth: CGFloat = showBadge ? 14.0 : 10.0

        var itemSegments: [Segment] = []
        for item in items {
            switch item {
            case .running:
                itemSegments.append(.spinner)
            case .context:
                guard let contextText, !contextText.isEmpty else { continue }
                let attr = NSAttributedString(
                    string: contextText,
                    attributes: [.font: mainFont, .foregroundColor: NSColor.black]
                )
                let line = CTLineCreateWithAttributedString(attr)
                let width = ceil(CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
                itemSegments.append(.textLine(line, width: width))
            case .quota:
                guard let pct = quotaRemainingPercent else { continue }
                let attr = NSMutableAttributedString()
                switch quotaWindowKind {
                case .fiveHour:
                    attr.append(NSAttributedString(
                        string: "5h ",
                        attributes: [.font: prefixFont, .foregroundColor: NSColor.black.withAlphaComponent(0.58)]
                    ))
                case .weekly:
                    attr.append(NSAttributedString(
                        string: "7d ",
                        attributes: [.font: prefixFont, .foregroundColor: NSColor.black.withAlphaComponent(0.58)]
                    ))
                case .unknown:
                    break
                }
                attr.append(NSAttributedString(
                    string: "\(pct)%",
                    attributes: [.font: mainFont, .foregroundColor: NSColor.black]
                ))
                let line = CTLineCreateWithAttributedString(attr)
                let width = ceil(CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
                itemSegments.append(.textLine(line, width: width))
            }
        }

        let allSegments: [Segment] = iconPosition == .leading
            ? [.baseIcon] + itemSegments
            : itemSegments + [.baseIcon]

        func gapBetween(_ lhs: Segment, _ rhs: Segment) -> CGFloat {
            if (lhs.isBaseIcon && rhs.isSpinner) || (lhs.isSpinner && rhs.isBaseIcon) {
                return 4.5
            }
            if lhs.isBaseIcon || rhs.isBaseIcon {
                return 5.0
            }
            return 6.5
        }

        func segmentWidth(_ seg: Segment) -> CGFloat {
            switch seg {
            case .baseIcon:
                return 18.0
            case .spinner:
                return spinnerWidth
            case .textLine(_, let w):
                return w
            }
        }

        var xPositions: [CGFloat] = []
        var cursorX: CGFloat = 0
        for (idx, seg) in allSegments.enumerated() {
            if idx > 0 {
                cursorX += gapBetween(allSegments[idx - 1], seg)
            }
            xPositions.append(cursorX)
            cursorX += segmentWidth(seg)
        }

        let canvasWidth = max(18, Int(ceil(cursorX)))
        let size = NSSize(width: canvasWidth, height: 18)
        let out = NSImage(size: size)
        let normalized = ((frameIndex % spinnerFrameCount) + spinnerFrameCount) % spinnerFrameCount
        let startAngle = CGFloat.pi / 2 - CGFloat(normalized) * (2 * CGFloat.pi / CGFloat(spinnerFrameCount))
        let sweep = CGFloat(240.0 * .pi / 180.0)
        let spinnerRadius: CGFloat = showBadge ? 6.0 : 4.0
        let baselineY = floor(((18.0 - mainFont.capHeight) / 2.0) * 2.0) / 2.0

        for scale in [2, 3] {
            let pxW = canvasWidth * scale
            let pxH = 18 * scale
            guard let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: pxW,
                pixelsHigh: pxH,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            ), let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
                continue
            }
            rep.size = size

            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = ctx
            let cg = ctx.cgContext
            cg.scaleBy(x: CGFloat(scale), y: CGFloat(scale))

            for (idx, seg) in allSegments.enumerated() {
                let x = xPositions[idx]
                switch seg {
                case .baseIcon:
                    if let baseImage {
                        baseImage.draw(
                            in: NSRect(x: x, y: 0, width: 18, height: 18),
                            from: .zero,
                            operation: .sourceOver,
                            fraction: 1.0
                        )
                    }
                case .spinner:
                    let center = CGPoint(x: x + spinnerWidth / 2.0, y: 9.0)
                    cg.setLineWidth(showBadge ? 1.1 : 1.15)
                    cg.setStrokeColor(NSColor.black.withAlphaComponent(0.22).cgColor)
                    cg.addArc(center: center, radius: spinnerRadius, startAngle: 0, endAngle: 2 * CGFloat.pi, clockwise: false)
                    cg.strokePath()

                    cg.setLineWidth(showBadge ? 1.25 : 1.3)
                    cg.setLineCap(.round)
                    cg.setStrokeColor(NSColor.black.cgColor)
                    cg.addArc(
                        center: center,
                        radius: spinnerRadius,
                        startAngle: startAngle,
                        endAngle: startAngle - sweep,
                        clockwise: true
                    )
                    cg.strokePath()

                    if showBadge {
                        let badgeText = runningCount >= 10 ? "9+" : "\(runningCount)"
                        let fontSize: CGFloat = runningCount >= 10 ? 7.0 : 8.5
                        let badgeFont = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .bold)
                        let badgeAttr = NSAttributedString(
                            string: badgeText,
                            attributes: [.font: badgeFont, .foregroundColor: NSColor.black]
                        )
                        let badgeLine = CTLineCreateWithAttributedString(badgeAttr)
                        let badgeBounds = CTLineGetBoundsWithOptions(badgeLine, .useGlyphPathBounds)
                        cg.textMatrix = .identity
                        cg.textPosition = CGPoint(x: center.x - badgeBounds.midX, y: center.y - badgeBounds.midY)
                        CTLineDraw(badgeLine, cg)
                    }
                case .textLine(let line, _):
                    cg.textMatrix = .identity
                    cg.textPosition = CGPoint(x: x, y: baselineY)
                    CTLineDraw(line, cg)
                }
            }

            NSGraphicsContext.restoreGraphicsState()
            out.addRepresentation(rep)
        }

        out.isTemplate = true
        out.accessibilityDescription = "Antigravity Pilot"
        return out
    }

    private func startSpinnerTimerIfNeeded() {
        guard spinnerTimer == nil else { return }
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let timer = Timer(timeInterval: Self.spinnerFrameInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isShowingSpinner, let button = self.statusItem?.button else { return }
                self.spinnerFrameIndex = (self.spinnerFrameIndex + 1) % Self.spinnerFrameCount
                switch self.activeSpinnerMode {
                case .leadingStandard(let badgeKey):
                    button.image = Self.spinnerStatusBarImage(
                        frameIndex: self.spinnerFrameIndex,
                        runningCount: badgeKey
                    )
                case .orderedComposite(let layout):
                    button.image = Self.orderedSpinnerStatusBarImage(
                        frameIndex: self.spinnerFrameIndex,
                        layout: layout
                    )
                case .none:
                    break
                }
            }
        }
        timer.tolerance = 0.02
        RunLoop.main.add(timer, forMode: .common)
        spinnerTimer = timer
    }

    private func stopSpinnerTimer() {
        spinnerTimer?.invalidate()
        spinnerTimer = nil
    }

    private func cancelPendingSingleClick() {
        pendingSingleClickWorkItem?.cancel()
        pendingSingleClickWorkItem = nil
    }

    private func installPopoverDismissMonitors() {
        removePopoverDismissMonitors()

        globalPopoverMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.closePopover()
            }
        }

        localPopoverMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
            guard let self, self.popover.isShown else { return event }

            if event.type == .keyDown {
                if event.keyCode == 53 {
                    self.closePopover()
                    return nil
                }
                return event
            }

            if let popWin = self.popover.contentViewController?.view.window, event.window === popWin {
                return event
            }
            if let btnWin = self.statusItem?.button?.window, event.window === btnWin {
                return event
            }

            self.closePopover()
            return event
        }
    }

    private func removePopoverDismissMonitors() {
        if let global = globalPopoverMonitor {
            NSEvent.removeMonitor(global)
            globalPopoverMonitor = nil
        }
        if let local = localPopoverMonitor {
            NSEvent.removeMonitor(local)
            localPopoverMonitor = nil
        }
    }

    func closePopover() {
        cancelPendingSingleClick()
        removePopoverDismissMonitors()
        if popover.isShown {
            popover.performClose(nil)
        }
    }

    @objc private func handleStatusButtonClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover(sender)
            return
        }

        if event.type == .rightMouseUp
            || event.type == .rightMouseDown
            || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)) {
            cancelPendingSingleClick()
            closePopover()
            showContextMenu(from: sender)
            return
        }

        if event.clickCount >= 2 {
            cancelPendingSingleClick()
            closePopover()
            onOpenMainWindow()
            return
        }

        cancelPendingSingleClick()
        let delay = min(NSEvent.doubleClickInterval, 0.25)
        let workItem = DispatchWorkItem { [weak self, weak sender] in
            guard let self, let sender else { return }
            self.pendingSingleClickWorkItem = nil
            self.togglePopover(sender)
        }
        pendingSingleClickWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    private func togglePopover(_ sender: NSStatusBarButton) {
        if popover.isShown {
            closePopover()
        } else {
            appModel.refreshRuntimeStatus()
            appModel.refreshRunningInstances()
            monitorStore.setInteractiveVisible(true)
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            popover.contentViewController?.view.window?.orderFrontRegardless()
            if !hasVisibleMainWindow {
                NSApp.activate(ignoringOtherApps: true)
            }
            installPopoverDismissMonitors()
        }
    }

    private func showContextMenu(from button: NSStatusBarButton) {
        let lang = appModel.config.appLanguage
        let menu = NSMenu()
        let openItem = NSMenuItem(
            title: L10n.t("打开主窗口...", "Open Main Window...", lang),
            action: #selector(menuOpenMainWindow),
            keyEquivalent: ""
        )
        openItem.target = self
        menu.addItem(openItem)

        let launchItem = NSMenuItem(
            title: L10n.t("启动 Antigravity Pilot", "Launch Antigravity Pilot", lang),
            action: #selector(menuLaunchRuntime),
            keyEquivalent: ""
        )
        launchItem.target = self
        launchItem.isEnabled = !appModel.isAnyOperationBusy
        menu.addItem(launchItem)

        let refreshItem = NSMenuItem(
            title: L10n.t("立即刷新监控与代理状态", "Refresh Monitor & Proxy Now", lang),
            action: #selector(menuRefreshAll),
            keyEquivalent: ""
        )
        refreshItem.target = self
        menu.addItem(refreshItem)

        let updateTitle: String = {
            if let ver = updateStore.availableVersionBadgeText(skippedVersion: appModel.config.skippedUpdateVersion) {
                return L10n.t(
                    zhHans: "发现新版本 v\(ver)...",
                    zhHant: "發現新版本 v\(ver)...",
                    en: "Update Available: v\(ver)...",
                    ru: "Доступно обновление v\(ver)...",
                    lang
                )
            }
            return L10n.t("检查更新...", "Check for Updates...", lang)
        }()
        let updateItem = NSMenuItem(
            title: updateTitle,
            action: #selector(menuCheckForUpdates),
            keyEquivalent: ""
        )
        updateItem.target = self
        menu.addItem(updateItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: L10n.t("退出 Antigravity Pilot", "Quit Antigravity Pilot", lang),
            action: #selector(menuQuit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        self.contextMenu = menu
        menu.delegate = self
        statusItem?.menu = menu
        button.performClick(nil)
    }

    func menuDidClose(_ menu: NSMenu) {
        if statusItem?.menu === menu {
            statusItem?.menu = nil
        }
    }

    @objc private func menuOpenMainWindow() {
        onOpenMainWindow()
    }

    @objc private func menuLaunchRuntime() {
        appModel.launchExistingRuntimeOnly()
    }

    @objc private func menuRefreshAll() {
        appModel.checkProxyHealth()
        monitorStore.refreshAll(forceHistory: true, forceLive: true)
    }

    @objc private func menuCheckForUpdates() {
        onOpenUpdatePopover()
    }

    @objc private func menuQuit() {
        onQuit()
    }

    func popoverDidClose(_ notification: Notification) {
        removePopoverDismissMonitors()
        if !hasVisibleMainWindow {
            monitorStore.setInteractiveVisible(false)
        }
    }
}

enum SmokeTestRunner {
    private final class FailureFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var failed = false

        func record(_ cond: Bool, _ msg: String) {
            if !cond {
                fputs("[FAIL] \(msg)\n", stderr)
                lock.lock()
                failed = true
                lock.unlock()
            } else {
                print("[PASS] \(msg)")
            }
        }

        var hasFailed: Bool {
            lock.lock()
            defer { lock.unlock() }
            return failed
        }
    }

    static func runAndExit() -> Never {
        let tracker = FailureFlag()
        let check: @Sendable (Bool, String) -> Void = { cond, msg in
            tracker.record(cond, msg)
        }

        // 1. Entitlements extraction & merge
        let sourceApp = URL(fileURLWithPath: "/Applications/Antigravity.app")
        if FileManager.default.fileExists(atPath: sourceApp.path) {
            let entData = RuntimeBuilder.buildMergedEntitlementsData(fromSourceApp: sourceApp)
            let xml = String(data: entData, encoding: .utf8) ?? ""
            check(xml.contains("com.apple.security.cs.allow-dyld-environment-variables"), "Dynamic entitlements contain allow-dyld-environment-variables")
            check(xml.contains("com.apple.security.cs.disable-library-validation"), "Dynamic entitlements contain disable-library-validation")
        } else {
            print("[SKIP] /Applications/Antigravity.app not present for entitlements check")
        }

        // 2. ProxyHealthService 3-stage test (unreachable + HTTP mock + SOCKS5 mock)
        let unreachableReport = ProxyHealthService.probeSync(host: "127.0.0.1", hookPort: 59997, envPort: 59997, includeInternetCheck: false)
        check(!unreachableReport.tcpReachable && unreachableReport.level == .failed, "ProxyHealthService detects unreachable port")

        if let httpPort = spawnMockListener(response: Array("HTTP/1.1 400 Bad Request\r\n\r\n".utf8)) {
            let httpReport = ProxyHealthService.probeSync(host: "127.0.0.1", hookPort: Int(httpPort), envPort: Int(httpPort), includeInternetCheck: false)
            check(httpReport.tcpReachable && !httpReport.socks5HandshakeOK && httpReport.level == .degraded, "ProxyHealthService rejects non-SOCKS5 HTTP port")
        }

        if let socksPort = spawnMockListener(response: [0x05, 0x00]) {
            let socksReport = ProxyHealthService.probeSync(host: "127.0.0.1", hookPort: Int(socksPort), envPort: Int(socksPort), includeInternetCheck: false)
            check(socksReport.tcpReachable && socksReport.socks5HandshakeOK && socksReport.level == .healthy, "ProxyHealthService accepts valid SOCKS5 greeting")
        }

        // 3. TranscriptScanner incremental scan into temp cache
        let tempCache = FileManager.default.temporaryDirectory
            .appendingPathComponent("ag-proxy-smoke-cache-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempCache) }

        let t0 = DispatchTime.now().uptimeNanoseconds
        let hist1 = TranscriptScanner.scan(cacheURL: tempCache)
        let coldMs = Int((DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000)

        let t1 = DispatchTime.now().uptimeNanoseconds
        let hist2 = TranscriptScanner.scan(cacheURL: tempCache)
        let warmMs = Int((DispatchTime.now().uptimeNanoseconds - t1) / 1_000_000)

        check(hist1.scannedFilesCount == hist2.scannedFilesCount, "TranscriptScanner cold/warm file count consistent (\(hist1.scannedFilesCount) files, cold=\(coldMs)ms, warm=\(warmMs)ms)")
        check((hist1.totalsByPeriod[.all]?.requestCount ?? 0) == (hist2.totalsByPeriod[.all]?.requestCount ?? 0), "TranscriptScanner cache preserves totals")

        // 4. Live LanguageServerClient RPC check (non-fatal if Antigravity isn't running)
        let sem = DispatchSemaphore(value: 0)
        Task {
            if let hub = LanguageServerClient.discoverLiveHub() {
                let client = LanguageServerClient()
                do {
                    let (profile, pools, labels, catalog) = try await client.fetchUserStatus(hub: hub)
                    let sessions = try await client.fetchSessions(hub: hub)
                    check(!pools.isEmpty, "LanguageServerClient decoded \(pools.count) quota pools (tier=\(profile?.tierName ?? "?"))")
                    if let first = sessions.first {
                        let ctx = try await client.fetchSessionContext(hub: hub, session: first, modelLabels: labels, modelCatalog: catalog)
                        check(ctx != nil, "LanguageServerClient decoded active context (\(ctx?.activeContextTokens ?? 0) tokens, model=\(ctx?.modelDisplayName ?? "?"))")
                    }
                } catch {
                    check(false, "LanguageServerClient RPC failed: \(error.localizedDescription)")
                }
            } else {
                print("[SKIP] No live daemon/hub_*.json found")
            }
            sem.signal()
        }
        sem.wait()

        // 5. McpPluginInstaller isolated temp-dir install -> current -> uninstall check
        let tempPluginsRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("ag-pilot-plugins-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempPluginsRoot) }
        let tempSupport = AppSupport(pluginsRoot: tempPluginsRoot)
        let installer = McpPluginInstaller(support: tempSupport)
        if case .unavailable = installer.status(bundledVersion: "0.1.0") {
            print("[SKIP] Bundled MCP assets not present in current executable context")
        } else {
            do {
                check(installer.status(bundledVersion: "0.1.0") == .notInstalled, "McpPluginInstaller initial status is notInstalled")
                try installer.installOrUpdate(appVersion: "0.1.0")
                check(installer.status(bundledVersion: "0.1.0") == .installedCurrent(version: "0.1.0"), "McpPluginInstaller status becomes installedCurrent after install")
                let mcpConfigURL = tempSupport.mcpPluginDirectory.appendingPathComponent("mcp_config.json")
                let mcpConfigText = (try? String(contentsOf: mcpConfigURL, encoding: .utf8)) ?? ""
                check(!mcpConfigText.contains("${PLUGIN_ROOT}"), "mcp_config.json has no unexpanded PLUGIN_ROOT placeholder")
                if let mcpData = mcpConfigText.data(using: .utf8),
                   let mcpObj = try? JSONSerialization.jsonObject(with: mcpData) as? [String: Any],
                   let servers = mcpObj["mcpServers"] as? [String: Any],
                   let pilot = servers["pilot"] as? [String: Any],
                   let cmd = pilot["command"] as? String {
                    check(FileManager.default.isExecutableFile(atPath: cmd), "mcp_config.json command points to an executable file")
                    let args = (pilot["args"] as? [String]) ?? []
                    check(args.contains("--version") && args.contains("0.1.0"), "mcp_config.json passes --version 0.1.0")
                } else {
                    check(false, "mcp_config.json schema valid with mcpServers.pilot.command")
                }
                let logoURL = tempSupport.mcpPluginDirectory.appendingPathComponent("assets/logo.png")
                try Data("stale-logo".utf8).write(to: logoURL)
                check(
                    installer.status(bundledVersion: "0.1.0") == .updateAvailable(installedVersion: "0.1.0", bundledVersion: "0.1.0"),
                    "McpPluginInstaller detects changed logo.png as updateAvailable"
                )
                try installer.uninstall()
                check(installer.status(bundledVersion: "0.1.0") == .notInstalled, "McpPluginInstaller status returns to notInstalled after uninstall")
            } catch {
                check(false, "McpPluginInstaller smoke check failed: \(error.localizedDescription)")
            }
        }

        // 6. AppLanguage system preference resolution & 4-language lookup
        check(
            AppLanguage.resolveSystemLanguage(preferredLanguages: ["zh-Hans-CN", "en-US"]) == .zhHans,
            "AppLanguage resolves zh-Hans-CN first to zhHans"
        )
        check(
            AppLanguage.resolveSystemLanguage(preferredLanguages: ["zh-Hant-TW"]) == .zhHant,
            "AppLanguage resolves zh-Hant-TW to zhHant"
        )
        check(
            AppLanguage.resolveSystemLanguage(preferredLanguages: ["zh-HK"]) == .zhHant,
            "AppLanguage resolves zh-HK to zhHant"
        )
        check(
            AppLanguage.resolveSystemLanguage(preferredLanguages: ["ru-RU", "en-US"]) == .ru,
            "AppLanguage resolves ru-RU to ru"
        )
        check(
            AppLanguage.resolveSystemLanguage(preferredLanguages: ["uk-UA", "ru-RU"]) == .ru,
            "AppLanguage skips unsupported language and resolves secondary ru-RU"
        )
        check(
            AppLanguage.resolveSystemLanguage(preferredLanguages: ["ja-JP", "zh-Hans-CN", "en-US"]) == .zhHans,
            "AppLanguage skips unsupported language and resolves secondary zh-Hans-CN"
        )
        check(
            AppLanguage.resolveSystemLanguage(preferredLanguages: ["ja-JP", "en-US", "zh-Hans-CN"]) == .en,
            "AppLanguage skips unsupported language and resolves secondary en-US"
        )
        check(
            AppLanguage.resolveSystemLanguage(preferredLanguages: ["ja-JP", "ko-KR", "fr-FR"]) == .en,
            "AppLanguage falls back to English when no supported preferred language matches"
        )
        check(
            AppLanguage.resolveSystemLanguage(preferredLanguages: []) == .en,
            "AppLanguage falls back to English on empty preferredLanguages"
        )
        check(
            L10n.t("代理概览", "Proxy Overview", .zhHant) == "代理概覽"
                && L10n.t("代理概览", "Proxy Overview", .ru) == "Прокси",
            "L10n resolves zh-Hant and ru translations"
        )

        // 7. PilotIconCache must bake the icon at full size (regression: icon was drawn at half size)
        let redIcon = NSImage(size: NSSize(width: 44, height: 44), flipped: false) { rect in
            NSColor.red.setFill()
            rect.fill()
            return true
        }
        let baked = PilotIconCache.baked(
            redIcon,
            key: "smoke-red",
            side: 44,
            cornerRadius: 10,
            shadowBlur: 6,
            shadowYOffset: 2,
            shadowAlpha: 0.14
        )
        if let bakedRep = baked.representations.first as? NSBitmapImageRep {
            func px(_ x: Int, _ y: Int) -> NSColor? {
                bakedRep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB)
            }
            let center = px(60, 60)
            let nearRightEdge = px(95, 60)
            let margin = px(6, 60)
            check(
                bakedRep.pixelsWide == 120
                    && (center?.alphaComponent ?? 0) > 0.95
                    && (center?.redComponent ?? 0) > 0.9
                    && (center?.greenComponent ?? 1) < 0.2,
                "PilotIconCache bakes icon opaque at center"
            )
            check(
                (nearRightEdge?.alphaComponent ?? 0) > 0.95,
                "PilotIconCache bakes icon at full size (not shrunk)"
            )
            check(
                (margin?.alphaComponent ?? 1) < 0.35,
                "PilotIconCache keeps margin area mostly transparent"
            )
        } else {
            check(false, "PilotIconCache returned a bitmap-backed image")
        }

        // 8. PricingCatalog empty custom rules & 200K per-request tiered pricing regression
        let emptyCustomCost = PricingCatalog.estimateCostUSD(
            model: "gemini-3.1-pro",
            inputTokens: 100_000,
            cacheReadTokens: 0,
            outputTokens: 0,
            dateKey: "2026-11-25",
            customRules: ["gemini-3.1-pro": []]
        )
        check(emptyCustomCost > 0, "PricingCatalog handles empty custom rule array without crashing")

        let tieredCost = PricingCatalog.estimateCostUSD(
            model: "gemini-3.1-pro",
            inputTokens: 500_000,
            cacheReadTokens: 0,
            outputTokens: 0,
            dateKey: "2026-11-25",
            promptTokensForTier: 50_000
        )
        check(abs(tieredCost - 1.0) < 0.0001, "PricingCatalog uses per-request tier (10x50K -> <=200K tier = $1.00, got \(tieredCost))")

        // 9. ProxyConfig host normalization & numeric IP validation
        var cfgLocal = ProxyConfig.defaultConfig
        cfgLocal.host = "localhost"
        var cfgV6 = ProxyConfig.defaultConfig
        cfgV6.host = "[::1]"
        check(
            cfgLocal.normalizedHost == "127.0.0.1"
                && cfgV6.normalizedHost == "::1"
                && cfgV6.hookProxyURL == "socks5://[::1]:7890"
                && cfgV6.displayHookHostPort == "[::1]:7890"
                && ProxyConfig.isValidNumericIP(cfgLocal.host)
                && ProxyConfig.isValidNumericIP(cfgV6.host)
                && !ProxyConfig.isValidNumericIP("example.com"),
            "ProxyConfig normalizes localhost/[::1] and rejects non-IP hostnames"
        )

        // 10. Protobuf3 omitted 0.0 quota fraction regression
        let zeroQuotaFrac = LanguageServerClient.effectiveRemainingFraction(
            fraction: nil,
            resetTimeISO: "2026-11-26T00:00:00Z",
            hasQuotaInfo: true
        )
        let missingQuotaFrac = LanguageServerClient.effectiveRemainingFraction(
            fraction: nil,
            resetTimeISO: nil,
            hasQuotaInfo: false
        )
        let zeroPool = LanguageServerClient.groupQuotaPools(
            items: [
                ModelQuotaItem(
                    id: "zero-model|Zero Model",
                    label: "Zero Model",
                    modelId: "zero-model",
                    remainingFraction: zeroQuotaFrac,
                    resetTime: Date().addingTimeInterval(3600),
                    resetTimeISO: "2026-11-26T00:00:00Z",
                    tagTitle: nil
                )
            ],
            lang: .en
        )
        check(
            zeroQuotaFrac == 0.0 && missingQuotaFrac == nil && zeroPool.count == 1 && zeroPool[0].remainingPercent == 0,
            "LanguageServerClient preserves 0% exhausted quota pools when Protobuf3 omits zero remainingFraction"
        )

        // 11. TranscriptScanner invalid UTF-8 byte tolerance regression
        let tempBrain = FileManager.default.temporaryDirectory
            .appendingPathComponent("ag-pilot-brain-\(UUID().uuidString)", isDirectory: true)
        let tempTranscriptCache = FileManager.default.temporaryDirectory
            .appendingPathComponent("ag-pilot-utf8-cache-\(UUID().uuidString).json")
        defer {
            try? FileManager.default.removeItem(at: tempBrain)
            try? FileManager.default.removeItem(at: tempTranscriptCache)
        }
        let sessionLogDir = tempBrain.appendingPathComponent("sess-utf8/.system_generated/logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: sessionLogDir, withIntermediateDirectories: true)
        var transcriptBytes = Data("{\"type\":\"TOOL_OUTPUT\",\"text\":\"".utf8)
        transcriptBytes.append(contentsOf: [0xFF, 0xFE, 0x80])
        transcriptBytes.append(Data("\"}\n".utf8))
        transcriptBytes.append(Data("{\"step_index\":1,\"type\":\"PLANNER_RESPONSE\",\"created_at\":\"2026-11-25T10:00:00Z\",\"model\":\"gemini-4-neon\",\"input_tokens\":1000,\"cache_read_tokens\":2000,\"output_tokens\":500}\n".utf8))
        let transcriptFile = sessionLogDir.appendingPathComponent("transcript.jsonl")
        try? transcriptBytes.write(to: transcriptFile)
        let utf8Hist = TranscriptScanner.scan(brainDir: tempBrain, cacheURL: tempTranscriptCache, customPricingURL: nil)
        let utf8All = utf8Hist.totalsByPeriod[.all]
        check(
            utf8Hist.scannedFilesCount == 1 && utf8All?.requestCount == 1 && utf8All?.totalTokens == 3500,
            "TranscriptScanner tolerates invalid UTF-8 bytes in non-JSON lines without dropping file"
        )

        // 12. PricingCatalog mixed-case custom pricing key regression
        let tempPricingURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ag-pilot-pricing-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempPricingURL) }
        let customPricingJSON = "{\"Gemini-3.1-Pro\":[{\"inputPerMillion\":10.0,\"outputPerMillion\":20.0,\"cacheReadPerMillion\":1.0}]}"
        try? customPricingJSON.data(using: .utf8)?.write(to: tempPricingURL)
        let loadedCustomRules = PricingCatalog.loadCustomRules(from: tempPricingURL)
        let customCost = PricingCatalog.estimateCostUSD(
            model: "gemini-3.1-pro",
            inputTokens: 1_000_000,
            cacheReadTokens: 0,
            outputTokens: 0,
            dateKey: "2026-11-25",
            customRules: loadedCustomRules
        )
        check(abs(customCost - 10.0) < 0.0001, "PricingCatalog matches mixed-case custom_pricing.json keys (got \(customCost))")

        // 13. AppVersion SemVer comparison & macOS compatibility
        check(
            AppVersion("0.1.0")! < AppVersion("0.2.0")!
                && AppVersion("v0.2.0-beta.1")! < AppVersion("0.2.0")!
                && AppVersion("0.2.0-beta.2")! > AppVersion("0.2.0-beta.1")!
                && AppVersion("0.10.0")! > AppVersion("0.2.0")!
                && AppVersion("v0.1.0") == AppVersion("0.1.0")
                && AppVersion.currentOSMeets(minMacOS: "13.0")
                && !AppVersion.currentOSMeets(minMacOS: "99.0"),
            "AppVersion parses, compares SemVer/prerelease, and checks minMacOS"
        )

        // 14. UpdateManifest decoding, 4-language notes & security validation
        let samplePayload = Data("Antigravity-Pilot-DMG-Test-Payload-v0.2.0".utf8)
        let sampleSHA = SHA256.hash(data: samplePayload).map { String(format: "%02x", $0) }.joined()
        let manifestJSON = """
        {
          "version": "0.2.0",
          "tag": "v0.2.0",
          "minMacOS": "13.0",
          "dmg": {
            "fileName": "Antigravity-Pilot-v0.2.0.dmg",
            "url": "https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/releases/download/v0.2.0/Antigravity-Pilot-v0.2.0.dmg",
            "sha256": "\(sampleSHA)",
            "size": \(samplePayload.count)
          },
          "releasePageUrl": "https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/releases/tag/v0.2.0",
          "notes": {
            "zh-Hans": "中文更新日志",
            "en": "English release notes"
          }
        }
        """.data(using: .utf8)!
        if let decodedManifest = try? JSONDecoder().decode(UpdateManifest.self, from: manifestJSON) {
            var httpsValid = false
            do {
                try decodedManifest.validate(allowInsecureHTTP: false)
                httpsValid = true
            } catch {
                httpsValid = false
            }
            let noteFallback = decodedManifest.notes?.text(for: .ru) == "English release notes"
                && decodedManifest.notes?.text(for: .zhHans) == "中文更新日志"
            check(httpsValid && noteFallback, "UpdateManifest validates HTTPS/SHA256 and resolves localized notes fallback")
        } else {
            check(false, "UpdateManifest decodes valid JSON")
        }

        let insecureManifest = UpdateManifest(
            version: "0.2.0",
            tag: "v0.2.0",
            publishedAt: nil,
            minMacOS: "13.0",
            dmg: UpdateManifest.DMGAsset(
                fileName: "test.dmg",
                url: "http://example.com/test.dmg",
                sha256: sampleSHA,
                size: Int64(samplePayload.count)
            ),
            releasePageUrl: nil,
            notes: nil
        )
        var rejectedHTTP = false
        do {
            try insecureManifest.validate(allowInsecureHTTP: false)
        } catch {
            rejectedHTTP = true
        }
        check(rejectedHTTP, "UpdateManifest rejects non-HTTPS URLs in production mode")

        // 15. End-to-end loopback HTTP manifest fetch, streaming DMG download & SHA-256 verification
        let tempUpdatesRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("ag-pilot-updates-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempUpdatesRoot) }

        if let httpServerPort = spawnMockUpdateServer(payload: samplePayload, sha256: sampleSHA) {
            let feedURL = URL(string: "http://127.0.0.1:\(httpServerPort)/latest.json")!
            let updateSem = DispatchSemaphore(value: 0)
            Task {
                do {
                    let (fetchedManifest, route) = try await AppUpdateService.fetchManifest(
                        config: ProxyConfig.defaultConfig,
                        currentVersion: "0.1.0",
                        feedOverride: feedURL,
                        allowInsecureHTTPOverride: true
                    )
                    check(fetchedManifest.version == "0.2.0" && route == .direct, "AppUpdateService fetches and validates manifest from loopback HTTP")

                    let (dmgURL, _) = try await AppUpdateService.downloadAndVerifyDMG(
                        manifest: fetchedManifest,
                        config: ProxyConfig.defaultConfig,
                        updatesDir: tempUpdatesRoot,
                        allowInsecureHTTP: true
                    ) { _, _, _ in }
                    let downloadedData = try Data(contentsOf: dmgURL)
                    check(downloadedData == samplePayload, "AppUpdateService streams DMG and verifies SHA-256")

                    let badManifest = UpdateManifest(
                        version: "0.2.1",
                        tag: "v0.2.1",
                        publishedAt: nil,
                        minMacOS: "13.0",
                        dmg: UpdateManifest.DMGAsset(
                            fileName: "bad.dmg",
                            url: "http://127.0.0.1:\(httpServerPort)/test.dmg",
                            sha256: String(repeating: "0", count: 64),
                            size: Int64(samplePayload.count)
                        ),
                        releasePageUrl: nil,
                        notes: nil
                    )
                    var rejectedBadHash = false
                    do {
                        _ = try await AppUpdateService.downloadAndVerifyDMG(
                            manifest: badManifest,
                            config: ProxyConfig.defaultConfig,
                            updatesDir: tempUpdatesRoot,
                            allowInsecureHTTP: true
                        ) { _, _, _ in }
                    } catch UpdateError.checksumMismatch {
                        rejectedBadHash = true
                    } catch {
                        rejectedBadHash = false
                    }
                    let badPartPath = tempUpdatesRoot.appendingPathComponent("v0.2.1/bad.dmg.part").path
                    check(rejectedBadHash && !FileManager.default.fileExists(atPath: badPartPath), "AppUpdateService rejects tampered SHA-256 and deletes .part file")
                } catch {
                    check(false, "AppUpdateService loopback E2E failed: \(error.localizedDescription)")
                }
                updateSem.signal()
            }
            updateSem.wait()
        } else {
            check(false, "Spawn loopback update HTTP server")
        }

        // 16. InstallEligibility path checks
        let writableApp = tempUpdatesRoot.appendingPathComponent("Antigravity Pilot.app", isDirectory: true)
        try? FileManager.default.createDirectory(at: writableApp, withIntermediateDirectories: true)
        let eligible = AppUpdateService.checkInstallEligibility(bundleURL: writableApp, lang: .en)
        let nonApp = AppUpdateService.checkInstallEligibility(bundleURL: URL(fileURLWithPath: "/tmp/AntigravityProxyBuilder"), lang: .en)
        let translocated = AppUpdateService.checkInstallEligibility(bundleURL: URL(fileURLWithPath: "/private/var/folders/xx/AppTranslocation/ABC/d/Antigravity Pilot.app"), lang: .en)
        var eligibilityOK = false
        if case .inPlaceSupported = eligible,
           case .manualFallbackRequired = nonApp,
           case .manualFallbackRequired = translocated {
            eligibilityOK = true
        }
        check(eligibilityOK, "AppUpdateService.checkInstallEligibility distinguishes writable .app, non-.app, and AppTranslocation")

        // 17. AntigravityUpdateService YAML parser, arch filtering, validation & app-update.yml feed resolution
        let validSHA512 = Data(repeating: 0xAB, count: 64).base64EncodedString()
        let armYAML = """
        version: 2.36.0
        files:
          - url: https://storage.googleapis.com/antigravity-public/antigravity-hub/2.36.0/darwin-arm/Antigravity.zip
            sha512: \(validSHA512)
            size: 216133032
        path: Antigravity.zip
        sha512: \(validSHA512)
        """
        let relYAML = """
        version: '2.36.1'
        files:
          - url: darwin-x64/Antigravity.zip
            sha512: '\(validSHA512)'
            size: 224099686
        """
        let badSHAYAML = """
        version: 2.36.0
        files:
          - url: https://example.com/Antigravity.zip
            sha512: invalid-sha512
        """
        let httpYAML = """
        version: 2.36.0
        files:
          - url: http://example.com/Antigravity.zip
            sha512: \(validSHA512)
        """
        let feedBase = URL(string: "https://example.com/manifest/")!
        let parsedArm = try? AntigravityUpdateService.parseElectronUpdaterYAML(armYAML, baseURL: feedBase, isArm64: true)
        let parsedRel = try? AntigravityUpdateService.parseElectronUpdaterYAML(relYAML, baseURL: feedBase, isArm64: false)
        var rejectedBadSHA = false
        do {
            _ = try AntigravityUpdateService.parseElectronUpdaterYAML(badSHAYAML, baseURL: feedBase, isArm64: true)
        } catch {
            rejectedBadSHA = true
        }
        var rejectedHTTPYAML = false
        do {
            _ = try AntigravityUpdateService.parseElectronUpdaterYAML(httpYAML, baseURL: feedBase, isArm64: true, allowInsecureHTTP: false)
        } catch {
            rejectedHTTPYAML = true
        }
        let tempFeedApp = tempUpdatesRoot.appendingPathComponent("FeedSource.app", isDirectory: true)
        let tempFeedRes = tempFeedApp.appendingPathComponent("Contents/Resources", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempFeedRes, withIntermediateDirectories: true)
        try? "provider: generic\nurl: https://custom.example.com/manifest\n".write(
            to: tempFeedRes.appendingPathComponent("app-update.yml"),
            atomically: true,
            encoding: .utf8
        )
        let resolvedCustomFeed = AntigravityUpdateService.readFeedBaseURL(from: tempFeedApp)
        let fallbackFeed = AntigravityUpdateService.readFeedBaseURL(from: tempUpdatesRoot.appendingPathComponent("Missing.app"))

        let minimalUpToDateYAML = "version: 2.35.2\n"
        let checkUpToDate = try? AntigravityUpdateService.parseFeedCheckYAML(
            minimalUpToDateYAML,
            installedVersion: "2.35.2",
            baseURL: feedBase,
            isArm64: true
        )
        var rejectedMinimalUpgrade = false
        do {
            _ = try AntigravityUpdateService.parseFeedCheckYAML(
                minimalUpToDateYAML,
                installedVersion: "2.35.1",
                baseURL: feedBase,
                isArm64: true
            )
        } catch {
            rejectedMinimalUpgrade = true
        }
        let checkFullUpgrade = try? AntigravityUpdateService.parseFeedCheckYAML(
            armYAML,
            installedVersion: "2.35.2",
            baseURL: feedBase,
            isArm64: true
        )
        var fullUpgradeOK = false
        if case .updateAvailable(let m) = checkFullUpgrade, m.version == "2.36.0" {
            fullUpgradeOK = true
        }

        check(
            parsedArm?.version == "2.36.0"
                && parsedArm?.size == 216133032
                && parsedRel?.downloadURL == "https://example.com/manifest/darwin-x64/Antigravity.zip"
                && rejectedBadSHA
                && rejectedHTTPYAML
                && resolvedCustomFeed.absoluteString == "https://custom.example.com/manifest/"
                && fallbackFeed == AntigravityUpdateService.defaultFeedBaseURL
                && checkUpToDate == .upToDate(remoteVersion: "2.35.2")
                && rejectedMinimalUpgrade
                && fullUpgradeOK,
            "AntigravityUpdateService parses YAML, handles minimal up-to-date feed, validates SHA-512/HTTPS, and resolves app-update.yml"
        )

        // 18. AntigravityUpdateService loopback E2E manifest fetch, streaming SHA-512 zip download, cache hit & tamper rejection
        let agZipPayload = Data("Mock-Antigravity-Archive-Payload-2.36.0".utf8)
        let agSHA512 = Data(SHA512.hash(data: agZipPayload)).base64EncodedString()
        let agUpdatesDir = tempUpdatesRoot.appendingPathComponent("ag-updates", isDirectory: true)
        if let agPort = spawnMockAntigravityServer(payload: agZipPayload, sha512Base64: agSHA512) {
            let agFeedURL = URL(string: "http://127.0.0.1:\(agPort)/latest-arm64-mac.yml")!
            let agSem = DispatchSemaphore(value: 0)
            Task {
                do {
                    let (feedResult, route) = try await AntigravityUpdateService.fetchManifest(
                        sourceApp: tempFeedApp,
                        installedVersion: "2.35.2",
                        config: ProxyConfig.defaultConfig,
                        feedOverride: agFeedURL,
                        allowInsecureHTTPOverride: true,
                        isArm64: true
                    )
                    guard case .updateAvailable(let manifest) = feedResult else {
                        check(false, "AntigravityUpdateService expected updateAvailable over loopback HTTP")
                        agSem.signal()
                        return
                    }
                    check(manifest.version == "2.36.0" && route == .direct, "AntigravityUpdateService fetches & parses YAML over loopback HTTP")

                    let (zip1, _) = try await AntigravityUpdateService.downloadAndVerifyZip(
                        manifest: manifest,
                        config: ProxyConfig.defaultConfig,
                        updatesDir: agUpdatesDir,
                        sharedPendingZipURL: nil,
                        allowInsecureHTTP: true
                    ) { _, _, _ in }
                    let (zip2, _) = try await AntigravityUpdateService.downloadAndVerifyZip(
                        manifest: manifest,
                        config: ProxyConfig.defaultConfig,
                        updatesDir: agUpdatesDir,
                        sharedPendingZipURL: nil,
                        allowInsecureHTTP: true
                    ) { _, _, _ in }
                    let z1Data = try? Data(contentsOf: zip1)
                    check(zip1 == zip2 && z1Data == agZipPayload, "AntigravityUpdateService verifies SHA-512 zip download and reuses verified cache")

                    let badManifest = AntigravityUpdateManifest(
                        version: "2.36.1",
                        downloadURL: "http://127.0.0.1:\(agPort)/Antigravity.zip",
                        fileName: "Antigravity.zip",
                        sha512Base64: Data(repeating: 0x00, count: 64).base64EncodedString(),
                        size: Int64(agZipPayload.count),
                        releaseDate: nil
                    )
                    var rejectedTampered = false
                    do {
                        _ = try await AntigravityUpdateService.downloadAndVerifyZip(
                            manifest: badManifest,
                            config: ProxyConfig.defaultConfig,
                            updatesDir: agUpdatesDir,
                            sharedPendingZipURL: nil,
                            allowInsecureHTTP: true
                        ) { _, _, _ in }
                    } catch AntigravityUpdateError.checksumMismatch {
                        rejectedTampered = true
                    } catch {
                        rejectedTampered = false
                    }
                    let badPart = agUpdatesDir.appendingPathComponent("v2.36.1/Antigravity.zip.part").path
                    check(rejectedTampered && !FileManager.default.fileExists(atPath: badPart), "AntigravityUpdateService rejects tampered SHA-512 and deletes .part file")
                } catch {
                    check(false, "AntigravityUpdateService loopback E2E failed: \(error.localizedDescription)")
                }
                agSem.signal()
            }
            agSem.wait()
        } else {
            check(false, "Spawn loopback Antigravity mock server")
        }

        // 19. AntigravityUpdateService ditto extraction, Info.plist check & atomic replacement
        let mockZipRoot = tempUpdatesRoot.appendingPathComponent("mock-zip-src", isDirectory: true)
        let mockAppBundle = mockZipRoot.appendingPathComponent("Antigravity.app", isDirectory: true)
        let mockAppContents = mockAppBundle.appendingPathComponent("Contents", isDirectory: true)
        try? FileManager.default.createDirectory(at: mockAppContents, withIntermediateDirectories: true)
        let newPlist: [String: Any] = [
            "CFBundleIdentifier": "com.google.antigravity",
            "CFBundleShortVersionString": "2.99.0",
            "CFBundleVersion": "2.99.0"
        ]
        if let newPlistData = try? PropertyListSerialization.data(fromPropertyList: newPlist, format: .xml, options: 0) {
            try? newPlistData.write(to: mockAppContents.appendingPathComponent("Info.plist"))
        }
        let mockArchiveURL = tempUpdatesRoot.appendingPathComponent("Antigravity-mock.zip")
        let dittoProc = Process()
        dittoProc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        dittoProc.arguments = ["-ck", "--keepParent", mockAppBundle.path, mockArchiveURL.path]
        try? dittoProc.run()
        dittoProc.waitUntilExit()

        let mockZipData = (try? Data(contentsOf: mockArchiveURL)) ?? Data()
        let mockManifest = AntigravityUpdateManifest(
            version: "2.99.0",
            downloadURL: "https://example.com/Antigravity.zip",
            fileName: "Antigravity.zip",
            sha512Base64: Data(SHA512.hash(data: mockZipData)).base64EncodedString(),
            size: Int64(mockZipData.count),
            releaseDate: nil
        )
        let extractStaging = tempUpdatesRoot.appendingPathComponent("extract-staging", isDirectory: true)
        let targetAppDir = tempUpdatesRoot.appendingPathComponent("Applications", isDirectory: true)
        let targetMockApp = targetAppDir.appendingPathComponent("Antigravity.app", isDirectory: true)
        let targetMockContents = targetMockApp.appendingPathComponent("Contents", isDirectory: true)
        try? FileManager.default.createDirectory(at: targetMockContents, withIntermediateDirectories: true)
        let oldPlist: [String: Any] = [
            "CFBundleIdentifier": "com.google.antigravity",
            "CFBundleShortVersionString": "2.35.0",
            "CFBundleVersion": "2.35.0"
        ]
        if let oldPlistData = try? PropertyListSerialization.data(fromPropertyList: oldPlist, format: .xml, options: 0) {
            try? oldPlistData.write(to: targetMockContents.appendingPathComponent("Info.plist"))
        }
        do {
            let stagedApp = try AntigravityUpdateService.extractAndVerifyApp(
                zipURL: mockArchiveURL,
                manifest: mockManifest,
                stagingRoot: extractStaging,
                requireOfficialSignature: false,
                lang: .en
            )
            try AntigravityUpdateService.atomicallyReplaceSourceApp(stagedApp: stagedApp, targetApp: targetMockApp, lang: .en)
            let replacedVer = RuntimeBuilder.readBundleShortVersion(at: targetMockApp.appendingPathComponent("Contents/Info.plist"))
            check(replacedVer == "2.99.0", "AntigravityUpdateService extracts zip with ditto and atomically replaces target app")
        } catch {
            check(false, "AntigravityUpdateService extract & atomic replace failed: \(error.localizedDescription)")
        }

        // 20. canFastHotUpdate rejects runtime copy with app-update.yml + real /Applications/Antigravity.app Google signature check
        let isolatedRoot = tempUpdatesRoot.appendingPathComponent("pilot-support", isDirectory: true)
        let isolatedSupport = AppSupport(sourceApp: targetMockApp, rootOverride: isolatedRoot)
        let mockRuntime = isolatedSupport.runtimeApp
        let mockRuntimeMacOS = mockRuntime.appendingPathComponent("Contents/MacOS", isDirectory: true)
        let mockRuntimeRes = mockRuntime.appendingPathComponent("Contents/Resources", isDirectory: true)
        try? FileManager.default.createDirectory(at: mockRuntimeMacOS, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: mockRuntimeRes, withIntermediateDirectories: true)
        if let resPath = Bundle.main.resourcePath {
            let resBase = URL(fileURLWithPath: resPath, isDirectory: true)
            try? FileManager.default.copyItem(
                at: resBase.appendingPathComponent("AntigravityProxyLauncher"),
                to: mockRuntimeMacOS.appendingPathComponent("AntigravityProxyLauncher")
            )
            try? FileManager.default.copyItem(
                at: resBase.appendingPathComponent("libantigravity_proxy.dylib"),
                to: mockRuntimeRes.appendingPathComponent("libantigravity_proxy.dylib")
            )
        }
        try? "AG_SOURCE_VERSION=2.99.0\nAG_SOURCE_BUILD=2.99.0\n".write(
            to: mockRuntimeRes.appendingPathComponent("proxy.env"),
            atomically: true,
            encoding: .utf8
        )
        try? "provider: generic\n".write(
            to: mockRuntimeRes.appendingPathComponent("app-update.yml"),
            atomically: true,
            encoding: .utf8
        )
        let blockedByYML = !RuntimeBuilder.canFastHotUpdate(config: ProxyConfig.defaultConfig, support: isolatedSupport)
        let evalYML = RuntimeBuilder.evaluateHotUpdate(config: ProxyConfig.defaultConfig, support: isolatedSupport)
        let missingEval = RuntimeBuilder.evaluateHotUpdate(
            config: ProxyConfig.defaultConfig,
            support: AppSupport(
                sourceApp: tempUpdatesRoot.appendingPathComponent("MissingSource.app"),
                rootOverride: isolatedRoot
            )
        )
        let unbuiltEval = RuntimeBuilder.evaluateHotUpdate(
            config: ProxyConfig.defaultConfig,
            support: AppSupport(
                sourceApp: targetMockApp,
                rootOverride: tempUpdatesRoot.appendingPathComponent("empty-support", isDirectory: true)
            )
        )
        let allResults: [HotUpdateCheckResult] = [
            .hotUpdateReady, .missingSourceApp, .runtimeNotBuilt, .runtimeIncomplete,
            .proxyBinaryUpdated, .legacyUpdaterPresent, .sourceVersionChanged, .iconStyleChanged, .pilotIconUpdated, .signingIdentityChanged, .signatureInvalid
        ]
        let allStringsValid = allResults.allSatisfy { item in
            AppLanguage.allCases.filter { $0 != .system }.allSatisfy { lang in
                !item.pillTitle(lang).isEmpty && !item.detailReason(lang).isEmpty
            }
        }
        var googleSigOK = true
        if FileManager.default.fileExists(atPath: sourceApp.path) {
            let verifyProc = Process()
            verifyProc.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
            verifyProc.arguments = [
                "--verify",
                "--deep",
                "--strict",
                "-R=\(AntigravityUpdateService.expectedCodeSignRequirement)",
                sourceApp.path
            ]
            verifyProc.standardOutput = FileHandle.nullDevice
            verifyProc.standardError = FileHandle.nullDevice
            try? verifyProc.run()
            verifyProc.waitUntilExit()
            googleSigOK = (verifyProc.terminationStatus == 0)
        }
        check(blockedByYML && evalYML == .legacyUpdaterPresent && googleSigOK, "canFastHotUpdate & evaluateHotUpdate flag app-update.yml & real Antigravity passes Google codesign -R")
        check(
            missingEval == .missingSourceApp && unbuiltEval == .runtimeNotBuilt && allStringsValid,
            "HotUpdateCheckResult distinguishes missingSourceApp/runtimeNotBuilt and provides 4-language descriptions"
        )

        if let resPath = Bundle.main.resourcePath,
           FileManager.default.fileExists(atPath: URL(fileURLWithPath: resPath).appendingPathComponent("antigravity-pilot.icns").path) {
            try? FileManager.default.removeItem(at: mockRuntimeRes.appendingPathComponent("app-update.yml"))
            let mockRuntimePlist: [String: Any] = [
                "CFBundleIdentifier": "com.google.antigravity.pilot.runtime",
                "CFBundleIconFile": "antigravity-pilot.icns"
            ]
            if let plistData = try? PropertyListSerialization.data(fromPropertyList: mockRuntimePlist, format: .xml, options: 0) {
                try? plistData.write(to: mockRuntime.appendingPathComponent("Contents/Info.plist"))
            }
            try? Data("stale-icns-bytes".utf8).write(to: mockRuntimeRes.appendingPathComponent("antigravity-pilot.icns"))
            let legacyDefaultEval = RuntimeBuilder.evaluateHotUpdate(config: ProxyConfig.defaultConfig, support: isolatedSupport)
            check(
                legacyDefaultEval == .pilotIconUpdated,
                "RuntimeBuilder.evaluateHotUpdate flags legacy runtime without AG_ICON_STYLE as pilotIconUpdated"
            )

            try? "AG_SOURCE_VERSION=2.99.0\nAG_SOURCE_BUILD=2.99.0\nAG_ICON_STYLE=originalWithBadge\nAG_ICON_SOURCE_SHA256=deadbeef\n".write(
                to: mockRuntimeRes.appendingPathComponent("proxy.env"),
                atomically: true,
                encoding: .utf8
            )
            let staleShaEval = RuntimeBuilder.evaluateHotUpdate(config: ProxyConfig.defaultConfig, support: isolatedSupport)
            check(
                staleShaEval == .pilotIconUpdated,
                "RuntimeBuilder.evaluateHotUpdate detects changed icon.png SHA-256 as pilotIconUpdated"
            )

            var pilotCatCfg = ProxyConfig.defaultConfig
            pilotCatCfg.runtimeIconStyle = .pilotCat
            let styleSwitchEval = RuntimeBuilder.evaluateHotUpdate(config: pilotCatCfg, support: isolatedSupport)
            check(
                styleSwitchEval == .iconStyleChanged,
                "RuntimeBuilder.evaluateHotUpdate detects switching runtimeIconStyle as iconStyleChanged"
            )

            let iconPNGURL = URL(fileURLWithPath: resPath).appendingPathComponent("icon.png")
            let launcherResURL = URL(fileURLWithPath: resPath).appendingPathComponent("AntigravityProxyLauncher")
            let dylibResURL = URL(fileURLWithPath: resPath).appendingPathComponent("libantigravity_proxy.dylib")
            if let iconData = try? Data(contentsOf: iconPNGURL),
               let launcherData = try? Data(contentsOf: launcherResURL),
               let dylibData = try? Data(contentsOf: dylibResURL) {
                let iconSHA = SHA256.hash(data: iconData).map { String(format: "%02x", $0) }.joined()
                let launcherSHA = SHA256.hash(data: launcherData).map { String(format: "%02x", $0) }.joined()
                let dylibSHA = SHA256.hash(data: dylibData).map { String(format: "%02x", $0) }.joined()
                try? "AG_SOURCE_VERSION=2.99.0\nAG_SOURCE_BUILD=2.99.0\nAG_ICON_STYLE=originalWithBadge\nAG_ICON_SOURCE_SHA256=\(iconSHA)\nAG_LAUNCHER_SOURCE_SHA256=\(launcherSHA)\nAG_DYLIB_SOURCE_SHA256=\(dylibSHA)\n".write(
                    to: mockRuntimeRes.appendingPathComponent("proxy.env"),
                    atomically: true,
                    encoding: .utf8
                )
                let matchingShaEval = RuntimeBuilder.evaluateHotUpdate(config: ProxyConfig.defaultConfig, support: isolatedSupport)
                check(
                    matchingShaEval != .pilotIconUpdated && matchingShaEval != .iconStyleChanged,
                    "RuntimeBuilder.evaluateHotUpdate does not false-trigger icon rebuild when style & icon SHA match"
                )

                // Simulate codesign modifying LC_CODE_SIGNATURE bytes on runtime launcher/dylib while pre-sign source hashes match
                let mockSignedPlist: [String: Any] = [
                    "CFBundleIdentifier": "com.google.antigravity.pilot.runtime",
                    "CFBundleExecutable": "AntigravityProxyLauncher",
                    "CFBundleIconFile": "antigravity-pilot.icns"
                ]
                if let plistData = try? PropertyListSerialization.data(fromPropertyList: mockSignedPlist, format: .xml, options: 0) {
                    try? plistData.write(to: mockRuntime.appendingPathComponent("Contents/Info.plist"))
                }
                let signDylibProc = Process()
                signDylibProc.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
                signDylibProc.arguments = ["--force", "--sign", "-", mockRuntimeRes.appendingPathComponent("libantigravity_proxy.dylib").path]
                signDylibProc.standardOutput = FileHandle.nullDevice
                signDylibProc.standardError = FileHandle.nullDevice
                try? signDylibProc.run()
                signDylibProc.waitUntilExit()

                let signAppProc = Process()
                signAppProc.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
                signAppProc.arguments = ["--force", "--sign", "-", mockRuntime.path]
                signAppProc.standardOutput = FileHandle.nullDevice
                signAppProc.standardError = FileHandle.nullDevice
                try? signAppProc.run()
                signAppProc.waitUntilExit()

                let signedMatchedEval = RuntimeBuilder.evaluateHotUpdate(config: ProxyConfig.defaultConfig, support: isolatedSupport)
                check(
                    signedMatchedEval == .hotUpdateReady,
                    "RuntimeBuilder.evaluateHotUpdate returns hotUpdateReady after codesign when source hashes match"
                )

                try? "AG_SOURCE_VERSION=2.99.0\nAG_SOURCE_BUILD=2.99.0\nAG_ICON_STYLE=originalWithBadge\nAG_ICON_SOURCE_SHA256=\(iconSHA)\nAG_LAUNCHER_SOURCE_SHA256=deadbeef\nAG_DYLIB_SOURCE_SHA256=\(dylibSHA)\n".write(
                    to: mockRuntimeRes.appendingPathComponent("proxy.env"),
                    atomically: true,
                    encoding: .utf8
                )
                let staleBinaryEval = RuntimeBuilder.evaluateHotUpdate(config: ProxyConfig.defaultConfig, support: isolatedSupport)
                check(
                    staleBinaryEval == .proxyBinaryUpdated,
                    "RuntimeBuilder.evaluateHotUpdate detects changed AG_LAUNCHER_SOURCE_SHA256 as proxyBinaryUpdated"
                )
            }

            if FileManager.default.fileExists(atPath: sourceApp.path) {
                let composedCG = RuntimeIconComposer.composeOriginalWithBadgeCGImage(
                    sourceApp: sourceApp,
                    pilotIconPNG: iconPNGURL
                )
                check(
                    composedCG?.width == 1024 && composedCG?.height == 1024,
                    "RuntimeIconComposer composes 1024x1024 original+cat badge icon"
                )

                if let badgedImg = RuntimeIconComposer.composeOriginalWithBadgeNSImage(sourceApp: sourceApp, pilotIconPNG: iconPNGURL),
                   let catImg = NSImage(contentsOf: iconPNGURL),
                   let origImg = NSImage(contentsOf: sourceApp.appendingPathComponent("Contents/Resources/icon.icns")) {
                    let bakedBadged = PilotIconCache.baked(badgedImg, key: "smoke-preview-badged", side: 44, cornerRadius: 10, shadowBlur: 6, shadowYOffset: 2, shadowAlpha: 0.14)
                    let bakedCat = PilotIconCache.baked(catImg, key: "smoke-preview-cat", side: 44, cornerRadius: 10, shadowBlur: 6, shadowYOffset: 2, shadowAlpha: 0.14)
                    let bakedOrig = PilotIconCache.baked(origImg, key: "smoke-preview-orig", side: 44, cornerRadius: 10, shadowBlur: 6, shadowYOffset: 2, shadowAlpha: 0.14)
                    let dBadged = (bakedBadged.representations.first as? NSBitmapImageRep)?.representation(using: .png, properties: [:])
                    let dCat = (bakedCat.representations.first as? NSBitmapImageRep)?.representation(using: .png, properties: [:])
                    let dOrig = (bakedOrig.representations.first as? NSBitmapImageRep)?.representation(using: .png, properties: [:])
                    check(
                        dBadged != nil && dCat != nil && dOrig != nil && dBadged != dCat && dCat != dOrig && dBadged != dOrig,
                        "PilotIconCache produces 3 distinct preview bitmaps for RuntimeIconStyle variants"
                    )
                }
            }
        }

        // 21. ProxyConfig legacy useOriginalIcon & runtimeIconStyle compatibility
        let legacyFalseJSON = Data(#"{"host":"127.0.0.1","hookPort":7890,"envScheme":"http","envPort":7890,"useOriginalIcon":false}"#.utf8)
        let legacyTrueJSON = Data(#"{"host":"127.0.0.1","hookPort":7890,"envScheme":"http","envPort":7890,"useOriginalIcon":true}"#.utf8)
        let decodedLegacyFalse = try? JSONDecoder().decode(ProxyConfig.self, from: legacyFalseJSON)
        let decodedLegacyTrue = try? JSONDecoder().decode(ProxyConfig.self, from: legacyTrueJSON)
        var encodedCatCfg = ProxyConfig.defaultConfig
        encodedCatCfg.runtimeIconStyle = .pilotCat
        let encodedCatData = try? JSONEncoder().encode(encodedCatCfg)
        let roundTripCat = encodedCatData.flatMap { try? JSONDecoder().decode(ProxyConfig.self, from: $0) }
        check(
            decodedLegacyFalse?.runtimeIconStyle == .originalWithBadge
                && decodedLegacyFalse?.useOriginalIcon == false
                && decodedLegacyTrue?.runtimeIconStyle == .original
                && decodedLegacyTrue?.useOriginalIcon == true
                && roundTripCat?.runtimeIconStyle == .pilotCat,
            "ProxyConfig migrates legacy useOriginalIcon and round-trips runtimeIconStyle"
        )

        // 22. Official dual-window quota pools, Proto3 zero-value omission & Pro argon-weekly split
        let nowDate = Date()
        let futureISO = ISO8601DateFormatter().string(from: nowDate.addingTimeInterval(3600 * 4))
        let futureWeekISO = ISO8601DateFormatter().string(from: nowDate.addingTimeInterval(3600 * 72))
        let pastISO = ISO8601DateFormatter().string(from: nowDate.addingTimeInterval(-60))
        let quotaSummaryJSON = """
        {
          "response": {
            "groups": [
              {
                "displayName": "Gemini Models",
                "buckets": [
                  { "bucketId": "gemini-weekly", "window": "weekly", "remainingFraction": 0.05, "resetTime": "\(futureWeekISO)" },
                  { "bucketId": "gemini-5h", "window": "5h", "remainingFraction": 0.86, "resetTime": "\(futureISO)" },
                  { "bucketId": "argon-weekly", "window": "weekly", "resetTime": "\(futureWeekISO)" },
                  { "bucketId": "stale-zero", "window": "5h", "resetTime": "\(pastISO)" }
                ]
              }
            ]
          }
        }
        """.data(using: .utf8)!
        let parsedPools = LanguageServerClient.parseOfficialQuotaPools(data: quotaSummaryJSON, lang: .en, now: nowDate)
        let mainGeminiPool = parsedPools.first(where: { $0.title == "Gemini Models" })
        let argonSplitPool = parsedPools.first(where: { $0.title == "Gemini 4 Argon" })
        check(
            parsedPools.count == 2
                && mainGeminiPool?.buckets.count == 2
                && mainGeminiPool?.buckets.first?.windowKind == .fiveHour
                && mainGeminiPool?.remainingPercent == 5
                && argonSplitPool?.remainingPercent == 0,
            "LanguageServerClient parses 5h+weekly quota pools, Proto3 0% omission, and Pro argon-weekly split"
        )

        // 23. Dynamic GetAvailableModels maxTokens & placeholder resolution
        let modelsJSON = """
        {
          "response": {
            "models": {
              "claude-opus-5-5-high": {
                "displayName": "Claude Opus 5.5 (High)",
                "maxTokens": 1000000,
                "model": "MODEL_PLACEHOLDER_M402"
              }
            }
          }
        }
        """.data(using: .utf8)!
        let catalog = LanguageServerClient.parseAvailableModels(data: modelsJSON)
        let opusLimit = PricingCatalog.contextLimit(for: "MODEL_PLACEHOLDER_M402", modelCatalog: catalog)
        let pricingSrcWithCat = PricingCatalog.ResolvedPricingSource(
            customRules: [:],
            syncedEntries: [:],
            bundledEntries: [:],
            syncedPlaceholders: [:],
            bundledPlaceholders: [:],
            modelCatalog: catalog
        )
        let resolvedNorm = PricingCatalog.normalizeModelKey("MODEL_PLACEHOLDER_M402", source: pricingSrcWithCat)
        check(
            opusLimit == 1_000_000 && resolvedNorm == "claude-opus-5.5",
            "GetAvailableModels resolves 1M maxTokens for Claude Opus 5.5 and MODEL_PLACEHOLDER_M402"
        )

        // 24. 10-category tokenBreakdown & full step aggregation (harmonic TPS, compaction & anomaly)
        let gmJSON = """
        {
          "generatorMetadata": [
            {
              "chatModel": {
                "model": "MODEL_PLACEHOLDER_M402",
                "usage": { "inputTokens": "1000", "cacheReadTokens": "9000", "outputTokens": "200", "thinkingOutputTokens": "50" },
                "timeToFirstToken": "1.0s",
                "streamingDuration": "2.0s",
                "retryInfos": [{ "errorCode": 429, "errorMessage": "RESOURCE_EXHAUSTED: rate limit" }]
              }
            },
            {
              "chatModel": {
                "model": "",
                "promptSections": [{ "name": "Compaction Summary" }],
                "usage": { "inputTokens": "500", "cacheReadTokens": "0", "outputTokens": "100" },
                "timeToFirstToken": "9.0s",
                "streamingDuration": "10.0s"
              }
            },
            {
              "chatModel": {
                "model": "MODEL_PLACEHOLDER_M402",
                "usage": { "inputTokens": "2000", "cacheReadTokens": "18000", "outputTokens": "400" },
                "timeToFirstToken": "2.0s",
                "streamingDuration": "4.0s",
                "retryInfos": [{ "traceId": "ok-first-attempt" }],
                "chatStartMetadata": {
                  "contextWindowMetadata": {
                    "tokenBreakdown": {
                      "groups": [
                        { "name": "System Prompt", "type": "TOKEN_TYPE_SYSTEM_PROMPT", "numTokens": 5000, "children": [
                          { "name": "skills", "numTokens": 1200 },
                          { "name": "user_rules", "numTokens": 800 }
                        ]},
                        { "name": "Mcp Tools", "type": "TOKEN_TYPE_MCP_TOOLS", "numTokens": 500 },
                        { "name": "Tools", "type": "TOKEN_TYPE_TOOLS", "numTokens": 3000 },
                        { "name": "Chat Messages", "type": "TOKEN_TYPE_CHAT_MESSAGES", "numTokens": 8000, "children": [
                          { "name": "0: USER_INPUT", "numTokens": 1000 },
                          { "name": "1: PLANNER_RESPONSE", "numTokens": 1500 },
                          { "name": "2: GENERIC", "numTokens": 4500 },
                          { "name": "3: SYSTEM_MESSAGE", "numTokens": 600 },
                          { "name": "4: CHECKPOINT", "numTokens": 400 }
                        ]}
                      ]
                    }
                  }
                }
              }
            }
          ]
        }
        """.data(using: .utf8)!
        let dummySess = SessionSummary(id: "sess-1", title: "Test Session", stepCount: 3, lastModifiedTime: nowDate, status: "CASCADE_RUN_STATUS_IDLE", workspaceName: "antigravity-pilot-macos")
        let ctxSnap = LanguageServerClient.parseGeneratorMetadataResponse(
            data: gmJSON,
            session: dummySess,
            modelLabels: [:],
            modelCatalog: catalog,
            pricingSource: pricingSrcWithCat
        )
        let bdMap = Dictionary(uniqueKeysWithValues: (ctxSnap?.contextBreakdown ?? []).map { ($0.category, $0.tokens) })
        let harmonicTPSOK = abs((ctxSnap?.sessionAvgTokensPerSecond ?? 0) - 100.0) < 0.01 // (200+400)/(2+4) = 100, excluding compaction
        let avgTTFTOK = abs((ctxSnap?.sessionAvgTTFTSec ?? 0) - 1.5) < 0.01
        check(
            ctxSnap?.sessionStepCount == 3
                && ctxSnap?.anomalyStepCount == 1
                && ctxSnap?.recentSteps.first?.stepNumber == 3
                && ctxSnap?.recentSteps.first?.retryCount == 0
                && ctxSnap?.recentSteps.last?.anomalyKind == .rateLimit
                && ctxSnap?.recentSteps.last?.retryCount == 1
                && ctxSnap?.recentSteps[1].isCompactionStep == true
                && harmonicTPSOK && avgTTFTOK
                && bdMap[.skills] == 1200 && bdMap[.userRules] == 800 && bdMap[.systemPrompt] == 3000
                && bdMap[.mcpTools] == 500 && bdMap[.systemTools] == 3000
                && bdMap[.userMessages] == 1000 && bdMap[.assistantResponses] == 1500
                && bdMap[.toolResults] == 4500 && bdMap[.subagents] == 600 && bdMap[.compaction] == 400,
            "GeneratorMetadata parses 10-category breakdown, harmonic TPS, compaction & 429 anomalies"
        )

        // 25. Read-only SQLite LocalSessionIndexReader + .pbtxt fallback + Multi-source TranscriptScanner (Desktop + CLI)
        let tempUsageRoot = tempUpdatesRoot.appendingPathComponent("multi-usage", isDirectory: true)
        let desktopRoot = tempUsageRoot.appendingPathComponent("desktop", isDirectory: true)
        let cliRoot = tempUsageRoot.appendingPathComponent("cli", isDirectory: true)
        let desktopBrain = desktopRoot.appendingPathComponent("brain/11111111-1111-1111-1111-111111111111/.system_generated/logs", isDirectory: true)
        let cliBrain = cliRoot.appendingPathComponent("brain/22222222-2222-2222-2222-222222222222/.system_generated/logs", isDirectory: true)
        let cliAnn = cliRoot.appendingPathComponent("annotations", isDirectory: true)
        try? FileManager.default.createDirectory(at: desktopBrain, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: cliBrain, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: cliAnn, withIntermediateDirectories: true)

        let dbURL = desktopRoot.appendingPathComponent("conversation_summaries.db")
        var testDb: OpaquePointer?
        if sqlite3_open(dbURL.path, &testDb) == SQLITE_OK, let testDb {
            sqlite3_exec(testDb, "CREATE TABLE conversation_summaries (conversation_id text PRIMARY KEY, title text, workspace_uris text, parent_conversation_id text, nesting_depth integer, agent_name text);", nil, nil, nil)
            sqlite3_exec(testDb, "INSERT INTO conversation_summaries VALUES ('11111111-1111-1111-1111-111111111111', 'Pilot Refactor', '[\"file:///Users/dev/my-repo\"]', '', 0, '');", nil, nil, nil)
            sqlite3_close(testDb)
        }
        try? "title:\"CLI Task Title\"\n".write(to: cliAnn.appendingPathComponent("22222222-2222-2222-2222-222222222222.pbtxt"), atomically: true, encoding: .utf8)

        let todayStr = ISO8601DateFormatter().string(from: nowDate)
        let trLineDesktop = #"{"step_index":1,"type":"PLANNER_RESPONSE","created_at":"\#(todayStr)","model":"gemini-4-neon","input_tokens":100000,"cache_read_tokens":900000,"output_tokens":10000}"# + "\n"
        let trLineCLI = #"{"step_index":1,"type":"PLANNER_RESPONSE","created_at":"\#(todayStr)","model":"claude-opus-5-5-high","input_tokens":50000,"cache_read_tokens":50000,"output_tokens":5000}"# + "\n"
        try? trLineDesktop.write(to: desktopBrain.appendingPathComponent("transcript.jsonl"), atomically: true, encoding: .utf8)
        try? trLineCLI.write(to: cliBrain.appendingPathComponent("transcript.jsonl"), atomically: true, encoding: .utf8)

        // Also place a corrupt non-SQLite file in cliRoot to verify header check rejects safely
        try? Data("not-a-sqlite-file".utf8).write(to: cliRoot.appendingPathComponent("conversation_summaries.db"))

        let multiSnap = TranscriptScanner.scanMultiSource(
            roots: [
                TranscriptScanner.ArchiveRoot(brainDir: desktopRoot.appendingPathComponent("brain"), rootDir: desktopRoot, source: .desktop),
                TranscriptScanner.ArchiveRoot(brainDir: cliRoot.appendingPathComponent("brain"), rootDir: cliRoot, source: .cli)
            ],
            cacheURL: tempUsageRoot.appendingPathComponent("usage_cache_v4.json"),
            pricingSource: pricingSrcWithCat,
            liveSessions: []
        )
        let todayTot = multiSnap.totalsByPeriod[.today]
        let topProject = multiSnap.projectSummariesByPeriod[.today]?.first
        let cliSession = multiSnap.sessionSummariesByPeriod[.today]?.first(where: { $0.clientSource == .cli })
        check(
            multiSnap.desktopArchiveCount == 1
                && multiSnap.cliArchiveCount == 1
                && (todayTot?.cacheSavingsUSD ?? 0) > 2.5
                && topProject?.displayName == "my-repo"
                && cliSession?.title == "CLI Task Title",
            "LocalSessionIndexReader & TranscriptScanner merge Desktop+CLI archives, projects, sessions & cache savings"
        )

        // 26. PricingCatalog priority (custom > synced > bundled) & >200K tier preservation
        let pricingTestRoot = tempUpdatesRoot.appendingPathComponent("pricing-prio", isDirectory: true)
        let prioSupport = AppSupport(rootOverride: pricingTestRoot)
        try? prioSupport.ensureRoot()
        let syncedNoTiersJSON = """
        {
          "schemaVersion": 1,
          "catalogVersion": "2026.11.26.test",
          "pricing": {
            "gemini-3.1-pro": { "input": 2.00, "cache": 0.20, "output": 12.00 },
            "gpt-oss-120b": { "input": 0.80, "cache": 0.10, "output": 2.40 }
          }
        }
        """.data(using: .utf8)!
        try? syncedNoTiersJSON.write(to: prioSupport.syncedPricingCatalogURL)
        let customOverrideJSON = #"{"gpt-oss-120b":[{"inputPerMillion":9.0,"outputPerMillion":9.0,"cacheReadPerMillion":0.9}]}"#.data(using: .utf8)!
        try? customOverrideJSON.write(to: prioSupport.customPricingURL)

        let prioSrc = PricingCatalog.ResolvedPricingSource.load(
            customPricingURL: prioSupport.customPricingURL,
            syncedCatalogURL: prioSupport.syncedPricingCatalogURL,
            bundledCatalogURL: nil,
            modelCatalog: [:]
        )
        let customPrioCost = PricingCatalog.estimateCostAndSavingsUSD(
            model: "gpt-oss-120b",
            inputTokens: 1_000_000,
            cacheReadTokens: 0,
            outputTokens: 0,
            dateKey: "2026-11-26",
            source: prioSrc
        ).costUSD
        let over200kCost = PricingCatalog.estimateCostAndSavingsUSD(
            model: "gemini-3.1-pro",
            inputTokens: 250_000,
            cacheReadTokens: 0,
            outputTokens: 0,
            dateKey: "2026-11-26",
            source: prioSrc
        ).costUSD // Should preserve >200K tier ($4/M -> $1.00) rather than flat $2/M ($0.50)
        check(
            abs(customPrioCost - 9.0) < 0.001 && abs(over200kCost - 1.0) < 0.001,
            "PricingCatalog enforces custom > synced > built-in priority and preserves >200K tier rules"
        )

        // 27. PricingSyncService loopback HTTP sync & invalid JSON rejection
        if let pricingPort = spawnMockJSONServer(payload: syncedNoTiersJSON) {
            let syncRoot = tempUpdatesRoot.appendingPathComponent("pricing-sync-ok", isDirectory: true)
            let syncSupport = AppSupport(rootOverride: syncRoot)
            let syncSem = DispatchSemaphore(value: 0)
            Task.detached {
                let changed = await PricingSyncService.syncIfNeeded(
                    config: .defaultConfig,
                    support: syncSupport,
                    overrideURL: URL(string: "http://127.0.0.1:\(pricingPort)/pricing-catalog.json")!,
                    allowInsecureHTTPOverride: true,
                    force: true
                )
                let loaded = PricingCatalog.loadExternalCatalog(from: syncSupport.syncedPricingCatalogURL)
                let syncOK = changed && loaded?.catalogVersion == "2026.11.26.test"
                check(syncOK, "PricingSyncService fetches and validates pricing-catalog.json over loopback HTTP")
                syncSem.signal()
            }
            _ = syncSem.wait(timeout: .now() + 5)
        }
        if let badPort = spawnMockJSONServer(payload: Data(#"{"pricing":{"bad":{"input":-5,"cache":0,"output":1}}}"#.utf8)) {
            let badRoot = tempUpdatesRoot.appendingPathComponent("pricing-sync-bad", isDirectory: true)
            let badSupport = AppSupport(rootOverride: badRoot)
            let badSem = DispatchSemaphore(value: 0)
            Task.detached {
                let changed = await PricingSyncService.syncIfNeeded(
                    config: .defaultConfig,
                    support: badSupport,
                    overrideURL: URL(string: "http://127.0.0.1:\(badPort)/pricing-catalog.json")!,
                    allowInsecureHTTPOverride: true,
                    force: true
                )
                let rejectedBad = !changed && !FileManager.default.fileExists(atPath: badSupport.syncedPricingCatalogURL.path)
                check(rejectedBad, "PricingSyncService rejects negative/invalid pricing payloads safely")
                badSem.signal()
            }
            _ = badSem.wait(timeout: .now() + 5)
        }

        // 28. StoredSubscriptionTier inference & persistence
        let freeProfile = UserProfileInfo(name: "A", email: "a@example.com", tierName: "Google AI Free", tierId: "g1-free-tier")
        let ultraProfile = UserProfileInfo(name: "B", email: "b@example.com", tierName: "Google AI Ultra", tierId: "g1-ultra-tier")
        let tierURL = tempUpdatesRoot.appendingPathComponent("last_known_tier.json")
        if let st = ultraProfile.toStoredTier() {
            StoredSubscriptionTier.save(st, to: tierURL)
        }
        let loadedTier = StoredSubscriptionTier.load(from: tierURL)
        check(
            freeProfile.tierKind == .free && freeProfile.monthlyReferenceUSD == nil
                && ultraProfile.tierKind == .ultra && abs((loadedTier?.monthlyReferenceUSD ?? 0) - 249.99) < 0.01,
            "SubscriptionTierKind distinguishes Free vs Pro vs Ultra and persists StoredSubscriptionTier"
        )

        // 29. Dual-source quota reconciliation (GetUserStatus fresher fraction vs RetrieveUserQuotaSummary)
        let recNow = Date()
        let rec5hReset = recNow.addingTimeInterval(3600 * 3)
        let rec5hISO = ISO8601DateFormatter().string(from: rec5hReset)
        let rec5hNearDate = rec5hReset.addingTimeInterval(45) // within +-120s tolerance
        let rec5hNewWindowReset = recNow.addingTimeInterval(3600 * 5)
        let rec5hNewWindowISO = ISO8601DateFormatter().string(from: rec5hNewWindowReset)
        let recWeekReset = recNow.addingTimeInterval(3600 * 96)
        let recWeekISO = ISO8601DateFormatter().string(from: recWeekReset)

        let recSummarySameWindowJSON = """
        {
          "response": {
            "groups": [
              {
                "displayName": "Gemini Models",
                "buckets": [
                  { "bucketId": "gemini-5h", "window": "5h", "remainingFraction": 0.07, "resetTime": "\(rec5hISO)" },
                  { "bucketId": "gemini-weekly", "window": "weekly", "remainingFraction": 0.60, "resetTime": "\(recWeekISO)" }
                ]
              }
            ]
          }
        }
        """.data(using: .utf8)!
        let recFresherModels = [
            ModelQuotaItem(
                id: "gemini-4-neon|Gemini 4 Neon",
                label: "Gemini 4 Neon",
                modelId: "gemini-4-neon",
                remainingFraction: 0.04,
                resetTime: rec5hNearDate,
                resetTimeISO: nil,
                tagTitle: nil
            )
        ]
        let recPoolsLower = LanguageServerClient.parseOfficialQuotaPools(
            data: recSummarySameWindowJSON,
            quotaItems: recFresherModels,
            lang: .en,
            now: recNow
        )
        let recLower5h = recPoolsLower.first?.buckets.first(where: { $0.windowKind == .fiveHour })
        let recLowerWk = recPoolsLower.first?.buckets.first(where: { $0.windowKind == .weekly })

        let recSummaryNewWindowJSON = """
        {
          "response": {
            "groups": [
              {
                "displayName": "Gemini Models",
                "buckets": [
                  { "bucketId": "gemini-5h", "window": "5h", "remainingFraction": 1.0, "resetTime": "\(rec5hNewWindowISO)" }
                ]
              }
            ]
          }
        }
        """.data(using: .utf8)!
        let recPoolsReset = LanguageServerClient.parseOfficialQuotaPools(
            data: recSummaryNewWindowJSON,
            quotaItems: recFresherModels,
            lang: .en,
            now: recNow
        )

        let recHigherModels = [
            ModelQuotaItem(
                id: "gemini-4-neon|Gemini 4 Neon",
                label: "Gemini 4 Neon",
                modelId: "gemini-4-neon",
                remainingFraction: 0.12,
                resetTime: rec5hNearDate,
                resetTimeISO: nil,
                tagTitle: nil
            )
        ]
        let recPoolsHigher = LanguageServerClient.parseOfficialQuotaPools(
            data: recSummarySameWindowJSON,
            quotaItems: recHigherModels,
            lang: .en,
            now: recNow
        )
        let recHigher5h = recPoolsHigher.first?.buckets.first(where: { $0.windowKind == .fiveHour })

        check(
            recLower5h?.remainingPercent == 4
                && recLowerWk?.remainingPercent == 60
                && recPoolsReset.first?.remainingPercent == 100
                && recHigher5h?.remainingPercent == 7,
            "LanguageServerClient reconciles fresher lower GetUserStatus 5h quota without touching weekly or post-reset windows"
        )

        // 30. 3-tier adaptive polling intervals & multi-hub activity selection
        let pollVisibleIdle = MonitorStore.pollingInterval(isInteractiveVisible: true, activeRunningSessionCount: 0)
        let pollHiddenRunning = MonitorStore.pollingInterval(isInteractiveVisible: false, activeRunningSessionCount: 1)
        let pollHiddenIdle = MonitorStore.pollingInterval(isInteractiveVisible: false, activeRunningSessionCount: 0)

        let hubOld = DaemonHubInfo(pid: 101, httpsPort: nil, httpPort: 5001, lsVersion: "1.0", csrfToken: "t1")
        let hubActive = DaemonHubInfo(pid: 102, httpsPort: nil, httpPort: 5002, lsVersion: "1.0", csrfToken: "t2")
        let hubPinned = DaemonHubInfo(pid: 103, httpsPort: nil, httpPort: 5003, lsVersion: "1.0", csrfToken: "t3")

        let candOld = LanguageServerClient.HubCandidateActivity(
            hub: hubOld,
            sessions: [SessionSummary(id: "s-old", title: "Old", stepCount: 1, lastModifiedTime: recNow.addingTimeInterval(-3600), status: "IDLE")]
        )
        let candActive = LanguageServerClient.HubCandidateActivity(
            hub: hubActive,
            sessions: [SessionSummary(id: "s-run", title: "Run", stepCount: 2, lastModifiedTime: recNow.addingTimeInterval(-10), status: "RUNNING")]
        )
        let candPinned = LanguageServerClient.HubCandidateActivity(
            hub: hubPinned,
            sessions: [SessionSummary(id: "s-pin", title: "Pin", stepCount: 3, lastModifiedTime: recNow.addingTimeInterval(-120), status: "IDLE")]
        )
        let bestActive = LanguageServerClient.selectBestHubCandidate([candOld, candActive, candPinned], preferredCascadeId: nil)
        let bestPinned = LanguageServerClient.selectBestHubCandidate([candOld, candActive, candPinned], preferredCascadeId: "s-pin")

        check(
            pollVisibleIdle == 5.0
                && pollHiddenRunning == 10.0
                && pollHiddenIdle == 30.0
                && bestActive?.hub.pid == 102
                && bestPinned?.hub.pid == 103,
            "MonitorStore adaptive polling (5s/10s/30s) & selectBestHubCandidate ranking behave as expected"
        )

        // 31. Menu bar metrics formatting, badged arc spinner rendering & attributedTitle styling
        check(
            MonitorStore.formatMenuBarTitle(runningCount: 0, metricsText: "18K · 5h 47%") == " 18K · 5h 47%"
                && MonitorStore.formatMenuBarTitle(runningCount: 1, metricsText: "18K · 5h 47%") == " 18K · 5h 47%"
                && MonitorStore.formatMenuBarTitle(runningCount: 2, metricsText: "117K · 7d 46%") == " 117K · 7d 46%"
                && MonitorStore.formatMenuBarTitle(runningCount: 1, metricsText: nil) == ""
                && MonitorStore.formatMenuBarTitle(runningCount: 2, metricsText: nil) == ""
                && MonitorStore.formatMenuBarTitle(runningCount: 0, metricsText: nil) == "",
            "MonitorStore.formatMenuBarTitle formats metricsText cleanly without duplicate runningCount"
        )

        let spinFrame0 = StatusBarController.renderSpinnerStatusBarImage(baseImage: nil, frameIndex: 0, runningCount: 1)
        let spinFrame4 = StatusBarController.renderSpinnerStatusBarImage(baseImage: nil, frameIndex: 4, runningCount: 1)
        let spinBadge2 = StatusBarController.renderSpinnerStatusBarImage(baseImage: nil, frameIndex: 0, runningCount: 2)
        let spinBadge10 = StatusBarController.renderSpinnerStatusBarImage(baseImage: nil, frameIndex: 0, runningCount: 10)
        let reps0 = spinFrame0.representations.compactMap { $0 as? NSBitmapImageRep }
        let reps4 = spinFrame4.representations.compactMap { $0 as? NSBitmapImageRep }
        let reps2 = spinBadge2.representations.compactMap { $0 as? NSBitmapImageRep }
        let reps10 = spinBadge10.representations.compactMap { $0 as? NSBitmapImageRep }
        let has2xAnd3x0 = reps0.contains { $0.pixelsWide == 64 && $0.pixelsHigh == 36 }
            && reps0.contains { $0.pixelsWide == 96 && $0.pixelsHigh == 54 }
        let has2xAnd3x4 = reps4.contains { $0.pixelsWide == 64 && $0.pixelsHigh == 36 }
            && reps4.contains { $0.pixelsWide == 96 && $0.pixelsHigh == 54 }
        let has2xAnd3xBadge2 = reps2.contains { $0.pixelsWide == 72 && $0.pixelsHigh == 36 }
            && reps2.contains { $0.pixelsWide == 108 && $0.pixelsHigh == 54 }
        let tiff0 = reps0.first(where: { $0.pixelsWide == 64 })?.tiffRepresentation
        let tiff4 = reps4.first(where: { $0.pixelsWide == 64 })?.tiffRepresentation
        let tiff2 = reps2.first(where: { $0.pixelsWide == 72 })?.tiffRepresentation
        let tiff10 = reps10.first(where: { $0.pixelsWide == 72 })?.tiffRepresentation
        check(
            spinFrame0.isTemplate
                && spinFrame4.isTemplate
                && spinBadge2.isTemplate
                && spinBadge10.isTemplate
                && spinFrame0.size == NSSize(width: 32, height: 18)
                && spinFrame4.size == NSSize(width: 32, height: 18)
                && spinBadge2.size == NSSize(width: 36, height: 18)
                && spinBadge10.size == NSSize(width: 36, height: 18)
                && has2xAnd3x0
                && has2xAnd3x4
                && has2xAnd3xBadge2
                && tiff0 != nil
                && tiff4 != nil
                && tiff2 != nil
                && tiff10 != nil
                && tiff0 != tiff4
                && tiff2 != tiff10,
            "StatusBarController renders 2x/3x monochrome template arc spinner with rotating frames and embedded agent count badge"
        )

        let attrWeekly = StatusBarController.makeMenuBarAttributedTitle(
            contextTokens: 148_000,
            quotaRemainingPercent: 39,
            quotaWindowKind: .weekly,
            includeContext: true,
            includeQuota: true
        )
        let attrFiveHour = StatusBarController.makeMenuBarAttributedTitle(
            contextTokens: 148_000,
            quotaRemainingPercent: 39,
            quotaWindowKind: .fiveHour,
            includeContext: true,
            includeQuota: true
        )
        let attrQuotaOnly = StatusBarController.makeMenuBarAttributedTitle(
            contextTokens: 148_000,
            quotaRemainingPercent: 39,
            quotaWindowKind: .weekly,
            includeContext: false,
            includeQuota: true
        )
        let attrEmpty = StatusBarController.makeMenuBarAttributedTitle(
            contextTokens: 148_000,
            quotaRemainingPercent: 39,
            quotaWindowKind: .weekly,
            includeContext: false,
            includeQuota: false
        )
        let attrLeadingReversed = StatusBarController.makeMenuBarAttributedTitle(
            contextTokens: 148_000,
            quotaRemainingPercent: 39,
            quotaWindowKind: .fiveHour,
            includeContext: true,
            includeQuota: true,
            order: [.quota, .context, .running],
            iconPosition: .leading
        )
        let attrTrailingDefault = StatusBarController.makeMenuBarAttributedTitle(
            contextTokens: 148_000,
            quotaRemainingPercent: 39,
            quotaWindowKind: .fiveHour,
            includeContext: true,
            includeQuota: true,
            order: MenuBarDisplayItem.defaultOrder,
            iconPosition: .trailing
        )
        let attrTrailingReversed = StatusBarController.makeMenuBarAttributedTitle(
            contextTokens: 148_000,
            quotaRemainingPercent: 39,
            quotaWindowKind: .fiveHour,
            includeContext: true,
            includeQuota: true,
            order: [.quota, .context],
            iconPosition: .trailing
        )
        check(
            attrWeekly.string == " 148K  7d 39%"
                && attrFiveHour.string == " 148K  5h 39%"
                && attrQuotaOnly.string == " 7d 39%"
                && attrEmpty.string == ""
                && attrLeadingReversed.string == " 5h 39%  148K"
                && attrTrailingDefault.string == "148K  5h 39% "
                && attrTrailingReversed.string == "5h 39%  148K ",
            "StatusBarController.makeMenuBarAttributedTitle formats whitespace-separated ordered strings for leading & trailing icon positions"
        )

        let compMiddle0 = StatusBarController.renderOrderedStatusBarImage(
            baseImage: nil,
            frameIndex: 0,
            items: [.context, .running, .quota],
            runningCount: 1,
            contextText: "148K",
            quotaRemainingPercent: 39,
            quotaWindowKind: .fiveHour,
            iconPosition: .leading
        )
        let compMiddle4 = StatusBarController.renderOrderedStatusBarImage(
            baseImage: nil,
            frameIndex: 4,
            items: [.context, .running, .quota],
            runningCount: 1,
            contextText: "148K",
            quotaRemainingPercent: 39,
            quotaWindowKind: .fiveHour,
            iconPosition: .leading
        )
        let compTrailing1 = StatusBarController.renderOrderedStatusBarImage(
            baseImage: nil,
            frameIndex: 0,
            items: [.context, .quota, .running],
            runningCount: 1,
            contextText: "148K",
            quotaRemainingPercent: 39,
            quotaWindowKind: .weekly,
            iconPosition: .trailing
        )
        let compTrailing2 = StatusBarController.renderOrderedStatusBarImage(
            baseImage: nil,
            frameIndex: 0,
            items: [.context, .quota, .running],
            runningCount: 2,
            contextText: "148K",
            quotaRemainingPercent: 39,
            quotaWindowKind: .weekly,
            iconPosition: .trailing
        )
        let compMidReps0 = compMiddle0.representations.compactMap { $0 as? NSBitmapImageRep }
        let compMidReps4 = compMiddle4.representations.compactMap { $0 as? NSBitmapImageRep }
        let compTrailReps1 = compTrailing1.representations.compactMap { $0 as? NSBitmapImageRep }
        let compTrailReps2 = compTrailing2.representations.compactMap { $0 as? NSBitmapImageRep }
        let has2xAnd3xMid = compMidReps0.contains { $0.pixelsWide == Int(compMiddle0.size.width) * 2 && $0.pixelsHigh == 36 }
            && compMidReps0.contains { $0.pixelsWide == Int(compMiddle0.size.width) * 3 && $0.pixelsHigh == 54 }
        let has2xAnd3xTrail2 = compTrailReps2.contains { $0.pixelsWide == Int(compTrailing2.size.width) * 2 && $0.pixelsHigh == 36 }
            && compTrailReps2.contains { $0.pixelsWide == Int(compTrailing2.size.width) * 3 && $0.pixelsHigh == 54 }
        let compMidTiff0 = compMidReps0.first(where: { $0.pixelsHigh == 36 })?.tiffRepresentation
        let compMidTiff4 = compMidReps4.first(where: { $0.pixelsHigh == 36 })?.tiffRepresentation
        check(
            compMiddle0.isTemplate
                && compMiddle4.isTemplate
                && compTrailing1.isTemplate
                && compTrailing2.isTemplate
                && compMiddle0.size.height == 18
                && compTrailing2.size.height == 18
                && compTrailing2.size.width > compTrailing1.size.width
                && has2xAnd3xMid
                && has2xAnd3xTrail2
                && !compTrailReps1.isEmpty
                && compMidTiff0 != nil
                && compMidTiff4 != nil
                && compMidTiff0 != compMidTiff4,
            "StatusBarController.renderOrderedStatusBarImage renders 2x/3x template composites for middle/trailing spinner & trailing icon"
        )

        // 32. Granular menu bar display flags, legacy migration & filtered metrics formatting
        let defaultMenuCfg = ProxyConfig.defaultConfig
        check(
            defaultMenuCfg.showMenuBarRunningStatus
                && defaultMenuCfg.showMenuBarContextUsage
                && defaultMenuCfg.showMenuBarQuotaPercent
                && defaultMenuCfg.hasAnyMenuBarContent
                && defaultMenuCfg.menuBarDisplayOrder == MenuBarDisplayItem.defaultOrder
                && defaultMenuCfg.menuBarIconPosition == .leading,
            "ProxyConfig defaults all 3 menu bar display options, order [.running, .context, .quota], and .leading icon"
        )

        let legacyOffJSON = """
        {"host":"127.0.0.1","hookPort":7890,"envScheme":"http","envPort":7890,"showMenuBarMetrics":false}
        """
        let legacyDecoded = try? JSONDecoder().decode(ProxyConfig.self, from: Data(legacyOffJSON.utf8))
        check(
            legacyDecoded != nil
                && legacyDecoded?.showMenuBarRunningStatus == false
                && legacyDecoded?.showMenuBarContextUsage == false
                && legacyDecoded?.showMenuBarQuotaPercent == false
                && legacyDecoded?.hasAnyMenuBarContent == false
                && legacyDecoded?.menuBarDisplayOrder == MenuBarDisplayItem.defaultOrder
                && legacyDecoded?.menuBarIconPosition == .leading,
            "ProxyConfig migrates legacy JSON without order/iconPosition to defaults while preserving granular flags"
        )

        let dupOrderJSON = """
        {"host":"127.0.0.1","hookPort":7890,"envScheme":"http","envPort":7890,"menuBarDisplayOrder":["quota","quota"]}
        """
        let dupOrderDecoded = try? JSONDecoder().decode(ProxyConfig.self, from: Data(dupOrderJSON.utf8))
        check(
            dupOrderDecoded?.menuBarDisplayOrder == [.quota, .running, .context],
            "ProxyConfig deduplicates and completes partial menuBarDisplayOrder via normalizeOrder"
        )

        var customMenuCfg = ProxyConfig.defaultConfig
        customMenuCfg.showMenuBarRunningStatus = false
        customMenuCfg.showMenuBarContextUsage = true
        customMenuCfg.showMenuBarQuotaPercent = false
        customMenuCfg.menuBarDisplayOrder = [.context, .quota, .running]
        customMenuCfg.menuBarIconPosition = .trailing
        customMenuCfg.syncMenuBarMetricsMasterFlag()
        let encodedCustom = try? JSONEncoder().encode(customMenuCfg)
        let decodedCustom = encodedCustom.flatMap { try? JSONDecoder().decode(ProxyConfig.self, from: $0) }
        check(
            decodedCustom?.showMenuBarRunningStatus == false
                && decodedCustom?.showMenuBarContextUsage == true
                && decodedCustom?.showMenuBarQuotaPercent == false
                && decodedCustom?.showMenuBarMetrics == true
                && decodedCustom?.menuBarDisplayOrder == [.context, .quota, .running]
                && decodedCustom?.menuBarIconPosition == .trailing,
            "ProxyConfig round-trips granular menu bar flags, custom order, and trailing icon position"
        )

        let zhWidths: [MenuBarDisplayItem: CGFloat] = [.context: 74, .quota: 88, .running: 88]
        let zhLeftStep = MenuBarOrderDragMath.resolveDragStep(
            order: [.context, .quota, .running],
            draggingItem: .quota,
            rawMidX: 75,
            widths: zhWidths
        )
        let zhExtremeLeftStep = MenuBarOrderDragMath.resolveDragStep(
            order: [.context, .quota, .running],
            draggingItem: .quota,
            rawMidX: 10,
            widths: zhWidths
        )
        let zhHysteresisHold = MenuBarOrderDragMath.resolveDragStep(
            order: [.quota, .context, .running],
            draggingItem: .quota,
            rawMidX: 85,
            widths: zhWidths
        )
        let zhReturnStep = MenuBarOrderDragMath.resolveDragStep(
            order: [.quota, .context, .running],
            draggingItem: .quota,
            rawMidX: 90,
            widths: zhWidths
        )
        let zhRightStep = MenuBarOrderDragMath.resolveDragStep(
            order: [.context, .quota, .running],
            draggingItem: .quota,
            rawMidX: 180,
            widths: zhWidths
        )
        let enWidths: [MenuBarDisplayItem: CGFloat] = [.running: 82, .context: 82, .quota: 70]
        let enMiddleRightStep = MenuBarOrderDragMath.resolveDragStep(
            order: [.running, .context, .quota],
            draggingItem: .context,
            rawMidX: 205,
            widths: enWidths
        )
        let fastSweepStep = MenuBarOrderDragMath.resolveDragStep(
            order: [.running, .context, .quota],
            draggingItem: .running,
            rawMidX: 240,
            widths: enWidths
        )
        check(
            zhLeftStep.didSwap
                && zhLeftStep.order == [.quota, .context, .running]
                && zhExtremeLeftStep.didSwap
                && zhExtremeLeftStep.order == [.quota, .context, .running]
                && !zhHysteresisHold.didSwap
                && zhHysteresisHold.order == [.quota, .context, .running]
                && zhReturnStep.didSwap
                && zhReturnStep.order == [.context, .quota, .running]
                && zhRightStep.didSwap
                && zhRightStep.order == [.context, .running, .quota]
                && enMiddleRightStep.didSwap
                && enMiddleRightStep.order == [.running, .quota, .context]
                && fastSweepStep.didSwap
                && fastSweepStep.order == [.context, .quota, .running],
            "MenuBarOrderDragMath swaps unequal-width middle items left/right, prevents oscillation, and handles fast multi-slot sweeps"
        )

        check(
            MonitorStore.formatMetricsText(contextTokens: 18_400, quotaRemainingPercent: 47, includeContext: true, includeQuota: true) == "18K · 47%"
                && MonitorStore.formatMetricsText(contextTokens: 18_400, quotaRemainingPercent: 47, includeContext: true, includeQuota: false) == "18K"
                && MonitorStore.formatMetricsText(contextTokens: 18_400, quotaRemainingPercent: 47, includeContext: false, includeQuota: true) == "47%"
                && MonitorStore.formatMetricsText(contextTokens: 18_400, quotaRemainingPercent: 47, includeContext: false, includeQuota: false) == nil,
            "MonitorStore.formatMetricsText filters context and quota cleanly without stray separators"
        )

        // 33. Unified 5h/7d quota prefixes, worst-case metrics & localized menu bar hover tooltip
        let worstCaseMetrics = MonitorStore.formatMetricsText(
            contextTokens: 999_000,
            quotaRemainingPercent: 100,
            quotaWindowKind: .weekly,
            includeContext: true,
            includeQuota: true
        )
        check(
            MonitorStore.formatMetricsText(contextTokens: 18_400, quotaRemainingPercent: 47, quotaWindowKind: .fiveHour, includeContext: true, includeQuota: true) == "18K · 5h 47%"
                && MonitorStore.formatMetricsText(contextTokens: 18_400, quotaRemainingPercent: 47, quotaWindowKind: .fiveHour, includeContext: false, includeQuota: true) == "5h 47%"
                && MonitorStore.formatMetricsText(contextTokens: 18_400, quotaRemainingPercent: 47, quotaWindowKind: .weekly, includeContext: true, includeQuota: true) == "18K · 7d 47%"
                && MonitorStore.formatMetricsText(contextTokens: 18_400, quotaRemainingPercent: 47, quotaWindowKind: .weekly, includeContext: false, includeQuota: true) == "7d 47%"
                && worstCaseMetrics == "999K · 7d 100%",
            "MonitorStore.formatMetricsText formats unified 5h/7d quota prefixes with middle-dot separator"
        )

        let tipWeeklyZh = MonitorStore.formatMenuBarTooltip(
            isLive: true,
            runningCount: 2,
            contextUsedText: "117.0K",
            contextLimitText: "1.00M",
            modelDisplayName: "Gemini 4",
            quotaTitle: "Gemini",
            quotaWindowKind: .weekly,
            quotaRemainingPercent: 46,
            quotaResetText: "3天 2小时后重置",
            lang: .zhHans
        )
        let tip5hEn = MonitorStore.formatMenuBarTooltip(
            isLive: true,
            runningCount: 1,
            contextUsedText: "18.4K",
            contextLimitText: "1.00M",
            modelDisplayName: "Claude",
            quotaTitle: "Claude",
            quotaWindowKind: .fiveHour,
            quotaRemainingPercent: 47,
            quotaResetText: "Resets in 2h 10m",
            lang: .en
        )
        let tipWaiting = MonitorStore.formatMenuBarTooltip(
            isLive: false,
            runningCount: 0,
            contextUsedText: nil,
            contextLimitText: nil,
            modelDisplayName: nil,
            quotaTitle: nil,
            quotaWindowKind: nil,
            quotaRemainingPercent: nil,
            quotaResetText: nil,
            lang: .zhHans
        )
        check(
            tipWeeklyZh.contains("每周 46%")
                && tipWeeklyZh.contains("运行中：2")
                && tip5hEn.contains("5h 47%")
                && tip5hEn.contains("Running: 1 active session")
                && tipWaiting.contains("等待 Antigravity 启动"),
            "MonitorStore.formatMenuBarTooltip formats localized 5h/weekly quota, running count, and waiting states"
        )

        // 34. Native runtime-update notification copy (3-line, no version numbers) & AG_PILOT_APP_PATH in proxy.env
        let concreteLangs: [AppLanguage] = [.zhHans, .zhHant, .en, .ru]
        let notifCopiesValid = concreteLangs.allSatisfy { lang in
            let copy = SystemNotificationService.runtimeUpdateCopy(for: lang)
            return copy.title == "Antigravity Pilot"
                && !copy.subtitle.isEmpty
                && !copy.body.isEmpty
                && !copy.subtitle.contains("→")
                && !copy.body.contains("→")
                && copy.subtitle.count <= 32
        }
        let tempEnvURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ag-pilot-env-test-\(UUID().uuidString).env")
        defer { try? FileManager.default.removeItem(at: tempEnvURL) }
        try? RuntimeBuilder.writeProxyEnv(
            config: ProxyConfig.defaultConfig,
            to: tempEnvURL,
            sourceVersion: "2.35.1",
            pilotAppPath: "/Applications/Antigravity Pilot.app"
        )
        let readPilotPath = RuntimeBuilder.readEnvValue(key: "AG_PILOT_APP_PATH", from: tempEnvURL)
        check(
            notifCopiesValid && readPilotPath == "/Applications/Antigravity Pilot.app",
            "SystemNotificationService provides concise 3-line 4-language copy without versions & writeProxyEnv persists AG_PILOT_APP_PATH"
        )

        // 35. Deeply nested subagent hierarchy flattening & cycle safety (H1)
        let sRootA = SessionSummary(id: "root-a", title: "Root A", stepCount: 1, lastModifiedTime: nowDate, status: "IDLE")
        let sChildB = SessionSummary(id: "child-b", title: "Child B", stepCount: 1, lastModifiedTime: nowDate.addingTimeInterval(-5), status: "IDLE", parentConversationId: "root-a", rootConversationId: "root-a", nestingDepth: 1)
        let sGrandC = SessionSummary(id: "grand-c", title: "Grandchild C", stepCount: 1, lastModifiedTime: nowDate.addingTimeInterval(-10), status: "RUNNING", parentConversationId: "child-b", rootConversationId: nil, nestingDepth: 1)
        let sCycleX = SessionSummary(id: "cyc-x", title: "Cycle X", stepCount: 1, lastModifiedTime: nowDate.addingTimeInterval(-20), status: "IDLE", parentConversationId: "cyc-y", rootConversationId: nil, nestingDepth: 1)
        let sCycleY = SessionSummary(id: "cyc-y", title: "Cycle Y", stepCount: 1, lastModifiedTime: nowDate.addingTimeInterval(-30), status: "IDLE", parentConversationId: "cyc-x", rootConversationId: nil, nestingDepth: 1)
        let orderedHier = LanguageServerClient.orderSessionsHierarchically([sGrandC, sCycleY, sRootA, sCycleX, sChildB])
        let orderedIds = orderedHier.map(\.id)
        let grandOrdered = orderedHier.first(where: { $0.id == "grand-c" })
        check(
            orderedHier.count == 5
                && Array(orderedIds.prefix(3)) == ["root-a", "child-b", "grand-c"]
                && grandOrdered?.nestingDepth == 2,
            "LanguageServerClient.orderSessionsHierarchically preserves depth>=2 subagents and cycles without dropping"
        )

        // 36. LocalSessionIndexReader 3-column legacy SQLite schema fallback (M3)
        let legacyDBRoot = tempUpdatesRoot.appendingPathComponent("legacy-sql-db", isDirectory: true)
        try? FileManager.default.createDirectory(at: legacyDBRoot, withIntermediateDirectories: true)
        let legacyDBURL = legacyDBRoot.appendingPathComponent("conversation_summaries.db")
        var legacyDb: OpaquePointer?
        if sqlite3_open(legacyDBURL.path, &legacyDb) == SQLITE_OK, let legacyDb {
            sqlite3_exec(legacyDb, "CREATE TABLE conversation_summaries (conversation_id text PRIMARY KEY, title text, workspace_uris text);", nil, nil, nil)
            sqlite3_exec(legacyDb, "INSERT INTO conversation_summaries VALUES ('33333333-3333-3333-3333-333333333333', 'Legacy 3-Col Session', '[\"file:///Users/dev/legacy-proj\"]');", nil, nil, nil)
            sqlite3_close(legacyDb)
        }
        let legacyMeta = LocalSessionIndexReader.loadMetadata(roots: [(legacyDBRoot, .desktop)])
        let legacyEntry = legacyMeta["33333333-3333-3333-3333-333333333333"]
        check(
            legacyEntry?.title == "Legacy 3-Col Session" && legacyEntry?.workspaceName == "legacy-proj",
            "LocalSessionIndexReader falls back cleanly on 3-column conversation_summaries schema"
        )

        // 37. PricingCatalog bundled >200K fallback & combined phases+tiers expansion (M5)
        let bundledNoTiersURL = tempUpdatesRoot.appendingPathComponent("bundled-no-tiers.json")
        let bundledComboJSON = """
        {
          "schemaVersion": 1,
          "pricing": {
            "gemini-3.1-pro": { "input": 2.00, "cache": 0.20, "output": 12.00 },
            "combo-model": {
              "input": 1.00,
              "cache": 0.10,
              "output": 5.00,
              "phases": [
                { "from": "2026-01-01", "until": "2026-12-01T00:00:00Z", "input": 2.00, "cache": 0.20, "output": 10.00 },
                { "from": "2026-12-01", "input": 4.00, "cache": 0.40, "output": 20.00 }
              ],
              "tiers": [
                { "maxPromptTokens": 200000 },
                { "minPromptTokens": 200001, "input": 8.00, "cache": 0.80, "output": 40.00 }
              ]
            }
          }
        }
        """.data(using: .utf8)!
        try? bundledComboJSON.write(to: bundledNoTiersURL)
        let bundledSrc = PricingCatalog.ResolvedPricingSource.load(
            customPricingURL: nil,
            syncedCatalogURL: nil,
            bundledCatalogURL: bundledNoTiersURL,
            modelCatalog: [:]
        )
        let bundledOver200k = PricingCatalog.estimateCostAndSavingsUSD(
            model: "gemini-3.1-pro",
            inputTokens: 250_000,
            cacheReadTokens: 0,
            outputTokens: 0,
            dateKey: "2026-11-26",
            source: bundledSrc
        ).costUSD
        let comboPhase1Low = PricingCatalog.estimateCostAndSavingsUSD(
            model: "combo-model",
            inputTokens: 100_000,
            cacheReadTokens: 0,
            outputTokens: 0,
            dateKey: "2026-11-15",
            source: bundledSrc
        ).costUSD
        let comboPhase2Low = PricingCatalog.estimateCostAndSavingsUSD(
            model: "combo-model",
            inputTokens: 100_000,
            cacheReadTokens: 0,
            outputTokens: 0,
            dateKey: "2026-12-05",
            source: bundledSrc
        ).costUSD
        let comboPhase2High = PricingCatalog.estimateCostAndSavingsUSD(
            model: "combo-model",
            inputTokens: 250_000,
            cacheReadTokens: 0,
            outputTokens: 0,
            dateKey: "2026-12-05",
            source: bundledSrc
        ).costUSD
        check(
            abs(bundledOver200k - 1.0) < 0.001
                && abs(comboPhase1Low - 0.2) < 0.001
                && abs(comboPhase2Low - 0.4) < 0.001
                && abs(comboPhase2High - 2.0) < 0.001,
            "PricingCatalog preserves >200K tiers for bundled entries and combines phases + tiers"
        )

        // 38. Localization coverage for Running & Connected across all 4 languages (M6)
        check(
            L10n.t("运行中", "Running", .zhHant) == "執行中"
                && L10n.t("运行中", "Running", .ru) == "Активно"
                && L10n.t("已连接", "Connected", .zhHant) == "已連線"
                && L10n.t("已连接", "Connected", .ru) == "Подключён",
            "L10n resolves Running and Connected in zh-Hant and ru"
        )

        // 39. PricingCatalog >200K tiered premium breakdown
        let tierBreak = PricingCatalog.estimateCostBreakdownUSD(
            model: "gemini-3.1-pro",
            inputTokens: 250_000,
            cacheReadTokens: 0,
            outputTokens: 0,
            dateKey: "2026-11-28",
            source: .empty,
            promptTokensForTier: 250_000
        )
        let baseBreak = PricingCatalog.estimateCostBreakdownUSD(
            model: "gemini-3.1-pro",
            inputTokens: 150_000,
            cacheReadTokens: 0,
            outputTokens: 0,
            dateKey: "2026-11-28",
            source: .empty,
            promptTokensForTier: 150_000
        )
        let flatBreak = PricingCatalog.estimateCostBreakdownUSD(
            model: "gemini-4-neon",
            inputTokens: 250_000,
            cacheReadTokens: 0,
            outputTokens: 0,
            dateKey: "2026-11-28",
            source: .empty,
            promptTokensForTier: 250_000
        )
        check(
            abs(tierBreak.over200kPremiumUSD - 0.50) < 0.001
                && abs(baseBreak.over200kPremiumUSD) < 0.0001
                && abs(flatBreak.over200kPremiumUSD) < 0.0001,
            "PricingCatalog computes >200K tiered premium accurately without false positives on flat models"
        )

        // 40. TranscriptScanner aggregates over200k metrics & cache savings
        let scanTmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("pilot-scan-200k-\(UUID().uuidString)", isDirectory: true)
        let brainSessDir = scanTmpDir.appendingPathComponent("brain/sess-200k/.system_generated/logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: brainSessDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scanTmpDir) }
        let isoNow = ISO8601DateFormatter()
        isoNow.formatOptions = [.withInternetDateTime]
        let nowDateStr = isoNow.string(from: Date())
        let line1 = "{\"step_index\":1,\"type\":\"PLANNER_RESPONSE\",\"created_at\":\"\(nowDateStr)\",\"model\":\"gemini-3.1-pro\",\"input_tokens\":100000,\"cache_read_tokens\":150000,\"output_tokens\":1000}\n"
        try? Data(line1.utf8).write(to: brainSessDir.appendingPathComponent("transcript.jsonl"))
        let scannedSnap = TranscriptScanner.scan(
            brainDir: scanTmpDir.appendingPathComponent("brain"),
            cacheURL: scanTmpDir.appendingPathComponent("usage_cache.json"),
            customPricingURL: nil
        )
        let allTot = scannedSnap.totalsByPeriod[.all]
        check(
            (allTot?.over200kRequestCount ?? 0) == 1
                && (allTot?.over200kTokens ?? 0) == 251_000
                && (allTot?.over200kPremiumUSD ?? 0) > 0.1
                && (allTot?.cacheSavingsUSD ?? 0) > 0.1,
            "TranscriptScanner aggregates over200k counts, tokens, premium USD, and cache savings"
        )

        // 41. QuotaRecoveryEvaluator state machine & cooldown
        let lowPool = QuotaPoolGroup(
            id: "pool1",
            title: "Gemini Pro",
            remainingFraction: 0.15,
            resetTime: nil,
            models: [],
            buckets: [QuotaWindowBucket(id: "b1", windowKind: .fiveHour, displayName: "5h", remainingFraction: 0.15, resetTime: nil, resetTimeISO: nil, description: nil)]
        )
        let highPool = QuotaPoolGroup(
            id: "pool1",
            title: "Gemini Pro",
            remainingFraction: 0.95,
            resetTime: nil,
            models: [],
            buckets: [QuotaWindowBucket(id: "b1", windowKind: .fiveHour, displayName: "5h", remainingFraction: 0.95, resetTime: nil, resetTimeISO: nil, description: nil)]
        )
        let quotaT0 = Date(timeIntervalSince1970: 1_700_000_000)
        let step1 = QuotaRecoveryEvaluator.evaluate(previous: [:], pools: [lowPool], now: quotaT0)
        let step2 = QuotaRecoveryEvaluator.evaluate(previous: step1.nextState, pools: [highPool], now: quotaT0.addingTimeInterval(60))
        let step3 = QuotaRecoveryEvaluator.evaluate(previous: step2.nextState, pools: [lowPool], now: quotaT0.addingTimeInterval(120))
        let step4 = QuotaRecoveryEvaluator.evaluate(previous: step3.nextState, pools: [highPool], now: quotaT0.addingTimeInterval(180))
        let step5 = QuotaRecoveryEvaluator.evaluate(previous: step4.nextState, pools: [highPool], now: quotaT0.addingTimeInterval(900))
        check(
            step1.events.isEmpty
                && step2.events.count == 1
                && step2.events[0].remainingPercent == 95
                && step4.events.isEmpty
                && step5.events.isEmpty
                && SystemNotificationService.taskFinishedDedupKey(conversationId: "AbC", title: "x")
                    == SystemNotificationService.taskFinishedDedupKey(conversationId: "abc", title: "y"),
            "QuotaRecoveryEvaluator clears low state during cooldown and taskFinishedDedupKey unifies completion/error"
        )

        // 42. PilotHookProcessor stdin parsing & PreToolUse safety gate
        let stopOkData = Data("{\"conversationId\":\"c1\",\"workspacePaths\":[\"/tmp/my-repo\"],\"terminationReason\":\"NO_TOOL_CALL\",\"fullyIdle\":true,\"continuationActive\":false}".utf8)
        let stopCancelData = Data("{\"conversationId\":\"c1\",\"terminationReason\":\"USER_CANCELED\",\"fullyIdle\":true}".utf8)
        let stopErrData = Data("{\"conversationId\":\"c2\",\"terminationReason\":\"ERROR\",\"error\":\"timeout\",\"fullyIdle\":true}".utf8)
        let askData = Data("{\"conversationId\":\"c3\",\"toolCall\":{\"name\":\"ask_question\",\"args\":{\"questions\":[{\"question\":\"Proceed?\"}]}}}".utf8)
        let cmdData = Data("{\"conversationId\":\"c4\",\"toolCall\":{\"name\":\"run_command\",\"args\":{\"CommandLine\":\"rm -rf /\"}}}".utf8)
        let rStopOk = PilotHookProcessor.parseHookStdin(stopOkData, mode: .stop)
        let rStopCancel = PilotHookProcessor.parseHookStdin(stopCancelData, mode: .stop)
        let rStopErr = PilotHookProcessor.parseHookStdin(stopErrData, mode: .stop)
        let rAsk = PilotHookProcessor.parseHookStdin(askData, mode: .preTool)
        let rCmd = PilotHookProcessor.parseHookStdin(cmdData, mode: .preTool)
        check(
            rStopOk.event?.kind == .taskCompleted && rStopOk.event?.workspaceName == "my-repo" && rStopOk.stdoutJSON == "{}"
                && rStopCancel.event == nil
                && rStopErr.event?.kind == .taskErrored
                && rAsk.event?.kind == .approvalNeeded && rAsk.stdoutJSON.contains("allow")
                && rCmd.event == nil && rCmd.stdoutJSON == "{}",
            "PilotHookProcessor parses Stop & ask_question hooks and never allows arbitrary run_command"
        )

        // 43. ProxyConfig backward-compatible decoding defaults new guardian toggles to true
        let legacyCfgData = Data("{\"host\":\"127.0.0.1\",\"hookPort\":7890,\"envScheme\":\"http\",\"envPort\":7890}".utf8)
        let decodedLegacyCfg = try? JSONDecoder().decode(ProxyConfig.self, from: legacyCfgData)
        check(
            decodedLegacyCfg?.preventSleepWhileRunning == true
                && decodedLegacyCfg?.notifyOnTaskComplete == true
                && decodedLegacyCfg?.notifyOnApprovalNeeded == true
                && decodedLegacyCfg?.notifyOnQuotaRecovered == true
                && decodedLegacyCfg?.notifyOnlyWhenBackground == true,
            "ProxyConfig decodes legacy JSON with all 5 guardian/notification toggles defaulting to true"
        )

        // 44. McpPluginInstaller deploys valid hooks.json with cleared DYLD_INSERT_LIBRARIES
        let pluginTmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("pilot-plugin-test-\(UUID().uuidString)", isDirectory: true)
        let fakeBundleRes = pluginTmpDir.appendingPathComponent("res", isDirectory: true)
        let fakePluginsRoot = pluginTmpDir.appendingPathComponent("plugins", isDirectory: true)
        try? FileManager.default.createDirectory(at: fakeBundleRes, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pluginTmpDir) }
        try? Data("echo ok".utf8).write(to: fakeBundleRes.appendingPathComponent("antigravity-pilot-mcp"))
        try? Data("<html></html>".utf8).write(to: fakeBundleRes.appendingPathComponent("pilot-mcp-dashboard.html"))
        let testSupport = AppSupport(rootOverride: pluginTmpDir.appendingPathComponent("support"), pluginsRoot: fakePluginsRoot)
        let hookPluginInstaller = McpPluginInstaller(support: testSupport, resourceBaseURL: fakeBundleRes)
        try? hookPluginInstaller.installOrUpdate(appVersion: "0.4.0", language: .en)
        let installedHooksURL = testSupport.mcpPluginDirectory.appendingPathComponent("hooks.json")
        let installedHooksText = (try? String(contentsOf: installedHooksURL, encoding: .utf8)) ?? ""
        check(
            FileManager.default.fileExists(atPath: installedHooksURL.path)
                && installedHooksText.contains("DYLD_INSERT_LIBRARIES=")
                && installedHooksText.contains("ask_question")
                && hookPluginInstaller.status(bundledVersion: "0.4.0") == .installedCurrent(version: "0.4.0"),
            "McpPluginInstaller writes valid hooks.json and verifies status"
        )

        // 45. SystemNotificationService bundle matcher rejects Helper processes & tracks external focus window
        let fakeFocusNow = Date(timeIntervalSince1970: 1_700_000_000)
        SystemNotificationService.markPendingExternalFocus(durationSeconds: 1.5, now: fakeFocusNow)
        check(
            SystemNotificationService.isAntigravityMainBundle(
                bundleIdentifier: "com.google.antigravity.pilot.runtime",
                bundlePath: "/Users/test/Library/Application Support/Antigravity Pilot/Runtime/Antigravity-Pilot.app"
            )
                && SystemNotificationService.isAntigravityMainBundle(
                    bundleIdentifier: "com.google.antigravity",
                    bundlePath: "/Applications/Antigravity.app"
                )
                && !SystemNotificationService.isAntigravityMainBundle(
                    bundleIdentifier: "com.google.antigravity.pilot.runtime.helper",
                    bundlePath: "/Users/test/Library/Application Support/Antigravity Pilot/Runtime/Antigravity-Pilot.app/Contents/Frameworks/Antigravity Helper.app"
                )
                && !SystemNotificationService.isAntigravityMainBundle(
                    bundleIdentifier: "com.takeshikaneshivo.antigravity-pilot.macos",
                    bundlePath: "/Applications/Antigravity Pilot.app"
                )
                && SystemNotificationService.isExternalFocusPending(now: fakeFocusNow.addingTimeInterval(0.5))
                && !SystemNotificationService.isExternalFocusPending(now: fakeFocusNow.addingTimeInterval(2.0)),
            "SystemNotificationService filters helper processes and enforces reopen suppression window"
        )

        // 46. ProxyConfig menu bar quota mode & scope defaults / round-trip
        let legacyQuotaCfg = try? JSONDecoder().decode(ProxyConfig.self, from: legacyCfgData)
        var scopedCfg = ProxyConfig.defaultConfig
        scopedCfg.menuBarQuotaMode = .tightestSelected
        let claude5hKey = QuotaPoolGroup.scopeKey(poolKey: "third-party-claude-gpt", windowKind: .fiveHour)
        let claudeWkKey = QuotaPoolGroup.scopeKey(poolKey: "third-party-claude-gpt", windowKind: .weekly)
        scopedCfg.setMenuBarQuotaKeys([claude5hKey, claudeWkKey, claude5hKey], included: false)
        let encodedScopedData = try? JSONEncoder().encode(scopedCfg)
        let decodedScoped = encodedScopedData.flatMap { try? JSONDecoder().decode(ProxyConfig.self, from: $0) }
        check(
            legacyQuotaCfg?.menuBarQuotaMode == .followActiveSession
                && legacyQuotaCfg?.excludedMenuBarQuotaKeys == []
                && decodedScoped?.menuBarQuotaMode == .tightestSelected
                && decodedScoped?.excludedMenuBarQuotaKeys == [claude5hKey, claudeWkKey].sorted()
                && decodedScoped?.isMenuBarQuotaKeyIncluded(claude5hKey) == false
                && decodedScoped?.isMenuBarQuotaKeyIncluded(QuotaPoolGroup.scopeKey(poolKey: "gemini", windowKind: .fiveHour)) == true,
            "ProxyConfig defaults menuBarQuotaMode/excludedMenuBarQuotaKeys and round-trips quota scope"
        )

        // 47. Stable canonical pool keys & StoredQuotaPoolDescriptor persistence
        let descriptorTmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("pilot-pool-desc-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: descriptorTmpDir) }
        let descriptorURL = descriptorTmpDir.appendingPathComponent("last_known_quota_pools.json")
        let sampleDescriptors = [
            StoredQuotaPoolDescriptor(poolKey: "gemini", title: "Gemini Models", windowKinds: [.fiveHour, .weekly]),
            StoredQuotaPoolDescriptor(poolKey: "third-party-claude-gpt", title: "Claude and GPT models", windowKinds: [.fiveHour, .weekly])
        ]
        StoredQuotaPoolDescriptor.save(sampleDescriptors, to: descriptorURL)
        let loadedDescriptors = StoredQuotaPoolDescriptor.load(from: descriptorURL)
        check(
            QuotaPoolGroup.canonicalPoolKey(title: "Claude and GPT models") == "third-party-claude-gpt"
                && QuotaPoolGroup.canonicalPoolKey(title: "Claude models") == "third-party-claude-gpt"
                && QuotaPoolGroup.canonicalPoolKey(title: "Gemini Models") == "gemini"
                && QuotaPoolGroup.canonicalPoolKey(title: "Gemini 4 Argon") == "gemini-argon"
                && QuotaPoolGroup.canonicalPoolKey(title: "DeepSeek Models") == "pool:deepseek models"
                && loadedDescriptors == sampleDescriptors,
            "QuotaPoolGroup canonicalPoolKey stays stable across renames and StoredQuotaPoolDescriptor persists"
        )

        // 48. MonitorStore.resolveMenuBarQuota scope filtering & follow-active-session resolution
        let testNow = Date(timeIntervalSince1970: 1_750_000_000)
        let geminiPool = QuotaPoolGroup(
            id: "official|0|Gemini Models",
            title: "Gemini Models",
            remainingFraction: 0.80,
            resetTime: testNow.addingTimeInterval(3600 * 48),
            models: [
                ModelQuotaItem(id: "g1", label: "Gemini 4 Neon (High)", modelId: "gemini-4-neon-high", remainingFraction: 1.0, resetTime: nil, resetTimeISO: nil, tagTitle: nil)
            ],
            buckets: [
                QuotaWindowBucket(id: "g-5h", windowKind: .fiveHour, displayName: "5h", remainingFraction: 1.0, resetTime: testNow.addingTimeInterval(3600 * 4), resetTimeISO: nil, description: nil),
                QuotaWindowBucket(id: "g-wk", windowKind: .weekly, displayName: "Weekly", remainingFraction: 0.80, resetTime: testNow.addingTimeInterval(3600 * 48), resetTimeISO: nil, description: nil)
            ]
        )
        let claudePool = QuotaPoolGroup(
            id: "official|1|Claude and GPT models",
            title: "Claude and GPT models",
            remainingFraction: 0.0,
            resetTime: testNow.addingTimeInterval(3600 * 3),
            models: [
                ModelQuotaItem(id: "c1", label: "Claude Opus 5.5 (High)", modelId: "claude-opus-5-5-high", remainingFraction: 0.0, resetTime: nil, resetTimeISO: nil, tagTitle: nil)
            ],
            buckets: [
                QuotaWindowBucket(id: "c-5h", windowKind: .fiveHour, displayName: "5h", remainingFraction: 0.0, resetTime: testNow.addingTimeInterval(3600 * 3), resetTimeISO: nil, description: nil),
                QuotaWindowBucket(id: "c-wk", windowKind: .weekly, displayName: "Weekly", remainingFraction: 0.40, resetTime: testNow.addingTimeInterval(3600 * 72), resetTimeISO: nil, description: nil)
            ]
        )
        let geminiCtx = SessionContextSnapshot(
            cascadeId: "s-gem",
            title: "Gemini Session",
            modelId: "gemini-4-neon-high",
            modelDisplayName: "Gemini 4 Neon (High)",
            inputTokens: 1000,
            cacheReadTokens: 0,
            outputTokens: 100,
            thinkingOutputTokens: 0,
            responseOutputTokens: 100,
            contextLimitTokens: 1_000_000,
            timeToFirstTokenSec: nil,
            streamingDurationSec: nil,
            updatedAt: testNow
        )
        let claudeCtx = SessionContextSnapshot(
            cascadeId: "s-cld",
            title: "Claude Session",
            modelId: "claude-opus-5-5-high",
            modelDisplayName: "Claude Opus 5.5 (High)",
            inputTokens: 1000,
            cacheReadTokens: 0,
            outputTokens: 100,
            thinkingOutputTokens: 0,
            responseOutputTokens: 100,
            contextLimitTokens: 1_000_000,
            timeToFirstTokenSec: nil,
            streamingDurationSec: nil,
            updatedAt: testNow
        )
        let bothPools = [geminiPool, claudePool]
        let geminiWkKey = QuotaPoolGroup.scopeKey(poolKey: "gemini", windowKind: .weekly)
        let gemini5hKey = QuotaPoolGroup.scopeKey(poolKey: "gemini", windowKind: .fiveHour)

        let resTightAll = MonitorStore.resolveMenuBarQuota(pools: bothPools, activeContext: geminiCtx, mode: .tightestSelected, excludedKeys: [])
        let resTightNoClaude = MonitorStore.resolveMenuBarQuota(pools: bothPools, activeContext: nil, mode: .tightestSelected, excludedKeys: [claude5hKey, claudeWkKey])
        let resTightGemini5hOnly = MonitorStore.resolveMenuBarQuota(pools: bothPools, activeContext: nil, mode: .tightestSelected, excludedKeys: [claude5hKey, claudeWkKey, geminiWkKey])
        let resFollowGemini = MonitorStore.resolveMenuBarQuota(pools: bothPools, activeContext: geminiCtx, mode: .followActiveSession, excludedKeys: [])
        let resFollowClaude = MonitorStore.resolveMenuBarQuota(pools: bothPools, activeContext: claudeCtx, mode: .followActiveSession, excludedKeys: [])
        let resFollowClaudeExcluded = MonitorStore.resolveMenuBarQuota(pools: bothPools, activeContext: claudeCtx, mode: .followActiveSession, excludedKeys: [claude5hKey, claudeWkKey])
        let resAllExcluded = MonitorStore.resolveMenuBarQuota(pools: bothPools, activeContext: geminiCtx, mode: .followActiveSession, excludedKeys: [claude5hKey, claudeWkKey, gemini5hKey, geminiWkKey])
        let fallbackPool = QuotaPoolGroup(id: "fb", title: "Fallback Pool", remainingFraction: 0.5, resetTime: nil, models: [], buckets: [])
        let fbUnknownKey = QuotaPoolGroup.scopeKey(poolKey: fallbackPool.stablePoolKey, windowKind: .unknown)
        let resFallbackExcluded = MonitorStore.resolveMenuBarQuota(pools: [fallbackPool], activeContext: nil, mode: .tightestSelected, excludedKeys: [fbUnknownKey])
        let tipActiveSessionZh = MonitorStore.formatMenuBarTooltip(
            isLive: true,
            runningCount: 0,
            contextUsedText: "10.0K",
            contextLimitText: "1.00M",
            modelDisplayName: "Gemini 4 Neon",
            quotaTitle: "Gemini Models",
            quotaWindowKind: .weekly,
            quotaRemainingPercent: 80,
            quotaResetText: "2天后重置",
            quotaMatchedActiveSession: true,
            lang: .zhHans
        )
        check(
            resTightAll?.poolKey == "third-party-claude-gpt" && resTightAll?.remainingPercent == 0 && resTightAll?.matchedActiveSession == false
                && resTightNoClaude?.poolKey == "gemini" && resTightNoClaude?.windowKind == .weekly && resTightNoClaude?.remainingPercent == 80
                && resTightGemini5hOnly?.poolKey == "gemini" && resTightGemini5hOnly?.windowKind == .fiveHour && resTightGemini5hOnly?.remainingPercent == 100
                && resFollowGemini?.poolKey == "gemini" && resFollowGemini?.windowKind == .weekly && resFollowGemini?.remainingPercent == 80 && resFollowGemini?.matchedActiveSession == true
                && resFollowClaude?.poolKey == "third-party-claude-gpt" && resFollowClaude?.windowKind == .fiveHour && resFollowClaude?.remainingPercent == 0 && resFollowClaude?.matchedActiveSession == true
                && resFollowClaudeExcluded?.poolKey == "gemini" && resFollowClaudeExcluded?.remainingPercent == 80 && resFollowClaudeExcluded?.matchedActiveSession == false
                && resAllExcluded == nil
                && resFallbackExcluded == nil
                && tipActiveSessionZh.contains("当前会话配额：Gemini Models · 每周 80%"),
            "MonitorStore.resolveMenuBarQuota enforces pool/window scope, follows active session model, and formats tooltip"
        )

        // 49. Pilot & Antigravity update notification per-version deduplication & skip check
        check(
            SystemNotificationService.shouldNotifyVersionUpdate(version: "0.2.3", skippedVersion: nil, lastNotifiedVersion: nil)
                && SystemNotificationService.shouldNotifyVersionUpdate(version: "0.2.3", skippedVersion: "0.2.2", lastNotifiedVersion: "0.2.2")
                && !SystemNotificationService.shouldNotifyVersionUpdate(version: "0.2.3", skippedVersion: nil, lastNotifiedVersion: "0.2.3")
                && !SystemNotificationService.shouldNotifyVersionUpdate(version: "0.2.3", skippedVersion: "0.2.3", lastNotifiedVersion: nil)
                && !SystemNotificationService.shouldNotifyVersionUpdate(version: "  ", skippedVersion: nil, lastNotifiedVersion: nil),
            "SystemNotificationService notifies once per new Pilot/Antigravity version and respects skipped versions"
        )

        // 50. UpdateCheckPolicy cooldown, 15m silent-failure retry cap & proxy recovery catch-up
        let policyNow = Date(timeIntervalSince1970: 1_760_000_000)
        check(
            UpdateCheckPolicy.shouldRunSilentCheck(
                now: policyNow,
                lastSuccessAt: nil,
                lastAttemptAt: nil,
                lastAttemptFailed: false,
                consecutiveFailures: 0,
                successIntervalSeconds: UpdateCheckPolicy.pilotIntervalSeconds
            )
                && !UpdateCheckPolicy.shouldRunSilentCheck(
                    now: policyNow,
                    lastSuccessAt: policyNow.addingTimeInterval(-2 * 3600),
                    lastAttemptAt: policyNow.addingTimeInterval(-2 * 3600),
                    lastAttemptFailed: false,
                    consecutiveFailures: 0,
                    successIntervalSeconds: UpdateCheckPolicy.pilotIntervalSeconds,
                    forceRetryOnRecovery: true
                )
                && UpdateCheckPolicy.shouldRunSilentCheck(
                    now: policyNow,
                    lastSuccessAt: policyNow.addingTimeInterval(-6 * 3600 - 1),
                    lastAttemptAt: policyNow.addingTimeInterval(-6 * 3600 - 1),
                    lastAttemptFailed: false,
                    consecutiveFailures: 0,
                    successIntervalSeconds: UpdateCheckPolicy.pilotIntervalSeconds
                )
                && !UpdateCheckPolicy.shouldRunSilentCheck(
                    now: policyNow,
                    lastSuccessAt: nil,
                    lastAttemptAt: policyNow.addingTimeInterval(-5 * 60),
                    lastAttemptFailed: true,
                    consecutiveFailures: 1,
                    successIntervalSeconds: UpdateCheckPolicy.pilotIntervalSeconds
                )
                && UpdateCheckPolicy.shouldRunSilentCheck(
                    now: policyNow,
                    lastSuccessAt: nil,
                    lastAttemptAt: policyNow.addingTimeInterval(-15 * 60 - 1),
                    lastAttemptFailed: true,
                    consecutiveFailures: 1,
                    successIntervalSeconds: UpdateCheckPolicy.pilotIntervalSeconds
                )
                && UpdateCheckPolicy.shouldRunSilentCheck(
                    now: policyNow,
                    lastSuccessAt: nil,
                    lastAttemptAt: policyNow.addingTimeInterval(-30),
                    lastAttemptFailed: true,
                    consecutiveFailures: 1,
                    successIntervalSeconds: UpdateCheckPolicy.pilotIntervalSeconds,
                    forceRetryOnRecovery: true
                )
                && !UpdateCheckPolicy.shouldRunSilentCheck(
                    now: policyNow,
                    lastSuccessAt: nil,
                    lastAttemptAt: policyNow.addingTimeInterval(-20 * 60),
                    lastAttemptFailed: true,
                    consecutiveFailures: 3,
                    successIntervalSeconds: UpdateCheckPolicy.pilotIntervalSeconds
                )
                && UpdateCheckPolicy.shouldRunSilentCheck(
                    now: policyNow,
                    lastSuccessAt: nil,
                    lastAttemptAt: policyNow.addingTimeInterval(-6 * 3600 - 1),
                    lastAttemptFailed: true,
                    consecutiveFailures: 3,
                    successIntervalSeconds: UpdateCheckPolicy.pilotIntervalSeconds
                )
                && UpdateCheckPolicy.shouldScheduleRetry(consecutiveFailures: 3)
                && !UpdateCheckPolicy.shouldScheduleRetry(consecutiveFailures: 4),
            "UpdateCheckPolicy enforces 6h cooldown, 15m failure retries capped at 3, and recovery catch-up"
        )

        // 28. ProxyConfig signingMode backward compatibility & isolated SigningIdentityManager provisioning
        let legacyConfigJSON = """
        {
          "host": "127.0.0.1",
          "hookPort": 7890,
          "envScheme": "http",
          "envPort": 7890
        }
        """
        let decodedLegacySigningCfg = try? JSONDecoder().decode(ProxyConfig.self, from: Data(legacyConfigJSON.utf8))
        var roundTripSigningCfg = ProxyConfig.defaultConfig
        roundTripSigningCfg.signingMode = .localSelfSigned
        let encodedSigningData = try? JSONEncoder().encode(roundTripSigningCfg)
        let decodedSigningCfg = encodedSigningData.flatMap { try? JSONDecoder().decode(ProxyConfig.self, from: $0) }
        check(
            decodedLegacySigningCfg?.signingMode == .adHoc && decodedSigningCfg?.signingMode == .localSelfSigned,
            "ProxyConfig defaults missing signingMode to .adHoc and round-trips .localSelfSigned"
        )

        let tempSigningRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("ag-pilot-signing-smoke-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempSigningRoot) }
        let tempSigningSupport = AppSupport(rootOverride: tempSigningRoot)
        let signingMgr = SigningIdentityManager(support: tempSigningSupport)
        do {
            let initialSigningStatus = signingMgr.inspectStatus()
            let created = try signingMgr.createLocalKeychainAndCertificate()
            let afterCreateStatus = signingMgr.inspectStatus()
            let keychainExistedBeforeRemove = FileManager.default.fileExists(atPath: tempSigningSupport.signingKeychainURL.path)
            let passAttrs = try? FileManager.default.attributesOfItem(atPath: tempSigningSupport.signingPassphraseURL.path)
            let passMode = (passAttrs?[.posixPermissions] as? NSNumber)?.intValue ?? 0
            let envTestURL = tempSigningRoot.appendingPathComponent("proxy.env")
            try RuntimeBuilder.writeProxyEnv(
                config: roundTripSigningCfg,
                to: envTestURL,
                sourceVersion: "1.0.0",
                signingIdentitySHA1: created.sha1
            )
            let readSigningSHA = RuntimeBuilder.readEnvValue(key: "AG_SIGNING_IDENTITY_SHA1", from: envTestURL)
            try signingMgr.removeLocalSigner()
            let afterRemoveStatus = signingMgr.inspectStatus()
            check(
                initialSigningStatus == .notProvisioned
                    && created.sha1.count == 40
                    && keychainExistedBeforeRemove
                    && !FileManager.default.fileExists(atPath: tempSigningSupport.signingKeychainURL.path)
                    && passMode == 0o600
                    && afterCreateStatus == .untrusted(sha1: created.sha1)
                    && readSigningSHA == created.sha1
                    && afterRemoveStatus == .notProvisioned,
                "SigningIdentityManager generates isolated cert/keychain (0600 pass), writes AG_SIGNING_IDENTITY_SHA1, and cleans up"
            )
        } catch {
            check(false, "SigningIdentityManager isolated smoke test failed: \(error.localizedDescription)")
        }

        // 51. TranscriptScanner v5 (tool_calls, hourOfDay, Gemini CLI JSON, UsageSourceFilter, 5h/weekly slicing, QuotaValueEstimate)
        let v5TmpRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("pilot-v5-scan-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: v5TmpRoot) }
        let v5DesktopBrain = v5TmpRoot.appendingPathComponent("desktop/brain/sess-desk/.system_generated/logs", isDirectory: true)
        let v5CliBrain = v5TmpRoot.appendingPathComponent("cli/brain/sess-cli/.system_generated/logs", isDirectory: true)
        let v5GemChats = v5TmpRoot.appendingPathComponent("gemcli/tmp/proj-a/chats", isDirectory: true)
        try? FileManager.default.createDirectory(at: v5DesktopBrain, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: v5CliBrain, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: v5GemChats, withIntermediateDirectories: true)

        let v5Now = Date()
        let v5Iso = ISO8601DateFormatter()
        v5Iso.formatOptions = [.withInternetDateTime]
        let tRecent = v5Now.addingTimeInterval(-3600)       // 1h ago (inside 5h and weekly)
        let tOlder = v5Now.addingTimeInterval(-48 * 3600)   // 48h ago (inside weekly, outside 5h)
        let tRecentISO = v5Iso.string(from: tRecent)
        let tOlderISO = v5Iso.string(from: tOlder)
        let expectedRecentHour = Calendar.current.component(.hour, from: tRecent)

        let deskLines = [
            "{\"step_index\":1,\"type\":\"PLANNER_RESPONSE\",\"created_at\":\"\(tRecentISO)\",\"model\":\"gemini-4-neon\",\"input_tokens\":10000,\"cache_read_tokens\":5000,\"output_tokens\":1000,\"tool_calls\":[{\"name\":\"run_command\"},{\"function\":{\"name\":\"read_file\"}}]}",
            "{\"step_index\":2,\"type\":\"PLANNER_RESPONSE\",\"created_at\":\"\(tRecentISO)\",\"model\":\"gemini-4-neon\",\"input_tokens\":8000,\"cache_read_tokens\":2000,\"output_tokens\":500,\"tool_calls\":[\"grep_search\"]}",
            "{\"step_index\":3,\"type\":\"PLANNER_RESPONSE\",\"created_at\":\"\(tOlderISO)\",\"model\":\"claude-opus-5-5-high\",\"input_tokens\":20000,\"cache_read_tokens\":10000,\"output_tokens\":2000,\"tool_calls\":123}"
        ].joined(separator: "\n") + "\n"
        try? Data(deskLines.utf8).write(to: v5DesktopBrain.appendingPathComponent("transcript.jsonl"))

        let cliLines = "{\"step_index\":1,\"type\":\"PLANNER_RESPONSE\",\"created_at\":\"\(tRecentISO)\",\"model\":\"gemini-4-neon\",\"input_tokens\":4000,\"cache_read_tokens\":1000,\"output_tokens\":400}\n"
        try? Data(cliLines.utf8).write(to: v5CliBrain.appendingPathComponent("transcript.jsonl"))

        let gemSessionJSON = """
        {
          "sessionId": "gem-sess-1",
          "messages": [
            {
              "id": "m1",
              "timestamp": "\(tRecentISO)",
              "type": "gemini",
              "model": "gemini-2.5-pro",
              "tokens": { "input": 5000, "cached": 2000, "output": 500, "thoughts": 100 },
              "toolCalls": [{ "name": "shell" }]
            }
          ]
        }
        """
        try? Data(gemSessionJSON.utf8).write(to: v5GemChats.appendingPathComponent("session-gem1.json"))

        let v5CacheURL = v5TmpRoot.appendingPathComponent("usage_cache.json")
        let v5Roots = [
            TranscriptScanner.ArchiveRoot(
                brainDir: v5TmpRoot.appendingPathComponent("desktop/brain", isDirectory: true),
                rootDir: v5TmpRoot.appendingPathComponent("desktop", isDirectory: true),
                source: .desktop
            ),
            TranscriptScanner.ArchiveRoot(
                brainDir: v5TmpRoot.appendingPathComponent("cli/brain", isDirectory: true),
                rootDir: v5TmpRoot.appendingPathComponent("cli", isDirectory: true),
                source: .cli
            ),
            TranscriptScanner.ArchiveRoot(
                brainDir: v5TmpRoot.appendingPathComponent("gemcli/brain", isDirectory: true),
                rootDir: v5TmpRoot.appendingPathComponent("gemcli", isDirectory: true),
                source: .geminiCLI
            )
        ]
        let v5Snap = TranscriptScanner.scanMultiSource(
            roots: v5Roots,
            cacheURL: v5CacheURL,
            pricingSource: .empty,
            liveSessions: []
        )
        let cacheVersion = (try? JSONSerialization.jsonObject(with: Data(contentsOf: v5CacheURL)) as? [String: Any])?["version"] as? Int
        let toolNames = Set((v5Snap.toolSummariesByPeriod[.all] ?? []).map(\.toolName))
        let deskOnlySnap = v5Snap.filtered(by: .desktop)
        let cliOnlySnap = v5Snap.filtered(by: .cli)
        let gemOnlySnap = v5Snap.filtered(by: .geminiCLI)
        let win5hSnap = v5Snap.quotaWindowSummary(start: v5Now.addingTimeInterval(-5 * 3600), end: v5Now, source: .desktop)
        let winWkSnap = v5Snap.quotaWindowSummary(start: v5Now.addingTimeInterval(-7 * 86400), end: v5Now, source: .desktop)

        let estPoolInsuff = QuotaPoolGroup(
            id: "est-insuff",
            title: "Gemini Models",
            remainingFraction: 0.97,
            resetTime: v5Now.addingTimeInterval(3600),
            models: [ModelQuotaItem(id: "m1", label: "Gemini 4 Neon", modelId: "gemini-4-neon", remainingFraction: 0.97, resetTime: nil, resetTimeISO: nil, tagTitle: nil)],
            buckets: [
                QuotaWindowBucket(id: "b-insuff", windowKind: .fiveHour, displayName: "5h", remainingFraction: 0.97, resetTime: v5Now.addingTimeInterval(3600), resetTimeISO: nil, description: nil),
                QuotaWindowBucket(id: "b-rough", windowKind: .weekly, displayName: "Weekly", remainingFraction: 0.90, resetTime: v5Now.addingTimeInterval(3600 * 24), resetTimeISO: nil, description: nil)
            ]
        )
        let estPoolNormal = QuotaPoolGroup(
            id: "est-norm",
            title: "Claude and GPT models",
            remainingFraction: 0.70,
            resetTime: v5Now.addingTimeInterval(3600 * 24),
            models: [ModelQuotaItem(id: "m2", label: "Claude Opus", modelId: "claude-opus-5-5-high", remainingFraction: 0.70, resetTime: nil, resetTimeISO: nil, tagTitle: nil)],
            buckets: [
                QuotaWindowBucket(id: "b-norm", windowKind: .weekly, displayName: "Weekly", remainingFraction: 0.70, resetTime: v5Now.addingTimeInterval(3600 * 24), resetTimeISO: nil, description: nil)
            ]
        )
        let quotaEstimates = v5Snap.estimateQuotaValues(pools: [estPoolInsuff, estPoolNormal], source: .all, now: v5Now)
        let estInsuffItem = quotaEstimates.first(where: { $0.id.contains("b-insuff") })
        let estRoughItem = quotaEstimates.first(where: { $0.id.contains("b-rough") })
        let estNormItem = quotaEstimates.first(where: { $0.id.contains("b-norm") })

        check(
            cacheVersion == 5
                && v5Snap.desktopArchiveCount == 1
                && v5Snap.cliArchiveCount == 1
                && v5Snap.geminiCLIArchiveCount == 1
                && toolNames.contains("run_command")
                && toolNames.contains("read_file")
                && toolNames.contains("grep_search")
                && toolNames.contains("shell")
                && (v5Snap.hourlyBucketsByPeriod[.all]?.contains(where: { $0.hour == expectedRecentHour && $0.requestCount >= 3 }) ?? false)
                && (deskOnlySnap.totalsByPeriod[.all]?.requestCount ?? 0) == 3
                && (cliOnlySnap.totalsByPeriod[.all]?.requestCount ?? 0) == 1
                && (gemOnlySnap.totalsByPeriod[.all]?.requestCount ?? 0) == 1
                && (win5hSnap.totalsByPeriod[.all]?.requestCount ?? 0) == 2
                && (winWkSnap.totalsByPeriod[.all]?.requestCount ?? 0) == 3
                && estInsuffItem?.confidence == .insufficientSample && estInsuffItem?.projectedFullCostUSD == nil
                && estRoughItem?.confidence == .roughEstimate && estRoughItem?.projectedFullCostUSD != nil
                && estNormItem?.confidence == .normal && estNormItem?.projectedFullCostUSD != nil,
            "TranscriptScanner v5 parses tool_calls, hourOfDay, Gemini CLI JSON, filters sources, slices 5h/weekly windows, and enforces QuotaValueEstimate confidence guards"
        )

        // 52. PrivacyMasker deterministic masking & notification subtitle masking
        let maskedEmail = PrivacyMasker.maskEmail("alice.smith@gmail.com")
        let maskedName = PrivacyMasker.maskName("Jane Doe")
        let maskedProj1 = PrivacyMasker.maskProject("secret-repo")
        let maskedProj2 = PrivacyMasker.maskProject("secret-repo")
        let maskedSess = PrivacyMasker.maskSessionTitle("Fix Production Auth")
        let maskedPath = PrivacyMasker.maskPath("/Users/alice/dev/secret-repo")
        let maskedDiag = PrivacyMasker.maskDiagnosticText(
            "User alice.smith@gmail.com opened /Users/alice/dev/repo",
            email: "alice.smith@gmail.com",
            homePath: "/Users/alice"
        )
        let maskedNotifSub = SystemNotificationService.resolvedHighContextSubtitle(title: "Fix Production Auth", privacyMaskEnabled: true)
        check(
            maskedEmail == "a***@g***.com"
                && maskedName == "J*** D***"
                && maskedProj1 == maskedProj2 && maskedProj1.hasPrefix("Project-") && !maskedProj1.contains("secret")
                && maskedSess.hasPrefix("Session-") && !maskedSess.contains("Production")
                && maskedNotifSub == maskedSess
                && !maskedPath.contains("/Users/alice")
                && !maskedDiag.contains("alice.smith@gmail.com")
                && !maskedDiag.contains("/Users/alice"),
            "PrivacyMasker deterministically masks emails, names, projects, paths, session titles, and diagnostic text"
        )

        // 53. StorageMaintenanceService allowlist scan, moveToTrash + restoreFromTrash, backup/restore, redacted diagnostics
        let storageTmpRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("pilot-storage-smoke-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: storageTmpRoot) }
        let maintSupportRoot = storageTmpRoot.appendingPathComponent("support", isDirectory: true)
        let maintAGSupport = storageTmpRoot.appendingPathComponent("ag-support", isDirectory: true)
        let maintTrashDir = storageTmpRoot.appendingPathComponent("mock-trash", isDirectory: true)
        let maintSupport = AppSupport(rootOverride: maintSupportRoot)
        try? maintSupport.ensureRoot()
        try? FileManager.default.createDirectory(at: maintSupport.updatesDirectory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: maintAGSupport.appendingPathComponent("Cache", isDirectory: true), withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: maintTrashDir, withIntermediateDirectories: true)

        let updSampleURL = maintSupport.updatesDirectory.appendingPathComponent("old.dmg")
        let agCacheFileURL = maintAGSupport.appendingPathComponent("Cache/entry.bin")
        let protectedStateURL = maintAGSupport.appendingPathComponent("state.vscdb")
        try? Data(repeating: 0x41, count: 128).write(to: updSampleURL)
        try? Data(repeating: 0x42, count: 256).write(to: maintSupport.usageCacheURL)
        try? Data(repeating: 0x43, count: 64).write(to: agCacheFileURL)
        try? Data("db".utf8).write(to: protectedStateURL)

        var maintCfg = ProxyConfig.defaultConfig
        maintCfg.hookPort = 8899
        maintCfg.socksUsername = "secretuser"
        try? maintSupport.saveConfig(maintCfg)
        try? Data("{\"pricing\":{}}".utf8).write(to: maintSupport.customPricingURL)

        let scannedCandidates = StorageMaintenanceService.scanAllowlistedItems(
            support: maintSupport,
            antigravityAppSupportDirectory: maintAGSupport,
            lang: .en
        )
        let scannedIDs = Set(scannedCandidates.map(\.id))
        var trashMoveRestoreOK = false
        var protectedBlockedOK = false
        var backupRoundTripOK = false
        var diagnosticsRedactedOK = false

        do {
            let forbiddenCandidate = StorageCleanupCandidate(
                id: maintSupport.configURL.path,
                kind: .pilotUsageCache,
                title: "Config",
                subtitle: "Forbidden",
                url: maintSupport.configURL,
                sizeBytes: 10
            )
            do {
                _ = try StorageMaintenanceService.moveToTrash([forbiddenCandidate], support: maintSupport)
            } catch StorageMaintenanceError.forbiddenCleanupTarget {
                protectedBlockedOK = true
            }

            let cacheTargets = scannedCandidates.filter { $0.url == maintSupport.usageCacheURL || $0.kind == .antigravityElectronCache }
            let createdEntries = try StorageMaintenanceService.moveToTrash(cacheTargets, support: maintSupport) { src in
                let dst = maintTrashDir.appendingPathComponent("\(UUID().uuidString)-\(src.lastPathComponent)")
                try FileManager.default.moveItem(at: src, to: dst)
                return dst
            }
            let removedDuringTrash = !FileManager.default.fileExists(atPath: maintSupport.usageCacheURL.path)
                && !FileManager.default.fileExists(atPath: agCacheFileURL.path)
            let journalAfterTrash = StorageMaintenanceService.loadJournal(support: maintSupport)
            for entry in createdEntries {
                try StorageMaintenanceService.restoreFromTrash(entry, support: maintSupport)
            }
            let restoredBack = FileManager.default.fileExists(atPath: maintSupport.usageCacheURL.path)
                && FileManager.default.fileExists(atPath: agCacheFileURL.path)
            let journalAfterRestore = StorageMaintenanceService.loadJournal(support: maintSupport)
            trashMoveRestoreOK = createdEntries.count == 2
                && removedDuringTrash
                && journalAfterTrash.count == 2
                && restoredBack
                && journalAfterRestore.isEmpty

            let backupFileURL = storageTmpRoot.appendingPathComponent("backup.json")
            try StorageMaintenanceService.exportConfigBackup(support: maintSupport, to: backupFileURL)
            let backupRaw = (try? String(contentsOf: backupFileURL, encoding: .utf8)) ?? ""
            let restoredSupportRoot = storageTmpRoot.appendingPathComponent("restored-support", isDirectory: true)
            let restoredSupport = AppSupport(rootOverride: restoredSupportRoot)
            try StorageMaintenanceService.importConfigBackup(from: backupFileURL, support: restoredSupport)
            let reloadedRestoredCfg = try? restoredSupport.loadConfig()
            backupRoundTripOK = reloadedRestoredCfg?.hookPort == 8899
                && reloadedRestoredCfg?.socksUsername == "secretuser"
                && !backupRaw.contains("password")
                && FileManager.default.fileExists(atPath: restoredSupport.customPricingURL.path)

            let diagFileURL = storageTmpRoot.appendingPathComponent("diag.json")
            let rawHome = FileManager.default.homeDirectoryForCurrentUser.path
            let sampleHealth = ProxyHealthReport(
                tcpReachable: true,
                socks5HandshakeOK: true,
                envPortReachable: true,
                internetReachable: true,
                latencyMs: 12,
                level: .healthy,
                summaryTitle: "OK",
                detailMessage: "Connected as alice@example.com from \(rawHome)/Projects",
                checkedAt: Date()
            )
            try StorageMaintenanceService.exportRedactedDiagnostics(
                support: maintSupport,
                config: maintCfg,
                health: sampleHealth,
                privacyMasked: true,
                to: diagFileURL
            )
            let diagRaw = (try? String(contentsOf: diagFileURL, encoding: .utf8)) ?? ""
            diagnosticsRedactedOK = !diagRaw.isEmpty
                && !diagRaw.contains("alice@example.com")
                && (rawHome.isEmpty || !diagRaw.contains(rawHome))
        } catch {
            check(false, "StorageMaintenanceService threw unexpected error: \(error.localizedDescription)")
        }

        check(
            scannedIDs.contains(maintSupport.updatesDirectory.standardizedFileURL.path)
                && scannedIDs.contains(maintSupport.usageCacheURL.standardizedFileURL.path)
                && !scannedIDs.contains(protectedStateURL.standardizedFileURL.path)
                && protectedBlockedOK
                && trashMoveRestoreOK
                && backupRoundTripOK
                && diagnosticsRedactedOK,
            "StorageMaintenanceService scans allowlist only, blocks protected paths, round-trips trash/restore, config backup/restore, and redacted diagnostics"
        )

        // 54. ProactiveAlertEvaluator low-quota & high-context trigger/dedup/reset/cooldown + persistence
        let alertT0 = Date(timeIntervalSince1970: 1_760_000_000)
        let exclKey = QuotaPoolGroup.scopeKey(poolKey: "third-party-claude-gpt", windowKind: .weekly)
        let poolLow = QuotaPoolGroup(
            id: "p-gem",
            title: "Gemini Models",
            remainingFraction: 0.18,
            resetTime: alertT0.addingTimeInterval(3600),
            models: [],
            buckets: [QuotaWindowBucket(id: "g5", windowKind: .fiveHour, displayName: "5h", remainingFraction: 0.18, resetTime: alertT0.addingTimeInterval(3600), resetTimeISO: nil, description: nil)]
        )
        let poolExcluded = QuotaPoolGroup(
            id: "p-cld",
            title: "Claude and GPT models",
            remainingFraction: 0.10,
            resetTime: alertT0.addingTimeInterval(3600),
            models: [],
            buckets: [QuotaWindowBucket(id: "cw", windowKind: .weekly, displayName: "Weekly", remainingFraction: 0.10, resetTime: alertT0.addingTimeInterval(3600), resetTimeISO: nil, description: nil)]
        )
        let poolMid = QuotaPoolGroup(
            id: "p-gem",
            title: "Gemini Models",
            remainingFraction: 0.30,
            resetTime: alertT0.addingTimeInterval(3600),
            models: [],
            buckets: [QuotaWindowBucket(id: "g5", windowKind: .fiveHour, displayName: "5h", remainingFraction: 0.30, resetTime: alertT0.addingTimeInterval(3600), resetTimeISO: nil, description: nil)]
        )
        let poolRecovered = QuotaPoolGroup(
            id: "p-gem",
            title: "Gemini Models",
            remainingFraction: 0.36,
            resetTime: alertT0.addingTimeInterval(3600),
            models: [],
            buckets: [QuotaWindowBucket(id: "g5", windowKind: .fiveHour, displayName: "5h", remainingFraction: 0.36, resetTime: alertT0.addingTimeInterval(3600), resetTimeISO: nil, description: nil)]
        )
        let lq1 = ProactiveAlertEvaluator.evaluateLowQuota(previous: [:], pools: [poolLow, poolExcluded], excludedKeys: [exclKey], now: alertT0)
        let lq2 = ProactiveAlertEvaluator.evaluateLowQuota(previous: lq1.nextState, pools: [poolLow], excludedKeys: [exclKey], now: alertT0.addingTimeInterval(10))
        let lq3 = ProactiveAlertEvaluator.evaluateLowQuota(previous: lq2.nextState, pools: [poolMid], excludedKeys: [exclKey], now: alertT0.addingTimeInterval(60))
        let lq4 = ProactiveAlertEvaluator.evaluateLowQuota(previous: lq3.nextState, pools: [poolLow], excludedKeys: [exclKey], now: alertT0.addingTimeInterval(120))
        let lq5 = ProactiveAlertEvaluator.evaluateLowQuota(previous: lq4.nextState, pools: [poolRecovered], excludedKeys: [exclKey], now: alertT0.addingTimeInterval(300))
        let lq6 = ProactiveAlertEvaluator.evaluateLowQuota(previous: lq5.nextState, pools: [poolLow], excludedKeys: [exclKey], now: alertT0.addingTimeInterval(600))
        let lq7 = ProactiveAlertEvaluator.evaluateLowQuota(previous: lq6.nextState, pools: [poolLow], excludedKeys: [exclKey], now: alertT0.addingTimeInterval(1860))

        let ctx210k = SessionContextSnapshot(
            cascadeId: "sess-hc-1",
            title: "Long Session",
            modelId: "gemini-4-neon",
            modelDisplayName: "Gemini 4 Neon",
            inputTokens: 210_000,
            cacheReadTokens: 0,
            outputTokens: 100,
            thinkingOutputTokens: 0,
            responseOutputTokens: 100,
            contextLimitTokens: 1_000_000,
            timeToFirstTokenSec: nil,
            streamingDurationSec: nil,
            updatedAt: alertT0
        )
        let ctx820k = SessionContextSnapshot(
            cascadeId: "sess-hc-1",
            title: "Long Session",
            modelId: "gemini-4-neon",
            modelDisplayName: "Gemini 4 Neon",
            inputTokens: 820_000,
            cacheReadTokens: 0,
            outputTokens: 100,
            thinkingOutputTokens: 0,
            responseOutputTokens: 100,
            contextLimitTokens: 1_000_000,
            timeToFirstTokenSec: nil,
            streamingDurationSec: nil,
            updatedAt: alertT0
        )
        let ctx200kLimit = SessionContextSnapshot(
            cascadeId: "sess-hc-2",
            title: "200k Limit Session",
            modelId: "claude-opus",
            modelDisplayName: "Claude Opus",
            inputTokens: 200_000,
            cacheReadTokens: 0,
            outputTokens: 100,
            thinkingOutputTokens: 0,
            responseOutputTokens: 100,
            contextLimitTokens: 200_000,
            timeToFirstTokenSec: nil,
            streamingDurationSec: nil,
            updatedAt: alertT0
        )
        let hc1 = ProactiveAlertEvaluator.evaluateHighContext(previous: [:], context: ctx210k, now: alertT0)
        let hc2 = ProactiveAlertEvaluator.evaluateHighContext(previous: hc1.nextState, context: ctx210k, now: alertT0.addingTimeInterval(5))
        let hc3 = ProactiveAlertEvaluator.evaluateHighContext(previous: hc2.nextState, context: ctx820k, now: alertT0.addingTimeInterval(30))
        let hc4 = ProactiveAlertEvaluator.evaluateHighContext(previous: hc3.nextState, context: ctx820k, now: alertT0.addingTimeInterval(60))
        let hc5 = ProactiveAlertEvaluator.evaluateHighContext(previous: hc4.nextState, context: ctx200kLimit, now: alertT0.addingTimeInterval(90))

        let savedAlertState = ProactiveAlertState(lowQuotaBuckets: lq7.nextState, highContextAlerts: hc5.nextState)
        ProactiveAlertEvaluator.saveState(savedAlertState, to: maintSupport.proactiveAlertStateURL)
        let reloadedAlertState = ProactiveAlertEvaluator.loadState(from: maintSupport.proactiveAlertStateURL)

        check(
            lq1.events.count == 1 && lq1.events[0].poolKey == "gemini" && lq1.events[0].remainingPercent == 18
                && lq2.events.isEmpty
                && lq4.events.isEmpty
                && lq6.events.isEmpty
                && lq7.events.count == 1
                && hc1.events.map(\.kind) == [.crossed200k]
                && hc2.events.isEmpty
                && hc3.events.map(\.kind) == [.percent80]
                && hc4.events.isEmpty
                && hc5.events.map(\.kind) == [.percent80]
                && reloadedAlertState == savedAlertState,
            "ProactiveAlertEvaluator enforces low-quota hysteresis/cooldown/excludedKeys, high-context 80%/200K dedup, and state persistence"
        )

        // 55. ProxyConfig v0.2.2 decoding, ProxyProfile switching, redactedHookProxyURL, cliProxyExportCommand
        let v022JSON = Data("{\"host\":\"127.0.0.1\",\"hookPort\":7890,\"envScheme\":\"http\",\"envPort\":7890}".utf8)
        let decodedV022 = try? JSONDecoder().decode(ProxyConfig.self, from: v022JSON)
        let initDefaultCfg = ProxyConfig(host: "127.0.0.1", hookPort: 7890, envScheme: "http", envPort: 7890)
        var profCfg = ProxyConfig.defaultConfig
        profCfg.profiles.append(
            ProxyProfile(
                id: "work",
                name: "Work Proxy",
                host: "10.0.0.2",
                hookPort: 1080,
                envScheme: "socks5",
                envPort: 1080,
                noProxy: "localhost,10.0.0.0/8",
                socksUsername: "alice"
            )
        )
        profCfg.selectProfile(id: "work")
        let cliSnippet = profCfg.cliProxyExportCommand()
        let redactedURL = profCfg.redactedHookProxyURL
        check(
            ProxyConfig.defaultConfig.notifyOnHighContext == false
                && ProxyConfig.defaultConfig.proxyMode == .followSystem
                && initDefaultCfg.notifyOnHighContext == false
                && initDefaultCfg.proxyMode == .followSystem
                && decodedV022?.privacyMaskEnabled == false
                && decodedV022?.notifyOnLowQuota == true
                && decodedV022?.notifyOnHighContext == false
                && decodedV022?.proxyMode == .followSystem
                && decodedV022?.profiles.count == 1
                && decodedV022?.activeProfileId == "default"
                && profCfg.host == "10.0.0.2"
                && profCfg.hookPort == 1080
                && profCfg.envScheme == "socks5"
                && profCfg.socksUsername == "alice"
                && redactedURL == "socks5://alice:***@10.0.0.2:1080"
                && cliSnippet.contains("ALL_PROXY='socks5://alice:<PASSWORD>@10.0.0.2:1080'")
                && !cliSnippet.contains("super-secret"),
            "ProxyConfig defaults proxyMode=.followSystem / notifyOnHighContext=false, decodes v0.2.2 JSON, switches ProxyProfile, and builds safe cliProxyExportCommand"
        )

        // 56. SystemProxyReader.detectShellProxyConflicts on temp ~/.zshrc fixture
        let shellHomeDir = storageTmpRoot.appendingPathComponent("shell-home", isDirectory: true)
        try? FileManager.default.createDirectory(at: shellHomeDir, withIntermediateDirectories: true)
        let zshrcURL = shellHomeDir.appendingPathComponent(".zshrc")
        let zshrcFixture = """
        # export ALL_PROXY=socks5://127.0.0.1:9999
        export PATH="/opt/homebrew/bin:$PATH"
        export HTTP_PROXY=http://127.0.0.1:7890 # inline comment
        https_proxy="http://127.0.0.1:7891"
        """
        try? Data(zshrcFixture.utf8).write(to: zshrcURL)
        let conflicts = SystemProxyReader.detectShellProxyConflicts(homeDir: shellHomeDir)
        check(
            conflicts.count == 2
                && conflicts[0].filePath == zshrcURL.path
                && conflicts[0].lineNumber == 3
                && conflicts[0].variableName == "HTTP_PROXY"
                && conflicts[0].rawValue == "http://127.0.0.1:7890"
                && conflicts[1].lineNumber == 4
                && conflicts[1].variableName == "https_proxy",
            "SystemProxyReader.detectShellProxyConflicts detects active shell proxy exports and skips comments"
        )

        // 57. PilotHookProcessor.parseHookStdin ignores subagent/swarm-worker Stop payloads
        let subagentPayloads: [String] = [
            "{\"conversationId\":\"sub-1\",\"isSubagent\":true,\"terminationReason\":\"NO_TOOL_CALL\",\"fullyIdle\":true}",
            "{\"conversationId\":\"sub-2\",\"is_subagent\":true,\"terminationReason\":\"NO_TOOL_CALL\",\"fullyIdle\":true}",
            "{\"conversationId\":\"sub-3\",\"parentConversationId\":\"root-1\",\"terminationReason\":\"NO_TOOL_CALL\",\"fullyIdle\":true}",
            "{\"conversationId\":\"sub-4\",\"parent_conversation_id\":\"root-1\",\"terminationReason\":\"ERROR\",\"error\":\"boom\",\"fullyIdle\":true}",
            "{\"conversationId\":\"sub-5\",\"nestingDepth\":1,\"terminationReason\":\"NO_TOOL_CALL\",\"fullyIdle\":true}",
            "{\"conversationId\":\"sub-6\",\"nesting_depth\":2,\"terminationReason\":\"NO_TOOL_CALL\",\"fullyIdle\":true}",
            "{\"conversationId\":\"sub-7\",\"agentRole\":\"verifier\",\"terminationReason\":\"NO_TOOL_CALL\",\"fullyIdle\":true}",
            "{\"conversationId\":\"sub-8\",\"agent_role\":\"worker\",\"terminationReason\":\"NO_TOOL_CALL\",\"fullyIdle\":true}",
            "{\"conversationId\":\"sub-9\",\"swarmMember\":\"worker-a\",\"terminationReason\":\"NO_TOOL_CALL\",\"fullyIdle\":true}",
            "{\"conversationId\":\"sub-10\",\"swarm_member\":\"worker-b\",\"terminationReason\":\"NO_TOOL_CALL\",\"fullyIdle\":true}",
            "{\"conversationId\":\"sub-11\",\"workerName\":\"helper-1\",\"terminationReason\":\"NO_TOOL_CALL\",\"fullyIdle\":true}",
            "{\"conversationId\":\"sub-12\",\"worker_name\":\"helper-2\",\"terminationReason\":\"NO_TOOL_CALL\",\"fullyIdle\":true}"
        ]
        let allSubagentStopsIgnored = subagentPayloads.allSatisfy { raw in
            let parsed = PilotHookProcessor.parseHookStdin(Data(raw.utf8), mode: .stop)
            return parsed.event == nil && parsed.stdoutJSON == "{}"
        }
        let selfParentStop = PilotHookProcessor.parseHookStdin(
            Data("{\"conversationId\":\"root-1\",\"parentConversationId\":\"root-1\",\"nestingDepth\":0,\"agentRole\":\" \",\"terminationReason\":\"NO_TOOL_CALL\",\"fullyIdle\":true}".utf8),
            mode: .stop
        )
        check(
            allSubagentStopsIgnored && selfParentStop.event?.kind == .taskCompleted,
            "PilotHookProcessor.parseHookStdin ignores subagent/swarm-worker Stop payloads while allowing root sessions"
        )

        // 58. PilotHookProcessor.shouldSuppressTaskNotification suppresses subagents and parents with active children
        let rootIdleSession = SessionSummary(
            id: "root-conv",
            title: "Coordinator",
            stepCount: 5,
            lastModifiedTime: nil,
            status: "COMPLETED"
        )
        let runningChildByParent = SessionSummary(
            id: "child-conv-1",
            title: "Subagent",
            stepCount: 2,
            lastModifiedTime: nil,
            status: "RUNNING",
            parentConversationId: "root-conv",
            rootConversationId: nil,
            nestingDepth: 1
        )
        let runningWorkerByRoot = SessionSummary(
            id: "worker-conv-2",
            title: "Swarm Worker",
            stepCount: 3,
            lastModifiedTime: nil,
            status: "RUNNING",
            parentConversationId: "mid-conv",
            rootConversationId: "root-conv",
            nestingDepth: 2
        )
        let finishedChild = SessionSummary(
            id: "child-conv-1",
            title: "Subagent",
            stepCount: 2,
            lastModifiedTime: nil,
            status: "COMPLETED",
            parentConversationId: "root-conv",
            rootConversationId: "root-conv",
            nestingDepth: 1
        )
        let offlineMeta: [String: LocalSessionMetadata] = [
            "desktop|offline-sub-1": LocalSessionMetadata(
                cascadeId: "offline-sub-1",
                title: "Offline Sub",
                workspaceName: nil,
                workspacePath: nil,
                clientSource: .desktop,
                parentConversationId: "root-conv",
                nestingDepth: 1,
                agentRole: nil
            ),
            "cli|offline-sub-2": LocalSessionMetadata(
                cascadeId: "offline-sub-2",
                title: "Offline CLI Sub",
                workspaceName: nil,
                workspacePath: nil,
                clientSource: .cli,
                parentConversationId: nil,
                nestingDepth: 1,
                agentRole: "worker"
            ),
            "offline-root": LocalSessionMetadata(
                cascadeId: "offline-root",
                title: "Offline Root",
                workspaceName: nil,
                workspacePath: nil,
                clientSource: .desktop,
                parentConversationId: nil,
                nestingDepth: 0,
                agentRole: nil
            )
        ]
        check(
            PilotHookProcessor.shouldSuppressTaskNotification(
                conversationId: "child-conv-1",
                sessions: [rootIdleSession, finishedChild]
            )
                && PilotHookProcessor.shouldSuppressTaskNotification(
                    conversationId: "OFFLINE-SUB-1",
                    sessions: [],
                    localMetadata: offlineMeta
                )
                && PilotHookProcessor.shouldSuppressTaskNotification(
                    conversationId: "offline-sub-2",
                    sessions: [],
                    localMetadata: offlineMeta
                )
                && !PilotHookProcessor.shouldSuppressTaskNotification(
                    conversationId: "offline-root",
                    sessions: [],
                    localMetadata: offlineMeta
                )
                && PilotHookProcessor.shouldSuppressTaskNotification(
                    conversationId: "ROOT-CONV",
                    sessions: [rootIdleSession, runningChildByParent]
                )
                && PilotHookProcessor.shouldSuppressTaskNotification(
                    conversationId: "root-conv",
                    sessions: [rootIdleSession, runningWorkerByRoot]
                )
                && !PilotHookProcessor.shouldSuppressTaskNotification(
                    conversationId: "root-conv",
                    sessions: [rootIdleSession, finishedChild]
                ),
            "PilotHookProcessor.shouldSuppressTaskNotification suppresses subagents (live & metadata) and parent while children run, allowing parent once children finish"
        )

        // Dual-target Gemini support & Antigravity >= 2.39.0 native TUN-free detection
        check(
            !ProxyTargetApp.isAntigravityNativeNoTunSupported(version: "2.38.9")
                && !ProxyTargetApp.isAntigravityNativeNoTunSupported(version: "1.99.0")
                && !ProxyTargetApp.isAntigravityNativeNoTunSupported(version: "")
                && ProxyTargetApp.isAntigravityNativeNoTunSupported(version: "2.39.0")
                && ProxyTargetApp.isAntigravityNativeNoTunSupported(version: "2.41.3")
                && ProxyTargetApp.isAntigravityNativeNoTunSupported(version: "3.0.0"),
            "ProxyTargetApp.isAntigravityNativeNoTunSupported accurately classifies <2.39.0 vs >=2.39.0"
        )

        var dualTargetCfg = ProxyConfig.defaultConfig
        dualTargetCfg.selectedTargetApp = .gemini
        dualTargetCfg.geminiRuntimeIconStyle = .pilotCat
        let dualEncoded = try? JSONEncoder().encode(dualTargetCfg)
        let dualDecoded = dualEncoded.flatMap { try? JSONDecoder().decode(ProxyConfig.self, from: $0) }
        check(
            decodedLegacyCfg?.selectedTargetApp == .antigravity
                && decodedLegacyCfg?.geminiRuntimeIconStyle == .originalWithBadge
                && dualDecoded?.selectedTargetApp == .gemini
                && dualDecoded?.geminiRuntimeIconStyle == .pilotCat
                && dualDecoded?.iconStyle(for: .gemini) == .pilotCat
                && dualDecoded?.iconStyle(for: .antigravity) == .originalWithBadge,
            "ProxyConfig persists selectedTargetApp & geminiRuntimeIconStyle with backward-compatible defaults"
        )

        let geminiSourceApp = URL(fileURLWithPath: "/Applications/Gemini.app")
        if FileManager.default.fileExists(atPath: geminiSourceApp.path) {
            let gemEntData = RuntimeBuilder.buildMergedEntitlementsData(fromSourceApp: geminiSourceApp)
            let gemEntText = String(data: gemEntData, encoding: .utf8) ?? ""
            let gemIconURL = RuntimeIconComposer.resolveSourceIconURL(sourceApp: geminiSourceApp)
            check(
                !gemEntText.contains("com.apple.application-identifier")
                    && !gemEntText.contains("com.apple.developer.aps-environment")
                    && !gemEntText.contains("keychain-access-groups")
                    && gemEntText.contains("com.apple.security.cs.allow-dyld-environment-variables")
                    && gemEntText.contains("com.apple.security.cs.disable-library-validation")
                    && gemIconURL?.lastPathComponent == "AppIcon.icns",
                "Gemini entitlements strip restricted Apple keys while keeping DYLD keys and resolving AppIcon.icns"
            )
        }

        if let launcherURL = Bundle.main.resourceURL?.appendingPathComponent("AntigravityProxyLauncher"),
           FileManager.default.isExecutableFile(atPath: launcherURL.path) {
            let dryTmp = FileManager.default.temporaryDirectory.appendingPathComponent("pilot-gemini-dry-\(UUID().uuidString)", isDirectory: true)
            let dryContents = dryTmp.appendingPathComponent("Contents", isDirectory: true)
            let dryMacOS = dryContents.appendingPathComponent("MacOS", isDirectory: true)
            let dryRes = dryContents.appendingPathComponent("Resources", isDirectory: true)
            try? FileManager.default.createDirectory(at: dryMacOS, withIntermediateDirectories: true)
            try? FileManager.default.createDirectory(at: dryRes, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: dryTmp) }
            let dryLauncher = dryMacOS.appendingPathComponent("AntigravityProxyLauncher")
            try? FileManager.default.copyItem(at: launcherURL, to: dryLauncher)
            try? RuntimeBuilder.writeProxyEnv(
                config: .defaultConfig,
                to: dryRes.appendingPathComponent("proxy.env"),
                sourceVersion: "1.156.8",
                targetApp: .gemini,
                sourceAppPath: "/Applications/Gemini.app"
            )
            let proc = Process()
            proc.executableURL = dryLauncher
            var env = ProcessInfo.processInfo.environment
            env["AG_PROXY_LAUNCHER_DRY_RUN"] = "1"
            env["AG_PROXY_EXTERNAL_ENV_FILE"] = dryTmp.appendingPathComponent("nonexistent.env").path
            proc.environment = env
            let errPipe = Pipe()
            proc.standardError = errPipe
            proc.standardOutput = FileHandle.nullDevice
            try? proc.run()
            proc.waitUntilExit()
            let dryOut = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            check(
                proc.terminationStatus == 0
                    && dryOut.contains("AG_TARGET_APP=gemini")
                    && dryOut.contains("AG_PROXY_DNS_MODE=nw_proxy")
                    && dryOut.contains("AG_NW_PROXY=1")
                    && dryOut.contains("/Contents/MacOS/Gemini")
                    && !dryOut.contains("--proxy-server=")
                    && !dryOut.contains("--use-mock-keychain"),
                "AntigravityProxyLauncher Gemini dry-run resolves Gemini binary, enables nw_proxy, and omits Chromium flags"
            )
        }

        // Verify RuntimeBuilder.removeRuntimeCopy removes only isolated Runtime/<App>-Pilot.app and leaves other files intact
        do {
            let uninstallTmpRoot = FileManager.default.temporaryDirectory
                .appendingPathComponent("pilot-uninstall-smoke-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: uninstallTmpRoot) }
            let isolatedSupport = AppSupport(rootOverride: uninstallTmpRoot)
            let agCopy = isolatedSupport.runtimeApp(for: .antigravity)
            let gmCopy = isolatedSupport.runtimeApp(for: .gemini)
            let sentinelCfg = isolatedSupport.configURL
            try FileManager.default.createDirectory(at: agCopy, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: gmCopy, withIntermediateDirectories: true)
            try Data("{}".utf8).write(to: sentinelCfg)

            let removedAG = try RuntimeBuilder.removeRuntimeCopy(for: .antigravity, support: isolatedSupport, moveToTrash: false)
            let removedAGAgain = try RuntimeBuilder.removeRuntimeCopy(for: .antigravity, support: isolatedSupport, moveToTrash: false)
            let removedGM = try RuntimeBuilder.removeRuntimeCopy(for: .gemini, support: isolatedSupport, moveToTrash: false)
            check(
                removedAG
                    && !removedAGAgain
                    && removedGM
                    && !FileManager.default.fileExists(atPath: agCopy.path)
                    && !FileManager.default.fileExists(atPath: gmCopy.path)
                    && FileManager.default.fileExists(atPath: sentinelCfg.path),
                "RuntimeBuilder.removeRuntimeCopy deletes only isolated Antigravity/Gemini runtime copies while preserving config"
            )
        } catch {
            check(false, "RuntimeBuilder.removeRuntimeCopy smoke test threw: \(error.localizedDescription)")
        }

        // Smoke test: 4-segment AppVersion parsing & comparison for Gemini versions
        do {
            let vOld = AppVersion("1.156.8.1774")
            let vNew = AppVersion("1.159.4.1815")
            let vSame = AppVersion("1.156.8.1774")
            let v3 = AppVersion("2.41.3")
            let vTooLong = AppVersion("1.2.3.4.5")
            check(
                vOld != nil
                    && vNew != nil
                    && vSame != nil
                    && v3 != nil
                    && vTooLong == nil
                    && vOld! < vNew!
                    && vOld! == vSame!
                    && vOld!.rawNormalized == "1.156.8.1774"
                    && v3!.rawNormalized == "2.41.3",
                "AppVersion supports 4-segment Gemini versions while preserving 3-segment normalization"
            )
        }

        // Smoke test: ProxyConfig skippedGeminiVersion backward compatibility
        do {
            var cfg = ProxyConfig.defaultConfig
            cfg.setSkippedVersion("1.159.4.1815", for: .gemini)
            let encoded = try JSONEncoder().encode(cfg)
            let decoded = try JSONDecoder().decode(ProxyConfig.self, from: encoded)
            check(
                decoded.skippedGeminiVersion == "1.159.4.1815"
                    && decoded.skippedVersion(for: .gemini) == "1.159.4.1815"
                    && decoded.skippedVersion(for: .antigravity) == nil,
                "ProxyConfig persists skippedGeminiVersion independently of skippedAntigravityVersion"
            )
        } catch {
            check(false, "ProxyConfig skippedGeminiVersion test threw: \(error.localizedDescription)")
        }

        // Smoke test: Gemini Omaha v3.1 response parsing, mirror prioritization, noupdate & cohort persistence
        do {
            let validSHA = String(repeating: "a", count: 64)
            let omahaJSON = """
            )]}'
            {
              "response": {
                "server": "prod",
                "protocol": "3.1",
                "app": [
                  {
                    "appid": "com.google.geminimacos",
                    "status": "ok",
                    "cohort": "1:3j3x/4129:",
                    "cohortname": "Rollout - Prod",
                    "updatecheck": {
                      "status": "ok",
                      "urls": {
                        "url": [
                          { "codebase": "http://edgedl.me.gvt1.com/edgedl/release2/gemini/test_1.159.4.1815/" },
                          { "codebase": "https://edgedl.me.gvt1.com/edgedl/release2/gemini/test_1.159.4.1815/" },
                          { "codebase": "https://dl.google.com/release2/gemini/test_1.159.4.1815/" }
                        ]
                      },
                      "manifest": {
                        "version": "1.159.4.1815",
                        "packages": {
                          "package": [
                            {
                              "name": "Gemini-1.159.4.1815.dmg",
                              "size": 232638866,
                              "hash_sha256": "\(validSHA)",
                              "required": true
                            }
                          ]
                        }
                      }
                    }
                  }
                ]
              }
            }
            """
            let parsed = try GeminiUpdateService.parseOmahaV3Response(
                Data(omahaJSON.utf8),
                installedVersion: "1.156.8.1774"
            )
            var okAvailable = false
            if case .updateAvailable(let manifest) = parsed.result {
                okAvailable = manifest.target == .gemini
                    && manifest.version == "1.159.4.1815"
                    && manifest.shortBadgeVersion == "1.159.4"
                    && manifest.fileName == "Gemini-1.159.4.1815.dmg"
                    && manifest.checksumKind == .sha256Hex
                    && manifest.packageKind == .dmg
                    && manifest.downloadURLs.count == 2
                    && manifest.downloadURLs[0] == "https://dl.google.com/release2/gemini/test_1.159.4.1815/Gemini-1.159.4.1815.dmg"
                    && manifest.downloadURLs[1] == "https://edgedl.me.gvt1.com/edgedl/release2/gemini/test_1.159.4.1815/Gemini-1.159.4.1815.dmg"
                    && parsed.updatedCohort.cohort == "1:3j3x/4129:"
                    && parsed.updatedCohort.cohortName == "Rollout - Prod"
            }

            let parsedUpToDateByVersion = try GeminiUpdateService.parseOmahaV3Response(
                Data(omahaJSON.utf8),
                installedVersion: "1.159.4.1815"
            )
            var okSameVersion = false
            if case .upToDate(let rv) = parsedUpToDateByVersion.result {
                okSameVersion = (rv == "1.159.4.1815")
            }

            let noUpdateJSON = """
            )]}'
            {"response":{"protocol":"3.1","app":[{"appid":"com.google.geminimacos","status":"ok","cohort":"1:3j3x:4129@0.3","updatecheck":{"status":"noupdate"}}]}}
            """
            let parsedNoUpdate = try GeminiUpdateService.parseOmahaV3Response(
                Data(noUpdateJSON.utf8),
                installedVersion: "1.156.8.1774"
            )
            var okNoUpdate = false
            if case .upToDate(let rv) = parsedNoUpdate.result {
                okNoUpdate = (rv == "1.156.8.1774" && parsedNoUpdate.updatedCohort.cohort == "1:3j3x:4129@0.3")
            }

            let badSHAJSON = omahaJSON.replacingOccurrences(of: validSHA, with: "not-a-valid-sha256")
            var badSHARejected = false
            do {
                _ = try GeminiUpdateService.parseOmahaV3Response(
                    Data(badSHAJSON.utf8),
                    installedVersion: "1.156.8.1774"
                )
            } catch {
                badSHARejected = true
            }

            let suiteName = "pilot.smoke.gemini-omaha-\(UUID().uuidString)"
            let testDefaults = UserDefaults(suiteName: suiteName)!
            defer { testDefaults.removePersistentDomain(forName: suiteName) }
            GeminiUpdateService.savePersistedCohort(parsed.updatedCohort, forChannel: "m1-prod", defaults: testDefaults)
            let loadedCohort = GeminiUpdateService.loadPersistedCohort(forChannel: "m1-prod", defaults: testDefaults)
            let otherChannelCohort = GeminiUpdateService.loadPersistedCohort(forChannel: "dev", defaults: testDefaults)
            let reqBody = try GeminiUpdateService.buildOmahaV3RequestBody(
                installedVersion: "1.156.8.1774",
                channelID: "m1-prod",
                cohortState: loadedCohort,
                osVersion: "15.0.0",
                arch: "arm64"
            )
            let reqText = String(data: reqBody, encoding: .utf8) ?? ""

            check(
                okAvailable
                    && okSameVersion
                    && okNoUpdate
                    && badSHARejected
                    && loadedCohort == parsed.updatedCohort
                    && otherChannelCohort.isEmpty
                    && (reqText.contains("\"cohort\":\"1:3j3x\\/4129:\"") || reqText.contains("\"cohort\":\"1:3j3x/4129:\"")),
                "GeminiUpdateService parses Omaha v3.1, filters HTTP mirrors, validates SHA-256, and persists channel-scoped cohort state"
            )
        } catch {
            check(false, "GeminiUpdateService Omaha parse smoke test threw: \(error.localizedDescription)")
        }

        // Smoke test: GeminiUpdateService end-to-end loopback fetchManifest + downloadAndVerifyDMG
        do {
            let fakeDMG = Data("mock-gemini-dmg-payload-\(UUID().uuidString)".utf8)
            let sha256Hex = SHA256.hash(data: fakeDMG).map { String(format: "%02x", $0) }.joined()
            if let port = spawnMockGeminiOmahaServer(payload: fakeDMG, sha256Hex: sha256Hex) {
                let suiteName = "pilot.smoke.gemini-e2e-\(UUID().uuidString)"
                let testDefaults = UserDefaults(suiteName: suiteName)!
                defer { testDefaults.removePersistentDomain(forName: suiteName) }
                let tmpUpdatesDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("pilot-gemini-update-\(UUID().uuidString)", isDirectory: true)
                defer { try? FileManager.default.removeItem(at: tmpUpdatesDir) }

                let endpointURL = URL(string: "http://127.0.0.1:\(port)/service/update2/json")!
                let sema = DispatchSemaphore(value: 0)
                var e2eOK = false
                Task {
                    defer { sema.signal() }
                    do {
                        var cfg = ProxyConfig.defaultConfig
                        cfg.proxyMode = .manual
                        cfg.host = "127.0.0.1"
                        cfg.hookPort = 1
                        let (res, _) = try await GeminiUpdateService.fetchManifest(
                            sourceApp: URL(fileURLWithPath: "/Applications/Gemini.app"),
                            installedVersion: "1.156.8.1774",
                            config: cfg,
                            endpointOverride: endpointURL,
                            allowInsecureHTTPOverride: true,
                            defaultsSuiteName: suiteName
                        )
                        if case .updateAvailable(let manifest) = res {
                            let (downloadedURL, _) = try await GeminiUpdateService.downloadAndVerifyDMG(
                                manifest: manifest,
                                config: cfg,
                                updatesDir: tmpUpdatesDir,
                                allowInsecureHTTP: true
                            ) { _, _, _ in }
                            let savedCohort = GeminiUpdateService.loadPersistedCohort(defaults: testDefaults)
                            e2eOK = FileManager.default.fileExists(atPath: downloadedURL.path)
                                && savedCohort.cohort == "1:3j3x/4129:"
                        }
                    } catch {
                        e2eOK = false
                    }
                }
                _ = sema.wait(timeout: .now() + 10)
                check(e2eOK, "GeminiUpdateService fetches Omaha manifest, persists cohort, and downloads+verifies SHA-256 DMG")
            } else {
                check(false, "Failed to spawn mock Gemini Omaha server")
            }
        }

        // Multi-account offline smoke tests (Protobuf, state.vscdb, isolated Keychain, permissions, backup & quota parser)
        do {
            // 1. Version & hot-switch policy
            check(AntigravityCredentialStore.supportsClassicAppHotSwitch(version: "2.37.0"), "Antigravity 2.37.0 supports hot switch")
            check(!AntigravityCredentialStore.supportsClassicAppHotSwitch(version: "2.40.0"), "Antigravity 2.40.0 disables hot switch")
            check(!AntigravityCredentialStore.supportsClassicAppHotSwitch(version: "2.41.1"), "Antigravity 2.41.1 disables hot switch")
            check(!AntigravityCredentialStore.supportsClassicAppHotSwitch(version: nil), "Unknown Antigravity version disables hot switch")
            check(!AntigravityCredentialStore.requiresUnifiedAppKeychain(version: "2.37.0", markerExists: true), "2.37.0 does not require unified Keychain")
            check(AntigravityCredentialStore.requiresUnifiedAppKeychain(version: "2.40.0", markerExists: true), "2.40.0 with marker requires unified Keychain")
            check(!AntigravityCredentialStore.requiresUnifiedAppKeychain(version: "2.40.0", markerExists: false), "2.40.0 without marker does not require unified Keychain")

            // 2. Manual OAuth input parser
            let parsedURL = try? GoogleOAuthService.parseManualOAuthInput("http://127.0.0.1:54321/oauth-callback?state=st-42&code=4%2F0A_test_code&scope=email")
            check(parsedURL?.code == "4/0A_test_code" && parsedURL?.state == "st-42", "parseManualOAuthInput decodes full callback URL")
            let parsedRaw = try? GoogleOAuthService.parseManualOAuthInput("4%2F0A_raw_code")
            check(parsedRaw?.code == "4/0A_raw_code" && parsedRaw?.state == nil, "parseManualOAuthInput decodes raw code")

            // 3. Antigravity-Manager backup JSON compatibility (strict + lenient paste formats)
            let backupRaw = #"{"accounts":[{"email":" A@Example.test ","refresh_token":"1//rt-a"},{"email":"b@example.test","refresh_token":"1//rt-b"}]}"#
            let backupRecords = (try? AccountBackupParser.parse(data: Data(backupRaw.utf8))) ?? []
            check(backupRecords.count == 2 && backupRecords[0].refreshToken == "1//rt-a" && backupRecords[0].email == "A@Example.test", "AccountBackupParser parses Antigravity-Manager envelope format")

            let noEmailArray = #"[{"refresh_token":"1//rt-no-email"},{"refresh_token":"1//rt-no-email"}]"#
            let noEmailParsed = (try? AccountBackupParser.parse(text: noEmailArray)) ?? []
            check(noEmailParsed.count == 1 && noEmailParsed[0].refreshToken == "1//rt-no-email" && noEmailParsed[0].email.isEmpty, "AccountBackupParser parses email-less JSON array and deduplicates refresh_token")

            let camelSingle = #"{"refreshToken":"1//rt-camel","oauthClientKey":"standard"}"#
            let camelParsed = (try? AccountBackupParser.parse(text: camelSingle)) ?? []
            check(camelParsed.count == 1 && camelParsed[0].refreshToken == "1//rt-camel" && camelParsed[0].oauthClientKey == "standard", "AccountBackupParser parses camelCase single JSON object")

            let nestedManagerFile = """
            ```json
            {"email":"nested@example.test","token":{"refresh_token":"1//rt-nested","oauth_client_key":"enterprise_gcp"}}
            ```
            """
            let nestedParsed = (try? AccountBackupParser.parse(text: nestedManagerFile)) ?? []
            check(nestedParsed.count == 1 && nestedParsed[0].refreshToken == "1//rt-nested" && nestedParsed[0].email == "nested@example.test" && nestedParsed[0].oauthClientKey == "enterprise_gcp", "AccountBackupParser strips markdown fences and extracts nested token.refresh_token")

            // 4. Dual-window (5h & 7d) v1internal quota merge & 5h resetTime backfill
            let future5h = AntigravityCredentialStore.formatRFC3339UTC(epochSeconds: Int64(Date().timeIntervalSince1970) + 14_400)
            let summaryDict: [String: Any] = [
                "groups": [
                    [
                        "displayName": "Gemini Models",
                        "buckets": [
                            ["bucketId": "gemini-weekly", "window": "weekly", "resetTime": "2026-12-25T00:00:00Z", "remainingFraction": 0.875],
                            ["bucketId": "gemini-5h", "window": "5h", "resetTime": future5h, "remainingFraction": 0.936],
                        ]
                    ],
                    [
                        "displayName": "Claude and GPT models",
                        "buckets": [
                            ["bucketId": "3p-weekly", "window": "weekly", "remainingFraction": 0.72],
                            ["bucketId": "3p-5h", "window": "5h", "remainingFraction": 1.0],
                        ]
                    ]
                ]
            ]
            let modelsDict: [String: Any] = [
                "models": [
                    "claude-sonnet-5-5-high": [
                        "displayName": "Claude Sonnet 5.5",
                        "quotaInfo": ["remainingFraction": 1.0, "resetTime": future5h]
                    ]
                ]
            ]
            let mergedQuota = GoogleOAuthService.mergeQuotaResponses(
                summaryJSON: summaryDict,
                modelsJSON: modelsDict,
                tierKind: .ultra,
                rawTier: "g1-ultra-tier"
            )
            check(mergedQuota.gemini.window5h?.percentage == 94 && mergedQuota.gemini.window7d?.percentage == 88, "mergeQuotaResponses parses Gemini 5h and 7d buckets")
            check(mergedQuota.gemini.effectivePercentage == 88, "mergeQuotaResponses picks bottleneck min(5h, 7d)")
            check(mergedQuota.claude.window5h?.percentage == 100 && mergedQuota.claude.window5h?.resetTimeEpoch != nil, "mergeQuotaResponses backfills missing Claude 5h resetTime from models")
            check(mergedQuota.claude.window7d?.percentage == 72, "mergeQuotaResponses parses Claude 7d bucket")

            // 5. Protobuf + SQLite state.vscdb injection & readback
            let acctTmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("pilot-accounts-smoke-\(UUID().uuidString)", isDirectory: true)
            try? FileManager.default.createDirectory(at: acctTmpDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: acctTmpDir) }

            let tempDB = acctTmpDir.appendingPathComponent("state.vscdb")
            var dbPtr: OpaquePointer?
            if sqlite3_open(tempDB.path, &dbPtr) == SQLITE_OK, let dbPtr {
                sqlite3_exec(dbPtr, "CREATE TABLE ItemTable (key TEXT PRIMARY KEY, value TEXT);", nil, nil, nil)
                sqlite3_exec(dbPtr, "INSERT INTO ItemTable (key, value) VALUES ('jetskiStateSync.agentManagerInitState', 'stale-user');", nil, nil, nil)
                sqlite3_close(dbPtr)
            }

            let corpAccount = ManagedAccount(
                id: "acc-corp-test",
                email: "corp@company.com",
                name: "Corp User",
                disabled: false,
                disabledReason: nil,
                token: AccountTokenInfo(
                    accessToken: "ya29.corp-access",
                    refreshToken: "1//corp-refresh",
                    expiresIn: 3600,
                    tokenType: "Bearer",
                    expiryTimestamp: 1_900_000_000,
                    projectId: "corp-proj-123",
                    idToken: "eyJ.corp.id",
                    oauthClientKey: "antigravity_gcp",
                    isGcpTos: true
                ),
                deviceProfile: AccountDeviceProfile.generate(),
                quota: nil,
                createdAtEpoch: 1_700_000_000,
                lastUsedEpoch: nil
            )
            var injectCorpOK = false
            do {
                try AntigravityCredentialStore.injectSQLiteState(dbURL: tempDB, account: corpAccount)
                injectCorpOK = true
            } catch {
                injectCorpOK = false
            }
            check(injectCorpOK, "injectSQLiteState writes enterprise account cleanly")
            check(AntigravityCredentialStore.extractRefreshTokenFromSQLite(dbURL: tempDB) == "1//corp-refresh", "extractRefreshTokenFromSQLite reads back enterprise refresh_token")
            check(AntigravityCredentialStore.readEmailFromSQLite(dbURL: tempDB) == "corp@company.com", "readEmailFromSQLite reads back enterprise email")

            let personalAccount = ManagedAccount(
                id: "acc-personal-test",
                email: "user@gmail.com",
                name: "Personal User",
                disabled: false,
                disabledReason: nil,
                token: AccountTokenInfo(
                    accessToken: "ya29.personal-access",
                    refreshToken: "1//personal-refresh",
                    expiresIn: 3600,
                    tokenType: "Bearer",
                    expiryTimestamp: 1_900_000_000,
                    projectId: nil,
                    idToken: "eyJ.personal.id",
                    oauthClientKey: "antigravity",
                    isGcpTos: true
                ),
                deviceProfile: AccountDeviceProfile.generate(),
                quota: nil,
                createdAtEpoch: 1_700_000_000,
                lastUsedEpoch: nil
            )
            try? AntigravityCredentialStore.injectSQLiteState(dbURL: tempDB, account: personalAccount)
            check(AntigravityCredentialStore.extractRefreshTokenFromSQLite(dbURL: tempDB) == "1//personal-refresh", "extractRefreshTokenFromSQLite updates to personal refresh_token")
            check(AntigravityCredentialStore.readEmailFromSQLite(dbURL: tempDB) == "user@gmail.com", "readEmailFromSQLite updates to personal email")

            var verifyDb: OpaquePointer?
            if sqlite3_open_v2(tempDB.path, &verifyDb, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let verifyDb {
                defer { sqlite3_close(verifyDb) }
                func countKey(_ key: String) -> Int {
                    var stmt: OpaquePointer?
                    guard sqlite3_prepare_v2(verifyDb, "SELECT COUNT(*) FROM ItemTable WHERE key = ?1", -1, &stmt, nil) == SQLITE_OK, let stmt else { return -1 }
                    defer { sqlite3_finalize(stmt) }
                    sqlite3_bind_text(stmt, 1, key, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
                    return sqlite3_step(stmt) == SQLITE_ROW ? Int(sqlite3_column_int64(stmt, 0)) : -1
                }
                check(countKey("jetskiStateSync.agentManagerInitState") == 0, "injectSQLiteState removes stale jetskiStateSync.agentManagerInitState")
                check(countKey("antigravityUnifiedStateSync.enterprisePreferences") == 0, "injectSQLiteState clears enterprisePreferences for personal account")
            }

            // 6. Account vault 0700 / 0600 permissions & unsafe ID rejection
            let vaultSupport = AppSupport(rootOverride: acctTmpDir.appendingPathComponent("PilotVault", isDirectory: true))
            check(!ManagedAccount.isSafeAccountId("../escape") && !ManagedAccount.isSafeAccountId("a/b"), "isSafeAccountId blocks path traversal")
            try? AccountStore.saveAccount(personalAccount, support: vaultSupport)
            let savedEntityPath = vaultSupport.accountsDirectory.appendingPathComponent("\(personalAccount.id).json").path
            let dirMode = (try? FileManager.default.attributesOfItem(atPath: vaultSupport.accountsDirectory.path)[.posixPermissions] as? NSNumber)?.intValue ?? 0
            let fileMode = (try? FileManager.default.attributesOfItem(atPath: savedEntityPath)[.posixPermissions] as? NSNumber)?.intValue ?? 0
            check((dirMode & 0o777) == 0o700, "Accounts directory has strict 0700 permissions")
            check((fileMode & 0o777) == 0o600, "Account JSON file has strict 0600 permissions")
            let reloadedAccounts = AccountStore.loadAllAccounts(support: vaultSupport)
            check(reloadedAccounts.count == 1 && reloadedAccounts[0].email == "user@gmail.com", "AccountStore persists and reloads accounts accurately")

            // 7. Unified Keychain in-place payload preservation + isolated temp macOS Keychain round-trip
            let fixtureJSON = #"{"token":{"access_token":"old","refresh_token":"old","extra":"keep"},"id_token_email":"old@example.com","unified":true,"writer_id":"client"}"#
            let fixtureRaw = "go-keyring-base64:" + Data(fixtureJSON.utf8).base64EncodedString()
            if let mergedRaw = try? AntigravityCredentialStore.buildUnifiedAppPayload(existingRaw: fixtureRaw, account: personalAccount),
               mergedRaw.hasPrefix("go-keyring-base64:"),
               let decodedData = Data(base64Encoded: String(mergedRaw.dropFirst("go-keyring-base64:".count))),
               let decodedObj = try? JSONSerialization.jsonObject(with: decodedData) as? [String: Any],
               let tokObj = decodedObj["token"] as? [String: Any] {
                check(decodedObj["writer_id"] as? String == "client", "Unified payload preserves writer_id metadata")
                check(tokObj["extra"] as? String == "keep", "Unified payload preserves unknown token fields")
                check(tokObj["refresh_token"] as? String == "1//personal-refresh", "Unified payload updates refresh_token")
                check(decodedObj["id_token_email"] as? String == "user@gmail.com", "Unified payload updates id_token_email")
            } else {
                check(false, "Unified Keychain payload merge failed")
            }

            let tempKeychain = acctTmpDir.appendingPathComponent("pilot-test.keychain-db")
            defer {
                let delProc = Process()
                delProc.executableURL = URL(fileURLWithPath: "/usr/bin/security")
                delProc.arguments = ["delete-keychain", tempKeychain.path]
                delProc.standardOutput = FileHandle.nullDevice
                delProc.standardError = FileHandle.nullDevice
                try? delProc.run()
                delProc.waitUntilExit()
            }
            func runSec(_ args: [String]) -> Int32 {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
                p.arguments = args
                p.standardOutput = FileHandle.nullDevice
                p.standardError = FileHandle.nullDevice
                guard (try? p.run()) != nil else { return -1 }
                p.waitUntilExit()
                return p.terminationStatus
            }
            if runSec(["create-keychain", "-p", "pilot-smoke-pass", tempKeychain.path]) == 0
                && runSec(["unlock-keychain", "-p", "pilot-smoke-pass", tempKeychain.path]) == 0 {
                // Missing entry with unified marker must fail rather than fabricate
                var rejectedMissing = false
                do {
                    try AntigravityCredentialStore.syncUnifiedAppKeychain(
                        account: personalAccount,
                        appVersion: "2.40.0",
                        keychainURL: tempKeychain,
                        markerExistsOverride: true
                    )
                } catch {
                    rejectedMissing = error.localizedDescription.contains("antigravity-unified-session")
                }
                check(rejectedMissing, "syncUnifiedAppKeychain refuses to fabricate missing unified entry")

                // Seed fixture and verify open-ACL replace + template cache + second switch without reading old secret
                let templateCacheURL = acctTmpDir.appendingPathComponent("unified_template.json")
                let existsBeforeSeed = (try? AntigravityCredentialStore.keychainEntryExists(service: "gemini", account: "antigravity-unified", keychainURL: tempKeychain)) ?? true
                check(!existsBeforeSeed, "keychainEntryExists returns false before seeding")

                let addRc = runSec(["add-generic-password", "-s", "gemini", "-a", "antigravity-unified", "-w", fixtureRaw, "-A", tempKeychain.path])
                check(addRc == 0, "Seeded isolated temp Keychain fixture")
                let existsAfterSeed = (try? AntigravityCredentialStore.keychainEntryExists(service: "gemini", account: "antigravity-unified", keychainURL: tempKeychain)) ?? false
                check(existsAfterSeed, "keychainEntryExists returns true via metadata-only lookup")

                var syncOK = false
                do {
                    try AntigravityCredentialStore.syncUnifiedAppKeychain(
                        account: personalAccount,
                        appVersion: "2.40.0",
                        keychainURL: tempKeychain,
                        markerExistsOverride: true,
                        templateURL: templateCacheURL
                    )
                    syncOK = true
                } catch {
                    syncOK = false
                }
                check(syncOK, "syncUnifiedAppKeychain updates and verifies isolated macOS Keychain")
                let readBack = AntigravityCredentialStore.readSystemKeychainCredential(keychainURL: tempKeychain)
                check(readBack?.refreshToken == "1//personal-refresh" && readBack?.email == "user@gmail.com", "readSystemKeychainCredential parses updated isolated Keychain")

                // Verify cached template strips all secrets while preserving writer_id metadata and 0600 permissions
                let tplMode = (try? FileManager.default.attributesOfItem(atPath: templateCacheURL.path)[.posixPermissions] as? NSNumber)?.intValue ?? 0
                check((tplMode & 0o777) == 0o600, "Cached unified template has strict 0600 permissions")
                if let cachedRaw = AntigravityCredentialStore.loadUnifiedTemplate(from: templateCacheURL),
                   cachedRaw.hasPrefix("go-keyring-base64:"),
                   let tplData = Data(base64Encoded: String(cachedRaw.dropFirst("go-keyring-base64:".count))),
                   let tplObj = try? JSONSerialization.jsonObject(with: tplData) as? [String: Any],
                   let tplTok = tplObj["token"] as? [String: Any] {
                    check((tplTok["refresh_token"] as? String) == "" && (tplTok["access_token"] as? String) == "" && (tplObj["id_token_email"] as? String) == "", "Cached unified template strips all secret tokens and email")
                    check(tplObj["writer_id"] as? String == "client" && tplTok["extra"] as? String == "keep", "Cached unified template retains non-secret envelope metadata")
                } else {
                    check(false, "Cached unified template failed to load")
                }

                // Second switch uses cached template directly (even if existing Keychain secret was overwritten with garbage)
                _ = runSec(["delete-generic-password", "-s", "gemini", "-a", "antigravity-unified", tempKeychain.path])
                _ = runSec(["add-generic-password", "-s", "gemini", "-a", "antigravity-unified", "-w", "unreadable-sentinel", "-A", tempKeychain.path])
                var secondSyncOK = false
                do {
                    try AntigravityCredentialStore.syncUnifiedAppKeychain(
                        account: corpAccount,
                        appVersion: "2.40.0",
                        keychainURL: tempKeychain,
                        markerExistsOverride: true,
                        templateURL: templateCacheURL
                    )
                    secondSyncOK = true
                } catch {
                    secondSyncOK = false
                }
                check(secondSyncOK, "Second syncUnifiedAppKeychain uses cached template without reading old secret")
                let readBackSecond = AntigravityCredentialStore.readSystemKeychainCredential(keychainURL: tempKeychain)
                check(readBackSecond?.refreshToken == "1//corp-refresh" && readBackSecond?.email == "corp@company.com", "Second switch writes target account cleanly via cached template")

                // 8. Four-host isolation: CLI & ACP credential writes (including isolated ACP Keychain)
                let isolatedHome = acctTmpDir.appendingPathComponent("HomeHostIsolation", isDirectory: true)
                let desktopSentinel = isolatedHome.appendingPathComponent(".gemini/jetski-standalone-oauth-token")
                try? FileManager.default.createDirectory(at: desktopSentinel.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? "desktop-sentinel-keep".data(using: .utf8)?.write(to: desktopSentinel)

                var cliWriteOK = false
                do {
                    try AntigravityCredentialStore.writeAgyCLICredentials(
                        account: personalAccount,
                        appVersion: "2.40.0",
                        syncKeychain: false,
                        homeDir: isolatedHome
                    )
                    cliWriteOK = true
                } catch {
                    cliWriteOK = false
                }
                check(cliWriteOK, "writeAgyCLICredentials writes isolated CLI credential files")
                let sentinelAfterCLI = (try? String(contentsOf: desktopSentinel, encoding: .utf8)) ?? ""
                check(sentinelAfterCLI == "desktop-sentinel-keep", "writeAgyCLICredentials never touches jetski-standalone-oauth-token")
                let agyTokenURL = isolatedHome.appendingPathComponent(".gemini/antigravity-cli/antigravity-oauth-token")
                let oauthCredsURL = isolatedHome.appendingPathComponent(".gemini/oauth_creds.json")
                let googleAcctsURL = isolatedHome.appendingPathComponent(".gemini/google_accounts.json")
                let activeAcctURL = isolatedHome.appendingPathComponent(".gemini/antigravity/active_account.json")
                let agyExists = FileManager.default.fileExists(atPath: agyTokenURL.path)
                let oauthExists = FileManager.default.fileExists(atPath: oauthCredsURL.path)
                let gaExists = FileManager.default.fileExists(atPath: googleAcctsURL.path)
                let activeExists = FileManager.default.fileExists(atPath: activeAcctURL.path)
                check(agyExists && oauthExists && gaExists && activeExists, "writeAgyCLICredentials creates all 4 CLI credential files")

                var acpWriteOK = false
                do {
                    try AntigravityCredentialStore.writeACPPluginCredentials(
                        account: personalAccount,
                        syncKeychain: true,
                        homeDir: isolatedHome,
                        keychainURL: tempKeychain
                    )
                    acpWriteOK = true
                } catch {
                    acpWriteOK = false
                }
                check(acpWriteOK, "writeACPPluginCredentials writes ACP files and isolated Keychain")
                let acpTokenURL = isolatedHome.appendingPathComponent(".gemini/antigravity-acp/acp_token.json")
                let acpSettingsURL = isolatedHome.appendingPathComponent(".gemini/antigravity-acp/settings.json")
                if let settingsData = try? Data(contentsOf: acpSettingsURL),
                   let settingsObj = try? JSONSerialization.jsonObject(with: settingsData) as? [String: Any],
                   let authObj = settingsObj["auth"] as? [String: Any] {
                    check(authObj["type"] as? String == "oauth-personal", "writeACPPluginCredentials sets auth.type = oauth-personal")
                } else {
                    check(false, "writeACPPluginCredentials failed to write valid settings.json")
                }
                check(FileManager.default.fileExists(atPath: acpTokenURL.path), "writeACPPluginCredentials creates acp_token.json")

                // 9. Passive 4-host active resolution via refresh_token reverse-matching (zero Keychain prompt)
                let ideAccount = ManagedAccount(
                    id: "acct-ide-01",
                    email: "ide@corp.example",
                    name: "IDE User",
                    disabled: false,
                    disabledReason: nil,
                    token: AccountTokenInfo(
                        accessToken: "ya29.ide-access",
                        refreshToken: "1//ide-refresh",
                        expiresIn: 3600,
                        tokenType: "Bearer",
                        expiryTimestamp: Int64(Date().timeIntervalSince1970) + 3600,
                        projectId: nil,
                        idToken: nil,
                        oauthClientKey: nil,
                        isGcpTos: true
                    ),
                    deviceProfile: AccountDeviceProfile.generate(),
                    quota: nil,
                    createdAtEpoch: Date().timeIntervalSince1970,
                    lastUsedEpoch: nil
                )
                let ideStateDB = isolatedHome.appendingPathComponent("Library/Application Support/Antigravity IDE/User/globalStorage/state.vscdb")
                try? FileManager.default.createDirectory(at: ideStateDB.deletingLastPathComponent(), withIntermediateDirectories: true)
                var ideDB: OpaquePointer?
                if sqlite3_open(ideStateDB.path, &ideDB) == SQLITE_OK, let ideDB {
                    sqlite3_exec(ideDB, "CREATE TABLE ItemTable (key TEXT PRIMARY KEY, value TEXT);", nil, nil, nil)
                    sqlite3_close(ideDB)
                }
                try? AntigravityCredentialStore.injectSQLiteState(dbURL: ideStateDB, account: ideAccount)
                let resolvedHosts = AntigravityCredentialStore.resolvePassiveActiveHosts(
                    accounts: [personalAccount, ideAccount],
                    index: nil,
                    liveDesktopEmail: nil,
                    homeDir: isolatedHome
                )
                check(resolvedHosts.ide.id == ideAccount.id && resolvedHosts.ide.email == ideAccount.email, "resolvePassiveActiveHosts reverse-matches IDE by refresh_token")
                check(resolvedHosts.agy.id == personalAccount.id, "resolvePassiveActiveHosts reverse-matches CLI by refresh_token")
                check(resolvedHosts.plugin.id == personalAccount.id, "resolvePassiveActiveHosts reverse-matches ACP by refresh_token")
            } else {
                check(false, "Failed to create isolated temp Keychain for smoke test")
            }

            // 10. Audit regressions: effectiveIsGcpTos, hasSameQuotaData, mergeQuotaResponses, AccountStrategyPicker, automation config defaults
            var personalFlaggedGcp = personalAccount
            personalFlaggedGcp.token.isGcpTos = true
            check(AntigravityCredentialStore.effectiveIsGcpTos(for: personalFlaggedGcp) == false, "effectiveIsGcpTos forces false for @gmail.com")
            let corpGcp = ManagedAccount(
                id: "acct-corp-gcp",
                email: "dev@company.io",
                name: nil,
                disabled: false,
                disabledReason: nil,
                token: AccountTokenInfo(
                    accessToken: "a",
                    refreshToken: "r",
                    expiresIn: 3600,
                    tokenType: "Bearer",
                    expiryTimestamp: 2_000_000_000,
                    projectId: nil,
                    idToken: nil,
                    oauthClientKey: nil,
                    isGcpTos: true
                ),
                deviceProfile: AccountDeviceProfile.generate(),
                quota: nil,
                createdAtEpoch: 1_800_000_000,
                lastUsedEpoch: nil
            )
            check(AntigravityCredentialStore.effectiveIsGcpTos(for: corpGcp) == true, "effectiveIsGcpTos preserves true for enterprise domain")

            let snapA = AccountQuotaSnapshot(
                gemini: AccountPoolQuota(
                    window5h: AccountWindowQuota(remainingFraction: 0.8, resetTimeEpoch: 1_800_000_000),
                    window7d: AccountWindowQuota(remainingFraction: 0.6, resetTimeEpoch: 1_800_500_000)
                ),
                claude: AccountPoolQuota(
                    window5h: AccountWindowQuota(remainingFraction: 0.4, resetTimeEpoch: 1_800_000_000),
                    window7d: nil
                ),
                subscriptionTier: .pro,
                rawTier: "pro",
                isForbidden: false,
                forbiddenReason: nil,
                lastUpdatedEpoch: 100
            )
            var snapB = snapA
            snapB.lastUpdatedEpoch = 999
            check(snapA.hasSameQuotaData(as: snapB), "hasSameQuotaData ignores lastUpdatedEpoch-only changes")
            var snapC = snapA
            snapC.gemini.window5h?.remainingFraction = 0.75
            check(!snapA.hasSameQuotaData(as: snapC), "hasSameQuotaData detects real quota changes")

            let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime]
            let farResetStr = iso.string(from: fixedNow.addingTimeInterval(48 * 3600))
            let nearResetStr = iso.string(from: fixedNow.addingTimeInterval(3 * 3600))
            let modelsFallback: [String: Any] = [
                "models": [
                    "gemini-2.5-pro": ["quotaInfo": ["remainingFraction": 0.25, "resetTime": farResetStr]],
                    "gemini-3-pro": ["quotaInfo": ["remainingFraction": 0.72, "resetTime": nearResetStr]],
                    "claude-sonnet": ["quotaInfo": ["remainingFraction": 0.55, "resetTime": farResetStr]]
                ]
            ]
            let mergedFallback = GoogleOAuthService.mergeQuotaResponses(
                summaryJSON: nil,
                modelsJSON: modelsFallback,
                tierKind: .pro,
                rawTier: "pro",
                now: fixedNow
            )
            check(abs((mergedFallback.gemini.window5h?.remainingFraction ?? 0) - 0.72) < 0.001, "mergeQuotaResponses picks max fraction across models in fallback")
            check(mergedFallback.gemini.window5h?.resetTimeEpoch != nil, "mergeQuotaResponses keeps valid <=24h resetTime for 5h bucket")
            check(mergedFallback.claude.window5h?.resetTimeEpoch == nil, "mergeQuotaResponses refuses to backfill >24h resetTime into 5h bucket")

            // AccountStrategyPicker checks
            let dummyToken = AccountTokenInfo(accessToken: "a", refreshToken: "r", expiresIn: 3600, tokenType: "Bearer", expiryTimestamp: 2_000_000_000, projectId: nil, idToken: nil, oauthClientKey: nil, isGcpTos: false)
            let lowAcct = ManagedAccount(
                id: "low",
                email: "low@gmail.com",
                name: nil,
                disabled: false,
                disabledReason: nil,
                token: dummyToken,
                deviceProfile: AccountDeviceProfile.generate(),
                quota: AccountQuotaSnapshot(
                    gemini: AccountPoolQuota(window5h: AccountWindowQuota(remainingFraction: 0.10, resetTimeEpoch: 1_800_005_000), window7d: nil),
                    claude: AccountPoolQuota(window5h: AccountWindowQuota(remainingFraction: 0.50, resetTimeEpoch: 1_800_005_000), window7d: nil),
                    subscriptionTier: .free,
                    rawTier: "free",
                    isForbidden: false,
                    forbiddenReason: nil,
                    lastUpdatedEpoch: 1_800_000_000
                ),
                createdAtEpoch: 1_800_000_000,
                lastUsedEpoch: 100
            )
            let ultraAcct = ManagedAccount(
                id: "ultra",
                email: "ultra@gmail.com",
                name: nil,
                disabled: false,
                disabledReason: nil,
                token: dummyToken,
                deviceProfile: AccountDeviceProfile.generate(),
                quota: AccountQuotaSnapshot(
                    gemini: AccountPoolQuota(window5h: AccountWindowQuota(remainingFraction: 0.65, resetTimeEpoch: 1_800_010_000), window7d: nil),
                    claude: AccountPoolQuota(window5h: AccountWindowQuota(remainingFraction: 0.70, resetTimeEpoch: 1_800_010_000), window7d: nil),
                    subscriptionTier: .ultra,
                    rawTier: "ultra",
                    isForbidden: false,
                    forbiddenReason: nil,
                    lastUpdatedEpoch: 1_800_000_000
                ),
                createdAtEpoch: 1_800_000_000,
                lastUsedEpoch: 500
            )
            let highFreeAcct = ManagedAccount(
                id: "high-free",
                email: "high@gmail.com",
                name: nil,
                disabled: false,
                disabledReason: nil,
                token: dummyToken,
                deviceProfile: AccountDeviceProfile.generate(),
                quota: AccountQuotaSnapshot(
                    gemini: AccountPoolQuota(window5h: AccountWindowQuota(remainingFraction: 0.92, resetTimeEpoch: 1_800_002_000), window7d: nil),
                    claude: AccountPoolQuota(window5h: AccountWindowQuota(remainingFraction: 0.85, resetTimeEpoch: 1_800_002_000), window7d: nil),
                    subscriptionTier: .free,
                    rawTier: "free",
                    isForbidden: false,
                    forbiddenReason: nil,
                    lastUpdatedEpoch: 50
                ),
                createdAtEpoch: 1_800_000_000,
                lastUsedEpoch: 50
            )
            check(AccountStrategyPicker.shouldRotate(currentAccount: lowAcct, thresholdPct: 15, preference: .balanced) != nil, "AccountStrategyPicker triggers rotation when min(gemini,claude) <= threshold")
            check(AccountStrategyPicker.shouldRotate(currentAccount: lowAcct, thresholdPct: 15, preference: .claude) == nil, "AccountStrategyPicker respects claude-only pool preference")
            let pickedMax = AccountStrategyPicker.pickBestCandidate(from: [lowAcct, ultraAcct, highFreeAcct], excludingAccountId: lowAcct.id, thresholdPct: 15, strategy: .maxQuota, preference: .balanced)
            let pickedTier = AccountStrategyPicker.pickBestCandidate(from: [lowAcct, ultraAcct, highFreeAcct], excludingAccountId: lowAcct.id, thresholdPct: 15, strategy: .tierFirst, preference: .balanced)
            let pickedExpiring = AccountStrategyPicker.pickBestCandidate(from: [lowAcct, ultraAcct, highFreeAcct], excludingAccountId: lowAcct.id, thresholdPct: 15, strategy: .expiringSoon, preference: .balanced)
            let pickedLeast = AccountStrategyPicker.pickBestCandidate(from: [lowAcct, ultraAcct, highFreeAcct], excludingAccountId: lowAcct.id, thresholdPct: 15, strategy: .leastUsed, preference: .balanced)
            check(pickedMax?.id == highFreeAcct.id, "AccountStrategyPicker .maxQuota selects highest-quota candidate")
            check(pickedTier?.id == ultraAcct.id, "AccountStrategyPicker .tierFirst prioritizes Ultra over Free")
            check(pickedExpiring?.id == highFreeAcct.id, "AccountStrategyPicker .expiringSoon selects earliest resetTime")
            check(pickedLeast?.id == highFreeAcct.id, "AccountStrategyPicker .leastUsed selects oldest lastUsedEpoch")

            // Automation config defaults (auto-switch/CLI sync OFF; silent quota polling ON at 15 min active-only) & 0600 persistence round-trip
            let defaultAutoCfg = AccountAutomationConfig()
            check(
                !defaultAutoCfg.autoSwitchEnabled
                    && !defaultAutoCfg.syncCliOnSwitch
                    && defaultAutoCfg.quotaPollingEnabled
                    && defaultAutoCfg.pollIntervalMinutes == 15
                    && defaultAutoCfg.pollActiveOnly,
                "AccountAutomationConfig defaults autoSwitch/CLI sync OFF and silent polling ON at 15m active-only"
            )
            var customCfg = defaultAutoCfg
            customCfg.autoSwitchEnabled = true
            customCfg.exhaustionThresholdPct = 20
            customCfg.strategy = .tierFirst
            customCfg.poolPreference = .claude
            try? AccountStore.saveAutomationConfig(customCfg, support: vaultSupport)
            let cfgMode = (try? FileManager.default.attributesOfItem(atPath: vaultSupport.accountAutomationConfigURL.path)[.posixPermissions] as? NSNumber)?.intValue ?? 0
            check((cfgMode & 0o777) == 0o600, "AccountAutomationConfig file has strict 0600 permissions")
            let loadedCfg = AccountStore.loadAutomationConfig(support: vaultSupport)
            check(loadedCfg.autoSwitchEnabled && loadedCfg.exhaustionThresholdPct == 20 && loadedCfg.strategy == .tierFirst && loadedCfg.poolPreference == .claude, "AccountAutomationConfig persists and reloads cleanly")

            // 11. Audit defect regressions: external export preserves parent dir mode, IDE command matcher avoids false positives, IDE host isolation preserves desktop sentinel
            let externalDir = acctTmpDir.appendingPathComponent("ExternalExportDir", isDirectory: true)
            try? FileManager.default.createDirectory(at: externalDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: externalDir.path)
            let exportedFile = externalDir.appendingPathComponent("backup.json")
            try? AppSupport.atomicWriteSecure(Data("{}".utf8), to: exportedFile, restrictParentDirectory: false)
            let extDirMode = (try? FileManager.default.attributesOfItem(atPath: externalDir.path)[.posixPermissions] as? NSNumber)?.intValue ?? 0
            let extFileMode = (try? FileManager.default.attributesOfItem(atPath: exportedFile.path)[.posixPermissions] as? NSNumber)?.intValue ?? 0
            check((extDirMode & 0o777) == 0o755, "atomicWriteSecure(restrictParentDirectory: false) preserves external directory permissions")
            check((extFileMode & 0o777) == 0o600, "atomicWriteSecure(restrictParentDirectory: false) still enforces 0600 on exported file")

            check(
                AccountSwitchEngine.isAntigravityIDEProcessCommand("/Applications/Antigravity IDE.app/Contents/MacOS/Antigravity IDE"),
                "isAntigravityIDEProcessCommand matches real Antigravity IDE app bundle"
            )
            check(
                !AccountSwitchEngine.isAntigravityIDEProcessCommand("/usr/bin/vim /Users/dev/antigravity-ide/README.md"),
                "isAntigravityIDEProcessCommand rejects unrelated process mentioning antigravity-ide"
            )

            let ideIsoHome = acctTmpDir.appendingPathComponent("IDEHostIsolation", isDirectory: true)
            let ideSentinel = ideIsoHome.appendingPathComponent(".gemini/jetski-standalone-oauth-token")
            try? FileManager.default.createDirectory(at: ideSentinel.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? "keep-desktop-token".data(using: .utf8)?.write(to: ideSentinel)
            let ideIsoDB = ideIsoHome.appendingPathComponent("Library/Application Support/Antigravity IDE/User/globalStorage/state.vscdb")
            try? FileManager.default.createDirectory(at: ideIsoDB.deletingLastPathComponent(), withIntermediateDirectories: true)
            var isoDBPtr: OpaquePointer?
            if sqlite3_open(ideIsoDB.path, &isoDBPtr) == SQLITE_OK, let isoDBPtr {
                sqlite3_exec(isoDBPtr, "CREATE TABLE ItemTable (key TEXT PRIMARY KEY, value TEXT);", nil, nil, nil)
                sqlite3_close(isoDBPtr)
            }
            try? AntigravityCredentialStore.applyHostCredentials(
                hostFolder: "Antigravity IDE",
                account: personalAccount,
                appVersion: "2.40.0",
                requireSQLite: true,
                syncKeychain: false,
                syncDesktopStandaloneToken: false,
                homeDir: ideIsoHome
            )
            let ideSentinelAfter = (try? String(contentsOf: ideSentinel, encoding: .utf8)) ?? ""
            check(ideSentinelAfter == "keep-desktop-token", "IDE host credential apply never overwrites Desktop jetski-standalone-oauth-token")
        }

        exit(tracker.hasFailed ? 1 : 0)
    }

    private static func spawnMockGeminiOmahaServer(payload: Data, sha256Hex: String) -> UInt16? {
        let listenFd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard listenFd >= 0 else { return nil }
        var yes: Int32 = 1
        setsockopt(listenFd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let bindOk = withUnsafePointer(to: &addr) { ptr -> Int32 in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.bind(listenFd, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindOk == 0, Darwin.listen(listenFd, 8) == 0 else {
            close(listenFd)
            return nil
        }

        var boundAddr = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &boundAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                getsockname(listenFd, sa, &len)
            }
        }
        let port = UInt16(bigEndian: boundAddr.sin_port)

        let omahaText = """
        )]}'
        {"response":{"protocol":"3.1","app":[{"appid":"com.google.geminimacos","status":"ok","cohort":"1:3j3x/4129:","cohortname":"Rollout - Prod","updatecheck":{"status":"ok","urls":{"url":[{"codebase":"http://127.0.0.1:\(port)/dl/"}]},"manifest":{"version":"1.159.4.1815","packages":{"package":[{"name":"Gemini-1.159.4.1815.dmg","size":\(payload.count),"hash_sha256":"\(sha256Hex)","required":true}]}}}}]}}
        """
        let omahaData = Data(omahaText.utf8)

        DispatchQueue.global(qos: .userInitiated).async {
            for _ in 0..<2 {
                let clientFd = Darwin.accept(listenFd, nil, nil)
                guard clientFd >= 0 else { break }
                var buf = [UInt8](repeating: 0, count: 4096)
                let n = Darwin.recv(clientFd, &buf, buf.count, 0)
                let reqText = n > 0 ? (String(bytes: buf[0..<n], encoding: .utf8) ?? "") : ""
                let body: Data
                let contentType: String
                if reqText.contains("/service/update2/json") {
                    body = omahaData
                    contentType = "application/json"
                } else {
                    body = payload
                    contentType = "application/octet-stream"
                }
                let header = "HTTP/1.1 200 OK\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
                _ = Data(header.utf8).withUnsafeBytes { raw in
                    Darwin.send(clientFd, raw.baseAddress, header.utf8.count, 0)
                }
                _ = body.withUnsafeBytes { raw in
                    Darwin.send(clientFd, raw.baseAddress, body.count, 0)
                }
                close(clientFd)
            }
            close(listenFd)
        }
        return port
    }

    private static func spawnMockListener(response: [UInt8]) -> UInt16? {
        let listenFd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard listenFd >= 0 else { return nil }
        var yes: Int32 = 1
        setsockopt(listenFd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let bindOk = withUnsafePointer(to: &addr) { ptr -> Int32 in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.bind(listenFd, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindOk == 0, Darwin.listen(listenFd, 1) == 0 else {
            close(listenFd)
            return nil
        }

        var boundAddr = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &boundAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                getsockname(listenFd, sa, &len)
            }
        }
        let port = UInt16(bigEndian: boundAddr.sin_port)

        DispatchQueue.global(qos: .userInitiated).async {
            let clientFd = Darwin.accept(listenFd, nil, nil)
            if clientFd >= 0 {
                var buf = [UInt8](repeating: 0, count: 64)
                _ = Darwin.recv(clientFd, &buf, buf.count, 0)
                _ = response.withUnsafeBytes { raw in
                    Darwin.send(clientFd, raw.baseAddress, response.count, 0)
                }
                close(clientFd)
            }
            close(listenFd)
        }
        return port
    }

    private static func spawnMockUpdateServer(payload: Data, sha256: String) -> UInt16? {
        let listenFd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard listenFd >= 0 else { return nil }
        var yes: Int32 = 1
        setsockopt(listenFd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let bindOk = withUnsafePointer(to: &addr) { ptr -> Int32 in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.bind(listenFd, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindOk == 0, Darwin.listen(listenFd, 8) == 0 else {
            close(listenFd)
            return nil
        }

        var boundAddr = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &boundAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                getsockname(listenFd, sa, &len)
            }
        }
        let port = UInt16(bigEndian: boundAddr.sin_port)

        let manifestText = """
        {
          "version": "0.2.0",
          "tag": "v0.2.0",
          "minMacOS": "13.0",
          "dmg": {
            "fileName": "test.dmg",
            "url": "http://127.0.0.1:\(port)/test.dmg",
            "sha256": "\(sha256)",
            "size": \(payload.count)
          }
        }
        """
        let manifestData = Data(manifestText.utf8)

        DispatchQueue.global(qos: .userInitiated).async {
            for _ in 0..<3 {
                let clientFd = Darwin.accept(listenFd, nil, nil)
                guard clientFd >= 0 else { break }
                var buf = [UInt8](repeating: 0, count: 2048)
                let n = Darwin.recv(clientFd, &buf, buf.count, 0)
                let reqText = n > 0 ? (String(bytes: buf[0..<n], encoding: .utf8) ?? "") : ""
                let body: Data
                let contentType: String
                if reqText.contains("GET /latest.json") {
                    body = manifestData
                    contentType = "application/json"
                } else {
                    body = payload
                    contentType = "application/octet-stream"
                }
                let header = "HTTP/1.1 200 OK\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
                _ = Data(header.utf8).withUnsafeBytes { raw in
                    Darwin.send(clientFd, raw.baseAddress, header.utf8.count, 0)
                }
                _ = body.withUnsafeBytes { raw in
                    Darwin.send(clientFd, raw.baseAddress, body.count, 0)
                }
                close(clientFd)
            }
            close(listenFd)
        }
        return port
    }

    private static func spawnMockAntigravityServer(payload: Data, sha512Base64: String) -> UInt16? {
        let listenFd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard listenFd >= 0 else { return nil }
        var yes: Int32 = 1
        setsockopt(listenFd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let bindOk = withUnsafePointer(to: &addr) { ptr -> Int32 in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.bind(listenFd, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindOk == 0, Darwin.listen(listenFd, 8) == 0 else {
            close(listenFd)
            return nil
        }

        var boundAddr = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &boundAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                getsockname(listenFd, sa, &len)
            }
        }
        let port = UInt16(bigEndian: boundAddr.sin_port)

        let yamlText = """
        version: 2.36.0
        files:
          - url: http://127.0.0.1:\(port)/Antigravity.zip
            sha512: \(sha512Base64)
            size: \(payload.count)
        path: Antigravity.zip
        sha512: \(sha512Base64)
        """
        let yamlData = Data(yamlText.utf8)

        DispatchQueue.global(qos: .userInitiated).async {
            for _ in 0..<3 {
                let clientFd = Darwin.accept(listenFd, nil, nil)
                guard clientFd >= 0 else { break }
                var buf = [UInt8](repeating: 0, count: 2048)
                let n = Darwin.recv(clientFd, &buf, buf.count, 0)
                let reqText = n > 0 ? (String(bytes: buf[0..<n], encoding: .utf8) ?? "") : ""
                let body: Data
                let contentType: String
                if reqText.contains("GET /latest-arm64-mac.yml") {
                    body = yamlData
                    contentType = "text/yaml"
                } else {
                    body = payload
                    contentType = "application/zip"
                }
                let header = "HTTP/1.1 200 OK\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
                _ = Data(header.utf8).withUnsafeBytes { raw in
                    Darwin.send(clientFd, raw.baseAddress, header.utf8.count, 0)
                }
                _ = body.withUnsafeBytes { raw in
                    Darwin.send(clientFd, raw.baseAddress, body.count, 0)
                }
                close(clientFd)
            }
            close(listenFd)
        }
        return port
    }

    private static func spawnMockJSONServer(payload: Data) -> UInt16? {
        let listenFd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard listenFd >= 0 else { return nil }
        var yes: Int32 = 1
        setsockopt(listenFd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let bindOk = withUnsafePointer(to: &addr) { ptr -> Int32 in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.bind(listenFd, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindOk == 0, Darwin.listen(listenFd, 2) == 0 else {
            close(listenFd)
            return nil
        }

        var boundAddr = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &boundAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                getsockname(listenFd, sa, &len)
            }
        }
        let port = UInt16(bigEndian: boundAddr.sin_port)

        DispatchQueue.global(qos: .userInitiated).async {
            let clientFd = Darwin.accept(listenFd, nil, nil)
            if clientFd >= 0 {
                var buf = [UInt8](repeating: 0, count: 1024)
                _ = Darwin.recv(clientFd, &buf, buf.count, 0)
                let header = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(payload.count)\r\nConnection: close\r\n\r\n"
                _ = Data(header.utf8).withUnsafeBytes { raw in
                    Darwin.send(clientFd, raw.baseAddress, header.utf8.count, 0)
                }
                _ = payload.withUnsafeBytes { raw in
                    Darwin.send(clientFd, raw.baseAddress, payload.count, 0)
                }
                close(clientFd)
            }
            close(listenFd)
        }
        return port
    }
}
