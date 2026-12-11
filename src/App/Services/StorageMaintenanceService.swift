import Darwin
import Foundation

enum StorageCleanupCandidateKind: String, Codable, Equatable, CaseIterable, Sendable {
    case pilotUpdates
    case pilotLegacyRoot
    case pilotUsageCache
    case antigravityPendingUpdateZip
    case antigravityRuntimeShipItCache
    case antigravityElectronCache

    func localizedTitle(in lang: AppLanguage = L10n.current, itemName: String? = nil) -> String {
        switch self {
        case .pilotUpdates:
            return L10n.t(
                zhHans: "Pilot 已下载更新包",
                zhHant: "Pilot 已下載更新套件",
                en: "Pilot Downloaded Updates",
                ru: "Загруженные обновления Pilot",
                lang
            )
        case .pilotLegacyRoot:
            return L10n.t(
                zhHans: "旧版 Antigravity Proxy 数据目录",
                zhHant: "舊版 Antigravity Proxy 資料目錄",
                en: "Legacy Antigravity Proxy Folder",
                ru: "Устаревшая папка Antigravity Proxy",
                lang
            )
        case .pilotUsageCache:
            return L10n.t(
                zhHans: "用量统计缓存 (usage_cache.json)",
                zhHant: "用量統計快取 (usage_cache.json)",
                en: "Rebuildable Usage Cache (usage_cache.json)",
                ru: "Кэш статистики (usage_cache.json)",
                lang
            )
        case .antigravityPendingUpdateZip:
            return L10n.t(
                zhHans: "Antigravity 待安装更新包 (Antigravity.zip)",
                zhHant: "Antigravity 待安裝更新套件 (Antigravity.zip)",
                en: "Antigravity Pending Update Archive (Antigravity.zip)",
                ru: "Ожидающий архив обновления Antigravity.zip",
                lang
            )
        case .antigravityRuntimeShipItCache:
            return L10n.t(
                zhHans: "Pilot 副本 ShipIt 更新缓存",
                zhHant: "Pilot 副本 ShipIt 更新快取",
                en: "Pilot Runtime ShipIt Update Cache",
                ru: "Кэш обновлений ShipIt копии Pilot",
                lang
            )
        case .antigravityElectronCache:
            let suffix = itemName.map { " (\($0))" } ?? ""
            return L10n.t(
                zhHans: "Antigravity Electron 缓存\(suffix)",
                zhHant: "Antigravity Electron 快取\(suffix)",
                en: "Antigravity Electron Cache\(suffix)",
                ru: "Кэш Electron Antigravity\(suffix)",
                lang
            )
        }
    }

    func localizedSubtitle(in lang: AppLanguage = L10n.current) -> String {
        switch self {
        case .pilotUpdates:
            return L10n.t(
                zhHans: "历史下载的 Pilot 与 Antigravity 更新安装包，清理后可按需重新下载",
                zhHant: "歷史下載的 Pilot 與 Antigravity 更新安裝套件，清理後可依需求重新下載",
                en: "Downloaded installer packages; can be re-downloaded if needed",
                ru: "Загруженные пакеты обновлений; при необходимости скачаются снова",
                lang
            )
        case .pilotLegacyRoot:
            return L10n.t(
                zhHans: "早期 Antigravity Proxy 遗留目录，配置迁移后可安全清理",
                zhHant: "早期 Antigravity Proxy 遺留目錄，設定遷移後可安全清理",
                en: "Legacy folder from earlier Antigravity Proxy releases",
                ru: "Устаревшая папка от ранних версий Antigravity Proxy",
                lang
            )
        case .pilotUsageCache:
            return L10n.t(
                zhHans: "由会话转录按需重建的索引缓存，不会删除原始对话记录",
                zhHant: "由工作階段轉錄依需求重建的索引快取，不會刪除原始對話紀錄",
                en: "Rebuilt automatically from transcripts; original transcripts stay intact",
                ru: "Перестраивается из транскриптов; исходные диалоги не затрагиваются",
                lang
            )
        case .antigravityPendingUpdateZip:
            return L10n.t(
                zhHans: "Antigravity 自动更新器暂存的压缩包",
                zhHant: "Antigravity 自動更新器暫存的壓縮檔",
                en: "Staged archive left by the Antigravity updater",
                ru: "Временный архив автообновления Antigravity",
                lang
            )
        case .antigravityRuntimeShipItCache:
            return L10n.t(
                zhHans: "Pilot 代理副本的 Squirrel/ShipIt 临时更新缓存",
                zhHant: "Pilot 代理副本的 Squirrel/ShipIt 暫存更新快取",
                en: "Temporary Squirrel/ShipIt updater cache for Pilot runtime",
                ru: "Временный кэш обновлений Squirrel/ShipIt для копии Pilot",
                lang
            )
        case .antigravityElectronCache:
            return L10n.t(
                zhHans: "无状态 Chromium/GPU 渲染缓存，不包含账号、工作区或对话数据",
                zhHant: "無狀態 Chromium/GPU 算繪快取，不包含帳號、工作區或對話資料",
                en: "Stateless Chromium/GPU cache; excludes accounts, workspaces, and chats",
                ru: "Кэш Chromium/GPU без состояния; не содержит аккаунтов и диалогов",
                lang
            )
        }
    }
}

