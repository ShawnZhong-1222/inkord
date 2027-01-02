import Foundation
import Security

// MARK: - Personal Center & Planner Models

struct PCAccount: Codable, Identifiable, Equatable {
    let id: String
    var name: String
    var kind: String // "asset" | "credit"
    var icon: String
    var balance_cents: Int
    var sort_order: Int
    var archived: Int
    var exclude_assets: Int? // 1 = 不计入总资产（如双人小荷包）
}

struct PCCategory: Codable, Identifiable, Equatable {
    let id: String
    var kind: String // "expense" | "income"
    var name: String
    var icon: String
    var sort_order: Int
    var parent_id: String? // nil or "" = 一级分类；非空 = 所属一级分类 ID

    var isSubcategory: Bool {
        let p = (parent_id ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return !p.isEmpty
    }
}

struct PCLedgerBook: Codable, Identifiable, Equatable {
    let id: String
    var name: String
    var icon: String
    var budget_cents: Int
    var sort_order: Int
    var archived: Int
}

struct PCLedgerEntry: Codable, Identifiable, Equatable {
    let id: String
    var kind: String // "expense" | "income" | "transfer"
    var amount_cents: Int
    var category_id: String
    var category_name: String
    var account_id: String
    var to_account_id: String
    var day: String
    var hm: String
    var note: String
    var exclude_budget: Int
    var reimburse: Int
    var source: String?
    var book_id: String?
    var tags: [String]?
    var discount_cents: Int?
    var subcategory_id: String? = nil
    var subcategory_name: String? = nil
    var author_name: String? = nil
    var created_at: Int64? = nil
    var updated_at: Int64? = nil

