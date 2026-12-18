import AppKit
import Darwin
import Foundation

enum AccountSwitchMethod: String, Equatable, Sendable {
    case hotSwitched
    case restartedRuntime
    case restartedOriginal
    case restartedIDE
    case coldLaunchedRuntime
    case coldLaunchedOriginal
    case coldLaunchedIDE
    case cliUpdated
    case acpReloaded
    case allHostsSynced
    case credentialsAppliedOnly
}

struct AccountSwitchResult: Equatable, Sendable {
    let target: AccountTargetHost
    let method: AccountSwitchMethod
    let targetEmail: String
    let appVersion: String
}

struct RunningHostsProbe: Equatable, Sendable {
    var appRunning: Bool = false
    var appKind: RunningInstanceInfo.Kind? = nil
    var appVersion: String = ""
    var ideRunning: Bool = false
    var ideVersion: String = ""
    var agyRunning: Bool = false
    var pluginRunning: Bool = false
}

/// Orchestrates isolated account switching across Antigravity Desktop, Antigravity IDE,
/// agy CLI, and ACP Plugin. All blocking filesystem/Keychain/process work runs off MainActor.
enum AccountSwitchEngine {
    struct ProcessRow: Sendable {
        let pid: Int32
        let ppid: Int32
        let command: String
    }

    static let defaultIDEAppURL = URL(fileURLWithPath: "/Applications/Antigravity IDE.app")

    static func installedAntigravityVersion(support: AppSupport) -> String {
        let sourcePlist = support.sourceApp.appendingPathComponent("Contents/Info.plist")
        let v = RuntimeBuilder.readBundleShortVersion(at: sourcePlist)
        if !v.isEmpty { return v }
        let runtimePlist = support.runtimeApp.appendingPathComponent("Contents/Info.plist")
        return RuntimeBuilder.readBundleShortVersion(at: runtimePlist)
    }

    static func installedIDEVersion(ideAppURL: URL = defaultIDEAppURL) -> String {
        let plist = ideAppURL.appendingPathComponent("Contents/Info.plist")
        return RuntimeBuilder.readBundleShortVersion(at: plist)
    }

    /// Matches actual Antigravity IDE app bundle executables/helpers (never arbitrary shells/editors whose cwd contains "antigravity-ide").
    static func isAntigravityIDEProcessCommand(_ command: String) -> Bool {
        let lower = command.lowercased()
        if lower.contains("antigravity pilot") || lower.contains("antigravityproxybuilder") {
            return false
        }
        let bundleMarkers = [
            "antigravity ide.app/contents/",
            "antigravity-ide.app/contents/",
            "antigravity_ide.app/contents/",
            "antigravityide.app/contents/",
            "antigravity.ide.app/contents/"
        ]
        if bundleMarkers.contains(where: { lower.contains($0) }) {
            return true
        }
        let firstToken = lower.split(separator: " ", maxSplits: 1).first.map(String.init) ?? ""
        return firstToken.hasSuffix("/antigravity ide")
            || firstToken.hasSuffix("/antigravity-ide")
            || firstToken.hasSuffix("/antigravityide")
    }

    static func isAntigravityIDEString(_ text: String) -> Bool {
        isAntigravityIDEProcessCommand(text)
    }

    static func isStandaloneAgyCLIProcess(_ command: String) -> Bool {
        let lower = command.lowercased()
        let firstToken = lower.split(separator: " ", maxSplits: 1).first.map(String.init) ?? ""
        let isAgyBin = firstToken == "agy" || firstToken.hasSuffix("/agy")
        guard isAgyBin else { return false }
        if lower.contains(".app/contents/")
            || lower.contains("/helpers/")
            || lower.contains("/resources/")
            || isAntigravityIDEString(lower)
            || lower.contains("--hub")
            || lower.contains("--use_host_auth")
            || lower.contains("--host_bridge_url")
            || lower.contains("--lsp")
            || lower.contains("--language-server") {
            return false
        }
        return true
    }

