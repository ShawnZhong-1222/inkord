import UIKit
import XCTest
@testable import Inkord

final class InkordCoreTests: XCTestCase {

    func testCalculatorExpressionEvaluation() {
        XCTAssertEqual(InkordFmt.evalCalculator("28+15"), 43.0, accuracy: 0.001)
        XCTAssertEqual(InkordFmt.evalCalculator("100-12.5+0.5"), 88.0, accuracy: 0.001)
        XCTAssertEqual(InkordFmt.evalCalculator("19.99"), 19.99, accuracy: 0.001)
        XCTAssertEqual(InkordFmt.evalCalculator("5-20"), 0.0, accuracy: 0.001)
        XCTAssertEqual(InkordFmt.evalCalculator(""), 0.0, accuracy: 0.001)
    }

    func testDateMonthAndCurrencyFormatting() {
        XCTAssertEqual(InkordFmt.shiftMonth("2026-12", by: 1), "2027-01")
        XCTAssertEqual(InkordFmt.shiftMonth("2026-01", by: -1), "2025-12")
        XCTAssertEqual(InkordFmt.yuan(2850), "28.50")
        XCTAssertEqual(InkordFmt.yuan(0), "0.00")
        XCTAssertEqual(InkordFmt.durationText(455), "7小时35分")
        XCTAssertEqual(InkordFmt.durationText(420), "7小时")
        XCTAssertEqual(InkordFmt.durationText(45), "45分钟")
    }

    func testDeepLinkResolutionAndSecurity() {
        let chat = InkordRoute.resolveDeepLink(InkordRoute.deepLinkURL(path: "/wiki/chat"))
        XCTAssertEqual(chat?.absoluteString, "\(InkordConfig.defaultBaseURLString)/wiki/chat")

        let ledger = InkordRoute.resolveDeepLink(InkordRoute.deepLinkURL(path: "/wiki/personal#ledger"))
        XCTAssertEqual(ledger?.path, "/wiki/personal")
        XCTAssertEqual(ledger?.fragment, "ledger")

        XCTAssertNil(InkordRoute.resolveDeepLink(URL(string: "inkord://open?path=//evil.example")!))
        XCTAssertNil(InkordRoute.resolveDeepLink(URL(string: "inkord://open?path=/../etc/passwd")!))
        XCTAssertNil(InkordRoute.resolveDeepLink(URL(string: "https://evil.example/open?path=/wiki")!))
    }

    func testV3BootstrapDecodingForOptionalCloudSync() throws {
        let bootstrapJSON = """
        {
          "version": "3.1.0",
          "day": "2026-12-28",
          "weekday": "周一",
          "personal": {
            "today": "2026-12-28",
            "month": "2026-12",
            "rev": 3,
            "budgetCents": 300000,
            "accounts": [
              {"id":"wechat","name":"微信","kind":"asset","icon":"💬","balance_cents":97150,"sort_order":1,"archived":0}
            ],
            "categories": [
              {"id":"exp_food","kind":"expense","name":"餐饮","icon":"🍜","sort_order":1}
            ],
            "entries": [
              {"id":"e1","kind":"expense","amount_cents":2850,"category_id":"exp_food","category_name":"餐饮","account_id":"wechat","to_account_id":"","day":"2026-12-28","hm":"12:15","note":"午饭","exclude_budget":0,"reimburse":0}
            ],
            "yearRows": [{"ym":"2026-12","kind":"expense","total":2850}],
            "sleep": [
              {"day":"2026-12-28","total_min":420,"deep_min":90,"core_min":240,"rem_min":90,"awake_min":15,"bedtime":"23:40","waketime":"06:55","quality":0,"source":"shortcut","note":""}
            ],
            "health": [
              {"id":"2026-12-28:steps","day":"2026-12-28","kind":"steps","value":8650,"unit":"步","note":"","source":"shortcut"}
            ],
            "reminders": [
              {"id":"ios:R1","ios_id":"R1","list_name":"购物","title":"买牛奶","notes":"","due_date":"2026-12-28","priority":1,"done":0,"source":"ios"}
            ],
            "tokenMeta": {"configured":true,"prefix":"inkpc_123456…","updatedAt":1798420000000}
          },
          "planner": {
            "today": "2026-12-28",
            "day": [
              {"id":"p1","title":"测试待办","date":"2026-12-28","kind":"todo","time":"14:00","done":false,"archived":false,"rev":1}
            ]
          },
          "widget": {
            "day": "2026-12-28",
            "weekday": "周一",
            "generatedAt": 1798420000000,
            "version": "4.0.0",
            "todos": {"available":true,"openCount":1,"doneCount":0,"eventCount":0,"items":[{"title":"测试待办","kind":"todo","time":"14:00","done":false}]},
            "kitchen": {"available":true,"meals":[{"meal":"晚餐","status":"已接单","attention":false,"decide":false,"dishes":[{"name":"红烧肉","qty":1}]}]},
            "server": {"available":false,"ok":true,"stale":false,"cpu":null,"ram":null,"alerts":[],"sampledAt":null}
          }
        }
        """

        let decoded = try JSONDecoder().decode(V3BootstrapResponse.self, from: Data(bootstrapJSON.utf8))
        XCTAssertEqual(decoded.personal?.budgetCents, 300000)
        XCTAssertEqual(decoded.personal?.entries.first?.amount_cents, 2850)
        XCTAssertEqual(decoded.widget?.kitchen.meals.first?.dishes.first?.name, "红烧肉")
    }

    func testLocalVaultPersistenceAndBackwardCompatibility() throws {
        // Legacy v3 JSON without cloudLedgerSyncEnabled must still decode cleanly
        let legacyJSON = """
        {
          "user": "alice",
          "snapshot": {
            "today": "2026-12-28", "month": "2026-12", "rev": 1, "budgetCents": 0,
            "accounts": [], "categories": [], "entries": [], "sleep": [], "health": [], "reminders": []
          },
          "plannerDay": [],
          "queue": [],
          "lastSyncedAt": 1798420000
        }
        """
        let decoded = try JSONDecoder().decode(LocalVaultPayload.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.user, "alice")
        XCTAssertNil(decoded.cloudLedgerSyncEnabled)

        let sample = LocalVaultPayload(
            user: "",
            snapshot: .empty(today: "2026-12-28"),
            plannerDay: [PlannerRow(id: "t1", title: "纯离线任务", date: "2026-12-28", kind: "todo", time: "09:00", done: false, archived: false, rev: 1)],
            widget: .placeholder,
            queue: [],
            lastSyncedAt: nil,
            cloudLedgerSyncEnabled: false
        )
        LocalVaultStore.save(sample)
        let loaded = LocalVaultStore.load()
        XCTAssertEqual(loaded?.plannerDay.first?.title, "纯离线任务")
        XCTAssertEqual(loaded?.cloudLedgerSyncEnabled, false)
    }

    @MainActor
    func testPureLocalModeLedgerAccountsCategoriesAndZeroCloudQueue() async {
        KeychainTokenStore.clear()
        let tempWikiDir = FileManager.default.temporaryDirectory.appendingPathComponent("inkord-test-wiki-\(UUID().uuidString)", isDirectory: true)
        let engine = InkordEngine(wikiStore: LocalWikiStore(directory: tempWikiDir))
        engine.snapshot = .empty(today: "2026-12-28")
        engine.selectedMonth = "2026-12"
        engine.pendingQueue = []

        XCTAssertFalse(engine.isCloudConnected)
        XCTAssertFalse(engine.shouldSyncCloud)

        // Create new account & custom category purely locally
        await engine.saveAccount(id: nil, name: "招行储蓄卡", kind: "asset", icon: "🏦", balanceYuan: 2000)
        XCTAssertTrue(engine.snapshot.accounts.contains(where: { $0.name == "招行储蓄卡" && $0.balance_cents == 200000 }))

        await engine.addCategory(kind: "expense", name: "咖啡", icon: "☕")
        XCTAssertTrue(engine.snapshot.categories.contains(where: { $0.name == "咖啡" }))

        await engine.saveLedgerEntry(
            editingId: "id-inc-1", kind: "income", amount: 5000, categoryId: "inc_salary",
            accountId: "bank", toAccountId: "", day: "2026-12-28", hm: "09:00",
            note: "工资", excludeBudget: false, reimburse: false
        )
        await engine.saveLedgerEntry(
            editingId: "id-trf-1", kind: "transfer", amount: 1000, categoryId: "transfer",
            accountId: "bank", toAccountId: "wechat", day: "2026-12-28", hm: "10:00",
            note: "转入微信", excludeBudget: false, reimburse: false
        )
        await engine.saveLedgerEntry(
            editingId: "id-exp-1", kind: "expense", amount: 28.5, categoryId: "exp_food",
            accountId: "wechat", toAccountId: "", day: "2026-12-28", hm: "12:15",
            note: "午饭", excludeBudget: false, reimburse: false
        )

        // Pure local mode must NEVER accumulate cloud pending operations
        XCTAssertEqual(engine.pendingQueue.count, 0)
        XCTAssertEqual(engine.snapshot.accounts.first(where: { $0.id == "bank" })?.balance_cents, 400000)
        XCTAssertEqual(engine.snapshot.accounts.first(where: { $0.id == "wechat" })?.balance_cents, 97150)

        let csv = engine.generateLedgerCSV()
        XCTAssertTrue(csv.contains("午饭"))
        XCTAssertTrue(csv.contains("28.50"))

        await engine.deleteLedgerEntry(id: "id-exp-1")
        XCTAssertEqual(engine.snapshot.accounts.first(where: { $0.id == "wechat" })?.balance_cents, 100000)
        try? FileManager.default.removeItem(at: tempWikiDir)
    }

    @MainActor
    func testLocalWikiCRUDChecklistSearchAndBackup() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("inkord-wiki-unit-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = LocalWikiStore(directory: dir)
        XCTAssertGreaterThanOrEqual(store.notes.count, 1) // Seeded welcome note

        let created = store.upsertNote(
            id: nil,
            title: "手冲咖啡笔记",
            folder: "生活",
            tags: ["咖啡", "烘焙"],
            content: "# 耶加雪菲\n- [ ] 92度水温\n- [ ] 15g豆子",
            pinned: false
        )
        XCTAssertEqual(store.notes.first(where: { $0.id == created.id })?.title, "手冲咖啡笔记")

        // Verify real .md file exists on disk
        let mdPath = dir.appendingPathComponent(created.fileName)
        XCTAssertTrue(FileManager.default.fileExists(atPath: mdPath.path))

        // Toggle interactive checklist line
        store.toggleChecklistLine(noteId: created.id, lineIndex: 1)
        let toggled = store.notes.first(where: { $0.id == created.id })
        XCTAssertTrue(toggled?.content.contains("- [x] 92度水温") == true)

        // Full-text search
        let hits = store.search(query: "咖啡 92度")
        XCTAssertEqual(hits.first?.note.id, created.id)

        // Auto-discover external .md file dropped in folder
        let extFile = dir.appendingPathComponent("external-drop.md")
        try "# 外部导入测试\n这是一篇直接放入文件 App 的笔记。".write(to: extFile, atomically: true, encoding: .utf8)
        store.reload()
        XCTAssertTrue(store.notes.contains(where: { $0.title == "外部导入测试" }))

        // Export & import backup
        let backupData = try XCTUnwrap(store.exportBackupJSON())
        XCTAssertTrue(store.deleteNote(id: created.id))
        XCTAssertNil(store.notes.first(where: { $0.id == created.id }))
        let restoredCount = store.importBackupJSON(backupData)
        XCTAssertGreaterThanOrEqual(restoredCount, 2)
        XCTAssertNotNil(store.notes.first(where: { $0.id == created.id }))
    }

