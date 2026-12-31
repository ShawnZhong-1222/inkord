import SwiftUI
import WidgetKit

// MARK: - Shared Timeline Entry, Provider & Adaptive Palette

struct InkordEntry: TimelineEntry {
    let date: Date
    let summary: InkordSummary?
    let isPlaceholder: Bool
    let appearance: InkordAppearanceMode
    let theme: InkordThemeStyle
}

struct InkordProvider: TimelineProvider {
    func placeholder(in context: Context) -> InkordEntry {
        InkordEntry(
            date: Date(),
            summary: .placeholder,
            isPlaceholder: true,
            appearance: InkordStore.loadAppearanceMode(),
            theme: InkordStore.loadThemeStyle()
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (InkordEntry) -> Void) {
        let saved = InkordStore.load()
        completion(InkordEntry(
            date: Date(),
            summary: saved ?? .placeholder,
            isPlaceholder: saved == nil,
            appearance: InkordStore.loadAppearanceMode(),
            theme: InkordStore.loadThemeStyle()
        ))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<InkordEntry>) -> Void) {
        let now = Date()
        let entry = InkordEntry(
            date: now,
            summary: InkordStore.load(),
            isPlaceholder: false,
            appearance: InkordStore.loadAppearanceMode(),
            theme: InkordStore.loadThemeStyle()
        )
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: now)
            ?? now.addingTimeInterval(1800)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }
}

private struct InkPalette {
    let scheme: ColorScheme
    let theme: InkordThemeStyle

    init(scheme: ColorScheme, theme: InkordThemeStyle = .ink) {
        self.scheme = scheme
        self.theme = theme
    }

    var paper: Color { theme.widgetPaper(for: scheme) }
    var card: Color { theme.widgetCard(for: scheme) }
    var ink: Color {
        StudioPalette.ink(scheme)
    }
    var muted: Color {
        StudioPalette.muted(scheme)
    }
    var line: Color {
        StudioPalette.edge(scheme).opacity(0.55)
    }
    var ok: Color {
        scheme == .dark ? Color(red: 0.36, green: 0.78, blue: 0.54) : Color(red: 0.14, green: 0.50, blue: 0.32)
    }
    var warn: Color {
        scheme == .dark ? Color(red: 0.94, green: 0.44, blue: 0.37) : Color(red: 0.78, green: 0.22, blue: 0.17)
    }
    var accent: Color {
        theme.accentColor(for: scheme)
    }
}

// Static pixel corner trim; preserves widget clipping and lock-screen behavior.
private struct PixelWidgetPaper: View {
    let palette: InkPalette
    var body: some View {
        ZStack {
            StudioBrickPaper(paper: palette.paper, edge: StudioPalette.edge(palette.scheme), framed: true)
            VStack {
                HStack {
                    pixelCorner
                    Spacer()
                    pixelCorner.rotationEffect(.degrees(90))
                }
                Spacer()
                HStack {
                    pixelCorner.rotationEffect(.degrees(270))
                    Spacer()
                    pixelCorner.rotationEffect(.degrees(180))
                }
            }
            .padding(4)
            .accessibilityHidden(true)
        }
    }
    private var pixelCorner: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(palette.accent).frame(width: 15, height: 3)
            Rectangle().fill(palette.accent).frame(width: 3, height: 15)
            Rectangle().fill(palette.accent.opacity(0.65)).frame(width: 3, height: 3).offset(x: 6, y: 6)
        }
        .frame(width: 15, height: 15, alignment: .topLeading)
    }
}

private let widgetCategoryColors: [Color] = [
    .blue, .orange, .green, .purple, .pink
]

// MARK: - Widget 1: 账单与预算 (Home Small/Medium + Lock Screen Rectangular/Circular)

