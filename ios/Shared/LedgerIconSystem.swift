import SwiftUI

// MARK: - Custom Hand-Drawn Vector Shapes for Inkord Ledger (Zero Raw Emojis)

private struct BowlChopsticksShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var p = Path()
        // Chopsticks
        p.move(to: CGPoint(x: w * 0.28, y: h * 0.14))
        p.addLine(to: CGPoint(x: w * 0.78, y: h * 0.36))
        p.move(to: CGPoint(x: w * 0.22, y: h * 0.28))
        p.addLine(to: CGPoint(x: w * 0.78, y: h * 0.42))
        // Bowl rim + rounded body
        p.move(to: CGPoint(x: w * 0.14, y: h * 0.50))
        p.addLine(to: CGPoint(x: w * 0.86, y: h * 0.50))
        p.addQuadCurve(to: CGPoint(x: w * 0.50, y: h * 0.86), control: CGPoint(x: w * 0.84, y: h * 0.86))
        p.addQuadCurve(to: CGPoint(x: w * 0.14, y: h * 0.50), control: CGPoint(x: w * 0.16, y: h * 0.86))
        // Bowl foot
        p.move(to: CGPoint(x: w * 0.36, y: h * 0.88))
        p.addLine(to: CGPoint(x: w * 0.64, y: h * 0.88))
        return p
    }
}

private struct BobaCupShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var p = Path()
        // Straw
        p.move(to: CGPoint(x: w * 0.56, y: h * 0.08))
        p.addLine(to: CGPoint(x: w * 0.48, y: h * 0.32))
        // Lid
        p.move(to: CGPoint(x: w * 0.20, y: h * 0.32))
        p.addLine(to: CGPoint(x: w * 0.80, y: h * 0.32))
        // Cup trapezoid
        p.move(to: CGPoint(x: w * 0.26, y: h * 0.32))
        p.addLine(to: CGPoint(x: w * 0.34, y: h * 0.88))
        p.addLine(to: CGPoint(x: w * 0.66, y: h * 0.88))
        p.addLine(to: CGPoint(x: w * 0.74, y: h * 0.32))
        // Tapioca pearls
        for (cx, cy) in [(0.42, 0.76), (0.52, 0.78), (0.59, 0.72)] {
            p.addEllipse(in: CGRect(x: w * cx - w * 0.035, y: h * cy - h * 0.035, width: w * 0.07, height: h * 0.07))
        }
        return p
    }
}

private struct WatermelonShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var p = Path()
        p.move(to: CGPoint(x: w * 0.14, y: h * 0.38))
        p.addLine(to: CGPoint(x: w * 0.86, y: h * 0.38))
        p.addArc(center: CGPoint(x: w * 0.50, y: h * 0.38), radius: w * 0.36, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
        p.closeSubpath()
        // Seeds
        for (cx, cy) in [(0.38, 0.52), (0.50, 0.56), (0.62, 0.52)] {
            p.addEllipse(in: CGRect(x: w * cx - w * 0.028, y: h * cy - h * 0.028, width: w * 0.056, height: h * 0.056))
        }
        return p
    }
}

private struct CatFaceShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var p = Path()
        // Left ear -> top -> right ear -> cheeks -> chin
        p.move(to: CGPoint(x: w * 0.22, y: h * 0.44))
        p.addLine(to: CGPoint(x: w * 0.20, y: h * 0.18))
        p.addLine(to: CGPoint(x: w * 0.40, y: h * 0.32))
        p.addLine(to: CGPoint(x: w * 0.60, y: h * 0.32))
        p.addLine(to: CGPoint(x: w * 0.80, y: h * 0.18))
        p.addLine(to: CGPoint(x: w * 0.78, y: h * 0.44))
        p.addQuadCurve(to: CGPoint(x: w * 0.50, y: h * 0.84), control: CGPoint(x: w * 0.86, y: h * 0.80))
        p.addQuadCurve(to: CGPoint(x: w * 0.22, y: h * 0.44), control: CGPoint(x: w * 0.14, y: h * 0.80))
        // Eyes
        p.addEllipse(in: CGRect(x: w * 0.36, y: h * 0.50, width: w * 0.06, height: h * 0.06))
        p.addEllipse(in: CGRect(x: w * 0.58, y: h * 0.50, width: w * 0.06, height: h * 0.06))
        // Whiskers
        p.move(to: CGPoint(x: w * 0.12, y: h * 0.58))
        p.addLine(to: CGPoint(x: w * 0.26, y: h * 0.60))
        p.move(to: CGPoint(x: w * 0.74, y: h * 0.60))
        p.addLine(to: CGPoint(x: w * 0.88, y: h * 0.58))
        return p
    }
}

