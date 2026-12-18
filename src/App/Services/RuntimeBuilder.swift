import Darwin
import AppKit
import CryptoKit
import Foundation
import ImageIO
import ServiceManagement
import UniformTypeIdentifiers

struct RunningInstanceInfo: Identifiable, Equatable {
    enum Kind: String {
        case original = "原版"
        case runtime = "Pilot"

        func localizedName(_ lang: AppLanguage, target: ProxyTargetApp = .antigravity) -> String {
            switch self {
            case .original:
                return L10n.t("原版 \(target.displayName)", "Original \(target.displayName)", lang)
            case .runtime:
                return "\(target.displayName) Pilot"
            }
        }
    }

    let id: pid_t
    let kind: Kind
    let target: ProxyTargetApp
    let bundleURL: URL?
    let app: NSRunningApplication

    init(id: pid_t, kind: Kind, target: ProxyTargetApp = .antigravity, bundleURL: URL?, app: NSRunningApplication) {
        self.id = id
        self.kind = kind
        self.target = target
        self.bundleURL = bundleURL
        self.app = app
    }

    static func == (lhs: RunningInstanceInfo, rhs: RunningInstanceInfo) -> Bool {
        lhs.id == rhs.id && lhs.kind == rhs.kind && lhs.target == rhs.target
    }
}

enum RunningInstanceManager {
    static func detectRunningInstances(
        for target: ProxyTargetApp = .antigravity,
        support: AppSupport = AppSupport()
    ) -> [RunningInstanceInfo] {
        let runtimePath = support.runtimeApp(for: target).standardizedFileURL.path
        let legacyRuntimePath = (target == .antigravity) ? support.legacyRuntimeApp.standardizedFileURL.path : ""
        let sourcePath = support.sourceApp(for: target).standardizedFileURL.path
        var results: [RunningInstanceInfo] = []

        for app in NSWorkspace.shared.runningApplications {
            guard !app.isTerminated else { continue }
            let bundleId = app.bundleIdentifier ?? ""
            let bundlePath = app.bundleURL?.standardizedFileURL.path ?? ""

            let isRuntime: Bool
            if target == .antigravity {
                isRuntime = bundleId == target.runtimeBundleIdentifier
                    || bundleId == "com.google.antigravity.proxy.runtime"
                    || bundlePath == runtimePath
                    || (!legacyRuntimePath.isEmpty && bundlePath == legacyRuntimePath)
            } else {
                isRuntime = bundleId == target.runtimeBundleIdentifier
                    || bundlePath == runtimePath
            }

            if isRuntime {
                results.append(RunningInstanceInfo(
                    id: app.processIdentifier,
                    kind: .runtime,
                    target: target,
                    bundleURL: app.bundleURL,
                    app: app
                ))
            } else if bundleId == target.sourceBundleIdentifier || bundlePath == sourcePath {
                results.append(RunningInstanceInfo(
                    id: app.processIdentifier,
                    kind: .original,
                    target: target,
                    bundleURL: app.bundleURL,
                    app: app
                ))
            }
        }
        return results
    }

    static func terminateGracefully(
        _ instances: [RunningInstanceInfo],
        timeoutSeconds: TimeInterval = 5.0
    ) async -> Bool {
        guard !instances.isEmpty else { return true }
        await MainActor.run {
            for item in instances where !item.app.isTerminated {
                item.app.terminate()
            }
        }

        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while Date() < deadline {
            let allExited = await MainActor.run {
                instances.allSatisfy { $0.app.isTerminated }
            }
            if allExited { return true }
            try? await Task.sleep(nanoseconds: 120_000_000)
        }
        return await MainActor.run {
            instances.allSatisfy { $0.app.isTerminated }
        }
    }

    static func forceTerminate(_ instances: [RunningInstanceInfo]) async -> Bool {
        await MainActor.run {
            for item in instances where !item.app.isTerminated {
                item.app.forceTerminate()
            }
        }
        try? await Task.sleep(nanoseconds: 400_000_000)
        return await MainActor.run {
            instances.allSatisfy { $0.app.isTerminated }
        }
    }
}

enum LoginItemManager {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static var statusDescription: String {
        statusDescription(for: L10n.current)
    }

    static func statusDescription(for lang: AppLanguage) -> String {
        switch SMAppService.mainApp.status {
        case .enabled:
            return L10n.t("已开启登录时启动", "Launch at login enabled", lang)
        case .requiresApproval:
            return L10n.t("需在系统设置 → 登录项中允许", "Approval needed in System Settings → Login Items", lang)
        case .notRegistered:
            return L10n.t("未开启", "Disabled", lang)
        case .notFound:
            return L10n.t("请先将应用移至 /Applications", "Move app to /Applications first", lang)
        @unknown default:
            return L10n.t("未知状态", "Unknown", lang)
        }
    }

    static func compactBadgeText(for lang: AppLanguage) -> String {
        switch SMAppService.mainApp.status {
        case .enabled:
            return L10n.t(zhHans: "开机自启", zhHant: "開機自啟", en: "Login On", ru: "Автозапуск", lang)
        case .requiresApproval:
            return L10n.t(zhHans: "待系统允许", zhHant: "待系統允許", en: "Approval Needed", ru: "Нужно разреш.", lang)
        case .notRegistered, .notFound:
            return L10n.t(zhHans: "自启未开", zhHant: "自啟未開", en: "Login Off", ru: "Автозап. выкл.", lang)
        @unknown default:
            return L10n.t(zhHans: "自启未开", zhHant: "自啟未開", en: "Login Off", ru: "Автозап. выкл.", lang)
        }
    }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            if SMAppService.mainApp.status != .enabled {
                try SMAppService.mainApp.register()
            }
        } else {
            if SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval {
                try SMAppService.mainApp.unregister()
            }
        }
    }
}

struct BuilderResources {
    let dylib: URL
    let launcher: URL
    let iconPNG: URL
    let iconICNS: URL?
    let geminiIconPNG: URL?
    let geminiIconICNS: URL?
}

struct RuntimeIcon {
    let name: String
    let icns: URL
}

enum RuntimeIconComposer {
    static func loadLargestCGImage(from url: URL) -> CGImage? {
        guard let img = NSImage(contentsOf: url) else { return nil }
        let reps = img.representations.compactMap { $0 as? NSBitmapImageRep }
        if let best = reps.max(by: { $0.pixelsWide < $1.pixelsWide }), let cg = best.cgImage {
            return cg
        }
        var proposed = NSRect(origin: .zero, size: img.size)
        return img.cgImage(forProposedRect: &proposed, context: nil, hints: nil)
    }

    static func resolveSourceIconURL(sourceApp: URL) -> URL? {
        let fm = FileManager.default
        let resourcesDir = sourceApp.appendingPathComponent("Contents/Resources", isDirectory: true)
        let infoPlist = sourceApp.appendingPathComponent("Contents/Info.plist")
        if let data = try? Data(contentsOf: infoPlist),
           let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
           let iconFile = (plist["CFBundleIconFile"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !iconFile.isEmpty {
            let direct = resourcesDir.appendingPathComponent(iconFile)
            if fm.fileExists(atPath: direct.path) {
                return direct
            }
            if !iconFile.lowercased().hasSuffix(".icns") {
                let withExt = resourcesDir.appendingPathComponent("\(iconFile).icns")
                if fm.fileExists(atPath: withExt.path) {
                    return withExt
                }
            }
        }
        for candidate in ["icon.icns", "AppIcon.icns"] {
            let url = resourcesDir.appendingPathComponent(candidate)
            if fm.fileExists(atPath: url.path) {
                return url
            }
        }
        return nil
    }

    static func loadOriginalSourceCGImage(sourceApp: URL) -> CGImage? {
        if let icnsURL = resolveSourceIconURL(sourceApp: sourceApp),
           let cg = loadLargestCGImage(from: icnsURL) {
            return cg
        }
        guard FileManager.default.fileExists(atPath: sourceApp.path) else { return nil }
        let fallback = NSWorkspace.shared.icon(forFile: sourceApp.path)
        let reps = fallback.representations.compactMap { $0 as? NSBitmapImageRep }
        if let best = reps.max(by: { $0.pixelsWide < $1.pixelsWide }), let cg = best.cgImage {
            return cg
        }
        var proposed = NSRect(origin: .zero, size: fallback.size)
        return fallback.cgImage(forProposedRect: &proposed, context: nil, hints: nil)
    }

    static func composeOriginalWithBadgeCGImage(sourceApp: URL, pilotIconPNG: URL) -> CGImage? {
        guard let origCG = loadOriginalSourceCGImage(sourceApp: sourceApp),
              let pilotCG = loadLargestCGImage(from: pilotIconPNG) else {
            return nil
        }

        let size = 1024
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let cg = CGContext(
                data: nil,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }

        cg.clear(CGRect(x: 0, y: 0, width: size, height: size))
        cg.interpolationQuality = .high
        cg.draw(origCG, in: CGRect(x: 0, y: 0, width: size, height: size))

        // Crop the cat's face tightly from inside the 824x824 squircle so no outer squircle edge leaks into the circular badge.
        let cropRect = CGRect(
            x: CGFloat(pilotCG.width) * 0.184,
            y: CGFloat(pilotCG.height) * 0.141,
            width: CGFloat(pilotCG.width) * 0.582,
            height: CGFloat(pilotCG.height) * 0.582
        )
        let badgeArt = pilotCG.cropping(to: cropRect) ?? pilotCG

        let center = CGPoint(x: 760, y: 264)
        let outerRadius: CGFloat = 176
        let borderWidth: CGFloat = 18
        let outerRect = CGRect(x: center.x - outerRadius, y: center.y - outerRadius, width: outerRadius * 2, height: outerRadius * 2)
        let innerRadius = outerRadius - borderWidth
        let innerRect = CGRect(x: center.x - innerRadius, y: center.y - innerRadius, width: innerRadius * 2, height: innerRadius * 2)

        cg.saveGState()
        cg.setShadow(offset: CGSize(width: 0, height: -8), blur: 20, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.28))
        cg.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        cg.fillEllipse(in: outerRect)
        cg.restoreGState()

        cg.saveGState()
        cg.setStrokeColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.14))
        cg.setLineWidth(2.0)
        cg.strokeEllipse(in: outerRect.insetBy(dx: 1, dy: 1))
        cg.restoreGState()

        cg.saveGState()
        cg.addEllipse(in: innerRect)
        cg.clip()
        cg.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        cg.fill(innerRect)
        cg.interpolationQuality = .high
        cg.draw(badgeArt, in: innerRect)
        cg.restoreGState()

        cg.saveGState()
        cg.setStrokeColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.08))
        cg.setLineWidth(1.5)
        cg.strokeEllipse(in: innerRect)
        cg.restoreGState()

        return cg.makeImage()
    }

    static func composeOriginalWithBadgeNSImage(sourceApp: URL, pilotIconPNG: URL) -> NSImage? {
        guard let cg = composeOriginalWithBadgeCGImage(sourceApp: sourceApp, pilotIconPNG: pilotIconPNG) else {
            return nil
        }
        let rep = NSBitmapImageRep(cgImage: cg)
        rep.size = NSSize(width: 1024, height: 1024)
        let img = NSImage(size: NSSize(width: 1024, height: 1024))
        img.addRepresentation(rep)
        return img
    }

    static func writePNG(_ cgImage: CGImage, to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw BuilderError.commandFailed("Failed to create PNG destination: \(url.path)")
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw BuilderError.commandFailed("Failed to finalize PNG: \(url.path)")
        }
    }
}

enum HotUpdateCheckResult: Equatable, Sendable {
    case hotUpdateReady
    case missingSourceApp
    case runtimeNotBuilt
    case runtimeIncomplete
    case proxyBinaryUpdated
    case legacyUpdaterPresent
    case sourceVersionChanged
    case iconStyleChanged
    case pilotIconUpdated
    case signingIdentityChanged
    case signatureInvalid

    var canHotUpdate: Bool {
        self == .hotUpdateReady
    }

    func pillTitle(_ lang: AppLanguage) -> String {
        switch self {
        case .hotUpdateReady:
            return L10n.t(
                zhHans: "0.1s 免重建热更新",
                zhHant: "0.1s 免重建熱更新",
                en: "0.1s Hot Update",
                ru: "0.1с Хот-апдейт",
                lang
            )
        case .missingSourceApp:
            return L10n.t(
                zhHans: "未找到原版",
                zhHant: "未找到原版",
                en: "Source Missing",
                ru: "Нет оригинала",
                lang
            )
        case .runtimeNotBuilt:
            return L10n.t(
                zhHans: "需首次构建副本",
                zhHant: "需首次建置副本",
                en: "Build Required",
                ru: "Нужна сборка",
                lang
            )
        case .runtimeIncomplete:
            return L10n.t(
                zhHans: "需重建 · 副本不完整",
                zhHant: "需重建 · 副本不完整",
                en: "Rebuild · Incomplete",
                ru: "Пересборка · Неполная",
                lang
            )
        case .proxyBinaryUpdated:
            return L10n.t(
                zhHans: "需重建 · 代理组件已更新",
                zhHant: "需重建 · 代理元件已更新",
                en: "Rebuild · Binary Updated",
                ru: "Пересборка · Компоненты",
                lang
            )
        case .legacyUpdaterPresent:
            return L10n.t(
                zhHans: "需重建 · 停用旧更新器",
                zhHant: "需重建 · 停用舊更新器",
                en: "Rebuild · Legacy Updater",
                ru: "Пересборка · Обновление",
                lang
            )
        case .sourceVersionChanged:
            return L10n.t(
                zhHans: "需重建 · 原版已更新",
                zhHant: "需重建 · 原版已更新",
                en: "Rebuild · App Updated",
                ru: "Пересборка · Новая IDE",
                lang
            )
        case .iconStyleChanged:
            return L10n.t(
                zhHans: "需重建 · 图标已切换",
                zhHant: "需重建 · 圖示已切換",
                en: "Rebuild · Icon Changed",
                ru: "Пересборка · Значок",
                lang
            )
        case .pilotIconUpdated:
            return L10n.t(
                zhHans: "需重建 · 新图标可用",
                zhHant: "需重建 · 新圖示可用",
                en: "Rebuild · New Icon",
                ru: "Пересборка · Новый значок",
                lang
            )
        case .signingIdentityChanged:
            return L10n.t(
                zhHans: "需重建 · 应用固定签名",
                zhHant: "需重建 · 套用固定簽章",
                en: "Rebuild · Apply Signing",
                ru: "Пересборка · Подпись",
                lang
            )
        case .signatureInvalid:
            return L10n.t(
                zhHans: "需重建 · 签名需修复",
                zhHant: "需重建 · 簽章需修復",
                en: "Rebuild · Re-sign Needed",
                ru: "Пересборка · Подпись",
                lang
            )
        }
    }

