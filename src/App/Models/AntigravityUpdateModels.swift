import Foundation

enum UpdateChecksumKind: Equatable, Sendable {
    case sha512Base64
    case sha256Hex
}

enum UpdatePackageKind: Equatable, Sendable {
    case zip
    case dmg
}

struct AntigravityUpdateManifest: Equatable, Sendable {
    let target: ProxyTargetApp
    let version: String
    let downloadURL: String
    let downloadURLs: [String]
    let fileName: String
    let sha512Base64: String
    let checksumKind: UpdateChecksumKind
    let checksumValue: String
    let packageKind: UpdatePackageKind
    let size: Int64?
    let releaseDate: String?

    init(
        version: String,
        downloadURL: String,
        fileName: String,
        sha512Base64: String,
        size: Int64?,
        releaseDate: String?
    ) {
        self.target = .antigravity
        self.version = version
        self.downloadURL = downloadURL
        self.downloadURLs = [downloadURL]
        self.fileName = fileName
        self.sha512Base64 = sha512Base64
        self.checksumKind = .sha512Base64
        self.checksumValue = sha512Base64
        self.packageKind = .zip
        self.size = size
        self.releaseDate = releaseDate
    }

    init(
        target: ProxyTargetApp,
        version: String,
        downloadURLs: [String],
        fileName: String,
        checksumKind: UpdateChecksumKind,
        checksumValue: String,
        packageKind: UpdatePackageKind,
        size: Int64?,
        releaseDate: String? = nil
    ) {
        self.target = target
        self.version = version
        self.downloadURL = downloadURLs.first ?? ""
        self.downloadURLs = downloadURLs
        self.fileName = fileName
        self.sha512Base64 = checksumKind == .sha512Base64 ? checksumValue : ""
        self.checksumKind = checksumKind
        self.checksumValue = checksumValue
        self.packageKind = packageKind
        self.size = size
        self.releaseDate = releaseDate
    }

    var shortBadgeVersion: String {
        let parts = version.split(separator: ".")
        if parts.count >= 4 {
            return parts.prefix(3).joined(separator: ".")
        }
        return version
    }

    func validate(allowInsecureHTTP: Bool, lang: AppLanguage = L10n.current) throws {
        let name = target.displayName
        guard AppVersion(version) != nil else {
            throw AntigravityUpdateError.invalidManifest(L10n.t(
                "\(name) 更新清单中的版本号无效。",
                "Invalid version in \(name) update manifest.",
                lang
            ))
        }

        let trimmedFile = fileName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedFile.isEmpty,
              !trimmedFile.contains("/"),
              !trimmedFile.contains("..") else {
            throw AntigravityUpdateError.invalidManifest(L10n.t(
                "\(name) 更新清单中的安装包文件名无效。",
                "Invalid installer file name in \(name) update manifest.",
                lang
            ))
        }

        let trimmedChecksum = checksumValue.trimmingCharacters(in: .whitespacesAndNewlines)
        switch checksumKind {
        case .sha512Base64:
            guard let decoded = Data(base64Encoded: trimmedChecksum), decoded.count == 64 else {
                throw AntigravityUpdateError.invalidManifest(L10n.t(
                    "\(name) 更新清单中的 SHA-512 校验值格式无效。",
                    "Invalid SHA-512 checksum in \(name) update manifest.",
                    lang
                ))
            }
        case .sha256Hex:
            let lower = trimmedChecksum.lowercased()
            let hexChars = CharacterSet(charactersIn: "0123456789abcdef")
            guard lower.count == 64,
                  lower.unicodeScalars.allSatisfy({ hexChars.contains($0) }) else {
                throw AntigravityUpdateError.invalidManifest(L10n.t(
                    "\(name) 更新清单中的 SHA-256 校验值格式无效。",
                    "Invalid SHA-256 checksum in \(name) update manifest.",
                    lang
                ))
            }
        }

        let urlsToCheck = downloadURLs.isEmpty ? [downloadURL] : downloadURLs
        guard !urlsToCheck.isEmpty else {
            throw AntigravityUpdateError.invalidManifest(L10n.t(
                "\(name) 更新清单缺少下载地址。",
                "\(name) update manifest is missing a download URL.",
                lang
            ))
        }
        for rawURL in urlsToCheck {
            guard let url = URL(string: rawURL),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "https" || (allowInsecureHTTP && scheme == "http") else {
                throw AntigravityUpdateError.invalidManifest(L10n.t(
                    "\(name) 更新包下载地址必须使用 HTTPS。",
                    "\(name) download URL must use HTTPS.",
                    lang
                ))
            }
        }
    }
}

enum AntigravityFeedCheckResult: Equatable, Sendable {
    case upToDate(remoteVersion: String)
    case updateAvailable(AntigravityUpdateManifest)
}

enum AntigravityInstallEligibility: Equatable, Sendable {
    case inPlaceSupported(targetApp: URL)
    case manualFallbackRequired(reason: String)
}

