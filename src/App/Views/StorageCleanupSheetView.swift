import AppKit
import SwiftUI

struct StorageCleanupSheetView: View {
    private enum SheetTab: String, Hashable {
        case cleanup
        case journal
    }

    private struct FeedbackBanner: Equatable {
        let isError: Bool
        let message: String
    }

    @Environment(\.appLanguage) private var lang
    @Environment(\.dismiss) private var dismiss

    let support: AppSupport
    var onChanged: (() -> Void)? = nil

    @State private var selectedTab: SheetTab = .cleanup
    @State private var candidates: [StorageCleanupCandidate] = []
    @State private var selectedIDs: Set<String> = []
    @State private var journalEntries: [StorageCleanupJournalEntry] = []
    @State private var isBusy = false
    @State private var isConfirmingTrash = false
    @State private var feedback: FeedbackBanner?

    init(support: AppSupport = AppSupport(), onChanged: (() -> Void)? = nil) {
        self.support = support
        self.onChanged = onChanged
    }

    private var selectedCandidates: [StorageCleanupCandidate] {
        candidates.filter { selectedIDs.contains($0.id) }
    }

    private var totalReclaimableBytes: Int64 {
        candidates.reduce(0) { $0 + $1.sizeBytes }
    }

    private var totalSelectedBytes: Int64 {
        selectedCandidates.reduce(0) { $0 + $1.sizeBytes }
    }

