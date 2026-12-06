import Foundation

private struct CachedAggregateRow: Codable {
    let cascadeId: String
    let clientSource: UsageClientSource
    let dateKey: String
    let hourOfDay: Int
    var minTimestampEpoch: Double
    var maxTimestampEpoch: Double
    let modelKey: String
    let isOver200k: Bool
    var inputTokens: Int
    var cacheReadTokens: Int
    var outputTokens: Int
    var requestCount: Int
    var toolCalls: [String: Int]
}

private struct CachedTranscriptFile: Codable {
    let fileSize: Int64
    let mtimeSeconds: Double
    let rows: [CachedAggregateRow]
}

private struct TranscriptUsageCache: Codable {
    static let currentVersion = 5
    var version: Int = currentVersion
    var files: [String: CachedTranscriptFile] = [:]
}

private enum AnyJSONValue: Decodable {
    case string(String)
    case object([String: AnyJSONValue])
    case array([AnyJSONValue])
    case other

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .other
        } else if let str = try? container.decode(String.self) {
            self = .string(str)
        } else if let obj = try? container.decode([String: AnyJSONValue].self) {
            self = .object(obj)
        } else if let arr = try? container.decode([AnyJSONValue].self) {
            self = .array(arr)
        } else if (try? container.decode(Bool.self)) != nil
            || (try? container.decode(Double.self)) != nil {
            self = .other
        } else {
            self = .other
        }
    }

    static func extractToolNames(from value: AnyJSONValue?) -> [String] {
        guard let value else { return [] }
        switch value {
        case .array(let items):
            return items.compactMap { extractSingleToolName(from: $0) }
        case .string, .object:
            if let name = extractSingleToolName(from: value) {
                return [name]
            }
            return []
        case .other:
            return []
        }
    }

    private static func extractSingleToolName(from value: AnyJSONValue) -> String? {
        switch value {
        case .string(let s):
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        case .object(let dict):
            for key in ["name", "toolName", "tool"] {
                if case .string(let s)? = dict[key] {
                    let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { return trimmed }
                }
            }
            if case .object(let fn)? = dict["function"],
               case .string(let s)? = fn["name"] {
                let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
            return nil
        case .array, .other:
            return nil
        }
    }
}

private struct TranscriptLineDTO: Decodable {
    let stepIndex: FlexibleInt?
    let type: String?
    let status: String?
    let createdAt: String?
    let model: String?
    let inputTokens: FlexibleInt?
    let cacheReadTokens: FlexibleInt?
    let outputTokens: FlexibleInt?
    let toolCalls: AnyJSONValue?

    enum CodingKeys: String, CodingKey {
        case stepIndex = "step_index"
        case type
        case status
        case createdAt = "created_at"
        case model
        case inputTokens = "input_tokens"
        case cacheReadTokens = "cache_read_tokens"
        case outputTokens = "output_tokens"
        case toolCalls = "tool_calls"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        stepIndex = try? c.decodeIfPresent(FlexibleInt.self, forKey: .stepIndex)
        type = try? c.decodeIfPresent(String.self, forKey: .type)
        status = try? c.decodeIfPresent(String.self, forKey: .status)
        createdAt = try? c.decodeIfPresent(String.self, forKey: .createdAt)
        model = try? c.decodeIfPresent(String.self, forKey: .model)
        inputTokens = try? c.decodeIfPresent(FlexibleInt.self, forKey: .inputTokens)
        cacheReadTokens = try? c.decodeIfPresent(FlexibleInt.self, forKey: .cacheReadTokens)
        outputTokens = try? c.decodeIfPresent(FlexibleInt.self, forKey: .outputTokens)
        toolCalls = try? c.decodeIfPresent(AnyJSONValue.self, forKey: .toolCalls)
    }
}

private struct GeminiCLISessionDTO: Decodable {
    let sessionId: String?
    let messages: [GeminiCLIMessageDTO]?

    enum CodingKeys: String, CodingKey {
        case sessionId, messages
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sessionId = try? c.decodeIfPresent(String.self, forKey: .sessionId)
        messages = try? c.decodeIfPresent([GeminiCLIMessageDTO].self, forKey: .messages)
    }
}

