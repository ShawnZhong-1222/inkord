import Foundation
import UIKit
import Vision

// MARK: - Smart Screenshot OCR & Payment Bill Parser (iCost-Style)

struct ParsedScreenshotBill: Equatable {
    var kind: String // "expense" | "income"
    var amount: Double
    var discount: Double
    var categoryName: String
    var subcategoryName: String
    var accountName: String
    var merchant: String
    var note: String
    var day: String
    var hm: String
    var tags: [String]
    var rawText: String
}

enum SmartLedgerParser {
    /// On-device Apple Vision OCR (zh-Hans + en-US, 100% offline, zero network)
    static func recognizeText(from imageData: Data) async -> String {
        guard let uiImage = UIImage(data: imageData), let cgImage = uiImage.cgImage else {
            return ""
        }
        return await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let req = VNRecognizeTextRequest()
                req.recognitionLevel = .accurate
                req.recognitionLanguages = ["zh-Hans", "en-US"]
                req.usesLanguageCorrection = true

                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([req])
                    let lines = (req.results ?? []).compactMap { obs in
                        obs.topCandidates(1).first?.string
                    }
                    cont.resume(returning: lines.joined(separator: "\n"))
                } catch {
                    cont.resume(returning: "")
                }
            }
        }
    }

    static func parsePaymentText(
        _ rawText: String,
        overrideAmount: Double? = nil,
        discountAmount: Double? = nil,
        overrideNote: String? = nil,
        overrideTime: String? = nil,
        tagsRaw: String? = nil
    ) -> ParsedScreenshotBill {
        let normalized = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "￥", with: "¥")
        let lines = normalized
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let kind = detectKind(text: normalized, lines: lines)
        let discount = (discountAmount != nil && (discountAmount ?? 0) > 0)
            ? (discountAmount ?? 0)
            : extractDiscount(lines: lines)
        let detectedAmount = (overrideAmount != nil && (overrideAmount ?? 0) > 0)
            ? (overrideAmount ?? 0)
            : extractPrimaryAmount(lines: lines)

        let accountName = detectAccount(text: normalized)
        let merchant = extractMerchant(lines: lines)
        let (day, hm) = extractDateTime(overrideTime: overrideTime, text: normalized)

        let cleanOverrideNote = (overrideNote ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var noteParts: [String] = []
        if !cleanOverrideNote.isEmpty {
            noteParts.append(cleanOverrideNote)
        } else if !merchant.isEmpty {
            noteParts.append(merchant)
        }
        if discount > 0 {
            noteParts.append("优惠 ¥\(String(format: "%.2f", discount))")
        }
        let finalNote = noteParts.joined(separator: " · ")

        let catPair = detectCategoryPair(kind: kind, text: normalized + " " + merchant + " " + cleanOverrideNote)

        let tags = parseTags(tagsRaw ?? "")

        return ParsedScreenshotBill(
            kind: kind,
            amount: (detectedAmount * 100.0).rounded() / 100.0,
            discount: (discount * 100.0).rounded() / 100.0,
            categoryName: catPair.parent,
            subcategoryName: catPair.sub,
            accountName: accountName,
            merchant: merchant,
            note: finalNote,
            day: day,
            hm: hm,
            tags: tags,
            rawText: normalized
        )
    }

    static func parseTags(_ raw: String) -> [String] {
        raw.replacingOccurrences(of: "，", with: ",")
            .replacingOccurrences(of: "#", with: "")
            .split(whereSeparator: { $0 == "," || $0 == " " || $0 == "\n" })
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func detectKind(text: String, lines: [String]) -> String {
        let expenseKeywords = ["付款成功", "支付成功", "消费成功", "已付款", "实付", "付款金额", "支付金额", "付款给"]
        let incomeKeywords = ["收款成功", "已收钱", "收到转账", "退款成功", "已退款", "收入", "转入成功", "工资", "红包已存入"]

        // When a notification list has multiple cards (e.g. top card "付款成功" + lower card "转入成功"),
        // inspect the top card around the first ¥ amount first.
        let scopeLines: [String]
        if let firstMoneyIdx = lines.firstIndex(where: { $0.contains("¥") }) {
            let lo = max(0, firstMoneyIdx - 4)
            let hi = min(lines.count - 1, firstMoneyIdx + 2)
            scopeLines = Array(lines[lo...hi])
        } else {
            scopeLines = lines
        }
        let scopeText = scopeLines.joined(separator: "\n")

        if expenseKeywords.contains(where: { scopeText.contains($0) }) {
            return "expense"
        }
        if incomeKeywords.contains(where: { scopeText.contains($0) }) {
            return "income"
        }
        if scopeLines.contains(where: { $0.range(of: #"^\+\s*¥?\s*\d+(\.\d{1,2})?$"#, options: .regularExpression) != nil }) {
            return "income"
        }
        if expenseKeywords.contains(where: { text.contains($0) }) {
            return "expense"
        }
        if incomeKeywords.contains(where: { text.contains($0) }) {
            return "income"
        }
        return "expense"
    }

    private static func extractDiscount(lines: [String]) -> Double {
        let patterns = [
            #"(?:已优惠|立减|优惠金额|补贴|满减|抵扣|红包抵扣)[^\d]{0,6}(\d+(?:\.\d{1,2})?)"#,
            #"-¥?\s*(\d+(?:\.\d{1,2})?)\s*(?:优惠|立减)"#
        ]
        for line in lines {
            for pat in patterns {
                if let val = firstCaptureDouble(in: line, pattern: pat), val > 0, val < 50000 {
                    return val
                }
            }
        }
        return 0
    }

    private static func extractPrimaryAmount(lines: [String]) -> Double {
        let ignoreLineKeywords = ["余额", "单号", "订单号", "商户单号", "交易号", "优惠", "立减", "满减", "积分", "金币", "电量", "可用额度", "待还", "卡号"]
        let priorityLineKeywords = ["实付", "付款金额", "支付金额", "总计", "合计", "实收", "付款成功", "支付成功"]

        var candidates: [(value: Double, score: Int, lineIndex: Int)] = []

        for (idx, line) in lines.enumerated() {
            // Skip status bar time like 07:57 or battery 84%
            if line.range(of: #"^\d{1,2}:\d{2}$"#, options: .regularExpression) != nil { continue }
            if line.contains("%") && !line.contains("¥") { continue }
            if ignoreLineKeywords.contains(where: { line.contains($0) }) { continue }

            let hasCurrency = line.contains("¥") || line.contains("元")
            let hasPriority = priorityLineKeywords.contains(where: { line.contains($0) })
            let isSignedMoney = line.range(of: #"^[+-]\s*¥?\s*\d{1,7}(?:,\d{3})*(?:\.\d{1,2})?$"#, options: .regularExpression) != nil
            let isExactCurrency = line.range(of: #"^[+-]?\s*¥\s*\d{1,7}(?:,\d{3})*(?:\.\d{1,2})?$"#, options: .regularExpression) != nil

            let numbers = allMoneyNumbers(in: line)
            for num in numbers {
                guard num.value > 0, num.value <= 999_999 else { continue }
                // Skip bare years like 2026 or 4+ digit integers without decimal/currency
                if !num.hasDecimal && !hasCurrency && !isSignedMoney && (num.value >= 1900 && num.value <= 2100) { continue }
                if !num.hasDecimal && !hasCurrency && !isSignedMoney && num.value >= 10000 { continue }

                var score = 0
                if isExactCurrency { score += 50 }
                if isSignedMoney { score += 45 }
                if hasCurrency { score += 35 }
                if hasPriority { score += 28 }
                if num.hasDecimal { score += 22 }
                if idx < 10 { score += 12 - idx }
                candidates.append((num.value, score, idx))
            }
        }

        // Prefer top-of-screen primary card when multiple bills appear in a notification list
        if let best = candidates.max(by: {
            if $0.score != $1.score { return $0.score < $1.score }
            return $0.lineIndex > $1.lineIndex
        }) {
            return best.value
        }
        return 0
    }

    private static func allMoneyNumbers(in line: String) -> [(value: Double, hasDecimal: Bool)] {
        // Strip date/time fragments so 2026-12-29 07:57 doesn't pollute numbers
        let cleaned = line
            .replacingOccurrences(of: #"\d{4}[-/年]\d{1,2}[-/月]\d{1,2}日?"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\d{1,2}:\d{2}(?::\d{2})?"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: ",", with: "")
        guard let regex = try? NSRegularExpression(pattern: #"(?<![A-Za-z0-9])(\d{1,7}(?:\.\d{1,2})?)(?![A-Za-z0-9])"#) else {
            return []
        }
        let ns = cleaned as NSString
        let matches = regex.matches(in: cleaned, range: NSRange(location: 0, length: ns.length))
        return matches.compactMap { m in
            let str = ns.substring(with: m.range(at: 1))
            guard let v = Double(str) else { return nil }
            return (v, str.contains("."))
        }
    }

    private static func firstCaptureDouble(in text: String, pattern: String) -> Double? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > 1 else { return nil }
        let raw = ns.substring(with: match.range(at: 1)).replacingOccurrences(of: ",", with: "")
        return Double(raw)
    }

    private static func detectAccount(text: String) -> String {
        if text.contains("花呗") || text.contains("信用卡") || text.contains("白条") || text.contains("信用购") {
            return "信用卡"
        }
        if text.contains("支付宝") || text.contains("余额宝") || text.contains("蚂蚁") {
            return "支付宝"
        }
        if text.contains("微信") || text.contains("零钱") || text.contains("零钱通") {
            return "微信"
        }
        if text.contains("银行") || text.contains("储蓄卡") || text.contains("借记卡") || text.contains("招行") || text.contains("工行") || text.contains("建行") || text.contains("农行") || text.contains("中行") {
            return "银行卡"
        }
        return "微信"
    }

    private static func extractMerchant(lines: [String]) -> String {
        let prefixes = ["付款给", "收款方", "商户全称", "商户名称", "交易对象", "商家", "商品说明", "商品"]
        for (i, line) in lines.enumerated() {
            for p in prefixes {
                if line.hasPrefix(p) {
                    let rest = line.dropFirst(p.count)
                        .trimmingCharacters(in: CharacterSet(charactersIn: " :："))
                    if !rest.isEmpty && rest.count <= 36 {
                        return rest
                    }
                    if i + 1 < lines.count {
                        let next = lines[i + 1]
                        if !next.isEmpty && next.count <= 36 && !next.contains("¥") {
                            return next
                        }
                    }
                }
            }
        }
        // Fallback: look upward from the FIRST ¥ amount line for a real merchant name
        let skipWords = [
            "支付成功", "付款成功", "转入成功", "转出成功", "充值成功", "提现成功", "到账成功",
            "微信支付", "支付宝", "完成", "账单详情", "查看详情", "交易成功", "全部账单",
            "付款方式", "支付方式", "交易提醒", "本次奖励", "去看看", "昨天", "今天", "星期",
            "中国移动", "中国联通", "中国电信", "5G", "4G"
        ]
        if let firstMoneyIdx = lines.firstIndex(where: { $0.contains("¥") }) {
            let startSearch = max(0, firstMoneyIdx - 4)
            for j in stride(from: firstMoneyIdx - 1, through: startSearch, by: -1) {
                let cand = lines[j]
                if cand.count >= 2 && cand.count <= 32
                    && !skipWords.contains(where: { cand.contains($0) })
                    && !cand.contains(":")
                    && cand.range(of: #"^\d+(\.\d+)?$"#, options: .regularExpression) == nil {
                    return cand
                }
            }
        }
        return ""
    }

    static func detectCategory(kind: String, text: String) -> String {
        detectCategoryPair(kind: kind, text: text).parent
    }

    static func detectCategoryPair(kind: String, text: String) -> (parent: String, sub: String) {
        let lower = text.lowercased()
        if kind == "income" {
            if lower.contains("公积金") { return ("公积金", "") }
            if lower.contains("退税") { return ("退税", "") }
            if lower.contains("红包") { return ("红包", "") }
            if lower.contains("工资") || lower.contains("薪资") { return ("工资", "") }
            if lower.contains("奖金") { return ("奖金", "") }
            if lower.contains("福利") { return ("福利", "") }
            if lower.contains("退款") || lower.contains("退回") { return ("其他", "") }
            return ("其他", "")
        }
        let rules: [(String, String, [String])] = [
            ("办公", "DeepSeek", ["deepseek", "深度求索"]),
            ("办公", "ChatGPT", ["chatgpt", "openai"]),
            ("餐饮", "饮料", ["瑞幸", "星巴克", "喜茶", "奈雪", "霸王茶姬", "茶百道", "蜜雪冰城", "古茗", "一点点", "库迪", "咖啡", "奶茶", "饮品", "友宝", "舀米云"]),
            ("餐饮", "水果", ["水果", "百果园", "鲜丰"]),
            ("餐饮", "零食", ["面包", "烘焙", "甜品", "蛋糕", "零食", "提拉米苏"]),
            ("餐饮", "三餐", ["美团外卖", "饿了么", "美团", "麦当劳", "肯德基", "汉堡王", "必胜客", "海底捞", "食堂", "餐厅", "饭店", "餐饮", "烧烤", "火锅", "拉面", "牛肉面", "粉面", "米线", "麻辣烫", "快餐", "便当", "烤肉", "小吃", "早餐", "午饭", "晚饭", "夜宵", "酱香饼", "肉夹馍", "猪脚饭", "大饼鸡蛋"]),
            ("交通", "电动车充电", ["铁塔能源", "绿能充", "充电桩", "电动车充电"]),
            ("交通", "共享单车", ["哈啰", "青桔", "美团单车", "米禾出行", "共享单车"]),
            ("交通", "打车", ["滴滴", "高德打车", "花小猪", "曹操出行", "t3出行", "打车", "顺风车"]),
            ("交通", "地铁", ["地铁", "轨道交通"]),
            ("交通", "公交", ["公交", "乘车码"]),
            ("交通", "火车", ["12306", "铁路", "火车", "高铁"]),
            ("交通", "飞机", ["航空", "机票", "机场"]),
            ("生活", "猫", ["猫砂", "猫粮", "宠物", "猫窝", "滴剂", "皇家"]),
            ("生活", "鱼", ["鱼缸", "水草", "鱼粮", "孔雀鱼", "玛丽鱼"]),
            ("生活", "小荷包", ["小荷包"]),
            ("生活", "数码", ["iphone", "airpods", "apple", "icloud", "小米", "华为", "数码", "投影仪", "充电器", "数据线", "anker"]),
            ("生活", "护肤", ["欧莱雅", "护肤", "洗面奶", "防晒", "洗发水", "面霜"]),
            ("生活", "衣服", ["优衣库", "衣服", "工装裤", "外套", "卫衣", "鞋", "手套", "围脖"]),
            ("生活", "日杂", ["超市", "便利店", "全家", "7-11", "罗森", "盒马", "山姆", "永辉", "沃尔玛", "易购", "日杂", "纸巾", "收纳"]),
            ("住房", "房租", ["房租", "公寓", "自如", "贝壳"]),
            ("住房", "水电燃气费", ["电费", "水费", "燃气", "煤气", "电网"]),
            ("住房", "物业费", ["物业"]),
            ("通讯", "话费", ["话费", "流量", "中国移动", "中国联通", "中国电信", "宽带"]),
            ("医疗", "体检", ["体检", "检测"]),
            ("医疗", "药品", ["药房", "大药房", "药店", "美团买药", "叮当快药", "阿里健康"]),
            ("医疗", "门诊", ["医院", "诊所", "挂号", "牙科", "口腔"]),
            ("娱乐", "游戏", ["米哈游", "原神", "mihoyo", "steam", "任天堂", "playstation", "游戏", "点券", "创世结晶", "空月祝福", "珍珠纪行"]),
            ("娱乐", "手办盲盒", ["泡泡玛特", "模玩熊", "香香谷屋", "盲盒", "手办"]),
            ("娱乐", "会员服务", ["apple music", "芒果tv", "爱奇艺", "腾讯视频", "优酷", "网易云", "bilibili", "b站", "会员"]),
            ("娱乐", "演出", ["猫眼", "淘票票", "电影", "演出", "演唱会", "门票"]),
            ("人情", "家人", ["转给爸", "转给妈", "爸", "妈", "家人"]),
            ("人情", "礼物", ["鲜花", "花店", "礼物"])
        ]
        for (parent, sub, keywords) in rules {
            if keywords.contains(where: { lower.contains($0.lowercased()) }) {
                return (parent, sub)
            }
        }
        return ("其他", "")
    }

    private static func extractDateTime(overrideTime: String?, text: String) -> (String, String) {
        let fallbackDay = InkordFmt.todayString()
        let fallbackHm = InkordFmt.hmString()
        let source = (overrideTime ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? text : (overrideTime ?? "")

        var day = fallbackDay
        var hm = fallbackHm

        if let regex = try? NSRegularExpression(pattern: #"(\d{4})[-/年](\d{1,2})[-/月](\d{1,2})"#) {
            let ns = source as NSString
            if let m = regex.firstMatch(in: source, range: NSRange(location: 0, length: ns.length)) {
                let y = Int(ns.substring(with: m.range(at: 1))) ?? 2026
                let mo = Int(ns.substring(with: m.range(at: 2))) ?? 1
                let d = Int(ns.substring(with: m.range(at: 3))) ?? 1
                day = String(format: "%04d-%02d-%02d", y, mo, d)
            }
        }
        if let regex = try? NSRegularExpression(pattern: #"(\d{1,2}):(\d{2})(?::\d{2})?"#) {
            let ns = source as NSString
            let matches = regex.matches(in: source, range: NSRange(location: 0, length: ns.length))
            // Prefer the last HH:mm (often transaction time rather than top status bar clock)
            if let m = matches.last {
                let h = Int(ns.substring(with: m.range(at: 1))) ?? 0
                let mi = Int(ns.substring(with: m.range(at: 2))) ?? 0
                if h >= 0 && h <= 23 && mi >= 0 && mi <= 59 {
                    hm = String(format: "%02d:%02d", h, mi)
                }
            }
        }
        return (day, hm)
    }
}

// MARK: - Multi-Format Ledger Importer & Exporter (Inkord / iCost / WeChat / Alipay / JSON)

enum LedgerImportFormat: String {
    case inkordOrICostCSV = "墨序 / iCost CSV"
    case wechatCSV = "微信账单 CSV"
    case alipayCSV = "支付宝账单 CSV"
    case inkordJSON = "墨序 JSON 账本"
}

struct LedgerImportPreview {
    let format: LedgerImportFormat
    let entries: [PCLedgerEntry]
    let skippedRows: Int

    var expenseCents: Int { entries.filter { $0.kind == "expense" }.reduce(0) { $0 + $1.amount_cents } }
    var incomeCents: Int { entries.filter { $0.kind == "income" }.reduce(0) { $0 + $1.amount_cents } }
}

struct LedgerExportJSONBundle: Codable {
    let version: String
    let exportedAt: Int64
    let books: [PCLedgerBook]
    let accounts: [PCAccount]
    let categories: [PCCategory]
    let entries: [PCLedgerEntry]
}

enum LedgerTransferCodec {
    enum ExportScope {
        case currentMonth(month: String, bookId: String)
        case currentBook(bookId: String)
        case allBooks
    }

    static func generateCSV(snapshot: PCSnapshot, scope: ExportScope) -> String {
        let accts = Dictionary(uniqueKeysWithValues: snapshot.accounts.map { ($0.id, $0.name) })
        let books = Dictionary(uniqueKeysWithValues: snapshot.resolvedBooks.map { ($0.id, $0.name) })
        let kMap = ["expense": "支出", "income": "收入", "transfer": "转账"]
        func q(_ s: String) -> String { "\"\(s.replacingOccurrences(of: "\"", with: "\"\""))\"" }

        let rows: [PCLedgerEntry]
        switch scope {
        case .currentMonth(let month, let bookId):
            rows = snapshot.entries.filter {
                $0.day.hasPrefix(month + "-") && (bookId == "__all__" || $0.effectiveBookId == bookId)
            }
        case .currentBook(let bookId):
            rows = snapshot.entries.filter { bookId == "__all__" || $0.effectiveBookId == bookId }
        case .allBooks:
            rows = snapshot.entries
        }

        var lines = ["日期,时间,类型,分类,子分类,金额,优惠金额,账户,转入账户,账本,标签,备注,不计预算,报销"]
        for r in rows {
            let row = [
                r.day,
                r.hm,
                kMap[r.kind] ?? r.kind,
                r.category_name,
                r.subcategory_name ?? "",
                InkordFmt.yuan(r.amount_cents),
                (r.discount_cents ?? 0) > 0 ? InkordFmt.yuan(r.discount_cents ?? 0) : "0.00",
                accts[r.account_id] ?? r.account_id,
                accts[r.to_account_id] ?? "",
                books[r.effectiveBookId] ?? "日常账本",
                (r.tags ?? []).joined(separator: " "),
                r.note,
                r.exclude_budget == 1 ? "是" : "否",
                r.reimburse == 1 ? "待报销" : "否"
            ].map(q).joined(separator: ",")
            lines.append(row)
        }
        return "\u{FEFF}" + lines.joined(separator: "\r\n")
    }

    static func generateJSON(snapshot: PCSnapshot) -> Data? {
        let bundle = LedgerExportJSONBundle(
            version: "4.1.0",
            exportedAt: Int64(Date().timeIntervalSince1970 * 1000),
            books: snapshot.resolvedBooks,
            accounts: snapshot.accounts,
            categories: snapshot.categories,
            entries: snapshot.entries
        )
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? enc.encode(bundle)
    }

    /// Decode UTF-8 or GB18030/GBK (Alipay China CSV exports often use GBK)
    static func decodeTextData(_ data: Data) -> String? {
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8.replacingOccurrences(of: "\u{FEFF}", with: "")
        }
        let gbkEnc = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        if let gbk = String(data: data, encoding: gbkEnc) {
            return gbk
        }
        return String(data: data, encoding: .isoLatin1)
    }

    static func parseImportData(
        _ data: Data,
        snapshot: PCSnapshot,
        targetBookId: String
    ) -> LedgerImportPreview? {
        // 1. Try JSON bundle first
        if let bundle = try? JSONDecoder().decode(LedgerExportJSONBundle.self, from: data), !bundle.entries.isEmpty {
            let mapped = bundle.entries.map { e -> PCLedgerEntry in
                var copy = e
                if targetBookId != "__keep__" { copy.book_id = targetBookId }
                return copy
            }
            return LedgerImportPreview(format: .inkordJSON, entries: mapped, skippedRows: 0)
        }
        if let full = try? JSONDecoder().decode(InkordFullBackup.self, from: data), !full.snapshot.entries.isEmpty {
            let mapped = full.snapshot.entries.map { e -> PCLedgerEntry in
                var copy = e
                if targetBookId != "__keep__" { copy.book_id = targetBookId }
                return copy
            }
            return LedgerImportPreview(format: .inkordJSON, entries: mapped, skippedRows: 0)
        }

        // 2. Parse CSV (WeChat / Alipay / iCost / Inkord)
        guard let text = decodeTextData(data) else { return nil }
        let rawLines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")

        // Find header row index
        var headerIdx: Int? = nil
        var detectedFormat: LedgerImportFormat = .inkordOrICostCSV

        for (i, line) in rawLines.prefix(40).enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.contains("交易时间") && trimmed.contains("交易对方") && trimmed.contains("收/支") {
                headerIdx = i
                if trimmed.contains("交易类型") && trimmed.contains("支付方式") {
                    detectedFormat = .wechatCSV
                } else {
                    detectedFormat = .alipayCSV
                }
                break
            }
            if (trimmed.contains("日期") && trimmed.contains("金额")) && (trimmed.contains("分类") || trimmed.contains("一级分类") || trimmed.contains("类型")) {
                headerIdx = i
                detectedFormat = .inkordOrICostCSV
                break
            }
        }

        guard let startIdx = headerIdx else { return nil }
        let headers = parseCSVRow(rawLines[startIdx]).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        var colMap: [String: Int] = [:]
        for (idx, h) in headers.enumerated() { colMap[h] = idx }

        func field(_ row: [String], _ names: [String]) -> String {
            for name in names {
                if let i = colMap[name], row.indices.contains(i) {
                    return row[i].trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            return ""
        }

        var imported: [PCLedgerEntry] = []
        var skipped = 0
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

        for i in (startIdx + 1)..<rawLines.count {
            let line = rawLines[i].trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("---") { continue }
            let cols = parseCSVRow(line)
            if cols.count < 3 { continue }

            switch detectedFormat {
            case .wechatCSV, .alipayCSV:
                let io = field(cols, ["收/支"])
                let kind: String
                if io.contains("支出") {
                    kind = "expense"
                } else if io.contains("收入") {
                    kind = "income"
                } else {
                    skipped += 1
                    continue
                }
                let rawAmt = field(cols, ["金额(元)", "金额"])
                    .replacingOccurrences(of: "¥", with: "")
                    .replacingOccurrences(of: "￥", with: "")
                    .replacingOccurrences(of: ",", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard let amt = Double(rawAmt), amt > 0 else { skipped += 1; continue }

                let timeStr = field(cols, ["交易时间"])
                let (day, hm) = splitDateTime(timeStr)
                let peer = field(cols, ["交易对方"])
                let goods = field(cols, ["商品", "商品说明"])
                let rawCat = field(cols, ["交易分类", "交易类型"])
                let payWay = field(cols, ["支付方式", "收/付款方式"])
                let noteText = [peer, (goods == "/" ? "" : goods)].filter { !$0.isEmpty }.joined(separator: " - ")

                let guessedCat = SmartLedgerParser.detectCategory(kind: kind, text: "\(rawCat) \(noteText)")
                let catMatch = resolveCategory(snapshot: snapshot, kind: kind, name: guessedCat)
                let acctId = resolveAccount(snapshot: snapshot, hint: payWay.isEmpty ? (detectedFormat == .wechatCSV ? "微信" : "支付宝") : payWay)

                imported.append(PCLedgerEntry(
                    id: UUID().uuidString,
                    kind: kind,
                    amount_cents: Int((amt * 100.0).rounded()),
                    category_id: catMatch.id,
                    category_name: catMatch.name,
                    account_id: acctId,
                    to_account_id: "",
                    day: day,
                    hm: hm,
                    note: String(noteText.prefix(80)),
                    exclude_budget: 0,
                    reimburse: 0,
                    source: detectedFormat == .wechatCSV ? "import_wechat" : "import_alipay",
                    book_id: targetBookId == "__keep__" ? "default" : targetBookId,
                    tags: [],
                    discount_cents: 0,
                    created_at: nowMs,
                    updated_at: nowMs
                ))

            case .inkordOrICostCSV:
                let rawKind = field(cols, ["类型", "收支类型"])
                let kind: String
                if rawKind.contains("收入") || rawKind.lowercased() == "income" {
                    kind = "income"
                } else if rawKind.contains("转账") || rawKind.lowercased() == "transfer" {
                    kind = "transfer"
                } else {
                    kind = "expense"
                }
                let rawAmt = field(cols, ["金额", "金额(元)"])
                    .replacingOccurrences(of: "¥", with: "")
                    .replacingOccurrences(of: "￥", with: "")
                    .replacingOccurrences(of: ",", with: "")
                guard let amt = Double(rawAmt), amt > 0 else { skipped += 1; continue }

                let rawDate = field(cols, ["日期", "时间"])
                let rawTime = field(cols, ["时间"])
                let (day, hmFromDate) = splitDateTime(rawDate)
                let hm = (rawTime.count == 5 && rawTime.contains(":")) ? rawTime : hmFromDate

                let catName = field(cols, ["分类", "一级分类"])
                let subName = field(cols, ["子分类", "二级分类"])
                let catMatch: (id: String, name: String) = kind == "transfer" ? (id: "transfer", name: "转账") : resolveCategory(snapshot: snapshot, kind: kind, name: catName)
                let subObj = (kind == "transfer" || subName.isEmpty)
                    ? nil
                    : snapshot.categories.first(where: { $0.kind == kind && ($0.parent_id ?? "") == catMatch.id && $0.name == subName })
                let acctHint = field(cols, ["账户", "账户1"])
                let toAcctHint = field(cols, ["转入账户", "账户2"])
                let acctId = resolveAccount(snapshot: snapshot, hint: acctHint)
                let toAcctId = kind == "transfer" ? resolveAccount(snapshot: snapshot, hint: toAcctHint) : ""
                let note = field(cols, ["备注"])
                let rawDiscount = field(cols, ["优惠金额", "优惠"]).replacingOccurrences(of: "¥", with: "")
                let discountCents = Int(((Double(rawDiscount) ?? 0) * 100.0).rounded())
                let tags = SmartLedgerParser.parseTags(field(cols, ["标签"]))
                let exBudget = field(cols, ["不计预算"]).contains("是") ? 1 : 0
                let reimb = field(cols, ["报销"]).contains("报销") || field(cols, ["报销"]).contains("是") ? 1 : 0

                imported.append(PCLedgerEntry(
                    id: UUID().uuidString,
                    kind: kind,
                    amount_cents: Int((amt * 100.0).rounded()),
                    category_id: catMatch.id,
                    category_name: catMatch.name,
                    account_id: acctId,
                    to_account_id: toAcctId,
                    day: day,
                    hm: hm,
                    note: note,
                    exclude_budget: exBudget,
                    reimburse: reimb,
                    source: "import_csv",
                    book_id: targetBookId == "__keep__" ? "default" : targetBookId,
                    tags: tags,
                    discount_cents: max(0, discountCents),
                    subcategory_id: subObj?.id,
                    subcategory_name: subObj?.name ?? (subName.isEmpty ? nil : subName),
                    created_at: nowMs,
                    updated_at: nowMs
                ))

            case .inkordJSON:
                break
            }
        }

        return LedgerImportPreview(format: detectedFormat, entries: imported, skippedRows: skipped)
    }

    static func parseCSVRow(_ line: String) -> [String] {
        var result: [String] = []
        var cur = ""
        var inQuotes = false
        let chars = Array(line)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if inQuotes {
                if ch == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" {
                        cur.append("\"")
                        i += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    cur.append(ch)
                }
            } else {
                if ch == "\"" {
                    inQuotes = true
                } else if ch == "," {
                    result.append(cur)
                    cur = ""
                } else {
                    cur.append(ch)
                }
            }
            i += 1
        }
        result.append(cur)
        return result
    }

    private static func splitDateTime(_ raw: String) -> (String, String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var day = InkordFmt.todayString()
        var hm = "12:00"
        if let regex = try? NSRegularExpression(pattern: #"(\d{4})[-/年](\d{1,2})[-/月](\d{1,2})"#) {
            let ns = trimmed as NSString
            if let m = regex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)) {
                let y = Int(ns.substring(with: m.range(at: 1))) ?? 2026
                let mo = Int(ns.substring(with: m.range(at: 2))) ?? 1
                let d = Int(ns.substring(with: m.range(at: 3))) ?? 1
                day = String(format: "%04d-%02d-%02d", y, mo, d)
            }
        }
        if let regex = try? NSRegularExpression(pattern: #"(\d{1,2}):(\d{2})"#) {
            let ns = trimmed as NSString
            if let m = regex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)) {
                let h = Int(ns.substring(with: m.range(at: 1))) ?? 12
                let mi = Int(ns.substring(with: m.range(at: 2))) ?? 0
                hm = String(format: "%02d:%02d", h, mi)
            }
        }
        return (day, hm)
    }

    private static func resolveCategory(snapshot: PCSnapshot, kind: String, name: String) -> (id: String, name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = snapshot.categories.first(where: { $0.kind == kind && !$0.isSubcategory && ($0.name == clean || $0.id == clean) }) {
            return (exact.id, exact.name)
        }
        if !clean.isEmpty, let partial = snapshot.categories.first(where: { $0.kind == kind && !$0.isSubcategory && ($0.name.contains(clean) || clean.contains($0.name)) }) {
            return (partial.id, partial.name)
        }
        if let fallback = snapshot.categories.first(where: { $0.kind == kind && !$0.isSubcategory && $0.name.contains("其他") }) ?? snapshot.categories.first(where: { $0.kind == kind && !$0.isSubcategory }) {
            return (fallback.id, clean.isEmpty ? fallback.name : clean)
        }
        return (kind == "income" ? "inc_other" : "exp_other", clean.isEmpty ? "其他" : clean)
    }

    private static func resolveAccount(snapshot: PCSnapshot, hint: String) -> String {
        let lower = hint.lowercased()
        if let exact = snapshot.accounts.first(where: { $0.name == hint || $0.id == hint }) {
            return exact.id
        }
        if lower.contains("花呗") || lower.contains("信用") || lower.contains("白条") {
            return snapshot.accounts.first(where: { $0.kind == "credit" || $0.name.contains("信用") })?.id ?? "credit"
        }
        if lower.contains("微信") || lower.contains("零钱") {
            return snapshot.accounts.first(where: { $0.name.contains("微信") })?.id ?? "wechat"
        }
        if lower.contains("支付宝") || lower.contains("余额宝") {
            return snapshot.accounts.first(where: { $0.name.contains("支付宝") })?.id ?? "alipay"
        }
        if lower.contains("银行") || lower.contains("储蓄") || lower.contains("借记") {
            return snapshot.accounts.first(where: { $0.name.contains("银行") })?.id ?? "bank"
        }
        if lower.contains("现金") {
            return snapshot.accounts.first(where: { $0.name.contains("现金") })?.id ?? "cash"
        }
        return snapshot.accounts.first?.id ?? "wechat"
    }
}
