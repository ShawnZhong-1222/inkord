import Combine
import Foundation
import SwiftUI
import WebKit

// MARK: - Pixel Studio Event Bus & Zone Mapping (Shared with Agent & Hub SSE)

extension Notification.Name {
    static let inkordStudioEvent = Notification.Name("com.zhshly01.inkord.studioEvent")
}

enum PixelStudioZoneMapper {
    static func zone(forToolName name: String) -> String {
        let low = name.lowercased()
        if low.hasPrefix("wiki_") || low.contains("ocr") { return "wiki" }
        if low.hasPrefix("ledger_") || low.contains("budget") { return "ledger" }
        if low.hasPrefix("kitchen_") || low.contains("dish") || low.contains("recipe") { return "kitchen" }
        if low.hasPrefix("calendar_") || low.hasPrefix("reminder_") || low.hasPrefix("todo_") || low == "get_today_overview" {
            return "reminders"
        }
        if low.hasPrefix("web_") || low.hasPrefix("browser_") || low.hasPrefix("mcp_") { return "mcp" }
        return "ai"
    }

    static func coarseStatus(forZone zone: String) -> String {
        switch zone {
        case "wiki": return "正在看书学习"
        case "ledger": return "正在算账整理"
        case "kitchen": return "正在小厨房忙活"
        case "reminders": return "正在整理日程"
        case "ai": return "正在忙 AI 工作"
        case "mcp": return "正在联网同步"
        default: return "休息喝咖啡中"
        }
    }

    static func toolDisplayLabel(name: String) -> String {
        switch name {
        case "wiki_list": return "翻阅知识库清单"
        case "wiki_search": return "深搜本地知识库"
        case "wiki_read": return "细读文档正文"
        case "wiki_outline": return "提取 PDF 目录大纲"
        case "wiki_write": return "撰写知识库笔记"
        case "ledger_query": return "查询账单与预算"
        case "ledger_add": return "记一笔新账单"
        case "kitchen_list_dishes": return "翻看小厨房菜单"
        case "kitchen_upsert_dish": return "编写小厨房菜谱"
        case "kitchen_add_grocery": return "汇总买菜采购清单"
        case "calendar_import_batch": return "批量导入行事历"
        case "calendar_list_marks": return "查询日历排班角标"
        case "reminder_add": return "新增提醒事项"
        case "web_search": return "联网检索资料"
        case "browser_visit": return "内置浏览器查网页"
        default: return "执行工具：\(name)"
        }
    }
}

enum PixelStudioEventBus {
    static func emit(_ payload: [String: Any]) {
        DispatchQueue.main.async {
            NotificationCenter.default.post(
                name: .inkordStudioEvent,
                object: nil,
                userInfo: ["event": payload]
            )
        }
    }
}

// MARK: - Full-Screen Pixel Studio Container (v6.0.0 Default Landing Workbench)

struct PixelStudioNativeView: View {
    @ObservedObject var engine: InkordEngine
    @ObservedObject var hub: InkordHubManager
    @ObservedObject var agent: InkordAgentController
    var sceneVisible: Bool = true
    var compactMode: Bool = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase

    @StateObject private var bridge = PixelStudioWebBridge()

