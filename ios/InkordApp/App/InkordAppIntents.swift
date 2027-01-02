import AppIntents
import Foundation

// MARK: - Dynamic AppEntities for iPhone Shortcuts Pickers (Books / Accounts / Categories + Subcategories)

struct LedgerBookEntity: AppEntity, Hashable {
    let id: String
    let name: String
    let icon: String

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "账本"
    static var defaultQuery = LedgerBookQuery()

    var displayRepresentation: DisplayRepresentation {
        let spec = LedgerIconCatalog.resolve(rawIcon: icon, name: name)
        return DisplayRepresentation(title: "\(name)", image: .init(systemName: spec.sfSymbol))
    }
}

struct LedgerBookQuery: EntityStringQuery {
    static func allEntities() -> [LedgerBookEntity] {
        let snap = LocalVaultStore.load()?.snapshot ?? .empty(today: InkordFmt.todayString())
        return snap.resolvedBooks.map { LedgerBookEntity(id: $0.id, name: $0.name, icon: $0.icon) }
    }

    func entities(for identifiers: [String]) async throws -> [LedgerBookEntity] {
        Self.allEntities().filter { identifiers.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [LedgerBookEntity] {
        let q = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return Self.allEntities() }
        return Self.allEntities().filter { $0.name.lowercased().contains(q) }
    }

    func suggestedEntities() async throws -> [LedgerBookEntity] {
        Self.allEntities()
    }
}

struct LedgerAccountEntity: AppEntity, Hashable {
    let id: String
    let name: String
    let icon: String
    let kind: String

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "账户"
    static var defaultQuery = LedgerAccountQuery()

    var displayRepresentation: DisplayRepresentation {
        let spec = LedgerIconCatalog.resolve(rawIcon: icon, name: name)
        return DisplayRepresentation(
            title: "\(name)",
            subtitle: kind == "credit" ? "信用账户" : "资金账户",
            image: .init(systemName: spec.sfSymbol)
        )
    }
}

struct LedgerAccountQuery: EntityStringQuery {
    static func allEntities() -> [LedgerAccountEntity] {
        let snap = LocalVaultStore.load()?.snapshot ?? .empty(today: InkordFmt.todayString())
        return snap.accounts
            .filter { $0.archived == 0 }
            .sorted { $0.sort_order < $1.sort_order }
            .map { LedgerAccountEntity(id: $0.id, name: $0.name, icon: $0.icon, kind: $0.kind) }
    }

    func entities(for identifiers: [String]) async throws -> [LedgerAccountEntity] {
        Self.allEntities().filter { identifiers.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [LedgerAccountEntity] {
        let q = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return Self.allEntities() }
        return Self.allEntities().filter { $0.name.lowercased().contains(q) }
    }

    func suggestedEntities() async throws -> [LedgerAccountEntity] {
        Self.allEntities()
    }
}

struct LedgerCategoryEntity: AppEntity, Hashable {
    let id: String
    let kind: String // "expense" | "income"
    let parentId: String?
    let parentName: String
    let name: String
    let icon: String

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "收支分类"
    static var defaultQuery = LedgerCategoryQuery()

    var displayTitle: String {
        let prefix = kind == "income" ? "[收入] " : ""
        if let p = parentId, !p.isEmpty {
            return "\(prefix)\(parentName) / \(name)"
        }
        return "\(prefix)\(name)"
    }

    var displayRepresentation: DisplayRepresentation {
        let spec = LedgerIconCatalog.resolve(rawIcon: icon, name: name)
        return DisplayRepresentation(title: "\(displayTitle)", image: .init(systemName: spec.sfSymbol))
    }
}

struct LedgerCategoryQuery: EntityStringQuery {
    static func allEntities() -> [LedgerCategoryEntity] {
        let snap = LocalVaultStore.load()?.snapshot ?? .empty(today: InkordFmt.todayString())
        var result: [LedgerCategoryEntity] = []
        for kind in ["expense", "income"] {
            let parents = snap.topCategories(kind: kind)
            for parent in parents {
                result.append(LedgerCategoryEntity(
                    id: parent.id,
                    kind: parent.kind,
                    parentId: nil,
                    parentName: parent.name,
                    name: parent.name,
                    icon: parent.icon
                ))
                let subs = snap.subCategories(of: parent.id)
                for sub in subs {
                    result.append(LedgerCategoryEntity(
                        id: sub.id,
                        kind: sub.kind,
                        parentId: parent.id,
                        parentName: parent.name,
                        name: sub.name,
                        icon: sub.icon
                    ))
                }
            }
        }
        return result
    }

