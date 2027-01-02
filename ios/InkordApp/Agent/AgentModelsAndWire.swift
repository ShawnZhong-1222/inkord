import Combine
import EventKit
import Foundation
import Security
import SwiftUI
import UIKit

// MARK: - Agent Provider & Config (Direct API Key Only)

enum AgentProviderMode: String, Codable, CaseIterable, Identifiable {
    case deepseekDirect = "deepseek_direct"
    case geminiOpenAI = "gemini_openai"
    case customOpenAI = "custom_openai"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .deepseekDirect: return "DeepSeek API 直连"
        case .geminiOpenAI: return "Gemini API（OpenAI 兼容）"
        case .customOpenAI: return "自定义 OpenAI / OpenRouter"
        }
    }

    var defaultEndpoint: String {
        switch self {
        case .deepseekDirect: return "https://api.deepseek.com/chat/completions"
        case .geminiOpenAI: return "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions"
        case .customOpenAI: return "https://openrouter.ai/api/v1/chat/completions"
        }
    }

    var defaultModel: String {
        switch self {
        case .deepseekDirect: return "deepseek-chat"
        case .geminiOpenAI: return "gemini-2.5-flash"
        case .customOpenAI: return "anthropic/claude-sonnet-4"
        }
    }

    var presetModels: [String] {
        switch self {
        case .deepseekDirect: return ["deepseek-chat", "deepseek-reasoner"]
        case .geminiOpenAI: return ["gemini-2.5-flash", "gemini-2.5-pro"]
        case .customOpenAI: return ["anthropic/claude-sonnet-4", "openai/gpt-4.1-mini", "deepseek/deepseek-r1"]
        }
    }
}

struct AgentSettings: Codable, Equatable {
    var provider: AgentProviderMode = .deepseekDirect
    var model: String = "deepseek-chat"
    var customBaseURL: String = "https://openrouter.ai/api/v1/chat/completions"
    var autoApproveRoutineWrites: Bool = false
    var showThinkingProcess: Bool = true
    var defaultThinkingLevel: ThinkingLevel = .medium
    var customSkillPrompt: String = ""

    enum CodingKeys: String, CodingKey {
        case provider, model, customBaseURL, autoApproveRoutineWrites, showThinkingProcess, defaultThinkingLevel, customSkillPrompt
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawProvider = (try? c.decode(String.self, forKey: .provider)) ?? AgentProviderMode.deepseekDirect.rawValue
        self.provider = AgentProviderMode(rawValue: rawProvider) ?? .deepseekDirect
        self.model = (try? c.decode(String.self, forKey: .model)) ?? self.provider.defaultModel
        self.customBaseURL = (try? c.decode(String.self, forKey: .customBaseURL)) ?? "https://openrouter.ai/api/v1/chat/completions"
        self.autoApproveRoutineWrites = (try? c.decode(Bool.self, forKey: .autoApproveRoutineWrites)) ?? false
        self.showThinkingProcess = (try? c.decode(Bool.self, forKey: .showThinkingProcess)) ?? true
        if let rawLvl = try? c.decode(String.self, forKey: .defaultThinkingLevel),
           let lvl = ThinkingLevel(rawValue: rawLvl) {
            self.defaultThinkingLevel = lvl
        } else {
            self.defaultThinkingLevel = self.showThinkingProcess ? .medium : .off
        }
        self.customSkillPrompt = (try? c.decode(String.self, forKey: .customSkillPrompt)) ?? ""
    }
}

enum KeychainAgentKeyStore {
    private static let service = "com.zhshly01.inkord.agent.apikey.v1"
    private static let account = "byok"

    static func save(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        guard !trimmed.isEmpty else { return }
        var attrs = query
        attrs[kSecValueData as String] = Data(trimmed.utf8)
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(attrs as CFDictionary, nil)
    }

    static func load() -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let str = String(data: data, encoding: .utf8) else {
            return ""
        }
        return str
    }
}

struct AgentQuotaSnapshot: Equatable {
    var hasBalance: Bool = false
    var currencySymbol: String = "¥"
    var remainingAmount: Double = 0
    var detailLine: String = "点击刷新查询账户余额"
    var providerLabel: String = ""
    var updatedAtLabel: String = ""

