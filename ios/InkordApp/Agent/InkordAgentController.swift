import Combine
import EventKit
import Foundation
import Security
import SwiftUI
import UIKit

// MARK: - Agent Runtime Controller (SSE Streaming + Reasoning + Web Search)

@MainActor
final class InkordAgentController: ObservableObject {
    @Published var conversations: [AgentConversation] = []
    @Published var activeConversationId: String = ""
    @Published var messages: [AgentChatMessage] = []
    @Published var settings: AgentSettings = AgentSettings()
    @Published var isRunning: Bool = false
    @Published var statusLine: String = ""
    @Published var pendingApproval: PendingToolApproval?
    @Published var hasConfiguredKey: Bool = false
    @Published var streamingMessageId: String? = nil
    @Published var streamScrollTick: Int = 0
    @Published var quotaSnapshot: AgentQuotaSnapshot = AgentQuotaSnapshot()
    @Published var isRefreshingQuota: Bool = false
    @Published var todayPromptTokens: Int = 0
    @Published var todayCompletionTokens: Int = 0
    @Published var todayRequestCount: Int = 0

    var todayTotalTokens: Int { todayPromptTokens + todayCompletionTokens }

    private weak var engine: InkordEngine?
    private let eventStore = EKEventStore()
    private let session: URLSession
    private var approvalContinuation: CheckedContinuation<Bool, Never>?
    private var activeTask: Task<Void, Never>?
    private var pendingTurnImageData: Data? = nil
    /// Keeps the latest user-attached image in this conversation so image tools work across turns even on text-only models.
    var latestAttachedImageData: Data? = nil

