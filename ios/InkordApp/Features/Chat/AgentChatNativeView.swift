import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct AgentChatNativeView: View {
    @ObservedObject var engine: InkordEngine
    @ObservedObject var agent: InkordAgentController
    @ObservedObject private var memoryStore = AgentMemoryStore.shared
    @ObservedObject private var episodeStore = AgentEpisodeStore.shared
    var embedded: Bool = false
    var showEmbeddedSettings: Bool = true
    @State private var inputText = ""
    @State private var expandedReasoningIds: Set<String> = []
    @State private var showCompactedSummary = false
    @State private var showBrainSheet = false
    @State private var brainTab: Int = 0
    @State private var showSearchBar = false
    @State private var searchQuery = ""
    @State private var newMemoryCat = "偏好"
    @State private var newMemoryText = ""
    @State private var pickedPhotoItem: PhotosPickerItem? = nil
    @State private var attachedImageData: Data? = nil
    @State private var attachedPreviewImage: UIImage? = nil
    @State private var showFileImporter = false
    @State private var attachedFileNote: WikiNote? = nil
    @FocusState private var isComposerFocused: Bool

    private var isExpandedChat: Bool { !embedded || engine.studioPanel == .chat }

    private struct ToolJumpTarget: Identifiable, Hashable {
        let id: String
        let label: String
        let glyph: String
        let tab: NativeTab?
        let section: String?
        let openFamilyReminders: Bool
    }

    private func toolJumpTargets(for traces: [AgentToolTrace]) -> [ToolJumpTarget] {
        var seen = Set<String>()
        var out: [ToolJumpTarget] = []
        for tr in traces where tr.succeeded {
            let low = tr.name.lowercased()
            let item: ToolJumpTarget?
            if low == "reminder_send_family" || low == "reminder_family_status" {
                item = ToolJumpTarget(id: "fam_rem", label: "查看家庭提醒", glyph: "today", tab: nil, section: nil, openFamilyReminders: true)
            } else if low.hasPrefix("ledger_") || low.contains("budget") {
                item = ToolJumpTarget(id: "ledger", label: "去记账查看", glyph: "ledger", tab: .ledger, section: "list", openFamilyReminders: false)
            } else if low.hasPrefix("kitchen_") || low.contains("dish") || low.contains("recipe") {
                let sec = low.contains("order") ? "orders" : "menu"
                item = ToolJumpTarget(id: "kitchen_\(sec)", label: sec == "orders" ? "看今日餐单" : "去小厨房查看", glyph: "kitchen", tab: .kitchen, section: sec, openFamilyReminders: false)
            } else if low.hasPrefix("wiki_") {
                item = ToolJumpTarget(id: "wiki", label: "去知识库查看", glyph: "wiki", tab: .wiki, section: nil, openFamilyReminders: false)
            } else if low.hasPrefix("reminder_") || low.hasPrefix("calendar_") || low.hasPrefix("todo_") {
                item = ToolJumpTarget(id: "today", label: "去今天日程", glyph: "today", tab: .today, section: "reminders", openFamilyReminders: false)
            } else {
                item = nil
            }
            if let item, seen.insert(item.id).inserted {
                out.append(item)
            }
        }
        return out
    }

    @ViewBuilder
    private var studioContextRibbon: some View {
        if let ctx = engine.studioChatContext {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(ctx.badgeTitle)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.studioAccent)
                    Spacer()
                    Button {
                        engine.studioChatContext = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除房间上下文")
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(ctx.quickPrompts, id: \.self) { q in
                            Button {
                                inputText = q
                                sendComposedMessage()
                            } label: {
                                Text(q)
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(Color.studioPanel, in: StudioPixelShape())
                                    .overlay(StudioPixelShape().strokeBorder(Color.studioEdge, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.studioInset)
            .overlay(alignment: .top) { Rectangle().fill(Color.studioEdge).frame(height: 1.5).allowsHitTesting(false) }
        }
    }

    private let starterPrompts = [
        "汇总今天待办、本月支出与预算剩余",
        "在我的 PDF 手册里查一下 Global reset 相关说明",
        "帮我联网搜一下今天最新的科技新闻",
        "帮我记一笔午饭 32 元，用微信付款",
        "列出我未完成的 iPhone 系统提醒事项"
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if embedded { embeddedHeader }
                chatScrollArea

                if let approval = agent.pendingApproval {
                    approvalCard(approval)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                }

                if agent.isRunning && agent.pendingApproval == nil {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(agent.statusLine.isEmpty ? "墨序 AI 运行中…" : agent.statusLine)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("停止") { agent.stopRunning() }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.red)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(Color.studioPanel)
                }

                studioContextRibbon
                composerBar
            }
            .background(StudioBrickPaper())
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.studioPanel, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        isComposerFocused = false
                        engine.openAccountCenter()
                    } label: {
                        AccountToolbarAvatar(hub: engine.hub)
                    }
                    .accessibilityLabel("个人中心")
                }

                ToolbarItem(placement: .principal) {
                    Button {
                        isComposerFocused = false
                        showBrainSheet = true
                    } label: {
                        HStack(spacing: 4) {
                            Text("小墨")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.primary)
                            Text("· \(memoryStore.items.count)记忆")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) { showSearchBar.toggle() }
                        if !showSearchBar { searchQuery = "" }
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .accessibilityLabel("搜索对话")

                    Button {
                        isComposerFocused = false
                        expandedReasoningIds.removeAll()
                        agent.startNewTopic()
                    } label: {
                        Image(systemName: "plus.rectangle.on.rectangle")
                    }
                    .accessibilityLabel("开启新话题")

                    Button {
                        isComposerFocused = false
                        showBrainSheet = true
                    } label: {
                        Image(systemName: "brain.head.profile")
                    }
                    .accessibilityLabel("小墨大脑")

                    Button {
                        isComposerFocused = false
                        engine.openGlobalSettings()
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("全局设置")
                }
            }
            .toolbar(embedded ? .hidden : .visible, for: .navigationBar)
            .onChange(of: engine.studioPanel) { _, panel in
                if embedded && panel != nil && panel != .chat { isComposerFocused = false }
            }
            .sheet(isPresented: $showBrainSheet) {
                xiaomoBrainSheet
            }
        }
    }

    private var embeddedHeader: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Button {
                    isComposerFocused = false
                    if engine.studioPanel == .chat { engine.closeStudioPanel() }
                    else { engine.openStudioPanel(.chat) }
                } label: {
                    Image(systemName: isExpandedChat ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .font(.caption.weight(.bold))
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel(isExpandedChat ? "显示工作室" : "全屏展开对话")
                Button {
                    isComposerFocused = false
                    showBrainSheet = true
                } label: {
                    HStack(spacing: 7) {
                        StudioGlyph(kind: "ai", size: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("小墨").font(.subheadline.weight(.bold))
                            let brainStat = "\(memoryStore.items.count) 记忆 · \(episodeStore.episodes.count) 纪要"
                            Text(agent.isRunning ? "正在处理任务" : (memoryStore.items.isEmpty && episodeStore.episodes.isEmpty ? "单一主线 · 同屏直聊" : brainStat))
                                .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .frame(minHeight: 36)
                }
                .accessibilityLabel("打开小墨大脑")
                Spacer(minLength: 4)
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { showSearchBar.toggle() }
                    if !showSearchBar { searchQuery = "" }
                } label: {
                    Image(systemName: showSearchBar ? "xmark.circle" : "magnifyingglass")
                        .font(.caption.weight(.semibold))
                        .frame(width: 34, height: 36)
                }
                .accessibilityLabel("搜索聊天记录")
                Button {
                    isComposerFocused = false
                    expandedReasoningIds.removeAll()
                    agent.startNewTopic()
                } label: {
                    Image(systemName: "plus.rectangle.on.rectangle")
                        .font(.caption.weight(.semibold))
                        .frame(width: 34, height: 36)
                }
                .accessibilityLabel("开启新话题")
                Button {
                    isComposerFocused = false
                    showBrainSheet = true
                } label: {
                    Image(systemName: "brain.head.profile")
                        .font(.caption.weight(.semibold))
                        .frame(width: 34, height: 36)
                }
                .accessibilityLabel("小墨大脑")
                if showEmbeddedSettings {
                    Button { isComposerFocused = false; engine.openGlobalSettings() } label: {
                        Image(systemName: "gearshape").font(.subheadline).frame(width: 34, height: 36)
                    }
                    .accessibilityLabel("全局设置")
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 6)
            .background(Color.studioInset)

            if showSearchBar {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.caption).foregroundStyle(.secondary)
                    TextField("搜索小墨聊天主线…", text: $searchQuery)
                        .font(.caption)
                        .textFieldStyle(.plain)
                    if !searchQuery.isEmpty {
                        Button { searchQuery = "" } label: {
                            Image(systemName: "xmark.circle.fill").font(.caption).foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.studioPanel)
            }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Color.studioEdge).frame(height: 2).allowsHitTesting(false) }
    }

    // MARK: - Xiaomo Brain Sheet (L3 Semantic Memory + L2 Episodic Timeline + L1 Context)

    private var xiaomoBrainSheet: some View {
        NavigationStack {
            VStack(spacing: 0) {
                StudioSegmented(selection: $brainTab, choices: [
                    (0, "长期记忆 (\(memoryStore.items.count))"),
                    (1, "情景纪要 (\(episodeStore.episodes.count))"),
                    (2, "上下文")
                ])
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                if brainTab == 0 {
                    List {
                        Section("新增长期记忆（L3 档案）") {
                            Picker("类别", selection: $newMemoryCat) {
                                ForEach(["档案", "偏好", "项目", "人际", "规则", "记账", "饮食", "习惯"], id: \.self) { c in
                                    Text(c).tag(c)
                                }
                            }
                            .pickerStyle(.menu)
                            HStack(spacing: 8) {
                                TextField("例：查芯片手册先给结论与寄存器表", text: $newMemoryText)
                                Button("记住") {
                                    if AgentMemoryStore.shared.upsert(category: newMemoryCat, content: newMemoryText, source: "manual") != nil {
                                        newMemoryText = ""
                                    }
                                }
                                .disabled(newMemoryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                        }

                        Section("已记住（置顶与规则常驻注入，其余按话题动态召回）") {
                            if memoryStore.items.isEmpty {
                                Text("暂无长期记忆。聊天中提及偏好、项目或规则时，小墨会在后台自动记住。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(memoryStore.items) { item in
                                    HStack(alignment: .top, spacing: 8) {
                                        Button {
                                            AgentMemoryStore.shared.togglePin(id: item.id)
                                        } label: {
                                            Image(systemName: item.isPinned ? "pin.fill" : "pin")
                                                .font(.caption)
                                                .foregroundStyle(item.isPinned ? Color.studioAccent : .secondary)
                                        }
                                        .buttonStyle(.plain)
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 6) {
                                                Text(item.category)
                                                    .font(.caption2.weight(.bold))
                                                    .foregroundStyle(Color.studioAccent)
                                                if item.source == "auto" {
                                                    Text("自动抽取")
                                                        .font(.caption2)
                                                        .foregroundStyle(.secondary)
                                                }
                                            }
                                            Text(item.content).font(.subheadline)
                                        }
                                    }
                                    .swipeActions(edge: .trailing) {
                                        Button(role: .destructive) {
                                            AgentMemoryStore.shared.delete(id: item.id)
                                        } label: { Label("删除", systemImage: "trash") }
                                    }
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                } else if brainTab == 1 {
                    List {
                        if episodeStore.episodes.isEmpty {
                            Text("暂无情景纪要。开启新话题或上下文自动压缩时，小墨会把关键结论沉淀为纪要卡供随时回忆。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(episodeStore.episodes) { ep in
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack {
                                        Text(ep.topic).font(.subheadline.weight(.bold))
                                        Spacer()
                                        Text(ep.day).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                                    }
                                    Text(ep.summary).font(.caption).foregroundStyle(.primary)
                                    if !ep.decisions.isEmpty {
                                        Text("结论：" + ep.decisions.joined(separator: " · "))
                                            .font(.caption2)
                                            .foregroundStyle(Color.studioAccent)
                                    }
                                }
                                .padding(.vertical, 3)
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        AgentEpisodeStore.shared.delete(id: ep.id)
                                    } label: { Label("删除", systemImage: "trash") }
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                } else {
                    List {
                        Section("L1 工作记忆状态") {
                            let usage = agent.currentContextUsage
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("当前上下文占用")
                                    Spacer()
                                    Text(usage.shortLabel).font(.caption.monospacedDigit()).foregroundStyle(usage.tintColor)
                                }
                                ProgressView(value: usage.ratio)
                                    .tint(usage.tintColor)
                                Text("主线共沉淀 \(agent.messages.filter { $0.role != "divider" }.count) 条消息，L3 长期记忆 \(memoryStore.items.count) 条，L2 情景纪要 \(episodeStore.episodes.count) 篇。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Section("上下文操作") {
                            Button {
                                showBrainSheet = false
                                agent.startNewTopic()
                            } label: {
                                Label("开启新话题分割线（沉淀当前对话为纪要）", systemImage: "plus.rectangle.on.rectangle")
                            }
                            Button {
                                showBrainSheet = false
                                Task { await agent.compactActiveConversation(manual: true) }
                            } label: {
                                Label("立即压缩当前工作记忆", systemImage: "arrow.down.right.and.arrow.up.left")
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Color.studioFloor)
            .navigationTitle("小墨大脑")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.studioPanel, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showBrainSheet = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func shortTimestamp(_ ts: Double) -> String {
        let d = Date(timeIntervalSince1970: ts)
        let day = InkordFmt.todayString(d)
        if day == InkordFmt.todayString() {
            return InkordFmt.hmString(d)
        }
        return String(day.dropFirst(5))
    }

    // MARK: - Chat Messages Area

    private var chatScrollArea: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    if agent.messages.isEmpty {
                        if embedded {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("开始和小墨对话").font(.headline)
                                Text("对话记录会在这里持续显示。可以提问、交办任务或添加附件。").font(.caption).foregroundStyle(.secondary)
                                if !agent.hasConfiguredKey {
                                    Button("配置 AI 模型") { engine.openGlobalSettings(.agent) }
                                }
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack {
                                        ForEach(["查今日安排", "查本月账单", "今晚吃啥", "查知识库"], id: \.self) { prompt in
                                            Button(prompt) { inputText = prompt; isComposerFocused = true }.buttonStyle(StudioOutlineButtonStyle()).frame(minHeight: 44)
                                        }
                                    }
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        } else { emptyWelcomeView }
                    } else {
                        let compactSplit = agent.activeCompactedBeforeCount
                        let compactSummary = agent.activeCompactedSummary ?? ""
                        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        let visibleMessages = q.isEmpty
                            ? agent.messages
                            : agent.messages.filter { $0.role != "divider" && $0.text.lowercased().contains(q) }
                        if !q.isEmpty {
                            Text("找到 \(visibleMessages.count) 条匹配消息")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        ForEach(Array(visibleMessages.enumerated()), id: \.element.id) { idx, msg in
                            let msgDay = InkordFmt.todayString(Date(timeIntervalSince1970: msg.createdAt))
                            let prevDay = idx > 0 ? InkordFmt.todayString(Date(timeIntervalSince1970: visibleMessages[idx - 1].createdAt)) : ""
                            if q.isEmpty && msgDay != prevDay {
                                dateBanner(day: msgDay)
                            }
                            if msg.isTopicDivider {
                                topicDividerRow(msg.text)
                                    .id(msg.id)
                            } else {
                                messageBubble(msg)
                                    .id(msg.id)
                            }
                            if q.isEmpty && compactSplit > 0 && idx == compactSplit - 1 && !compactSummary.isEmpty {
                                compactedDividerCard(count: compactSplit, summary: compactSummary)
                            }
                        }
                        Color.clear
                            .frame(height: 1)
                            .id("__chat_bottom__")
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .onAppear {
                guard !agent.messages.isEmpty else { return }
                proxy.scrollTo("__chat_bottom__", anchor: .bottom)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                    proxy.scrollTo("__chat_bottom__", anchor: .bottom)
                }
            }
            .onChange(of: agent.activeConversationId) { _, _ in
                guard !agent.messages.isEmpty else { return }
                proxy.scrollTo("__chat_bottom__", anchor: .bottom)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                    proxy.scrollTo("__chat_bottom__", anchor: .bottom)
                }
            }
            .onChange(of: agent.messages.count) { _, _ in
                guard !agent.messages.isEmpty else { return }
                withAnimation { proxy.scrollTo("__chat_bottom__", anchor: .bottom) }
            }
            .onChange(of: agent.streamScrollTick) { _, _ in
                guard !agent.messages.isEmpty else { return }
                proxy.scrollTo("__chat_bottom__", anchor: .bottom)
            }
        }
    }

    private func dateBanner(day: String) -> some View {
        let today = InkordFmt.todayString()
        let label = day == today ? "今天 · \(day)" : day
        return Text(label)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(Color.studioInset, in: StudioPixelShape())
            .frame(maxWidth: .infinity)
    }

    private func topicDividerRow(_ title: String) -> some View {
        HStack(spacing: 8) {
            Rectangle().fill(Color.studioEdge.opacity(0.6)).frame(height: 1)
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Color.studioAccent)
                .lineLimit(1)
            Rectangle().fill(Color.studioEdge.opacity(0.6)).frame(height: 1)
        }
        .padding(.vertical, 4)
    }

    private func compactedDividerCard(count: Int, summary: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    showCompactedSummary.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.caption2.weight(.semibold))
                    Text("以上 \(count) 条对话已压缩为摘要（点击\(showCompactedSummary ? "收起" : "查看")）")
                        .font(.caption2.weight(.semibold))
                    Spacer()
                    Image(systemName: showCompactedSummary ? "chevron.up" : "chevron.down")
                        .font(.caption2)
                }
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

            if showCompactedSummary {
                Divider()
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.045), in: StudioPixelShape())
    }

    private var emptyWelcomeView: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.title3)
                    Text("墨序 AI 核心大脑")
                        .font(.title3.bold())
                }
                Text("支持多对话切换、发图识图、扫描 PDF/表格版面 OCR、Word/Excel/PPT 离线解析、PDF 目录定位、流式思考与联网抓取网页，直接联动记账、知识库、系统提醒与日历。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Text("\(agent.settings.provider.label) · \(agent.settings.model)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("切换模型") {
                        engine.openGlobalSettings(.agent)
                    }
                    .font(.caption.weight(.semibold))
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .studioTile()

            if !agent.hasConfiguredKey {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Image(systemName: "key.fill")
                            .foregroundStyle(.orange)
                        Text("尚未配置 API Key")
                            .font(.subheadline.weight(.bold))
                    }
                    Text("支持 DeepSeek、Gemini 或任意 OpenAI 兼容接口。密钥仅保存在本机 iOS Keychain。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("前往全局设置配置 API Key") {
                        engine.openGlobalSettings(.agent)
                    }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(InkPrimaryButtonStyle(compact: true))
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .studioTile()
            }

            Text("试试这样吩咐墨序 AI")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            ForEach(starterPrompts, id: \.self) { prompt in
                Button {
                    isComposerFocused = false
                    agent.send(userText: prompt)
                } label: {
                    HStack {
                        Text(prompt)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(12)
                    .studioTile()
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 8)
    }

    private func messageBubble(_ msg: AgentChatMessage) -> some View {
        let isUser = msg.role == "user"
        let isStreamingThis = agent.streamingMessageId == msg.id
        let reasoningText = (msg.reasoning ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let isThinkingLive = isStreamingThis && msg.text.isEmpty && !reasoningText.isEmpty
        let isReasoningExpanded = isThinkingLive || expandedReasoningIds.contains(msg.id)

        return HStack {
            if isUser { Spacer(minLength: 40) }
            VStack(alignment: isUser ? .trailing : .leading, spacing: 8) {
                // 1. Live & Collapsible Reasoning / Thinking Process Card
                if !isUser && !reasoningText.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                if expandedReasoningIds.contains(msg.id) {
                                    expandedReasoningIds.remove(msg.id)
                                } else {
                                    expandedReasoningIds.insert(msg.id)
                                }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: isThinkingLive ? "brain.head.profile" : "lightbulb")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(isThinkingLive ? "正在深度思考…" : "思考过程（\(reasoningText.count) 字）")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Image(systemName: isReasoningExpanded ? "chevron.up" : "chevron.down")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)

                        if isReasoningExpanded {
                            Divider()
                            Text(reasoningText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .lineSpacing(3)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.045), in: StudioPixelShape())
                    .overlay(
                        StudioPixelShape()
                            .stroke(Color.primary.opacity(0.08), lineWidth: 0.7)
                    )
                }

                // 2. Live Tool Execution Traces
                if !msg.toolTraces.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(msg.toolTraces) { tr in
                            DisclosureGroup {
                                VStack(alignment: .leading, spacing: 4) {
                                    if !tr.argumentsSummary.isEmpty {
                                        Text("参数：\(tr.argumentsSummary)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Text(tr.resultSummary)
                                        .font(.system(.caption2, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 4)
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: tr.succeeded ? "checkmark.circle.fill" : "xmark.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(tr.succeeded ? Color.green : Color.orange)
                                    Text(tr.name)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.primary)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.primary.opacity(0.05), in: StudioPixelShape())
                        }
                    }
                }

                // 3. Message Answer Bubble (Markdown rendered for Assistant)
                if !msg.text.isEmpty || isUser || (isStreamingThis && reasoningText.isEmpty && msg.toolTraces.isEmpty) {
                    Group {
                        if msg.text.isEmpty && isStreamingThis {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.mini)
                                Text("思考中…")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } else if isUser {
                            VStack(alignment: .trailing, spacing: 5) {
                                if let attach = msg.attachmentNote, !attach.isEmpty {
                                    HStack(spacing: 4) {
                                        Image(systemName: "photo")
                                            .font(.caption2)
                                        Text(attach)
                                            .font(.caption2)
                                    }
                                    .opacity(0.85)
                                }
                                Text(msg.text)
                                    .font(.subheadline)
                                    .textSelection(.enabled)
                            }
                        } else {
                            AgentMarkdownView(text: msg.text + (isStreamingThis ? " ▍" : ""))
                        }
                    }
                    .foregroundStyle(isUser ? Color.studioFloor : Color.primary)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                    .background(
                        isUser ? Color.studioAccent : Color.studioPanel,
                        in: StudioPixelShape()
                    )
                    .overlay(StudioPixelShape().strokeBorder(Color.studioEdge, lineWidth: 1.5).allowsHitTesting(false))
                }
                // 4. Direct-Jump Linkage Pills from Executed Room Tools
                if !isUser && !msg.toolTraces.isEmpty {
                    let jumps = toolJumpTargets(for: msg.toolTraces)
                    if !jumps.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(jumps) { jmp in
                                    Button {
                                        isComposerFocused = false
                                        if jmp.openFamilyReminders {
                                            engine.hub.showFamilyReminderCenter = true
                                        } else if let tab = jmp.tab {
                                            engine.openStudioPanel(tab, section: jmp.section)
                                        }
                                    } label: {
                                        HStack(spacing: 4) {
                                            StudioGlyph(kind: jmp.glyph, size: 14)
                                            Text("\(jmp.label) →")
                                                .font(.caption2.weight(.bold))
                                        }
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(Color.studioInset, in: StudioPixelShape())
                                        .overlay(StudioPixelShape().strokeBorder(Color.studioAccent, lineWidth: 1.2))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                // 5. Auto-Learned Long-Term Memory Pills
                if !isUser, let learned = msg.learnedMemories, !learned.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(learned, id: \.self) { memText in
                                Button {
                                    brainTab = 0
                                    showBrainSheet = true
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "brain.head.profile")
                                            .font(.caption2)
                                        Text("已记住：\(memText)")
                                            .font(.caption2.weight(.medium))
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(Color.studioAccent)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.studioInset, in: StudioPixelShape())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            if !isUser { Spacer(minLength: 20) }
        }
    }

    private func approvalCard(_ approval: PendingToolApproval) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: approval.isDestructive ? "exclamationmark.triangle.fill" : "hand.raised.fill")
                    .foregroundStyle(approval.isDestructive ? Color.red : Color.orange)
                Text("请求执行：\(approval.title)")
                    .font(.subheadline.weight(.bold))
            }
            Text(approval.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(3)
            HStack(spacing: 10) {
                Button("拒绝") { agent.resolveApproval(approved: false) }
                    .frame(maxWidth: .infinity)
                    .buttonStyle(StudioOutlineButtonStyle())
                    .tint(.primary)
                Button {
                    agent.resolveApproval(approved: true)
                } label: {
                    Text("允许执行")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(InkPrimaryButtonStyle(compact: true, destructive: approval.isDestructive))
            }
        }
        .padding(12)
        .studioTile()
        .overlay(
            StudioPixelShape()
                .stroke(approval.isDestructive ? Color.red.opacity(0.5) : Color.orange.opacity(0.5), lineWidth: 1)
        )
    }

    private var composerBar: some View {
        let curLevel = agent.activeThinkingLevel
        return VStack(spacing: 6) {
            // OpenMinis-style Per-Chat Thinking Intensity + Context + Quota + Model Bar
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                Menu {
                    Section("当前对话深度思考强度（每对话独立）") {
                        ForEach(ThinkingLevel.allCases) { lvl in
                            Button {
                                agent.setActiveThinkingLevel(lvl)
                            } label: {
                                Label {
                                    VStack(alignment: .leading) {
                                        Text("\(lvl.label) · 最多 \(lvl.maxToolRounds) 轮工具")
                                        Text(lvl.subtitle)
                                    }
                                } icon: {
                                    Image(systemName: curLevel == lvl ? "checkmark.circle.fill" : lvl.iconName)
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: curLevel.iconName)
                            .font(.caption.weight(.semibold))
                        Text(curLevel.badgeText)
                            .font(.caption.weight(.semibold))
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .opacity(0.7)
                    }
                    .foregroundStyle(curLevel == .off ? Color.secondary : Color.studioFloor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        curLevel == .off ? Color.studioPanel : Color.primary,
                        in: StudioPixelShape()
                    )
                }

                let ctxUsage = agent.currentContextUsage
                Menu {
                    Section("当前对话上下文长度") {
                        Label("已用 \(ctxUsage.shortLabel)\(ctxUsage.isMeasured ? "（精确）" : "（估算）")", systemImage: "gauge.with.dots.needle.33percent")
                    }
                    Button {
                        Task { await agent.compactActiveConversation(manual: true) }
                    } label: {
                        Label("立即压缩早期上下文 (/compact)", systemImage: "arrow.down.right.and.arrow.up.left")
                    }
                    .disabled(agent.isRunning || agent.messages.count < 8)
                    Button {
                        engine.openGlobalSettings(.agentMemory)
                    } label: {
                        Label("管理 AI 长期记忆（\(AgentMemoryStore.shared.items.count) 条）", systemImage: "brain.head.profile")
                    }
                } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(ctxUsage.ratio >= 0.85 ? Color.red : (ctxUsage.ratio >= 0.70 ? Color.orange : Color.green))
                            .frame(width: 6, height: 6)
                        Text(ctxUsage.shortLabel)
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(ctxUsage.tintColor)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .studioTile()
                }

                // AI Quota & Balance Pill (Right Next to Context Indicator)
                let qSnap = agent.quotaSnapshot
                let qLabel = qSnap.shortPillLabel(todayTokens: agent.todayTotalTokens, hasKey: agent.hasConfiguredKey)
                let qDotColor: Color = {
                    if !agent.hasConfiguredKey { return .gray }
                    if qSnap.isLow { return .red }
                    if qSnap.hasBalance { return .green }
                    return .blue
                }()
                Menu {
                    Section("AI 额度与今日消耗") {
                        Label(qSnap.detailLine, systemImage: "creditcard")
                        Label(
                            "今日消耗：输入 \(AgentQuotaSnapshot.formatTokens(agent.todayPromptTokens)) · 输出 \(AgentQuotaSnapshot.formatTokens(agent.todayCompletionTokens))（\(agent.todayRequestCount) 次）",
                            systemImage: "chart.bar"
                        )
                        if !qSnap.updatedAtLabel.isEmpty {
                            Label("上次刷新：\(qSnap.updatedAtLabel)", systemImage: "clock")
                        }
                    }
                    Button {
                        Task { await agent.refreshQuotaBalance(silent: false) }
                    } label: {
                        Label(agent.isRefreshingQuota ? "正在刷新余额…" : "立即刷新账户额度", systemImage: "arrow.clockwise")
                    }
                    .disabled(agent.isRefreshingQuota)
                    Button {
                        engine.openGlobalSettings(.agent)
                    } label: {
                        Label("配置 API Key 与供应商", systemImage: "key")
                    }
                } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(qDotColor)
                            .frame(width: 6, height: 6)
                        Text(agent.isRefreshingQuota ? "查询中…" : qLabel)
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(qSnap.isLow ? Color.red : Color.primary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .studioTile()
                }

                // Multi-Model Profile Quick Switcher (Open Minis Style)
                let profiles = AgentModelProfileStore.shared.profiles
                Menu {
                    Section("当前模型：\(agent.settings.model)") {
                        ForEach(profiles) { prof in
                            Button {
                                AgentModelProfileStore.shared.applyProfile(prof, to: agent)
                                engine.showToast("已切换模型：\(prof.name)")
                            } label: {
                                Label(prof.name, systemImage: AgentModelProfileStore.shared.activeProfileId == prof.id ? "checkmark.circle.fill" : "cpu")
                            }
                        }
                    }
                    Divider()
                    Button {
                        engine.openGlobalSettings(.agentProfiles)
                    } label: {
                        Label("管理多模型档案…", systemImage: "slider.horizontal.3")
                    }
                    Button {
                        engine.openGlobalSettings(.agentSkills)
                    } label: {
                        Label("SKILL.md 技能库（\(AgentSkillStore.shared.activeSkills.count) 启用）", systemImage: "doc.text.magnifyingglass")
                    }
                    Button {
                        engine.openGlobalSettings(.mcpCenter)
                    } label: {
                        Label("双向 MCP 中心（\(MCPClientManager.shared.allEnabledTools.count) 工具）", systemImage: "point.3.connected.trianglepath.dotted")
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "cpu")
                            .font(.caption2.weight(.semibold))
                        Text(shortModelBadgeTitle)
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(Color.studioInk)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .studioTile()
                }

                Spacer()

                if curLevel != .off {
                    Text("≤\(curLevel.maxToolRounds)轮")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                }
                .padding(.horizontal, 12)
            }
            .onAppear {
                Task { await agent.refreshQuotaBalance(silent: true) }
            }
            .onChange(of: agent.settings.provider) { _, _ in
                Task { await agent.refreshQuotaBalance(silent: true) }
            }
            .onChange(of: agent.hasConfiguredKey) { _, _ in
                Task { await agent.refreshQuotaBalance(silent: true) }
            }

            if let preview = attachedPreviewImage {
                HStack(spacing: 10) {
                    Image(uiImage: preview)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 44, height: 44)
                        .clipShape(StudioPixelShape())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("已附加图片")
                            .font(.caption.weight(.semibold))
                        Text("自动进行本机版面 OCR，多模态模型同步看图")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        attachedImageData = nil
                        attachedPreviewImage = nil
                        pickedPhotoItem = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .studioTile()
                .padding(.horizontal, 12)
            }

            if let fileNote = attachedFileNote {
                attachedFileCard(fileNote)
            }

            composerInputRow
        }
        .padding(.vertical, 8)
        .background(Color.studioInset)
        .overlay(alignment: .top) { Rectangle().fill(Color.studioEdge).frame(height: 2).allowsHitTesting(false) }
    }

    private var shortModelBadgeTitle: String {
        let raw = agent.settings.model
        let tail = raw.split(separator: "/").last.map(String.init) ?? raw
        return String(tail.prefix(14))
    }

    private func attachedFileCard(_ fileNote: WikiNote) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "doc.text.fill")
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 36, height: 36)
                .background(Color.accentColor.opacity(0.12), in: StudioPixelShape())
            VStack(alignment: .leading, spacing: 2) {
                Text("已附加文件：\(fileNote.title)")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Text("\(fileNote.formatBadge) · 已解析 \(fileNote.content.count) 字并存入「对话附件」，AI 可直接阅读与按页深搜")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button {
                attachedFileNote = nil
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .studioTile()
        .padding(.horizontal, 12)
    }

    private var composerInputRow: some View {
        HStack(alignment: .bottom, spacing: 6) {
            Button {
                showFileImporter = true
            } label: {
                Image(systemName: attachedFileNote != nil ? "paperclip.circle.fill" : "paperclip")
                    .font(.system(size: 19))
                    .foregroundStyle(attachedFileNote != nil ? Color.accentColor : Color.secondary)
                    .frame(width: 32, height: 34)
            }
            .accessibilityLabel("附加文件")
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.item],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    if let imported = engine.wikiStore.importSingleFile(url: url, folder: "对话附件") {
                        attachedFileNote = imported
                        engine.refreshLocalWidgetSummary()
                    } else {
                        engine.showToast("读取所选文件失败")
                    }
                }
            }

            PhotosPicker(selection: $pickedPhotoItem, matching: .images) {
                Image(systemName: attachedImageData != nil ? "photo.fill" : "photo.badge.plus")
                    .font(.system(size: 20))
                    .foregroundStyle(attachedImageData != nil ? Color.accentColor : Color.secondary)
                    .frame(width: 32, height: 34)
            }
            .accessibilityLabel("附加图片")
            .onChange(of: pickedPhotoItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self),
                       let uiImg = UIImage(data: data) {
                        await MainActor.run {
                            attachedImageData = data
                            attachedPreviewImage = uiImg
                        }
                    }
                }
            }

            TextField("给小墨发消息", text: $inputText, axis: .vertical)
                .focused($isComposerFocused)
                .lineLimit(1...4)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .studioTile()

            Button {
                sendComposedMessage()
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 32))
            }
            .tint(.primary)
            .disabled(agent.isRunning || (inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && attachedImageData == nil && attachedFileNote == nil))
        }
        .padding(.horizontal, 12)
    }

    private func sendComposedMessage() {
        var text = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        let imgData = attachedImageData
        let fileNote = attachedFileNote
        inputText = ""
        attachedImageData = nil
        attachedPreviewImage = nil
        pickedPhotoItem = nil
        attachedFileNote = nil
        isComposerFocused = false
        if let f = fileNote {
            let baseQ = text.isEmpty ? "请阅读并分析我附上的文件《\(f.title)》" : text
            let snippet = String(f.content.prefix(10_000))
            let bodyNote = snippet.isEmpty
                ? "（该文件为扫描版/二进制格式，请直接调用 wiki_read(id: \"\(f.id)\", ocr: true) 或 wiki_outline(id: \"\(f.id)\") 读取内容）"
                : "已提取正文摘录（如需完整分页或 OCR 请调用 wiki_read(id: \"\(f.id)\")）：\n```\n\(snippet)\n```"
            text = "\(baseQ)\n\n【用户附加文件：\(f.title)｜格式：\(f.formatBadge)｜知识库ID：\(f.id)】\n\(bodyNote)"
        }
        if let ctx = engine.studioChatContext {
            engine.studioChatContext = nil
            text = "[\(ctx.contextPrompt)]\n\(text)"
        }
        agent.send(userText: text, imageData: imgData)
    }
}

