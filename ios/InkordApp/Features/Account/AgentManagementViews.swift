import Contacts
import Foundation
import Security
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import UserNotifications
import WebKit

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


// MARK: - 7. AI Long-Term Memory Management View (Global Settings)

struct AgentMemoryManagerView: View {
    @ObservedObject var store = AgentMemoryStore.shared
    @State private var newContent = ""
    @State private var newCategory = "偏好"
    private let categories = ["偏好", "记账", "饮食", "习惯", "备忘"]

    var body: some View {
        List {
            Section {
                StudioSegmented(selection: $newCategory, choices: categories.map { ($0, $0) })

                HStack(spacing: 8) {
                    TextField("例如：默认用日用卡付款 / 不吃香菜", text: $newContent)
                        .font(.subheadline)
                    Button("添加") {
                        if store.upsert(category: newCategory, content: newContent) != nil {
                            newContent = ""
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .disabled(newContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            } header: {
                Text("新增长期记忆")
            } footer: {
                Text("对话中你表达长期偏好时，墨序 AI 也会自动记录到这里，并在每次新对话中生效。")
            }

            Section("已记住的偏好（\(store.items.count) 条）") {
                if store.items.isEmpty {
                    Text("还没有长期记忆，你可以直接在这里添加，或在 AI 对话里告诉它你的习惯。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.items) { item in
                        HStack(alignment: .top, spacing: 8) {
                            Text(item.category)
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.primary.opacity(0.08), in: StudioPixelShape())
                            Text(item.content)
                                .font(.subheadline)
                        }
                        .swipeActions(edge: .trailing) {
                            Button("删除", role: .destructive) {
                                store.delete(id: item.id)
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.studioFloor)
        .navigationTitle("AI 长期记忆")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.studioPanel, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }
}
