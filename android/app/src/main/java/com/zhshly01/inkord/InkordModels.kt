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

// MARK: - Formatting Helpers

object InkFmt {
    private val tz = TimeZone.getTimeZone("Asia/Shanghai")

    fun todayString(date: Date = Date()): String {
        val f = SimpleDateFormat("yyyy-MM-dd", Locale.CHINA)
        f.timeZone = tz
        return f.format(date)
    }

    fun monthString(date: Date = Date()): String = todayString(date).take(7)

    fun shiftMonth(month: String, delta: Int): String {
        val parts = month.split("-")
        val y = parts.getOrNull(0)?.toIntOrNull() ?: 2026
        val m = parts.getOrNull(1)?.toIntOrNull() ?: 12
        val cal = Calendar.getInstance(tz).apply { set(y, m - 1, 1); add(Calendar.MONTH, delta) }
        return String.format(Locale.US, "%04d-%02d", cal.get(Calendar.YEAR), cal.get(Calendar.MONTH) + 1)
    }

    fun hmString(date: Date = Date()): String {
        val f = SimpleDateFormat("HH:mm", Locale.CHINA)
        f.timeZone = tz
        return f.format(date)
    }

    fun weekdayShort(date: Date = Date()): String {
        val f = SimpleDateFormat("EEE", Locale.CHINA)
        f.timeZone = tz
        return f.format(date)
    }

    fun yuan(cents: Long): String = String.format(Locale.US, "%.2f", cents / 100.0)
    fun yuan(cents: Int): String = yuan(cents.toLong())
}

// MARK: - Office XML Offline Extractor (Zero Dependency via java.util.zip)

object AndroidOfficeExtractor {
    fun extractFromStream(input: InputStream, ext: String, maxChars: Int = 18000): String {
        val low = ext.lowercase(Locale.US)
        if (low in setOf("md", "markdown", "txt", "csv", "json", "ics", "yaml", "yml", "log", "xml", "html")) {
            return input.bufferedReader(Charsets.UTF_8).use { it.readText() }.take(maxChars)
        }
        if (low !in setOf("docx", "xlsx", "pptx", "zip")) return ""
        val entries = linkedMapOf<String, String>()
        val listing = mutableListOf<String>()
        runCatching {
            ZipInputStream(input).use { zis ->
                while (true) {
                    val entry = zis.nextEntry ?: break
                    val name = entry.name
                    listing.add(name)
                    if (!entry.isDirectory && (name == "word/document.xml" || name == "xl/sharedStrings.xml" ||
                            (name.startsWith("xl/worksheets/sheet") && name.endsWith(".xml")) ||
                            (name.startsWith("ppt/slides/slide") && name.endsWith(".xml")))) {
                        entries[name] = zis.readBytes().toString(Charsets.UTF_8)
                    }
                    zis.closeEntry()
                }
            }
        }
        return when (low) {
            "docx" -> extractDocx(entries["word/document.xml"] ?: "").take(maxChars)
            "xlsx" -> extractXlsx(entries).take(maxChars)
            "pptx" -> extractPptx(entries).take(maxChars)
            "zip" -> "压缩包文件目录（共 ${listing.size} 项）：\n" + listing.take(80).joinToString("\n") { "- $it" }
            else -> ""
        }
    }

    private fun decodeXml(s: String): String = s
        .replace("&amp;", "&").replace("&lt;", "<").replace("&gt;", ">")
        .replace("&quot;", "\"").replace("&apos;", "'").replace("&#39;", "'")

    private fun extractDocx(xml: String): String {
        if (xml.isBlank()) return ""
        val cleaned = xml.replace("\r", "").replace("\n", "")
        val out = mutableListOf<String>()
        val tokenRx = Regex("""<w:tbl\b[\s\S]*?</w:tbl>|<w:p\b[\s\S]*?</w:p>""")
        val tRx = Regex("""<w:t(?:\s[^>]*)?>([\s\S]*?)</w:t>""")
        for (m in tokenRx.findAll(cleaned)) {
            val chunk = m.value
            if (chunk.startsWith("<w:tbl")) {
                val rows = Regex("""<w:tr\b[\s\S]*?</w:tr>""").findAll(chunk).map { rm ->
                    Regex("""<w:tc\b[\s\S]*?</w:tc>""").findAll(rm.value).map { cm ->
                        tRx.findAll(cm.value).joinToString("") { decodeXml(it.groupValues[1]) }.replace("|", "｜").trim()
                    }.toList()
                }.filter { it.isNotEmpty() }.toList()
                if (rows.isNotEmpty()) out.add(formatMdTable(rows))
            } else {
                val line = tRx.findAll(chunk).joinToString("") { decodeXml(it.groupValues[1]) }.trim()
                if (line.isNotEmpty()) out.add(line)
            }
        }
        return out.joinToString("\n\n")
    }

