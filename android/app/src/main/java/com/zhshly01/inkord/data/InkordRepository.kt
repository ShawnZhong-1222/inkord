package com.zhshly01.inkord

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.provider.OpenableColumns
import android.util.Base64
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.UUID
import java.util.zip.ZipInputStream
import kotlin.math.min
import kotlin.math.roundToInt

// MARK: - Unified Local-First State Repository

class InkordRepository(val appContext: Context) {
    private val prefs = appContext.getSharedPreferences("inkord_v5_prefs", Context.MODE_PRIVATE)
    private val vaultFile = File(appContext.filesDir, "inkord-v5-vault.json")
    private val atomicVault = android.util.AtomicFile(vaultFile)
    var vaultHealthy = true
        private set
    private var kitchenInitialized = false
    val wikiFilesDir: File = File(appContext.filesDir, "wiki_files").apply { mkdirs() }

    // Navigation & Global Sheets
    var studioPanel by mutableStateOf<InkTab?>(null)
        private set
    val studioVisitedPanels = mutableStateListOf<InkTab>()
    var studioRequest by mutableStateOf<StudioRoomRequest?>(null)
        private set
    var studioChatContext by mutableStateOf<StudioChatContext?>(null)
    var pendingStudioEcho by mutableStateOf<StudioActionEcho?>(null)
        private set
    private var studioRequestSequence = 0L
    var todaySubTab by mutableStateOf(0) // 0=概览, 1=提醒事项, 2=日历
    var showAccountCenter by mutableStateOf(false)
    var showGlobalSettings by mutableStateOf(false)
    var showFamilyReminderCenter by mutableStateOf(false)
    var familyReminderDraft by mutableStateOf<DirectFamilyReminderDraft?>(null)
    val directFamilyReminderRows = mutableStateListOf<DirectFamilyReminder>()
    var directFamilyReminderContext by mutableStateOf("")
    var directFamilyReminderHasMore by mutableStateOf(false)
    var directFamilyReminderError by mutableStateOf("")
    var directReminderLoadGeneration = 0
    val visibleDirectFamilyReminders: List<DirectFamilyReminder> get() {
        val key = (hubUser?.id ?: "") + ":" + (activeFamily?.id ?: "")
        return if (isLoggedIn && activeFamily != null && directFamilyReminderContext == key) directFamilyReminderRows.toList() else emptyList()
    }
    var toastText by mutableStateOf<String?>(null)

    fun openStudioPanel(panel: InkTab, section: String? = null) {
        if (!studioVisitedPanels.contains(panel)) studioVisitedPanels.add(panel)
        if (panel == InkTab.TODAY) {
            when (section) {
                "overview" -> todaySubTab = 0
                "reminders" -> todaySubTab = 1
                "calendar" -> todaySubTab = 2
                else -> Unit
            }
        }
        val allowed = when (panel) {
            InkTab.TODAY -> setOf("add")
            InkTab.LEDGER -> setOf("list", "stats", "assets", "add")
            InkTab.WIKI -> setOf("new")
            InkTab.KITCHEN -> setOf("menu", "orders", "wishes")
            InkTab.AI -> emptySet()
        }
        studioRequest = if (section != null && section in allowed) {
            StudioRoomRequest(panel, section, ++studioRequestSequence)
        } else null
        studioPanel = panel
    }

    fun consumeStudioSection(panel: InkTab): String? {
        val request = studioRequest ?: return null
        if (studioPanel != panel || request.panel != panel) return null
        studioRequest = null
        return request.section
    }

    fun closeStudioPanel() {
        studioPanel = null
        studioRequest = null
    }

    fun recordStudioEcho(zone: String, label: String) {
        val echo = StudioActionEcho(zone = zone, label = label)
        if (studioPanel == null) {
            AndroidPixelStudioBus.emit(JSONObject().put("type", "user_action_echo").put("zone", zone).put("label", label))
        } else {
            pendingStudioEcho = echo
        }
    }

    fun consumePendingStudioEcho(): StudioActionEcho? {
        val echo = pendingStudioEcho ?: return null
        pendingStudioEcho = null
        return echo
    }

    fun askXiaomoFromRoom(panel: InkTab) {
        val today = InkFmt.todayString()
        when (panel) {
            InkTab.LEDGER -> {
                val monthExp = entries.filter { it.kind == "expense" && it.day.startsWith("$selectedMonth-") }.sumOf { it.amountCents }
                studioChatContext = StudioChatContext(
                    room = InkTab.LEDGER,
                    badgeTitle = "来自记账 · $selectedMonth",
                    contextPrompt = "用户当前正在查看记账（月份 $selectedMonth，本月支出 ¥${InkFmt.yuan(monthExp)}）。",
                    quickPrompts = listOf("分析本月支出结构", "帮我记一笔开销", "检查本月预算剩余")
                )
            }
            InkTab.KITCHEN -> {
                val todayMeals = kitchenOrders.filter { it.day == today }.flatMap { it.items.map { i -> i.name } }.take(4).joinToString("、")
                val mealNote = if (todayMeals.isBlank()) "今日尚未点单" else "今日已点：$todayMeals"
                studioChatContext = StudioChatContext(
                    room = InkTab.KITCHEN,
                    badgeTitle = "来自小厨房 · ${kitchenDishes.size}道菜",
                    contextPrompt = "用户当前正在浏览小厨房（共 ${kitchenDishes.size} 道菜，$mealNote）。",
                    quickPrompts = listOf("推荐今晚吃什么", "按今日菜品生成买菜清单", "帮我新增一道家常菜谱")
                )
            }
            InkTab.WIKI -> {
                val latestTitle = wikiDocs.firstOrNull()?.title.orEmpty()
                val noteDesc = if (latestTitle.isBlank()) "共 ${wikiDocs.size} 份文档" else "共 ${wikiDocs.size} 份文档，最近：$latestTitle"
                studioChatContext = StudioChatContext(
                    room = InkTab.WIKI,
                    badgeTitle = "来自知识库 · ${wikiDocs.size}篇",
                    contextPrompt = "用户当前正在查看本地知识库（$noteDesc）。",
                    quickPrompts = listOf("总结我最近的一篇笔记", "在知识库里帮我查资料", "帮我新建一篇整理笔记")
                )
            }
            InkTab.TODAY -> {
                val todayOpen = reminders.count { !it.done && it.dueDate.isNotBlank() && it.dueDate <= today }
                val unreadFam = visibleDirectFamilyReminders.count { !it.done && it.recipientId == hubUser?.id }
                studioChatContext = StudioChatContext(
                    room = InkTab.TODAY,
                    badgeTitle = "来自今天 · ${todayOpen}提醒",
                    contextPrompt = "用户当前正在查看今天日程（今日未完提醒 $todayOpen 项，未完成家庭提醒 $unreadFam 条）。",
                    quickPrompts = listOf("梳理今天待办优先级", "帮我新增一条提醒", "给家人发一条提醒")
                )
            }
            InkTab.AI -> Unit
        }
        studioPanel = null
        studioRequest = null
    }

    // Ledger
    var selectedMonth by mutableStateOf(InkFmt.monthString())
    var activeBookId by mutableStateOf("default")
    val books = mutableStateListOf<LedgerBook>()
    val accounts = mutableStateListOf<LedgerAccount>()
    val entries = mutableStateListOf<LedgerEntry>()

    // Today & Reminders
    val planner = mutableStateListOf<PlannerItem>()
    val reminders = mutableStateListOf<ReminderItem>()
    val calendarMarks = mutableStateListOf<CalendarMark>()

    // Wiki
    val wikiDocs = mutableStateListOf<WikiDoc>()
    val customFolders = mutableStateListOf<String>()

    // Local Kitchen
    val kitchenDishes = mutableStateListOf<KitchenDish>()
    val kitchenOrders = mutableStateListOf<KitchenOrder>()
    val kitchenWishes = mutableStateListOf<KitchenWish>()
    val deletedDishIds = mutableStateListOf<String>()
    val deletedOrderIds = mutableStateListOf<String>()
    val deletedWishIds = mutableStateListOf<String>()
    val deletedSharedEntryIds = mutableStateListOf<String>()

