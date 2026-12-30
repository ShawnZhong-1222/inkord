import Foundation
import SwiftUI
import UIKit
import UserNotifications

// MARK: - 1. Parcel SMS Smart Extractor (For iPhone Shortcuts Automation -> Reminders)

struct ParcelParseResult: Equatable {
    let title: String
    let note: String
    let matched: Bool
}

enum ParcelSMSParser {
    /// Extracts Chinese delivery station name + pickup code from raw SMS text.
    /// Example: "【菜鸟驿站】凭3-2-1048到阳光小区南门菜鸟驿站取件..." -> title: "阳光小区南门菜鸟驿站 · 取件码 3-2-1048"
    static func parse(_ rawText: String) -> ParcelParseResult {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ParcelParseResult(title: "", note: "", matched: false) }

        // 1. Extract pickup code
        let codePatterns: [String] = [
            #"(?:取件码|取货码|提货码|提取码|凭码|凭|验证码)[：:\s为是]*([A-Za-z0-9]{1,3}(?:-[A-Za-z0-9]{1,5}){1,3})"#,
            #"(?:取件码|取货码|提货码|提取码|凭码|凭)[：:\s为是]*([A-Za-z]?\d{4,8})"#,
            #"\b(\d{1,2}-\d{1,2}-\d{3,5})\b"#,
            #"\b([A-Za-z]\d{3,6})\b"#
        ]
        var code: String = ""
        for pat in codePatterns {
            if let rx = try? NSRegularExpression(pattern: pat, options: []),
               let m = rx.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
               m.numberOfRanges > 1,
               let r = Range(m.range(at: 1), in: trimmed) {
                code = String(trimmed[r]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !code.isEmpty { break }
            }
        }

        // 2. Extract station / location
        var station: String = ""
        let locPatterns: [String] = [
            #"(?:到|至|在|已到达|已放入)([^\s，。,；;！!？?【】\[\]()（）]{2,20}(?:驿站|菜鸟|丰巢|快递柜|速递易|妈妈驿站|兔喜|代收点|快递点|物业|门卫|北门|南门|东门|西门|店))"#,
            #"【([^】]{2,16})】"#
        ]
        for pat in locPatterns {
            if let rx = try? NSRegularExpression(pattern: pat, options: []),
               let m = rx.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
               m.numberOfRanges > 1,
               let r = Range(m.range(at: 1), in: trimmed) {
                let candidate = String(trimmed[r]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !candidate.isEmpty {
                    station = candidate
                    break
                }
            }
        }

        if !code.isEmpty {
            let prefix = station.isEmpty ? "快递取件" : station
            return ParcelParseResult(
                title: "\(prefix) · 取件码 \(code)",
                note: trimmed,
                matched: true
            )
        }
        return ParcelParseResult(title: String(trimmed.prefix(80)), note: trimmed.count > 80 ? trimmed : "", matched: false)
    }
}

// MARK: - 2. Local Push Notification Scheduler (Replaces Apple Reminders Alarm)

enum LocalNotificationScheduler {
    static func scheduleReminder(id: String, title: String, listName: String, fireDate: Date) {
        guard fireDate.timeIntervalSinceNow > 5 else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = listName.isEmpty ? "墨序提醒" : "墨序 · \(listName)"
            content.body = title
            content.sound = .default

            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let req = UNNotificationRequest(identifier: "inkord.rem.\(id)", content: content, trigger: trigger)
            center.add(req, withCompletionHandler: nil)
        }
    }

    static func cancelReminder(id: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["inkord.rem.\(id)"])
    }
}

// MARK: - 3. AI Context Window Budget & Token Estimator

struct ContextUsageSnapshot: Equatable {
    let usedTokens: Int
    let maxTokens: Int
    let isMeasured: Bool

    var ratio: Double {
        guard maxTokens > 0 else { return 0 }
        return min(1.0, Double(usedTokens) / Double(maxTokens))
    }

    var percentInt: Int {
        Int((ratio * 100.0).rounded())
    }

    var shortLabel: String {
        "\(Self.fmtK(usedTokens))/\(Self.fmtK(maxTokens)) · \(percentInt)%"
    }

