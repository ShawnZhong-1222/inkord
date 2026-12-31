import Contacts
import Foundation
import Security
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WebKit

// MARK: - 1. Open Minis Compatible SKILL.md Engine

struct AgentSkillItem: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var description: String
    var triggers: [String]
    var body: String
    var enabled: Bool
    var updatedAt: Int64

    /// Renders as standard SKILL.md with YAML frontmatter.
    func toSkillMarkdown() -> String {
        let trigLine = triggers.joined(separator: ", ")
        return """
        ---
        name: \(name)
        description: \(description)
        triggers: \(trigLine)
        enabled: \(enabled ? "true" : "false")
        ---

        \(body)
        """
    }

    /// Parses a standard SKILL.md (with or without YAML frontmatter).
    static func parse(markdown raw: String, fallbackId: String = UUID().uuidString, fallbackName: String = "自定义技能") -> AgentSkillItem {
        let norm = raw.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        var name = fallbackName
        var desc = ""
        var triggers: [String] = []
        var enabled = true
        var body = norm

        if norm.hasPrefix("---\n") {
            let afterOpen = String(norm.dropFirst(4))
            if let closeRange = afterOpen.range(of: "\n---") {
                let header = String(afterOpen[..<closeRange.lowerBound])
                body = String(afterOpen[closeRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                for line in header.components(separatedBy: .newlines) {
                    guard let colon = line.firstIndex(of: ":") else { continue }
                    let k = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                    let v = line[line.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
                    switch k {
                    case "name":
                        if !v.isEmpty { name = v }
                    case "description":
                        desc = v
                    case "triggers":
                        triggers = v.replacingOccurrences(of: "，", with: ",")
                            .split(separator: ",")
                            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                            .filter { !$0.isEmpty }
                    case "enabled":
                        enabled = (v.lowercased() != "false" && v != "0")
                    default:
                        break
                    }
                }
            }
        }
        return AgentSkillItem(
            id: fallbackId,
            name: name,
            description: desc,
            triggers: triggers,
            body: body,
            enabled: enabled,
            updatedAt: Int64(Date().timeIntervalSince1970 * 1000)
        )
    }
}

@MainActor
final class AgentSkillStore: ObservableObject {
    static let shared = AgentSkillStore()

    @Published private(set) var skills: [AgentSkillItem] = []

    private var fileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("inkord-agent-skills-v1.json")
    }

    init() {
        load()
    }

    var activeSkills: [AgentSkillItem] {
        skills.filter(\.enabled)
    }

    func load() {
        if let u = fileURL, let d = try? Data(contentsOf: u),
           let decoded = try? JSONDecoder().decode([AgentSkillItem].self, from: d), !decoded.isEmpty {
            skills = decoded
            return
        }
        skills = Self.starterSkills()
        save()
    }

    func save() {
        guard let u = fileURL else { return }
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let d = try? JSONEncoder().encode(skills) {
            try? d.write(to: u, options: .atomic)
        }
    }

    @discardableResult
    func upsert(id: String? = nil, name: String, description: String, triggers: [String], body: String, enabled: Bool = true) -> AgentSkillItem {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        if let id, let idx = skills.firstIndex(where: { $0.id == id }) {
            skills[idx].name = cleanName.isEmpty ? skills[idx].name : cleanName
            skills[idx].description = description.trimmingCharacters(in: .whitespacesAndNewlines)
            skills[idx].triggers = triggers
            skills[idx].body = body.trimmingCharacters(in: .whitespacesAndNewlines)
            skills[idx].enabled = enabled
            skills[idx].updatedAt = now
            save()
            return skills[idx]
        }
        if let idx = skills.firstIndex(where: { $0.name.caseInsensitiveCompare(cleanName) == .orderedSame }) {
            skills[idx].description = description.trimmingCharacters(in: .whitespacesAndNewlines)
            skills[idx].triggers = triggers
            skills[idx].body = body.trimmingCharacters(in: .whitespacesAndNewlines)
            skills[idx].enabled = enabled
            skills[idx].updatedAt = now
            save()
            return skills[idx]
        }
        let item = AgentSkillItem(
            id: id ?? "skill_\(UUID().uuidString.prefix(8))",
            name: cleanName.isEmpty ? "新技能" : cleanName,
            description: description.trimmingCharacters(in: .whitespacesAndNewlines),
            triggers: triggers,
            body: body.trimmingCharacters(in: .whitespacesAndNewlines),
            enabled: enabled,
            updatedAt: now
        )
        skills.insert(item, at: 0)
        save()
        return item
    }

    @discardableResult
    func importMarkdown(_ raw: String, fileName: String) -> AgentSkillItem {
        let base = URL(fileURLWithPath: fileName).deletingPathExtension().lastPathComponent
        let parsed = AgentSkillItem.parse(markdown: raw, fallbackName: base.isEmpty ? "导入技能" : base)
        return upsert(
            name: parsed.name,
            description: parsed.description,
            triggers: parsed.triggers,
            body: parsed.body,
            enabled: parsed.enabled
        )
    }

    func toggle(id: String, enabled: Bool? = nil) {
        guard let idx = skills.firstIndex(where: { $0.id == id }) else { return }
        skills[idx].enabled = enabled ?? !skills[idx].enabled
        skills[idx].updatedAt = Int64(Date().timeIntervalSince1970 * 1000)
        save()
    }

    func delete(id: String) {
        skills.removeAll { $0.id == id }
        save()
    }

    func promptInjectionBlock() -> String {
        let enabled = activeSkills
        guard !enabled.isEmpty else { return "" }
        var lines: [String] = ["\n【已启用 SKILL.md 技能包（执行相关任务时严格遵循）】"]
        for s in enabled.prefix(8) {
            let trig = s.triggers.isEmpty ? "" : "（触发词：\(s.triggers.joined(separator: "/"))）"
            lines.append("- **\(s.name)**\(trig)：\(s.description)")
            let trimmedBody = String(s.body.prefix(900))
            if !trimmedBody.isEmpty {
                lines.append("  执行规则：\(trimmedBody.replacingOccurrences(of: "\n", with: " "))")
            }
        }
        return lines.joined(separator: "\n")
    }

    static func starterSkills() -> [AgentSkillItem] {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        return [
            AgentSkillItem(
                id: "skill_pdg_review",
                name: "hardware-pdg-review",
                description: "查阅芯片手册、PDG 或原理图规范时的严谨核验 SOP",
                triggers: ["PDG", "手册", "datasheet", "原理图", "信号", "引脚"],
                body: """
                1. 检索信号或寄存器时，同时尝试全称、缩写与下划线变体（如 Global Reset / GLB_RST / GBLRST）。
                2. 必须先定位「定义页」而非仅凭「引用列表页」下结论；表格或图表模糊时立即调用 `wiki_read(..., ocr: true)`。
                3. 结论必须附带具体文档名与页码；常识与文档原文冲突时严格以文档原文为准。
                """,
                enabled: true,
                updatedAt: now
            ),
            AgentSkillItem(
                id: "skill_finance_audit",
                name: "monthly-finance-audit",
                description: "月度记账复盘、预算预警与消费结构分析 SOP",
                triggers: ["复盘", "月报", "花了多少", "消费分析", "预算"],
                body: """
                1. 先调用 `ledger_summary` 获取本月收支、预算剩余与分类排行。
                2. 给出「核心结论表」（总支出、预算执行率、Top 3 消费大类、异常大额明细）和 2 条可执行节流建议。
                """,
                enabled: true,
                updatedAt: now
            ),
            AgentSkillItem(
                id: "skill_meal_plan",
                name: "meal-plan-grocery",
                description: "小厨房配餐规划与一键采购清单 SOP",
                triggers: ["吃什么", "菜单", "配菜", "买菜", "食谱"],
                body: """
                1. 先调用 `kitchen_list_dishes` 优先从现有菜品库挑选搭配（荤素汤均衡）。
                2. 新增菜品或改写食谱时严格套用统一 5 段式表格食谱模板，并在用户确认后调用 `kitchen_add_grocery` 生成采购提醒。
                """,
                enabled: true,
                updatedAt: now
            )
        ]
    }
}

// MARK: - 2. Multi-Model BYOM Profiles (Open Minis Style + Family Shared Profile)

struct AgentModelProfile: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var provider: AgentProviderMode
    var model: String
    var customBaseURL: String
    var isFamilyShared: Bool = false

    var effectiveEndpoint: String {
        provider == .customOpenAI ? customBaseURL : provider.defaultEndpoint
    }
}