enum AntigravityUpdateState: Equatable {
    case idle
    case checking
    case upToDate(installedVersion: String, checkedAt: Date, route: UpdateRoute)
    case available(installedVersion: String, manifest: AntigravityUpdateManifest, route: UpdateRoute, eligibility: AntigravityInstallEligibility)
    case downloading(manifest: AntigravityUpdateManifest, downloadedBytes: Int64, totalBytes: Int64, route: UpdateRoute)
    case verifying(manifest: AntigravityUpdateManifest, stage: String)
    case replacingAndRebuilding(manifest: AntigravityUpdateManifest, stage: String)
    case readyForManualInstall(manifest: AntigravityUpdateManifest, zipURL: URL, reason: String)
    case failed(message: String, canRetry: Bool)

    var isBusy: Bool {
        switch self {
        case .checking, .downloading, .verifying, .replacingAndRebuilding:
            return true
        case .idle, .upToDate, .available, .readyForManualInstall, .failed:
            return false
        }
    }

    var activeManifest: AntigravityUpdateManifest? {
        switch self {
        case .available(_, let m, _, _),
             .downloading(let m, _, _, _),
             .verifying(let m, _),
             .replacingAndRebuilding(let m, _),
             .readyForManualInstall(let m, _, _):
            return m
        case .idle, .checking, .upToDate, .failed:
            return nil
        }
    }
}

enum AntigravityUpdateError: LocalizedError {
    case missingSourceApp(String)
    case invalidManifest(String)
    case networkError(String)
    case checksumMismatch(expected: String, actual: String)
    case sha256Mismatch(target: ProxyTargetApp, expected: String, actual: String)
    case sizeMismatch(expected: Int64, actual: Int64)
    case targetSizeMismatch(target: ProxyTargetApp, expected: Int64, actual: Int64)
    case extractionFailed(String)
    case verificationFailed(String)
    case runningInstancesNotExited(String)
    case installFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingSourceApp(let path):
            return L10n.t(
                zhHans: "未找到原版 Antigravity：\(path)",
                zhHant: "找不到原版 Antigravity：\(path)",
                en: "Original Antigravity not found: \(path)",
                ru: "Оригинальный Antigravity не найден: \(path)"
            )
        case .invalidManifest(let msg),
             .networkError(let msg),
             .extractionFailed(let msg),
             .verificationFailed(let msg),
             .runningInstancesNotExited(let msg),
             .installFailed(let msg):
            return msg
        case .checksumMismatch(let expected, let actual):
            return L10n.t(
                zhHans: "Antigravity 安装包 SHA-512 校验失败（期望 \(expected.prefix(12))…，实际 \(actual.prefix(12))…），已自动清理损坏文件。",
                zhHant: "Antigravity 安裝套件 SHA-512 驗證失敗（預期 \(expected.prefix(12))…，實際 \(actual.prefix(12))…），已自動清理損壞檔案。",
                en: "Antigravity package SHA-512 mismatch (expected \(expected.prefix(12))…, got \(actual.prefix(12))…). Corrupted file removed.",
                ru: "Несовпадение SHA-512 пакета Antigravity (ожидалось \(expected.prefix(12))…, получено \(actual.prefix(12))…). Файл удалён."
            )
        case .sha256Mismatch(let target, let expected, let actual):
            let name = target.displayName
            return L10n.t(
                zhHans: "\(name) 安装包 SHA-256 校验失败（期望 \(expected.prefix(12))…，实际 \(actual.prefix(12))…），已自动清理损坏文件。",
                zhHant: "\(name) 安裝套件 SHA-256 驗證失敗（預期 \(expected.prefix(12))…，實際 \(actual.prefix(12))…），已自動清理損壞檔案。",
                en: "\(name) package SHA-256 mismatch (expected \(expected.prefix(12))…, got \(actual.prefix(12))…). Corrupted file removed.",
                ru: "Несовпадение SHA-256 пакета \(name) (ожидалось \(expected.prefix(12))…, получено \(actual.prefix(12))…). Файл удалён."
            )
        case .sizeMismatch(let expected, let actual):
            return L10n.t(
                zhHans: "Antigravity 安装包大小校验失败（期望 \(expected) 字节，实际 \(actual) 字节）。",
                zhHant: "Antigravity 安裝套件大小驗證失敗（預期 \(expected) 位元組，實際 \(actual) 位元組）。",
                en: "Antigravity package size mismatch (expected \(expected) bytes, got \(actual) bytes).",
                ru: "Несовпадение размера пакета Antigravity (ожидалось \(expected) байт, получено \(actual) байт)."
            )
        case .targetSizeMismatch(let target, let expected, let actual):
            let name = target.displayName
            return L10n.t(
                zhHans: "\(name) 安装包大小校验失败（期望 \(expected) 字节，实际 \(actual) 字节）。",
                zhHant: "\(name) 安裝套件大小驗證失敗（預期 \(expected) 位元組，實際 \(actual) 位元組）。",
                en: "\(name) package size mismatch (expected \(expected) bytes, got \(actual) bytes).",
                ru: "Несовпадение размера пакета \(name) (ожидалось \(expected) байт, получено \(actual) байт)."
            )
        }
    }
}
