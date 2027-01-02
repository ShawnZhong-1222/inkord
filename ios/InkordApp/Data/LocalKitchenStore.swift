import Combine
import Foundation
import SwiftUI

// MARK: - Local-First Kitchen Models (Offline Capable + Family LWW Sync Ready)

struct LocalKitchenDish: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var category: String
    var ingredients: String
    var notes: String
    var favorite: Bool
    var imageBase64: String?
    var updatedAt: Int64

    init(
        id: String = "dish_\(UUID().uuidString.prefix(10).lowercased())",
        name: String,
        category: String = "家常菜",
        ingredients: String = "",
        notes: String = "",
        favorite: Bool = false,
        imageBase64: String? = nil,
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.ingredients = ingredients
        self.notes = notes
        self.favorite = favorite
        self.imageBase64 = imageBase64
        self.updatedAt = updatedAt
    }
}

struct LocalKitchenOrderItem: Codable, Identifiable, Equatable {
    var id: String { dishId + "::" + name }
    var dishId: String
    var name: String
    var qty: Int
}

enum KitchenOrderStatus: String, CaseIterable, Identifiable {
    case pending = "pending"
    case accepted = "accepted"
    case cooking = "cooking"
    case ready = "ready"
    case done = "done"
    case cancelled = "cancelled"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .pending: return "等待接单"
        case .accepted: return "已接单"
        case .cooking: return "制作中"
        case .ready: return "开饭啦"
        case .done: return "已完成"
        case .cancelled: return "已取消"
        }
    }

    var nextStatus: KitchenOrderStatus? {
        switch self {
        case .pending: return .accepted
        case .accepted: return .cooking
        case .cooking: return .ready
        case .ready: return .done
        case .done, .cancelled: return nil
        }
    }

    var nextActionLabel: String? {
        switch self {
        case .pending: return "接单"
        case .accepted: return "开始做饭"
        case .cooking: return "喊开饭"
        case .ready: return "标记完成"
        case .done, .cancelled: return nil
        }
    }

    var badgeColor: Color {
        switch self {
        case .pending: return .orange
        case .accepted: return .blue
        case .cooking: return .purple
        case .ready: return .green
        case .done: return .secondary
        case .cancelled: return .red
        }
    }
}

struct LocalKitchenOrder: Codable, Identifiable, Equatable {
    var id: String
    var day: String
    var meal: String // 早餐 | 午餐 | 晚餐 | 夜宵
    var status: String
    var items: [LocalKitchenOrderItem]
    var note: String
    var orderedBy: String
    var chefReply: String
    var rating: Int
    var createdAt: Int64
    var updatedAt: Int64

    var statusEnum: KitchenOrderStatus {
        KitchenOrderStatus(rawValue: status) ?? .pending
    }