private struct GeminiCLIMessageDTO: Decodable {
    let id: String?
    let timestamp: String?
    let type: String?
    let model: String?
    let tokens: GeminiCLITokensDTO?
    let toolCalls: AnyJSONValue?

    enum CodingKeys: String, CodingKey {
        case id, timestamp, type, model, tokens, toolCalls
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try? c.decodeIfPresent(String.self, forKey: .id)
        timestamp = try? c.decodeIfPresent(String.self, forKey: .timestamp)
        type = try? c.decodeIfPresent(String.self, forKey: .type)
        model = try? c.decodeIfPresent(String.self, forKey: .model)
        tokens = try? c.decodeIfPresent(GeminiCLITokensDTO.self, forKey: .tokens)
        toolCalls = try? c.decodeIfPresent(AnyJSONValue.self, forKey: .toolCalls)
    }
}

private struct GeminiCLITokensDTO: Decodable {
    let input: FlexibleInt?
    let output: FlexibleInt?
    let cached: FlexibleInt?
    let thoughts: FlexibleInt?
    let tool: FlexibleInt?
    let total: FlexibleInt?
    let inputTokens: FlexibleInt?
    let outputTokens: FlexibleInt?
    let cacheReadTokens: FlexibleInt?

    enum CodingKeys: String, CodingKey {
        case input, output, cached, thoughts, tool, total
        case inputTokens = "input_tokens"
        case outputTokens = "output_tokens"
        case cacheReadTokens = "cache_read_tokens"
    }
}

enum TranscriptScanner {
    struct ArchiveRoot {
        let brainDir: URL
        let rootDir: URL
        let source: UsageClientSource
    }

    private enum DiscoveredFileKind {
        case jsonlTranscript
        case geminiCLISessionJSON
    }

    private struct DiscoveredFile {
        let url: URL
        let cascadeId: String
        let source: UsageClientSource
        let kind: DiscoveredFileKind
    }