    private fun extractXlsx(entries: Map<String, String>): String {
        val shared = mutableListOf<String>()
        entries["xl/sharedStrings.xml"]?.let { ss ->
            val tRx = Regex("""<t(?:\s[^>]*)?>([\s\S]*?)</t>""")
            Regex("""<si\b[\s\S]*?</si>""").findAll(ss).forEach { m ->
                shared.add(tRx.findAll(m.value).joinToString("") { decodeXml(it.groupValues[1]) })
            }
        }
        val sheets = entries.keys.filter { it.startsWith("xl/worksheets/sheet") }.sorted()
        val blocks = mutableListOf<String>()
        val rowRx = Regex("""<row\b[\s\S]*?</row>""")
        val cellRx = Regex("""<c\b([^>]*)>([\s\S]*?)</c>""")
        val vRx = Regex("""<v>([\s\S]*?)</v>""")
        val tRx = Regex("""<t(?:\s[^>]*)?>([\s\S]*?)</t>""")
        sheets.take(6).forEachIndexed { sIdx, key ->
            val xml = entries[key] ?: return@forEachIndexed
            val rows = mutableListOf<List<String>>()
            rowRx.findAll(xml).take(100).forEach { rm ->
                val cols = cellRx.findAll(rm.value).map { cm ->
                    val attrs = cm.groupValues[1]
                    val body = cm.groupValues[2]
                    val v = when {
                        attrs.contains("t=\"s\"") -> vRx.find(body)?.groupValues?.get(1)?.toIntOrNull()?.let { shared.getOrNull(it) } ?: ""
                        attrs.contains("t=\"inlineStr\"") -> tRx.findAll(body).joinToString("") { decodeXml(it.groupValues[1]) }
                        else -> vRx.find(body)?.groupValues?.get(1)?.let { decodeXml(it) } ?: ""
                    }
                    v.replace("|", "｜").trim()
                }.toList()
                if (cols.any { it.isNotEmpty() }) rows.add(cols)
            }
            if (rows.isNotEmpty()) blocks.add("### 工作表 ${sIdx + 1}\n" + formatMdTable(rows))
        }
        return blocks.joinToString("\n\n")
    }

    private fun extractPptx(entries: Map<String, String>): String {
        val slides = entries.keys.filter { it.startsWith("ppt/slides/slide") }.sorted()
        val tRx = Regex("""<a:t>([\s\S]*?)</a:t>""")
        return slides.take(60).mapIndexedNotNull { idx, key ->
            val xml = entries[key] ?: return@mapIndexedNotNull null
            val lines = Regex("""<a:p\b[\s\S]*?</a:p>""").findAll(xml).map { pm ->
                tRx.findAll(pm.value).joinToString("") { decodeXml(it.groupValues[1]) }.trim()
            }.filter { it.isNotEmpty() }.toList()
            if (lines.isEmpty()) null else "=== 第 ${idx + 1} 页幻灯片 ===\n" + lines.joinToString("\n")
        }.joinToString("\n\n")
    }

    private fun formatMdTable(rows: List<List<String>>): String {
        val cols = rows.maxOfOrNull { it.size } ?: return ""
        fun pad(r: List<String>) = if (r.size >= cols) r.take(cols) else r + List(cols - r.size) { "" }
        val lines = mutableListOf<String>()
        lines.add("| " + pad(rows.first()).joinToString(" | ") + " |")
        lines.add("|" + List(cols) { "---" }.joinToString("|") + "|")
        rows.drop(1).forEach { lines.add("| " + pad(it).joinToString(" | ") + " |") }
        return lines.joinToString("\n")
    }
}

// MARK: - Navigation & Thinking Intensity

enum class InkTab(val label: String) {
    TODAY("今天"),
    LEDGER("记账"),
    AI("AI"),
    WIKI("知识库"),
    KITCHEN("小厨房")
}

data class StudioRoomRequest(val panel: InkTab, val section: String, val sequence: Long)