    init(
        id: String = "ord_\(UUID().uuidString.prefix(10).lowercased())",
        day: String = InkordFmt.todayString(),
        meal: String = "晚餐",
        status: String = "pending",
        items: [LocalKitchenOrderItem],
        note: String = "",
        orderedBy: String = "我",
        chefReply: String = "",
        rating: Int = 0,
        createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.id = id
        self.day = day
        self.meal = meal
        self.status = status
        self.items = items
        self.note = note
        self.orderedBy = orderedBy
        self.chefReply = chefReply
        self.rating = rating
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

struct LocalKitchenWish: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var note: String
    var author: String
    var done: Bool
    var createdAt: Int64
    var updatedAt: Int64

    init(
        id: String = "wish_\(UUID().uuidString.prefix(10).lowercased())",
        title: String,
        note: String = "",
        author: String = "我",
        done: Bool = false,
        createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.id = id
        self.title = title
        self.note = note
        self.author = author
        self.done = done
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

struct LocalKitchenPayload: Codable, Equatable {
    var dishes: [LocalKitchenDish]
    var orders: [LocalKitchenOrder]
    var wishes: [LocalKitchenWish]
    var deletedDishIds: [String]
    var deletedOrderIds: [String]
    var deletedWishIds: [String]

    static func defaultSeeded() -> LocalKitchenPayload {
        let now: Int64 = 0
        return LocalKitchenPayload(
            dishes: [
                LocalKitchenDish(id: "seed_dish_1", name: "番茄炒蛋", category: "家常菜", ingredients: "番茄2个、鸡蛋3个、葱花、盐、少许白糖", notes: "先炒蛋盛出，番茄炒出汁再回锅", favorite: true, updatedAt: now),
                LocalKitchenDish(id: "seed_dish_2", name: "红烧排骨", category: "荤菜", ingredients: "猪肋排500g、冰糖、生抽、老抽、姜片、八角", notes: "焯水后炒糖色，小火焖40分钟收汁", favorite: true, updatedAt: now),
                LocalKitchenDish(id: "seed_dish_3", name: "蒜蓉西兰花", category: "素菜", ingredients: "西兰花1颗、大蒜5瓣、蚝油、盐", notes: "焯水1分钟捞出，蒜末爆香快炒", favorite: false, updatedAt: now),
                LocalKitchenDish(id: "seed_dish_4", name: "红三剁", category: "家常菜", ingredients: "猪肉末、番茄、红美人椒、蒜末、生抽", notes: "云南经典下饭菜，酸辣开胃", favorite: true, updatedAt: now),
                LocalKitchenDish(id: "seed_dish_5", name: "紫菜蛋花汤", category: "汤羹", ingredients: "紫菜、鸡蛋1个、虾皮、香油、葱花", notes: "水开淋蛋液，出锅滴香油", favorite: false, updatedAt: now),
                LocalKitchenDish(id: "seed_dish_6", name: "扬州蛋炒饭", category: "主食", ingredients: "隔夜米饭、鸡蛋、火腿丁、胡萝卜、青豆", notes: "大火快炒粒粒分明", favorite: false, updatedAt: now)
            ],
            orders: [],
            wishes: [],
            deletedDishIds: [],
            deletedOrderIds: [],
            deletedWishIds: []
        )
    }
}

extension LocalKitchenPayload {
    private enum CodingKeys: String, CodingKey { case dishes, orders, wishes, deletedDishIds, deletedOrderIds, deletedWishIds }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dishes = try c.decode([LocalKitchenDish].self, forKey: .dishes)
        orders = try c.decodeIfPresent([LocalKitchenOrder].self, forKey: .orders) ?? []
        wishes = try c.decodeIfPresent([LocalKitchenWish].self, forKey: .wishes) ?? []
        deletedDishIds = try c.decodeIfPresent([String].self, forKey: .deletedDishIds) ?? []
        deletedOrderIds = try c.decodeIfPresent([String].self, forKey: .deletedOrderIds) ?? []
        deletedWishIds = try c.decodeIfPresent([String].self, forKey: .deletedWishIds) ?? []
    }
}

// MARK: - Local Kitchen Store (100% Offline First + Family Sync Capable)

@MainActor
final class LocalKitchenStore: ObservableObject {
    static let defaultCategories = ["家常菜", "荤菜", "素菜", "汤羹", "主食", "甜品饮品", "夜宵"]
    static let mealSlots = ["早餐", "午餐", "晚餐", "夜宵"]

    @Published var dishes: [LocalKitchenDish] = []
    @Published var orders: [LocalKitchenOrder] = []
    @Published var wishes: [LocalKitchenWish] = []
    @Published var deletedDishIds: [String] = []
    @Published var deletedOrderIds: [String] = []
    @Published var deletedWishIds: [String] = []

    let fileURL: URL
    @Published private(set) var storageIssue = false

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.fileURL = docs.appendingPathComponent("inkord-kitchen-v5.json")
        }
        load()
    }

    var categories: [String] {
        var list = Self.defaultCategories
        for d in dishes where !d.category.isEmpty && !list.contains(d.category) {
            list.append(d.category)
        }
        return list
    }

    var todayOrders: [LocalKitchenOrder] {
        let today = InkordFmt.todayString()
        return orders.filter { $0.day == today && $0.status != "cancelled" }
            .sorted { $0.createdAt > $1.createdAt }
    }

    func load() {
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(LocalKitchenPayload.self, from: data) {
            self.dishes = decoded.dishes
            self.orders = decoded.orders
            self.wishes = decoded.wishes
            self.deletedDishIds = decoded.deletedDishIds
            self.deletedOrderIds = decoded.deletedOrderIds
            self.deletedWishIds = decoded.deletedWishIds
            return
        }
        if FileManager.default.fileExists(atPath: fileURL.path) {
            // An unreadable existing file is not a fresh install. Never overwrite
            // it with demo recipes. A shared-server read can recover the menu.
            storageIssue = true
            return
        }
        let seeded = LocalKitchenPayload.defaultSeeded()
        self.dishes = seeded.dishes
        self.orders = seeded.orders
        self.wishes = seeded.wishes
        self.deletedDishIds = []
        self.deletedOrderIds = []
        self.deletedWishIds = []
        save()
    }