// MARK: - Clean Native Markdown Renderer for Assistant Replies (Bold / Headings / Lists / Code / Tables)

struct AgentMarkdownView: View {
    let text: String

    private enum Block {
        case heading(Int, String)
        case bullet(String)
        case code(String)
        case table([[String]])
        case paragraph(String)
    }

    var body: some View {
        let blocks = parse(text)
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, blk in
                render(blk)
            }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func render(_ blk: Block) -> some View {
        switch blk {
        case .heading(let lvl, let s):
            inline(s)
                .font(lvl <= 2 ? .subheadline.bold() : .footnote.bold())
                .padding(.top, 3)
        case .bullet(let s):
            HStack(alignment: .top, spacing: 6) {
                Text("•").font(.subheadline.bold()).foregroundStyle(.secondary)
                inline(s).font(.subheadline)
            }
        case .code(let c):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(c)
                    .font(.system(.caption, design: .monospaced))
                    .padding(9)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.06), in: StudioPixelShape())
        case .table(let rows):
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { rIdx, cols in
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(Array(cols.enumerated()), id: \.offset) { _, cell in
                            inline(cell)
                                .font(rIdx == 0 ? .caption.bold() : .caption)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(rIdx == 0 ? Color.primary.opacity(0.08) : Color.clear)
                    if rIdx < rows.count - 1 { Divider() }
                }
            }
            .background(Color.primary.opacity(0.035), in: StudioPixelShape())
            .overlay(StudioPixelShape().stroke(Color.primary.opacity(0.10), lineWidth: 0.6))
        case .paragraph(let s):
            inline(s)
                .font(.subheadline)
                .lineSpacing(2.5)
        }
    }

    private func inline(_ raw: String) -> Text {
        if let attr = try? AttributedString(markdown: raw, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            return Text(attr)
        }
        return Text(raw)
    }

    private func parse(_ raw: String) -> [Block] {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var out: [Block] = []
        var inCode = false
        var codeBuf: [String] = []
        var tableBuf: [[String]] = []

        func flushTable() {
            if !tableBuf.isEmpty {
                out.append(.table(tableBuf))
                tableBuf = []
            }
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                flushTable()
                if inCode {
                    out.append(.code(codeBuf.joined(separator: "\n")))
                    codeBuf = []
                    inCode = false
                } else {
                    inCode = true
                }
                continue
            }
            if inCode {
                codeBuf.append(line)
                continue
            }
            if trimmed.hasPrefix("|") && trimmed.hasSuffix("|") && trimmed.count > 2 {
                let inner = trimmed.dropFirst().dropLast()
                let cells = inner.split(separator: "|", omittingEmptySubsequences: false)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                let isSeparator = cells.allSatisfy { cell in
                    let stripped = cell.replacingOccurrences(of: "-", with: "").replacingOccurrences(of: ":", with: "")
                    return stripped.isEmpty && !cell.isEmpty
                }
                if !isSeparator {
                    tableBuf.append(cells)
                }
                continue
            } else {
                flushTable()
            }

            if trimmed.isEmpty { continue }
            if trimmed.hasPrefix("### ") {
                out.append(.heading(3, String(trimmed.dropFirst(4))))
            } else if trimmed.hasPrefix("## ") {
                out.append(.heading(2, String(trimmed.dropFirst(3))))
            } else if trimmed.hasPrefix("# ") {
                out.append(.heading(1, String(trimmed.dropFirst(2))))
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                out.append(.bullet(String(trimmed.dropFirst(2))))
            } else {
                out.append(.paragraph(trimmed))
            }
        }
        flushTable()
        if inCode && !codeBuf.isEmpty {
            out.append(.code(codeBuf.joined(separator: "\n")))
        }
        return out
    }
}