    var isLow: Bool {
        guard hasBalance else { return false }
        if currencySymbol == "¥" { return remainingAmount < 5.0 }
        return remainingAmount < 1.0
    }

    func shortPillLabel(todayTokens: Int, hasKey: Bool) -> String {
        if !hasKey { return "未配Key" }
        if hasBalance {
            return String(format: "%@%.2f", currencySymbol, remainingAmount)
        }
        if todayTokens > 0 {
            return "今日 \(Self.formatTokens(todayTokens))"
        }
        return "额度 --"
    }

    static func formatTokens(_ count: Int) -> String {
        if count >= 1_000_000 { return String(format: "%.2fM", Double(count) / 1_000_000.0) }
        if count >= 1_000 { return String(format: "%.1fk", Double(count) / 1_000.0) }
        return "\(count)"
    }
}

enum AgentQuotaParser {
    static func parseDeepSeekBalance(_ data: Data, providerLabel: String, timeLabel: String) -> AgentQuotaSnapshot? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let infos = obj["balance_infos"] as? [[String: Any]], !infos.isEmpty else {
            return nil
        }
        let chosen = infos.first(where: { ($0["currency"] as? String)?.uppercased() == "CNY" }) ?? infos[0]
        let cur = (chosen["currency"] as? String)?.uppercased() ?? "CNY"
        let sym = cur == "USD" ? "$" : "¥"
        let total = Double("\(chosen["total_balance"] ?? "0")") ?? 0
        let topped = Double("\(chosen["topped_up_balance"] ?? "0")") ?? 0
        let granted = Double("\(chosen["granted_balance"] ?? "0")") ?? 0
        let detail = String(format: "总余额 %@%.2f（充值 %@%.2f · 赠送 %@%.2f）", sym, total, sym, topped, sym, granted)
        return AgentQuotaSnapshot(
            hasBalance: true,
            currencySymbol: sym,
            remainingAmount: total,
            detailLine: detail,
            providerLabel: providerLabel,
            updatedAtLabel: timeLabel
        )
    }

    static func parseOpenRouterCredits(_ data: Data, providerLabel: String, timeLabel: String) -> AgentQuotaSnapshot? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = obj["data"] as? [String: Any] else {
            return nil
        }
        if let total = d["total_credits"] as? Double {
            let used = (d["total_usage"] as? Double) ?? 0
            let rem = max(0, total - used)
            return AgentQuotaSnapshot(
                hasBalance: true,
                currencySymbol: "$",
                remainingAmount: rem,
                detailLine: String(format: "剩余 $%.2f（总额 $%.2f · 已用 $%.2f）", rem, total, used),
                providerLabel: providerLabel,
                updatedAtLabel: timeLabel
            )
        }
        if let rem = d["limit_remaining"] as? Double {
            let used = (d["usage"] as? Double) ?? 0
            let lim = (d["limit"] as? Double) ?? (rem + used)
            return AgentQuotaSnapshot(
                hasBalance: true,
                currencySymbol: "$",
                remainingAmount: rem,
                detailLine: String(format: "Key 剩余 $%.2f（限额 $%.2f · 已用 $%.2f）", rem, lim, used),
                providerLabel: providerLabel,
                updatedAtLabel: timeLabel
            )
        }
        return nil
    }

    static func parseOneAPIBilling(subData: Data, usageData: Data?, providerLabel: String, timeLabel: String) -> AgentQuotaSnapshot? {
        guard let sub = try? JSONSerialization.jsonObject(with: subData) as? [String: Any],
              let hardLimit = (sub["hard_limit_usd"] as? Double) ?? (sub["system_hard_limit_usd"] as? Double),
              hardLimit > 0 else {
            return nil
        }
        var usedUsd = 0.0
        if let uData = usageData,
           let uObj = try? JSONSerialization.jsonObject(with: uData) as? [String: Any],
           let totalUsageCents = uObj["total_usage"] as? Double {
            usedUsd = totalUsageCents / 100.0
        }
        let rem = max(0, hardLimit - usedUsd)
        return AgentQuotaSnapshot(
            hasBalance: true,
            currencySymbol: "$",
            remainingAmount: rem,
            detailLine: String(format: "剩余 $%.2f（总额 $%.2f · 已用 $%.2f）", rem, hardLimit, usedUsd),
            providerLabel: providerLabel,
            updatedAtLabel: timeLabel
        )
    }
}

