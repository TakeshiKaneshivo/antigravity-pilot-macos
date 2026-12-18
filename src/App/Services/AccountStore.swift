import AppKit
import Combine
import Foundation

@MainActor
final class AccountStore: ObservableObject {
    @Published private(set) var accounts: [ManagedAccount] = []
    @Published private(set) var activeHosts = ActiveHostsSnapshot()
    @Published private(set) var runningKind: RunningInstanceInfo.Kind?
    @Published private(set) var installedAntigravityVersion: String = ""
    @Published private(set) var isSwitching: Bool = false
    @Published private(set) var switchingAccountId: String?
    @Published private(set) var refreshingAccountIds: Set<String> = []
    @Published private(set) var isRefreshingAll: Bool = false
    @Published private(set) var isImportingLocal: Bool = false
    @Published private(set) var isOAuthInProgress: Bool = false
    @Published private(set) var activeOAuthURL: String?
    @Published private(set) var lastOAuthCompletedNonce: Int = 0
    @Published private(set) var isDaemonChecking: Bool = false
    @Published private(set) var rotationLogs: [AccountRotationLogEntry] = []
    @Published var automationConfig = AccountAutomationConfig()
    @Published var statusBanner: (text: String, isError: Bool)?

    nonisolated private static let ioLock = NSLock()
    private static let maxLogEntries = 30

    private let appModel: AppModel
    private let monitorStore: MonitorStore
    private var activeOAuthFlow: OAuthLoopbackFlow?
    private var autoRotateService: AccountAutoRotateService?
    private var cancellables = Set<AnyCancellable>()
    private var bannerDismissTask: Task<Void, Never>?