enum KeychainProfileKeyStore {
    private static let service = "com.zhshly01.inkord.agent.profile.keys.v1"

    static func save(_ key: String, profileId: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: profileId
        ]
        SecItemDelete(query as CFDictionary)
        guard !trimmed.isEmpty else { return }
        var attrs = query
        attrs[kSecValueData as String] = Data(trimmed.utf8)
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(attrs as CFDictionary, nil)
    }

    static func load(profileId: String) -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: profileId,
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

@MainActor
final class AgentModelProfileStore: ObservableObject {
    static let shared = AgentModelProfileStore()
    static let familyProfileId = "__family_shared__"

    @Published private(set) var profiles: [AgentModelProfile] = []
    @Published var activeProfileId: String = ""

    private var fileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("inkord-agent-profiles-v1.json")
    }

    init() {
        load()
    }

    func load() {
        activeProfileId = UserDefaults.standard.string(forKey: "inkord.v5.activeProfileId") ?? ""
        if let u = fileURL, let d = try? Data(contentsOf: u),
           let decoded = try? JSONDecoder().decode([AgentModelProfile].self, from: d) {
            profiles = decoded
        }
    }

    func save() {
        UserDefaults.standard.set(activeProfileId, forKey: "inkord.v5.activeProfileId")
        guard let u = fileURL else { return }
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let d = try? JSONEncoder().encode(profiles) {
            try? d.write(to: u, options: .atomic)
        }
    }

    @discardableResult
    func upsert(id: String? = nil, name: String, provider: AgentProviderMode, model: String, customBaseURL: String, apiKey: String?, isFamilyShared: Bool = false) -> AgentModelProfile {
        let pid = id ?? "prof_\(UUID().uuidString.prefix(8))"
        let profile = AgentModelProfile(
            id: pid,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? model : name.trimmingCharacters(in: .whitespacesAndNewlines),
            provider: provider,
            model: model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? provider.defaultModel : model.trimmingCharacters(in: .whitespacesAndNewlines),
            customBaseURL: customBaseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            isFamilyShared: isFamilyShared
        )
        if let idx = profiles.firstIndex(where: { $0.id == pid }) {
            profiles[idx] = profile
        } else {
            profiles.append(profile)
        }
        if let apiKey, !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            KeychainProfileKeyStore.save(apiKey, profileId: pid)
        }
        save()
        return profile
    }

    func remove(id: String) {
        profiles.removeAll { $0.id == id }
        KeychainProfileKeyStore.save("", profileId: id)
        if activeProfileId == id { activeProfileId = "" }
        save()
    }

    func applyProfile(_ profile: AgentModelProfile, to agent: InkordAgentController) {
        agent.settings.provider = profile.provider
        agent.settings.model = profile.model
        if !profile.customBaseURL.isEmpty {
            agent.settings.customBaseURL = profile.customBaseURL
        }
        let k = KeychainProfileKeyStore.load(profileId: profile.id)
        if !k.isEmpty {
            KeychainAgentKeyStore.save(k)
        }
        activeProfileId = profile.id
        save()
        agent.saveSettings()
    }

    func syncFamilySharedProfile(providerRaw: String, baseUrl: String, model: String, apiKey: String, updatedBy: String, autoApplyIfEmpty: Bool, agent: InkordAgentController?) {
        let mode = AgentProviderMode(rawValue: providerRaw) ?? .deepseekDirect
        let label = updatedBy.isEmpty ? "家庭共享模型" : "家庭共享 · \(updatedBy)"
        let prof = upsert(
            id: Self.familyProfileId,
            name: label,
            provider: mode,
            model: model.isEmpty ? mode.defaultModel : model,
            customBaseURL: baseUrl.isEmpty ? mode.defaultEndpoint : baseUrl,
            apiKey: apiKey,
            isFamilyShared: true
        )
        if let agent {
            let localKey = KeychainAgentKeyStore.load()
            if (autoApplyIfEmpty && localKey.isEmpty) || activeProfileId == Self.familyProfileId {
                applyProfile(prof, to: agent)
            }
        }
    }

    func clearFamilySharedProfile(agent: InkordAgentController?) {
        let wasUsingFamily = activeProfileId == Self.familyProfileId
        remove(id: Self.familyProfileId)
        if wasUsingFamily {
            KeychainAgentKeyStore.save("")
            agent?.refreshKeyStatus()
        }
    }
}