enum class ThinkingLevel(
    val wireKey: String,
    val label: String,
    val badge: String,
    val subtitle: String,
    val maxRounds: Int
) {
    OFF("off", "关闭", "思考 · 关", "快速直出，不启用额外推理与核验", 6),
    LOW("low", "低", "深度思考 · 低", "轻度思考，适合日常问答与记账", 8),
    MEDIUM("medium", "中", "深度思考 · 中", "均衡推理，查资料自动扩展缩写与上下文", 10),
    HIGH("high", "高", "深度思考 · 高", "深度分析，追查原文定义与交叉验证", 14),
    XHIGH("xhigh", "极高", "深度思考 · 极高", "极高强度，多轮工具深挖、对比原文并自检", 18),
    MAX("max", "极限", "深度思考 · 极限", "极限推理，调用最高思考预算并逐条核对依据", 20);

    companion object {
        fun parse(raw: String): ThinkingLevel? {
            return when (raw.trim().lowercase(Locale.US)) {
                "off", "none", "0", "关", "关闭" -> OFF
                "low", "1", "低" -> LOW
                "med", "medium", "2", "中", "中等" -> MEDIUM
                "high", "3", "高" -> HIGH
                "xhigh", "4", "极高", "超高" -> XHIGH
                "max", "ultra", "5", "最大", "极限" -> MAX
                else -> null
            }
        }
    }
}

enum class AiProviderMode(val id: String, val label: String, val endpoint: String, val defaultModel: String, val presets: List<String>) {
    DEEPSEEK("deepseek_direct", "DeepSeek API 直连", "https://api.deepseek.com/chat/completions", "deepseek-chat", listOf("deepseek-chat", "deepseek-reasoner")),
    GEMINI("gemini_openai", "Gemini API（OpenAI 兼容）", "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions", "gemini-2.5-flash", listOf("gemini-2.5-flash", "gemini-2.5-pro")),
    CUSTOM("custom_openai", "自定义 OpenAI / OpenRouter", "https://openrouter.ai/api/v1/chat/completions", "anthropic/claude-sonnet-4", listOf("anthropic/claude-sonnet-4", "openai/gpt-4.1-mini", "deepseek/deepseek-r1"));

    companion object {
        fun fromId(id: String): AiProviderMode = entries.firstOrNull { it.id == id } ?: DEEPSEEK
    }
}

// MARK: - Domain Data Models

data class LedgerBook(
    val id: String,
    val name: String,
    val budgetCents: Int = 0,
    val isDefault: Boolean = false
)

data class LedgerAccount(
    val id: String,
    val name: String,
    val kind: String = "asset", // asset | credit
    val balanceCents: Int = 0,
    val excludeAssets: Boolean = false
)

data class LedgerEntry(
    val id: String = "e_${UUID.randomUUID().toString().take(10)}",
    val day: String = InkFmt.todayString(),
    val hm: String = InkFmt.hmString(),
    val kind: String = "expense", // expense | income | transfer
    val amountCents: Int,
    val categoryName: String = "餐饮",
    val subcategoryName: String = "",
    val accountId: String = "wechat",
    val toAccountId: String = "",
    val note: String = "",
    val bookId: String = "default",
    val authorName: String = "",
    val createdAt: Long = System.currentTimeMillis(),
    val updatedAt: Long = System.currentTimeMillis()
) {
    val displayCategory: String
        get() = if (kind == "transfer") "转账"
        else if (subcategoryName.isNotBlank()) "$categoryName · $subcategoryName"
        else categoryName

    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id)
        put("day", day)
        put("hm", hm)
        put("kind", kind)
        put("amount_cents", amountCents)
        put("category_id", "cat_$categoryName")
        put("category_name", categoryName)
        put("subcategory_name", subcategoryName)
        put("account_id", accountId)
        put("to_account_id", toAccountId)
        put("note", note)
        put("book_id", bookId)
        if (authorName.isNotBlank()) put("author_name", authorName)
        put("exclude_budget", 0)
        put("reimburse", 0)
        put("source", "android")
        put("created_at", createdAt)
        put("updated_at", updatedAt)
    }

    companion object {
        fun fromJson(o: JSONObject): LedgerEntry = LedgerEntry(
            id = o.optString("id", "e_${UUID.randomUUID().toString().take(10)}"),
            day = o.optString("day", InkFmt.todayString()),
            hm = o.optString("hm", "00:00"),
            kind = o.optString("kind", "expense"),
            amountCents = o.optInt("amount_cents", 0),
            categoryName = o.optString("category_name", "其他"),
            subcategoryName = o.optString("subcategory_name", ""),
            accountId = o.optString("account_id", "wechat"),
            toAccountId = o.optString("to_account_id", ""),
            note = o.optString("note", ""),
            bookId = o.optString("book_id", "default").ifBlank { "default" },
            authorName = o.optString("author_name", ""),
            createdAt = o.optLong("created_at", System.currentTimeMillis()),
            updatedAt = o.optLong("updated_at", o.optLong("created_at", System.currentTimeMillis()))
        )
    }
}