// MARK: - Reusable Agent Settings Form (Embedded in Global Settings)

struct AgentSettingsFormView: View {
    @ObservedObject var agent: InkordAgentController
    @State private var apiKeyDraft: String = KeychainAgentKeyStore.load()
    @State private var savedHint = false

    var body: some View {
        Form {
            Section("模型与 API Key（直连，不经个人服务器）") {
                Picker("模型服务商", selection: $agent.settings.provider) {
                    ForEach(AgentProviderMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .onChange(of: agent.settings.provider) { _, mode in
                    agent.settings.model = mode.defaultModel
                    if mode == .customOpenAI && agent.settings.customBaseURL.isEmpty {
                        agent.settings.customBaseURL = mode.defaultEndpoint
                    }
                }

                TextField("模型名称", text: $agent.settings.model)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(agent.settings.provider.presetModels, id: \.self) { preset in
                            Button(preset) {
                                agent.settings.model = preset
                            }
                            .font(.caption2.weight(agent.settings.model == preset ? .bold : .medium))
                            .foregroundStyle(agent.settings.model == preset ? Color.studioFloor : Color.primary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(agent.settings.model == preset ? Color.primary : Color.primary.opacity(0.07), in: StudioPixelShape())
                            .buttonStyle(.plain)
                        }
                    }
                }

                if agent.settings.provider == .customOpenAI {
                    TextField("HTTPS 接口地址", text: $agent.settings.customBaseURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                SecureField("API Key（仅保存在本机 Keychain）", text: $apiKeyDraft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                HStack {
                    Text("密钥状态")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未配置" : "已填写")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Color.orange : Color.green)
                }
            }

            Section("深度思考与思考强度（参考 OpenMinis）") {
                Picker("新对话默认思考强度", selection: $agent.settings.defaultThinkingLevel) {
                    ForEach(ThinkingLevel.allCases) { lvl in
                        Text("\(lvl.label)（≤\(lvl.maxToolRounds)轮）").tag(lvl)
                    }
                }
                Text(agent.settings.defaultThinkingLevel.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("展示实时思考过程（折叠卡片）", isOn: $agent.settings.showThinkingProcess)

                Text("支持每段对话在底部输入框上方一键切换强度（关闭 / 低 / 中 / 高 / 极高 / 极限），也支持输入 /thinking high 快速切换；自动适配 DeepSeek 原生思考开关与工具调用回传、Gemini 思考预算、OpenRouter reasoning.effort，并在不兼容的中转接口上自动回退。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("写操作权限（细粒度授权）") {
                Toggle("自动执行日常写入（记账/待办/提醒/日历/写笔记）", isOn: $agent.settings.autoApproveRoutineWrites)
                Text("关闭时，每次写入都会弹出确认卡片；删除类操作（删除账单 / 删除笔记）始终强制确认。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("自定义技能指令（SKILL 规则）") {
                TextEditor(text: $agent.settings.customSkillPrompt)
                    .frame(minHeight: 90)
                Text("例如：默认日常消费用微信账户；餐饮单笔超过 50 元提醒我；新建笔记默认放在「日常」文件夹。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Button {
                    persistAgentSettings()
                    savedHint = true
                } label: {
                    Text(savedHint ? "已保存 Agent 设置 ✓" : "保存 Agent 设置")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(InkPrimaryButtonStyle(compact: true))
                .listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.studioFloor)
        .navigationTitle("墨序 AI 设置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.studioPanel, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .onDisappear {
            persistAgentSettings()
        }
    }

    private func persistAgentSettings() {
        KeychainAgentKeyStore.save(apiKeyDraft)
        agent.saveSettings()
    }
}