    func entities(for identifiers: [String]) async throws -> [LedgerCategoryEntity] {
        Self.allEntities().filter { identifiers.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [LedgerCategoryEntity] {
        let q = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return Self.allEntities() }
        return Self.allEntities().filter {
            $0.name.lowercased().contains(q) || $0.parentName.lowercased().contains(q)
        }
    }

    static func topLevelEntities(onlyKind: String? = nil, preferredKind: String = "expense") -> [LedgerCategoryEntity] {
        let snap = LocalVaultStore.load()?.snapshot ?? .empty(today: InkordFmt.todayString())
        let orderedKinds: [String]
        if let exact = onlyKind, exact == "expense" || exact == "income" {
            orderedKinds = [exact]
        } else {
            orderedKinds = preferredKind == "income" ? ["income", "expense"] : ["expense", "income"]
        }
        var result: [LedgerCategoryEntity] = []
        for kind in orderedKinds {
            for parent in snap.topCategories(kind: kind) {
                result.append(LedgerCategoryEntity(
                    id: parent.id,
                    kind: parent.kind,
                    parentId: nil,
                    parentName: parent.name,
                    name: parent.name,
                    icon: parent.icon
                ))
            }
        }
        return result
    }

    static func subEntities(of parent: LedgerCategoryEntity) -> [LedgerCategoryEntity] {
        let snap = LocalVaultStore.load()?.snapshot ?? .empty(today: InkordFmt.todayString())
        return snap.subCategories(of: parent.id).map { sub in
            LedgerCategoryEntity(
                id: sub.id,
                kind: sub.kind,
                parentId: parent.id,
                parentName: parent.name,
                name: sub.name,
                icon: sub.icon
            )
        }
    }

    func suggestedEntities() async throws -> [LedgerCategoryEntity] {
        Self.allEntities()
    }
}

enum LedgerKindOption: String, AppEnum {
    case expense
    case income
    case transfer

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "记账类型"
    static var caseDisplayRepresentations: [LedgerKindOption: DisplayRepresentation] = [
        .expense: DisplayRepresentation(title: "支出", image: .init(systemName: "arrow.up.circle.fill")),
        .income: DisplayRepresentation(title: "收入", image: .init(systemName: "arrow.down.circle.fill")),
        .transfer: DisplayRepresentation(title: "转账", image: .init(systemName: "arrow.left.arrow.right.circle.fill"))
    ]
}

// MARK: - Local-First Direct Vault Mutator for Shortcuts / App Intents

enum InkordIntentBridge {
    private static func loadOrCreateVault() -> LocalVaultPayload {
        if let saved = LocalVaultStore.load() {
            return saved
        }
        return LocalVaultPayload(
            user: "",
            snapshot: .empty(today: InkordFmt.todayString()),
            plannerDay: [],
            widget: nil,
            queue: [],
            lastSyncedAt: nil,
            cloudLedgerSyncEnabled: false
        )
    }