struct StorageCleanupCandidate: Identifiable, Equatable, Sendable {
    let id: String
    let kind: StorageCleanupCandidateKind
    let title: String
    let subtitle: String
    let url: URL
    let sizeBytes: Int64
}

struct StorageCleanupJournalEntry: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let title: String
    let originalPath: String
    let trashedPath: String
    let sizeBytes: Int64
    let cleanedAtISO: String
}

enum StorageMaintenanceError: LocalizedError, Equatable, Sendable {
    case trashedItemMissing(String)
    case destinationAlreadyExists(String)
    case trashDestinationUnavailable(String)
    case forbiddenCleanupTarget(String)
    case invalidBackupSchema(Int)
    case invalidBackupConfig(String)
    case invalidCustomPricingJSON

    var errorDescription: String? {
        switch self {
        case .trashedItemMissing(let path):
            return L10n.t(
                zhHans: "废纸篓中已找不到该项目（可能已被清倒）：\(path)",
                zhHant: "垃圾桶中已找不到該項目（可能已被清空）：\(path)",
                en: "Item is no longer in Trash (it may have been emptied): \(path)",
                ru: "Объект больше не найден в Корзине (возможно, она очищена): \(path)"
            )
        case .destinationAlreadyExists(let path):
            return L10n.t(
                zhHans: "原路径已存在同名文件或目录，无法覆盖还原：\(path)",
                zhHant: "原路徑已存在同名檔案或目錄，無法覆蓋還原：\(path)",
                en: "Original path already exists; cannot overwrite during restore: \(path)",
                ru: "Исходный путь уже существует; перезапись при восстановлении запрещена: \(path)"
            )
        case .trashDestinationUnavailable(let path):
            return L10n.t(
                zhHans: "无法获取移入废纸篓后的路径：\(path)",
                zhHant: "無法取得移入垃圾桶後的路徑：\(path)",
                en: "Could not determine Trash destination path for: \(path)",
                ru: "Не удалось определить путь в Корзине для: \(path)"
            )
        case .forbiddenCleanupTarget(let path):
            return L10n.t(
                zhHans: "安全拦截：拒绝清理受保护的数据路径 \(path)",
                zhHant: "安全攔截：拒絕清理受保護的資料路徑 \(path)",
                en: "Safety block: refused to clean protected path \(path)",
                ru: "Защита: отказ в очистке защищённого пути \(path)"
            )
        case .invalidBackupSchema(let version):
            return L10n.t(
                zhHans: "不支持的配置备份版本：v\(version)",
                zhHant: "不支援的設定備份版本：v\(version)",
                en: "Unsupported config backup schema version: v\(version)",
                ru: "Неподдерживаемая версия схемы резервной копии: v\(version)"
            )
        case .invalidBackupConfig(let detail):
            return L10n.t(
                zhHans: "配置备份内容无效：\(detail)",
                zhHant: "設定備份內容無效：\(detail)",
                en: "Invalid configuration in backup: \(detail)",
                ru: "Недопустимая конфигурация в резервной копии: \(detail)"
            )
        case .invalidCustomPricingJSON:
            return L10n.t(
                zhHans: "备份中的 custom_pricing.json 不是有效的 JSON",
                zhHant: "備份中的 custom_pricing.json 不是有效的 JSON",
                en: "custom_pricing.json inside backup is not valid JSON",
                ru: "Файл custom_pricing.json в резервной копии содержит некорректный JSON"
            )
        }
    }
}