    private var currentStatePayload: [String: Any] {
        let today = InkordFmt.todayString()
        let monthExp = engine.snapshot.entries
            .filter { $0.kind == "expense" && $0.day.hasPrefix(engine.selectedMonth + "-") }
            .reduce(0) { $0 + $1.amount_cents }
        let totalBudget: Int = {
            let sum = engine.snapshot.resolvedBooks.reduce(0) { $0 + $1.budget_cents }
            return sum > 0 ? sum : engine.snapshot.budgetCents
        }()
        let budgetRatio: Double = totalBudget > 0 ? min(2.0, Double(monthExp) / Double(totalBudget)) : 0
        let todayOpen = engine.snapshot.reminders
            .filter { $0.done == 0 && $0.isTodayOrOverdue(today: today) }
            .count
        let overdueCount = engine.snapshot.reminders
            .filter { $0.done == 0 && !$0.due_date.isEmpty && $0.due_date < today }
            .count
        let unreadFam = hub.visibleDirectFamilyReminders
            .filter { !$0.done && $0.recipientId == hub.currentUser?.id }
            .count
        let todayMark = engine.snapshot.resolvedCalendarMarks.first(where: { $0.date == today })
        let todayBadge = todayMark.map { "\($0.effectiveBadge)·\($0.title)" } ?? ""
        let meals = engine.kitchenStore.todayOrders.flatMap { $0.items.map(\.name) }
        let displayName = hub.currentUser?.displayName.isEmpty == false ? (hub.currentUser?.displayName ?? "我") : "我"
        let initial = String(displayName.prefix(1))

        return [
            "userName": displayName,
            "userInitial": initial,
            "userAvatarId": engine.userAvatar.rawValue,
            "studioTimeMode": engine.studioTimeMode.rawValue,
            "selfUserId": hub.currentUser?.id ?? "",
            "online": hub.isRealtimeConnected,
            "isDark": colorScheme == .dark,
            "compactMode": compactMode,
            "themeStyle": engine.themeStyle.rawValue,
            "todayTodoCount": todayOpen,
            "overdueCount": overdueCount,
            "unreadFamilyReminders": unreadFam,
            "todayBadge": todayBadge,
            "monthExpense": "¥\(InkordFmt.yuan(monthExp))",
            "budgetRatio": budgetRatio,
            "wikiCount": engine.wikiStore.notes.count,
            "latestWikiTitle": String((engine.wikiStore.notes.first?.title ?? "").prefix(16)),
            "kitchenDishesCount": engine.kitchenStore.dishes.count,
            "todayOrderCount": engine.kitchenStore.todayOrders.count,
            "todayMealsText": meals.prefix(3).joined(separator: "、"),
            "aiBusy": agent.isRunning,
            "aiModelLabel": agent.isRunning ? "思考中…" : (agent.settings.model.isEmpty ? "小墨就绪" : String(agent.settings.model.prefix(12))),
            "familyName": hub.activeFamily?.name ?? "",
            "familyId": hub.activeFamily?.id ?? ""
        ]
    }

    private var stateFingerprint: Data {
        (try? JSONSerialization.data(withJSONObject: currentStatePayload, options: [.sortedKeys])) ?? Data()
    }

    var body: some View {
        PixelStudioWebViewRepresentable(bridge: bridge) { action in
            handleWebAction(action)
        }
        .onAppear {
            bridge.pushState(currentStatePayload)
            bridge.setPaused(!sceneVisible || engine.studioPanel != nil || scenePhase != .active)
        }
        .onDisappear {
            bridge.setPaused(true)
        }
        .onChange(of: scenePhase) { _, phase in
            bridge.setPaused(!sceneVisible || phase != .active || engine.studioPanel != nil)
            if phase == .active {
                bridge.pushState(currentStatePayload)
            }
        }
        .onChange(of: engine.studioPanel) { _, panel in
            bridge.setPaused(!sceneVisible || panel != nil || scenePhase != .active)
            if panel == nil {
                bridge.pushState(currentStatePayload)
                if let echo = engine.consumePendingStudioEcho() {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                        bridge.pushEvent(["type": "user_action_echo", "zone": echo.zone, "label": echo.label])
                    }
                }
            }
        }
        .onChange(of: sceneVisible) { _, visible in
            bridge.setPaused(!visible || engine.studioPanel != nil || scenePhase != .active)
        }
        .onChange(of: stateFingerprint) { _, _ in
            bridge.pushState(currentStatePayload)
        }
        .onChange(of: agent.isRunning) { _, running in
            bridge.pushState(currentStatePayload)
            if !running { bridge.pushEvent(["type": "agent_stream", "done": true]) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .inkordStudioEvent)) { note in
            if let evt = note.userInfo?["event"] as? [String: Any] {
                var sceneEvent = evt
                if let type = evt["type"] as? String, type == "agent_stream" || type == "agent_thinking" { sceneEvent.removeValue(forKey: "text") }
                bridge.pushEvent(sceneEvent)
            }
        }
    }

    private func handleWebAction(_ payload: [String: Any]) {
        guard let action = payload["action"] as? String else { return }
        switch action {
        case "open_account":
            engine.openAccountCenter()
        case "open_settings":
            engine.openGlobalSettings()
        case "open_full_chat":
            engine.openStudioPanel(.chat)
        case "navigate":
            let tab = (payload["tab"] as? String) ?? "today"
            let section = payload["section"] as? String
            switch tab {
            case "ledger": engine.openStudioPanel(.ledger, section: section)
            case "ai": engine.openStudioPanel(.chat)
            case "wiki": engine.openStudioPanel(.wiki, section: section)
            case "kitchen": engine.openStudioPanel(.kitchen, section: section)
            case "today": engine.openStudioPanel(.today, section: section)
            default: return
            }
            let zone = tab == "today" ? "reminders" : tab
            Task {
                await hub.sendWorkbenchActivity(
                    zone: zone,
                    detailText: PixelStudioZoneMapper.coarseStatus(forZone: zone),
                    coarseText: PixelStudioZoneMapper.coarseStatus(forZone: zone),
                    actorKind: "me"
                )
            }
        // The native composer is the only send path.
        case "open_family_reminders":
            let targetUid = (payload["targetUserId"] as? String) ?? ""
            let targetName = (payload["targetName"] as? String) ?? ""
            if !targetUid.isEmpty || !targetName.isEmpty {
                hub.familyReminderDraft = HubDirectReminderDraft(recipient: !targetUid.isEmpty ? targetUid : targetName)
            }
            hub.showFamilyReminderCenter = true
        case "poke_family":
            let targetUid = (payload["targetUserId"] as? String) ?? ""
            let emoji = (payload["emoji"] as? String) ?? "👋 拍了拍你"
            Task {
                await hub.sendFamilyPoke(targetUserId: targetUid, emoji: emoji)
                engine.showToast("已发送像素互动：\(emoji)")
            }
        case "self_activity":
            let zone = (payload["zone"] as? String) ?? "lounge"
            let detail = (payload["detailText"] as? String) ?? ""
            let coarse = (payload["coarseText"] as? String) ?? PixelStudioZoneMapper.coarseStatus(forZone: zone)
            Task {
                await hub.sendWorkbenchActivity(zone: zone, detailText: detail, coarseText: coarse, actorKind: "me")
            }
        default:
            break
        }
    }
}

