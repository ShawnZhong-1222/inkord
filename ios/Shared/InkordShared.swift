import AppIntents
import Foundation
import SwiftUI
import UIKit
import WidgetKit

// MARK: - App & Home Screen Widget Synchronized Appearance + Theme

enum InkordAppearanceMode: String, Codable, CaseIterable, Identifiable {
    case system = "system"
    case light = "light"
    case dark = "dark"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    func resolvedScheme(system: ColorScheme) -> ColorScheme {
        preferredColorScheme ?? system
    }
}

enum InkordThemeStyle: String, Codable, CaseIterable, Identifiable {
    case ink = "ink"
    case bamboo = "bamboo"
    case ocean = "ocean"
    case amber = "amber"
    case plum = "plum"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .ink: return "木色工作室"
        case .bamboo: return "青竹森绿"
        case .ocean: return "深海蔚蓝"
        case .amber: return "暖橘焦糖"
        case .plum: return "暮紫霞光"
        }
    }

    var swatchColor: Color {
        switch self {
        case .ink: return StudioPalette.color(0xC18B50)
        case .bamboo: return Color(red: 0.16, green: 0.56, blue: 0.40)
        case .ocean: return Color(red: 0.14, green: 0.46, blue: 0.86)
        case .amber: return Color(red: 0.86, green: 0.46, blue: 0.16)
        case .plum: return Color(red: 0.56, green: 0.34, blue: 0.82)
        }
    }

    func accentColor(for scheme: ColorScheme) -> Color {
        switch self {
        case .ink:
            return scheme == .dark ? StudioPalette.color(0xF4BF77) : StudioPalette.color(0x855022)
        case .bamboo:
            return StudioPalette.color(scheme == .dark ? 0x52C794 : 0x1F8059)
        case .ocean:
            return StudioPalette.color(scheme == .dark ? 0x6BB3FA : 0x1F70D6)
        case .amber:
            return StudioPalette.color(scheme == .dark ? 0xF59E47 : 0xAA5316)
        case .plum:
            return StudioPalette.color(scheme == .dark ? 0xBD8FF5 : 0x8547C7)
        }
    }

    var tintColor: Color {
        switch self {
        case .ink: return Color.studioAccent
        case .bamboo: return StudioPalette.dynamic(0x1F8059, 0x52C794)
        case .ocean: return StudioPalette.dynamic(0x1F70D6, 0x6BB3FA)
        case .amber: return StudioPalette.dynamic(0xAA5316, 0xF59E47)
        case .plum: return StudioPalette.dynamic(0x8547C7, 0xBD8FF5)
        }
    }

    func widgetPaper(for scheme: ColorScheme) -> Color { StudioPalette.floor(scheme) }
    func widgetCard(for scheme: ColorScheme) -> Color { StudioPalette.panel(scheme) }

}