data class PlannerItem(
    val id: String = "p_${UUID.randomUUID().toString().take(10)}",
    val title: String,
    val day: String = InkFmt.todayString(),
    val kind: String = "todo",
    val time: String = "",
    val done: Boolean = false
)

data class ReminderItem(
    val id: String = "r_${UUID.randomUUID().toString().take(10)}",
    val title: String,
    val listName: String = "提醒事项",
    val dueDate: String = "",
    val done: Boolean = false,
    val updatedAt: Long = System.currentTimeMillis(),
    val repeatEveryDays: Int = 0,
    val dueTime: String = ""
) {
    val repeatLabel: String
        get() = when {
            repeatEveryDays <= 0 -> ""
            repeatEveryDays == 1 -> "每天"
            else -> "每 $repeatEveryDays 天"
        }

    fun isTodayOrOverdue(today: String = InkFmt.todayString()): Boolean {
        val d = dueDate.trim()
        return d.isNotEmpty() && d <= today
    }

    fun isOverdue(today: String = InkFmt.todayString()): Boolean {
        val d = dueDate.trim()
        return d.isNotEmpty() && d < today
    }
}

data class WikiDoc(
    val id: String = "w_${UUID.randomUUID().toString().take(10)}",
    val title: String,
    val folder: String = "日常",
    val tags: List<String> = emptyList(),
    val format: String = "MD",
    val content: String = "",
    val localFileName: String = "",
    val fileSize: Long = 0L,
    val pinned: Boolean = false,
    val updatedAt: Long = System.currentTimeMillis()
)

data class KitchenDish(
    val id: String = "dish_${UUID.randomUUID().toString().take(10)}",
    val name: String,
    val category: String = "家常菜",
    val ingredients: String = "",
    val notes: String = "",
    val favorite: Boolean = false,
    val imageBase64: String? = null,
    val updatedAt: Long = System.currentTimeMillis()
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id)
        put("name", name)
        put("category", category)
        put("ingredients", ingredients)
        put("notes", notes)
        put("favorite", favorite)
        if (!imageBase64.isNullOrBlank()) put("imageBase64", imageBase64)
        put("updatedAt", updatedAt)
    }

    companion object {
        fun fromJson(o: JSONObject): KitchenDish = KitchenDish(
            id = o.optString("id", "dish_${UUID.randomUUID().toString().take(8)}"),
            name = o.optString("name", "未命名"),
            category = o.optString("category", "家常菜"),
            ingredients = o.optString("ingredients", ""),
            notes = o.optString("notes", ""),
            favorite = o.optBoolean("favorite", false),
            imageBase64 = o.optString("imageBase64", "").ifBlank { null },
            updatedAt = o.optLong("updatedAt", 0L)
        )
    }
}

data class KitchenOrderItem(val dishId: String, val name: String, val qty: Int)

enum class KitchenStatus(val key: String, val label: String, val nextKey: String?, val nextAction: String?) {
    PENDING("pending", "等待接单", "accepted", "接单"),
    ACCEPTED("accepted", "已接单", "cooking", "开始做饭"),
    COOKING("cooking", "制作中", "ready", "喊开饭"),
    READY("ready", "开饭啦", "done", "标记完成"),
    DONE("done", "已完成", null, null),
    CANCELLED("cancelled", "已取消", null, null);

    companion object {
        fun fromKey(k: String): KitchenStatus = entries.firstOrNull { it.key == k } ?: PENDING
    }
}