    /// Single-pass non-blocking host process probe (safe to call from background threads).
    static func detectRunningHosts(support: AppSupport) async -> RunningHostsProbe {
        let desktopInstances = await MainActor.run {
            RunningInstanceManager.detectRunningInstances(for: .antigravity, support: support)
        }
        let appRunning = !desktopInstances.isEmpty
        let appKind = desktopInstances.first(where: { $0.kind == .runtime })?.kind ?? desktopInstances.first?.kind

        return await Task.detached(priority: .utility) {
            let rows = snapshotProcesses()
            var ideRunning = false
            var agyRunning = false
            var pluginRunning = false
            let selfPid = getpid()

            for row in rows where row.pid != selfPid {
                let lower = row.command.lowercased()
                if lower.contains("antigravity pilot") || lower.contains("antigravityproxybuilder") {
                    continue
                }
                if !pluginRunning && lower.contains("agy_acp_server") {
                    pluginRunning = true
                }
                if !agyRunning && isStandaloneAgyCLIProcess(row.command) {
                    agyRunning = true
                }
                if !ideRunning && isAntigravityIDEString(lower) {
                    ideRunning = true
                }
            }

            return RunningHostsProbe(
                appRunning: appRunning,
                appKind: appKind,
                appVersion: installedAntigravityVersion(support: support),
                ideRunning: ideRunning,
                ideVersion: installedIDEVersion(),
                agyRunning: agyRunning,
                pluginRunning: pluginRunning
            )
        }.value
    }

    static func switchAccount(
        _ account: ManagedAccount,
        target: AccountTargetHost,
        mode: AccountSwitchMode,
        syncCliOnDesktopSwitch: Bool,
        support: AppSupport
    ) async throws -> AccountSwitchResult {
        switch target {
        case .app:
            let res = try await switchDesktopAccount(account: account, mode: mode, support: support)
            if syncCliOnDesktopSwitch {
                _ = try? await switchAgyCLI(account: account, support: support)
            }
            return res

        case .ide:
            let res = try await switchIDEAccount(account: account, mode: mode, support: support)
            if syncCliOnDesktopSwitch {
                _ = try? await switchAgyCLI(account: account, support: support)
            }
            return res

        case .agy:
            return try await switchAgyCLI(account: account, support: support)

        case .plugin:
            return try await switchACPPlugin(account: account, support: support)

        case .all:
            var failures: [String] = []
            do { _ = try await switchDesktopAccount(account: account, mode: mode, support: support) }
            catch { failures.append("Desktop: \(error.localizedDescription)") }

            if FileManager.default.fileExists(atPath: defaultIDEAppURL.path)
                || FileManager.default.fileExists(atPath: AntigravityCredentialStore.hostStateDBURL(hostFolder: "Antigravity IDE").path) {
                do { _ = try await switchIDEAccount(account: account, mode: mode, support: support) }
                catch { failures.append("IDE: \(error.localizedDescription)") }
            }

            do { _ = try await switchAgyCLI(account: account, support: support) }
            catch { failures.append("CLI: \(error.localizedDescription)") }

            do { _ = try await switchACPPlugin(account: account, support: support) }
            catch { failures.append("ACP: \(error.localizedDescription)") }

            if !failures.isEmpty {
                throw NSError(
                    domain: "AntigravityPilot.SwitchEngine",
                    code: 500,
                    userInfo: [NSLocalizedDescriptionKey: failures.joined(separator: "; ")]
                )
            }
            return AccountSwitchResult(
                target: .all,
                method: .allHostsSynced,
                targetEmail: account.email,
                appVersion: installedAntigravityVersion(support: support)
            )
        }
    }

    // MARK: - Host 1: Antigravity Desktop

