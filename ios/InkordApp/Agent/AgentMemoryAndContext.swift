import Foundation
import SwiftUI
import UIKit
import UserNotifications

// MARK: - 3. AI Context Window Budget & Token Estimator

struct ContextUsageSnapshot: Equatable {
    let usedTokens: Int
    let maxTokens: Int
    let isMeasured: Bool

    var ratio: Double {
        guard maxTokens > 0 else { return 0 }
        return min(1.0, Double(usedTokens) / Double(maxTokens))
    }

    var percentInt: Int {
        Int((ratio * 100.0).rounded())
    }

    var shortLabel: String {
        "\(Self.fmtK(usedTokens))/\(Self.fmtK(maxTokens)) · \(percentInt)%"
    }

    var tintColor: Color {
        if ratio >= 0.85 { return .red }
        if ratio >= 0.70 { return .orange }
        return .secondary
    }

    static func fmtK(_ n: Int) -> String {
        if n >= 1_000_000 { return String(format: "%.1fM", Double(n) / 1_000_000.0) }
        if n >= 1_000 { return String(format: "%.1fk", Double(n) / 1_000.0) }
        return "\(n)"
    }
}

enum ContextWindowBudget {
    static func maxTokens(for model: String, provider: AgentProviderMode) -> Int {
        let m = model.lowercased()
        if m.contains("gemini-2.5") || m.contains("gemini-2.0") || m.contains("gemini-1.5") { return 1_000_000 }
        if m.contains("gpt-4.1") || m.contains("gpt-5") { return 400_000 }
        if m.contains("claude") { return 200_000 }
        if m.contains("deepseek") { return 128_000 }
        if m.contains("qwen") || m.contains("kimi") { return 128_000 }
        switch provider {
        case .geminiOpenAI: return 1_000_000
        case .deepseekDirect: return 128_000
        case .customOpenAI: return 128_000
        }
    }

    static func estimateTokens(text: String) -> Int {
        guard !text.isEmpty else { return 0 }
        var cjk = 0
        var other = 0
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) || (0x3000...0x303F).contains(v) || (0xFF00...0xFFEF).contains(v) {
                cjk += 1
            } else {
                other += 1
            }
        }
        return max(1, Int(Double(cjk) * 0.72 + Double(other) * 0.28))
    }

    static func estimateConversation(
        systemPrompt: String,
        compactedSummary: String?,
        activeMessages: [AgentChatMessage],
        measuredPromptTokens: Int?,
        model: String,
        provider: AgentProviderMode
    ) -> ContextUsageSnapshot {
        let limit = maxTokens(for: model, provider: provider)
        var est = estimateTokens(text: systemPrompt) + 600 // tools schema overhead
        if let sum = compactedSummary, !sum.isEmpty {
            est += estimateTokens(text: sum) + 40
        }
        for m in activeMessages {
            est += estimateTokens(text: m.text) + 12
            if let r = m.reasoning, !r.isEmpty {
                est += min(400, estimateTokens(text: r) / 4)
            }
            for tr in m.toolTraces {
                est += estimateTokens(text: tr.resultSummary) + 20
            }
        }
        if let measured = measuredPromptTokens, measured > 0 {
            return ContextUsageSnapshot(usedTokens: max(measured, est), maxTokens: limit, isMeasured: measured >= est)
        }
        return ContextUsageSnapshot(usedTokens: est, maxTokens: limit, isMeasured: false)
    }
}

// MARK: - 4. AI Three-Tier Memory OS (L3 Semantic Profile + L2 Episodic Timeline)

struct AgentMemoryItem: Codable, Identifiable, Equatable {
    let id: String
    var category: String // 档案 | 偏好 | 项目 | 人际 | 规则 | 记账 | 饮食 | 习惯 | 备忘
    var content: String
    var updatedAt: Int64
    var pinned: Bool?
    var source: String? // "auto" | "tool" | "manual"

    var isPinned: Bool { pinned ?? false }

    init(
        id: String = "mem_\(UUID().uuidString.prefix(8).lowercased())",
        category: String = "偏好",
        content: String,
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        pinned: Bool? = false,
        source: String? = "tool"
    ) {
        self.id = id
        self.category = category
        self.content = content
        self.updatedAt = updatedAt
        self.pinned = pinned
        self.source = source
    }
}

struct AgentEpisodeCard: Codable, Identifiable, Equatable {
    let id: String
    let day: String
    var topic: String
    var summary: String
    var decisions: [String]
    var openTodos: [String]
    let createdAt: Int64