struct LedgerBudgetWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    let entry: InkordEntry

    private var palette: InkPalette {
        InkPalette(scheme: entry.appearance.resolvedScheme(system: scheme), theme: entry.theme)
    }
    private var ledger: InkordSummary.LedgerWidgetData? { entry.summary?.ledger }

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                smallView
            case .systemMedium:
                mediumView
            case .accessoryRectangular:
                lockRectView
            case .accessoryCircular:
                lockCircularView
            default:
                mediumView
            }
        }
        .foregroundStyle(palette.ink)
        .containerBackground(for: .widget) {
            if family == .accessoryRectangular || family == .accessoryCircular {
                Color.clear
            } else {
                PixelWidgetPaper(palette: palette)
            }
        }
    }

    private var smallView: some View {
        let l = ledger
        let hasBudget = (l?.budgetYuan ?? "0.00") != "0.00"
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                LedgerIconBadge(rawIcon: l?.bookIcon ?? "icon:book", name: l?.bookName ?? "账本", size: 13, style: .plain)
                Text("\(l?.monthLabel ?? "本月")账单")
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .lineLimit(1)
                Spacer()
                StudioGlyph(kind: "plus", size: 14, ink: palette.ink)
                    .font(.system(size: 14))
                    .foregroundStyle(palette.ink)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("本月支出")
                    .font(.system(size: 10))
                    .foregroundStyle(palette.muted)
                Text("¥\(l?.monthExpenseYuan ?? entry.summary?.personal?.monthExpenseYuan ?? "0.00")")
                    .font(.system(size: 20, weight: .bold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            }

            HStack {
                Text("今日 ¥\(l?.todayExpenseYuan ?? "0.00")")
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(palette.muted)
                Spacer()
            }

            Spacer(minLength: 2)

            if hasBudget, let l {
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(l.isOverBudget ? "超支 ¥\(l.budgetRemainYuan.replacingOccurrences(of: "-", with: ""))" : "余 ¥\(l.budgetRemainYuan)")
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(l.isOverBudget ? palette.warn : palette.muted)
                        Spacer()
                        Text("\(Int(min(999, l.budgetRatio * 100)))%")
                            .font(.system(size: 9.5).monospacedDigit())
                            .foregroundStyle(palette.muted)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Rectangle().fill(palette.line)
                            StudioPixelShape()
                                .fill(l.isOverBudget ? palette.warn : palette.ink)
                                .frame(width: max(4, geo.size.width * min(1.0, l.budgetRatio)))
                        }
                    }
                    .frame(height: 5)
                }
            } else {
                Text("点击快速记一笔")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.muted)
            }
        }
        .widgetURL(InkordRoute.deepLinkURL(path: "/wiki/personal#ledger-add"))
    }

    private var mediumView: some View {
        let l = ledger
        let hasBudget = (l?.budgetYuan ?? "0.00") != "0.00"
        return VStack(spacing: 8) {
            HStack(spacing: 5) {
                LedgerIconBadge(rawIcon: l?.bookIcon ?? "icon:book", name: l?.bookName ?? "账本", size: 14, style: .plain)
                Text("\(l?.bookName ?? "记账本") · \(l?.monthLabel ?? "本月")")
                    .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                Spacer()
                Link(destination: InkordRoute.deepLinkURL(path: "/wiki/personal#ledger-add")) {
                    HStack(spacing: 3) {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                        Text("记一笔")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                    }
                    .foregroundStyle(palette.paper)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(palette.ink, in: StudioPixelShape())
                }
            }

            HStack(spacing: 10) {
                // Left: Month KPIs & Budget
                Link(destination: InkordRoute.deepLinkURL(path: "/wiki/personal#ledger")) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("本月支出")
                            .font(.system(size: 10))
                            .foregroundStyle(palette.muted)
                        Text("¥\(l?.monthExpenseYuan ?? "0.00")")
                            .font(.system(size: 19, weight: .bold).monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)

                        HStack(spacing: 8) {
                            Text("今日 ¥\(l?.todayExpenseYuan ?? "0.00")")
                            Text("收 ¥\(l?.monthIncomeYuan ?? "0.00")")
                        }
                        .font(.system(size: 9.5).monospacedDigit())
                        .foregroundStyle(palette.muted)
                        .lineLimit(1)

                        Spacer(minLength: 2)

                        if hasBudget, let l {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(l.isOverBudget ? "超支 ¥\(l.budgetRemainYuan.replacingOccurrences(of: "-", with: ""))" : "预算余 ¥\(l.budgetRemainYuan)")
                                    .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(l.isOverBudget ? palette.warn : palette.muted)
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Rectangle().fill(palette.line)
                                        StudioPixelShape()
                                            .fill(l.isOverBudget ? palette.warn : palette.ink)
                                            .frame(width: max(4, geo.size.width * min(1.0, l.budgetRatio)))
                                    }
                                }
                                .frame(height: 5)
                            }
                        } else {
                            Text("结余 ¥\(l?.monthBalanceYuan ?? "0.00")")
                                .font(.system(size: 10, weight: .medium).monospacedDigit())
                                .foregroundStyle(palette.muted)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(9)
                    .studioTile(palette.card, edge: palette.line)
                }

                // Right: Recent 3 Entries
                Link(destination: InkordRoute.deepLinkURL(path: "/wiki/personal#ledger")) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("最近流水")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.muted)
                        if let recents = l?.recentEntries, !recents.isEmpty {
                            ForEach(recents.prefix(3)) { row in
                                HStack(spacing: 5) {
                                    LedgerIconBadge(rawIcon: row.icon, name: row.title, size: 17, style: .circle)
                                    Text(row.note.isEmpty ? row.title : row.note)
                                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                                        .lineLimit(1)
                                    Spacer(minLength: 2)
                                    Text((row.kind == "income" ? "+" : "-") + row.amountYuan)
                                        .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                                        .foregroundStyle(row.kind == "income" ? palette.ok : palette.ink)
                                }
                            }
                        } else {
                            Spacer()
                            Text("暂无记录，点右上角记一笔")
                                .font(.system(size: 10.5))
                                .foregroundStyle(palette.muted)
                            Spacer()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(9)
                    .studioTile(palette.card, edge: palette.line)
                }
            }
        }
    }

    private var lockRectView: some View {
        let l = ledger
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Image(systemName: "yensign.circle.fill")
                    .font(.system(size: 11))
                Text("墨序 · \(l?.monthLabel ?? "本月")支出")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
            }
            Text("¥\(l?.monthExpenseYuan ?? "0.00")")
                .font(.system(size: 17, weight: .bold).monospacedDigit())
            Text("今日 ¥\(l?.todayExpenseYuan ?? "0.00") · 净资产 ¥\(l?.netAssetsYuan ?? "0.00")")
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(InkordRoute.deepLinkURL(path: "/wiki/personal#ledger-add"))
    }

    private var lockCircularView: some View {
        let ratio = min(1.0, max(0.0, ledger?.budgetRatio ?? 0.0))
        return Gauge(value: ratio) {
            Image(systemName: "yensign")
        } currentValueLabel: {
            Text("\(Int((ledger?.budgetRatio ?? 0) * 100))%")
                .font(.system(size: 11, weight: .bold).monospacedDigit())
        }
        .gaugeStyle(.accessoryCircular)
        .widgetURL(InkordRoute.deepLinkURL(path: "/wiki/personal#ledger-add"))
    }
}

struct InkordLedgerBudgetWidget: Widget {
    let kind = "InkordLedgerBudgetWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: InkordProvider()) { entry in
            LedgerBudgetWidgetView(entry: entry)
        }
        .configurationDisplayName("墨序 · 账单与预算")
        .description("实时查看今日/本月支出、预算进度与最近账单，支持一键直达记一笔与锁屏显示。")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
    }
}

// MARK: - Widget 2: 资产与账户概览 (Small / Medium)

struct AssetsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    let entry: InkordEntry

    private var palette: InkPalette {
        InkPalette(scheme: entry.appearance.resolvedScheme(system: scheme), theme: entry.theme)
    }
    private var ledger: InkordSummary.LedgerWidgetData? { entry.summary?.ledger }

    var body: some View {
        Group {
            if family == .systemSmall {
                smallView
            } else {
                mediumView
            }
        }
        .foregroundStyle(palette.ink)
        .containerBackground(for: .widget) { PixelWidgetPaper(palette: palette) }
        .widgetURL(InkordRoute.deepLinkURL(path: "/wiki/personal#assets"))
    }

    private var smallView: some View {
        let l = ledger
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                StudioGlyph(kind: "ledger", size: 14, ink: palette.ink)
                    .font(.system(size: 11))
                    .foregroundStyle(palette.accent)
                Text("我的资产")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                Spacer()
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("净资产")
                    .font(.system(size: 10))
                    .foregroundStyle(palette.muted)
                Text("¥\(l?.netAssetsYuan ?? "0.00")")
                    .font(.system(size: 19, weight: .bold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            }

            Spacer(minLength: 2)

            VStack(spacing: 4) {
                let assetsVal = Double(l?.totalAssetsYuan ?? "0") ?? 0
                let debtVal = Double(l?.totalDebtYuan ?? "0") ?? 0
                let denom = max(0.01, assetsVal + debtVal)
                let assetRatio = CGFloat(min(1.0, max(0.08, assetsVal / denom)))
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        Rectangle().fill(palette.ok).frame(width: max(4, geo.size.width * assetRatio - 1))
                        if debtVal > 0 {
                            Rectangle().fill(palette.warn)
                        }
                    }
                }
                .frame(height: 4)

                HStack {
                    Text("总资产").font(.system(size: 10)).foregroundStyle(palette.muted)
                    Spacer()
                    Text("¥\(l?.totalAssetsYuan ?? "0.00")").font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                }
                HStack {
                    Text("总负债").font(.system(size: 10)).foregroundStyle(palette.muted)
                    Spacer()
                    Text("¥\(l?.totalDebtYuan ?? "0.00")")
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle((l?.totalDebtYuan ?? "0.00") == "0.00" ? palette.muted : palette.warn)
                }
            }
            .padding(8)
            .studioTile(palette.card, edge: palette.line)
        }
    }

    private var mediumView: some View {
        let l = ledger
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    StudioGlyph(kind: "ledger", size: 14, ink: palette.ink)
                        .font(.system(size: 11))
                        .foregroundStyle(palette.accent)
                    Text("净资产概览")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                }
                Text("¥\(l?.netAssetsYuan ?? "0.00")")
                    .font(.system(size: 20, weight: .bold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                Spacer(minLength: 2)
                let assetsVal = Double(l?.totalAssetsYuan ?? "0") ?? 0
                let debtVal = Double(l?.totalDebtYuan ?? "0") ?? 0
                let denom = max(0.01, assetsVal + debtVal)
                let assetRatio = CGFloat(min(1.0, max(0.08, assetsVal / denom)))
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        Rectangle().fill(palette.ok).frame(width: max(4, geo.size.width * assetRatio - 1))
                        if debtVal > 0 { Rectangle().fill(palette.warn) }
                    }
                }
                .frame(height: 4)
                VStack(alignment: .leading, spacing: 3) {
                    Text("总资产 ¥\(l?.totalAssetsYuan ?? "0.00")")
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(palette.muted)
                    Text("总负债 ¥\(l?.totalDebtYuan ?? "0.00")")
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .foregroundStyle((l?.totalDebtYuan ?? "0.00") == "0.00" ? palette.muted : palette.warn)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(10)
            .studioTile(palette.card, edge: palette.line)

            VStack(alignment: .leading, spacing: 6) {
                Text("主要账户")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.muted)
                if let accts = l?.topAccounts, !accts.isEmpty {
                    ForEach(accts.prefix(4)) { a in
                        HStack(spacing: 5) {
                            LedgerIconBadge(rawIcon: a.icon, name: a.name, size: 17, style: .circle)
                            Text(a.name)
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .lineLimit(1)
                            Spacer(minLength: 2)
                            Text("¥\(a.balanceYuan)")
                                .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                                .foregroundStyle(a.balanceYuan.hasPrefix("-") ? palette.warn : palette.ink)
                        }
                    }
                } else {
                    Spacer()
                    Text("打开墨序配置账户")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.muted)
                    Spacer()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(10)
            .studioTile(palette.card, edge: palette.line)
        }
    }
}