    static func switchDesktopAccount(
        account: ManagedAccount,
        mode: AccountSwitchMode,
        support: AppSupport
    ) async throws -> AccountSwitchResult {
        let appVersion = installedAntigravityVersion(support: support)

        let runningInstances = await MainActor.run {
            RunningInstanceManager.detectRunningInstances(for: .antigravity, support: support)
        }
        let runningKind = runningInstances.first(where: { $0.kind == .runtime })?.kind
            ?? runningInstances.first?.kind

        // Require strict SQLite write when Desktop is not currently running (no lock contention expected)
        try await Task.detached(priority: .userInitiated) {
            AntigravityCredentialStore.backupDesktopCredentialsIfNeeded(support: support)
            try AntigravityCredentialStore.applyDesktopCredentials(
                account: account,
                appVersion: appVersion,
                requireSQLite: runningInstances.isEmpty
            )
            AntigravityCredentialStore.ensureJetskiStandaloneTokenFlushed(account: account)
            AntigravityCredentialStore.cleanStaleSessionCaches()
        }.value

        let allowHotSwitch = (mode == .auto)
            && AntigravityCredentialStore.supportsClassicAppHotSwitch(version: appVersion)

        if !runningInstances.isEmpty && allowHotSwitch {
            let rootPids = Set(runningInstances.map { $0.id })
            let killedLS = await Task.detached(priority: .userInitiated) {
                killDesktopLanguageServers(rootPids: rootPids)
            }.value

            if !killedLS.isEmpty {
                try? await Task.sleep(nanoseconds: 100_000_000)
                await Task.detached(priority: .userInitiated) {
                    try? AntigravityCredentialStore.applyDesktopCredentials(account: account, appVersion: appVersion, requireSQLite: false)
                    AntigravityCredentialStore.cleanStaleSessionCaches()
                }.value

                if await waitForDesktopLanguageServerRespawn(rootPids: rootPids, excluding: killedLS, timeoutSeconds: 15.0) {
                    return AccountSwitchResult(
                        target: .app,
                        method: .hotSwitched,
                        targetEmail: account.email,
                        appVersion: appVersion
                    )
                }
            }
        }

        if !runningInstances.isEmpty {
            let graceful = await RunningInstanceManager.terminateGracefully(runningInstances, timeoutSeconds: 5.0)
            if !graceful {
                _ = await RunningInstanceManager.forceTerminate(runningInstances)
            }
            let rootPids = Set(runningInstances.map { $0.id })
            await Task.detached(priority: .userInitiated) {
                _ = killDesktopLanguageServers(rootPids: rootPids)
            }.value

            try? await Task.sleep(nanoseconds: 500_000_000)
            try await Task.detached(priority: .userInitiated) {
                try AntigravityCredentialStore.applyDesktopCredentials(
                    account: account,
                    appVersion: appVersion,
                    requireSQLite: true
                )
                AntigravityCredentialStore.ensureJetskiStandaloneTokenFlushed(account: account)
                AntigravityCredentialStore.cleanStaleSessionCaches()
            }.value

            if let targetBundle = resolveDesktopLaunchBundleURL(preferredKind: runningKind, support: support) {
                try await openApplication(at: targetBundle)
                let method: AccountSwitchMethod = (targetBundle.standardizedFileURL == support.runtimeApp.standardizedFileURL)
                    ? .restartedRuntime
                    : .restartedOriginal
                return AccountSwitchResult(target: .app, method: method, targetEmail: account.email, appVersion: appVersion)
            }
            return AccountSwitchResult(target: .app, method: .credentialsAppliedOnly, targetEmail: account.email, appVersion: appVersion)
        } else {
            if let targetBundle = resolveDesktopLaunchBundleURL(preferredKind: nil, support: support) {
                try await openApplication(at: targetBundle)
                let method: AccountSwitchMethod = (targetBundle.standardizedFileURL == support.runtimeApp.standardizedFileURL)
                    ? .coldLaunchedRuntime
                    : .coldLaunchedOriginal
                return AccountSwitchResult(target: .app, method: method, targetEmail: account.email, appVersion: appVersion)
            }
            return AccountSwitchResult(target: .app, method: .credentialsAppliedOnly, targetEmail: account.email, appVersion: appVersion)
        }
    }

    // MARK: - Host 2: Antigravity IDE