    func testOfflineAppIntentsBridge() {
        let expMsg = InkordIntentBridge.logExpense(amount: 18.8, categoryName: "餐饮", accountName: "微信", note: "快捷指令测试")
        XCTAssertTrue(expMsg.contains("18.80"))

        // Transfer via Shortcuts bridge deducts source account and credits destination account
        let beforeVault = LocalVaultStore.load()
        let beforeBank = beforeVault?.snapshot.accounts.first(where: { $0.id == "bank" })?.balance_cents ?? 0
        let beforeWechat = beforeVault?.snapshot.accounts.first(where: { $0.id == "wechat" })?.balance_cents ?? 0
        let trfMsg = InkordIntentBridge.logExpense(
            amount: 200,
            categoryName: "",
            accountName: "银行卡",
            note: "零钱充值",
            kind: "transfer",
            accountIdOverride: "bank",
            toAccountIdOverride: "wechat"
        )
        XCTAssertTrue(trfMsg.contains("已转账"))
        XCTAssertTrue(trfMsg.contains("200.00"))

        let loaded = LocalVaultStore.load()
        XCTAssertTrue(loaded?.snapshot.entries.contains(where: { $0.note == "快捷指令测试" }) == true)
        XCTAssertEqual(loaded?.snapshot.accounts.first(where: { $0.id == "bank" })?.balance_cents, beforeBank - 20000)
        XCTAssertEqual(loaded?.snapshot.accounts.first(where: { $0.id == "wechat" })?.balance_cents, beforeWechat + 20000)

        // Category query filtered by exact kind (expense vs income)
        let onlyExpense = LedgerCategoryQuery.topLevelEntities(onlyKind: "expense")
        XCTAssertFalse(onlyExpense.isEmpty)
        XCTAssertTrue(onlyExpense.allSatisfy { $0.kind == "expense" })

        let onlyIncome = LedgerCategoryQuery.topLevelEntities(onlyKind: "income")
        XCTAssertFalse(onlyIncome.isEmpty)
        XCTAssertTrue(onlyIncome.allSatisfy { $0.kind == "income" })
    }

    func testWidgetSummaryPlaceholderEncoding() throws {
        let data = try JSONEncoder().encode(InkordSummary.placeholder)
        let decoded = try JSONDecoder().decode(InkordSummary.self, from: data)
        XCTAssertEqual(decoded.shortDate, "12/30")
        XCTAssertEqual(decoded.todos.openCount, 2)
        XCTAssertEqual(decoded.ledger?.bookName, "个人账本")
        XCTAssertEqual(decoded.ledger?.topCategories.count, 4)
        XCTAssertEqual(decoded.ledger?.topAccounts.count, 4)
        XCTAssertEqual(decoded.reminderItems?.count, 2)
        XCTAssertEqual(decoded.wikiNotes?.count, 2)
        XCTAssertFalse(InkordRoute.shortcuts.contains(where: { $0.id == "dashboard" }))
    }

    @MainActor
    func testAgentLegacyProviderMigrationAndPermissionGating() throws {
        // Legacy v3.1 server_deepseek setting must migrate cleanly to direct API Key mode
        let legacySettings = #"{"provider":"server_deepseek","model":"deepseek-chat","autoApproveRoutineWrites":false}"#
        let decoded = try JSONDecoder().decode(AgentSettings.self, from: Data(legacySettings.utf8))
        XCTAssertEqual(decoded.provider, .deepseekDirect)
        XCTAssertTrue(decoded.showThinkingProcess)

        let schema = InkordAgentTools.openAIToolsSchema
        XCTAssertEqual(schema.count, 42)
        let toolNames = schema.compactMap { ($0["function"] as? [String: Any])?["name"] as? String }
        XCTAssertEqual(Set(toolNames).count, schema.count)
        XCTAssertTrue(toolNames.contains("reminder_send_family"))
        XCTAssertTrue(toolNames.contains("reminder_family_status"))
        XCTAssertTrue(toolNames.contains("memory_recall"))
        let data = try JSONSerialization.data(withJSONObject: schema)
        XCTAssertGreaterThan(data.count, 500)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("inkord-agent-gate-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let engine = InkordEngine(wikiStore: LocalWikiStore(directory: tempDir))
        let agent = InkordAgentController(engine: engine)
        agent.settings.autoApproveRoutineWrites = false
        XCTAssertFalse(agent.shouldRequireApproval(toolName: "web_search"))
        XCTAssertFalse(agent.shouldRequireApproval(toolName: "memory_recall"))
        XCTAssertFalse(agent.shouldRequireApproval(toolName: "web_fetch"))
        XCTAssertFalse(agent.shouldRequireApproval(toolName: "wiki_outline"))
        XCTAssertFalse(agent.shouldRequireApproval(toolName: "ledger_query"))
        XCTAssertFalse(agent.shouldRequireApproval(toolName: "wiki_search"))
        XCTAssertFalse(agent.shouldRequireApproval(toolName: "kitchen_list_dishes"))
        XCTAssertFalse(agent.shouldRequireApproval(toolName: "image_inspect_attached"))
        XCTAssertTrue(agent.shouldRequireApproval(toolName: "ledger_add"))
        XCTAssertTrue(agent.shouldRequireApproval(toolName: "kitchen_upsert_dish"))
        XCTAssertTrue(agent.shouldRequireApproval(toolName: "image_attach_to_kitchen"))
        XCTAssertTrue(agent.shouldRequireApproval(toolName: "image_save_to_wiki"))
        XCTAssertTrue(agent.shouldRequireApproval(toolName: "kitchen_delete_dish"))
        XCTAssertTrue(agent.shouldRequireApproval(toolName: "wiki_write"))
        XCTAssertTrue(agent.shouldRequireApproval(toolName: "wiki_update_meta"))
        XCTAssertTrue(agent.shouldRequireApproval(toolName: "wiki_delete"))

        agent.settings.autoApproveRoutineWrites = true
        XCTAssertFalse(agent.shouldRequireApproval(toolName: "wiki_write"))
        XCTAssertFalse(agent.shouldRequireApproval(toolName: "wiki_update_meta"))
        XCTAssertFalse(agent.shouldRequireApproval(toolName: "kitchen_upsert_dish"))
        XCTAssertTrue(agent.shouldRequireApproval(toolName: "kitchen_delete_dish"))
        XCTAssertTrue(agent.shouldRequireApproval(toolName: "wiki_delete"))
        XCTAssertTrue(agent.shouldRequireApproval(toolName: "ledger_delete"))
    }

    @MainActor
    func testAgentLocalToolsEndToEndIncludingLocalWiki() async {
        KeychainTokenStore.clear()
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("inkord-agent-e2e-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let engine = InkordEngine(wikiStore: LocalWikiStore(directory: tempDir))
        engine.snapshot = .empty(today: "2026-12-28")
        engine.selectedMonth = "2026-12"
        let agent = InkordAgentController(engine: engine)

        // Ledger
        let addRes = await agent.executeTool(name: "ledger_add", args: [
            "kind": "expense", "amount": 36.5, "category": "餐饮", "account": "微信", "day": "2026-12-28", "note": "牛肉面"
        ])
        XCTAssertTrue(addRes.ok)

        let qRes = await agent.executeTool(name: "ledger_query", args: ["month": "2026-12", "keyword": "牛肉面"])
        XCTAssertTrue(qRes.ok)
        XCTAssertTrue(qRes.json.contains("36.50"))

        let overview = await agent.executeTool(name: "get_today_overview", args: [:])
        XCTAssertTrue(overview.ok)
        XCTAssertTrue(overview.json.contains("netAssetsYuan"))

        // Local Wiki Write -> Search -> Read -> List
        let writeWiki = await agent.executeTool(name: "wiki_write", args: [
            "title": "墨序4.4测试笔记", "folder": "项目", "tags": "本地化,Swift", "content": "# 完成\n全部离线可用"
        ])
        XCTAssertTrue(writeWiki.ok)

        let searchWiki = await agent.executeTool(name: "wiki_search", args: ["q": "离线可用"])
        XCTAssertTrue(searchWiki.ok)
        XCTAssertTrue(searchWiki.json.contains("墨序4.4测试笔记"))

        let readWiki = await agent.executeTool(name: "wiki_read", args: ["id": "墨序4.4测试笔记"])
        XCTAssertTrue(readWiki.ok)
        XCTAssertTrue(readWiki.json.contains("全部离线可用"))

        let listWiki = await agent.executeTool(name: "wiki_list", args: ["folder": "项目"])
        XCTAssertTrue(listWiki.ok)
        XCTAssertTrue(listWiki.json.contains("墨序4.4测试笔记"))

        // Navigation (dashboard & health removed)
        let navWiki = await agent.executeTool(name: "navigate_app", args: ["target": "wiki"])
        XCTAssertTrue(navWiki.ok)
        XCTAssertEqual(engine.studioPanel, .wiki)

        let navBad = await agent.executeTool(name: "navigate_app", args: ["target": "health"])
        XCTAssertFalse(navBad.ok)

        // Kitchen AI CRUD (upsert -> list -> add grocery -> delete)
        let kAdd = await agent.executeTool(name: "kitchen_upsert_dish", args: [
            "name": "宫保鸡丁",
            "category": "荤菜",
            "ingredients": "鸡胸肉300g、花生米、干辣椒、葱白",
            "recipe": "## 制作步骤\n1. 鸡丁切粒腌制\n2. 爆香干辣椒与葱段\n3. 倒入宫保汁大火收汁"
        ])
        XCTAssertTrue(kAdd.ok)
        XCTAssertTrue(kAdd.json.contains("宫保鸡丁"))

        let kList = await agent.executeTool(name: "kitchen_list_dishes", args: ["keyword": "宫保鸡丁"])
        XCTAssertTrue(kList.ok)
        XCTAssertTrue(kList.json.contains("鸡胸肉300g"))
        XCTAssertTrue(kList.json.contains("宫保汁"))

        let kGroc = await agent.executeTool(name: "kitchen_add_grocery", args: ["dishNames": "宫保鸡丁"])
        XCTAssertTrue(kGroc.ok)
        XCTAssertTrue(kGroc.json.contains("鸡胸肉300g"))

        // Image operation tools (inspect + attach to kitchen + save to wiki)
        let img = UIGraphicsImageRenderer(size: CGSize(width: 120, height: 80)).image { ctx in
            UIColor.systemOrange.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 120, height: 80))
        }
        agent.latestAttachedImageData = img.jpegData(compressionQuality: 0.8)

        let inspectRes = await agent.executeTool(name: "image_inspect_attached", args: [:])
        XCTAssertTrue(inspectRes.ok)
        XCTAssertTrue(inspectRes.json.contains("横图"))

        let attachRes = await agent.executeTool(name: "image_attach_to_kitchen", args: [
            "dishIdOrName": "宫保鸡丁", "source": "attached", "cropSquare": true
        ])
        XCTAssertTrue(attachRes.ok)
        XCTAssertNotNil(engine.kitchenStore.dishes.first(where: { $0.name == "宫保鸡丁" })?.imageBase64)

        let saveWikiImg = await agent.executeTool(name: "image_save_to_wiki", args: [
            "title": "宫保鸡丁成品照", "folder": "图片资料", "tags": "菜谱,实拍"
        ])
        XCTAssertTrue(saveWikiImg.ok)
        XCTAssertTrue(engine.wikiStore.notes.contains(where: { $0.title == "宫保鸡丁成品照" }))

        let kDel = await agent.executeTool(name: "kitchen_delete_dish", args: ["id": "宫保鸡丁"])
        XCTAssertTrue(kDel.ok)

        // Recurring reminder roll-forward (every 3 days & every 7 days) + scheduled auto-sync + theme persistence
        let next3 = InkordEngine.nextRecurringDueDate(from: "2026-12-30", repeatEveryDays: 3, referenceToday: "2026-12-30")
        XCTAssertEqual(next3, "2027-01-02")
        let next7 = InkordEngine.nextRecurringDueDate(from: "2026-12-20", repeatEveryDays: 7, referenceToday: "2026-12-30")
        XCTAssertEqual(next7, "2027-01-03")

        await engine.addReminder(title: "换鱼缸水", listName: "提醒事项", dueDate: "2026-12-30", repeatEveryDays: 3)
        let rem = try? XCTUnwrap(engine.snapshot.reminders.first(where: { $0.title == "换鱼缸水" }))
        XCTAssertEqual(rem?.effectiveRepeatDays, 3)
        if let rem {
            await engine.toggleReminder(rem)
            let rolled = engine.snapshot.reminders.first(where: { $0.id == rem.id })
            XCTAssertEqual(rolled?.done, 0)
            XCTAssertNotEqual(rolled?.due_date, "2026-12-30")
        }

        XCTAssertTrue(InkordHubManager.isScheduledBackupDue(enabled: true, mode: "interval", hour: 22, minute: 0, intervalHours: 6, lastSync: Date().addingTimeInterval(-7 * 3600)))
        XCTAssertFalse(InkordHubManager.isScheduledBackupDue(enabled: true, mode: "interval", hour: 22, minute: 0, intervalHours: 6, lastSync: Date().addingTimeInterval(-2 * 3600)))
        XCTAssertFalse(InkordHubManager.isScheduledBackupDue(enabled: false, mode: "interval", hour: 22, minute: 0, intervalHours: 1, lastSync: nil))

        InkordStore.saveAppearanceMode(.dark)
        InkordStore.saveThemeStyle(.bamboo)
        XCTAssertEqual(InkordStore.loadAppearanceMode(), .dark)
        XCTAssertEqual(InkordStore.loadThemeStyle(), .bamboo)
        InkordStore.saveAppearanceMode(.system)
        InkordStore.saveThemeStyle(.ink)

        // Calendar month projection for recurring reminders + legacy planner auto-migration
        let remProj = PCReminder(
            id: "r_cal_1", ios_id: "", list_name: "提醒事项", title: "换鱼缸水", notes: "",
            due_date: "2026-12-30", priority: 0, done: 0, done_at: nil, source: "app",
            updated_at: nil, repeat_every_days: 3, due_time: "09:30"
        )
        let janMarks = ReminderCalendarProjector.markedDays(year: 2027, month: 1, from: [remProj])
        XCTAssertTrue(janMarks.contains("2027-01-02"))
        XCTAssertTrue(janMarks.contains("2027-01-05"))
        XCTAssertFalse(janMarks.contains("2027-01-03"))
        let jan2Occ = ReminderCalendarProjector.occurrences(on: "2027-01-02", from: [remProj])
        XCTAssertEqual(jan2Occ.count, 1)
        XCTAssertTrue(jan2Occ[0].isProjectedCycle)

        engine.plannerDay = [PlannerRow(id: "old_1", title: "旧待办迁移测试", date: "2026-12-30", kind: "event", time: "14:30", done: false, archived: false, rev: 1)]
        engine.migrateLegacyPlannerToRemindersIfNeeded()
        XCTAssertTrue(engine.plannerDay.isEmpty)
        XCTAssertTrue(engine.snapshot.reminders.contains(where: { $0.title == "旧待办迁移测试" && $0.effectiveDueTime == "14:30" }))

        // Today vs Non-Today classification & overdue detection
        let remOverdue = PCReminder(id: "r_ov", ios_id: "", list_name: "提醒事项", title: "逾期测试", notes: "", due_date: "2026-12-29", priority: 0, done: 0, done_at: nil, source: "app", updated_at: nil)
        let remToday = PCReminder(id: "r_td", ios_id: "", list_name: "提醒事项", title: "今日测试", notes: "", due_date: "2026-12-30", priority: 0, done: 0, done_at: nil, source: "app", updated_at: nil)
        let remFuture = PCReminder(id: "r_fu", ios_id: "", list_name: "提醒事项", title: "未来测试", notes: "", due_date: "2027-01-08", priority: 0, done: 0, done_at: nil, source: "app", updated_at: nil)
        let remUndated = PCReminder(id: "r_ud", ios_id: "", list_name: "提醒事项", title: "无日期测试", notes: "", due_date: "", priority: 0, done: 0, done_at: nil, source: "app", updated_at: nil)
        XCTAssertTrue(remOverdue.isTodayOrOverdue(today: "2026-12-30"))
        XCTAssertTrue(remOverdue.isOverdue(today: "2026-12-30"))
        XCTAssertTrue(remToday.isTodayOrOverdue(today: "2026-12-30"))
        XCTAssertFalse(remToday.isOverdue(today: "2026-12-30"))
        XCTAssertFalse(remFuture.isTodayOrOverdue(today: "2026-12-30"))
        XCTAssertFalse(remUndated.isTodayOrOverdue(today: "2026-12-30"))

        // Open Minis SKILL.md YAML frontmatter roundtrip + Claude Desktop MCP JSON import
        let sampleMd = """
        ---
        name: chip-debug
        description: 调试主板复位时序
        triggers: RESET, PDG
        enabled: true
        ---

        先检查定义页再核对上电时序。
        """
        let parsedSkill = AgentSkillItem.parse(markdown: sampleMd)
        XCTAssertEqual(parsedSkill.name, "chip-debug")
        XCTAssertEqual(parsedSkill.triggers, ["RESET", "PDG"])
        XCTAssertTrue(parsedSkill.body.contains("上电时序"))

        let mcpJson = """
        {"mcpServers":{"demo_mcp":{"url":"https://example.com/mcp","headers":{"Authorization":"Bearer tok123"}}}}
        """
        let importedCount = MCPClientManager.shared.importClaudeDesktopJSON(mcpJson)
        XCTAssertEqual(importedCount, 1)
        if let demo = MCPClientManager.shared.servers.first(where: { $0.name == "demo_mcp" }) {
            XCTAssertEqual(demo.bearerToken, "tok123")
            MCPClientManager.shared.removeServer(id: demo.id)
        }

        // Widget quick-add reminder deep link
        engine.pendingOpenAddReminder = false
        engine.handleDeepLink(InkordRoute.deepLinkURL(path: "/wiki/today#reminder-add"))
        XCTAssertEqual(engine.studioPanel, .today)
        XCTAssertTrue(engine.pendingOpenAddReminder)
    }