    init(appModel: AppModel, monitorStore: MonitorStore) {
        self.appModel = appModel
        self.monitorStore = monitorStore

        monitorStore.$userProfile
            .receive(on: DispatchQueue.main)
            .sink { [weak self] profile in
                guard let self else { return }
                if let email = profile?.email.trimmingCharacters(in: .whitespacesAndNewlines), !email.isEmpty {
                    let matchedId = self.accounts.first(where: { $0.email.caseInsensitiveCompare(email) == .orderedSame })?.id
                    self.activeHosts.app.activeEmail = email
                    self.activeHosts.app.activeAccountId = matchedId
                    self.syncActiveQuotaFromMonitorIfPossible(email: email)
                }
            }
            .store(in: &cancellables)

        monitorStore.$quotaPools
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, let email = self.monitorStore.userProfile?.email, !email.isEmpty else { return }
                self.syncActiveQuotaFromMonitorIfPossible(email: email)
            }
            .store(in: &cancellables)
    }

    var support: AppSupport { appModel.support }
    var proxyConfig: ProxyConfig { appModel.config }
    var lang: AppLanguage { appModel.config.appLanguage }

    var activeEmail: String? {
        activeHosts.app.activeEmail
    }

    // MARK: - Lifecycle & Daemon

    func load() {
        installedAntigravityVersion = AccountSwitchEngine.installedAntigravityVersion(support: support)
        accounts = Self.loadAllAccounts(support: support)
        automationConfig = Self.loadAutomationConfig(support: support)
        refreshHostStatus()
    }

    func startAutoRotateDaemon() {
        if autoRotateService == nil {
            autoRotateService = AccountAutoRotateService(accountStore: self)
        }
        autoRotateService?.start()
    }

    func stopAutoRotateDaemon() {
        autoRotateService?.stop()
    }

    func updateAutomationConfig(_ mutate: (inout AccountAutomationConfig) -> Void) {
        var next = automationConfig
        mutate(&next)
        automationConfig = next
        try? Self.saveAutomationConfig(next, support: support)
        autoRotateService?.notifyConfigChanged()
    }

    // MARK: - Non-Blocking Passive Host Detection (Zero Keychain Prompts)

    func refreshHostStatus() {
        let appSupport = support
        let snapshotAccounts = accounts
        let liveDesktopEmail = monitorStore.userProfile?.email.trimmingCharacters(in: .whitespacesAndNewlines)

        Task { [weak self] in
            let probe = await AccountSwitchEngine.detectRunningHosts(support: appSupport)
            let passive = await Task.detached(priority: .utility) { () -> (
                app: (id: String?, email: String?),
                ide: (id: String?, email: String?),
                agy: (id: String?, email: String?),
                plugin: (id: String?, email: String?)
            ) in
                let index = Self.readIndexFile(support: appSupport)
                return AntigravityCredentialStore.resolvePassiveActiveHosts(
                    accounts: snapshotAccounts,
                    index: index,
                    liveDesktopEmail: (liveDesktopEmail?.isEmpty == false) ? liveDesktopEmail : nil
                )
            }.value

            guard let self else { return }
            self.installedAntigravityVersion = probe.appVersion
            self.runningKind = probe.appKind
            self.activeHosts = ActiveHostsSnapshot(
                app: ActiveHostEntry(
                    host: .app,
                    isRunning: probe.appRunning,
                    activeEmail: passive.app.email,
                    activeAccountId: passive.app.id,
                    version: probe.appVersion
                ),
                ide: ActiveHostEntry(
                    host: .ide,
                    isRunning: probe.ideRunning,
                    activeEmail: passive.ide.email,
                    activeAccountId: passive.ide.id,
                    version: probe.ideVersion
                ),
                agy: ActiveHostEntry(
                    host: .agy,
                    isRunning: probe.agyRunning,
                    activeEmail: passive.agy.email,
                    activeAccountId: passive.agy.id,
                    version: nil
                ),
                plugin: ActiveHostEntry(
                    host: .plugin,
                    isRunning: probe.pluginRunning,
                    activeEmail: passive.plugin.email,
                    activeAccountId: passive.plugin.id,
                    version: nil
                )
            )
        }
    }

    // MARK: - Vault & Automation Config Persistence (0600 Atomic + NSLock)

    nonisolated static func readIndexFile(support: AppSupport) -> AccountIndexFile? {
        ioLock.lock()
        defer { ioLock.unlock() }
        guard let data = try? Data(contentsOf: support.accountsIndexURL) else { return nil }
        return try? JSONDecoder().decode(AccountIndexFile.self, from: data)
    }

    nonisolated static func loadAllAccounts(support: AppSupport) -> [ManagedAccount] {
        ioLock.lock()
        defer { ioLock.unlock() }

        let fm = FileManager.default
        let accountsDir = support.accountsDirectory
        guard fm.fileExists(atPath: accountsDir.path) else { return [] }

        let decoder = JSONDecoder()
        if let indexData = try? Data(contentsOf: support.accountsIndexURL),
           let index = try? decoder.decode(AccountIndexFile.self, from: indexData) {
            var loaded: [ManagedAccount] = []
            for entry in index.accounts {
                guard ManagedAccount.isSafeAccountId(entry.id) else { continue }
                let fileURL = accountsDir.appendingPathComponent("\(entry.id).json")
                if let data = try? Data(contentsOf: fileURL),
                   let account = try? decoder.decode(ManagedAccount.self, from: data) {
                    loaded.append(account)
                }
            }
            return loaded
        }

        guard let entries = try? fm.contentsOfDirectory(at: accountsDir, includingPropertiesForKeys: nil) else {
            return []
        }
        var loaded: [ManagedAccount] = []
        for url in entries
            where url.pathExtension == "json"
            && url.lastPathComponent != "index.json"
            && url.lastPathComponent != "automation.json" {
            if let data = try? Data(contentsOf: url),
               let account = try? decoder.decode(ManagedAccount.self, from: data) {
                loaded.append(account)
            }
        }
        return loaded.sorted { $0.createdAtEpoch < $1.createdAtEpoch }
    }

    nonisolated static func saveAccount(_ account: ManagedAccount, support: AppSupport) throws {
        guard ManagedAccount.isSafeAccountId(account.id) else {
            throw NSError(
                domain: "AntigravityPilot.AccountStore",
                code: 400,
                userInfo: [NSLocalizedDescriptionKey: "Invalid account ID: \(account.id)"]
            )
        }
        ioLock.lock()
        defer { ioLock.unlock() }

        try AppSupport.ensurePrivateDirectory(support.accountsDirectory)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let entityData = try encoder.encode(account)
        let entityURL = support.accountsDirectory.appendingPathComponent("\(account.id).json")
        try AppSupport.atomicWriteSecure(entityData, to: entityURL)

        var index: AccountIndexFile
        if let existingData = try? Data(contentsOf: support.accountsIndexURL),
           let existing = try? JSONDecoder().decode(AccountIndexFile.self, from: existingData) {
            index = existing
        } else {
            index = AccountIndexFile()
        }

        let summary = AccountIndexEntry(
            id: account.id,
            email: account.email,
            name: account.name,
            disabled: account.disabled,
            createdAtEpoch: account.createdAtEpoch,
            lastUsedEpoch: account.lastUsedEpoch
        )
        if let pos = index.accounts.firstIndex(where: { $0.id == account.id }) {
            index.accounts[pos] = summary
        } else {
            index.accounts.append(summary)
        }

        let indexData = try encoder.encode(index)
        try AppSupport.atomicWriteSecure(indexData, to: support.accountsIndexURL)
    }

    nonisolated static func setActiveAccountId(_ id: String?, for target: AccountTargetHost, support: AppSupport) {
        ioLock.lock()
        defer { ioLock.unlock() }

        var index: AccountIndexFile
        if let existingData = try? Data(contentsOf: support.accountsIndexURL),
           let existing = try? JSONDecoder().decode(AccountIndexFile.self, from: existingData) {
            index = existing
        } else {
            index = AccountIndexFile()
        }
        index.setActiveAccountId(id, for: target)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let indexData = try? encoder.encode(index) {
            try? AppSupport.atomicWriteSecure(indexData, to: support.accountsIndexURL)
        }
    }

    nonisolated static func removeAccountFile(id: String, support: AppSupport) throws {
        guard ManagedAccount.isSafeAccountId(id) else {
            throw NSError(
                domain: "AntigravityPilot.AccountStore",
                code: 400,
                userInfo: [NSLocalizedDescriptionKey: "Invalid account ID: \(id)"]
            )
        }
        ioLock.lock()
        defer { ioLock.unlock() }

        let entityURL = support.accountsDirectory.appendingPathComponent("\(id).json")
        try? FileManager.default.removeItem(at: entityURL)

        if let existingData = try? Data(contentsOf: support.accountsIndexURL),
           var index = try? JSONDecoder().decode(AccountIndexFile.self, from: existingData) {
            index.accounts.removeAll { $0.id == id }
            if index.currentAccountId == id { index.currentAccountId = nil }
            if index.currentAppAccountId == id { index.currentAppAccountId = nil }
            if index.currentIdeAccountId == id { index.currentIdeAccountId = nil }
            if index.currentAgyAccountId == id { index.currentAgyAccountId = nil }
            if index.currentAcpAccountId == id { index.currentAcpAccountId = nil }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let indexData = try encoder.encode(index)
            try AppSupport.atomicWriteSecure(indexData, to: support.accountsIndexURL)
        }
    }

    nonisolated static func loadAutomationConfig(support: AppSupport) -> AccountAutomationConfig {
        ioLock.lock()
        defer { ioLock.unlock() }
        guard let data = try? Data(contentsOf: support.accountAutomationConfigURL),
              let cfg = try? JSONDecoder().decode(AccountAutomationConfig.self, from: data) else {
            return AccountAutomationConfig()
        }
        return cfg
    }

    nonisolated static func saveAutomationConfig(_ config: AccountAutomationConfig, support: AppSupport) throws {
        ioLock.lock()
        defer { ioLock.unlock() }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        try AppSupport.atomicWriteSecure(data, to: support.accountAutomationConfigURL)
    }

    private func upsertAccountInMemoryAndDisk(_ account: ManagedAccount) throws {
        try Self.saveAccount(account, support: support)
        if let idx = accounts.firstIndex(where: { $0.id == account.id }) {
            accounts[idx] = account
        } else {
            accounts.append(account)
        }
    }

    /// Applies an incremental field update to an existing account without overwriting unrelated concurrent changes
    /// or resurrecting an account that was deleted while an async request was in flight.
    @discardableResult
    private func mutateExistingAccountInMemoryAndDisk(
        id: String,
        _ mutate: (inout ManagedAccount) -> Void
    ) -> ManagedAccount? {
        guard let idx = accounts.firstIndex(where: { $0.id == id }) else {
            return nil
        }
        var updated = accounts[idx]
        mutate(&updated)
        try? Self.saveAccount(updated, support: support)
        if let freshIdx = accounts.firstIndex(where: { $0.id == id }) {
            accounts[freshIdx] = updated
        }
        return updated
    }

    func activeHostBadges(for account: ManagedAccount) -> [AccountTargetHost] {
        activeHosts.activeHosts(for: account)
    }

    func isActiveAccount(_ account: ManagedAccount, for target: AccountTargetHost = .app) -> Bool {
        if target == .all {
            return !activeHosts.activeHosts(for: account).isEmpty
        }
        let entry = activeHosts.entry(for: target)
        if let id = entry.activeAccountId, id == account.id {
            return true
        }
        if let email = entry.activeEmail,
           !email.isEmpty,
           email.caseInsensitiveCompare(account.email) == .orderedSame {
            return true
        }
        return false
    }

    // MARK: - Local Read-Only Import (All 4 Hosts)

    func importFromLocalClient() {
        guard !isImportingLocal else { return }
        isImportingLocal = true
        Task {
            defer { isImportingLocal = false }
            let tokens = await Task.detached(priority: .userInitiated) {
                AntigravityCredentialStore.discoverAllLocalRefreshTokens()
            }.value

            guard !tokens.isEmpty else {
                showBanner(
                    L10n.t(
                        zhHans: "未在本地 Desktop / IDE / CLI / ACP 检测到已登录账号",
                        zhHant: "未在本機 Desktop / IDE / CLI / ACP 偵測到已登入帳號",
                        en: "No logged-in Antigravity account found locally",
                        ru: "Локальные аккаунты Antigravity не найдены",
                        lang
                    ),
                    isError: true
                )
                return
            }

            var importedCount = 0
            var lastErr: String?
            for rt in tokens {
                do {
                    _ = try await addOrUpdateAccount(refreshToken: rt, preferredClientKey: nil)
                    importedCount += 1
                } catch {
                    lastErr = error.localizedDescription
                }
            }

            refreshHostStatus()
            if importedCount > 0 {
                showBanner(
                    L10n.t(
                        zhHans: "已从本机导入 \(importedCount) 个账号并刷新额度",
                        zhHant: "已從本機匯入 \(importedCount) 個帳號並重新整理額度",
                        en: "Imported \(importedCount) local account(s) and refreshed quotas",
                        ru: "Импортировано локальных аккаунтов: \(importedCount)",
                        lang
                    ),
                    isError: false
                )
            } else {
                showBanner(lastErr ?? L10n.t("本机导入失败", "Local import failed", lang), isError: true)
            }
        }
    }

    // MARK: - OAuth Loopback Login & Manual Code / Refresh Token

    func startOAuthLogin(clientKind: OAuthClientKind = .standard, openBrowser: Bool = true) {
        cancelOAuthLogin()
        do {
            let flow = try OAuthLoopbackFlow(clientKind: clientKind)
            activeOAuthFlow = flow
            activeOAuthURL = flow.authURL.absoluteString
            isOAuthInProgress = true
            if openBrowser {
                NSWorkspace.shared.open(flow.authURL)
            } else {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(flow.authURL.absoluteString, forType: .string)
            }

            Task { [weak self] in
                guard let self else { return }
                do {
                    let code = try await flow.waitForAuthorizationCode()
                    let token = try await GoogleOAuthService.exchangeCode(
                        code: code,
                        redirectURI: flow.redirectURI,
                        clientKind: flow.clientKind,
                        config: self.proxyConfig
                    )
                    let saved = try await self.saveAccountFromTokenInfo(token)
                    self.clearOAuthFlowState()
                    self.lastOAuthCompletedNonce += 1
                    self.showBanner(
                        L10n.t(
                            zhHans: "已添加账号：\(saved.email)",
                            zhHant: "已新增帳號：\(saved.email)",
                            en: "Added account: \(saved.email)",
                            ru: "Аккаунт добавлен: \(saved.email)",
                            self.lang
                        ),
                        isError: false
                    )
                } catch GoogleOAuthError.cancelled {
                    self.clearOAuthFlowState()
                } catch {
                    self.clearOAuthFlowState()
                    self.showBanner(error.localizedDescription, isError: true)
                }
            }
        } catch {
            showBanner(error.localizedDescription, isError: true)
        }
    }

    func submitManualOAuthInput(_ rawInput: String) async throws {
        guard let flow = activeOAuthFlow else {
            throw GoogleOAuthError.invalidCallbackURL("No active OAuth session. Click Start OAuth first.")
        }
        let parsed = try GoogleOAuthService.parseManualOAuthInput(rawInput)
        if let providedState = parsed.state, providedState != flow.state {
            throw GoogleOAuthError.stateMismatch
        }
        flow.completeManually(with: parsed.code)
    }

    func cancelOAuthLogin() {
        activeOAuthFlow?.cancel()
        clearOAuthFlowState()
    }

    func openActiveOAuthURLInBrowser() {
        guard let urlStr = activeOAuthURL, let url = URL(string: urlStr) else { return }
        NSWorkspace.shared.open(url)
    }

    private func clearOAuthFlowState() {
        activeOAuthFlow = nil
        activeOAuthURL = nil
        isOAuthInProgress = false
    }

    @discardableResult
    func addOrUpdateAccount(refreshToken: String, preferredClientKey: String?) async throws -> ManagedAccount {
        let trimmed = refreshToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw GoogleOAuthError.emptyInput
        }
        let refreshed = try await GoogleOAuthService.refreshAccessToken(
            refreshToken: trimmed,
            preferredClientKey: preferredClientKey,
            config: proxyConfig
        )
        return try await saveAccountFromTokenInfo(refreshed)
    }

    private func saveAccountFromTokenInfo(_ tokenInfo: AccountTokenInfo) async throws -> ManagedAccount {
        let profile = try await GoogleOAuthService.fetchUserInfo(accessToken: tokenInfo.accessToken, config: proxyConfig)
        let normalizedEmail = profile.email.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = Date().timeIntervalSince1970

        var account: ManagedAccount
        if let existing = accounts.first(where: { $0.email.caseInsensitiveCompare(normalizedEmail) == .orderedSame }) {
            var updated = existing
            var mergedToken = tokenInfo
            if mergedToken.projectId == nil {
                mergedToken.projectId = existing.token.projectId
            }
            updated.name = profile.name ?? existing.name
            updated.token = mergedToken
            updated.disabled = false
            updated.disabledReason = nil
            account = updated
        } else {
            account = ManagedAccount(
                id: "acc-\(UUID().uuidString.lowercased())",
                email: normalizedEmail,
                name: profile.name,
                disabled: false,
                disabledReason: nil,
                token: tokenInfo,
                deviceProfile: AccountDeviceProfile.generate(),
                quota: nil,
                createdAtEpoch: now,
                lastUsedEpoch: nil
            )
        }

        try upsertAccountInMemoryAndDisk(account)
        _ = await refreshQuota(for: account.id, silent: true)
        return accounts.first(where: { $0.id == account.id }) ?? account
    }

    // MARK: - Backup Import / Export (Antigravity-Manager Compatible)

    func importBackupJSON(from url: URL) async -> Int {
        do {
            let data = try Data(contentsOf: url)
            let result = await importBackupJSON(data: data)
            return result.imported
        } catch {
            showBanner(error.localizedDescription, isError: true)
            return 0
        }
    }

    @discardableResult
    func importBackupJSON(text: String) async -> (imported: Int, total: Int, lastError: String?) {
        do {
            let records = try AccountBackupParser.parse(text: text)
            return await importParsedBackupRecords(records)
        } catch {
            showBanner(error.localizedDescription, isError: true)
            return (0, 0, error.localizedDescription)
        }
    }

    @discardableResult
    func importBackupJSON(data: Data) async -> (imported: Int, total: Int, lastError: String?) {
        do {
            let records = try AccountBackupParser.parse(data: data)
            return await importParsedBackupRecords(records)
        } catch {
            showBanner(error.localizedDescription, isError: true)
            return (0, 0, error.localizedDescription)
        }
    }

    private func importParsedBackupRecords(_ records: [AccountBackupRecord]) async -> (imported: Int, total: Int, lastError: String?) {
        guard !records.isEmpty else {
            let msg = L10n.t("JSON 中未找到有效 refresh_token", "No valid refresh_token found in JSON", lang)
            showBanner(msg, isError: true)
            return (0, 0, msg)
        }
        var imported = 0
        var lastError: String?
        for rec in records {
            do {
                _ = try await addOrUpdateAccount(refreshToken: rec.refreshToken, preferredClientKey: rec.oauthClientKey)
                imported += 1
            } catch {
                lastError = error.localizedDescription
            }
        }
        refreshHostStatus()
        if imported > 0 {
            showBanner(
                L10n.t(
                    zhHans: "已导入 \(imported)/\(records.count) 个账号并刷新额度",
                    zhHant: "已匯入 \(imported)/\(records.count) 個帳號並重新整理額度",
                    en: "Imported \(imported)/\(records.count) account(s) and refreshed quotas",
                    ru: "Импортировано аккаунтов: \(imported)/\(records.count)",
                    lang
                ),
                isError: false
            )
        } else {
            showBanner(
                lastError ?? L10n.t("JSON 账号导入失败", "Failed to import accounts from JSON", lang),
                isError: true
            )
        }
        return (imported, records.count, lastError)
    }

    func exportBackupJSONData() throws -> Data {
        let records = accounts.map { acc in
            AccountBackupRecord(
                email: acc.email,
                refreshToken: acc.token.refreshToken,
                name: acc.name,
                oauthClientKey: acc.token.oauthClientKey
            )
        }
        let envelope = AccountBackupEnvelope(
            version: "1.0",
            exportedAt: Date().timeIntervalSince1970,
            accounts: records
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(envelope)
    }

    // MARK: - Quota Refresh (Single & Batch via Pilot Proxy)

    @discardableResult
    func refreshQuota(for accountId: String, silent: Bool = false) async -> Bool {
        guard let initialAccount = accounts.first(where: { $0.id == accountId }) else { return false }
        guard !refreshingAccountIds.contains(accountId) else { return false }
        refreshingAccountIds.insert(accountId)
        defer { refreshingAccountIds.remove(accountId) }

        var workingToken = initialAccount.token
        let accountEmail = initialAccount.email
        let config = proxyConfig
        let appVersion = installedAntigravityVersion
        var didRefreshToken = false

        func forceRefreshToken() async throws {
            let refreshed = try await GoogleOAuthService.refreshAccessToken(
                refreshToken: workingToken.refreshToken,
                preferredClientKey: workingToken.oauthClientKey,
                config: config
            )
            let preservedProject = workingToken.projectId
            workingToken = refreshed
            if workingToken.projectId == nil {
                workingToken.projectId = preservedProject
            }
            didRefreshToken = true
        }

        do {
            if workingToken.isExpiringSoon || workingToken.accessToken.isEmpty {
                try await forceRefreshToken()
            }

            var outcome = await GoogleOAuthService.fetchQuota(
                accessToken: workingToken.accessToken,
                existingProjectId: workingToken.projectId,
                installedAppVersion: appVersion,
                config: config
            )

            // Retry once with a fresh access_token on HTTP 401 before ever marking the account disabled
            if case .unauthorized = outcome, !didRefreshToken {
                try await forceRefreshToken()
                outcome = await GoogleOAuthService.fetchQuota(
                    accessToken: workingToken.accessToken,
                    existingProjectId: workingToken.projectId,
                    installedAppVersion: appVersion,
                    config: config
                )
            }

            switch outcome {
            case .success(let snapshot, let projectId):
                let finalToken: AccountTokenInfo = {
                    var t = workingToken
                    if let projectId, !projectId.isEmpty {
                        t.projectId = projectId
                    }
                    return t
                }()
                let persisted = mutateExistingAccountInMemoryAndDisk(id: accountId) { latest in
                    if didRefreshToken {
                        latest.token = finalToken
                    } else if let projectId, !projectId.isEmpty {
                        latest.token.projectId = projectId
                    }
                    latest.quota = snapshot
                    latest.disabled = false
                    latest.disabledReason = nil
                }
                if persisted != nil && !silent {
                    showBanner(
                        L10n.t(
                            zhHans: "已刷新 \(accountEmail) 配额",
                            zhHant: "已重新整理 \(accountEmail) 配額",
                            en: "Refreshed quota for \(accountEmail)",
                            ru: "Квоты обновлены: \(accountEmail)",
                            lang
                        ),
                        isError: false
                    )
                }
                return persisted != nil

            case .unauthorized(let reason), .needDisable(let reason):
                let persisted = mutateExistingAccountInMemoryAndDisk(id: accountId) { latest in
                    if didRefreshToken {
                        latest.token = workingToken
                    }
                    latest.disabled = true
                    latest.disabledReason = reason
                    var forbiddenQuota = latest.quota ?? AccountQuotaSnapshot(
                        gemini: AccountPoolQuota(),
                        claude: AccountPoolQuota(),
                        subscriptionTier: .unknown,
                        rawTier: nil,
                        isForbidden: true,
                        forbiddenReason: reason,
                        lastUpdatedEpoch: Date().timeIntervalSince1970
                    )
                    forbiddenQuota.isForbidden = true
                    forbiddenQuota.forbiddenReason = reason
                    forbiddenQuota.lastUpdatedEpoch = Date().timeIntervalSince1970
                    latest.quota = forbiddenQuota
                }
                if persisted != nil && !silent {
                    showBanner("\(accountEmail): \(reason)", isError: true)
                }
                return false

            case .transientError(let msg):
                if didRefreshToken {
                    _ = mutateExistingAccountInMemoryAndDisk(id: accountId) { latest in
                        latest.token = workingToken
                    }
                }
                if !silent {
                    showBanner(msg, isError: true)
                }
                return false
            }
        } catch GoogleOAuthError.tokenRevoked(let detail) {
            let reason = "Token revoked (\(String(detail.prefix(80))))"
            let persisted = mutateExistingAccountInMemoryAndDisk(id: accountId) { latest in
                latest.disabled = true
                latest.disabledReason = reason
            }
            if persisted != nil && !silent {
                showBanner(reason, isError: true)
            }
            return false
        } catch {
            if !silent {
                showBanner(error.localizedDescription, isError: true)
            }
            return false
        }
    }

    func refreshAllQuotas() {
        guard !isRefreshingAll, !accounts.isEmpty else { return }
        isRefreshingAll = true
        let ids = accounts.map { $0.id }
        Task {
            defer { isRefreshingAll = false }
            var succeeded = 0
            await withTaskGroup(of: Bool.self) { group in
                for id in ids {
                    group.addTask { [weak self] in
                        await self?.refreshQuota(for: id, silent: true) ?? false
                    }
                }
                for await ok in group {
                    if ok { succeeded += 1 }
                }
            }
            let failed = ids.count - succeeded
            if failed == 0 {
                showBanner(
                    L10n.t(
                        zhHans: "已刷新全部 \(succeeded) 个账号的 5h / 7d 配额",
                        zhHant: "已重新整理全部 \(succeeded) 個帳號的 5h / 7d 配額",
                        en: "Refreshed 5h / 7d quotas for all \(succeeded) account(s)",
                        ru: "Обновлены квоты 5ч / 7д для всех аккаунтов (\(succeeded))",
                        lang
                    ),
                    isError: false
                )
            } else if succeeded > 0 {
                showBanner(
                    L10n.t(
                        zhHans: "已刷新 \(succeeded)/\(ids.count) 个账号，\(failed) 个失败",
                        zhHant: "已重新整理 \(succeeded)/\(ids.count) 個帳號，\(failed) 個失敗",
                        en: "Refreshed \(succeeded)/\(ids.count) account(s), \(failed) failed",
                        ru: "Обновлено \(succeeded)/\(ids.count), ошибок: \(failed)",
                        lang
                    ),
                    isError: true
                )
            } else {
                showBanner(
                    L10n.t(
                        zhHans: "全部 \(ids.count) 个账号刷新失败，请检查网络与代理",
                        zhHant: "全部 \(ids.count) 個帳號重新整理失敗，請檢查網路與代理",
                        en: "Failed to refresh all \(ids.count) account(s); check proxy connectivity",
                        ru: "Не удалось обновить аккаунты (\(ids.count)); проверьте прокси",
                        lang
                    ),
                    isError: true
                )
            }
        }
    }

    // MARK: - Multi-Host Account Switching & Daemon Auto-Rotation

    func switchAccount(
        _ account: ManagedAccount,
        target: AccountTargetHost = .app,
        mode: AccountSwitchMode = .auto,
        isAutomatic: Bool = false,
        autoReason: String? = nil
    ) {
        guard !isSwitching else { return }
        isSwitching = true
        switchingAccountId = account.id

        Task {
            defer {
                isSwitching = false
                switchingAccountId = nil
            }
            _ = await executeSwitch(
                account: account,
                target: target,
                mode: mode,
                isAutomatic: isAutomatic,
                autoReason: autoReason
            )
        }
    }

    @discardableResult
    private func executeSwitch(
        account: ManagedAccount,
        target: AccountTargetHost,
        mode: AccountSwitchMode,
        isAutomatic: Bool,
        autoReason: String?
    ) async -> Bool {
        var targetAcc = account
        let config = proxyConfig
        let appSupport = support
        let syncCLI = automationConfig.syncCliOnSwitch
        let prevEmail = activeHosts.entry(for: target).activeEmail

        do {
            if targetAcc.token.isExpiringSoon || targetAcc.token.accessToken.isEmpty {
                let refreshed = try await GoogleOAuthService.refreshAccessToken(
                    refreshToken: targetAcc.token.refreshToken,
                    preferredClientKey: targetAcc.token.oauthClientKey,
                    config: config
                )
                let preservedProject = targetAcc.token.projectId
                targetAcc.token = refreshed
                if targetAcc.token.projectId == nil {
                    targetAcc.token.projectId = preservedProject
                }
                let updatedToken = targetAcc.token
                _ = mutateExistingAccountInMemoryAndDisk(id: targetAcc.id) { latest in
                    latest.token = updatedToken
                }
            }

            let result = try await AccountSwitchEngine.switchAccount(
                targetAcc,
                target: target,
                mode: mode,
                syncCliOnDesktopSwitch: syncCLI,
                support: appSupport
            )

            let usedNow = Date().timeIntervalSince1970
            targetAcc.lastUsedEpoch = usedNow
            _ = mutateExistingAccountInMemoryAndDisk(id: targetAcc.id) { latest in
                latest.lastUsedEpoch = usedNow
            }
            Self.setActiveAccountId(targetAcc.id, for: target, support: appSupport)
            if syncCLI && (target == .app || target == .ide) {
                Self.setActiveAccountId(targetAcc.id, for: .agy, support: appSupport)
            }

            applyActiveHostLocalState(account: targetAcc, target: target, syncCLI: syncCLI)
            refreshHostStatus()

            let hostLabel = target.displayLabel(lang)
            let methodDesc: String
            switch result.method {
            case .hotSwitched:
                methodDesc = L10n.t("已热切换", "Hot-switched", lang)
            case .restartedRuntime:
                methodDesc = L10n.t("已重启 Pilot 副本", "Restarted Pilot runtime", lang)
            case .restartedOriginal:
                methodDesc = L10n.t("已重启原版 Desktop", "Restarted Desktop", lang)
            case .restartedIDE:
                methodDesc = L10n.t("已重启 IDE", "Restarted IDE", lang)
            case .coldLaunchedRuntime:
                methodDesc = L10n.t("已启动 Pilot 副本", "Launched Pilot runtime", lang)
            case .coldLaunchedOriginal:
                methodDesc = L10n.t("已启动 Desktop", "Launched Desktop", lang)
            case .coldLaunchedIDE:
                methodDesc = L10n.t("已启动 IDE", "Launched IDE", lang)
            case .cliUpdated:
                methodDesc = L10n.t("已更新 CLI 凭据", "Updated CLI credentials", lang)
            case .acpReloaded:
                methodDesc = L10n.t("已重载 ACP 插件", "Reloaded ACP plugin", lang)
            case .allHostsSynced:
                methodDesc = L10n.t("已同步全部宿主", "Synced all hosts", lang)
            case .credentialsAppliedOnly:
                methodDesc = L10n.t("凭据已写入", "Credentials applied", lang)
            }

            let prefix = isAutomatic ? "auto" : "manual"
            appendLog(category: prefix, message: "[\(hostLabel)] \(methodDesc) -> \(targetAcc.email)")
            if !isAutomatic {
                showBanner("[\(hostLabel)] \(methodDesc) -> \(targetAcc.email)", isError: false)
            } else if automationConfig.desktopNotification {
                SystemNotificationService.shared.postAccountAutoRotated(
                    hostLabel: hostLabel,
                    fromEmail: prevEmail,
                    toEmail: targetAcc.email,
                    reason: autoReason ?? "Auto",
                    lang: lang
                )
            }

            if target == .app || target == .all {
                Task { [weak self] in
                    for delayMs in [1200, 2500, 4500] {
                        try? await Task.sleep(nanoseconds: UInt64(delayMs) * 1_000_000)
                        await MainActor.run {
                            self?.monitorStore.refreshLive(force: true)
                            self?.refreshHostStatus()
                        }
                    }
                }
            }
            return true
        } catch {
            appendLog(category: "error", message: "[\(target.displayLabel(lang))] \(error.localizedDescription)")
            if !isAutomatic {
                showBanner(error.localizedDescription, isError: true)
            }
            return false
        }
    }

    private func applyActiveHostLocalState(account: ManagedAccount, target: AccountTargetHost, syncCLI: Bool) {
        func mark(_ host: AccountTargetHost) {
            switch host {
            case .app:
                activeHosts.app.activeEmail = account.email
                activeHosts.app.activeAccountId = account.id
            case .ide:
                activeHosts.ide.activeEmail = account.email
                activeHosts.ide.activeAccountId = account.id
            case .agy:
                activeHosts.agy.activeEmail = account.email
                activeHosts.agy.activeAccountId = account.id
            case .plugin:
                activeHosts.plugin.activeEmail = account.email
                activeHosts.plugin.activeAccountId = account.id
            case .all:
                for h in AccountTargetHost.individualHosts { mark(h) }
            }
        }
        mark(target)
        if syncCLI && (target == .app || target == .ide) {
            mark(.agy)
        }
    }

    func checkAutoRotateNow() {
        guard !isDaemonChecking else { return }
        Task {
            await runDaemonCycle(activeOnly: automationConfig.pollActiveOnly, allowAutoRotate: automationConfig.autoSwitchEnabled)
        }
    }

    func runDaemonCycle(activeOnly: Bool, allowAutoRotate: Bool) async {
        guard !isDaemonChecking, !accounts.isEmpty else { return }
        isDaemonChecking = true
        defer { isDaemonChecking = false }

        // 1. Refresh passive host states
        let probe = await AccountSwitchEngine.detectRunningHosts(support: support)
        let snapshotAccounts = accounts
        let appSupport = support
        let liveDesktopEmail = monitorStore.userProfile?.email.trimmingCharacters(in: .whitespacesAndNewlines)
        let passive = await Task.detached(priority: .utility) {
            AntigravityCredentialStore.resolvePassiveActiveHosts(
                accounts: snapshotAccounts,
                index: Self.readIndexFile(support: appSupport),
                liveDesktopEmail: (liveDesktopEmail?.isEmpty == false) ? liveDesktopEmail : nil
            )
        }.value

        activeHosts = ActiveHostsSnapshot(
            app: ActiveHostEntry(host: .app, isRunning: probe.appRunning, activeEmail: passive.app.email, activeAccountId: passive.app.id, version: probe.appVersion),
            ide: ActiveHostEntry(host: .ide, isRunning: probe.ideRunning, activeEmail: passive.ide.email, activeAccountId: passive.ide.id, version: probe.ideVersion),
            agy: ActiveHostEntry(host: .agy, isRunning: probe.agyRunning, activeEmail: passive.agy.email, activeAccountId: passive.agy.id),
            plugin: ActiveHostEntry(host: .plugin, isRunning: probe.pluginRunning, activeEmail: passive.plugin.email, activeAccountId: passive.plugin.id)
        )

        // 2. Throttled silent quota polling (250ms spacing)
        let idsToPoll: [String]
        if activeOnly {
            let activeIds = Set(AccountTargetHost.individualHosts.compactMap { activeHosts.entry(for: $0).activeAccountId })
            idsToPoll = accounts.filter { activeIds.contains($0.id) && !$0.disabled }.map { $0.id }
        } else {
            idsToPoll = accounts.filter { !$0.disabled }.map { $0.id }
        }

        var refreshedCount = 0
        for (idx, id) in idsToPoll.enumerated() {
            if idx > 0 {
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
            if await refreshQuota(for: id, silent: true) {
                refreshedCount += 1
            }
        }
        if !idsToPoll.isEmpty {
            appendLog(category: "poll", message: L10n.t(
                zhHans: "巡检刷新 \(refreshedCount)/\(idsToPoll.count) 个账号配额",
                zhHant: "巡檢重新整理 \(refreshedCount)/\(idsToPoll.count) 個帳號配額",
                en: "Polled \(refreshedCount)/\(idsToPoll.count) account quota(s)",
                ru: "Обновлено квот: \(refreshedCount)/\(idsToPoll.count)",
                lang
            ))
        }

        // 3. Evaluate auto-rotation only when explicitly enabled
        guard allowAutoRotate, automationConfig.autoSwitchEnabled, !isSwitching else { return }
        let cfg = automationConfig

        for target in cfg.autoSwitchTargets where target != .all {
            let entry = activeHosts.entry(for: target)
            if target != .agy && !entry.isRunning {
                continue
            }
            guard let currentAccount = accounts.first(where: { acc in
                if let id = entry.activeAccountId, id == acc.id { return true }
                if let email = entry.activeEmail, email.caseInsensitiveCompare(acc.email) == .orderedSame { return true }
                return false
            }) else { continue }

            guard let reason = AccountStrategyPicker.shouldRotate(
                currentAccount: currentAccount,
                thresholdPct: cfg.exhaustionThresholdPct,
                preference: cfg.poolPreference
            ) else { continue }

            // Refresh standby candidates that have no quota, stale (>5m) quota, or elapsed reset windows
            if activeOnly {
                let nowEpoch = Date().timeIntervalSince1970
                let staleIds = accounts.filter { standby in
                    guard standby.id != currentAccount.id && !standby.disabled else { return false }
                    guard let q = standby.quota else { return true }
                    if nowEpoch - q.lastUpdatedEpoch > 300 { return true }
                    let resetEpochs = [
                        q.gemini.window5h?.resetTimeEpoch,
                        q.gemini.window7d?.resetTimeEpoch,
                        q.claude.window5h?.resetTimeEpoch,
                        q.claude.window7d?.resetTimeEpoch
                    ].compactMap { $0 }
                    return resetEpochs.contains { $0 <= nowEpoch }
                }.map(\.id)
                for standbyId in staleIds {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    _ = await refreshQuota(for: standbyId, silent: true)
                }
            }

            // Re-check switching guard right before switching (a manual switch may have started during await above)
            guard automationConfig.autoSwitchEnabled, !isSwitching else { break }

            guard let nextAccount = AccountStrategyPicker.pickBestCandidate(
                from: accounts,
                excludingAccountId: currentAccount.id,
                thresholdPct: cfg.exhaustionThresholdPct,
                strategy: cfg.strategy,
                preference: cfg.poolPreference
            ) else {
                let noStandbyMsg = L10n.t(
                    zhHans: "无可用备选账号",
                    zhHant: "無可用備選帳號",
                    en: "No eligible standby account available",
                    ru: "Нет доступного резервного аккаунта",
                    lang
                )
                appendLog(category: "error", message: "[\(target.displayLabel(lang))] \(currentAccount.email) (\(reason)) \(noStandbyMsg)")
                continue
            }

            isSwitching = true
            switchingAccountId = nextAccount.id
            defer {
                isSwitching = false
                switchingAccountId = nil
            }
            _ = await executeSwitch(
                account: nextAccount,
                target: target,
                mode: .auto,
                isAutomatic: true,
                autoReason: reason
            )
        }
    }

    func regenerateDeviceProfile(for accountId: String) {
        let newProfile = AccountDeviceProfile.generate()
        guard let updated = mutateExistingAccountInMemoryAndDisk(id: accountId, { latest in
            latest.deviceProfile = newProfile
        }) else { return }
        showBanner(
            L10n.t(
                zhHans: "已为 \(updated.email) 重新生成独立设备指纹",
                zhHant: "已為 \(updated.email) 重新產生獨立裝置指紋",
                en: "Regenerated device profile for \(updated.email)",
                ru: "Отпечаток устройства обновлён: \(updated.email)",
                lang
            ),
            isError: false
        )
    }

    func deleteAccount(id: String) {
        guard let target = accounts.first(where: { $0.id == id }) else { return }
        do {
            try Self.removeAccountFile(id: id, support: support)
            accounts.removeAll { $0.id == id }
            refreshHostStatus()
            showBanner(
                L10n.t(
                    zhHans: "已移除账号：\(target.email)",
                    zhHant: "已移除帳號：\(target.email)",
                    en: "Removed account: \(target.email)",
                    ru: "Аккаунт удалён: \(target.email)",
                    lang
                ),
                isError: false
            )
        } catch {
            showBanner(error.localizedDescription, isError: true)
        }
    }

    // MARK: - Live Monitor Sync (Only Persists When Quota/Tier Actually Changed)

    private func syncActiveQuotaFromMonitorIfPossible(email: String) {
        guard let idx = accounts.firstIndex(where: { $0.email.caseInsensitiveCompare(email) == .orderedSame }),
              !monitorStore.quotaPools.isEmpty else {
            return
        }
        var gemini = accounts[idx].quota?.gemini ?? AccountPoolQuota()
        var claude = accounts[idx].quota?.claude ?? AccountPoolQuota()

        for pool in monitorStore.quotaPools {
            let lower = (pool.id + " " + pool.title).lowercased()
            let isClaude = lower.contains("claude") || lower.contains("3p") || lower.contains("gpt")
            let isGemini = lower.contains("gemini") && !isClaude
            guard isClaude || isGemini else { continue }

            for bucket in pool.buckets {
                let wq = AccountWindowQuota(
                    remainingFraction: bucket.remainingFraction,
                    resetTimeEpoch: bucket.resetTime?.timeIntervalSince1970
                )
                switch bucket.windowKind {
                case .fiveHour:
                    if isClaude { claude.window5h = wq } else { gemini.window5h = wq }
                case .weekly:
                    if isClaude { claude.window7d = wq } else { gemini.window7d = wq }
                case .unknown:
                    break
                }
            }
        }

        let liveTier = monitorStore.userProfile?.tierKind ?? accounts[idx].displayTier
        let updatedSnapshot = AccountQuotaSnapshot(
            gemini: gemini,
            claude: claude,
            subscriptionTier: liveTier == .unknown ? accounts[idx].displayTier : liveTier,
            rawTier: monitorStore.userProfile?.tierId ?? accounts[idx].quota?.rawTier,
            isForbidden: false,
            forbiddenReason: nil,
            lastUpdatedEpoch: Date().timeIntervalSince1970
        )

        // Audit fix: ignore timestamp when comparing so 5s polling doesn't rewrite disk continuously
        if !updatedSnapshot.hasSameQuotaData(as: accounts[idx].quota) {
            accounts[idx].quota = updatedSnapshot
            try? Self.saveAccount(accounts[idx], support: support)
        }
    }

    // MARK: - KPI Aggregations & Logs

    var totalAccountCount: Int { accounts.count }
    var activeHealthyCount: Int { accounts.filter { !$0.disabled && $0.quota?.isForbidden != true }.count }
    var okReadyCount: Int { accounts.filter { $0.isHealthyReady }.count }
    var lowWarningCount: Int { accounts.filter { $0.isLowQuotaWarning }.count }
    var forbiddenCount: Int { accounts.filter { $0.disabled || $0.quota?.isForbidden == true }.count }

    var geminiPoolAveragePercent: Int {
        let vals = accounts.compactMap { $0.geminiEffectivePercent }
        guard !vals.isEmpty else { return 0 }
        return Int((Double(vals.reduce(0, +)) / Double(vals.count)).rounded())
    }

    var geminiReadyCount: Int {
        accounts.filter { !$0.disabled && ($0.geminiEffectivePercent ?? 0) >= 25 }.count
    }

    var claudePoolAveragePercent: Int {
        let vals = accounts.compactMap { $0.claudeEffectivePercent }
        guard !vals.isEmpty else { return 0 }
        return Int((Double(vals.reduce(0, +)) / Double(vals.count)).rounded())
    }

    var claudeReadyCount: Int {
        accounts.filter { !$0.disabled && ($0.claudeEffectivePercent ?? 0) >= 25 }.count
    }

    private func appendLog(category: String, message: String) {
        let entry = AccountRotationLogEntry(category: category, message: message)
        rotationLogs.insert(entry, at: 0)
        if rotationLogs.count > Self.maxLogEntries {
            rotationLogs.removeLast(rotationLogs.count - Self.maxLogEntries)
        }
    }

    func showBanner(_ text: String, isError: Bool) {
        statusBanner = (text, isError)
        bannerDismissTask?.cancel()
        bannerDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            self?.statusBanner = nil
        }
    }
}