    func detailReason(_ lang: AppLanguage, target: ProxyTargetApp = .antigravity) -> String {
        switch self {
        case .hotUpdateReady:
            return L10n.t(
                zhHans: "代理副本与原版版本、核心组件、图标及签名均一致；修改端口或绕过规则将直接写入外置 proxy.env，0.1s 热更新启动。",
                zhHant: "代理副本與原版版本、核心元件、圖示及簽章均一致；修改連接埠或繞過規則將直接寫入外置 proxy.env，0.1s 熱更新啟動。",
                en: "Runtime copy matches source version, proxy binaries, icon, and signature; port or NO_PROXY edits write directly to external proxy.env in 0.1s.",
                ru: "Копия совпадает с оригиналом, компонентами, значком и подписью; смена портов или NO_PROXY обновляет proxy.env за 0.1 с.",
                lang
            )
        case .missingSourceApp:
            return L10n.t(
                zhHans: "未检测到原版 \(target.sourceAppPath)，请先安装原版应用。",
                zhHant: "未偵測到原版 \(target.sourceAppPath)，請先安裝原版應用。",
                en: "Original \(target.sourceAppPath) was not found. Install it first.",
                ru: "Оригинальное приложение \(target.sourceAppPath) не найдено. Сначала установите его.",
                lang
            )
        case .runtimeNotBuilt:
            return L10n.t(
                zhHans: "尚未创建用户空间代理副本，点击右侧按钮将从原版应用生成并签名隔离副本。",
                zhHant: "尚未建立使用者空間代理副本，點擊右側按鈕將從原版應用產生並簽署隔離副本。",
                en: "Isolated proxy copy does not exist yet. Click the button on the right to build and sign it.",
                ru: "Изолированная копия ещё не создана. Нажмите кнопку справа для сборки и подписи.",
                lang
            )
        case .runtimeIncomplete:
            return L10n.t(
                zhHans: "代理副本缺少启动器或代理动态库，需要重建副本以恢复完整性。",
                zhHant: "代理副本缺少啟動器或代理動態函式庫，需要重建副本以恢復完整性。",
                en: "Runtime copy is missing the launcher or proxy dylib and must be rebuilt.",
                ru: "В копии отсутствуют лаунчер или библиотека прокси — требуется пересборка.",
                lang
            )
        case .proxyBinaryUpdated:
            return L10n.t(
                zhHans: "当前 Pilot 内置的启动器或 dylib 代理核心已更新，需要重建副本以同步最新代理内核。",
                zhHant: "目前 Pilot 內建的啟動器或 dylib 代理核心已更新，需要重建副本以同步最新代理核心。",
                en: "Bundled launcher or proxy dylib has been updated. Rebuild the runtime copy to apply the new binaries.",
                ru: "Встроенный лаунчер или dylib прокси обновились — пересоберите копию для их применения.",
                lang
            )
        case .legacyUpdaterPresent:
            return L10n.t(
                zhHans: "检测到旧版副本内保留了 app-update.yml，需一次性重建以停用副本内自更新报错循环。",
                zhHant: "偵測到舊版副本內保留了 app-update.yml，需一次性重建以停用副本內自更新報錯迴圈。",
                en: "Legacy app-update.yml detected inside the copy. One-time rebuild removes it to stop Squirrel error loops.",
                ru: "В копии найден устаревший app-update.yml. Разовая пересборка отключит цикл ошибок Squirrel.",
                lang
            )
        case .sourceVersionChanged:
            return L10n.t(
                zhHans: "检测到 \(target.sourceAppPath) 版本或构建号已变化，需重建代理副本以同步原版更新。",
                zhHant: "偵測到 \(target.sourceAppPath) 版本或建置號已變更，需重建代理副本以同步原版更新。",
                en: "Source \(target.sourceAppPath) version or build changed. Rebuild the runtime copy to stay in sync.",
                ru: "Версия или сборка \(target.sourceAppPath) изменились — пересоберите копию.",
                lang
            )
        case .iconStyleChanged:
            return L10n.t(
                zhHans: "应用图标样式已切换，需重新打包并签名代理副本生效。",
                zhHant: "應用圖示樣式已切換，需重新打包並簽署代理副本生效。",
                en: "App icon style changed. Rebuild and re-sign the runtime copy to apply.",
                ru: "Изменён стиль значка — требуется пересборка и переподпись копии.",
                lang
            )
        case .pilotIconUpdated:
            return L10n.t(
                zhHans: "检测到新版 Pilot 图标，点击右侧按钮重建代理副本后，将同步更新 Dock 与应用窗口图标。",
                zhHant: "偵測到新版 Pilot 圖示，點擊右側按鈕重建代理副本後，將同步更新 Dock 與應用視窗圖示。",
                en: "A new Pilot icon is available. Rebuild the runtime copy to update your Dock and app window icon.",
                ru: "Доступен новый значок Pilot. Пересоберите копию, чтобы обновить значок в Dock и окне.",
                lang
            )
        case .signingIdentityChanged:
            return L10n.t(
                zhHans: "已开启本地持久化签名，需重建一次代理副本以应用固定证书（之后重建不再重复弹出文件访问授权）。",
                zhHant: "已開啟本機持久化簽章，需重建一次代理副本以套用固定憑證（之後重建不再重複彈出檔案存取授權）。",
                en: "Persistent local signing is enabled. Rebuild once to apply the certificate so future rebuilds keep file permissions.",
                ru: "Включена постоянная локальная подпись. Пересоберите копию один раз, чтобы будущие пересборки сохраняли доступ к файлам.",
                lang
            )
        case .signatureInvalid:
            return L10n.t(
                zhHans: "代理副本当前代码签名校验未通过，需重建并重新本地签名后才能启动。",
                zhHant: "代理副本目前程式碼簽章驗證未通過，需重建並重新本機簽署後才能啟動。",
                en: "Runtime copy failed quick code-signature verification and needs to be rebuilt and re-signed.",
                ru: "Проверка подписи копии не пройдена — требуется пересборка и переподпись.",
                lang
            )
        }
    }
}

extension ProxyConfig {
    func effectiveProxyEndpoint(
        systemSnapshot: SystemProxySnapshot?
    ) -> (host: String, hookPort: Int, envScheme: String, envPort: Int, usedSystemProxy: Bool) {
        if let resolved = systemSnapshot?.resolved {
            return effectiveProxyEndpoint(
                systemHost: resolved.host,
                systemHookPort: resolved.hookPort,
                systemEnvScheme: resolved.envScheme,
                systemEnvPort: resolved.envPort
            )
        }
        return effectiveProxyEndpoint()
    }
}

final class RuntimeBuilder {
    private let config: ProxyConfig
    private let target: ProxyTargetApp
    private let support: AppSupport
    private let progress: (String) -> Void
    private let fileManager = FileManager.default

    init(
        config: ProxyConfig,
        target: ProxyTargetApp = .antigravity,
        support: AppSupport,
        progress: @escaping (String) -> Void
    ) {
        self.config = config
        self.target = target
        self.support = support
        self.progress = progress
    }

    private static let bundledSHALock = NSLock()
    private static var bundledSHACache: [String: String] = [:]

    private static func cachedBundledSHA256(_ url: URL) -> String? {
        let key = url.path
        bundledSHALock.lock()
        if let hit = bundledSHACache[key] {
            bundledSHALock.unlock()
            return hit
        }
        bundledSHALock.unlock()
        guard let digest = sha256File(url) else { return nil }
        bundledSHALock.lock()
        bundledSHACache[key] = digest
        bundledSHALock.unlock()
        return digest
    }

    @discardableResult
    static func removeRuntimeCopy(
        for target: ProxyTargetApp,
        support: AppSupport = AppSupport(),
        moveToTrash: Bool = true
    ) throws -> Bool {
        let fm = FileManager.default
        let runtimeRoot = support.runtimeRoot.standardizedFileURL
        let runtimeURL = support.runtimeApp(for: target).standardizedFileURL
        guard runtimeURL.path.hasPrefix(runtimeRoot.path + "/"),
              runtimeURL.lastPathComponent == target.runtimeBundleName else {
            throw BuilderError.commandFailed("Refused to remove unexpected runtime path: \(runtimeURL.path)")
        }
        guard fm.fileExists(atPath: runtimeURL.path) else {
            return false
        }
        if moveToTrash {
            do {
                try fm.trashItem(at: runtimeURL, resultingItemURL: nil)
                return true
            } catch {
                try fm.removeItem(at: runtimeURL)
                return true
            }
        } else {
            try fm.removeItem(at: runtimeURL)
            return true
        }
    }

    static func evaluateHotUpdate(
        config: ProxyConfig,
        target: ProxyTargetApp = .antigravity,
        support: AppSupport = AppSupport(),
        resolvedIdentity: ResolvedSigningIdentity? = nil,
        hasPreResolvedIdentity: Bool = false,
        skipSignatureVerify: Bool = false
    ) -> HotUpdateCheckResult {
        let runtime = support.runtimeApp(for: target)
        let source = support.sourceApp(for: target)
        let fm = FileManager.default

        guard fm.fileExists(atPath: source.path) else {
            return .missingSourceApp
        }
        guard fm.fileExists(atPath: runtime.path) else {
            return .runtimeNotBuilt
        }
        guard let resourcePath = Bundle.main.resourcePath else {
            return .runtimeIncomplete
        }

        let builderBase = URL(fileURLWithPath: resourcePath, isDirectory: true)
        let builderLauncher = builderBase.appendingPathComponent("AntigravityProxyLauncher")
        let builderDylib = builderBase.appendingPathComponent("libantigravity_proxy.dylib")
        let runtimeLauncher = runtime.appendingPathComponent("Contents/MacOS/AntigravityProxyLauncher")
        let runtimeDylib = runtime.appendingPathComponent("Contents/Resources/libantigravity_proxy.dylib")

        guard fm.fileExists(atPath: runtimeLauncher.path),
              fm.fileExists(atPath: runtimeDylib.path) else {
            return .runtimeIncomplete
        }

        let sourcePlist = source.appendingPathComponent("Contents/Info.plist")
        let runtimeProxyEnv = runtime.appendingPathComponent("Contents/Resources/proxy.env")
        let currentLauncherSHA = cachedBundledSHA256(builderLauncher)
        let currentDylibSHA = cachedBundledSHA256(builderDylib)
        let recordedLauncherSHA = readEnvValue(key: "AG_LAUNCHER_SOURCE_SHA256", from: runtimeProxyEnv)
        let recordedDylibSHA = readEnvValue(key: "AG_DYLIB_SOURCE_SHA256", from: runtimeProxyEnv)

        let binariesMatch: Bool
        if let recordedLauncherSHA, let recordedDylibSHA {
            binariesMatch = (recordedLauncherSHA == currentLauncherSHA && recordedDylibSHA == currentDylibSHA)
        } else {
            binariesMatch = (currentLauncherSHA == sha256File(runtimeLauncher) && currentDylibSHA == sha256File(runtimeDylib))
        }
        guard binariesMatch else {
            return .proxyBinaryUpdated
        }

        if target == .gemini {
            let recordedTarget = readEnvValue(key: "AG_TARGET_APP", from: runtimeProxyEnv)
            let recordedDNSMode = readEnvValue(key: "AG_PROXY_DNS_MODE", from: runtimeProxyEnv)
            if recordedTarget != target.rawValue || recordedDNSMode != target.defaultDNSModeEnvValue {
                return .proxyBinaryUpdated
            }
        }

        if target.isElectronApp {
            let runtimeAppUpdateYML = runtime.appendingPathComponent("Contents/Resources/app-update.yml")
            if fm.fileExists(atPath: runtimeAppUpdateYML.path) {
                return .legacyUpdaterPresent
            }
        }

        let sourceVersion = readBundleShortVersion(at: sourcePlist)
        let builtVersion = readEnvValue(key: "AG_SOURCE_VERSION", from: runtimeProxyEnv)
        if !sourceVersion.isEmpty && sourceVersion != builtVersion {
            return .sourceVersionChanged
        }

        let sourceBuild = readBundleVersion(at: sourcePlist)
        let builtBuild = readEnvValue(key: "AG_SOURCE_BUILD", from: runtimeProxyEnv)
        if !sourceBuild.isEmpty, let builtBuild, !builtBuild.isEmpty, sourceBuild != builtBuild {
            return .sourceVersionChanged
        }

        let desiredIconStyle = config.iconStyle(for: target)
        let recordedIconStyle = readEnvValue(key: "AG_ICON_STYLE", from: runtimeProxyEnv)
            .flatMap(RuntimeIconStyle.init(rawValue:))
        let runtimeStyle: RuntimeIconStyle = recordedIconStyle ?? (isRuntimeUsingOriginalIcon(app: runtime, target: target) ? .original : .pilotCat)

        if runtimeStyle != desiredIconStyle {
            if recordedIconStyle == nil && runtimeStyle != .original && desiredIconStyle != .original {
                return .pilotIconUpdated
            }
            return .iconStyleChanged
        }

        if desiredIconStyle != .original {
            let iconSourceFileName: String = (target == .gemini && desiredIconStyle == .pilotCat)
                ? "gemini-pilot-icon.png"
                : "icon.png"
            let builderIconPNG = builderBase.appendingPathComponent(iconSourceFileName)
            let fallbackIconPNG = builderBase.appendingPathComponent("icon.png")
            let effectiveBuilderIconPNG = fm.fileExists(atPath: builderIconPNG.path) ? builderIconPNG : fallbackIconPNG
            if let recordedIconSHA = readEnvValue(key: "AG_ICON_SOURCE_SHA256", from: runtimeProxyEnv) {
                if let currentIconSHA = cachedBundledSHA256(effectiveBuilderIconPNG), recordedIconSHA != currentIconSHA {
                    return .pilotIconUpdated
                }
            } else {
                if desiredIconStyle == .originalWithBadge {
                    return .pilotIconUpdated
                }
                let icnsName = target.runtimeIconFileName
                let builderIconICNS = builderBase.appendingPathComponent(icnsName)
                let runtimeIconICNS = runtime.appendingPathComponent("Contents/Resources/\(icnsName)")
                if fm.fileExists(atPath: builderIconICNS.path),
                   cachedBundledSHA256(builderIconICNS) != sha256File(runtimeIconICNS) {
                    return .pilotIconUpdated
                }
            }
        }

        if config.signingMode == .localSelfSigned {
            let effectiveIdentity = hasPreResolvedIdentity
                ? resolvedIdentity
                : SigningIdentityManager(support: support).resolveReadyIdentity()
            if let effectiveIdentity {
                let recordedSigningSHA = readEnvValue(key: "AG_SIGNING_IDENTITY_SHA1", from: runtimeProxyEnv)
                if let recordedSigningSHA {
                    if recordedSigningSHA.caseInsensitiveCompare(effectiveIdentity.sha1) != .orderedSame {
                        return .signingIdentityChanged
                    }
                } else if !skipSignatureVerify && SigningIdentityManager.isBundleAdHoc(runtime) {
                    return .signingIdentityChanged
                }
            }
        }

        if skipSignatureVerify {
            return .hotUpdateReady
        }
        return verifySignatureQuick(app: runtime) ? .hotUpdateReady : .signatureInvalid
    }

