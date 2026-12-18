import CryptoKit
import Foundation

struct OmahaCohortState: Equatable, Sendable {
    var cohort: String?
    var cohortHint: String?
    var cohortName: String?

    var isEmpty: Bool {
        (cohort?.isEmpty ?? true) && (cohortHint?.isEmpty ?? true) && (cohortName?.isEmpty ?? true)
    }
}

enum GeminiUpdateService {
    static let defaultEndpointURL = URL(string: "https://update.googleapis.com/service/update2/json")!
    static let omahaAppID = "com.google.geminimacos"
    static let defaultChannelID = "m1-prod"
    static let expectedBundleIdentifier = "com.google.GeminiMacOS"
    static let expectedCodeSignRequirement = "identifier \"com.google.GeminiMacOS\" and anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] and certificate leaf[field.1.2.840.113635.100.6.1.13] and certificate leaf[subject.OU] = EQHXZ8M8AV"

    private static let cohortDefaultsKey = "pilot.geminiOmahaCohort"
    private static let cohortHintDefaultsKey = "pilot.geminiOmahaCohortHint"
    private static let cohortNameDefaultsKey = "pilot.geminiOmahaCohortName"
    private static let cohortChannelDefaultsKey = "pilot.geminiOmahaCohortChannel"

    static func loadPersistedCohort(
        forChannel channelID: String = defaultChannelID,
        defaults: UserDefaults = .standard
    ) -> OmahaCohortState {
        if let savedChannel = nonEmptyTrimmed(defaults.string(forKey: cohortChannelDefaultsKey)),
           savedChannel != channelID {
            return OmahaCohortState()
        }
        return OmahaCohortState(
            cohort: nonEmptyTrimmed(defaults.string(forKey: cohortDefaultsKey)),
            cohortHint: nonEmptyTrimmed(defaults.string(forKey: cohortHintDefaultsKey)),
            cohortName: nonEmptyTrimmed(defaults.string(forKey: cohortNameDefaultsKey))
        )
    }

    static func savePersistedCohort(
        _ state: OmahaCohortState,
        forChannel channelID: String = defaultChannelID,
        defaults: UserDefaults = .standard
    ) {
        if state.isEmpty {
            defaults.removeObject(forKey: cohortChannelDefaultsKey)
        } else {
            defaults.set(channelID, forKey: cohortChannelDefaultsKey)
        }
        if let cohort = nonEmptyTrimmed(state.cohort) {
            defaults.set(cohort, forKey: cohortDefaultsKey)
        } else {
            defaults.removeObject(forKey: cohortDefaultsKey)
        }
        if let hint = nonEmptyTrimmed(state.cohortHint) {
            defaults.set(hint, forKey: cohortHintDefaultsKey)
        } else {
            defaults.removeObject(forKey: cohortHintDefaultsKey)
        }
        if let name = nonEmptyTrimmed(state.cohortName) {
            defaults.set(name, forKey: cohortNameDefaultsKey)
        } else {
            defaults.removeObject(forKey: cohortNameDefaultsKey)
        }
    }

    static func readChannelID(from sourceApp: URL) -> String {
        let plistURL = sourceApp.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let raw = nonEmptyTrimmed(plist["KSChannelID"] as? String) else {
            return defaultChannelID
        }
        return raw
    }

    static func resolvedEndpointURL() -> (url: URL, allowInsecureHTTP: Bool) {
        if let raw = ProcessInfo.processInfo.environment["AG_PILOT_GEMINI_FEED_URL"]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty,
           let url = URL(string: raw),
           let scheme = url.scheme?.lowercased() {
            let allowHTTP = (scheme == "http" && AppUpdateService.isLoopbackHost(url.host))
            if scheme == "https" || allowHTTP {
                return (url, allowHTTP)
            }
        }
        return (defaultEndpointURL, false)
    }

    static func currentOSVersionString() -> String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

    static func currentArchString(isArm64: Bool = AntigravityUpdateService.detectIsArm64Mac()) -> String {
        isArm64 ? "arm64" : "x86_64"
    }

