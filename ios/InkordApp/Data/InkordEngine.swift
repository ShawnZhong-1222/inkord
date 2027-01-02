import Combine
import EventKit
import Foundation
import SwiftUI
import WidgetKit

enum NativeTab: Hashable, CaseIterable {
    case today
    case ledger
    case chat
    case wiki
    case kitchen
}

enum TodaySubSection: String, CaseIterable, Identifiable {
    case overview = "概览"
    case reminders = "提醒事项"
    case calendar = "日历"
    var id: String { rawValue }
}

// MARK: - Month Calendar & Recurring Reminder Projector (Used by In-App Calendar + Home Screen Widget)

struct CalendarDayOccurrence: Identifiable, Equatable {
    let id: String
    let reminder: PCReminder
    let isProjectedCycle: Bool
}

enum ReminderCalendarProjector {
    private static func makeFormatter() -> DateFormatter {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = InkordFmt.shanghaiTZ
        f.dateFormat = "yyyy-MM-dd"
        return f
    }

    private static var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = InkordFmt.shanghaiTZ
        return c
    }

    static func dayString(year: Int, month: Int, day: Int) -> String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// Returns a Monday-first month grid of optional day numbers (nil for leading/trailing blanks).
    static func monthGrid(year: Int, month: Int) -> [Int?] {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1
        guard let first = cal.date(from: comps),
              let range = cal.range(of: .day, in: .month, for: first) else { return [] }
        let wd = cal.component(.weekday, from: first)
        let leadingBlanks = (wd + 5) % 7
        var cells: [Int?] = Array(repeating: nil, count: leadingBlanks)
        for d in range { cells.append(d) }
        while cells.count % 7 != 0 { cells.append(nil) }
        return cells
    }

    /// Projects all open reminders (exact due_date + future recurring landings) onto a single date `dayStr`.
    static func occurrences(on dayStr: String, from reminders: [PCReminder]) -> [CalendarDayOccurrence] {
        let fmt = makeFormatter()
        guard let targetDate = fmt.date(from: dayStr) else { return [] }
        var out: [CalendarDayOccurrence] = []

        for rem in reminders where rem.done == 0 {
            if rem.due_date == dayStr {
                out.append(CalendarDayOccurrence(id: "\(rem.id)::exact", reminder: rem, isProjectedCycle: false))
                continue
            }
            let step = rem.effectiveRepeatDays
            if step > 0, rem.due_date.count == 10, let baseDate = fmt.date(from: rem.due_date) {
                let diffDays = cal.dateComponents([.day], from: baseDate, to: targetDate).day ?? -1
                if diffDays > 0 && diffDays % step == 0 {
                    out.append(CalendarDayOccurrence(id: "\(rem.id)::proj::\(dayStr)", reminder: rem, isProjectedCycle: true))
                }
            }
        }
        return out.sorted { a, b in
            let ta = a.reminder.effectiveDueTime.isEmpty ? "99:99" : a.reminder.effectiveDueTime
            let tb = b.reminder.effectiveDueTime.isEmpty ? "99:99" : b.reminder.effectiveDueTime
            if ta != tb { return ta < tb }
            if a.isProjectedCycle != b.isProjectedCycle { return !a.isProjectedCycle }
            return a.reminder.title < b.reminder.title
        }
    }

    /// Returns all `YYYY-MM-DD` strings in `(year, month)` that have at least one active or projected recurring reminder.
    static func markedDays(year: Int, month: Int, from reminders: [PCReminder]) -> Set<String> {
        let fmt = makeFormatter()
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1
        guard let first = cal.date(from: comps),
              let range = cal.range(of: .day, in: .month, for: first),
              let last = cal.date(byAdding: .day, value: range.count - 1, to: first) else { return [] }

        let monthPrefix = String(format: "%04d-%02d-", year, month)
        var result = Set<String>()
        for rem in reminders where rem.done == 0 {
            guard rem.due_date.count == 10 else { continue }
            if rem.due_date.hasPrefix(monthPrefix) {
                result.insert(rem.due_date)
            }
            let step = rem.effectiveRepeatDays
            if step > 0, let baseDate = fmt.date(from: rem.due_date), baseDate <= last {
                var cur = baseDate
                if cur < first {
                    let diff = cal.dateComponents([.day], from: cur, to: first).day ?? 0
                    let jumps = (diff + step - 1) / step
                    cur = cal.date(byAdding: .day, value: jumps * step, to: cur) ?? cur
                } else {
                    cur = cal.date(byAdding: .day, value: step, to: cur) ?? cur
                }
                while cur <= last {
                    result.insert(fmt.string(from: cur))
                    guard let next = cal.date(byAdding: .day, value: step, to: cur) else { break }
                    cur = next
                }
            }
        }
        return result
    }
}

enum PersonalSubTab: String, CaseIterable, Identifiable {
    case ledger = "记账"
    case reminders = "提醒"
    case kitchen = "小厨房"
    case sync = "同步"
    var id: String { rawValue }
}

enum PersonalDestination: String, Hashable, CaseIterable, Identifiable {
    case ledger
    case reminders
    case kitchen

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ledger: return "记账本"
        case .reminders: return "系统提醒事项"
        case .kitchen: return "小厨房"
        }
    }

    var systemImage: String {
        switch self {
        case .ledger: return "yensign.circle.fill"
        case .reminders: return "checklist"
        case .kitchen: return "fork.knife"
        }
    }

    var subTab: PersonalSubTab {
        switch self {
        case .ledger: return .ledger
        case .reminders: return .reminders
        case .kitchen: return .kitchen
        }
    }
}

enum SettingsDestination: String, Hashable, Identifiable {
    case ledgerBooks
    case ledgerCategories
    case ledgerImportExport
    case agent
    case agentMemory
    case agentSkills
    case agentProfiles
    case mcpCenter
    case shortcuts
    case cloudSync

    var id: String { rawValue }
}

struct InkordFullBackup: Codable {
    let version: String
    let exportedAt: Int64
    let snapshot: PCSnapshot
    let plannerDay: [PlannerRow]
    let wikiNotes: [WikiNote]
    let kitchen: LocalKitchenPayload?
}

struct StudioChatContext: Identifiable, Equatable {
    let id = UUID()
    let room: NativeTab
    let badgeTitle: String
    let contextPrompt: String
    let quickPrompts: [String]
}

struct StudioActionEcho: Identifiable, Equatable {
    let id = UUID()
    let zone: String
    let label: String
}

@MainActor
final class InkordEngine: ObservableObject {
    /// Legacy v3 cloud status kept for compatibility; v5 Hub lives in `hub`.
    @Published var isCloudConnected: Bool = false
    @Published var cloudLedgerSyncEnabled: Bool = false
    @Published var currentUser: String = ""
    @Published private(set) var studioPanel: NativeTab?
    @Published private(set) var studioVisitedPanels: Set<NativeTab> = []
    @Published var studioChatContext: StudioChatContext? = nil
    @Published var pendingStudioEcho: StudioActionEcho? = nil
    @Published var pendingKitchenSection: String?
    @Published var todaySubSection: TodaySubSection = .overview
    @Published var personalTab: PersonalSubTab = .ledger
    @Published var personalNavPath: [PersonalDestination] = []
    @Published var showGlobalSettings: Bool = false
    @Published var showAccountCenter: Bool = false
    @Published var pendingSettingsDestination: SettingsDestination? = nil
    @Published var pendingLedgerSubTab: LedgerSubTab? = nil
    @Published var pendingOpenLedgerComposer: Bool = false
    @Published var pendingOpenNewWikiNote: Bool = false
    @Published var pendingOpenAddReminder: Bool = false
    @Published var selectedMonth: String = String(InkordFmt.todayString().prefix(7))

    @Published var snapshot: PCSnapshot = .empty(today: InkordFmt.todayString())
    @Published var plannerDay: [PlannerRow] = []
    @Published var widgetSummary: InkordSummary? = InkordStore.load()
    @Published var pendingQueue: [PendingOp] = []
    @Published var lastSyncedAt: Date?
    @Published var isSyncing: Bool = false
    @Published var loginBusy: Bool = false
    @Published var loginError: String?
    @Published var toastMessage: String?
    @Published var newlyRotatedShortcutToken: String?
    @Published var appearanceMode: InkordAppearanceMode = InkordStore.loadAppearanceMode()
    @Published var themeStyle: InkordThemeStyle = InkordStore.loadThemeStyle()
    @Published var studioTimeMode: InkordStudioTimeMode = InkordStore.loadStudioTimeMode()
    @Published var userAvatar: InkordPixelAvatar = InkordStore.loadUserAvatar()
    // One workspace; a room is a local native panel, not a second launch mode.
    func openStudioPanel(_ panel: NativeTab, section: String? = nil) {
        switch panel {
        case .today:
            switch section ?? "" {
            case "overview": todaySubSection = .overview
            case "reminders": todaySubSection = .reminders
            case "calendar": todaySubSection = .calendar
            case "add": pendingOpenAddReminder = true
            default: break
            }
        case .ledger:
            switch section ?? "" {
            case "list": pendingLedgerSubTab = .list
            case "stats": pendingLedgerSubTab = .stats
            case "assets": pendingLedgerSubTab = .assets
            case "add": pendingLedgerSubTab = .list; pendingOpenLedgerComposer = true
            default: break
            }
        case .wiki:
            if section == "new" { pendingOpenNewWikiNote = true }
        case .kitchen:
            if let section, ["menu", "orders", "wishes"].contains(section) { pendingKitchenSection = section }
        case .chat: break
        }
        studioVisitedPanels.insert(panel)
        studioPanel = panel
    }