data class KitchenOrder(
    val id: String = "ord_${UUID.randomUUID().toString().take(10)}",
    val day: String = InkFmt.todayString(),
    val meal: String = "晚餐",
    val status: String = "pending",
    val items: List<KitchenOrderItem> = emptyList(),
    val note: String = "",
    val orderedBy: String = "我",
    val chefReply: String = "",
    val rating: Int = 0,
    val createdAt: Long = System.currentTimeMillis(),
    val updatedAt: Long = System.currentTimeMillis()
) {
    val statusEnum: KitchenStatus get() = KitchenStatus.fromKey(status)

    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id); put("day", day); put("meal", meal); put("status", status)
        put("items", JSONArray().apply {
            items.forEach { put(JSONObject().put("dishId", it.dishId).put("name", it.name).put("qty", it.qty)) }
        })
        put("note", note); put("orderedBy", orderedBy); put("chefReply", chefReply)
        put("rating", rating); put("createdAt", createdAt); put("updatedAt", updatedAt)
    }

    companion object {
        fun fromJson(o: JSONObject): KitchenOrder {
            val arr = o.optJSONArray("items")
            val items = mutableListOf<KitchenOrderItem>()
            if (arr != null) {
                for (i in 0 until arr.length()) {
                    val it = arr.optJSONObject(i) ?: continue
                    items.add(KitchenOrderItem(it.optString("dishId", ""), it.optString("name", ""), it.optInt("qty", 1)))
                }
            }
            return KitchenOrder(
                id = o.optString("id", "ord_${UUID.randomUUID().toString().take(8)}"),
                day = o.optString("day", InkFmt.todayString()),
                meal = o.optString("meal", "晚餐"),
                status = o.optString("status", "pending"),
                items = items,
                note = o.optString("note", ""),
                orderedBy = o.optString("orderedBy", "我"),
                chefReply = o.optString("chefReply", ""),
                rating = o.optInt("rating", 0),
                createdAt = o.optLong("createdAt", System.currentTimeMillis()),
                updatedAt = o.optLong("updatedAt", System.currentTimeMillis())
            )
        }
    }
}

data class KitchenWish(
    val id: String = "wish_${UUID.randomUUID().toString().take(10)}",
    val title: String,
    val note: String = "",
    val author: String = "我",
    val done: Boolean = false,
    val createdAt: Long = System.currentTimeMillis(),
    val updatedAt: Long = System.currentTimeMillis()
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id); put("title", title); put("note", note); put("author", author)
        put("done", done); put("createdAt", createdAt); put("updatedAt", updatedAt)
    }

    companion object {
        fun fromJson(o: JSONObject): KitchenWish = KitchenWish(
            id = o.optString("id", "wish_${UUID.randomUUID().toString().take(8)}"),
            title = o.optString("title", ""),
            note = o.optString("note", ""),
            author = o.optString("author", "我"),
            done = o.optBoolean("done", false),
            createdAt = o.optLong("createdAt", System.currentTimeMillis()),
            updatedAt = o.optLong("updatedAt", System.currentTimeMillis())
        )
    }
}

data class AiToolTrace(val name: String, val summary: String, val ok: Boolean)

data class AiChatMsg(
    val id: String = UUID.randomUUID().toString(),
    val role: String,
    val text: String,
    val reasoning: String = "",
    val traces: List<AiToolTrace> = emptyList(),
    val attachmentNote: String? = null,
    val createdAt: Long = System.currentTimeMillis()
)

data class AiConversation(
    val id: String = UUID.randomUUID().toString(),
    val title: String = "新对话",
    val thinkingLevel: ThinkingLevel = ThinkingLevel.MEDIUM,
    val messages: List<AiChatMsg> = emptyList(),
    val compactedSummary: String = "",
    val compactedBeforeCount: Int = 0,
    val lastPromptTokens: Int = 0,
    val updatedAt: Long = System.currentTimeMillis()
)

data class AndroidAiQuotaState(
    val hasBalance: Boolean = false,
    val currencySymbol: String = "¥",
    val remainingAmount: Double = 0.0,
    val detailLine: String = "点击刷新查询账户余额",
    val updatedAtLabel: String = ""
) {
    val isLow: Boolean
        get() = hasBalance && (if (currencySymbol == "¥") remainingAmount < 5.0 else remainingAmount < 1.0)

    fun shortLabel(todayTokens: Int, hasKey: Boolean): String {
        if (!hasKey) return "未配Key"
        if (hasBalance) return "$currencySymbol%.2f".format(remainingAmount)
        if (todayTokens > 0) return "今日 ${formatTokens(todayTokens)}"
        return "额度 --"
    }

    companion object {
        fun formatTokens(count: Int): String = when {
            count >= 1_000_000 -> "%.2fM".format(count / 1_000_000.0)
            count >= 1_000 -> "%.1fk".format(count / 1_000.0)
            else -> "$count"
        }
    }
}

data class HubReleaseInfo(
    val version: String,
    val build: Int,
    val filename: String,
    val size: Long,
    val sha256: String,
    val notes: String,
    val date: String,
    val downloadUrl: String
)