    static func buildOmahaV3RequestBody(
        installedVersion: String,
        channelID: String,
        cohortState: OmahaCohortState,
        osVersion: String = currentOSVersionString(),
        arch: String = currentArchString()
    ) throws -> Data {
        var appEntry: [String: Any] = [
            "appid": omahaAppID,
            "version": installedVersion,
            "ap": channelID,
            "updatecheck": [String: Any]()
        ]
        if let cohort = nonEmptyTrimmed(cohortState.cohort) {
            appEntry["cohort"] = cohort
        }
        if let hint = nonEmptyTrimmed(cohortState.cohortHint) {
            appEntry["cohorthint"] = hint
        }
        if let name = nonEmptyTrimmed(cohortState.cohortName) {
            appEntry["cohortname"] = name
        }

        let payload: [String: Any] = [
            "request": [
                "@os": "mac",
                "@updater": "geminimacos",
                "protocol": "3.1",
                "ismachine": false,
                "os": [
                    "platform": "mac",
                    "version": osVersion,
                    "arch": arch
                ],
                "app": [appEntry]
            ]
        ]
        return try JSONSerialization.data(withJSONObject: payload, options: [])
    }

    static func stripOmahaXSSIPrefix(_ raw: String) -> String {
        let trimmedStart = raw.drop(while: { $0 == "\u{FEFF}" || $0.isWhitespace })
        if trimmedStart.hasPrefix(")]}'") {
            if let newlineIdx = trimmedStart.firstIndex(of: "\n") {
                return String(trimmedStart[trimmedStart.index(after: newlineIdx)...])
            }
            return ""
        }
        return String(trimmedStart)
    }