struct InkordAssetsWidget: Widget {
    let kind = "InkordAssetsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: InkordProvider()) { entry in
            AssetsWidgetView(entry: entry)
        }
        .configurationDisplayName("墨序 · 资产与账户")
        .description("随时查看净资产、总资产、总负债与主要账户实时余额。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Widget 3: 消费分类排行 (Small / Medium)

struct CategoryRankWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    let entry: InkordEntry

    private var palette: InkPalette {
        InkPalette(scheme: entry.appearance.resolvedScheme(system: scheme), theme: entry.theme)
    }
    private var ledger: InkordSummary.LedgerWidgetData? { entry.summary?.ledger }

    var body: some View {
        let l = ledger
        let cats = l?.topCategories ?? []
        let limit = family == .systemSmall ? 3 : 4

        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("\(l?.monthLabel ?? "本月")消费排行")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                Spacer()
                Text("共 ¥\(l?.monthExpenseYuan ?? "0.00")")
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(palette.muted)
            }

            if cats.isEmpty {
                Spacer()
                Text("本月暂无支出分类数据")
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.muted)
                Spacer()
            } else {
                VStack(spacing: family == .systemSmall ? 7 : 6) {
                    ForEach(Array(cats.prefix(limit).enumerated()), id: \.element.id) { idx, item in
                        let barColor = idx == 0 ? palette.accent : widgetCategoryColors[idx % widgetCategoryColors.count]
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 5) {
                                LedgerIconBadge(rawIcon: item.icon, name: item.name, size: 16, style: .circle)
                                Text(item.name)
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .lineLimit(1)
                                Spacer()
                                Text("¥\(item.amountYuan)")
                                    .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                                if family == .systemMedium {
                                    Text("\(Int((item.percent * 100).rounded()))%")
                                        .font(.system(size: 10).monospacedDigit())
                                        .foregroundStyle(palette.muted)
                                        .frame(width: 28, alignment: .trailing)
                                }
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Rectangle().fill(palette.line)
                                    StudioPixelShape()
                                        .fill(barColor)
                                        .frame(width: max(4, geo.size.width * min(1.0, item.percent)))
                                }
                            }
                            .frame(height: 5)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(palette.ink)
        .containerBackground(for: .widget) { PixelWidgetPaper(palette: palette) }
        .widgetURL(InkordRoute.deepLinkURL(path: "/wiki/personal#stats"))
    }
}

