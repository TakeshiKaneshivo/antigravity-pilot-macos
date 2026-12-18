import AppKit
import Foundation

@MainActor
final class AntigravityUpdateStore: ObservableObject {
    @Published var state: AntigravityUpdateState = .idle
    @Published var lastCheckedAt: Date?
    @Published var manualUpToDateEventCount: Int = 0
    @Published var openPopoverRequestCount: Int = 0
    var onUpdateAvailable: ((String, AntigravityUpdateManifest) -> Void)?

    let target: ProxyTargetApp
    let support: AppSupport
    private let lastCheckDefaultsKey: String
    private let checkIntervalSeconds: TimeInterval

    private var checkTask: Task<Void, Never>?
    private var updateTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var updateGeneration = 0
    private weak var activeAppModel: AppModel?
    private var periodicTimer: Timer?
    private var cachedAvailableState: AntigravityUpdateState?
    private var lastAttemptAt: Date?
    private var lastAttemptFailed = false
    private var consecutiveSilentFailures = 0
    private var configProvider: (@MainActor () -> ProxyConfig)?

    init(target: ProxyTargetApp = .antigravity, support: AppSupport = AppSupport()) {
        self.target = target
        self.support = support
        switch target {
        case .antigravity:
            self.lastCheckDefaultsKey = "pilot.lastAntigravityUpdateCheckTimestamp"
            self.checkIntervalSeconds = UpdateCheckPolicy.antigravityIntervalSeconds
        case .gemini:
            self.lastCheckDefaultsKey = "pilot.lastGeminiUpdateCheckTimestamp"
            self.checkIntervalSeconds = UpdateCheckPolicy.geminiIntervalSeconds
        }
        let ts = UserDefaults.standard.double(forKey: lastCheckDefaultsKey)
        if ts > 0 {
            self.lastCheckedAt = Date(timeIntervalSince1970: ts)
        }
    }

    func hasActionableUpdate(skippedVersion: String?) -> Bool {
        switch state {
        case .available(_, let manifest, _, _):
            return manifest.version != skippedVersion
        case .downloading, .verifying, .replacingAndRebuilding, .readyForManualInstall:
            return true
        case .idle, .checking, .upToDate, .failed:
            return false
        }
    }