private struct FishGlyphShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var p = Path()
        // Fish body
        p.move(to: CGPoint(x: w * 0.16, y: h * 0.50))
        p.addQuadCurve(to: CGPoint(x: w * 0.70, y: h * 0.50), control: CGPoint(x: w * 0.44, y: h * 0.18))
        p.addQuadCurve(to: CGPoint(x: w * 0.16, y: h * 0.50), control: CGPoint(x: w * 0.44, y: h * 0.82))
        // Tail fin
        p.move(to: CGPoint(x: w * 0.68, y: h * 0.50))
        p.addLine(to: CGPoint(x: w * 0.88, y: h * 0.30))
        p.addLine(to: CGPoint(x: w * 0.88, y: h * 0.70))
        p.closeSubpath()
        // Eye
        p.addEllipse(in: CGRect(x: w * 0.29, y: h * 0.44, width: w * 0.06, height: h * 0.06))
        return p
    }
}

private struct RedPacketShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var p = Path()
        p.addRoundedRect(in: CGRect(x: w * 0.22, y: h * 0.14, width: w * 0.56, height: h * 0.72), cornerSize: CGSize(width: w * 0.10, height: w * 0.10))
        p.move(to: CGPoint(x: w * 0.22, y: h * 0.34))
        p.addQuadCurve(to: CGPoint(x: w * 0.78, y: h * 0.34), control: CGPoint(x: w * 0.50, y: h * 0.52))
        p.addEllipse(in: CGRect(x: w * 0.42, y: h * 0.37, width: w * 0.16, height: h * 0.16))
        return p
    }
}

private struct MoneyPouchShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var p = Path()
        // Top tie
        p.move(to: CGPoint(x: w * 0.36, y: h * 0.16))
        p.addLine(to: CGPoint(x: w * 0.64, y: h * 0.16))
        p.addLine(to: CGPoint(x: w * 0.58, y: h * 0.32))
        p.addLine(to: CGPoint(x: w * 0.42, y: h * 0.32))
        p.closeSubpath()
        // Round pouch body
        p.move(to: CGPoint(x: w * 0.42, y: h * 0.32))
        p.addQuadCurve(to: CGPoint(x: w * 0.20, y: h * 0.64), control: CGPoint(x: w * 0.20, y: h * 0.40))
        p.addQuadCurve(to: CGPoint(x: w * 0.50, y: h * 0.86), control: CGPoint(x: w * 0.20, y: h * 0.86))
        p.addQuadCurve(to: CGPoint(x: w * 0.80, y: h * 0.64), control: CGPoint(x: w * 0.80, y: h * 0.86))
        p.addQuadCurve(to: CGPoint(x: w * 0.58, y: h * 0.32), control: CGPoint(x: w * 0.80, y: h * 0.40))
        // Yen mark inside
        p.move(to: CGPoint(x: w * 0.44, y: h * 0.48))
        p.addLine(to: CGPoint(x: w * 0.50, y: h * 0.56))
        p.addLine(to: CGPoint(x: w * 0.56, y: h * 0.48))
        p.move(to: CGPoint(x: w * 0.50, y: h * 0.56))
        p.addLine(to: CGPoint(x: w * 0.50, y: h * 0.72))
        p.move(to: CGPoint(x: w * 0.43, y: h * 0.62))
        p.addLine(to: CGPoint(x: w * 0.57, y: h * 0.62))
        return p
    }
}

