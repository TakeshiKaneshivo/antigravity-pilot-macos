import AppKit
import SwiftUI

struct AntigravityUpdatePopoverView: View {
    @Environment(\.appLanguage) private var lang
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var appModel: AppModel
    @ObservedObject var antigravityUpdateStore: AntigravityUpdateStore
    var onHideToMenuBar: () -> Void

    private var installedSourceVersion: String {
        if case .available(let installed, _, _, _) = antigravityUpdateStore.state, !installed.isEmpty {
            return installed
        }
        if case .upToDate(let installed, _, _) = antigravityUpdateStore.state, !installed.isEmpty {
            return installed
        }
        return RuntimeBuilder.readBundleShortVersion(
            at: appModel.support.sourceApp.appendingPathComponent("Contents/Info.plist")
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            headerRow

            Divider()

            contentBody

            Divider()

            footerRow
        }
        .padding(14)
        .frame(width: 348)
        .environment(\.appLanguage, lang)
    }

    private var headerRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 20))
                .foregroundStyle(headerTint)
                .frame(width: 32, height: 32)
                .background(headerTint.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(L10n.t(
                        zhHans: "Antigravity 更新",
                        zhHant: "Antigravity 更新",
                        en: "Antigravity Update",
                        ru: "Обновление Antigravity",
                        lang
                    ))
                    .font(.callout.weight(.semibold))
                    statusPill
                }
                if !installedSourceVersion.isEmpty {
                    Text(L10n.t(
                        zhHans: "原版当前 \(installedSourceVersion)",
                        zhHant: "原版目前 \(installedSourceVersion)",
                        en: "Installed \(installedSourceVersion)",
                        ru: "Установлено \(installedSourceVersion)",
                        lang
                    ))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if !antigravityUpdateStore.state.isBusy {
                Button {
                    antigravityUpdateStore.checkForUpdates(config: appModel.config, userInitiated: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(L10n.t("检查更新", "Check for Updates", lang))
            }
        }
    }

    @ViewBuilder
    private var contentBody: some View {
        switch antigravityUpdateStore.state {
        case .idle:
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.t(
                    zhHans: "点击下方按钮检查原版 Antigravity 最新版本。",
                    zhHant: "點擊下方按鈕檢查原版 Antigravity 最新版本。",
                    en: "Check for the latest original Antigravity release.",
                    ru: "Проверьте наличие новой версии оригинального Antigravity.",
                    lang
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

                if let checked = antigravityUpdateStore.lastCheckedAt {
                    lastCheckedText(checked)
                }

                HStack {
                    Spacer()
                    Button(L10n.t("立即检查更新", "Check Now", lang)) {
                        antigravityUpdateStore.checkForUpdates(config: appModel.config, userInitiated: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }

        case .checking:
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text(L10n.t(
                    zhHans: "正在检查 Antigravity 更新...",
                    zhHant: "正在檢查 Antigravity 更新...",
                    en: "Checking Antigravity updates...",
                    ru: "Проверка обновлений Antigravity...",
                    lang
                ))
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)

        case .upToDate(_, let checkedAt, let route):
            VStack(alignment: .leading, spacing: 8) {
                PilotRecessedBox(padding: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.t(
                                zhHans: "原版 Antigravity 已是最新",
                                zhHant: "原版 Antigravity 已是最新",
                                en: "Antigravity is up to date",
                                ru: "Antigravity актуален",
                                lang
                            ))
                            .font(.callout.weight(.medium))
                            Text(route.localizedLabel(lang))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                lastCheckedText(checkedAt)
            }

        case .available(let installedVersion, let manifest, let route, let eligibility):
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .firstTextBaseline) {
                    Text(L10n.t(
                        zhHans: "发现 Antigravity 新版 \(installedVersion) → \(manifest.version)",
                        zhHant: "發現 Antigravity 新版 \(installedVersion) → \(manifest.version)",
                        en: "Antigravity \(installedVersion) → \(manifest.version)",
                        ru: "Antigravity \(installedVersion) → \(manifest.version)",
                        lang
                    ))
                    .font(.system(.callout, design: .rounded).weight(.semibold))

                    Spacer()

                    if let size = manifest.size, size > 0 {
                        Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }

                Text(route.localizedLabel(lang))
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                if case .manualFallbackRequired(let reason) = eligibility {
                    warningBox(reason)
                }

                HStack(spacing: 7) {
                    Button {
                        appModel.config.skippedAntigravityVersion = nil
                        appModel.savePreferencesOnly()
                        antigravityUpdateStore.startUpdateAndRebuild(appModel: appModel) {
                            onHideToMenuBar()
                        }
                    } label: {
                        Text(L10n.t(
                            zhHans: "一键更新原版并重建",
                            zhHant: "一鍵更新原版並重建",
                            en: "Update & Rebuild",
                            ru: "Обновить и пересобрать",
                            lang
                        ))
                        .fontWeight(.semibold)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(appModel.isWorking || antigravityUpdateStore.state.isBusy)

                    Button(L10n.t("忽略", "Ignore", lang)) {
                        appModel.config.skippedAntigravityVersion = manifest.version
                        appModel.savePreferencesOnly()
                        dismiss()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(appModel.isWorking || antigravityUpdateStore.state.isBusy)

                    Spacer()
                }
            }

        case .downloading(let manifest, let downloaded, let total, let route):
            let fraction = total > 0 ? min(max(Double(downloaded) / Double(total), 0), 1) : 0
            let percent = total > 0 ? Int((fraction * 100).rounded()) : 0
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(L10n.t(
                        zhHans: "正在下载 Antigravity \(manifest.version)...",
                        zhHant: "正在下載 Antigravity \(manifest.version)...",
                        en: "Downloading Antigravity \(manifest.version)...",
                        ru: "Загрузка Antigravity \(manifest.version)...",
                        lang
                    ))
                    .font(.callout.weight(.medium))
                    Spacer()
                    if total > 0 {
                        Text("\(percent)%")
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }

                PilotLinearBar(fraction: fraction, tint: .teal, height: 7)

                HStack {
                    let downloadedStr = ByteCountFormatter.string(fromByteCount: downloaded, countStyle: .file)
                    let totalStr = total > 0 ? ByteCountFormatter.string(fromByteCount: total, countStyle: .file) : "…"
                    Text("\(downloadedStr) / \(totalStr) · \(route.localizedLabel(lang))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Button(L10n.t("取消", "Cancel", lang)) {
                        antigravityUpdateStore.cancelDownload()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

        case .verifying(let manifest, let stage), .replacingAndRebuilding(let manifest, let stage):
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t(
                        zhHans: "正在更新 Antigravity \(manifest.version)",
                        zhHant: "正在更新 Antigravity \(manifest.version)",
                        en: "Updating Antigravity \(manifest.version)",
                        ru: "Обновление Antigravity \(manifest.version)",
                        lang
                    ))
                    .font(.callout.weight(.medium))
                    Text(stage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)

        case .readyForManualInstall(_, _, let reason):
            VStack(alignment: .leading, spacing: 9) {
                warningBox(reason)

                HStack(spacing: 8) {
                    Button(L10n.t("在 Finder 中显示", "Reveal in Finder", lang)) {
                        antigravityUpdateStore.revealManualInstallerInFinder()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .controlSize(.small)

                    Spacer()
                }
            }

        case .failed(let message, _):
            VStack(alignment: .leading, spacing: 9) {
                PilotRecessedBox(padding: 9) {
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .font(.caption)
                            .padding(.top, 1)
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                HStack(spacing: 8) {
                    Button(L10n.t("重试", "Retry", lang)) {
                        antigravityUpdateStore.checkForUpdates(config: appModel.config, userInitiated: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Spacer()
                }
            }
        }
    }

    private var footerRow: some View {
        Toggle(
            L10n.t("启动时自动检查更新", "Automatically check for updates", lang),
            isOn: $appModel.config.autoCheckUpdates
        )
        .font(.caption)
        .onChange(of: appModel.config.autoCheckUpdates) { _ in
            appModel.savePreferencesOnly()
        }
    }

    @ViewBuilder
    private var statusPill: some View {
        switch antigravityUpdateStore.state {
        case .idle:
            EmptyView()
        case .checking:
            PilotStatusPill(text: L10n.t("检查中", "Checking", lang), color: .secondary, showDot: false)
        case .upToDate:
            PilotStatusPill(text: L10n.t("已是最新", "Up to Date", lang), color: .green)
        case .available(_, let manifest, _, _):
            PilotStatusPill(text: manifest.version, color: .teal)
        case .downloading:
            PilotStatusPill(text: L10n.t("下载中", "Downloading", lang), color: .teal)
        case .verifying, .replacingAndRebuilding:
            PilotStatusPill(text: L10n.t("更新中", "Updating", lang), color: .teal)
        case .readyForManualInstall:
            PilotStatusPill(text: L10n.t("待手动安装", "Manual Install", lang), color: .orange)
        case .failed:
            PilotStatusPill(text: L10n.t("检查失败", "Failed", lang), color: .red)
        }
    }

    private var headerTint: Color {
        switch antigravityUpdateStore.state {
        case .upToDate: return .green
        case .available, .downloading, .verifying, .replacingAndRebuilding: return .teal
        case .readyForManualInstall: return .orange
        case .failed: return .red
        default: return .teal
        }
    }

    private func lastCheckedText(_ date: Date) -> some View {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        let rel = formatter.localizedString(for: date, relativeTo: Date())
        return Text(L10n.t(
            zhHans: "上次检查：\(rel)",
            zhHant: "上次檢查：\(rel)",
            en: "Last checked: \(rel)",
            ru: "Последняя проверка: \(rel)",
            lang
        ))
        .font(.caption2)
        .foregroundStyle(.tertiary)
    }

    private func warningBox(_ message: String) -> some View {
        PilotRecessedBox(padding: 8) {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "info.circle.fill")
                    .foregroundStyle(.orange)
                    .font(.caption)
                    .padding(.top, 1)
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