    func closeStudioPanel() {
        studioPanel = nil
    }

    func recordStudioEcho(zone: String, label: String) {
        let echo = StudioActionEcho(zone: zone, label: label)
        if studioPanel == nil {
            PixelStudioEventBus.emit(["type": "user_action_echo", "zone": zone, "label": label])
        } else {
            pendingStudioEcho = echo
        }
    }

    func consumePendingStudioEcho() -> StudioActionEcho? {
        guard let echo = pendingStudioEcho else { return nil }
        pendingStudioEcho = nil
        return echo
    }

    func askXiaomoFromRoom(_ panel: NativeTab) {
        let today = InkordFmt.todayString()
        switch panel {
        case .ledger:
            let monthExp = snapshot.entries
                .filter { $0.kind == "expense" && $0.day.hasPrefix(selectedMonth + "-") }
                .reduce(0) { $0 + $1.amount_cents }
            studioChatContext = StudioChatContext(
                room: .ledger,
                badgeTitle: "来自记账 · \(selectedMonth)",
                contextPrompt: "用户当前正在查看记账（月份 \(selectedMonth)，本月支出 ¥\(InkordFmt.yuan(monthExp))）。",
                quickPrompts: ["分析本月支出结构", "帮我记一笔开销", "检查本月预算剩余"]
            )
        case .kitchen:
            let meals = kitchenStore.todayOrders.flatMap { $0.items.map(\.name) }.prefix(4).joined(separator: "、")
            let mealNote = meals.isEmpty ? "今日尚未点单" : "今日已点：\(meals)"
            studioChatContext = StudioChatContext(
                room: .kitchen,
                badgeTitle: "来自小厨房 · \(kitchenStore.dishes.count)道菜",
                contextPrompt: "用户当前正在浏览小厨房（共 \(kitchenStore.dishes.count) 道菜，\(mealNote)）。",
                quickPrompts: ["推荐今晚吃什么", "按今日菜品生成买菜清单", "帮我新增一道家常菜谱"]
            )
        case .wiki:
            let latestTitle = wikiStore.notes.first?.title ?? ""
            let noteDesc = latestTitle.isEmpty ? "共 \(wikiStore.notes.count) 份文档" : "共 \(wikiStore.notes.count) 份文档，最近：\(latestTitle)"
            studioChatContext = StudioChatContext(
                room: .wiki,
                badgeTitle: "来自知识库 · \(wikiStore.notes.count)篇",
                contextPrompt: "用户当前正在查看本地知识库（\(noteDesc)）。",
                quickPrompts: ["总结我最近的一篇笔记", "在知识库里帮我查资料", "帮我新建一篇整理笔记"]
            )
        case .today:
            let todayOpen = snapshot.reminders.filter { $0.done == 0 && $0.isTodayOrOverdue(today: today) }.count
            let unreadFam = hub.visibleDirectFamilyReminders.filter { !$0.done && $0.recipientId == hub.currentUser?.id }.count
            studioChatContext = StudioChatContext(
                room: .today,
                badgeTitle: "来自今天 · \(todayOpen)提醒",
                contextPrompt: "用户当前正在查看今天日程（今日未完提醒 \(todayOpen) 项，未完成家庭提醒 \(unreadFam) 条）。",
                quickPrompts: ["梳理今天待办优先级", "帮我新增一条提醒", "给家人发一条提醒"]
            )
        case .chat:
            break
        }
        studioPanel = nil
    }

    func setAppearanceMode(_ mode: InkordAppearanceMode) {
        appearanceMode = mode
        InkordStore.saveAppearanceMode(mode)
    }

    func setThemeStyle(_ style: InkordThemeStyle) {
        themeStyle = style
        InkordStore.saveThemeStyle(style)
    }

    func setStudioTimeMode(_ mode: InkordStudioTimeMode) {
        studioTimeMode = mode
        InkordStore.saveStudioTimeMode(mode)
    }

    func setUserAvatar(_ avatar: InkordPixelAvatar) {
        userAvatar = avatar
        InkordStore.saveUserAvatar(avatar)
    }

    static func nextRecurringDueDate(from currentDue: String, repeatEveryDays: Int, referenceToday: String = InkordFmt.todayString()) -> String {
        let step = max(1, repeatEveryDays)
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = InkordFmt.shanghaiTZ
        f.dateFormat = "yyyy-MM-dd"
        let cal = Calendar(identifier: .gregorian)
        let todayDate = f.date(from: referenceToday) ?? Date()
        var candidate = f.date(from: currentDue) ?? todayDate
        // Step forward by `step` days until strictly after referenceToday
        repeat {
            candidate = cal.date(byAdding: .day, value: step, to: candidate) ?? candidate.addingTimeInterval(Double(step) * 86400)
        } while f.string(from: candidate) <= referenceToday
        return f.string(from: candidate)
    }

    let wikiStore: LocalWikiStore
    let kitchenStore: LocalKitchenStore
    let hub: InkordHubManager

    private let eventStore = EKEventStore()
    private let session: URLSession
    private var toastTask: Task<Void, Never>?
    private var vaultObserver: NSObjectProtocol?

    init(wikiStore: LocalWikiStore? = nil, kitchenStore: LocalKitchenStore? = nil, hub: InkordHubManager? = nil) {
        self.wikiStore = wikiStore ?? LocalWikiStore()
        self.kitchenStore = kitchenStore ?? LocalKitchenStore()
        self.hub = hub ?? InkordHubManager()
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 25
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: cfg)

        loadFromLocalVault()
        self.isCloudConnected = KeychainTokenStore.load() != nil