// MARK: - Custom Vector Icon Descriptor & Catalog

enum LedgerVectorArt: String, Equatable {
    case bowlChopsticks
    case bobaCup
    case watermelon
    case catFace
    case fish
    case redPacket
    case moneyPouch
}

struct LedgerIconSpec: Identifiable, Equatable {
    let key: String       // Stored in PCCategory.icon / PCAccount.icon / PCLedgerBook.icon (e.g. "icon:food")
    let label: String
    let group: String
    let customArt: LedgerVectorArt?
    let sfSymbol: String
    let colorHex: UInt32

    var id: String { key }

    var color: Color {
        Color(
            red: Double((colorHex >> 16) & 0xFF) / 255.0,
            green: Double((colorHex >> 8) & 0xFF) / 255.0,
            blue: Double(colorHex & 0xFF) / 255.0
        )
    }
}

enum LedgerIconCatalog {
    static let all: [LedgerIconSpec] = [
        // 餐饮
        LedgerIconSpec(key: "icon:food", label: "餐饮", group: "餐饮", customArt: .bowlChopsticks, sfSymbol: "fork.knife", colorHex: 0xF59E0B),
        LedgerIconSpec(key: "icon:meal", label: "三餐", group: "餐饮", customArt: .bowlChopsticks, sfSymbol: "fork.knife", colorHex: 0xEA580C),
        LedgerIconSpec(key: "icon:fruit", label: "水果", group: "餐饮", customArt: .watermelon, sfSymbol: "leaf.fill", colorHex: 0xEF4444),
        LedgerIconSpec(key: "icon:drink", label: "饮料", group: "餐饮", customArt: .bobaCup, sfSymbol: "cup.and.saucer.fill", colorHex: 0x06B6D4),
        LedgerIconSpec(key: "icon:snack", label: "零食", group: "餐饮", customArt: nil, sfSymbol: "birthday.cake.fill", colorHex: 0xEC4899),
        LedgerIconSpec(key: "icon:veg", label: "蔬菜", group: "餐饮", customArt: nil, sfSymbol: "carrot.fill", colorHex: 0x22C55E),

        // 交通
        LedgerIconSpec(key: "icon:transit", label: "交通", group: "交通", customArt: nil, sfSymbol: "car.fill", colorHex: 0x10B981),
        LedgerIconSpec(key: "icon:ev", label: "充电", group: "交通", customArt: nil, sfSymbol: "bolt.car.fill", colorHex: 0x14B8A6),
        LedgerIconSpec(key: "icon:taxi", label: "打车", group: "交通", customArt: nil, sfSymbol: "car.side.fill", colorHex: 0xF59E0B),
        LedgerIconSpec(key: "icon:metro", label: "地铁", group: "交通", customArt: nil, sfSymbol: "tram.fill", colorHex: 0x3B82F6),
        LedgerIconSpec(key: "icon:bus", label: "公交", group: "交通", customArt: nil, sfSymbol: "bus.fill", colorHex: 0x0EA5E9),
        LedgerIconSpec(key: "icon:flight", label: "飞机", group: "交通", customArt: nil, sfSymbol: "airplane", colorHex: 0x6366F1),
        LedgerIconSpec(key: "icon:train", label: "火车", group: "交通", customArt: nil, sfSymbol: "train.side.front.car", colorHex: 0x8B5CF6),
        LedgerIconSpec(key: "icon:bike", label: "单车", group: "交通", customArt: nil, sfSymbol: "bicycle", colorHex: 0x22C55E),

        // 生活
        LedgerIconSpec(key: "icon:life", label: "生活", group: "生活", customArt: nil, sfSymbol: "shippingbox.fill", colorHex: 0xD97706),
        LedgerIconSpec(key: "icon:cat", label: "猫咪", group: "生活", customArt: .catFace, sfSymbol: "pawprint.fill", colorHex: 0xF97316),
        LedgerIconSpec(key: "icon:fish", label: "鱼缸", group: "生活", customArt: .fish, sfSymbol: "fish.fill", colorHex: 0x0EA5E9),
        LedgerIconSpec(key: "icon:digital", label: "数码", group: "生活", customArt: nil, sfSymbol: "laptopcomputer", colorHex: 0x64748B),
        LedgerIconSpec(key: "icon:skin", label: "护肤", group: "生活", customArt: nil, sfSymbol: "drop.halffull", colorHex: 0xA855F7),
        LedgerIconSpec(key: "icon:daily", label: "日杂", group: "生活", customArt: nil, sfSymbol: "bag.fill", colorHex: 0x14B8A6),
        LedgerIconSpec(key: "icon:clothes", label: "衣服", group: "生活", customArt: nil, sfSymbol: "tshirt.fill", colorHex: 0xEC4899),
        LedgerIconSpec(key: "icon:furniture", label: "家居", group: "生活", customArt: nil, sfSymbol: "sofa.fill", colorHex: 0xD97706),
        LedgerIconSpec(key: "icon:pouch", label: "小荷包", group: "生活", customArt: .moneyPouch, sfSymbol: "yensign.circle.fill", colorHex: 0xF59E0B),

        // 住房
        LedgerIconSpec(key: "icon:home", label: "住房", group: "住房", customArt: nil, sfSymbol: "house.fill", colorHex: 0xEAB308),
        LedgerIconSpec(key: "icon:rent", label: "房租", group: "住房", customArt: nil, sfSymbol: "key.fill", colorHex: 0xF59E0B),
        LedgerIconSpec(key: "icon:utility", label: "水电", group: "住房", customArt: nil, sfSymbol: "drop.fill", colorHex: 0x0284C7),
        LedgerIconSpec(key: "icon:fix", label: "维修", group: "住房", customArt: nil, sfSymbol: "wrench.and.screwdriver.fill", colorHex: 0x64748B),
        LedgerIconSpec(key: "icon:property", label: "物业", group: "住房", customArt: nil, sfSymbol: "building.2.fill", colorHex: 0x6366F1),
        LedgerIconSpec(key: "icon:agent", label: "中介", group: "住房", customArt: nil, sfSymbol: "person.badge.key.fill", colorHex: 0x8B5CF6),

        // 娱乐与旅行
        LedgerIconSpec(key: "icon:fun", label: "娱乐", group: "娱乐", customArt: nil, sfSymbol: "gamecontroller.fill", colorHex: 0x8B5CF6),
        LedgerIconSpec(key: "icon:toy", label: "盲盒", group: "娱乐", customArt: nil, sfSymbol: "cube.fill", colorHex: 0xEC4899),
        LedgerIconSpec(key: "icon:vip", label: "会员", group: "娱乐", customArt: nil, sfSymbol: "crown.fill", colorHex: 0xF59E0B),
        LedgerIconSpec(key: "icon:show", label: "演出", group: "娱乐", customArt: nil, sfSymbol: "ticket.fill", colorHex: 0xEF4444),
        LedgerIconSpec(key: "icon:travel", label: "旅行", group: "娱乐", customArt: nil, sfSymbol: "suitcase.rolling.fill", colorHex: 0x0EA5E9),

        // 医疗、通讯、办公、人情
        LedgerIconSpec(key: "icon:comm", label: "通讯", group: "服务", customArt: nil, sfSymbol: "antenna.radiowaves.left.and.right", colorHex: 0x3B82F6),
        LedgerIconSpec(key: "icon:phone", label: "话费", group: "服务", customArt: nil, sfSymbol: "iphone", colorHex: 0x2563EB),
        LedgerIconSpec(key: "icon:med", label: "医疗", group: "服务", customArt: nil, sfSymbol: "cross.case.fill", colorHex: 0xEF4444),
        LedgerIconSpec(key: "icon:drug", label: "药品", group: "服务", customArt: nil, sfSymbol: "pills.fill", colorHex: 0xF43F5E),
        LedgerIconSpec(key: "icon:checkup", label: "体检", group: "服务", customArt: nil, sfSymbol: "stethoscope", colorHex: 0x10B981),
        LedgerIconSpec(key: "icon:vax", label: "疫苗", group: "服务", customArt: nil, sfSymbol: "syringe.fill", colorHex: 0x06B6D4),
        LedgerIconSpec(key: "icon:shield", label: "保险", group: "服务", customArt: nil, sfSymbol: "shield.lefthalf.filled", colorHex: 0x3B82F6),
        LedgerIconSpec(key: "icon:office", label: "办公", group: "服务", customArt: nil, sfSymbol: "desktopcomputer", colorHex: 0x6366F1),
        LedgerIconSpec(key: "icon:ai", label: "AI工具", group: "服务", customArt: nil, sfSymbol: "sparkles", colorHex: 0x7C3AED),
        LedgerIconSpec(key: "icon:people", label: "人情", group: "服务", customArt: nil, sfSymbol: "person.2.fill", colorHex: 0xEC4899),
        LedgerIconSpec(key: "icon:gift", label: "礼物", group: "服务", customArt: nil, sfSymbol: "gift.fill", colorHex: 0xF43F5E),
        LedgerIconSpec(key: "icon:redpacket", label: "红包", group: "服务", customArt: .redPacket, sfSymbol: "envelope.fill", colorHex: 0xDC2626),

        // 收入
        LedgerIconSpec(key: "icon:salary", label: "工资", group: "收入", customArt: nil, sfSymbol: "banknote.fill", colorHex: 0x10B981),
        LedgerIconSpec(key: "icon:bonus", label: "奖金", group: "收入", customArt: .moneyPouch, sfSymbol: "yensign.circle.fill", colorHex: 0xF59E0B),
        LedgerIconSpec(key: "icon:gjj", label: "公积金", group: "收入", customArt: nil, sfSymbol: "building.columns.fill", colorHex: 0x3B82F6),
        LedgerIconSpec(key: "icon:tax", label: "退税", group: "收入", customArt: nil, sfSymbol: "doc.text.fill", colorHex: 0x0EA5E9),
        LedgerIconSpec(key: "icon:windfall", label: "意外", group: "收入", customArt: nil, sfSymbol: "star.fill", colorHex: 0xA855F7),

        // 账户 & 账本 & 通用
        LedgerIconSpec(key: "icon:wechat", label: "微信", group: "账户", customArt: nil, sfSymbol: "message.fill", colorHex: 0x22C55E),
        LedgerIconSpec(key: "icon:alipay", label: "支付宝", group: "账户", customArt: nil, sfSymbol: "creditcard.fill", colorHex: 0x2563EB),
        LedgerIconSpec(key: "icon:bank", label: "银行卡", group: "账户", customArt: nil, sfSymbol: "building.columns.fill", colorHex: 0x0F766E),
        LedgerIconSpec(key: "icon:cash", label: "现金", group: "账户", customArt: nil, sfSymbol: "banknote.fill", colorHex: 0xEAB308),
        LedgerIconSpec(key: "icon:credit", label: "信用", group: "账户", customArt: nil, sfSymbol: "creditcard.trianglebadge.exclamationmark", colorHex: 0xEF4444),
        LedgerIconSpec(key: "icon:book", label: "账本", group: "账户", customArt: nil, sfSymbol: "book.closed.fill", colorHex: 0x3B82F6),
        LedgerIconSpec(key: "icon:couple", label: "双人", group: "账户", customArt: nil, sfSymbol: "heart.circle.fill", colorHex: 0xEC4899),
        LedgerIconSpec(key: "icon:transfer", label: "转账", group: "账户", customArt: nil, sfSymbol: "arrow.left.arrow.right", colorHex: 0x64748B),
        LedgerIconSpec(key: "icon:other", label: "其他", group: "账户", customArt: nil, sfSymbol: "square.grid.2x2.fill", colorHex: 0x64748B)
    ]