    func save() {
        guard !storageIssue else { return }
        let payload = currentPayload()
        guard let data = try? JSONEncoder().encode(payload) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }

    func currentPayload() -> LocalKitchenPayload {
        LocalKitchenPayload(
            dishes: dishes,
            orders: orders,
            wishes: wishes,
            deletedDishIds: deletedDishIds,
            deletedOrderIds: deletedOrderIds,
            deletedWishIds: deletedWishIds
        )
    }

    // MARK: - Dish CRUD

    @discardableResult
    func upsertDish(
        id: String? = nil,
        name: String,
        category: String,
        ingredients: String,
        notes: String,
        favorite: Bool = false,
        imageBase64: String? = nil
    ) -> LocalKitchenDish? {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return nil }
        let cleanCat = category.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "家常菜" : category.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = Int64(Date().timeIntervalSince1970 * 1000)

        if let id, let idx = dishes.firstIndex(where: { $0.id == id }) {
            dishes[idx].name = cleanName
            dishes[idx].category = cleanCat
            dishes[idx].ingredients = ingredients.trimmingCharacters(in: .whitespacesAndNewlines)
            dishes[idx].notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            dishes[idx].favorite = favorite
            if let imageBase64 { dishes[idx].imageBase64 = imageBase64 }
            dishes[idx].updatedAt = now
            save()
            return dishes[idx]
        } else {
            let dish = LocalKitchenDish(
                name: cleanName,
                category: cleanCat,
                ingredients: ingredients.trimmingCharacters(in: .whitespacesAndNewlines),
                notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
                favorite: favorite,
                imageBase64: imageBase64,
                updatedAt: now
            )
            dishes.insert(dish, at: 0)
            save()
            return dish
        }
    }

    func toggleFavorite(dishId: String) {
        guard let idx = dishes.firstIndex(where: { $0.id == dishId }) else { return }
        dishes[idx].favorite.toggle()
        dishes[idx].updatedAt = Int64(Date().timeIntervalSince1970 * 1000)
        save()
    }

    func deleteDish(id: String) {
        dishes.removeAll { $0.id == id }
        if !deletedDishIds.contains(id) { deletedDishIds.append(id) }
        save()
    }

    func randomDish(category: String = "全部") -> LocalKitchenDish? {
        let pool = category == "全部" ? dishes : dishes.filter { $0.category == category }
        return pool.randomElement()
    }

    // MARK: - Order CRUD

    @discardableResult
    func placeOrder(
        day: String = InkordFmt.todayString(),
        meal: String,
        items: [LocalKitchenOrderItem],
        note: String = "",
        orderedBy: String = "我"
    ) -> LocalKitchenOrder? {
        guard !items.isEmpty else { return nil }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let order = LocalKitchenOrder(
            day: day,
            meal: meal,
            status: KitchenOrderStatus.pending.rawValue,
            items: items,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            orderedBy: orderedBy.isEmpty ? "我" : orderedBy,
            createdAt: now,
            updatedAt: now
        )
        orders.insert(order, at: 0)
        save()
        let firstDish = items.first?.name ?? "餐单"
        PixelStudioEventBus.emit(["type": "user_action_echo", "zone": "kitchen", "label": "🍲 已点：\(firstDish.prefix(8))"])
        return order
    }

    func updateOrderStatus(id: String, to status: KitchenOrderStatus) {
        guard let idx = orders.firstIndex(where: { $0.id == id }) else { return }
        orders[idx].status = status.rawValue
        orders[idx].updatedAt = Int64(Date().timeIntervalSince1970 * 1000)
        save()
    }

    func updateOrderFeedback(id: String, reply: String, rating: Int) {
        guard let idx = orders.firstIndex(where: { $0.id == id }) else { return }
        orders[idx].chefReply = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        orders[idx].rating = max(0, min(5, rating))
        orders[idx].updatedAt = Int64(Date().timeIntervalSince1970 * 1000)
        save()
    }

    func deleteOrder(id: String) {
        orders.removeAll { $0.id == id }
        if !deletedOrderIds.contains(id) { deletedOrderIds.append(id) }
        save()
    }

    // MARK: - Wish CRUD

    @discardableResult
    func addWish(title: String, note: String = "", author: String = "我") -> LocalKitchenWish? {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let w = LocalKitchenWish(
            title: clean,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            author: author.isEmpty ? "我" : author,
            createdAt: now,
            updatedAt: now
        )
        wishes.insert(w, at: 0)
        save()
        return w
    }

    func toggleWish(id: String) {
        guard let idx = wishes.firstIndex(where: { $0.id == id }) else { return }
        wishes[idx].done.toggle()
        wishes[idx].updatedAt = Int64(Date().timeIntervalSince1970 * 1000)
        save()
    }

    func deleteWish(id: String) {
        wishes.removeAll { $0.id == id }
        if !deletedWishIds.contains(id) { deletedWishIds.append(id) }
        save()
    }

    // MARK: - LWW Family / Cloud Merge

    // Preserve the local recipe list before replacing it with the owner's published list.
    // No personal recipes are uploaded by this backup.
    private func preserveRecipeRecoveryCopy() -> Bool {
        do {
            let directory = fileURL.deletingLastPathComponent().appendingPathComponent("kitchen-recovery", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let dest = directory.appendingPathComponent(UUID().uuidString + ".json")
            if FileManager.default.fileExists(atPath: fileURL.path) {
                try FileManager.default.copyItem(at: fileURL, to: dest)
            } else {
                try JSONEncoder().encode(currentPayload()).write(to: dest, options: .atomic)
            }
            return true
        } catch { return false }
    }

    @discardableResult
    func applySyncedPayload(_ remote: LocalKitchenPayload, authoritativeRecipes: Bool = false, preserveLocalRecipes: Bool = false) -> Bool {
        let replacing = authoritativeRecipes && !preserveLocalRecipes
        let nextDishes = remote.dishes.sorted { $0.updatedAt > $1.updatedAt }
        if replacing && (dishes != nextDishes || Set(deletedDishIds) != Set(remote.deletedDishIds) || storageIssue) {
            guard preserveRecipeRecoveryCopy() else { return false }
            storageIssue = false
        }
        let delD = replacing ? Set(remote.deletedDishIds) : Set(deletedDishIds).union(remote.deletedDishIds)
        let delO = Set(deletedOrderIds).union(remote.deletedOrderIds)
        let delW = Set(deletedWishIds).union(remote.deletedWishIds)

        if !preserveLocalRecipes {
            self.dishes = replacing ? nextDishes.filter { !delD.contains($0.id) }
                : mergeByTimestamp(local: dishes, remote: remote.dishes, deleted: delD, id: \.id, ts: \.updatedAt)
                    .sorted { $0.updatedAt > $1.updatedAt }
        }
        self.orders = mergeByTimestamp(local: orders, remote: remote.orders, deleted: delO, id: \.id, ts: \.updatedAt)
            .sorted { $0.createdAt > $1.createdAt }
        self.wishes = mergeByTimestamp(local: wishes, remote: remote.wishes, deleted: delW, id: \.id, ts: \.updatedAt)
            .sorted { $0.createdAt > $1.createdAt }

        if !preserveLocalRecipes { self.deletedDishIds = Array(delD.sorted().prefix(300)) }
        self.deletedOrderIds = Array(delO.prefix(300))
        self.deletedWishIds = Array(delW.prefix(300))
        save()
        return !storageIssue
    }

    private func mergeByTimestamp<T>(
        local: [T],
        remote: [T],
        deleted: Set<String>,
        id: KeyPath<T, String>,
        ts: KeyPath<T, Int64>
    ) -> [T] {
        var map: [String: T] = [:]
        for item in local {
            let k = item[keyPath: id]
            if !deleted.contains(k) { map[k] = item }
        }
        for item in remote {
            let k = item[keyPath: id]
            if deleted.contains(k) { continue }
            if let existing = map[k] {
                if item[keyPath: ts] >= existing[keyPath: ts] {
                    map[k] = item
                }
            } else {
                map[k] = item
            }
        }
        return Array(map.values)
    }

    /// Feeds Today view & iPhone Home Screen Kitchen Widget completely offline.
    func todayWidgetSummary() -> InkordSummary.KitchenSummary {
        let meals = todayOrders.prefix(4).map { order in
            InkordSummary.MealEntry(
                meal: order.meal,
                status: order.statusEnum.label,
                attention: order.statusEnum == .pending || order.statusEnum == .ready,
                decide: false,
                dishes: order.items.map { InkordSummary.DishItem(name: $0.name, qty: $0.qty) }
            )
        }
        return InkordSummary.KitchenSummary(available: true, meals: meals)
    }
}
