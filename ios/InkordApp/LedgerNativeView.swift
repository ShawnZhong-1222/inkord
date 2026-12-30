import Charts
import PhotosUI
import SwiftUI
import UIKit

enum LedgerSubTab: String, CaseIterable, Identifiable {
    case list = "账单"
    case stats = "统计"
    case assets = "资产"
    var id: String { rawValue }
}

enum LedgerListFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case expense = "支出"
    case income = "收入"
    case transfer = "转账"
    case reimburse = "待报销"
    var id: String { rawValue }
}

enum LedgerStatsPeriod: String, CaseIterable, Identifiable {
    case month = "按月"
    case year = "按年"
    case all = "全部"
    var id: String { rawValue }
}

private struct CategoryStatItem: Identifiable {
    let id: String
    let name: String
    let icon: String
    let cents: Int
    let count: Int
    let color: Color
}

private struct TrendBarPoint: Identifiable {
    let id: String
    let label: String
    let amountYuan: Double
}

struct LedgerNativeView: View {
    @ObservedObject var engine: InkordEngine
    @State private var subTab: LedgerSubTab = .list
    @State private var searchText: String = ""
    @State private var listFilter: LedgerListFilter = .all

    // Stats state
    @State private var statsPeriod: LedgerStatsPeriod = .month
    @State private var statKind: String = "expense" // "expense" | "income" | "balance"
    @State private var statsAuthorFilter: String = "__all__"
    @State private var drilldownCategoryName: String? = nil

    // Composer sheet state (dedicated full-height iCost-style sheet)
    @State private var showComposerSheet = false
    @State private var editingId: String? = nil
    @State private var draftKind: String = "expense"
    @State private var draftExpr: String = ""
    @State private var draftCategoryId: String = "exp_food"
    @State private var draftSubcategoryId: String = ""
    @State private var draftAccountId: String = "wechat"
    @State private var draftToAccountId: String = "alipay"
    @State private var draftBookId: String = "default"
    @State private var draftDate: Date = Date()
    @State private var draftNote: String = ""
    @State private var draftTagsText: String = ""
    @State private var draftDiscountText: String = ""
    @State private var draftExcludeBudget: Bool = false
    @State private var draftReimburse: Bool = false
    @State private var showMoreDraftOptions: Bool = false

    // Screenshot OCR (PhotosPicker)
    @State private var pickedPhotoItem: PhotosPickerItem? = nil
    @State private var isRecognizingPhoto: Bool = false

    // Quick alerts / sheets
    @State private var showBudgetAlert = false
    @State private var budgetInput = ""
    @State private var showAddCatSheet = false
    @State private var addCatParentId: String? = nil
    @State private var newCatName = ""
    @State private var newCatIcon = "icon:other"
    @State private var showCategoryManager = false
    @State private var showBooksSheet = false

    // Account editor sheet
    @State private var showAccountSheet = false
    @State private var editingAccount: PCAccount? = nil
    @State private var acctName = ""
    @State private var acctBalance = "0"
    @State private var acctKind = "asset"
    @State private var acctIcon = "icon:bank"
    @State private var acctExcludeAssets = false

    private let chartPalette: [Color] = [
        .blue, .orange, .green, .purple, .pink, .teal, .indigo, .brown, .mint, .cyan
    ]

    private var bookScopedEntries: [PCLedgerEntry] {
        let cur = engine.activeBookId
        if cur == "__all__" { return engine.snapshot.entries }
        return engine.snapshot.entries.filter { $0.effectiveBookId == cur }
    }

    private var monthEntries: [PCLedgerEntry] {
        bookScopedEntries.filter { $0.day.hasPrefix(engine.selectedMonth + "-") }
    }

    private var monthExpenseCents: Int {
        monthEntries.filter { $0.kind == "expense" }.reduce(0) { $0 + $1.amount_cents }
    }

    private var monthBudgetExpenseCents: Int {
        monthEntries.filter { $0.kind == "expense" && $0.exclude_budget == 0 }.reduce(0) { $0 + $1.amount_cents }
    }

    private var monthIncomeCents: Int {
        monthEntries.filter { $0.kind == "income" }.reduce(0) { $0 + $1.amount_cents }
    }

    private var activeBookBudgetCents: Int {
        if engine.activeBookId == "__all__" {
            let sum = engine.snapshot.resolvedBooks.reduce(0) { $0 + $1.budget_cents }
            return sum > 0 ? sum : engine.snapshot.budgetCents
        }
        if let b = engine.activeBook {
            return b.budget_cents > 0 ? b.budget_cents : (b.id == "default" ? engine.snapshot.budgetCents : 0)
        }
        return engine.snapshot.budgetCents
    }

    private var recentTags: [String] {
        var counts: [String: Int] = [:]
        for e in engine.snapshot.entries {
            for t in e.tags ?? [] where !t.isEmpty {
                counts[t, default: 0] += 1
            }
        }
        return counts.sorted { $0.value > $1.value }.prefix(8).map(\.key)
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            VStack(spacing: 0) {
                // Clean 3-tab switcher (账单 | 统计 | 资产) — no nested outer tabs!
                Picker("记账视图", selection: $subTab) {
                    ForEach(LedgerSubTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color(.systemGroupedBackground))

                ScrollView {
                    VStack(spacing: 12) {
                        switch subTab {
                        case .list:
                            monthHeroCard
                            listSection
                        case .stats:
                            statsSection
                        case .assets:
                            assetsSection
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 4)
                    .padding(.bottom, 86)
                }
                .background(Color(.systemGroupedBackground))
            }

            // Floating Action Button (+ 记一笔) on Details & Assets views
            if subTab != .stats {
                Button {
                    tapHaptic()
                    resetDraftForNew()
                    showComposerSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus")
                            .font(.body.weight(.bold))
                        Text("记一笔")
                            .font(.subheadline.weight(.bold))
                    }
                    .foregroundStyle(Color(.systemBackground))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 13)
                    .background(Color.primary, in: Capsule())
                    .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
                }
                .padding(.trailing, 18)
                .padding(.bottom, 16)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    engine.openAccountCenter()
                } label: {
                    AccountToolbarAvatar(hub: engine.hub)
                }
                .accessibilityLabel("个人中心")
            }
            ToolbarItem(placement: .principal) {
                bookSelectorMenu
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                PhotosPicker(selection: $pickedPhotoItem, matching: .images) {
                    if isRecognizingPhoto {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "camera.viewfinder")
                    }
                }
                .disabled(isRecognizingPhoto)
                .accessibilityLabel("识图记账")