// One native pixel design system, shared with all home widgets.
enum StudioPalette {
    static func color(_ hex: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
    static func floor(_ scheme: ColorScheme) -> Color { color(scheme == .dark ? 0x211B16 : 0xF2E6D2) }
    static func panel(_ scheme: ColorScheme) -> Color { color(scheme == .dark ? 0x30251D : 0xFFF5DF) }
    static func edge(_ scheme: ColorScheme) -> Color { color(scheme == .dark ? 0x806044 : 0xB38A5B) }
    static func ink(_ scheme: ColorScheme) -> Color { color(scheme == .dark ? 0xF8EAD4 : 0x2B2016) }
    static func muted(_ scheme: ColorScheme) -> Color { color(scheme == .dark ? 0xC7AE92 : 0x6B513A) }
    static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }
}
extension Color {
    static let studioFloor = StudioPalette.dynamic(0xF2E6D2, 0x211B16)
    static let studioPanel = StudioPalette.dynamic(0xFFF5DF, 0x30251D)
    static let studioInset = StudioPalette.dynamic(0xE8D3B2, 0x403126)
    static let studioEdge = StudioPalette.dynamic(0xB38A5B, 0x806044)
    static let studioInk = StudioPalette.dynamic(0x2B2016, 0xF8EAD4)
    static let studioMuted = StudioPalette.dynamic(0x6B513A, 0xC7AE92)
    static let studioAccent = StudioPalette.dynamic(0x855022, 0xF4BF77)
}
struct StudioPixelShape: InsettableShape {
    var amount: CGFloat = 0
    func inset(by amount: CGFloat) -> StudioPixelShape { var copy = self; copy.amount += amount; return copy }
    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: amount, dy: amount)
        let c = max(0, min(4, min(r.width, r.height) / 4))
        var p = Path()
        p.move(to: CGPoint(x:r.minX+c,y:r.minY))
        p.addLine(to: CGPoint(x:r.maxX-c,y:r.minY)); p.addLine(to: CGPoint(x:r.maxX-c,y:r.minY+c)); p.addLine(to: CGPoint(x:r.maxX,y:r.minY+c))
        p.addLine(to: CGPoint(x:r.maxX,y:r.maxY-c)); p.addLine(to: CGPoint(x:r.maxX-c,y:r.maxY-c)); p.addLine(to: CGPoint(x:r.maxX-c,y:r.maxY))
        p.addLine(to: CGPoint(x:r.minX+c,y:r.maxY)); p.addLine(to: CGPoint(x:r.minX+c,y:r.maxY-c)); p.addLine(to: CGPoint(x:r.minX,y:r.maxY-c))
        p.addLine(to: CGPoint(x:r.minX,y:r.minY+c)); p.addLine(to: CGPoint(x:r.minX+c,y:r.minY+c)); p.closeSubpath()
        return p
    }
}
extension View {
    func studioTile(_ fill: Color = .studioPanel, edge: Color = .studioEdge) -> some View {
        background(fill, in: StudioPixelShape()).overlay(StudioPixelShape().strokeBorder(edge, lineWidth: 1.5).allowsHitTesting(false))
    }
}
struct StudioBrickPaper: View {
    var paper: Color = .studioFloor
    var edge: Color = .studioEdge
    var framed: Bool = false
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(paper))
            let row: CGFloat = 24, block: CGFloat = 64
            for (n, y) in stride(from: CGFloat(0), to: size.height, by: row).enumerated() {
                context.fill(Path(CGRect(x:0,y:y,width:size.width,height:1)), with: .color(edge.opacity(0.13)))
                for x in stride(from: n.isMultiple(of: 2) ? CGFloat(0) : -block/2, to: size.width, by:block) {
                    context.fill(Path(CGRect(x:x,y:y,width:1,height:row)),with:.color(edge.opacity(0.13)))
                }
            }
            if framed {
                context.stroke(StudioPixelShape().inset(by: 2).path(in: CGRect(origin:.zero,size:size)),with:.color(edge),lineWidth:3)
                context.fill(Path(CGRect(x:8,y:8,width:max(0,size.width-16),height:3)),with:.color(edge.opacity(0.5)))
                context.fill(Path(CGRect(x:8,y:size.height-11,width:max(0,size.width-16),height:3)),with:.color(edge.opacity(0.5)))
            }
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}
struct StudioGlyph: View {
    let kind: String
    var size: CGFloat = 28
    var ink: Color = .studioInk
    private var rows: [String] {
        switch kind {
        case "plus": return ["00000000","00011000","00011000","01111110","01111110","00011000","00011000","00000000"]
        case "check": return ["00000000","00000010","00000110","00001100","01011000","01110000","00100000","00000000"]
        case "pin": return ["00111100","00111100","00011000","01111110","01111110","00011000","00010000","00010000"]
        case "today": return ["01100110","11111111","12222221","13333331","13003031","13333331","13003031","11111111"]
        case "ledger": return ["00111100","01222210","12233221","12322321","12233221","12232221","01222210","00111100"]
        case "wiki": return ["00000000","01110110","01210121","01210121","01210121","01110110","11111111","11111111"]
        case "kitchen": return ["00100100","00100100","00000000","11111110","12222211","12222211","01222100","00111000"]
        default: return ["00111100","01111110","11222211","12033021","12222221","11111111","01000010","01000010"]
        }
    }
    var body: some View {
        Canvas { context, canvasSize in
            let u = min(canvasSize.width,canvasSize.height)/8
            let colors: [Character: Color] = ["1": ink,"2": StudioPalette.color(0xD39A51),"3": StudioPalette.color(0x7DAA75)]
            for (y,row) in rows.enumerated() {
                for (x,pixel) in row.enumerated() {
                    if let c = colors[pixel] { context.fill(Path(CGRect(x:CGFloat(x)*u,y:CGFloat(y)*u,width:u,height:u)),with:.color(c)) }
                }
            }
        }.frame(width:size,height:size).accessibilityHidden(true)
    }
}
struct StudioSegmented<Value: Hashable>: View {
    @Binding var selection: Value
    let choices: [(Value,String)]
    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(choices.indices), id: \.self) { idx in
                Button { selection = choices[idx].0 } label: {
                    Text(choices[idx].1).font(.caption.weight(.bold)).lineLimit(1).minimumScaleFactor(0.68)
                        .foregroundStyle(selection == choices[idx].0 ? Color.studioFloor : Color.studioInk)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .studioTile(selection == choices[idx].0 ? .studioAccent : .studioPanel)
                }.buttonStyle(.plain)
                .accessibilityAddTraits(selection == choices[idx].0 ? .isSelected : [])
            }
        }.padding(3).background(Color.studioInset)
    }
}
enum InkordStudioTimeMode: String, CaseIterable, Identifiable, Codable {
    case auto
    case day
    case sunset
    case night

    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: return "自动"
        case .day: return "白天"
        case .sunset: return "黄昏"
        case .night: return "夜晚"
        }
    }
}