    init(
        id: String = "ep_\(UUID().uuidString.prefix(8).lowercased())",
        day: String = InkordFmt.todayString(),
        topic: String,
        summary: String,
        decisions: [String] = [],
        openTodos: [String] = [],
        createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.id = id
        self.day = day
        self.topic = topic
        self.summary = summary
        self.decisions = decisions
        self.openTodos = openTodos
        self.createdAt = createdAt
    }
}

enum MemoryRelevanceScorer {
    static func tokens(from raw: String) -> [String] {
        let lower = raw.lowercased()
        let pieces = lower.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 2 }
        var out = Set(pieces)
        // Also extract 2-char CJK bigrams for accurate Chinese recall
        let cjkChars = lower.unicodeScalars.filter { (0x4E00...0x9FFF).contains($0.value) }.map { Character($0) }
        if cjkChars.count >= 2 {
            for i in 0..<(cjkChars.count - 1) {
                out.insert(String([cjkChars[i], cjkChars[i + 1]]))
            }
        }
        return Array(out)
    }

    static func score(queryTokens: [String], haystack: String) -> Int {
        guard !queryTokens.isEmpty else { return 0 }
        let low = haystack.lowercased()
        var hits = 0
        for tk in queryTokens where low.contains(tk) {
            hits += tk.count >= 3 ? 3 : 2
        }
        return hits
    }
}

@MainActor
final class AgentMemoryStore: ObservableObject {
    static let shared = AgentMemoryStore()

    @Published var items: [AgentMemoryItem] = []

    private var fileURL: URL? {
        if let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: InkordConfig.resolvedGroupID) {
            return group.appendingPathComponent("inkord-agent-memories.json")
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Inkord/inkord-agent-memories.json")
    }

    init() {
        load()
    }

    func load() {
        guard let url = fileURL,
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([AgentMemoryItem].self, from: data) else {
            return
        }
        items = decoded.sorted { ($0.isPinned ? 1 : 0, $0.updatedAt) > ($1.isPinned ? 1 : 0, $1.updatedAt) }
    }

    private func save() {
        guard let url = fileURL else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: url, options: .atomic)
        }
    }

    @discardableResult
    func upsert(
        category: String = "偏好",
        content: String,
        pinned: Bool? = nil,
        source: String = "tool",
        replaces: String? = nil
    ) -> AgentMemoryItem? {
        let clean = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        let cleanCat = category.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "偏好" : category.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = Int64(Date().timeIntervalSince1970 * 1000)

        // Conflict replacement: remove outdated memory if explicitly superseded
        if let rep = replaces?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), rep.count >= 2 {
            items.removeAll { $0.content.lowercased().contains(rep) && $0.content.lowercased() != clean.lowercased() }
        }

        if let idx = items.firstIndex(where: { $0.content.lowercased() == clean.lowercased() }) {
            items[idx].category = cleanCat
            items[idx].updatedAt = now
            if let p = pinned { items[idx].pinned = p }
            let existing = items[idx]
            sortAndTrim()
            save()
            return existing
        }
        let item = AgentMemoryItem(category: cleanCat, content: clean, updatedAt: now, pinned: pinned ?? false, source: source)
        items.insert(item, at: 0)
        sortAndTrim()
        save()
        return item
    }

    private func sortAndTrim() {
        items.sort { ($0.isPinned ? 1 : 0, $0.updatedAt) > ($1.isPinned ? 1 : 0, $1.updatedAt) }
        if items.count > 120 { items = Array(items.prefix(120)) }
    }

    func togglePin(id: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].pinned = !items[idx].isPinned
        sortAndTrim()
        save()
    }

    func delete(id: String) {
        items.removeAll { $0.id == id }
        save()
    }

    func deleteMatching(keyword: String) -> Int {
        let q = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return 0 }
        let before = items.count
        items.removeAll { $0.id == keyword || $0.content.lowercased().contains(q) }
        if items.count != before { save() }
        return before - items.count
    }

    func search(query: String, limit: Int = 10) -> [AgentMemoryItem] {
        let toks = MemoryRelevanceScorer.tokens(from: query)
        guard !toks.isEmpty else { return Array(items.prefix(limit)) }
        return items
            .map { ($0, MemoryRelevanceScorer.score(queryTokens: toks, haystack: "\($0.category) \($0.content)")) }
            .filter { $0.1 > 0 }
            .sorted { ($0.1, $0.0.updatedAt) > ($1.1, $1.0.updatedAt) }
            .prefix(limit)
            .map(\.0)
    }

    /// Dynamic Top-K prompt injection: always includes core (pinned / 规则 / 档案) up to 10,
    /// plus up to 12 query-relevant or most-recent memories.
    func promptInjectionBlock(forQuery query: String = "") -> String {
        guard !items.isEmpty else { return "" }
        let coreCats: Set<String> = ["规则", "档案"]
        let core = items.filter { $0.isPinned || coreCats.contains($0.category) }.prefix(10)
        let coreIds = Set(core.map(\.id))
        let rest = items.filter { !coreIds.contains($0.id) }
        let toks = MemoryRelevanceScorer.tokens(from: query)
        let dynamicRest: [AgentMemoryItem] = {
            if toks.isEmpty {
                return Array(rest.prefix(12))
            }
            let scored = rest.map { item -> (AgentMemoryItem, Int) in
                let s = MemoryRelevanceScorer.score(queryTokens: toks, haystack: "\(item.category) \(item.content)")
                return (item, s)
            }
            let matched = scored.filter { $0.1 > 0 }.sorted { ($0.1, $0.0.updatedAt) > ($1.1, $1.0.updatedAt) }.map(\.0)
            let matchedIds = Set(matched.map(\.id))
            let fallbackRecent = rest.filter { !matchedIds.contains($0.id) }
            return Array((matched + fallbackRecent).prefix(12))
        }()
        let selected = Array(core) + dynamicRest
        let lines = selected.map { "- [\($0.category)\($0.isPinned ? "·置顶" : "")] \($0.content)" }.joined(separator: "\n")
        return "\n【L3 用户长期记忆档案（共 \(items.count) 条，已动态注入最相关 \(selected.count) 条）】\n\(lines)"
    }
}

