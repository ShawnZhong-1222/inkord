import SwiftUI
import UIKit

// MARK: - App-Wide Tap-Blank-Area Keyboard Dismisser (Zero Keyboard Toolbar Buttons)

private final class GlobalKeyboardTapDelegate: NSObject, UIGestureRecognizerDelegate {
    static let shared = GlobalKeyboardTapDelegate()

    @objc func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var view = touch.view
        while let v = view {
            if v is UITextField || v is UITextView || v is UISearchBar {
                return false
            }
            view = v.superview
        }
        return true
    }
}

private struct GlobalKeyboardDismissInstaller: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let v = UIView(frame: .zero)
        v.isUserInteractionEnabled = false
        DispatchQueue.main.async {
            Self.installOnKeyWindow()
        }
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        DispatchQueue.main.async {
            Self.installOnKeyWindow()
        }
    }

    static func installOnKeyWindow() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            for window in scene.windows {
                let already = window.gestureRecognizers?.contains(where: { $0.name == "inkord.global.kb.dismiss" }) ?? false
                if !already {
                    let tap = UITapGestureRecognizer(
                        target: GlobalKeyboardTapDelegate.shared,
                        action: #selector(GlobalKeyboardTapDelegate.dismissKeyboard)
                    )
                    tap.name = "inkord.global.kb.dismiss"
                    tap.cancelsTouchesInView = false
                    tap.delegate = GlobalKeyboardTapDelegate.shared
                    window.addGestureRecognizer(tap)
                }
            }
        }
    }
}

struct InkPrimaryButtonStyle: ButtonStyle {
    var compact: Bool = false
    var destructive: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(destructive ? Color.white : Color.studioFloor)
            .padding(.horizontal, compact ? 12 : 16)
            .padding(.vertical, compact ? 7 : 10)
            .background(
                (destructive ? Color.red : Color.studioAccent).opacity(configuration.isPressed ? 0.78 : 1.0),
                in: StudioPixelShape()
            )
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.74), value: configuration.isPressed)
    }
}

// MARK: - Root Pure Local-First Container + Global Settings Sheet

struct InkordMainView: View {
    @ObservedObject var engine: InkordEngine
    @ObservedObject var hub: InkordHubManager
    @StateObject private var agent: InkordAgentController
    @State private var isKeyboardVisible = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(engine: InkordEngine) {
        self.engine = engine
        self.hub = engine.hub
        _agent = StateObject(wrappedValue: InkordAgentController(engine: engine))
    }

