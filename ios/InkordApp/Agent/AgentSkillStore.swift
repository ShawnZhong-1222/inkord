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