struct PilotConfigBackupBundle: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1

    let schemaVersion: Int
    let exportedAtISO: String
    let appVersion: String
    let config: ProxyConfig
    let customPricingJSON: String?
}

struct PilotDiagnosticReport: Codable, Equatable, Sendable {
    struct SystemInfo: Codable, Equatable, Sendable {
        let macOSVersion: String
        let numericOSVersion: String
        let architecture: String
        let isRosettaTranslated: Bool
    }

    struct VersionInfo: Codable, Equatable, Sendable {
        let pilotVersion: String
        let pilotBuild: String
        let antigravityVersion: String?
        let runtimeVersion: String?
    }

    struct RuntimeStatusInfo: Codable, Equatable, Sendable {
        let sourceAppPresent: Bool
        let runtimeAppPresent: Bool
        let status: String
        let supportRootPath: String
    }

    struct SanitizedProxyConfig: Codable, Equatable, Sendable {
        let host: String
        let hookPort: Int
        let envScheme: String
        let envPort: Int
        let noProxy: String
        let runtimeIconStyle: String
        let signingMode: String
        let appLanguage: String
        let enableMenuBarMonitor: Bool
        let autoCheckUpdates: Bool
    }

    struct SanitizedHealthReport: Codable, Equatable, Sendable {
        let level: String
        let tcpReachable: Bool
        let socks5HandshakeOK: Bool
        let envPortReachable: Bool
        let internetReachable: Bool?
        let latencyMs: Int?
        let summaryTitle: String
        let detailMessage: String
        let checkedAtISO: String
    }

    struct StorageSummary: Codable, Equatable, Sendable {
        let allowlistedItemCount: Int
        let allowlistedTotalBytes: Int64
        let journalEntryCount: Int
    }

    let generatedAtISO: String
    let privacyMasked: Bool
    let system: SystemInfo
    let versions: VersionInfo
    let runtimeStatus: RuntimeStatusInfo
    let proxyConfig: SanitizedProxyConfig
    let healthReport: SanitizedHealthReport
    let storageSummary: StorageSummary
}

enum StorageMaintenanceService {
    static let electronCacheFolderNames: [String] = [
        "Cache",
        "Code Cache",
        "GPUCache",
        "DawnGraphiteCache",
        "DawnWebGPUCache"
    ]

    private static let protectedPathFragments: [String] = [
        "state.vscdb",
        "conversation_summaries.db",
        "annotations",
        "conversations",
        "brain",
        "keychain",
        ".keychain-pass",
        "config.json",
        "custom_pricing.json",
        "cleanup_journal.json"
    ]

    static func journalURL(support: AppSupport) -> URL {
        support.root.appendingPathComponent("cleanup_journal.json")
    }

    static func defaultAntigravityAppSupportDirectory(fileManager: FileManager = .default) -> URL {
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Antigravity", isDirectory: true)
    }