    static let byKey: [String: LedgerIconSpec] = Dictionary(uniqueKeysWithValues: all.map { ($0.key, $0) })

    private static let legacyEmojiToKey: [String: String] = [
        "🍜": "icon:food", "🍚": "icon:meal", "🍉": "icon:fruit", "🧋": "icon:drink", "☕": "icon:drink",
        "🧁": "icon:snack", "🥬": "icon:veg",
        "🚗": "icon:transit", "🛵": "icon:ev", "🚕": "icon:taxi", "🚇": "icon:metro", "🚌": "icon:bus",
        "✈️": "icon:flight", "🚆": "icon:train", "🚲": "icon:bike",
        "📦": "icon:life", "🐱": "icon:cat", "🐟": "icon:fish", "💻": "icon:digital", "🧴": "icon:skin",
        "🧻": "icon:daily", "👕": "icon:clothes", "🛋️": "icon:furniture", "👛": "icon:pouch",
        "🏠": "icon:home", "🔑": "icon:rent", "💧": "icon:utility", "🔧": "icon:fix", "🏢": "icon:property", "🧑‍💼": "icon:agent",
        "🎮": "icon:fun", "🕹️": "icon:fun", "🎁": "icon:gift", "👑": "icon:vip", "🎫": "icon:show", "🧳": "icon:travel",
        "📞": "icon:comm", "📱": "icon:phone",
        "🏥": "icon:med", "💊": "icon:drug", "🩺": "icon:checkup", "📋": "icon:med", "🛏️": "icon:med", "💉": "icon:vax", "🛡️": "icon:shield",
        "🖥️": "icon:office", "🐋": "icon:ai", "🤖": "icon:ai",
        "👥": "icon:people", "👨‍👩‍👦": "icon:people", "🧧": "icon:redpacket", "🎀": "icon:gift",
        "💳": "icon:alipay", "💰": "icon:bonus", "🏛️": "icon:gjj", "🧾": "icon:tax", "🎟️": "icon:windfall", "✨": "icon:other",
        "💬": "icon:wechat", "🏦": "icon:bank", "💵": "icon:cash", "📒": "icon:book", "💑": "icon:couple", "📚": "icon:book",
        "🔁": "icon:transfer", "🌐": "icon:other", "📌": "icon:other", "🏷️": "icon:other"
    ]