    static func parseOmahaV3Response(
        _ rawData: Data,
        installedVersion: String,
        previousCohort: OmahaCohortState = OmahaCohortState(),
        allowInsecureHTTP: Bool = false,
        lang: AppLanguage = L10n.current
    ) throws -> (result: AntigravityFeedCheckResult, updatedCohort: OmahaCohortState) {
        guard let rawText = String(data: rawData, encoding: .utf8) else {
            throw AntigravityUpdateError.invalidManifest(L10n.t(
                "无法解码 Gemini 更新响应。",
                "Unable to decode Gemini update response.",
                lang
            ))
        }

        let cleanedJSON = stripOmahaXSSIPrefix(rawText)
        guard let jsonData = cleanedJSON.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let response = root["response"] as? [String: Any],
              let apps = response["app"] as? [[String: Any]] else {
            throw AntigravityUpdateError.invalidManifest(L10n.t(
                "Gemini 更新响应格式无效。",
                "Invalid Gemini Omaha update response format.",
                lang
            ))
        }

        guard let appObj = apps.first(where: {
            (($0["appid"] as? String)?.lowercased() ?? "") == omahaAppID
        }) ?? (apps.count == 1 ? apps.first : nil) else {
            throw AntigravityUpdateError.invalidManifest(L10n.t(
                "Gemini 更新响应缺少应用条目。",
                "Gemini Omaha response is missing the app entry.",
                lang
            ))
        }

        var nextCohort = previousCohort
        if appObj.keys.contains("cohort") {
            nextCohort.cohort = nonEmptyTrimmed(appObj["cohort"] as? String)
        }
        if appObj.keys.contains("cohorthint") {
            nextCohort.cohortHint = nonEmptyTrimmed(appObj["cohorthint"] as? String)
        }
        if appObj.keys.contains("cohortname") {
            nextCohort.cohortName = nonEmptyTrimmed(appObj["cohortname"] as? String)
        }

        let appStatus = ((appObj["status"] as? String) ?? "").lowercased()
        guard appStatus == "ok" else {
            throw AntigravityUpdateError.invalidManifest(L10n.t(
                zhHans: "Gemini 更新服务返回异常状态（\(appStatus.isEmpty ? "unknown" : appStatus)）。",
                zhHant: "Gemini 更新服務回傳異常狀態（\(appStatus.isEmpty ? "unknown" : appStatus)）。",
                en: "Gemini update server returned app status '\(appStatus.isEmpty ? "unknown" : appStatus)'.",
                ru: "Сервер обновлений Gemini вернул статус '\(appStatus.isEmpty ? "unknown" : appStatus)'.",
                lang
            ))
        }

        guard let updateCheck = appObj["updatecheck"] as? [String: Any],
              let ucStatus = (updateCheck["status"] as? String)?.lowercased() else {
            throw AntigravityUpdateError.invalidManifest(L10n.t(
                "Gemini 更新响应缺少 updatecheck 字段。",
                "Gemini Omaha response is missing updatecheck.",
                lang
            ))
        }

        if ucStatus == "noupdate" {
            return (.upToDate(remoteVersion: installedVersion), nextCohort)
        }

        guard ucStatus == "ok" else {
            throw AntigravityUpdateError.invalidManifest(L10n.t(
                zhHans: "Gemini 更新检查返回状态：\(ucStatus)。",
                zhHant: "Gemini 更新檢查回傳狀態：\(ucStatus)。",
                en: "Gemini update check returned status '\(ucStatus)'.",
                ru: "Проверка обновлений Gemini вернула статус '\(ucStatus)'.",
                lang
            ))
        }

        guard let manifestObj = updateCheck["manifest"] as? [String: Any],
              let remoteVersionStr = nonEmptyTrimmed(manifestObj["version"] as? String),
              let remoteVer = AppVersion(remoteVersionStr) else {
            throw AntigravityUpdateError.invalidManifest(L10n.t(
                "Gemini 更新清单中的版本号无效。",
                "Invalid version in Gemini update manifest.",
                lang
            ))
        }

        if let localVer = AppVersion(installedVersion), remoteVer <= localVer {
            return (.upToDate(remoteVersion: remoteVersionStr), nextCohort)
        }

        guard let packagesWrapper = manifestObj["packages"] as? [String: Any],
              let packageList = packagesWrapper["package"] as? [[String: Any]],
              !packageList.isEmpty else {
            throw AntigravityUpdateError.invalidManifest(L10n.t(
                "Gemini 更新清单缺少安装包信息。",
                "Gemini update manifest is missing package entries.",
                lang
            ))
        }

        let selectedPackage: [String: Any] = {
            let dmgPackages = packageList.filter { pkg in
                ((pkg["name"] as? String)?.lowercased() ?? "").hasSuffix(".dmg")
            }
            if let requiredDMG = dmgPackages.first(where: { ($0["required"] as? Bool) == true }) {
                return requiredDMG
            }
            if let firstDMG = dmgPackages.first {
                return firstDMG
            }
            return packageList[0]
        }()

        guard let packageName = nonEmptyTrimmed(selectedPackage["name"] as? String),
              let sha256Hex = nonEmptyTrimmed(selectedPackage["hash_sha256"] as? String)?.lowercased() else {
            throw AntigravityUpdateError.invalidManifest(L10n.t(
                "Gemini 更新清单缺少文件名或 SHA-256 校验值。",
                "Gemini update manifest is missing package name or SHA-256 hash.",
                lang
            ))
        }

        let packageSize: Int64? = {
            if let n = selectedPackage["size"] as? NSNumber {
                return n.int64Value
            }
            if let s = selectedPackage["size"] as? String {
                return Int64(s)
            }
            return nil
        }()

        guard let urlsWrapper = updateCheck["urls"] as? [String: Any],
              let urlItems = urlsWrapper["url"] as? [[String: Any]] else {
            throw AntigravityUpdateError.invalidManifest(L10n.t(
                "Gemini 更新清单缺少下载地址列表。",
                "Gemini update manifest is missing download URLs.",
                lang
            ))
        }

        var seen = Set<String>()
        var candidateURLs: [String] = []
        for item in urlItems {
            guard let rawBase = nonEmptyTrimmed(item["codebase"] as? String),
                  let baseURL = URL(string: rawBase),
                  let scheme = baseURL.scheme?.lowercased() else {
                continue
            }
            let allowed = (scheme == "https") || (allowInsecureHTTP && scheme == "http" && AppUpdateService.isLoopbackHost(baseURL.host))
            guard allowed else { continue }

            let normalizedBase = rawBase.hasSuffix("/") ? rawBase : (rawBase + "/")
            guard let fullURL = URL(string: packageName, relativeTo: URL(string: normalizedBase))?.absoluteString else {
                continue
            }
            if seen.insert(fullURL).inserted {
                candidateURLs.append(fullURL)
            }
        }

        let orderedURLs = prioritizeMirrorURLs(candidateURLs)
        guard !orderedURLs.isEmpty else {
            throw AntigravityUpdateError.invalidManifest(L10n.t(
                "Gemini 更新清单中未找到可用的 HTTPS 下载地址。",
                "No valid HTTPS download URL found in Gemini update manifest.",
                lang
            ))
        }

        let manifest = AntigravityUpdateManifest(
            target: .gemini,
            version: remoteVersionStr,
            downloadURLs: orderedURLs,
            fileName: packageName,
            checksumKind: .sha256Hex,
            checksumValue: sha256Hex,
            packageKind: .dmg,
            size: packageSize,
            releaseDate: nil
        )
        try manifest.validate(allowInsecureHTTP: allowInsecureHTTP, lang: lang)
        return (.updateAvailable(manifest), nextCohort)
    }