    private var allSelected: Bool {
        !candidates.isEmpty && selectedIDs.count == candidates.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            headerRow

            PilotSegmentedControl(
                options: [
                    (
                        label: L10n.t(
                            zhHans: "可清理缓存",
                            zhHant: "可清理快取",
                            en: "Cleanable Cache",
                            ru: "Кэш для очистки",
                            lang
                        ),
                        value: SheetTab.cleanup
                    ),
                    (
                        label: L10n.t(
                            zhHans: "清理记录与还原",
                            zhHant: "清理記錄與還原",
                            en: "Cleanup Journal & Restore",
                            ru: "Журнал и восстановление",
                            lang
                        ),
                        value: SheetTab.journal
                    )
                ],
                selection: $selectedTab
            )

            if let feedback {
                feedbackRow(feedback)
            }

            if selectedTab == .cleanup {
                cleanupTabContent
                cleanupFooterRow
            } else {
                journalTabContent
                journalFooterRow
            }
        }
        .padding(16)
        .frame(width: 540, height: 440)
        .background(PilotAmbientBackdrop(tint: .accentColor))
        .onAppear {
            reloadAll(selectAllByDefault: true)
        }
        .onChange(of: lang) { _ in
            reloadAll(selectAllByDefault: false)
        }
        .confirmationDialog(
            L10n.t(
                zhHans: "确认将选中的 \(selectedCandidates.count) 项移入废纸篓？",
                zhHant: "確認將選取的 \(selectedCandidates.count) 項移入垃圾桶？",
                en: "Move \(selectedCandidates.count) selected item(s) to Trash?",
                ru: "Переместить выбранные объекты (\(selectedCandidates.count)) в Корзину?",
                lang
            ),
            isPresented: $isConfirmingTrash,
            titleVisibility: .visible
        ) {
            Button(
                L10n.t(
                    zhHans: "移入废纸篓",
                    zhHant: "移入垃圾桶",
                    en: "Move to Trash",
                    ru: "В корзину",
                    lang
                ),
                role: .destructive
            ) {
                performMoveToTrash()
            }
            Button(
                L10n.t(
                    zhHans: "取消",
                    zhHant: "取消",
                    en: "Cancel",
                    ru: "Отмена",
                    lang
                ),
                role: .cancel
            ) {}
        } message: {
            Text(
                L10n.t(
                    zhHans: "共 \(formatBytes(totalSelectedBytes))。项目会先移至系统废纸篓，可随时在「清理记录与还原」中恢复。",
                    zhHant: "共 \(formatBytes(totalSelectedBytes))。項目會先移至系統垃圾桶，可隨時在「清理記錄與還原」中恢復。",
                    en: "Total \(formatBytes(totalSelectedBytes)). Items are moved to macOS Trash and can be restored from Cleanup Journal.",
                    ru: "Всего \(formatBytes(totalSelectedBytes)). Объекты переместятся в Корзину macOS и могут быть восстановлены из журнала.",
                    lang
                )
            )
        }
    }

    private var headerRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "internaldrive")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 32, height: 32)
                .background(Color.accentColor.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(
                        L10n.t(
                            zhHans: "存储清理与还原",
                            zhHant: "儲存清理與還原",
                            en: "Storage Cleanup & Restore",
                            ru: "Очистка кэша и восстановление",
                            lang
                        )
                    )
                    .font(.headline)

                    PilotStatusPill(
                        text: candidates.isEmpty
                            ? L10n.t(
                                zhHans: "已整洁",
                                zhHant: "已整潔",
                                en: "Clean",
                                ru: "Чисто",
                                lang
                            )
                            : formatBytes(totalReclaimableBytes),
                        color: candidates.isEmpty ? .green : .orange,
                        systemImage: candidates.isEmpty ? "checkmark.circle.fill" : "sparkles"
                    )
                }

                Text(
                    L10n.t(
                        zhHans: "仅扫描白名单无状态缓存，绝不触碰对话记录、工作区与钥匙串",
                        zhHant: "僅掃描白名單無狀態快取，絕不觸碰對話紀錄、工作區與鑰匙圈",
                        en: "Allowlisted stateless caches only; never touches transcripts, workspaces, or Keychain",
                        ru: "Только безопасный кэш из белого списка; диалоги, проекты и Keychain не затрагиваются",
                        lang
                    )
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }

            Spacer()

            Button {
                dismiss()
            } label: {
                Text(
                    L10n.t(
                        zhHans: "完成",
                        zhHant: "完成",
                        en: "Done",
                        ru: "Готово",
                        lang
                    )
                )
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private func feedbackRow(_ banner: FeedbackBanner) -> some View {
        let tint: Color = banner.isError ? .red : .green
        return HStack(spacing: 8) {
            Image(systemName: banner.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(tint)

            Text(banner.message)
                .font(.caption)
                .foregroundStyle(.primary)
                .lineLimit(2)

            Spacer()

            Button {
                feedback = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(tint.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(tint.opacity(0.24), lineWidth: 1)
        )
    }

    private var cleanupTabContent: some View {
        PilotCard(padding: 10, fillHeight: true) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Button {
                        if allSelected {
                            selectedIDs.removeAll()
                        } else {
                            selectedIDs = Set(candidates.map(\.id))
                        }
                    } label: {
                        Text(
                            allSelected
                                ? L10n.t(zhHans: "取消全选", zhHant: "取消全選", en: "Deselect All", ru: "Снять выбор", lang)
                                : L10n.t(zhHans: "全选", zhHant: "全選", en: "Select All", ru: "Выбрать все", lang)
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disabled(candidates.isEmpty || isBusy)

                    Spacer()

                    Button {
                        reloadAll(selectAllByDefault: false)
                    } label: {
                        Label(
                            L10n.t(zhHans: "重新扫描", zhHant: "重新掃描", en: "Rescan", ru: "Обновить", lang),
                            systemImage: "arrow.clockwise"
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disabled(isBusy)
                }

                if candidates.isEmpty {
                    PilotRecessedBox(padding: 16) {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.title3)
                                .foregroundStyle(.green)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(
                                    L10n.t(
                                        zhHans: "暂无可清理的白名单缓存",
                                        zhHant: "暫無可清理的白名單快取",
                                        en: "No cleanable allowlisted cache items found",
                                        ru: "Безопасных для очистки кэшей не обнаружено",
                                        lang
                                    )
                                )
                                .font(.callout.weight(.medium))

                                Text(
                                    L10n.t(
                                        zhHans: "当存在更新安装包、旧版目录或 Electron 渲染缓存时，会显示在此处。",
                                        zhHant: "當存在更新安裝套件、舊版目錄或 Electron 算繪快取時，會顯示在此處。",
                                        en: "Downloaded updates, legacy directories, and Electron caches appear here when present.",
                                        ru: "Загруженные обновления, устаревшие папки и кэши Electron появятся здесь при наличии.",
                                        lang
                                    )
                                )
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 7) {
                            ForEach(candidates) { candidate in
                                candidateRow(candidate)
                            }
                        }
                    }
                }
            }
        }
    }

    private func candidateRow(_ candidate: StorageCleanupCandidate) -> some View {
        let isSelected = selectedIDs.contains(candidate.id)
        return PilotRecessedBox(padding: 8) {
            HStack(spacing: 10) {
                Toggle(
                    "",
                    isOn: Binding(
                        get: { isSelected },
                        set: { checked in
                            if checked {
                                selectedIDs.insert(candidate.id)
                            } else {
                                selectedIDs.remove(candidate.id)
                            }
                        }
                    )
                )
                .labelsHidden()
                .toggleStyle(.checkbox)
                .disabled(isBusy)

                VStack(alignment: .leading, spacing: 2) {
                    Text(candidate.title)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)

                    Text(candidate.subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Text(abbreviatedPath(candidate.url.path))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .help(candidate.url.path)

                Spacer(minLength: 8)

                Text(formatBytes(candidate.sizeBytes))
                    .font(.callout.weight(.semibold))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .foregroundStyle(.primary)

                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([candidate.url])
                } label: {
                    Image(systemName: "folder")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help(L10n.t(zhHans: "在 Finder 中显示", zhHant: "在 Finder 中顯示", en: "Reveal in Finder", ru: "Показать в Finder", lang))
            }
        }
    }

    private var cleanupFooterRow: some View {
        HStack(spacing: 10) {
            Text(
                L10n.t(
                    zhHans: "已选 \(selectedCandidates.count) 项 · \(formatBytes(totalSelectedBytes))",
                    zhHant: "已選 \(selectedCandidates.count) 項 · \(formatBytes(totalSelectedBytes))",
                    en: "\(selectedCandidates.count) selected · \(formatBytes(totalSelectedBytes))",
                    ru: "Выбрано: \(selectedCandidates.count) · \(formatBytes(totalSelectedBytes))",
                    lang
                )
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .monospacedDigit()

            Spacer()

            Button {
                isConfirmingTrash = true
            } label: {
                Label(
                    L10n.t(
                        zhHans: "移入废纸篓",
                        zhHant: "移入垃圾桶",
                        en: "Move to Trash",
                        ru: "В корзину",
                        lang
                    ),
                    systemImage: "trash"
                )
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .controlSize(.regular)
            .disabled(selectedCandidates.isEmpty || isBusy)
        }
    }

    private var journalTabContent: some View {
        PilotCard(padding: 10, fillHeight: true) {
            if journalEntries.isEmpty {
                PilotRecessedBox(padding: 16) {
                    HStack(spacing: 10) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(
                                L10n.t(
                                    zhHans: "暂无清理记录",
                                    zhHant: "暫無清理紀錄",
                                    en: "No cleanup history yet",
                                    ru: "Журнал очистки пуст",
                                    lang
                                )
                            )
                            .font(.callout.weight(.medium))

                            Text(
                                L10n.t(
                                    zhHans: "通过「移入废纸篓」清理过的项目会记录在这里，方便原位还原。",
                                    zhHant: "透過「移入垃圾桶」清理過的項目會記錄在這裡，方便原位還原。",
                                    en: "Items moved to Trash appear here so you can restore them to their original location.",
                                    ru: "Удалённые в Корзину объекты сохраняются здесь для восстановления на исходное место.",
                                    lang
                                )
                            )
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 7) {
                        ForEach(journalEntries) { entry in
                            journalRow(entry)
                        }
                    }
                }
            }
        }
    }

    private func journalRow(_ entry: StorageCleanupJournalEntry) -> some View {
        let trashedExists = FileManager.default.fileExists(atPath: entry.trashedPath)
        let originalExists = FileManager.default.fileExists(atPath: entry.originalPath)

        return PilotRecessedBox(padding: 8) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(entry.title)
                            .font(.callout.weight(.medium))
                            .lineLimit(1)

                        if !trashedExists {
                            PilotStatusPill(
                                text: L10n.t(
                                    zhHans: "废纸篓中已不存在",
                                    zhHant: "垃圾桶中已不存在",
                                    en: "Not in Trash",
                                    ru: "Нет в Корзине",
                                    lang
                                ),
                                color: .secondary,
                                showDot: false
                            )
                        } else if originalExists {
                            PilotStatusPill(
                                text: L10n.t(
                                    zhHans: "原路径已存在",
                                    zhHant: "原路徑已存在",
                                    en: "Path Exists",
                                    ru: "Путь занят",
                                    lang
                                ),
                                color: .orange,
                                showDot: false
                            )
                        }
                    }

                    HStack(spacing: 8) {
                        Text(formatTimestamp(entry.cleanedAtISO))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()

                        Text("·")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)

                        Text(formatBytes(entry.sizeBytes))
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }

                    Text(abbreviatedPath(entry.originalPath))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .help("\(entry.originalPath)\n→ \(entry.trashedPath)")

                Spacer(minLength: 8)

                Button {
                    performRestore(entry)
                } label: {
                    Label(
                        L10n.t(
                            zhHans: "原位还原",
                            zhHant: "原位還原",
                            en: "Restore",
                            ru: "Восстановить",
                            lang
                        ),
                        systemImage: "arrow.uturn.backward"
                    )
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(isBusy || !trashedExists || originalExists)
            }
        }
    }

    private var journalFooterRow: some View {
        HStack {
            Text(
                L10n.t(
                    zhHans: "共 \(journalEntries.count) 条清理记录",
                    zhHant: "共 \(journalEntries.count) 筆清理紀錄",
                    en: "\(journalEntries.count) journal entry(s)",
                    ru: "Записей в журнале: \(journalEntries.count)",
                    lang
                )
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .monospacedDigit()

            Spacer()

            Button {
                reloadAll(selectAllByDefault: false)
            } label: {
                Label(
                    L10n.t(zhHans: "刷新", zhHant: "重新整理", en: "Refresh", ru: "Обновить", lang),
                    systemImage: "arrow.clockwise"
                )
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(isBusy)
        }
    }

    private func reloadAll(selectAllByDefault: Bool) {
        let scanned = StorageMaintenanceService.scanAllowlistedItems(support: support, lang: lang)
        candidates = scanned
        if selectAllByDefault {
            selectedIDs = Set(scanned.map(\.id))
        } else {
            let valid = Set(scanned.map(\.id))
            selectedIDs = selectedIDs.intersection(valid)
        }
        journalEntries = StorageMaintenanceService.loadJournal(support: support).reversed()
    }

    private func performMoveToTrash() {
        let targets = selectedCandidates
        guard !targets.isEmpty else { return }
        isBusy = true
        defer { isBusy = false }

        do {
            let created = try StorageMaintenanceService.moveToTrash(targets, support: support)
            let freed = created.reduce(Int64(0)) { $0 + $1.sizeBytes }
            feedback = FeedbackBanner(
                isError: false,
                message: L10n.t(
                    zhHans: "已将 \(created.count) 项移入废纸篓（释放 \(formatBytes(freed))）",
                    zhHant: "已將 \(created.count) 項移入垃圾桶（釋放 \(formatBytes(freed))）",
                    en: "Moved \(created.count) item(s) to Trash (\(formatBytes(freed)))",
                    ru: "Перемещено в Корзину: \(created.count) (\(formatBytes(freed)))",
                    lang
                )
            )
            reloadAll(selectAllByDefault: false)
            onChanged?()
        } catch {
            feedback = FeedbackBanner(isError: true, message: error.localizedDescription)
        }
    }

    private func performRestore(_ entry: StorageCleanupJournalEntry) {
        isBusy = true
        defer { isBusy = false }

        do {
            try StorageMaintenanceService.restoreFromTrash(entry, support: support)
            feedback = FeedbackBanner(
                isError: false,
                message: L10n.t(
                    zhHans: "已原位还原：\(entry.title)",
                    zhHant: "已原位還原：\(entry.title)",
                    en: "Restored: \(entry.title)",
                    ru: "Восстановлено: \(entry.title)",
                    lang
                )
            )
            reloadAll(selectAllByDefault: false)
            onChanged?()
        } catch {
            feedback = FeedbackBanner(isError: true, message: error.localizedDescription)
        }
    }

    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func abbreviatedPath(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if !home.isEmpty && path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    private func formatTimestamp(_ isoString: String) -> String {
        let parserWithFractional = ISO8601DateFormatter()
        parserWithFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let parserBasic = ISO8601DateFormatter()
        parserBasic.formatOptions = [.withInternetDateTime]

        guard let date = parserWithFractional.date(from: isoString) ?? parserBasic.date(from: isoString) else {
            return isoString
        }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}
