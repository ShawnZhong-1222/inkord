import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Global Settings Hub (Unified Entry for All App Settings)

struct GlobalSettingsView: View {
    @ObservedObject var engine: InkordEngine
    @ObservedObject var hub: InkordHubManager
    @ObservedObject var agent: InkordAgentController
    @Environment(\.dismiss) private var dismiss

    init(engine: InkordEngine, agent: InkordAgentController) {
        self.engine = engine
        self.hub = engine.hub
        self.agent = agent
    }

    @State private var navPath: [SettingsDestination] = []

    // Budget quick editor
    @State private var showBudgetAlert = false
    @State private var budgetInput = ""

    // Full backup / Wiki backup
    @State private var showFullBackupImporter = false
    @State private var showMarkdownImporter = false
    @State private var showWikiBackupImporter = false
    @State private var shareFileURL: URL?
    @State private var shareTitle: String = ""
    @State private var shareSubtitle: String = ""
    @State private var showShareSheet = false

    private var activeBookBudgetCents: Int {
        if engine.activeBookId == "__all__" {
            let sum = engine.snapshot.resolvedBooks.reduce(0) { $0 + $1.budget_cents }
            return sum > 0 ? sum : engine.snapshot.budgetCents
        }
        if let b = engine.activeBook {
            return b.budget_cents > 0 ? b.budget_cents : (b.id == "default" ? engine.snapshot.budgetCents : 0)
        }
        return engine.snapshot.budgetCents
    }