// MARK: - Chat & Tool Call Models

struct AgentToolTrace: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let argumentsSummary: String
    let resultSummary: String
    let succeeded: Bool
}

struct AgentChatMessage: Codable, Identifiable, Equatable {
    let id: String
    let role: String // "user" | "assistant" | "divider"
    var text: String
    var reasoning: String?
    var toolTraces: [AgentToolTrace]
    let createdAt: Double
    var attachmentNote: String?
    var learnedMemories: [String]?

    var isTopicDivider: Bool { role == "divider" }

    init(
        id: String,
        role: String,
        text: String,
        reasoning: String? = nil,
        toolTraces: [AgentToolTrace],
        createdAt: Double,
        attachmentNote: String? = nil,
        learnedMemories: [String]? = nil
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.reasoning = reasoning
        self.toolTraces = toolTraces
        self.createdAt = createdAt
        self.attachmentNote = attachmentNote
        self.learnedMemories = learnedMemories
    }
}

struct AgentConversation: Codable, Identifiable, Equatable {
    let id: String
    var title: String
    var messages: [AgentChatMessage]
    let createdAt: Double
    var updatedAt: Double
    var thinkingLevel: ThinkingLevel? = nil
    var compactedSummary: String? = nil
    var compactedBeforeCount: Int? = nil
    var lastPromptTokens: Int? = nil
}

struct PendingToolApproval: Identifiable, Equatable {
    let id: String
    let toolName: String
    let title: String
    let detail: String
    let isDestructive: Bool
}

// MARK: - OpenAI Compatible Wire Types (Streaming + Non-Streaming)

struct WireToolCall: Codable {
    struct WireFunction: Codable {
        let name: String
        let arguments: String
    }
    let id: String
    let type: String?
    let function: WireFunction
}

struct WireAssistantMessage: Codable {
    let role: String?
    let content: String?
    let reasoning_content: String?
    let tool_calls: [WireToolCall]?
}

struct WireUsage: Codable {
    let prompt_tokens: Int?
    let completion_tokens: Int?
    let total_tokens: Int?
}

struct WireChatResponse: Codable {
    struct Choice: Codable {
        let message: WireAssistantMessage?
    }
    let ok: Bool?
    let message: WireAssistantMessage?
    let choices: [Choice]?
    let usage: WireUsage?
    let error: WireErrorObj?

    struct WireErrorObj: Codable {
        let message: String?
    }
}

struct WireStreamChunk: Codable {
    struct ToolCallDelta: Codable {
        struct FunctionDelta: Codable {
            let name: String?
            let arguments: String?
        }
        let index: Int?
        let id: String?
        let type: String?
        let function: FunctionDelta?
    }

    struct Delta: Codable {
        let content: String?
        let reasoning_content: String?
        let reasoning: String?
        let tool_calls: [ToolCallDelta]?
    }

    struct Choice: Codable {
        let delta: Delta?
        let message: WireAssistantMessage?
        let finish_reason: String?
    }

    let choices: [Choice]?
    let usage: WireUsage?
}

// MARK: - Inline <think>...</think> Splitter & Web Search RSS Parser