@MainActor
private final class PixelStudioWebBridge: ObservableObject {
    weak var webView: WKWebView?
    private var isLoaded = false
    private var pendingState: [String: Any]?
    private var pendingEvents: [[String: Any]] = []
    private var desiredPaused = false

    func markLoaded() {
        isLoaded = true
        setPaused(desiredPaused)
        if let st = pendingState {
            pendingState = nil
            pushState(st)
        }
        if !pendingEvents.isEmpty {
            let queued = pendingEvents
            pendingEvents = []
            for e in queued { pushEvent(e) }
        }
    }

    func pushState(_ dict: [String: Any]) {
        guard isLoaded, let webView else {
            pendingState = dict
            return
        }
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let json = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.InkordStudioBridge && window.InkordStudioBridge.applyState(\(json));", completionHandler: nil)
    }

    func pushEvent(_ dict: [String: Any]) {
        guard isLoaded, let webView else {
            pendingEvents.append(dict)
            if pendingEvents.count > 20 { pendingEvents.removeFirst() }
            return
        }
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let json = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.InkordStudioBridge && window.InkordStudioBridge.pushEvent(\(json));", completionHandler: nil)
    }

    func setPaused(_ paused: Bool) {
        desiredPaused = paused
        guard isLoaded, let webView else { return }
        webView.evaluateJavaScript("window.InkordStudioBridge && window.InkordStudioBridge.setPaused(\(paused ? "true" : "false"));", completionHandler: nil)
    }
}

private struct PixelStudioWebViewRepresentable: UIViewRepresentable {
    @ObservedObject var bridge: PixelStudioWebBridge
    let onAction: ([String: Any]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(bridge: bridge, onAction: onAction)
    }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        let ucc = WKUserContentController()
        ucc.add(context.coordinator, name: "inkordStudio")
        cfg.userContentController = ucc

        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.isOpaque = false
        wv.backgroundColor = .clear
        wv.scrollView.bounces = false
        wv.scrollView.contentInsetAdjustmentBehavior = .never
        wv.navigationDelegate = context.coordinator
        bridge.webView = wv

        if let url = Bundle.main.url(forResource: "InkordPixelStudio", withExtension: "html") {
            wv.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            wv.loadHTMLString("<html><body style='background:#14110f;color:#f8f3ea;font-family:-apple-system;padding:24px'><h3>墨序像素工作室加载中…</h3></body></html>", baseURL: nil)
        }
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.onAction = onAction
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let bridge: PixelStudioWebBridge
        var onAction: ([String: Any]) -> Void

        init(bridge: PixelStudioWebBridge, onAction: @escaping ([String: Any]) -> Void) {
            self.bridge = bridge
            self.onAction = onAction
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            Task { @MainActor in
                bridge.markLoaded()
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "inkordStudio",
                  let body = message.body as? [String: Any] else { return }
            Task { @MainActor in
                self.onAction(body)
            }
        }
    }
}