    static func switchIDEAccount(
        account: ManagedAccount,
        mode: AccountSwitchMode,
        support: AppSupport
    ) async throws -> AccountSwitchResult {
        let appVersion = installedAntigravityVersion(support: support)

        // Strict host isolation: IDE switch only touches Antigravity IDE storage (never Desktop Keychain or jetski-standalone-oauth-token)
        try await Task.detached(priority: .userInitiated) {
            AntigravityCredentialStore.backupDesktopCredentialsIfNeeded(support: support)
            try AntigravityCredentialStore.applyHostCredentials(
                hostFolder: "Antigravity IDE",
                account: account,
                appVersion: appVersion,
                requireSQLite: true,
                syncKeychain: false,
                syncDesktopStandaloneToken: false
            )
            AntigravityCredentialStore.cleanStaleSessionCaches()
        }.value

        let ideRootPids = await Task.detached(priority: .userInitiated) {
            findIDEMainPids()
        }.value

        if !ideRootPids.isEmpty && mode == .auto {
            let killed = await Task.detached(priority: .userInitiated) {
                killIDELanguageServers(rootPids: ideRootPids)
            }.value

            if !killed.isEmpty {
                try? await Task.sleep(nanoseconds: 100_000_000)
                await Task.detached(priority: .userInitiated) {
                    try? AntigravityCredentialStore.applyHostCredentials(
                        hostFolder: "Antigravity IDE",
                        account: account,
                        appVersion: appVersion,
                        requireSQLite: false,
                        syncKeychain: false,
                        syncDesktopStandaloneToken: false
                    )
                    AntigravityCredentialStore.cleanStaleSessionCaches()
                }.value

                if await waitForIDELanguageServerRespawn(rootPids: ideRootPids, excluding: killed, timeoutSeconds: 15.0) {
                    return AccountSwitchResult(
                        target: .ide,
                        method: .hotSwitched,
                        targetEmail: account.email,
                        appVersion: installedIDEVersion()
                    )
                }
            }
        }

        if !ideRootPids.isEmpty {
            await terminateIDEGracefully(rootPids: ideRootPids, timeoutSeconds: 5.0)
            try? await Task.sleep(nanoseconds: 500_000_000)
            try await Task.detached(priority: .userInitiated) {
                try AntigravityCredentialStore.applyHostCredentials(
                    hostFolder: "Antigravity IDE",
                    account: account,
                    appVersion: appVersion,
                    requireSQLite: true,
                    syncKeychain: false,
                    syncDesktopStandaloneToken: false
                )
                AntigravityCredentialStore.cleanStaleSessionCaches()
            }.value

            if FileManager.default.fileExists(atPath: defaultIDEAppURL.path) {
                try await openApplication(at: defaultIDEAppURL)
                return AccountSwitchResult(target: .ide, method: .restartedIDE, targetEmail: account.email, appVersion: installedIDEVersion())
            }
            return AccountSwitchResult(target: .ide, method: .credentialsAppliedOnly, targetEmail: account.email, appVersion: installedIDEVersion())
        } else if FileManager.default.fileExists(atPath: defaultIDEAppURL.path) {
            try await openApplication(at: defaultIDEAppURL)
            return AccountSwitchResult(target: .ide, method: .coldLaunchedIDE, targetEmail: account.email, appVersion: installedIDEVersion())
        }
        return AccountSwitchResult(target: .ide, method: .credentialsAppliedOnly, targetEmail: account.email, appVersion: installedIDEVersion())
    }

    // MARK: - Host 3: agy CLI (+ Gemini CLI)

    static func switchAgyCLI(account: ManagedAccount, support: AppSupport) async throws -> AccountSwitchResult {
        let appVersion = installedAntigravityVersion(support: support)
        try await Task.detached(priority: .userInitiated) {
            try AntigravityCredentialStore.writeAgyCLICredentials(account: account, appVersion: appVersion)
        }.value
        return AccountSwitchResult(target: .agy, method: .cliUpdated, targetEmail: account.email, appVersion: appVersion)
    }

    // MARK: - Host 4: ACP Plugin (VS Code / Cursor)

    static func switchACPPlugin(account: ManagedAccount, support: AppSupport) async throws -> AccountSwitchResult {
        try await Task.detached(priority: .userInitiated) {
            try AntigravityCredentialStore.writeACPPluginCredentials(account: account)
            killProcessesMatching(pattern: "agy_acp_server")
        }.value
        return AccountSwitchResult(
            target: .plugin,
            method: .acpReloaded,
            targetEmail: account.email,
            appVersion: installedAntigravityVersion(support: support)
        )
    }

    // MARK: - Launch & Process Tree Helpers