    var body: some View {
        ZStack(alignment: .top) {
            GeometryReader { geometry in
                let expanded = engine.studioPanel == .chat
                // Keep Pixel Studio visibly alive on the same screen even while typing in the inline chat composer.
                let compactStage = !expanded && isKeyboardVisible
                let stageHeight: CGFloat = expanded
                    ? 0
                    : (compactStage ? min(geometry.size.height * 0.28, 152) : min(geometry.size.height * 0.50, 410))
                VStack(spacing: 0) {
                    PixelStudioNativeView(
                        engine: engine,
                        hub: hub,
                        agent: agent,
                        sceneVisible: stageHeight > 0 && engine.studioPanel == nil,
                        compactMode: compactStage
                    )
                        .frame(height: stageHeight)
                        .clipped()
                        .accessibilityHidden(stageHeight == 0)
                        .allowsHitTesting(stageHeight > 0)
                    if stageHeight > 0 { Rectangle().fill(Color.studioEdge).frame(height: 3) }
                    AgentChatNativeView(engine: engine, agent: agent, embedded: true, showEmbeddedSettings: stageHeight == 0)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background(StudioBrickPaper())
            }
            .opacity(engine.studioPanel == nil || engine.studioPanel == .chat ? 1 : 0)
            .allowsHitTesting(engine.studioPanel == nil || engine.studioPanel == .chat)
            .accessibilityHidden(engine.studioPanel != nil && engine.studioPanel != .chat)
            .zIndex(0)

            // Keep visited rooms mounted so navigation paths, filters and drafts survive closing.
            ForEach(NativeTab.allCases, id: \.self) { panel in
                if panel != .chat && engine.studioVisitedPanels.contains(panel) {
                    let isActive = engine.studioPanel == panel
                    StudioRoomView(panel: panel, engine: engine, agent: agent)
                        .opacity(isActive ? 1 : 0)
                        .scaleEffect((!reduceMotion && !isActive) ? 0.985 : 1.0)
                        .offset(y: (!reduceMotion && !isActive) ? 18 : 0)
                        .allowsHitTesting(isActive)
                        .accessibilityHidden(!isActive)
                        .zIndex(isActive ? 1 : -1)
                }
            }

            if let msg = engine.toastMessage {
                Text(msg)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.studioFloor)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(Color.primary, in: StudioPixelShape())
                    .shadow(color: .black.opacity(0.16), radius: 8, y: 3)
                    .padding(.top, 10)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(2)
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.85), value: engine.toastMessage)
        .animation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.86), value: engine.studioPanel)
        .animation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.88), value: isKeyboardVisible)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            isKeyboardVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            isKeyboardVisible = false
        }
        .background(GlobalKeyboardDismissInstaller())
        .sheet(isPresented: $hub.showFamilyReminderCenter) {
            FamilyDirectRemindersView(hub: hub)
        }
        .sheet(isPresented: $engine.showGlobalSettings) {
            GlobalSettingsView(engine: engine, agent: agent)
                .preferredColorScheme(engine.appearanceMode.preferredColorScheme)
                .tint(engine.themeStyle.tintColor)
        }
        .sheet(isPresented: $engine.showAccountCenter) {
            AccountCenterView(engine: engine, hub: engine.hub)
                .preferredColorScheme(engine.appearanceMode.preferredColorScheme)
                .tint(engine.themeStyle.tintColor)
        }
        .sheet(isPresented: $hub.showUpdatePrompt) {
            if let rel = hub.latestIOSRelease {
                AppUpdatePromptSheet(engine: engine, release: rel)
                    .presentationDetents([.medium])
                    .presentationDragIndicator(.visible)
                    .preferredColorScheme(engine.appearanceMode.preferredColorScheme)
                    .tint(engine.themeStyle.tintColor)
            }
        }
        .preferredColorScheme(engine.appearanceMode.preferredColorScheme)
        .tint(engine.themeStyle.tintColor)
    }
}

private struct AppUpdatePromptSheet: View {
    @ObservedObject var engine: InkordEngine
    let release: HubAppReleasePlatform

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.down.app.fill")
                        .font(.system(size: 36))
                        .foregroundStyle(engine.themeStyle.tintColor)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("发现墨序新版本 v\(release.version)")
                            .font(.headline)
                        Text("v\(InkordHubManager.currentVersionString) → v\(release.version) (Build \(release.build) · \(release.formattedSizeMB))")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                if let notes = release.notes, !notes.isEmpty {
                    ScrollView {
                        Text(notes)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 130)
                    .padding(12)
                    .studioTile()
                }