    /// Resolves any icon string (new "icon:..." key, legacy emoji, or Chinese category/account name)
    /// into a unified custom vector icon spec — so zero raw emojis ever appear in Ledger!
    static func resolve(rawIcon: String, name: String = "") -> LedgerIconSpec {
        let clean = rawIcon.trimmingCharacters(in: .whitespacesAndNewlines)
        if let direct = byKey[clean] { return direct }
        if let mapped = legacyEmojiToKey[clean], let spec = byKey[mapped] { return spec }

        // Smart name-based semantic resolution for imported iCost / custom categories & accounts
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !n.isEmpty {
            let nameRules: [([String], String)] = [
                (["三餐", "早", "午", "晚", "夜宵"], "icon:meal"),
                (["水果"], "icon:fruit"),
                (["饮料", "咖啡", "奶茶"], "icon:drink"),
                (["零食", "甜品", "面包"], "icon:snack"),
                (["蔬菜", "买菜"], "icon:veg"),
                (["餐饮", "吃", "饭"], "icon:food"),
                (["电动车", "充电"], "icon:ev"),
                (["打车", "滴滴"], "icon:taxi"),
                (["地铁"], "icon:metro"),
                (["公交"], "icon:bus"),
                (["飞机", "机票"], "icon:flight"),
                (["火车", "高铁"], "icon:train"),
                (["单车", "骑行"], "icon:bike"),
                (["交通", "出行"], "icon:transit"),
                (["猫", "宠"], "icon:cat"),
                (["鱼"], "icon:fish"),
                (["数码", "电子"], "icon:digital"),
                (["护肤", "美妆"], "icon:skin"),
                (["衣服", "穿搭", "鞋"], "icon:clothes"),
                (["家居", "家具"], "icon:furniture"),
                (["小荷包"], "icon:pouch"),
                (["日杂", "日用", "超市"], "icon:daily"),
                (["生活"], "icon:life"),
                (["房租"], "icon:rent"),
                (["水电", "燃气"], "icon:utility"),
                (["维修"], "icon:fix"),
                (["物业"], "icon:property"),
                (["中介"], "icon:agent"),
                (["住房"], "icon:home"),
                (["盲盒", "手办"], "icon:toy"),
                (["会员"], "icon:vip"),
                (["演出", "电影"], "icon:show"),
                (["游戏", "娱乐"], "icon:fun"),
                (["旅行", "旅游"], "icon:travel"),
                (["话费"], "icon:phone"),
                (["通讯", "宽带"], "icon:comm"),
                (["药"], "icon:drug"),
                (["体检"], "icon:checkup"),
                (["疫苗"], "icon:vax"),
                (["保险"], "icon:shield"),
                (["医疗", "门诊", "住院", "医院"], "icon:med"),
                (["deepseek", "chatgpt", "ai", "claude", "gemini"], "icon:ai"),
                (["办公"], "icon:office"),
                (["礼金", "红包"], "icon:redpacket"),
                (["礼物", "鲜花"], "icon:gift"),
                (["家人", "人情"], "icon:people"),
                (["工资", "薪"], "icon:salary"),
                (["奖金", "福利"], "icon:bonus"),
                (["公积金"], "icon:gjj"),
                (["退税"], "icon:tax"),
                (["意外"], "icon:windfall"),
                (["微信"], "icon:wechat"),
                (["支付宝", "余额宝", "花呗"], "icon:alipay"),
                (["白条", "信用"], "icon:credit"),
                (["现金"], "icon:cash"),
                (["银行", "储蓄", "工资卡", "存钱卡", "日用卡", "卡"], "icon:bank"),
                (["双人", "恋爱"], "icon:couple"),
                (["转账"], "icon:transfer"),
                (["账本"], "icon:book")
            ]
            for (kws, key) in nameRules {
                if kws.contains(where: { n.contains($0) }), let spec = byKey[key] {
                    return spec
                }
            }
        }
        return byKey["icon:other"]!
    }