    var tintColor: Color {
        if ratio >= 0.85 { return .red }
        if ratio >= 0.70 { return .orange }
        return .secondary
    }

    static func fmtK(_ n: Int) -> String {
        if n >= 1_000_000 { return String(format: "%.1fM", Double(n) / 1_000_000.0) }
        if n >= 1_000 { return String(format: "%.1fk", Double(n) / 1_000.0) }
        return "\(n)"
    }
}

enum ContextWindowBudget {
    static func maxTokens(for model: String, provider: AgentProviderMode) -> Int {
        let m = model.lowercased()
        if m.contains("gemini-2.5") || m.contains("gemini-2.0") || m.contains("gemini-1.5") { return 1_000_000 }
        if m.contains("gpt-4.1") || m.contains("gpt-5") { return 400_000 }
        if m.contains("claude") { return 200_000 }
        if m.contains("deepseek") { return 128_000 }
        if m.contains("qwen") || m.contains("kimi") { return 128_000 }
        switch provider {
        case .geminiOpenAI: return 1_000_000
        case .deepseekDirect: return 128_000
        case .customOpenAI: return 128_000
        }
    }

    static func estimateTokens(text: String) -> Int {
        guard !text.isEmpty else { return 0 }
        var cjk = 0
        var other = 0
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) || (0x3000...0x303F).contains(v) || (0xFF00...0xFFEF).contains(v) {
                cjk += 1
            } else {
                other += 1
            }
        }
        return max(1, Int(Double(cjk) * 0.72 + Double(other) * 0.28))
    }

    static func estimateConversation(
        systemPrompt: String,
        compactedSummary: String?,
        activeMessages: [AgentChatMessage],
        measuredPromptTokens: Int?,
        model: String,
        provider: AgentProviderMode
    ) -> ContextUsageSnapshot {
        let limit = maxTokens(for: model, provider: provider)
        var est = estimateTokens(text: systemPrompt) + 600 // tools schema overhead
        if let sum = compactedSummary, !sum.isEmpty {
            est += estimateTokens(text: sum) + 40
        }
        for m in activeMessages {
            est += estimateTokens(text: m.text) + 12
            if let r = m.reasoning, !r.isEmpty {
                est += min(400, estimateTokens(text: r) / 4)
            }
            for tr in m.toolTraces {
                est += estimateTokens(text: tr.resultSummary) + 20
            }
        }
        if let measured = measuredPromptTokens, measured > 0 {
            return ContextUsageSnapshot(usedTokens: max(measured, est), maxTokens: limit, isMeasured: measured >= est)
        }
        return ContextUsageSnapshot(usedTokens: est, maxTokens: limit, isMeasured: false)
    }
}

// MARK: - 4. AI Long-Term Memory Store (Persisted Locally, Auto-Injected)

struct AgentMemoryItem: Codable, Identifiable, Equatable {
    let id: String
    var category: String // 偏好 | 记账 | 饮食 | 习惯 | 备忘
    var content: String
    var updatedAt: Int64

    init(
        id: String = "mem_\(UUID().uuidString.prefix(8).lowercased())",
        category: String = "偏好",
        content: String,
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.id = id
        self.category = category
        self.content = content
        self.updatedAt = updatedAt
    }
}

@MainActor
final class AgentMemoryStore: ObservableObject {
    static let shared = AgentMemoryStore()

    @Published var items: [AgentMemoryItem] = []

    private var fileURL: URL? {
        if let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: InkordConfig.resolvedGroupID) {
            return group.appendingPathComponent("inkord-agent-memories.json")
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Inkord/inkord-agent-memories.json")
    }

    init() {
        load()
    }

    func load() {
        guard let url = fileURL,
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([AgentMemoryItem].self, from: data) else {
            return
        }
        items = decoded.sorted { $0.updatedAt > $1.updatedAt }
    }