    static func resolveBookId(in snapshot: PCSnapshot, bookIdOrName: String?) -> String {
        let clean = (bookIdOrName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty {
            if let match = snapshot.resolvedBooks.first(where: { $0.id == clean || $0.name == clean }) {
                return match.id
            }
        }
        let active = snapshot.effectiveActiveBookId
        return active == "__all__" ? "default" : active
    }

    static func logExpense(
        amount: Double,
        categoryName: String,
        accountName: String,
        note: String,
        kind: String = "expense",
        day: String? = nil,
        hm: String? = nil,
        tags: [String] = [],
        discountYuan: Double = 0,
        bookName: String? = nil,
        subcategoryName: String? = nil,
        categoryIdOverride: String? = nil,
        accountIdOverride: String? = nil,
        toAccountIdOverride: String? = nil,
        bookIdOverride: String? = nil,
        source: String = "shortcut_local"
    ) -> String {
        let cents = Int((amount * 100.0).rounded())
        guard cents > 0 else { return "金额必须大于 0" }
        var vault = loadOrCreateVault()
        let entryDay = (day?.count == 10 ? day! : InkordFmt.todayString())
        let entryHm = (hm?.count == 5 ? hm! : InkordFmt.hmString())

        var resolvedKind = kind
        var parentCat: PCCategory? = nil
        var subCat: PCCategory? = nil

        if resolvedKind != "transfer" {
            if let cid = categoryIdOverride, !cid.isEmpty,
               let direct = vault.snapshot.categories.first(where: { $0.id == cid }) {
                resolvedKind = direct.kind
                if direct.isSubcategory, let pid = direct.parent_id {
                    subCat = direct
                    parentCat = vault.snapshot.categories.first(where: { $0.id == pid })
                } else {
                    parentCat = direct
                }
            }
            if parentCat == nil {
                let cleanCat = categoryName.trimmingCharacters(in: .whitespacesAndNewlines)
                parentCat = vault.snapshot.categories.first(where: { $0.kind == resolvedKind && !$0.isSubcategory && ($0.name == cleanCat || $0.id == cleanCat) })
                    ?? vault.snapshot.categories.first(where: { $0.kind == resolvedKind && !$0.isSubcategory && ($0.name.contains(cleanCat) || cleanCat.contains($0.name)) })
                    ?? vault.snapshot.categories.first(where: { $0.kind == resolvedKind && !$0.isSubcategory })
            }
            if subCat == nil, let p = parentCat, let subName = subcategoryName?.trimmingCharacters(in: .whitespacesAndNewlines), !subName.isEmpty {
                subCat = vault.snapshot.categories.first(where: { ($0.parent_id ?? "") == p.id && ($0.name == subName || $0.id == subName) })
            }
        }

        let catId = resolvedKind == "transfer" ? "transfer" : (parentCat?.id ?? (resolvedKind == "income" ? "inc_other" : "exp_other"))
        let catLabel = resolvedKind == "transfer" ? "转账" : (parentCat?.name ?? (categoryName.isEmpty ? "其他" : categoryName))

        let acctIdx: Int
        if let aid = accountIdOverride, !aid.isEmpty,
           let i = vault.snapshot.accounts.firstIndex(where: { $0.id == aid }) {
            acctIdx = i
        } else {
            acctIdx = vault.snapshot.accounts.firstIndex(where: { $0.name == accountName || $0.id == accountName }) ?? 0
        }
        let acctId = vault.snapshot.accounts.indices.contains(acctIdx) ? vault.snapshot.accounts[acctIdx].id : "wechat"
        let acctLabel = vault.snapshot.accounts.indices.contains(acctIdx) ? vault.snapshot.accounts[acctIdx].name : "微信"

        var toAcctIdx: Int? = nil
        var toAcctId = ""
        var toAcctLabel = ""
        if resolvedKind == "transfer" {
            if let tid = toAccountIdOverride, !tid.isEmpty,
               let i = vault.snapshot.accounts.firstIndex(where: { $0.id == tid }) {
                toAcctIdx = i
            } else if let fallbackIdx = vault.snapshot.accounts.indices.first(where: { $0 != acctIdx }) {
                toAcctIdx = fallbackIdx
            }
            if let ti = toAcctIdx {
                toAcctId = vault.snapshot.accounts[ti].id
                toAcctLabel = vault.snapshot.accounts[ti].name
            }
            guard !toAcctId.isEmpty, toAcctId != acctId else {
                return "转账失败：转出账户和转入账户不能相同"
            }
        }

        let bookId = resolveBookId(in: vault.snapshot, bookIdOrName: bookIdOverride ?? bookName)
        let bookLabel = vault.snapshot.resolvedBooks.first(where: { $0.id == bookId })?.name ?? "日常账本"
        let discountCents = resolvedKind == "transfer" ? 0 : max(0, Int((discountYuan * 100.0).rounded()))

        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let entry = PCLedgerEntry(
            id: UUID().uuidString,
            kind: resolvedKind,
            amount_cents: cents,
            category_id: catId,
            category_name: catLabel,
            account_id: acctId,
            to_account_id: toAcctId,
            day: entryDay,
            hm: entryHm,
            note: note,
            exclude_budget: 0,
            reimburse: 0,
            source: source,
            book_id: bookId,
            tags: tags,
            discount_cents: discountCents,
            subcategory_id: resolvedKind == "transfer" ? nil : subCat?.id,
            subcategory_name: resolvedKind == "transfer" ? nil : subCat?.name,
            created_at: nowMs,
            updated_at: nowMs
        )
        vault.snapshot.entries.insert(entry, at: 0)
        if vault.snapshot.accounts.indices.contains(acctIdx) {
            if resolvedKind == "income" {
                vault.snapshot.accounts[acctIdx].balance_cents += cents
            } else {
                vault.snapshot.accounts[acctIdx].balance_cents -= cents
            }
        }
        if resolvedKind == "transfer", let ti = toAcctIdx, vault.snapshot.accounts.indices.contains(ti) {
            vault.snapshot.accounts[ti].balance_cents += cents
        }
        vault.snapshot.month = String(entryDay.prefix(7))
        LocalVaultStore.save(vault)
        NotificationCenter.default.post(name: .inkordLocalVaultDidChange, object: nil)
        let notePart = note.isEmpty ? "" : " · \(note)"
        if resolvedKind == "transfer" {
            return "已转账[\(bookLabel)]：\(acctLabel) → \(toAcctLabel) ¥\(InkordFmt.yuan(cents))\(notePart)"
        }
        let sign = resolvedKind == "income" ? "+" : "-"
        let catDisplay = subCat.map { "\(catLabel)·\($0.name)" } ?? catLabel
        return "已入账[\(bookLabel)]：\(catDisplay) \(sign)¥\(InkordFmt.yuan(cents))（\(acctLabel)\(notePart)）"
    }

    static func logFromSmartScreenshot(
        imageData: Data?,
        extractedText: String?,
        overrideNote: String?,
        overrideTime: String?,
        tagsRaw: String?,
        overrideAmount: Double?,
        discountAmount: Double?,
        bookName: String? = nil,
        categoryIdOverride: String? = nil,
        accountIdOverride: String? = nil,
        bookIdOverride: String? = nil
    ) async -> String {
        var combinedText = (extractedText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if combinedText.isEmpty, let imageData, !imageData.isEmpty {
            combinedText = await SmartLedgerParser.recognizeText(from: imageData)
        }
        let parsed = SmartLedgerParser.parsePaymentText(
            combinedText,
            overrideAmount: overrideAmount,
            discountAmount: discountAmount,
            overrideNote: overrideNote,
            overrideTime: overrideTime,
            tagsRaw: tagsRaw
        )
        guard parsed.amount > 0 else {
            return "未从截图/文本中识别到有效金额，请确认截图包含付款金额或在参数中手动填写金额。"
        }
        return logExpense(
            amount: parsed.amount,
            categoryName: parsed.categoryName,
            accountName: parsed.accountName,
            note: parsed.note,
            kind: parsed.kind,
            day: parsed.day,
            hm: parsed.hm,
            tags: parsed.tags,
            discountYuan: parsed.discount,
            bookName: bookName,
            subcategoryName: parsed.subcategoryName,
            categoryIdOverride: categoryIdOverride,
            accountIdOverride: accountIdOverride,
            bookIdOverride: bookIdOverride,
            source: "shortcut_ocr"
        )
    }

    static func createWikiNote(title: String, folder: String, content: String) -> String {
        let note = LocalWikiDisk.upsert(
            id: nil,
            title: title,
            folder: folder.isEmpty ? "快捷记录" : folder,
            tags: ["快捷指令"],
            content: content,
            pinned: false
        )
        NotificationCenter.default.post(name: .inkordLocalWikiDidChange, object: nil)
        return "已写入本地知识库「\(note.title)」"
    }

    static func addReminder(
        rawText: String,
        listName: String,
        dueDate: Date?,
        remindTime: Date?,
        smartParseParcel: Bool
    ) -> String {
        let cleanedRaw = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedRaw.isEmpty else { return "提醒内容不能为空" }

        let parsed = smartParseParcel ? ParcelSMSParser.parse(cleanedRaw) : ParcelParseResult(title: String(cleanedRaw.prefix(100)), note: cleanedRaw.count > 100 ? cleanedRaw : "", matched: false)
        let finalTitle = parsed.title.isEmpty ? String(cleanedRaw.prefix(80)) : parsed.title
        let finalList = listName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "待取件" : listName.trimmingCharacters(in: .whitespacesAndNewlines)
        let dueStr = InkordFmt.todayString(dueDate ?? Date())
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let newId = "rem_\(UUID().uuidString.prefix(10).lowercased())"

        var vault = LocalVaultStore.load() ?? LocalVaultPayload(
            user: "",
            snapshot: .empty(today: InkordFmt.todayString()),
            plannerDay: [],
            widget: nil,
            queue: [],
            lastSyncedAt: nil,
            cloudLedgerSyncEnabled: false
        )
        let item = PCReminder(
            id: newId,
            ios_id: "",
            list_name: finalList,
            title: finalTitle,
            notes: parsed.note,
            due_date: dueStr,
            priority: 0,
            done: 0,
            done_at: nil,
            source: smartParseParcel && parsed.matched ? "shortcut_parcel" : "shortcut_local",
            updated_at: nowMs
        )
        vault.snapshot.reminders.insert(item, at: 0)
        LocalVaultStore.save(vault)

        if let alarm = remindTime {
            LocalNotificationScheduler.scheduleReminder(id: newId, title: finalTitle, listName: finalList, fireDate: alarm)
        }

        // Refresh widget summary immediately so Home Screen shows the new item without opening App
        if let cur = InkordStore.load() {
            let openRems = vault.snapshot.reminders
                .filter { $0.done == 0 }
                .sorted { a, b in
                    let pa = (a.list_name == "待取件" ? 0 : (a.list_name == "采购清单" ? 1 : 2))
                    let pb = (b.list_name == "待取件" ? 0 : (b.list_name == "采购清单" ? 1 : 2))
                    if pa != pb { return pa < pb }
                    return (a.updated_at ?? 0) > (b.updated_at ?? 0)
                }
            let widgetRems = openRems.prefix(6).map { r in
                InkordSummary.ReminderWidgetItem(
                    id: r.id,
                    title: r.title,
                    listName: r.list_name.isEmpty ? "提醒事项" : r.list_name,
                    dueDate: r.due_date.count >= 10 ? String(r.due_date.dropFirst(5)) : r.due_date
                )
            }
            let updated = InkordSummary(
                day: cur.day,
                weekday: cur.weekday,
                generatedAt: Date().timeIntervalSince1970 * 1000.0,
                version: "5.2.0",
                todos: cur.todos,
                kitchen: cur.kitchen,
                server: cur.server,
                personal: InkordSummary.PersonalWidgetSummary(
                    monthExpenseYuan: cur.personal?.monthExpenseYuan ?? "0.00",
                    openReminders: openRems.count,
                    latestSleep: cur.personal?.latestSleep ?? ""
                ),
                ledger: cur.ledger,
                reminderItems: widgetRems,
                wikiNotes: cur.wikiNotes
            )
            if let data = try? JSONEncoder().encode(updated) {
                InkordStore.save(jsonData: data)
            }
        }
        NotificationCenter.default.post(name: .inkordLocalVaultDidChange, object: nil)
        return "已添加到墨序[\(finalList)]：\(finalTitle)"
    }
}

// MARK: - App Intents Exposed to iPhone Shortcuts App (100% Offline)

struct SmartScreenshotLedgerIntent: AppIntent {
    static var title: LocalizedStringResource = "智能截图记账"
    static var description = IntentDescription("识别截屏/提取文本中的金额，依次弹窗选择支出/收入/转账、账本、分类（含子分类）与账户，直接离线入账。")

    @Parameter(title: "截图", supportedTypeIdentifiers: ["public.image"])
    var screenshot: IntentFile?

    @Parameter(title: "文本")
    var text: String?

    @Parameter(title: "类型")
    var kind: LedgerKindOption?

    @Parameter(title: "分类")
    var category: LedgerCategoryEntity?

    @Parameter(title: "账本")
    var book: LedgerBookEntity?

    @Parameter(title: "账户")
    var account: LedgerAccountEntity?

    @Parameter(title: "转入账户（转账用）")
    var toAccount: LedgerAccountEntity?

    @Parameter(title: "备注")
    var note: String?

    @Parameter(title: "时间")
    var timeText: String?

    @Parameter(title: "标签")
    var tags: String?

    @Parameter(title: "金额")
    var amount: Double?

    @Parameter(title: "优惠金额", default: 0)
    var discountAmount: Double

    @Parameter(title: "运行时弹窗选择类型/账本/分类/账户", default: true)
    var askDetails: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("智能识别 \(\.$screenshot) 记账") {
            \.$text
            \.$kind
            \.$book
            \.$category
            \.$account
            \.$toAccount
            \.$note
            \.$timeText
            \.$tags
            \.$amount
            \.$discountAmount
            \.$askDetails
        }
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        var combinedText = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if combinedText.isEmpty, let imgData = screenshot?.data, !imgData.isEmpty {
            combinedText = await SmartLedgerParser.recognizeText(from: imgData)
        }
        let parsed = SmartLedgerParser.parsePaymentText(
            combinedText,
            overrideAmount: amount,
            discountAmount: discountAmount,
            overrideNote: note,
            overrideTime: timeText,
            tagsRaw: tags
        )
        guard parsed.amount > 0 else {
            return .result(dialog: "未识别到付款金额，请确认截图包含金额或在参数中手动填写金额。")
        }

        let amtStr = String(format: "%.2f", parsed.amount)
        let merchantHint = parsed.merchant.isEmpty ? "" : "（\(parsed.merchant)）"

        var selectedKind = kind?.rawValue ?? parsed.kind
        var selectedBookId = book?.id
        var selectedCatId = category?.id
        var selectedAcctId = account?.id
        var selectedToAcctId = toAccount?.id

        if askDetails {
            // Step 1: Choose Kind (支出 / 收入 / 转账) FIRST
            let pickedKind = try await $kind.requestDisambiguation(
                among: [.expense, .income, .transfer],
                dialog: IntentDialog(stringLiteral: "识别到 ¥\(amtStr)\(merchantHint)，请选择记账类型")
            )
            selectedKind = pickedKind.rawValue

            // Step 2: Choose Book (账本)
            let allBooks = LedgerBookQuery.allEntities()
            if !allBooks.isEmpty {
                let pickedBook = try await $book.requestDisambiguation(
                    among: allBooks,
                    dialog: IntentDialog(stringLiteral: "¥\(amtStr)\(merchantHint) · 请选择账本")
                )
                selectedBookId = pickedBook.id
            }

            let allAccounts = LedgerAccountQuery.allEntities()

            if selectedKind == "transfer" {
                // Step 3 (Transfer): Skip category -> Choose From Account -> Choose To Account
                selectedCatId = nil
                if !allAccounts.isEmpty {
                    let fromAcct = try await $account.requestDisambiguation(
                        among: allAccounts,
                        dialog: IntentDialog(stringLiteral: "转账 ¥\(amtStr) · 请选择转出账户")
                    )
                    selectedAcctId = fromAcct.id
                    let targetAccounts = allAccounts.filter { $0.id != fromAcct.id }
                    if !targetAccounts.isEmpty {
                        let destAcct = try await $toAccount.requestDisambiguation(
                            among: targetAccounts,
                            dialog: IntentDialog(stringLiteral: "从「\(fromAcct.name)」转出 ¥\(amtStr) · 请选择转入账户")
                        )
                        selectedToAcctId = destAcct.id
                    }
                }
            } else {
                // Step 3 (Expense / Income): Choose Parent Category of THAT kind -> optional Subcategory
                let topCats = LedgerCategoryQuery.topLevelEntities(onlyKind: selectedKind)
                if !topCats.isEmpty {
                    let kindLabel = selectedKind == "income" ? "收入" : "支出"
                    let pickedParent = try await $category.requestDisambiguation(
                        among: topCats,
                        dialog: IntentDialog(stringLiteral: "\(kindLabel) ¥\(amtStr)\(merchantHint) · 请选择分类")
                    )
                    let subs = LedgerCategoryQuery.subEntities(of: pickedParent)
                    if !subs.isEmpty {
                        let keepParentOption = LedgerCategoryEntity(
                            id: pickedParent.id,
                            kind: pickedParent.kind,
                            parentId: nil,
                            parentName: pickedParent.name,
                            name: "\(pickedParent.name)（不选子分类）",
                            icon: pickedParent.icon
                        )
                        let pickedSub = try await $category.requestDisambiguation(
                            among: subs + [keepParentOption],
                            dialog: IntentDialog(stringLiteral: "请选择「\(pickedParent.name)」的子分类")
                        )
                        selectedCatId = pickedSub.id
                    } else {
                        selectedCatId = pickedParent.id
                    }
                }

                // Step 4: Choose Payment / Receiving Account
                if !allAccounts.isEmpty {
                    let acctPrompt = selectedKind == "income" ? "请选择收款账户" : "请选择付款账户"
                    let pickedAcct = try await $account.requestDisambiguation(
                        among: allAccounts,
                        dialog: IntentDialog(stringLiteral: "¥\(amtStr)\(merchantHint) · \(acctPrompt)")
                    )
                    selectedAcctId = pickedAcct.id
                }
            }
        }

        let msg = InkordIntentBridge.logExpense(
            amount: parsed.amount,
            categoryName: parsed.categoryName,
            accountName: parsed.accountName,
            note: parsed.note,
            kind: selectedKind,
            day: parsed.day,
            hm: parsed.hm,
            tags: parsed.tags,
            discountYuan: parsed.discount,
            subcategoryName: parsed.subcategoryName,
            categoryIdOverride: selectedCatId,
            accountIdOverride: selectedAcctId,
            toAccountIdOverride: selectedToAcctId,
            bookIdOverride: selectedBookId,
            source: "shortcut_ocr"
        )
        return .result(dialog: IntentDialog(stringLiteral: msg))
    }
}

struct LogExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = "墨序记一笔"
    static var description = IntentDescription("快速记账：输入金额后依次选择支出/收入/转账、账本、分类（含子分类）与账户，离线入账并更新余额。")