// MARK: - 3. Outbound MCP Client Manager (Streamable HTTP JSON-RPC 2.0, Open Minis Compatible)

struct MCPToolDescriptor: Codable, Identifiable, Equatable {
    var id: String { "\(serverId)::\(name)" }
    var serverId: String
    var serverName: String
    var name: String
    var description: String
    var inputSchemaJSON: String

    var qualifiedToolName: String {
        let slug = serverId.replacingOccurrences(of: "[^A-Za-z0-9_]", with: "_", options: .regularExpression)
        let tSlug = name.replacingOccurrences(of: "[^A-Za-z0-9_]", with: "_", options: .regularExpression)
        return "mcp__\(slug)__\(tSlug)"
    }
}

struct MCPServerConfig: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var url: String
    var bearerToken: String
    var enabled: Bool
    var cachedTools: [MCPToolDescriptor]
    var lastError: String?
    var lastSyncedAt: Int64?
}

@MainActor
final class MCPClientManager: ObservableObject {
    static let shared = MCPClientManager()

    @Published private(set) var servers: [MCPServerConfig] = []
    @Published var isRefreshing: Bool = false

    private let session: URLSession

    private var fileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("inkord-mcp-servers-v1.json")
    }

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 35
        self.session = URLSession(configuration: cfg)
        load()
    }

    var allEnabledTools: [MCPToolDescriptor] {
        servers.filter(\.enabled).flatMap(\.cachedTools)
    }

    func load() {
        if let u = fileURL, let d = try? Data(contentsOf: u),
           let decoded = try? JSONDecoder().decode([MCPServerConfig].self, from: d) {
            servers = decoded
        }
    }

    func save() {
        guard let u = fileURL else { return }
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let d = try? JSONEncoder().encode(servers) {
            try? d.write(to: u, options: .atomic)
        }
    }

    @discardableResult
    func upsertServer(id: String? = nil, name: String, url: String, bearerToken: String, enabled: Bool = true) -> MCPServerConfig {
        let cleanUrl = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id, let idx = servers.firstIndex(where: { $0.id == id }) {
            servers[idx].name = cleanName.isEmpty ? servers[idx].name : cleanName
            servers[idx].url = cleanUrl
            servers[idx].bearerToken = bearerToken.trimmingCharacters(in: .whitespacesAndNewlines)
            servers[idx].enabled = enabled
            save()
            return servers[idx]
        }
        let sid = "s\(UUID().uuidString.prefix(6).lowercased())"
        let item = MCPServerConfig(
            id: sid,
            name: cleanName.isEmpty ? "MCP 服务" : cleanName,
            url: cleanUrl,
            bearerToken: bearerToken.trimmingCharacters(in: .whitespacesAndNewlines),
            enabled: enabled,
            cachedTools: [],
            lastError: nil,
            lastSyncedAt: nil
        )
        servers.append(item)
        save()
        return item
    }

    func toggleServer(id: String, enabled: Bool) {
        guard let idx = servers.firstIndex(where: { $0.id == id }) else { return }
        servers[idx].enabled = enabled
        save()
    }

    func removeServer(id: String) {
        servers.removeAll { $0.id == id }
        save()
    }

    /// Imports Claude Desktop / Open Minis style `{"mcpServers": { "name": {"url": "...", "headers": {"Authorization": "Bearer ..."}} }}`.
    func importClaudeDesktopJSON(_ raw: String) -> Int {
        guard let data = raw.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return 0 }
        let map = (root["mcpServers"] as? [String: Any]) ?? root
        var count = 0
        for (name, val) in map {
            guard let cfg = val as? [String: Any] else { continue }
            let url = ((cfg["url"] as? String) ?? (cfg["serverUrl"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard url.hasPrefix("http://") || url.hasPrefix("https://") else { continue }
            var token = (cfg["bearerToken"] as? String) ?? ""
            if token.isEmpty, let headers = cfg["headers"] as? [String: Any] {
                let auth = (headers["Authorization"] as? String) ?? (headers["authorization"] as? String) ?? ""
                if auth.lowercased().hasPrefix("bearer ") {
                    token = String(auth.dropFirst(7)).trimmingCharacters(in: .whitespaces)
                }
            }
            _ = upsertServer(name: name, url: url, bearerToken: token, enabled: true)
            count += 1
        }
        return count
    }

    func dynamicOpenAIToolsSchema() -> [[String: Any]] {
        allEnabledTools.map { desc in
            let params: [String: Any] = {
                if let d = desc.inputSchemaJSON.data(using: .utf8),
                   let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                    return obj
                }
                return ["type": "object", "properties": [:]]
            }()
            return [
                "type": "function",
                "function": [
                    "name": desc.qualifiedToolName,
                    "description": "[MCP:\(desc.serverName)] \(desc.description)",
                    "parameters": params
                ]
            ]
        }
    }

    func refreshAllServers() async {
        isRefreshing = true
        defer { isRefreshing = false }
        for srv in servers where srv.enabled {
            await refreshServer(id: srv.id)
        }
    }

    func refreshServer(id: String) async {
        guard let idx = servers.firstIndex(where: { $0.id == id }) else { return }
        let srv = servers[idx]
        do {
            _ = try await jsonRpc(server: srv, method: "initialize", params: [
                "protocolVersion": "2025-03-26",
                "capabilities": [:],
                "clientInfo": ["name": "Inkord-iOS", "version": "5.5.0"]
            ])
            let listRes = try await jsonRpc(server: srv, method: "tools/list", params: [:])
            let rawTools = (listRes["tools"] as? [[String: Any]]) ?? []
            let parsed: [MCPToolDescriptor] = rawTools.compactMap { t in
                guard let name = t["name"] as? String, !name.isEmpty else { return nil }
                let desc = (t["description"] as? String) ?? name
                let schemaObj = (t["inputSchema"] as? [String: Any]) ?? ["type": "object", "properties": [:]]
                let schemaData = (try? JSONSerialization.data(withJSONObject: schemaObj)) ?? Data("{\"type\":\"object\",\"properties\":{}}".utf8)
                let schemaStr = String(data: schemaData, encoding: .utf8) ?? "{}"
                return MCPToolDescriptor(serverId: srv.id, serverName: srv.name, name: name, description: desc, inputSchemaJSON: schemaStr)
            }
            if let cur = servers.firstIndex(where: { $0.id == id }) {
                servers[cur].cachedTools = parsed
                servers[cur].lastError = nil
                servers[cur].lastSyncedAt = Int64(Date().timeIntervalSince1970 * 1000)
                save()
            }
        } catch {
            if let cur = servers.firstIndex(where: { $0.id == id }) {
                servers[cur].lastError = error.localizedDescription
                save()
            }
        }
    }

    func callQualifiedTool(qualifiedName: String, arguments: [String: Any]) async -> (Bool, String) {
        guard let tool = allEnabledTools.first(where: { $0.qualifiedToolName == qualifiedName }),
              let srv = servers.first(where: { $0.id == tool.serverId && $0.enabled }) else {
            return (false, #"{"error":"未找到对应的已启用 MCP 工具"}"#)
        }
        do {
            let res = try await jsonRpc(server: srv, method: "tools/call", params: [
                "name": tool.name,
                "arguments": arguments
            ])
            let isErr = (res["isError"] as? Bool) ?? false
            if let contentArr = res["content"] as? [[String: Any]] {
                let text = contentArr.compactMap { $0["text"] as? String }.joined(separator: "\n")
                if !text.isEmpty { return (!isErr, String(text.prefix(12_000))) }
            }
            let d = (try? JSONSerialization.data(withJSONObject: res)) ?? Data("{}".utf8)
            return (!isErr, String(data: d, encoding: .utf8) ?? "{}")
        } catch {
            return (false, #"{"error":"MCP 调用失败：\#(error.localizedDescription)"}"#)
        }
    }

    private func jsonRpc(server: MCPServerConfig, method: String, params: [String: Any]) async throws -> [String: Any] {
        guard let url = URL(string: server.url) else {
            throw NSError(domain: "InkordMCP", code: 400, userInfo: [NSLocalizedDescriptionKey: "无效的 MCP 地址"])
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        if !server.bearerToken.isEmpty {
            req.setValue("Bearer \(server.bearerToken)", forHTTPHeaderField: "Authorization")
        }
        let body: [String: Any] = [
            "jsonrpc": "2.0",
            "id": Int.random(in: 1...999_999),
            "method": method,
            "params": params
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let txt = String(data: data, encoding: .utf8) ?? "HTTP \(code)"
            throw NSError(domain: "InkordMCP", code: code, userInfo: [NSLocalizedDescriptionKey: "HTTP \(code): \(String(txt.prefix(160)))"])
        }
        let rawStr = String(data: data, encoding: .utf8) ?? ""
        let jsonData: Data
        if rawStr.contains("data:") && !rawStr.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{") {
            let payloadLine = rawStr.components(separatedBy: .newlines)
                .last(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("data:") })?
                .trimmingCharacters(in: .whitespaces)
                .dropFirst(5)
                .trimmingCharacters(in: .whitespaces) ?? "{}"
            jsonData = Data(payloadLine.utf8)
        } else {
            jsonData = data
        }
        guard let root = try JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            throw NSError(domain: "InkordMCP", code: 500, userInfo: [NSLocalizedDescriptionKey: "无法解析 MCP JSON-RPC 响应"])
        }
        if let err = root["error"] as? [String: Any] {
            let msg = (err["message"] as? String) ?? "MCP Error"
            throw NSError(domain: "InkordMCP", code: -1, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        return (root["result"] as? [String: Any]) ?? [:]
    }
}

// MARK: - 4. Built-in Headless JS-Rendered Web Browser Tool (WKWebView)

@MainActor
final class HeadlessWebBrowserRunner: NSObject, WKNavigationDelegate {
    private var webView: WKWebView?
    private var loadContinuation: CheckedContinuation<Void, Error>?

    func visitAndExtract(urlString: String, waitSeconds: Double = 1.5, evalJS: String? = nil) async -> (Bool, [String: Any]) {
        guard let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else {
            return (false, ["error": "仅支持 http/https 网址"])
        }
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: cfg)
        wv.navigationDelegate = self
        self.webView = wv
        defer {
            wv.stopLoading()
            wv.navigationDelegate = nil
            self.webView = nil
        }

        do {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                self.loadContinuation = cont
                var req = URLRequest(url: url)
                req.timeoutInterval = 18
                wv.load(req)
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 16_000_000_000)
                    if let c = self?.loadContinuation {
                        self?.loadContinuation = nil
                        c.resume()
                    }
                }
            }
            let waitNs = UInt64(min(5.0, max(0.3, waitSeconds)) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: waitNs)

            let title = (try? await wv.evaluateJavaScript("document.title") as? String) ?? ""
            let finalURL = wv.url?.absoluteString ?? urlString
            let textScript = """
            (function(){
              var t = document.body ? (document.body.innerText || '') : '';
              return t.replace(/\\n{3,}/g, '\\n\\n').trim().slice(0, 7500);
            })();
            """
            let bodyText = (try? await wv.evaluateJavaScript(textScript) as? String) ?? ""
            let linksScript = """
            (function(){
              var out = [];
              var as = document.querySelectorAll('a[href]');
              for (var i = 0; i < as.length && out.length < 15; i++) {
                var txt = (as[i].innerText || '').trim().replace(/\\s+/g, ' ');
                var href = as[i].href || '';
                if (txt.length >= 2 && href.startsWith('http')) out.push(txt.slice(0,40) + ' -> ' + href);
              }
              return out;
            })();
            """
            let links = (try? await wv.evaluateJavaScript(linksScript) as? [String]) ?? []

            var result: [String: Any] = [
                "ok": true,
                "url": finalURL,
                "title": title,
                "text": bodyText,
                "links": links
            ]
            if let js = evalJS?.trimmingCharacters(in: .whitespacesAndNewlines), !js.isEmpty {
                if let custom = try? await wv.evaluateJavaScript(js) {
                    result["jsResult"] = String(String(describing: custom).prefix(3000))
                }
            }
            return (true, result)
        } catch {
            return (false, ["error": "浏览器加载失败：\(error.localizedDescription)"])
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let c = loadContinuation {
            loadContinuation = nil
            c.resume()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if let c = loadContinuation {
            loadContinuation = nil
            c.resume(throwing: error)
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if let c = loadContinuation {
            loadContinuation = nil
            c.resume(throwing: error)
        }
    }
}

// MARK: - 5. Native OS Device Bridges (Clipboard, Contacts, Shortcuts, Device Status)

@MainActor
enum NativeDeviceBridge {
    static func readClipboard() -> [String: Any] {
        let txt = UIPasteboard.general.string ?? ""
        return ["ok": true, "hasText": !txt.isEmpty, "text": String(txt.prefix(6000))]
    }

    static func writeClipboard(_ text: String) -> [String: Any] {
        UIPasteboard.general.string = text
        return ["ok": true, "length": text.count]
    }

    static func deviceStatus() -> [String: Any] {
        let dev = UIDevice.current
        dev.isBatteryMonitoringEnabled = true
        let level = dev.batteryLevel >= 0 ? Int(round(dev.batteryLevel * 100)) : -1
        let state: String = {
            switch dev.batteryState {
            case .charging: return "充电中"
            case .full: return "已充满"
            case .unplugged: return "使用电池"
            default: return "未知"
            }
        }()
        return [
            "ok": true,
            "model": dev.model,
            "system": "\(dev.systemName) \(dev.systemVersion)",
            "batteryPercent": level,
            "batteryState": state,
            "localDate": InkordFmt.todayString(),
            "localTime": InkordFmt.hmString(),
            "timeZone": TimeZone.current.identifier
        ]
    }

    static func searchContacts(query: String) async -> (Bool, [String: Any]) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return (false, ["error": "请提供联系人姓名关键词"]) }
        let store = CNContactStore()
        do {
            let granted = try await store.requestAccess(for: .contacts)
            guard granted else {
                return (false, ["error": "未授予 iPhone 通讯录权限，请在 设置 → 墨序 开启通讯录访问"])
            }
            let keys: [CNKeyDescriptor] = [
                CNContactGivenNameKey as CNKeyDescriptor,
                CNContactFamilyNameKey as CNKeyDescriptor,
                CNContactOrganizationNameKey as CNKeyDescriptor,
                CNContactPhoneNumbersKey as CNKeyDescriptor,
                CNContactEmailAddressesKey as CNKeyDescriptor
            ]
            let pred = CNContact.predicateForContacts(matchingName: q)
            let matches = try store.unifiedContacts(matching: pred, keysToFetch: keys)
            let rows: [[String: Any]] = matches.prefix(12).map { c in
                [
                    "name": "\(c.familyName)\(c.givenName)".trimmingCharacters(in: .whitespaces),
                    "org": c.organizationName,
                    "phones": c.phoneNumbers.map { $0.value.stringValue },
                    "emails": c.emailAddresses.map { String($0.value) }
                ]
            }
            return (true, ["query": q, "count": rows.count, "contacts": rows])
        } catch {
            return (false, ["error": error.localizedDescription])
        }
    }

    static func runShortcut(name: String, inputText: String) -> (Bool, [String: Any]) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return (false, ["error": "请提供快捷指令名称"]) }
        var comps = URLComponents()
        comps.scheme = "shortcuts"
        comps.host = "run-shortcut"
        var items = [URLQueryItem(name: "name", value: clean)]
        if !inputText.isEmpty {
            items.append(URLQueryItem(name: "input", value: "text"))
            items.append(URLQueryItem(name: "text", value: inputText))
        }
        comps.queryItems = items
        guard let url = comps.url else { return (false, ["error": "无法构造快捷指令链接"]) }
        UIApplication.shared.open(url)
        return (true, ["ok": true, "shortcut": clean, "launched": true])
    }
}