enum InkordPixelAvatar: String, CaseIterable, Identifiable, Codable {
    case ink_cat
    case shiba
    case panda
    case fox
    case frog
    case bunny
    case xiaomo
    case initials

    var id: String { rawValue }

    var label: String {
        switch self {
        case .ink_cat: return "墨猫"
        case .shiba: return "柴犬"
        case .panda: return "熊猫"
        case .fox: return "赤狐"
        case .frog: return "青蛙"
        case .bunny: return "兔兔"
        case .xiaomo: return "小墨"
        case .initials: return "首字"
        }
    }

    var bgColor: Color {
        switch self {
        case .ink_cat: return StudioPalette.color(0x3B2E26)
        case .shiba: return StudioPalette.color(0x4A3520)
        case .panda: return StudioPalette.color(0x2C3A32)
        case .fox: return StudioPalette.color(0x4C291E)
        case .frog: return StudioPalette.color(0x243B2C)
        case .bunny: return StudioPalette.color(0x4A3644)
        case .xiaomo: return StudioPalette.color(0x3B2E26)
        case .initials: return .studioAccent
        }
    }

    var rows: [String] {
        switch self {
        case .ink_cat: return ["01000010","01100110","01111110","11211211","11133111","01111110","00144100","01111110"]
        case .shiba: return ["01100110","01411410","11111111","12311321","12222221","12233221","01222210","00111100"]
        case .panda: return ["01100110","11222211","12222221","12122121","12322321","01211210","00222200","01122110"]
        case .fox: return ["11000011","14100141","11111111","11311311","12211221","01233210","00122100","01122110"]
        case .frog: return ["01100110","12311321","11111111","11111111","14111141","11333311","01222210","00111100"]
        case .bunny: return ["01200210","01200210","01111110","11311311","11122111","01111110","00111100","01111110"]
        case .xiaomo: return ["00111100","01111110","11222211","12433421","12222221","11111111","01000010","01000010"]
        case .initials: return []
        }
    }

    var palette: [Character: Color] {
        switch self {
        case .ink_cat: return ["1": StudioPalette.color(0x1B1512), "2": StudioPalette.color(0xFBBF24), "3": StudioPalette.color(0xF472B6), "4": StudioPalette.color(0xE7D8C5)]
        case .shiba: return ["1": StudioPalette.color(0xC97B36), "2": StudioPalette.color(0xFFF3DC), "3": StudioPalette.color(0x2B2016), "4": StudioPalette.color(0xF4A261)]
        case .panda: return ["1": StudioPalette.color(0x1C1917), "2": StudioPalette.color(0xFAF7F2), "3": StudioPalette.color(0xF472B6)]
        case .fox: return ["1": StudioPalette.color(0xD95B26), "2": StudioPalette.color(0xFFF4E0), "3": StudioPalette.color(0x2B2016), "4": StudioPalette.color(0xF59E47)]
        case .frog: return ["1": StudioPalette.color(0x4CA65B), "2": StudioPalette.color(0x9BE39E), "3": StudioPalette.color(0x1C241D), "4": StudioPalette.color(0xF472B6)]
        case .bunny: return ["1": StudioPalette.color(0xFAF3E6), "2": StudioPalette.color(0xF9A8D4), "3": StudioPalette.color(0x2B2016)]
        case .xiaomo: return ["1": StudioPalette.color(0x2B2016), "2": StudioPalette.color(0xD39A51), "3": StudioPalette.color(0x7DAA75), "4": StudioPalette.color(0x1C140D)]
        case .initials: return [:]
        }
    }
}

struct PixelAvatarView: View {
    let avatar: InkordPixelAvatar
    var initial: String = "墨"
    var size: CGFloat = 44