@MainActor
final class AgentEpisodeStore: ObservableObject {
    static let shared = AgentEpisodeStore()

    @Published var episodes: [AgentEpisodeCard] = []

    private var fileURL: URL? {
        if let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: InkordConfig.resolvedGroupID) {
            return group.appendingPathComponent("inkord-agent-episodes-v1.json")
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Inkord/inkord-agent-episodes-v1.json")
    }

    init() {
        load()
    }

    func load() {
        guard let url = fileURL,
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([AgentEpisodeCard].self, from: data) else {
            return
        }
        episodes = decoded.sorted { $0.createdAt > $1.createdAt }
    }

    private func save() {
        guard let url = fileURL else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(episodes) {
            try? data.write(to: url, options: .atomic)
        }
    }

    @discardableResult
    func add(_ card: AgentEpisodeCard) -> AgentEpisodeCard {
        episodes.insert(card, at: 0)
        if episodes.count > 120 { episodes = Array(episodes.prefix(120)) }
        save()
        return card
    }

    func delete(id: String) {
        episodes.removeAll { $0.id == id }
        save()
    }

    func recall(query: String, limit: Int = 5) -> [AgentEpisodeCard] {
        let toks = MemoryRelevanceScorer.tokens(from: query)
        guard !toks.isEmpty else { return Array(episodes.prefix(limit)) }
        return episodes
            .map { ep -> (AgentEpisodeCard, Int) in
                let hay = "\(ep.day) \(ep.topic) \(ep.summary) \(ep.decisions.joined(separator: " ")) \(ep.openTodos.joined(separator: " "))"
                return (ep, MemoryRelevanceScorer.score(queryTokens: toks, haystack: hay))
            }
            .filter { $0.1 > 0 }
            .sorted { ($0.1, $0.0.createdAt) > ($1.1, $1.0.createdAt) }
            .prefix(limit)
            .map(\.0)
    }

    func recentPromptBlock(limit: Int = 3) -> String {
        guard !episodes.isEmpty else { return "" }
        let lines = episodes.prefix(limit).map { ep in
            let dec = ep.decisions.isEmpty ? "" : " | 决定：\(ep.decisions.prefix(2).joined(separator: "；"))"
            return "- [\(ep.day)] 《\(ep.topic)》：\(String(ep.summary.prefix(120)))\(dec)"
        }.joined(separator: "\n")
        return "\n【L2 近期话题纪要（共 \(episodes.count) 篇，如需回忆更早细节请调用 memory_recall）】\n\(lines)"
    }
}