struct InkordCategoryRankWidget: Widget {
    let kind = "InkordCategoryRankWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: InkordProvider()) { entry in
            CategoryRankWidgetView(entry: entry)
        }
        .configurationDisplayName("墨序 · 消费分类排行")
        .description("一眼看清本月花钱最多的前几大消费分类及占比，点击直达统计页。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Widget 4: 快捷记账与墨序入口 (Small / Medium)

struct QuickActionsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    let entry: InkordEntry

    private var palette: InkPalette {
        InkPalette(scheme: entry.appearance.resolvedScheme(system: scheme), theme: entry.theme)
    }

    var body: some View {
        VStack(spacing: 8) {
            if family == .systemMedium {
                HStack {
                    Text("墨序快捷面板")
                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                    Spacer()
                    Text("今日 ¥\(entry.summary?.ledger?.todayExpenseYuan ?? "0.00") · 今日事项 \(entry.summary?.todos.openCount ?? 0)")
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(palette.muted)
                }

                HStack(spacing: 8) {
                    actionTile(title: "记一笔", icon: "plus.circle.fill", color: palette.accent, path: "/wiki/personal#ledger-add")
                    actionTile(title: "日历", icon: "calendar", color: .orange, path: "/wiki/today#calendar")
                    actionTile(title: "写笔记", icon: "square.and.pencil", color: .green, path: "/wiki#new")
                    actionTile(title: "问 AI", icon: "sparkles", color: .purple, path: "/wiki/chat")
                }
            } else {
                VStack(spacing: 7) {
                    HStack(spacing: 7) {
                        actionTile(title: "记一笔", icon: "plus.circle.fill", color: palette.accent, path: "/wiki/personal#ledger-add")
                        actionTile(title: "日历", icon: "calendar", color: .orange, path: "/wiki/today#calendar")
                    }
                    HStack(spacing: 7) {
                        actionTile(title: "写笔记", icon: "square.and.pencil", color: .green, path: "/wiki#new")
                        actionTile(title: "问 AI", icon: "sparkles", color: .purple, path: "/wiki/chat")
                    }
                }
            }
        }
        .foregroundStyle(palette.ink)
        .containerBackground(for: .widget) { PixelWidgetPaper(palette: palette) }
    }

    private func actionTile(title: String, icon: String, color: Color, path: String) -> some View {
        Link(destination: InkordRoute.deepLinkURL(path: path)) {
            VStack(spacing: 5) {
                StudioGlyph(kind: icon.contains("calendar") || icon.contains("check") ? "today" : icon.contains("book") ? "wiki" : icon.contains("yensign") ? "ledger" : icon.contains("fork") ? "kitchen" : "ai", size: 20, ink: palette.ink)
                    .font(.system(size: family == .systemSmall ? 18 : 20, weight: .semibold))
                    .foregroundStyle(color)
                Text(title)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .studioTile(palette.card, edge: palette.line)
            .overlay(
                StudioPixelShape()
                    .stroke(palette.line, lineWidth: 0.6)
            )
        }
    }
}

struct InkordQuickActionsWidget: Widget {
    let kind = "InkordQuickActionsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: InkordProvider()) { entry in
            QuickActionsWidgetView(entry: entry)
        }
        .configurationDisplayName("墨序 · 快捷操作面板")
        .description("桌面一键直达记一笔、日历、新建知识库笔记与墨序 AI。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Widget 5: 统一提醒事项 (Small / Medium / Large / Lock Screen — Interactive Check-off)

struct TodayRemindersWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    let entry: InkordEntry

    private var palette: InkPalette {
        InkPalette(scheme: entry.appearance.resolvedScheme(system: scheme), theme: entry.theme)
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryRectangular:
                lockView
            case .systemSmall:
                smallView
            default:
                mediumOrLargeView
            }
        }
        .foregroundStyle(palette.ink)
        .containerBackground(for: .widget) {
            if family == .accessoryRectangular { Color.clear } else { PixelWidgetPaper(palette: palette) }
        }
    }

    private var todayRems: [InkordSummary.ReminderWidgetItem] {
        let day = entry.summary?.day ?? ""
        return (entry.summary?.reminderItems ?? []).filter { $0.isTodayItem(summaryDay: day) }
    }

    private var laterRems: [InkordSummary.ReminderWidgetItem] {
        let day = entry.summary?.day ?? ""
        return (entry.summary?.reminderItems ?? []).filter { !$0.isTodayItem(summaryDay: day) }
    }

    private var lockView: some View {
        let tRems = todayRems
        let lRems = laterRems
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                StudioGlyph(kind: "today", size: 15, ink: palette.ink)
                    .font(.system(size: 10.5))
                if !tRems.isEmpty {
                    Text("今日事项 · \(tRems.count) 项")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                } else {
                    Text("今日已清 · 提醒事项 \(lRems.count) 项")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                }
            }
            let shown = tRems.isEmpty ? Array(lRems.prefix(2)) : Array(tRems.prefix(2))
            ForEach(shown) { r in
                let suffix = tRems.isEmpty && !r.dueDate.isEmpty ? " (\(r.dueDate))" : ""
                Text("○ \(r.title)\(suffix)")
                    .font(.system(size: 11))
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(InkordRoute.deepLinkURL(path: "/wiki/personal#reminders"))
    }

    private var smallView: some View {
        let tRems = todayRems
        let lRems = laterRems
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                StudioGlyph(kind: "today", size: 15, ink: palette.ink)
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(palette.accent)
                Text("今日事项")
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                Spacer()
                Text("\(tRems.count)")
                    .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                    .foregroundStyle(palette.accent)
            }
            if tRems.isEmpty {
                Text("今日已清 ✓")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.ok)
            } else {
                ForEach(tRems.prefix(lRems.isEmpty ? 4 : 2)) { r in
                    compactWidgetReminderRow(r, showDate: r.isOverdue == true)
                }
            }
            if !lRems.isEmpty {
                Divider().overlay(palette.line)
                HStack {
                    Text("提醒事项")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.muted)
                    Spacer()
                    Text("\(lRems.count)")
                        .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(palette.muted)
                }
                ForEach(lRems.prefix(tRems.isEmpty ? 3 : 1)) { r in
                    compactWidgetReminderRow(r, showDate: true)
                }
            }
            Spacer(minLength: 0)
        }
        .widgetURL(InkordRoute.deepLinkURL(path: "/wiki/personal#reminders"))
    }

    private func compactWidgetReminderRow(_ r: InkordSummary.ReminderWidgetItem, showDate: Bool) -> some View {
        Button(intent: CompleteReminderWidgetIntent(reminderId: r.id)) {
            HStack(spacing: 4) {
                Image(systemName: (r.repeatLabel ?? "").isEmpty ? "circle" : "repeat.circle")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(r.isOverdue == true ? palette.warn : palette.accent)
                Text(r.title)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
                Spacer(minLength: 2)
                if showDate, !r.dueDate.isEmpty {
                    Text(r.dueDate)
                        .font(.system(size: 8.5).monospacedDigit())
                        .foregroundStyle(r.isOverdue == true ? palette.warn : palette.muted)
                } else if let tm = r.dueTime, !tm.isEmpty {
                    Text(tm)
                        .font(.system(size: 8.5).monospacedDigit())
                        .foregroundStyle(palette.muted)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var mediumOrLargeView: some View {
        let tRems = todayRems
        let lRems = laterRems

        return Group {
            if family == .systemMedium {
                HStack(spacing: 9) {
                    // Left: 今日事项
                    VStack(alignment: .leading, spacing: 5) {
                        Link(destination: InkordRoute.deepLinkURL(path: "/wiki/personal#reminders")) {
                            HStack {
                                Text("今日事项")
                                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                Spacer()
                                Text("\(tRems.count)")
                                    .font(.system(size: 10, weight: .bold).monospacedDigit())
                                    .foregroundStyle(palette.accent)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(palette.accent.opacity(0.14), in: StudioPixelShape())
                            }
                        }
                        if tRems.isEmpty {
                            Spacer()
                            HStack(spacing: 4) {
                                StudioGlyph(kind: "check", size: 14, ink: palette.ink)
                                    .font(.system(size: 12))
                                    .foregroundStyle(palette.ok)
                                Text("今日已清")
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(palette.ok)
                            }
                            Spacer()
                        } else {
                            ForEach(tRems.prefix(4)) { r in
                                compactWidgetReminderRow(r, showDate: r.isOverdue == true)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(9)
                    .studioTile(palette.card, edge: palette.line)
                    .overlay(StudioPixelShape().stroke(palette.line, lineWidth: 0.6))

                    // Right: 提醒事项
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 4) {
                            Link(destination: InkordRoute.deepLinkURL(path: "/wiki/personal#reminders")) {
                                HStack(spacing: 4) {
                                    Text("提醒事项")
                                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(palette.muted)
                                    Text("\(lRems.count)")
                                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(palette.muted)
                                }
                            }
                            Spacer()
                            Link(destination: InkordRoute.deepLinkURL(path: "/wiki/today#reminder-add")) {
                                StudioGlyph(kind: "plus", size: 14, ink: palette.ink)
                                    .font(.system(size: 13))
                                    .foregroundStyle(palette.accent)
                            }
                        }
                        if lRems.isEmpty {
                            Spacer()
                            Text("暂无后续提醒")
                                .font(.system(size: 10.5))
                                .foregroundStyle(palette.muted)
                            Spacer()
                        } else {
                            ForEach(lRems.prefix(4)) { r in
                                compactWidgetReminderRow(r, showDate: true)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(9)
                    .studioTile(palette.card, edge: palette.line)
                    .overlay(StudioPixelShape().stroke(palette.line, lineWidth: 0.6))
                }
            } else {
                // Large: Two distinct elevated cards (Top: 今日事项, Bottom: 提醒事项)
                VStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Link(destination: InkordRoute.deepLinkURL(path: "/wiki/personal#reminders")) {
                                HStack(spacing: 5) {
                                    StudioGlyph(kind: "today", size: 15, ink: palette.ink)
                                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(palette.accent)
                                    Text("今日事项")
                                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                                    Text("\(tRems.count)")
                                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                                        .foregroundStyle(palette.accent)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1)
                                        .background(palette.accent.opacity(0.14), in: StudioPixelShape())
                                }
                            }
                            Spacer()
                            Link(destination: InkordRoute.deepLinkURL(path: "/wiki/today#reminder-add")) {
                                HStack(spacing: 2) {
                                    Image(systemName: "plus")
                                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                    Text("新增")
                                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                }
                                .foregroundStyle(palette.paper)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(palette.accent, in: StudioPixelShape())
                            }
                        }
                        if tRems.isEmpty {
                            HStack(spacing: 5) {
                                StudioGlyph(kind: "check", size: 14, ink: palette.ink)
                                    .font(.system(size: 12))
                                    .foregroundStyle(palette.ok)
                                Text("今日事项已全部清空")
                                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(palette.ok)
                            }
                            .padding(.vertical, 6)
                        } else {
                            ForEach(tRems.prefix(4)) { r in
                                fullWidgetReminderRow(r, showDate: r.isOverdue == true)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(10)
                    .studioTile(palette.card, edge: palette.line)
                    .overlay(StudioPixelShape().stroke(palette.line, lineWidth: 0.6))

                    VStack(alignment: .leading, spacing: 5) {
                        Link(destination: InkordRoute.deepLinkURL(path: "/wiki/personal#reminders")) {
                            HStack {
                                Text("提醒事项")
                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .foregroundStyle(palette.muted)
                                Spacer()
                                Text("\(lRems.count) 项")
                                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(palette.muted)
                            }
                        }
                        if lRems.isEmpty {
                            Text("暂无后续计划或无日期提醒")
                                .font(.system(size: 11))
                                .foregroundStyle(palette.muted)
                                .padding(.vertical, 4)
                        } else {
                            ForEach(lRems.prefix(5)) { r in
                                fullWidgetReminderRow(r, showDate: true)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(10)
                    .studioTile(palette.card, edge: palette.line)
                    .overlay(StudioPixelShape().stroke(palette.line, lineWidth: 0.6))
                }
            }
        }
    }

    private func fullWidgetReminderRow(_ r: InkordSummary.ReminderWidgetItem, showDate: Bool) -> some View {
        Button(intent: CompleteReminderWidgetIntent(reminderId: r.id)) {
            HStack(spacing: 6) {
                Image(systemName: (r.repeatLabel ?? "").isEmpty ? "circle" : "repeat.circle")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(r.isOverdue == true ? palette.warn : palette.accent)
                Text(r.title)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let rep = r.repeatLabel, !rep.isEmpty {
                    Text("↻\(rep)")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.accent)
                }
                let when = [showDate ? r.dueDate : "", r.dueTime ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
                if !when.isEmpty {
                    Text(r.isOverdue == true ? "逾期 \(when)" : when)
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(r.isOverdue == true ? palette.warn : palette.muted)
                }
            }
            .padding(.vertical, 1.5)
        }
        .buttonStyle(.plain)
    }
}

struct InkordTodayRemindersWidget: Widget {
    let kind = "InkordTodayRemindersWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: InkordProvider()) { entry in
            TodayRemindersWidgetView(entry: entry)
        }
        .configurationDisplayName("墨序 · 提醒事项")
        .description("分区展示今日事项与提醒事项，支持桌面直接勾选、一键新增与锁屏显示。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
    }
}

// MARK: - Widget 5B: 月历与提醒 (Medium / Large — Mini Month Calendar + Interactive Reminders)

struct CalendarRemindersWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    let entry: InkordEntry

    private var palette: InkPalette {
        InkPalette(scheme: entry.appearance.resolvedScheme(system: scheme), theme: entry.theme)
    }

    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        return c
    }

    private func currentMonthInfo() -> (year: Int, month: Int, todayDay: Int, cells: [Int?]) {
        let now = Date()
        let comps = cal.dateComponents([.year, .month, .day], from: now)
        let y = comps.year ?? 2026
        let m = comps.month ?? 12
        let todayDay = comps.day ?? 1
        var firstComps = DateComponents()
        firstComps.year = y; firstComps.month = m; firstComps.day = 1
        guard let first = cal.date(from: firstComps),
              let range = cal.range(of: .day, in: .month, for: first) else {
            return (y, m, todayDay, [])
        }
        let wd = cal.component(.weekday, from: first)
        let lead = (wd + 5) % 7
        var cells: [Int?] = Array(repeating: nil, count: lead)
        for d in range { cells.append(d) }
        while cells.count % 7 != 0 { cells.append(nil) }
        return (y, m, todayDay, cells)
    }

    var body: some View {
        let info = currentMonthInfo()
        let marked = Set(entry.summary?.calendarMarkedDays ?? [])
        var badgeByDay: [String: InkordSummary.CalendarDayBadge] = [:]
        for b in (entry.summary?.calendarBadges ?? []) {
            if badgeByDay[b.day] == nil || b.kind == "holiday" || b.kind == "workday" {
                badgeByDay[b.day] = b
            }
        }
        let summaryDay = entry.summary?.day ?? ""
        let rems = entry.summary?.reminderItems ?? []
        let todayRems = rems.filter { $0.isTodayItem(summaryDay: summaryDay) }
        let laterRems = rems.filter { !$0.isTodayItem(summaryDay: summaryDay) }
        let todayLimit = family == .systemLarge ? 4 : 2
        let laterLimit = family == .systemLarge ? 5 : (todayRems.isEmpty ? 3 : 2)
        let headers = ["一", "二", "三", "四", "五", "六", "日"]
        let weekRows = max(5, info.cells.count / 7)
        let isSixWeek = weekRows >= 6
        let gridVSpacing: CGFloat = family == .systemLarge ? (isSixWeek ? 4 : 6) : (isSixWeek ? 0.5 : 2)
        let dayCircleSize: CGFloat = family == .systemLarge ? 18 : (isSixWeek ? 13.5 : 15)
        let dayFontSize: CGFloat = family == .systemLarge ? 10.5 : (isSixWeek ? 8.8 : 9.5)

        return HStack(spacing: 9) {
            // Left: Adaptive Mini Month Calendar (zero bottom clipping on 6-week months)
            Link(destination: InkordRoute.deepLinkURL(path: "/wiki/today#calendar")) {
                VStack(alignment: .leading, spacing: isSixWeek && family == .systemMedium ? 2 : 4) {
                    HStack {
                        Text("\(info.year)年\(info.month)月")
                            .font(.system(size: 11.5, weight: .bold).monospacedDigit())
                            .foregroundStyle(palette.ink)
                        Spacer()
                        if !marked.isEmpty {
                            Text("\(marked.count)天")
                                .font(.system(size: 8.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(palette.accent)
                        }
                    }

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 1), count: 7), spacing: gridVSpacing) {
                        ForEach(Array(headers.enumerated()), id: \.offset) { idx, h in
                            Text(h)
                                .font(.system(size: 8, weight: .semibold, design: .monospaced))
                                .foregroundStyle(idx >= 5 ? palette.muted.opacity(0.65) : palette.muted)
                        }
                        ForEach(Array(info.cells.enumerated()), id: \.offset) { _, d in
                            if let d {
                                let dStr = String(format: "%04d-%02d-%02d", info.year, info.month, d)
                                let isToday = d == info.todayDay
                                let hasDot = marked.contains(dStr)
                                let calBadge = badgeByDay[dStr]
                                let badgeTint: Color = {
                                    guard let cb = calBadge else { return .clear }
                                    switch cb.kind {
                                    case "holiday": return .red
                                    case "off": return palette.ok
                                    case "workday": return .orange
                                    default: return palette.accent
                                    }
                                }()
                                VStack(spacing: 0.8) {
                                    ZStack(alignment: .topTrailing) {
                                        Text("\(d)")
                                            .font(.system(size: dayFontSize, weight: isToday ? .bold : .medium).monospacedDigit())
                                            .foregroundStyle(isToday ? palette.card : (calBadge != nil ? badgeTint : palette.ink))
                                            .frame(width: dayCircleSize, height: dayCircleSize)
                                            .background {
                                                if isToday {
                                                    Circle().fill(palette.accent)
                                                } else if calBadge != nil {
                                                    Circle().fill(badgeTint.opacity(0.14))
                                                }
                                            }
                                        if let cb = calBadge {
                                            Text(String(cb.badge.prefix(1)))
                                                .font(.system(size: family == .systemLarge ? 6.5 : 5.5, weight: .heavy))
                                                .foregroundStyle(Color.white)
                                                .padding(.horizontal, 1.8)
                                                .background(badgeTint, in: StudioPixelShape())
                                                .offset(x: 3, y: -2)
                                        }
                                    }
                                    Circle()
                                        .fill(hasDot ? palette.accent : Color.clear)
                                        .frame(width: 2.8, height: 2.8)
                                }
                            } else {
                                Color.clear.frame(height: dayCircleSize + 3.6)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(8)
                .studioTile(palette.card, edge: palette.line)
                .overlay(StudioPixelShape().stroke(palette.line, lineWidth: 0.6))
            }

            // Right: Reminders List (Split: 今日事项 vs 提醒事项)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Link(destination: InkordRoute.deepLinkURL(path: "/wiki/personal#reminders")) {
                        HStack(spacing: 4) {
                            Text("今日事项")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                            Text("\(todayRems.count)")
                                .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                                .foregroundStyle(palette.accent)
                        }
                    }
                    Spacer()
                    Link(destination: InkordRoute.deepLinkURL(path: "/wiki/today#reminder-add")) {
                        StudioGlyph(kind: "plus", size: 14, ink: palette.ink)
                            .font(.system(size: 12))
                            .foregroundStyle(palette.accent)
                    }
                }
                if todayRems.isEmpty {
                    Text("今日已清 ✓")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.ok)
                } else {
                    ForEach(todayRems.prefix(todayLimit)) { r in
                        calWidgetReminderRow(r, showDate: r.isOverdue == true)
                    }
                }

                if !laterRems.isEmpty {
                    Divider().overlay(palette.line).padding(.vertical, 1)
                    Link(destination: InkordRoute.deepLinkURL(path: "/wiki/personal#reminders")) {
                        HStack {
                            Text("提醒事项")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.muted)
                            Spacer()
                            Text("\(laterRems.count)")
                                .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(palette.muted)
                        }
                    }
                    ForEach(laterRems.prefix(laterLimit)) { r in
                        calWidgetReminderRow(r, showDate: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(8)
            .studioTile(palette.card, edge: palette.line)
            .overlay(StudioPixelShape().stroke(palette.line, lineWidth: 0.6))
        }
        .foregroundStyle(palette.ink)
        .containerBackground(for: .widget) {
            PixelWidgetPaper(palette: palette)
        }
    }

    private func calWidgetReminderRow(_ r: InkordSummary.ReminderWidgetItem, showDate: Bool) -> some View {
        Button(intent: CompleteReminderWidgetIntent(reminderId: r.id)) {
            HStack(spacing: 4) {
                Image(systemName: (r.repeatLabel ?? "").isEmpty ? "circle" : "repeat.circle")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundStyle(r.isOverdue == true ? palette.warn : palette.accent)
                Text(r.title)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
                Spacer(minLength: 2)
                let sub = [showDate ? r.dueDate : "", r.dueTime ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
                if !sub.isEmpty {
                    Text(sub)
                        .font(.system(size: 8.5).monospacedDigit())
                        .foregroundStyle(r.isOverdue == true ? palette.warn : palette.muted)
                        .lineLimit(1)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

struct InkordCalendarRemindersWidget: Widget {
    let kind = "InkordCalendarRemindersWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: InkordProvider()) { entry in
            CalendarRemindersWidgetView(entry: entry)
        }
        .configurationDisplayName("墨序 · 月历与提醒")
        .description("左侧迷你月历标出所有提醒与循环落点，右侧直接勾选提醒事项，随全局主题同步变色。")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

// MARK: - Widget 6: 本地知识库便签 (Small / Medium)

struct WikiNotesWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    let entry: InkordEntry

    private var palette: InkPalette {
        InkPalette(scheme: entry.appearance.resolvedScheme(system: scheme), theme: entry.theme)
    }
    private var notes: [InkordSummary.WikiNoteWidgetItem] { entry.summary?.wikiNotes ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                HStack(spacing: 4) {
                    StudioGlyph(kind: "wiki", size: 15, ink: palette.ink)
                        .font(.system(size: 11))
                        .foregroundStyle(.brown)
                    Text("知识库便签")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                }
                Spacer()
                Link(destination: InkordRoute.deepLinkURL(path: "/wiki#new")) {
                    StudioGlyph(kind: "plus", size: 14, ink: palette.ink)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.ink)
                }
            }

            if let first = notes.first {
                if family == .systemSmall {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 3) {
                            if first.pinned {
                                StudioGlyph(kind: "pin", size: 12, ink: palette.ink)
                                    .font(.system(size: 9))
                                    .foregroundStyle(.orange)
                            }
                            Text(first.title)
                                .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                                .lineLimit(2)
                        }
                        Text(first.snippet.isEmpty ? "（无正文摘录）" : first.snippet)
                            .font(.system(size: 11))
                            .foregroundStyle(palette.muted)
                            .lineLimit(4)
                        Spacer(minLength: 0)
                        Text("\(first.folder) · \(first.updatedText)")
                            .font(.system(size: 9.5))
                            .foregroundStyle(palette.muted)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(9)
                    .studioTile(palette.card, edge: palette.line)
                } else {
                    VStack(spacing: 6) {
                        ForEach(notes.prefix(3)) { n in
                            HStack(spacing: 6) {
                                Image(systemName: n.pinned ? "pin.fill" : "doc.text")
                                    .font(.system(size: 10))
                                    .foregroundStyle(n.pinned ? .orange : palette.muted)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(n.title)
                                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                        .lineLimit(1)
                                    Text(n.snippet.isEmpty ? n.folder : n.snippet)
                                        .font(.system(size: 10))
                                        .foregroundStyle(palette.muted)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 2)
                                Text(n.updatedText)
                                    .font(.system(size: 9.5).monospacedDigit())
                                    .foregroundStyle(palette.muted)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .studioTile(palette.card, edge: palette.line)
                        }
                    }
                }
            } else {
                Spacer()
                Text("还没有本地 Markdown 笔记，点右上角新建。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.muted)
                Spacer()
            }
        }
        .foregroundStyle(palette.ink)
        .containerBackground(for: .widget) { PixelWidgetPaper(palette: palette) }
        .widgetURL(InkordRoute.deepLinkURL(path: "/wiki"))
    }
}

struct InkordWikiNotesWidget: Widget {
    let kind = "InkordWikiNotesWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: InkordProvider()) { entry in
            WikiNotesWidgetView(entry: entry)
        }
        .configurationDisplayName("墨序 · 知识库便签")
        .description("将本地 Markdown 置顶笔记与常用清单贴在桌面，支持一键新建笔记。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Widget 7: 墨序今日全景摘要 (Upgraded Small / Medium / Large, Health Removed)

struct InkordWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    let entry: InkordEntry

    private var palette: InkPalette {
        InkPalette(scheme: entry.appearance.resolvedScheme(system: scheme), theme: entry.theme)
    }

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                smallBody
            case .systemMedium:
                mediumBody
            case .systemLarge:
                largeBody
            default:
                mediumBody
            }
        }
        .foregroundStyle(palette.ink)
        .containerBackground(for: .widget) {
            PixelWidgetPaper(palette: palette)
        }
    }

    private var smallBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Text("墨序")
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                if let s = entry.summary {
                    Text(s.shortDate)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.muted)
                }
                Spacer(minLength: 2)
                Circle()
                    .fill(palette.ok)
                    .frame(width: 7, height: 7)
            }

            if let s = entry.summary {
                if !s.todos.items.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(s.todos.items.prefix(3).enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(item.kind == "event" ? "○" : "●")
                                    .font(.system(size: 8))
                                    .foregroundStyle(palette.muted)
                                if !item.time.isEmpty {
                                    Text(item.time)
                                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                                        .foregroundStyle(palette.muted)
                                }
                                Text(item.title)
                                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                                    .lineLimit(1)
                            }
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("本月支出")
                            .font(.system(size: 10.5))
                            .foregroundStyle(palette.muted)
                        Text("¥\(s.ledger?.monthExpenseYuan ?? s.personal?.monthExpenseYuan ?? "0.00")")
                            .font(.system(size: 18, weight: .bold).monospacedDigit())
                    }
                }

                Spacer(minLength: 2)

                Text("本月 ¥\(s.ledger?.monthExpenseYuan ?? s.personal?.monthExpenseYuan ?? "0.00") · 今日 \(s.todos.openCount)")
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .foregroundStyle(palette.muted)
                    .lineLimit(1)
            } else {
                Spacer()
                Text("打开墨序 App 同步本地摘要")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.muted)
                Spacer()
            }
        }
        .widgetURL(InkordRoute.deepLinkURL(path: "/wiki/today"))
    }

    private var mediumBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            headerRow(showMetrics: true)

            if let s = entry.summary {
                HStack(alignment: .top, spacing: 10) {
                    Link(destination: InkordRoute.deepLinkURL(path: "/wiki/today")) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("今日事项")
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(palette.muted)
                                Spacer()
                                Text("\(s.todos.openCount) 未完")
                                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                                    .foregroundStyle(palette.muted)
                            }
                            if s.todos.items.isEmpty {
                                Text("今日事项已清空 ✓")
                                    .font(.system(size: 11))
                                    .foregroundStyle(palette.ok)
                                    .padding(.top, 2)
                            } else {
                                ForEach(Array(s.todos.items.prefix(3).enumerated()), id: \.offset) { _, item in
                                    HStack(spacing: 4) {
                                        Text(item.kind == "event" ? "○" : "●")
                                            .font(.system(size: 7))
                                            .foregroundStyle(palette.muted)
                                        Text(item.title)
                                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                            .lineLimit(1)
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(8)
                        .studioTile(palette.card, edge: palette.line)
                    }

                    Link(destination: InkordRoute.deepLinkURL(path: "/wiki/personal#ledger")) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("财务快览")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(palette.muted)
                            Text("¥\(s.ledger?.monthExpenseYuan ?? s.personal?.monthExpenseYuan ?? "0.00")")
                                .font(.system(size: 16, weight: .bold).monospacedDigit())
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                            Text("今日 ¥\(s.ledger?.todayExpenseYuan ?? "0.00")")
                                .font(.system(size: 10).monospacedDigit())
                                .foregroundStyle(palette.muted)
                            Spacer(minLength: 0)
                            Text("净资产 ¥\(s.ledger?.netAssetsYuan ?? "0.00")")
                                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                .foregroundStyle(palette.muted)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(8)
                        .studioTile(palette.card, edge: palette.line)
                    }
                }
            } else {
                emptyPromptCard
            }

            shortcutBar(compact: true)
        }
    }

    private var largeBody: some View {
        VStack(alignment: .leading, spacing: 9) {
            headerRow(showMetrics: false)

            if let s = entry.summary {
                // Card 1: Finance & Reminders Glance
                Link(destination: InkordRoute.deepLinkURL(path: "/wiki/personal#ledger")) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Image(systemName: "yensign.circle")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(palette.muted)
                            Text("财务与提醒概览")
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            Spacer()
                            Text("本地实时")
                                .font(.system(size: 10.5))
                                .foregroundStyle(palette.muted)
                        }
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("本月支出").font(.system(size: 10)).foregroundStyle(palette.muted)
                                Text("¥\(s.ledger?.monthExpenseYuan ?? s.personal?.monthExpenseYuan ?? "0.00")")
                                    .font(.system(size: 12.5, weight: .bold).monospacedDigit())
                            }
                            Spacer(minLength: 4)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("净资产").font(.system(size: 10)).foregroundStyle(palette.muted)
                                Text("¥\(s.ledger?.netAssetsYuan ?? "0.00")")
                                    .font(.system(size: 12.5, weight: .bold).monospacedDigit())
                            }
                            Spacer(minLength: 4)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("未完提醒").font(.system(size: 10)).foregroundStyle(palette.muted)
                                Text("\(s.personal?.openReminders ?? 0) 项")
                                    .font(.system(size: 12.5, weight: .bold).monospacedDigit())
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .studioTile(palette.card, edge: palette.line)
                }

                // Card 2: Interactive Today's Reminders
                let todayRemItems = (s.reminderItems ?? []).filter { $0.isTodayItem(summaryDay: s.day) }
                let laterCount = max(0, (s.personal?.openReminders ?? s.todos.openCount) - s.todos.openCount)
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Link(destination: InkordRoute.deepLinkURL(path: "/wiki/personal#reminders")) {
                            Text("今日事项")
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        }
                        Spacer()
                        Text("今日 \(s.todos.openCount) · 提醒 \(laterCount)")
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(palette.muted)
                    }
                    if todayRemItems.isEmpty && s.todos.items.isEmpty {
                        Text("今日事项已全部清空 ✓")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.ok)
                    } else if !todayRemItems.isEmpty {
                        ForEach(todayRemItems.prefix(4)) { r in
                            Button(intent: CompleteReminderWidgetIntent(reminderId: r.id)) {
                                HStack(spacing: 6) {
                                    Image(systemName: (r.repeatLabel ?? "").isEmpty ? "circle" : "repeat.circle")
                                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(r.isOverdue == true ? palette.warn : palette.accent)
                                    Text(r.title)
                                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                                        .foregroundStyle(palette.ink)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    if let tm = r.dueTime, !tm.isEmpty {
                                        Text(tm)
                                            .font(.system(size: 10.5).monospacedDigit())
                                            .foregroundStyle(palette.muted)
                                    } else if r.isOverdue == true && !r.dueDate.isEmpty {
                                        Text("逾期 \(r.dueDate)")
                                            .font(.system(size: 10).monospacedDigit())
                                            .foregroundStyle(palette.warn)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    } else {
                        ForEach(Array(s.todos.items.prefix(4).enumerated()), id: \.offset) { _, item in
                            HStack(spacing: 6) {
                                Text(item.kind == "event" ? "○" : "●")
                                    .font(.system(size: 8))
                                    .foregroundStyle(palette.muted)
                                if !item.time.isEmpty {
                                    Text(item.time)
                                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                                        .foregroundStyle(palette.muted)
                                }
                                Text(item.title)
                                    .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .studioTile(palette.card, edge: palette.line)

                // Card 3: Kitchen or Recent Ledger Entries
                if !s.kitchen.meals.isEmpty {
                    Link(destination: InkordRoute.deepLinkURL(path: "/menu")) {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text("今日小厨房餐单").font(.system(size: 12, weight: .semibold, design: .monospaced))
                                Spacer()
                                Text("\(s.kitchen.meals.count) 餐").font(.system(size: 10.5)).foregroundStyle(palette.muted)
                            }
                            ForEach(Array(s.kitchen.meals.prefix(2).enumerated()), id: \.offset) { _, meal in
                                HStack(spacing: 6) {
                                    Text(meal.meal).font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    Text(mealLineText(meal)).font(.system(size: 11.5)).foregroundStyle(palette.muted).lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .studioTile(palette.card, edge: palette.line)
                    }
                } else if let recents = s.ledger?.recentEntries, !recents.isEmpty {
                    Link(destination: InkordRoute.deepLinkURL(path: "/wiki/personal#ledger")) {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text("最近账单").font(.system(size: 12, weight: .semibold, design: .monospaced))
                                Spacer()
                                Text("今日 ¥\(s.ledger?.todayExpenseYuan ?? "0.00")").font(.system(size: 10.5).monospacedDigit()).foregroundStyle(palette.muted)
                            }
                            ForEach(recents.prefix(2)) { row in
                                HStack(spacing: 6) {
                                    LedgerIconBadge(rawIcon: row.icon, name: row.title, size: 18, style: .circle)
                                    Text(row.note.isEmpty ? row.title : "\(row.title) · \(row.note)")
                                        .font(.system(size: 11.5))
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                    Text((row.kind == "income" ? "+" : "-") + "¥\(row.amountYuan)")
                                        .font(.system(size: 11.5, weight: .bold).monospacedDigit())
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .studioTile(palette.card, edge: palette.line)
                    }
                }
            } else {
                emptyPromptCard
            }

            Spacer(minLength: 0)
            shortcutBar(compact: false)
        }
    }

    private func headerRow(showMetrics: Bool) -> some View {
        HStack(spacing: 6) {
            Text("墨序")
                .font(.system(size: 14, weight: .bold, design: .monospaced))
            if let s = entry.summary {
                Text("\(s.shortDate) \(s.weekday)")
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.muted)
            }
            Spacer(minLength: 4)
            if let s = entry.summary {
                if showMetrics {
                    Text("今日 ¥\(s.ledger?.todayExpenseYuan ?? "0.00") · 今日事项 \(s.todos.openCount)")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(palette.muted)
                } else {
                    Text("更新 \(s.updatedTimeText)")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(palette.muted)
                }
            }
        }
    }

    private func shortcutBar(compact: Bool) -> some View {
        HStack(spacing: 6) {
            ForEach(InkordRoute.shortcuts) { item in
                Link(destination: InkordRoute.deepLinkURL(path: item.path)) {
                    HStack(spacing: compact ? 3 : 4) {
                        Image(systemName: item.symbol)
                            .font(.system(size: compact ? 10.5 : 11.5, weight: .semibold))
                        Text(item.title)
                            .font(.system(size: compact ? 11 : 12, weight: .semibold))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, compact ? 6 : 8)
                    .studioTile(palette.card, edge: palette.line)
                    .overlay(
                        StudioPixelShape()
                            .stroke(palette.line, lineWidth: 0.75)
                    )
                }
            }
        }
    }

    private var emptyPromptCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("墨序本地摘要")
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
            Text("点击打开墨序 App，小组件会自动展示今日事项、本月账单与净资产。")
                .font(.system(size: 11.5))
                .foregroundStyle(palette.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(10)
        .studioTile(palette.card, edge: palette.line)
    }

    private func mealLineText(_ meal: InkordSummary.MealEntry) -> String {
        if !meal.dishes.isEmpty {
            return meal.dishes.map { $0.qty > 1 ? "\($0.name)×\($0.qty)" : $0.name }.joined(separator: "、")
        }
        return meal.decide ? "交给对方决定" : "查看详情"
    }
}

struct InkordOverviewWidget: Widget {
    let kind = "InkordOverviewWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: InkordProvider()) { entry in
            InkordWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("墨序 · 今日全景摘要")
        .description("展示今日事项（大号支持直接勾选）、财务快览、最近账单/小厨房及底部一键快捷入口。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - Widget Bundle (7 Dedicated Inkord Widgets)

@main
struct InkordWidgetBundle: WidgetBundle {
    var body: some Widget {
        InkordLedgerBudgetWidget()
        InkordAssetsWidget()
        InkordCategoryRankWidget()
        InkordQuickActionsWidget()
        InkordTodayRemindersWidget()
        InkordCalendarRemindersWidget()
        InkordWikiNotesWidget()
        InkordOverviewWidget()
    }
}
