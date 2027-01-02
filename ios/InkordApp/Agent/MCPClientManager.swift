import Contacts
import Foundation
import Security
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WebKit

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