                Button {
                    engine.openGlobalSettings()
                } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("全局设置")
            }
        }
        .onAppear {
            ensureDraftDefaults()
            consumePendingLedgerDeepLink()
        }
        .onChange(of: engine.pendingLedgerSubTab) { _, _ in
            consumePendingLedgerDeepLink()
        }
        .onChange(of: engine.pendingOpenLedgerComposer) { _, _ in
            consumePendingLedgerDeepLink()
        }
        .onChange(of: pickedPhotoItem) { _, newItem in
            guard let newItem else { return }
            Task { await handlePickedScreenshot(newItem) }
        }
        .alert("设置月度预算（元）", isPresented: $showBudgetAlert) {
            TextField("填 0 关闭预算", text: $budgetInput)
                .keyboardType(.decimalPad)
            Button("取消", role: .cancel) {}
            Button("保存") {
                let val = Double(budgetInput) ?? 0
                Task { await engine.setBudget(yuan: val) }
            }
        }
        .sheet(isPresented: $showComposerSheet) {
            composerSheetView
        }
        .sheet(isPresented: $showCategoryManager) {
            NavigationStack {
                CategoryManagerView(engine: engine)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("完成") { showCategoryManager = false }
                        }
                    }
            }
        }
        .sheet(isPresented: $showBooksSheet) {
            NavigationStack {
                BooksManagerView(engine: engine)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完成") { showBooksSheet = false }
                        }
                    }
            }
        }
        .sheet(isPresented: $showAccountSheet) {
            accountEditorSheet
        }
        .sheet(isPresented: Binding(
            get: { drilldownCategoryName != nil },
            set: { if !$0 { drilldownCategoryName = nil } }
        )) {
            if let catName = drilldownCategoryName {
                categoryDrilldownSheet(categoryName: catName)
            }
        }
    }

    // MARK: - Nav Bar Book Switcher

    private var bookSelectorMenu: some View {
        Menu {
            ForEach(engine.snapshot.resolvedBooks) { book in
                Button {
                    engine.switchBook(book.id)
                } label: {
                    let spec = LedgerIconCatalog.resolve(rawIcon: book.icon, name: book.name)
                    Label(book.name, systemImage: engine.activeBookId == book.id ? "checkmark" : spec.sfSymbol)
                }
            }
            Button {
                engine.switchBook("__all__")
            } label: {
                Label("全部账本", systemImage: engine.activeBookId == "__all__" ? "checkmark" : "books.vertical")
            }
            Divider()
            Button {
                showBooksSheet = true
            } label: {
                Label("管理账本 / 新建账本", systemImage: "books.vertical")
            }
            Button {
                showCategoryManager = true
            } label: {
                Label("管理分类与子分类", systemImage: "square.grid.2x2")
            }
            Button {
                engine.openGlobalSettings(.ledgerImportExport)
            } label: {
                Label("导入 / 导出账单", systemImage: "arrow.up.arrow.down.circle")
            }
        } label: {
            HStack(spacing: 5) {
                if engine.activeBookId == "__all__" {
                    Image(systemName: "books.vertical.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.blue)
                } else {
                    LedgerIconBadge(
                        rawIcon: engine.activeBook?.icon ?? "icon:book",
                        name: engine.activeBook?.name ?? "日常账本",
                        size: 16,
                        style: .plain
                    )
                }
                Text(engine.activeBookId == "__all__" ? "全部账本" : (engine.activeBook?.name ?? "日常账本"))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.primary)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.primary.opacity(0.06), in: Capsule())
        }
    }

    // MARK: - Compact Month Hero Card (Shown ONLY on 账单 Tab)

    private var monthHeroCard: some View {
        let balance = monthIncomeCents - monthExpenseCents
        let budget = activeBookBudgetCents
        let ratio = budget > 0 ? min(1.0, Double(monthBudgetExpenseCents) / Double(budget)) : 0
        let parts = engine.selectedMonth.split(separator: "-")
        let titleText = parts.count == 2 ? "\(parts[0])年\(Int(parts[1]) ?? 1)月" : engine.selectedMonth

        return VStack(spacing: 12) {
            HStack {
                Button {
                    Task { await engine.changeMonth(delta: -1) }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 32, height: 32)
                        .background(Color.primary.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)

                Spacer()
                Text(titleText)
                    .font(.subheadline.weight(.bold))
                Spacer()

                Button {
                    Task { await engine.changeMonth(delta: 1) }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 32, height: 32)
                        .background(Color.primary.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
            }

            // Primary Expense + Secondary Income/Balance hierarchy
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("本月支出").font(.caption).foregroundStyle(.secondary)
                    Text("¥\(InkordFmt.yuan(monthExpenseCents))")
                        .font(.system(size: 28, weight: .bold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 5) {
                    HStack(spacing: 5) {
                        Text("收入").font(.caption2).foregroundStyle(.secondary)
                        Text("¥\(InkordFmt.yuan(monthIncomeCents))")
                            .font(.caption.weight(.semibold).monospacedDigit())
                    }
                    HStack(spacing: 5) {
                        Text("结余").font(.caption2).foregroundStyle(.secondary)
                        Text((balance < 0 ? "-" : "") + "¥\(InkordFmt.yuan(abs(balance)))")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(balance < 0 ? Color.red : Color.secondary)
                    }
                }
            }

            // Sleek tappable inline Budget bar
            Button {
                budgetInput = budget > 0 ? InkordFmt.yuan(budget) : "3000"
                showBudgetAlert = true
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        if budget > 0 {
                            let remain = budget - monthBudgetExpenseCents
                            Text("预算 ¥\(InkordFmt.yuan(budget)) · \(remain < 0 ? "超支" : "剩余") ¥\(InkordFmt.yuan(abs(remain)))")
                                .font(.caption2)
                                .foregroundStyle(remain < 0 ? Color.red : Color.secondary)
                        } else {
                            Text("点击设置本月预算")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "pencil")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if budget > 0 {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.primary.opacity(0.08))
                                Capsule()
                                    .fill(monthBudgetExpenseCents > budget ? Color.red : Color.primary)
                                    .frame(width: max(4, geo.size.width * ratio))
                            }
                        }
                        .frame(height: 5)
                    }
                }
                .padding(.top, 2)
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func statCell(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 18, weight: .bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }

    // MARK: - 1. Bill Details List (Grouped By Day)

    private var listSection: some View {
        let accts = Dictionary(uniqueKeysWithValues: engine.snapshot.accounts.map { ($0.id, $0) })
        let cats = Dictionary(uniqueKeysWithValues: engine.snapshot.categories.map { ($0.id, $0) })
        let books = Dictionary(uniqueKeysWithValues: engine.snapshot.resolvedBooks.map { ($0.id, $0) })
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let filtered = monthEntries.filter { e in
            switch listFilter {
            case .all: break
            case .expense: if e.kind != "expense" { return false }
            case .income: if e.kind != "income" { return false }
            case .transfer: if e.kind != "transfer" { return false }
            case .reimburse: if e.reimburse != 1 { return false }
            }
            if q.isEmpty { return true }
            let tagsStr = (e.tags ?? []).joined(separator: " ")
            let hay = [e.category_name, e.subcategory_name ?? "", e.note, tagsStr, accts[e.account_id]?.name ?? "", accts[e.to_account_id]?.name ?? ""].joined(separator: " ").lowercased()
            return hay.contains(q)
        }
        let grouped = Dictionary(grouping: filtered, by: { $0.day })
        let sortedDays = grouped.keys.sorted(by: >)

        return VStack(spacing: 10) {
            // Search + Compact Filter Row
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("搜索分类、备注、标签或账户", text: $searchText)
                        .font(.subheadline)
                        .textFieldStyle(.plain)
                    if !searchText.isEmpty {
                        Button { searchText = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 11))

                Menu {
                    ForEach(LedgerListFilter.allCases) { f in
                        Button {
                            listFilter = f
                        } label: {
                            HStack {
                                Text(f.rawValue)
                                if listFilter == f { Image(systemName: "checkmark") }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                            .font(.caption.weight(.semibold))
                        Text(listFilter.rawValue)
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(listFilter == .all ? Color.primary : Color(.systemBackground))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        listFilter == .all ? Color(.secondarySystemGroupedBackground) : Color.primary,
                        in: RoundedRectangle(cornerRadius: 11)
                    )
                }
            }

            if sortedDays.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.title)
                        .foregroundStyle(.secondary)
                    Text(monthEntries.isEmpty ? "本月暂无账单记录" : "没有符合筛选条件的账单")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        Button("＋ 立即记一笔") {
                            resetDraftForNew()
                            showComposerSheet = true
                        }
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(InkPrimaryButtonStyle(compact: true))

                        Button("导入账单") {
                            engine.openGlobalSettings(.ledgerImportExport)
                        }
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.bordered)
                        .tint(.primary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 34)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            } else {
                ForEach(sortedDays, id: \.self) { day in
                    let rows = grouped[day] ?? []
                    let dayExp = rows.filter { $0.kind == "expense" }.reduce(0) { $0 + $1.amount_cents }
                    let dayInc = rows.filter { $0.kind == "income" }.reduce(0) { $0 + $1.amount_cents }

                    VStack(spacing: 0) {
                        HStack {
                            Text("\(String(day.dropFirst(5))) \(InkordFmt.weekdayShort(day: day))")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            HStack(spacing: 8) {
                                if dayExp > 0 { Text("支 ¥\(InkordFmt.yuan(dayExp))") }
                                if dayInc > 0 { Text("收 ¥\(InkordFmt.yuan(dayInc))") }
                            }
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)

                        Divider().padding(.leading, 14)

                        ForEach(rows) { row in
                            let subCatObj = row.subcategory_id.flatMap { cats[$0] }
                            let ico = row.kind == "transfer" ? "icon:transfer" : (subCatObj?.icon ?? cats[row.category_id]?.icon ?? "icon:other")
                            let iconNameHint = row.kind == "transfer" ? "转账" : (row.subcategory_name ?? row.category_name)
                            let aName = accts[row.account_id]?.name ?? row.account_id
                            let toName = accts[row.to_account_id]?.name ?? row.to_account_id
                            let bookTag = engine.activeBookId == "__all__" ? (books[row.effectiveBookId]?.name ?? "") : ""
                            let authorTag = (row.author_name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                            let sub = [
                                row.hm,
                                row.kind == "transfer" ? "\(aName) → \(toName)" : aName,
                                bookTag,
                                authorTag.isEmpty ? "" : "记:\(authorTag)",
                                row.note,
                                (row.discount_cents ?? 0) > 0 ? "优惠¥\(InkordFmt.yuan(row.discount_cents ?? 0))" : "",
                                row.exclude_budget == 1 ? "不计预算" : "",
                                row.reimburse == 1 ? "待报销" : ""
                            ].filter { !$0.isEmpty }.joined(separator: " · ")

                            Button {
                                loadDraftForEdit(row)
                            } label: {
                                HStack(spacing: 11) {
                                    LedgerIconBadge(rawIcon: ico, name: iconNameHint, size: 38, style: .circle)
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 5) {
                                            Text(row.displayCategoryTitle)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            if let tags = row.tags, !tags.isEmpty {
                                                ForEach(tags.prefix(2), id: \.self) { t in
                                                    Text("#\(t)")
                                                        .font(.caption2)
                                                        .foregroundStyle(.secondary)
                                                        .padding(.horizontal, 5)
                                                        .padding(.vertical, 1)
                                                        .background(Color.primary.opacity(0.06), in: Capsule())
                                                }
                                            }
                                        }
                                        Text(sub)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Text((row.kind == "income" ? "+" : row.kind == "expense" ? "-" : "") + "¥\(InkordFmt.yuan(row.amount_cents))")
                                        .font(.subheadline.weight(.bold).monospacedDigit())
                                        .foregroundStyle(row.kind == "income" ? Color.green : row.kind == "transfer" ? Color.secondary : Color.primary)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("编辑") { loadDraftForEdit(row) }
                                Button("复制再记一笔") {
                                    loadDraftForEdit(row)
                                    editingId = nil
                                    draftDate = Date()
                                }
                                Button("删除", role: .destructive) {
                                    Task { await engine.deleteLedgerEntry(id: row.id) }
                                }
                            }

                            if row.id != rows.last?.id {
                                Divider().padding(.leading, 62)
                            }
                        }
                    }
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
    }

    // MARK: - 2. Dedicated iCost-Style Composer Sheet (Pinned Bottom Keypad)

    private var composerSheetView: some View {
        let calcValue = InkordFmt.evalCalculator(draftExpr)
        let visibleCats = engine.snapshot.topCategories(kind: draftKind)
        let childCats = engine.snapshot.subCategories(of: draftCategoryId)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

        return NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 12) {
                        if draftKind != "transfer" {
                            LazyVGrid(columns: columns, spacing: 8) {
                                ForEach(visibleCats) { cat in
                                    Button {
                                        tapHaptic()
                                        if draftCategoryId != cat.id {
                                            draftCategoryId = cat.id
                                            draftSubcategoryId = ""
                                        }
                                    } label: {
                                        let isSel = draftCategoryId == cat.id
                                        VStack(spacing: 5) {
                                            LedgerIconBadge(rawIcon: cat.icon, name: cat.name, size: 36, style: .circle, selected: isSel)
                                            Text(cat.name)
                                                .font(.caption2.weight(isSel ? .bold : .regular))
                                                .foregroundStyle(isSel ? Color.primary : Color.secondary)
                                                .lineLimit(1)
                                        }
                                        .frame(maxWidth: .infinity, minHeight: 62)
                                        .background(
                                            isSel ? Color.primary.opacity(0.08) : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 12)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }

                                Button {
                                    showCategoryManager = true
                                } label: {
                                    VStack(spacing: 5) {
                                        Image(systemName: "slider.horizontal.3")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                            .frame(width: 36, height: 36)
                                            .background(Color.primary.opacity(0.06), in: Circle())
                                        Text("管理分类")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 62)
                                }
                                .buttonStyle(.plain)
                            }

                            // Subcategory horizontal strip
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 7) {
                                    let parentName = visibleCats.first(where: { $0.id == draftCategoryId })?.name ?? "分类"
                                    Button {
                                        tapHaptic()
                                        draftSubcategoryId = ""
                                    } label: {
                                        Text("\(parentName)（不选子类）")
                                            .font(.caption2.weight(draftSubcategoryId.isEmpty ? .bold : .medium))
                                            .foregroundStyle(draftSubcategoryId.isEmpty ? Color(.systemBackground) : Color.primary)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(draftSubcategoryId.isEmpty ? Color.primary : Color.primary.opacity(0.07), in: Capsule())
                                    }
                                    .buttonStyle(.plain)

                                    ForEach(childCats) { sub in
                                        let sel = draftSubcategoryId == sub.id
                                        Button {
                                            tapHaptic()
                                            draftSubcategoryId = sel ? "" : sub.id
                                        } label: {
                                            HStack(spacing: 5) {
                                                LedgerIconBadge(rawIcon: sub.icon, name: sub.name, size: 15, style: .plain)
                                                Text(sub.name)
                                                    .font(.caption2.weight(sel ? .bold : .medium))
                                            }
                                            .foregroundStyle(sel ? Color(.systemBackground) : Color.primary)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(sel ? Color.primary : Color.primary.opacity(0.07), in: Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }

                                    Button {
                                        addCatParentId = draftCategoryId
                                        newCatName = ""
                                        newCatIcon = "icon:other"
                                        showAddCatSheet = true
                                    } label: {
                                        Label("子分类", systemImage: "plus")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(Color.primary.opacity(0.05), in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        // Compact Metadata Row (Book + Account(s) + Date)
                        VStack(spacing: 8) {
                            HStack(spacing: 8) {
                                Menu {
                                    ForEach(engine.snapshot.resolvedBooks) { b in
                                        let spec = LedgerIconCatalog.resolve(rawIcon: b.icon, name: b.name)
                                        Button {
                                            draftBookId = b.id
                                        } label: {
                                            Label(b.name, systemImage: spec.sfSymbol)
                                        }
                                    }
                                } label: {
                                    let b = engine.snapshot.resolvedBooks.first(where: { $0.id == draftBookId })
                                    HStack(spacing: 5) {
                                        LedgerIconBadge(rawIcon: b?.icon ?? "icon:book", name: b?.name ?? "账本", size: 14, style: .plain)
                                        Text(b?.name ?? "日常账本")
                                            .font(.caption.weight(.semibold))
                                        Image(systemName: "chevron.down")
                                            .font(.caption2)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                                }
                                .tint(.primary)

                                Menu {
                                    ForEach(engine.snapshot.accounts) { a in
                                        let spec = LedgerIconCatalog.resolve(rawIcon: a.icon, name: a.name)
                                        Button {
                                            draftAccountId = a.id
                                        } label: {
                                            Label("\(a.name) (¥\(InkordFmt.yuan(a.balance_cents)))", systemImage: spec.sfSymbol)
                                        }
                                    }
                                } label: {
                                    let cur = engine.snapshot.accounts.first(where: { $0.id == draftAccountId })
                                    HStack(spacing: 5) {
                                        LedgerIconBadge(rawIcon: cur?.icon ?? "icon:bank", name: cur?.name ?? "账户", size: 14, style: .plain)
                                        Text(cur?.name ?? "选择账户")
                                            .font(.caption.weight(.semibold))
                                        Image(systemName: "chevron.down")
                                            .font(.caption2)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                                }
                                .tint(.primary)

                                if draftKind == "transfer" {
                                    Button {
                                        tapHaptic()
                                        let tmp = draftAccountId
                                        draftAccountId = draftToAccountId
                                        draftToAccountId = tmp
                                    } label: {
                                        Image(systemName: "arrow.left.arrow.right")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.primary)
                                            .frame(width: 28, height: 28)
                                            .background(Color.primary.opacity(0.08), in: Circle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("互换转出与转入账户")

                                    Menu {
                                        ForEach(engine.snapshot.accounts) { a in
                                            let spec = LedgerIconCatalog.resolve(rawIcon: a.icon, name: a.name)
                                            Button {
                                                draftToAccountId = a.id
                                            } label: {
                                                Label("\(a.name) (¥\(InkordFmt.yuan(a.balance_cents)))", systemImage: spec.sfSymbol)
                                            }
                                        }
                                    } label: {
                                        let cur = engine.snapshot.accounts.first(where: { $0.id == draftToAccountId })
                                        HStack(spacing: 5) {
                                            LedgerIconBadge(rawIcon: cur?.icon ?? "icon:bank", name: cur?.name ?? "转入账户", size: 14, style: .plain)
                                            Text(cur?.name ?? "转入账户")
                                                .font(.caption.weight(.semibold))
                                            Image(systemName: "chevron.down")
                                                .font(.caption2)
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                                    }
                                    .tint(.primary)
                                }
                            }

                            HStack(spacing: 8) {
                                TextField("备注（可选）", text: $draftNote)
                                    .font(.subheadline)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))

                                DatePicker("", selection: $draftDate, displayedComponents: [.date, .hourAndMinute])
                                    .labelsHidden()
                                    .environment(\.locale, Locale(identifier: "zh_CN"))
                            }

                            DisclosureGroup("更多选项（标签 / 优惠 / 预算与报销）", isExpanded: $showMoreDraftOptions) {
                                VStack(spacing: 8) {
                                    HStack(spacing: 8) {
                                        TextField("#标签（空格分隔）", text: $draftTagsText)
                                            .font(.caption)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 8)
                                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                                        if draftKind == "expense" {
                                            HStack(spacing: 4) {
                                                Text("优惠").font(.caption).foregroundStyle(.secondary)
                                                TextField("0", text: $draftDiscountText)
                                                    .keyboardType(.decimalPad)
                                                    .multilineTextAlignment(.trailing)
                                                    .font(.caption.monospacedDigit())
                                                    .frame(width: 60)
                                                    .padding(.horizontal, 8)
                                                    .padding(.vertical, 7)
                                                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                                            }
                                        }
                                    }

                                    if !recentTags.isEmpty {
                                        ScrollView(.horizontal, showsIndicators: false) {
                                            HStack(spacing: 6) {
                                                ForEach(recentTags, id: \.self) { t in
                                                    Button("#\(t)") {
                                                        let existing = SmartLedgerParser.parseTags(draftTagsText)
                                                        if !existing.contains(t) {
                                                            draftTagsText = (existing + [t]).joined(separator: " ")
                                                        }
                                                    }
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                                    .padding(.horizontal, 8)
                                                    .padding(.vertical, 4)
                                                    .background(Color.primary.opacity(0.06), in: Capsule())
                                                    .buttonStyle(.plain)
                                                }
                                            }
                                        }
                                    }

                                    if draftKind == "expense" {
                                        HStack(spacing: 16) {
                                            Toggle("不计预算", isOn: $draftExcludeBudget).font(.caption)
                                            Toggle("待报销", isOn: $draftReimburse).font(.caption)
                                        }
                                        .tint(.primary)
                                    }
                                }
                                .padding(.top, 6)
                            }
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        }

                        if let eid = editingId {
                            Button("删除这笔账单", role: .destructive) {
                                Task {
                                    await engine.deleteLedgerEntry(id: eid)
                                    resetDraftForNew()
                                    showComposerSheet = false
                                }
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.bordered)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }

                Divider()

                // Pinned Bottom Amount Bar + Tactile Calculator Keypad (iCost style)
                VStack(spacing: 8) {
                    HStack {
                        Text(draftExpr.isEmpty ? "点下方数字键输入（支持 + / -）" : draftExpr)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer()
                        Text("¥\(String(format: "%.2f", calcValue))")
                            .font(.system(size: 26, weight: .bold).monospacedDigit())
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 11))

                    let keys: [[(String, String)]] = [
                        [("7", "7"), ("8", "8"), ("9", "9"), ("back", "⌫")],
                        [("4", "4"), ("5", "5"), ("6", "6"), ("+", "+")],
                        [("1", "1"), ("2", "2"), ("3", "3"), ("-", "-")],
                        [(".", "."), ("0", "0"), ("clear", "清空"), ("save", editingId == nil ? "完成" : "保存")]
                    ]
                    VStack(spacing: 7) {
                        ForEach(0..<keys.count, id: \.self) { rowIdx in
                            HStack(spacing: 7) {
                                ForEach(0..<keys[rowIdx].count, id: \.self) { colIdx in
                                    let (code, label) = keys[rowIdx][colIdx]
                                    let isSave = code == "save"
                                    Button {
                                        handleKey(code)
                                    } label: {
                                        Text(label)
                                            .font(.system(size: isSave ? 16 : 19, weight: .semibold))
                                            .frame(maxWidth: .infinity, minHeight: 45)
                                            .foregroundStyle(isSave ? Color(.systemBackground) : Color.primary)
                                            .background(
                                                isSave ? Color.primary : Color.primary.opacity(0.07),
                                                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 12)
                .background(Color(.secondarySystemGroupedBackground))
            }
            .background(Color(.systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { showComposerSheet = false }
                }
                ToolbarItem(placement: .principal) {
                    Picker("类型", selection: $draftKind) {
                        Text("支出").tag("expense")
                        Text("收入").tag("income")
                        Text("转账").tag("transfer")
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 190)
                    .onChange(of: draftKind) { _, _ in
                        draftSubcategoryId = ""
                        ensureDraftDefaults()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    PhotosPicker(selection: $pickedPhotoItem, matching: .images) {
                        if isRecognizingPhoto {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "camera.viewfinder")
                        }
                    }
                    .disabled(isRecognizingPhoto)
                }
            }
            .sheet(isPresented: $showAddCatSheet) {
                NavigationStack {
                    Form {
                        Section("分类名称") {
                            TextField("输入名称", text: $newCatName)
                        }
                        Section("选择专属矢量图标") {
                            LedgerIconPickerGrid(selectedIconKey: $newCatIcon)
                        }
                    }
                    .navigationTitle(addCatParentId == nil ? "新增一级分类" : "新增子分类")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") { showAddCatSheet = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("添加") {
                                let name = newCatName.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !name.isEmpty else { return }
                                let pid = addCatParentId
                                let ico = newCatIcon
                                showAddCatSheet = false
                                Task { await engine.addCategory(kind: draftKind, name: name, icon: ico, parentId: pid) }
                            }
                            .disabled(newCatName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }
                .presentationDetents([.medium, .large])
            }
        }
    }

    // MARK: - 3. Pro iCost-Style Statistics (Clean Period Stepper, No Redundant Hero)

    private var statsEntriesInPeriod: [PCLedgerEntry] {
        let yPrefix = String(engine.selectedMonth.prefix(4))
        switch statsPeriod {
        case .month:
            return bookScopedEntries.filter { $0.day.hasPrefix(engine.selectedMonth + "-") }
        case .year:
            return bookScopedEntries.filter { $0.day.hasPrefix(yPrefix + "-") }
        case .all:
            return bookScopedEntries
        }
    }

    private var statsSection: some View {
        let rawPeriodEntries = statsEntriesInPeriod
        let distinctAuthors = Array(Set(rawPeriodEntries.compactMap { e -> String? in
            let a = (e.author_name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return a.isEmpty ? nil : a
        })).sorted()
        let effectiveAuthorFilter = distinctAuthors.contains(statsAuthorFilter) ? statsAuthorFilter : "__all__"
        let periodEntries = effectiveAuthorFilter == "__all__"
            ? rawPeriodEntries
            : rawPeriodEntries.filter { ($0.author_name ?? "").trimmingCharacters(in: .whitespacesAndNewlines) == effectiveAuthorFilter }
        let expEntries = periodEntries.filter { $0.kind == "expense" }
        let incEntries = periodEntries.filter { $0.kind == "income" }
        let totalExp = expEntries.reduce(0) { $0 + $1.amount_cents }
        let totalInc = incEntries.reduce(0) { $0 + $1.amount_cents }
        let netBal = totalInc - totalExp
        let pendingReimburse = expEntries.filter { $0.reimburse == 1 }.reduce(0) { $0 + $1.amount_cents }

        let activeDaysCount: Int = {
            switch statsPeriod {
            case .month:
                let today = InkordFmt.todayString()
                if today.hasPrefix(engine.selectedMonth + "-") {
                    return max(1, Int(today.suffix(2)) ?? 1)
                }
                return 30
            case .year, .all:
                return max(1, Set(periodEntries.map(\.day)).count)
            }
        }()
        let dailyAvgCents = totalExp / activeDaysCount

        let cats = Dictionary(uniqueKeysWithValues: engine.snapshot.categories.map { ($0.id, $0) })
        let targetKind = statKind == "income" ? "income" : "expense"
        let targetRows = periodEntries.filter { $0.kind == targetKind }
        let targetTotal = targetRows.reduce(0) { $0 + $1.amount_cents }

        var agg: [String: (name: String, icon: String, cents: Int, count: Int)] = [:]
        for r in targetRows {
            let k = r.category_name.isEmpty ? "其他" : r.category_name
            let cur = agg[k] ?? (k, cats[r.category_id]?.icon ?? "📌", 0, 0)
            agg[k] = (cur.name, cur.icon, cur.cents + r.amount_cents, cur.count + 1)
        }
        let ranked: [CategoryStatItem] = agg.values
            .sorted { $0.cents > $1.cents }
            .enumerated()
            .map { idx, item in
                CategoryStatItem(
                    id: item.name,
                    name: item.name,
                    icon: item.icon,
                    cents: item.cents,
                    count: item.count,
                    color: chartPalette[idx % chartPalette.count]
                )
            }

        let trendPoints = buildTrendPoints(entries: periodEntries, kind: statKind)

        var tagAgg: [String: (cents: Int, count: Int)] = [:]
        for r in targetRows {
            for t in r.tags ?? [] where !t.isEmpty {
                let cur = tagAgg[t] ?? (0, 0)
                tagAgg[t] = (cur.cents + r.amount_cents, cur.count + 1)
            }
        }
        let rankedTags = tagAgg.sorted { $0.value.cents > $1.value.cents }
        let top5 = targetRows.sorted { $0.amount_cents > $1.amount_cents }.prefix(5)

        let parts = engine.selectedMonth.split(separator: "-")
        let periodLabel: String = {
            switch statsPeriod {
            case .month: return parts.count == 2 ? "\(parts[0])年\(Int(parts[1]) ?? 1)月" : engine.selectedMonth
            case .year: return "\(engine.selectedMonth.prefix(4))年"
            case .all: return "全部时间"
            }
        }()

        return VStack(spacing: 12) {
            // Compact Period + Date Stepper Card
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Picker("统计周期", selection: $statsPeriod) {
                        ForEach(LedgerStatsPeriod.allCases) { p in
                            Text(p.rawValue).tag(p)
                        }
                    }
                    .pickerStyle(.segmented)

                    if statsPeriod != .all {
                        HStack(spacing: 4) {
                            Button {
                                Task { await engine.changeMonth(delta: statsPeriod == .year ? -12 : -1) }
                            } label: {
                                Image(systemName: "chevron.left")
                                    .font(.caption.weight(.bold))
                                    .frame(width: 26, height: 26)
                                    .background(Color.primary.opacity(0.06), in: Circle())
                            }
                            .buttonStyle(.plain)

                            Text(periodLabel)
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .frame(minWidth: 64)

                            Button {
                                Task { await engine.changeMonth(delta: statsPeriod == .year ? 12 : 1) }
                            } label: {
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.bold))
                                    .frame(width: 26, height: 26)
                                    .background(Color.primary.opacity(0.06), in: Circle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Picker("指标", selection: $statKind) {
                    Text("支出分析").tag("expense")
                    Text("收入分析").tag("income")
                    Text("结余趋势").tag("balance")
                }
                .pickerStyle(.segmented)

                if distinctAuthors.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            let allSel = effectiveAuthorFilter == "__all__"
                            Button("全部成员") { statsAuthorFilter = "__all__" }
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .foregroundStyle(allSel ? Color(.systemBackground) : Color.primary)
                                .background(allSel ? Color.primary : Color.primary.opacity(0.07), in: Capsule())
                                .buttonStyle(.plain)

                            ForEach(distinctAuthors, id: \.self) { author in
                                let sel = effectiveAuthorFilter == author
                                Button(author) { statsAuthorFilter = author }
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .foregroundStyle(sel ? Color(.systemBackground) : Color.primary)
                                    .background(sel ? Color.primary : Color.primary.opacity(0.07), in: Capsule())
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(12)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

            // KPI Summary Card
            VStack(spacing: 10) {
                HStack {
                    statCell(title: "\(statsPeriod.rawValue)总支出", value: "¥\(InkordFmt.yuan(totalExp))")
                    Spacer()
                    statCell(title: "\(statsPeriod.rawValue)总收入", value: "¥\(InkordFmt.yuan(totalInc))")
                    Spacer()
                    statCell(title: "净结余", value: (netBal < 0 ? "-" : "") + "¥\(InkordFmt.yuan(abs(netBal)))")
                }
                Divider()
                HStack {
                    Text("日均支出 ¥\(InkordFmt.yuan(dailyAvgCents))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("共 \(periodEntries.count) 笔")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    if pendingReimburse > 0 {
                        Spacer()
                        Text("待报销 ¥\(InkordFmt.yuan(pendingReimburse))")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.orange)
                    }
                }
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

            // Trend Bar Chart
            VStack(alignment: .leading, spacing: 10) {
                let kindLabel = statKind == "income" ? "收入" : statKind == "balance" ? "结余" : "支出"
                Text("\(periodLabel) \(kindLabel)趋势")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)

                if trendPoints.allSatisfy({ $0.amountYuan == 0 }) {
                    Text("该周期暂无趋势数据")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                } else {
                    Chart(trendPoints) { pt in
                        BarMark(
                            x: .value("时间", pt.label),
                            y: .value("金额", pt.amountYuan)
                        )
                        .foregroundStyle(pt.amountYuan >= 0 ? Color.primary : Color.red)
                        .cornerRadius(3)
                    }
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: statsPeriod == .month ? 7 : 12)) { _ in
                            AxisValueLabel().font(.system(size: 9))
                        }
                    }
                    .frame(height: 150)
                }
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

            // Category Donut Chart + Drilldown
            if statKind != "balance" {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("\(statKind == "income" ? "收入" : "支出")分类构成")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text("点击分类看子分类与明细")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    if ranked.isEmpty {
                        Text("该周期暂无\(statKind == "income" ? "收入" : "支出")记录")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 18)
                    } else {
                        Chart(ranked.prefix(8)) { item in
                            SectorMark(
                                angle: .value("金额", Double(item.cents) / 100.0),
                                innerRadius: .ratio(0.56),
                                angularInset: 1.5
                            )
                            .cornerRadius(4)
                            .foregroundStyle(item.color)
                        }
                        .frame(height: 170)
                        .chartBackground { _ in
                            VStack(spacing: 2) {
                                Text(statKind == "income" ? "总收入" : "总支出")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text("¥\(InkordFmt.yuan(targetTotal))")
                                    .font(.subheadline.bold().monospacedDigit())
                            }
                        }

                        ForEach(ranked) { item in
                            let pct = targetTotal > 0 ? Double(item.cents) / Double(targetTotal) : 0
                            Button {
                                drilldownCategoryName = item.name
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 8) {
                                        LedgerIconBadge(rawIcon: item.icon, name: item.name, size: 28, style: .circle)
                                        Text(item.name)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.primary)
                                        Text("(\(item.count)笔)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Text("¥\(InkordFmt.yuan(item.cents)) · \(String(format: "%.1f%%", pct * 100))")
                                            .font(.subheadline.weight(.semibold).monospacedDigit())
                                            .foregroundStyle(.primary)
                                    }
                                    GeometryReader { g in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(Color.primary.opacity(0.08))
                                            Capsule().fill(item.color).frame(width: max(4, g.size.width * pct))
                                        }
                                    }
                                    .frame(height: 6)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            }

            if !rankedTags.isEmpty && statKind != "balance" {
                VStack(alignment: .leading, spacing: 8) {
                    Text("标签汇总")
                        .font(.subheadline.weight(.semibold))
                    ForEach(Array(rankedTags.prefix(8)), id: \.key) { tag, info in
                        HStack {
                            Text("#\(tag)").font(.subheadline.weight(.medium))
                            Text("(\(info.count)笔)").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Text("¥\(InkordFmt.yuan(info.cents))")
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                        }
                    }
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            }

            if !top5.isEmpty && statKind != "balance" {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(statKind == "income" ? "大额收入" : "大额支出") Top \(top5.count)")
                        .font(.subheadline.weight(.semibold))
                    ForEach(Array(top5)) { row in
                        Button {
                            loadDraftForEdit(row)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(row.displayCategoryTitle)\(row.note.isEmpty ? "" : " · \(row.note)")")
                                        .font(.subheadline)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text("\(row.day) \(row.hm)")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("¥\(InkordFmt.yuan(row.amount_cents))")
                                    .font(.subheadline.weight(.bold).monospacedDigit())
                                    .foregroundStyle(.primary)
                            }
                            .padding(.vertical, 3)
                        }
                        .buttonStyle(.plain)
                        if row.id != top5.last?.id { Divider() }
                    }
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            }
        }
    }

    private func buildTrendPoints(entries: [PCLedgerEntry], kind: String) -> [TrendBarPoint] {
        func bucketAmount(_ list: [PCLedgerEntry]) -> Double {
            if kind == "balance" {
                let inc = list.filter { $0.kind == "income" }.reduce(0) { $0 + $1.amount_cents }
                let exp = list.filter { $0.kind == "expense" }.reduce(0) { $0 + $1.amount_cents }
                return Double(inc - exp) / 100.0
            }
            return Double(list.filter { $0.kind == kind }.reduce(0) { $0 + $1.amount_cents }) / 100.0
        }

        switch statsPeriod {
        case .month:
            let grouped = Dictionary(grouping: entries) { Int($0.day.suffix(2)) ?? 1 }
            let maxDay = max(28, grouped.keys.max() ?? 30)
            return (1...min(31, maxDay)).map { d in
                TrendBarPoint(id: "d\(d)", label: "\(d)日", amountYuan: bucketAmount(grouped[d] ?? []))
            }
        case .year:
            let yPrefix = String(engine.selectedMonth.prefix(4))
            let grouped = Dictionary(grouping: entries) { String($0.day.prefix(7)) }
            return (1...12).map { m in
                let key = String(format: "%@-%02d", yPrefix, m)
                return TrendBarPoint(id: key, label: "\(m)月", amountYuan: bucketAmount(grouped[key] ?? []))
            }
        case .all:
            let grouped = Dictionary(grouping: entries) { String($0.day.prefix(4)) }
            let years = grouped.keys.sorted()
            return years.map { y in
                TrendBarPoint(id: y, label: "\(y)年", amountYuan: bucketAmount(grouped[y] ?? []))
            }
        }
    }

    private func categoryDrilldownSheet(categoryName: String) -> some View {
        let rows = statsEntriesInPeriod
            .filter { $0.kind == (statKind == "income" ? "income" : "expense") && ($0.category_name.isEmpty ? "其他" : $0.category_name) == categoryName }
            .sorted { $0.day > $1.day }
        let total = rows.reduce(0) { $0 + $1.amount_cents }
        var subAgg: [String: (cents: Int, count: Int)] = [:]
        for r in rows {
            let sName = (r.subcategory_name ?? "").isEmpty ? "未细分子类" : (r.subcategory_name ?? "")
            let cur = subAgg[sName] ?? (0, 0)
            subAgg[sName] = (cur.cents + r.amount_cents, cur.count + 1)
        }
        let rankedSubs = subAgg.sorted { $0.value.cents > $1.value.cents }

        return NavigationStack {
            List {
                if rankedSubs.count > 1 || (rankedSubs.first?.key != "未细分子类" && !rankedSubs.isEmpty) {
                    Section("子分类分布") {
                        ForEach(rankedSubs, id: \.key) { subName, info in
                            let pct = total > 0 ? Double(info.cents) / Double(total) * 100.0 : 0
                            HStack {
                                Text(subName).font(.subheadline)
                                Text("(\(info.count)笔)").font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                Text("¥\(InkordFmt.yuan(info.cents)) · \(String(format: "%.1f%%", pct))")
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                            }
                        }
                    }
                }
                Section("明细合计：¥\(InkordFmt.yuan(total))（共 \(rows.count) 笔）") {
                    ForEach(rows) { row in
                        Button {
                            drilldownCategoryName = nil
                            loadDraftForEdit(row)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(row.note.isEmpty ? row.displayCategoryTitle : "\(row.displayCategoryTitle) · \(row.note)")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text("\(row.day) \(row.hm)")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("¥\(InkordFmt.yuan(row.amount_cents))")
                                    .font(.subheadline.bold().monospacedDigit())
                                    .foregroundStyle(.primary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("\(categoryName) · 统计明细")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { drilldownCategoryName = nil }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - 4. Assets View (iCost-Style Grouped Asset / Credit / Excluded Sections)

    private var assetsSection: some View {
        let included = engine.snapshot.accounts.filter { ($0.exclude_assets ?? 0) == 0 }
        let assetAccts = included.filter { $0.kind != "credit" }
        let creditAccts = included.filter { $0.kind == "credit" }
        let excludedAccts = engine.snapshot.accounts.filter { ($0.exclude_assets ?? 0) == 1 }

        let pos = assetAccts.reduce(0) { $0 + $1.balance_cents }
        let neg = creditAccts.reduce(0) { $0 + $1.balance_cents }
        let net = pos + neg

        return VStack(spacing: 12) {
            // Net Assets Hero Card
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("净资产").font(.caption).foregroundStyle(.secondary)
                        Text("¥\(InkordFmt.yuan(net))")
                            .font(.system(size: 28, weight: .bold).monospacedDigit())
                    }
                    Spacer()
                    Button("＋ 新增账户") {
                        editingAccount = nil
                        acctName = ""
                        acctBalance = "0"
                        acctKind = "asset"
                        acctIcon = "icon:bank"
                        acctExcludeAssets = false
                        showAccountSheet = true
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(InkPrimaryButtonStyle(compact: true))
                }
                Divider()
                HStack {
                    statCell(title: "总资产", value: "¥\(InkordFmt.yuan(pos))")
                    Spacer()
                    statCell(title: "总负债", value: "¥\(InkordFmt.yuan(abs(neg)))")
                    Spacer()
                    statCell(title: "账户数", value: "\(engine.snapshot.accounts.count) 个")
                }
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

            if !assetAccts.isEmpty {
                accountGroupCard(title: "资金账户", totalCents: pos, accounts: assetAccts)
            }
            if !creditAccts.isEmpty {
                accountGroupCard(title: "信用 / 负债账户", totalCents: neg, accounts: creditAccts)
            }
            if !excludedAccts.isEmpty {
                let exclSum = excludedAccts.reduce(0) { $0 + $1.balance_cents }
                accountGroupCard(title: "不计入总资产", totalCents: exclSum, accounts: excludedAccts)
            }
        }
    }

    private func accountGroupCard(title: String, totalCents: Int, accounts: [PCAccount]) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("\(title) (\(accounts.count))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("¥\(InkordFmt.yuan(totalCents))")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(totalCents < 0 ? Color.red : Color.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)

            Divider().padding(.leading, 14)

            ForEach(accounts) { acct in
                Button {
                    editingAccount = acct
                    acctName = acct.name
                    acctBalance = InkordFmt.yuan(acct.balance_cents)
                    acctKind = acct.kind
                    acctIcon = acct.icon
                    acctExcludeAssets = (acct.exclude_assets ?? 0) == 1
                    showAccountSheet = true
                } label: {
                    HStack(spacing: 12) {
                        LedgerIconBadge(rawIcon: acct.icon, name: acct.name, size: 38, style: .circle)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Text(acct.name).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                if (acct.exclude_assets ?? 0) == 1 {
                                    Text("不计入")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.primary.opacity(0.08), in: Capsule())
                                }
                            }
                            Text(acct.kind == "credit" ? "信用账户 · 点击校准" : "资金账户 · 点击校准")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("¥\(InkordFmt.yuan(acct.balance_cents))")
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(acct.balance_cents < 0 ? Color.red : Color.primary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
                .buttonStyle(.plain)

                if acct.id != accounts.last?.id {
                    Divider().padding(.leading, 62)
                }
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - Account Editor Sheet

    private var accountEditorSheet: some View {
        NavigationStack {
            Form {
                Section("账户信息") {
                    TextField("账户名称", text: $acctName)
                    Picker("类型", selection: $acctKind) {
                        Text("资金账户").tag("asset")
                        Text("信用/负债账户").tag("credit")
                    }
                    TextField("当前余额（元，负债可填负数）", text: $acctBalance)
                        .keyboardType(.numbersAndPunctuation)
                    Toggle("不计入总资产（如双人小荷包）", isOn: $acctExcludeAssets)
                }
                Section("选择矢量图标") {
                    LedgerIconPickerGrid(selectedIconKey: $acctIcon)
                }
            }
            .navigationTitle(editingAccount == nil ? "新增账户" : "校准账户余额")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showAccountSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let name = acctName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !name.isEmpty else { return }
                        let bal = Double(acctBalance) ?? 0
                        let excl = acctExcludeAssets
                        showAccountSheet = false
                        Task {
                            await engine.saveAccount(id: editingAccount?.id, name: name, kind: acctKind, icon: acctIcon, balanceYuan: bal, excludeAssets: excl)
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - Helpers & Actions

    private func handlePickedScreenshot(_ item: PhotosPickerItem) async {
        isRecognizingPhoto = true
        defer {
            isRecognizingPhoto = false
            pickedPhotoItem = nil
        }
        guard let data = try? await item.loadTransferable(type: Data.self) else {
            engine.showToast("读取截图失败")
            return
        }
        let ocrText = await SmartLedgerParser.recognizeText(from: data)
        let parsed = SmartLedgerParser.parsePaymentText(ocrText)
        guard parsed.amount > 0 else {
            engine.showToast("未在截图中识别到付款金额")
            return
        }

        editingId = nil
        draftKind = parsed.kind
        draftExpr = String(format: "%.2f", parsed.amount)
        if let cat = engine.snapshot.topCategories(kind: parsed.kind).first(where: { $0.name == parsed.categoryName || $0.name.contains(parsed.categoryName) }) {
            draftCategoryId = cat.id
            if !parsed.subcategoryName.isEmpty,
               let sub = engine.snapshot.subCategories(of: cat.id).first(where: { $0.name == parsed.subcategoryName }) {
                draftSubcategoryId = sub.id
            } else {
                draftSubcategoryId = ""
            }
        }
        if let acct = engine.snapshot.accounts.first(where: { $0.name == parsed.accountName || $0.name.contains(parsed.accountName) }) {
            draftAccountId = acct.id
        }
        draftBookId = engine.activeBookId == "__all__" ? "default" : engine.activeBookId
        draftNote = parsed.merchant.isEmpty ? parsed.note : parsed.merchant
        draftDiscountText = parsed.discount > 0 ? String(format: "%.2f", parsed.discount) : ""

        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.timeZone = InkordFmt.shanghaiTZ
        df.dateFormat = "yyyy-MM-dd HH:mm"
        draftDate = df.date(from: "\(parsed.day) \(parsed.hm)") ?? Date()

        showComposerSheet = true
        engine.showToast("已识别：\(parsed.categoryName) ¥\(String(format: "%.2f", parsed.amount))")
    }

    private func tapHaptic() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func handleKey(_ code: String) {
        tapHaptic()
        switch code {
        case "back":
            if !draftExpr.isEmpty { draftExpr.removeLast() }
        case "clear":
            draftExpr = ""
        case "save":
            let amount = InkordFmt.evalCalculator(draftExpr)
            let day = InkordFmt.todayString(draftDate)
            let hm = InkordFmt.hmString(draftDate)
            let tags = SmartLedgerParser.parseTags(draftTagsText)
            let discount = Double(draftDiscountText) ?? 0
            Task {
                await engine.saveLedgerEntry(
                    editingId: editingId,
                    kind: draftKind,
                    amount: amount,
                    categoryId: draftCategoryId,
                    accountId: draftAccountId,
                    toAccountId: draftToAccountId,
                    day: day,
                    hm: hm,
                    note: draftNote,
                    excludeBudget: draftExcludeBudget,
                    reimburse: draftReimburse,
                    bookId: draftBookId,
                    tags: tags,
                    discountYuan: discount,
                    subcategoryId: draftSubcategoryId.isEmpty ? nil : draftSubcategoryId
                )
                if amount > 0 {
                    resetDraftForNew()
                    showComposerSheet = false
                }
            }
        case "+", "-":
            if draftExpr.isEmpty { return }
            if let last = draftExpr.last, last == "+" || last == "-" {
                draftExpr.removeLast()
            }
            draftExpr.append(code)
        case ".":
            let tail = draftExpr.split(whereSeparator: { $0 == "+" || $0 == "-" }).last ?? ""
            if tail.contains(".") { return }
            if tail.isEmpty { draftExpr.append("0") }
            draftExpr.append(".")
        default:
            if draftExpr.count < 24 {
                draftExpr.append(code)
            }
        }
    }

    private func consumePendingLedgerDeepLink() {
        if let tab = engine.pendingLedgerSubTab {
            engine.pendingLedgerSubTab = nil
            subTab = tab
        }
        if engine.pendingOpenLedgerComposer {
            engine.pendingOpenLedgerComposer = false
            resetDraftForNew()
            showComposerSheet = true
        }
    }

    private func ensureDraftDefaults() {
        if let firstAcct = engine.snapshot.accounts.first?.id,
           !engine.snapshot.accounts.contains(where: { $0.id == draftAccountId }) {
            draftAccountId = firstAcct
        }
        if engine.snapshot.accounts.count >= 2,
           !engine.snapshot.accounts.contains(where: { $0.id == draftToAccountId }) {
            draftToAccountId = engine.snapshot.accounts[1].id
        }
        if draftKind != "transfer" {
            let valid = engine.snapshot.topCategories(kind: draftKind)
            if !valid.contains(where: { $0.id == draftCategoryId }), let first = valid.first {
                draftCategoryId = first.id
                draftSubcategoryId = ""
            }
        }
        if !engine.snapshot.resolvedBooks.contains(where: { $0.id == draftBookId }) {
            draftBookId = engine.activeBookId == "__all__" ? "default" : engine.activeBookId
        }
    }

    private func resetDraftForNew() {
        editingId = nil
        draftKind = "expense"
        draftExpr = ""
        draftSubcategoryId = ""
        draftNote = ""
        draftTagsText = ""
        draftDiscountText = ""
        draftExcludeBudget = false
        draftReimburse = false
        showMoreDraftOptions = false
        draftDate = Date()
        draftBookId = engine.activeBookId == "__all__" ? "default" : engine.activeBookId
        ensureDraftDefaults()
    }

    private func loadDraftForEdit(_ row: PCLedgerEntry) {
        editingId = row.id
        draftKind = row.kind
        draftExpr = InkordFmt.yuan(row.amount_cents)
        draftCategoryId = row.category_id
        draftSubcategoryId = row.subcategory_id ?? ""
        draftAccountId = row.account_id
        draftToAccountId = row.to_account_id.isEmpty ? (engine.snapshot.accounts.dropFirst().first?.id ?? "alipay") : row.to_account_id
        draftBookId = row.effectiveBookId
        draftNote = row.note
        draftTagsText = (row.tags ?? []).joined(separator: " ")
        draftDiscountText = (row.discount_cents ?? 0) > 0 ? InkordFmt.yuan(row.discount_cents ?? 0) : ""
        draftExcludeBudget = row.exclude_budget == 1
        draftReimburse = row.reimburse == 1
        showMoreDraftOptions = !draftTagsText.isEmpty || !draftDiscountText.isEmpty || draftExcludeBudget || draftReimburse
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.timeZone = InkordFmt.shanghaiTZ
        df.dateFormat = "yyyy-MM-dd HH:mm"
        draftDate = df.date(from: "\(row.day) \(row.hm)") ?? Date()
        showComposerSheet = true
    }
}

// MARK: - Reusable Multi-Book Manager View (Used in Global Settings & Ledger Sheet)

struct BooksManagerView: View {
    @ObservedObject var engine: InkordEngine

    @State private var editingBook: PCLedgerBook? = nil
    @State private var bookNameInput = ""
    @State private var bookIconInput = "icon:book"
    @State private var bookBudgetInput = "0"

    var body: some View {
        Form {
            Section("已有账本（点选编辑）") {
                ForEach(engine.snapshot.resolvedBooks) { book in
                    let cnt = engine.snapshot.entries.filter { $0.effectiveBookId == book.id }.count
                    HStack {
                        Button {
                            editingBook = book
                            bookNameInput = book.name
                            bookIconInput = LedgerIconCatalog.resolve(rawIcon: book.icon, name: book.name).key
                            bookBudgetInput = book.budget_cents > 0 ? InkordFmt.yuan(book.budget_cents) : "0"
                        } label: {
                            HStack(spacing: 10) {
                                LedgerIconBadge(rawIcon: book.icon, name: book.name, size: 30, style: .circle)
                                Text(book.name)
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text("\(cnt) 笔")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if book.id != "default" {
                            Button(role: .destructive) {
                                engine.deleteBook(id: book.id)
                            } label: {
                                Image(systemName: "trash").font(.caption)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            }

            Section(editingBook == nil ? "新建账本（如 旅行 / 恋爱 / 装修 / 副业）" : "编辑账本「\(editingBook?.name ?? "")」") {
                TextField("账本名称", text: $bookNameInput)
                TextField("独立月预算（元，0 为不设）", text: $bookBudgetInput)
                    .keyboardType(.decimalPad)
                LedgerIconPickerGrid(selectedIconKey: $bookIconInput)
                HStack {
                    if editingBook != nil {
                        Button("改为新建") {
                            editingBook = nil
                            bookNameInput = ""
                            bookIconInput = "icon:book"
                            bookBudgetInput = "0"
                        }
                        .buttonStyle(.bordered)
                        .tint(.primary)
                    }
                    Spacer()
                    Button(editingBook == nil ? "创建账本" : "保存修改") {
                        let b = Double(bookBudgetInput) ?? 0
                        engine.saveBook(id: editingBook?.id, name: bookNameInput, icon: bookIconInput, budgetYuan: b)
                        editingBook = nil
                        bookNameInput = ""
                        bookIconInput = "icon:book"
                        bookBudgetInput = "0"
                    }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(InkPrimaryButtonStyle(compact: true))
                    .disabled(bookNameInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .navigationTitle("多账本管理")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Reusable iCost-Style Category & Subcategory Manager View (Custom Vector Icons)

struct CategoryManagerView: View {
    @ObservedObject var engine: InkordEngine

    @State private var selectedKind: String = "expense"
    @State private var showEditor = false
    @State private var editingCategory: PCCategory? = nil
    @State private var parentIdForNew: String? = nil
    @State private var nameInput: String = ""
    @State private var iconInput: String = "icon:other"

    private let subColumns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        let parents = engine.snapshot.topCategories(kind: selectedKind)

        return VStack(spacing: 0) {
            Picker("收支类型", selection: $selectedKind) {
                Text("支出").tag("expense")
                Text("收入").tag("income")
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color(.systemGroupedBackground))

            ScrollView {
                VStack(spacing: 12) {
                    ForEach(parents) { parent in
                        let subs = engine.snapshot.subCategories(of: parent.id)
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                LedgerIconBadge(rawIcon: parent.icon, name: parent.name, size: 38, style: .circle)
                                Text(parent.name)
                                    .font(.headline)
                                Spacer()
                                Menu {
                                    Button("编辑名称/图标") {
                                        editingCategory = parent
                                        parentIdForNew = nil
                                        nameInput = parent.name
                                        iconInput = LedgerIconCatalog.resolve(rawIcon: parent.icon, name: parent.name).key
                                        showEditor = true
                                    }
                                    Button("添加子分类") {
                                        editingCategory = nil
                                        parentIdForNew = parent.id
                                        nameInput = ""
                                        iconInput = LedgerIconCatalog.resolve(rawIcon: parent.icon, name: parent.name).key
                                        showEditor = true
                                    }
                                    Divider()
                                    Button("删除该分类及子分类", role: .destructive) {
                                        engine.deleteCategory(id: parent.id)
                                    }
                                } label: {
                                    Image(systemName: "ellipsis.circle")
                                        .font(.title3)
                                        .foregroundStyle(.secondary)
                                }
                            }

                            LazyVGrid(columns: subColumns, spacing: 8) {
                                ForEach(subs) { sub in
                                    Menu {
                                        Button("编辑子分类") {
                                            editingCategory = sub
                                            parentIdForNew = parent.id
                                            nameInput = sub.name
                                            iconInput = LedgerIconCatalog.resolve(rawIcon: sub.icon, name: sub.name).key
                                            showEditor = true
                                        }
                                        Button("删除子分类", role: .destructive) {
                                            engine.deleteCategory(id: sub.id)
                                        }
                                    } label: {
                                        VStack(spacing: 5) {
                                            LedgerIconBadge(rawIcon: sub.icon, name: sub.name, size: 36, style: .circle)
                                            Text(sub.name)
                                                .font(.caption2)
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                    }
                                }

                                Button {
                                    editingCategory = nil
                                    parentIdForNew = parent.id
                                    nameInput = ""
                                    iconInput = LedgerIconCatalog.resolve(rawIcon: parent.icon, name: parent.name).key
                                    showEditor = true
                                } label: {
                                    VStack(spacing: 5) {
                                        Image(systemName: "plus")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                            .frame(width: 36, height: 36)
                                            .background(Color.primary.opacity(0.06), in: Circle())
                                        Text("添加")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(10)
                            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
                        }
                        .padding(14)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 28)
            }
            .background(Color(.systemGroupedBackground))
        }
        .navigationTitle("分类与子分类")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editingCategory = nil
                    parentIdForNew = nil
                    nameInput = ""
                    iconInput = selectedKind == "income" ? "icon:salary" : "icon:other"
                    showEditor = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showEditor) {
            NavigationStack {
                Form {
                    Section("分类名称") {
                        HStack(spacing: 10) {
                            LedgerIconBadge(rawIcon: iconInput, name: nameInput, size: 36, style: .circle)
                            TextField("输入分类名称", text: $nameInput)
                        }
                    }
                    Section("选择专属矢量图标") {
                        LedgerIconPickerGrid(selectedIconKey: $iconInput)
                    }
                }
                .navigationTitle(
                    editingCategory != nil
                        ? "编辑分类"
                        : (parentIdForNew == nil ? "新增\(selectedKind == "income" ? "收入" : "支出")一级分类" : "新增子分类")
                )
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { showEditor = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            let n = nameInput.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !n.isEmpty else { return }
                            let ico = iconInput
                            showEditor = false
                            if let existing = editingCategory {
                                engine.updateCategory(id: existing.id, name: n, icon: ico)
                            } else {
                                let pid = parentIdForNew
                                let kind = selectedKind
                                Task { await engine.addCategory(kind: kind, name: n, icon: ico, parentId: pid) }
                            }
                        }
                        .disabled(nameInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }
}