    private func save() {
        guard let url = fileURL else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: url, options: .atomic)
        }
    }

    @discardableResult
    func upsert(category: String = "偏好", content: String) -> AgentMemoryItem? {
        let clean = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        let cleanCat = category.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "偏好" : category.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        if let idx = items.firstIndex(where: { $0.content.lowercased() == clean.lowercased() }) {
            items[idx].category = cleanCat
            items[idx].updatedAt = now
            let existing = items[idx]
            save()
            return existing
        }
        let item = AgentMemoryItem(category: cleanCat, content: clean, updatedAt: now)
        items.insert(item, at: 0)
        if items.count > 60 { items = Array(items.prefix(60)) }
        save()
        return item
    }

    func delete(id: String) {
        items.removeAll { $0.id == id }
        save()
    }

    func deleteMatching(keyword: String) -> Int {
        let q = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return 0 }
        let before = items.count
        items.removeAll { $0.id == keyword || $0.content.lowercased().contains(q) }
        if items.count != before { save() }
        return before - items.count
    }

    func promptInjectionBlock() -> String {
        guard !items.isEmpty else { return "" }
        let lines = items.prefix(25).map { "- [\($0.category)] \($0.content)" }.joined(separator: "\n")
        return "\n【用户长期记忆（跨对话生效）】\n\(lines)"
    }
}

// MARK: - 5. Kitchen Shopping List Builder, Standard Recipe Template & Image Processor

enum KitchenRecipeTemplate {
    static let standardMarkdown: String = """
    ## 基本信息
    - 分类：家常菜 / 炒菜
    - 份量：1~2 人份
    - 耗时：约 15 分钟

    ## 食材
    | 食材 | 用量 | 备注 |
    | --- | --- | --- |
    | 主料 | 适量 | 洗净切配 |
    | 辅料 | 适量 | 备用 |

    ## 调味料
    | 调味料 | 用量 | 备注 |
    | --- | --- | --- |
    | 生抽 | 1 勺 | 提鲜调味 |
    | 盐 | 适量 | 出锅前调味 |
    | 食用油 | 适量 | 炒制用 |

    ## 制作步骤
    1. **准备食材：** 主料与辅料洗净切配备用。
    2. **炒香配料：** 起锅热油，下入蒜片/配料炒出香味。
    3. **烹制主料：** 下入主料翻炒至熟透，按顺序加入调味料。
    4. **收汁出锅：** 翻炒均匀后盛出装盘。

    ## 关键技巧
    - 火候与调味关键点写在这里。
    """

    static let promptRuleBlock: String = """
    【墨序小厨房通用食谱模版（写/改食谱时必须严格遵循）】
    1. `ingredients` 参数只放主辅食材（顿号分隔，如 `土豆2个、尖椒3根、猪肉末200g、大蒜3瓣`），方便一键生成买菜清单；调味料放在 `recipe` 表格中。
    2. `recipe` 参数必须严格按以下 5 个固定二级标题与表格格式输出，不可随意更改结构或漏掉模块：
    ## 基本信息
    - 分类：<主分类 / 细分>
    - 份量：<如 1~2 人份>
    - 耗时：<如 约 15 分钟>

    ## 食材
    | 食材 | 用量 | 备注 |
    | --- | --- | --- |
    | 食材名 | 用量 | 处理方式 |

    ## 调味料
    | 调味料 | 用量 | 备注 |
    | --- | --- | --- |
    | 调味料名 | 用量 | 用途 |

    ## 制作步骤
    1. **步骤小标题：** 具体做法说明。
    2. **步骤小标题：** 具体做法说明。

    ## 关键技巧
    - 核心火候/调味/避坑要点。
    """
}

enum KitchenImageProcessor {
    static func inspect(_ data: Data) -> (width: Int, height: Int, sizeKB: Double, orientation: String)? {
        guard let img = UIImage(data: data) else { return nil }
        let w = Int(img.size.width * img.scale)
        let h = Int(img.size.height * img.scale)
        let kb = Double(data.count) / 1024.0
        let orient: String
        if abs(w - h) <= max(w, h) / 12 { orient = "方形" }
        else if w > h { orient = "横图" }
        else { orient = "竖图" }
        return (w, h, kb, orient)
    }