// MARK: - 6. Management Views (Skills, Multi-Model Profiles, Bidirectional MCP Center)

struct AgentSkillsManagerView: View {
    @ObservedObject private var store = AgentSkillStore.shared
    @State private var editingSkill: AgentSkillItem? = nil
    @State private var showNewSkill = false
    @State private var showImporter = false
    @State private var toastMsg = ""

    var body: some View {
        List {
            Section {
                Text("参考 Open Minis `SKILL.md` 规范：已启用的技能会自动注入墨序 AI 提示词，你也可以让 AI 自己读写或新建技能。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("已安装技能（\(store.activeSkills.count)/\(store.skills.count) 启用）") {
                ForEach(store.skills) { skill in
                    HStack(spacing: 10) {
                        Button {
                            editingSkill = skill
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(skill.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                if !skill.description.isEmpty {
                                    Text(skill.description)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                                if !skill.triggers.isEmpty {
                                    Text("触发词：\(skill.triggers.joined(separator: " · "))")
                                        .font(.caption2)
                                        .foregroundStyle(.tint)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { skill.enabled },
                            set: { store.toggle(id: skill.id, enabled: $0) }
                        ))
                        .labelsHidden()
                    }
                    .swipeActions {
                        Button("删除", role: .destructive) {
                            store.delete(id: skill.id)
                        }
                    }
                }
            }

            if !toastMsg.isEmpty {
                Section {
                    Text(toastMsg).font(.caption).foregroundStyle(.green)
                }
            }
        }
        .navigationTitle("SKILL.md 技能库")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.studioPanel, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    showImporter = true
                } label: {
                    Image(systemName: "square.and.arrow.down")
                }
                Button {
                    showNewSkill = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showNewSkill) {
            SkillEditorSheet(existing: nil) { showNewSkill = false }
        }
        .sheet(item: $editingSkill) { sk in
            SkillEditorSheet(existing: sk) { editingSkill = nil }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.plainText, .data], allowsMultipleSelection: false) { res in
            if case .success(let urls) = res, let url = urls.first {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let raw = try? String(contentsOf: url, encoding: .utf8) {
                    let saved = store.importMarkdown(raw, fileName: url.lastPathComponent)
                    toastMsg = "已导入技能「\(saved.name)」"
                }
            }
        }
    }
}

private struct SkillEditorSheet: View {
    let existing: AgentSkillItem?
    let onDismiss: () -> Void
    @State private var name = ""
    @State private var desc = ""
    @State private var triggers = ""
    @State private var bodyText = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("技能名称（如 code-review）", text: $name)
                    TextField("一句话用途说明", text: $desc)
                    TextField("触发关键词（逗号分隔，可选）", text: $triggers)
                }
                Section("SKILL.md 正文指令") {
                    TextEditor(text: $bodyText)
                        .frame(minHeight: 200)
                        .font(.footnote.monospaced())
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.studioFloor)
            .navigationTitle(existing == nil ? "新建技能" : "编辑技能")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.studioPanel, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { onDismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let trigs = triggers.replacingOccurrences(of: "，", with: ",")
                            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                        _ = AgentSkillStore.shared.upsert(
                            id: existing?.id,
                            name: name,
                            description: desc,
                            triggers: trigs,
                            body: bodyText,
                            enabled: existing?.enabled ?? true
                        )
                        onDismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                if let e = existing {
                    name = e.name
                    desc = e.description
                    triggers = e.triggers.joined(separator: ", ")
                    bodyText = e.body
                }
            }
        }
    }
}

