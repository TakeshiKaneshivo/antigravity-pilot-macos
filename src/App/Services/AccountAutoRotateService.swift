import Foundation

/// Pure-function account selection and quota evaluation logic for background auto-rotation.
enum AccountStrategyPicker {
    static func effectiveQuotaPercent(for account: ManagedAccount, preference: AccountPoolPreference) -> Double? {
        guard let quota = account.quota else { return nil }
        let g = quota.gemini.effectiveFraction.map { $0 * 100.0 }
        let c = quota.claude.effectiveFraction.map { $0 * 100.0 }
        switch preference {
        case .gemini:
            return g ?? c
        case .claude:
            return c ?? g
        case .balanced:
            switch (g, c) {
            case let (gv?, cv?):
                return min(gv, cv)
            case let (gv?, nil):
                return gv
            case let (nil, cv?):
                return cv
            case (nil, nil):
                return nil
            }
        }
    }

    static func earliestResetEpoch(for account: ManagedAccount, preference: AccountPoolPreference) -> TimeInterval {
        guard let quota = account.quota else { return .greatestFiniteMagnitude }
        var epochs: [TimeInterval] = []
        switch preference {
        case .gemini:
            if let r = quota.gemini.window5h?.resetTimeEpoch { epochs.append(r) }
            if let r = quota.gemini.window7d?.resetTimeEpoch { epochs.append(r) }
        case .claude:
            if let r = quota.claude.window5h?.resetTimeEpoch { epochs.append(r) }
            if let r = quota.claude.window7d?.resetTimeEpoch { epochs.append(r) }
        case .balanced:
            if let r = quota.gemini.window5h?.resetTimeEpoch { epochs.append(r) }
            if let r = quota.claude.window5h?.resetTimeEpoch { epochs.append(r) }
        }
        return epochs.min() ?? .greatestFiniteMagnitude
    }

    static func tierRank(_ account: ManagedAccount) -> Int {
        switch account.displayTier {
        case .ultra: return 3
        case .pro: return 2
        case .free: return 1
        case .unknown: return 0
        }
    }

    static func shouldRotate(
        currentAccount: ManagedAccount,
        thresholdPct: Int,
        preference: AccountPoolPreference
    ) -> String? {
        if currentAccount.disabled || currentAccount.quota?.isForbidden == true {
            return currentAccount.disabledReason ?? "Account disabled"
        }
        guard let currentPct = effectiveQuotaPercent(for: currentAccount, preference: preference) else {
            return nil
        }
        if currentPct <= Double(thresholdPct) {
            return String(format: "%.0f%% <= %d%%", currentPct, thresholdPct)
        }
        return nil
    }

    static func pickBestCandidate(
        from accounts: [ManagedAccount],
        excludingAccountId: String?,
        thresholdPct: Int,
        strategy: AccountSwitchStrategy,
        preference: AccountPoolPreference
    ) -> ManagedAccount? {
        let candidates = accounts.filter { acc in
            if let excludingAccountId, acc.id == excludingAccountId { return false }
            if acc.disabled || acc.quota?.isForbidden == true { return false }
            guard let pct = effectiveQuotaPercent(for: acc, preference: preference) else {
                return false
            }
            return pct > Double(thresholdPct)
        }
        guard !candidates.isEmpty else { return nil }

        return candidates.sorted { lhs, rhs in
            let lq = effectiveQuotaPercent(for: lhs, preference: preference) ?? -1
            let rq = effectiveQuotaPercent(for: rhs, preference: preference) ?? -1

            switch strategy {
            case .maxQuota:
                if abs(lq - rq) > 0.01 { return lq > rq }
                return (lhs.lastUsedEpoch ?? 0) < (rhs.lastUsedEpoch ?? 0)

            case .expiringSoon:
                let lr = earliestResetEpoch(for: lhs, preference: preference)
                let rr = earliestResetEpoch(for: rhs, preference: preference)
                if lr != rr { return lr < rr }
                return lq > rq

            case .tierFirst:
                let lt = tierRank(lhs)
                let rt = tierRank(rhs)
                if lt != rt { return lt > rt }
                return lq > rq

            case .leastUsed:
                let lu = lhs.lastUsedEpoch ?? 0
                let ru = rhs.lastUsedEpoch ?? 0
                if lu != ru { return lu < ru }
                return lq > rq
            }
        }.first
    }
}

/// Lightweight background daemon attached to Pilot's lifecycle.
/// Disabled by default (opt-in): sleeps idly with zero network traffic unless polling or auto-rotation is enabled.
@MainActor
final class AccountAutoRotateService {
    private weak var accountStore: AccountStore?
    private var loopTask: Task<Void, Never>?
    private var sleepTask: Task<Void, Never>?
    private var interruptedByConfigChange = false

    init(accountStore: AccountStore) {
        self.accountStore = accountStore
    }

    func start() {
        guard loopTask == nil else { return }
        loopTask = Task { [weak self] in
            await self?.runLoop()
        }
    }

    func stop() {
        interruptedByConfigChange = false
        sleepTask?.cancel()
        sleepTask = nil
        loopTask?.cancel()
        loopTask = nil
    }

    func notifyConfigChanged() {
        interruptedByConfigChange = true
        sleepTask?.cancel()
    }

    private func runLoop() async {
        // Brief initial grace delay so app launch stays instantaneous
        try? await Task.sleep(nanoseconds: 5_000_000_000)

        while !Task.isCancelled {
            guard let store = accountStore else { return }
            let cfg = store.automationConfig

            if !cfg.quotaPollingEnabled && !cfg.autoSwitchEnabled {
                _ = await interruptibleSleep(seconds: 3600)
                continue
            }

            let intervalSeconds: TimeInterval
            if cfg.quotaPollingEnabled {
                intervalSeconds = TimeInterval(max(5, cfg.pollIntervalMinutes) * 60)
            } else {
                // Auto-rotate enabled without explicit polling: check active accounts every 5 minutes
                intervalSeconds = 300
            }

            let timerElapsed = await interruptibleSleep(seconds: intervalSeconds)
            if Task.isCancelled { break }
            // Never trigger an unexpected live poll/switch just because the user tweaked settings
            guard timerElapsed else { continue }

            guard let activeStore = accountStore else { return }
            let latest = activeStore.automationConfig
            if latest.quotaPollingEnabled || latest.autoSwitchEnabled {
                let activeOnly = !latest.quotaPollingEnabled || latest.pollActiveOnly
                await activeStore.runDaemonCycle(activeOnly: activeOnly, allowAutoRotate: latest.autoSwitchEnabled)
            }
        }
    }

    /// Returns `true` only when the full interval elapsed naturally (not interrupted by config edits or stop).
    private func interruptibleSleep(seconds: TimeInterval) async -> Bool {
        interruptedByConfigChange = false
        let task: Task<Void, Never> = Task {
            do {
                try await Task.sleep(nanoseconds: UInt64(max(1.0, seconds) * 1_000_000_000))
            } catch {}
        }
        sleepTask = task
        await task.value
        if sleepTask == task {
            sleepTask = nil
        }
        let wasInterrupted = interruptedByConfigChange
        interruptedByConfigChange = false
        return !Task.isCancelled && !wasInterrupted
    }
}