    static var groups: [String] {
        var seen: [String] = []
        for item in all where !seen.contains(item.group) {
            seen.append(item.group)
        }
        return seen
    }

    static func items(in group: String) -> [LedgerIconSpec] {
        all.filter { $0.group == group }
    }
}

// MARK: - Unified Crisp Vector Icon Badge View (Used Across App & Widgets)

enum LedgerBadgeShapeStyle {
    case circle
    case roundedRect
    case plain
}

struct LedgerIconBadge: View {
    @Environment(\.colorScheme) private var scheme
    let rawIcon: String
    var name: String = ""
    var size: CGFloat = 36
    var style: LedgerBadgeShapeStyle = .circle
    var selected: Bool = false

    private var spec: LedgerIconSpec {
        LedgerIconCatalog.resolve(rawIcon: rawIcon, name: name)
    }

    var body: some View {
        let fg = selected ? Color.white : spec.color
        let bg = selected
            ? spec.color
            : spec.color.opacity(scheme == .dark ? 0.22 : 0.14)
        let border = spec.color.opacity(selected ? 0.0 : (scheme == .dark ? 0.34 : 0.22))

        Group {
            switch style {
            case .plain:
                glyphView(color: spec.color, glyphSize: size)
            case .circle:
                ZStack {
                    Circle().fill(bg)
                    Circle().stroke(border, lineWidth: 0.8)
                    glyphView(color: fg, glyphSize: size * 0.50)
                }
                .frame(width: size, height: size)
            case .roundedRect:
                let r = size * 0.28
                ZStack {
                    RoundedRectangle(cornerRadius: r, style: .continuous).fill(bg)
                    RoundedRectangle(cornerRadius: r, style: .continuous).stroke(border, lineWidth: 0.8)
                    glyphView(color: fg, glyphSize: size * 0.48)
                }
                .frame(width: size, height: size)
            }
        }
    }