    /// Compress raw image bytes into a clean 480px JPEG Base64 suitable for Kitchen dish covers (optional center square crop).
    static func compressForDishCover(_ data: Data, cropSquare: Bool = false, maxSide: CGFloat = 480, quality: CGFloat = 0.78) -> String? {
        guard let rawImg = UIImage(data: data) else { return nil }
        var sourceImg = rawImg
        if cropSquare {
            let side = min(rawImg.size.width, rawImg.size.height)
            let origin = CGPoint(
                x: (rawImg.size.width - side) / 2.0,
                y: (rawImg.size.height - side) / 2.0
            )
            let fmt = UIGraphicsImageRendererFormat()
            fmt.scale = 1.0
            sourceImg = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: fmt).image { _ in
                rawImg.draw(at: CGPoint(x: -origin.x, y: -origin.y))
            }
        }
        let scale = min(1.0, maxSide / max(sourceImg.size.width, sourceImg.size.height))
        let sz = CGSize(width: max(1, sourceImg.size.width * scale), height: max(1, sourceImg.size.height * scale))
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        let rendered = UIGraphicsImageRenderer(size: sz, format: fmt).image { _ in
            sourceImg.draw(in: CGRect(origin: .zero, size: sz))
        }
        return rendered.jpegData(compressionQuality: quality)?.base64EncodedString()
    }

    /// Compress raw image bytes into a crisp <=1440px JPEG for Wiki image storage.
    static func compressForWiki(_ data: Data, maxSide: CGFloat = 1440, quality: CGFloat = 0.82) -> Data? {
        guard let img = UIImage(data: data) else { return nil }
        let scale = min(1.0, maxSide / max(img.size.width, img.size.height))
        let sz = CGSize(width: max(1, img.size.width * scale), height: max(1, img.size.height * scale))
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        let rendered = UIGraphicsImageRenderer(size: sz, format: fmt).image { _ in
            img.draw(in: CGRect(origin: .zero, size: sz))
        }
        return rendered.jpegData(compressionQuality: quality)
    }
}

enum KitchenShoppingListBuilder {
    static func buildGroceryItems(from dishes: [LocalKitchenDish]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        let seps = CharacterSet(charactersIn: "、，,;；\n")
        for dish in dishes {
            let parts = dish.ingredients.components(separatedBy: seps)
            for raw in parts {
                let item = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !item.isEmpty else { continue }
                let key = item.lowercased()
                if !seen.contains(key) {
                    seen.insert(key)
                    result.append(item)
                }
            }
        }
        return result
    }
}

// MARK: - 6. Dish Vector Art Cover, Lightbox & Camera Picker

struct DishArtCoverView: View {
    let dish: LocalKitchenDish
    var size: CGFloat = 58
    var cornerRadius: CGFloat = 12