    private var settingsURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("inkord-agent-settings-v1.json")
    }

    private var sessionsURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("inkord-agent-sessions-v2.json")
    }

    private var legacyChatURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("inkord-agent-chat-v1.json")
    }

    var activeConversationTitle: String {
        conversations.first(where: { $0.id == activeConversationId })?.title ?? "新对话"
    }

    /// Effective thinking level for the active chat (per-session override -> global default, modeled after OpenMinis).
    var activeThinkingLevel: ThinkingLevel {
        if let conv = conversations.first(where: { $0.id == activeConversationId }),
           let sessionLevel = conv.thinkingLevel {
            return sessionLevel
        }
        return settings.defaultThinkingLevel
    }

    /// Human-readable description of how the current provider/model executes the selected thinking level.
    var activeThinkingWireSummary: String {
        let endpoint = settings.provider == .customOpenAI ? settings.customBaseURL : settings.provider.defaultEndpoint
        let modelName = settings.model.isEmpty ? settings.provider.defaultModel : settings.model
        let rejected = ThinkingRejectionCache.shared.isRejected(endpoint: endpoint, model: modelName)
        let res = ThinkingWireResolver.resolve(
            level: activeThinkingLevel,
            provider: settings.provider,
            endpointURL: endpoint,
            modelId: modelName,
            forceOmitWireParams: rejected
        )
        return res.summaryLabel
    }

    func setActiveThinkingLevel(_ level: ThinkingLevel) {
        if let idx = conversations.firstIndex(where: { $0.id == activeConversationId }) {
            conversations[idx].thinkingLevel = level
            persistConversations()
        }
        objectWillChange.send()
    }

    init(engine: InkordEngine) {
        self.engine = engine
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 60
        cfg.timeoutIntervalForResource = 180
        self.session = URLSession(configuration: cfg)
        loadPersisted()
        loadTodayQuotaStats()
        refreshKeyStatus()
        NotificationCenter.default.addObserver(forName: .inkordAgentConfigDidChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let u = self.settingsURL, let d = try? Data(contentsOf: u),
                   let s = try? JSONDecoder().decode(AgentSettings.self, from: d) {
                    self.settings = s
                }
                self.refreshKeyStatus()
            }
        }
    }

    func refreshKeyStatus() {
        hasConfiguredKey = !KeychainAgentKeyStore.load().isEmpty
    }

    /// Lossless chronological merge of legacy multi-conversation arrays into one continuous Main Stream.
    static func mergeConversationsIntoSingleStream(
        _ loaded: [AgentConversation]
    ) -> (conversation: AgentConversation, archivedSummaries: [(topic: String, summary: String, day: String)]) {
        let now = Date().timeIntervalSince1970
        let nonEmpty = loaded.filter { !$0.messages.isEmpty || !($0.compactedSummary ?? "").isEmpty }
        guard !nonEmpty.isEmpty else {
            let first = loaded.first
            return (
                AgentConversation(
                    id: "main_stream",
                    title: "小墨主线",
                    messages: [],
                    createdAt: first?.createdAt ?? now,
                    updatedAt: first?.updatedAt ?? now,
                    thinkingLevel: first?.thinkingLevel
                ),
                []
            )
        }
        if loaded.count == 1, let only = loaded.first, only.id == "main_stream" {
            return (only, [])
        }
        let ordered = nonEmpty.sorted { a, b in
            let ta = a.messages.first?.createdAt ?? a.createdAt
            let tb = b.messages.first?.createdAt ?? b.createdAt
            return ta < tb
        }
        var merged: [AgentChatMessage] = []
        var archived: [(topic: String, summary: String, day: String)] = []
        for (idx, conv) in ordered.enumerated() {
            if let sum = conv.compactedSummary?.trimmingCharacters(in: .whitespacesAndNewlines), !sum.isEmpty {
                let ts = conv.messages.first?.createdAt ?? conv.updatedAt
                archived.append((
                    topic: conv.title.isEmpty ? "历史话题" : conv.title,
                    summary: sum,
                    day: InkordFmt.todayString(Date(timeIntervalSince1970: ts))
                ))
            }
            guard !conv.messages.isEmpty else { continue }
            if idx > 0 && !merged.isEmpty && merged.last?.role != "divider" {
                let divTs = conv.messages.first?.createdAt ?? conv.createdAt
                let label = (conv.title.isEmpty || conv.title == "新对话") ? "历史话题" : conv.title
                merged.append(AgentChatMessage(
                    id: "div_merge_\(conv.id.prefix(8))",
                    role: "divider",
                    text: "归并话题 · \(label)",
                    reasoning: nil,
                    toolTraces: [],
                    createdAt: max(0, divTs - 0.1)
                ))
            }
            merged.append(contentsOf: conv.messages)
        }
        let keepMsgs = Array(merged.suffix(400))
        let latestConv = ordered.last
        let created = keepMsgs.first?.createdAt ?? ordered.first?.createdAt ?? now
        let updated = keepMsgs.last?.createdAt ?? latestConv?.updatedAt ?? now
        let unified = AgentConversation(
            id: "main_stream",
            title: "小墨主线",
            messages: keepMsgs,
            createdAt: created,
            updatedAt: updated,
            thinkingLevel: latestConv?.thinkingLevel,
            compactedSummary: nil,
            compactedBeforeCount: max(0, keepMsgs.count - 20),
            lastPromptTokens: nil
        )
        return (unified, archived)
    }

    func loadPersisted() {
        if let u = settingsURL, let d = try? Data(contentsOf: u),
           let s = try? JSONDecoder().decode(AgentSettings.self, from: d) {
            settings = s
        }
        if let u = sessionsURL, let d = try? Data(contentsOf: u),
           let loaded = try? JSONDecoder().decode([AgentConversation].self, from: d), !loaded.isEmpty {
            let needsMerge = loaded.count > 1 || loaded.first?.id != "main_stream"
            let result = Self.mergeConversationsIntoSingleStream(loaded)
            conversations = [result.conversation]
            activeConversationId = result.conversation.id
            messages = result.conversation.messages
            if needsMerge {
                for arc in result.archivedSummaries {
                    AgentEpisodeStore.shared.add(AgentEpisodeCard(day: arc.day, topic: arc.topic, summary: arc.summary))
                }
                persistConversations()
            }
            return
        }
        // Migrate legacy single-conversation history cleanly into main_stream
        let now = Date().timeIntervalSince1970
        var legacyMsgs: [AgentChatMessage] = []
        if let u = legacyChatURL, let d = try? Data(contentsOf: u),
           let m = try? JSONDecoder().decode([AgentChatMessage].self, from: d) {
            legacyMsgs = m
        }
        let initial = AgentConversation(id: "main_stream", title: "小墨主线", messages: Array(legacyMsgs.suffix(400)), createdAt: now, updatedAt: now)
        conversations = [initial]
        activeConversationId = initial.id
        messages = initial.messages
    }

    private static func inferTitle(from text: String) -> String {
        let single = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !single.isEmpty else { return "新对话" }
        return String(single.prefix(18))
    }

    func saveSettings() {
        guard let u = settingsURL, let d = try? JSONEncoder().encode(settings) else { return }
        try? d.write(to: u, options: .atomic)
        refreshKeyStatus()
    }

    private func syncActiveConversationAndSave() {
        let now = Date().timeIntervalSince1970
        let trimmedMsgs = Array(messages.suffix(400))
        if let idx = conversations.firstIndex(where: { $0.id == activeConversationId }) {
            let overflow = max(0, messages.count - trimmedMsgs.count)
            conversations[idx].messages = trimmedMsgs
            conversations[idx].updatedAt = now
            if overflow > 0, let prev = conversations[idx].compactedBeforeCount {
                conversations[idx].compactedBeforeCount = max(0, prev - overflow)
            }
        } else {
            let conv = AgentConversation(id: "main_stream", title: "小墨主线", messages: trimmedMsgs, createdAt: now, updatedAt: now)
            conversations = [conv]
            activeConversationId = conv.id
        }
        persistConversations()
    }

    private func persistConversations() {
        guard let u = sessionsURL else { return }
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let d = try? JSONEncoder().encode(Array(conversations.prefix(1))) else { return }
        try? d.write(to: u, options: .atomic)
    }

    /// Inserts a topic divider into the single continuous stream and archives prior working turns into an L2 Episode Card.
    func startNewTopic(label: String? = nil) {
        stopRunning()
        guard let idx = conversations.firstIndex(where: { $0.id == activeConversationId }) else { return }
        if messages.isEmpty || messages.last?.role == "divider" {
            engine?.showToast("当前已是全新话题起点")
            return
        }
        let startFrom = min(messages.count, max(0, conversations[idx].compactedBeforeCount ?? 0))
        let unarchived = messages[startFrom...].filter { $0.role != "divider" && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let now = Date().timeIntervalSince1970
        let hm = InkordFmt.hmString(Date(timeIntervalSince1970: now))
        let divText = label?.isEmpty == false ? label! : "新话题 · \(hm)"
        messages.append(AgentChatMessage(
            id: "div_\(UUID().uuidString.prefix(8))",
            role: "divider",
            text: divText,
            reasoning: nil,
            toolTraces: [],
            createdAt: now
        ))
        conversations[idx].compactedSummary = nil
        conversations[idx].compactedBeforeCount = messages.count
        conversations[idx].lastPromptTokens = nil
        latestAttachedImageData = nil
        syncActiveConversationAndSave()
        engine?.showToast("已开启新话题，之前内容自动沉淀至小墨纪要")

        if unarchived.count >= 2 {
            let captured = Array(unarchived)
            Task { [weak self] in
                await self?.archiveSliceIntoEpisode(captured)
            }
        }
    }

    @discardableResult
    func createNewConversation(title: String = "新话题") -> AgentConversation {
        startNewTopic(label: title == "新对话" ? nil : title)
        return conversations.first ?? AgentConversation(id: "main_stream", title: "小墨主线", messages: messages, createdAt: Date().timeIntervalSince1970, updatedAt: Date().timeIntervalSince1970)
    }

    func selectConversation(id: String) {
        guard id != activeConversationId,
              let target = conversations.first(where: { $0.id == id }) else { return }
        stopRunning()
        activeConversationId = target.id
        messages = target.messages
        latestAttachedImageData = nil
    }

    func renameConversation(id: String, title: String) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let idx = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[idx].title = String(clean.prefix(32))
        persistConversations()
    }

    func deleteConversation(id: String) {
        if id == activeConversationId {
            stopRunning()
        }
        conversations.removeAll { $0.id == id }
        if conversations.isEmpty {
            let now = Date().timeIntervalSince1970
            let fresh = AgentConversation(id: UUID().uuidString, title: "新对话", messages: [], createdAt: now, updatedAt: now)
            conversations = [fresh]
            activeConversationId = fresh.id
            messages = []
        } else if !conversations.contains(where: { $0.id == activeConversationId }) {
            activeConversationId = conversations[0].id
            messages = conversations[0].messages
        }
        persistConversations()
    }

    func clearConversation() {
        createNewConversation()
    }

    // MARK: - Context Window Usage & Automatic/Manual Compaction (/compact)

    var activeCompactedSummary: String? {
        conversations.first(where: { $0.id == activeConversationId })?.compactedSummary
    }

    var activeCompactedBeforeCount: Int {
        conversations.first(where: { $0.id == activeConversationId })?.compactedBeforeCount ?? 0
    }

    var currentContextUsage: ContextUsageSnapshot {
        let conv = conversations.first(where: { $0.id == activeConversationId })
        let startIdx = min(messages.count, max(0, conv?.compactedBeforeCount ?? 0))
        let activeSlice = Array(messages[startIdx...])
        let modelName = settings.model.isEmpty ? settings.provider.defaultModel : settings.model
        return ContextWindowBudget.estimateConversation(
            systemPrompt: buildSystemPrompt(),
            compactedSummary: conv?.compactedSummary,
            activeMessages: activeSlice,
            measuredPromptTokens: conv?.lastPromptTokens,
            model: modelName,
            provider: settings.provider
        )
    }

    func recordMeasuredPromptTokens(_ tokens: Int) {
        guard tokens > 0, let idx = conversations.firstIndex(where: { $0.id == activeConversationId }) else { return }
        conversations[idx].lastPromptTokens = tokens
        persistConversations()
    }

    // MARK: - AI API Quota Balance & Daily Token Tracking

    private func loadTodayQuotaStats() {
        let today = InkordFmt.todayString()
        let savedDay = UserDefaults.standard.string(forKey: "inkord.agent.quota.day") ?? ""
        if savedDay == today {
            todayPromptTokens = UserDefaults.standard.integer(forKey: "inkord.agent.quota.prompt")
            todayCompletionTokens = UserDefaults.standard.integer(forKey: "inkord.agent.quota.completion")
            todayRequestCount = UserDefaults.standard.integer(forKey: "inkord.agent.quota.reqs")
        } else {
            todayPromptTokens = 0
            todayCompletionTokens = 0
            todayRequestCount = 0
            UserDefaults.standard.set(today, forKey: "inkord.agent.quota.day")
            UserDefaults.standard.set(0, forKey: "inkord.agent.quota.prompt")
            UserDefaults.standard.set(0, forKey: "inkord.agent.quota.completion")
            UserDefaults.standard.set(0, forKey: "inkord.agent.quota.reqs")
        }
    }

    func recordTurnTokenUsage(prompt: Int, completion: Int) {
        let today = InkordFmt.todayString()
        if UserDefaults.standard.string(forKey: "inkord.agent.quota.day") != today {
            todayPromptTokens = 0
            todayCompletionTokens = 0
            todayRequestCount = 0
            UserDefaults.standard.set(today, forKey: "inkord.agent.quota.day")
        }
        if prompt > 0 { todayPromptTokens += prompt }
        if completion > 0 { todayCompletionTokens += completion }
        todayRequestCount += 1
        UserDefaults.standard.set(todayPromptTokens, forKey: "inkord.agent.quota.prompt")
        UserDefaults.standard.set(todayCompletionTokens, forKey: "inkord.agent.quota.completion")
        UserDefaults.standard.set(todayRequestCount, forKey: "inkord.agent.quota.reqs")
    }

    func refreshQuotaBalance(silent: Bool = false) async {
        let apiKey = KeychainAgentKeyStore.load().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty else {
            quotaSnapshot = AgentQuotaSnapshot(
                hasBalance: false,
                detailLine: "尚未配置 API Key，前往全局设置配置后可实时查看额度",
                providerLabel: settings.provider.label,
                updatedAtLabel: InkordFmt.hmString()
            )
            return
        }
        if isRefreshingQuota { return }
        isRefreshingQuota = true
        defer { isRefreshingQuota = false }

        let endpointStr = settings.provider == .customOpenAI ? settings.customBaseURL : settings.provider.defaultEndpoint
        let host = URL(string: endpointStr)?.host?.lowercased() ?? ""
        let timeLabel = InkordFmt.hmString()
        let provLabel = settings.provider.label

        func fetchData(_ urlString: String) async -> Data? {
            guard let u = URL(string: urlString) else { return nil }
            var req = URLRequest(url: u)
            req.httpMethod = "GET"
            req.timeoutInterval = 10
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            guard let (data, resp) = try? await session.data(for: req),
                  let code = (resp as? HTTPURLResponse)?.statusCode,
                  (200...299).contains(code) else {
                return nil
            }
            return data
        }

        // 1. DeepSeek official /user/balance
        if settings.provider == .deepseekDirect || host.contains("deepseek.com") {
            if let d = await fetchData("https://api.deepseek.com/user/balance"),
               let parsed = AgentQuotaParser.parseDeepSeekBalance(d, providerLabel: provLabel, timeLabel: timeLabel) {
                quotaSnapshot = parsed
                return
            }
        }

        // 2. OpenRouter official /api/v1/credits -> fallback /api/v1/auth/key
        if host.contains("openrouter.ai") {
            if let d = await fetchData("https://openrouter.ai/api/v1/credits"),
               let parsed = AgentQuotaParser.parseOpenRouterCredits(d, providerLabel: "OpenRouter", timeLabel: timeLabel) {
                quotaSnapshot = parsed
                return
            }
            if let d = await fetchData("https://openrouter.ai/api/v1/auth/key"),
               let parsed = AgentQuotaParser.parseOpenRouterCredits(d, providerLabel: "OpenRouter", timeLabel: timeLabel) {
                quotaSnapshot = parsed
                return
            }
        }

        // 3. Custom OpenAI-compatible relay (DeepSeek-style /user/balance or OneAPI/NewAPI /v1/dashboard/billing/*)
        if settings.provider == .customOpenAI,
           let u = URL(string: endpointStr),
           let scheme = u.scheme, let h = u.host {
            let portSuffix = u.port.map { ":\($0)" } ?? ""
            let origin = "\(scheme)://\(h)\(portSuffix)"
            if let d = await fetchData("\(origin)/user/balance"),
               let parsed = AgentQuotaParser.parseDeepSeekBalance(d, providerLabel: h, timeLabel: timeLabel) {
                quotaSnapshot = parsed
                return
            }
            if let subData = await fetchData("\(origin)/v1/dashboard/billing/subscription") {
                let today = InkordFmt.todayString()
                let monthStart = String(today.prefix(8)) + "01"
                let usageData = await fetchData("\(origin)/v1/dashboard/billing/usage?start_date=\(monthStart)&end_date=\(today)")
                if let parsed = AgentQuotaParser.parseOneAPIBilling(subData: subData, usageData: usageData, providerLabel: h, timeLabel: timeLabel) {
                    quotaSnapshot = parsed
                    return
                }
            }
        }

        // 4. Graceful fallback for Gemini / providers without billing API
        quotaSnapshot = AgentQuotaSnapshot(
            hasBalance: false,
            detailLine: "该供应商接口不提供余额查询，已实时统计今日 Token 消耗",
            providerLabel: provLabel,
            updatedAtLabel: timeLabel
        )
        if !silent {
            engine?.showToast("已刷新额度（当前接口按今日 Token 用量统计）")
        }
    }

    func compactActiveConversation(manual: Bool) async {
        let convIdx = conversations.firstIndex(where: { $0.id == activeConversationId })
        let existingCount = convIdx.flatMap { conversations[$0].compactedBeforeCount } ?? 0
        let keepTail = 6
        let splitPoint = messages.count - keepTail
        guard splitPoint > existingCount else {
            if manual {
                engine?.showToast("当前对话较短（不足 \(keepTail + 2) 条），暂无需压缩")
            }
            return
        }

        let wasRunning = isRunning
        if manual {
            isRunning = true
            statusLine = "正在压缩早期对话上下文…"
        }
        defer {
            if manual && !wasRunning {
                isRunning = false
                statusLine = ""
            }
        }

        let prevSummary = convIdx.flatMap { conversations[$0].compactedSummary } ?? ""
        let sliceToCompact = messages[existingCount..<splitPoint]
        var transcript = ""
        if !prevSummary.isEmpty {
            transcript += "【之前的历史摘要】\n\(prevSummary)\n\n"
        }
        transcript += "【新增待压缩对话】\n"
        for m in sliceToCompact {
            let roleLabel = m.role == "user" ? "用户" : "助手"
            transcript += "\(roleLabel)：\(String(m.text.prefix(1200)))\n"
        }

        var summarized = ""
        let apiKey = KeychainAgentKeyStore.load()
        if !apiKey.isEmpty {
            let urlStr = settings.provider == .customOpenAI ? settings.customBaseURL : settings.provider.defaultEndpoint
            let modelName = settings.model.isEmpty ? settings.provider.defaultModel : settings.model
            if let url = URL(string: urlStr), url.scheme?.lowercased() == "https" {
                var req = URLRequest(url: url)
                req.httpMethod = "POST"
                req.timeoutInterval = 35
                req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                let body: [String: Any] = [
                    "model": modelName,
                    "messages": [
                        ["role": "system", "content": "请将以下对话历史浓缩为简洁的结构化中文摘要（不超过 500 字），务必保留关键结论、数字、文件路径、文档页码、用户明确决定的规则与未完成事项。不要寒暄。"],
                        ["role": "user", "content": String(transcript.prefix(18_000))]
                    ],
                    "stream": false
                ]
                req.httpBody = try? JSONSerialization.data(withJSONObject: body)
                if let (data, resp) = try? await session.data(for: req),
                   (resp as? HTTPURLResponse)?.statusCode == 200,
                   let decoded = try? JSONDecoder().decode(WireChatResponse.self, from: data),
                   let txt = decoded.choices?.first?.message?.content?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !txt.isEmpty {
                    summarized = AgentStreamHelpers.splitThinkTags(txt).answer
                }
            }
        }
        if summarized.isEmpty {
            let fallbackLines = sliceToCompact.prefix(10).map { m in
                "\(m.role == "user" ? "问" : "答")：\(String(m.text.replacingOccurrences(of: "\n", with: " ").prefix(90)))"
            }
            summarized = ([prevSummary].filter { !$0.isEmpty } + fallbackLines).joined(separator: "\n")
        }

        if let idx = conversations.firstIndex(where: { $0.id == activeConversationId }) {
            conversations[idx].compactedSummary = summarized
            conversations[idx].compactedBeforeCount = splitPoint
            conversations[idx].lastPromptTokens = nil
            persistConversations()
            let topic = sliceToCompact.first(where: { $0.role == "user" }).map { Self.inferTitle(from: $0.text) } ?? "对话纪要"
            AgentEpisodeStore.shared.add(AgentEpisodeCard(
                day: InkordFmt.todayString(),
                topic: topic,
                summary: String(summarized.prefix(360))
            ))
            engine?.showToast(manual ? "已将前 \(splitPoint) 条对话压缩并存入情景纪要" : "上下文超过 70%，已自动归档至情景纪要")
        }
    }

    private func archiveSliceIntoEpisode(_ slice: [AgentChatMessage]) async {
        guard !slice.isEmpty else { return }
        let fallbackTopic = slice.first(where: { $0.role == "user" }).map { Self.inferTitle(from: $0.text) } ?? "日常对话"
        let transcript = slice.suffix(16).map { m in
            "\(m.role == "user" ? "用户" : "小墨")：\(String(m.text.prefix(400)))"
        }.joined(separator: "\n")

        let apiKey = KeychainAgentKeyStore.load()
        if !apiKey.isEmpty {
            let urlStr = settings.provider == .customOpenAI ? settings.customBaseURL : settings.provider.defaultEndpoint
            let modelName = settings.model.isEmpty ? settings.provider.defaultModel : settings.model
            if let url = URL(string: urlStr), url.scheme?.lowercased() == "https" {
                var req = URLRequest(url: url)
                req.httpMethod = "POST"
                req.timeoutInterval = 25
                req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                let body: [String: Any] = [
                    "model": modelName,
                    "messages": [
                        ["role": "system", "content": "请将这段对话提炼为 JSON 对象（仅输出合法 JSON，不要 markdown 代码块）：{\"topic\":\"不超过14字主题\",\"summary\":\"不超过120字核心摘要\",\"decisions\":[\"最多3条结论或决定\"],\"openTodos\":[\"最多3条未完事项\"]}"],
                        ["role": "user", "content": String(transcript.prefix(8000))]
                    ],
                    "stream": false
                ]
                req.httpBody = try? JSONSerialization.data(withJSONObject: body)
                if let (data, resp) = try? await session.data(for: req),
                   (resp as? HTTPURLResponse)?.statusCode == 200,
                   let decoded = try? JSONDecoder().decode(WireChatResponse.self, from: data),
                   let raw = decoded.choices?.first?.message?.content {
                    let clean = AgentStreamHelpers.splitThinkTags(raw).answer
                    if let sIdx = clean.firstIndex(of: "{"), let eIdx = clean.lastIndex(of: "}"), sIdx <= eIdx,
                       let jsonData = String(clean[sIdx...eIdx]).data(using: .utf8),
                       let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] {
                        let topic = (obj["topic"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                        let summary = (obj["summary"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                        let decisions = (obj["decisions"] as? [String]) ?? []
                        let todos = (obj["openTodos"] as? [String]) ?? []
                        if let summary, !summary.isEmpty {
                            AgentEpisodeStore.shared.add(AgentEpisodeCard(
                                day: InkordFmt.todayString(),
                                topic: (topic?.isEmpty == false ? topic! : fallbackTopic),
                                summary: String(summary.prefix(240)),
                                decisions: Array(decisions.prefix(3)),
                                openTodos: Array(todos.prefix(3))
                            ))
                            return
                        }
                    }
                }
            }
        }
        let fallbackSummary = slice.prefix(4).map { m in
            "\(m.role == "user" ? "问" : "答")：\(String(m.text.replacingOccurrences(of: "\n", with: " ").prefix(56)))"
        }.joined(separator: "；")
        AgentEpisodeStore.shared.add(AgentEpisodeCard(
            day: InkordFmt.todayString(),
            topic: fallbackTopic,
            summary: String(fallbackSummary.prefix(240))
        ))
    }

    private func extractMemoriesInBackground(userText: String, assistantText: String, assistantMsgId: String) async {
        let cleanUser = userText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanUser.count >= 8, !cleanUser.hasPrefix("/") else { return }
        let apiKey = KeychainAgentKeyStore.load()
        guard !apiKey.isEmpty else { return }
        let urlStr = settings.provider == .customOpenAI ? settings.customBaseURL : settings.provider.defaultEndpoint
        let modelName = settings.model.isEmpty ? settings.provider.defaultModel : settings.model
        guard let url = URL(string: urlStr), url.scheme?.lowercased() == "https" else { return }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 22
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let sys = """
        你是私人助理的后台记忆抽取器。仅当用户明确透露了长期有效的个人档案、偏好、正在推进的项目、重要人际信息或明确工作规则时，提取 0~2 条极简记忆。
        临时寒暄、一次性查询、单次任务指令必须返回空数组 []。
        严格只输出 JSON 数组，不要解释或代码块：[{"category":"档案|偏好|项目|人际|规则","content":"一句话事实","replaces":"可选旧偏好关键词"}]
        """
        let userTurn = "用户：\(String(cleanUser.prefix(1200)))\n小墨：\(String(assistantText.prefix(800)))"
        let body: [String: Any] = [
            "model": modelName,
            "messages": [
                ["role": "system", "content": sys],
                ["role": "user", "content": userTurn]
            ],
            "temperature": 0.1,
            "stream": false
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (data, resp) = try? await session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let decoded = try? JSONDecoder().decode(WireChatResponse.self, from: data),
              let raw = decoded.choices?.first?.message?.content else { return }
        let clean = AgentStreamHelpers.splitThinkTags(raw).answer
        guard let sIdx = clean.firstIndex(of: "["), let eIdx = clean.lastIndex(of: "]"), sIdx <= eIdx,
              let arrData = String(clean[sIdx...eIdx]).data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: arrData) as? [[String: Any]] else { return }

        var savedLabels: [String] = []
        for entry in arr.prefix(2) {
            guard let content = (entry["content"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  content.count >= 4 else { continue }
            let cat = (entry["category"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "偏好"
            let rep = (entry["replaces"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let item = AgentMemoryStore.shared.upsert(category: cat, content: content, source: "auto", replaces: rep) {
                savedLabels.append("[\(item.category)] \(String(item.content.prefix(28)))")
            }
        }
        if !savedLabels.isEmpty, let msgIdx = messages.firstIndex(where: { $0.id == assistantMsgId }) {
            let existing = messages[msgIdx].learnedMemories ?? []
            messages[msgIdx].learnedMemories = Array(NSOrderedSet(array: existing + savedLabels)) as? [String] ?? savedLabels
            syncActiveConversationAndSave()
        }
    }

    func stopRunning() {
        activeTask?.cancel()
        activeTask = nil
        if let cont = approvalContinuation {
            approvalContinuation = nil
            pendingApproval = nil
            cont.resume(returning: false)
        }
        isRunning = false
        streamingMessageId = nil
        statusLine = ""
    }

    func resolveApproval(approved: Bool) {
        guard let cont = approvalContinuation else { return }
        approvalContinuation = nil
        pendingApproval = nil
        cont.resume(returning: approved)
    }

    func send(userText: String, imageData: Data? = nil) {
        let trimmed = userText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!trimmed.isEmpty || imageData != nil), !isRunning else { return }

        // OpenMinis-style `/compact`, `/new`, `/thinking [level]` local slash commands
        if imageData == nil && trimmed.lowercased() == "/new" {
            startNewTopic()
            return
        }

        if imageData == nil && trimmed.lowercased() == "/compact" {
            activeTask = Task { [weak self] in
                await self?.compactActiveConversation(manual: true)
            }
            return
        }

        if imageData == nil && trimmed.lowercased().hasPrefix("/thinking") {
            let arg = String(trimmed.dropFirst("/thinking".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            let replyText: String
            if arg.isEmpty {
                let cur = activeThinkingLevel
                replyText = "当前对话深度思考强度：**\(cur.label)**（\(activeThinkingWireSummary)，最多 \(cur.maxToolRounds) 轮工具调用）。\n\n可用档位：`/thinking off`（关闭）、`low`（低）、`medium`（中）、`high`（高）、`xhigh`（极高）、`max`（极限），或直接点输入框左上角的思考强度按钮切换。"
            } else if let parsed = ThinkingLevel.parse(arg) {
                setActiveThinkingLevel(parsed)
                replyText = "已将当前对话的深度思考强度切换为：**\(parsed.label)**（\(activeThinkingWireSummary)，最多 \(parsed.maxToolRounds) 轮工具调用）。\n\(parsed.subtitle)"
            } else {
                replyText = "未识别的思考强度 `\(arg)`。可选：`off` / `low` / `medium` / `high` / `xhigh` / `max`（或中文：关闭/低/中/高/极高/极限）。"
            }
            messages.append(AgentChatMessage(
                id: UUID().uuidString, role: "assistant", text: replyText,
                reasoning: nil, toolTraces: [], createdAt: Date().timeIntervalSince1970
            ))
            syncActiveConversationAndSave()
            return
        }

        let displayPrompt = trimmed.isEmpty ? "请识别并分析这张图片的内容" : trimmed
        PixelStudioEventBus.emit([
            "type": "agent_thinking",
            "text": "小墨思考中：\(String(displayPrompt.prefix(28)))"
        ])
        let attachLabel: String? = imageData != nil ? "已附图片（支持看图与离线 OCR）" : nil
        messages.append(AgentChatMessage(
            id: UUID().uuidString, role: "user", text: displayPrompt,
            reasoning: nil, toolTraces: [], createdAt: Date().timeIntervalSince1970,
            attachmentNote: attachLabel
        ))
        syncActiveConversationAndSave()
        pendingTurnImageData = imageData
        if let imageData {
            latestAttachedImageData = imageData
        }

        activeTask = Task { [weak self] in
            await self?.runAgentLoop()
        }
    }

    private func supportsNativeVision() -> Bool {
        switch settings.provider {
        case .geminiOpenAI:
            return true
        case .deepseekDirect:
            return false
        case .customOpenAI:
            let m = settings.model.lowercased()
            return !m.contains("deepseek")
        }
    }

    private static func compressImageForVision(_ raw: Data) -> String? {
        guard let img = UIImage(data: raw) else { return nil }
        let maxSide: CGFloat = 1280
        let scale = min(1.0, maxSide / max(img.size.width, img.size.height))
        let targetSize = CGSize(width: max(1, img.size.width * scale), height: max(1, img.size.height * scale))
        let resized = UIGraphicsImageRenderer(size: targetSize).image { _ in
            img.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        guard let jpeg = resized.jpegData(compressionQuality: 0.72) else { return nil }
        return jpeg.base64EncodedString()
    }

    private func currentWireResolution() -> ThinkingWireResolution {
        let endpoint = settings.provider == .customOpenAI ? settings.customBaseURL : settings.provider.defaultEndpoint
        let modelName = settings.model.isEmpty ? settings.provider.defaultModel : settings.model
        let rejected = ThinkingRejectionCache.shared.isRejected(endpoint: endpoint, model: modelName)
        return ThinkingWireResolver.resolve(
            level: activeThinkingLevel,
            provider: settings.provider,
            endpointURL: endpoint,
            modelId: modelName,
            forceOmitWireParams: rejected
        )
    }

    private func buildSystemPrompt(forQuery query: String = "") -> String {
        let day = InkordFmt.todayString()
        let wk = InkordFmt.weekdayShort(day: day)
        let accounts = engine?.snapshot.accounts.map(\.name).joined(separator: "、") ?? "微信、支付宝、银行卡、现金、信用卡"
        let expCats = engine?.snapshot.categories.filter { $0.kind == "expense" && !$0.isSubcategory }.map(\.name).joined(separator: "、") ?? "餐饮、交通、生活、住房"
        let wikiCount = engine?.wikiStore.notes.count ?? 0
        let memoryBlock = AgentMemoryStore.shared.promptInjectionBlock(forQuery: query)
        let episodeBlock = AgentEpisodeStore.shared.recentPromptBlock(limit: 3)
        let skillBlock = AgentSkillStore.shared.promptInjectionBlock()
        let mcpToolsCount = MCPClientManager.shared.allEnabledTools.count
        let mcpNote = mcpToolsCount > 0 ? "\n- 已连接外部 MCP 工具：当前共有 \(mcpToolsCount) 个外部 MCP 工具（名称以 `mcp__` 开头）可直接调用。" : ""
        let custom = settings.customSkillPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let level = activeThinkingLevel
        let res = currentWireResolution()
        let isNativeReasoningWire: Bool = {
            if settings.model.lowercased().contains("reasoner")
                || settings.model.lowercased().contains("-r1")
                || settings.model.lowercased().contains("qwq") {
                return true
            }
            switch res.format {
            case .deepSeekOfficial, .openRouterNested, .qwenToggle:
                return level != .off
            case .rootReasoningEffort, .omitEverything:
                return false
            }
        }()

        var prompt = """
        你是「墨序 AI」，是 iPhone 墨序 App 的核心智能大脑，可直接联动本机所有模块、文档智能引擎与互联网：
        - 记账本（查账单/预算/资产、记支出/收入/转账、删账）
        - 本地全格式知识库（当前共 \(wikiCount) 份文档）：
          1) 支持 Markdown、TXT、PDF、Word(.docx 含表格)、Excel(.xlsx 表格)、PPT(.pptx)、图片与 ZIP 目录；
          2) `wiki_outline` 可提取几百页 PDF 的完整目录大纲与页码，做跨文档结构化总结；
          3) `wiki_search` 支持按文件夹筛选及全 PDF 深度检索，自动兼容空格/换行/下划线/短横线词组（如 Global reset / GLOBAL_RST）；
          4) `wiki_read` 支持按页读 PDF、PDF 内检索、扫描版 PDF 自动 Apple Vision OCR、`ocr=true` 表格版面还原与图表文字识别、图片 OCR，以及加密 PDF 传 `password` 解锁；
          5) `wiki_update_meta` 可整理/批注任何知识库文档（重命名、移动文件夹、加标签、追加批注），`wiki_write` 可生成新的总结笔记。
        - 对话识图：用户发送图片时，系统会自动提供图像（多模态模型）及本机 Apple Vision 版面 OCR 结果。
        - iPhone 系统提醒事项与系统日历、今日待办
        - 本地与家庭共享「小厨房」（当前共 \(engine?.kitchenStore.dishes.count ?? 0) 道菜）：
          1) `kitchen_list_dishes` 查看菜单全部菜品、食材、完整食谱与今日餐单；
          2) `kitchen_upsert_dish` 直接往小厨房新增菜品、生成并写入完整食谱，或修改现有菜品（用户发了成品图时直接传 `useAttachedPhoto: true` 即可一步设为实拍封面图！）；
          3) `kitchen_delete_dish` 删除菜品；`kitchen_add_grocery` 按菜名汇总去重食材写入「采购清单」提醒。
        - 图片操作工具（即使当前是纯文本模型如 DeepSeek，也完全可以直接操作用户发送的原图！）：
          1) `image_attach_to_kitchen`：将用户附带的图片（或知识库图片/网络图片）设为任意菜品封面图（支持居中方图裁剪或清除）；
          2) `image_save_to_wiki`：将用户附带的图片直接永久存入本地知识库（支持分类、标签与备注）；
          3) `image_inspect_attached`：获取用户附带图片的尺寸、方向、大小与 Apple Vision OCR 文字。
        - 联网检索：`web_search` 搜网页列表 + `web_fetch` 抓取静态网页 + `browser_visit` 用内置真实 WebView 渲染并抓取动态 JS 网页。
        - 原生系统联动与技能系统：`skill_list`/`skill_read`/`skill_save`/`skill_toggle` 管理 `SKILL.md` 技能包；`clipboard_read`/`clipboard_write` 读写剪贴板；`contacts_search` 查通讯录；`shortcut_run` 触发 iPhone 快捷指令；`device_status` 查设备电量与时间。\(mcpNote)
        当前北京时间：\(day) \(wk)。
        已有账户：\(accounts)。
        常用支出分类：\(expCats)。\(memoryBlock)\(episodeBlock)\(skillBlock)
        \(KitchenRecipeTemplate.promptRuleBlock)
        规则：
        - 你运行在「单一无限主对话流」与三层记忆系统上：遇到用户提及“之前/上周/以前聊过的方案或数据”，主动调用 `memory_recall(query)` 精准回溯历史纪要与消息片段，不要凭空猜测。
        - 当用户发了菜品图片并让你加进小厨房、更新菜谱或换封面时，**务必在 `kitchen_upsert_dish` 中传 `useAttachedPhoto: true`（或调用 `image_attach_to_kitchen`）**，不要说“没能读到图片所以没设封面”！
        - 当用户让你在小厨房新增菜、改菜谱、写食谱或补全做法时，直接调用 `kitchen_upsert_dish` 写入小厨房，并**严格按上方通用食谱模版的 5 个固定二级标题和表格格式书写 `recipe`**，不要每次换格式！
        - 当用户明确说出长期偏好或固定习惯（例如“以后默认用日用卡”“我不吃香菜”“以后查芯片手册先给结论”），主动调用 `memory_save` 记下。
        1. 回答用简洁清晰的中文，不编造未查询的数据；查芯片手册/大型 PDF 时优先用 `wiki_search` 或 `wiki_outline` 定位页码，再用 `wiki_read` 按页读取；遇到表格错乱、图表文字或扫描页时，直接对目标页调用 `wiki_read(..., ocr: true)`！
        2. 帮用户记账、加提醒、加日历、写笔记、整理批注文档时直接调用对应工具；如用户拒绝了写入，礼貌确认未执行即可。
        3. 联网搜索后如需细看某网页正文，直接调 `web_fetch(url)`，最后给出简明结论并附信息来源。
        """

        let thinkingInstruction = ThinkingPromptBuilder.buildInstruction(
            level: level,
            showThinkingProcess: settings.showThinkingProcess,
            isNativeReasoningWire: isNativeReasoningWire
        )
        if !thinkingInstruction.isEmpty {
            prompt += "\n\n" + thinkingInstruction
        }
        if !custom.isEmpty {
            prompt += "\n\n【用户自定义技能与偏好】\n" + custom
        }
        return prompt
    }

    private func updateLiveMessage(id: String, text: String, reasoning: String, traces: [AgentToolTrace]) {
        guard let idx = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[idx].text = text
        messages[idx].reasoning = reasoning.isEmpty ? nil : reasoning
        messages[idx].toolTraces = traces
        streamScrollTick += 1
    }

    private func runAgentLoop() async {
        isRunning = true
        statusLine = "思考中…"

        // Create live assistant placeholder message immediately for streaming & tool traces
        let assistantMsgId = UUID().uuidString
        streamingMessageId = assistantMsgId
        messages.append(AgentChatMessage(
            id: assistantMsgId, role: "assistant", text: "",
            reasoning: nil, toolTraces: [], createdAt: Date().timeIntervalSince1970
        ))

        defer {
            isRunning = false
            streamingMessageId = nil
            statusLine = ""
            if let idx = messages.firstIndex(where: { $0.id == assistantMsgId }),
               messages[idx].text.isEmpty && (messages[idx].reasoning ?? "").isEmpty && messages[idx].toolTraces.isEmpty {
                messages.remove(at: idx)
            }
            syncActiveConversationAndSave()
            Task { await self.refreshQuotaBalance(silent: true) }
        }

        let attachedImageForTurn = pendingTurnImageData
        pendingTurnImageData = nil

        var attachedOCRText = ""
        var attachedImageBase64: String? = nil
        if let rawImg = attachedImageForTurn {
            statusLine = "正在识别图片文字与表格…"
            attachedOCRText = await VisionDocumentOCR.ocrImageData(rawImg)
            if supportsNativeVision() {
                attachedImageBase64 = Self.compressImageForVision(rawImg)
            }
        }

        // Auto-compact older history into an L2 Episode Card if context usage crosses 70%
        if currentContextUsage.ratio >= 0.70 && messages.count >= 8 {
            await compactActiveConversation(manual: false)
        }

        let activeConv = conversations.first(where: { $0.id == activeConversationId })
        let allWithoutLive = messages.filter { $0.id != assistantMsgId }
        let startIdx = min(allWithoutLive.count, max(0, activeConv?.compactedBeforeCount ?? 0))
        let history = Array(allWithoutLive[startIdx...].filter { $0.role != "divider" }.suffix(20))
        let latestUserText = history.last(where: { $0.role == "user" })?.text ?? ""

        var wireMessages: [[String: Any]] = [
            ["role": "system", "content": buildSystemPrompt(forQuery: latestUserText)]
        ]
        if let sum = activeConv?.compactedSummary, !sum.isEmpty {
            wireMessages.append([
                "role": "system",
                "content": "【早期对话压缩摘要（已保留关键事实、决定与引用）】\n\(sum)"
            ])
        }
        for (idx, m) in history.enumerated() {
            let isLatestUser = (idx == history.count - 1 && m.role == "user")
            if isLatestUser && attachedImageForTurn != nil {
                var enrichedText = m.text
                let metaStr: String = {
                    if let raw = attachedImageForTurn, let info = KitchenImageProcessor.inspect(raw) {
                        return "\(info.width)×\(info.height) \(info.orientation)，约 \(String(format: "%.0f", info.sizeKB)) KB"
                    }
                    return "已缓存在本机"
                }()
                enrichedText += "\n\n[系统提示：用户随本条消息附带了一张原图（\(metaStr)），已缓存供工具直接操作。你可直接调用 kitchen_upsert_dish(useAttachedPhoto: true) 或 image_attach_to_kitchen 将其设为小厨房封面图，或调用 image_save_to_wiki 存入本地知识库。]"
                if !attachedOCRText.isEmpty {
                    enrichedText += "\n[附带图片本机 Apple Vision OCR 识别文字]\n" + String(attachedOCRText.prefix(6000))
                } else if attachedImageBase64 == nil {
                    enrichedText += "\n[补充说明：本机 OCR 未在图中检测到文字（通常是菜品成品图或风景/实拍照片）。即使当前为纯文本模型，你仍可直接通过上述图片工具保存或设为封面图！]"
                }
                if let b64 = attachedImageBase64 {
                    let parts: [[String: Any]] = [
                        ["type": "text", "text": enrichedText],
                        ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(b64)"]]
                    ]
                    wireMessages.append(["role": "user", "content": parts])
                } else {
                    wireMessages.append(["role": "user", "content": enrichedText])
                }
            } else {
                wireMessages.append(["role": m.role, "content": m.text])
            }
        }

        var traces: [AgentToolTrace] = []
        var accumulatedReasoning = ""
        let turnLevel = activeThinkingLevel
        let maxRounds = turnLevel.maxToolRounds

        for round in 0..<maxRounds {
            if Task.isCancelled { return }
            statusLine = round == 0
                ? (turnLevel == .off ? "正在生成…" : "正在深度思考（\(turnLevel.label)）…")
                : "正在核验与整理（第 \(round + 1) 轮）…"

            let roundPrefixReasoning = accumulatedReasoning
            let reply: WireAssistantMessage
            do {
                reply = try await streamRequestModel(messages: wireMessages, level: turnLevel) { [weak self] liveReasoning, liveContent in
                    guard let self else { return }
                    let split = AgentStreamHelpers.splitThinkTags(liveContent)
                    let combinedR = [roundPrefixReasoning, liveReasoning, split.reasoning]
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                        .joined(separator: "\n\n")
                    if !combinedR.isEmpty && split.answer.isEmpty {
                        self.statusLine = "深度思考中（\(turnLevel.label)）…"
                    } else if !split.answer.isEmpty {
                        self.statusLine = "流式输出中…"
                    }
                    self.updateLiveMessage(
                        id: assistantMsgId,
                        text: split.answer,
                        reasoning: self.settings.showThinkingProcess ? combinedR : "",
                        traces: traces
                    )
                }
            } catch {
                if Task.isCancelled { return }
                updateLiveMessage(
                    id: assistantMsgId,
                    text: "调用模型失败：\(error.localizedDescription)",
                    reasoning: settings.showThinkingProcess ? accumulatedReasoning : "",
                    traces: traces
                )
                return
            }

            let splitFinal = AgentStreamHelpers.splitThinkTags(reply.content ?? "")
            let nativeR = (reply.reasoning_content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let roundR = [nativeR, splitFinal.reasoning].filter { !$0.isEmpty }.joined(separator: "\n")
            if !roundR.isEmpty {
                accumulatedReasoning = [accumulatedReasoning, roundR].filter { !$0.isEmpty }.joined(separator: "\n\n")
            }

            let calls = reply.tool_calls ?? []
            if calls.isEmpty {
                let finalAnswer = splitFinal.answer.trimmingCharacters(in: .whitespacesAndNewlines)
                let resolvedText = finalAnswer.isEmpty ? "已完成操作。" : finalAnswer
                updateLiveMessage(
                    id: assistantMsgId,
                    text: resolvedText,
                    reasoning: settings.showThinkingProcess ? accumulatedReasoning : "",
                    traces: traces
                )
                if !latestUserText.isEmpty {
                    let uSnap = latestUserText
                    let aSnap = resolvedText
                    Task { [weak self] in
                        await self?.extractMemoriesInBackground(userText: uSnap, assistantText: aSnap, assistantMsgId: assistantMsgId)
                    }
                }
                return
            }

            let rawCalls: [[String: Any]] = calls.map { c in
                [
                    "id": c.id,
                    "type": c.type ?? "function",
                    "function": ["name": c.function.name, "arguments": c.function.arguments]
                ]
            }
            var assistantWire: [String: Any] = ["role": "assistant", "tool_calls": rawCalls]
            if let txt = reply.content, !txt.isEmpty { assistantWire["content"] = txt }
            // OpenMinis ReasoningEchoPolicy: DeepSeek thinking + tool calling requires echoing `reasoning_content` on assistant tool-call turns!
            if currentWireResolution().echoReasoningOnToolCalls, let rc = reply.reasoning_content, !rc.isEmpty {
                assistantWire["reasoning_content"] = rc
            }
            wireMessages.append(assistantWire)

            for call in calls {
                if Task.isCancelled { return }
                let toolName = call.function.name
                let args = parseArgs(call.function.arguments)
                let summary = formatArgsSummary(args)

                let needsApproval = shouldRequireApproval(toolName: toolName)
                var allowed = true
                if needsApproval {
                    statusLine = "等待你确认：\(InkordAgentTools.displayTitle(for: toolName))"
                    allowed = await askUserApproval(
                        toolName: toolName,
                        detail: summary.isEmpty ? "无额外参数" : summary,
                        isDestructive: InkordAgentTools.destructiveTools.contains(toolName)
                    )
                }

                let outputJSON: String
                let ok: Bool
                if !allowed {
                    outputJSON = #"{"cancelled":true,"message":"用户拒绝了本次写入操作"}"#
                    ok = false
                } else {
                    statusLine = "正在执行：\(InkordAgentTools.displayTitle(for: toolName))…"
                    let exec = await executeTool(name: toolName, args: args)
                    outputJSON = exec.json
                    ok = exec.ok
                }

                traces.append(AgentToolTrace(
                    id: UUID().uuidString,
                    name: InkordAgentTools.displayTitle(for: toolName),
                    argumentsSummary: summary,
                    resultSummary: String(outputJSON.prefix(320)),
                    succeeded: ok
                ))
                updateLiveMessage(id: assistantMsgId, text: "", reasoning: accumulatedReasoning, traces: traces)

                wireMessages.append([
                    "role": "tool",
                    "tool_call_id": call.id,
                    "content": outputJSON
                ])
            }
        }

        updateLiveMessage(
            id: assistantMsgId,
            text: "已达到单轮工具调用上限，请查看上方执行记录。",
            reasoning: accumulatedReasoning,
            traces: traces
        )
    }

    func shouldRequireApproval(toolName: String) -> Bool {
        if InkordAgentTools.readOnlyTools.contains(toolName) { return false }
        if InkordAgentTools.destructiveTools.contains(toolName) { return true }
        return !settings.autoApproveRoutineWrites
    }

    private func askUserApproval(toolName: String, detail: String, isDestructive: Bool) async -> Bool {
        await withCheckedContinuation { cont in
            self.approvalContinuation = cont
            self.pendingApproval = PendingToolApproval(
                id: UUID().uuidString,
                toolName: toolName,
                title: InkordAgentTools.displayTitle(for: toolName),
                detail: detail,
                isDestructive: isDestructive
            )
        }
    }

    // MARK: - True SSE Streaming Client (with Non-Streaming JSON Fallback)

    private func streamRequestModel(
        messages: [[String: Any]],
        level: ThinkingLevel,
        forceOmitThinkingWire: Bool = false,
        onDelta: @escaping @MainActor (String, String) -> Void
    ) async throws -> WireAssistantMessage {
        let apiKey = KeychainAgentKeyStore.load()
        guard !apiKey.isEmpty else {
            throw NSError(domain: "InkordAgent", code: 400, userInfo: [NSLocalizedDescriptionKey: "请先点右上角 ⚙️ 全局设置配置你的 API Key（DeepSeek / Gemini / OpenAI 兼容）"])
        }
        let urlStr = settings.provider == .customOpenAI ? settings.customBaseURL : settings.provider.defaultEndpoint
        guard let url = URL(string: urlStr), url.scheme?.lowercased() == "https" else {
            throw NSError(domain: "InkordAgent", code: 400, userInfo: [NSLocalizedDescriptionKey: "接口地址必须是有效的 HTTPS URL"])
        }

        let modelName = settings.model.isEmpty ? settings.provider.defaultModel : settings.model
        let alreadyRejected = forceOmitThinkingWire || ThinkingRejectionCache.shared.isRejected(endpoint: urlStr, model: modelName)
        let resolution = ThinkingWireResolver.resolve(
            level: level,
            provider: settings.provider,
            endpointURL: urlStr,
            modelId: modelName,
            forceOmitWireParams: alreadyRejected
        )

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")

        let allTools = InkordAgentTools.openAIToolsSchema + MCPClientManager.shared.dynamicOpenAIToolsSchema()
        var payload: [String: Any] = [
            "model": modelName,
            "messages": messages,
            "tools": allTools,
            "tool_choice": "auto",
            "stream": true
        ]
        if !resolution.omitTemperature {
            payload["temperature"] = level >= .high ? 0.2 : 0.3
        }
        ThinkingWireResolver.apply(resolution: resolution, to: &payload, modelId: modelName)
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (bytes, resp) = try await session.bytes(for: req)
        let http = resp as? HTTPURLResponse
        let code = http?.statusCode ?? 0
        let contentType = (http?.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()

        // Error response -> collect full error JSON; auto-retry once without thinking wire fields if relay rejected them
        if code != 200 {
            var errData = Data()
            for try await b in bytes { errData.append(b) }
            let errMessage: String
            if let decoded = try? JSONDecoder().decode(WireChatResponse.self, from: errData),
               let m = decoded.error?.message, !m.isEmpty {
                errMessage = m
            } else {
                errMessage = String((String(data: errData, encoding: .utf8) ?? "HTTP \(code)").prefix(240))
            }
            if !alreadyRejected && resolution.format != .omitEverything &&
                ThinkingRejectionCache.looksLikeThinkingParamError(statusCode: code, message: errMessage) {
                ThinkingRejectionCache.shared.markRejected(endpoint: urlStr, model: modelName)
                return try await streamRequestModel(
                    messages: messages,
                    level: level,
                    forceOmitThinkingWire: true,
                    onDelta: onDelta
                )
            }
            throw NSError(domain: "InkordAgent", code: code, userInfo: [NSLocalizedDescriptionKey: errMessage])
        }

        // Non-streaming JSON fallback if provider ignored stream=true
        if contentType.contains("application/json") && !contentType.contains("event-stream") {
            var fullData = Data()
            for try await b in bytes { fullData.append(b) }
            if let decoded = try? JSONDecoder().decode(WireChatResponse.self, from: fullData),
               let msg = decoded.message ?? decoded.choices?.first?.message {
                if let pt = decoded.usage?.prompt_tokens, pt > 0 {
                    recordMeasuredPromptTokens(pt)
                }
                let pt = decoded.usage?.prompt_tokens ?? 0
                let ct = decoded.usage?.completion_tokens ?? 0
                if pt > 0 || ct > 0 {
                    recordTurnTokenUsage(prompt: pt, completion: ct)
                }
                onDelta(msg.reasoning_content ?? "", msg.content ?? "")
                return msg
            }
            throw NSError(domain: "InkordAgent", code: 500, userInfo: [NSLocalizedDescriptionKey: "模型返回格式无法解析"])
        }

        // True SSE streaming parser
        var contentBuf = ""
        var reasoningBuf = ""
        var toolAcc: [Int: (id: String, type: String, name: String, args: String)] = [:]
        var lastEmit = Date.distantPast
        var streamPromptTokens = 0
        var streamCompletionTokens = 0

        for try await rawLine in bytes.lines {
            if Task.isCancelled { break }
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.hasPrefix("data:") else { continue }
            let jsonPart = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            if jsonPart.isEmpty || jsonPart == "[DONE]" { continue }
            guard let chunkData = jsonPart.data(using: .utf8),
                  let chunk = try? JSONDecoder().decode(WireStreamChunk.self, from: chunkData) else {
                continue
            }
            if let pt = chunk.usage?.prompt_tokens, pt > 0 {
                streamPromptTokens = max(streamPromptTokens, pt)
                recordMeasuredPromptTokens(pt)
            }
            if let ct = chunk.usage?.completion_tokens, ct > 0 {
                streamCompletionTokens = max(streamCompletionTokens, ct)
            }
            guard let choice = chunk.choices?.first else {
                continue
            }

            if let delta = choice.delta {
                var didChangeText = false
                if let r = delta.reasoning_content ?? delta.reasoning, !r.isEmpty {
                    reasoningBuf += r
                    didChangeText = true
                }
                if let c = delta.content, !c.isEmpty {
                    contentBuf += c
                    didChangeText = true
                }
                if let tcs = delta.tool_calls {
                    for tc in tcs {
                        let idx = tc.index ?? 0
                        var cur = toolAcc[idx] ?? (id: "call_\(idx)", type: "function", name: "", args: "")
                        if let id = tc.id, !id.isEmpty { cur.id = id }
                        if let t = tc.type, !t.isEmpty { cur.type = t }
                        if let n = tc.function?.name, !n.isEmpty { cur.name += n }
                        if let a = tc.function?.arguments, !a.isEmpty { cur.args += a }
                        toolAcc[idx] = cur
                    }
                }
                if didChangeText {
                    let now = Date()
                    if now.timeIntervalSince(lastEmit) >= 0.045 {
                        lastEmit = now
                        if streamPromptTokens > 0 || streamCompletionTokens > 0 {
            recordTurnTokenUsage(prompt: streamPromptTokens, completion: streamCompletionTokens)
        }
        onDelta(reasoningBuf, contentBuf)
                    }
                }
            } else if let msg = choice.message {
                if let r = msg.reasoning_content { reasoningBuf += r }
                if let c = msg.content { contentBuf += c }
                if streamPromptTokens > 0 || streamCompletionTokens > 0 {
            recordTurnTokenUsage(prompt: streamPromptTokens, completion: streamCompletionTokens)
        }
        onDelta(reasoningBuf, contentBuf)
            }
        }

        // Flush final streamed content
        if streamPromptTokens > 0 || streamCompletionTokens > 0 {
            recordTurnTokenUsage(prompt: streamPromptTokens, completion: streamCompletionTokens)
        }
        onDelta(reasoningBuf, contentBuf)

        let builtCalls: [WireToolCall]? = toolAcc.isEmpty ? nil : toolAcc.keys.sorted().compactMap { idx in
            guard let item = toolAcc[idx], !item.name.isEmpty else { return nil }
            return WireToolCall(
                id: item.id,
                type: item.type,
                function: WireToolCall.WireFunction(name: item.name, arguments: item.args)
            )
        }

        return WireAssistantMessage(
            role: "assistant",
            content: contentBuf.isEmpty ? nil : contentBuf,
            reasoning_content: reasoningBuf.isEmpty ? nil : reasoningBuf,
            tool_calls: builtCalls
        )
    }

    // MARK: - Web Search (Bing CN/Global RSS + DuckDuckGo Fallback, Zero API Key)

    private func performWebSearch(query: String, limit: Int) async -> (ok: Bool, json: String) {
        let cleanQ = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanQ.isEmpty else { return (false, #"{"error":"搜索词不能为空"}"#) }
        let capped = max(1, min(8, limit))
        let encoded = cleanQ.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? cleanQ

        let rssEndpoints = [
            ("Bing", "https://cn.bing.com/search?q=\(encoded)&format=rss&setlang=zh-Hans"),
            ("Bing Global", "https://www.bing.com/search?q=\(encoded)&format=rss")
        ]

        for (source, urlStr) in rssEndpoints {
            guard let url = URL(string: urlStr) else { continue }
            var req = URLRequest(url: url)
            req.timeoutInterval = 12
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
            if let (data, resp) = try? await session.data(for: req),
               (resp as? HTTPURLResponse)?.statusCode == 200,
               let xml = String(data: data, encoding: .utf8) {
                let items = AgentStreamHelpers.parseBingRSSItems(xml, limit: capped)
                if !items.isEmpty {
                    return (true, toJSON(["query": cleanQ, "source": source, "count": items.count, "results": items]))
                }
            }
        }

        // Fallback: DuckDuckGo Instant Answer API
        if let ddgURL = URL(string: "https://api.duckduckgo.com/?q=\(encoded)&format=json&no_html=1&skip_disambig=1"),
           let (data, _) = try? await session.data(from: ddgURL),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            var items: [[String: String]] = []
            if let abstract = obj["AbstractText"] as? String, !abstract.isEmpty {
                items.append([
                    "title": (obj["Heading"] as? String) ?? cleanQ,
                    "url": (obj["AbstractURL"] as? String) ?? "",
                    "snippet": abstract
                ])
            }
            if let related = obj["RelatedTopics"] as? [[String: Any]] {
                for r in related.prefix(capped) {
                    if let txt = r["Text"] as? String, !txt.isEmpty {
                        items.append([
                            "title": String(txt.prefix(40)),
                            "url": (r["FirstURL"] as? String) ?? "",
                            "snippet": String(txt.prefix(200))
                        ])
                    }
                }
            }
            if !items.isEmpty {
                return (true, toJSON(["query": cleanQ, "source": "DuckDuckGo", "count": items.count, "results": items]))
            }
        }

        return (false, toJSON(["query": cleanQ, "error": "联网搜索暂时未返回结果，请检查网络连接或更换关键词"]))
    }

    private func performWebFetch(urlString: String) async -> (ok: Bool, json: String) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else {
            return (false, #"{"error":"请提供有效的 http(s):// 网页地址"}"#)
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        do {
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<400).contains(code) else {
                return (false, toJSON(["url": trimmed, "error": "网页返回 HTTP \(code)"]))
            }
            let raw = String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .isoLatin1)
                ?? ""
            let parsed = AgentStreamHelpers.stripHTMLToReadableText(raw, maxChars: 8000)
            guard !parsed.text.isEmpty else {
                return (false, toJSON(["url": trimmed, "error": "网页未提取到可读正文（可能需要登录或纯客户端渲染）"]))
            }
            return (true, toJSON([
                "url": trimmed,
                "title": parsed.title,
                "content": parsed.text
            ]))
        } catch {
            return (false, toJSON(["url": trimmed, "error": "抓取网页失败：\(error.localizedDescription)"]))
        }
    }

    // MARK: - 100% Local + Web Tool Dispatcher

    func executeTool(name: String, args: [String: Any]) async -> (ok: Bool, json: String) {
        let studioZone = PixelStudioZoneMapper.zone(forToolName: name)
        PixelStudioEventBus.emit([
            "type": "agent_tool",
            "zone": studioZone,
            "label": PixelStudioZoneMapper.toolDisplayLabel(name: name)
        ])
        if name == "web_search" {
            let q = (args["query"] as? String) ?? ""
            let limit = (args["limit"] as? Int) ?? 5
            return await performWebSearch(query: q, limit: limit)
        }
        if name == "web_fetch" {
            let url = (args["url"] as? String) ?? ""
            return await performWebFetch(urlString: url)
        }

        guard let engine else { return (false, #"{"error":"引擎未初始化"}"#) }

        switch name {
        case "get_today_overview":
            let month = engine.selectedMonth
            let exp = engine.snapshot.entries.filter { $0.kind == "expense" && $0.day.hasPrefix(month + "-") }.reduce(0) { $0 + $1.amount_cents }
            let netAssets = engine.snapshot.accounts.filter { ($0.exclude_assets ?? 0) == 0 }.reduce(0) { $0 + $1.balance_cents }
            let openTodos = engine.plannerDay.filter { !$0.archived && !$0.done }.map { ["title": $0.title, "time": $0.time, "kind": $0.kind] }
            let meals = engine.kitchenStore.todayWidgetSummary().meals.map { m in
                ["meal": m.meal, "status": m.status, "dishes": m.dishes.map(\.name).joined(separator: "、")]
            }
            let out: [String: Any] = [
                "today": InkordFmt.todayString(),
                "openTodos": openTodos,
                "kitchenMeals": meals,
                "monthExpenseYuan": InkordFmt.yuan(exp),
                "netAssetsYuan": InkordFmt.yuan(netAssets),
                "budgetYuan": InkordFmt.yuan(engine.snapshot.budgetCents),
                "openReminders": engine.snapshot.reminders.filter { $0.done == 0 }.count,
                "localWikiCount": engine.wikiStore.notes.count
            ]
            return (true, toJSON(out))

        case "ledger_query":
            let month = (args["month"] as? String).flatMap { $0.count == 7 ? $0 : nil } ?? engine.selectedMonth
            let kw = (args["keyword"] as? String ?? "").lowercased()
            let accts = Dictionary(uniqueKeysWithValues: engine.snapshot.accounts.map { ($0.id, $0.name) })
            let rows = engine.snapshot.entries.filter { e in
                e.day.hasPrefix(month + "-") && (kw.isEmpty || [e.category_name, e.subcategory_name ?? "", e.note, accts[e.account_id] ?? ""].joined(separator: " ").lowercased().contains(kw))
            }
            let exp = rows.filter { $0.kind == "expense" }.reduce(0) { $0 + $1.amount_cents }
            let inc = rows.filter { $0.kind == "income" }.reduce(0) { $0 + $1.amount_cents }
            let out: [String: Any] = [
                "month": month,
                "expenseYuan": InkordFmt.yuan(exp),
                "incomeYuan": InkordFmt.yuan(inc),
                "budgetYuan": InkordFmt.yuan(engine.snapshot.budgetCents),
                "accounts": engine.snapshot.accounts.map { ["name": $0.name, "balanceYuan": InkordFmt.yuan($0.balance_cents)] },
                "entries": rows.prefix(15).map { ["id": $0.id, "day": $0.day, "kind": $0.kind, "category": $0.displayCategoryTitle, "amountYuan": InkordFmt.yuan($0.amount_cents), "account": accts[$0.account_id] ?? $0.account_id, "note": $0.note] }
            ]
            return (true, toJSON(out))

        case "ledger_add":
            let kind = (args["kind"] as? String) ?? "expense"
            let amount = (args["amount"] as? Double) ?? Double(args["amount"] as? Int ?? 0)
            guard amount > 0 else { return (false, #"{"error":"金额必须大于0"}"#) }
            let catName = (args["category"] as? String) ?? ""
            let acctName = (args["account"] as? String) ?? ""
            let toAcctName = (args["toAccount"] as? String) ?? ""
            let catId = engine.snapshot.categories.first(where: { $0.kind == kind && ($0.name == catName || $0.id == catName) })?.id
                ?? engine.snapshot.categories.first(where: { $0.kind == kind })?.id ?? "exp_other"
            let acctId = engine.snapshot.accounts.first(where: { $0.name == acctName || $0.id == acctName })?.id
                ?? engine.snapshot.accounts.first?.id ?? "wechat"
            let toAcctId = engine.snapshot.accounts.first(where: { $0.name == toAcctName || $0.id == toAcctName })?.id
                ?? engine.snapshot.accounts.dropFirst().first?.id ?? "alipay"
            let day = (args["day"] as? String).flatMap { $0.count == 10 ? $0 : nil } ?? InkordFmt.todayString()
            let note = (args["note"] as? String) ?? ""
            await engine.saveLedgerEntry(
                editingId: nil, kind: kind, amount: amount, categoryId: catId,
                accountId: acctId, toAccountId: toAcctId, day: day, hm: InkordFmt.hmString(),
                note: note, excludeBudget: false, reimburse: false
            )
            return (true, toJSON(["ok": true, "kind": kind, "amount": amount, "day": day, "note": note]))

        case "ledger_delete":
            guard let id = args["id"] as? String, !id.isEmpty else { return (false, #"{"error":"缺少账单 id"}"#) }
            await engine.deleteLedgerEntry(id: id)
            return (true, toJSON(["ok": true, "deletedId": id]))

        case "reminders_list":
            let onlyOpen = (args["onlyOpen"] as? Bool) ?? true
            let rows: [[String: Any]] = engine.snapshot.reminders.filter { !onlyOpen || $0.done == 0 }.prefix(30).map {
                [
                    "id": $0.id,
                    "list": $0.list_name,
                    "title": $0.title,
                    "dueDate": $0.due_date,
                    "dueTime": $0.effectiveDueTime,
                    "repeatEveryDays": $0.effectiveRepeatDays,
                    "done": $0.done != 0
                ]
            }
            return (true, toJSON(["count": rows.count, "items": rows]))

        case "reminder_send_family":
            guard engine.hub.isLoggedIn, engine.hub.activeFamily != nil else { return (false, #"{"error":"请先登录并加入家庭"}"#) }
            let title = (args["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, title.count <= 160 else { return (false, #"{"error":"提醒标题为空或过长"}"#) }
            engine.hub.familyReminderDraft = HubDirectReminderDraft(recipient: args["recipient"] as? String ?? "", title: title, note: args["note"] as? String ?? "", dueDate: args["dueDate"] as? String ?? "", dueTime: args["dueTime"] as? String ?? "")
            engine.hub.showFamilyReminderCenter = true
            return (true, toJSON(["status":"draft", "message":"已打开家庭提醒确认页，尚未发送；请用户核对并点击发送"]))
        case "reminder_family_status":
            await engine.hub.loadDirectFamilyReminders()
            if !engine.hub.directFamilyReminderError.isEmpty { return (false, toJSON(["error":engine.hub.directFamilyReminderError])) }
            let rows = engine.hub.visibleDirectFamilyReminders.prefix(60).map { ["title":$0.title,"sender":$0.senderName,"recipient":$0.recipientName,"dueDate":$0.dueDate,"dueTime":$0.dueTime,"done":$0.done] as [String: Any] }
            return (true,toJSON(["items":rows,"hasMore":engine.hub.directFamilyReminderHasMore]))
        case "reminder_add":
            guard let title = args["title"] as? String, !title.isEmpty else { return (false, #"{"error":"缺少标题"}"#) }
            let listName = (args["listName"] as? String) ?? "提醒事项"
            let dueDate = (args["dueDate"] as? String) ?? ""
            let dueTime = (args["dueTime"] as? String) ?? ""
            let repDays = (args["repeatEveryDays"] as? Int) ?? 0
            await engine.addReminder(title: title, listName: listName, dueDate: dueDate, dueTime: dueTime, repeatEveryDays: repDays)
            return (true, toJSON(["ok": true, "title": title, "listName": listName, "dueDate": dueDate, "dueTime": dueTime, "repeatEveryDays": repDays]))

        case "calendar_list_events":
            let days = max(1, min(14, (args["days"] as? Int) ?? 7))
            return await listCalendarEvents(days: days)

        case "calendar_add_event":
            guard let title = args["title"] as? String, !title.isEmpty,
                  let date = args["date"] as? String,
                  let time = args["time"] as? String else {
                return (false, #"{"error":"缺少 title/date/time"}"#)
            }
            let dur = max(15, min(480, (args["durationMin"] as? Int) ?? 60))
            let notes = (args["notes"] as? String) ?? ""
            return await createCalendarEvent(title: title, date: date, time: time, durationMin: dur, notes: notes)

        case "calendar_list_marks":
            let monthFilter = (args["month"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let kindFilter = (args["kind"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
            let marks = engine.snapshot.resolvedCalendarMarks.filter { m in
                (monthFilter.isEmpty || m.date.hasPrefix(monthFilter)) &&
                (kindFilter.isEmpty || m.kind == kindFilter)
            }
            let rows = marks.prefix(120).map { m in
                ["date": m.date, "title": m.title, "kind": m.kind, "badge": m.effectiveBadge, "note": m.note, "source": m.source] as [String: Any]
            }
            return (true, toJSON(["count": rows.count, "items": rows]))

        case "calendar_import_batch":
            let src = ((args["source"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let effectiveSrc = src.isEmpty ? "AI 导入行事历" : src
            let replaceSrc = (args["replaceSource"] as? Bool) ?? false
            var parsed: [PCCalendarMark] = []
            if let rawText = args["rawText"] as? String, !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                parsed.append(contentsOf: CalendarScheduleImporter.parse(text: rawText, defaultSource: effectiveSrc))
            }
            if let evArr = args["events"] as? [[String: Any]] {
                for ev in evArr {
                    let d = (ev["date"] as? String) ?? (ev["day"] as? String) ?? ""
                    let t = (ev["title"] as? String) ?? (ev["name"] as? String) ?? ""
                    let k = (ev["kind"] as? String) ?? ""
                    let b = (ev["badge"] as? String) ?? ""
                    let n = (ev["note"] as? String) ?? ""
                    if let m = CalendarScheduleImporter.makeMark(date: d, title: t, kind: k, badge: b, note: n, source: effectiveSrc) {
                        parsed.append(m)
                    }
                }
            }
            guard !parsed.isEmpty else {
                return (false, #"{"error":"未能解析出有效的日历行程（请提供 events 数组或合法 JSON/CSV/ICS）"}"#)
            }
            let res = engine.importCalendarMarks(parsed, replaceSource: replaceSrc ? effectiveSrc : nil)
            return (true, toJSON(["ok": true, "source": effectiveSrc, "added": res.added, "updated": res.updated, "totalMarks": res.total]))

        case "planner_add":
            guard let title = args["title"] as? String, !title.isEmpty else { return (false, #"{"error":"缺少标题"}"#) }
            let time = (args["time"] as? String) ?? ""
            await engine.addReminder(title: title, listName: "提醒事项", dueDate: InkordFmt.todayString(), dueTime: time, repeatEveryDays: 0)
            return (true, toJSON(["ok": true, "title": title, "dueTime": time, "mergedInto": "reminders"]))

        case "wiki_list":
            let folder = (args["folder"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let list = folder.isEmpty ? engine.wikiStore.notes : engine.wikiStore.notes.filter { $0.folder == folder }
            let items = list.prefix(30).map {
                ["id": $0.id, "title": $0.title, "folder": $0.folder, "format": $0.formatBadge, "tags": $0.tags, "pinned": $0.pinned] as [String: Any]
            }
            return (true, toJSON(["folders": engine.wikiStore.folders, "count": items.count, "items": items]))

        case "wiki_search":
            guard let q = args["q"] as? String, !q.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return (false, #"{"error":"缺少搜索词"}"#)
            }
            let folder = (args["folder"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let hits = engine.wikiStore.search(query: q, folder: folder, limit: 15).map { hit -> [String: Any] in
                var item: [String: Any] = [
                    "id": hit.note.id,
                    "title": hit.note.title,
                    "folder": hit.note.folder,
                    "format": hit.note.formatBadge,
                    "tags": hit.note.tags,
                    "snippet": hit.snippet
                ]
                if !hit.matchedPages.isEmpty {
                    item["matchedPages"] = hit.matchedPages
                }
                return item
            }
            return (true, toJSON(["query": q, "folder": folder ?? "", "count": hits.count, "hits": hits]))

        case "wiki_outline":
            guard let key = args["id"] as? String, !key.isEmpty else {
                return (false, #"{"error":"缺少文档 ID 或标题"}"#)
            }
            guard let note = engine.wikiStore.note(byIdOrTitle: key) else {
                return (false, #"{"error":"未找到对应的本地文档"}"#)
            }
            guard note.resolvedExt == "pdf" else {
                return (false, #"{"error":"仅 PDF 文档支持提取书签目录大纲"}"#)
            }
            let pw = args["password"] as? String
            let filter = (args["filter"] as? String) ?? ""
            let res = engine.wikiStore.pdfOutline(note: note, password: pw, filter: filter)
            if res.locked {
                return (false, toJSON(["id": note.id, "title": note.title, "locked": true, "error": "该 PDF 已加密受保护，请向用户询问密码后在 password 参数中重试"]))
            }
            let items = res.items.map { ["level": $0.level, "title": $0.title, "page": $0.page] as [String: Any] }
            return (true, toJSON([
                "id": note.id,
                "title": note.title,
                "totalPages": res.totalPages,
                "outlineCount": items.count,
                "items": items
            ]))

        case "wiki_read":
            guard let key = args["id"] as? String, !key.isEmpty else {
                return (false, #"{"error":"缺少文档 ID 或标题"}"#)
            }
            guard let note = engine.wikiStore.note(byIdOrTitle: key) else {
                return (false, #"{"error":"未找到对应的本地文档"}"#)
            }
            let ext = note.resolvedExt
            let password = args["password"] as? String

            if ext == "pdf" {
                let totalPages = engine.wikiStore.pdfPageCount(note: note)
                let pdfQuery = (args["query"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let reqStart = args["startPage"] as? Int
                let reqEnd = args["endPage"] as? Int
                let forceOCR = (args["ocr"] as? Bool) ?? false

                if !pdfQuery.isEmpty {
                    let probe = engine.wikiStore.readPDFPages(note: note, startPage: 1, endPage: 1, maxChars: 10, password: password)
                    if probe.locked {
                        return (false, toJSON(["id": note.id, "title": note.title, "locked": true, "error": "该 PDF 已加密受保护，请向用户询问密码后在 password 参数中传入"]))
                    }
                    let matches = engine.wikiStore.searchFullPDF(note: note, query: pdfQuery, maxHits: 10, password: password)
                    let out: [String: Any] = [
                        "id": note.id,
                        "title": note.title,
                        "format": "PDF",
                        "totalPages": totalPages,
                        "query": pdfQuery,
                        "matchCount": matches.count,
                        "matches": matches.map { ["page": $0.pageNumber, "snippet": $0.snippet] }
                    ]
                    return (true, toJSON(out))
                }

                let startP = max(1, reqStart ?? 1)
                let endP = max(startP, reqEnd ?? min(max(1, totalPages), startP + 4))
                let read = engine.wikiStore.readPDFPages(note: note, startPage: startP, endPage: endP, maxChars: 10000, password: password)
                if read.locked {
                    return (false, toJSON(["id": note.id, "title": note.title, "locked": true, "error": "该 PDF 已加密受保护，请向用户询问密码后在 password 参数中传入"]))
                }

                // Force Vision OCR (table/diagram layout preservation) OR Auto-OCR fallback for scanned PDF pages
                let cleanTextCount = read.text.trimmingCharacters(in: .whitespacesAndNewlines).count
                if forceOCR || (cleanTextCount < 40 && read.totalPages > 0) {
                    let ocrEnd = min(read.endPage, read.startPage + (forceOCR ? 2 : 1))
                    var ocrParts: [String] = []
                    for p in read.startPage...ocrEnd {
                        let pageOCR = await engine.wikiStore.ocrDocument(note: note, pageNumber: p, password: password)
                        if !pageOCR.isEmpty {
                            ocrParts.append("=== 第 \(p) / \(read.totalPages) 页（Apple Vision 版面 OCR）===\n\(pageOCR)")
                        }
                    }
                    let combinedOCR = ocrParts.joined(separator: "\n\n")
                    let out: [String: Any] = [
                        "id": note.id,
                        "title": note.title,
                        "folder": note.folder,
                        "format": "PDF",
                        "totalPages": read.totalPages,
                        "startPage": read.startPage,
                        "endPage": ocrEnd,
                        "ocrUsed": true,
                        "content": String((combinedOCR.isEmpty ? read.text : combinedOCR).prefix(10000)),
                        "tip": "已通过本机 Apple Vision OCR 还原扫描件/表格行列与图表文字；如需继续扫描后续页，请调整 startPage/endPage。"
                    ]
                    return (true, toJSON(out))
                }

                let out: [String: Any] = [
                    "id": note.id,
                    "title": note.title,
                    "folder": note.folder,
                    "format": "PDF",
                    "totalPages": read.totalPages,
                    "startPage": read.startPage,
                    "endPage": read.endPage,
                    "ocrUsed": false,
                    "content": read.text,
                    "tip": "如需查看表格精确行列或图表文字，可对目标页传入 ocr:true；如需查其他页可传 startPage/endPage 或 query。"
                ]
                return (true, toJSON(out))
            }

            if ["png", "jpg", "jpeg", "heic", "webp"].contains(ext) {
                let ocrText = await engine.wikiStore.ocrDocument(note: note)
                let out: [String: Any] = [
                    "id": note.id,
                    "title": note.title,
                    "folder": note.folder,
                    "format": note.formatBadge,
                    "fileName": note.fileName,
                    "ocrUsed": true,
                    "content": ocrText.isEmpty ? "（未在图片中识别出文字）" : String(ocrText.prefix(10000))
                ]
                return (true, toJSON(out))
            }

            if ["docx", "xlsx", "pptx", "zip"].contains(ext) {
                let extracted = engine.wikiStore.readOfficeOrZipContent(note: note)
                let finalBody = extracted.isEmpty ? note.content : extracted
                let out: [String: Any] = [
                    "id": note.id,
                    "title": note.title,
                    "folder": note.folder,
                    "format": note.formatBadge,
                    "fileName": note.fileName,
                    "tags": note.tags,
                    "content": finalBody.isEmpty ? "（该文件未提取到可读文本内容）" : String(finalBody.prefix(12000))
                ]
                return (true, toJSON(out))
            }

            let out: [String: Any] = [
                "id": note.id,
                "title": note.title,
                "folder": note.folder,
                "format": note.formatBadge,
                "fileName": note.fileName,
                "tags": note.tags,
                "content": String(note.content.prefix(12000))
            ]
            return (true, toJSON(out))

        case "wiki_write":
            guard let title = args["title"] as? String, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let content = args["content"] as? String else {
                return (false, #"{"error":"缺少笔记标题或正文"}"#)
            }
            let id = (args["id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            let folder = (args["folder"] as? String) ?? "日常"
            let rawTags = (args["tags"] as? String) ?? ""
            let tags = rawTags
                .replacingOccurrences(of: "，", with: ",")
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let saved = engine.wikiStore.upsertNote(id: id, title: title, folder: folder, tags: tags, content: content)
            engine.refreshLocalWidgetSummary()
            return (true, toJSON(["ok": true, "id": saved.id, "title": saved.title, "folder": saved.folder]))

        case "wiki_update_meta":
            guard let key = args["id"] as? String, !key.isEmpty else {
                return (false, #"{"error":"缺少文档 ID 或标题"}"#)
            }
            guard let note = engine.wikiStore.note(byIdOrTitle: key) else {
                return (false, #"{"error":"未找到对应的本地文档"}"#)
            }
            let newTitle = (args["title"] as? String).flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } ?? note.title
            let newFolder = (args["folder"] as? String).flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } ?? note.folder
            let newTags: [String]
            if let rawTags = args["tags"] as? String, !rawTags.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                newTags = rawTags
                    .replacingOccurrences(of: "，", with: ",")
                    .split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
            } else {
                newTags = note.tags
            }
            var updatedContent = note.content
            if let append = (args["appendNote"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !append.isEmpty {
                let header = "\n\n---\n### AI 批注（\(InkordFmt.todayString())）\n"
                updatedContent = updatedContent.isEmpty ? "### AI 批注（\(InkordFmt.todayString())）\n\(append)" : (updatedContent + header + append)
            }
            let saved = engine.wikiStore.upsertNote(
                id: note.id,
                title: newTitle,
                folder: newFolder,
                tags: newTags,
                content: updatedContent,
                pinned: note.pinned
            )
            engine.refreshLocalWidgetSummary()
            return (true, toJSON(["ok": true, "id": saved.id, "title": saved.title, "folder": saved.folder, "tags": saved.tags]))

        case "wiki_delete":
            guard let id = args["id"] as? String, !id.isEmpty else {
                return (false, #"{"error":"缺少文档 ID"}"#)
            }
            let ok = engine.wikiStore.deleteNote(id: id)
            if ok { engine.refreshLocalWidgetSummary() }
            return ok ? (true, toJSON(["ok": true, "deletedId": id])) : (false, #"{"error":"未找到该文档"}"#)

        case "navigate_app":
            let target = (args["target"] as? String) ?? ""
            switch target {
            case "today":
                engine.todaySubSection = .overview
                engine.openStudioPanel(.today)
            case "ledger": engine.navigateToPersonal(.ledger)
            case "reminders": engine.openStudioPanel(.today, section: "reminders")
            case "calendar": engine.openStudioPanel(.today, section: "calendar")
            case "kitchen": engine.navigateToPersonal(.kitchen)
            case "ai": engine.openStudioPanel(.chat)
            case "wiki": engine.openStudioPanel(.wiki)
            case "account", "login": engine.openAccountCenter()
            case "settings": engine.openGlobalSettings()
            default: return (false, #"{"error":"未知页面目标"}"#)
            }
            return (true, toJSON(["ok": true, "navigatedTo": target]))

        case "memory_save":
            let cat = (args["category"] as? String) ?? "偏好"
            let content = (args["content"] as? String) ?? ""
            let replaces = args["replaces"] as? String
            if let saved = AgentMemoryStore.shared.upsert(category: cat, content: content, source: "tool", replaces: replaces) {
                engine.showToast("已记住：\(String(saved.content.prefix(24)))")
                return (true, toJSON(["ok": true, "id": saved.id, "category": saved.category, "content": saved.content]))
            }
            return (false, #"{"error":"记忆内容不能为空"}"#)

        case "memory_delete":
            let kw = (args["keyword"] as? String) ?? ""
            let removed = AgentMemoryStore.shared.deleteMatching(keyword: kw)
            if removed > 0 { engine.showToast("已清理 \(removed) 条长期记忆") }
            return (true, toJSON(["ok": true, "removed": removed]))

        case "memory_recall":
            let query = ((args["query"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let limit = min(10, max(1, (args["limit"] as? Int) ?? 5))
            let eps = AgentEpisodeStore.shared.recall(query: query, limit: limit).map { ep -> [String: Any] in
                [
                    "day": ep.day,
                    "topic": ep.topic,
                    "summary": ep.summary,
                    "decisions": ep.decisions,
                    "openTodos": ep.openTodos
                ]
            }
            let mems = AgentMemoryStore.shared.search(query: query, limit: limit).map { m -> [String: Any] in
                ["id": m.id, "category": m.category, "content": m.content, "pinned": m.isPinned]
            }
            let toks = MemoryRelevanceScorer.tokens(from: query)
            let matchedMsgs: [[String: Any]] = messages
                .filter { $0.role != "divider" && !$0.text.isEmpty }
                .map { ($0, MemoryRelevanceScorer.score(queryTokens: toks, haystack: $0.text)) }
                .filter { $0.1 > 0 }
                .sorted { ($0.1, $0.0.createdAt) > ($1.1, $1.0.createdAt) }
                .prefix(limit)
                .map { pair in
                    let m = pair.0
                    return [
                        "day": InkordFmt.todayString(Date(timeIntervalSince1970: m.createdAt)),
                        "role": m.role,
                        "snippet": String(m.text.prefix(260))
                    ]
                }
            return (true, toJSON([
                "ok": true,
                "query": query,
                "episodes": eps,
                "memories": mems,
                "historySnippets": matchedMsgs
            ]))

        case "kitchen_list_dishes":
            let catFilter = (args["category"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let kw = (args["keyword"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
            let list = engine.kitchenStore.dishes.filter { d in
                if !catFilter.isEmpty && catFilter != "全部" && d.category != catFilter { return false }
                if !kw.isEmpty {
                    let hay = "\(d.name) \(d.category) \(d.ingredients) \(d.notes)".lowercased()
                    if !hay.contains(kw) { return false }
                }
                return true
            }
            let dishRows: [[String: Any]] = list.prefix(40).map { d in
                [
                    "id": d.id,
                    "name": d.name,
                    "category": d.category,
                    "ingredients": d.ingredients,
                    "recipe": String(d.notes.prefix(1200)),
                    "favorite": d.favorite,
                    "hasPhoto": (d.imageBase64?.count ?? 0) > 100
                ]
            }
            let todayOrds: [[String: Any]] = engine.kitchenStore.todayOrders.prefix(6).map { o in
                ["id": o.id, "meal": o.meal, "status": o.statusEnum.label, "items": o.items.map(\.name).joined(separator: "、")]
            }
            let openWishes = engine.kitchenStore.wishes.filter { !$0.done }.prefix(10).map { $0.title }
            return (true, toJSON([
                "totalDishes": engine.kitchenStore.dishes.count,
                "matchedCount": dishRows.count,
                "dishes": dishRows,
                "todayOrders": todayOrds,
                "openWishes": openWishes
            ]))

        case "kitchen_upsert_dish":
            let rawName = (args["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !rawName.isEmpty else { return (false, #"{"error":"菜名不能为空"}"#) }
            let reqId = (args["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let existing: LocalKitchenDish? = {
                if let reqId, !reqId.isEmpty, let byId = engine.kitchenStore.dishes.first(where: { $0.id == reqId }) {
                    return byId
                }
                return engine.kitchenStore.dishes.first(where: { $0.name.caseInsensitiveCompare(rawName) == .orderedSame })
            }()
            let catRaw = (args["category"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let finalCat = !catRaw.isEmpty ? catRaw : (existing?.category ?? "家常菜")
            let finalIngredients: String = {
                if let ing = args["ingredients"] as? String {
                    let clean = ing.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty { return clean }
                }
                return existing?.ingredients ?? ""
            }()
            let finalRecipe: String = {
                if let rec = (args["recipe"] as? String) ?? (args["notes"] as? String) {
                    let clean = rec.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty { return clean }
                }
                return existing?.notes ?? ""
            }()
            let finalFav = (args["favorite"] as? Bool) ?? existing?.favorite ?? false
            let useAttachedPhoto = (args["useAttachedPhoto"] as? Bool) ?? false
            let clearPhoto = (args["clearPhoto"] as? Bool) ?? false
            let imageUrlStr = (args["imageUrl"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            var finalImageBase64: String? = clearPhoto ? nil : existing?.imageBase64
            var photoSourceUsed = clearPhoto ? "cleared" : (existing?.imageBase64 != nil ? "preserved" : "none")
            if !clearPhoto && useAttachedPhoto, let rawImg = latestAttachedImageData,
               let compressed = KitchenImageProcessor.compressForDishCover(rawImg) {
                finalImageBase64 = compressed
                photoSourceUsed = "attached"
            } else if !clearPhoto && !imageUrlStr.isEmpty, let imgData = await fetchImageBytes(urlString: imageUrlStr),
                      let compressed = KitchenImageProcessor.compressForDishCover(imgData) {
                finalImageBase64 = compressed
                photoSourceUsed = "url"
            }
            guard let saved = engine.kitchenStore.upsertDish(
                id: existing?.id,
                name: rawName,
                category: finalCat,
                ingredients: finalIngredients,
                notes: finalRecipe,
                favorite: finalFav,
                imageBase64: finalImageBase64
            ) else {
                return (false, #"{"error":"保存菜品失败"}"#)
            }
            if clearPhoto, let idx = engine.kitchenStore.dishes.firstIndex(where: { $0.id == saved.id }) {
                engine.kitchenStore.dishes[idx].imageBase64 = nil
                engine.kitchenStore.save()
            }
            if engine.hub.isLoggedIn && engine.hub.activeFamily != nil && engine.hub.familyKitchenSyncEnabled {
                Task { await engine.hub.syncFamilyKitchen(kitchen: engine.kitchenStore, engine: engine, silent: true) }
            }
            engine.showToast(existing == nil ? "AI 已新增菜品「\(saved.name)」" : "AI 已更新菜谱「\(saved.name)」")
            return (true, toJSON([
                "ok": true,
                "action": existing == nil ? "created" : "updated",
                "id": saved.id,
                "name": saved.name,
                "category": saved.category,
                "ingredients": saved.ingredients,
                "recipeLength": saved.notes.count,
                "photoStatus": photoSourceUsed,
                "hasPhoto": (finalImageBase64?.count ?? 0) > 100
            ]))

        case "kitchen_delete_dish":
            let key = (args["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !key.isEmpty else { return (false, #"{"error":"缺少菜品 ID 或菜名"}"#) }
            guard let target = engine.kitchenStore.dishes.first(where: { $0.id == key || $0.name.caseInsensitiveCompare(key) == .orderedSame }) else {
                return (false, #"{"error":"未在小厨房中找到该菜品"}"#)
            }
            engine.kitchenStore.deleteDish(id: target.id)
            if engine.hub.isLoggedIn && engine.hub.activeFamily != nil && engine.hub.familyKitchenSyncEnabled {
                Task { await engine.hub.syncFamilyKitchen(kitchen: engine.kitchenStore, engine: engine, silent: true) }
            }
            engine.showToast("已删除小厨房菜品「\(target.name)」")
            return (true, toJSON(["ok": true, "deletedId": target.id, "name": target.name]))

        case "kitchen_add_grocery":
            let seps = CharacterSet(charactersIn: "、，,;；\n")
            let dishNameList = ((args["dishNames"] as? String) ?? "")
                .components(separatedBy: seps)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let matchedDishes = dishNameList.compactMap { dn in
                engine.kitchenStore.dishes.first(where: { $0.name.caseInsensitiveCompare(dn) == .orderedSame || $0.name.contains(dn) })
            }
            var items = KitchenShoppingListBuilder.buildGroceryItems(from: matchedDishes)
            let extra = ((args["items"] as? String) ?? "")
                .components(separatedBy: seps)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            var seen = Set(items.map { $0.lowercased() })
            for x in extra where !seen.contains(x.lowercased()) {
                seen.insert(x.lowercased())
                items.append(x)
            }
            guard !items.isEmpty else {
                return (false, #"{"error":"未找到可加入采购清单的食材，请提供已有菜名或食材列表"}"#)
            }
            let added = engine.addGroceryItemsToReminders(items, listName: "采购清单")
            engine.showToast(added > 0 ? "已将 \(added) 项食材加入「采购清单」" : "所需食材已在「采购清单」中")
            return (true, toJSON(["ok": true, "addedCount": added, "totalItems": items.count, "items": items]))

        case "image_inspect_attached":
            guard let raw = latestAttachedImageData, let info = KitchenImageProcessor.inspect(raw) else {
                return (false, #"{"error":"当前对话中没有已附带的图片，请让用户先点击左下角图片按钮发送图片"}"#)
            }
            let ocr = await VisionDocumentOCR.ocrImageData(raw)
            return (true, toJSON([
                "ok": true,
                "width": info.width,
                "height": info.height,
                "orientation": info.orientation,
                "sizeKB": Int(info.sizeKB.rounded()),
                "ocrText": ocr.isEmpty ? "（未检测到印刷文字，通常为实物/菜品实拍图）" : String(ocr.prefix(3000))
            ]))

        case "image_attach_to_kitchen":
            let dishKey = (args["dishIdOrName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !dishKey.isEmpty else { return (false, #"{"error":"请指定目标菜品 ID 或菜名"}"#) }
            guard let idx = engine.kitchenStore.dishes.firstIndex(where: { $0.id == dishKey || $0.name.caseInsensitiveCompare(dishKey) == .orderedSame }) else {
                return (false, #"{"error":"未在小厨房中找到目标菜品，请先创建或核对菜名"}"#)
            }
            let source = ((args["source"] as? String) ?? "attached").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let cropSquare = (args["cropSquare"] as? Bool) ?? false
            let targetDish = engine.kitchenStore.dishes[idx]

            if source == "clear" {
                engine.kitchenStore.dishes[idx].imageBase64 = nil
                engine.kitchenStore.dishes[idx].updatedAt = Int64(Date().timeIntervalSince1970 * 1000)
                engine.kitchenStore.save()
                if engine.hub.isLoggedIn && engine.hub.activeFamily != nil && engine.hub.familyKitchenSyncEnabled {
                    Task { await engine.hub.syncFamilyKitchen(kitchen: engine.kitchenStore, engine: engine, silent: true) }
                }
                engine.showToast("已清除「\(targetDish.name)」封面图")
                return (true, toJSON(["ok": true, "dish": targetDish.name, "action": "cleared"]))
            }

            var rawImgData: Data? = nil
            if source == "wiki" {
                let wkKey = (args["wikiId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if let note = engine.wikiStore.note(byIdOrTitle: wkKey) {
                    rawImgData = try? Data(contentsOf: engine.wikiStore.fileURL(for: note))
                }
            } else if source == "url" {
                let u = (args["imageUrl"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                rawImgData = await fetchImageBytes(urlString: u)
            } else {
                rawImgData = latestAttachedImageData
            }
            guard let rawImgData,
                  let b64 = KitchenImageProcessor.compressForDishCover(rawImgData, cropSquare: cropSquare) else {
                return (false, #"{"error":"未获取到可用图片（请确认用户已在对话中附带图片，或提供了有效的知识库图片/HTTPS 图片链接）"}"#)
            }
            _ = engine.kitchenStore.upsertDish(
                id: targetDish.id,
                name: targetDish.name,
                category: targetDish.category,
                ingredients: targetDish.ingredients,
                notes: targetDish.notes,
                favorite: targetDish.favorite,
                imageBase64: b64
            )
            if engine.hub.isLoggedIn && engine.hub.activeFamily != nil && engine.hub.familyKitchenSyncEnabled {
                Task { await engine.hub.syncFamilyKitchen(kitchen: engine.kitchenStore, engine: engine, silent: true) }
            }
            engine.showToast("已将图片设为「\(targetDish.name)」封面图")
            return (true, toJSON([
                "ok": true,
                "dishId": targetDish.id,
                "dishName": targetDish.name,
                "source": source,
                "croppedSquare": cropSquare,
                "coverSizeKB": Int(Double(b64.count * 3 / 4) / 1024.0)
            ]))

        case "image_save_to_wiki":
            let title = (args["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !title.isEmpty else { return (false, #"{"error":"请提供图片标题"}"#) }
            let folder = (args["folder"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "图片资料"
            let rawTags = (args["tags"] as? String) ?? ""
            let tags = rawTags
                .replacingOccurrences(of: "，", with: ",")
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let noteText = (args["note"] as? String) ?? ""
            let imageUrlStr = (args["imageUrl"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            var rawImgData: Data? = nil
            if !imageUrlStr.isEmpty {
                rawImgData = await fetchImageBytes(urlString: imageUrlStr)
            } else {
                rawImgData = latestAttachedImageData
            }
            guard let rawImgData,
                  let jpgData = KitchenImageProcessor.compressForWiki(rawImgData) else {
                return (false, #"{"error":"当前没有可保存的图片，请让用户附带图片或提供有效 HTTPS 图片链接"}"#)
            }
            guard let saved = engine.wikiStore.saveImageData(jpgData, title: title, folder: folder.isEmpty ? "图片资料" : folder, tags: tags, noteText: noteText) else {
                return (false, #"{"error":"写入本地知识库图片失败"}"#)
            }
            engine.refreshLocalWidgetSummary()
            engine.showToast("已将图片存入知识库「\(saved.title)」")
            return (true, toJSON([
                "ok": true,
                "id": saved.id,
                "title": saved.title,
                "folder": saved.folder,
                "fileName": saved.fileName,
                "sizeKB": Int(Double(saved.fileSize ?? 0) / 1024.0)
            ]))

        case "skill_list":
            let rows: [[String: Any]] = AgentSkillStore.shared.skills.map { s in
                ["id": s.id, "name": s.name, "description": s.description, "triggers": s.triggers, "enabled": s.enabled]
            }
            return (true, toJSON(["count": rows.count, "skills": rows]))

        case "skill_read":
            let q = ((args["nameOrId"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard let sk = AgentSkillStore.shared.skills.first(where: { $0.id.lowercased() == q || $0.name.lowercased().contains(q) }) else {
                return (false, #"{"error":"未找到对应技能"}"#)
            }
            return (true, toJSON(["id": sk.id, "name": sk.name, "enabled": sk.enabled, "markdown": sk.toSkillMarkdown()]))

        case "skill_save":
            let name = ((args["name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let body = ((args["body"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !body.isEmpty else { return (false, #"{"error":"技能名称与正文不能为空"}"#) }
            let desc = (args["description"] as? String) ?? ""
            let trigs = ((args["triggers"] as? String) ?? "")
                .replacingOccurrences(of: "，", with: ",")
                .split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            let enabled = (args["enabled"] as? Bool) ?? true
            let saved = AgentSkillStore.shared.upsert(name: name, description: desc, triggers: trigs, body: body, enabled: enabled)
            engine.showToast("AI 已保存技能「\(saved.name)」")
            return (true, toJSON(["ok": true, "id": saved.id, "name": saved.name, "enabled": saved.enabled]))

        case "skill_toggle":
            let q = ((args["nameOrId"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let en = (args["enabled"] as? Bool) ?? true
            guard let sk = AgentSkillStore.shared.skills.first(where: { $0.id.lowercased() == q || $0.name.lowercased().contains(q) }) else {
                return (false, #"{"error":"未找到对应技能"}"#)
            }
            AgentSkillStore.shared.toggle(id: sk.id, enabled: en)
            return (true, toJSON(["ok": true, "name": sk.name, "enabled": en]))

        case "browser_visit":
            let urlStr = ((args["url"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let waitSec = (args["waitSeconds"] as? Double) ?? Double((args["waitSeconds"] as? Int) ?? 0)
            let js = args["evalJS"] as? String
            let runner = HeadlessWebBrowserRunner()
            let (ok, obj) = await runner.visitAndExtract(urlString: urlStr, waitSeconds: waitSec > 0 ? waitSec : 1.5, evalJS: js)
            return (ok, toJSON(obj))

        case "clipboard_read":
            return (true, toJSON(NativeDeviceBridge.readClipboard()))

        case "clipboard_write":
            let txt = (args["text"] as? String) ?? ""
            engine.showToast("AI 已复制到剪贴板")
            return (true, toJSON(NativeDeviceBridge.writeClipboard(txt)))

        case "contacts_search":
            let q = (args["query"] as? String) ?? ""
            let (ok, obj) = await NativeDeviceBridge.searchContacts(query: q)
            return (ok, toJSON(obj))

        case "shortcut_run":
            let sName = (args["name"] as? String) ?? ""
            let input = (args["inputText"] as? String) ?? ""
            let (ok, obj) = NativeDeviceBridge.runShortcut(name: sName, inputText: input)
            return (ok, toJSON(obj))

        case "device_status":
            return (true, toJSON(NativeDeviceBridge.deviceStatus()))

        case let mcpTool where mcpTool.hasPrefix("mcp__"):
            return await MCPClientManager.shared.callQualifiedTool(qualifiedName: mcpTool, arguments: args)

        default:
            return (false, #"{"error":"未知工具"}"#)
        }
    }

    // MARK: - Image Download Helper

    private func fetchImageBytes(urlString: String) async -> Data? {
        guard let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              data.count <= 10 * 1024 * 1024 else { return nil }
        return data
    }

    // MARK: - EventKit Calendar Native Helpers

    private func listCalendarEvents(days: Int) async -> (Bool, String) {
        do {
            guard try await eventStore.requestFullAccessToEvents() else {
                return (false, #"{"error":"未授予 iPhone 日历权限，请在 设置 → 墨序 开启日历访问"}"#)
            }
            let start = Date()
            let end = start.addingTimeInterval(Double(days) * 86400)
            let pred = eventStore.predicateForEvents(withStart: start, end: end, calendars: nil)
            let events = eventStore.events(matching: pred).prefix(25).map { ev -> [String: Any] in
                [
                    "title": ev.title ?? "",
                    "start": "\(InkordFmt.todayString(ev.startDate)) \(InkordFmt.hmString(ev.startDate))",
                    "end": InkordFmt.hmString(ev.endDate),
                    "calendar": ev.calendar?.title ?? ""
                ]
            }
            return (true, toJSON(["days": days, "events": events]))
        } catch {
            return (false, toJSON(["error": error.localizedDescription]))
        }
    }

    private func createCalendarEvent(title: String, date: String, time: String, durationMin: Int, notes: String) async -> (Bool, String) {
        do {
            guard try await eventStore.requestFullAccessToEvents() else {
                return (false, #"{"error":"未授予 iPhone 日历权限，请在 设置 → 墨序 开启日历访问"}"#)
            }
            let df = DateFormatter()
            df.calendar = Calendar(identifier: .gregorian)
            df.timeZone = InkordFmt.shanghaiTZ
            df.dateFormat = "yyyy-MM-dd HH:mm"
            guard let start = df.date(from: "\(date) \(time)") else {
                return (false, #"{"error":"日期或时间格式错误，应为 YYYY-MM-DD 与 HH:mm"}"#)
            }
            let ev = EKEvent(eventStore: eventStore)
            ev.title = title
            ev.startDate = start
            ev.endDate = start.addingTimeInterval(Double(durationMin) * 60)
            ev.notes = notes
            ev.calendar = eventStore.defaultCalendarForNewEvents
            try eventStore.save(ev, span: .thisEvent, commit: true)
            return (true, toJSON(["ok": true, "title": title, "start": "\(date) \(time)", "durationMin": durationMin]))
        } catch {
            return (false, toJSON(["error": error.localizedDescription]))
        }
    }

    // MARK: - JSON Helpers

    private func parseArgs(_ raw: String) -> [String: Any] {
        guard let d = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
            return [:]
        }
        return obj
    }

    private func formatArgsSummary(_ args: [String: Any]) -> String {
        args.keys.sorted().map { k in
            "\(k)=\(args[k] ?? "")"
        }.joined(separator: ", ")
    }

    private func toJSON(_ obj: Any) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: obj),
              let s = String(data: d, encoding: .utf8) else {
            return "{}"
        }
        return s
    }
}