    static func canFastHotUpdate(
        config: ProxyConfig,
        target: ProxyTargetApp = .antigravity,
        support: AppSupport = AppSupport()
    ) -> Bool {
        evaluateHotUpdate(config: config, target: target, support: support).canHotUpdate
    }

    func applyAndLaunch(forceRebuild: Bool = false) throws -> BuildApplyOutcome {
        let sourceAppURL = support.sourceApp(for: target)
        guard fileManager.fileExists(atPath: sourceAppURL.path) else {
            throw BuilderError.missingSourceApp(sourceAppURL.path)
        }

        try support.ensureRoot()
        let sourcePlist = sourceAppURL.appendingPathComponent("Contents/Info.plist")
        let sourceVersion = Self.readBundleShortVersion(at: sourcePlist)
        let sourceBuild = Self.readBundleVersion(at: sourcePlist)

        progress(L10n.t("写入外置代理配置...", "Writing external proxy config...", config.appLanguage))
        try Self.writeProxyEnv(config: config, to: support.externalProxyEnvURL, sourceVersion: nil, sourceBuild: nil)

        if !forceRebuild && Self.canFastHotUpdate(config: config, target: target, support: support) {
            progress(L10n.t("极速热更新配置（免重建）...", "Fast hot-updating config...", config.appLanguage))
            try launchRuntimeApp()
            return .fastHotUpdated
        }

        try rebuildRuntime(sourceVersion: sourceVersion, sourceBuild: sourceBuild)
        try launchRuntimeApp()
        return .fullRebuilt
    }

    private func rebuildRuntime(sourceVersion: String, sourceBuild: String) throws {
        let resources = try builderResources()
        let sourceAppURL = support.sourceApp(for: target)
        let app = support.runtimeApp(for: target)
        let stagingPrefix = target == .gemini ? ".Gemini-Pilot" : ".Antigravity-Pilot"
        let stagingApp = support.runtimeRoot.appendingPathComponent(
            "\(stagingPrefix)-staging-\(UUID().uuidString).app",
            isDirectory: true
        )
        let backupApp = support.runtimeRoot.appendingPathComponent(
            "\(stagingPrefix)-backup-\(UUID().uuidString).app",
            isDirectory: true
        )
        let contents = stagingApp.appendingPathComponent("Contents", isDirectory: true)
        let macOS = contents.appendingPathComponent("MacOS", isDirectory: true)
        let appResources = contents.appendingPathComponent("Resources", isDirectory: true)
        let launcherDest = macOS.appendingPathComponent("AntigravityProxyLauncher")
        let dylibDest = appResources.appendingPathComponent("libantigravity_proxy.dylib")
        let hadExistingRuntime = fileManager.fileExists(atPath: app.path)
        let previousIconFingerprint = hadExistingRuntime ? iconFingerprint(for: app) : nil
        let lang = config.appLanguage
        let desiredIconStyle = config.iconStyle(for: target)

        try fileManager.createDirectory(at: support.runtimeRoot, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: stagingApp) }

        progress(L10n.t("复制原版 \(target.displayName)...", "Copying original \(target.displayName)...", lang))
        try run("/usr/bin/ditto", [sourceAppURL.path, stagingApp.path])

        progress(L10n.t("写入代理组件...", "Installing proxy components...", lang))
        try fileManager.createDirectory(at: macOS, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: appResources, withIntermediateDirectories: true)
        try? fileManager.removeItem(at: launcherDest)
        try fileManager.copyItem(at: resources.launcher, to: launcherDest)
        try? fileManager.removeItem(at: dylibDest)
        try fileManager.copyItem(at: resources.dylib, to: dylibDest)

        let pilotIconPNGForTarget: URL = (target == .gemini ? (resources.geminiIconPNG ?? resources.iconPNG) : resources.iconPNG)
        let iconSourceSHA256: String? = {
            switch desiredIconStyle {
            case .original: return nil
            case .originalWithBadge: return Self.sha256File(resources.iconPNG)
            case .pilotCat: return Self.sha256File(pilotIconPNGForTarget)
            }
        }()
        let launcherSourceSHA256 = Self.sha256File(resources.launcher)
        let dylibSourceSHA256 = Self.sha256File(resources.dylib)
        let resolvedSigning: ResolvedSigningIdentity? = {
            guard config.signingMode == .localSelfSigned else { return nil }
            let mgr = SigningIdentityManager(support: support)
            guard let candidate = mgr.resolveReadyIdentity() else { return nil }
            do {
                try mgr.preflightVerifyIdentity(candidate)
                return candidate
            } catch {
                return nil
            }
        }()
        try Self.writeProxyEnv(
            config: config,
            to: appResources.appendingPathComponent("proxy.env"),
            sourceVersion: sourceVersion,
            sourceBuild: sourceBuild,
            iconStyle: desiredIconStyle,
            iconSourceSHA256: iconSourceSHA256,
            launcherSourceSHA256: launcherSourceSHA256,
            dylibSourceSHA256: dylibSourceSHA256,
            signingIdentitySHA1: resolvedSigning?.sha1 ?? "adhoc",
            targetApp: target,
            sourceAppPath: sourceAppURL.path
        )
        try run("/bin/chmod", ["+x", launcherDest.path])

        switch desiredIconStyle {
        case .original:
            progress(L10n.t("修改 bundle 信息（保留原版图标）...", "Updating bundle info (original icon)...", lang))
            try configureRuntimeApp(app: stagingApp, icon: nil)

        case .pilotCat:
            progress(L10n.t("生成图标...", "Generating app icon...", lang))
            let icon = try prepareIcon(resources: resources, appResources: appResources)

            progress(L10n.t("修改 bundle 信息...", "Updating bundle info...", lang))
            try configureRuntimeApp(app: stagingApp, icon: icon)

            if target.isElectronApp {
                progress(L10n.t("Patch Electron 图标...", "Patching Electron icon...", lang))
                let asar = appResources.appendingPathComponent("app.asar")
                if fileManager.fileExists(atPath: asar.path) {
                    let asarHash = try AsarIconPatcher.patch(asarURL: asar, iconURL: pilotIconPNGForTarget)
                    try updateAsarIntegrity(infoPlistURL: contents.appendingPathComponent("Info.plist"), asarHash: asarHash)
                }
            }

        case .originalWithBadge:
            progress(L10n.t("合成代理副本图标...", "Compositing runtime icon...", lang))
            let tempBadgedPNG = fileManager.temporaryDirectory
                .appendingPathComponent("\(target.rawValue)-pilot-badged-\(UUID().uuidString).png")
            defer { try? fileManager.removeItem(at: tempBadgedPNG) }

            let effectivePNG: URL
            if let composedCG = RuntimeIconComposer.composeOriginalWithBadgeCGImage(
                sourceApp: sourceAppURL,
                pilotIconPNG: resources.iconPNG
            ) {
                try RuntimeIconComposer.writePNG(composedCG, to: tempBadgedPNG)
                effectivePNG = tempBadgedPNG
            } else {
                effectivePNG = pilotIconPNGForTarget
            }

            let iconName = target.runtimeIconFileName
            let iconURL = appResources.appendingPathComponent(iconName)
            try? fileManager.removeItem(at: iconURL)
            try generateICNS(from: effectivePNG, to: iconURL)
            let icon = RuntimeIcon(name: iconName, icns: iconURL)

            progress(L10n.t("修改 bundle 信息...", "Updating bundle info...", lang))
            try configureRuntimeApp(app: stagingApp, icon: icon)

            if target.isElectronApp {
                progress(L10n.t("Patch Electron 图标...", "Patching Electron icon...", lang))
                let asar = appResources.appendingPathComponent("app.asar")
                if fileManager.fileExists(atPath: asar.path) {
                    let asarHash = try AsarIconPatcher.patch(asarURL: asar, iconURL: effectivePNG)
                    try updateAsarIntegrity(infoPlistURL: contents.appendingPathComponent("Info.plist"), asarHash: asarHash)
                }
            }
        }

        if target.isElectronApp {
            // Disable electron-updater / Squirrel inside the runtime copy so it never loops failing updates.
            try? fileManager.removeItem(at: appResources.appendingPathComponent("app-update.yml"))
        }

        let newIconFingerprint = iconFingerprint(for: stagingApp)
        let iconChanged = hadExistingRuntime && (previousIconFingerprint != newIconFingerprint)

        progress(L10n.t("提取原版 Entitlements 并重签名...", "Extracting entitlements & re-signing...", lang))
        let entitlements = try prepareMergedEntitlements()
        try sign(app: stagingApp, entitlements: entitlements, signingIdentity: resolvedSigning)

        progress(L10n.t("原子替换 runtime...", "Swapping runtime bundle...", lang))
        var movedToBackup = false
        if fileManager.fileExists(atPath: app.path) {
            try fileManager.moveItem(at: app, to: backupApp)
            movedToBackup = true
        }
        do {
            try fileManager.moveItem(at: stagingApp, to: app)
        } catch {
            if movedToBackup && !fileManager.fileExists(atPath: app.path) {
                try? fileManager.moveItem(at: backupApp, to: app)
            }
            throw error
        }
        if movedToBackup {
            try? fileManager.removeItem(at: backupApp)
        }
        if target.isElectronApp {
            try? fileManager.removeItem(at: support.runtimeShipItCacheDirectory)
        }