    var body: some View {
        ZStack {
            avatar.bgColor
            if avatar == .initials {
                Text(String(initial.prefix(1)).uppercased())
                    .font(.system(size: size * 0.44, weight: .bold))
                    .foregroundStyle(Color.studioFloor)
            } else {
                Canvas { context, canvasSize in
                    let pad = canvasSize.width * 0.1
                    let u = (min(canvasSize.width, canvasSize.height) - pad * 2) / 8
                    let pal = avatar.palette
                    for (y, row) in avatar.rows.enumerated() {
                        for (x, ch) in row.enumerated() {
                            if let c = pal[ch] {
                                context.fill(
                                    Path(CGRect(x: pad + CGFloat(x) * u, y: pad + CGFloat(y) * u, width: ceil(u), height: ceil(u))),
                                    with: .color(c)
                                )
                            }
                        }
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(StudioPixelShape())
        .overlay(StudioPixelShape().stroke(Color.studioEdge, lineWidth: 2))
    }
}

struct PixelAvatarPickerStrip: View {
    let selected: InkordPixelAvatar
    var initial: String = "墨"
    let onSelect: (InkordPixelAvatar) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(InkordPixelAvatar.allCases) { item in
                    let isSelected = item == selected
                    Button {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.75)) {
                            onSelect(item)
                        }
                    } label: {
                        VStack(spacing: 4) {
                            PixelAvatarView(avatar: item, initial: initial, size: 42)
                                .overlay(
                                    StudioPixelShape()
                                        .stroke(isSelected ? Color.studioAccent : Color.clear, lineWidth: isSelected ? 2.5 : 0)
                                )
                                .scaleEffect(isSelected ? 1.06 : 1.0)
                            Text(item.label)
                                .font(.caption2.weight(isSelected ? .bold : .medium))
                                .foregroundStyle(isSelected ? Color.studioAccent : Color.studioMuted)
                        }
                        .padding(.vertical, 3)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 2)
        }
    }
}

struct StudioOutlineButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(Color.studioInk)
            .padding(.horizontal,10).padding(.vertical,7).frame(minHeight: 44)
            .studioTile(configuration.isPressed ? .studioInset : .studioPanel)
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.74), value: configuration.isPressed)
    }
}
enum InkordConfig {
    static let defaultBaseURLString = "https://your-inkord-hub.example.com"
    static let baseURL = URL(string: defaultBaseURLString)!
    static var allowedHosts: Set<String> {
        var hosts: Set<String> = []
        if let h = baseURL.host?.lowercased(), !h.isEmpty { hosts.insert(h) }
        if let saved = UserDefaults.standard.string(forKey: "inkord.v5.hubURL"),
           let u = URL(string: saved.trimmingCharacters(in: .whitespacesAndNewlines)),
           let h = u.host?.lowercased(), !h.isEmpty {
            hosts.insert(h)
        }
        return hosts
    }
    static let defaultGroupID = "group.com.zhshly01.inkord"

    /// SideStore / AltStore / BariStore rewrites App Groups during free Apple ID signing and writes
    /// the effective group identifier into `ALTAppGroups` in Info.plist.
    static var resolvedGroupID: String {
        if let groups = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] {
            for id in groups where !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) != nil {
                    return id
                }
            }
            if let first = groups.first, !first.isEmpty {
                return first
            }
        }
        return defaultGroupID
    }
}

struct InkordSummary: Codable, Equatable {
    struct TodoItem: Codable, Equatable {
        let title: String
        let kind: String
        let time: String
        let done: Bool
    }

    struct TodoSummary: Codable, Equatable {
        let available: Bool
        let openCount: Int
        let doneCount: Int
        let eventCount: Int
        let items: [TodoItem]
    }

    struct DishItem: Codable, Equatable {
        let name: String
        let qty: Int
    }

    struct MealEntry: Codable, Equatable {
        let meal: String
        let status: String
        let attention: Bool
        let decide: Bool
        let dishes: [DishItem]
    }

    struct KitchenSummary: Codable, Equatable {
        let available: Bool
        let meals: [MealEntry]
    }

    struct ServerSummary: Codable, Equatable {
        let available: Bool
        let ok: Bool
        let stale: Bool
        let cpu: Int?
        let ram: Int?
        let alerts: [String]
        let sampledAt: Double?
    }

    struct PersonalWidgetSummary: Codable, Equatable {
        let monthExpenseYuan: String
        let openReminders: Int
        let latestSleep: String
    }