    static func fetchManifest(
        sourceApp: URL,
        installedVersion: String,
        config: ProxyConfig,
        endpointOverride: URL? = nil,
        allowInsecureHTTPOverride: Bool? = nil,
        defaultsSuiteName: String? = nil
    ) async throws -> (result: AntigravityFeedCheckResult, route: UpdateRoute) {
        let resolved = resolvedEndpointURL()
        let endpointURL = endpointOverride ?? resolved.url
        let allowHTTP = allowInsecureHTTPOverride ?? (
            endpointOverride != nil
                ? (endpointURL.scheme?.lowercased() == "http" && AppUpdateService.isLoopbackHost(endpointURL.host))
                : resolved.allowInsecureHTTP
        )

        let defaults = defaultsSuiteName.flatMap(UserDefaults.init(suiteName:)) ?? .standard
        let channelID = readChannelID(from: sourceApp)
        let persistedCohort = loadPersistedCohort(forChannel: channelID, defaults: defaults)
        let bodyData = try buildOmahaV3RequestBody(
            installedVersion: installedVersion,
            channelID: channelID,
            cohortState: persistedCohort
        )

        let pilotVersion = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "0.3.0"
        let candidates = AppUpdateService.candidateSessions(for: endpointURL, config: config, timeoutResource: 25)
        var lastError: Error?

        for (session, route) in candidates {
            defer { session.finishTasksAndInvalidate() }
            try Task.checkCancellation()

            var request = URLRequest(url: endpointURL)
            request.httpMethod = "POST"
            request.httpBody = bodyData
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
            request.setValue("Antigravity-Pilot/\(pilotVersion)", forHTTPHeaderField: "User-Agent")

            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    throw AntigravityUpdateError.networkError(L10n.t(
                        "无效的网络响应。",
                        "Invalid network response.",
                        config.appLanguage
                    ))
                }
                guard (200..<300).contains(http.statusCode) else {
                    throw AntigravityUpdateError.networkError(L10n.t(
                        zhHans: "检查 Gemini 更新失败（HTTP \(http.statusCode)）。",
                        zhHant: "檢查 Gemini 更新失敗（HTTP \(http.statusCode)）。",
                        en: "Gemini update check failed (HTTP \(http.statusCode)).",
                        ru: "Ошибка проверки обновлений Gemini (HTTP \(http.statusCode)).",
                        config.appLanguage
                    ))
                }

                let parsed = try parseOmahaV3Response(
                    data,
                    installedVersion: installedVersion,
                    previousCohort: persistedCohort,
                    allowInsecureHTTP: allowHTTP,
                    lang: config.appLanguage
                )
                savePersistedCohort(parsed.updatedCohort, forChannel: channelID, defaults: defaults)
                return (parsed.result, route)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
            }
        }

        if let error = lastError {
            throw error
        }
        throw AntigravityUpdateError.networkError(L10n.t(
            "无法连接到 Gemini 更新服务器。",
            "Unable to reach Gemini update server.",
            config.appLanguage
        ))
    }

    static func downloadAndVerifyDMG(
        manifest: AntigravityUpdateManifest,
        config: ProxyConfig,
        updatesDir: URL,
        allowInsecureHTTP: Bool,
        onProgress: @Sendable @escaping (Int64, Int64, UpdateRoute) -> Void
    ) async throws -> (dmgURL: URL, route: UpdateRoute) {
        try manifest.validate(allowInsecureHTTP: allowInsecureHTTP, lang: config.appLanguage)

        let fm = FileManager.default
        let versionDir = updatesDir.appendingPathComponent("v\(manifest.version)", isDirectory: true)
        try fm.createDirectory(at: versionDir, withIntermediateDirectories: true)

        let finalURL = versionDir.appendingPathComponent(manifest.fileName)
        let partURL = versionDir.appendingPathComponent("\(manifest.fileName).part")

        if matchesVerifiedDMG(at: finalURL, manifest: manifest) {
            return (finalURL, .direct)
        }

        let mirrorURLs = (manifest.downloadURLs.isEmpty ? [manifest.downloadURL] : manifest.downloadURLs)
            .compactMap(URL.init(string:))
        guard !mirrorURLs.isEmpty else {
            throw AntigravityUpdateError.invalidManifest(L10n.t(
                "无效的下载地址。",
                "Invalid download URL.",
                config.appLanguage
            ))
        }

        var lastError: Error?

        for downloadURL in mirrorURLs {
            let candidates = AppUpdateService.candidateSessions(for: downloadURL, config: config, timeoutResource: 900)
            for (session, route) in candidates {
                defer { session.finishTasksAndInvalidate() }
                try Task.checkCancellation()
                try? fm.removeItem(at: partURL)

                var request = URLRequest(url: downloadURL)
                request.cachePolicy = .reloadIgnoringLocalCacheData
                request.setValue("Antigravity-Pilot/\(manifest.version)", forHTTPHeaderField: "User-Agent")

                do {
                    let (bytes, response) = try await session.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else {
                        throw AntigravityUpdateError.networkError(L10n.t(
                            "下载响应无效。",
                            "Invalid download response.",
                            config.appLanguage
                        ))
                    }
                    guard (200..<300).contains(http.statusCode) else {
                        throw AntigravityUpdateError.networkError(L10n.t(
                            zhHans: "下载 Gemini 更新包失败（HTTP \(http.statusCode)）。",
                            zhHant: "下載 Gemini 更新套件失敗（HTTP \(http.statusCode)）。",
                            en: "Gemini download failed (HTTP \(http.statusCode)).",
                            ru: "Ошибка загрузки Gemini (HTTP \(http.statusCode)).",
                            config.appLanguage
                        ))
                    }

                    let expectedTotal = http.expectedContentLength > 0
                        ? http.expectedContentLength
                        : (manifest.size ?? 0)

                    fm.createFile(atPath: partURL.path, contents: nil)
                    let handle = try FileHandle(forWritingTo: partURL)
                    var hasher = SHA256()
                    var downloaded: Int64 = 0
                    var buffer: [UInt8] = []
                    buffer.reserveCapacity(65536)
                    var lastReportNs = DispatchTime.now().uptimeNanoseconds

                    do {
                        onProgress(0, expectedTotal, route)
                        for try await byte in bytes {
                            try Task.checkCancellation()
                            buffer.append(byte)
                            if buffer.count >= 65536 {
                                let chunk = Data(buffer)
                                buffer.removeAll(keepingCapacity: true)
                                try handle.write(contentsOf: chunk)
                                hasher.update(data: chunk)
                                downloaded += Int64(chunk.count)

                                let now = DispatchTime.now().uptimeNanoseconds
                                if now - lastReportNs >= 80_000_000 {
                                    lastReportNs = now
                                    onProgress(downloaded, expectedTotal, route)
                                }
                            }
                        }

                        if !buffer.isEmpty {
                            let chunk = Data(buffer)
                            try handle.write(contentsOf: chunk)
                            hasher.update(data: chunk)
                            downloaded += Int64(chunk.count)
                        }
                        try handle.close()
                        onProgress(downloaded, max(expectedTotal, downloaded), route)
                    } catch {
                        try? handle.close()
                        try? fm.removeItem(at: partURL)
                        throw error
                    }

                    if let expectedSize = manifest.size, expectedSize > 0, downloaded != expectedSize {
                        try? fm.removeItem(at: partURL)
                        throw AntigravityUpdateError.targetSizeMismatch(
                            target: .gemini,
                            expected: expectedSize,
                            actual: downloaded
                        )
                    }

                    let actualSHA = hasher.finalize().map { String(format: "%02x", $0) }.joined()
                    let expectedSHA = manifest.checksumValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    guard actualSHA == expectedSHA else {
                        try? fm.removeItem(at: partURL)
                        throw AntigravityUpdateError.sha256Mismatch(
                            target: .gemini,
                            expected: expectedSHA,
                            actual: actualSHA
                        )
                    }

                    try? fm.removeItem(at: finalURL)
                    try fm.moveItem(at: partURL, to: finalURL)
                    return (finalURL, route)
                } catch is CancellationError {
                    try? fm.removeItem(at: partURL)
                    throw CancellationError()
                } catch {
                    try? fm.removeItem(at: partURL)
                    lastError = error
                }
            }
        }

        if let error = lastError {
            throw error
        }
        throw AntigravityUpdateError.networkError(L10n.t("下载失败。", "Download failed.", config.appLanguage))
    }

    static func checkInstallEligibility(
        sourceApp: URL,
        lang: AppLanguage = L10n.current
    ) -> AntigravityInstallEligibility {
        let standardized = sourceApp.standardizedFileURL
        let parentDir = standardized.deletingLastPathComponent()
        let parentValues = try? parentDir.resourceValues(forKeys: [.volumeIsReadOnlyKey])
        if parentValues?.volumeIsReadOnly == true {
            return .manualFallbackRequired(reason: L10n.t(
                "目标目录所在卷为只读文件系统，请下载后手动拖入 /Applications。",
                "Target volume is read-only; install the downloaded DMG into /Applications manually.",
                lang
            ))
        }

        let fm = FileManager.default
        let targetWritable = !fm.fileExists(atPath: standardized.path) || fm.isWritableFile(atPath: standardized.path)
        guard fm.isWritableFile(atPath: parentDir.path), targetWritable else {
            return .manualFallbackRequired(reason: L10n.t(
                "当前账户对 /Applications/Gemini.app 没有写权限，下载校验后请手动拖入 /Applications 并回 Pilot 重建。",
                "Current user lacks write permission for /Applications/Gemini.app; drag it into /Applications manually and rebuild in Pilot.",
                lang
            ))
        }

        return .inPlaceSupported(targetApp: standardized)
    }

    static func extractAndVerifyAppFromDMG(
        dmgURL: URL,
        manifest: AntigravityUpdateManifest,
        stagingRoot: URL,
        requireOfficialSignature: Bool = true,
        lang: AppLanguage = L10n.current
    ) throws -> URL {
        let fm = FileManager.default
        try? fm.removeItem(at: stagingRoot)
        try fm.createDirectory(at: stagingRoot, withIntermediateDirectories: true)

        let mountPoint = try attachDMG(at: dmgURL, lang: lang)
        defer { detachDMG(at: mountPoint) }

        let mountURL = URL(fileURLWithPath: mountPoint, isDirectory: true)
        guard let mountedApp = findGeminiApp(in: mountURL) else {
            try? fm.removeItem(at: stagingRoot)
            throw AntigravityUpdateError.extractionFailed(L10n.t(
                "DMG 镜像内未找到 Gemini.app。",
                "Gemini.app not found inside mounted DMG.",
                lang
            ))
        }

        let stagedApp = stagingRoot.appendingPathComponent("Gemini.app", isDirectory: true)
        do {
            try runProcess("/usr/bin/ditto", [mountedApp.path, stagedApp.path])
        } catch {
            try? fm.removeItem(at: stagingRoot)
            throw AntigravityUpdateError.extractionFailed(L10n.t(
                zhHans: "复制 Gemini 更新包失败：\(error.localizedDescription)",
                zhHant: "複製 Gemini 更新套件失敗：\(error.localizedDescription)",
                en: "Failed to copy Gemini.app from DMG: \(error.localizedDescription)",
                ru: "Не удалось скопировать Gemini.app из DMG: \(error.localizedDescription)",
                lang
            ))
        }

        _ = try? runProcess("/usr/bin/xattr", ["-dr", "com.apple.quarantine", stagedApp.path], allowFailure: true)

        let plistURL = stagedApp.appendingPathComponent("Contents/Info.plist")
        guard let plistData = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any] else {
            try? fm.removeItem(at: stagingRoot)
            throw AntigravityUpdateError.verificationFailed(L10n.t(
                "无法读取新版 Gemini Info.plist。",
                "Unable to read Info.plist of new Gemini bundle.",
                lang
            ))
        }

        let bundleID = (plist["CFBundleIdentifier"] as? String) ?? ""
        guard bundleID == expectedBundleIdentifier else {
            try? fm.removeItem(at: stagingRoot)
            throw AntigravityUpdateError.verificationFailed(L10n.t(
                zhHans: "新版 Gemini Bundle ID 不匹配（\(bundleID)）。",
                zhHant: "新版 Gemini Bundle ID 不符（\(bundleID)）。",
                en: "Unexpected Bundle ID in Gemini update (\(bundleID)).",
                ru: "Неожиданный Bundle ID в обновлении Gemini (\(bundleID)).",
                lang
            ))
        }

        let extractedVersion = ((plist["CFBundleShortVersionString"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let vExtracted = AppVersion(extractedVersion),
           let vExpected = AppVersion(manifest.version),
           vExtracted != vExpected {
            try? fm.removeItem(at: stagingRoot)
            throw AntigravityUpdateError.verificationFailed(L10n.t(
                zhHans: "新版 Gemini 版本号不匹配（预期 \(manifest.version)，实际 \(extractedVersion)）。",
                zhHant: "新版 Gemini 版本號不符（預期 \(manifest.version)，實際 \(extractedVersion)）。",
                en: "Version mismatch in extracted Gemini (expected \(manifest.version), got \(extractedVersion)).",
                ru: "Несовпадение версии Gemini (ожидалось \(manifest.version), получено \(extractedVersion)).",
                lang
            ))
        }

        if requireOfficialSignature {
            do {
                try runProcess("/usr/bin/codesign", [
                    "--verify",
                    "--deep",
                    "--strict",
                    "-R=\(expectedCodeSignRequirement)",
                    stagedApp.path
                ])
            } catch {
                try? fm.removeItem(at: stagingRoot)
                throw AntigravityUpdateError.verificationFailed(L10n.t(
                    "新版 Gemini 未通过 Google LLC 官方代码签名校验，已中止更新。",
                    "New Gemini failed Google LLC official signature verification; update aborted.",
                    lang
                ))
            }
        }

        return stagedApp
    }

    static func atomicallyReplaceSourceApp(
        stagedApp: URL,
        targetApp: URL,
        lang: AppLanguage = L10n.current
    ) throws {
        let fm = FileManager.default
        let parentDir = targetApp.deletingLastPathComponent()
        let backupApp = parentDir.appendingPathComponent(".Gemini.app.backup-\(UUID().uuidString)", isDirectory: true)
        var movedToBackup = false

        do {
            if fm.fileExists(atPath: targetApp.path) {
                try fm.moveItem(at: targetApp, to: backupApp)
                movedToBackup = true
            }
            try fm.moveItem(at: stagedApp, to: targetApp)
        } catch {
            if movedToBackup && !fm.fileExists(atPath: targetApp.path) {
                try? fm.moveItem(at: backupApp, to: targetApp)
            }
            throw AntigravityUpdateError.installFailed(L10n.t(
                zhHans: "替换原版 Gemini 失败（已回滚）：\(error.localizedDescription)",
                zhHant: "替換原版 Gemini 失敗（已回復）：\(error.localizedDescription)",
                en: "Failed to replace original Gemini (rolled back): \(error.localizedDescription)",
                ru: "Не удалось заменить оригинальный Gemini (откат выполнен): \(error.localizedDescription)",
                lang
            ))
        }

        if movedToBackup {
            try? fm.removeItem(at: backupApp)
        }
        _ = try? runProcess("/usr/bin/xattr", ["-dr", "com.apple.quarantine", targetApp.path], allowFailure: true)
        _ = try? runProcess("/usr/bin/touch", [targetApp.path, targetApp.appendingPathComponent("Contents/Info.plist").path], allowFailure: true)
        let lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
        if fm.isExecutableFile(atPath: lsregister) {
            _ = try? runProcess(lsregister, ["-f", targetApp.path], allowFailure: true)
        }
    }

    private static func matchesVerifiedDMG(at url: URL, manifest: AntigravityUpdateManifest) -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return false }
        if let expectedSize = manifest.size, expectedSize > 0 {
            let actualSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
            if actualSize != expectedSize {
                return false
            }
        }
        guard let sha = sha256HexFile(url) else { return false }
        return sha == manifest.checksumValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func sha256HexFile(_ url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while autoreleasepool(invoking: {
            let data = handle.readData(ofLength: 65536)
            if data.isEmpty { return false }
            hasher.update(data: data)
            return true
        }) {}
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func prioritizeMirrorURLs(_ urls: [String]) -> [String] {
        func rank(_ raw: String) -> Int {
            let host = (URL(string: raw)?.host ?? "").lowercased()
            if host == "dl.google.com" { return 0 }
            if host.hasSuffix("gvt1.com") { return 1 }
            if host == "www.google.com" { return 2 }
            return 3
        }
        return urls.enumerated().sorted { lhs, rhs in
            let rl = rank(lhs.element)
            let rr = rank(rhs.element)
            if rl != rr { return rl < rr }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    private static func attachDMG(at dmgURL: URL, lang: AppLanguage) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = ["attach", "-nobrowse", "-readonly", "-noautoopen", "-plist", dmgURL.path]

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        try process.run()
        try? outPipe.fileHandleForWriting.close()
        try? errPipe.fileHandleForWriting.close()

        var errData = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        process.waitUntilExit()

        guard process.terminationStatus == 0,
              let plist = try? PropertyListSerialization.propertyList(from: outData, options: [], format: nil) as? [String: Any],
              let entities = plist["system-entities"] as? [[String: Any]] else {
            let errText = String(data: errData, encoding: .utf8) ?? ""
            throw AntigravityUpdateError.extractionFailed(L10n.t(
                zhHans: "挂载 Gemini DMG 失败：\(errText)",
                zhHant: "掛載 Gemini DMG 失敗：\(errText)",
                en: "Failed to mount Gemini DMG: \(errText)",
                ru: "Ошибка монтирования Gemini DMG: \(errText)",
                lang
            ))
        }

        for entity in entities {
            if let mountPoint = entity["mount-point"] as? String, !mountPoint.isEmpty {
                return mountPoint
            }
        }
        throw AntigravityUpdateError.extractionFailed(L10n.t("未找到 DMG 挂载点。", "DMG mount point not found.", lang))
    }

    private static func detachDMG(at mountPoint: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        p.arguments = ["detach", mountPoint, "-quiet"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 {
            let force = Process()
            force.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
            force.arguments = ["detach", mountPoint, "-force", "-quiet"]
            force.standardOutput = FileHandle.nullDevice
            force.standardError = FileHandle.nullDevice
            try? force.run()
            force.waitUntilExit()
        }
    }

    private static func findGeminiApp(in root: URL) -> URL? {
        let fm = FileManager.default
        let preferred = root.appendingPathComponent("Gemini.app", isDirectory: true)
        if fm.fileExists(atPath: preferred.path) {
            return preferred
        }
        guard let children = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else {
            return nil
        }
        for child in children where child.pathExtension.lowercased() == "app" {
            let plistURL = child.appendingPathComponent("Contents/Info.plist")
            if let data = try? Data(contentsOf: plistURL),
               let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
               (plist["CFBundleIdentifier"] as? String) == expectedBundleIdentifier {
                return child
            }
        }
        return nil
    }

    private static func nonEmptyTrimmed(_ raw: String?) -> String? {
        guard let s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else {
            return nil
        }
        return s
    }

    @discardableResult
    private static func runProcess(_ executable: String, _ arguments: [String], allowFailure: Bool = false) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        try process.run()
        try? pipe.fileHandleForWriting.close()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let output = String(data: data, encoding: .utf8) ?? ""
        if process.terminationStatus != 0 && !allowFailure {
            throw AntigravityUpdateError.installFailed("\(executable) \(arguments.joined(separator: " "))\n\(output)")
        }
        return output
    }
}