    @ViewBuilder
    private func glyphView(color: Color, glyphSize: CGFloat) -> some View {
        if let art = spec.customArt {
            Group {
                switch art {
                case .bowlChopsticks:
                    BowlChopsticksShape()
                        .stroke(color, style: StrokeStyle(lineWidth: max(1.5, glyphSize * 0.10), lineCap: .round, lineJoin: .round))
                case .bobaCup:
                    BobaCupShape()
                        .stroke(color, style: StrokeStyle(lineWidth: max(1.5, glyphSize * 0.10), lineCap: .round, lineJoin: .round))
                case .watermelon:
                    WatermelonShape()
                        .stroke(color, style: StrokeStyle(lineWidth: max(1.5, glyphSize * 0.10), lineCap: .round, lineJoin: .round))
                case .catFace:
                    CatFaceShape()
                        .stroke(color, style: StrokeStyle(lineWidth: max(1.5, glyphSize * 0.10), lineCap: .round, lineJoin: .round))
                case .fish:
                    FishGlyphShape()
                        .stroke(color, style: StrokeStyle(lineWidth: max(1.5, glyphSize * 0.10), lineCap: .round, lineJoin: .round))
                case .redPacket:
                    RedPacketShape()
                        .stroke(color, style: StrokeStyle(lineWidth: max(1.5, glyphSize * 0.10), lineCap: .round, lineJoin: .round))
                case .moneyPouch:
                    MoneyPouchShape()
                        .stroke(color, style: StrokeStyle(lineWidth: max(1.5, glyphSize * 0.10), lineCap: .round, lineJoin: .round))
                }
            }
            .frame(width: glyphSize, height: glyphSize)
        } else {
            Image(systemName: spec.sfSymbol)
                .font(.system(size: glyphSize * 0.88, weight: .semibold))
                .foregroundStyle(color)
        }
    }
}