    // MARK: - Rich v4.4 Widget Data Payloads (All Optional for Backward Compatibility)

    struct LedgerRecentItem: Codable, Equatable, Identifiable {
        let id: String
        let icon: String
        let title: String
        let note: String
        let account: String
        let amountYuan: String
        let kind: String // "expense" | "income" | "transfer"
        let dayHm: String
    }

    struct LedgerCategoryRankItem: Codable, Equatable, Identifiable {
        let id: String
        let icon: String
        let name: String
        let amountYuan: String
        let percent: Double
    }

    struct LedgerAccountSnapshot: Codable, Equatable, Identifiable {
        let id: String
        let icon: String
        let name: String
        let balanceYuan: String
        let isCredit: Bool
    }

    struct LedgerWidgetData: Codable, Equatable {
        let bookName: String
        let bookIcon: String
        let monthLabel: String
        let todayExpenseYuan: String
        let monthExpenseYuan: String
        let monthIncomeYuan: String
        let monthBalanceYuan: String
        let budgetYuan: String
        let budgetRemainYuan: String
        let budgetRatio: Double
        let isOverBudget: Bool
        let netAssetsYuan: String
        let totalAssetsYuan: String
        let totalDebtYuan: String
        let recentEntries: [LedgerRecentItem]
        let topCategories: [LedgerCategoryRankItem]
        let topAccounts: [LedgerAccountSnapshot]
    }

    struct ReminderWidgetItem: Codable, Equatable, Identifiable {
        let id: String
        let title: String
        let listName: String
        let dueDate: String
        var dueTime: String? = nil
        var repeatLabel: String? = nil
        var isToday: Bool? = nil
        var isOverdue: Bool? = nil

        init(
            id: String,
            title: String,
            listName: String,
            dueDate: String,
            dueTime: String? = nil,
            repeatLabel: String? = nil,
            isToday: Bool? = nil,
            isOverdue: Bool? = nil
        ) {
            self.id = id
            self.title = title
            self.listName = listName
            self.dueDate = dueDate
            self.dueTime = dueTime
            self.repeatLabel = repeatLabel
            self.isToday = isToday
            self.isOverdue = isOverdue
        }

        func isTodayItem(summaryDay: String) -> Bool {
            if let explicit = isToday { return explicit }
            let d = dueDate.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !d.isEmpty else { return false }
            let todayShort = summaryDay.count >= 10 ? String(summaryDay.dropFirst(5)) : summaryDay
            if d.count == 5 && todayShort.count == 5 { return d <= todayShort }
            return d <= summaryDay
        }
    }

    struct WikiNoteWidgetItem: Codable, Equatable, Identifiable {
        let id: String
        let title: String
        let folder: String
        let snippet: String
        let pinned: Bool
        let updatedText: String
    }

    struct CalendarDayBadge: Codable, Equatable {
        let day: String    // YYYY-MM-DD
        let badge: String  // "休" | "班" | "工" | "行"
        let kind: String   // "holiday" | "off" | "workday" | "event"
        let title: String
    }

    let day: String
    let weekday: String
    let generatedAt: Double
    let version: String?
    let todos: TodoSummary
    let kitchen: KitchenSummary
    let server: ServerSummary
    let personal: PersonalWidgetSummary?
    let ledger: LedgerWidgetData?
    let reminderItems: [ReminderWidgetItem]?
    let wikiNotes: [WikiNoteWidgetItem]?
    let calendarMarkedDays: [String]?
    let calendarBadges: [CalendarDayBadge]?

    init(
        day: String,
        weekday: String,
        generatedAt: Double,
        version: String?,
        todos: TodoSummary,
        kitchen: KitchenSummary,
        server: ServerSummary,
        personal: PersonalWidgetSummary?,
        ledger: LedgerWidgetData? = nil,
        reminderItems: [ReminderWidgetItem]? = nil,
        wikiNotes: [WikiNoteWidgetItem]? = nil,
        calendarMarkedDays: [String]? = nil,
        calendarBadges: [CalendarDayBadge]? = nil
    ) {
        self.day = day
        self.weekday = weekday
        self.generatedAt = generatedAt
        self.version = version
        self.todos = todos
        self.kitchen = kitchen
        self.server = server
        self.personal = personal
        self.ledger = ledger
        self.reminderItems = reminderItems
        self.wikiNotes = wikiNotes
        self.calendarMarkedDays = calendarMarkedDays
        self.calendarBadges = calendarBadges
    }