    @Parameter(title: "金额（元）")
    var amount: Double

    @Parameter(title: "类型")
    var kind: LedgerKindOption?

    @Parameter(title: "账本")
    var book: LedgerBookEntity?

    @Parameter(title: "分类")
    var category: LedgerCategoryEntity?

    @Parameter(title: "账户")
    var account: LedgerAccountEntity?

    @Parameter(title: "转入账户（转账用）")
    var toAccount: LedgerAccountEntity?

    @Parameter(title: "备注", default: "")
    var note: String

    @Parameter(title: "标签", default: "")
    var tags: String

    @Parameter(title: "运行时逐步弹窗选择", default: true)
    var askDetails: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("墨序记一笔 \(\.$amount) 元") {
            \.$kind
            \.$book
            \.$category
            \.$account
            \.$toAccount
            \.$note
            \.$tags
            \.$askDetails
        }
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard amount > 0 else {
            return .result(dialog: "金额必须大于 0")
        }
        let amtStr = String(format: "%.2f", amount)
        var selectedKind = kind?.rawValue ?? "expense"
        var selectedBookId = book?.id
        var selectedCatId = category?.id
        var selectedAcctId = account?.id
        var selectedToAcctId = toAccount?.id

        if askDetails {
            // Step 1: Choose Kind (支出 / 收入 / 转账) FIRST
            let pickedKind = try await $kind.requestDisambiguation(
                among: [.expense, .income, .transfer],
                dialog: IntentDialog(stringLiteral: "记一笔 ¥\(amtStr)，请选择类型")
            )
            selectedKind = pickedKind.rawValue

            // Step 2: Choose Book (账本)
            let allBooks = LedgerBookQuery.allEntities()
            if !allBooks.isEmpty {
                let pickedBook = try await $book.requestDisambiguation(
                    among: allBooks,
                    dialog: IntentDialog(stringLiteral: "¥\(amtStr) · 请选择账本")
                )
                selectedBookId = pickedBook.id
            }

            let allAccounts = LedgerAccountQuery.allEntities()
            if selectedKind == "transfer" {
                selectedCatId = nil
                if !allAccounts.isEmpty {
                    let fromAcct = try await $account.requestDisambiguation(
                        among: allAccounts,
                        dialog: IntentDialog(stringLiteral: "转账 ¥\(amtStr) · 请选择转出账户")
                    )
                    selectedAcctId = fromAcct.id
                    let targetAccounts = allAccounts.filter { $0.id != fromAcct.id }
                    if !targetAccounts.isEmpty {
                        let destAcct = try await $toAccount.requestDisambiguation(
                            among: targetAccounts,
                            dialog: IntentDialog(stringLiteral: "从「\(fromAcct.name)」转出 ¥\(amtStr) · 请选择转入账户")
                        )
                        selectedToAcctId = destAcct.id
                    }
                }
            } else {
                let topCats = LedgerCategoryQuery.topLevelEntities(onlyKind: selectedKind)
                if !topCats.isEmpty {
                    let kindLabel = selectedKind == "income" ? "收入" : "支出"
                    let pickedParent = try await $category.requestDisambiguation(
                        among: topCats,
                        dialog: IntentDialog(stringLiteral: "\(kindLabel) ¥\(amtStr) · 请选择分类")
                    )
                    let subs = LedgerCategoryQuery.subEntities(of: pickedParent)
                    if !subs.isEmpty {
                        let keepParentOption = LedgerCategoryEntity(
                            id: pickedParent.id,
                            kind: pickedParent.kind,
                            parentId: nil,
                            parentName: pickedParent.name,
                            name: "\(pickedParent.name)（不选子分类）",
                            icon: pickedParent.icon
                        )
                        let pickedSub = try await $category.requestDisambiguation(
                            among: subs + [keepParentOption],
                            dialog: IntentDialog(stringLiteral: "请选择「\(pickedParent.name)」的子分类")
                        )
                        selectedCatId = pickedSub.id
                    } else {
                        selectedCatId = pickedParent.id
                    }
                }
                if !allAccounts.isEmpty {
                    let acctPrompt = selectedKind == "income" ? "请选择收款账户" : "请选择付款账户"
                    let pickedAcct = try await $account.requestDisambiguation(
                        among: allAccounts,
                        dialog: IntentDialog(stringLiteral: "¥\(amtStr) · \(acctPrompt)")
                    )
                    selectedAcctId = pickedAcct.id
                }
            }
        }