    func testAgentWireResponseToolCallDecoding() throws {
        let json = """
        {
          "choices": [
            {
              "message": {
                "role": "assistant",
                "content": null,
                "tool_calls": [
                  {
                    "id": "call_001",
                    "type": "function",
                    "function": {
                      "name": "wiki_write",
                      "arguments": "{\\"title\\":\\"日报\\",\\"content\\":\\"完成本地化\\"}"
                    }
                  }
                ]
              }
            }
          ]
        }
        """
        let decoded = try JSONDecoder().decode(WireChatResponse.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.choices?.first?.message?.tool_calls?.count, 1)
        XCTAssertEqual(decoded.choices?.first?.message?.tool_calls?.first?.function.name, "wiki_write")
    }

    func testSmartScreenshotPaymentOCRParser() {
        let wechatText = """
        07:57
        支付成功
        瑞幸咖啡(中关村店)
        -¥19.90
        已优惠 ¥5.00
        支付方式 零钱
        交易单号 42000024982026122912345678
        """
        let wx = SmartLedgerParser.parsePaymentText(wechatText)
        XCTAssertEqual(wx.kind, "expense")
        XCTAssertEqual(wx.amount, 19.90, accuracy: 0.001)
        XCTAssertEqual(wx.discount, 5.00, accuracy: 0.001)
        XCTAssertEqual(wx.categoryName, "餐饮")
        XCTAssertEqual(wx.subcategoryName, "饮料")
        XCTAssertEqual(wx.accountName, "微信")
        XCTAssertEqual(wx.merchant, "瑞幸咖啡(中关村店)")

        let alipayText = """
        付款成功
        付款给 美团外卖
        ￥36.50
        付款方式 花呗
        2026-12-29 12:18
        """
        let ali = SmartLedgerParser.parsePaymentText(alipayText)
        XCTAssertEqual(ali.kind, "expense")
        XCTAssertEqual(ali.amount, 36.50, accuracy: 0.001)
        XCTAssertEqual(ali.categoryName, "餐饮")
        XCTAssertEqual(ali.subcategoryName, "三餐")
        XCTAssertEqual(ali.accountName, "信用卡")
        XCTAssertEqual(ali.day, "2026-12-29")
        XCTAssertEqual(ali.hm, "12:18")

        let refundText = """
        退款成功
        京东商城
        +¥128.00
        退回至支付宝余额
        """
        let ref = SmartLedgerParser.parsePaymentText(refundText)
        XCTAssertEqual(ref.kind, "income")
        XCTAssertEqual(ref.amount, 128.00, accuracy: 0.001)
        XCTAssertEqual(ref.categoryName, "其他")
        XCTAssertEqual(ref.accountName, "支付宝")

        let overridden = SmartLedgerParser.parsePaymentText(
            "滴滴出行",
            overrideAmount: 25.5,
            discountAmount: 3.0,
            overrideNote: "打车去机场",
            tagsRaw: "#出差 #报销"
        )
        XCTAssertEqual(overridden.amount, 25.5, accuracy: 0.001)
        XCTAssertEqual(overridden.discount, 3.0, accuracy: 0.001)
        XCTAssertEqual(overridden.categoryName, "交通")
        XCTAssertEqual(overridden.subcategoryName, "打车")
        XCTAssertEqual(overridden.tags, ["出差", "报销"])
    }