    // AI Agent
    var aiProvider by mutableStateOf(AiProviderMode.fromId(prefs.getString("ai_provider", "deepseek_direct") ?: "deepseek_direct"))
    var aiModel by mutableStateOf(prefs.getString("ai_model", "deepseek-chat") ?: "deepseek-chat")
    var aiCustomUrl by mutableStateOf(prefs.getString("ai_custom_url", "https://openrouter.ai/api/v1/chat/completions") ?: "https://openrouter.ai/api/v1/chat/completions")
    var aiApiKey by mutableStateOf(prefs.getString("ai_api_key", "") ?: "")
    var defaultThinkingLevel by mutableStateOf(ThinkingLevel.parse(prefs.getString("ai_default_thinking", "medium") ?: "medium") ?: ThinkingLevel.MEDIUM)
    var showThinkingCard by mutableStateOf(prefs.getBoolean("ai_show_thinking", true))
    var customSkillPrompt by mutableStateOf(prefs.getString("ai_custom_skill", "") ?: "")
    val conversations = mutableStateListOf<AiConversation>()
    val memories = mutableStateListOf<AgentMemoryItem>()
    val episodes = mutableStateListOf<AgentEpisodeCard>()
    var activeConvId by mutableStateOf("main_stream")
    var aiRunning by mutableStateOf(false)
    var aiStatus by mutableStateOf("")
    var latestAttachedImageB64 by mutableStateOf<String?>(null)
    var aiQuotaState by mutableStateOf(AndroidAiQuotaState())
    var aiQuotaLoading by mutableStateOf(false)
    var todayAiPromptTokens by mutableStateOf(if (prefs.getString("ai_quota_day", "") == InkFmt.todayString()) prefs.getInt("ai_quota_prompt", 0) else 0)
    var todayAiCompletionTokens by mutableStateOf(if (prefs.getString("ai_quota_day", "") == InkFmt.todayString()) prefs.getInt("ai_quota_completion", 0) else 0)
    var todayAiRequests by mutableStateOf(if (prefs.getString("ai_quota_day", "") == InkFmt.todayString()) prefs.getInt("ai_quota_reqs", 0) else 0)
    val todayAiTotalTokens: Int get() = todayAiPromptTokens + todayAiCompletionTokens

    fun recordAiTokenUsage(prompt: Int, completion: Int) {
        val today = InkFmt.todayString()
        if (prefs.getString("ai_quota_day", "") != today) {
            todayAiPromptTokens = 0
            todayAiCompletionTokens = 0
            todayAiRequests = 0
        }
        if (prompt > 0) todayAiPromptTokens += prompt
        if (completion > 0) todayAiCompletionTokens += completion
        todayAiRequests += 1
        prefs.edit()
            .putString("ai_quota_day", today)
            .putInt("ai_quota_prompt", todayAiPromptTokens)
            .putInt("ai_quota_completion", todayAiCompletionTokens)
            .putInt("ai_quota_reqs", todayAiRequests)
            .apply()
    }

    // Appearance & Theme (Synced to App + Home Screen Widget)
    var appearanceMode by mutableStateOf(AndroidAppearanceMode.fromKey(prefs.getString("appearance_mode", "system") ?: "system"))
    var themeStyle by mutableStateOf(AndroidThemeStyle.fromKey(prefs.getString("theme_style", "ink") ?: "ink"))
    var studioTimeMode by mutableStateOf(prefs.getString("studio_time_mode", "auto") ?: "auto")
    var userAvatarId by mutableStateOf(prefs.getString("user_avatar_id", "ink_cat") ?: "ink_cat")

    // Scheduled Auto Cloud Sync
    var autoCloudSyncEnabled by mutableStateOf(prefs.getBoolean("hub_auto_sync_enabled", false))
    var autoCloudSyncMode by mutableStateOf(prefs.getString("hub_auto_sync_mode", "daily") ?: "daily")
    var autoCloudSyncHour by mutableStateOf(prefs.getInt("hub_auto_sync_hour", 22))
    var autoCloudSyncMinute by mutableStateOf(prefs.getInt("hub_auto_sync_minute", 0))
    var autoCloudSyncIntervalHours by mutableStateOf(prefs.getInt("hub_auto_sync_interval_h", 12))
    var lastAutoSyncMs by mutableStateOf(prefs.getLong("hub_last_auto_sync_ms", 0L))

    // Hub v5 Account & Family Sync
    var hubServerUrl by mutableStateOf(prefs.getString("hub_url", InkordConfig.BASE_URL) ?: InkordConfig.BASE_URL)
    var hubToken by mutableStateOf(prefs.getString("hub_token", "") ?: "")
    var hubUser by mutableStateOf<HubUser?>(null)
    val hubFamilies = mutableStateListOf<HubFamily>()
    var activeFamilyId by mutableStateOf(prefs.getString("hub_family_id", "") ?: "")
    val sharedBookIds = mutableStateListOf<String>()
    var familyKitchenSync by mutableStateOf(prefs.getBoolean("hub_family_kitchen", true))
    val ownerInvites = mutableStateListOf<HubInvite>()
    var hubBusy by mutableStateOf(false)
    var isRealtimeConnected by mutableStateOf(false)
    var hubError by mutableStateOf<String?>(null)
    var familyAiConfig by mutableStateOf(FamilyAiConfigState())
    var mcpTokenConfigured by mutableStateOf(false)
    var mcpTokenPrefix by mutableStateOf("")
    var lastSyncLabel by mutableStateOf("")

    // Server Direct App Release Self-Update
    var latestAndroidRelease by mutableStateOf<HubReleaseInfo?>(null)
    var showUpdatePrompt by mutableStateOf(false)
    var skippedUpdateBuild by mutableStateOf(prefs.getInt("hub_skipped_update_build", 0))
    var promptedUpdateBuildInSession by mutableStateOf(0)
    var updateChecking by mutableStateOf(false)
    var updateDownloading by mutableStateOf(false)
    var updateProgress by mutableStateOf(0f)
    var updateStatusMsg by mutableStateOf("")

    fun skipUpdateBuild(build: Int) {
        skippedUpdateBuild = build
        prefs.edit().putInt("hub_skipped_update_build", build).apply()
        showUpdatePrompt = false
    }

    val isLoggedIn: Boolean get() = hubToken.isNotBlank() && hubUser != null
    val activeFamily: HubFamily? get() = hubFamilies.firstOrNull { it.id == activeFamilyId } ?: hubFamilies.firstOrNull()

    fun currentAppVersionName(): String = runCatching {
        appContext.packageManager.getPackageInfo(appContext.packageName, 0).versionName ?: "5.7.0"
    }.getOrDefault("5.7.0")

    fun currentAppVersionCode(): Int = runCatching {
        appContext.packageManager.getPackageInfo(appContext.packageName, 0).longVersionCode.toInt()
    }.getOrDefault(570)

    val hasAvailableAppUpdate: Boolean
        get() = (latestAndroidRelease?.build ?: 0) > currentAppVersionCode()
    val activeConversation: AiConversation
        get() = conversations.firstOrNull { it.id == activeConvId }
            ?: conversations.firstOrNull()
            ?: AiConversation(title = "新对话", thinkingLevel = defaultThinkingLevel)

    companion object {
        // Matches iOS iCost 11 Parent Expense Categories + Subcategories 1:1
        val expenseCategoryTree: LinkedHashMap<String, List<String>> = linkedMapOf(
            "餐饮" to listOf("三餐", "水果", "饮料", "零食", "蔬菜"),
            "交通" to listOf("电动车充电", "打车", "地铁", "公交", "飞机", "火车", "共享单车"),
            "生活" to listOf("猫", "鱼", "数码", "护肤", "日杂", "衣服", "家居", "小荷包"),
            "住房" to listOf("房租", "水电燃气费", "维修", "物业费", "中介费"),
            "娱乐" to listOf("游戏", "手办盲盒", "会员服务", "演出"),
            "通讯" to listOf("话费"),
            "医疗" to listOf("药品", "体检", "门诊", "住院", "疫苗", "保险"),
            "办公" to listOf("DeepSeek", "ChatGPT"),
            "人情" to listOf("家人", "礼金", "礼物"),
            "旅行" to emptyList(),
            "其他" to emptyList()
        )
        val expenseCategories: List<String> = expenseCategoryTree.keys.toList()
        val incomeCategories = listOf("工资", "奖金", "福利", "公积金", "红包", "退税", "意外收入", "其他")
        val kitchenCategories = listOf("家常菜", "荤菜", "素菜", "汤羹", "主食", "甜品饮品", "夜宵")
        val mealSlots = listOf("早餐", "午餐", "晚餐", "夜宵")
    }

    init {
        AndroidSkillStore.init(appContext)
        AndroidModelProfileStore.init(appContext)
        AndroidMCPClientManager.init(appContext)
        loadAll()
    }

    fun showToast(msg: String) {
        toastText = msg
    }