    static func defaultBrainDirectory() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".gemini/antigravity/brain", isDirectory: true)
    }

    static func defaultArchiveRoots() -> [ArchiveRoot] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let desktopRoot = home.appendingPathComponent(".gemini/antigravity", isDirectory: true)
        let cliRoot = home.appendingPathComponent(".gemini/antigravity-cli", isDirectory: true)
        let geminiCLIRoot = resolveGeminiCLIRoot(home: home)
        return [
            ArchiveRoot(
                brainDir: desktopRoot.appendingPathComponent("brain", isDirectory: true),
                rootDir: desktopRoot,
                source: .desktop
            ),
            ArchiveRoot(
                brainDir: cliRoot.appendingPathComponent("brain", isDirectory: true),
                rootDir: cliRoot,
                source: .cli
            ),
            ArchiveRoot(
                brainDir: geminiCLIRoot.appendingPathComponent("brain", isDirectory: true),
                rootDir: geminiCLIRoot,
                source: .geminiCLI
            )
        ]
    }

    private static func resolveGeminiCLIRoot(home: URL) -> URL {
        let fm = FileManager.default
        if let envHome = ProcessInfo.processInfo.environment["GEMINI_CLI_HOME"]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !envHome.isEmpty {
            let url = URL(fileURLWithPath: envHome, isDirectory: true)
            let hasTmp = fm.fileExists(atPath: url.appendingPathComponent("tmp").path)
            let hasBrain = fm.fileExists(atPath: url.appendingPathComponent("brain").path)
            let dotGemini = url.appendingPathComponent(".gemini", isDirectory: true)
            if !hasTmp && !hasBrain && fm.fileExists(atPath: dotGemini.path) {
                return dotGemini
            }
            return url
        }
        return home.appendingPathComponent(".gemini", isDirectory: true)
    }

    static func scan(
        brainDir: URL = defaultBrainDirectory(),
        cacheURL: URL = AppSupport().usageCacheURL,
        customPricingURL: URL? = AppSupport().customPricingURL
    ) -> UsageHistorySnapshot {
        let rootDir = brainDir.deletingLastPathComponent()
        let pricingSource = PricingCatalog.ResolvedPricingSource.load(
            customPricingURL: customPricingURL,
            syncedCatalogURL: AppSupport().syncedPricingCatalogURL,
            bundledCatalogURL: PricingCatalog.defaultBundledCatalogURL(),
            modelCatalog: [:]
        )
        return scanMultiSource(
            roots: [ArchiveRoot(brainDir: brainDir, rootDir: rootDir, source: .desktop)],
            cacheURL: cacheURL,
            pricingSource: pricingSource,
            liveSessions: []
        )
    }

    static func scanMultiSource(
        roots: [ArchiveRoot] = defaultArchiveRoots(),
        cacheURL: URL = AppSupport().usageCacheURL,
        support: AppSupport = AppSupport(),
        modelCatalog: [String: ModelCatalogEntry] = [:],
        liveSessions: [SessionSummary] = []
    ) -> UsageHistorySnapshot {
        let pricingSource = PricingCatalog.ResolvedPricingSource.load(
            customPricingURL: support.customPricingURL,
            syncedCatalogURL: support.syncedPricingCatalogURL,
            bundledCatalogURL: PricingCatalog.defaultBundledCatalogURL(),
            modelCatalog: modelCatalog
        )
        return scanMultiSource(
            roots: roots,
            cacheURL: cacheURL,
            pricingSource: pricingSource,
            liveSessions: liveSessions
        )
    }

    static func scanMultiSource(
        roots: [ArchiveRoot],
        cacheURL: URL,
        pricingSource: PricingCatalog.ResolvedPricingSource,
        liveSessions: [SessionSummary]
    ) -> UsageHistorySnapshot {
        let fm = FileManager.default
        var cache = loadCache(from: cacheURL)
        var cacheDirty = false

        var discoveredFiles: [String: DiscoveredFile] = [:]
        var desktopFilesCount = 0
        var cliFilesCount = 0
        var geminiCLIFilesCount = 0

        for root in roots {
            if let sessionDirs = try? fm.contentsOfDirectory(
                at: root.brainDir,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) {
                for dir in sessionDirs {
                    let cid = dir.lastPathComponent.lowercased()
                    let candidate1 = dir.appendingPathComponent(".system_generated/logs/transcript.jsonl")
                    let candidate2 = dir.appendingPathComponent("transcript.jsonl")
                    let targetURL: URL?
                    let relSub: String
                    if fm.fileExists(atPath: candidate1.path) {
                        targetURL = candidate1
                        relSub = ".system_generated/logs/transcript.jsonl"
                    } else if fm.fileExists(atPath: candidate2.path) {
                        targetURL = candidate2
                        relSub = "transcript.jsonl"
                    } else {
                        targetURL = nil
                        relSub = ""
                    }
                    guard let url = targetURL else { continue }
                    let cacheKey = "\(root.source.rawValue)/\(dir.lastPathComponent)/\(relSub)"
                    discoveredFiles[cacheKey] = DiscoveredFile(
                        url: url,
                        cascadeId: cid,
                        source: root.source,
                        kind: .jsonlTranscript
                    )
                    switch root.source {
                    case .desktop: desktopFilesCount += 1
                    case .cli: cliFilesCount += 1
                    case .geminiCLI: geminiCLIFilesCount += 1
                    }
                }
            }

            if root.source == .geminiCLI {
                let tmpDir = root.rootDir.appendingPathComponent("tmp", isDirectory: true)
                if let projectDirs = try? fm.contentsOfDirectory(
                    at: tmpDir,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles]
                ) {
                    for projDir in projectDirs {
                        let chatsDir = projDir.appendingPathComponent("chats", isDirectory: true)
                        guard let chatFiles = try? fm.contentsOfDirectory(
                            at: chatsDir,
                            includingPropertiesForKeys: nil,
                            options: [.skipsHiddenFiles]
                        ) else {
                            continue
                        }
                        for file in chatFiles where file.lastPathComponent.hasPrefix("session-") && file.pathExtension == "json" {
                            let cid = file.deletingPathExtension().lastPathComponent.lowercased()
                            let cacheKey = "\(root.source.rawValue)/tmp/\(projDir.lastPathComponent)/\(file.lastPathComponent)"
                            discoveredFiles[cacheKey] = DiscoveredFile(
                                url: file,
                                cascadeId: cid,
                                source: .geminiCLI,
                                kind: .geminiCLISessionJSON
                            )
                            geminiCLIFilesCount += 1
                        }
                    }
                }
            }
        }

        for existingKey in Array(cache.files.keys) where discoveredFiles[existingKey] == nil {
            cache.files.removeValue(forKey: existingKey)
            cacheDirty = true
        }

        let localDayFormatter = makeLocalDayFormatter()
        let isoFractional = ISO8601DateFormatter()
        isoFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoBasic = ISO8601DateFormatter()
        isoBasic.formatOptions = [.withInternetDateTime]

        for (cacheKey, info) in discoveredFiles {
            guard let attrs = try? fm.attributesOfItem(atPath: info.url.path) else { continue }
            let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            let mtime = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0

            if let cached = cache.files[cacheKey],
               cached.fileSize == size,
               abs(cached.mtimeSeconds - mtime) < 0.001 {
                continue
            }

            let rows: [CachedAggregateRow]
            switch info.kind {
            case .jsonlTranscript:
                rows = parseTranscriptFile(
                    url: info.url,
                    cascadeId: info.cascadeId,
                    clientSource: info.source,
                    localDayFormatter: localDayFormatter,
                    isoFractional: isoFractional,
                    isoBasic: isoBasic
                )
            case .geminiCLISessionJSON:
                rows = parseGeminiCLISessionFile(
                    url: info.url,
                    fallbackCascadeId: info.cascadeId,
                    localDayFormatter: localDayFormatter,
                    isoFractional: isoFractional,
                    isoBasic: isoBasic
                )
            }
            cache.files[cacheKey] = CachedTranscriptFile(
                fileSize: size,
                mtimeSeconds: mtime,
                rows: rows
            )
            cacheDirty = true
        }

        if cacheDirty {
            saveCache(cache, to: cacheURL)
        }

        let indexMeta = LocalSessionIndexReader.loadMetadata(
            roots: roots.filter { $0.source != .geminiCLI }.map { ($0.rootDir, $0.source) }
        )

        return aggregate(
            cache: cache,
            scannedFilesCount: discoveredFiles.count,
            desktopArchiveCount: desktopFilesCount,
            cliArchiveCount: cliFilesCount,
            geminiCLIArchiveCount: geminiCLIFilesCount,
            pricingSource: pricingSource,
            indexMeta: indexMeta,
            liveSessions: liveSessions
        )
    }

    private static let plannerMarker = Data("PLANNER_RESPONSE".utf8)

    private static func parseTranscriptFile(
        url: URL,
        cascadeId: String,
        clientSource: UsageClientSource,
        localDayFormatter: DateFormatter,
        isoFractional: ISO8601DateFormatter,
        isoBasic: ISO8601DateFormatter
    ) -> [CachedAggregateRow] {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
            return []
        }

        let decoder = JSONDecoder()
        let cal = Calendar.current
        var seenKeys = Set<String>()
        var grouped: [String: CachedAggregateRow] = [:]

        for var rawLine in data.split(separator: 0x0A, omittingEmptySubsequences: true) {
            while let last = rawLine.last, last == 0x0D || last == 0x20 || last == 0x09 {
                rawLine = rawLine.dropLast()
            }
            while let first = rawLine.first, first == 0x20 || first == 0x09 {
                rawLine = rawLine.dropFirst()
            }
            guard !rawLine.isEmpty,
                  rawLine.range(of: plannerMarker) != nil else {
                continue
            }

            let lineData = Data(rawLine)
            let decodedEntry: TranscriptLineDTO?
            if let direct = try? decoder.decode(TranscriptLineDTO.self, from: lineData) {
                decodedEntry = direct
            } else {
                let sanitized = String(decoding: lineData, as: UTF8.self)
                decodedEntry = sanitized.data(using: .utf8).flatMap { try? decoder.decode(TranscriptLineDTO.self, from: $0) }
            }
            guard let entry = decodedEntry, entry.type == "PLANNER_RESPONSE" else {
                continue
            }

            let inp = max(0, entry.inputTokens?.value ?? 0)
            let cacheRead = max(0, entry.cacheReadTokens?.value ?? 0)
            let out = max(0, entry.outputTokens?.value ?? 0)
            let toolNames = AnyJSONValue.extractToolNames(from: entry.toolCalls)
            if inp == 0 && cacheRead == 0 && out == 0 {
                continue
            }

            let stepPart = entry.stepIndex?.value ?? -1
            let createdStr = entry.createdAt ?? ""
            let dedupKey = "\(stepPart)|\(createdStr)|\(inp)|\(cacheRead)|\(out)"
            if seenKeys.contains(dedupKey) {
                continue
            }
            seenKeys.insert(dedupKey)

            let parsedTime = resolveTimestampAndDateKey(
                from: createdStr,
                calendar: cal,
                localDayFormatter: localDayFormatter,
                isoFractional: isoFractional,
                isoBasic: isoBasic
            )

            let rawModel = (entry.model ?? "gemini-3.8-flash").trimmingCharacters(in: .whitespacesAndNewlines)
            let modelToken = rawModel.isEmpty ? "gemini-3.8-flash" : rawModel
            let isOver200k = (inp + cacheRead) > 200_000
            let aggKey = "\(parsedTime.dateKey)|\(parsedTime.hourOfDay)|\(modelToken)|\(isOver200k ? 1 : 0)"
            accumulateGroupedRow(
                &grouped,
                key: aggKey,
                cascadeId: cascadeId,
                clientSource: clientSource,
                dateKey: parsedTime.dateKey,
                hourOfDay: parsedTime.hourOfDay,
                epoch: parsedTime.epoch,
                modelKey: modelToken,
                isOver200k: isOver200k,
                inputTokens: inp,
                cacheReadTokens: cacheRead,
                outputTokens: out,
                requestCount: 1,
                toolNames: toolNames
            )
        }

        return Array(grouped.values)
    }

    private static func parseGeminiCLISessionFile(
        url: URL,
        fallbackCascadeId: String,
        localDayFormatter: DateFormatter,
        isoFractional: ISO8601DateFormatter,
        isoBasic: ISO8601DateFormatter
    ) -> [CachedAggregateRow] {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              let session = try? JSONDecoder().decode(GeminiCLISessionDTO.self, from: data),
              let messages = session.messages,
              !messages.isEmpty else {
            return []
        }

        let cidRaw = (session.sessionId ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cascadeId = cidRaw.isEmpty ? fallbackCascadeId : cidRaw
        let cal = Calendar.current
        var seenKeys = Set<String>()
        var grouped: [String: CachedAggregateRow] = [:]

        for (idx, msg) in messages.enumerated() {
            let tok = msg.tokens
            let rawIn = max(0, tok?.input?.value ?? tok?.inputTokens?.value ?? 0)
            let rawCache = max(0, tok?.cached?.value ?? tok?.cacheReadTokens?.value ?? 0)
            let rawOut = max(0, tok?.output?.value ?? tok?.outputTokens?.value ?? 0)
            let rawThoughts = max(0, tok?.thoughts?.value ?? 0)
            let rawTool = max(0, tok?.tool?.value ?? 0)
            let rawTotal = tok?.total?.value

            let inp: Int
            let out: Int
            if let total = rawTotal, total > 0, (rawIn + rawOut + rawThoughts + rawTool) == total {
                inp = (rawCache > 0 && rawIn >= rawCache) ? (rawIn - rawCache) : rawIn
                out = rawOut + rawThoughts
            } else {
                inp = rawIn
                out = rawOut > 0 ? rawOut : rawThoughts
            }
            let cacheRead = rawCache
            let toolNames = AnyJSONValue.extractToolNames(from: msg.toolCalls)

            let hasTokens = inp > 0 || cacheRead > 0 || out > 0
            guard hasTokens || !toolNames.isEmpty else { continue }

            let tsStr = msg.timestamp ?? ""
            let msgId = msg.id ?? String(idx)
            let dedupKey = "\(msgId)|\(tsStr)|\(inp)|\(cacheRead)|\(out)"
            if seenKeys.contains(dedupKey) {
                continue
            }
            seenKeys.insert(dedupKey)

            let parsedTime = resolveTimestampAndDateKey(
                from: tsStr,
                calendar: cal,
                localDayFormatter: localDayFormatter,
                isoFractional: isoFractional,
                isoBasic: isoBasic
            )

            let rawModel = (msg.model ?? "gemini-2.5-pro").trimmingCharacters(in: .whitespacesAndNewlines)
            let modelToken = rawModel.isEmpty ? "gemini-2.5-pro" : rawModel
            let isOver200k = (inp + cacheRead) > 200_000
            let aggKey = "\(parsedTime.dateKey)|\(parsedTime.hourOfDay)|\(modelToken)|\(isOver200k ? 1 : 0)"
            accumulateGroupedRow(
                &grouped,
                key: aggKey,
                cascadeId: cascadeId,
                clientSource: .geminiCLI,
                dateKey: parsedTime.dateKey,
                hourOfDay: parsedTime.hourOfDay,
                epoch: parsedTime.epoch,
                modelKey: modelToken,
                isOver200k: isOver200k,
                inputTokens: inp,
                cacheReadTokens: cacheRead,
                outputTokens: out,
                requestCount: hasTokens ? 1 : 0,
                toolNames: toolNames
            )
        }

        return Array(grouped.values)
    }

    private static func resolveTimestampAndDateKey(
        from raw: String,
        calendar: Calendar,
        localDayFormatter: DateFormatter,
        isoFractional: ISO8601DateFormatter,
        isoBasic: ISO8601DateFormatter
    ) -> (dateKey: String, hourOfDay: Int, epoch: Double) {
        if let dt = isoFractional.date(from: raw) ?? isoBasic.date(from: raw) {
            return (
                dateKey: localDayFormatter.string(from: dt),
                hourOfDay: max(0, min(23, calendar.component(.hour, from: dt))),
                epoch: dt.timeIntervalSince1970
            )
        }
        if raw.count >= 10 {
            return (dateKey: String(raw.prefix(10)), hourOfDay: 0, epoch: 0)
        }
        return (dateKey: localDayFormatter.string(from: Date()), hourOfDay: 0, epoch: 0)
    }

    private static func accumulateGroupedRow(
        _ grouped: inout [String: CachedAggregateRow],
        key: String,
        cascadeId: String,
        clientSource: UsageClientSource,
        dateKey: String,
        hourOfDay: Int,
        epoch: Double,
        modelKey: String,
        isOver200k: Bool,
        inputTokens: Int,
        cacheReadTokens: Int,
        outputTokens: Int,
        requestCount: Int,
        toolNames: [String]
    ) {
        if var existing = grouped[key] {
            existing.inputTokens += inputTokens
            existing.cacheReadTokens += cacheReadTokens
            existing.outputTokens += outputTokens
            existing.requestCount += requestCount
            if epoch > 0 {
                existing.minTimestampEpoch = existing.minTimestampEpoch > 0
                    ? min(existing.minTimestampEpoch, epoch)
                    : epoch
                existing.maxTimestampEpoch = max(existing.maxTimestampEpoch, epoch)
            }
            for tool in toolNames {
                existing.toolCalls[tool, default: 0] += 1
            }
            grouped[key] = existing
        } else {
            var tools: [String: Int] = [:]
            for tool in toolNames {
                tools[tool, default: 0] += 1
            }
            grouped[key] = CachedAggregateRow(
                cascadeId: cascadeId,
                clientSource: clientSource,
                dateKey: dateKey,
                hourOfDay: hourOfDay,
                minTimestampEpoch: epoch,
                maxTimestampEpoch: epoch,
                modelKey: modelKey,
                isOver200k: isOver200k,
                inputTokens: inputTokens,
                cacheReadTokens: cacheReadTokens,
                outputTokens: outputTokens,
                requestCount: requestCount,
                toolCalls: tools
            )
        }
    }

    private static func aggregate(
        cache: TranscriptUsageCache,
        scannedFilesCount: Int,
        desktopArchiveCount: Int,
        cliArchiveCount: Int,
        geminiCLIArchiveCount: Int,
        pricingSource: PricingCatalog.ResolvedPricingSource,
        indexMeta: [String: LocalSessionMetadata],
        liveSessions: [SessionSummary]
    ) -> UsageHistorySnapshot {
        var liveMap: [String: SessionSummary] = [:]
        for s in liveSessions {
            liveMap[s.id.lowercased()] = s
        }

        let unassignedDisplay = L10n.t(
            zhHans: "未绑定工作区",
            zhHant: "未綁定工作區",
            en: "Unassigned Workspace",
            ru: "Без проекта",
            L10n.current
        )

        var snapshotRows: [UsageSnapshotRow] = []
        for cached in cache.files.values {
            for row in cached.rows {
                let perReqPrompt = (row.inputTokens + row.cacheReadTokens) / max(1, row.requestCount)
                let breakdown = PricingCatalog.estimateCostBreakdownUSD(
                    model: row.modelKey,
                    inputTokens: row.inputTokens,
                    cacheReadTokens: row.cacheReadTokens,
                    outputTokens: row.outputTokens,
                    dateKey: row.dateKey,
                    source: pricingSource,
                    promptTokensForTier: perReqPrompt
                )

                let normModelKey = PricingCatalog.normalizeModelKey(row.modelKey, source: pricingSource)
                let modelDisplay = PricingCatalog.displayName(for: normModelKey, source: pricingSource)

                let cidLower = row.cascadeId.lowercased()
                let scopedMeta = indexMeta[LocalSessionIndexReader.metadataKey(cid: cidLower, source: row.clientSource)] ?? indexMeta[cidLower]
                let liveMeta = liveMap[cidLower]

                let sessionTitle: String = {
                    if let t = scopedMeta?.title, !t.isEmpty { return t }
                    if let t = liveMeta?.title, !t.isEmpty { return t }
                    return String(cidLower.prefix(8))
                }()
                let projectName: String? = {
                    if let w = scopedMeta?.workspaceName, !w.isEmpty { return w }
                    if let w = liveMeta?.workspaceName, !w.isEmpty { return w }
                    return nil
                }()
                let projectKey = projectName ?? "__unassigned__"
                let projectDisplay = projectName ?? unassignedDisplay

                snapshotRows.append(UsageSnapshotRow(
                    cascadeId: cidLower,
                    clientSource: row.clientSource,
                    dateKey: row.dateKey,
                    hourOfDay: row.hourOfDay,
                    minTimestampEpoch: row.minTimestampEpoch,
                    maxTimestampEpoch: row.maxTimestampEpoch,
                    modelKey: normModelKey,
                    modelDisplayName: modelDisplay,
                    projectKey: projectKey,
                    projectDisplayName: projectDisplay,
                    sessionTitle: sessionTitle,
                    isOver200k: row.isOver200k,
                    inputTokens: row.inputTokens,
                    cacheReadTokens: row.cacheReadTokens,
                    outputTokens: row.outputTokens,
                    requestCount: row.requestCount,
                    estimatedCostUSD: breakdown.costUSD,
                    cacheSavingsUSD: breakdown.cacheSavingsUSD,
                    over200kPremiumUSD: row.isOver200k ? breakdown.over200kPremiumUSD : 0.0,
                    toolCalls: row.toolCalls
                ))
            }
        }

        return UsageHistorySnapshot.build(
            from: snapshotRows,
            scannedFilesCount: scannedFilesCount,
            desktopArchiveCount: desktopArchiveCount,
            cliArchiveCount: cliArchiveCount,
            geminiCLIArchiveCount: geminiCLIArchiveCount,
            scannedAt: Date()
        )
    }

    private static func makeLocalDayFormatter() -> DateFormatter {
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = .current
        df.dateFormat = "yyyy-MM-dd"
        return df
    }

    private static func loadCache(from url: URL) -> TranscriptUsageCache {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(TranscriptUsageCache.self, from: data),
              decoded.version == TranscriptUsageCache.currentVersion else {
            return TranscriptUsageCache()
        }
        return decoded
    }

    private static func saveCache(_ cache: TranscriptUsageCache, to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(cache) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