    var shortDate: String {
        let parts = day.split(separator: "-")
        if parts.count == 3 {
            return "\(parts[1])/\(parts[2])"
        }
        return day
    }

    var updatedTimeText: String {
        let date = Date(timeIntervalSince1970: generatedAt / 1000.0)
        let fmt = DateFormatter()
        fmt.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        fmt.dateFormat = "HH:mm"
        return fmt.string(from: date)
    }

    static let placeholder = InkordSummary(
        day: "2026-12-30",
        weekday: "周三",
        generatedAt: Date().timeIntervalSince1970 * 1000.0,
        version: "5.7.0",
        todos: TodoSummary(
            available: true,
            openCount: 2,
            doneCount: 1,
            eventCount: 1,
            items: [
                TodoItem(title: "核对本周资料归档", kind: "todo", time: "10:00", done: false),
                TodoItem(title: "晚间整理知识库", kind: "event", time: "20:00", done: false),
                TodoItem(title: "补充采购清单", kind: "todo", time: "", done: false)
            ]
        ),
        kitchen: KitchenSummary(
            available: true,
            meals: [
                MealEntry(
                    meal: "晚餐",
                    status: "已接单",
                    attention: false,
                    decide: false,
                    dishes: [
                        DishItem(name: "番茄炒蛋", qty: 1),
                        DishItem(name: "青椒肉丝", qty: 1)
                    ]
                )
            ]
        ),
        server: ServerSummary(
            available: false,
            ok: true,
            stale: false,
            cpu: nil,
            ram: nil,
            alerts: [],
            sampledAt: nil
        ),
        personal: PersonalWidgetSummary(
            monthExpenseYuan: "1680.50",
            openReminders: 2,
            latestSleep: ""
        ),
        ledger: LedgerWidgetData(
            bookName: "个人账本",
            bookIcon: "icon:book",
            monthLabel: "12月",
            todayExpenseYuan: "45.50",
            monthExpenseYuan: "1680.50",
            monthIncomeYuan: "6500.00",
            monthBalanceYuan: "4819.50",
            budgetYuan: "3000.00",
            budgetRemainYuan: "1319.50",
            budgetRatio: 0.56,
            isOverBudget: false,
            netAssetsYuan: "5465.52",
            totalAssetsYuan: "8162.35",
            totalDebtYuan: "2696.83",
            recentEntries: [
                LedgerRecentItem(id: "r1", icon: "icon:meal", title: "餐饮 · 三餐", note: "午饭", account: "日用卡", amountYuan: "25.50", kind: "expense", dayHm: "12-29 12:15"),
                LedgerRecentItem(id: "r2", icon: "icon:drink", title: "餐饮 · 饮料", note: "瑞幸咖啡", account: "微信", amountYuan: "19.90", kind: "expense", dayHm: "12-29 09:30"),
                LedgerRecentItem(id: "r3", icon: "icon:metro", title: "交通 · 地铁", note: "通勤", account: "支付宝", amountYuan: "6.00", kind: "expense", dayHm: "12-28 18:40")
            ],
            topCategories: [
                LedgerCategoryRankItem(id: "c1", icon: "icon:food", name: "餐饮", amountYuan: "860.00", percent: 0.51),
                LedgerCategoryRankItem(id: "c2", icon: "icon:life", name: "生活", amountYuan: "420.50", percent: 0.25),
                LedgerCategoryRankItem(id: "c3", icon: "icon:transit", name: "交通", amountYuan: "210.00", percent: 0.13),
                LedgerCategoryRankItem(id: "c4", icon: "icon:fun", name: "娱乐", amountYuan: "190.00", percent: 0.11)
            ],
            topAccounts: [
                LedgerAccountSnapshot(id: "a1", icon: "icon:bank", name: "存钱卡", balanceYuan: "6000.00", isCredit: false),
                LedgerAccountSnapshot(id: "a2", icon: "icon:alipay", name: "余额宝", balanceYuan: "1000.00", isCredit: false),
                LedgerAccountSnapshot(id: "a3", icon: "icon:bank", name: "日用卡", balanceYuan: "1148.35", isCredit: false),
                LedgerAccountSnapshot(id: "a4", icon: "icon:credit", name: "白条", balanceYuan: "-2696.83", isCredit: true)
            ]
        ),
        reminderItems: [
            ReminderWidgetItem(id: "rem1", title: "续签墨序 App 证书", listName: "提醒事项", dueDate: "12-30", isToday: true, isOverdue: false),
            ReminderWidgetItem(id: "rem2", title: "买猫砂和猫粮", listName: "采购", dueDate: "01-08", isToday: false, isOverdue: false)
        ],
        wikiNotes: [
            WikiNoteWidgetItem(id: "w1", title: "本周待办与复盘", folder: "日常", snippet: "整理本月账单分类、更新小组件布局、备忘清单…", pinned: true, updatedText: "12-29"),
            WikiNoteWidgetItem(id: "w2", title: "手冲咖啡比例笔记", folder: "生活", snippet: "粉水比 1:15，92°C 水温，闷蒸 30 秒…", pinned: false, updatedText: "12-28")
        ]
    )
}