    private var style: (colors: [Color], symbol: String) {
        switch dish.category {
        case "荤菜":
            return ([Color(red: 0.90, green: 0.36, blue: 0.22), Color(red: 0.68, green: 0.18, blue: 0.14)], "flame.fill")
        case "素菜":
            return ([Color(red: 0.22, green: 0.68, blue: 0.42), Color(red: 0.12, green: 0.48, blue: 0.30)], "leaf.fill")
        case "汤羹":
            return ([Color(red: 0.94, green: 0.64, blue: 0.20), Color(red: 0.78, green: 0.42, blue: 0.12)], "cup.and.saucer.fill")
        case "主食":
            return ([Color(red: 0.84, green: 0.56, blue: 0.24), Color(red: 0.62, green: 0.36, blue: 0.14)], "takeoutbag.and.cup.and.straw.fill")
        case "甜品饮品":
            return ([Color(red: 0.86, green: 0.38, blue: 0.58), Color(red: 0.62, green: 0.20, blue: 0.44)], "birthday.cake.fill")
        case "夜宵":
            return ([Color(red: 0.34, green: 0.38, blue: 0.68), Color(red: 0.18, green: 0.20, blue: 0.42)], "moon.stars.fill")
        default:
            return ([Color(red: 0.92, green: 0.48, blue: 0.20), Color(red: 0.74, green: 0.28, blue: 0.12)], "frying.pan.fill")
        }
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: style.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(spacing: 2) {
                Image(systemName: style.symbol)
                    .font(.system(size: size * 0.34, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.95))
                if size >= 52 {
                    Text(String(dish.name.prefix(2)))
                        .font(.system(size: max(9, size * 0.17), weight: .bold))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(1)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

struct DishPhotoLightboxView: View {
    let dish: LocalKitchenDish
    let onReplacePhoto: () -> Void
    let onTakePhoto: () -> Void
    var onEditDish: () -> Void = {}
    var onAddToCart: () -> Void = {}
    var onAddGroceries: () -> Void = {}
    @Environment(\.dismiss) private var dismiss

    private var ingredientItems: [String] {
        KitchenShoppingListBuilder.buildGroceryItems(from: [dish])
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    // Hero Photo / Vector Art Cover + Quick Photo Actions
                    VStack(spacing: 10) {
                        if let b64 = dish.imageBase64, let data = Data(base64Encoded: b64), let img = UIImage(data: data) {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity)
                                .frame(maxHeight: 280)
                                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        } else {
                            DishArtCoverView(dish: dish, size: 170, cornerRadius: 24)
                            Text("暂未上传实拍成品图，可直接拍照或从相册选图")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        HStack(spacing: 10) {
                            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                                Button {
                                    dismiss()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { onTakePhoto() }
                                } label: {
                                    Label("现场拍照", systemImage: "camera.fill")
                                        .font(.caption.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                                .tint(.primary)
                            }

                            Button {
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { onReplacePhoto() }
                            } label: {
                                Label(dish.imageBase64 == nil ? "相册选图" : "更换封面图", systemImage: "photo.on.rectangle")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .tint(.primary)
                        }
                    }
                    .padding(14)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    // Title + Quick Actions Bar
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .center, spacing: 8) {
                            Text(dish.name)
                                .font(.title2.bold())
                            Text(dish.category)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3)
                                .background(Color.primary.opacity(0.08), in: Capsule())
                            if dish.favorite {
                                Image(systemName: "heart.fill")
                                    .font(.caption)
                                    .foregroundStyle(.pink)
                            }
                            Spacer()
                        }

                        HStack(spacing: 8) {
                            Button {
                                onAddToCart()
                                dismiss()
                            } label: {
                                Label("加入点菜", systemImage: "plus.circle.fill")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(InkPrimaryButtonStyle(compact: true))

                            Button {
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { onEditDish() }
                            } label: {
                                Label("编辑食谱", systemImage: "pencil")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .tint(.primary)
                        }
                    }
                    .padding(14)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    // Section 1: Required Ingredients
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label("所需食材", systemImage: "basket.fill")
                                .font(.headline)
                            Spacer()
                            if !ingredientItems.isEmpty {
                                Button {
                                    onAddGroceries()
                                } label: {
                                    Label("加入买菜清单", systemImage: "cart.badge.plus")
                                        .font(.caption.weight(.semibold))
                                }
                                .buttonStyle(.bordered)
                                .tint(.primary)
                            }
                        }

                        if ingredientItems.isEmpty {
                            Text("暂未填写所需食材，可点上方「编辑食谱」手动补充，或直接让「墨序 AI」帮你补全。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 7)], alignment: .leading, spacing: 7) {
                                ForEach(ingredientItems, id: \.self) { item in
                                    Text(item)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    // Section 2: Complete Step-by-Step Recipe
                    VStack(alignment: .leading, spacing: 10) {
                        Label("完整食谱与做法", systemImage: "book.pages.fill")
                            .font(.headline)

                        let cleanNotes = dish.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                        if cleanNotes.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("这道菜还没有记录完整食谱步骤。")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Text("你可以点上方「编辑食谱」填写，或在「AI」页直接说：帮我把「\(dish.name)」的完整食谱写进小厨房。")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                        } else {
                            AgentMarkdownView(text: cleanNotes)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(dish.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

struct CameraImagePicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraImagePicker
        init(parent: CameraImagePicker) { self.parent = parent }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage {
                parent.onImage(img)
            }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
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
                Picker("分类", selection: $newCategory) {
                    ForEach(categories, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.segmented)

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
                                .background(Color.primary.opacity(0.08), in: Capsule())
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
        .listStyle(.insetGrouped)
        .navigationTitle("AI 长期记忆")
        .navigationBarTitleDisplayMode(.inline)
    }
}