        let msg = InkordIntentBridge.logExpense(
            amount: amount,
            categoryName: category?.parentName ?? "",
            accountName: account?.name ?? "",
            note: note,
            kind: selectedKind,
            tags: SmartLedgerParser.parseTags(tags),
            categoryIdOverride: selectedCatId,
            accountIdOverride: selectedAcctId,
            toAccountIdOverride: selectedToAcctId,
            bookIdOverride: selectedBookId,
            source: "shortcut_local"
        )
        return .result(dialog: IntentDialog(stringLiteral: msg))
    }
}

struct CreateWikiNoteIntent: AppIntent {
    static var title: LocalizedStringResource = "墨序新建知识库笔记"
    static var description = IntentDescription("直接将文字保存为本地 Markdown 笔记到墨序知识库。")

    @Parameter(title: "标题")
    var title: String

    @Parameter(title: "文件夹", default: "快捷记录")
    var folder: String

    @Parameter(title: "正文")
    var content: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let msg = InkordIntentBridge.createWikiNote(title: title, folder: folder, content: content)
        return .result(dialog: IntentDialog(stringLiteral: msg))
    }
}

struct AddReminderIntent: AppIntent {
    static var title: LocalizedStringResource = "墨序添加提醒事项"
    static var description = IntentDescription("将短信或任意文本写入墨序提醒事项（支持替代苹果自带提醒事项，自动提取快递驿站与取件码、设置截止日期与可选本地推送通知）。")