    fun compressUriToBase64(uri: Uri, maxSide: Int = 360, quality: Int = 68): String? {
        return runCatching {
            val bytes = appContext.contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: return null
            val raw = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: return null
            val scale = min(1f, maxSide.toFloat() / maxOf(raw.width, raw.height).toFloat())
            val w = maxOf(1, (raw.width * scale).roundToInt())
            val h = maxOf(1, (raw.height * scale).roundToInt())
            val bmp = if (scale < 1f) Bitmap.createScaledBitmap(raw, w, h, true) else raw
            val out = ByteArrayOutputStream()
            bmp.compress(Bitmap.CompressFormat.JPEG, quality, out)
            Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP)
        }.getOrNull()
    }

    fun importWikiUri(uri: Uri, targetFolder: String = "文档资料"): WikiDoc? {
        return runCatching {
            var fileName = "导入文档"
            appContext.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) fileName = c.getString(0) ?: fileName
            }
            val dotIdx = fileName.lastIndexOf('.')
            val ext = if (dotIdx > 0) fileName.substring(dotIdx + 1).lowercase(Locale.US) else "txt"
            val title = if (dotIdx > 0) fileName.substring(0, dotIdx) else fileName
            val id = "w_${UUID.randomUUID().toString().take(10)}"
            val storedName = "${id}.${ext}"
            val dest = File(wikiFilesDir, storedName)
            appContext.contentResolver.openInputStream(uri)?.use { inp ->
                dest.outputStream().use { out -> inp.copyTo(out) }
            }
            val extracted = dest.inputStream().use { AndroidOfficeExtractor.extractFromStream(it, ext) }
            val badge = when (ext) {
                "md", "markdown" -> "MD"
                "pdf" -> "PDF"
                "docx", "doc" -> "WORD"
                "xlsx", "xls" -> "EXCEL"
                "pptx", "ppt" -> "PPT"
                else -> ext.uppercase(Locale.US)
            }
            val doc = WikiDoc(
                id = id,
                title = title,
                folder = targetFolder,
                tags = listOf(badge),
                format = badge,
                content = extracted,
                localFileName = storedName,
                fileSize = dest.length(),
                pinned = false,
                updatedAt = System.currentTimeMillis()
            )
            wikiDocs.add(0, doc)
            persist()
            doc
        }.getOrNull()
    }

    fun saveAiPrefs() {
        prefs.edit()
            .putString("ai_provider", aiProvider.id)
            .putString("ai_model", aiModel)
            .putString("ai_custom_url", aiCustomUrl)
            .putString("ai_api_key", aiApiKey.trim())
            .putString("ai_default_thinking", defaultThinkingLevel.wireKey)
            .putBoolean("ai_show_thinking", showThinkingCard)
            .putString("ai_custom_skill", customSkillPrompt)
            .apply()
    }

    fun saveAppearancePrefs() {
        prefs.edit()
            .putString("appearance_mode", appearanceMode.key)
            .putString("theme_style", themeStyle.key)
            .putString("studio_time_mode", studioTimeMode)
            .putString("user_avatar_id", userAvatarId)
            .apply()
        runCatching { InkordWidgetProvider.updateAll(appContext) }
        runCatching { InkordCalendarWidgetProvider.updateAll(appContext) }
        runCatching { InkordLedgerWidgetProvider.updateAll(appContext) }
        runCatching { InkordRemindersWidgetProvider.updateAll(appContext) }
    }

    fun saveImageToWiki(imageBytes: ByteArray, title: String, folder: String = "图片资料", tags: List<String> = listOf("JPG", "图片"), note: String = ""): WikiDoc? {
        val jpg = AndroidImageProcessor.compressForWikiBytes(imageBytes) ?: return null
        val cleanTitle = title.trim().ifBlank { "图片_${InkFmt.todayString()}" }
        val cleanFolder = folder.trim().ifBlank { "图片资料" }
        val id = "w_${UUID.randomUUID().toString().take(10)}"
        val storedName = "$id.jpg"
        val dest = File(wikiFilesDir, storedName)
        runCatching { dest.writeBytes(jpg) }.getOrNull() ?: return null
        val doc = WikiDoc(
            id = id,
            title = cleanTitle,
            folder = cleanFolder,
            tags = tags.ifEmpty { listOf("JPG", "图片") },
            format = "JPG",
            content = note.trim(),
            localFileName = storedName,
            fileSize = dest.length(),
            pinned = false,
            updatedAt = System.currentTimeMillis()
        )
        wikiDocs.add(0, doc)
        persist()
        recordStudioEcho("wiki", "📝 保存：${cleanTitle.take(8)}")
        return doc
    }

    fun saveHubPrefs() {
        prefs.edit()
            .putString("hub_url", hubServerUrl.trim())
            .putString("hub_token", hubToken)
            .putString("hub_family_id", activeFamilyId)
            .putBoolean("hub_family_kitchen", familyKitchenSync)
            .putStringSet("hub_shared_books", sharedBookIds.toSet())
            .putBoolean("hub_auto_sync_enabled", autoCloudSyncEnabled)
            .putString("hub_auto_sync_mode", autoCloudSyncMode)
            .putInt("hub_auto_sync_hour", autoCloudSyncHour)
            .putInt("hub_auto_sync_minute", autoCloudSyncMinute)
            .putInt("hub_auto_sync_interval_h", autoCloudSyncIntervalHours)
            .putLong("hub_last_auto_sync_ms", lastAutoSyncMs)
            .apply()
        hubUser?.let { u ->
            prefs.edit().putString("hub_user_json", JSONObject().apply {
                put("id", u.id); put("username", u.username); put("displayName", u.displayName)
                put("email", u.email); put("role", u.role)
            }.toString()).apply()
        } ?: prefs.edit().remove("hub_user_json").apply()
    }

    fun loadAll() {
        prefs.getStringSet("hub_shared_books", emptySet())?.let {
            sharedBookIds.clear(); sharedBookIds.addAll(it)
        }
        prefs.getString("hub_user_json", null)?.let { raw ->
            runCatching {
                val o = JSONObject(raw)
                if (hubToken.isNotBlank()) {
                    hubUser = HubUser(o.getString("id"), o.getString("username"), o.optString("displayName", ""), o.optString("email", ""), o.optString("role", "member"))
                }
            }
        }

        if (vaultFile.exists() || File(vaultFile.path + ".bak").exists()) {
            runCatching {
                val root = JSONObject(atomicVault.readFully().toString(Charsets.UTF_8))
                books.clear()
                root.optJSONArray("books")?.let { arr ->
                    for (i in 0 until arr.length()) {
                        val b = arr.getJSONObject(i)
                        books.add(LedgerBook(b.getString("id"), b.getString("name"), b.optInt("budgetCents", 0), b.optBoolean("isDefault", false)))
                    }
                }
                accounts.clear()
                root.optJSONArray("accounts")?.let { arr ->
                    for (i in 0 until arr.length()) {
                        val a = arr.getJSONObject(i)
                        accounts.add(LedgerAccount(a.getString("id"), a.getString("name"), a.optString("kind", "asset"), a.optInt("balanceCents", 0), a.optBoolean("excludeAssets", false)))
                    }
                }
                entries.clear()
                root.optJSONArray("entries")?.let { arr ->
                    for (i in 0 until arr.length()) entries.add(LedgerEntry.fromJson(arr.getJSONObject(i)))
                }
                planner.clear()
                root.optJSONArray("planner")?.let { arr ->
                    for (i in 0 until arr.length()) {
                        val p = arr.getJSONObject(i)
                        planner.add(PlannerItem(p.getString("id"), p.getString("title"), p.optString("day", InkFmt.todayString()), p.optString("kind", "todo"), p.optString("time", ""), p.optBoolean("done", false)))
                    }
                }
                reminders.clear()
                root.optJSONArray("reminders")?.let { arr ->
                    for (i in 0 until arr.length()) {
                        val r = arr.getJSONObject(i)
                        reminders.add(ReminderItem(
                            r.getString("id"), r.getString("title"), r.optString("listName", "提醒事项"),
                            r.optString("dueDate", ""), r.optBoolean("done", false), r.optLong("updatedAt", 0L),
                            r.optInt("repeatEveryDays", 0), r.optString("dueTime", "")
                        ))
                    }
                }
                wikiDocs.clear()
                root.optJSONArray("wikiDocs")?.let { arr ->
                    for (i in 0 until arr.length()) {
                        val w = arr.getJSONObject(i)
                        val tags = mutableListOf<String>()
                        w.optJSONArray("tags")?.let { ta -> for (j in 0 until ta.length()) tags.add(ta.optString(j)) }
                        wikiDocs.add(WikiDoc(
                            w.getString("id"), w.getString("title"), w.optString("folder", "日常"),
                            tags, w.optString("format", "MD"), w.optString("content", ""),
                            w.optString("localFileName", ""), w.optLong("fileSize", 0L),
                            w.optBoolean("pinned", false), w.optLong("updatedAt", 0L)
                        ))
                    }
                }
                customFolders.clear()
                root.optJSONArray("customFolders")?.let { arr ->
                    for (i in 0 until arr.length()) customFolders.add(arr.optString(i))
                }
                kitchenDishes.clear()
                kitchenInitialized = root.has("kitchenDishes")
                root.optJSONArray("deletedDishIds")?.let { arr -> for (i in 0 until arr.length()) deletedDishIds.add(arr.getString(i)) }
                root.optJSONArray("deletedOrderIds")?.let { arr -> for (i in 0 until arr.length()) deletedOrderIds.add(arr.getString(i)) }
                root.optJSONArray("deletedWishIds")?.let { arr -> for (i in 0 until arr.length()) deletedWishIds.add(arr.getString(i)) }
                root.optJSONArray("kitchenDishes")?.let { arr ->
                    for (i in 0 until arr.length()) kitchenDishes.add(KitchenDish.fromJson(arr.getJSONObject(i)))
                }
                kitchenOrders.clear()
                root.optJSONArray("kitchenOrders")?.let { arr ->
                    for (i in 0 until arr.length()) kitchenOrders.add(KitchenOrder.fromJson(arr.getJSONObject(i)))
                }
                kitchenWishes.clear()
                root.optJSONArray("kitchenWishes")?.let { arr ->
                    for (i in 0 until arr.length()) kitchenWishes.add(KitchenWish.fromJson(arr.getJSONObject(i)))
                }
                memories.clear()
                root.optJSONArray("memories")?.let { arr ->
                    for (i in 0 until arr.length()) memories.add(AgentMemoryItem.fromJson(arr.getJSONObject(i)))
                }
                memories.sortWith(compareByDescending<AgentMemoryItem> { it.pinned }.thenByDescending { it.updatedAt })
                episodes.clear()
                root.optJSONArray("episodes")?.let { arr ->
                    for (i in 0 until arr.length()) episodes.add(AgentEpisodeCard.fromJson(arr.getJSONObject(i)))
                }
                episodes.sortByDescending { it.createdAt }
                conversations.clear()
                root.optJSONObject("mainStream")?.let { obj ->
                    conversations.add(AiConversation.fromJson(obj))
                } ?: root.optJSONArray("conversations")?.let { arr ->
                    val legacy = mutableListOf<AiConversation>()
                    for (i in 0 until arr.length()) legacy.add(AiConversation.fromJson(arr.getJSONObject(i)))
                    if (legacy.isNotEmpty()) {
                        val (merged, archived) = mergeLegacyConversations(legacy)
                        conversations.add(merged)
                        archived.forEach { episodes.add(0, it) }
                    }
                }
                calendarMarks.clear()
                root.optJSONArray("calendarMarks")?.let { arr ->
                    for (i in 0 until arr.length()) CalendarMark.fromJson(arr.getJSONObject(i))?.let { calendarMarks.add(it) }
                }
            }.onFailure {
                vaultHealthy = false
                showToast("本地数据读取异常，已保留原文件，不会重建默认食谱")
            }
        }

        if (vaultHealthy) {
            migrateLegacyPlannerToRemindersIfNeeded()
            seedDefaultsIfNeeded()
        }
        if (conversations.isEmpty()) {
            val first = AiConversation(id = "main_stream", title = "小墨主线", thinkingLevel = defaultThinkingLevel)
            conversations.add(first)
            activeConvId = first.id
        } else {
            activeConvId = conversations.first().id
        }
        refreshHomeWidget()
    }

    private fun seedDefaultsIfNeeded() {
        var changed = false
        if (books.isEmpty()) {
            books.add(LedgerBook("default", "日常账本", 300000, true))
            books.add(LedgerBook("book_family", "家庭共享账本", 400000, false))
            changed = true
        }
        if (accounts.isEmpty()) {
            accounts.addAll(listOf(
                LedgerAccount("wechat", "微信", "asset", 0),
                LedgerAccount("alipay", "支付宝", "asset", 0),
                LedgerAccount("bank", "银行卡", "asset", 0),
                LedgerAccount("cash", "现金", "asset", 0),
                LedgerAccount("credit", "信用卡", "credit", 0)
            ))
            changed = true
        }
        if (wikiDocs.isEmpty()) {
            wikiDocs.add(WikiDoc(
                title = "欢迎使用墨序 v5.1（一加 13 版）",
                folder = "使用指南",
                tags = listOf("墨序", "本地优先"),
                content = "# 墨序 v5.1.0\n\n- **100% 本地优先**：记账、提醒、知识库（含 PDF/Word/Excel/PPT）、小厨房全部本机离线运行。\n- **AI 深度思考**：支持 6 档思考强度（关闭/低/中/高/极高/极限）、发图识图、联网搜索与工具联动。\n- **实时家庭共享**：点顶部头像进入「登录中心」，组家庭后共享账本与小厨房 1 秒实时同步。",
                pinned = true
            ))
            changed = true
        }
        if (!kitchenInitialized && kitchenDishes.isEmpty() && deletedDishIds.isEmpty()) {
            kitchenInitialized = true
            val now = 0L
            kitchenDishes.addAll(listOf(
                KitchenDish("seed_dish_1", "番茄炒蛋", "家常菜", "番茄2个、鸡蛋3个、葱花、盐", "先炒蛋盛出，番茄炒出汁再回锅", true, null, now),
                KitchenDish("seed_dish_2", "红烧排骨", "荤菜", "猪肋排500g、冰糖、生抽、姜片", "焯水炒糖色，小火焖40分钟", true, null, now),
                KitchenDish("seed_dish_3", "蒜蓉西兰花", "素菜", "西兰花1颗、大蒜5瓣、蚝油", "焯水1分钟后蒜末爆香快炒", false, null, now),
                KitchenDish("seed_dish_4", "红三剁", "家常菜", "猪肉末、番茄、红美人椒、蒜末", "云南经典下饭菜，酸辣开胃", true, null, now),
                KitchenDish("seed_dish_5", "紫菜蛋花汤", "汤羹", "紫菜、鸡蛋1个、虾皮、香油", "水开淋蛋液，出锅滴香油", false, null, now),
                KitchenDish("seed_dish_6", "扬州蛋炒饭", "主食", "隔夜米饭、鸡蛋、火腿丁、青豆", "大火快炒粒粒分明", false, null, now)
            ))
            changed = true
        }
        if (changed) persist()
    }

    fun persist() {
        val root = JSONObject().apply {
            put("books", JSONArray().apply {
                books.forEach { put(JSONObject().put("id", it.id).put("name", it.name).put("budgetCents", it.budgetCents).put("isDefault", it.isDefault)) }
            })
            put("accounts", JSONArray().apply {
                accounts.forEach { put(JSONObject().put("id", it.id).put("name", it.name).put("kind", it.kind).put("balanceCents", it.balanceCents).put("excludeAssets", it.excludeAssets)) }
            })
            put("entries", JSONArray().apply { entries.forEach { put(it.toJson()) } })
            put("planner", JSONArray().apply {
                planner.forEach { put(JSONObject().put("id", it.id).put("title", it.title).put("day", it.day).put("kind", it.kind).put("time", it.time).put("done", it.done)) }
            })
            put("reminders", JSONArray().apply {
                reminders.forEach { put(JSONObject().put("id", it.id).put("title", it.title).put("listName", it.listName).put("dueDate", it.dueDate).put("done", it.done).put("updatedAt", it.updatedAt).put("repeatEveryDays", it.repeatEveryDays).put("dueTime", it.dueTime)) }
            })
            put("wikiDocs", JSONArray().apply {
                wikiDocs.forEach { w ->
                    put(JSONObject().apply {
                        put("id", w.id); put("title", w.title); put("folder", w.folder)
                        put("tags", JSONArray(w.tags)); put("format", w.format); put("content", w.content)
                        put("localFileName", w.localFileName); put("fileSize", w.fileSize)
                        put("pinned", w.pinned); put("updatedAt", w.updatedAt)
                    })
                }
            })
            put("customFolders", JSONArray(customFolders))
            put("kitchenDishes", JSONArray().apply { kitchenDishes.forEach { put(it.toJson()) } })
            put("deletedDishIds", JSONArray(deletedDishIds.toList()))
            put("deletedOrderIds", JSONArray(deletedOrderIds.toList()))
            put("deletedWishIds", JSONArray(deletedWishIds.toList()))
            put("kitchenOrders", JSONArray().apply { kitchenOrders.forEach { put(it.toJson()) } })
            put("kitchenWishes", JSONArray().apply { kitchenWishes.forEach { put(it.toJson()) } })
            put("memories", JSONArray().apply { memories.forEach { put(it.toJson()) } })
            put("episodes", JSONArray().apply { episodes.take(120).forEach { put(it.toJson()) } })
            conversations.firstOrNull()?.let { put("mainStream", it.toJson()) }
            put("calendarMarks", JSONArray().apply { calendarMarks.forEach { put(it.toJson()) } })
        }
        if (!vaultHealthy) return
        val stream = runCatching { atomicVault.startWrite() }.getOrElse { showToast("本地保存失败，旧数据已保留"); return }
        try {
            stream.write(root.toString().toByteArray(Charsets.UTF_8))
            atomicVault.finishWrite(stream)
        } catch (_: Exception) {
            atomicVault.failWrite(stream)
            showToast("本地保存失败，旧数据已保留")
        }
        refreshHomeWidget()
    }

    fun refreshHomeWidget() {
        val today = InkFmt.todayString()
        val openRems = reminders.filter { !it.done }.sortedWith(
            compareBy<ReminderItem> { it.dueDate.ifBlank { "9999-99-99" } }
                .thenBy { it.dueTime.ifBlank { "99:99" } }
        )
        val todayOpen = openRems.filter { it.isTodayOrOverdue(today) }
        val laterOpen = openRems.filter { !it.isTodayOrOverdue(today) }
        val widgetPool = todayOpen.take(6) + laterOpen.take(6)
        val doneRems = reminders.filter { it.done }
        val todayMeals = kitchenOrders.filter { it.day == today && it.status != "cancelled" }.take(4)
        val parts = today.split("-").mapNotNull { it.toIntOrNull() }
        val markedDays = if (parts.size == 3) AndroidReminderCalendarProjector.markedDays(parts[0], parts[1], reminders).sorted() else emptyList()

        val monthStr = today.take(7)
        val monthExpCents = entries.filter { it.kind == "expense" && it.day.startsWith(monthStr) }.sumOf { it.amountCents }
        val todayExpCents = entries.filter { it.kind == "expense" && it.day == today }.sumOf { it.amountCents }
        val netAssetsCents = accounts.filter { !it.excludeAssets }.sumOf { it.balanceCents }
        val budgetCents = if (activeBookId == "__all__") {
            books.sumOf { it.budgetCents }
        } else {
            books.firstOrNull { it.id == activeBookId }?.budgetCents ?: books.firstOrNull()?.budgetCents ?: 0
        }
        val budgetPct = if (budgetCents > 0) ((monthExpCents * 100.0) / budgetCents).toInt().coerceIn(0, 999) else 0

        val summaryJson = JSONObject().apply {
            put("day", today)
            put("weekday", InkFmt.weekdayShort())
            put("generatedAt", System.currentTimeMillis())
            put("calendarMarkedDays", JSONArray(markedDays))
            put("calendarBadges", JSONArray().apply {
                val monthPrefix = "$monthStr-"
                calendarMarks.filter { it.date.startsWith(monthPrefix) }.forEach { m ->
                    put(JSONObject().put("day", m.date).put("badge", m.effectiveBadge).put("kind", m.kind).put("title", m.title))
                }
            })
            put("ledger", JSONObject().apply {
                put("monthExpenseYuan", InkFmt.yuan(monthExpCents))
                put("todayExpenseYuan", InkFmt.yuan(todayExpCents))
                put("netAssetsYuan", InkFmt.yuan(netAssetsCents))
                put("budgetYuan", InkFmt.yuan(budgetCents))
                put("budgetPercent", budgetPct)
                put("isOverBudget", budgetCents > 0 && monthExpCents > budgetCents)
            })
            put("todos", JSONObject().apply {
                put("openCount", openRems.size)
                put("todayOpenCount", todayOpen.size)
                put("laterOpenCount", laterOpen.size)
                put("doneCount", doneRems.size)
                put("eventCount", todayOpen.count { it.dueTime.isNotBlank() })
                put("items", JSONArray().apply {
                    widgetPool.forEach { r ->
                        val isTd = r.isTodayOrOverdue(today)
                        val isOv = r.isOverdue(today)
                        val datePart = when {
                            isOv -> "逾期 ${if (r.dueDate.length >= 10) r.dueDate.drop(5) else r.dueDate}"
                            isTd -> ""
                            r.dueDate.isBlank() -> "无日期"
                            else -> if (r.dueDate.length >= 10) r.dueDate.drop(5) else r.dueDate
                        }
                        val suffix = listOf(
                            datePart,
                            r.dueTime,
                            if (r.repeatEveryDays > 0) "↻${r.repeatLabel}" else ""
                        ).filter { it.isNotBlank() }.joinToString(" ")
                        put(
                            JSONObject()
                                .put("title", r.title)
                                .put("kind", if (r.repeatEveryDays > 0) "repeat" else "todo")
                                .put("time", suffix)
                                .put("done", false)
                                .put("isToday", isTd)
                                .put("isOverdue", isOv)
                        )
                    }
                })
            })
            put("kitchen", JSONObject().apply {
                put("meals", JSONArray().apply {
                    todayMeals.forEach { m ->
                        put(JSONObject().apply {
                            put("meal", m.meal); put("status", m.statusEnum.label)
                            put("attention", false); put("decide", false)
                            put("dishes", JSONArray().apply { m.items.forEach { d -> put(JSONObject().put("name", d.name).put("qty", d.qty)) } })
                        })
                    }
                })
            })
            put("server", JSONObject().put("ok", isLoggedIn).put("stale", !isLoggedIn).put("alerts", JSONArray()))
        }
        if (InkordStore.save(appContext, summaryJson.toString())) {
            runCatching { InkordWidgetProvider.updateAll(appContext) }
            runCatching { InkordCalendarWidgetProvider.updateAll(appContext) }
            runCatching { InkordLedgerWidgetProvider.updateAll(appContext) }
            runCatching { InkordRemindersWidgetProvider.updateAll(appContext) }
        }
    }

    fun migrateLegacyPlannerToRemindersIfNeeded() {
        if (planner.isEmpty()) return
        val existingIds = reminders.map { it.id }.toSet()
        var migrated = 0
        for (p in planner) {
            val migId = "mig_plan_${p.id}"
            if (existingIds.contains(migId)) continue
            reminders.add(0, ReminderItem(
                id = migId,
                title = p.title,
                listName = "提醒事项",
                dueDate = p.day.ifBlank { InkFmt.todayString() },
                done = p.done,
                updatedAt = System.currentTimeMillis(),
                repeatEveryDays = 0,
                dueTime = p.time
            ))
            migrated++
        }
        planner.clear()
        if (migrated > 0) persist()
    }

    // MARK: - Ledger Actions

    fun addLedgerEntry(
        kind: String,
        amountYuan: Double,
        categoryName: String,
        subcategoryName: String = "",
        accountId: String,
        toAccountId: String = "",
        day: String = InkFmt.todayString(),
        note: String = "",
        bookId: String = if (activeBookId == "__all__") "default" else activeBookId
    ): LedgerEntry? {
        val cents = (amountYuan * 100.0).roundToInt()
        if (cents <= 0) return null
        val author = hubUser?.displayName?.ifBlank { hubUser?.username } ?: ""
        val entry = LedgerEntry(
            day = day, hm = InkFmt.hmString(), kind = kind, amountCents = cents,
            categoryName = categoryName, subcategoryName = subcategoryName,
            accountId = accountId, toAccountId = toAccountId, note = note.trim(), bookId = bookId,
            authorName = author
        )
        entries.add(0, entry)
        applyBalanceDelta(kind, cents, accountId, toAccountId, +1)
        selectedMonth = day.take(7)
        persist()
        recordStudioEcho("ledger", "✓ 记账 ¥${InkFmt.yuan(cents)}")
        return entry
    }

    fun deleteLedgerEntry(id: String) {
        val idx = entries.indexOfFirst { it.id == id }
        if (idx < 0) return
        val old = entries.removeAt(idx)
        applyBalanceDelta(old.kind, old.amountCents, old.accountId, old.toAccountId, -1)
        if (sharedBookIds.contains(old.bookId) && !deletedSharedEntryIds.contains(id)) {
            deletedSharedEntryIds.add(id)
        }
        persist()
    }

    fun upsertAccount(id: String?, name: String, kind: String, balanceYuan: Double, excludeAssets: Boolean) {
        val clean = name.trim()
        if (clean.isEmpty()) return
        val cents = (balanceYuan * 100.0).roundToInt()
        val idx = if (id != null) accounts.indexOfFirst { it.id == id } else -1
        if (idx >= 0) {
            accounts[idx] = accounts[idx].copy(name = clean, kind = kind, balanceCents = cents, excludeAssets = excludeAssets)
        } else {
            accounts.add(LedgerAccount("acct_${UUID.randomUUID().toString().take(8)}", clean, kind, cents, excludeAssets))
        }
        persist()
    }

    private fun applyBalanceDelta(kind: String, cents: Int, acctId: String, toAcctId: String, sign: Int) {
        val delta = cents * sign
        val i = accounts.indexOfFirst { it.id == acctId }
        if (i >= 0) {
            val cur = accounts[i]
            val next = if (kind == "income") cur.balanceCents + delta else cur.balanceCents - delta
            accounts[i] = cur.copy(balanceCents = next)
        }
        if (kind == "transfer" && toAcctId.isNotBlank()) {
            val j = accounts.indexOfFirst { it.id == toAcctId }
            if (j >= 0) accounts[j] = accounts[j].copy(balanceCents = accounts[j].balanceCents + delta)
        }
    }

    fun addBook(name: String, budgetYuan: Double) {
        val clean = name.trim()
        if (clean.isEmpty()) return
        val b = LedgerBook("book_${UUID.randomUUID().toString().take(8)}", clean, (budgetYuan * 100).roundToInt(), false)
        books.add(b)
        activeBookId = b.id
        persist()
    }

    fun updateActiveBookBudget(yuan: Double) {
        val cents = maxOf(0, (yuan * 100.0).roundToInt())
        val targetId = if (activeBookId == "__all__") "default" else activeBookId
        val idx = books.indexOfFirst { it.id == targetId }
        if (idx >= 0) {
            books[idx] = books[idx].copy(budgetCents = cents)
            persist()
        }
    }

    // MARK: - Today & Reminders

    fun addPlanner(title: String, kind: String = "todo", time: String = "") {
        val clean = title.trim()
        if (clean.isEmpty()) return
        planner.add(0, PlannerItem(title = clean, kind = kind, time = time.trim()))
        persist()
    }

    fun togglePlanner(id: String) {
        val i = planner.indexOfFirst { it.id == id }
        if (i >= 0) { planner[i] = planner[i].copy(done = !planner[i].done); persist() }
    }

    fun deletePlanner(id: String) { planner.removeAll { it.id == id }; persist() }

    fun addReminder(title: String, listName: String = "提醒事项", dueDate: String = "", repeatEveryDays: Int = 0, dueTime: String = "") {
        val clean = title.trim()
        if (clean.isEmpty()) return
        val rep = maxOf(0, repeatEveryDays)
        val cleanTime = dueTime.trim()
        val effDue = dueDate.trim().ifBlank { if (rep > 0 || cleanTime.isNotEmpty()) InkFmt.todayString() else "" }
        reminders.add(0, ReminderItem(title = clean, listName = listName.ifBlank { "提醒事项" }, dueDate = effDue, repeatEveryDays = rep, dueTime = cleanTime))
        persist()
        recordStudioEcho("reminders", "✓ 新提醒：${clean.take(8)}")
    }

    fun updateReminder(id: String, title: String, listName: String, dueDate: String, repeatEveryDays: Int, dueTime: String = "") {
        val clean = title.trim()
        if (clean.isEmpty()) return
        val i = reminders.indexOfFirst { it.id == id }
        if (i >= 0) {
            val rep = maxOf(0, repeatEveryDays)
            val cleanTime = dueTime.trim()
            val effDue = dueDate.trim().ifBlank { if (rep > 0 || cleanTime.isNotEmpty()) InkFmt.todayString() else "" }
            reminders[i] = reminders[i].copy(
                title = clean,
                listName = listName.ifBlank { "提醒事项" },
                dueDate = effDue,
                repeatEveryDays = rep,
                dueTime = cleanTime,
                updatedAt = System.currentTimeMillis()
            )
            persist()
        }
    }

    fun addSmartReminder(rawText: String, listName: String = "待取件", dueDate: String = InkFmt.todayString(), smartParseParcel: Boolean = true, repeatEveryDays: Int = 0, dueTime: String = ""): String {
        val clean = rawText.trim()
        if (clean.isEmpty()) return ""
        val parsed = if (smartParseParcel) AndroidParcelSMSParser.parse(clean) else ParcelParseResult(clean.take(80), "", false)
        val finalTitle = parsed.title.ifBlank { clean.take(80) }
        val rep = maxOf(0, repeatEveryDays)
        val cleanTime = dueTime.trim()
        val effDue = dueDate.ifBlank { if (rep > 0 || cleanTime.isNotEmpty()) InkFmt.todayString() else "" }
        reminders.add(0, ReminderItem(title = finalTitle, listName = listName.ifBlank { "待取件" }, dueDate = effDue, repeatEveryDays = rep, dueTime = cleanTime))
        persist()
        return finalTitle
    }

    fun addGroceryItemsToReminders(items: List<String>, listName: String = "采购清单"): Int {
        val existing = reminders.filter { !it.done && it.listName == listName }.map { it.title.trim().lowercase(Locale.US) }.toSet()
        val today = InkFmt.todayString()
        var added = 0
        for (raw in items) {
            val clean = raw.trim()
            if (clean.isNotEmpty() && !existing.contains(clean.lowercase(Locale.US))) {
                reminders.add(0, ReminderItem(title = clean, listName = listName, dueDate = today))
                added++
            }
        }
        if (added > 0) persist()
        return added
    }

    fun upsertMemory(
        category: String = "偏好",
        content: String,
        pinned: Boolean? = null,
        source: String = "tool",
        replaces: String? = null
    ): AgentMemoryItem? {
        val clean = content.trim()
        if (clean.isEmpty()) return null
        val cat = category.trim().ifBlank { "偏好" }
        val rep = replaces?.trim()?.lowercase(Locale.US).orEmpty()
        if (rep.length >= 2) {
            memories.removeAll { it.content.lowercase(Locale.US).contains(rep) && !it.content.equals(clean, ignoreCase = true) }
        }
        val idx = memories.indexOfFirst { it.content.equals(clean, ignoreCase = true) }
        val item = if (idx >= 0) {
            memories[idx].copy(
                category = cat,
                updatedAt = System.currentTimeMillis(),
                pinned = pinned ?: memories[idx].pinned
            ).also { memories[idx] = it }
        } else {
            AgentMemoryItem(category = cat, content = clean, pinned = pinned ?: false, source = source).also { memories.add(0, it) }
        }
        memories.sortWith(compareByDescending<AgentMemoryItem> { it.pinned }.thenByDescending { it.updatedAt })
        while (memories.size > 120) memories.removeAt(memories.lastIndex)
        persist()
        return item
    }

    fun toggleMemoryPin(id: String) {
        val idx = memories.indexOfFirst { it.id == id }
        if (idx >= 0) {
            memories[idx] = memories[idx].copy(pinned = !memories[idx].pinned)
            memories.sortWith(compareByDescending<AgentMemoryItem> { it.pinned }.thenByDescending { it.updatedAt })
            persist()
        }
    }

    fun deleteMemory(id: String) {
        memories.removeAll { it.id == id }
        persist()
    }

    fun deleteMemoryMatching(keyword: String): Int {
        val q = keyword.trim().lowercase(Locale.US)
        if (q.isEmpty()) return 0
        val before = memories.size
        memories.removeAll { it.id == keyword || it.content.lowercase(Locale.US).contains(q) }
        if (memories.size != before) persist()
        return before - memories.size
    }

    fun searchMemories(query: String, limit: Int = 8): List<AgentMemoryItem> {
        val toks = AndroidMemoryScorer.tokens(query)
        if (toks.isEmpty()) return memories.take(limit)
        return memories
            .map { it to AndroidMemoryScorer.score(toks, "${it.category} ${it.content}") }
            .filter { it.second > 0 }
            .sortedWith(compareByDescending<Pair<AgentMemoryItem, Int>> { it.second }.thenByDescending { it.first.updatedAt })
            .take(limit)
            .map { it.first }
    }

    fun memoryPromptBlock(query: String = ""): String {
        if (memories.isEmpty()) return ""
        val coreCats = setOf("规则", "档案")
        val core = memories.filter { it.pinned || it.category in coreCats }.take(10)
        val coreIds = core.map { it.id }.toSet()
        val rest = memories.filter { it.id !in coreIds }
        val toks = AndroidMemoryScorer.tokens(query)
        val dynamicRest = if (toks.isEmpty()) {
            rest.take(12)
        } else {
            val matched = rest.map { it to AndroidMemoryScorer.score(toks, "${it.category} ${it.content}") }
                .filter { it.second > 0 }
                .sortedWith(compareByDescending<Pair<AgentMemoryItem, Int>> { it.second }.thenByDescending { it.first.updatedAt })
                .map { it.first }
            val matchedIds = matched.map { it.id }.toSet()
            (matched + rest.filter { it.id !in matchedIds }).take(12)
        }
        val selected = core + dynamicRest
        return "\n【L3 用户长期记忆档案（共 ${memories.size} 条，已动态注入最相关 ${selected.size} 条）】\n" +
            selected.joinToString("\n") { "- [${it.category}${if (it.pinned) "·置顶" else ""}] ${it.content}" }
    }

    fun addEpisode(card: AgentEpisodeCard) {
        episodes.add(0, card)
        while (episodes.size > 120) episodes.removeAt(episodes.lastIndex)
        persist()
    }

    fun deleteEpisode(id: String) {
        episodes.removeAll { it.id == id }
        persist()
    }

    fun recallEpisodes(query: String, limit: Int = 5): List<AgentEpisodeCard> {
        val toks = AndroidMemoryScorer.tokens(query)
        if (toks.isEmpty()) return episodes.take(limit)
        return episodes
            .map { ep ->
                val hay = "${ep.day} ${ep.topic} ${ep.summary} ${ep.decisions.joinToString(" ")} ${ep.openTodos.joinToString(" ")}"
                ep to AndroidMemoryScorer.score(toks, hay)
            }
            .filter { it.second > 0 }
            .sortedWith(compareByDescending<Pair<AgentEpisodeCard, Int>> { it.second }.thenByDescending { it.first.createdAt })
            .take(limit)
            .map { it.first }
    }

    fun recentEpisodesPromptBlock(limit: Int = 3): String {
        if (episodes.isEmpty()) return ""
        val lines = episodes.take(limit).joinToString("\n") { ep ->
            val dec = if (ep.decisions.isEmpty()) "" else " | 决定：${ep.decisions.take(2).joinToString("；")}"
            "- [${ep.day}] 《${ep.topic}》：${ep.summary.take(120)}$dec"
        }
        return "\n【L2 近期话题纪要（共 ${episodes.size} 篇，如需回忆更早细节请调用 memory_recall）】\n$lines"
    }

    fun updateActiveCompaction(summary: String, beforeCount: Int) {
        val i = conversations.indexOfFirst { it.id == activeConvId }
        if (i >= 0) {
            conversations[i] = conversations[i].copy(compactedSummary = summary, compactedBeforeCount = beforeCount, lastPromptTokens = 0)
            persist()
        }
    }

    fun recordPromptTokens(tokens: Int) {
        if (tokens <= 0) return
        val i = conversations.indexOfFirst { it.id == activeConvId }
        if (i >= 0) conversations[i] = conversations[i].copy(lastPromptTokens = tokens)
    }

    fun toggleReminder(id: String) {
        val i = reminders.indexOfFirst { it.id == id }
        if (i >= 0) {
            val cur = reminders[i]
            if (!cur.done && cur.repeatEveryDays > 0) {
                val nextDue = AndroidRecurrence.nextRecurringDueDate(cur.dueDate, cur.repeatEveryDays)
                reminders[i] = cur.copy(dueDate = nextDue, done = false, updatedAt = System.currentTimeMillis())
                persist()
                showToast("已完成本次，下次循环：$nextDue（${cur.repeatLabel}）")
                recordStudioEcho("reminders", "✓ 完成循环提醒")
            } else {
                reminders[i] = cur.copy(done = !cur.done, updatedAt = System.currentTimeMillis())
                persist()
                recordStudioEcho("reminders", if (!cur.done) "✓ 完成：${cur.title.take(8)}" else "↺ 重开提醒")
            }
        }
    }

    fun deleteReminder(id: String) { reminders.removeAll { it.id == id }; persist() }

    // MARK: - Wiki

    fun upsertWiki(id: String?, title: String, folder: String, tags: List<String>, content: String, format: String = "MD"): WikiDoc {
        val cleanTitle = title.trim().ifBlank { "未命名笔记" }
        val cleanFolder = folder.trim().ifBlank { "日常" }
        val now = System.currentTimeMillis()
        val idx = if (id != null) wikiDocs.indexOfFirst { it.id == id } else -1
        val doc = if (idx >= 0) {
            wikiDocs[idx].copy(title = cleanTitle, folder = cleanFolder, tags = tags, content = content, updatedAt = now).also { wikiDocs[idx] = it }
        } else {
            WikiDoc(title = cleanTitle, folder = cleanFolder, tags = tags, format = format, content = content, updatedAt = now).also { wikiDocs.add(0, it) }
        }
        persist()
        recordStudioEcho("wiki", "📝 保存：${cleanTitle.take(8)}")
        return doc
    }

    fun toggleWikiPin(id: String) {
        val i = wikiDocs.indexOfFirst { it.id == id }
        if (i >= 0) { wikiDocs[i] = wikiDocs[i].copy(pinned = !wikiDocs[i].pinned); persist() }
    }

    fun deleteWiki(id: String) {
        wikiDocs.firstOrNull { it.id == id }?.localFileName?.takeIf { it.isNotBlank() }?.let {
            runCatching { File(wikiFilesDir, it).delete() }
        }
        wikiDocs.removeAll { it.id == id }
        persist()
    }

    // MARK: - Company / Custom Calendar Marks Import & Management

    fun importCalendarMarks(incoming: List<CalendarMark>, replaceSource: String? = null): Triple<Int, Int, Int> {
        val list = calendarMarks.toMutableList()
        if (!replaceSource.isNullOrBlank()) {
            list.removeAll { it.source == replaceSource.trim() }
        }
        var added = 0
        var updated = 0
        val dayStatusKinds = setOf("holiday", "off", "workday")
        for (item in incoming) {
            val idx = list.indexOfFirst { existing ->
                if (existing.date != item.date) false
                else if (existing.title == item.title) true
                else dayStatusKinds.contains(existing.kind) && dayStatusKinds.contains(item.kind)
            }
            if (idx >= 0) {
                list[idx] = item
                updated += 1
            } else {
                list.add(item)
                added += 1
            }
        }
        list.sortWith(compareBy<CalendarMark> { it.date }.thenBy { it.title })
        calendarMarks.clear()
        calendarMarks.addAll(list)
        persist()
        return Triple(added, updated, list.size)
    }

    fun deleteCalendarMark(id: String) {
        calendarMarks.removeAll { it.id == id }
        persist()
        showToast("已删除该日历标记")
    }

    fun clearCalendarMarks(source: String?) {
        if (!source.isNullOrBlank()) {
            calendarMarks.removeAll { it.source == source }
        } else {
            calendarMarks.clear()
        }
        persist()
        showToast(if (!source.isNullOrBlank()) "已清除来源「$source」的行事历" else "已清空全部行事历标记")
    }

    fun addWikiFolder(name: String) {
        val clean = name.trim()
        if (clean.isNotEmpty() && clean != "全部" && !customFolders.contains(clean)) {
            customFolders.add(clean)
            persist()
        }
    }

    // MARK: - Local Kitchen

    fun upsertDish(id: String?, name: String, category: String, ingredients: String, notes: String, favorite: Boolean, imageBase64: String? = null) {
        val clean = name.trim()
        if (clean.isEmpty()) return
        val now = System.currentTimeMillis()
        val idx = if (id != null) kitchenDishes.indexOfFirst { it.id == id } else -1
        if (idx >= 0) {
            kitchenDishes[idx] = kitchenDishes[idx].copy(
                name = clean, category = category, ingredients = ingredients.trim(), notes = notes.trim(),
                favorite = favorite, imageBase64 = imageBase64 ?: kitchenDishes[idx].imageBase64, updatedAt = now
            )
        } else {
            kitchenDishes.add(0, KitchenDish(name = clean, category = category, ingredients = ingredients.trim(), notes = notes.trim(), favorite = favorite, imageBase64 = imageBase64, updatedAt = now))
        }
        persist()
    }

    fun toggleDishFavorite(id: String) {
        val i = kitchenDishes.indexOfFirst { it.id == id }
        if (i >= 0) { kitchenDishes[i] = kitchenDishes[i].copy(favorite = !kitchenDishes[i].favorite, updatedAt = System.currentTimeMillis()); persist() }
    }

    fun deleteDish(id: String) {
        kitchenDishes.removeAll { it.id == id }
        if (!deletedDishIds.contains(id)) deletedDishIds.add(id)
        persist()
    }

    fun placeOrder(day: String, meal: String, items: List<KitchenOrderItem>, note: String): KitchenOrder? {
        if (items.isEmpty()) return null
        val author = hubUser?.displayName?.ifBlank { hubUser?.username } ?: "我"
        val ord = KitchenOrder(day = day, meal = meal, items = items, note = note.trim(), orderedBy = author)
        kitchenOrders.add(0, ord)
        persist()
        recordStudioEcho("kitchen", "🍲 已点：${items.first().name.take(8)}")
        return ord
    }

    fun updateOrderStatus(id: String, nextStatus: String) {
        val i = kitchenOrders.indexOfFirst { it.id == id }
        if (i >= 0) { kitchenOrders[i] = kitchenOrders[i].copy(status = nextStatus, updatedAt = System.currentTimeMillis()); persist() }
    }

    fun updateOrderFeedback(id: String, reply: String, rating: Int) {
        val i = kitchenOrders.indexOfFirst { it.id == id }
        if (i >= 0) { kitchenOrders[i] = kitchenOrders[i].copy(chefReply = reply.trim(), rating = rating.coerceIn(0, 5), updatedAt = System.currentTimeMillis()); persist() }
    }

    fun deleteOrder(id: String) {
        kitchenOrders.removeAll { it.id == id }
        if (!deletedOrderIds.contains(id)) deletedOrderIds.add(id)
        persist()
    }

    fun addWish(title: String, note: String) {
        val clean = title.trim()
        if (clean.isEmpty()) return
        val author = hubUser?.displayName?.ifBlank { hubUser?.username } ?: "我"
        kitchenWishes.add(0, KitchenWish(title = clean, note = note.trim(), author = author))
        persist()
    }

    fun toggleWish(id: String) {
        val i = kitchenWishes.indexOfFirst { it.id == id }
        if (i >= 0) { kitchenWishes[i] = kitchenWishes[i].copy(done = !kitchenWishes[i].done, updatedAt = System.currentTimeMillis()); persist() }
    }

    fun deleteWish(id: String) {
        kitchenWishes.removeAll { it.id == id }
        if (!deletedWishIds.contains(id)) deletedWishIds.add(id)
        persist()
    }

    // MARK: - Single Continuous AI Main Stream

    private fun mergeLegacyConversations(legacy: List<AiConversation>): Pair<AiConversation, List<AgentEpisodeCard>> {
        val ordered = legacy.filter { it.messages.isNotEmpty() || it.compactedSummary.isNotBlank() }
            .sortedBy { it.messages.firstOrNull()?.createdAt ?: it.updatedAt }
        val merged = mutableListOf<AiChatMsg>()
        val archived = mutableListOf<AgentEpisodeCard>()
        ordered.forEachIndexed { idx, conv ->
            if (conv.compactedSummary.isNotBlank()) {
                val ts = conv.messages.firstOrNull()?.createdAt ?: conv.updatedAt
                archived.add(AgentEpisodeCard(
                    day = InkFmt.todayString(Date(ts)),
                    topic = conv.title.ifBlank { "历史话题" },
                    summary = conv.compactedSummary.take(300)
                ))
            }
            if (conv.messages.isEmpty()) return@forEachIndexed
            if (idx > 0 && merged.isNotEmpty() && !merged.last().isTopicDivider) {
                val divTs = conv.messages.first().createdAt - 100L
                val label = if (conv.title.isBlank() || conv.title == "新对话") "历史话题" else conv.title
                merged.add(AiChatMsg(id = "div_merge_${conv.id.take(8)}", role = "divider", text = "归并话题 · $label", createdAt = divTs))
            }
            merged.addAll(conv.messages)
        }
        val keep = merged.takeLast(400)
        val latest = ordered.lastOrNull()
        return AiConversation(
            id = "main_stream",
            title = "小墨主线",
            thinkingLevel = latest?.thinkingLevel ?: defaultThinkingLevel,
            messages = keep,
            compactedSummary = "",
            compactedBeforeCount = (keep.size - 20).coerceAtLeast(0),
            lastPromptTokens = 0,
            updatedAt = keep.lastOrNull()?.createdAt ?: System.currentTimeMillis()
        ) to archived
    }

    /** Inserts a topic divider into the single continuous stream and returns unarchived prior turns for L2 episode archival. */
    fun startNewTopic(label: String? = null): List<AiChatMsg> {
        val i = conversations.indexOfFirst { it.id == activeConvId }
        if (i < 0) return emptyList()
        val cur = conversations[i]
        if (cur.messages.isEmpty() || cur.messages.last().isTopicDivider) {
            showToast("当前已是全新话题起点")
            return emptyList()
        }
        val startFrom = cur.compactedBeforeCount.coerceIn(0, cur.messages.size)
        val unarchived = cur.messages.drop(startFrom).filter { !it.isTopicDivider && it.text.isNotBlank() }
        val now = System.currentTimeMillis()
        val divText = label?.takeIf { it.isNotBlank() } ?: "新话题 · ${InkFmt.hmString(Date(now))}"
        val nextMsgs = (cur.messages + AiChatMsg(id = "div_${UUID.randomUUID().toString().take(8)}", role = "divider", text = divText, createdAt = now)).takeLast(400)
        conversations[i] = cur.copy(
            messages = nextMsgs,
            compactedSummary = "",
            compactedBeforeCount = nextMsgs.size,
            lastPromptTokens = 0,
            updatedAt = now
        )
        latestAttachedImageB64 = null
        persist()
        showToast("已开启新话题，之前内容自动沉淀至小墨纪要")
        return unarchived
    }

    fun createNewConversation(): AiConversation {
        startNewTopic()
        return activeConversation
    }

    fun setActiveThinkingLevel(level: ThinkingLevel) {
        val i = conversations.indexOfFirst { it.id == activeConvId }
        if (i >= 0) {
            conversations[i] = conversations[i].copy(thinkingLevel = level)
            persist()
        }
    }

    fun appendChatMsg(msg: AiChatMsg) {
        val i = conversations.indexOfFirst { it.id == activeConvId }
        if (i >= 0) {
            val cur = conversations[i]
            val combined = cur.messages + msg
            val trimmed = combined.takeLast(400)
            val overflow = (combined.size - trimmed.size).coerceAtLeast(0)
            conversations[i] = cur.copy(
                messages = trimmed,
                compactedBeforeCount = (cur.compactedBeforeCount - overflow).coerceAtLeast(0),
                updatedAt = System.currentTimeMillis()
            )
            persist()
        }
    }

    fun attachLearnedMemories(msgId: String, learned: List<String>) {
        if (learned.isEmpty()) return
        val i = conversations.indexOfFirst { it.id == activeConvId }
        if (i >= 0) {
            val cur = conversations[i]
            val updatedMsgs = cur.messages.map { m ->
                if (m.id == msgId) m.copy(learnedMemories = (m.learnedMemories + learned).distinct()) else m
            }
            conversations[i] = cur.copy(messages = updatedMsgs)
            persist()
        }
    }

    fun deleteConversation(id: String) {
        val i = conversations.indexOfFirst { it.id == id }
        if (i >= 0) {
            conversations[i] = AiConversation(id = "main_stream", title = "小墨主线", thinkingLevel = defaultThinkingLevel)
            activeConvId = "main_stream"
            persist()
        }
    }

    // MARK: - Hub Sync Merge Helpers

    fun applyMergedKitchen(dishes: List<KitchenDish>, orders: List<KitchenOrder>, wishes: List<KitchenWish>,
                          remoteDeletedDishes: List<String> = emptyList(), remoteDeletedOrders: List<String> = emptyList(),
                          remoteDeletedWishes: List<String> = emptyList(), authoritativeRecipes: Boolean = false,
                          preserveLocalRecipes: Boolean = false) {
        if (!vaultHealthy) return
        if (!preserveLocalRecipes && authoritativeRecipes) {
            val next = dishes.filter { it.id !in remoteDeletedDishes }.sortedByDescending { it.updatedAt }
            if (next != kitchenDishes.toList() || remoteDeletedDishes.toSet() != deletedDishIds.toSet()) {
                // Keep a private, recipe-only snapshot before replacing another device's local list.
                val backup = JSONObject().put("dishes", JSONArray().apply { kitchenDishes.forEach { put(it.toJson()) } })
                    .put("deletedDishIds", JSONArray(deletedDishIds.toList())).toString()
                val backedUp = runCatching {
                    val dir = File(appContext.filesDir, "kitchen-recovery").apply { mkdirs() }
                    File(dir, UUID.randomUUID().toString() + ".json").writeText(backup, Charsets.UTF_8)
                }.isSuccess
                if (backedUp) {
                    kitchenDishes.clear(); kitchenDishes.addAll(next)
                    deletedDishIds.clear(); deletedDishIds.addAll(remoteDeletedDishes.distinct().takeLast(300))
                } else showToast("本地食谱备份失败，已保留原食谱")
            }
        } else if (!preserveLocalRecipes) {
            val allDeleted = (deletedDishIds + remoteDeletedDishes).distinct().takeLast(300)
            deletedDishIds.clear(); deletedDishIds.addAll(allDeleted)
            val dMap = linkedMapOf<String, KitchenDish>()
            kitchenDishes.filter { !deletedDishIds.contains(it.id) }.forEach { dMap[it.id] = it }
            dishes.filter { !deletedDishIds.contains(it.id) }.forEach {
                val prev = dMap[it.id]
                if (prev == null || it.updatedAt > prev.updatedAt) dMap[it.id] = it
            }
            kitchenDishes.clear(); kitchenDishes.addAll(dMap.values.sortedByDescending { it.updatedAt })
        }
        kitchenInitialized = true
        val allDeletedOrders = (deletedOrderIds + remoteDeletedOrders).distinct().takeLast(300)
        val allDeletedWishes = (deletedWishIds + remoteDeletedWishes).distinct().takeLast(300)
        deletedOrderIds.clear(); deletedOrderIds.addAll(allDeletedOrders)
        deletedWishIds.clear(); deletedWishIds.addAll(allDeletedWishes)
        val oMap = linkedMapOf<String, KitchenOrder>()
        kitchenOrders.filter { !deletedOrderIds.contains(it.id) }.forEach { oMap[it.id] = it }
        orders.filter { !deletedOrderIds.contains(it.id) }.forEach {
            val prev = oMap[it.id]
            if (prev == null || it.updatedAt >= prev.updatedAt) oMap[it.id] = it
        }
        kitchenOrders.clear(); kitchenOrders.addAll(oMap.values.sortedByDescending { it.createdAt })

        val wMap = linkedMapOf<String, KitchenWish>()
        kitchenWishes.filter { !deletedWishIds.contains(it.id) }.forEach { wMap[it.id] = it }
        wishes.filter { !deletedWishIds.contains(it.id) }.forEach {
            val prev = wMap[it.id]
            if (prev == null || it.updatedAt >= prev.updatedAt) wMap[it.id] = it
        }
        kitchenWishes.clear(); kitchenWishes.addAll(wMap.values.sortedByDescending { it.createdAt })
        persist()
    }

    fun mergeRemoteSharedBook(bookId: String, name: String, budgetCents: Int, remoteEntries: List<LedgerEntry>, deletedIds: Set<String>) {
        val bIdx = books.indexOfFirst { it.id == bookId }
        if (bIdx >= 0) books[bIdx] = books[bIdx].copy(name = name, budgetCents = budgetCents)
        else books.add(LedgerBook(bookId, name, budgetCents, false))

        val map = linkedMapOf<String, LedgerEntry>()
        entries.forEach { if (!(it.bookId == bookId && deletedIds.contains(it.id))) map[it.id] = it }
        remoteEntries.forEach { e ->
            if (!deletedIds.contains(e.id)) {
                val fixed = e.copy(bookId = bookId)
                val prev = map[fixed.id]
                if (prev == null || fixed.updatedAt >= prev.updatedAt) map[fixed.id] = fixed
            }
        }
        entries.clear()
        entries.addAll(map.values.sortedWith(compareByDescending<LedgerEntry> { it.day }.thenByDescending { it.hm }.thenByDescending { it.createdAt }))
        persist()
    }
}