    func startAutoCheckSchedule(configProvider: @escaping @MainActor () -> ProxyConfig) {
        self.configProvider = configProvider
        let updatesDir = support.updatesDirectory(for: target)
        Task.detached(priority: .utility) {
            AntigravityUpdateService.cleanupStaleFiles(in: updatesDir)
        }

        let initialDelayNs: UInt64 = target == .gemini ? 6_000_000_000 : 5_000_000_000
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: initialDelayNs)
            guard let self else { return }
            let cfg = configProvider()
            self.checkIfDue(config: cfg)
        }

        periodicTimer?.invalidate()
        periodicTimer = Timer.scheduledTimer(
            withTimeInterval: UpdateCheckPolicy.heartbeatIntervalSeconds,
            repeats: true
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let cfg = configProvider()
                self.checkIfDue(config: cfg)
            }
        }
    }

    func checkIfDue(config: ProxyConfig, forceRetryIfFailed: Bool = false) {
        guard config.autoCheckUpdates, !state.isBusy else { return }
        guard UpdateCheckPolicy.shouldRunSilentCheck(
            lastSuccessAt: lastCheckedAt,
            lastAttemptAt: lastAttemptAt,
            lastAttemptFailed: lastAttemptFailed,
            consecutiveFailures: consecutiveSilentFailures,
            successIntervalSeconds: checkIntervalSeconds,
            forceRetryOnRecovery: forceRetryIfFailed
        ) else {
            return
        }
        checkForUpdates(config: config, userInitiated: false)
    }

    func requestOpenUpdatePopover() {
        openPopoverRequestCount += 1
    }

    func checkForUpdates(config: ProxyConfig, userInitiated: Bool) {
        switch state {
        case .downloading, .verifying, .replacingAndRebuilding:
            return
        case .checking:
            if !userInitiated { return }
        default:
            break
        }

        retryTask?.cancel()
        retryTask = nil
        checkTask?.cancel()
        lastAttemptAt = Date()
        if userInitiated {
            state = .checking
        }

        let currentSupport = support
        let currentTarget = target
        let sourceAppURL = currentSupport.sourceApp(for: currentTarget)
        let lang = config.appLanguage
        let installedVersion = RuntimeBuilder.readBundleShortVersion(
            at: sourceAppURL.appendingPathComponent("Contents/Info.plist")
        )

        guard !installedVersion.isEmpty else {
            if userInitiated {
                state = .failed(
                    message: L10n.t(
                        "未检测到原版 \(sourceAppURL.path)",
                        "Original \(sourceAppURL.path) not found",
                        lang
                    ),
                    canRetry: true
                )
            } else if case .checking = state {
                state = .idle
            }
            return
        }

        checkTask = Task { [weak self] in
            guard let self else { return }
            do {
                let (result, route): (AntigravityFeedCheckResult, UpdateRoute)
                switch currentTarget {
                case .antigravity:
                    (result, route) = try await AntigravityUpdateService.fetchManifest(
                        sourceApp: sourceAppURL,
                        installedVersion: installedVersion,
                        config: config
                    )
                case .gemini:
                    (result, route) = try await GeminiUpdateService.fetchManifest(
                        sourceApp: sourceAppURL,
                        installedVersion: installedVersion,
                        config: config
                    )
                }
                try Task.checkCancellation()

                let now = Date()
                self.lastCheckedAt = now
                self.lastAttemptFailed = false
                self.consecutiveSilentFailures = 0
                UserDefaults.standard.set(now.timeIntervalSince1970, forKey: self.lastCheckDefaultsKey)

                switch result {
                case .updateAvailable(let manifest):
                    if let remoteVer = AppVersion(manifest.version),
                       let localVer = AppVersion(installedVersion),
                       remoteVer > localVer {
                        let eligibility: AntigravityInstallEligibility = switch currentTarget {
                        case .antigravity:
                            AntigravityUpdateService.checkInstallEligibility(
                                sourceApp: sourceAppURL,
                                lang: lang
                            )
                        case .gemini:
                            GeminiUpdateService.checkInstallEligibility(
                                sourceApp: sourceAppURL,
                                lang: lang
                            )
                        }
                        let nextState = AntigravityUpdateState.available(
                            installedVersion: installedVersion,
                            manifest: manifest,
                            route: route,
                            eligibility: eligibility
                        )
                        self.cachedAvailableState = nextState
                        self.state = nextState
                        if !userInitiated {
                            self.onUpdateAvailable?(installedVersion, manifest)
                        }
                    } else {
                        self.cachedAvailableState = nil
                        self.state = .upToDate(installedVersion: installedVersion, checkedAt: now, route: route)
                        if userInitiated {
                            self.manualUpToDateEventCount += 1
                        }
                    }
                case .upToDate:
                    self.cachedAvailableState = nil
                    self.state = .upToDate(installedVersion: installedVersion, checkedAt: now, route: route)
                    if userInitiated {
                        self.manualUpToDateEventCount += 1
                    }
                }
            } catch is CancellationError {
                if case .checking = self.state {
                    self.state = self.cachedAvailableState ?? .idle
                }
            } catch {
                self.lastAttemptFailed = true
                if userInitiated {
                    self.state = .failed(message: error.localizedDescription, canRetry: true)
                } else {
                    if case .checking = self.state {
                        self.state = self.cachedAvailableState ?? .idle
                    }
                    self.consecutiveSilentFailures += 1
                    if UpdateCheckPolicy.shouldScheduleRetry(consecutiveFailures: self.consecutiveSilentFailures) {
                        self.scheduleSilentRetry(fallbackConfig: config)
                    }
                }
            }
        }
    }

    private func scheduleSilentRetry(fallbackConfig: ProxyConfig) {
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            let delayNs = UInt64(UpdateCheckPolicy.failureRetryIntervalSeconds * 1_000_000_000)
            try? await Task.sleep(nanoseconds: delayNs)
            guard !Task.isCancelled, let self else { return }
            let cfg = self.configProvider?() ?? fallbackConfig
            self.checkIfDue(config: cfg)
        }
    }

    func startUpdateAndRebuild(appModel: AppModel, onLaunchComplete: (() -> Void)? = nil) {
        guard !state.isBusy, !appModel.isAnyOperationBusy else { return }
        guard let manifest = state.activeManifest else { return }

        let currentConfig = appModel.config
        let lang = currentConfig.appLanguage
        let currentSupport = support
        let currentTarget = target
        let sourceAppURL = currentSupport.sourceApp(for: currentTarget)
        let targetName = currentTarget.displayName

        let initialRoute: UpdateRoute
        let eligibility: AntigravityInstallEligibility
        switch state {
        case .available(_, _, let route, let elig):
            initialRoute = route
            eligibility = elig
            cachedAvailableState = state
        default:
            initialRoute = .direct
            eligibility = switch currentTarget {
            case .antigravity:
                AntigravityUpdateService.checkInstallEligibility(
                    sourceApp: sourceAppURL,
                    lang: lang
                )
            case .gemini:
                GeminiUpdateService.checkInstallEligibility(
                    sourceApp: sourceAppURL,
                    lang: lang
                )
            }
        }

        updateTask?.cancel()
        updateGeneration += 1
        let gen = updateGeneration
        activeAppModel = appModel
        appModel.isExternalOperationActive = true
        state = .downloading(
            manifest: manifest,
            downloadedBytes: 0,
            totalBytes: manifest.size ?? 0,
            route: initialRoute
        )

        let updatesDir = currentSupport.updatesDirectory(for: currentTarget)
        let sharedPending = currentTarget == .antigravity ? currentSupport.antigravitySharedPendingZipURL : nil
        let allowInsecureHTTP: Bool = switch currentTarget {
        case .antigravity:
            AntigravityUpdateService.resolvedFeedURL(from: sourceAppURL).allowInsecureHTTP
        case .gemini:
            GeminiUpdateService.resolvedEndpointURL().allowInsecureHTTP
        }

        updateTask = Task { [weak self] in
            guard let self else { return }
            var activeRoute = initialRoute
            var stagingRootToClean: URL?
            defer {
                if let stagingRootToClean {
                    try? FileManager.default.removeItem(at: stagingRootToClean)
                }
                if self.updateGeneration == gen {
                    appModel.isExternalOperationActive = false
                    if self.activeAppModel === appModel {
                        self.activeAppModel = nil
                    }
                }
            }

            @MainActor func ensureActive() throws {
                guard !Task.isCancelled, self.updateGeneration == gen else {
                    throw CancellationError()
                }
            }

            do {
                let (packageURL, downloadRoute): (URL, UpdateRoute)
                switch currentTarget {
                case .antigravity:
                    (packageURL, downloadRoute) = try await AntigravityUpdateService.downloadAndVerifyZip(
                        manifest: manifest,
                        config: currentConfig,
                        updatesDir: updatesDir,
                        sharedPendingZipURL: sharedPending,
                        allowInsecureHTTP: allowInsecureHTTP
                    ) { downloaded, total, route in
                        Task { @MainActor [weak self] in
                            guard let self, self.updateGeneration == gen else { return }
                            if case .downloading = self.state {
                                self.state = .downloading(
                                    manifest: manifest,
                                    downloadedBytes: downloaded,
                                    totalBytes: total,
                                    route: route
                                )
                            }
                        }
                    }
                case .gemini:
                    (packageURL, downloadRoute) = try await GeminiUpdateService.downloadAndVerifyDMG(
                        manifest: manifest,
                        config: currentConfig,
                        updatesDir: updatesDir,
                        allowInsecureHTTP: allowInsecureHTTP
                    ) { downloaded, total, route in
                        Task { @MainActor [weak self] in
                            guard let self, self.updateGeneration == gen else { return }
                            if case .downloading = self.state {
                                self.state = .downloading(
                                    manifest: manifest,
                                    downloadedBytes: downloaded,
                                    totalBytes: total,
                                    route: route
                                )
                            }
                        }
                    }
                }
                activeRoute = downloadRoute
                try ensureActive()

                switch eligibility {
                case .manualFallbackRequired(let reason):
                    self.state = .readyForManualInstall(manifest: manifest, zipURL: packageURL, reason: reason)
                    return

                case .inPlaceSupported(let targetApp):
                    let stagingRoot = updatesDir.appendingPathComponent("staging-\(UUID().uuidString)", isDirectory: true)
                    stagingRootToClean = stagingRoot

                    self.state = .verifying(
                        manifest: manifest,
                        stage: currentTarget == .gemini
                            ? L10n.t("正在挂载 DMG 并校验 Google 官方签名...", "Mounting DMG & verifying Google signature...", lang)
                            : L10n.t("正在解压并校验 Google 官方签名...", "Extracting & verifying Google signature...", lang)
                    )
                    let stagedApp = try await Task.detached(priority: .userInitiated) {
                        switch currentTarget {
                        case .antigravity:
                            return try AntigravityUpdateService.extractAndVerifyApp(
                                zipURL: packageURL,
                                manifest: manifest,
                                stagingRoot: stagingRoot,
                                requireOfficialSignature: true,
                                lang: lang
                            )
                        case .gemini:
                            return try GeminiUpdateService.extractAndVerifyAppFromDMG(
                                dmgURL: packageURL,
                                manifest: manifest,
                                stagingRoot: stagingRoot,
                                requireOfficialSignature: true,
                                lang: lang
                            )
                        }
                    }.value
                    try ensureActive()

                    let instances = RunningInstanceManager.detectRunningInstances(for: currentTarget, support: currentSupport)
                    if appModel.selectedTarget == currentTarget {
                        appModel.runningInstances = instances
                    }
                    if !instances.isEmpty {
                        self.state = .replacingAndRebuilding(
                            manifest: manifest,
                            stage: L10n.t("正在优雅退出运行中的 \(targetName)...", "Gracefully quitting running \(targetName)...", lang)
                        )
                        let exited = await RunningInstanceManager.terminateGracefully(instances, timeoutSeconds: 5.0)
                        appModel.refreshRunningInstances()
                        if !exited {
                            throw AntigravityUpdateError.runningInstancesNotExited(L10n.t(
                                "旧版 \(targetName) 未能在 5 秒内退出，请手动 Cmd + Q 退出后重试。",
                                "\(targetName) did not exit within 5s. Quit with Cmd + Q and try again.",
                                lang
                            ))
                        }
                        try ensureActive()
                    }

                    self.state = .replacingAndRebuilding(
                        manifest: manifest,
                        stage: L10n.t("正在原子更新原版 \(targetName)...", "Atomically updating original \(targetName)...", lang)
                    )
                    try await Task.detached(priority: .userInitiated) {
                        switch currentTarget {
                        case .antigravity:
                            try AntigravityUpdateService.atomicallyReplaceSourceApp(
                                stagedApp: stagedApp,
                                targetApp: targetApp,
                                lang: lang
                            )
                        case .gemini:
                            try GeminiUpdateService.atomicallyReplaceSourceApp(
                                stagedApp: stagedApp,
                                targetApp: targetApp,
                                lang: lang
                            )
                        }
                    }.value
                    try? FileManager.default.removeItem(at: stagingRoot)
                    stagingRootToClean = nil
                    if currentTarget == .antigravity {
                        try? FileManager.default.removeItem(at: currentSupport.runtimeShipItCacheDirectory)
                    }

                    appModel.refreshRuntimeStatus()
                    try ensureActive()

                    self.state = .replacingAndRebuilding(
                        manifest: manifest,
                        stage: L10n.t("正在重建并启动代理副本...", "Rebuilding & launching proxy copy...", lang)
                    )
                    _ = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<BuildApplyOutcome, Error>) in
                        DispatchQueue.global(qos: .userInitiated).async {
                            do {
                                let builder = RuntimeBuilder(config: currentConfig, target: currentTarget, support: currentSupport) { message in
                                    Task { @MainActor [weak self] in
                                        guard let self, self.updateGeneration == gen else { return }
                                        if case .replacingAndRebuilding = self.state {
                                            self.state = .replacingAndRebuilding(manifest: manifest, stage: message)
                                        }
                                    }
                                }
                                let outcome = try builder.applyAndLaunch(forceRebuild: true)
                                continuation.resume(returning: outcome)
                            } catch {
                                continuation.resume(throwing: error)
                            }
                        }
                    }

                    appModel.config.setSkippedVersion(nil, for: currentTarget)
                    appModel.savePreferencesOnly()
                    appModel.refreshRuntimeStatus()
                    appModel.refreshRunningInstances()
                    appModel.showSuccessFeedback(L10n.t(
                        zhHans: "已更新原版 \(targetName) 至 \(manifest.version) 并重建启动副本",
                        zhHant: "已更新原版 \(targetName) 至 \(manifest.version) 並重建啟動副本",
                        en: "Updated \(targetName) to \(manifest.version) & rebuilt runtime copy",
                        ru: "\(targetName) обновлён до \(manifest.version), копия пересобрана и запущена",
                        lang
                    ))

                    self.cachedAvailableState = nil
                    self.state = .upToDate(
                        installedVersion: manifest.version,
                        checkedAt: Date(),
                        route: activeRoute
                    )

                    if currentConfig.enableMenuBarMonitor {
                        onLaunchComplete?()
                    }
                }
            } catch is CancellationError {
                if self.updateGeneration == gen {
                    self.state = self.cachedAvailableState ?? .idle
                }
            } catch {
                if self.updateGeneration == gen {
                    appModel.refreshRuntimeStatus()
                    appModel.refreshRunningInstances()
                    self.state = .failed(message: error.localizedDescription, canRetry: true)
                }
            }
        }
    }

    func cancelDownload() {
        updateGeneration += 1
        updateTask?.cancel()
        updateTask = nil
        activeAppModel?.isExternalOperationActive = false
        activeAppModel = nil
        state = cachedAvailableState ?? .idle
    }

    func dismissFailure() {
        if case .failed = state {
            state = cachedAvailableState ?? .idle
        }
    }

    func revealManualInstallerInFinder() {
        if case .readyForManualInstall(_, let zipURL, _) = state {
            NSWorkspace.shared.activateFileViewerSelecting([zipURL])
        }
    }
}