    var effectiveBookId: String {
        let b = (book_id ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return b.isEmpty ? "default" : b
    }

    var displayCategoryTitle: String {
        let main = category_name.isEmpty ? "其他" : category_name
        let sub = (subcategory_name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return sub.isEmpty ? main : "\(main) · \(sub)"
    }
}

struct PCYearRow: Codable, Equatable {
    let ym: String
    let kind: String
    let total: Int
}

struct PCSleepRecord: Codable, Identifiable, Equatable {
    var id: String { day }
    let day: String
    var total_min: Int
    var deep_min: Int
    var core_min: Int
    var rem_min: Int
    var awake_min: Int
    var bedtime: String
    var waketime: String
    var quality: Int
    var source: String
    var note: String
    var updated_at: Int64?
}

struct PCHealthMetric: Codable, Identifiable, Equatable {
    let id: String
    var day: String
    var kind: String // "steps" | "heart_rate" | "weight" | "active_energy"
    var value: Double
    var unit: String
    var note: String
    var source: String
    var updated_at: Int64?
}

struct PCReminder: Codable, Identifiable, Equatable {
    let id: String
    var ios_id: String
    var list_name: String
    var title: String
    var notes: String
    var due_date: String
    var priority: Int
    var done: Int
    var done_at: Int64?
    var source: String
    var updated_at: Int64?
    /// Optional recurring interval in days (e.g. 1=每天, 3=每3天, 7=每7天, 30=每30天). Nil or <=0 means non-recurring.
    var repeat_every_days: Int? = nil
    /// Optional specific alarm time in HH:mm (e.g. "14:30"). Nil or empty means all-day reminder.
    var due_time: String? = nil

    var effectiveRepeatDays: Int {
        max(0, repeat_every_days ?? 0)
    }

    var effectiveDueTime: String {
        (due_time ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var repeatLabel: String {
        let d = effectiveRepeatDays
        if d <= 0 { return "" }
        if d == 1 { return "每天" }
        return "每 \(d) 天"
    }

    /// True if this reminder is due today or already overdue (non-empty due_date <= today).
    func isTodayOrOverdue(today: String = InkordFmt.todayString()) -> Bool {
        let d = due_date.trimmingCharacters(in: .whitespacesAndNewlines)
        return !d.isEmpty && d <= today
    }

    /// True if this reminder is strictly overdue (non-empty due_date < today).
    func isOverdue(today: String = InkordFmt.todayString()) -> Bool {
        let d = due_date.trimmingCharacters(in: .whitespacesAndNewlines)
        return !d.isEmpty && d < today
    }
}

struct PCCalendarMark: Codable, Identifiable, Equatable {
    var id: String
    var date: String       // YYYY-MM-DD
    var title: String      // e.g. "除夕", "调班正常上班", "初十开工上班"
    var kind: String       // "holiday" | "off" | "workday" | "event"
    var badge: String      // "休" | "班" | "工" | "行"
    var note: String
    var source: String
    var updated_at: Int64?

    var effectiveBadge: String {
        let b = badge.trimmingCharacters(in: .whitespacesAndNewlines)
        if !b.isEmpty { return String(b.prefix(2)) }
        switch kind {
        case "holiday", "off": return "休"
        case "workday": return "班"
        default: return "行"
        }
    }

    var kindLabel: String {
        switch kind {
        case "holiday": return "法定休假"
        case "off": return "调休/补休"
        case "workday": return "调班上班"
        default: return "重要日程"
        }
    }
}

struct PCTokenMeta: Codable, Equatable {
    var configured: Bool
    var prefix: String?
    var updatedAt: Int64?
}

struct PCSnapshot: Codable, Equatable {
    var today: String
    var month: String
    var rev: Int
    var budgetCents: Int
    var accounts: [PCAccount]
    var categories: [PCCategory]
    var entries: [PCLedgerEntry]
    var yearRows: [PCYearRow]?
    var sleep: [PCSleepRecord]
    var health: [PCHealthMetric]
    var reminders: [PCReminder]
    var tokenMeta: PCTokenMeta?
    var books: [PCLedgerBook]?
    var activeBookId: String?
    var calendarMarks: [PCCalendarMark]?

    var resolvedCalendarMarks: [PCCalendarMark] {
        (calendarMarks ?? []).sorted {
            if $0.date != $1.date { return $0.date < $1.date }
            return $0.title < $1.title
        }
    }

    var resolvedBooks: [PCLedgerBook] {
        let existing = (books ?? []).filter { $0.archived == 0 }
        if !existing.isEmpty { return existing.sorted { $0.sort_order < $1.sort_order } }
        return [
            PCLedgerBook(id: "default", name: "日常账本", icon: "icon:book", budget_cents: budgetCents, sort_order: 1, archived: 0)
        ]
    }

    var effectiveActiveBookId: String {
        let cur = (activeBookId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if cur == "__all__" { return "__all__" }
        if resolvedBooks.contains(where: { $0.id == cur }) { return cur }
        return resolvedBooks.first?.id ?? "default"
    }

    static func empty(today: String) -> PCSnapshot {
        PCSnapshot(
            today: today,
            month: String(today.prefix(7)),
            rev: 0,
            budgetCents: 0,
            accounts: [
                PCAccount(id: "wechat", name: "微信", kind: "asset", icon: "icon:wechat", balance_cents: 0, sort_order: 1, archived: 0),
                PCAccount(id: "alipay", name: "支付宝", kind: "asset", icon: "icon:alipay", balance_cents: 0, sort_order: 2, archived: 0),
                PCAccount(id: "bank", name: "银行卡", kind: "asset", icon: "icon:bank", balance_cents: 0, sort_order: 3, archived: 0),
                PCAccount(id: "cash", name: "现金", kind: "asset", icon: "icon:cash", balance_cents: 0, sort_order: 4, archived: 0),
                PCAccount(id: "credit", name: "信用卡", kind: "credit", icon: "icon:credit", balance_cents: 0, sort_order: 5, archived: 0)
            ],
            categories: Self.defaultCategories,
            entries: [],
            yearRows: [],
            sleep: [],
            health: [],
            reminders: [],
            tokenMeta: PCTokenMeta(configured: false, prefix: nil, updatedAt: nil),
            books: [
                PCLedgerBook(id: "default", name: "日常账本", icon: "icon:book", budget_cents: 0, sort_order: 1, archived: 0)
            ],
            activeBookId: "default"
        )
    }

    func topCategories(kind: String) -> [PCCategory] {
        categories
            .filter { $0.kind == kind && !$0.isSubcategory }
            .sorted { $0.sort_order < $1.sort_order }
    }

    func subCategories(of parentId: String) -> [PCCategory] {
        categories
            .filter { ($0.parent_id ?? "") == parentId }
            .sorted { $0.sort_order < $1.sort_order }
    }

    static let defaultCategories: [PCCategory] = [
        // 支出一级分类 (11)
        PCCategory(id: "exp_food", kind: "expense", name: "餐饮", icon: "icon:food", sort_order: 1, parent_id: nil),
        PCCategory(id: "exp_transit", kind: "expense", name: "交通", icon: "icon:transit", sort_order: 2, parent_id: nil),
        PCCategory(id: "exp_life", kind: "expense", name: "生活", icon: "icon:life", sort_order: 3, parent_id: nil),
        PCCategory(id: "exp_home", kind: "expense", name: "住房", icon: "icon:home", sort_order: 4, parent_id: nil),
        PCCategory(id: "exp_fun", kind: "expense", name: "娱乐", icon: "icon:fun", sort_order: 5, parent_id: nil),
        PCCategory(id: "exp_comm", kind: "expense", name: "通讯", icon: "icon:comm", sort_order: 6, parent_id: nil),
        PCCategory(id: "exp_med", kind: "expense", name: "医疗", icon: "icon:med", sort_order: 7, parent_id: nil),
        PCCategory(id: "exp_office", kind: "expense", name: "办公", icon: "icon:office", sort_order: 8, parent_id: nil),
        PCCategory(id: "exp_gift", kind: "expense", name: "人情", icon: "icon:people", sort_order: 9, parent_id: nil),
        PCCategory(id: "exp_travel", kind: "expense", name: "旅行", icon: "icon:travel", sort_order: 10, parent_id: nil),
        PCCategory(id: "exp_other", kind: "expense", name: "其他", icon: "icon:other", sort_order: 11, parent_id: nil),

        // 餐饮子分类
        PCCategory(id: "sub_food_meal", kind: "expense", name: "三餐", icon: "icon:meal", sort_order: 1, parent_id: "exp_food"),
        PCCategory(id: "sub_food_fruit", kind: "expense", name: "水果", icon: "icon:fruit", sort_order: 2, parent_id: "exp_food"),
        PCCategory(id: "sub_food_drink", kind: "expense", name: "饮料", icon: "icon:drink", sort_order: 3, parent_id: "exp_food"),
        PCCategory(id: "sub_food_snack", kind: "expense", name: "零食", icon: "icon:snack", sort_order: 4, parent_id: "exp_food"),
        PCCategory(id: "sub_food_veg", kind: "expense", name: "蔬菜", icon: "icon:veg", sort_order: 5, parent_id: "exp_food"),

        // 交通子分类
        PCCategory(id: "sub_tr_ev", kind: "expense", name: "电动车充电", icon: "icon:ev", sort_order: 1, parent_id: "exp_transit"),
        PCCategory(id: "sub_tr_taxi", kind: "expense", name: "打车", icon: "icon:taxi", sort_order: 2, parent_id: "exp_transit"),
        PCCategory(id: "sub_tr_metro", kind: "expense", name: "地铁", icon: "icon:metro", sort_order: 3, parent_id: "exp_transit"),
        PCCategory(id: "sub_tr_bus", kind: "expense", name: "公交", icon: "icon:bus", sort_order: 4, parent_id: "exp_transit"),
        PCCategory(id: "sub_tr_flight", kind: "expense", name: "飞机", icon: "icon:flight", sort_order: 5, parent_id: "exp_transit"),
        PCCategory(id: "sub_tr_train", kind: "expense", name: "火车", icon: "icon:train", sort_order: 6, parent_id: "exp_transit"),
        PCCategory(id: "sub_tr_bike", kind: "expense", name: "共享单车", icon: "icon:bike", sort_order: 7, parent_id: "exp_transit"),

        // 生活子分类
        PCCategory(id: "sub_life_cat", kind: "expense", name: "猫", icon: "icon:cat", sort_order: 1, parent_id: "exp_life"),
        PCCategory(id: "sub_life_fish", kind: "expense", name: "鱼", icon: "icon:fish", sort_order: 2, parent_id: "exp_life"),
        PCCategory(id: "sub_life_digital", kind: "expense", name: "数码", icon: "icon:digital", sort_order: 3, parent_id: "exp_life"),
        PCCategory(id: "sub_life_skin", kind: "expense", name: "护肤", icon: "icon:skin", sort_order: 4, parent_id: "exp_life"),
        PCCategory(id: "sub_life_daily", kind: "expense", name: "日杂", icon: "icon:daily", sort_order: 5, parent_id: "exp_life"),
        PCCategory(id: "sub_life_clothes", kind: "expense", name: "衣服", icon: "icon:clothes", sort_order: 6, parent_id: "exp_life"),
        PCCategory(id: "sub_life_home", kind: "expense", name: "家居", icon: "icon:furniture", sort_order: 7, parent_id: "exp_life"),
        PCCategory(id: "sub_life_pouch", kind: "expense", name: "小荷包", icon: "icon:pouch", sort_order: 8, parent_id: "exp_life"),

        // 住房子分类
        PCCategory(id: "sub_home_rent", kind: "expense", name: "房租", icon: "icon:rent", sort_order: 1, parent_id: "exp_home"),
        PCCategory(id: "sub_home_util", kind: "expense", name: "水电燃气费", icon: "icon:utility", sort_order: 2, parent_id: "exp_home"),
        PCCategory(id: "sub_home_fix", kind: "expense", name: "维修", icon: "icon:fix", sort_order: 3, parent_id: "exp_home"),
        PCCategory(id: "sub_home_prop", kind: "expense", name: "物业费", icon: "icon:property", sort_order: 4, parent_id: "exp_home"),
        PCCategory(id: "sub_home_agent", kind: "expense", name: "中介费", icon: "icon:agent", sort_order: 5, parent_id: "exp_home"),

        // 娱乐子分类
        PCCategory(id: "sub_fun_game", kind: "expense", name: "游戏", icon: "icon:fun", sort_order: 1, parent_id: "exp_fun"),
        PCCategory(id: "sub_fun_toy", kind: "expense", name: "手办盲盒", icon: "icon:toy", sort_order: 2, parent_id: "exp_fun"),
        PCCategory(id: "sub_fun_vip", kind: "expense", name: "会员服务", icon: "icon:vip", sort_order: 3, parent_id: "exp_fun"),
        PCCategory(id: "sub_fun_show", kind: "expense", name: "演出", icon: "icon:show", sort_order: 4, parent_id: "exp_fun"),

        // 通讯子分类
        PCCategory(id: "sub_comm_phone", kind: "expense", name: "话费", icon: "icon:phone", sort_order: 1, parent_id: "exp_comm"),

        // 医疗子分类
        PCCategory(id: "sub_med_drug", kind: "expense", name: "药品", icon: "icon:drug", sort_order: 1, parent_id: "exp_med"),
        PCCategory(id: "sub_med_check", kind: "expense", name: "体检", icon: "icon:checkup", sort_order: 2, parent_id: "exp_med"),
        PCCategory(id: "sub_med_clinic", kind: "expense", name: "门诊", icon: "icon:med", sort_order: 3, parent_id: "exp_med"),
        PCCategory(id: "sub_med_hosp", kind: "expense", name: "住院", icon: "icon:med", sort_order: 4, parent_id: "exp_med"),
        PCCategory(id: "sub_med_vax", kind: "expense", name: "疫苗", icon: "icon:vax", sort_order: 5, parent_id: "exp_med"),
        PCCategory(id: "sub_med_ins", kind: "expense", name: "保险", icon: "icon:shield", sort_order: 6, parent_id: "exp_med"),

        // 办公子分类
        PCCategory(id: "sub_off_ds", kind: "expense", name: "DeepSeek", icon: "icon:ai", sort_order: 1, parent_id: "exp_office"),
        PCCategory(id: "sub_off_gpt", kind: "expense", name: "ChatGPT", icon: "icon:ai", sort_order: 2, parent_id: "exp_office"),

        // 人情子分类
        PCCategory(id: "sub_gift_fam", kind: "expense", name: "家人", icon: "icon:people", sort_order: 1, parent_id: "exp_gift"),
        PCCategory(id: "sub_gift_cash", kind: "expense", name: "礼金", icon: "icon:redpacket", sort_order: 2, parent_id: "exp_gift"),
        PCCategory(id: "sub_gift_item", kind: "expense", name: "礼物", icon: "icon:gift", sort_order: 3, parent_id: "exp_gift"),

        // 收入一级分类 (8)
        PCCategory(id: "inc_salary", kind: "income", name: "工资", icon: "icon:salary", sort_order: 1, parent_id: nil),
        PCCategory(id: "inc_bonus", kind: "income", name: "奖金", icon: "icon:bonus", sort_order: 2, parent_id: nil),
        PCCategory(id: "inc_welfare", kind: "income", name: "福利", icon: "icon:gift", sort_order: 3, parent_id: nil),
        PCCategory(id: "inc_gjj", kind: "income", name: "公积金", icon: "icon:gjj", sort_order: 4, parent_id: nil),
        PCCategory(id: "inc_red", kind: "income", name: "红包", icon: "icon:redpacket", sort_order: 5, parent_id: nil),
        PCCategory(id: "inc_tax", kind: "income", name: "退税", icon: "icon:tax", sort_order: 6, parent_id: nil),
        PCCategory(id: "inc_windfall", kind: "income", name: "意外收入", icon: "icon:windfall", sort_order: 7, parent_id: nil),
        PCCategory(id: "inc_other", kind: "income", name: "其他", icon: "icon:other", sort_order: 8, parent_id: nil)
    ]
}

struct PlannerRow: Codable, Identifiable, Equatable {
    let id: String
    var title: String
    var date: String
    var kind: String // "todo" | "event"
    var time: String
    var done: Bool
    var archived: Bool
    var rev: Int
}

struct PlannerViewResponse: Codable, Equatable {
    let today: String?
    let day: [PlannerRow]?
    let error: String?
}

struct V3BootstrapResponse: Codable {
    let version: String?
    let day: String?
    let weekday: String?
    let personal: PCSnapshot?
    let planner: PlannerViewResponse?
    let widget: InkordSummary?
}

struct V3LoginResponse: Codable {
    let ok: Bool?
    let token: String?
    let user: String?
    let expiresAt: Double?
    let version: String?
    let error: String?
}

struct PersonalOpResponse: Codable {
    let ok: Bool?
    let token: String?
    let iosId: String?
    let done: Bool?
    let synced: Int?
    let snapshot: PCSnapshot?
    let error: String?
}

struct PendingOp: Codable, Identifiable, Equatable {
    let id: String
    let endpoint: String // "personal" | "planner"
    let payload: Data
    let createdAt: Double
}

struct LocalVaultPayload: Codable {
    var user: String
    var snapshot: PCSnapshot
    var plannerDay: [PlannerRow]
    var widget: InkordSummary?
    var queue: [PendingOp]
    var lastSyncedAt: Double?
    var cloudLedgerSyncEnabled: Bool?
}

extension Notification.Name {
    static let inkordLocalVaultDidChange = Notification.Name("com.zhshly01.inkord.localVaultDidChange")
    static let inkordLocalWikiDidChange = Notification.Name("com.zhshly01.inkord.localWikiDidChange")
    static let inkordAgentConfigDidChange = Notification.Name("com.zhshly01.inkord.agentConfigDidChange")
}

// MARK: - Keychain Token Storage

enum KeychainTokenStore {
    private static let service = "com.zhshly01.inkord.auth.v3"
    private static let account = "bearer_token"

    static func save(token: String) {
        let data = Data(token.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var attrs = query
        attrs[kSecValueData as String] = data
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(attrs as CFDictionary, nil)
    }

    static func load() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - Local-First Persistent Vault

enum LocalVaultStore {
    private static var fileURL: URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("inkord-vault-v3.json")
    }

    static func load() -> LocalVaultPayload? {
        guard let url = fileURL,
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(LocalVaultPayload.self, from: data) else {
            return nil
        }
        return decoded
    }

    static func save(_ payload: LocalVaultPayload) {
        guard let url = fileURL,
              let data = try? JSONEncoder().encode(payload) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

// MARK: - Helpers

enum InkordFmt {
    static let shanghaiTZ = TimeZone(identifier: "Asia/Shanghai") ?? .current

    static func todayString(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = shanghaiTZ
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    static func hmString(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = shanghaiTZ
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }

    static func weekdayShort(day: String) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = shanghaiTZ
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: day) else { return "" }
        let wf = DateFormatter()
        wf.locale = Locale(identifier: "zh_CN")
        wf.timeZone = shanghaiTZ
        wf.dateFormat = "EEE"
        return wf.string(from: d)
    }

    static func yuan(_ cents: Int) -> String {
        String(format: "%.2f", Double(cents) / 100.0)
    }

    static func durationText(_ minutes: Int) -> String {
        let m = max(0, minutes)
        let h = m / 60
        let r = m % 60
        if h > 0 {
            return r > 0 ? "\(h)小时\(r)分" : "\(h)小时"
        }
        return "\(r)分钟"
    }

    static func shiftMonth(_ ym: String, by delta: Int) -> String {
        let parts = ym.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2 else { return ym }
        var comps = DateComponents(year: parts[0], month: parts[1], day: 1)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = shanghaiTZ
        guard let base = cal.date(from: comps),
              let next = cal.date(byAdding: .month, value: delta, to: base) else {
            return ym
        }
        let f = DateFormatter()
        f.calendar = cal
        f.timeZone = shanghaiTZ
        f.dateFormat = "yyyy-MM"
        return f.string(from: next)
    }

    static func evalCalculator(_ raw: String) -> Double {
        let cleaned = raw.filter { "0123456789.+-".contains($0) }
        guard !cleaned.isEmpty else { return 0 }
        var total = 0.0
        var current = ""
        for ch in cleaned {
            if (ch == "+" || ch == "-") && !current.isEmpty {
                total += Double(current) ?? 0
                current = String(ch)
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty {
            total += Double(current) ?? 0
        }
        return max(0, (total * 100.0).rounded() / 100.0)
    }
}