    @Parameter(title: "内容或短信文本")
    var text: String

    @Parameter(title: "清单名称", default: "待取件")
    var listName: String

    @Parameter(title: "截止日期")
    var dueDate: Date?

    @Parameter(title: "提醒时间（可选，留空不推送）")
    var remindTime: Date?

    @Parameter(title: "快递短信智能提取驿站与取件码", default: true)
    var smartParseParcel: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("将 \(\.$text) 添加到墨序 \(\.$listName)") {
            \.$dueDate
            \.$remindTime
            \.$smartParseParcel
        }
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let msg = InkordIntentBridge.addReminder(
            rawText: text,
            listName: listName,
            dueDate: dueDate,
            remindTime: remindTime,
            smartParseParcel: smartParseParcel
        )
        return .result(dialog: IntentDialog(stringLiteral: msg))
    }
}

struct InkordAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SmartScreenshotLedgerIntent(),
            phrases: ["用\(.applicationName)智能截图记账"],
            shortTitle: "智能截图记账",
            systemImageName: "camera.viewfinder"
        )
        AppShortcut(
            intent: AddReminderIntent(),
            phrases: ["用\(.applicationName)添加提醒事项", "用\(.applicationName)记录取件码"],
            shortTitle: "添加提醒事项",
            systemImageName: "checklist"
        )
        AppShortcut(
            intent: LogExpenseIntent(),
            phrases: ["用\(.applicationName)记一笔"],
            shortTitle: "记一笔",
            systemImageName: "yensign.circle"
        )
        AppShortcut(
            intent: CreateWikiNoteIntent(),
            phrases: ["用\(.applicationName)新建笔记"],
            shortTitle: "新建笔记",
            systemImageName: "doc.badge.plus"
        )
    }
}