    static func scanAllowlistedItems(
        support: AppSupport,
        antigravityAppSupportDirectory: URL? = nil,
        lang: AppLanguage = L10n.current,
        fileManager: FileManager = .default
    ) -> [StorageCleanupCandidate] {
        var targets: [(kind: StorageCleanupCandidateKind, url: URL, itemName: String?)] = [
            (.pilotUpdates, support.updatesDirectory, nil),
            (.pilotLegacyRoot, support.legacyRoot, nil),
            (.pilotUsageCache, support.usageCacheURL, nil),
            (.antigravityPendingUpdateZip, support.antigravitySharedPendingZipURL, nil),
            (.antigravityRuntimeShipItCache, support.runtimeShipItCacheDirectory, nil)
        ]

        let agSupportDir = antigravityAppSupportDirectory ?? defaultAntigravityAppSupportDirectory(fileManager: fileManager)
        for cacheName in electronCacheFolderNames {
            targets.append((
                .antigravityElectronCache,
                agSupportDir.appendingPathComponent(cacheName, isDirectory: true),
                cacheName
            ))
        }

        var results: [StorageCleanupCandidate] = []
        var seenPaths = Set<String>()

        for target in targets {
            let standardized = target.url.standardizedFileURL
            let path = standardized.path
            guard !seenPaths.contains(path) else { continue }
            guard fileManager.fileExists(atPath: path) else { continue }
            seenPaths.insert(path)

            let size = computeByteSize(at: standardized, fileManager: fileManager)
            results.append(
                StorageCleanupCandidate(
                    id: path,
                    kind: target.kind,
                    title: target.kind.localizedTitle(in: lang, itemName: target.itemName),
                    subtitle: target.kind.localizedSubtitle(in: lang),
                    url: standardized,
                    sizeBytes: size
                )
            )
        }

        return results
    }

    static func computeByteSize(at url: URL, fileManager: FileManager = .default) -> Int64 {
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey,
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .fileSizeKey,
            .totalFileAllocatedSizeKey
        ]

        guard let values = try? url.resourceValues(forKeys: keys) else {
            return 0
        }

        if values.isSymbolicLink == true {
            return 0
        }

        if values.isRegularFile == true {
            return Int64(values.fileSize ?? values.totalFileAllocatedSize ?? 0)
        }

        guard values.isDirectory == true,
              let enumerator = fileManager.enumerator(
                at: url,
                includingPropertiesForKeys: Array(keys),
                options: [],
                errorHandler: { _, _ in true }
              ) else {
            return 0
        }