                VStack(spacing: 10) {
                    Button {
                        openInBariStoreOrFallback()
                    } label: {
                        Label("用 BariStore 直接安装更新（\(release.formattedSizeMB)）", systemImage: "arrow.down.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(InkPrimaryButtonStyle())

                    if let srcAdd = release.baristoreSourceUrl, let srcAddURL = URL(string: srcAdd) {
                        Button {
                            let fallbackSrc = release.sourceUrl
                            let eng = engine
                            UIApplication.shared.open(srcAddURL) { ok in
                                if !ok, let src = fallbackSrc {
                                    Task { @MainActor in
                                        UIPasteboard.general.string = src
                                        eng.showToast("已复制 BariStore 私有源链接，请在 BariStore 中粘贴添加")
                                    }
                                }
                            }
                            engine.hub.showUpdatePrompt = false
                        } label: {
                            Label("在 BariStore 添加自家更新源", systemImage: "plus.app.fill")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Color.primary.opacity(0.08), in: StudioPixelShape())
                        }
                        .buttonStyle(.plain)
                    }

                    if let dlURL = URL(string: release.downloadUrl) {
                        Button {
                            UIApplication.shared.open(dlURL)
                            engine.hub.showUpdatePrompt = false
                        } label: {
                            Label("仅从服务器下载 IPA（LiveContainer / 文件）", systemImage: "square.and.arrow.down")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer(minLength: 0)

                HStack {
                    Button("跳过此版本") {
                        engine.hub.skipUpdateBuild(release.build)
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    Spacer()
                    Button("稍后再说") {
                        engine.hub.showUpdatePrompt = false
                    }
                    .font(.footnote.weight(.medium))
                }
            }
            .padding(20)
            .navigationTitle("服务器推送更新")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.studioPanel, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
    }

    private func openInBariStoreOrFallback() {
        engine.hub.showUpdatePrompt = false
        let candidates = [release.baristoreIpaUrl, release.baristoreMiniIpaUrl, release.downloadUrl]
            .compactMap { $0 }
            .compactMap { URL(string: $0) }
        Self.openFirstAvailable(candidates, index: 0)
    }

    @MainActor
    private static func openFirstAvailable(_ urls: [URL], index: Int) {
        guard index < urls.count else { return }
        UIApplication.shared.open(urls[index]) { ok in
            if !ok {
                Task { @MainActor in
                    Self.openFirstAvailable(urls, index: index + 1)
                }
            }
        }
    }
}

// MARK: - Persistent Studio Rooms (native detail panels)

struct StudioRoomView: View {
    let panel: NativeTab
    @ObservedObject var engine: InkordEngine
    @ObservedObject var agent: InkordAgentController

    private var room: (String, String) {
        switch panel {
        case .today: return ("日历墙", "calendar")
        case .ledger: return ("财务桌", "yensign.circle")
        case .chat: return ("小墨工位", "sparkles")
        case .wiki: return ("书架", "book.closed")
        case .kitchen: return ("小厨房", "fork.knife")
        }
    }

    private static let roomSwitcherTabs: [(NativeTab, String, String)] = [
        (.today, "today", "今天"),
        (.ledger, "ledger", "记账"),
        (.wiki, "wiki", "知识库"),
        (.kitchen, "kitchen", "小厨房")
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Button {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    engine.closeStudioPanel()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.caption.weight(.bold))
                        Text("工作室")
                            .font(.caption.weight(.bold))
                        if agent.isRunning {
                            Circle()
                                .fill(Color.studioAccent)
                                .frame(width: 6, height: 6)
                        }
                    }
                    .frame(minHeight: 40)
                    .padding(.horizontal, 6)
                }
                .accessibilityLabel("返回工作室")

                HStack(spacing: 4) {
                    ForEach(Self.roomSwitcherTabs, id: \.0) { item in
                        let selected = item.0 == panel
                        Button {
                            guard !selected else { return }
                            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                            engine.openStudioPanel(item.0)
                        } label: {
                            HStack(spacing: 3) {
                                StudioGlyph(kind: item.1, size: 16)
                                if selected {
                                    Text(item.2)
                                        .font(.caption2.weight(.bold))
                                        .lineLimit(1)
                                }
                            }
                            .padding(.horizontal, selected ? 8 : 6)
                            .padding(.vertical, 6)
                            .background(selected ? Color.studioAccent.opacity(0.18) : Color.studioInset, in: StudioPixelShape())
                            .overlay(StudioPixelShape().strokeBorder(selected ? Color.studioAccent : Color.studioEdge.opacity(0.7), lineWidth: 1.2))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.2)
                    }
                }

                Spacer(minLength: 2)

                Button {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    engine.askXiaomoFromRoom(panel)
                } label: {
                    HStack(spacing: 4) {
                        StudioGlyph(kind: "ai", size: 16)
                        Text("问小墨")
                            .font(.caption2.weight(.bold))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Color.studioAccent, in: StudioPixelShape())
                    .foregroundStyle(Color.studioFloor)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("携带当前房间上下文询问小墨")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(StudioBrickPaper())
            Rectangle().fill(Color.studioEdge).frame(height: 3)
            roomContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(StudioBrickPaper())
        .tint(engine.themeStyle.tintColor)
    }

    @ViewBuilder
    private var roomContent: some View {
        switch panel {
        case .today:
            TodayNativeView(engine: engine, hub: engine.hub, kitchen: engine.kitchenStore)
        case .ledger:
            NavigationStack { LedgerNativeView(engine: engine) }
        case .chat:
            EmptyView()
        case .wiki:
            WikiNativeView(
                wiki: engine.wikiStore,
                hub: engine.hub,
                onToast: { engine.showToast($0) },
                onOpenAccount: { engine.openAccountCenter() },
                onOpenSettings: { engine.openGlobalSettings() },
                pendingNewNote: $engine.pendingOpenNewWikiNote,
                onNotesChanged: {
                    engine.refreshLocalWidgetSummary()
                    engine.recordStudioEcho(zone: "wiki", label: "📝 知识库已更新")
                }
            )
        case .kitchen:
            KitchenNativeView(engine: engine, kitchen: engine.kitchenStore, hub: engine.hub)
        }
    }
}

// MARK: - Tab 1: Pure Native Today View (Unified Reminders + Native Month Calendar + Local Kitchen)

struct TodayNativeView: View {
    @ObservedObject var engine: InkordEngine
    @ObservedObject var hub: InkordHubManager
    @ObservedObject var kitchen: LocalKitchenStore
    @State private var showAddReminder = false
    @State private var editingReminder: PCReminder? = nil

    var body: some View {
        let monthExp = engine.snapshot.entries
            .filter { $0.kind == "expense" && $0.day.hasPrefix(engine.selectedMonth + "-") }
            .reduce(0) { $0 + $1.amount_cents }
        let netAssets = engine.snapshot.accounts
            .filter { ($0.exclude_assets ?? 0) == 0 }
            .reduce(0) { $0 + $1.balance_cents }
        let today = InkordFmt.todayString()
        let openRem = engine.snapshot.reminders
            .filter { $0.done == 0 }
            .sorted { a, b in
                let da = a.due_date.isEmpty ? "9999-99-99" : a.due_date
                let db = b.due_date.isEmpty ? "9999-99-99" : b.due_date
                if da != db { return da < db }
                let ta = a.effectiveDueTime.isEmpty ? "99:99" : a.effectiveDueTime
                let tb = b.effectiveDueTime.isEmpty ? "99:99" : b.effectiveDueTime
                return ta < tb
            }
        let todayRem = openRem.filter { $0.isTodayOrOverdue(today: today) }
        let laterRem = openRem.filter { !$0.isTodayOrOverdue(today: today) }
        let todayMeals = kitchen.todayOrders

        return NavigationStack {
            VStack(spacing: 0) {
                StudioSegmented(selection: $engine.todaySubSection, choices: [(TodaySubSection.overview, "概览"), (.reminders, "提醒事项 (\(openRem.count))"), (.calendar, "日历")])
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(StudioBrickPaper())

                if hub.isLoggedIn && hub.activeFamily != nil {
                    Button {
                        hub.showFamilyReminderCenter = true
                    } label: {
                        HStack {
                            Image(systemName: "paperplane")
                            Text("家庭提醒 · 发给对方 / 收到的提醒")
                            Spacer()
                            let count = hub.visibleDirectFamilyReminders.filter { $0.recipientId == hub.currentUser?.id && !$0.done }.count
                            if count > 0 { Text("\(count) 项待完成").font(.caption.weight(.bold)) }
                            Image(systemName: "chevron.right")
                        }.font(.subheadline.weight(.semibold)).padding(12).studioTile()
                    }.buttonStyle(.plain).padding(.horizontal,14).padding(.bottom,6)
                }
                switch engine.todaySubSection {
                case .reminders:
                    RemindersNativeView(engine: engine, embedded: true)
                case .calendar:
                    RemindersCalendarView(engine: engine)
                case .overview:
                    ScrollView {
                        VStack(spacing: 12) {
                            // Quick Glance Cards
                            HStack(spacing: 10) {
                                glanceButton(title: "本月支出", value: "¥\(InkordFmt.yuan(monthExp))") {
                                    engine.pendingLedgerSubTab = .list
                                    engine.openStudioPanel(.ledger)
                                }
                                glanceButton(title: "净资产", value: "¥\(InkordFmt.yuan(netAssets))") {
                                    engine.pendingLedgerSubTab = .assets
                                    engine.openStudioPanel(.ledger)
                                }
                                glanceButton(title: "今日事项", value: "\(todayRem.count) 项") {
                                    engine.todaySubSection = .reminders
                                }
                            }

                            // Card 1: 今日事项 (Today + Overdue)
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("今日事项 (\(todayRem.count))")
                                        .font(.headline)
                                    Spacer()
                                    Button("日历") {
                                        engine.todaySubSection = .calendar
                                    }
                                    .font(.caption.weight(.semibold))
                                    Button("＋ 新增") {
                                        showAddReminder = true
                                    }
                                    .font(.caption.weight(.semibold))
                                    .buttonStyle(InkPrimaryButtonStyle(compact: true))
                                }

                                if todayRem.isEmpty {
                                    Text("今日事项已清空，点击「＋ 新增」添加或查看下方提醒事项。")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .padding(.vertical, 8)
                                } else {
                                    ForEach(todayRem.prefix(6)) { rem in
                                        overviewReminderRow(rem, today: today, isTodaySection: true)
                                        if rem.id != todayRem.prefix(6).last?.id { Divider().padding(.leading, 34) }
                                    }
                                    if todayRem.count > 6 {
                                        Button("查看全部 \(todayRem.count) 项今日事项 →") {
                                            engine.todaySubSection = .reminders
                                        }
                                        .font(.caption.weight(.semibold))
                                        .padding(.top, 4)
                                    }
                                }
                            }
                            .padding(14)
                            .studioTile()

                            // Card 2: 提醒事项 (Future Scheduled + Undated)
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("提醒事项 (\(laterRem.count))")
                                        .font(.headline)
                                    Spacer()
                                    Button("查看全部") {
                                        engine.todaySubSection = .reminders
                                    }
                                    .font(.caption.weight(.semibold))
                                }

                                if laterRem.isEmpty {
                                    Text("暂无后续计划或无日期提醒事项。")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .padding(.vertical, 4)
                                } else {
                                    ForEach(laterRem.prefix(5)) { rem in
                                        overviewReminderRow(rem, today: today, isTodaySection: false)
                                        if rem.id != laterRem.prefix(5).last?.id { Divider().padding(.leading, 34) }
                                    }
                                    if laterRem.count > 5 {
                                        Button("还有 \(laterRem.count - 5) 项提醒事项 →") {
                                            engine.todaySubSection = .reminders
                                        }
                                        .font(.caption.weight(.semibold))
                                        .padding(.top, 4)
                                    }
                                }
                            }
                            .padding(14)
                            .studioTile()

                            // Local & Shared Kitchen Today's Meals Summary
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("今日小厨房餐单").font(.headline)
                                    Spacer()
                                    Button("去点菜") {
                                        engine.openStudioPanel(.kitchen)
                                    }
                                    .font(.caption.weight(.semibold))
                                }
                                if todayMeals.isEmpty {
                                    Text("今天还没有点菜，去「小厨房」选几道想吃的菜吧。")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                } else {
                                    ForEach(todayMeals.prefix(4)) { ord in
                                        let line = ord.items.map { $0.qty > 1 ? "\($0.name)×\($0.qty)" : $0.name }.joined(separator: "、")
                                        HStack {
                                            Text("\(ord.meal) · \(ord.statusEnum.label)")
                                                .font(.subheadline.weight(.semibold))
                                            Spacer()
                                            Text(line)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                }
                            }
                            .padding(14)
                            .studioTile()
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 24)
                    }
                    .background(StudioBrickPaper())
                    .refreshable {
                        engine.loadFromLocalVault()
                        engine.wikiStore.reload()
                        if hub.isLoggedIn && hub.activeFamily != nil {
                            await hub.syncAllSharedBooks(engine: engine, silent: true)
                            if hub.familyKitchenSyncEnabled {
                                await hub.syncFamilyKitchen(kitchen: kitchen, engine: engine, silent: true)
                            }
                        }
                    }
                }
            }
            .background(StudioBrickPaper())
            .navigationTitle("今天 · \(String(InkordFmt.todayString().dropFirst(5)))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.studioPanel, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        engine.openAccountCenter()
                    } label: {
                        AccountToolbarAvatar(hub: hub)
                    }
                    .accessibilityLabel("个人中心")
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    if hub.isLoggedIn && hub.activeFamily != nil {
                        Button {
                            Task {
                                await hub.syncAllSharedBooks(engine: engine)
                                if hub.familyKitchenSyncEnabled {
                                    await hub.syncFamilyKitchen(kitchen: kitchen, engine: engine)
                                }
                            }
                        } label: {
                            Image(systemName: hub.isSyncing ? "arrow.triangle.2.circlepath" : "icloud.and.arrow.up")
                        }
                        .accessibilityLabel("同步家庭数据")
                    }
                    Button {
                        engine.openGlobalSettings()
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("全局设置")
                }
            }
            .sheet(isPresented: $showAddReminder) {
                ReminderEditorSheet(engine: engine, existing: nil, initialDateStr: InkordFmt.todayString(), onDismiss: { showAddReminder = false })
            }
            .sheet(item: $editingReminder) { rem in
                ReminderEditorSheet(engine: engine, existing: rem, initialDateStr: rem.due_date, onDismiss: { editingReminder = nil })
            }
            .onAppear {
                if engine.pendingOpenAddReminder {
                    engine.pendingOpenAddReminder = false
                    showAddReminder = true
                }
            }
            .onChange(of: engine.pendingOpenAddReminder) { _, open in
                if open {
                    engine.pendingOpenAddReminder = false
                    showAddReminder = true
                }
            }
        }
    }

    private func overviewReminderRow(_ rem: PCReminder, today: String, isTodaySection: Bool) -> some View {
        let overdue = rem.isOverdue(today: today)
        return HStack(spacing: 10) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                Task { await engine.toggleReminder(rem) }
            } label: {
                Image(systemName: rem.effectiveRepeatDays > 0 ? "repeat.circle" : "circle")
                    .font(.title3)
                    .foregroundStyle(overdue ? Color.red : Color.primary)
            }
            .buttonStyle(.plain)

            Button {
                editingReminder = rem
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(rem.title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        if overdue {
                            Text("逾期")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.red)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.red.opacity(0.12), in: StudioPixelShape())
                        }
                        let shortDate = rem.due_date.count >= 10 ? String(rem.due_date.dropFirst(5)) : (rem.due_date.isEmpty ? "无日期" : rem.due_date)
                        let datePiece = (isTodaySection && !overdue) ? "" : shortDate
                        let meta = [rem.list_name, datePiece, rem.effectiveDueTime].filter { !$0.isEmpty }.joined(separator: " · ")
                        if !meta.isEmpty {
                            Text(meta)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(overdue ? Color.red : Color.secondary)
                        }
                        if rem.effectiveRepeatDays > 0 {
                            Text("↻ \(rem.repeatLabel)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tint)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 3)
    }

    private func glanceButton(title: String, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.caption2).foregroundStyle(.secondary)
                Text(value)
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(11)
            .studioTile()
        }
        .buttonStyle(.plain)
    }
}