enum InkordStore {
    private static let defaultsKey = "inkord.widget.summary.v1"
    private static let fileName = "inkord-widget-summary.json"

    private static var containerFileURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: InkordConfig.resolvedGroupID)?
            .appendingPathComponent(fileName)
    }

    @discardableResult
    static func save(jsonData: Data) -> Bool {
        guard (try? JSONDecoder().decode(InkordSummary.self, from: jsonData)) != nil else {
            return false
        }
        var wrote = false
        if let fileURL = containerFileURL {
            if (try? jsonData.write(to: fileURL, options: .atomic)) != nil {
                wrote = true
            }
        }
        if let defaults = UserDefaults(suiteName: InkordConfig.resolvedGroupID) {
            defaults.set(jsonData, forKey: defaultsKey)
            wrote = true
        }
        return wrote
    }

    static func load() -> InkordSummary? {
        if let fileURL = containerFileURL,
           let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(InkordSummary.self, from: data) {
            return decoded
        }
        if let defaults = UserDefaults(suiteName: InkordConfig.resolvedGroupID),
           let data = defaults.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode(InkordSummary.self, from: data) {
            return decoded
        }
        return nil
    }

    private static let completedQueueKey = "inkord.widget.completedReminders.v1"

    static func consumeWidgetCompletedReminderIds() -> [String] {
        guard let defaults = UserDefaults(suiteName: InkordConfig.resolvedGroupID) else { return [] }
        let ids = defaults.stringArray(forKey: completedQueueKey) ?? []
        if !ids.isEmpty {
            defaults.removeObject(forKey: completedQueueKey)
        }
        return ids
    }

    static func markReminderCompletedFromWidget(id: String) {
        if let defaults = UserDefaults(suiteName: InkordConfig.resolvedGroupID) {
            var q = defaults.stringArray(forKey: completedQueueKey) ?? []
            if !q.contains(id) {
                q.append(id)
                defaults.set(q, forKey: completedQueueKey)
            }
        }
        if let current = load() {
            let completedItem = (current.reminderItems ?? []).first(where: { $0.id == id })
            let remaining = (current.reminderItems ?? []).filter { $0.id != id }
            let nextOpen = max(0, (current.personal?.openReminders ?? remaining.count) - 1)
            let updatedPersonal = InkordSummary.PersonalWidgetSummary(
                monthExpenseYuan: current.personal?.monthExpenseYuan ?? "0.00",
                openReminders: min(nextOpen, remaining.count == 0 ? 0 : nextOpen),
                latestSleep: current.personal?.latestSleep ?? ""
            )
            let wasToday = completedItem?.isTodayItem(summaryDay: current.day) ?? false
            let updatedTodos: InkordSummary.TodoSummary = {
                guard wasToday, let title = completedItem?.title else { return current.todos }
                let filtered = current.todos.items.filter { $0.title != title }
                return InkordSummary.TodoSummary(
                    available: current.todos.available,
                    openCount: max(0, current.todos.openCount - 1),
                    doneCount: current.todos.doneCount + 1,
                    eventCount: current.todos.eventCount,
                    items: filtered
                )
            }()
            let updated = InkordSummary(
                day: current.day,
                weekday: current.weekday,
                generatedAt: Date().timeIntervalSince1970 * 1000.0,
                version: current.version,
                todos: updatedTodos,
                kitchen: current.kitchen,
                server: current.server,
                personal: updatedPersonal,
                ledger: current.ledger,
                reminderItems: remaining,
                wikiNotes: current.wikiNotes,
                calendarMarkedDays: current.calendarMarkedDays
            )
            if let data = try? JSONEncoder().encode(updated) {
                save(jsonData: data)
            }
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: - Appearance & Theme Persistence (Shared Across App & All Widgets)

    private static let appearanceKey = "inkord.v5.appearanceMode"
    private static let themeKey = "inkord.v5.themeStyle"
    private static let studioTimeModeKey = "inkord.v6.studioTimeMode"
    private static let userAvatarKey = "inkord.v6.userAvatar"

    static func saveStudioTimeMode(_ mode: InkordStudioTimeMode) {
        UserDefaults.standard.set(mode.rawValue, forKey: studioTimeModeKey)
    }

    static func loadStudioTimeMode() -> InkordStudioTimeMode {
        let raw = UserDefaults.standard.string(forKey: studioTimeModeKey) ?? InkordStudioTimeMode.auto.rawValue
        return InkordStudioTimeMode(rawValue: raw) ?? .auto
    }

    static func saveUserAvatar(_ avatar: InkordPixelAvatar) {
        UserDefaults.standard.set(avatar.rawValue, forKey: userAvatarKey)
    }

    static func loadUserAvatar() -> InkordPixelAvatar {
        let raw = UserDefaults.standard.string(forKey: userAvatarKey) ?? InkordPixelAvatar.ink_cat.rawValue
        return InkordPixelAvatar(rawValue: raw) ?? .ink_cat
    }

    static func saveAppearanceMode(_ mode: InkordAppearanceMode) {
        UserDefaults.standard.set(mode.rawValue, forKey: appearanceKey)
        if let defaults = UserDefaults(suiteName: InkordConfig.resolvedGroupID) {
            defaults.set(mode.rawValue, forKey: appearanceKey)
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func loadAppearanceMode() -> InkordAppearanceMode {
        let raw = UserDefaults(suiteName: InkordConfig.resolvedGroupID)?.string(forKey: appearanceKey)
            ?? UserDefaults.standard.string(forKey: appearanceKey)
            ?? InkordAppearanceMode.system.rawValue
        return InkordAppearanceMode(rawValue: raw) ?? .system
    }

    static func saveThemeStyle(_ style: InkordThemeStyle) {
        UserDefaults.standard.set(style.rawValue, forKey: themeKey)
        if let defaults = UserDefaults(suiteName: InkordConfig.resolvedGroupID) {
            defaults.set(style.rawValue, forKey: themeKey)
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func loadThemeStyle() -> InkordThemeStyle {
        let raw = UserDefaults(suiteName: InkordConfig.resolvedGroupID)?.string(forKey: themeKey)
            ?? UserDefaults.standard.string(forKey: themeKey)
            ?? InkordThemeStyle.ink.rawValue
        return InkordThemeStyle(rawValue: raw) ?? .ink
    }
}

struct CompleteReminderWidgetIntent: AppIntent {
    static var title: LocalizedStringResource = "在桌面小组件勾选完成提醒"
    static var isDiscoverable: Bool = false

    @Parameter(title: "提醒 ID")
    var reminderId: String

    init() { self.reminderId = "" }
    init(reminderId: String) { self.reminderId = reminderId }

    func perform() async throws -> some IntentResult {
        if !reminderId.isEmpty {
            InkordStore.markReminderCompletedFromWidget(id: reminderId)
        }
        return .result()
    }
}

enum InkordRoute {
    struct Shortcut: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let path: String
    }

    static let shortcuts: [Shortcut] = [
        Shortcut(id: "ledger_add", title: "记一笔", symbol: "plus.circle.fill", path: "/wiki/personal#ledger-add"),
        Shortcut(id: "ledger", title: "账单", symbol: "yensign.circle", path: "/wiki/personal#ledger"),
        Shortcut(id: "wiki", title: "知识库", symbol: "book.closed", path: "/wiki"),
        Shortcut(id: "chat", title: "对话", symbol: "sparkles", path: "/wiki/chat")
    ]

    static func deepLinkURL(path: String) -> URL {
        var components = URLComponents()
        components.scheme = "inkord"
        components.host = "open"
        components.queryItems = [URLQueryItem(name: "path", value: path)]
        return components.url ?? URL(string: "inkord://open?path=/wiki/today")!
    }

    static func resolveDeepLink(_ url: URL) -> URL? {
        guard url.scheme?.lowercased() == "inkord" else { return nil }
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let rawPath = components.queryItems?.first(where: { $0.name == "path" })?.value else {
            return InkordConfig.baseURL.appendingPathComponent("wiki/today")
        }
        let cleaned = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.hasPrefix("/"),
              !cleaned.hasPrefix("//"),
              !cleaned.contains(".."),
              !cleaned.contains("\\") else {
            return nil
        }
        return URL(string: cleaned, relativeTo: InkordConfig.baseURL)?.absoluteURL
    }
}