data class HubUser(
    val id: String,
    val username: String,
    val displayName: String,
    val email: String,
    val role: String
) {
    val isOwner: Boolean get() = role == "owner"
    val initial: String get() = (displayName.ifBlank { username }).take(1).uppercase(Locale.US)
}

data class DirectFamilyReminder(
    val id: String, val senderId: String, val recipientId: String,
    val senderName: String, val recipientName: String, val title: String,
    val note: String, val dueDate: String, val dueTime: String,
    val createdAt: Long, val done: Boolean
) {
    companion object {
        fun fromJson(o: JSONObject) = DirectFamilyReminder(o.getString("id"),o.getString("senderId"),o.getString("recipientId"),
            o.optString("senderName"),o.optString("recipientName"),o.getString("title"),o.optString("note"),o.optString("dueDate"),o.optString("dueTime"),o.optLong("createdAt"),o.optBoolean("done"))
    }
}
data class DirectFamilyReminderDraft(val recipient: String = "", val title: String = "", val note: String = "",
    val dueDate: String = "", val dueTime: String = "", val id: String = UUID.randomUUID().toString())

data class HubFamilyMember(val userId: String, val username: String, val displayName: String, val role: String)

data class HubFamily(
    val id: String,
    val name: String,
    val myRole: String,
    val joinCode: String,
    val members: List<HubFamilyMember>,
    val sharedBookIds: List<String>
) {
    val isOwner: Boolean get() = myRole == "owner"
}

data class HubInvite(val code: String, val note: String, val uses: Int, val maxUses: Int, val active: Boolean)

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
    var activeConvId by mutableStateOf("")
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
            val first = AiConversation(title = "新对话", thinkingLevel = defaultThinkingLevel)
            conversations.add(first)
            activeConvId = first.id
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

    fun upsertMemory(category: String = "偏好", content: String): AgentMemoryItem? {
        val clean = content.trim()
        if (clean.isEmpty()) return null
        val cat = category.trim().ifBlank { "偏好" }
        val idx = memories.indexOfFirst { it.content.equals(clean, ignoreCase = true) }
        val item = if (idx >= 0) {
            memories[idx].copy(category = cat, updatedAt = System.currentTimeMillis()).also { memories[idx] = it }
        } else {
            AgentMemoryItem(category = cat, content = clean).also { memories.add(0, it) }
        }
        while (memories.size > 60) memories.removeAt(memories.lastIndex)
        persist()
        return item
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

    fun memoryPromptBlock(): String {
        if (memories.isEmpty()) return ""
        return "\n【用户长期记忆（跨对话生效）】\n" + memories.take(25).joinToString("\n") { "- [${it.category}] ${it.content}" }
    }

    fun updateActiveCompaction(summary: String, beforeCount: Int) {
        val i = conversations.indexOfFirst { it.id == activeConvId }
        if (i >= 0) conversations[i] = conversations[i].copy(compactedSummary = summary, compactedBeforeCount = beforeCount, lastPromptTokens = 0)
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
            } else {
                reminders[i] = cur.copy(done = !cur.done, updatedAt = System.currentTimeMillis())
                persist()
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

    // MARK: - AI Conversations

    fun createNewConversation(): AiConversation {
        val cur = conversations.firstOrNull { it.id == activeConvId }
        if (cur != null && cur.messages.isEmpty()) return cur
        val conv = AiConversation(title = "新对话", thinkingLevel = defaultThinkingLevel)
        conversations.add(0, conv)
        activeConvId = conv.id
        return conv
    }

    fun setActiveThinkingLevel(level: ThinkingLevel) {
        val i = conversations.indexOfFirst { it.id == activeConvId }
        if (i >= 0) conversations[i] = conversations[i].copy(thinkingLevel = level)
    }

    fun appendChatMsg(msg: AiChatMsg) {
        val i = conversations.indexOfFirst { it.id == activeConvId }
        if (i >= 0) {
            val cur = conversations[i]
            val newTitle = if (cur.title == "新对话" && msg.role == "user") msg.text.replace("\n", " ").take(18) else cur.title
            conversations[i] = cur.copy(title = newTitle, messages = cur.messages + msg, updatedAt = System.currentTimeMillis())
        }
    }

    fun deleteConversation(id: String) {
        conversations.removeAll { it.id == id }
        if (conversations.isEmpty()) {
            val fresh = AiConversation(title = "新对话", thinkingLevel = defaultThinkingLevel)
            conversations.add(fresh)
            activeConvId = fresh.id
        } else if (activeConvId == id) {
            activeConvId = conversations.first().id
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