    static func resolveDesktopLaunchBundleURL(
        preferredKind: RunningInstanceInfo.Kind?,
        support: AppSupport
    ) -> URL? {
        let fm = FileManager.default
        let hasRuntime = fm.fileExists(atPath: support.runtimeApp.path)
        let hasOriginal = fm.fileExists(atPath: support.sourceApp.path)

        switch preferredKind {
        case .runtime:
            if hasRuntime { return support.runtimeApp }
            if hasOriginal { return support.sourceApp }
            return nil
        case .original:
            if hasOriginal { return support.sourceApp }
            if hasRuntime { return support.runtimeApp }
            return nil
        case nil:
            let ver = installedAntigravityVersion(support: support)
            let nativeProxyCapable = !ver.isEmpty && AntigravityCredentialStore.compareVersion(ver, "2.39.0") != .orderedAscending
            if hasRuntime && !nativeProxyCapable { return support.runtimeApp }
            if hasOriginal { return support.sourceApp }
            if hasRuntime { return support.runtimeApp }
            return nil
        }
    }

    private static func openApplication(at bundleURL: URL) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            DispatchQueue.main.async {
                let cfg = NSWorkspace.OpenConfiguration()
                cfg.activates = true
                NSWorkspace.shared.openApplication(at: bundleURL, configuration: cfg) { _, error in
                    if let error {
                        cont.resume(throwing: error)
                    } else {
                        cont.resume()
                    }
                }
            }
        }
    }

    private static func snapshotProcesses() -> [ProcessRow] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-ax", "-o", "pid=,ppid=,command="]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard let text = String(data: data, encoding: .utf8) else { return [] }

        var rows: [ProcessRow] = []
        for line in text.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let parts = trimmed.split(maxSplits: 2, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
            guard parts.count >= 3,
                  let pid = Int32(parts[0]),
                  let ppid = Int32(parts[1]) else { continue }
            rows.append(ProcessRow(pid: pid, ppid: ppid, command: String(parts[2])))
        }
        return rows
    }

    private static func expandDescendants(rows: [ProcessRow], roots: Set<Int32>) -> [ProcessRow] {
        var childrenByParent: [Int32: [ProcessRow]] = [:]
        for row in rows {
            childrenByParent[row.ppid, default: []].append(row)
        }
        var visited = roots
        var queue = Array(roots)
        var result: [ProcessRow] = []
        while !queue.isEmpty {
            let current = queue.removeFirst()
            for child in childrenByParent[current] ?? [] {
                if visited.insert(child.pid).inserted {
                    result.append(child)
                    queue.append(child.pid)
                }
            }
        }
        return result
    }

    private static func isDesktopLanguageServer(_ command: String) -> Bool {
        let lower = command.lowercased()
        if isAntigravityIDEString(lower) || lower.contains("gemini.app") {
            return false
        }
        return lower.contains("language_server")
    }

    private static func isIDELanguageServerOrAgy(_ command: String) -> Bool {
        let lower = command.lowercased()
        if lower.contains("language_server") { return true }
        let firstToken = lower.split(separator: " ", maxSplits: 1).first.map(String.init) ?? ""
        return firstToken == "agy" || firstToken.hasSuffix("/agy") || lower.contains("--hub")
    }

    private static func killDesktopLanguageServers(rootPids: Set<Int32>) -> Set<Int32> {
        let rows = snapshotProcesses()
        let descendants = expandDescendants(rows: rows, roots: rootPids)
        var killed = Set<Int32>()
        for row in descendants where isDesktopLanguageServer(row.command) {
            if Darwin.kill(row.pid, SIGKILL) == 0 {
                killed.insert(row.pid)
            }
        }
        // Fallback scan for orphaned desktop language_server processes
        if killed.isEmpty {
            let selfPid = getpid()
            for row in rows where row.pid != selfPid {
                let lower = row.command.lowercased()
                if isDesktopLanguageServer(lower)
                    && (lower.contains("--override_ide_name antigravity")
                        || lower.contains("antigravity.app")
                        || lower.contains("antigravity-pilot.app")) {
                    if Darwin.kill(row.pid, SIGKILL) == 0 {
                        killed.insert(row.pid)
                    }
                }
            }
        }
        return killed
    }

    private static func waitForDesktopLanguageServerRespawn(
        rootPids: Set<Int32>,
        excluding killedPids: Set<Int32>,
        timeoutSeconds: TimeInterval
    ) async -> Bool {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while Date() < deadline {
            try? await Task.sleep(nanoseconds: 100_000_000)
            let found = await Task.detached(priority: .utility) { () -> Bool in
                let rows = snapshotProcesses()
                let descendants = expandDescendants(rows: rows, roots: rootPids)
                for row in descendants where !killedPids.contains(row.pid) {
                    if isDesktopLanguageServer(row.command) { return true }
                }
                for row in rows where !killedPids.contains(row.pid) {
                    let lower = row.command.lowercased()
                    if isDesktopLanguageServer(lower)
                        && (lower.contains("--override_ide_name antigravity")
                            || lower.contains("antigravity.app")
                            || lower.contains("antigravity-pilot.app")) {
                        return true
                    }
                }
                return false
            }.value
            if found { return true }
        }
        return false
    }

    private static func findIDEMainPids() -> Set<Int32> {
        let rows = snapshotProcesses()
        let selfPid = getpid()
        var roots = Set<Int32>()
        for row in rows where row.pid != selfPid {
            let lower = row.command.lowercased()
            if isAntigravityIDEString(lower)
                && !lower.contains("--type=")
                && !lower.contains("helper")
                && !lower.contains("crashpad")
                && !lower.contains("language_server") {
                roots.insert(row.pid)
            }
        }
        return roots
    }

    private static func killIDELanguageServers(rootPids: Set<Int32>) -> Set<Int32> {
        let rows = snapshotProcesses()
        let descendants = expandDescendants(rows: rows, roots: rootPids)
        var killed = Set<Int32>()
        for row in descendants where isIDELanguageServerOrAgy(row.command) {
            if Darwin.kill(row.pid, SIGKILL) == 0 {
                killed.insert(row.pid)
            }
        }
        return killed
    }

    private static func waitForIDELanguageServerRespawn(
        rootPids: Set<Int32>,
        excluding killedPids: Set<Int32>,
        timeoutSeconds: TimeInterval
    ) async -> Bool {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while Date() < deadline {
            try? await Task.sleep(nanoseconds: 100_000_000)
            let found = await Task.detached(priority: .utility) { () -> Bool in
                let rows = snapshotProcesses()
                let effectiveRoots = rootPids.isEmpty ? findIDEMainPids() : rootPids
                let descendants = expandDescendants(rows: rows, roots: effectiveRoots)
                for row in descendants where !killedPids.contains(row.pid) {
                    if isIDELanguageServerOrAgy(row.command) { return true }
                }
                return false
            }.value
            if found { return true }
        }
        return false
    }

    private static func terminateIDEGracefully(rootPids: Set<Int32>, timeoutSeconds: TimeInterval) async {
        // 1. Ask matching NSRunningApplications to quit gracefully first (preserves unsaved buffers & cleanly closes WAL)
        await MainActor.run {
            for app in NSWorkspace.shared.runningApplications {
                let pid = app.processIdentifier
                let bundlePath = app.bundleURL?.path.lowercased() ?? ""
                let execPath = app.executableURL?.path.lowercased() ?? ""
                if rootPids.contains(pid)
                    || isAntigravityIDEProcessCommand(execPath)
                    || bundlePath.hasSuffix("antigravity ide.app")
                    || bundlePath.hasSuffix("antigravity-ide.app") {
                    _ = app.terminate()
                }
            }
        }
        await Task.detached(priority: .userInitiated) {
            for pid in rootPids {
                _ = Darwin.kill(pid, SIGTERM)
            }
        }.value

        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while Date() < deadline {
            let remaining = await Task.detached(priority: .utility) {
                findIDEMainPids()
            }.value
            if remaining.isEmpty {
                return
            }
            try? await Task.sleep(nanoseconds: 150_000_000)
        }

        // 2. Fallback: force-kill only confirmed Antigravity IDE bundle processes
        await Task.detached(priority: .userInitiated) {
            killAllIDEProcesses()
        }.value
    }

    private static func killAllIDEProcesses() {
        let rows = snapshotProcesses()
        let selfPid = getpid()
        for row in rows where row.pid != selfPid {
            if isAntigravityIDEProcessCommand(row.command) {
                _ = Darwin.kill(row.pid, SIGKILL)
            }
        }
    }

    private static func killProcessesMatching(pattern: String) {
        let rows = snapshotProcesses()
        let selfPid = getpid()
        let needle = pattern.lowercased()
        for row in rows where row.pid != selfPid {
            let lower = row.command.lowercased()
            if lower.contains(needle) && !lower.contains("antigravity pilot") {
                _ = Darwin.kill(row.pid, SIGTERM)
            }
        }
    }
}