        var total: Int64 = 0
        for case let childURL as URL in enumerator {
            guard let childValues = try? childURL.resourceValues(forKeys: keys) else {
                continue
            }
            if childValues.isSymbolicLink == true {
                if childValues.isDirectory == true {
                    enumerator.skipDescendants()
                }
                continue
            }
            if childValues.isRegularFile == true {
                total += Int64(childValues.fileSize ?? childValues.totalFileAllocatedSize ?? 0)
            }
        }
        return total
    }

    @discardableResult
    static func moveToTrash(
        _ candidates: [StorageCleanupCandidate],
        support: AppSupport,
        trashHandler: ((URL) throws -> URL)? = nil
    ) throws -> [StorageCleanupJournalEntry] {
        guard !candidates.isEmpty else { return [] }

        let fileManager = FileManager.default
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        var existingJournal = loadJournal(support: support)
        var newlyCreated: [StorageCleanupJournalEntry] = []

        for candidate in candidates {
            let sourceURL = candidate.url.standardizedFileURL
            if isProtectedPath(sourceURL) {
                throw StorageMaintenanceError.forbiddenCleanupTarget(sourceURL.path)
            }
            guard fileManager.fileExists(atPath: sourceURL.path) else {
                continue
            }

            let trashedURL: URL
            if let trashHandler {
                trashedURL = try trashHandler(sourceURL).standardizedFileURL
            } else {
                var resultingNSURL: NSURL?
                try fileManager.trashItem(at: sourceURL, resultingItemURL: &resultingNSURL)
                guard let resolved = resultingNSURL as URL? else {
                    throw StorageMaintenanceError.trashDestinationUnavailable(sourceURL.path)
                }
                trashedURL = resolved.standardizedFileURL
            }

            let entry = StorageCleanupJournalEntry(
                id: UUID().uuidString,
                title: candidate.title,
                originalPath: sourceURL.path,
                trashedPath: trashedURL.path,
                sizeBytes: candidate.sizeBytes,
                cleanedAtISO: formatter.string(from: Date())
            )
            newlyCreated.append(entry)
            existingJournal.append(entry)
        }

        if !newlyCreated.isEmpty {
            try saveJournal(existingJournal, support: support)
        }

        return newlyCreated
    }

    static func restoreFromTrash(_ entry: StorageCleanupJournalEntry, support: AppSupport) throws {
        let fileManager = FileManager.default
        let trashedURL = URL(fileURLWithPath: entry.trashedPath).standardizedFileURL
        let originalURL = URL(fileURLWithPath: entry.originalPath).standardizedFileURL

        guard fileManager.fileExists(atPath: trashedURL.path) else {
            throw StorageMaintenanceError.trashedItemMissing(trashedURL.path)
        }
        guard !fileManager.fileExists(atPath: originalURL.path) else {
            throw StorageMaintenanceError.destinationAlreadyExists(originalURL.path)
        }

        let parentDir = originalURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: parentDir, withIntermediateDirectories: true)
        try fileManager.moveItem(at: trashedURL, to: originalURL)

        var entries = loadJournal(support: support)
        entries.removeAll { $0.id == entry.id }
        try saveJournal(entries, support: support)
    }

    static func loadJournal(support: AppSupport) -> [StorageCleanupJournalEntry] {
        let url = journalURL(support: support)
        guard let data = try? Data(contentsOf: url), !data.isEmpty else {
            return []
        }
        return (try? JSONDecoder().decode([StorageCleanupJournalEntry].self, from: data)) ?? []
    }

    private static func saveJournal(_ entries: [StorageCleanupJournalEntry], support: AppSupport) throws {
        try support.ensureRoot()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(entries)
        try data.write(to: journalURL(support: support), options: .atomic)
    }

    static func exportConfigBackup(support: AppSupport, to url: URL) throws {
        let fileManager = FileManager.default
        let config: ProxyConfig
        if fileManager.fileExists(atPath: support.configURL.path)
            || fileManager.fileExists(atPath: support.legacyConfigURL.path) {
            config = try support.loadConfig()
        } else {
            config = .defaultConfig
        }

        var customPricingJSON: String? = nil
        if fileManager.fileExists(atPath: support.customPricingURL.path) {
            let pricingData = try Data(contentsOf: support.customPricingURL)
            if !pricingData.isEmpty {
                _ = try JSONSerialization.jsonObject(with: pricingData, options: [])
                customPricingJSON = String(data: pricingData, encoding: .utf8)
            }
        }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]

        let bundle = PilotConfigBackupBundle(
            schemaVersion: PilotConfigBackupBundle.currentSchemaVersion,
            exportedAtISO: formatter.string(from: Date()),
            appVersion: currentPilotVersion(),
            config: config,
            customPricingJSON: customPricingJSON
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(bundle)

        let parent = url.deletingLastPathComponent()
        try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    static func importConfigBackup(from url: URL, support: AppSupport) throws {
        let data = try Data(contentsOf: url)
        let bundle = try JSONDecoder().decode(PilotConfigBackupBundle.self, from: data)

        guard bundle.schemaVersion == PilotConfigBackupBundle.currentSchemaVersion else {
            throw StorageMaintenanceError.invalidBackupSchema(bundle.schemaVersion)
        }

        let cfg = bundle.config
        guard (1...65535).contains(cfg.hookPort) else {
            throw StorageMaintenanceError.invalidBackupConfig("hookPort=\(cfg.hookPort)")
        }
        guard (1...65535).contains(cfg.envPort) else {
            throw StorageMaintenanceError.invalidBackupConfig("envPort=\(cfg.envPort)")
        }
        guard cfg.envScheme == "http" || cfg.envScheme == "socks5" else {
            throw StorageMaintenanceError.invalidBackupConfig("envScheme=\(cfg.envScheme)")
        }
        guard ProxyConfig.isValidNumericIP(cfg.host) else {
            throw StorageMaintenanceError.invalidBackupConfig("host=\(cfg.host)")
        }

        if let pricingText = bundle.customPricingJSON {
            guard let pricingData = pricingText.data(using: .utf8),
                  (try? JSONSerialization.jsonObject(with: pricingData, options: [])) != nil else {
                throw StorageMaintenanceError.invalidCustomPricingJSON
            }
            try support.ensureRoot()
            try pricingData.write(to: support.customPricingURL, options: .atomic)
        }

        try support.saveConfig(cfg)
    }

    static func exportRedactedDiagnostics(
        support: AppSupport,
        config: ProxyConfig,
        health: ProxyHealthReport,
        privacyMasked: Bool,
        to url: URL
    ) throws {
        let fileManager = FileManager.default
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]

        let osVersion = ProcessInfo.processInfo.operatingSystemVersion
        let numericOS = "\(osVersion.majorVersion).\(osVersion.minorVersion).\(osVersion.patchVersion)"
        let sysInfo = PilotDiagnosticReport.SystemInfo(
            macOSVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            numericOSVersion: numericOS,
            architecture: detectHostArchitecture(),
            isRosettaTranslated: detectRosettaTranslated()
        )

        let sourcePlist = support.sourceApp
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("Info.plist")
        let runtimePlist = support.runtimeApp
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("Info.plist")

        let sourcePresent = fileManager.fileExists(atPath: support.sourceApp.path)
        let runtimePresent = fileManager.fileExists(atPath: support.runtimeApp.path)
        let antigravityVersion = readBundleShortVersion(at: sourcePlist)
        let runtimeVersion = readBundleShortVersion(at: runtimePlist)

        let statusText: String
        if !sourcePresent {
            statusText = "missingSource"
        } else if !runtimePresent {
            statusText = "notBuilt"
        } else if let agVer = antigravityVersion, let rtVer = runtimeVersion, agVer != rtVer {
            statusText = "updateNeeded"
        } else {
            statusText = "ready"
        }

        let versions = PilotDiagnosticReport.VersionInfo(
            pilotVersion: currentPilotVersion(),
            pilotBuild: currentPilotBuild(),
            antigravityVersion: antigravityVersion,
            runtimeVersion: runtimeVersion
        )

        let runtimeStatus = PilotDiagnosticReport.RuntimeStatusInfo(
            sourceAppPresent: sourcePresent,
            runtimeAppPresent: runtimePresent,
            status: statusText,
            supportRootPath: redactSensitiveText(support.root.path, privacyMasked: privacyMasked)
        )

        let sanitizedConfig = PilotDiagnosticReport.SanitizedProxyConfig(
            host: redactSensitiveText(config.normalizedHost, privacyMasked: privacyMasked),
            hookPort: config.hookPort,
            envScheme: config.envScheme,
            envPort: config.envPort,
            noProxy: redactSensitiveText(config.effectiveNoProxy, privacyMasked: privacyMasked),
            runtimeIconStyle: config.runtimeIconStyle.rawValue,
            signingMode: config.signingMode.rawValue,
            appLanguage: config.appLanguage.rawValue,
            enableMenuBarMonitor: config.enableMenuBarMonitor,
            autoCheckUpdates: config.autoCheckUpdates
        )

        let levelString: String
        switch health.level {
        case .checking: levelString = "checking"
        case .healthy: levelString = "healthy"
        case .degraded: levelString = "degraded"
        case .failed: levelString = "failed"
        }

        let sanitizedHealth = PilotDiagnosticReport.SanitizedHealthReport(
            level: levelString,
            tcpReachable: health.tcpReachable,
            socks5HandshakeOK: health.socks5HandshakeOK,
            envPortReachable: health.envPortReachable,
            internetReachable: health.internetReachable,
            latencyMs: health.latencyMs,
            summaryTitle: redactSensitiveText(health.summaryTitle, privacyMasked: privacyMasked),
            detailMessage: redactSensitiveText(health.detailMessage, privacyMasked: privacyMasked),
            checkedAtISO: formatter.string(from: health.checkedAt)
        )

        let items = scanAllowlistedItems(support: support)
        let journal = loadJournal(support: support)
        let storageSummary = PilotDiagnosticReport.StorageSummary(
            allowlistedItemCount: items.count,
            allowlistedTotalBytes: items.reduce(0) { $0 + $1.sizeBytes },
            journalEntryCount: journal.count
        )

        let report = PilotDiagnosticReport(
            generatedAtISO: formatter.string(from: Date()),
            privacyMasked: privacyMasked,
            system: sysInfo,
            versions: versions,
            runtimeStatus: runtimeStatus,
            proxyConfig: sanitizedConfig,
            healthReport: sanitizedHealth,
            storageSummary: storageSummary
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(report)

        let parent = url.deletingLastPathComponent()
        try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    static func redactSensitiveText(_ input: String, privacyMasked: Bool) -> String {
        guard !input.isEmpty else { return input }
        var output = input

        let homePath = FileManager.default.homeDirectoryForCurrentUser.path
        if !homePath.isEmpty {
            output = output.replacingOccurrences(of: homePath, with: "~")
        }

        output = replacingRegex(
            pattern: #"/Users/[^/\s"'<>:]+"#,
            in: output,
            with: "/Users/<redacted>"
        )

        output = replacingRegex(
            pattern: #"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#,
            in: output,
            with: "<redacted-email>"
        )

        output = replacingRegex(
            pattern: #"(?i)\b(password|passwd|passphrase|token|secret|api[_-]?key)\s*([:=])\s*([^\s,;\"']+)"#,
            in: output,
            with: "$1$2<redacted>"
        )

        if privacyMasked {
            let username = NSUserName()
            if !username.isEmpty {
                output = output.replacingOccurrences(of: username, with: "<user>")
            }
            let fullName = NSFullUserName()
            if !fullName.isEmpty && fullName != username {
                output = output.replacingOccurrences(of: fullName, with: "<user>")
            }
        }

        return output
    }

    private static func replacingRegex(pattern: String, in input: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return input
        }
        let range = NSRange(input.startIndex..<input.endIndex, in: input)
        return regex.stringByReplacingMatches(in: input, options: [], range: range, withTemplate: template)
    }

    private static func isProtectedPath(_ url: URL) -> Bool {
        let lowerPath = url.standardizedFileURL.path.lowercased()
        let lastComponent = url.lastPathComponent.lowercased()
        for fragment in protectedPathFragments {
            if lastComponent == fragment || lastComponent.contains(fragment) || lowerPath.hasSuffix("/\(fragment)") {
                return true
            }
        }
        return false
    }

    private static func currentPilotVersion() -> String {
        let raw = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (raw?.isEmpty == false) ? raw! : "0.2.4"
    }

    private static func currentPilotBuild() -> String {
        let raw = (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (raw?.isEmpty == false) ? raw! : "1"
    }

    private static func readBundleShortVersion(at plistURL: URL) -> String? {
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let raw = plist["CFBundleShortVersionString"] as? String else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func detectHostArchitecture() -> String {
        var info = utsname()
        if uname(&info) == 0 {
            let machine = withUnsafePointer(to: &info.machine) { ptr in
                ptr.withMemoryRebound(to: CChar.self, capacity: Int(_SYS_NAMELEN)) { cPtr in
                    String(cString: cPtr)
                }
            }
            if !machine.isEmpty {
                return machine
            }
        }
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "unknown"
        #endif
    }

    private static func detectRosettaTranslated() -> Bool {
        var translated: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("sysctl.proc_translated", &translated, &size, nil, 0) == 0 {
            return translated == 1
        }
        return false
    }
}