        refreshIconCaches(app: app, restartDock: iconChanged)
    }

    private func launchRuntimeApp() throws {
        progress(L10n.t("启动 \(target.displayName) Pilot...", "Launching \(target.displayName) Pilot...", config.appLanguage))
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        let sem = DispatchSemaphore(value: 0)
        var launchError: Error?
        NSWorkspace.shared.openApplication(at: support.runtimeApp(for: target), configuration: configuration) { _, error in
            launchError = error
            sem.signal()
        }
        _ = sem.wait(timeout: .now() + 10)
        if let launchError {
            throw launchError
        }
    }

    private func builderResources() throws -> BuilderResources {
        guard let resourcePath = Bundle.main.resourcePath else {
            throw BuilderError.missingResource("Resources")
        }
        let base = URL(fileURLWithPath: resourcePath, isDirectory: true)
        let iconICNS = base.appendingPathComponent("antigravity-pilot.icns")
        let geminiIconPNG = base.appendingPathComponent("gemini-pilot-icon.png")
        let geminiIconICNS = base.appendingPathComponent("gemini-pilot.icns")
        let resources = BuilderResources(
            dylib: base.appendingPathComponent("libantigravity_proxy.dylib"),
            launcher: base.appendingPathComponent("AntigravityProxyLauncher"),
            iconPNG: base.appendingPathComponent("icon.png"),
            iconICNS: fileManager.fileExists(atPath: iconICNS.path) ? iconICNS : nil,
            geminiIconPNG: fileManager.fileExists(atPath: geminiIconPNG.path) ? geminiIconPNG : nil,
            geminiIconICNS: fileManager.fileExists(atPath: geminiIconICNS.path) ? geminiIconICNS : nil
        )
        for url in [resources.dylib, resources.launcher, resources.iconPNG] {
            guard fileManager.fileExists(atPath: url.path) else {
                throw BuilderError.missingResource(url.lastPathComponent)
            }
        }
        return resources
    }

    static func readBundleShortVersion(at plistURL: URL) -> String {
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let version = plist["CFBundleShortVersionString"] as? String else {
            return ""
        }
        return version.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func readBundleVersion(at plistURL: URL) -> String {
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let version = plist["CFBundleVersion"] as? String else {
            return ""
        }
        return version.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func readEnvValue(key: String, from envURL: URL) -> String? {
        guard let text = try? String(contentsOf: envURL, encoding: .utf8) else {
            return nil
        }
        let prefix = "\(key)="
        for line in text.split(whereSeparator: \.isNewline) {
            if line.hasPrefix(prefix) {
                let value = line.dropFirst(prefix.count).trimmingCharacters(in: .whitespacesAndNewlines)
                return value.isEmpty ? nil : value
            }
        }
        return nil
    }

    private static func isRuntimeUsingOriginalIcon(app: URL, target: ProxyTargetApp = .antigravity) -> Bool {
        let info = app.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: info),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let iconFile = plist["CFBundleIconFile"] as? String else {
            return true
        }
        return iconFile != target.runtimeIconFileName
            && iconFile != "antigravity-pilot.icns"
            && iconFile != "antigravity-proxy.icns"
            && iconFile != "gemini-pilot.icns"
    }

    private static func sha256File(_ url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func verifySignatureQuick(app: URL) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        process.arguments = ["--verify", "--strict", app.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    static func currentPilotAppPath() -> String? {
        let url = Bundle.main.bundleURL.standardizedFileURL
        guard url.pathExtension == "app" else { return nil }
        return url.path
    }

    static func resolveRuntimeProxyTarget(
        config: ProxyConfig,
        systemSnapshot: SystemProxySnapshot? = nil,
        passwordOverride: String? = nil
    ) -> (
        endpoint: (host: String, hookPort: Int, envScheme: String, envPort: Int, usedSystemProxy: Bool),
        hookProxyURL: String,
        envProxyURL: String,
        username: String?,
        password: String?,
        hasCredentials: Bool
    ) {
        let snapshot: SystemProxySnapshot? = (config.proxyMode == .followSystem)
            ? (systemSnapshot ?? SystemProxyReader.readCurrent())
            : systemSnapshot
        let endpoint = config.effectiveProxyEndpoint(systemSnapshot: snapshot)

        let trimmedUsername = config.socksUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        let activeUsername: String?
        let activePassword: String?
        if config.proxyMode == .manual, !trimmedUsername.isEmpty {
            activeUsername = trimmedUsername
            activePassword = passwordOverride ?? ProxyCredentialStore.loadPassword(forProfileId: config.activeProfileId)
        } else {
            activeUsername = nil
            activePassword = nil
        }

        let hookURL = ProxyConfig.buildHookProxyURL(
            host: endpoint.host,
            hookPort: endpoint.hookPort,
            username: activeUsername,
            password: activePassword
        )
        let envURL = ProxyConfig.buildEnvProxyURL(
            host: endpoint.host,
            envScheme: endpoint.envScheme,
            envPort: endpoint.envPort
        )
        let hasCredentials = activeUsername != nil
        return (endpoint, hookURL, envURL, activeUsername, activePassword, hasCredentials)
    }

    static func writeExternalProxyEnv(
        config: ProxyConfig,
        support: AppSupport,
        systemSnapshot: SystemProxySnapshot? = nil,
        passwordOverride: String? = nil
    ) throws {
        try support.ensureRoot()
        try writeProxyEnv(
            config: config,
            to: support.externalProxyEnvURL,
            sourceVersion: nil,
            sourceBuild: nil,
            systemSnapshot: systemSnapshot,
            passwordOverride: passwordOverride
        )
    }

    static func writeProxyEnv(
        config: ProxyConfig,
        to url: URL,
        sourceVersion: String?,
        sourceBuild: String? = nil,
        iconStyle: RuntimeIconStyle? = nil,
        iconSourceSHA256: String? = nil,
        launcherSourceSHA256: String? = nil,
        dylibSourceSHA256: String? = nil,
        signingIdentitySHA1: String? = nil,
        pilotAppPath: String? = RuntimeBuilder.currentPilotAppPath(),
        systemSnapshot: SystemProxySnapshot? = nil,
        passwordOverride: String? = nil,
        targetApp: ProxyTargetApp? = nil,
        sourceAppPath: String? = nil
    ) throws {
        let resolved = resolveRuntimeProxyTarget(
            config: config,
            systemSnapshot: systemSnapshot,
            passwordOverride: passwordOverride
        )
        let noProxy = config.effectiveNoProxy
        var lines = [
            "AG_PROXY=\(resolved.hookProxyURL)",
            "AG_PROXY_LOG=0",
            "AG_PROXY_TIMEOUT_MS=15000",
            "AG_APP_LANG=\(config.appLanguage.resolved.rawValue)",
            "HTTP_PROXY=\(resolved.envProxyURL)",
            "HTTPS_PROXY=\(resolved.envProxyURL)",
            "ALL_PROXY=\(resolved.envProxyURL)",
            "http_proxy=\(resolved.envProxyURL)",
            "https_proxy=\(resolved.envProxyURL)",
            "all_proxy=\(resolved.envProxyURL)",
            "NO_PROXY=\(noProxy)",
            "no_proxy=\(noProxy)",
            "NODE_USE_ENV_PROXY=1"
        ]
        if let targetApp {
            lines.append("AG_TARGET_APP=\(targetApp.rawValue)")
            lines.append("AG_REAL_EXECUTABLE=\(targetApp.realExecutableName)")
            lines.append("AG_PROXY_DNS_MODE=\(targetApp.defaultDNSModeEnvValue)")
            lines.append("AG_NW_PROXY=\(targetApp == .gemini ? "1" : "0")")
        }
        if let sourceAppPath, !sourceAppPath.isEmpty {
            lines.append("AG_SOURCE_APP_PATH=\(sourceAppPath)")
        }
        if let pilotAppPath, !pilotAppPath.isEmpty {
            lines.append("AG_PILOT_APP_PATH=\(pilotAppPath)")
        }
        if let sourceVersion, !sourceVersion.isEmpty {
            lines.append("AG_SOURCE_VERSION=\(sourceVersion)")
        }
        if let sourceBuild, !sourceBuild.isEmpty {
            lines.append("AG_SOURCE_BUILD=\(sourceBuild)")
        }
        if let iconStyle {
            lines.append("AG_ICON_STYLE=\(iconStyle.rawValue)")
        }
        if let iconSourceSHA256, !iconSourceSHA256.isEmpty {
            lines.append("AG_ICON_SOURCE_SHA256=\(iconSourceSHA256)")
        }
        if let launcherSourceSHA256, !launcherSourceSHA256.isEmpty {
            lines.append("AG_LAUNCHER_SOURCE_SHA256=\(launcherSourceSHA256)")
        }
        if let dylibSourceSHA256, !dylibSourceSHA256.isEmpty {
            lines.append("AG_DYLIB_SOURCE_SHA256=\(dylibSourceSHA256)")
        }
        if let signingIdentitySHA1, !signingIdentitySHA1.isEmpty {
            lines.append("AG_SIGNING_IDENTITY_SHA1=\(signingIdentitySHA1)")
        }
        let contents = lines.joined(separator: "\n") + "\n"
        try writeEnvContents(contents, to: url, restrictPermissions: resolved.hasCredentials)
    }

    private static func writeEnvContents(_ contents: String, to url: URL, restrictPermissions: Bool) throws {
        if !restrictPermissions {
            try contents.write(to: url, atomically: true, encoding: .utf8)
            return
        }

        let fm = FileManager.default
        let parent = url.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let tempURL = parent.appendingPathComponent(".\(url.lastPathComponent).tmp.\(UUID().uuidString)")
        defer { try? fm.removeItem(at: tempURL) }

        guard let data = contents.data(using: .utf8) else {
            throw BuilderError.commandFailed("Failed to UTF-8 encode proxy.env")
        }
        let created = fm.createFile(
            atPath: tempURL.path,
            contents: data,
            attributes: [.posixPermissions: 0o600]
        )
        guard created else {
            throw BuilderError.commandFailed("Failed to create temporary proxy.env at \(tempURL.path)")
        }
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tempURL.path)
        if Darwin.rename(tempURL.path, url.path) != 0 {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
    }

    private func prepareIcon(resources: BuilderResources, appResources: URL) throws -> RuntimeIcon {
        let iconName = target.runtimeIconFileName
        let iconURL = appResources.appendingPathComponent(iconName)
        try? fileManager.removeItem(at: iconURL)
        let preferredICNS = (target == .gemini) ? (resources.geminiIconICNS ?? resources.iconICNS) : resources.iconICNS
        let preferredPNG = (target == .gemini) ? (resources.geminiIconPNG ?? resources.iconPNG) : resources.iconPNG
        if let bundledICNS = preferredICNS, fileManager.fileExists(atPath: bundledICNS.path) {
            try fileManager.copyItem(at: bundledICNS, to: iconURL)
        } else {
            try generateICNS(from: preferredPNG, to: iconURL)
        }
        return RuntimeIcon(name: iconName, icns: iconURL)
    }

    private func generateICNS(from png: URL, to icns: URL) throws {
        let temp = fileManager.temporaryDirectory
            .appendingPathComponent("antigravity-pilot-icon-\(UUID().uuidString)", isDirectory: true)
        let iconset = temp.appendingPathComponent("icon.iconset", isDirectory: true)
        try fileManager.createDirectory(at: iconset, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: temp) }

        let sizes: [(Int, String)] = [
            (16, "icon_16x16.png"),
            (32, "icon_16x16@2x.png"),
            (32, "icon_32x32.png"),
            (64, "icon_32x32@2x.png"),
            (128, "icon_128x128.png"),
            (256, "icon_128x128@2x.png"),
            (256, "icon_256x256.png"),
            (512, "icon_256x256@2x.png"),
            (512, "icon_512x512.png"),
            (1024, "icon_512x512@2x.png")
        ]

        for (size, name) in sizes {
            try run("/usr/bin/sips", [
                "-z", "\(size)", "\(size)",
                png.path,
                "--out",
                iconset.appendingPathComponent(name).path
            ])
        }
        try run("/usr/bin/iconutil", ["-c", "icns", iconset.path, "-o", icns.path])
    }

    private func iconFingerprint(for app: URL) -> String {
        let info = app.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: info),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return ""
        }
        let iconFile = (plist["CFBundleIconFile"] as? String) ?? ""
        let iconName = (plist["CFBundleIconName"] as? String) ?? ""
        var icnsHash = ""
        if !iconFile.isEmpty {
            let resourcesDir = app.appendingPathComponent("Contents/Resources", isDirectory: true)
            let candidate = resourcesDir.appendingPathComponent(iconFile)
            let resolved: URL
            if fileManager.fileExists(atPath: candidate.path) {
                resolved = candidate
            } else if !iconFile.lowercased().hasSuffix(".icns") {
                resolved = resourcesDir.appendingPathComponent("\(iconFile).icns")
            } else {
                resolved = candidate
            }
            if let icnsData = try? Data(contentsOf: resolved) {
                icnsHash = SHA256.hash(data: icnsData).map { String(format: "%02x", $0) }.joined()
            }
        }
        return "\(iconFile)|\(iconName)|\(icnsHash)"
    }

    private func configureRuntimeApp(app: URL, icon: RuntimeIcon?) throws {
        let info = app.appendingPathComponent("Contents/Info.plist")
        try plistSetOrAdd(info, "CFBundleExecutable", "AntigravityProxyLauncher")
        try plistSetOrAdd(info, "CFBundleIdentifier", target.runtimeBundleIdentifier)
        try plistSetOrAdd(info, "CFBundleDisplayName", target.runtimeDisplayName)
        if let icon {
            plistDeleteIfExists(info, "CFBundleIconName")
            try plistSetOrAdd(info, "CFBundleIconFile", icon.name)
        } else if target.isElectronApp {
            plistDeleteIfExists(info, "CFBundleIconName")
        }

        if target.isElectronApp {
            try setHelper(app, "Antigravity Helper.app", "com.google.antigravity.pilot.runtime.helper", icon: icon)
            try setHelper(app, "Antigravity Helper (GPU).app", "com.google.antigravity.pilot.runtime.helper.GPU", icon: icon)
            try setHelper(app, "Antigravity Helper (Plugin).app", "com.google.antigravity.pilot.runtime.helper.Plugin", icon: icon)
            try setHelper(app, "Antigravity Helper (Renderer).app", "com.google.antigravity.pilot.runtime.helper.Renderer", icon: icon)
        } else {
            try rewriteNestedBundleIdentifiers(in: app, oldPrefix: target.sourceBundleIdentifier, newPrefix: target.runtimeBundleIdentifier)
        }
    }

    private func rewriteNestedBundleIdentifiers(in app: URL, oldPrefix: String, newPrefix: String) throws {
        let nestedDirs = [
            app.appendingPathComponent("Contents/PlugIns", isDirectory: true),
            app.appendingPathComponent("Contents/XPCServices", isDirectory: true),
            app.appendingPathComponent("Contents/Helpers", isDirectory: true)
        ]
        for dir in nestedDirs {
            guard let children = try? fileManager.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { continue }
            for child in children where ["appex", "xpc", "app"].contains(child.pathExtension.lowercased()) {
                let plistURL = child.appendingPathComponent("Contents/Info.plist")
                guard fileManager.fileExists(atPath: plistURL.path),
                      let data = try? Data(contentsOf: plistURL),
                      let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
                      let bundleID = plist["CFBundleIdentifier"] as? String else {
                    continue
                }
                if bundleID == oldPrefix {
                    try plistSetOrAdd(plistURL, "CFBundleIdentifier", "\(newPrefix).\(child.deletingPathExtension().lastPathComponent)")
                } else if bundleID.hasPrefix(oldPrefix + ".") {
                    let suffix = String(bundleID.dropFirst(oldPrefix.count))
                    try plistSetOrAdd(plistURL, "CFBundleIdentifier", newPrefix + suffix)
                }
            }
        }
    }

    private func setHelper(_ app: URL, _ helperName: String, _ helperID: String, icon: RuntimeIcon?) throws {
        let helper = app.appendingPathComponent("Contents/Frameworks/\(helperName)", isDirectory: true)
        let plist = helper.appendingPathComponent("Contents/Info.plist")
        guard fileManager.fileExists(atPath: plist.path) else { return }

        try plistSetOrAdd(plist, "CFBundleIdentifier", helperID)
        if let icon {
            let resources = helper.appendingPathComponent("Contents/Resources", isDirectory: true)
            try fileManager.createDirectory(at: resources, withIntermediateDirectories: true)
            try? fileManager.removeItem(at: resources.appendingPathComponent(icon.name))
            try fileManager.copyItem(at: icon.icns, to: resources.appendingPathComponent(icon.name))
            try plistSetOrAdd(plist, "CFBundleIconFile", icon.name)
            plistDeleteIfExists(plist, "CFBundleIconName")
        }
    }

    static func buildMergedEntitlementsData(fromSourceApp sourceApp: URL) -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        process.arguments = ["-d", "--entitlements", "-", "--xml", sourceApp.path]
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        var dict: [String: Any] = [:]
        if (try? process.run()) != nil {
            try? outPipe.fileHandleForWriting.close()
            try? errPipe.fileHandleForWriting.close()
            var outData = Data()
            var errData = Data()
            let group = DispatchGroup()
            group.enter()
            DispatchQueue.global(qos: .utility).async {
                errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                group.leave()
            }
            outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            group.wait()
            process.waitUntilExit()
            let combined = String(data: outData, encoding: .utf8) ?? ""
            let combinedErr = String(data: errData, encoding: .utf8) ?? ""
            let rawText = combined.contains("<plist") ? combined : combinedErr

            if let xmlStart = rawText.range(of: "<?xml") ?? rawText.range(of: "<plist"),
               let xmlEnd = rawText.range(of: "</plist>", options: .backwards) {
                let xmlSlice = String(rawText[xmlStart.lowerBound..<xmlEnd.upperBound])
                if let xmlData = xmlSlice.data(using: .utf8),
                   let parsed = try? PropertyListSerialization.propertyList(from: xmlData, options: [], format: nil) as? [String: Any] {
                    dict = parsed
                }
            }
        }

        // Strip Apple restricted / provisioning-profile-bound entitlements that trigger AMFI SIGKILL on local re-sign.
        let restrictedKeys: Set<String> = [
            "com.apple.application-identifier",
            "com.apple.developer.team-identifier",
            "com.apple.developer.aps-environment",
            "com.apple.developer.associated-domains",
            "keychain-access-groups",
            "com.apple.security.application-groups",
            "com.apple.developer.icloud-container-identifiers",
            "com.apple.developer.icloud-services",
            "com.apple.developer.ubiquity-container-identifiers",
            "com.apple.developer.ubiquity-kvstore-identifier"
        ]
        for key in restrictedKeys {
            dict.removeValue(forKey: key)
        }

        if dict.isEmpty {
            dict = [
                "com.apple.security.automation.apple-events": true,
                "com.apple.security.device.audio-input": true,
                "com.apple.security.device.camera": true
            ]
        }

        dict["com.apple.security.cs.allow-dyld-environment-variables"] = true
        dict["com.apple.security.cs.disable-library-validation"] = true
        dict["com.apple.security.cs.allow-jit"] = true
        dict["com.apple.security.cs.allow-unsigned-executable-memory"] = true

        if let data = try? PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0) {
            return data
        }

        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "https://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
          <key>com.apple.security.automation.apple-events</key>
          <true/>
          <key>com.apple.security.cs.allow-dyld-environment-variables</key>
          <true/>
          <key>com.apple.security.cs.allow-jit</key>
          <true/>
          <key>com.apple.security.cs.disable-library-validation</key>
          <true/>
          <key>com.apple.security.device.audio-input</key>
          <true/>
          <key>com.apple.security.device.camera</key>
          <true/>
        </dict>
        </plist>
        """.data(using: .utf8)!
    }

    private func prepareMergedEntitlements() throws -> URL {
        try support.ensureRoot()
        let url = support.entitlementsURL(for: target)
        let data = Self.buildMergedEntitlementsData(fromSourceApp: support.sourceApp(for: target))
        try data.write(to: url, options: .atomic)
        return url
    }

    private func sign(app: URL, entitlements: URL, signingIdentity: ResolvedSigningIdentity? = nil) throws {
        try run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", app.path], allowFailure: true)

        if let signingIdentity {
            let mgr = SigningIdentityManager(support: support)
            mgr.ensureKeychainInSearchList(keychainPath: signingIdentity.keychainPath)
            _ = mgr.unlockKeychainIfPresent()
        }

        let script = """
        set -euo pipefail
        app="$1"
        entitlements="$2"
        identity="$3"
        keychain="${4:-}"
        real_exec="$5"

        sign_args=(--force --sign "$identity")
        if [[ "$identity" != "-" ]]; then
          sign_args+=(--timestamp=none)
        fi
        if [[ -n "$keychain" ]]; then
          sign_args+=(--keychain "$keychain")
        fi

        real_bin="$app/Contents/MacOS/$real_exec"
        if [[ -f "$real_bin" ]]; then
          tmp_dir="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/ag-sign.XXXXXX")"
          trap 'rm -rf "$tmp_dir"' EXIT
          /bin/mv "$real_bin" "$tmp_dir/$real_exec"
          /usr/bin/codesign "${sign_args[@]}" --options runtime --entitlements "$entitlements" "$tmp_dir/$real_exec"
          /bin/mv "$tmp_dir/$real_exec" "$real_bin"
          /bin/chmod +x "$real_bin"
        fi

        # Remove Apple provisioning profiles inside the isolated local-signed copy so AMFI won't reject ad-hoc/local certs
        /usr/bin/find "$app/Contents" -name 'embedded.provisionprofile' -delete 2>/dev/null || true

        while IFS= read -r -d '' item; do
          if /usr/bin/file "$item" | /usr/bin/grep -q 'Mach-O'; then
            /usr/bin/codesign "${sign_args[@]}" --options runtime --entitlements "$entitlements" "$item" >/dev/null 2>&1 || true
          fi
        done < <(/usr/bin/find "$app/Contents/Frameworks" "$app/Contents/Resources" "$app/Contents/Helpers" -type f \\( -perm -111 -o -name '*.dylib' -o -name '*.so' -o -name '*.node' \\) -print0 2>/dev/null)

        for fw in "$app/Contents/Frameworks"/*.framework; do
          if [[ -e "$fw" ]]; then
            /usr/bin/codesign "${sign_args[@]}" "$fw"
          fi
        done

        for helper in "$app/Contents/Frameworks"/Antigravity\\ Helper*.app "$app/Contents/Helpers"/*.app; do
          if [[ -e "$helper" ]]; then
            /usr/bin/codesign "${sign_args[@]}" --options runtime --entitlements "$entitlements" "$helper"
          fi
        done

        for nested in "$app/Contents/XPCServices"/*.xpc "$app/Contents/PlugIns"/*.appex; do
          if [[ -e "$nested" ]]; then
            /usr/bin/codesign "${sign_args[@]}" --options runtime --entitlements "$entitlements" "$nested"
          fi
        done

        /usr/bin/codesign "${sign_args[@]}" --options runtime --entitlements "$entitlements" "$app"
        /usr/bin/codesign --verify --deep --strict "$app"
        """

        try run(
            "/bin/bash",
            [
                "-c",
                script,
                "sign-runtime",
                app.path,
                entitlements.path,
                signingIdentity?.sha1 ?? "-",
                signingIdentity?.keychainPath ?? "",
                target.realExecutableName
            ]
        )
    }

    private func refreshIconCaches(app: URL, restartDock: Bool) {
        var touchTargets = [
            app.path,
            app.appendingPathComponent("Contents/Info.plist").path
        ]
        let helperNames = [
            "Antigravity Helper.app",
            "Antigravity Helper (GPU).app",
            "Antigravity Helper (Plugin).app",
            "Antigravity Helper (Renderer).app"
        ]
        for helperName in helperNames {
            let helper = app.appendingPathComponent("Contents/Frameworks/\(helperName)", isDirectory: true)
            if fileManager.fileExists(atPath: helper.path) {
                touchTargets.append(helper.path)
                touchTargets.append(helper.appendingPathComponent("Contents/Info.plist").path)
            }
        }
        _ = try? run("/usr/bin/touch", touchTargets, allowFailure: true)

        let lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
        if fileManager.isExecutableFile(atPath: lsregister) {
            _ = try? run(lsregister, ["-f", "-R", app.path], allowFailure: true)
        }

        NSWorkspace.shared.noteFileSystemChanged(app.path)

        if restartDock {
            _ = try? run("/usr/bin/killall", ["Dock"], allowFailure: true)
            Thread.sleep(forTimeInterval: 0.4)
        }
    }

    private func plistSet(_ plist: URL, _ key: String, _ value: String) throws {
        try run("/usr/libexec/PlistBuddy", ["-c", "Set :\(key) \(value)", plist.path])
    }

    private func plistSetOrAdd(_ plist: URL, _ key: String, _ value: String) throws {
        do {
            try plistSet(plist, key, value)
        } catch {
            try run("/usr/libexec/PlistBuddy", ["-c", "Add :\(key) string \(value)", plist.path])
        }
    }

    private func plistDeleteIfExists(_ plist: URL, _ key: String) {
        _ = try? run("/usr/libexec/PlistBuddy", ["-c", "Delete :\(key)", plist.path], allowFailure: true)
    }

    private func updateAsarIntegrity(infoPlistURL: URL, asarHash: String) throws {
        guard fileManager.fileExists(atPath: infoPlistURL.path) else { return }
        let data = try Data(contentsOf: infoPlistURL)
        var format: PropertyListSerialization.PropertyListFormat = .xml
        guard var plist = try PropertyListSerialization.propertyList(
            from: data,
            options: [.mutableContainersAndLeaves],
            format: &format
        ) as? [String: Any],
              var integrity = plist["ElectronAsarIntegrity"] as? [String: Any],
              var appAsar = integrity["Resources/app.asar"] as? [String: Any] else {
            return
        }
        appAsar["algorithm"] = "SHA256"
        appAsar["hash"] = asarHash
        integrity["Resources/app.asar"] = appAsar
        plist["ElectronAsarIntegrity"] = integrity

        let outputFormat: PropertyListSerialization.PropertyListFormat = format == .binary ? .binary : .xml
        let updated = try PropertyListSerialization.data(fromPropertyList: plist, format: outputFormat, options: 0)
        try updated.write(to: infoPlistURL, options: .atomic)
    }

    @discardableResult
    private func run(_ executable: String, _ arguments: [String], allowFailure: Bool = false) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        do {
            try process.run()
        } catch {
            if allowFailure { return error.localizedDescription }
            throw BuilderError.commandFailed("\(executable) \(arguments.joined(separator: " "))\n\(error.localizedDescription)")
        }

        try? pipe.fileHandleForWriting.close()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let output = String(data: data, encoding: .utf8) ?? ""

        if process.terminationStatus != 0 && !allowFailure {
            throw BuilderError.commandFailed("\(executable) \(arguments.joined(separator: " "))\n\(output)")
        }

        return output
    }
}

enum AsarIconPatcher {
    @discardableResult
    static func patch(asarURL: URL, iconURL: URL) throws -> String {
        let original = try Data(contentsOf: asarURL)
        guard original.count >= 16 else {
            throw BuilderError.asarFormat(L10n.t("文件过小", "File too small"))
        }

        let headerPickleSize = Int(readUInt32(original, offset: 4))
        let jsonSize = Int(readUInt32(original, offset: 12))
        let headerStart = 16
        let headerEnd = headerStart + jsonSize
        let dataStart = 8 + headerPickleSize
        guard headerPickleSize >= 8, headerEnd <= dataStart, dataStart <= original.count else {
            throw BuilderError.asarFormat(L10n.t("header size 越界", "Header size out of bounds"))
        }

        let headerData = original.subdata(in: headerStart..<headerEnd)
        guard var header = try JSONSerialization.jsonObject(with: headerData) as? [String: Any],
              var files = header["files"] as? [String: Any] else {
            throw BuilderError.asarFormat(L10n.t("无法解析 header", "Failed to parse ASAR header"))
        }

        let iconData = try Data(contentsOf: iconURL)
        var blobs: [Data] = []
        var offset = 0
        var foundIcon = false

        try processFiles(
            files: &files,
            prefix: "",
            original: original,
            dataStart: dataStart,
            iconData: iconData,
            blobs: &blobs,
            offset: &offset,
            foundIcon: &foundIcon
        )

        guard foundIcon else {
            throw BuilderError.asarFormat("icon.png not found")
        }

        header["files"] = files
        let newHeader = try JSONSerialization.data(withJSONObject: header, options: [.withoutEscapingSlashes])
        let headerHash = sha256Hex(newHeader)
        let padding = (4 - (newHeader.count % 4)) % 4
        let alignedHeaderSize = newHeader.count + padding

        var output = Data()
        output.append(writeUInt32(4))
        output.append(writeUInt32(UInt32(alignedHeaderSize + 8)))
        output.append(writeUInt32(UInt32(alignedHeaderSize + 4)))
        output.append(writeUInt32(UInt32(newHeader.count)))
        output.append(newHeader)
        if padding > 0 {
            output.append(Data(repeating: 0x00, count: padding))
        }
        for blob in blobs {
            output.append(blob)
        }
        try output.write(to: asarURL, options: .atomic)
        return headerHash
    }

    private static func processFiles(
        files: inout [String: Any],
        prefix: String,
        original: Data,
        dataStart: Int,
        iconData: Data,
        blobs: inout [Data],
        offset: inout Int,
        foundIcon: inout Bool
    ) throws {
        for name in Array(files.keys).sorted() {
            guard var entry = files[name] as? [String: Any] else { continue }
            let path = prefix.isEmpty ? name : "\(prefix)/\(name)"

            if var nested = entry["files"] as? [String: Any] {
                try processFiles(
                    files: &nested,
                    prefix: path,
                    original: original,
                    dataStart: dataStart,
                    iconData: iconData,
                    blobs: &blobs,
                    offset: &offset,
                    foundIcon: &foundIcon
                )
                entry["files"] = nested
                files[name] = entry
                continue
            }

            if (entry["unpacked"] as? Bool) == true || entry["link"] != nil {
                files[name] = entry
                continue
            }

            let blob: Data
            if path == "icon.png" {
                blob = iconData
                foundIcon = true
                entry["size"] = blob.count
                let blockSize = ((entry["integrity"] as? [String: Any])?["blockSize"] as? Int) ?? 4 * 1024 * 1024
                entry["integrity"] = integrity(for: blob, blockSize: blockSize)
            } else {
                guard let size = intValue(entry["size"]),
                      let oldOffset = intValue(entry["offset"]) else {
                    throw BuilderError.asarFormat(L10n.t(
                        zhHans: "缺少 size 或 offset：\(path)",
                        zhHant: "缺少 size 或 offset：\(path)",
                        en: "Missing size or offset: \(path)",
                        ru: "Отсутствует size или offset: \(path)"
                    ))
                }
                let start = dataStart + oldOffset
                let end = start + size
                guard start >= 0, end <= original.count else {
                    throw BuilderError.asarFormat(L10n.t(
                        zhHans: "文件数据越界：\(path)",
                        zhHant: "檔案資料越界：\(path)",
                        en: "File data out of bounds: \(path)",
                        ru: "Данные файла вне границ: \(path)"
                    ))
                }
                blob = original.subdata(in: start..<end)
            }

            entry["offset"] = String(offset)
            blobs.append(blob)
            offset += blob.count
            files[name] = entry
        }
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let value = value as? Int { return value }
        if let value = value as? String { return Int(value) }
        if let value = value as? NSNumber { return value.intValue }
        return nil
    }

    private static func integrity(for data: Data, blockSize: Int) -> [String: Any] {
        var blocks: [String] = []
        var index = 0
        while index < data.count {
            let end = min(index + blockSize, data.count)
            blocks.append(sha256Hex(data.subdata(in: index..<end)))
            index = end
        }
        if blocks.isEmpty {
            blocks = [sha256Hex(Data())]
        }
        return [
            "algorithm": "SHA256",
            "hash": sha256Hex(data),
            "blockSize": blockSize,
            "blocks": blocks
        ]
    }

    private static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func readUInt32(_ data: Data, offset: Int) -> UInt32 {
        let bytes = data[offset..<(offset + 4)]
        return bytes.enumerated().reduce(UInt32(0)) { result, item in
            result | (UInt32(item.element) << UInt32(item.offset * 8))
        }
    }

    private static func writeUInt32(_ value: UInt32) -> Data {
        Data([
            UInt8(value & 0xff),
            UInt8((value >> 8) & 0xff),
            UInt8((value >> 16) & 0xff),
            UInt8((value >> 24) & 0xff)
        ])
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var config: ProxyConfig = .defaultConfig
    @Published var selectedTarget: ProxyTargetApp = .antigravity
    @Published var antigravitySourceVersion: String = ""
    @Published var status: String = L10n.t("准备就绪", "Ready")
    @Published var runtimeSummary: String = L10n.t("正在检查本机应用状态...", "Checking app installation...")
    @Published var runtimeStatusKind: RuntimeStatusKind = .notBuilt
    @Published var healthReport: ProxyHealthReport = .checking
    @Published var runningInstances: [RunningInstanceInfo] = []
    @Published var canHotUpdate: Bool = false
    @Published var hotUpdateStatus: HotUpdateCheckResult = .runtimeNotBuilt
    @Published var loginItemEnabled: Bool = LoginItemManager.isEnabled
    @Published var loginItemStatus: String = LoginItemManager.statusDescription
    @Published var mcpPluginStatus: McpPluginStatus = .notInstalled
    @Published var isUpdatingMcpPlugin = false
    @Published var errorMessage: String?
    @Published var bannerSuccessMessage: String?
    @Published var isWorking = false
    @Published var isExternalOperationActive = false
    @Published var requestedTab: MainTab?
    @Published var requestedExpandMaintenanceCard = false
    @Published var localSigningStatus: LocalSigningStatus = .notProvisioned
    @Published var isConfiguringSigning = false
    @Published var runtimeBundleIsAdHoc = true
    @Published var hasInstalledRuntimeCopy = false

    private struct TargetRuntimeSnapshot: Sendable {
        let runtimeSummary: String
        let runtimeStatusKind: RuntimeStatusKind
        let hotUpdateStatus: HotUpdateCheckResult
        let canHotUpdate: Bool
        let runtimeBundleIsAdHoc: Bool
        let hasInstalledCopy: Bool
    }

    private var targetSnapshots: [ProxyTargetApp: TargetRuntimeSnapshot] = [:]

    func requestOpenTab(_ tab: MainTab) {
        requestedTab = tab
    }

    func requestOpenMaintenanceSettings() {
        requestedExpandMaintenanceCard = true
        requestedTab = .settings
    }

    var isAnyOperationBusy: Bool {
        isWorking || isExternalOperationActive
    }

    let support = AppSupport()
    private var probeGeneration = 0
    private var mcpStatusGeneration = 0
    private var runtimeStatusGeneration = 0
    private var debounceHealthTask: Task<Void, Never>?
    private var debounceNoProxyTask: Task<Void, Never>?
    private var dismissSuccessTask: Task<Void, Never>?

    var isAntigravityNativeNoTunSupported: Bool {
        ProxyTargetApp.isAntigravityNativeNoTunSupported(version: antigravitySourceVersion)
    }

    var activeIconStyle: RuntimeIconStyle {
        get { config.iconStyle(for: selectedTarget) }
        set { config.setIconStyle(newValue, for: selectedTarget) }
    }

    private var cachedOriginalIcons: [ProxyTargetApp: NSImage] = [:]
    private var cachedBadgedIcons: [ProxyTargetApp: NSImage] = [:]
    private lazy var cachedGeminiPilotIcon: NSImage = {
        if let iconPNG = Bundle.main.resourceURL?.appendingPathComponent("gemini-pilot-icon.png"),
           let image = NSImage(contentsOf: iconPNG) {
            return image
        }
        return NSApplication.shared.applicationIconImage
    }()

    func originalAppIcon(for target: ProxyTargetApp) -> NSImage {
        if let hit = cachedOriginalIcons[target] {
            return hit
        }
        let sourceURL = support.sourceApp(for: target)
        let image: NSImage
        if let icnsURL = RuntimeIconComposer.resolveSourceIconURL(sourceApp: sourceURL),
           let loaded = NSImage(contentsOf: icnsURL) {
            image = loaded
        } else if FileManager.default.fileExists(atPath: sourceURL.path) {
            image = NSWorkspace.shared.icon(forFile: sourceURL.path)
        } else {
            image = NSApplication.shared.applicationIconImage
        }
        cachedOriginalIcons[target] = image
        return image
    }

    func badgedRuntimeIcon(for target: ProxyTargetApp) -> NSImage {
        if let hit = cachedBadgedIcons[target] {
            return hit
        }
        let sourceURL = support.sourceApp(for: target)
        let image: NSImage
        if let iconPNG = Bundle.main.resourceURL?.appendingPathComponent("icon.png"),
           FileManager.default.fileExists(atPath: iconPNG.path),
           let composed = RuntimeIconComposer.composeOriginalWithBadgeNSImage(
               sourceApp: sourceURL,
               pilotIconPNG: iconPNG
           ) {
            image = composed
        } else {
            image = originalAppIcon(for: target)
        }
        cachedBadgedIcons[target] = image
        return image
    }

    func pilotRuntimeIcon(for target: ProxyTargetApp) -> NSImage {
        switch target {
        case .antigravity:
            return NSApplication.shared.applicationIconImage
        case .gemini:
            return cachedGeminiPilotIcon
        }
    }

    var pilotAppIcon: NSImage {
        NSApplication.shared.applicationIconImage
    }

    var originalAppIcon: NSImage {
        originalAppIcon(for: selectedTarget)
    }

    var badgedRuntimeIcon: NSImage {
        badgedRuntimeIcon(for: selectedTarget)
    }

    var previewIcon: NSImage {
        switch config.iconStyle(for: selectedTarget) {
        case .originalWithBadge:
            return badgedRuntimeIcon(for: selectedTarget)
        case .pilotCat:
            return pilotRuntimeIcon(for: selectedTarget)
        case .original:
            return originalAppIcon(for: selectedTarget)
        }
    }

    var appVersionText: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0.3.0"
    }

    private func applyTargetSnapshot(_ snapshot: TargetRuntimeSnapshot, for target: ProxyTargetApp) {
        guard target == selectedTarget else { return }
        runtimeSummary = snapshot.runtimeSummary
        runtimeStatusKind = snapshot.runtimeStatusKind
        hotUpdateStatus = snapshot.hotUpdateStatus
        canHotUpdate = snapshot.canHotUpdate
        runtimeBundleIsAdHoc = snapshot.runtimeBundleIsAdHoc
        hasInstalledRuntimeCopy = snapshot.hasInstalledCopy
    }

    nonisolated private static func buildTargetSnapshot(
        for target: ProxyTargetApp,
        config: ProxyConfig,
        support: AppSupport,
        resolvedIdentity: ResolvedSigningIdentity?,
        hasPreResolvedIdentity: Bool,
        skipSignatureVerify: Bool,
        previousAdHoc: Bool
    ) -> TargetRuntimeSnapshot {
        let lang = config.appLanguage
        let sourceURL = support.sourceApp(for: target)
        let runtimeURL = support.runtimeApp(for: target)
        let sourcePlist = sourceURL.appendingPathComponent("Contents/Info.plist")
        let sourceVersion = RuntimeBuilder.readBundleShortVersion(at: sourcePlist)
        let sourceBuild = RuntimeBuilder.readBundleVersion(at: sourcePlist)
        let runtimeExists = FileManager.default.fileExists(atPath: runtimeURL.path)
        let runtimeProxyEnv = runtimeURL.appendingPathComponent("Contents/Resources/proxy.env")
        let builtVersion = RuntimeBuilder.readEnvValue(
            key: "AG_SOURCE_VERSION",
            from: runtimeProxyEnv
        )
        let builtBuild = RuntimeBuilder.readEnvValue(
            key: "AG_SOURCE_BUILD",
            from: runtimeProxyEnv
        )
        let buildMismatch = !sourceBuild.isEmpty && !(builtBuild?.isEmpty ?? true) && builtBuild != sourceBuild
        let hasLegacyUpdaterConfig = target.isElectronApp && runtimeExists && FileManager.default.fileExists(
            atPath: runtimeURL.appendingPathComponent("Contents/Resources/app-update.yml").path
        )

        guard !sourceVersion.isEmpty else {
            return TargetRuntimeSnapshot(
                runtimeSummary: L10n.t(
                    "未检测到原版 \(target.sourceAppPath)",
                    "Original \(target.sourceAppPath) not found",
                    lang
                ),
                runtimeStatusKind: .missingSource,
                hotUpdateStatus: .missingSourceApp,
                canHotUpdate: false,
                runtimeBundleIsAdHoc: true,
                hasInstalledCopy: runtimeExists
            )
        }

        if !runtimeExists {
            return TargetRuntimeSnapshot(
                runtimeSummary: L10n.t(
                    zhHans: "原版 \(sourceVersion) · 尚未生成代理副本",
                    zhHant: "原版 \(sourceVersion) · 尚未產生代理副本",
                    en: "Source \(sourceVersion) · Runtime copy not built yet",
                    ru: "Оригинал \(sourceVersion) · Копия ещё не собрана",
                    lang
                ),
                runtimeStatusKind: .notBuilt,
                hotUpdateStatus: .runtimeNotBuilt,
                canHotUpdate: false,
                runtimeBundleIsAdHoc: true,
                hasInstalledCopy: false
            )
        }

        var summary: String
        var statusKind: RuntimeStatusKind
        if let builtVersion, !builtVersion.isEmpty {
            if builtVersion == sourceVersion && !buildMismatch && !hasLegacyUpdaterConfig {
                summary = L10n.t(
                    zhHans: "原版 \(sourceVersion) · 代理副本已就绪 (\(builtVersion))",
                    zhHant: "原版 \(sourceVersion) · 代理副本已就緒 (\(builtVersion))",
                    en: "Source \(sourceVersion) · Runtime ready (\(builtVersion))",
                    ru: "Оригинал \(sourceVersion) · Копия готова (\(builtVersion))",
                    lang
                )
                statusKind = .ready
            } else if builtVersion != sourceVersion || buildMismatch {
                summary = L10n.t(
                    zhHans: "原版 \(sourceVersion) · 副本 \(builtVersion)（需重建）",
                    zhHant: "原版 \(sourceVersion) · 副本 \(builtVersion)（需重建）",
                    en: "Source \(sourceVersion) · Copy \(builtVersion) (rebuild needed)",
                    ru: "Оригинал \(sourceVersion) · Копия \(builtVersion) (пересборка)",
                    lang
                )
                statusKind = .updateNeeded
            } else {
                summary = L10n.t(
                    zhHans: "原版 \(sourceVersion) · 需一次性重建以停用副本内报错循环",
                    zhHant: "原版 \(sourceVersion) · 需一次性重建以停用副本內報錯迴圈",
                    en: "Source \(sourceVersion) · One-time rebuild needed to disable broken copy updater",
                    ru: "Оригинал \(sourceVersion) · Нужна разовая пересборка для отключения цикла ошибок",
                    lang
                )
                statusKind = .updateNeeded
            }
        } else {
            summary = L10n.t(
                zhHans: "原版 \(sourceVersion) · 代理副本已就绪",
                zhHant: "原版 \(sourceVersion) · 代理副本已就緒",
                en: "Source \(sourceVersion) · Runtime ready",
                ru: "Оригинал \(sourceVersion) · Копия готова",
                lang
            )
            statusKind = .ready
        }

        let evaluation = RuntimeBuilder.evaluateHotUpdate(
            config: config,
            target: target,
            support: support,
            resolvedIdentity: resolvedIdentity,
            hasPreResolvedIdentity: hasPreResolvedIdentity,
            skipSignatureVerify: skipSignatureVerify
        )
        let runtimeAdHoc = skipSignatureVerify
            ? previousAdHoc
            : SigningIdentityManager.isBundleAdHoc(runtimeURL)

        if evaluation == .pilotIconUpdated, statusKind == .ready {
            statusKind = .updateNeeded
            summary = L10n.t(
                zhHans: "原版 \(sourceVersion) · 检测到新 Pilot 图标，点击右侧重建以同步 Dock",
                zhHant: "原版 \(sourceVersion) · 偵測到新 Pilot 圖示，點擊右側重建以同步 Dock",
                en: "Source \(sourceVersion) · New Pilot icon ready — click Rebuild to update Dock",
                ru: "Оригинал \(sourceVersion) · Новый значок Pilot — пересоберите для обновления Dock",
                lang
            )
        } else if evaluation == .signingIdentityChanged, statusKind == .ready {
            statusKind = .updateNeeded
            summary = L10n.t(
                zhHans: "原版 \(sourceVersion) · 需重建一次副本以应用固定证书签名",
                zhHant: "原版 \(sourceVersion) · 需重建一次副本以套用固定憑證簽章",
                en: "Source \(sourceVersion) · Rebuild once to apply persistent signing",
                ru: "Оригинал \(sourceVersion) · Пересоберите копию для применения постоянной подписи",
                lang
            )
        } else if !evaluation.canHotUpdate, statusKind == .ready {
            statusKind = .updateNeeded
            if let builtVersion, !builtVersion.isEmpty {
                summary = L10n.t(
                    zhHans: "原版 \(sourceVersion) · 副本 \(builtVersion)",
                    zhHant: "原版 \(sourceVersion) · 副本 \(builtVersion)",
                    en: "Source \(sourceVersion) · Copy \(builtVersion)",
                    ru: "Оригинал \(sourceVersion) · Копия \(builtVersion)",
                    lang
                )
            } else {
                summary = L10n.t(
                    zhHans: "原版 \(sourceVersion) · 代理副本待同步",
                    zhHant: "原版 \(sourceVersion) · 代理副本待同步",
                    en: "Source \(sourceVersion) · Runtime copy needs sync",
                    ru: "Оригинал \(sourceVersion) · Требуется синхронизация копии",
                    lang
                )
            }
        }

        return TargetRuntimeSnapshot(
            runtimeSummary: summary,
            runtimeStatusKind: statusKind,
            hotUpdateStatus: evaluation,
            canHotUpdate: evaluation.canHotUpdate,
            runtimeBundleIsAdHoc: runtimeAdHoc,
            hasInstalledCopy: true
        )
    }

    func selectTarget(_ target: ProxyTargetApp) {
        guard selectedTarget != target else { return }
        selectedTarget = target
        if let cached = targetSnapshots[target] {
            applyTargetSnapshot(cached, for: target)
        } else {
            let fast = Self.buildTargetSnapshot(
                for: target,
                config: config,
                support: support,
                resolvedIdentity: nil,
                hasPreResolvedIdentity: true,
                skipSignatureVerify: true,
                previousAdHoc: runtimeBundleIsAdHoc
            )
            targetSnapshots[target] = fast
            applyTargetSnapshot(fast, for: target)
        }
        refreshRunningInstances()
        refreshRuntimeStatus(silentIfCached: true)
    }

    func load() {
        if let loaded = try? support.loadConfig() {
            config = loaded
        } else {
            config = .defaultConfig
        }
        // Always default to Antigravity on app launch regardless of last-viewed target
        selectedTarget = .antigravity
        L10n.current = config.appLanguage
        status = L10n.t("准备就绪", "Ready", config.appLanguage)
        refreshRuntimeStatus()
        refreshRunningInstances()
        refreshLoginItemState()
        refreshMcpPluginStatus(autoSyncIfOutdated: true)
        checkProxyHealth()
    }

    func applyLanguageChange() {
        L10n.current = config.appLanguage
        targetSnapshots.removeAll()
        savePreferencesOnly()
        refreshLoginItemState()
        refreshMcpPluginStatus()
        if mcpPluginStatus.isInstalled {
            let version = appVersionText
            let currentSupport = support
            let lang = config.appLanguage
            Task.detached(priority: .utility) {
                McpPluginInstaller(support: currentSupport).syncLanguageIfInstalled(
                    appVersion: version,
                    language: lang
                )
            }
        }
        if !isWorking {
            status = L10n.t("准备就绪", "Ready", config.appLanguage)
        }
        dismissFeedback()
        checkProxyHealth()
    }

    func refreshRuntimeStatus(silentIfCached: Bool = false) {
        runtimeStatusGeneration += 1
        let gen = runtimeStatusGeneration
        let target = selectedTarget

        let agPlist = support.sourceApp(for: .antigravity).appendingPathComponent("Contents/Info.plist")
        antigravitySourceVersion = RuntimeBuilder.readBundleShortVersion(at: agPlist)

        if !silentIfCached || targetSnapshots[target] == nil {
            let previousAdHoc = targetSnapshots[target]?.runtimeBundleIsAdHoc ?? runtimeBundleIsAdHoc
            let fastSnapshot = Self.buildTargetSnapshot(
                for: target,
                config: config,
                support: support,
                resolvedIdentity: nil,
                hasPreResolvedIdentity: true,
                skipSignatureVerify: true,
                previousAdHoc: previousAdHoc
            )
            targetSnapshots[target] = fastSnapshot
            applyTargetSnapshot(fastSnapshot, for: target)
        }

        let currentCfg = config
        let currentSupport = support
        let previousAdHocByTarget: [ProxyTargetApp: Bool] = [
            .antigravity: targetSnapshots[.antigravity]?.runtimeBundleIsAdHoc ?? true,
            .gemini: targetSnapshots[.gemini]?.runtimeBundleIsAdHoc ?? true
        ]
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let signingManager = SigningIdentityManager(support: currentSupport)
            let signingStatus = signingManager.inspectStatus()
            let resolvedIdentity: ResolvedSigningIdentity? = (currentCfg.signingMode == .localSelfSigned)
                ? signingManager.resolveReadyIdentity()
                : nil

            var evaluated: [ProxyTargetApp: TargetRuntimeSnapshot] = [:]
            for item in ProxyTargetApp.allCases {
                evaluated[item] = Self.buildTargetSnapshot(
                    for: item,
                    config: currentCfg,
                    support: currentSupport,
                    resolvedIdentity: resolvedIdentity,
                    hasPreResolvedIdentity: true,
                    skipSignatureVerify: false,
                    previousAdHoc: previousAdHocByTarget[item] ?? true
                )
            }

            DispatchQueue.main.async {
                guard let self, self.runtimeStatusGeneration == gen else { return }
                self.localSigningStatus = signingStatus
                for (item, snap) in evaluated {
                    self.targetSnapshots[item] = snap
                }
                if let activeSnap = evaluated[self.selectedTarget] {
                    self.applyTargetSnapshot(activeSnap, for: self.selectedTarget)
                }
            }
        }
    }

    func revealRuntimeCopyInFinder(for target: ProxyTargetApp? = nil) {
        let resolvedTarget = target ?? selectedTarget
        let runtimeURL = support.runtimeApp(for: resolvedTarget)
        guard FileManager.default.fileExists(atPath: runtimeURL.path) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([runtimeURL])
    }

    func uninstallRuntimeCopy(for target: ProxyTargetApp? = nil) {
        guard !isAnyOperationBusy else { return }
        let resolvedTarget = target ?? selectedTarget
        let lang = config.appLanguage
        let currentSupport = support

        Task {
            isWorking = true
            dismissFeedback()
            status = L10n.t(
                zhHans: "正在卸载 \(resolvedTarget.displayName) 代理副本...",
                zhHant: "正在解除安裝 \(resolvedTarget.displayName) 代理副本...",
                en: "Uninstalling \(resolvedTarget.displayName) runtime copy...",
                ru: "Удаление копии \(resolvedTarget.displayName)...",
                lang
            )

            do {
                let instances = RunningInstanceManager.detectRunningInstances(for: resolvedTarget, support: currentSupport)
                let pilotInstances = instances.filter { $0.kind == .runtime }
                if !pilotInstances.isEmpty {
                    status = L10n.t(
                        zhHans: "正在退出运行中的 \(resolvedTarget.displayName) Pilot 副本...",
                        zhHant: "正在結束執行中的 \(resolvedTarget.displayName) Pilot 副本...",
                        en: "Quitting running \(resolvedTarget.displayName) Pilot copy...",
                        ru: "Закрытие запущенной копии \(resolvedTarget.displayName) Pilot...",
                        lang
                    )
                    let exited = await RunningInstanceManager.terminateGracefully(pilotInstances, timeoutSeconds: 5.0)
                    refreshRunningInstances()
                    if !exited {
                        throw BuilderError.commandFailed(L10n.t(
                            zhHans: "\(resolvedTarget.displayName) Pilot 副本未能在 5 秒内退出，请手动 Cmd + Q 退出后重试。",
                            zhHant: "\(resolvedTarget.displayName) Pilot 副本未能在 5 秒內結束，請手動 Cmd + Q 結束後重試。",
                            en: "\(resolvedTarget.displayName) Pilot copy did not exit within 5s. Quit with Cmd + Q and try again.",
                            ru: "Копия \(resolvedTarget.displayName) Pilot не закрылась за 5 с. Закройте её через Cmd + Q и повторите.",
                            lang
                        ))
                    }
                }

                let removed = try await Task.detached(priority: .userInitiated) {
                    try RuntimeBuilder.removeRuntimeCopy(for: resolvedTarget, support: currentSupport, moveToTrash: true)
                }.value

                targetSnapshots.removeValue(forKey: resolvedTarget)
                isWorking = false
                refreshRuntimeStatus()
                refreshRunningInstances()

                let doneText: String
                if removed {
                    doneText = L10n.t(
                        zhHans: "已将 \(resolvedTarget.displayName) 代理副本移入废纸篓（原版应用与数据不受影响）",
                        zhHant: "已將 \(resolvedTarget.displayName) 代理副本移入垃圾桶（原版應用與資料不受影響）",
                        en: "Moved \(resolvedTarget.displayName) runtime copy to Trash (original app & data untouched)",
                        ru: "Копия \(resolvedTarget.displayName) перемещена в Корзину (оригинал и данные не затронуты)",
                        lang
                    )
                } else {
                    doneText = L10n.t(
                        zhHans: "未找到已安装的 \(resolvedTarget.displayName) 代理副本",
                        zhHant: "找不到已安裝的 \(resolvedTarget.displayName) 代理副本",
                        en: "No installed \(resolvedTarget.displayName) runtime copy found",
                        ru: "Установленная копия \(resolvedTarget.displayName) не найдена",
                        lang
                    )
                }
                status = doneText
                showSuccessFeedback(doneText)
            } catch {
                isWorking = false
                let message = error.localizedDescription
                status = L10n.t("卸载副本失败", "Uninstall copy failed", lang)
                showErrorFeedback(message)
                refreshRuntimeStatus()
                refreshRunningInstances()
            }
        }
    }

    func refreshRunningInstances() {
        runningInstances = RunningInstanceManager.detectRunningInstances(for: selectedTarget, support: support)
    }

    func refreshLoginItemState() {
        loginItemEnabled = LoginItemManager.isEnabled
        loginItemStatus = LoginItemManager.statusDescription(for: config.appLanguage)
    }

    func refreshSigningStatus() {
        let currentSupport = support
        let target = selectedTarget
        Task { [weak self] in
            let result = await Task.detached(priority: .utility) {
                let status = SigningIdentityManager(support: currentSupport).inspectStatus()
                let adHoc = SigningIdentityManager.isBundleAdHoc(currentSupport.runtimeApp(for: target))
                return (status, adHoc)
            }.value
            guard let self else { return }
            self.localSigningStatus = result.0
            self.runtimeBundleIsAdHoc = result.1
        }
    }

    func setPersistentSigningEnabled(_ enabled: Bool) {
        guard !isConfiguringSigning, !isAnyOperationBusy else { return }
        let lang = config.appLanguage
        dismissFeedback()

        if !enabled {
            config.signingMode = .adHoc
            savePreferencesOnly()
            refreshSigningStatus()
            showSuccessFeedback(L10n.t(
                zhHans: "已切回默认临时签名（下次重建副本时生效）。",
                zhHant: "已切回預設臨時簽章（下次重建副本時生效）。",
                en: "Switched back to default ad-hoc signing (takes effect on next rebuild).",
                ru: "Возвращена временная ad-hoc подпись (применится при следующей пересборке).",
                lang
            ))
            return
        }

        isConfiguringSigning = true
        let currentSupport = support
        Task { [weak self] in
            do {
                _ = try await Task.detached(priority: .userInitiated) {
                    try SigningIdentityManager(support: currentSupport).provisionAndTrustLocalSigner()
                }.value
                guard let self else { return }
                self.config.signingMode = .localSelfSigned
                self.savePreferencesOnly()
                self.refreshSigningStatus()
                self.isConfiguringSigning = false
                if FileManager.default.fileExists(atPath: currentSupport.runtimeApp(for: self.selectedTarget).path),
                   self.runtimeBundleIsAdHoc {
                    self.showSuccessFeedback(L10n.t(
                        zhHans: "已信任本地持久化签名证书。请点击一次「重建副本」使其生效，之后重建将不再弹窗。",
                        zhHant: "已信任本機持久化簽章憑證。請點擊一次「重建副本」使其生效，之後重建將不再彈窗。",
                        en: "Local signing certificate trusted. Rebuild the runtime once to apply; future rebuilds will keep folder permissions.",
                        ru: "Локальный сертификат подтверждён. Пересоберите копию один раз для применения.",
                        lang
                    ), autoDismissAfter: 5.0)
                } else {
                    self.showSuccessFeedback(L10n.t(
                        zhHans: "已开启本地持久化签名，后续重建副本将保留文件访问权限。",
                        zhHant: "已開啟本機持久化簽章，後續重建副本將保留檔案存取權限。",
                        en: "Persistent local signing enabled. Future rebuilds will preserve file access permissions.",
                        ru: "Постоянная локальная подпись включена; доступ к файлам сохранится при пересборках.",
                        lang
                    ))
                }
            } catch SigningIdentityError.userCancelled {
                guard let self else { return }
                self.config.signingMode = .adHoc
                self.savePreferencesOnly()
                self.refreshSigningStatus()
                self.isConfiguringSigning = false
                self.showSuccessFeedback(L10n.t(
                    zhHans: "已取消本地签名证书信任，将继续使用默认临时签名。",
                    zhHant: "已取消本機簽章憑證信任，將繼續使用預設臨時簽章。",
                    en: "Cancelled trusting the local signing certificate. Keeping default ad-hoc signing.",
                    ru: "Доверие сертификату отменено. Продолжаем использовать временную подпись.",
                    lang
                ))
            } catch {
                guard let self else { return }
                self.config.signingMode = .adHoc
                self.savePreferencesOnly()
                self.refreshSigningStatus()
                self.isConfiguringSigning = false
                self.showErrorFeedback(error.localizedDescription)
            }
        }
    }

    func removeLocalSigningIdentity() {
        guard !isConfiguringSigning, !isAnyOperationBusy else { return }
        let lang = config.appLanguage
        dismissFeedback()
        let currentSupport = support
        Task { [weak self] in
            do {
                try await Task.detached(priority: .userInitiated) {
                    try SigningIdentityManager(support: currentSupport).removeLocalSigner()
                }.value
                guard let self else { return }
                self.config.signingMode = .adHoc
                self.savePreferencesOnly()
                self.refreshSigningStatus()
                self.showSuccessFeedback(L10n.t(
                    zhHans: "已移除本地持久化签名证书与专用钥匙串。",
                    zhHant: "已移除本機持久化簽章憑證與專用鑰匙圈。",
                    en: "Removed local signing certificate and dedicated keychain.",
                    ru: "Локальный сертификат и отдельная связка ключей удалены.",
                    lang
                ))
            } catch {
                guard let self else { return }
                self.showErrorFeedback(error.localizedDescription)
            }
        }
    }

    func refreshMcpPluginStatus(autoSyncIfOutdated: Bool = false) {
        mcpStatusGeneration += 1
        let gen = mcpStatusGeneration
        let currentSupport = support
        let bundledVersion = appVersionText
        let lang = config.appLanguage
        let shouldAutoSync = autoSyncIfOutdated && !isUpdatingMcpPlugin
        Task { [weak self] in
            let nextStatus = await Task.detached(priority: .utility) {
                let installer = McpPluginInstaller(support: currentSupport)
                var status = installer.status(bundledVersion: bundledVersion)
                if shouldAutoSync, case .updateAvailable = status {
                    if (try? installer.installOrUpdate(appVersion: bundledVersion, language: lang)) != nil {
                        status = installer.status(bundledVersion: bundledVersion)
                    }
                }
                return status
            }.value
            guard let self, self.mcpStatusGeneration == gen else { return }
            self.mcpPluginStatus = nextStatus
        }
    }

    func showSuccessFeedback(_ message: String, autoDismissAfter seconds: Double = 3.5) {
        dismissSuccessTask?.cancel()
        errorMessage = nil
        bannerSuccessMessage = message
        let delayNs = UInt64(max(0.5, seconds) * 1_000_000_000)
        dismissSuccessTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delayNs)
            guard !Task.isCancelled else { return }
            self?.bannerSuccessMessage = nil
        }
    }

    func showErrorFeedback(_ message: String) {
        dismissSuccessTask?.cancel()
        bannerSuccessMessage = nil
        errorMessage = message
    }

    func dismissFeedback() {
        dismissSuccessTask?.cancel()
        errorMessage = nil
        bannerSuccessMessage = nil
    }

    func clearSuccessFeedbackIfNeeded() {
        dismissSuccessTask?.cancel()
        bannerSuccessMessage = nil
    }

    func installOrUpdateMcpPlugin() {
        guard !isUpdatingMcpPlugin else { return }
        isUpdatingMcpPlugin = true
        dismissFeedback()

        let version = appVersionText
        let currentSupport = support
        let lang = config.appLanguage
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try McpPluginInstaller(support: currentSupport).installOrUpdate(appVersion: version, language: lang)
                }.value
                refreshMcpPluginStatus()
                showSuccessFeedback(L10n.t(
                    zhHans: "已安装 Antigravity 应用内看板插件（v\(version)），可在左侧边栏或对话右上角 + 菜单打开。",
                    zhHant: "已安裝 Antigravity 應用內看板外掛（v\(version)），可在左側邊欄或對話右上角 + 選單開啟。",
                    en: "Installed Antigravity in-app dashboard plugin (v\(version)). Open from the left sidebar or chat + menu.",
                    ru: "Плагин панели установлен (v\(version)). Откройте из боковой панели или меню + в чате.",
                    lang
                ))
            } catch {
                showErrorFeedback(L10n.t(
                    zhHans: "安装应用内插件失败：\(error.localizedDescription)",
                    zhHant: "安裝應用內外掛失敗：\(error.localizedDescription)",
                    en: "Failed to install in-app plugin: \(error.localizedDescription)",
                    ru: "Ошибка установки плагина: \(error.localizedDescription)",
                    lang
                ))
            }
            isUpdatingMcpPlugin = false
        }
    }

    func uninstallMcpPlugin() {
        guard !isUpdatingMcpPlugin else { return }
        isUpdatingMcpPlugin = true
        dismissFeedback()

        let currentSupport = support
        let lang = config.appLanguage
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try McpPluginInstaller(support: currentSupport).uninstall()
                }.value
                refreshMcpPluginStatus()
                showSuccessFeedback(L10n.t(
                    "已卸载 Antigravity 应用内看板插件。",
                    "Uninstalled Antigravity in-app dashboard plugin.",
                    lang
                ))
            } catch {
                showErrorFeedback(L10n.t(
                    zhHans: "卸载应用内插件失败：\(error.localizedDescription)",
                    zhHant: "解除安裝應用內外掛失敗：\(error.localizedDescription)",
                    en: "Failed to uninstall in-app plugin: \(error.localizedDescription)",
                    ru: "Ошибка удаления плагина: \(error.localizedDescription)",
                    lang
                ))
            }
            isUpdatingMcpPlugin = false
        }
    }

    func setLoginItem(_ enabled: Bool) {
        let lang = config.appLanguage
        do {
            try LoginItemManager.setEnabled(enabled)
            errorMessage = nil
        } catch {
            showErrorFeedback(L10n.t(
                zhHans: "设置登录时启动失败：\(error.localizedDescription)",
                zhHant: "設定登入時啟動失敗：\(error.localizedDescription)",
                en: "Failed to update login item: \(error.localizedDescription)",
                ru: "Ошибка настройки автозапуска: \(error.localizedDescription)",
                lang
            ))
        }
        refreshLoginItemState()
    }

    func savePreferencesOnly() {
        do {
            var syncedConfig = config
            syncedConfig.syncActiveProfileFromTopLevelFields()
            if syncedConfig != config {
                config = syncedConfig
            }
            try support.saveConfig(syncedConfig)
            if (try? validate(syncedConfig)) != nil,
               FileManager.default.fileExists(atPath: support.externalProxyEnvURL.path) {
                try? RuntimeBuilder.writeExternalProxyEnv(config: syncedConfig, support: support)
            }
            refreshRuntimeStatus()
        } catch {
            showErrorFeedback(error.localizedDescription)
        }
    }

    func scheduleSaveNoProxy() {
        debounceNoProxyTask?.cancel()
        debounceNoProxyTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            self?.savePreferencesOnly()
        }
    }

    func saveNoProxyNow() {
        debounceNoProxyTask?.cancel()
        savePreferencesOnly()
    }

    func scheduleProxyHealthCheck() {
        debounceHealthTask?.cancel()
        debounceHealthTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            self?.checkProxyHealth()
        }
    }

    func checkProxyHealth() {
        debounceHealthTask?.cancel()
        probeGeneration += 1
        let generation = probeGeneration
        let cfg = config
        healthReport = .checking(lang: cfg.appLanguage)

        Task { [weak self] in
            let resolved = await Task.detached(priority: .utility) {
                RuntimeBuilder.resolveRuntimeProxyTarget(config: cfg)
            }.value
            let report = await ProxyHealthService.probe(
                config: cfg,
                username: resolved.username,
                password: resolved.password,
                hostOverride: resolved.endpoint.host,
                hookPortOverride: resolved.endpoint.hookPort,
                envPortOverride: resolved.endpoint.envPort,
                includeInternetCheck: true
            )
            await MainActor.run {
                guard let self, self.probeGeneration == generation else { return }
                self.healthReport = report
            }
        }
    }

    func saveAndStart(forceRebuild: Bool = false, terminateRunningFirst: Bool = false, onLaunchComplete: (() -> Void)? = nil) {
        guard !isAnyOperationBusy else { return }
        Task {
            await start(forceRebuild: forceRebuild, terminateRunningFirst: terminateRunningFirst, onLaunchComplete: onLaunchComplete)
        }
    }

    func start(forceRebuild: Bool, terminateRunningFirst: Bool, onLaunchComplete: (() -> Void)?) async {
        let lang = config.appLanguage
        isWorking = true
        dismissFeedback()
        status = L10n.t("检查代理端口...", "Checking proxy ports...", lang)

        do {
            var mutableConfig = config
            mutableConfig.syncActiveProfileFromTopLevelFields()
            if mutableConfig != config {
                config = mutableConfig
            }
            let currentConfig = mutableConfig
            try validate(currentConfig)
            let currentSupport = support
            let resolved = await Task.detached(priority: .utility) {
                RuntimeBuilder.resolveRuntimeProxyTarget(config: currentConfig)
            }.value

            let report = await ProxyHealthService.probe(
                config: currentConfig,
                username: resolved.username,
                password: resolved.password,
                hostOverride: resolved.endpoint.host,
                hookPortOverride: resolved.endpoint.hookPort,
                envPortOverride: resolved.endpoint.envPort,
                includeInternetCheck: true
            )
            healthReport = report
            guard report.tcpReachable && report.socks5HandshakeOK else {
                throw BuilderError.invalidPort(report.detailMessage)
            }

            let target = selectedTarget
            let instances = RunningInstanceManager.detectRunningInstances(for: target, support: currentSupport)
            runningInstances = instances
            if !instances.isEmpty {
                if terminateRunningFirst {
                    status = L10n.t(
                        "正在优雅退出运行中的 \(target.displayName)...",
                        "Gracefully quitting running \(target.displayName)...",
                        lang
                    )
                    let exited = await RunningInstanceManager.terminateGracefully(instances, timeoutSeconds: 5.0)
                    refreshRunningInstances()
                    if !exited {
                        throw BuilderError.commandFailed(L10n.t(
                            "旧版 \(target.displayName) 未能在 5 秒内退出，请手动 Cmd + Q 退出后重试。",
                            "\(target.displayName) did not exit within 5s. Quit with Cmd + Q and try again.",
                            lang
                        ))
                    }
                } else {
                    let sep = (lang.resolved == .zhHans || lang.resolved == .zhHant) ? "、" : ", "
                    let names = instances.map { "\($0.kind.localizedName(lang, target: target)) (PID \($0.id))" }.joined(separator: sep)
                    throw BuilderError.commandFailed(L10n.t(
                        zhHans: "检测到正在运行的实例：\(names)。请先手动退出，或点击主按钮重启。",
                        zhHant: "偵測到正在執行的執行個體：\(names)。請先手動結束，或點擊主按鈕重新啟動。",
                        en: "Running instances detected: \(names). Quit them first or use the primary button to restart.",
                        ru: "Обнаружены запущенные процессы: \(names). Закройте их или используйте главную кнопку для перезапуска.",
                        lang
                    ))
                }
            }

            try currentSupport.saveConfig(currentConfig)

            let outcome: BuildApplyOutcome = try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        let builder = RuntimeBuilder(config: currentConfig, target: target, support: currentSupport) { [weak self] message in
                            DispatchQueue.main.async {
                                self?.status = message
                            }
                        }
                        let result = try builder.applyAndLaunch(forceRebuild: forceRebuild)
                        continuation.resume(returning: result)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }

            let doneMessage = outcome == .fastHotUpdated
                ? L10n.t("已热更新配置并启动", "Hot-updated config & launched", lang)
                : L10n.t("已重建副本并启动", "Rebuilt runtime & launched", lang)
            status = doneMessage
            showSuccessFeedback(doneMessage)
            SystemNotificationService.shared.requestAuthorizationIfNeeded()
            if case .updateAvailable = mcpPluginStatus {
                let ver = appVersionText
                try? await Task.detached(priority: .utility) {
                    try McpPluginInstaller(support: currentSupport).installOrUpdate(appVersion: ver, language: lang)
                }.value
                refreshMcpPluginStatus()
            }
            isWorking = false
            refreshRuntimeStatus()
            refreshRunningInstances()

            if currentConfig.enableMenuBarMonitor {
                onLaunchComplete?()
            }
        } catch {
            showErrorFeedback(error.localizedDescription)
            status = L10n.t("准备就绪", "Ready", lang)
            isWorking = false
            refreshRunningInstances()
        }
    }

    func launchExistingRuntimeOnly(for target: ProxyTargetApp? = nil) {
        guard !isAnyOperationBusy else { return }
        let resolvedTarget = target ?? selectedTarget
        let lang = config.appLanguage
        let runtime = support.runtimeApp(for: resolvedTarget)
        guard FileManager.default.fileExists(atPath: runtime.path) else {
            showErrorFeedback(L10n.t(
                "尚未生成 \(resolvedTarget.displayName) 代理副本，请先在「代理概览」中保存并启动。",
                "\(resolvedTarget.displayName) runtime copy not built yet. Save & launch from Proxy Overview first.",
                lang
            ))
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: runtime, configuration: configuration) { [weak self] _, error in
            if let error {
                DispatchQueue.main.async {
                    self?.showErrorFeedback(L10n.t(
                        zhHans: "启动失败：\(error.localizedDescription)",
                        zhHant: "啟動失敗：\(error.localizedDescription)",
                        en: "Launch failed: \(error.localizedDescription)",
                        ru: "Ошибка запуска: \(error.localizedDescription)",
                        lang
                    ))
                }
            }
        }
    }

    private func validate(_ config: ProxyConfig) throws {
        let lang = config.appLanguage
        let endpoint = RuntimeBuilder.resolveRuntimeProxyTarget(config: config).endpoint
        let normalizedHost = ProxyConfig.normalizeHost(endpoint.host)
        guard !normalizedHost.isEmpty else {
            throw BuilderError.invalidPort(L10n.t("代理 host 不能为空。", "Proxy host cannot be empty.", lang))
        }
        guard ProxyConfig.isValidNumericIP(normalizedHost) else {
            throw BuilderError.invalidPort(L10n.t(
                "代理 Host 需为数字 IP（如 127.0.0.1 或 ::1）或 localhost。",
                "Proxy host must be a numeric IP (e.g. 127.0.0.1 or ::1) or localhost.",
                lang
            ))
        }
        guard (1...65535).contains(endpoint.hookPort) else {
            throw BuilderError.invalidPort(L10n.t("SOCKS5 端口必须在 1 到 65535 之间。", "SOCKS5 port must be between 1 and 65535.", lang))
        }
        guard (1...65535).contains(endpoint.envPort) else {
            throw BuilderError.invalidPort(L10n.t("环境变量代理端口必须在 1 到 65535 之间。", "ENV proxy port must be between 1 and 65535.", lang))
        }
        guard ["http", "socks5"].contains(endpoint.envScheme) else {
            throw BuilderError.invalidPort(L10n.t("环境变量代理协议只能是 http 或 socks5。", "ENV proxy scheme must be http or socks5.", lang))
        }
    }
}