enum AgentStreamHelpers {
    /// Splits raw text containing optional `<think>...</think>` blocks into `(reasoning, answer)`
    /// cleanly even mid-stream when `</think>` has not closed yet.
    static func splitThinkTags(_ raw: String) -> (reasoning: String, answer: String) {
        guard raw.contains("<think>") else {
            return ("", raw)
        }
        var reasoningParts: [String] = []
        var answerParts: [String] = []
        var cursor = raw.startIndex

        while cursor < raw.endIndex {
            if let openRange = raw.range(of: "<think>", range: cursor..<raw.endIndex) {
                if openRange.lowerBound > cursor {
                    answerParts.append(String(raw[cursor..<openRange.lowerBound]))
                }
                let afterOpen = openRange.upperBound
                if let closeRange = raw.range(of: "</think>", range: afterOpen..<raw.endIndex) {
                    reasoningParts.append(String(raw[afterOpen..<closeRange.lowerBound]))
                    cursor = closeRange.upperBound
                } else {
                    // Still streaming inside <think>
                    reasoningParts.append(String(raw[afterOpen..<raw.endIndex]))
                    cursor = raw.endIndex
                }
            } else {
                answerParts.append(String(raw[cursor..<raw.endIndex]))
                break
            }
        }
        let r = reasoningParts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let a = answerParts.joined().trimmingCharacters(in: .newlines)
        return (r, a)
    }

    /// Parses Bing RSS XML search items cleanly without external dependencies.
    static func parseBingRSSItems(_ xml: String, limit: Int = 5) -> [[String: String]] {
        guard let itemRegex = try? NSRegularExpression(pattern: #"<item>([\s\S]*?)</item>"#) else {
            return []
        }
        let ns = xml as NSString
        let matches = itemRegex.matches(in: xml, range: NSRange(location: 0, length: ns.length))
        var results: [[String: String]] = []

        func extractTag(_ tag: String, from block: String) -> String {
            guard let rx = try? NSRegularExpression(pattern: "<\(tag)>([\\s\\S]*?)</\(tag)>") else { return "" }
            let bns = block as NSString
            guard let m = rx.firstMatch(in: block, range: NSRange(location: 0, length: bns.length)),
                  m.numberOfRanges > 1 else { return "" }
            var val = bns.substring(with: m.range(at: 1))
            val = val.replacingOccurrences(of: "<![CDATA[", with: "")
                .replacingOccurrences(of: "]]>", with: "")
                .replacingOccurrences(of: "&amp;", with: "&")
                .replacingOccurrences(of: "&lt;", with: "<")
                .replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&quot;", with: "\"")
                .replacingOccurrences(of: "&#39;", with: "'")
                .replacingOccurrences(of: "&apos;", with: "'")
                .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return val
        }

        for m in matches {
            if results.count >= limit { break }
            let block = ns.substring(with: m.range(at: 1))
            let title = extractTag("title", from: block)
            let link = extractTag("link", from: block)
            let desc = extractTag("description", from: block)
            if !title.isEmpty {
                results.append([
                    "title": title,
                    "url": link,
                    "snippet": String(desc.prefix(240))
                ])
            }
        }
        return results
    }

    /// Strips `<script>`, `<style>`, and HTML tags to clean readable plain text for `web_fetch`.
    static func stripHTMLToReadableText(_ html: String, maxChars: Int = 8000) -> (title: String, text: String) {
        var pageTitle = ""
        if let rx = try? NSRegularExpression(pattern: #"<title[^>]*>([\s\S]*?)</title>"#, options: [.caseInsensitive]) {
            let ns = html as NSString
            if let m = rx.firstMatch(in: html, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges > 1 {
                pageTitle = decodeHTMLEntities(ns.substring(with: m.range(at: 1)))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        var working = html
        let stripPatterns = [
            #"<script\b[\s\S]*?</script>"#,
            #"<style\b[\s\S]*?</style>"#,
            #"<noscript\b[\s\S]*?</noscript>"#,
            #"<svg\b[\s\S]*?</svg>"#,
            #"<!--[\s\S]*?-->"#
        ]
        for pat in stripPatterns {
            working = working.replacingOccurrences(of: pat, with: " ", options: [.regularExpression, .caseInsensitive])
        }
        working = working
            .replacingOccurrences(of: #"</?(?:p|div|br|li|tr|h[1-6]|section|article|blockquote)\b[^>]*>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        working = decodeHTMLEntities(working)

        let lines = working
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.replacingOccurrences(of: #"[ \t]+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let joined = lines.joined(separator: "\n")
        return (pageTitle, String(joined.prefix(maxChars)))
    }

    private static func decodeHTMLEntities(_ s: String) -> String {
        s.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
    }
}
