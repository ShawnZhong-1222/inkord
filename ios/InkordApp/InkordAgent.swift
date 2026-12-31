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
    let role: String // "user" | "assistant"
    var text: String
    var reasoning: String?
    var toolTraces: [AgentToolTrace]
    let createdAt: Double
    var attachmentNote: String?

    init(
        id: String,
        role: String,
        text: String,
        reasoning: String? = nil,
        toolTraces: [AgentToolTrace],
        createdAt: Double,
        attachmentNote: String? = nil
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.reasoning = reasoning
        self.toolTraces = toolTraces
        self.createdAt = createdAt
        self.attachmentNote = attachmentNote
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

// MARK: - Tool Schema Registry (19 Local-First + Document Intelligence + Web Tools)

enum InkordAgentTools {
    static let readOnlyTools: Set<String> = [
        "web_search", "web_fetch", "get_today_overview", "ledger_query",
        "reminders_list", "reminder_send_family", "reminder_family_status", "calendar_list_events", "calendar_list_marks",
        "wiki_list", "wiki_search", "wiki_outline", "wiki_read", "navigate_app",
        "memory_save", "memory_delete",
        "kitchen_list_dishes", "image_inspect_attached"
    ]

    static let destructiveTools: Set<String> = ["ledger_delete", "wiki_delete", "kitchen_delete_dish"]

    static func displayTitle(for name: String) -> String {
        switch name {
        case "web_search": return "联网搜索"
        case "web_fetch": return "抓取网页正文"
        case "get_today_overview": return "查看今日总览"
        case "ledger_query": return "查询账单与预算"
        case "ledger_add": return "记录一笔账单"
        case "ledger_delete": return "删除账单"
        case "reminders_list": return "查看系统提醒"
        case "reminder_add": return "新建系统提醒"
        case "reminder_send_family": return "准备互发提醒"
        case "reminder_family_status": return "查看家庭提醒状态"
        case "calendar_list_events": return "查询系统日历"
        case "calendar_add_event": return "新建系统日历日程"
        case "calendar_list_marks": return "查询墨序行事历与排班"
        case "calendar_import_batch": return "批量导入日历行程/行事历"
        case "planner_add": return "新增今日待办/日程"
        case "wiki_list": return "列出本地知识库"
        case "wiki_search": return "搜索本地知识库"
        case "wiki_outline": return "查看 PDF 目录大纲"
        case "wiki_read": return "阅读/OCR 本地文档"
        case "wiki_write": return "新建/编辑本地笔记"
        case "wiki_update_meta": return "整理/批注本地文档"
        case "wiki_delete": return "删除本地文档"
        case "navigate_app": return "跳转 App 页面"
        case "memory_save": return "记住长期偏好"
        case "memory_delete": return "忘记偏好记录"
        case "kitchen_list_dishes": return "查看小厨房菜单"
        case "kitchen_upsert_dish": return "编辑/新增小厨房菜谱"
        case "kitchen_delete_dish": return "删除小厨房菜品"
        case "kitchen_add_grocery": return "生成买菜清单到提醒"
        case "image_inspect_attached": return "检查附带图片信息"
        case "image_attach_to_kitchen": return "设置小厨房菜品图片"
        case "image_save_to_wiki": return "保存图片到知识库"
        default: return name
        }
    }

    static var openAIToolsSchema: [[String: Any]] {
        [
            tool("web_search", "联网搜索最新资讯、技术文档、芯片资料、天气、价格与教程（返回网页标题、摘要与链接）", [
                "query": prop("string", "搜索关键词，尽量简洁精准"),
                "limit": prop("integer", "可选，返回条数 1~8，默认 5")
            ], required: ["query"]),
            tool("web_fetch", "抓取并阅读指定 HTTPS 网页的完整正文文本（可配合 web_search 深入查看技术文章或在线文档内容）", [
                "url": prop("string", "完整的 https:// 网页地址")
            ], required: ["url"]),
            tool("get_today_overview", "获取今天日期、待办日程、本月支出预算、净资产、未完成提醒与本地知识库概况", [:]),
            tool("ledger_query", "按月份、分类或关键词查询本机记账流水、月度收支、预算剩余及各账户余额", [
                "month": prop("string", "可选，月份 YYYY-MM，默认当前月"),
                "keyword": prop("string", "可选，按分类/备注/账户筛选")
            ]),
            tool("ledger_add", "在墨序本地账本中记录一笔支出、收入或转账，并自动更新账户余额", [
                "kind": prop("string", "expense(支出) | income(收入) | transfer(转账)"),
                "amount": prop("number", "金额（元，必须大于0）"),
                "category": prop("string", "分类名，如 餐饮/交通/生活/住房/娱乐/工资"),
                "account": prop("string", "账户名，如 微信/支付宝/银行卡/现金/信用卡"),
                "toAccount": prop("string", "仅转账时填转入账户名"),
                "day": prop("string", "可选，日期 YYYY-MM-DD，默认今天"),
                "note": prop("string", "可选，备注说明")
            ], required: ["kind", "amount"]),
            tool("ledger_delete", "按账单 ID 删除一笔账单并自动回退账户余额", [
                "id": prop("string", "账单 ID")
            ], required: ["id"]),
            tool("reminders_list", "查看统一的「提醒事项」列表（含日期、具体时间与循环周期）", [
                "onlyOpen": prop("boolean", "可选，true 仅看未完成，默认 true")
            ]),
            tool("reminder_send_family", "仅在用户明确要求给家庭成员发提醒时调用。准备独立家庭提醒确认页，用户点击发送后才发送，不修改私人提醒列表。", [
                "recipient": prop("string", "家庭成员姓名；仅有一个其他成员时可省略"),
                "title": prop("string", "要发给对方的简短提醒标题"),
                "note": prop("string", "可选备注"),
                "dueDate": prop("string", "可选日期 YYYY-MM-DD"),
                "dueTime": prop("string", "可选时间 HH:mm，需有日期")
            ], required: ["title"]),
            tool("reminder_family_status", "查看本人发给家庭成员或收到的提醒及对方是否完成，不读取任何其他人的私人待办", [:]),
            tool("reminder_add", "新建一条提醒事项（已合并旧今日待办/日程），支持设置日期、具体时间（到点推送通知）与每 N 天循环重复（如每 3 天、每 7 天）", [
                "title": prop("string", "提醒标题"),
                "listName": prop("string", "可选，清单名，默认 提醒事项"),
                "dueDate": prop("string", "可选，截止日期 YYYY-MM-DD，默认今天"),
                "dueTime": prop("string", "可选，具体提醒时间 HH:mm（如 14:30），填了会自动排本机定时通知"),
                "repeatEveryDays": prop("integer", "可选，循环周期天数（如 1=每天，3=每3天，7=每7天，0=不重复）")
            ], required: ["title"]),
            tool("calendar_list_events", "读取 iPhone 系统「日历」未来几天的日程事件", [
                "days": prop("integer", "查询未来天数（1~14，默认 7）")
            ]),
            tool("calendar_add_event", "向 iPhone 系统「日历」创建一条原生日程（支持系统提醒与 Apple Watch）", [
                "title": prop("string", "日程标题"),
                "date": prop("string", "日期 YYYY-MM-DD"),
                "time": prop("string", "开始时间 HH:mm"),
                "durationMin": prop("integer", "持续分钟数，默认 60"),
                "notes": prop("string", "可选备注")
            ], required: ["title", "date", "time"]),
            tool("calendar_list_marks", "查询墨序日历中已导入的公司行事历、法定节假日、调休补休、周六调班上班与重要行程标记", [
                "month": prop("string", "可选，月份 YYYY-MM，如 2027-02；留空返回全部"),
                "kind": prop("string", "可选筛选类型：holiday(法定休假) | off(调休/补休) | workday(调班上班) | event(重要行程)")
            ]),
            tool("calendar_import_batch", "批量导入公司行事历、放假调班安排或行程到墨序日历与桌面月历小组件（自动去重，支持传 events 数组或 JSON/CSV/ICS 原文 rawText）", [
                "source": prop("string", "行程来源名称，如 2027上半年公司行事历"),
                "replaceSource": prop("boolean", "可选，true 时先清空同来源旧记录再写入，默认 false"),
                "rawText": prop("string", "可选，直接传入 JSON/CSV/ICS 文本由系统解析导入"),
                "events": [
                    "type": "array",
                    "description": "可选，结构化日程数组，每项包含 date(YYYY-MM-DD), title, kind(holiday|off|workday|event), badge(休|班|工|行), note",
                    "items": [
                        "type": "object",
                        "properties": [
                            "date": prop("string", "日期 YYYY-MM-DD"),
                            "title": prop("string", "名称，如 除夕 / 调班正常上班 / 出差"),
                            "kind": prop("string", "holiday | off | workday | event"),
                            "badge": prop("string", "1~2字角标：休 / 班 / 工 / 差 / 行"),
                            "note": prop("string", "可选补充说明，如 与 2027/1/9 调班")
                        ] as [String: Any],
                        "required": ["date", "title"]
                    ] as [String: Any]
                ] as [String: Any]
            ]),
            tool("wiki_list", "列出本机知识库中的所有文档（支持 Markdown、TXT、PDF、Word、Excel、PPT、图片、ZIP 等）", [
                "folder": prop("string", "可选，按文件夹筛选")
            ]),
            tool("wiki_search", "在墨序本地知识库中全文检索（支持 Markdown、TXT、Word、Excel、PPT 及几百页 PDF 全文所有页面，自动兼容空格/换行/下划线/短横线词组匹配，如 Global reset 或 GLOBAL_RST）", [
                "q": prop("string", "搜索关键词或短语，如 Global reset"),
                "folder": prop("string", "可选，仅在指定文件夹内搜索，如 CPU 或 CPLD")
            ], required: ["q"]),
            tool("wiki_outline", "读取指定 PDF 的完整章节目录（书签大纲）及对应页码，适合几百页硬件手册快速定位章节或做跨文档总结", [
                "id": prop("string", "文档 ID 或标题"),
                "filter": prop("string", "可选，按关键词筛选目录项，如 reset 或 power"),
                "password": prop("string", "可选，若 PDF 加密受保护则传入解锁密码")
            ], required: ["id"]),
            tool("wiki_read", "按文档 ID 或标题读取本地文档正文：支持 Markdown/TXT、Word(.docx 含表格)、Excel(.xlsx 工作表)、PPT(.pptx 幻灯片)、ZIP 目录、图片(自动 Apple Vision OCR)，以及 PDF 按页读取、全文搜索、扫描件自动 OCR、表格版面还原(ocr=true)与加密 PDF 密码解锁", [
                "id": prop("string", "文档 ID 或标题"),
                "query": prop("string", "可选，在指定 PDF 全文所有页面中搜索该关键词并返回命中页码与上下文"),
                "startPage": prop("integer", "可选，读取 PDF 起始页码（从 1 开始）"),
                "endPage": prop("integer", "可选，读取 PDF 结束页码（含）"),
                "ocr": prop("boolean", "可选，设为 true 时对 PDF 指定页（最多连扫 3 页）运行 Apple Vision 版面 OCR，可精准还原表格行列与图表文字，并读取扫描版 PDF"),
                "password": prop("string", "可选，若 PDF 已加密受保护，传入密码解锁读取")
            ], required: ["id"]),
            tool("wiki_write", "在本地知识库中新建或更新一篇 Markdown 笔记（也常用于把多份 PDF/Office 文档的交叉总结整理成新笔记保存）", [
                "id": prop("string", "可选，填写已有笔记 ID 时覆盖更新；留空则新建"),
                "title": prop("string", "笔记标题"),
                "folder": prop("string", "可选，文件夹名，默认 日常"),
                "tags": prop("string", "可选，逗号分隔标签，如 读书,灵感"),
                "content": prop("string", "Markdown 正文内容")
            ], required: ["title", "content"]),
            tool("wiki_update_meta", "整理或批注知识库中任意文档（含 PDF/Word/Excel/PPT/图片/笔记）：修改标题、移动文件夹、更新标签，或向文档附加阅读批注/摘要（不破坏原始文件）", [
                "id": prop("string", "文档 ID 或标题"),
                "title": prop("string", "可选，新标题"),
                "folder": prop("string", "可选，移动到目标文件夹"),
                "tags": prop("string", "可选，逗号分隔的新标签列表"),
                "appendNote": prop("string", "可选，追加到该文档备注/摘要区的新批注内容")
            ], required: ["id"]),
            tool("wiki_delete", "按文档 ID 删除本机知识库中的一篇笔记或文档", [
                "id": prop("string", "文档 ID")
            ], required: ["id"]),
            tool("navigate_app", "打开墨序工作室指定原生功能房间，不改变业务数据", [
                "target": prop("string", "today | reminders | calendar | ledger | wiki | kitchen | account | settings | ai")
            ], required: ["target"]),
            tool("memory_save", "当用户明确表达长期偏好、习惯或固定规则（如默认账户、饮食禁忌、查手册风格）时，自动写入本机长期记忆卡，跨所有新对话生效", [
                "category": prop("string", "偏好 | 记账 | 饮食 | 习惯 | 备忘"),
                "content": prop("string", "简洁清晰的一句话偏好描述")
            ], required: ["content"]),
            tool("memory_delete", "按关键词或 ID 删除一条已失效的长期记忆", [
                "keyword": prop("string", "要删除的记忆关键词或 ID")
            ], required: ["keyword"]),
            tool("kitchen_list_dishes", "查看「小厨房」完整菜单（含每道菜的 ID、菜名、分类、所需食材、完整食谱、是否收藏、是否有实拍图）以及今日餐单与心愿菜", [
                "category": prop("string", "可选，按分类筛选（如 家常菜/荤菜/素菜/汤羹/主食/甜品饮品/夜宵）"),
                "keyword": prop("string", "可选，按菜名或食材关键词筛选")
            ]),
            tool("kitchen_upsert_dish", "直接向「小厨房」菜单新增一道菜，或修改已有菜品的菜名、分类、所需食材、完整食谱与实拍封面图（按 id 或同名匹配更新，自动同步给家人）。若用户附带了菜品照片，直接传 useAttachedPhoto=true 即可一步设为封面图！", [
                "id": prop("string", "可选，已有菜品 ID；留空时若存在同名菜品则更新该菜，否则新建"),
                "name": prop("string", "菜名（必填）"),
                "category": prop("string", "分类：家常菜 | 荤菜 | 素菜 | 汤羹 | 主食 | 甜品饮品 | 夜宵，默认 家常菜"),
                "ingredients": prop("string", "所需主辅食材清单，用顿号分隔（如：土豆2个、尖椒3根、猪肉末200g、大蒜3瓣），方便生成买菜清单"),
                "recipe": prop("string", "必须严格遵循「墨序小厨房通用食谱模版」（含 ## 基本信息、## 食材 表格、## 调味料 表格、## 制作步骤 编号加粗、## 关键技巧）"),
                "favorite": prop("boolean", "可选，是否加入收藏"),
                "useAttachedPhoto": prop("boolean", "可选，设为 true 时直接将当前对话中用户附带的最新图片压缩设为该菜品的实拍封面图（无需视觉模型也能执行！）"),
                "imageUrl": prop("string", "可选，HTTPS 图片链接，自动下载压缩设为封面图"),
                "clearPhoto": prop("boolean", "可选，设为 true 时清除该菜品的封面图")
            ], required: ["name"]),
            tool("kitchen_delete_dish", "按菜品 ID 或菜名从「小厨房」菜单删除一道菜", [
                "id": prop("string", "菜品 ID 或精确菜名")
            ], required: ["id"]),
            tool("kitchen_add_grocery", "根据小厨房中的菜名或自定义食材列表，自动去重并一键写入「提醒事项 → 采购清单」", [
                "dishNames": prop("string", "可选，逗号/顿号分隔的菜名，自动汇总这些菜所需食材"),
                "items": prop("string", "可选，直接补充的食材项，用逗号/顿号分隔")
            ]),
            tool("image_inspect_attached", "查看当前对话中用户最新附带图片的尺寸、方向、大小，并运行本机 Apple Vision OCR 提取图中文字", [:]),
            tool("image_attach_to_kitchen", "操作小厨房菜品封面图：将当前对话附带图片、知识库图片或 HTTPS 网络图片设为指定菜品的实拍封面图（支持居中方形裁剪或清除封面，并实时同步给家人）", [
                "dishIdOrName": prop("string", "目标菜品的 ID 或精确菜名（必填）"),
                "source": prop("string", "图片来源：attached（当前对话最新附带图，默认）| wiki（知识库图片）| url（HTTPS链接）| clear（清除封面）"),
                "wikiId": prop("string", "当 source=wiki 时，填写知识库图片的 ID 或标题"),
                "imageUrl": prop("string", "当 source=url 时，填写 HTTPS 图片链接"),
                "cropSquare": prop("boolean", "可选，true 时自动居中裁剪为 1:1 方形封面，默认 false")
            ], required: ["dishIdOrName"]),
            tool("image_save_to_wiki", "将当前对话中用户附带的最新图片（或 HTTPS 图片链接）直接保存到「本地知识库」作为永久图片文档", [
                "title": prop("string", "图片文档标题（必填）"),
                "folder": prop("string", "可选，知识库文件夹，默认 图片资料"),
                "tags": prop("string", "可选，逗号分隔标签，如 菜谱,截图,资料"),
                "note": prop("string", "可选，附带的文字说明或备注"),
                "imageUrl": prop("string", "可选，若不存当前对话附带图，可传 HTTPS 图片链接下载存入")
            ], required: ["title"]),
            // Open Minis Alignment Tools (Skills, JS Browser, Native OS Bridges)
            tool("skill_list", "列出墨序本机已安装的所有 SKILL.md 技能包及其启用状态、触发词", [:]),
            tool("skill_read", "读取指定 SKILL.md 技能包的完整指令正文", [
                "nameOrId": prop("string", "技能名称或 ID")
            ], required: ["nameOrId"]),
            tool("skill_save", "新建或更新一个 SKILL.md 技能包（持久化保存，可供后续对话长期复用）", [
                "name": prop("string", "技能名称（必填）"),
                "description": prop("string", "技能一句话描述"),
                "triggers": prop("string", "可选，逗号分隔触发关键词"),
                "body": prop("string", "技能 Markdown 执行规则正文（必填）"),
                "enabled": prop("boolean", "是否启用，默认 true")
            ], required: ["name", "body"]),
            tool("skill_toggle", "启用或停用指定 SKILL.md 技能包", [
                "nameOrId": prop("string", "技能名称或 ID"),
                "enabled": prop("boolean", "true 启用 / false 停用")
            ], required: ["nameOrId", "enabled"]),
            tool("browser_visit", "使用内置真实 WebView 浏览器打开动态网页（支持 JS 渲染），提取渲染后的标题、正文与页面链接，可选执行只读 JS 表达式", [
                "url": prop("string", "目标网页 http/https 链接（必填）"),
                "waitSeconds": prop("number", "可选，等待 JS 渲染秒数（0.5~5，默认 1.5）"),
                "evalJS": prop("string", "可选，页面加载后执行的只读 JS 表达式")
            ], required: ["url"]),
            tool("clipboard_read", "读取 iPhone 当前系统剪贴板中的文本内容", [:]),
            tool("clipboard_write", "将指定文本写入 iPhone 系统剪贴板方便用户粘贴", [
                "text": prop("string", "要复制到剪贴板的文本")
            ], required: ["text"]),
            tool("contacts_search", "按姓名关键词搜索 iPhone 通讯录联系人（电话、邮箱、公司）", [
                "query": prop("string", "联系人姓名关键词")
            ], required: ["query"]),
            tool("shortcut_run", "唤起并运行指定名称的 iPhone 快捷指令（Shortcuts）", [
                "name": prop("string", "快捷指令名称（必填）"),
                "inputText": prop("string", "可选，传入快捷指令的文本参数")
            ], required: ["name"]),
            tool("device_status", "读取当前 iPhone 设备电量、充电状态、系统版本与本地时区时间", [:])
        ]
    }

    private static func prop(_ type: String, _ desc: String) -> [String: Any] {
        ["type": type, "description": desc]
    }

    private static func tool(_ name: String, _ desc: String, _ props: [String: Any], required: [String] = []) -> [String: Any] {
        [
            "type": "function",
            "function": [
                "name": name,
                "description": desc,
                "parameters": [
                    "type": "object",
                    "properties": props,
                    "required": required
                ]
            ]
        ]
    }
}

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

    func loadPersisted() {
        if let u = settingsURL, let d = try? Data(contentsOf: u),
           let s = try? JSONDecoder().decode(AgentSettings.self, from: d) {
            settings = s
        }
        if let u = sessionsURL, let d = try? Data(contentsOf: u),
           let loaded = try? JSONDecoder().decode([AgentConversation].self, from: d), !loaded.isEmpty {
            conversations = loaded.sorted { $0.updatedAt > $1.updatedAt }
            activeConversationId = conversations[0].id
            messages = conversations[0].messages
            return
        }
        // Migrate legacy single-conversation history cleanly
        let now = Date().timeIntervalSince1970
        var legacyMsgs: [AgentChatMessage] = []
        if let u = legacyChatURL, let d = try? Data(contentsOf: u),
           let m = try? JSONDecoder().decode([AgentChatMessage].self, from: d) {
            legacyMsgs = m
        }
        let firstTitle = legacyMsgs.first(where: { $0.role == "user" }).map { Self.inferTitle(from: $0.text) } ?? "新对话"
        let initial = AgentConversation(id: UUID().uuidString, title: firstTitle, messages: legacyMsgs, createdAt: now, updatedAt: now)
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
        let trimmedMsgs = Array(messages.suffix(80))
        if let idx = conversations.firstIndex(where: { $0.id == activeConversationId }) {
            conversations[idx].messages = trimmedMsgs
            conversations[idx].updatedAt = now
            if (conversations[idx].title == "新对话" || conversations[idx].title.isEmpty),
               let firstUser = trimmedMsgs.first(where: { $0.role == "user" }) {
                conversations[idx].title = Self.inferTitle(from: firstUser.text)
            }
        } else {
            let title = trimmedMsgs.first(where: { $0.role == "user" }).map { Self.inferTitle(from: $0.text) } ?? "新对话"
            let conv = AgentConversation(id: UUID().uuidString, title: title, messages: trimmedMsgs, createdAt: now, updatedAt: now)
            conversations.insert(conv, at: 0)
            activeConversationId = conv.id
        }
        conversations.sort { $0.updatedAt > $1.updatedAt }
        persistConversations()
    }

    private func persistConversations() {
        guard let u = sessionsURL else { return }
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let d = try? JSONEncoder().encode(Array(conversations.prefix(40))) else { return }
        try? d.write(to: u, options: .atomic)
    }

    @discardableResult
    func createNewConversation(title: String = "新对话") -> AgentConversation {
        stopRunning()
        // If current active conversation is already completely empty, reuse it cleanly
        if let cur = conversations.first(where: { $0.id == activeConversationId }), cur.messages.isEmpty {
            return cur
        }
        let now = Date().timeIntervalSince1970
        let conv = AgentConversation(
            id: UUID().uuidString,
            title: title,
            messages: [],
            createdAt: now,
            updatedAt: now,
            thinkingLevel: settings.defaultThinkingLevel
        )
        conversations.insert(conv, at: 0)
        activeConversationId = conv.id
        messages = []
        latestAttachedImageData = nil
        persistConversations()
        return conv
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
            engine?.showToast(manual ? "已将前 \(splitPoint) 条对话压缩为摘要" : "上下文超过 80%，已自动压缩早期对话")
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

        // OpenMinis-style `/thinking [level]` local slash command (zero tokens, immediate per-session switch)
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

    private func buildSystemPrompt() -> String {
        let day = InkordFmt.todayString()
        let wk = InkordFmt.weekdayShort(day: day)
        let accounts = engine?.snapshot.accounts.map(\.name).joined(separator: "、") ?? "微信、支付宝、银行卡、现金、信用卡"
        let expCats = engine?.snapshot.categories.filter { $0.kind == "expense" && !$0.isSubcategory }.map(\.name).joined(separator: "、") ?? "餐饮、交通、生活、住房"
        let wikiCount = engine?.wikiStore.notes.count ?? 0
        let memoryBlock = AgentMemoryStore.shared.promptInjectionBlock()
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
        常用支出分类：\(expCats)。\(memoryBlock)\(skillBlock)
        \(KitchenRecipeTemplate.promptRuleBlock)
        规则：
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

        // Auto-compact older history into a structured summary if context usage crosses 80%
        if currentContextUsage.ratio >= 0.80 && messages.count >= 8 {
            await compactActiveConversation(manual: false)
        }

        let activeConv = conversations.first(where: { $0.id == activeConversationId })
        var wireMessages: [[String: Any]] = [
            ["role": "system", "content": buildSystemPrompt()]
        ]
        if let sum = activeConv?.compactedSummary, !sum.isEmpty {
            wireMessages.append([
                "role": "system",
                "content": "【早期对话压缩摘要（已保留关键事实、决定与引用）】\n\(sum)"
            ])
        }
        // Exclude the empty live assistant placeholder at the end; only send messages after compaction point
        let allWithoutLive = messages.filter { $0.id != assistantMsgId }
        let startIdx = min(allWithoutLive.count, max(0, activeConv?.compactedBeforeCount ?? 0))
        let history = Array(allWithoutLive[startIdx...].suffix(20))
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
                updateLiveMessage(
                    id: assistantMsgId,
                    text: finalAnswer.isEmpty ? "已完成操作。" : finalAnswer,
                    reasoning: settings.showThinkingProcess ? accumulatedReasoning : "",
                    traces: traces
                )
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
            if let saved = AgentMemoryStore.shared.upsert(category: cat, content: content) {
                engine.showToast("已记住偏好：\(String(saved.content.prefix(24)))")
                return (true, toJSON(["ok": true, "id": saved.id, "category": saved.category, "content": saved.content]))
            }
            return (false, #"{"error":"记忆内容不能为空"}"#)

        case "memory_delete":
            let kw = (args["keyword"] as? String) ?? ""
            let removed = AgentMemoryStore.shared.deleteMatching(keyword: kw)
            if removed > 0 { engine.showToast("已清理 \(removed) 条长期记忆") }
            return (true, toJSON(["ok": true, "removed": removed]))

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
