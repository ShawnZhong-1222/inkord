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

// MARK: - 4. AI Long-Term Memory Store (Persisted Locally, Auto-Injected)

struct AgentMemoryItem: Codable, Identifiable, Equatable {
    let id: String
    var category: String // 偏好 | 记账 | 饮食 | 习惯 | 备忘
    var content: String
    var updatedAt: Int64

    init(
        id: String = "mem_\(UUID().uuidString.prefix(8).lowercased())",
        category: String = "偏好",
        content: String,
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.id = id
        self.category = category
        self.content = content
        self.updatedAt = updatedAt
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
        items = decoded.sorted { $0.updatedAt > $1.updatedAt }
    }

    private func save() {
        guard let url = fileURL else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: url, options: .atomic)
        }
    }

    @discardableResult
    func upsert(category: String = "偏好", content: String) -> AgentMemoryItem? {
        let clean = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        let cleanCat = category.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "偏好" : category.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        if let idx = items.firstIndex(where: { $0.content.lowercased() == clean.lowercased() }) {
            items[idx].category = cleanCat
            items[idx].updatedAt = now
            let existing = items[idx]
            save()
            return existing
        }
        let item = AgentMemoryItem(category: cleanCat, content: clean, updatedAt: now)
        items.insert(item, at: 0)
        if items.count > 60 { items = Array(items.prefix(60)) }
        save()
        return item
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

    func promptInjectionBlock() -> String {
        guard !items.isEmpty else { return "" }
        let lines = items.prefix(25).map { "- [\($0.category)] \($0.content)" }.joined(separator: "\n")
        return "\n【用户长期记忆（跨对话生效）】\n\(lines)"
    }
}