struct AgentProfilesManagerView: View {
    @ObservedObject var agent: InkordAgentController
    @ObservedObject private var store = AgentModelProfileStore.shared
    @State private var showAdd = false
    @State private var name = ""
    @State private var provider: AgentProviderMode = .deepseekDirect
    @State private var model = "deepseek-chat"
    @State private var customURL = "https://openrouter.ai/api/v1/chat/completions"
    @State private var apiKey = ""

    var body: some View {
        List {
            Section {
                Text("保存多个模型档案后，可在 AI 对话输入框上方一键切换日常快模型、深度推理模型或家庭共享模型。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("已保存模型档案（\(store.profiles.count)）") {
                if store.profiles.isEmpty {
                    Text("尚未保存档案，点右上角「＋」新增，或在登录中心同步家庭共享 AI 配置。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.profiles) { p in
                        Button {
                            store.applyProfile(p, to: agent)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(p.name).font(.subheadline.weight(.semibold))
                                        if p.isFamilyShared {
                                            Text("家庭共享")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(.green)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 1)
                                                .background(Color.green.opacity(0.14), in: StudioPixelShape())
                                        }
                                    }
                                    Text("\(p.provider.label) · \(p.model)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if store.activeProfileId == p.id {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.tint)
                                }
                            }
                        }
                        .foregroundStyle(.primary)
                        .swipeActions {
                            Button("删除", role: .destructive) {
                                store.remove(id: p.id)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("多模型档案")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.studioPanel, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    name = ""
                    provider = agent.settings.provider
                    model = agent.settings.model
                    customURL = agent.settings.customBaseURL
                    apiKey = ""
                    showAdd = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showAdd) {
            NavigationStack {
                Form {
                    TextField("档案名称（如 DeepSeek 强推理 / Gemini Pro）", text: $name)
                    Picker("供应商", selection: $provider) {
                        ForEach(AgentProviderMode.allCases) { m in Text(m.label).tag(m) }
                    }
                    .onChange(of: provider) { _, v in model = v.defaultModel }
                    TextField("模型名称", text: $model)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if provider == .customOpenAI {
                        TextField("HTTPS 接口地址", text: $customURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    SecureField("API Key（留空则沿用当前本机 Key）", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .scrollContentBackground(.hidden)
                .background(Color.studioFloor)
                .navigationTitle("新增模型档案")
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(Color.studioPanel, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { showAdd = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存并启用") {
                            let finalKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? KeychainAgentKeyStore.load()
                                : apiKey
                            let saved = store.upsert(name: name, provider: provider, model: model, customBaseURL: customURL, apiKey: finalKey)
                            store.applyProfile(saved, to: agent)
                            showAdd = false
                        }
                        .disabled(model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
    }
}

struct BidirectionalMCPCenterView: View {
    @ObservedObject var engine: InkordEngine
    @ObservedObject private var mcp = MCPClientManager.shared
    @State private var tab = 0 // 0=出站(Client), 1=入站(Server)
    @State private var showAddServer = false
    @State private var showImportJSON = false
    @State private var srvName = ""
    @State private var srvURL = ""
    @State private var srvToken = ""
    @State private var importJsonText = ""
    @State private var latestInboundToken = ""
    @State private var statusNote = ""

    var body: some View {
        VStack(spacing: 0) {
            Picker("MCP 方向", selection: $tab) {
                Text("连接外部 MCP (\(mcp.allEnabledTools.count) 工具)").tag(0)
                Text("对外暴露墨序 MCP").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

            if tab == 0 {
                List {
                    Section {
                        Text("墨序作为 MCP Client（Streamable HTTP JSON-RPC 2.0），接入外部 MCP 服务器后，发现的工具会自动注入墨序 AI 工具链直接调用。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Section("外部 MCP 服务器（\(mcp.servers.count)）") {
                        if mcp.servers.isEmpty {
                            Text("暂未添加外部 MCP 服务器，点击右上角「＋」添加或导入 Claude Desktop 风格 JSON 配置。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(mcp.servers) { srv in
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack {
                                        Text(srv.name).font(.subheadline.weight(.semibold))
                                        Spacer()
                                        Toggle("", isOn: Binding(
                                            get: { srv.enabled },
                                            set: { mcp.toggleServer(id: srv.id, enabled: $0) }
                                        ))
                                        .labelsHidden()
                                    }
                                    Text(srv.url)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    HStack {
                                        Text("已发现 \(srv.cachedTools.count) 个工具")
                                            .font(.caption2)
                                            .foregroundStyle(.tint)
                                        Spacer()
                                        Button("刷新工具") {
                                            Task { await mcp.refreshServer(id: srv.id) }
                                        }
                                        .font(.caption2.weight(.semibold))
                                    }
                                    if let err = srv.lastError, !err.isEmpty {
                                        Text("错误：\(err)")
                                            .font(.caption2)
                                            .foregroundStyle(.red)
                                    }
                                }
                                .padding(.vertical, 2)
                                .swipeActions {
                                    Button("删除", role: .destructive) {
                                        mcp.removeServer(id: srv.id)
                                    }
                                }
                            }
                        }
                    }

                    Section {
                        Button("导入 Claude Desktop / Open Minis JSON 配置") {
                            importJsonText = ""
                            showImportJSON = true
                        }
                        Button(mcp.isRefreshing ? "正在刷新全部 MCP 工具…" : "立即刷新全部已启用服务器") {
                            Task { await mcp.refreshAllServers() }
                        }
                        .disabled(mcp.isRefreshing || mcp.servers.isEmpty)
                    }
                }
            } else {
                List {
                    Section {
                        Text("让 Gemini / Claude Desktop / Cursor / Open Minis 通过标准 Streamable HTTP MCP 协议安全调用你的墨序知识库、提醒事项、账单汇总与小厨房菜单。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if !engine.hub.isLoggedIn {
                        Section {
                            Text("请先在「个人中心」登录墨序账号后再生成专属入站 MCP Token。")
                                .font(.footnote)
                                .foregroundStyle(.orange)
                        }
                    } else {
                        Section("墨序 MCP 接入点") {
                            let endpoint = "\(engine.hub.serverURLString.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/mcp"
                            LabeledContent("MCP URL", value: endpoint)
                            LabeledContent("当前 Token", value: engine.hub.mcpTokenConfigured ? engine.hub.mcpTokenPrefix : "未生成")

                            Button("生成 / 重置专属 MCP Token") {
                                Task {
                                    if let tok = await engine.hub.issueInboundMCPToken() {
                                        latestInboundToken = tok
                                        UIPasteboard.general.string = tok
                                        statusNote = "已生成新 Token 并自动复制到剪贴板！"
                                    }
                                }
                            }

                            if !latestInboundToken.isEmpty {
                                Button("一键复制 Gemini / Claude MCP 配置 JSON") {
                                    let cfg = """
                                    {
                                      "mcpServers": {
                                        "inkord": {
                                          "url": "\(endpoint)",
                                          "headers": {
                                            "Authorization": "Bearer \(latestInboundToken)"
                                          }
                                        }
                                      }
                                    }
                                    """
                                    UIPasteboard.general.string = cfg
                                    statusNote = "已复制标准 MCP JSON 配置（含你的专属 Token）！"
                                }
                                .fontWeight(.semibold)
                            }

                            if engine.hub.mcpTokenConfigured {
                                Button("吊销入站 MCP Token", role: .destructive) {
                                    Task {
                                        await engine.hub.revokeInboundMCPToken()
                                        latestInboundToken = ""
                                        statusNote = "已吊销入站 MCP Token"
                                    }
                                }
                            }
                        }

                        Section("知识库索引同步（供外部 MCP 检索）") {
                            Button("立即同步本地知识库文本索引（\(engine.wikiStore.notes.count) 份文档）") {
                                Task {
                                    let ok = await engine.hub.pushWikiIndexForMCP(wiki: engine.wikiStore)
                                    statusNote = ok ? "已同步知识库文本索引到个人私有云空间！" : "同步失败，请检查网络连接"
                                }
                            }
                            Text("仅上传标题、分类、标签与已提取正文索引到你的个人私有账号空间，用于外部 MCP 的 `inkord_wiki_search` / `inkord_wiki_read` 检索。")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if !statusNote.isEmpty {
                        Section {
                            Text(statusNote).font(.caption).foregroundStyle(.green)
                        }
                    }
                }
                .task {
                    if engine.hub.isLoggedIn {
                        await engine.hub.loadInboundMCPTokenStatus()
                    }
                }
            }
        }
        .navigationTitle("双向 MCP 中心")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.studioPanel, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            if tab == 0 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        srvName = ""
                        srvURL = ""
                        srvToken = ""
                        showAddServer = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
        }
        .sheet(isPresented: $showAddServer) {
            NavigationStack {
                Form {
                    TextField("名称（如 GitHub / Notion / 自建 MCP）", text: $srvName)
                    TextField("Streamable HTTP URL（https://.../mcp）", text: $srvURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Bearer Token（可选）", text: $srvToken)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .scrollContentBackground(.hidden)
                .background(Color.studioFloor)
                .navigationTitle("添加外部 MCP")
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(Color.studioPanel, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { showAddServer = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存并拉取工具") {
                            let s = mcp.upsertServer(name: srvName, url: srvURL, bearerToken: srvToken, enabled: true)
                            showAddServer = false
                            Task { await mcp.refreshServer(id: s.id) }
                        }
                        .disabled(srvURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
        .sheet(isPresented: $showImportJSON) {
            NavigationStack {
                Form {
                    Section("粘贴 Claude Desktop / Open Minis JSON") {
                        TextEditor(text: $importJsonText)
                            .frame(minHeight: 180)
                            .font(.caption.monospaced())
                    }
                }
                .scrollContentBackground(.hidden)
                .background(Color.studioFloor)
                .navigationTitle("导入 MCP JSON")
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(Color.studioPanel, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { showImportJSON = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("导入") {
                            let n = mcp.importClaudeDesktopJSON(importJsonText)
                            showImportJSON = false
                            if n > 0 {
                                Task { await mcp.refreshAllServers() }
                            }
                        }
                        .disabled(importJsonText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
    }
}