    var body: some View {
        NavigationStack(path: $navPath) {
            List {
                // 0. Login & Family Hub Center (Top Priority Entry)
                Section("账号与家庭连接中心") {
                    Button {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            engine.openAccountCenter()
                        }
                    } label: {
                        let loggedIn = engine.hub.isLoggedIn
                        let detail: String = {
                            if let u = engine.hub.currentUser, loggedIn {
                                if let f = engine.hub.activeFamily {
                                    return "\(u.displayName) · \(f.name)"
                                }
                                return "\(u.displayName) · 已登录"
                            }
                            return "未登录 · 点击注册/登录"
                        }()
                        settingsRow(
                            icon: "person.2.circle.fill",
                            color: loggedIn ? .green : .blue,
                            title: "登录中心（云同步与家庭共享）",
                            detail: detail
                        )
                    }
                    .foregroundStyle(.primary)
                }

                // 0.5 Appearance, Theme & Pixel Studio Landing
                Section {
                    StudioSegmented(selection: Binding(get: { engine.appearanceMode }, set: { engine.setAppearanceMode($0) }), choices: InkordAppearanceMode.allCases.map { ($0, $0.label) })

                    VStack(alignment: .leading, spacing: 8) {
                        Text("主题配色")
                            .font(.subheadline)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(InkordThemeStyle.allCases) { style in
                                    let selected = engine.themeStyle == style
                                    Button {
                                        engine.setThemeStyle(style)
                                    } label: {
                                        HStack(spacing: 6) {
                                            Circle()
                                                .fill(style.swatchColor)
                                                .frame(width: 14, height: 14)
                                                .overlay(
                                                    Circle().stroke(Color.white.opacity(0.6), lineWidth: selected ? 1.5 : 0)
                                                )
                                            Text(style.label)
                                                .font(.caption.weight(selected ? .bold : .medium))
                                        }
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 7)
                                        .foregroundStyle(selected ? Color.white : Color.primary)
                                        .background(
                                            selected ? style.swatchColor : Color.primary.opacity(0.07),
                                            in: StudioPixelShape()
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 2)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("工作室时段场景")
                            .font(.subheadline)
                        StudioSegmented(
                            selection: Binding(get: { engine.studioTimeMode }, set: { engine.setStudioTimeMode($0) }),
                            choices: InkordStudioTimeMode.allCases.map { ($0, $0.label) }
                        )
                    }
                    .padding(.vertical, 2)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("我的像素头像")
                            .font(.subheadline)
                        PixelAvatarPickerStrip(
                            selected: engine.userAvatar,
                            initial: engine.hub.currentUser?.avatarInitial ?? "墨",
                            onSelect: { engine.setUserAvatar($0) }
                        )
                    }
                    .padding(.vertical, 2)
                } header: {
                    Text("外观与主题")
                } footer: {
                    Text("深浅色与主题配色会立即同步到 iPhone 桌面所有墨序小组件；工作室白天/黄昏/夜晚时段与像素头像均在此调整。")
                }

                // 1. Ledger Settings
                Section("记账与账本设置") {
                    NavigationLink(value: SettingsDestination.ledgerBooks) {
                        settingsRow(
                            icon: "books.vertical.fill",
                            color: .blue,
                            title: "多账本管理",
                            detail: "\(engine.snapshot.resolvedBooks.count) 个账本"
                        )
                    }

                    NavigationLink(value: SettingsDestination.ledgerCategories) {
                        settingsRow(
                            icon: "square.grid.2x2.fill",
                            color: .orange,
                            title: "收支分类与子分类",
                            detail: "\(engine.snapshot.categories.count) 项"
                        )
                    }

                    Button {
                        budgetInput = activeBookBudgetCents > 0 ? InkordFmt.yuan(activeBookBudgetCents) : "3000"
                        showBudgetAlert = true
                    } label: {
                        settingsRow(
                            icon: "chart.bar.doc.horizontal.fill",
                            color: .green,
                            title: "月度预算设置",
                            detail: activeBookBudgetCents > 0 ? "¥\(InkordFmt.yuan(activeBookBudgetCents))" : "未设置"
                        )
                    }
                    .foregroundStyle(.primary)

                    NavigationLink(value: SettingsDestination.ledgerImportExport) {
                        settingsRow(
                            icon: "arrow.up.arrow.down.circle.fill",
                            color: .teal,
                            title: "账单导入与导出",
                            detail: "iCost / 微信 / 支付宝 / JSON"
                        )
                    }
                }

                // 2. AI Agent Settings
                Section("墨序 AI Agent") {
                    NavigationLink(value: SettingsDestination.agent) {
                        settingsRow(
                            icon: "sparkles",
                            color: .purple,
                            title: "模型、API Key 与权限",
                            detail: agent.hasConfiguredKey ? agent.settings.provider.label : "未配置 Key"
                        )
                    }

                    NavigationLink(value: SettingsDestination.agentMemory) {
                        settingsRow(
                            icon: "brain.head.profile",
                            color: .mint,
                            title: "AI 长期记忆",
                            detail: "\(AgentMemoryStore.shared.items.count) 条偏好"
                        )
                    }

                    NavigationLink(value: SettingsDestination.agentProfiles) {
                        settingsRow(
                            icon: "cpu.fill",
                            color: .indigo,
                            title: "多模型档案（对话快切）",
                            detail: "\(AgentModelProfileStore.shared.profiles.count) 套档案"
                        )
                    }

                    NavigationLink(value: SettingsDestination.agentSkills) {
                        settingsRow(
                            icon: "doc.text.fill",
                            color: .orange,
                            title: "SKILL.md 技能库",
                            detail: "\(AgentSkillStore.shared.activeSkills.count) 项启用"
                        )
                    }

                    NavigationLink(value: SettingsDestination.mcpCenter) {
                        settingsRow(
                            icon: "point.3.connected.trianglepath.dotted",
                            color: .blue,
                            title: "双向 MCP 中心",
                            detail: "\(MCPClientManager.shared.allEnabledTools.count) 外部工具"
                        )
                    }
                }

                // 3. Local Data & Wiki Backup
                Section("本机数据与知识库") {
                    Button {
                        prepareFullBackup()
                    } label: {
                        settingsRow(
                            icon: "externaldrive.badge.timemachine",
                            color: .indigo,
                            title: "导出整库备份 (.json)",
                            detail: "含账单/提醒/待办/笔记"
                        )
                    }
                    .foregroundStyle(.primary)

                    Button {
                        showFullBackupImporter = true
                    } label: {
                        settingsRow(
                            icon: "arrow.counterclockwise.circle.fill",
                            color: .indigo,
                            title: "从整库备份恢复",
                            detail: "覆盖恢复"
                        )
                    }
                    .foregroundStyle(.primary)

                    Button {
                        showMarkdownImporter = true
                    } label: {
                        settingsRow(
                            icon: "doc.badge.plus",
                            color: .brown,
                            title: "导入文档到知识库",
                            detail: "PDF / Office / TXT / MD"
                        )
                    }
                    .foregroundStyle(.primary)

                    Button {
                        prepareWikiBackup()
                    } label: {
                        settingsRow(
                            icon: "book.closed.fill",
                            color: .brown,
                            title: "导出知识库备份 (.json)",
                            detail: "\(engine.wikiStore.notes.count) 篇"
                        )
                    }
                    .foregroundStyle(.primary)

                    Button {
                        showWikiBackupImporter = true
                    } label: {
                        settingsRow(
                            icon: "tray.and.arrow.down.fill",
                            color: .brown,
                            title: "恢复知识库备份",
                            detail: ""
                        )
                    }
                    .foregroundStyle(.primary)

                    Button {
                        engine.wikiStore.reload()
                        engine.showToast("已重新扫描本地知识库（共 \(engine.wikiStore.notes.count) 篇）")
                    } label: {
                        settingsRow(
                            icon: "folder.badge.gearshape",
                            color: .gray,
                            title: "扫描本地 Markdown 目录",
                            detail: ""
                        )
                    }
                    .foregroundStyle(.primary)
                }

                // 4. System Integration & Shortcuts
                Section("iPhone 系统联动与快捷指令") {
                    NavigationLink(value: SettingsDestination.shortcuts) {
                        settingsRow(
                            icon: "bolt.circle.fill",
                            color: .pink,
                            title: "快捷指令离线直写说明",
                            detail: "截图记账 / 添加提醒 / 写笔记"
                        )
                    }

                    Button {
                        Task { await engine.syncIosReminders() }
                    } label: {
                        settingsRow(
                            icon: "checklist.checked",
                            color: .red,
                            title: "导入/同步苹果提醒事项（含循环）",
                            detail: "手动一次导入"
                        )
                    }
                    .foregroundStyle(.primary)
                }

                // 5. About & Server Direct Release Update
                Section("关于墨序与服务器直连更新") {
                    LabeledContent("当前版本", value: "v\(InkordHubManager.currentVersionString) (Build \(InkordHubManager.currentBuildNumber))")

                    Button {
                        Task {
                            _ = await hub.checkAppUpdate(silent: false)
                            if !hub.updateStatusMessage.isEmpty {
                                engine.showToast(hub.updateStatusMessage)
                            }
                        }
                    } label: {
                        settingsRow(
                            icon: "arrow.down.circle.fill",
                            color: hub.hasAvailableIOSUpdate ? .orange : .blue,
                            title: hub.isCheckingUpdate ? "正在检查服务器更新…" : "检查服务器安装包更新",
                            detail: hub.hasAvailableIOSUpdate
                                ? "新版本 v\(hub.latestIOSRelease?.version ?? "")"
                                : (hub.latestIOSRelease.map { "服务器 v\($0.version)" } ?? "直连自家服务器")
                        )
                    }
                    .foregroundStyle(.primary)
                    .disabled(hub.isCheckingUpdate)

                    if let rel = hub.latestIOSRelease {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("服务器已托管：v\(rel.version) (Build \(rel.build)) · \(rel.formattedSizeMB)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(hub.hasAvailableIOSUpdate ? Color.orange : Color.secondary)
                            if let notes = rel.notes, !notes.isEmpty {
                                Text(notes)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)

                        if let bariIpa = rel.baristoreIpaUrl, let bariURL = URL(string: bariIpa) {
                            Button {
                                let miniURL = rel.baristoreMiniIpaUrl.flatMap { URL(string: $0) }
                                let dlURL = URL(string: rel.downloadUrl)
                                UIApplication.shared.open(bariURL) { ok in
                                    if !ok, let miniURL {
                                        Task { @MainActor in
                                            UIApplication.shared.open(miniURL) { ok2 in
                                                if !ok2, let dlURL {
                                                    Task { @MainActor in UIApplication.shared.open(dlURL) }
                                                }
                                            }
                                        }
                                    } else if !ok, let dlURL {
                                        Task { @MainActor in UIApplication.shared.open(dlURL) }
                                    }
                                }
                            } label: {
                                settingsRow(
                                    icon: "arrow.down.app.fill",
                                    color: .purple,
                                    title: "用 BariStore 直接安装最新 IPA",
                                    detail: "自动唤起 BariStore"
                                )
                            }
                            .foregroundStyle(.primary)
                        }

                        if let bariSrc = rel.baristoreSourceUrl, let bariSrcURL = URL(string: bariSrc) {
                            Button {
                                let fallbackSrc = rel.sourceUrl
                                let eng = engine
                                UIApplication.shared.open(bariSrcURL) { ok in
                                    if !ok, let srcStr = fallbackSrc {
                                        Task { @MainActor in
                                            UIPasteboard.general.string = srcStr
                                            eng.showToast("已复制 BariStore 私有源链接，请在 BariStore 添加源处粘贴")
                                        }
                                    }
                                }
                            } label: {
                                settingsRow(
                                    icon: "plus.app.fill",
                                    color: .indigo,
                                    title: "一键添加到 BariStore 更新源",
                                    detail: "订阅私有源"
                                )
                            }
                            .foregroundStyle(.primary)
                        }

                        if let srcStr = rel.sourceUrl, !srcStr.isEmpty {
                            Button {
                                UIPasteboard.general.string = srcStr
                                engine.showToast("已复制 BariStore / AltSource 私有源链接")
                            } label: {
                                settingsRow(
                                    icon: "doc.on.doc.fill",
                                    color: .teal,
                                    title: "复制 BariStore 私有源链接",
                                    detail: "手动添加源"
                                )
                            }
                            .foregroundStyle(.primary)
                        }

                        if let dlURL = URL(string: rel.downloadUrl) {
                            Button {
                                UIApplication.shared.open(dlURL)
                            } label: {
                                settingsRow(
                                    icon: "square.and.arrow.down.fill",
                                    color: .green,
                                    title: "直接从服务器下载最新 IPA",
                                    detail: "适合 LiveContainer / 文件"
                                )
                            }
                            .foregroundStyle(.primary)
                        }
                    }

                    LabeledContent("本机账单", value: "\(engine.snapshot.entries.count) 笔 · \(engine.snapshot.accounts.count) 个账户")
                    LabeledContent("本地知识库", value: "\(engine.wikiStore.notes.count) 份文档")
                    LabeledContent("本地小厨房", value: "\(engine.kitchenStore.dishes.count) 道菜 · \(engine.kitchenStore.orders.count) 份餐单")
                    LabeledContent("连接中心", value: engine.hub.isLoggedIn ? (engine.hub.activeFamily != nil ? "已登录 · 家庭协同" : "已登录 · 云同步") : "纯本地离线")
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.studioFloor)
            .navigationTitle("全局设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.studioPanel, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .navigationDestination(for: SettingsDestination.self) { dest in
                switch dest {
                case .ledgerBooks:
                    BooksManagerView(engine: engine)
                case .ledgerCategories:
                    CategoryManagerView(engine: engine)
                case .ledgerImportExport:
                    LedgerImportExportView(engine: engine)
                case .agent:
                    AgentSettingsFormView(agent: agent)
                case .agentMemory:
                    AgentMemoryManagerView()
                case .agentSkills:
                    AgentSkillsManagerView()
                case .agentProfiles:
                    AgentProfilesManagerView(agent: agent)
                case .mcpCenter:
                    BidirectionalMCPCenterView(engine: engine)
                case .shortcuts:
                    ShortcutsGuideSettingsView()
                case .cloudSync:
                    CloudSyncSettingsView(engine: engine)
                }
            }
            .onAppear {
                if let target = engine.pendingSettingsDestination {
                    engine.pendingSettingsDestination = nil
                    navPath = [target]
                }
            }
            .alert("设置月度预算（元）", isPresented: $showBudgetAlert) {
                TextField("填 0 关闭预算", text: $budgetInput)
                    .keyboardType(.decimalPad)
                Button("取消", role: .cancel) {}
                Button("保存") {
                    let val = Double(budgetInput) ?? 0
                    Task { await engine.setBudget(yuan: val) }
                }
            }
            .fileImporter(
                isPresented: $showFullBackupImporter,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url) {
                        if !engine.importFullBackupJSON(data) {
                            engine.showToast("整库备份格式无效")
                        }
                    }
                } else if case .failure(let err) = result {
                    engine.showToast("读取备份失败：\(err.localizedDescription)")
                }
            }
            .fileImporter(
                isPresented: $showMarkdownImporter,
                allowedContentTypes: [.item],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    let n = engine.wikiStore.importFiles(urls: urls)
                    engine.refreshLocalWidgetSummary()
                    engine.showToast(n > 0 ? "成功存入 \(n) 个文件到知识库" : "未读取到有效文件")
                case .failure(let err):
                    engine.showToast("导入失败：\(err.localizedDescription)")
                }
            }
            .fileImporter(
                isPresented: $showWikiBackupImporter,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url) {
                        let n = engine.wikiStore.importBackupJSON(data)
                        engine.showToast(n > 0 ? "已从备份恢复 \(n) 篇笔记" : "知识库备份格式无效")
                    }
                } else if case .failure(let err) = result {
                    engine.showToast("读取备份失败：\(err.localizedDescription)")
                }
            }
            .sheet(isPresented: $showShareSheet) {
                if let shareFileURL {
                    NavigationStack {
                        VStack(spacing: 16) {
                            Image(systemName: "externaldrive.badge.checkmark")
                                .font(.system(size: 44))
                            Text(shareTitle).font(.headline)
                            Text(shareSubtitle)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            ShareLink(item: shareFileURL) {
                                Label("保存到「文件」或分享", systemImage: "square.and.arrow.up")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(InkPrimaryButtonStyle())
                        }
                        .padding(24)
                        .navigationTitle("导出备份")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbarBackground(Color.studioPanel, for: .navigationBar)
                        .toolbarBackground(.visible, for: .navigationBar)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("完成") { showShareSheet = false }
                            }
                        }
                    }
                    .presentationDetents([.medium])
                }
            }
        }
    }

    private func settingsRow(icon: String, color: Color, title: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(color, in: StudioPixelShape())
            Text(title)
                .font(.subheadline)
            Spacer()
            if !detail.isEmpty {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private func prepareFullBackup() {
        guard let data = engine.exportFullBackupJSON() else {
            engine.showToast("生成备份失败")
            return
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkord-full-backup-\(InkordFmt.todayString()).json")
        do {
            try data.write(to: url, options: .atomic)
            shareFileURL = url
            shareTitle = "墨序整库备份已生成"
            shareSubtitle = "包含全部记账、账户、提醒事项、今日待办及 \(engine.wikiStore.notes.count) 篇本地知识库笔记。"
            showShareSheet = true
        } catch {
            engine.showToast("写入备份文件失败")
        }
    }

    private func prepareWikiBackup() {
        guard let data = engine.wikiStore.exportBackupJSON() else {
            engine.showToast("生成知识库备份失败")
            return
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkord-wiki-backup-\(InkordFmt.todayString()).json")
        do {
            try data.write(to: url, options: .atomic)
            shareFileURL = url
            shareTitle = "知识库备份已就绪（共 \(engine.wikiStore.notes.count) 篇）"
            shareSubtitle = "可保存到 iPhone「文件」App 或 iCloud Drive，随时一键恢复。"
            showShareSheet = true
        } catch {
            engine.showToast("写入知识库备份失败")
        }
    }
}

// MARK: - Ledger Import & Export Subpage (Inside Global Settings)

struct LedgerImportExportView: View {
    @ObservedObject var engine: InkordEngine

    @State private var showImportPicker = false
    @State private var importPreview: LedgerImportPreview? = nil
    @State private var importTargetBookId: String = "default"
    @State private var importUpdateBalances: Bool = false
    @State private var importSkipDuplicates: Bool = true
    @State private var exportShareURL: URL? = nil
    @State private var exportShareTitle: String = ""
    @State private var showExportSheet: Bool = false

    var body: some View {
        List {
            Section {
                Button {
                    showImportPicker = true
                } label: {
                    Label("导入账单文件（iCost / 微信 / 支付宝 CSV / 墨序 JSON）", systemImage: "square.and.arrow.down")
                }
            } header: {
                Text("导入账单")
            } footer: {
                Text("支持自动识别 UTF-8 与支付宝 GBK 编码，导入前会预览笔数与金额，默认自动跳过重复账单。")
            }

            Section("导出账单") {
                Button {
                    exportCSV(scope: .currentMonth(month: engine.selectedMonth, bookId: engine.activeBookId), label: "本月账单-\(engine.selectedMonth).csv")
                } label: {
                    Label("导出本月账单 CSV（\(engine.selectedMonth)）", systemImage: "tablecells")
                }

                Button {
                    let bName = engine.activeBook?.name ?? "全部账本"
                    exportCSV(scope: .currentBook(bookId: engine.activeBookId), label: "\(bName)-全部.csv")
                } label: {
                    Label("导出当前账本全部 CSV", systemImage: "doc.plaintext")
                }

                Button {
                    exportCSV(scope: .allBooks, label: "墨序全部账单-\(InkordFmt.todayString()).csv")
                } label: {
                    Label("导出所有账本合并 CSV", systemImage: "doc.on.doc")
                }

                Button {
                    exportJSON()
                } label: {
                    Label("导出完整记账备份 (.json，含账本/账户/分类)", systemImage: "externaldrive")
                }
            }
        }
        .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.studioFloor)
        .navigationTitle("账单导入与导出")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.studioPanel, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .fileImporter(
            isPresented: $showImportPicker,
            allowedContentTypes: [.commaSeparatedText, .plainText, .json, UTType(filenameExtension: "csv") ?? .plainText],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url) else {
                    engine.showToast("无法读取所选文件")
                    return
                }
                let defaultBook = engine.activeBookId == "__all__" ? "default" : engine.activeBookId
                importTargetBookId = defaultBook
                if let parsed = LedgerTransferCodec.parseImportData(data, snapshot: engine.snapshot, targetBookId: defaultBook),
                   !parsed.entries.isEmpty {
                    importPreview = parsed
                } else {
                    engine.showToast("未识别到有效账单（支持 iCost / 微信 / 支付宝 CSV 与墨序 JSON）")
                }
            case .failure(let err):
                engine.showToast("打开文件失败：\(err.localizedDescription)")
            }
        }
        .sheet(isPresented: Binding(
            get: { importPreview != nil },
            set: { if !$0 { importPreview = nil } }
        )) {
            if let preview = importPreview {
                NavigationStack {
                    Form {
                        Section("识别结果") {
                            LabeledContent("账单格式", value: preview.format.rawValue)
                            LabeledContent("可导入笔数", value: "\(preview.entries.count) 笔")
                            if preview.skippedRows > 0 {
                                LabeledContent("已忽略", value: "\(preview.skippedRows) 行")
                            }
                            LabeledContent("总支出", value: "¥\(InkordFmt.yuan(preview.expenseCents))")
                            LabeledContent("总收入", value: "¥\(InkordFmt.yuan(preview.incomeCents))")
                        }
                        Section("导入选项") {
                            Picker("导入到账本", selection: $importTargetBookId) {
                                ForEach(engine.snapshot.resolvedBooks) { b in
                                    Text(b.name).tag(b.id)
                                }
                            }
                            Toggle("自动跳过重复账单", isOn: $importSkipDuplicates)
                            Toggle("同步扣减/增加账户余额", isOn: $importUpdateBalances)
                        }
                        Section {
                            Button {
                                _ = engine.importLedgerEntries(
                                    preview.entries,
                                    intoBookId: importTargetBookId,
                                    updateBalances: importUpdateBalances,
                                    skipDuplicates: importSkipDuplicates
                                )
                                importPreview = nil
                            } label: {
                                Text("确认导入 \(preview.entries.count) 笔账单")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(InkPrimaryButtonStyle())
                            .listRowBackground(Color.clear)
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .background(Color.studioFloor)
                    .navigationTitle("导入账单预览")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbarBackground(Color.studioPanel, for: .navigationBar)
                    .toolbarBackground(.visible, for: .navigationBar)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") { importPreview = nil }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showExportSheet) {
            if let exportShareURL {
                NavigationStack {
                    VStack(spacing: 16) {
                        Image(systemName: "doc.badge.arrow.up")
                            .font(.system(size: 44))
                        Text(exportShareTitle).font(.headline)
                        Text("可保存到「文件」App、iCloud Drive 或发送到电脑打开。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        ShareLink(item: exportShareURL) {
                            Label("保存或分享账单文件", systemImage: "square.and.arrow.up")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(InkPrimaryButtonStyle())
                    }
                    .padding(24)
                    .navigationTitle("导出账单")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbarBackground(Color.studioPanel, for: .navigationBar)
                    .toolbarBackground(.visible, for: .navigationBar)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完成") { showExportSheet = false }
                        }
                    }
                }
                .presentationDetents([.medium])
            }
        }
    }

    private func exportCSV(scope: LedgerTransferCodec.ExportScope, label: String) {
        let csv = engine.generateLedgerCSV(scope: scope)
        let safeName = label.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(safeName)
        do {
            try csv.write(to: url, atomically: true, encoding: .utf8)
            exportShareURL = url
            exportShareTitle = safeName
            showExportSheet = true
        } catch {
            engine.showToast("生成 CSV 失败")
        }
    }

    private func exportJSON() {
        guard let data = engine.generateLedgerJSON() else {
            engine.showToast("生成 JSON 失败")
            return
        }
        let name = "inkord-ledger-\(InkordFmt.todayString()).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try data.write(to: url, options: .atomic)
            exportShareURL = url
            exportShareTitle = name
            showExportSheet = true
        } catch {
            engine.showToast("写入 JSON 失败")
        }
    }
}

// MARK: - Shortcuts Guide Subpage

struct ShortcutsGuideSettingsView: View {
    var body: some View {
        List {
            Section("推荐快捷指令：智能截图记账") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("在 iPhone「快捷指令」App 中新建两条动作：")
                        .font(.subheadline.weight(.semibold))
                    Text("1. 添加「截屏」")
                    Text("2. 搜索「墨序」→ 添加「智能截图记账」，传入「截屏」")
                    Text("3. 保持「运行时弹窗选择分类/账本/账户」为开启")
                    Text("触发后自动抓取屏幕金额，并依次弹窗让你选择：类型（支出/收入/转账）→ 账本 → 分类与子分类（或转账的转出/转入账户）→ 付款/收款账户。")
                        .foregroundStyle(.secondary)
                }
                .font(.caption)
                .padding(.vertical, 4)
            }

            Section("内置离线 App Intents（无需服务器）") {
                intentItem("智能截图记账", desc: "本机 Vision OCR 识别金额与商户，逐步弹窗选账本/分类/子分类/账户")
                intentItem("墨序记一笔", desc: "直接指定收支类型、金额、分类、账本与账户记账")
                intentItem("墨序新建知识库笔记", desc: "离线直接写入本地 Markdown 知识库")
            }
        }
        .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.studioFloor)
        .navigationTitle("快捷指令说明")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.studioPanel, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }

    private func intentItem(_ title: String, desc: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(desc).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Optional Cloud Sync Subpage (Dual-Person Ledger & Kitchen)

struct CloudSyncSettingsView: View {
    @ObservedObject var engine: InkordEngine
    @State private var username: String = ""
    @State private var password: String = ""

    var body: some View {
        let tm = engine.snapshot.tokenMeta
        let endpoint = "\(InkordConfig.baseURL.absoluteString)/wiki/personal/ingest"

        return Form {
            Section {
                HStack {
                    Text("连接状态")
                    Spacer()
                    Text(engine.isCloudConnected ? "已连接" : "纯本地模式")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(engine.isCloudConnected ? Color.green : Color.secondary)
                }
                if engine.isCloudConnected {
                    LabeledContent("当前账号", value: engine.currentUser.isEmpty ? "站主" : engine.currentUser)
                    Toggle("开启双人同步记账", isOn: Binding(
                        get: { engine.cloudLedgerSyncEnabled },
                        set: { engine.setCloudLedgerSyncEnabled($0) }
                    ))
                    LabeledContent("待同步队列", value: "\(engine.pendingQueue.count) 条")
                    if let last = engine.lastSyncedAt {
                        LabeledContent("上次同步", value: InkordFmt.hmString(last))
                    }
                    Button {
                        Task { await engine.syncAll(silent: false) }
                    } label: {
                        Label(engine.isSyncing ? "正在同步…" : "立即同步", systemImage: "arrow.clockwise")
                    }
                    .disabled(engine.isSyncing)
                }
            } header: {
                Text("服务器云协同（可选）")
            } footer: {
                Text("仅在需要使用「双人同步记账」或「家庭小厨房联机点菜」时连接服务器；日常单人记账、健康与知识库全部纯本机运行。")
            }

            if engine.isCloudConnected {
                Section("云端快捷指令同步令牌（可选）") {
                    LabeledContent("令牌状态", value: tm?.configured == true ? "已启用 (\(tm?.prefix ?? ""))" : "未生成")
                    if let newTok = engine.newlyRotatedShortcutToken {
                        Text(newTok)
                            .font(.system(.caption2, design: .monospaced))
                            .textSelection(.enabled)
                        Button("复制令牌") {
                            UIPasteboard.general.string = newTok
                            engine.showToast("已复制同步令牌")
                        }
                    }
                    Button(tm?.configured == true ? "重置云端令牌" : "生成云端令牌") {
                        Task { await engine.rotateShortcutToken() }
                    }
                    if tm?.configured == true {
                        Button("撤销令牌", role: .destructive) {
                            Task { await engine.revokeShortcutToken() }
                        }
                    }
                    Button("复制 HTTPS 写入接口地址") {
                        UIPasteboard.general.string = endpoint
                        engine.showToast("已复制接口地址")
                    }
                }

                Section {
                    Button("断开服务器（切回纯本地模式）", role: .destructive) {
                        Task { await engine.logout() }
                    }
                }
            } else {
                Section("登录墨序个人服务器") {
                    TextField("站主账号", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("密码", text: $password)
                    if let err = engine.loginError {
                        Text(err).font(.caption).foregroundStyle(.red)
                    }
                    Button {
                        Task { await engine.login(name: username, pw: password) }
                    } label: {
                        HStack {
                            if engine.loginBusy { ProgressView().padding(.trailing, 4) }
                            Text(engine.loginBusy ? "正在连接…" : "登录并启用云协同")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(InkPrimaryButtonStyle(compact: true))
                    .listRowBackground(Color.clear)
                    .disabled(engine.loginBusy)
                }
            }
        }
        .navigationTitle("服务器云协同")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.studioPanel, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }
}