// MARK: - Visual Vector Icon Picker Grid (Replaces Emoji TextFields)

struct LedgerIconPickerGrid: View {
    @Binding var selectedIconKey: String
    @State private var selectedGroup: String = "餐饮"

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 5)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(LedgerIconCatalog.groups, id: \.self) { grp in
                        let active = selectedGroup == grp
                        Button(grp) {
                            selectedGroup = grp
                        }
                        .font(.caption.weight(active ? .bold : .medium))
                        .foregroundStyle(active ? Color(.systemBackground) : Color.primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(active ? Color.primary : Color.primary.opacity(0.07), in: Capsule())
                        .buttonStyle(.plain)
                    }
                }
            }

            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(LedgerIconCatalog.items(in: selectedGroup)) { spec in
                    let isSel = LedgerIconCatalog.resolve(rawIcon: selectedIconKey).key == spec.key
                    Button {
                        selectedIconKey = spec.key
                    } label: {
                        VStack(spacing: 4) {
                            LedgerIconBadge(rawIcon: spec.key, size: 38, style: .circle, selected: isSel)
                            Text(spec.label)
                                .font(.system(size: 10, weight: isSel ? .bold : .regular))
                                .foregroundStyle(isSel ? Color.primary : Color.secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .onAppear {
            let resolved = LedgerIconCatalog.resolve(rawIcon: selectedIconKey)
            selectedGroup = resolved.group
        }
    }
}