        vaultObserver = NotificationCenter.default.addObserver(
            forName: .inkordLocalVaultDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.loadFromLocalVault()
                self?.refreshLocalWidgetSummary()
            }
        }
    }

    deinit {
        if let vaultObserver {
            NotificationCenter.default.removeObserver(vaultObserver)
        }
    }

    var token: String? { KeychainTokenStore.load() }

    /// True only when user explicitly connected the server AND enabled cloud sync
    var shouldSyncCloud: Bool {
        isCloudConnected && cloudLedgerSyncEnabled
    }

    func loadFromLocalVault() {
        if let saved = LocalVaultStore.load() {
            self.currentUser = saved.user
            self.snapshot = saved.snapshot
            self.selectedMonth = saved.snapshot.month
            self.plannerDay = saved.plannerDay
            self.widgetSummary = saved.widget ?? self.widgetSummary
            self.pendingQueue = saved.queue
            self.cloudLedgerSyncEnabled = saved.cloudLedgerSyncEnabled ?? false
            if let ts = saved.lastSyncedAt {
                self.lastSyncedAt = Date(timeIntervalSince1970: ts)
            }
        }
        migrateLegacyPlannerToRemindersIfNeeded()
        let widgetDoneIds = InkordStore.consumeWidgetCompletedReminderIds()
        if !widgetDoneIds.isEmpty {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            var touched = false
            for idx in snapshot.reminders.indices where widgetDoneIds.contains(snapshot.reminders[idx].id) {
                if snapshot.reminders[idx].done == 0 {
                    let repeatDays = snapshot.reminders[idx].effectiveRepeatDays
                    if repeatDays > 0 {
                        let nextDue = Self.nextRecurringDueDate(from: snapshot.reminders[idx].due_date, repeatEveryDays: repeatDays)
                        snapshot.reminders[idx].due_date = nextDue
                        snapshot.reminders[idx].done = 0
                        snapshot.reminders[idx].updated_at = nowMs
                    } else {
                        snapshot.reminders[idx].done = 1
                        snapshot.reminders[idx].done_at = nowMs
                        snapshot.reminders[idx].updated_at = nowMs
                        LocalNotificationScheduler.cancelReminder(id: snapshot.reminders[idx].id)
                    }
                    touched = true
                }
            }
            if touched {
                persistLocal()
            }
        }
    }

    @discardableResult
    func addGroceryItemsToReminders(_ items: [String], listName: String = "采购清单") -> Int {
        let existingOpen = Set(
            snapshot.reminders
                .filter { $0.done == 0 && $0.list_name == listName }
                .map { $0.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        )
        let today = InkordFmt.todayString()
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        var added = 0
        for raw in items {
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, !existingOpen.contains(clean.lowercased()) else { continue }
            snapshot.reminders.insert(PCReminder(
                id: "rem_\(UUID().uuidString.prefix(10).lowercased())",
                ios_id: "",
                list_name: listName,
                title: clean,
                notes: "来自小厨房点菜自动汇总",
                due_date: today,
                priority: 0,
                done: 0,
                done_at: nil,
                source: "kitchen_grocery",
                updated_at: nowMs
            ), at: 0)
            added += 1
        }
        if added > 0 {
            persistLocal()
        }
        return added
    }

    func showToast(_ message: String) {
        toastMessage = message
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            if !Task.isCancelled {
                self.toastMessage = nil
            }
        }
    }

    func persistLocal() {
        refreshLocalWidgetSummary()
        let payload = LocalVaultPayload(
            user: currentUser,
            snapshot: snapshot,
            plannerDay: plannerDay,
            widget: widgetSummary,
            queue: pendingQueue,
            lastSyncedAt: lastSyncedAt?.timeIntervalSince1970,
            cloudLedgerSyncEnabled: cloudLedgerSyncEnabled
        )
        LocalVaultStore.save(payload)
    }

    func refreshLocalWidgetSummary() {
        let today = InkordFmt.todayString()
        let active = plannerDay.filter { !$0.archived }
        let openTodos = active.filter { $0.kind == "todo" && !$0.done }
        let doneTodos = active.filter { $0.kind == "todo" && $0.done }
        let events = active.filter { $0.kind == "event" }
        let items = active.filter { !$0.done }.prefix(6).map {
            InkordSummary.TodoItem(title: $0.title, kind: $0.kind, time: $0.time, done: $0.done)
        }

        // Book-scoped entries for Ledger Widgets
        let curBookId = activeBookId
        let scopedEntries = curBookId == "__all__"
            ? snapshot.entries
            : snapshot.entries.filter { $0.effectiveBookId == curBookId }
        let monthEntries = scopedEntries.filter { $0.day.hasPrefix(selectedMonth + "-") }
        let todayExpCents = scopedEntries
            .filter { $0.kind == "expense" && $0.day == today }
            .reduce(0) { $0 + $1.amount_cents }
        let monthExpCents = monthEntries
            .filter { $0.kind == "expense" }
            .reduce(0) { $0 + $1.amount_cents }
        let monthBudgetExpCents = monthEntries
            .filter { $0.kind == "expense" && $0.exclude_budget == 0 }
            .reduce(0) { $0 + $1.amount_cents }
        let monthIncCents = monthEntries
            .filter { $0.kind == "income" }
            .reduce(0) { $0 + $1.amount_cents }
        let monthBalCents = monthIncCents - monthExpCents

        let budgetCents: Int = {
            if curBookId == "__all__" {
                let s = snapshot.resolvedBooks.reduce(0) { $0 + $1.budget_cents }
                return s > 0 ? s : snapshot.budgetCents
            }
            if let b = activeBook {
                return b.budget_cents > 0 ? b.budget_cents : (b.id == "default" ? snapshot.budgetCents : 0)
            }
            return snapshot.budgetCents
        }()
        let remainCents = budgetCents - monthBudgetExpCents
        let budgetRatio = budgetCents > 0 ? min(1.5, Double(monthBudgetExpCents) / Double(budgetCents)) : 0

        let includedAccts = snapshot.accounts.filter { ($0.exclude_assets ?? 0) == 0 }
        let totalAssetsCents = includedAccts.filter { $0.kind != "credit" }.reduce(0) { $0 + $1.balance_cents }
        let totalDebtCents = includedAccts.filter { $0.kind == "credit" }.reduce(0) { $0 + $1.balance_cents }
        let netAssetsCents = totalAssetsCents + totalDebtCents

        let acctMap = Dictionary(uniqueKeysWithValues: snapshot.accounts.map { ($0.id, $0) })
        let catMap = Dictionary(uniqueKeysWithValues: snapshot.categories.map { ($0.id, $0) })

        let recentWidgetEntries: [InkordSummary.LedgerRecentItem] = Array(scopedEntries.prefix(5)).map { row in
            let subIcon = row.subcategory_id.flatMap { catMap[$0]?.icon }
            let icon = row.kind == "transfer" ? "icon:transfer" : (subIcon ?? catMap[row.category_id]?.icon ?? "icon:other")
            let dayShort = row.day.count >= 10 ? String(row.day.dropFirst(5)) : row.day
            return InkordSummary.LedgerRecentItem(
                id: row.id,
                icon: icon,
                title: row.displayCategoryTitle,
                note: row.note,
                account: acctMap[row.account_id]?.name ?? row.account_id,
                amountYuan: InkordFmt.yuan(row.amount_cents),
                kind: row.kind,
                dayHm: "\(dayShort) \(row.hm)"
            )
        }

        // Top expense categories this month
        var catAgg: [String: (icon: String, cents: Int)] = [:]
        for row in monthEntries where row.kind == "expense" {
            let name = row.category_name.isEmpty ? "其他" : row.category_name
            let cur = catAgg[name] ?? (catMap[row.category_id]?.icon ?? "icon:other", 0)
            catAgg[name] = (cur.icon, cur.cents + row.amount_cents)
        }
        let topCats: [InkordSummary.LedgerCategoryRankItem] = catAgg
            .sorted { $0.value.cents > $1.value.cents }
            .prefix(5)
            .map { name, info in
                InkordSummary.LedgerCategoryRankItem(
                    id: name,
                    icon: info.icon,
                    name: name,
                    amountYuan: InkordFmt.yuan(info.cents),
                    percent: monthExpCents > 0 ? Double(info.cents) / Double(monthExpCents) : 0
                )
            }

        // Top active accounts by absolute balance
        let topAccts: [InkordSummary.LedgerAccountSnapshot] = includedAccts
            .sorted { abs($0.balance_cents) > abs($1.balance_cents) }
            .prefix(4)
            .map { acct in
                InkordSummary.LedgerAccountSnapshot(
                    id: acct.id,
                    icon: acct.icon,
                    name: acct.name,
                    balanceYuan: (acct.balance_cents < 0 ? "-" : "") + InkordFmt.yuan(abs(acct.balance_cents)),
                    isCredit: acct.kind == "credit"
                )
            }

        let monthParts = selectedMonth.split(separator: "-")
        let monthLabel = monthParts.count == 2 ? "\(Int(monthParts[1]) ?? 1)月" : selectedMonth

        let ledgerWidget = InkordSummary.LedgerWidgetData(
            bookName: curBookId == "__all__" ? "全部账本" : (activeBook?.name ?? "日常账本"),
            bookIcon: curBookId == "__all__" ? "icon:book" : (activeBook?.icon ?? "icon:book"),
            monthLabel: monthLabel,
            todayExpenseYuan: InkordFmt.yuan(todayExpCents),
            monthExpenseYuan: InkordFmt.yuan(monthExpCents),
            monthIncomeYuan: InkordFmt.yuan(monthIncCents),
            monthBalanceYuan: (monthBalCents < 0 ? "-" : "") + InkordFmt.yuan(abs(monthBalCents)),
            budgetYuan: budgetCents > 0 ? InkordFmt.yuan(budgetCents) : "0.00",
            budgetRemainYuan: (remainCents < 0 ? "-" : "") + InkordFmt.yuan(abs(remainCents)),
            budgetRatio: budgetRatio,
            isOverBudget: budgetCents > 0 && remainCents < 0,
            netAssetsYuan: (netAssetsCents < 0 ? "-" : "") + InkordFmt.yuan(abs(netAssetsCents)),
            totalAssetsYuan: InkordFmt.yuan(totalAssetsCents),
            totalDebtYuan: InkordFmt.yuan(abs(totalDebtCents)),
            recentEntries: recentWidgetEntries,
            topCategories: topCats,
            topAccounts: topAccts
        )

        let openRemList = snapshot.reminders
            .filter { $0.done == 0 }
            .sorted { a, b in
                let da = a.due_date.isEmpty ? "9999-99-99" : a.due_date
                let db = b.due_date.isEmpty ? "9999-99-99" : b.due_date
                if da != db { return da < db }
                let ta = a.effectiveDueTime.isEmpty ? "99:99" : a.effectiveDueTime
                let tb = b.effectiveDueTime.isEmpty ? "99:99" : b.effectiveDueTime
                if ta != tb { return ta < tb }
                return (a.updated_at ?? 0) > (b.updated_at ?? 0)
            }
        let todayOpenRem = openRemList.filter { $0.isTodayOrOverdue(today: today) }
        let laterOpenRem = openRemList.filter { !$0.isTodayOrOverdue(today: today) }
        let widgetPool = Array(todayOpenRem.prefix(6)) + Array(laterOpenRem.prefix(6))
        let remWidgetItems: [InkordSummary.ReminderWidgetItem] = widgetPool.map { r in
            InkordSummary.ReminderWidgetItem(
                id: r.id,
                title: r.title,
                listName: r.list_name.isEmpty ? "提醒事项" : r.list_name,
                dueDate: r.due_date.count >= 10 ? String(r.due_date.dropFirst(5)) : r.due_date,
                dueTime: r.effectiveDueTime.isEmpty ? nil : r.effectiveDueTime,
                repeatLabel: r.repeatLabel.isEmpty ? nil : r.repeatLabel,
                isToday: r.isTodayOrOverdue(today: today),
                isOverdue: r.isOverdue(today: today)
            )
        }
        let todayParts = today.split(separator: "-").compactMap { Int($0) }
        let calMarked: [String] = todayParts.count == 3
            ? Array(ReminderCalendarProjector.markedDays(year: todayParts[0], month: todayParts[1], from: snapshot.reminders)).sorted()
            : []
        let curMonthPrefix = String(today.prefix(7)) + "-"
        let calBadges: [InkordSummary.CalendarDayBadge] = snapshot.resolvedCalendarMarks
            .filter { $0.date.hasPrefix(curMonthPrefix) }
            .map { InkordSummary.CalendarDayBadge(day: $0.date, badge: $0.effectiveBadge, kind: $0.kind, title: $0.title) }

        let sortedWiki = wikiStore.notes.sorted {
            if $0.pinned != $1.pinned { return $0.pinned }
            return $0.updatedAt > $1.updatedAt
        }
        let wikiWidgetItems: [InkordSummary.WikiNoteWidgetItem] = sortedWiki.prefix(4).map { note in
            let plain = note.content
                .replacingOccurrences(of: "#", with: "")
                .replacingOccurrences(of: "- [ ] ", with: "☐ ")
                .replacingOccurrences(of: "- [x] ", with: "☑ ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let upd = Date(timeIntervalSince1970: Double(note.updatedAt) / 1000.0)
            let updShort = String(InkordFmt.todayString(upd).dropFirst(5))
            return InkordSummary.WikiNoteWidgetItem(
                id: note.id,
                title: note.title,
                folder: note.folder,
                snippet: String(plain.prefix(90)),
                pinned: note.pinned,
                updatedText: updShort
            )
        }

        let localKitchen = kitchenStore.todayWidgetSummary()
        let unifiedTodoItems = todayOpenRem.prefix(6).map {
            InkordSummary.TodoItem(
                title: $0.title,
                kind: $0.effectiveDueTime.isEmpty ? "todo" : "event",
                time: $0.effectiveDueTime,
                done: false
            )
        }
        let summary = InkordSummary(
            day: today,
            weekday: InkordFmt.weekdayShort(day: today),
            generatedAt: Date().timeIntervalSince1970 * 1000.0,
            version: "5.7.0",
            todos: InkordSummary.TodoSummary(
                available: true,
                openCount: todayOpenRem.count,
                doneCount: snapshot.reminders.filter { $0.done != 0 }.count,
                eventCount: todayOpenRem.filter { !$0.effectiveDueTime.isEmpty }.count,
                items: unifiedTodoItems
            ),
            kitchen: localKitchen,
            server: InkordSummary.ServerSummary(
                available: hub.isLoggedIn || isCloudConnected,
                ok: true,
                stale: false,
                cpu: nil,
                ram: nil,
                alerts: [],
                sampledAt: nil
            ),
            personal: InkordSummary.PersonalWidgetSummary(
                monthExpenseYuan: InkordFmt.yuan(monthExpCents),
                openReminders: openRemList.count,
                latestSleep: ""
            ),
            ledger: ledgerWidget,
            reminderItems: remWidgetItems,
            wikiNotes: wikiWidgetItems,
            calendarMarkedDays: calMarked,
            calendarBadges: calBadges
        )
        self.widgetSummary = summary
        if let wData = try? JSONEncoder().encode(summary), InkordStore.save(jsonData: wData) {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    func setCloudLedgerSyncEnabled(_ enabled: Bool) {
        cloudLedgerSyncEnabled = enabled
        persistLocal()
        if enabled && isCloudConnected {
            Task { await syncAll(silent: false) }
        }
    }

    // MARK: - Navigation & Deep Link Routing

    func navigateToPersonal(_ dest: PersonalDestination) {
        switch dest {
        case .ledger:
            openStudioPanel(.ledger)
            personalTab = .ledger
        case .reminders:
            openStudioPanel(.today)
            todaySubSection = .reminders
            personalTab = .reminders
        case .kitchen:
            openStudioPanel(.kitchen)
            personalTab = .kitchen
        }
    }

    func openGlobalSettings(_ dest: SettingsDestination? = nil) {
        pendingSettingsDestination = dest
        showGlobalSettings = true
    }

    func openAccountCenter() {
        showAccountCenter = true
    }

    func handleDeepLink(_ url: URL) {
        guard let target = InkordRoute.resolveDeepLink(url) else { return }
        let path = target.path
        if path.hasPrefix("/wiki/personal") || path.hasPrefix("/wiki/life") {
            switch target.fragment {
            case "reminders":
                navigateToPersonal(.reminders)
            case "sync":
                openAccountCenter()
            case "ledger-add":
                pendingLedgerSubTab = .list
                pendingOpenLedgerComposer = true
                navigateToPersonal(.ledger)
            case "stats":
                pendingLedgerSubTab = .stats
                navigateToPersonal(.ledger)
            case "assets":
                pendingLedgerSubTab = .assets
                navigateToPersonal(.ledger)
            default:
                pendingLedgerSubTab = .list
                navigateToPersonal(.ledger)
            }
        } else if path.hasPrefix("/menu") {
            openStudioPanel(.kitchen, section: target.fragment)
        } else if path.hasPrefix("/wiki/chat") || path == "/" {
            openStudioPanel(.chat)
        } else if path.hasPrefix("/wiki/today") || path.hasPrefix("/wiki/planner") {
            switch target.fragment {
            case "calendar":
                todaySubSection = .calendar
            case "reminders":
                todaySubSection = .reminders
            case "reminder-add":
                todaySubSection = .overview
                pendingOpenAddReminder = true
            default:
                todaySubSection = .overview
            }
            openStudioPanel(.today)
        } else if path.hasPrefix("/wiki") {
            if target.fragment == "new" {
                pendingOpenNewWikiNote = true
            }
            openStudioPanel(.wiki)
        }
    }

    // MARK: - Optional Cloud Connection (Dual-Person Ledger & Kitchen)

    func login(name: String, pw: String) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !pw.isEmpty else {
            loginError = "请输入账号和密码"
            return
        }
        loginBusy = true
        loginError = nil
        defer { loginBusy = false }

        do {
            let body = try JSONSerialization.data(withJSONObject: ["name": trimmed, "pw": pw])
            var req = URLRequest(url: InkordConfig.baseURL.appendingPathComponent("api/v3/auth/login"))
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let decoded = try? JSONDecoder().decode(V3LoginResponse.self, from: data)
            if code == 200, let tok = decoded?.token, !tok.isEmpty {
                KeychainTokenStore.save(token: tok)
                currentUser = decoded?.user ?? trimmed
                isCloudConnected = true
                persistLocal()
                if cloudLedgerSyncEnabled {
                    await syncAll(silent: true)
                }
                showToast("已连接墨序云协同服务")
            } else {
                loginError = decoded?.error ?? "登录失败（HTTP \(code)）"
            }
        } catch {
            loginError = "无法连接服务器：\(error.localizedDescription)"
        }
    }

    func logout() async {
        if let tok = token {
            var req = URLRequest(url: InkordConfig.baseURL.appendingPathComponent("api/v3/auth/logout"))
            req.httpMethod = "POST"
            req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = Data("{}".utf8)
            _ = try? await session.data(for: req)
        }
        KeychainTokenStore.clear()
        isCloudConnected = false
        cloudLedgerSyncEnabled = false
        pendingQueue = []
        persistLocal()
        showToast("已断开服务器，当前为纯本地模式")
    }

    // MARK: - Optional Cloud Sync

    private func authedRequest(path: String, method: String = "GET", body: Data? = nil) throws -> URLRequest {
        guard let tok = token else { throw URLError(.userAuthenticationRequired) }
        guard let url = URL(string: path, relativeTo: InkordConfig.baseURL)?.absoluteURL else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
        }
        return req
    }

    func syncAll(silent: Bool = false) async {
        guard isCloudConnected else {
            if !silent { showToast("当前为纯本地模式，所有数据已保存在本机") }
            return
        }
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }

        if cloudLedgerSyncEnabled && !pendingQueue.isEmpty {
            await flushQueue()
        }

        do {
            let bootReq = try authedRequest(path: "/api/v3/bootstrap?month=\(selectedMonth)")
            let (data, resp) = try await session.data(for: bootReq)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 401 {
                KeychainTokenStore.clear()
                isCloudConnected = false
                loginError = "云端登录已过期，可在「同步」页重新连接"
                if !silent { showToast("云端登录已过期，本地数据不受影响") }
                return
            }
            guard code == 200 else {
                if !silent { showToast("云同步失败（HTTP \(code)），继续使用本地数据") }
                return
            }
            let decoded = try JSONDecoder().decode(V3BootstrapResponse.self, from: data)
            if cloudLedgerSyncEnabled {
                if let pc = decoded.personal {
                    self.snapshot = pc
                }
                if let rows = decoded.planner?.day {
                    self.plannerDay = rows
                }
            }
            // Always pull today's shared Kitchen summary if available
            if let w = decoded.widget {
                let mergedKitchen = w.kitchen
                self.widgetSummary = InkordSummary(
                    day: w.day,
                    weekday: w.weekday,
                    generatedAt: w.generatedAt,
                    version: "4.0.0",
                    todos: self.widgetSummary?.todos ?? w.todos,
                    kitchen: mergedKitchen,
                    server: InkordSummary.ServerSummary(available: true, ok: true, stale: false, cpu: nil, ram: nil, alerts: [], sampledAt: nil),
                    personal: self.widgetSummary?.personal
                )
            }
            self.lastSyncedAt = Date()
            persistLocal()
            if !silent { showToast(cloudLedgerSyncEnabled ? "已与服务器完成双人数据同步" : "已刷新小厨房餐单") }
        } catch {
            if !silent { showToast("当前离线，继续使用本地数据") }
        }
    }

    private func flushQueue() async {
        var remaining: [PendingOp] = []
        for op in pendingQueue {
            let path = op.endpoint == "planner" ? "/api/v3/planner" : "/api/v3/personal"
            do {
                let req = try authedRequest(path: path, method: "POST", body: op.payload)
                let (data, resp) = try await session.data(for: req)
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if code == 200 {
                    if op.endpoint == "personal",
                       let parsed = try? JSONDecoder().decode(PersonalOpResponse.self, from: data),
                       let snap = parsed.snapshot {
                        self.snapshot = snap
                    }
                } else if code >= 500 || code == 0 {
                    remaining.append(op)
                }
            } catch {
                remaining.append(op)
            }
        }
        pendingQueue = remaining
        persistLocal()
    }

    @discardableResult
    private func sendPersonalOp(_ dict: [String: Any], queueOnFailure: Bool = true, requireCloudExplicit: Bool = false) async -> PersonalOpResponse? {
        if !requireCloudExplicit && !shouldSyncCloud {
            return nil
        }
        guard isCloudConnected else {
            if requireCloudExplicit { showToast("请先在「同步」页连接服务器") }
            return nil
        }
        var payload = dict
        payload["month"] = selectedMonth
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
        do {
            let req = try authedRequest(path: "/api/v3/personal", method: "POST", body: data)
            let (respData, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let decoded = try? JSONDecoder().decode(PersonalOpResponse.self, from: respData)
            if code == 200, let decoded {
                if let snap = decoded.snapshot {
                    self.snapshot = snap
                    self.lastSyncedAt = Date()
                    persistLocal()
                }
                return decoded
            }
            if code == 401 {
                KeychainTokenStore.clear()
                isCloudConnected = false
                return nil
            }
            if let err = decoded?.error {
                showToast(err)
            } else if queueOnFailure {
                enqueue(endpoint: "personal", data: data)
            }
            return nil
        } catch {
            if queueOnFailure {
                enqueue(endpoint: "personal", data: data)
                showToast("已保存本机，联网后同步双人账本")
            } else {
                showToast("当前离线，请联网后再试")
            }
            return nil
        }
    }

    private func enqueue(endpoint: String, data: Data) {
        pendingQueue.append(PendingOp(id: UUID().uuidString, endpoint: endpoint, payload: data, createdAt: Date().timeIntervalSince1970))
        persistLocal()
    }

    // MARK: - Multi-Book Management

    var activeBookId: String {
        snapshot.effectiveActiveBookId
    }

    var activeBook: PCLedgerBook? {
        snapshot.resolvedBooks.first(where: { $0.id == activeBookId })
    }

    func switchBook(_ bookId: String) {
        snapshot.activeBookId = bookId
        persistLocal()
    }

    func saveBook(id: String?, name: String, icon: String, budgetYuan: Double) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let finalIcon = icon.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "📒" : icon
        let cents = max(0, Int((budgetYuan * 100.0).rounded()))
        var list = snapshot.resolvedBooks
        let finalId = id ?? "book_\(UUID().uuidString.prefix(8).lowercased())"
        if let idx = list.firstIndex(where: { $0.id == finalId }) {
            list[idx].name = clean
            list[idx].icon = finalIcon
            list[idx].budget_cents = cents
        } else {
            list.append(PCLedgerBook(
                id: finalId,
                name: clean,
                icon: finalIcon,
                budget_cents: cents,
                sort_order: list.count + 1,
                archived: 0
            ))
        }
        snapshot.books = list
        if finalId == "default" {
            snapshot.budgetCents = cents
        }
        snapshot.activeBookId = finalId
        persistLocal()
        showToast(id == nil ? "已创建账本「\(clean)」" : "已更新账本「\(clean)」")
    }

    func deleteBook(id: String) {
        guard id != "default" else {
            showToast("默认日常账本不可删除")
            return
        }
        var list = snapshot.resolvedBooks
        list.removeAll(where: { $0.id == id })
        if list.isEmpty {
            list = [PCLedgerBook(id: "default", name: "日常账本", icon: "📒", budget_cents: snapshot.budgetCents, sort_order: 1, archived: 0)]
        }
        // Migrate entries from deleted book back to default so no data is lost
        for i in snapshot.entries.indices where snapshot.entries[i].effectiveBookId == id {
            snapshot.entries[i].book_id = "default"
        }
        snapshot.books = list
        if snapshot.activeBookId == id {
            snapshot.activeBookId = "default"
        }
        persistLocal()
        showToast("已删除账本，原账单已归入日常账本")
    }

    // MARK: - Local-First Ledger Operations (iCost Style)

    func changeMonth(delta: Int) async {
        selectedMonth = InkordFmt.shiftMonth(selectedMonth, by: delta)
        snapshot.month = selectedMonth
        persistLocal()
        if shouldSyncCloud {
            await syncAll(silent: true)
        }
    }

    func saveLedgerEntry(
        editingId: String?,
        kind: String,
        amount: Double,
        categoryId: String,
        accountId: String,
        toAccountId: String,
        day: String,
        hm: String,
        note: String,
        excludeBudget: Bool,
        reimburse: Bool,
        bookId: String? = nil,
        tags: [String] = [],
        discountYuan: Double = 0,
        subcategoryId: String? = nil
    ) async {
        let cents = Int((amount * 100.0).rounded())
        guard cents > 0 else {
            showToast("请输入大于 0 的金额")
            return
        }
        if kind == "transfer" && accountId == toAccountId {
            showToast("转出与转入账户不能相同")
            return
        }
        let id = editingId ?? UUID().uuidString

        // Resolve parent + optional subcategory seamlessly even if caller passed a sub-id as categoryId
        var resolvedCatId = categoryId
        var resolvedSubId = (subcategoryId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if kind != "transfer",
           let catObj = snapshot.categories.first(where: { $0.id == categoryId }),
           catObj.isSubcategory,
           let parent = catObj.parent_id {
            resolvedSubId = catObj.id
            resolvedCatId = parent
        }
        let catName = kind == "transfer" ? "转账" : (snapshot.categories.first(where: { $0.id == resolvedCatId })?.name ?? "其他")
        let subName = (kind == "transfer" || resolvedSubId.isEmpty)
            ? nil
            : snapshot.categories.first(where: { $0.id == resolvedSubId })?.name

        let targetBook: String
        if let b = bookId, !b.isEmpty, b != "__all__" {
            targetBook = b
        } else {
            targetBook = activeBookId == "__all__" ? "default" : activeBookId
        }
        let discountCents = max(0, Int((discountYuan * 100.0).rounded()))

        if let oldIdx = snapshot.entries.firstIndex(where: { $0.id == id }) {
            let old = snapshot.entries[oldIdx]
            applyLocalBalance(kind: old.kind, cents: old.amount_cents, acctId: old.account_id, toAcctId: old.to_account_id, sign: -1)
            snapshot.entries.remove(at: oldIdx)
        }
        let authorLabel: String? = {
            guard let u = hub.currentUser else { return nil }
            let dn = u.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            return dn.isEmpty ? u.username : dn
        }()
        let newEntry = PCLedgerEntry(
            id: id,
            kind: kind,
            amount_cents: cents,
            category_id: kind == "transfer" ? "transfer" : resolvedCatId,
            category_name: catName,
            account_id: accountId,
            to_account_id: kind == "transfer" ? toAccountId : "",
            day: day,
            hm: hm,
            note: note,
            exclude_budget: excludeBudget ? 1 : 0,
            reimburse: reimburse ? 1 : 0,
            source: "app_local",
            book_id: targetBook,
            tags: tags,
            discount_cents: discountCents,
            subcategory_id: (kind == "transfer" || resolvedSubId.isEmpty) ? nil : resolvedSubId,
            subcategory_name: subName,
            author_name: authorLabel,
            created_at: Int64(Date().timeIntervalSince1970 * 1000),
            updated_at: Int64(Date().timeIntervalSince1970 * 1000)
        )
        snapshot.entries.insert(newEntry, at: 0)
        applyLocalBalance(kind: kind, cents: cents, acctId: accountId, toAcctId: toAccountId, sign: 1)
        selectedMonth = String(day.prefix(7))
        snapshot.month = selectedMonth
        persistLocal()

        let dict: [String: Any] = [
            "action": editingId == nil ? "ledger_add" : "ledger_edit",
            "id": id,
            "kind": kind,
            "amount_cents": cents,
            "category_id": resolvedCatId,
            "account_id": accountId,
            "to_account_id": toAccountId,
            "day": day,
            "hm": hm,
            "note": note,
            "exclude_budget": excludeBudget,
            "reimburse": reimburse ? 1 : 0
        ]
        await sendPersonalOp(dict)
        if hub.isLoggedIn, hub.activeFamily != nil, hub.sharedBookIds.contains(newEntry.effectiveBookId) {
            Task { await hub.syncAllSharedBooks(engine: self, silent: true) }
        }
        showToast(editingId == nil ? "已入账 ¥\(InkordFmt.yuan(cents))" : "已更新账单")
        recordStudioEcho(zone: "ledger", label: editingId == nil ? "✓ 记账 ¥\(InkordFmt.yuan(cents))" : "✓ 已更新账单")
    }

    @discardableResult
    func importLedgerEntries(
        _ incoming: [PCLedgerEntry],
        intoBookId: String,
        updateBalances: Bool,
        skipDuplicates: Bool
    ) -> (added: Int, duplicates: Int) {
        let targetBook = (intoBookId == "__all__" || intoBookId.isEmpty) ? "default" : intoBookId
        var existingFingerprints = Set<String>()
        if skipDuplicates {
            for e in snapshot.entries {
                existingFingerprints.insert("\(e.day)|\(e.hm)|\(e.kind)|\(e.amount_cents)|\(e.note)")
            }
        }
        var added = 0
        var dups = 0
        for item in incoming {
            var entry = item
            if targetBook != "__keep__" {
                entry.book_id = targetBook
            }
            let fp = "\(entry.day)|\(entry.hm)|\(entry.kind)|\(entry.amount_cents)|\(entry.note)"
            if skipDuplicates && existingFingerprints.contains(fp) {
                dups += 1
                continue
            }
            existingFingerprints.insert(fp)
            snapshot.entries.append(entry)
            if updateBalances {
                applyLocalBalance(kind: entry.kind, cents: entry.amount_cents, acctId: entry.account_id, toAcctId: entry.to_account_id, sign: 1)
            }
            added += 1
        }
        if added > 0 {
            snapshot.entries.sort {
                if $0.day != $1.day { return $0.day > $1.day }
                return $0.hm > $1.hm
            }
            persistLocal()
        }
        showToast(dups > 0 ? "导入 \(added) 笔（跳过 \(dups) 笔重复）" : "成功导入 \(added) 笔账单")
        return (added, dups)
    }

    func deleteLedgerEntry(id: String) async {
        var affectedBookId: String? = nil
        if let idx = snapshot.entries.firstIndex(where: { $0.id == id }) {
            let old = snapshot.entries[idx]
            affectedBookId = old.effectiveBookId
            applyLocalBalance(kind: old.kind, cents: old.amount_cents, acctId: old.account_id, toAcctId: old.to_account_id, sign: -1)
            snapshot.entries.remove(at: idx)
            persistLocal()
        }
        await sendPersonalOp(["action": "ledger_delete", "id": id])
        if let bid = affectedBookId, hub.isLoggedIn, hub.activeFamily != nil, hub.sharedBookIds.contains(bid) {
            if !hub.deletedSharedEntryIds.contains(id) {
                hub.deletedSharedEntryIds.append(id)
            }
            Task { await hub.syncAllSharedBooks(engine: self, silent: true) }
        }
        showToast("已删除账单")
    }

    private func applyLocalBalance(kind: String, cents: Int, acctId: String, toAcctId: String, sign: Int) {
        let delta = cents * sign
        if let i = snapshot.accounts.firstIndex(where: { $0.id == acctId }) {
            if kind == "income" {
                snapshot.accounts[i].balance_cents += delta
            } else {
                snapshot.accounts[i].balance_cents -= delta
            }
        }
        if kind == "transfer", !toAcctId.isEmpty, let j = snapshot.accounts.firstIndex(where: { $0.id == toAcctId }) {
            snapshot.accounts[j].balance_cents += delta
        }
    }

    func setBudget(yuan: Double) async {
        let cents = max(0, Int((yuan * 100.0).rounded()))
        let curId = activeBookId
        var list = snapshot.resolvedBooks
        if curId == "__all__" || curId == "default" {
            snapshot.budgetCents = cents
            if let idx = list.firstIndex(where: { $0.id == "default" }) {
                list[idx].budget_cents = cents
            }
        } else if let idx = list.firstIndex(where: { $0.id == curId }) {
            list[idx].budget_cents = cents
        }
        snapshot.books = list
        persistLocal()
        await sendPersonalOp(["action": "budget_set", "budget": yuan])
        showToast(cents > 0 ? "已更新月预算 ¥\(InkordFmt.yuan(cents))" : "已关闭月预算")
    }

    func saveAccount(id: String?, name: String, kind: String, icon: String, balanceYuan: Double, excludeAssets: Bool = false) async {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }
        let cents = Int((balanceYuan * 100.0).rounded())
        let finalId = id ?? "acct_\(UUID().uuidString.prefix(8).lowercased())"
        let finalIcon = icon.isEmpty ? "💳" : icon
        if let idx = snapshot.accounts.firstIndex(where: { $0.id == finalId }) {
            snapshot.accounts[idx].name = cleanName
            snapshot.accounts[idx].kind = kind
            snapshot.accounts[idx].icon = finalIcon
            snapshot.accounts[idx].balance_cents = cents
            snapshot.accounts[idx].exclude_assets = excludeAssets ? 1 : 0
        } else {
            snapshot.accounts.append(PCAccount(
                id: finalId,
                name: cleanName,
                kind: kind,
                icon: finalIcon,
                balance_cents: cents,
                sort_order: snapshot.accounts.count + 1,
                archived: 0,
                exclude_assets: excludeAssets ? 1 : 0
            ))
        }
        persistLocal()
        let dict: [String: Any] = ["action": "account_save", "id": finalId, "name": cleanName, "kind": kind, "icon": finalIcon, "balance": balanceYuan]
        await sendPersonalOp(dict)
        showToast("已保存账户")
    }

    func addCategory(kind: String, name: String, icon: String, parentId: String? = nil) async {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }
        let finalIcon = icon.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "🏷️" : icon
        let cleanParent = (parentId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = cleanParent.isEmpty ? (kind == "income" ? "inc" : "exp") : "sub"
        let newId = "\(prefix)_\(UUID().uuidString.prefix(8).lowercased())"
        let peers = snapshot.categories.filter { $0.kind == kind && ($0.parent_id ?? "") == cleanParent }
        let nextOrder = (peers.map(\.sort_order).max() ?? 0) + 1
        snapshot.categories.append(PCCategory(
            id: newId,
            kind: kind,
            name: cleanName,
            icon: finalIcon,
            sort_order: nextOrder,
            parent_id: cleanParent.isEmpty ? nil : cleanParent
        ))
        persistLocal()
        if cleanParent.isEmpty {
            await sendPersonalOp(["action": "category_add", "id": newId, "kind": kind, "name": cleanName, "icon": finalIcon])
        }
        showToast(cleanParent.isEmpty ? "已添加分类「\(cleanName)」" : "已添加子分类「\(cleanName)」")
    }

    func updateCategory(id: String, name: String, icon: String) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, let idx = snapshot.categories.firstIndex(where: { $0.id == id }) else { return }
        snapshot.categories[idx].name = cleanName
        if !icon.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            snapshot.categories[idx].icon = icon
        }
        persistLocal()
        showToast("已更新分类「\(cleanName)」")
    }

    func deleteCategory(id: String) {
        snapshot.categories.removeAll { $0.id == id || ($0.parent_id ?? "") == id }
        persistLocal()
        showToast("已删除分类")
    }

    func generateLedgerCSV(scope: LedgerTransferCodec.ExportScope? = nil) -> String {
        let targetScope = scope ?? .currentMonth(month: selectedMonth, bookId: activeBookId)
        return LedgerTransferCodec.generateCSV(snapshot: snapshot, scope: targetScope)
    }

    func generateLedgerJSON() -> Data? {
        LedgerTransferCodec.generateJSON(snapshot: snapshot)
    }

    // MARK: - Health & Sleep Operations

    func saveSleep(day: String, totalMin: Int, deepMin: Int, coreMin: Int, remMin: Int, awakeMin: Int, bedtime: String, waketime: String, note: String) async {
        let rec = PCSleepRecord(
            day: day, total_min: totalMin, deep_min: deepMin, core_min: coreMin,
            rem_min: remMin, awake_min: awakeMin, bedtime: bedtime, waketime: waketime,
            quality: 0, source: "manual", note: note,
            updated_at: Int64(Date().timeIntervalSince1970 * 1000)
        )
        snapshot.sleep.removeAll(where: { $0.day == day })
        snapshot.sleep.insert(rec, at: 0)
        snapshot.sleep.sort(by: { $0.day > $1.day })
        persistLocal()

        await sendPersonalOp([
            "action": "health_sleep_upsert",
            "day": day, "totalMin": totalMin, "deepMin": deepMin, "coreMin": coreMin,
            "remMin": remMin, "awakeMin": awakeMin, "bedtime": bedtime, "waketime": waketime, "note": note
        ])
        showToast("已保存睡眠记录")
    }

    func saveHealthMetric(day: String, kind: String, value: Double) async {
        let units = ["steps": "步", "heart_rate": "次/分", "weight": "kg", "active_energy": "千卡"]
        let id = "\(day):\(kind)"
        let m = PCHealthMetric(
            id: id, day: day, kind: kind, value: value,
            unit: units[kind] ?? "", note: "", source: "manual",
            updated_at: Int64(Date().timeIntervalSince1970 * 1000)
        )
        snapshot.health.removeAll(where: { $0.id == id })
        snapshot.health.insert(m, at: 0)
        persistLocal()

        await sendPersonalOp(["action": "health_metric_add", "day": day, "kind": kind, "value": value])
        showToast("已保存健康指标")
    }

    // MARK: - Native EventKit Reminders

    func syncIosReminders() async {
        do {
            let granted = try await eventStore.requestFullAccessToReminders()
            guard granted else {
                showToast("未授权提醒事项，请到 iPhone 设置 → 墨序 开启权限")
                return
            }
            let pred = eventStore.predicateForReminders(in: nil)
            let fetched: [EKReminder] = await withCheckedContinuation { cont in
                eventStore.fetchReminders(matching: pred) { list in
                    cont.resume(returning: list ?? [])
                }
            }
            let cutoff = Date().addingTimeInterval(-30 * 86400)
            var payloadItems: [[String: Any]] = []
            var localMapped: [PCReminder] = snapshot.reminders.filter { $0.source != "ios" }

            for r in fetched {
                if r.isCompleted, let dt = r.completionDate, dt < cutoff { continue }
                var dueStr = ""
                if let comps = r.dueDateComponents, let d = Calendar.current.date(from: comps) {
                    dueStr = InkordFmt.todayString(d)
                }
                let iosId = r.calendarItemIdentifier
                let listName = r.calendar?.title ?? "提醒事项"
                let title = r.title ?? ""
                let notes = r.notes ?? ""
                let doneAt = Int64((r.completionDate?.timeIntervalSince1970 ?? 0) * 1000)
                var repeatDays: Int? = nil
                if let rule = r.recurrenceRules?.first {
                    let iv = max(1, rule.interval)
                    switch rule.frequency {
                    case .daily: repeatDays = iv
                    case .weekly: repeatDays = iv * 7
                    case .monthly: repeatDays = iv * 30
                    case .yearly: repeatDays = iv * 365
                    @unknown default: break
                    }
                }

                payloadItems.append([
                    "iosId": iosId, "listName": listName, "title": title, "notes": notes,
                    "dueDate": dueStr, "priority": r.priority, "done": r.isCompleted, "doneAt": doneAt
                ])
                localMapped.append(PCReminder(
                    id: "ios:\(iosId)", ios_id: iosId, list_name: listName, title: title,
                    notes: notes, due_date: dueStr, priority: r.priority,
                    done: r.isCompleted ? 1 : 0, done_at: doneAt, source: "ios",
                    updated_at: Int64(Date().timeIntervalSince1970 * 1000),
                    repeat_every_days: repeatDays
                ))
                if payloadItems.count >= 250 { break }
            }
            snapshot.reminders = localMapped.sorted {
                if $0.done != $1.done { return $0.done < $1.done }
                return ($0.due_date.isEmpty ? "9999" : $0.due_date) < ($1.due_date.isEmpty ? "9999" : $1.due_date)
            }
            persistLocal()

            await sendPersonalOp(["action": "reminders_sync_ios", "items": payloadItems, "prune": true])
            showToast("已同步 \(payloadItems.count) 条 iPhone 系统提醒")
        } catch {
            showToast("读取系统提醒失败：\(error.localizedDescription)")
        }
    }

    func migrateLegacyPlannerToRemindersIfNeeded() {
        let activeLegacy = plannerDay.filter { !$0.archived }
        guard !activeLegacy.isEmpty else { return }
        let existingIds = Set(snapshot.reminders.map(\.id))
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        var migrated = 0
        for row in activeLegacy {
            let migId = "mig_plan_\(row.id)"
            guard !existingIds.contains(migId) else { continue }
            snapshot.reminders.insert(PCReminder(
                id: migId,
                ios_id: "",
                list_name: "提醒事项",
                title: row.title,
                notes: "",
                due_date: row.date.isEmpty ? InkordFmt.todayString() : row.date,
                priority: 0,
                done: row.done ? 1 : 0,
                done_at: row.done ? nowMs : 0,
                source: "migrated_todo",
                updated_at: nowMs,
                repeat_every_days: nil,
                due_time: row.time.isEmpty ? nil : row.time
            ), at: 0)
            migrated += 1
        }
        plannerDay.removeAll()
        if migrated > 0 {
            persistLocal()
        }
    }

    private func scheduleReminderAlarmIfNeeded(_ rem: PCReminder) {
        LocalNotificationScheduler.cancelReminder(id: rem.id)
        guard rem.done == 0, rem.due_date.count == 10 else { return }
        let timeStr = rem.effectiveDueTime
        guard timeStr.count >= 4 else { return }
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.timeZone = InkordFmt.shanghaiTZ
        df.dateFormat = "yyyy-MM-dd HH:mm"
        if let fire = df.date(from: "\(rem.due_date) \(timeStr)") {
            LocalNotificationScheduler.scheduleReminder(id: rem.id, title: rem.title, listName: rem.list_name, fireDate: fire)
        }
    }

    func toggleReminder(_ rem: PCReminder) async {
        let nextDone = rem.done == 0
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        if nextDone && rem.effectiveRepeatDays > 0 {
            let nextDue = Self.nextRecurringDueDate(from: rem.due_date, repeatEveryDays: rem.effectiveRepeatDays)
            if let idx = snapshot.reminders.firstIndex(where: { $0.id == rem.id }) {
                snapshot.reminders[idx].due_date = nextDue
                snapshot.reminders[idx].done = 0
                snapshot.reminders[idx].updated_at = nowMs
                scheduleReminderAlarmIfNeeded(snapshot.reminders[idx])
                persistLocal()
            }
            showToast("已完成本次，下次循环：\(nextDue)（\(rem.repeatLabel)）")
            recordStudioEcho(zone: "reminders", label: "✓ 完成循环提醒")
            return
        }
        if let idx = snapshot.reminders.firstIndex(where: { $0.id == rem.id }) {
            snapshot.reminders[idx].done = nextDone ? 1 : 0
            snapshot.reminders[idx].done_at = nextDone ? nowMs : 0
            snapshot.reminders[idx].updated_at = nowMs
            if nextDone {
                LocalNotificationScheduler.cancelReminder(id: rem.id)
            } else {
                scheduleReminderAlarmIfNeeded(snapshot.reminders[idx])
            }
            persistLocal()
        }
        if !rem.ios_id.isEmpty,
           EKEventStore.authorizationStatus(for: .reminder) == .fullAccess,
           let ek = eventStore.calendarItem(withIdentifier: rem.ios_id) as? EKReminder {
            ek.isCompleted = nextDone
            ek.completionDate = nextDone ? Date() : nil
            try? eventStore.save(ek, commit: true)
        }
        await sendPersonalOp(["action": "reminder_toggle", "id": rem.id])
        recordStudioEcho(zone: "reminders", label: nextDone ? "✓ 完成：\(rem.title.prefix(8))" : "↺ 重开提醒")
    }

    func addReminder(title: String, listName: String, dueDate: String, dueTime: String = "", repeatEveryDays: Int = 0) async {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        let rep = max(0, repeatEveryDays)
        let cleanTime = dueTime.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveDue = !dueDate.isEmpty ? dueDate : ((rep > 0 || !cleanTime.isEmpty) ? InkordFmt.todayString() : "")
        let id = "rem_\(UUID().uuidString.prefix(10).lowercased())"
        let item = PCReminder(
            id: id, ios_id: "", list_name: listName.isEmpty ? "提醒事项" : listName,
            title: cleanTitle, notes: "", due_date: effectiveDue, priority: 0, done: 0,
            done_at: 0, source: "app",
            updated_at: Int64(Date().timeIntervalSince1970 * 1000),
            repeat_every_days: rep > 0 ? rep : nil,
            due_time: cleanTime.isEmpty ? nil : cleanTime
        )
        snapshot.reminders.insert(item, at: 0)
        scheduleReminderAlarmIfNeeded(item)
        persistLocal()
        await sendPersonalOp(["action": "reminder_upsert", "id": id, "ios_id": "", "list_name": item.list_name, "title": cleanTitle, "due_date": effectiveDue])
        showToast(rep > 0 ? "已添加循环提醒（\(item.repeatLabel)）" : "已添加提醒事项")
        recordStudioEcho(zone: "reminders", label: "✓ 新提醒：\(cleanTitle.prefix(8))")
    }

    func updateReminder(_ rem: PCReminder, title: String, listName: String, dueDate: String, dueTime: String = "", repeatEveryDays: Int) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty, let idx = snapshot.reminders.firstIndex(where: { $0.id == rem.id }) else { return }
        let rep = max(0, repeatEveryDays)
        let cleanTime = dueTime.trimmingCharacters(in: .whitespacesAndNewlines)
        snapshot.reminders[idx].title = cleanTitle
        snapshot.reminders[idx].list_name = listName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "提醒事项" : listName.trimmingCharacters(in: .whitespacesAndNewlines)
        snapshot.reminders[idx].due_date = dueDate.isEmpty && (rep > 0 || !cleanTime.isEmpty) ? InkordFmt.todayString() : dueDate
        snapshot.reminders[idx].due_time = cleanTime.isEmpty ? nil : cleanTime
        snapshot.reminders[idx].repeat_every_days = rep > 0 ? rep : nil
        snapshot.reminders[idx].updated_at = Int64(Date().timeIntervalSince1970 * 1000)
        scheduleReminderAlarmIfNeeded(snapshot.reminders[idx])
        persistLocal()
        showToast("已更新提醒事项")
    }

    func addReminderToAppleCalendar(_ rem: PCReminder) async {
        do {
            let granted = try await eventStore.requestFullAccessToEvents()
            guard granted else {
                showToast("未授予日历权限，请在设置 → 墨序 开启")
                return
            }
            let df = DateFormatter()
            df.calendar = Calendar(identifier: .gregorian)
            df.timeZone = InkordFmt.shanghaiTZ
            let dateStr = rem.due_date.count == 10 ? rem.due_date : InkordFmt.todayString()
            let timeStr = rem.effectiveDueTime
            let ev = EKEvent(eventStore: eventStore)
            ev.title = rem.title
            ev.notes = rem.notes
            ev.calendar = eventStore.defaultCalendarForNewEvents
            if timeStr.count >= 4 {
                df.dateFormat = "yyyy-MM-dd HH:mm"
                let start = df.date(from: "\(dateStr) \(timeStr)") ?? Date()
                ev.startDate = start
                ev.endDate = start.addingTimeInterval(3600)
                ev.isAllDay = false
            } else {
                df.dateFormat = "yyyy-MM-dd"
                let start = df.date(from: dateStr) ?? Date()
                ev.startDate = start
                ev.endDate = start
                ev.isAllDay = true
            }
            try eventStore.save(ev, span: .thisEvent, commit: true)
            showToast("已将「\(rem.title)」添加到 iPhone 系统日历")
        } catch {
            showToast("写入系统日历失败：\(error.localizedDescription)")
        }
    }

    func deleteReminder(_ rem: PCReminder) async {
        LocalNotificationScheduler.cancelReminder(id: rem.id)
        snapshot.reminders.removeAll(where: { $0.id == rem.id })
        persistLocal()
        await sendPersonalOp(["action": "reminder_delete", "id": rem.id])
    }

    // MARK: - Company / Custom Calendar Marks Import & Management

    @discardableResult
    func importCalendarMarks(_ incoming: [PCCalendarMark], replaceSource: String? = nil) -> (added: Int, updated: Int, total: Int) {
        var list = snapshot.calendarMarks ?? []
        if let src = replaceSource?.trimmingCharacters(in: .whitespacesAndNewlines), !src.isEmpty {
            list.removeAll { $0.source == src }
        }
        var added = 0
        var updated = 0
        for item in incoming {
            let matchIdx = list.firstIndex { existing in
                if existing.date != item.date { return false }
                if existing.title == item.title { return true }
                let dayStatusKinds: Set<String> = ["holiday", "off", "workday"]
                if dayStatusKinds.contains(existing.kind) && dayStatusKinds.contains(item.kind) {
                    return true
                }
                return false
            }
            if let idx = matchIdx {
                list[idx] = item
                updated += 1
            } else {
                list.append(item)
                added += 1
            }
        }
        list.sort {
            if $0.date != $1.date { return $0.date < $1.date }
            return $0.title < $1.title
        }
        snapshot.calendarMarks = list
        persistLocal()
        return (added, updated, list.count)
    }

    func deleteCalendarMark(_ id: String) {
        var list = snapshot.calendarMarks ?? []
        list.removeAll { $0.id == id }
        snapshot.calendarMarks = list
        persistLocal()
        showToast("已删除该日历标记")
    }

    func clearCalendarMarks(source: String?) {
        var list = snapshot.calendarMarks ?? []
        if let src = source, !src.isEmpty {
            list.removeAll { $0.source == src }
        } else {
            list.removeAll()
        }
        snapshot.calendarMarks = list
        persistLocal()
        showToast(source != nil ? "已清除来源「\(source!)」的行事历" : "已清空全部行事历标记")
    }

    // MARK: - Native Today Planner Operations

    func addPlannerItem(title: String, kind: String, time: String) async {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let day = InkordFmt.todayString()
        let id = UUID().uuidString
        let localRow = PlannerRow(id: id, title: clean, date: day, kind: kind, time: time, done: false, archived: false, rev: 1)
        plannerDay.insert(localRow, at: 0)
        persistLocal()

        let dict: [String: Any] = ["action": "add", "day": day, "id": id, "title": clean, "date": day, "kind": kind, "time": time]
        await sendPlannerOp(dict)
        showToast("已添加今日\(kind == "event" ? "日程" : "待办")")
    }

    func togglePlannerItem(_ row: PlannerRow) async {
        guard row.kind == "todo" else { return }
        if let idx = plannerDay.firstIndex(where: { $0.id == row.id }) {
            plannerDay[idx].done.toggle()
            persistLocal()
        }
        await sendPlannerOp(["action": "toggle", "day": row.date, "id": row.id, "rev": row.rev, "done": !row.done])
    }

    func archivePlannerItem(_ row: PlannerRow) async {
        plannerDay.removeAll(where: { $0.id == row.id })
        persistLocal()
        await sendPlannerOp(["action": "archive", "day": row.date, "id": row.id, "rev": row.rev])
    }

    private func sendPlannerOp(_ dict: [String: Any]) async {
        guard shouldSyncCloud else { return }
        guard let data = try? JSONSerialization.data(withJSONObject: dict) else { return }
        do {
            let req = try authedRequest(path: "/api/v3/planner", method: "POST", body: data)
            let (respData, resp) = try await session.data(for: req)
            if (resp as? HTTPURLResponse)?.statusCode == 200,
               let decoded = try? JSONDecoder().decode(PlannerViewResponse.self, from: respData),
               let rows = decoded.day {
                self.plannerDay = rows
                persistLocal()
            } else {
                enqueue(endpoint: "planner", data: data)
            }
        } catch {
            enqueue(endpoint: "planner", data: data)
        }
    }

    // MARK: - Local Full Backup & Restore (Files / iCloud Drive)

    func exportFullBackupJSON() -> Data? {
        let bundle = InkordFullBackup(
            version: "5.2.0",
            exportedAt: Int64(Date().timeIntervalSince1970 * 1000),
            snapshot: snapshot,
            plannerDay: plannerDay,
            wikiNotes: wikiStore.notes,
            kitchen: kitchenStore.currentPayload()
        )
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? enc.encode(bundle)
    }

    func importFullBackupJSON(_ data: Data) -> Bool {
        guard let bundle = try? JSONDecoder().decode(InkordFullBackup.self, from: data) else {
            return false
        }
        self.snapshot = bundle.snapshot
        self.selectedMonth = bundle.snapshot.month
        self.plannerDay = bundle.plannerDay
        for n in bundle.wikiNotes {
            _ = wikiStore.upsertNote(
                id: n.id,
                title: n.title,
                folder: n.folder,
                tags: n.tags,
                content: n.content,
                pinned: n.pinned
            )
        }
        if let k = bundle.kitchen {
            kitchenStore.applySyncedPayload(k)
        }
        persistLocal()
        showToast("已恢复本机备份（含 \(bundle.wikiNotes.count) 篇笔记）")
        return true
    }

    // MARK: - Optional Cloud Shortcut Token Management

    func rotateShortcutToken() async {
        if let res = await sendPersonalOp(["action": "token_rotate"], queueOnFailure: false, requireCloudExplicit: true),
           let tok = res.token {
            newlyRotatedShortcutToken = tok
            showToast("已生成新的云端快捷指令同步令牌")
        }
    }

    func revokeShortcutToken() async {
        if await sendPersonalOp(["action": "token_revoke"], queueOnFailure: false, requireCloudExplicit: true) != nil {
            newlyRotatedShortcutToken = nil
            showToast("已撤销云端同步令牌")
        }
    }
}