    @MainActor
    func testSubcategoriesDynamicAppEntitiesAndExcludeAssets() async {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("inkord-subcat-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let engine = InkordEngine(wikiStore: LocalWikiStore(directory: tempDir))
        engine.snapshot = .empty(today: "2026-12-29")

        // Verify full iCost-matched default category tree
        XCTAssertEqual(engine.snapshot.topCategories(kind: "expense").count, 11)
        XCTAssertEqual(engine.snapshot.topCategories(kind: "income").count, 8)
        XCTAssertEqual(engine.snapshot.subCategories(of: "exp_food").count, 5)
        XCTAssertEqual(engine.snapshot.subCategories(of: "exp_office").count, 2)

        // Add custom subcategory under expense & custom category under income
        await engine.addCategory(kind: "expense", name: "夜宵", icon: "🍢", parentId: "exp_food")
        XCTAssertTrue(engine.snapshot.subCategories(of: "exp_food").contains(where: { $0.name == "夜宵" }))
        await engine.addCategory(kind: "income", name: "副业分红", icon: "💎", parentId: nil)
        XCTAssertTrue(engine.snapshot.topCategories(kind: "income").contains(where: { $0.name == "副业分红" }))

        // Save entry passing a subcategory id directly -> resolves parent + child
        await engine.saveLedgerEntry(
            editingId: nil, kind: "expense", amount: 20, categoryId: "sub_off_ds",
            accountId: "wechat", toAccountId: "", day: "2026-12-29", hm: "10:00",
            note: "API充值", excludeBudget: false, reimburse: false
        )
        let saved = engine.snapshot.entries.first
        XCTAssertEqual(saved?.category_id, "exp_office")
        XCTAssertEqual(saved?.category_name, "办公")
        XCTAssertEqual(saved?.subcategory_id, "sub_off_ds")
        XCTAssertEqual(saved?.subcategory_name, "DeepSeek")
        XCTAssertEqual(saved?.displayCategoryTitle, "办公 · DeepSeek")

        // Dynamic AppEntity queries read live categories (including subcategories), books & accounts
        let catEntities = LedgerCategoryQuery.allEntities()
        XCTAssertTrue(catEntities.contains(where: { $0.id == "sub_off_ds" && $0.displayTitle.contains("办公 / DeepSeek") }))
        XCTAssertFalse(LedgerBookQuery.allEntities().isEmpty)
        XCTAssertFalse(LedgerAccountQuery.allEntities().isEmpty)

        // Exclude account from net assets
        await engine.saveAccount(id: nil, name: "小荷包", kind: "asset", icon: "👛", balanceYuan: 1600, excludeAssets: true)
        XCTAssertEqual(engine.snapshot.accounts.first(where: { $0.name == "小荷包" })?.exclude_assets, 1)
    }

    func testSmartScreenshotIntentBridgeEndToEnd() async {
        let msg = await InkordIntentBridge.logFromSmartScreenshot(
            imageData: nil,
            extractedText: "支付成功\n麦当劳餐厅\n¥34.50\n微信零钱",
            overrideNote: nil,
            overrideTime: "2026-12-29 12:30",
            tagsRaw: "工作日,午餐",
            overrideAmount: nil,
            discountAmount: 4.5,
            bookName: nil
        )
        XCTAssertTrue(msg.contains("34.50"))
        XCTAssertTrue(msg.contains("餐饮"))
        let loaded = LocalVaultStore.load()
        let entry = loaded?.snapshot.entries.first(where: { $0.source == "shortcut_ocr" && $0.amount_cents == 3450 })
        XCTAssertNotNil(entry)
        XCTAssertEqual(entry?.discount_cents, 450)
        XCTAssertEqual(entry?.tags, ["工作日", "午餐"])
    }

    @MainActor
    func testMultiFormatBillImportExportAndDeduplication() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("inkord-import-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let engine = InkordEngine(wikiStore: LocalWikiStore(directory: tempDir))
        engine.snapshot = .empty(today: "2026-12-29")

        // 1. WeChat Bill CSV with header metadata
        let wechatCSV = """
        微信支付账单明细
        昵称：[测试用户]
        ----------------------微信支付账单明细列表--------------------
        交易时间,交易类型,交易对方,商品,收/支,金额(元),支付方式,当前状态,交易单号,商户单号,备注
        2026-12-29 08:15:00,商户消费,瑞幸咖啡,拿铁,支出,¥16.80,零钱,支付成功,1001,2001,/
        2026-12-29 09:00:00,微信红包,好友,红包,收入,¥88.00,零钱,已存入零钱,1002,2002,/
        2026-12-29 10:00:00,零钱提现,零钱,/,/,¥200.00,零钱,已到账,1003,2003,/
        """
        let wxParsed = LedgerTransferCodec.parseImportData(Data(wechatCSV.utf8), snapshot: engine.snapshot, targetBookId: "default")
        XCTAssertEqual(wxParsed?.format, .wechatCSV)
        XCTAssertEqual(wxParsed?.entries.count, 2)
        XCTAssertEqual(wxParsed?.skippedRows, 1)

        let firstImport = engine.importLedgerEntries(wxParsed?.entries ?? [], intoBookId: "default", updateBalances: false, skipDuplicates: true)
        XCTAssertEqual(firstImport.added, 2)
        // Re-importing same entries should skip duplicates
        let secondImport = engine.importLedgerEntries(wxParsed?.entries ?? [], intoBookId: "default", updateBalances: false, skipDuplicates: true)
        XCTAssertEqual(secondImport.added, 0)
        XCTAssertEqual(secondImport.duplicates, 2)

        // 2. Alipay Bill CSV
        let alipayCSV = """
        支付宝交易记录明细查询
        交易时间,交易分类,交易对方,对方账号,商品说明,收/支,金额,收/付款方式,交易状态
        2026-12-28 19:20:00,餐饮美食,海底捞火锅,hdl@ali,晚餐,支出,218.50,花呗,交易成功
        """
        let aliParsed = LedgerTransferCodec.parseImportData(Data(alipayCSV.utf8), snapshot: engine.snapshot, targetBookId: "default")
        XCTAssertEqual(aliParsed?.format, .alipayCSV)
        XCTAssertEqual(aliParsed?.entries.count, 1)
        XCTAssertEqual(aliParsed?.entries.first?.amount_cents, 21850)

        // 3. Inkord CSV export -> re-import roundtrip
        let exportedCSV = engine.generateLedgerCSV(scope: .allBooks)
        let roundTrip = LedgerTransferCodec.parseImportData(Data(exportedCSV.utf8), snapshot: engine.snapshot, targetBookId: "default")
        XCTAssertEqual(roundTrip?.format, .inkordOrICostCSV)
        XCTAssertEqual(roundTrip?.entries.count, 2)
    }

    @MainActor
    func testMultiBookCRUDAndSafeMigrationOnDelete() async {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("inkord-books-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let engine = InkordEngine(wikiStore: LocalWikiStore(directory: tempDir))
        engine.snapshot = .empty(today: "2026-12-29")

        engine.saveBook(id: nil, name: "日本旅行", icon: "✈️", budgetYuan: 8000)
        let travelBook = engine.snapshot.resolvedBooks.first(where: { $0.name == "日本旅行" })
        XCTAssertNotNil(travelBook)
        XCTAssertEqual(engine.activeBookId, travelBook?.id)

        await engine.saveLedgerEntry(
            editingId: nil, kind: "expense", amount: 520, categoryId: "exp_food",
            accountId: "credit", toAccountId: "", day: "2026-12-29", hm: "18:00",
            note: "拉面与和牛", excludeBudget: false, reimburse: false,
            bookId: travelBook?.id, tags: ["旅行", "美食"], discountYuan: 20
        )
        XCTAssertEqual(engine.snapshot.entries.first?.effectiveBookId, travelBook?.id)
        XCTAssertEqual(engine.snapshot.entries.first?.tags, ["旅行", "美食"])

        // Deleting travel book must migrate entries to default rather than losing them
        if let tid = travelBook?.id {
            engine.deleteBook(id: tid)
        }
        XCTAssertEqual(engine.activeBookId, "default")
        XCTAssertEqual(engine.snapshot.entries.first?.effectiveBookId, "default")
    }

    @MainActor
    func testMultiCardNotificationOCRAndCascadingCategoryQueries() {
        // Real-world multi-card Alipay notification list screenshot (top expense card + lower Yu'e Bao transfer-in card)
        let multiCardText = """
        09:04
        支付宝
        示例园区餐饮商户
        昨天 11:39
        付款成功
        ¥ 13.00
        付款方式 日用卡
        查看详情
        美团
        昨天 10:15
        付款成功
        ¥ 25.70
        余额宝
        昨天 08:00
        转入成功
        ¥ 432.14
        """
        let parsed = SmartLedgerParser.parsePaymentText(multiCardText)
        XCTAssertEqual(parsed.kind, "expense")
        XCTAssertEqual(parsed.amount, 13.00, accuracy: 0.001)
        XCTAssertEqual(parsed.merchant, "示例园区餐饮商户")
        XCTAssertEqual(parsed.categoryName, "餐饮")

        // Verify cascading parent -> subcategory queries for Shortcuts disambiguation
        let vault = LocalVaultPayload(
            user: "",
            snapshot: .empty(today: "2026-12-29"),
            plannerDay: [],
            widget: nil,
            queue: [],
            lastSyncedAt: nil,
            cloudLedgerSyncEnabled: false
        )
        LocalVaultStore.save(vault)

        let topExpenseFirst = LedgerCategoryQuery.topLevelEntities(preferredKind: "expense")
        XCTAssertEqual(topExpenseFirst.first?.kind, "expense")
        XCTAssertTrue(topExpenseFirst.allSatisfy { $0.parentId == nil })

        let topIncomeFirst = LedgerCategoryQuery.topLevelEntities(preferredKind: "income")
        XCTAssertEqual(topIncomeFirst.first?.kind, "income")

        let foodParent = topExpenseFirst.first(where: { $0.id == "exp_food" })
        XCTAssertNotNil(foodParent)
        if let foodParent {
            let subs = LedgerCategoryQuery.subEntities(of: foodParent)
            XCTAssertEqual(subs.count, 5)
            XCTAssertTrue(subs.contains(where: { $0.name == "三餐" && $0.parentId == "exp_food" }))
        }
    }

    @MainActor
    func testPersonalStandaloneNavigationAndGlobalSettingsRouting() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("inkord-nav-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let engine = InkordEngine(wikiStore: LocalWikiStore(directory: tempDir))

        engine.navigateToPersonal(.ledger)
        XCTAssertEqual(engine.studioPanel, .ledger)

        engine.openGlobalSettings(.agent)
        XCTAssertTrue(engine.showGlobalSettings)
        XCTAssertEqual(engine.pendingSettingsDestination, .agent)

        engine.showGlobalSettings = false
        engine.pendingSettingsDestination = nil
        engine.handleDeepLink(InkordRoute.deepLinkURL(path: "/wiki/personal#sync"))
        XCTAssertTrue(engine.showAccountCenter)

        engine.handleDeepLink(InkordRoute.deepLinkURL(path: "/wiki/personal#reminders"))
        XCTAssertEqual(engine.studioPanel, .today)
        XCTAssertEqual(engine.todaySubSection, .reminders)

        engine.handleDeepLink(InkordRoute.deepLinkURL(path: "/menu"))
        XCTAssertEqual(engine.studioPanel, .kitchen)

        engine.handleDeepLink(InkordRoute.deepLinkURL(path: "/wiki/personal#ledger-add"))
        XCTAssertEqual(engine.studioPanel, .ledger)
        XCTAssertTrue(engine.pendingOpenLedgerComposer)

        engine.handleDeepLink(InkordRoute.deepLinkURL(path: "/wiki/personal#assets"))
        XCTAssertEqual(engine.pendingLedgerSubTab, .assets)

        engine.handleDeepLink(InkordRoute.deepLinkURL(path: "/wiki#new"))
        XCTAssertEqual(engine.studioPanel, .wiki)
        XCTAssertTrue(engine.pendingOpenNewWikiNote)
        engine.closeStudioPanel()
        XCTAssertNil(engine.studioPanel)
        XCTAssertTrue(engine.studioVisitedPanels.contains(.ledger))
        XCTAssertTrue(engine.studioVisitedPanels.contains(.wiki))
        engine.openStudioPanel(.kitchen, section: "orders")
        XCTAssertEqual(engine.studioPanel, .kitchen)
        XCTAssertEqual(engine.pendingKitchenSection, "orders")
        engine.closeStudioPanel()
        XCTAssertNil(engine.studioPanel)
        engine.openStudioPanel(.today, section: "calendar")
        XCTAssertEqual(engine.todaySubSection, .calendar)
    }

    @MainActor
    func testMultiFormatWikiImportAndAgentStreamHelpers() throws {
        let wikiDir = FileManager.default.temporaryDirectory.appendingPathComponent("inkord-wiki-multi-\(UUID().uuidString)", isDirectory: true)
        let srcDir = FileManager.default.temporaryDirectory.appendingPathComponent("inkord-wiki-src-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: wikiDir)
            try? FileManager.default.removeItem(at: srcDir)
        }
        try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)

        let txtURL = srcDir.appendingPathComponent("会议纪要.txt")
        try "项目复盘要点：完成多格式知识库".write(to: txtURL, atomically: true, encoding: .utf8)

        let docxURL = srcDir.appendingPathComponent("年度总结.docx")
        try Data([0x50, 0x4B, 0x03, 0x04, 0x14, 0x00]).write(to: docxURL)

        let xlsxURL = srcDir.appendingPathComponent("预算表.xlsx")
        try Data([0x50, 0x4B, 0x03, 0x04, 0x14, 0x00, 0x01]).write(to: xlsxURL)

        let pptxURL = srcDir.appendingPathComponent("汇报演示.pptx")
        try Data([0x50, 0x4B, 0x03, 0x04, 0x14, 0x00, 0x02]).write(to: pptxURL)

        let store = LocalWikiStore(directory: wikiDir)
        let beforeCount = store.notes.count
        let importedCount = store.importFiles(urls: [txtURL, docxURL, xlsxURL, pptxURL], folder: "工作资料")
        XCTAssertEqual(importedCount, 4)
        // Must create EXACTLY 4 new entries (zero duplicates!) and stay 4 after reload
        XCTAssertEqual(store.notes.count, beforeCount + 4)
        store.reload()
        XCTAssertEqual(store.notes.count, beforeCount + 4)

        // Custom folder CRUD + moving file between folders
        XCTAssertEqual(store.addFolder("芯片手册"), "芯片手册")
        XCTAssertTrue(store.folders.contains("芯片手册"))
        let docx = store.notes.first(where: { $0.title == "年度总结" })
        XCTAssertEqual(docx?.formatBadge, "WORD")
        XCTAssertEqual(docx?.isBinaryDocument, true)
        XCTAssertGreaterThan(docx?.fileSize ?? 0, 0)
        if let docxId = docx?.id {
            store.moveNote(id: docxId, toFolder: "芯片手册")
            XCTAssertEqual(store.notes.first(where: { $0.id == docxId })?.folder, "芯片手册")
        }
        store.renameFolder(from: "芯片手册", to: "硬件资料")
        XCTAssertTrue(store.folders.contains("硬件资料"))
        XCTAssertFalse(store.folders.contains("芯片手册"))
        store.deleteFolder("硬件资料")
        XCTAssertEqual(store.notes.first(where: { $0.title == "年度总结" })?.folder, "未分类")

        let xlsx = store.notes.first(where: { $0.title == "预算表" })
        XCTAssertEqual(xlsx?.formatBadge, "EXCEL")

        let pptx = store.notes.first(where: { $0.title == "汇报演示" })
        XCTAssertEqual(pptx?.formatBadge, "PPT")

        // Searching by format keyword finds Office documents
        XCTAssertTrue(store.search(query: "excel").contains(where: { $0.note.title == "预算表" }))
        XCTAssertTrue(store.search(query: "多格式知识库").contains(where: { $0.note.title == "会议纪要" }))

        // Stream <think> splitting (both closed and mid-stream unclosed)
        let closed = AgentStreamHelpers.splitThinkTags("<think>第一步查账单\n第二步汇总</think>\n本月共支出 100 元。")
        XCTAssertEqual(closed.reasoning, "第一步查账单\n第二步汇总")
        XCTAssertEqual(closed.answer, "本月共支出 100 元。")

        let streaming = AgentStreamHelpers.splitThinkTags("<think>正在分析预算进度")
        XCTAssertEqual(streaming.reasoning, "正在分析预算进度")
        XCTAssertEqual(streaming.answer, "")

        // Bing RSS parser for web_search
        let sampleRSS = """
        <rss><channel>
          <item>
            <title>Apple &amp; Swift News</title>
            <link>https://example.com/news</link>
            <description>&lt;b&gt;Latest&lt;/b&gt; release info.</description>
          </item>
        </channel></rss>
        """
        let parsedRSS = AgentStreamHelpers.parseBingRSSItems(sampleRSS, limit: 3)
        XCTAssertEqual(parsedRSS.count, 1)
        XCTAssertEqual(parsedRSS.first?["title"], "Apple & Swift News")
        XCTAssertEqual(parsedRSS.first?["url"], "https://example.com/news")
    }

    func testCustomVectorLedgerIconCatalogAndLegacyEmojiMigration() {
        // Direct custom vector keys
        let food = LedgerIconCatalog.resolve(rawIcon: "icon:food", name: "餐饮")
        XCTAssertEqual(food.customArt, .bowlChopsticks)
        let cat = LedgerIconCatalog.resolve(rawIcon: "icon:cat", name: "猫")
        XCTAssertEqual(cat.customArt, .catFace)

        // Legacy imported emoji data auto-migrates seamlessly to custom vector icons
        let legacyDrink = LedgerIconCatalog.resolve(rawIcon: "🧋", name: "饮料")
        XCTAssertEqual(legacyDrink.customArt, .bobaCup)
        let legacyFish = LedgerIconCatalog.resolve(rawIcon: "🐟", name: "鱼")
        XCTAssertEqual(legacyFish.customArt, .fish)
        let legacyPouch = LedgerIconCatalog.resolve(rawIcon: "👛", name: "小荷包")
        XCTAssertEqual(legacyPouch.customArt, .moneyPouch)

        // Semantic name fallback for unknown icon strings
        let byName = LedgerIconCatalog.resolve(rawIcon: "", name: "DeepSeek")
        XCTAssertEqual(byName.key, "icon:ai")

        // AppIntent displayTitle never leaks raw "icon:" prefix
        let entity = LedgerCategoryEntity(id: "sub_off_ds", kind: "expense", parentId: "exp_office", parentName: "办公", name: "DeepSeek", icon: "icon:ai")
        XCTAssertFalse(entity.displayTitle.contains("icon:"))
        XCTAssertTrue(entity.displayTitle.contains("办公 / DeepSeek"))
    }

    @MainActor
    func testFullPDFDeepSearchBeyond30PagesAndMultiConversationSessions() async throws {
        let wikiDir = FileManager.default.temporaryDirectory.appendingPathComponent("inkord-pdf-deep-\(UUID().uuidString)", isDirectory: true)
        let srcDir = FileManager.default.temporaryDirectory.appendingPathComponent("inkord-pdf-src-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: wikiDir)
            try? FileManager.default.removeItem(at: srcDir)
        }
        try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)

        // Generate a real 42-page PDF putting "Global reset" on page 40 (beyond the old 30-page limit!)
        let pdfURL = srcDir.appendingPathComponent("BHS-SP_PDG.pdf")
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792))
        try renderer.writePDF(to: pdfURL) { ctx in
            let font = UIFont(name: "Helvetica", size: 14) ?? UIFont.systemFont(ofSize: 14)
            let attrs: [NSAttributedString.Key: Any] = [.font: font]
            for page in 1...42 {
                ctx.beginPage()
                let text = page == 40
                    ? "Section 9.4 Global reset sequence: assert GLOBAL_RST_N for 20ms before RSMRST_N de-assertion."
                    : "BHS-SP Platform Design Guide page \(page) table of contents and pinout notes."
                (text as NSString).draw(in: CGRect(x: 40, y: 40, width: 520, height: 200), withAttributes: attrs)
            }
        }

        let store = LocalWikiStore(directory: wikiDir)
        XCTAssertEqual(store.importFiles(urls: [pdfURL], folder: "芯片手册"), 1)

        let engine = InkordEngine(wikiStore: store)
        let agent = InkordAgentController(engine: engine)

        // 1. AI wiki_search must find "Global reset" on page 40!
        let searchRes = await agent.executeTool(name: "wiki_search", args: ["q": "Global reset"])
        XCTAssertTrue(searchRes.ok, searchRes.json)
        XCTAssertTrue(searchRes.json.contains("BHS-SP_PDG"), searchRes.json)
        XCTAssertTrue(searchRes.json.contains("40"), searchRes.json)
        XCTAssertTrue(searchRes.json.contains("20ms"), searchRes.json)

        // 2. AI wiki_read with query finds page 40 directly
        let queryRead = await agent.executeTool(name: "wiki_read", args: ["id": "BHS-SP_PDG", "query": "Global reset"])
        XCTAssertTrue(queryRead.ok, queryRead.json)
        XCTAssertTrue(queryRead.json.contains("\"totalPages\":42") || queryRead.json.contains("\"totalPages\": 42"), queryRead.json)
        XCTAssertTrue(queryRead.json.contains("20ms"), queryRead.json)

        // 3. AI wiki_read with explicit startPage / endPage reads exact page 40 body
        let pageRead = await agent.executeTool(name: "wiki_read", args: ["id": "BHS-SP_PDG", "startPage": 40, "endPage": 40])
        XCTAssertTrue(pageRead.ok, pageRead.json)
        XCTAssertTrue(pageRead.json.contains("Section 9.4") && pageRead.json.contains("20ms"), pageRead.json)

        // 4. Single continuous stream topic divider preserves history & resets working window
        let streamId = agent.activeConversationId
        agent.messages.append(AgentChatMessage(id: "m1", role: "user", text: "第一段对话内容", toolTraces: [], createdAt: 1))
        agent.startNewTopic(label: "日常记账问答")
        XCTAssertEqual(agent.activeConversationId, streamId)
        XCTAssertEqual(agent.conversations.count, 1)
        XCTAssertTrue(agent.messages.contains(where: { $0.text == "第一段对话内容" }))
        XCTAssertTrue(agent.messages.last?.isTopicDivider == true)
        XCTAssertEqual(agent.messages.last?.text, "日常记账问答")
        XCTAssertEqual(agent.activeCompactedBeforeCount, agent.messages.count)
    }

    /// Helper: builds a standard uncompressed (store method 0) ZIP archive in memory for testing `.docx` / `.xlsx` / `.pptx` / `.zip`.
    private func makeStoredZip(files: [(name: String, content: String)]) -> Data {
        func appendU16(_ d: inout Data, _ v: UInt16) {
            d.append(UInt8(v & 0xFF))
            d.append(UInt8((v >> 8) & 0xFF))
        }
        func appendU32(_ d: inout Data, _ v: UInt32) {
            d.append(UInt8(v & 0xFF))
            d.append(UInt8((v >> 8) & 0xFF))
            d.append(UInt8((v >> 16) & 0xFF))
            d.append(UInt8((v >> 24) & 0xFF))
        }
        var out = Data()
        var cd = Data()
        for f in files {
            let nameData = Data(f.name.utf8)
            let bodyData = Data(f.content.utf8)
            let localOff = UInt32(out.count)
            // Local file header
            out.append(contentsOf: [0x50, 0x4B, 0x03, 0x04])
            appendU16(&out, 20); appendU16(&out, 0); appendU16(&out, 0)
            appendU16(&out, 0); appendU16(&out, 0)
            appendU32(&out, 0) // crc unused by MiniZipArchive
            appendU32(&out, UInt32(bodyData.count))
            appendU32(&out, UInt32(bodyData.count))
            appendU16(&out, UInt16(nameData.count))
            appendU16(&out, 0)
            out.append(nameData)
            out.append(bodyData)

            // Central directory header
            cd.append(contentsOf: [0x50, 0x4B, 0x01, 0x02])
            appendU16(&cd, 20); appendU16(&cd, 20); appendU16(&cd, 0); appendU16(&cd, 0)
            appendU16(&cd, 0); appendU16(&cd, 0)
            appendU32(&cd, 0)
            appendU32(&cd, UInt32(bodyData.count))
            appendU32(&cd, UInt32(bodyData.count))
            appendU16(&cd, UInt16(nameData.count))
            appendU16(&cd, 0); appendU16(&cd, 0); appendU16(&cd, 0); appendU16(&cd, 0)
            appendU32(&cd, 0)
            appendU32(&cd, localOff)
            cd.append(nameData)
        }
        let cdOffset = UInt32(out.count)
        let cdSize = UInt32(cd.count)
        out.append(cd)
        // End of Central Directory
        out.append(contentsOf: [0x50, 0x4B, 0x05, 0x06])
        appendU16(&out, 0); appendU16(&out, 0)
        appendU16(&out, UInt16(files.count)); appendU16(&out, UInt16(files.count))
        appendU32(&out, cdSize); appendU32(&out, cdOffset)
        appendU16(&out, 0)
        return out
    }

    @MainActor
    func testOfficeZipExtractionLayoutTableOCRAndNewAgentTools() async throws {
        let wikiDir = FileManager.default.temporaryDirectory.appendingPathComponent("inkord-v47-\(UUID().uuidString)", isDirectory: true)
        let srcDir = FileManager.default.temporaryDirectory.appendingPathComponent("inkord-v47-src-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: wikiDir)
            try? FileManager.default.removeItem(at: srcDir)
        }
        try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)

        // 1. Valid synthetic Word (.docx) with paragraph + table
        let docxXML = """
        <w:document><w:body>
          <w:p><w:r><w:t>BHS-SP Reset Spec Overview</w:t></w:r></w:p>
          <w:tbl>
            <w:tr><w:tc><w:p><w:r><w:t>Signal</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>Active</w:t></w:r></w:p></w:tc></w:tr>
            <w:tr><w:tc><w:p><w:r><w:t>GLOBAL_RESET</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>Low</w:t></w:r></w:p></w:tc></w:tr>
          </w:tbl>
        </w:body></w:document>
        """
        let docxURL = srcDir.appendingPathComponent("ResetSpec.docx")
        try makeStoredZip(files: [("word/document.xml", docxXML)]).write(to: docxURL)

        // 2. Valid synthetic Excel (.xlsx) with sharedStrings + sheet1
        let ssXML = "<sst><si><t>Rail</t></si><si><t>Voltage</t></si><si><t>VDDCR</t></si></sst>"
        let sheetXML = "<worksheet><sheetData><row r=\"1\"><c r=\"A1\" t=\"s\"><v>0</v></c><c r=\"B1\" t=\"s\"><v>1</v></c></row><row r=\"2\"><c r=\"A2\" t=\"s\"><v>2</v></c><c r=\"B2\"><v>1.8</v></c></row></sheetData></worksheet>"
        let xlsxURL = srcDir.appendingPathComponent("PowerRails.xlsx")
        try makeStoredZip(files: [("xl/sharedStrings.xml", ssXML), ("xl/worksheets/sheet1.xml", sheetXML)]).write(to: xlsxURL)

        // 3. Valid synthetic PowerPoint (.pptx)
        let slideXML = "<p:sld><a:p><a:r><a:t>BMC Bringup Checklist</a:t></a:r></a:p></p:sld>"
        let pptxURL = srcDir.appendingPathComponent("Bringup.pptx")
        try makeStoredZip(files: [("ppt/slides/slide1.xml", slideXML)]).write(to: pptxURL)

        let store = LocalWikiStore(directory: wikiDir)
        XCTAssertEqual(store.importFiles(urls: [docxURL, xlsxURL, pptxURL], folder: "CPU"), 3)
        let engine = InkordEngine(wikiStore: store)
        let agent = InkordAgentController(engine: engine)

        // Phrase search "Global reset" matches "GLOBAL_RESET" inside Word doc scoped to folder "CPU"
        let searchDocx = await agent.executeTool(name: "wiki_search", args: ["q": "Global reset", "folder": "CPU"])
        XCTAssertTrue(searchDocx.ok, searchDocx.json)
        XCTAssertTrue(searchDocx.json.contains("ResetSpec"), searchDocx.json)

        // Read Word table, Excel table & PPT slide via wiki_read
        let readDocx = await agent.executeTool(name: "wiki_read", args: ["id": "ResetSpec"])
        XCTAssertTrue(readDocx.ok && readDocx.json.contains("GLOBAL_RESET") && readDocx.json.contains("| Signal | Active |"), readDocx.json)

        let readXlsx = await agent.executeTool(name: "wiki_read", args: ["id": "PowerRails"])
        XCTAssertTrue(readXlsx.ok && readXlsx.json.contains("VDDCR") && readXlsx.json.contains("1.8"), readXlsx.json)

        let readPptx = await agent.executeTool(name: "wiki_read", args: ["id": "Bringup"])
        XCTAssertTrue(readPptx.ok && readPptx.json.contains("BMC Bringup Checklist"), readPptx.json)

        // wiki_update_meta moves folder, sets tags, and appends annotation cleanly without touching binary file
        let metaRes = await agent.executeTool(name: "wiki_update_meta", args: [
            "id": "ResetSpec", "folder": "已归档", "tags": "CPU,复位", "appendNote": "关键结论：GLOBAL_RESET 为低电平有效。"
        ])
        XCTAssertTrue(metaRes.ok, metaRes.json)
        let updated = store.note(byIdOrTitle: "ResetSpec")
        XCTAssertEqual(updated?.folder, "已归档")
        XCTAssertTrue(updated?.tags.contains("复位") == true)
        XCTAssertTrue(updated?.content.contains("低电平有效") == true)

        // Layout-aware Vision OCR Markdown table reconstruction
        let runs: [VisionDocumentOCR.BoxedRun] = [
            .init(text: "Pin", minX: 0.05, maxX: 0.14, midY: 0.80, height: 0.03),
            .init(text: "Signal", minX: 0.30, maxX: 0.45, midY: 0.802, height: 0.03),
            .init(text: "Desc", minX: 0.65, maxX: 0.82, midY: 0.799, height: 0.03),
            .init(text: "A12", minX: 0.05, maxX: 0.14, midY: 0.72, height: 0.03),
            .init(text: "RST_N", minX: 0.30, maxX: 0.45, midY: 0.721, height: 0.03),
            .init(text: "Global reset", minX: 0.65, maxX: 0.88, midY: 0.719, height: 0.03)
        ]
        let mdTable = VisionDocumentOCR.formatLayoutAwareText(from: runs)
        XCTAssertTrue(mdTable.contains("| Pin | Signal | Desc |"), mdTable)
        XCTAssertTrue(mdTable.contains("| A12 | RST_N | Global reset |"), mdTable)

        // HTML stripping helper for web_fetch
        let sampleHTML = "<html><head><title>Intel &amp; BMC Guide</title><style>body{color:red;}</style></head><body><script>alert(1)</script><h1>Overview</h1><p>Global reset &lt;20ms&gt;</p></body></html>"
        let stripped = AgentStreamHelpers.stripHTMLToReadableText(sampleHTML)
        XCTAssertEqual(stripped.title, "Intel & BMC Guide")
        XCTAssertTrue(stripped.text.contains("Overview") && stripped.text.contains("Global reset <20ms>"))
        XCTAssertFalse(stripped.text.contains("alert(1)"))
    }

    @MainActor
    func testOpenMinisThinkingIntensityWireFormatsAndPerSessionOverride() {
        ThinkingRejectionCache.shared.reset()

        // 1. DeepSeek Official (`deepseek-chat` enables native thinking + echoes reasoning_content on tool calls)
        let dsChatRes = ThinkingWireResolver.resolve(
            level: .high,
            provider: .deepseekDirect,
            endpointURL: "https://api.deepseek.com/chat/completions",
            modelId: "deepseek-chat"
        )
        XCTAssertTrue(dsChatRes.echoReasoningOnToolCalls)
        XCTAssertTrue(dsChatRes.omitTemperature)
        var dsPayload: [String: Any] = ["model": "deepseek-chat"]
        ThinkingWireResolver.apply(resolution: dsChatRes, to: &dsPayload, modelId: "deepseek-chat")
        let dsThinking = dsPayload["thinking"] as? [String: String]
        XCTAssertEqual(dsThinking?["type"], "enabled")
        XCTAssertNil(dsPayload["reasoning_effort"])

        // 2. DeepSeek V4 sibling format snaps xhigh -> high (OpenMinis GH#356)
        let dsV4Res = ThinkingWireResolver.resolve(
            level: .xhigh,
            provider: .deepseekDirect,
            endpointURL: "https://api.deepseek.com/chat/completions",
            modelId: "deepseek-v4"
        )
        XCTAssertEqual(dsV4Res.clampedEffort, "high")
        var dsV4Payload: [String: Any] = ["model": "deepseek-v4"]
        ThinkingWireResolver.apply(resolution: dsV4Res, to: &dsV4Payload, modelId: "deepseek-v4")
        XCTAssertEqual((dsV4Payload["thinking"] as? [String: String])?["type"], "enabled")
        XCTAssertEqual(dsV4Payload["reasoning_effort"] as? String, "high")

        // 3. Gemini OpenAI-compat clamps max -> high, and omits "none" on Pro when off
        let gemMax = ThinkingWireResolver.resolve(
            level: .max,
            provider: .geminiOpenAI,
            endpointURL: "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions",
            modelId: "gemini-2.5-pro"
        )
        XCTAssertEqual(gemMax.clampedEffort, "high")
        let gemProOff = ThinkingWireResolver.resolve(
            level: .off,
            provider: .geminiOpenAI,
            endpointURL: "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions",
            modelId: "gemini-2.5-pro"
        )
        var gemOffPayload: [String: Any] = [:]
        ThinkingWireResolver.apply(resolution: gemProOff, to: &gemOffPayload, modelId: "gemini-2.5-pro")
        XCTAssertNil(gemOffPayload["reasoning_effort"])

        // 4. OpenRouter nested `reasoning: {effort}` + omits on off
        let orHigh = ThinkingWireResolver.resolve(
            level: .high,
            provider: .customOpenAI,
            endpointURL: "https://openrouter.ai/api/v1/chat/completions",
            modelId: "anthropic/claude-sonnet-4"
        )
        var orPayload: [String: Any] = [:]
        ThinkingWireResolver.apply(resolution: orHigh, to: &orPayload, modelId: "anthropic/claude-sonnet-4")
        XCTAssertEqual((orPayload["reasoning"] as? [String: String])?["effort"], "high")
        XCTAssertEqual(orPayload["include_reasoning"] as? Bool, true)

        // 5. Effort Rejection Cache detection & fallback
        XCTAssertTrue(ThinkingRejectionCache.looksLikeThinkingParamError(statusCode: 400, message: "Unknown parameter: 'reasoning_effort'"))
        XCTAssertFalse(ThinkingRejectionCache.looksLikeThinkingParamError(statusCode: 401, message: "Invalid API key"))
        ThinkingRejectionCache.shared.markRejected(endpoint: "https://relay.example.com/v1/chat/completions", model: "custom-1")
        XCTAssertTrue(ThinkingRejectionCache.shared.isRejected(endpoint: "https://relay.example.com/v1/chat/completions", model: "custom-1"))

        // 6. Slash command parsing & per-session isolation
        XCTAssertEqual(ThinkingLevel.parse("极高"), .xhigh)
        XCTAssertEqual(ThinkingLevel.parse("max"), .max)
        XCTAssertEqual(ThinkingLevel.parse("off"), .off)
        XCTAssertEqual(ThinkingLevel.max.maxToolRounds, 20)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("inkord-think-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let engine = InkordEngine(wikiStore: LocalWikiStore(directory: tempDir))
        let agent = InkordAgentController(engine: engine)
        agent.settings.defaultThinkingLevel = .medium
        let c1 = agent.activeConversationId
        agent.setActiveThinkingLevel(.max)
        XCTAssertEqual(agent.activeThinkingLevel, .max)

        // /thinking slash command switches level locally without calling network
        agent.send(userText: "/thinking high")
        XCTAssertEqual(agent.activeThinkingLevel, .high)
        XCTAssertTrue(agent.messages.last?.text.contains("高") == true)

        // Single continuous stream retains user's chosen thinking level across topic dividers
        agent.startNewTopic(label: "新话题")
        XCTAssertEqual(agent.activeConversationId, c1)
        XCTAssertEqual(agent.activeThinkingLevel, .high)
        XCTAssertTrue(agent.messages.last?.isTopicDivider == true)
    }

    @MainActor
    func testLocalKitchenStoreOfflineCRUDAndFamilyLWWMerge() {
        let kitchenFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkord-kitchen-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: kitchenFile) }

        let store = LocalKitchenStore(fileURL: kitchenFile)
        XCTAssertGreaterThanOrEqual(store.dishes.count, 6)

        // Add custom dish & place today order
        let added = store.upsertDish(name: "辣子鸡", category: "荤菜", ingredients: "鸡腿肉、干辣椒、花椒", notes: "酥脆麻辣", favorite: true)
        XCTAssertNotNil(added)
        let ord = store.placeOrder(
            day: InkordFmt.todayString(),
            meal: "晚餐",
            items: [LocalKitchenOrderItem(dishId: added!.id, name: "辣子鸡", qty: 1)],
            note: "多放花椒",
            orderedBy: "Alice"
        )
        XCTAssertNotNil(ord)
        XCTAssertEqual(store.todayOrders.count, 1)
        XCTAssertEqual(store.todayWidgetSummary().meals.first?.dishes.first?.name, "辣子鸡")

        // Advance order status & feedback
        store.updateOrderStatus(id: ord!.id, to: .cooking)
        XCTAssertEqual(store.orders.first(where: { $0.id == ord!.id })?.statusEnum, .cooking)
        store.updateOrderFeedback(id: ord!.id, reply: "超级香！", rating: 5)
        XCTAssertEqual(store.orders.first(where: { $0.id == ord!.id })?.rating, 5)

        // Add wish & verify LWW merge from family member
        let w = store.addWish(title: "周末火锅", note: "番茄锅底", author: "Alice")
        XCTAssertNotNil(w)

        let remotePayload = LocalKitchenPayload(
            dishes: [LocalKitchenDish(id: "fam_dish_1", name: "酸菜鱼", category: "荤菜", ingredients: "黑鱼、酸菜", notes: "", favorite: false, updatedAt: Int64(Date().timeIntervalSince1970 * 1000) + 5000)],
            orders: [LocalKitchenOrder(id: ord!.id, day: InkordFmt.todayString(), meal: "晚餐", status: "ready", items: [LocalKitchenOrderItem(dishId: added!.id, name: "辣子鸡", qty: 1)], note: "多放花椒", orderedBy: "Alice", updatedAt: Int64(Date().timeIntervalSince1970 * 1000) + 9000)],
            wishes: [LocalKitchenWish(id: "fam_wish_1", title: "可乐鸡翅", note: "", author: "家人", done: false, updatedAt: Int64(Date().timeIntervalSince1970 * 1000) + 2000)],
            deletedDishIds: [],
            deletedOrderIds: [],
            deletedWishIds: []
        )
        store.applySyncedPayload(remotePayload)
        XCTAssertTrue(store.dishes.contains(where: { $0.id == "fam_dish_1" && $0.name == "酸菜鱼" }))
        XCTAssertEqual(store.orders.first(where: { $0.id == ord!.id })?.statusEnum, .ready)
        XCTAssertTrue(store.wishes.contains(where: { $0.id == "fam_wish_1" }))
    }

    @MainActor
    func testKitchenUpgradeAndOwnerRecipeMirror() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("kitchen.json")
        let store = LocalKitchenStore(fileURL: url)
        XCTAssertTrue(store.dishes.allSatisfy { $0.updatedAt == 0 })
        let red = store.upsertDish(id: "seed_dish_4", name: "红三剁", category: "家常菜", ingredients: "合成食材", notes: "合成自定义做法", imageBase64: "c3ludGhldGlj")
        XCTAssertNotNil(red)
        let reopened = LocalKitchenStore(fileURL: url)
        XCTAssertEqual(reopened.dishes.first { $0.id == "seed_dish_4" }?.notes, "合成自定义做法")
        XCTAssertEqual(reopened.dishes.first { $0.id == "seed_dish_4" }?.imageBase64, "c3ludGhldGlj")
        var remote = LocalKitchenPayload.defaultSeeded()
        remote.dishes = [LocalKitchenDish(id: "owner-custom", name: "服主菜品", notes: "服主食谱", updatedAt: 1)]
        XCTAssertTrue(reopened.applySyncedPayload(remote, authoritativeRecipes: true))
        XCTAssertEqual(reopened.dishes.map(\.id), ["owner-custom"])
        XCTAssertEqual(LocalKitchenStore(fileURL: url).dishes.map(\.id), ["owner-custom"])
        let copies = try FileManager.default.contentsOfDirectory(at: dir.appendingPathComponent("kitchen-recovery"), includingPropertiesForKeys: nil)
        XCTAssertEqual(copies.count, 1)
        let recovery = try JSONDecoder().decode(LocalKitchenPayload.self, from: Data(contentsOf: copies[0]))
        XCTAssertEqual(recovery.dishes.first { $0.id == "seed_dish_4" }?.notes, "合成自定义做法")
        XCTAssertTrue(reopened.applySyncedPayload(remote, authoritativeRecipes: true))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(at: dir.appendingPathComponent("kitchen-recovery"), includingPropertiesForKeys: nil).count, 1)
        let legacy = try JSONSerialization.data(withJSONObject: ["dishes": [["id":"legacy","name":"旧食谱","category":"家常菜","ingredients":"","notes":"保留","favorite":false,"updatedAt":10]], "orders": [], "wishes": []])
        try legacy.write(to: url, options: .atomic)
        XCTAssertEqual(LocalKitchenStore(fileURL: url).dishes.first?.notes, "保留")
        let invalid = Data("synthetic invalid json".utf8)
        try invalid.write(to: url, options: .atomic)
        let unreadable = LocalKitchenStore(fileURL: url)
        XCTAssertTrue(unreadable.storageIssue)
        XCTAssertEqual(try Data(contentsOf: url), invalid)
        XCTAssertTrue(unreadable.applySyncedPayload(remote, authoritativeRecipes: true))
        XCTAssertEqual(unreadable.dishes.map(\.id), ["owner-custom"])
        XCTAssertFalse(unreadable.storageIssue)
    }

    func testDirectFamilyReminderPageURL() throws {
        let base = try XCTUnwrap(URL(string: "https://example.invalid/api/v5/family/synthetic/reminders"))
        let url = try XCTUnwrap(HubDirectReminderURL.paged(base, offset: 100))
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.path, "/api/v5/family/synthetic/reminders")
        XCTAssertEqual(components.queryItems?.first(where: { $0.name == "offset" })?.value, "100")
        XCTAssertEqual(components.queryItems?.first(where: { $0.name == "limit" })?.value, "100")
    }

    func testDirectFamilyReminderReceiptDecoding() throws {
        let json = """
        {"id":"fr_test","senderId":"sender","recipientId":"recipient","senderName":"发送者","recipientName":"接收者","title":"合成提醒","note":"合成备注","dueDate":"2027-01-02","dueTime":"18:30","createdAt":1000,"completedAt":2000,"done":true}
        """
        let item = try JSONDecoder().decode(HubDirectReminder.self, from: Data(json.utf8))
        XCTAssertEqual(item.senderId,"sender")
        XCTAssertEqual(item.recipientId,"recipient")
        XCTAssertTrue(item.done)
        XCTAssertEqual(item.completedAt,2000)
    }

    func testParcelSMSParserAndShoppingListAndContextBudget() {
        let sms = "【菜鸟驿站】凭3-2-1048到阳光小区南门菜鸟驿站取件，有问题请联系13800000000"
        let parsed = ParcelSMSParser.parse(sms)
        XCTAssertTrue(parsed.matched)
        XCTAssertTrue(parsed.title.contains("3-2-1048"))
        XCTAssertTrue(parsed.title.contains("阳光小区"))
        XCTAssertEqual(parsed.note, sms)

        let plain = ParcelSMSParser.parse("明天上午十点开会")
        XCTAssertFalse(plain.matched)
        XCTAssertEqual(plain.title, "明天上午十点开会")

        let d1 = LocalKitchenDish(name: "红三剁", ingredients: "肉末、番茄、小米辣、大蒜")
        let d2 = LocalKitchenDish(name: "蒜蓉白菜", ingredients: "娃娃菜、大蒜、小米辣")
        let groceries = KitchenShoppingListBuilder.buildGroceryItems(from: [d1, d2])
        XCTAssertEqual(groceries.count, 5)
        XCTAssertTrue(groceries.contains("娃娃菜"))

        XCTAssertEqual(ContextWindowBudget.maxTokens(for: "deepseek-chat", provider: .deepseekDirect), 128_000)
        XCTAssertEqual(ContextWindowBudget.maxTokens(for: "gemini-2.5-flash", provider: .geminiOpenAI), 1_000_000)
        XCTAssertGreaterThan(ContextWindowBudget.estimateTokens(text: "这是一段中文测试文本 with English"), 8)
    }

    @MainActor
    func testHubReleaseResponseDecoding() throws {
        let json = """
        {
          "ok": true,
          "updatedAt": 1798611185861,
          "ios": {
            "version": "5.6.0",
            "build": 560,
            "filename": "Inkord-iOS-v5.6.0-unsigned.ipa",
            "size": 4194304,
            "sha256": "abc123",
            "minOSVersion": "17.0",
            "bundleId": "com.zhshly01.inkord",
            "notes": "支持服务器直连更新",
            "date": "2026-12-30T14:00:00+08:00",
            "downloadUrl": "https://hub.example.com/api/v5/releases/download/ios?token=inkdl_test",
            "sourceUrl": "https://hub.example.com/api/v5/releases/ios-source.json?token=inkdl_test",
            "baristoreIpaUrl": "ashell://baristore%20open%20ipa%20https%3A%2F%2Fhub.example.com",
            "baristoreMiniIpaUrl": "ashellmini://baristore%20open%20ipa%20https%3A%2F%2Fhub.example.com",
            "baristoreSourceUrl": "ashell://baristore%20open%20sourceapp%20https%3A%2F%2Fhub.example.com%20com.zhshly01.inkord",
            "sidestoreAddUrl": "sidestore://source?url=https%3A%2F%2Fhub.example.com"
          }
        }
        """
        let decoded = try JSONDecoder().decode(HubReleasesLatestResponse.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.ok, true)
        XCTAssertEqual(decoded.ios?.version, "5.6.0")
        XCTAssertEqual(decoded.ios?.build, 560)
        XCTAssertEqual(decoded.ios?.formattedSizeMB, "4.00 MB")
        XCTAssertTrue(decoded.ios?.baristoreIpaUrl?.hasPrefix("ashell://baristore") == true)
        XCTAssertTrue(decoded.ios?.baristoreSourceUrl?.hasPrefix("ashell://baristore") == true)
        XCTAssertTrue(decoded.ios?.sidestoreAddUrl?.hasPrefix("sidestore://source?url=") == true)
        XCTAssertTrue(InkordHubManager.shouldAutoPromptUpdate(remoteBuild: 560, currentBuild: 551, skippedBuild: 0, promptedInSession: 0))
        XCTAssertFalse(InkordHubManager.shouldAutoPromptUpdate(remoteBuild: 551, currentBuild: 551, skippedBuild: 0, promptedInSession: 0))
        XCTAssertFalse(InkordHubManager.shouldAutoPromptUpdate(remoteBuild: 560, currentBuild: 551, skippedBuild: 560, promptedInSession: 0))
        XCTAssertFalse(InkordHubManager.shouldAutoPromptUpdate(remoteBuild: 560, currentBuild: 551, skippedBuild: 0, promptedInSession: 560))
    }

    func testAgentQuotaBalanceParsing() {
        let dsJson = #"{"is_available":true,"balance_infos":[{"currency":"CNY","total_balance":"42.18","granted_balance":"2.00","topped_up_balance":"40.18"}]}"#
        let ds = AgentQuotaParser.parseDeepSeekBalance(Data(dsJson.utf8), providerLabel: "DeepSeek", timeLabel: "15:05")
        XCTAssertEqual(ds?.hasBalance, true)
        XCTAssertEqual(ds?.currencySymbol, "¥")
        XCTAssertEqual(ds?.shortPillLabel(todayTokens: 0, hasKey: true), "¥42.18")
        XCTAssertEqual(ds?.isLow, false)

        let dsLowJson = #"{"is_available":true,"balance_infos":[{"currency":"CNY","total_balance":"3.50","granted_balance":"0.00","topped_up_balance":"3.50"}]}"#
        let dsLow = AgentQuotaParser.parseDeepSeekBalance(Data(dsLowJson.utf8), providerLabel: "DeepSeek", timeLabel: "15:05")
        XCTAssertEqual(dsLow?.isLow, true)

        let orJson = #"{"data":{"total_credits":20.0,"total_usage":4.35}}"#
        let orSnap = AgentQuotaParser.parseOpenRouterCredits(Data(orJson.utf8), providerLabel: "OpenRouter", timeLabel: "15:05")
        XCTAssertEqual(orSnap?.hasBalance, true)
        XCTAssertEqual(orSnap?.shortPillLabel(todayTokens: 0, hasKey: true), "$15.65")

        let fallback = AgentQuotaSnapshot(hasBalance: false, detailLine: "fallback")
        XCTAssertEqual(fallback.shortPillLabel(todayTokens: 12400, hasKey: true), "今日 12.4k")
        XCTAssertEqual(fallback.shortPillLabel(todayTokens: 0, hasKey: false), "未配Key")
    }

    @MainActor
    func testCalendarScheduleImportAndDedup() {
        let srcName = "2027示例行事历"
        let sampleMarks: [PCCalendarMark] = [
            CalendarScheduleImporter.makeMark(date: "2027-01-01", title: "元旦节", kind: "holiday", badge: "休", note: "法定休假", source: srcName),
            CalendarScheduleImporter.makeMark(date: "2027-01-02", title: "元旦周休日", kind: "off", badge: "休", note: "连休", source: srcName),
            CalendarScheduleImporter.makeMark(date: "2027-01-09", title: "调班正常上班", kind: "workday", badge: "班", note: "调班", source: srcName),
            CalendarScheduleImporter.makeMark(date: "2027-02-06", title: "春节", kind: "holiday", badge: "休", note: "法定休假", source: srcName),
            CalendarScheduleImporter.makeMark(date: "2027-02-11", title: "初六调休", kind: "off", badge: "休", note: "调休", source: srcName),
            CalendarScheduleImporter.makeMark(date: "2027-02-15", title: "初十开工上班", kind: "event", badge: "工", note: "节后开工", source: srcName)
        ].compactMap { $0 }
        XCTAssertEqual(sampleMarks.count, 6)
        XCTAssertEqual(sampleMarks.filter { $0.kind == "holiday" }.count, 2)
        XCTAssertEqual(sampleMarks.filter { $0.kind == "off" }.count, 2)
        XCTAssertEqual(sampleMarks.filter { $0.kind == "workday" }.count, 1)
        XCTAssertEqual(sampleMarks.filter { $0.kind == "event" }.count, 1)

        // JSON round-trip
        let jsonStr = CalendarScheduleImporter.exportJSON(marks: sampleMarks, source: srcName)
        let reparsed = CalendarScheduleImporter.parse(text: jsonStr, fileExtension: "json")
        XCTAssertEqual(reparsed.count, 6)

        // CSV parsing
        let csv = "日期,标题,类型,角标,说明\n2027/05/08,调班正常上班,workday,班,与5/5调休\n2027-06-09,端午节,holiday,休,法定休假"
        let csvParsed = CalendarScheduleImporter.parse(text: csv, fileExtension: "csv", defaultSource: "测试CSV")
        XCTAssertEqual(csvParsed.count, 2)
        XCTAssertEqual(csvParsed[0].date, "2027-05-08")
        XCTAssertEqual(csvParsed[0].effectiveBadge, "班")

        // ICS parsing
        let ics = "BEGIN:VCALENDAR\r\nX-WR-CALNAME:测试日历\r\nBEGIN:VEVENT\r\nDTSTART;VALUE=DATE:20270215\r\nSUMMARY:初十开工上班\r\nDESCRIPTION:春节后开工\r\nEND:VEVENT\r\nEND:VCALENDAR"
        let icsParsed = CalendarScheduleImporter.parse(text: ics, fileExtension: "ics")
        XCTAssertEqual(icsParsed.count, 1)
        XCTAssertEqual(icsParsed[0].date, "2027-02-15")
        XCTAssertEqual(icsParsed[0].effectiveBadge, "工")

        // Engine dedup & replaceSource
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("inkord-cal-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let engine = InkordEngine(wikiStore: LocalWikiStore(directory: tempDir))
        let r1 = engine.importCalendarMarks(sampleMarks, replaceSource: srcName)
        XCTAssertEqual(r1.added, 6)
        let r2 = engine.importCalendarMarks(sampleMarks, replaceSource: nil)
        XCTAssertEqual(r2.added, 0)
        XCTAssertEqual(r2.updated, 6)
        XCTAssertEqual(engine.snapshot.resolvedCalendarMarks.count, 6)
    }

    func testPixelStudioZoneMappingAndPrivacyCoarseStatus() {
        XCTAssertEqual(PixelStudioZoneMapper.zone(forToolName: "wiki_search"), "wiki")
        XCTAssertEqual(PixelStudioZoneMapper.zone(forToolName: "ledger_add"), "ledger")
        XCTAssertEqual(PixelStudioZoneMapper.zone(forToolName: "kitchen_upsert_dish"), "kitchen")
        XCTAssertEqual(PixelStudioZoneMapper.zone(forToolName: "calendar_import_batch"), "reminders")
        XCTAssertEqual(PixelStudioZoneMapper.zone(forToolName: "web_search"), "mcp")
        XCTAssertEqual(PixelStudioZoneMapper.zone(forToolName: "unknown_tool"), "ai")

        XCTAssertEqual(PixelStudioZoneMapper.coarseStatus(forZone: "wiki"), "正在看书学习")
        XCTAssertEqual(PixelStudioZoneMapper.coarseStatus(forZone: "ledger"), "正在算账整理")
        XCTAssertEqual(PixelStudioZoneMapper.coarseStatus(forZone: "kitchen"), "正在小厨房忙活")
        XCTAssertEqual(PixelStudioZoneMapper.coarseStatus(forZone: "lounge"), "休息喝咖啡中")

        let bundled = Bundle.main.url(forResource: "InkordPixelStudio", withExtension: "html")
        XCTAssertNotNil(bundled, "InkordPixelStudio.html must be bundled in InkordApp")
    }

    @MainActor
    func testSingleStreamChronologicalMergePreservesAllMessagesAndDividers() {
        let older = AgentConversation(
            id: "c_old",
            title: "芯片功耗",
            messages: [
                AgentChatMessage(id: "m1", role: "user", text: "查 ESP32 功耗", toolTraces: [], createdAt: 1000),
                AgentChatMessage(id: "m2", role: "assistant", text: "深度睡眠约 10uA", toolTraces: [], createdAt: 1010)
            ],
            createdAt: 1000,
            updatedAt: 1010,
            compactedSummary: "讨论了 ESP32 休眠功耗参数"
        )
        let newer = AgentConversation(
            id: "c_new",
            title: "晚餐计划",
            messages: [
                AgentChatMessage(id: "m3", role: "user", text: "今晚吃什么", toolTraces: [], createdAt: 2000),
                AgentChatMessage(id: "m4", role: "assistant", text: "可以做红三剁", toolTraces: [], createdAt: 2010)
            ],
            createdAt: 2000,
            updatedAt: 2010
        )

        let res = InkordAgentController.mergeConversationsIntoSingleStream([newer, older])
        XCTAssertEqual(res.conversation.id, "main_stream")
        // 2 old + 1 divider + 2 new = 5 messages in chronological order
        XCTAssertEqual(res.conversation.messages.count, 5)
        XCTAssertEqual(res.conversation.messages[0].id, "m1")
        XCTAssertEqual(res.conversation.messages[1].id, "m2")
        XCTAssertTrue(res.conversation.messages[2].isTopicDivider)
        XCTAssertTrue(res.conversation.messages[2].text.contains("晚餐计划"))
        XCTAssertEqual(res.conversation.messages[3].id, "m3")
        XCTAssertEqual(res.conversation.messages[4].id, "m4")
        XCTAssertEqual(res.archivedSummaries.count, 1)
        XCTAssertEqual(res.archivedSummaries[0].topic, "芯片功耗")
    }

    @MainActor
    func testMemoryConflictReplacementAndDynamicRecallScoring() {
        let store = AgentMemoryStore.shared
        let before = store.items
        defer {
            store.items = before
        }
        store.items = []
        _ = store.upsert(category: "偏好", content: "每天早上喝美式咖啡", source: "auto")
        _ = store.upsert(category: "规则", content: "查芯片手册必须先给结论", pinned: true, source: "manual")
        _ = store.upsert(category: "偏好", content: "最近改喝无糖乌龙茶", source: "auto", replaces: "美式咖啡")

        XCTAssertFalse(store.items.contains(where: { $0.content.contains("美式咖啡") }))
        XCTAssertTrue(store.items.contains(where: { $0.content.contains("乌龙茶") }))
        let block = store.promptInjectionBlock(forQuery: "帮我查一下乌龙茶价格")
        XCTAssertTrue(block.contains("查芯片手册必须先给结论"))
        XCTAssertTrue(block.contains("乌龙茶"))

        let epStore = AgentEpisodeStore.shared
        let beforeEps = epStore.episodes
        defer {
            epStore.episodes = beforeEps
        }
        epStore.episodes = []
        epStore.add(AgentEpisodeCard(day: "2027-01-02", topic: "ESP32功耗对比", summary: "对比了深度睡眠电流与唤醒时间", decisions: ["优先低功耗方案"]))
        let recalled = epStore.recall(query: "之前查的功耗对比结论", limit: 3)
        XCTAssertEqual(recalled.count, 1)
        XCTAssertEqual(recalled[0].topic, "ESP32功耗对比")
    }
}
