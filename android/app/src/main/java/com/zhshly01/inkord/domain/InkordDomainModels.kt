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


// MARK: - Navigation & Thinking Intensity

enum class InkTab(val label: String) {
    TODAY("今天"),
    LEDGER("记账"),
    AI("AI"),
    WIKI("知识库"),
    KITCHEN("小厨房")
}

data class StudioRoomRequest(val panel: InkTab, val section: String, val sequence: Long)

data class StudioChatContext(
    val room: InkTab,
    val badgeTitle: String,
    val contextPrompt: String,
    val quickPrompts: List<String>
)

data class StudioActionEcho(
    val zone: String,
    val label: String,
    val ts: Long = System.currentTimeMillis()
)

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

data class AiToolTrace(val name: String, val summary: String, val ok: Boolean) {
    fun toJson(): JSONObject = JSONObject().put("name", name).put("summary", summary).put("ok", ok)
    companion object {
        fun fromJson(o: JSONObject) = AiToolTrace(o.optString("name"), o.optString("summary"), o.optBoolean("ok", true))
    }
}

data class AiChatMsg(
    val id: String = UUID.randomUUID().toString(),
    val role: String,
    val text: String,
    val reasoning: String = "",
    val traces: List<AiToolTrace> = emptyList(),
    val attachmentNote: String? = null,
    val createdAt: Long = System.currentTimeMillis(),
    val learnedMemories: List<String> = emptyList()
) {
    val isTopicDivider: Boolean get() = role == "divider"

    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id); put("role", role); put("text", text); put("reasoning", reasoning)
        put("traces", JSONArray().apply { traces.forEach { put(it.toJson()) } })
        if (!attachmentNote.isNullOrBlank()) put("attachmentNote", attachmentNote)
        put("createdAt", createdAt)
        if (learnedMemories.isNotEmpty()) put("learnedMemories", JSONArray(learnedMemories))
    }

    companion object {
        fun fromJson(o: JSONObject): AiChatMsg {
            val tr = mutableListOf<AiToolTrace>()
            o.optJSONArray("traces")?.let { arr -> for (i in 0 until arr.length()) tr.add(AiToolTrace.fromJson(arr.getJSONObject(i))) }
            val lm = mutableListOf<String>()
            o.optJSONArray("learnedMemories")?.let { arr -> for (i in 0 until arr.length()) arr.optString(i).takeIf { it.isNotBlank() }?.let { lm.add(it) } }
            return AiChatMsg(
                id = o.optString("id", UUID.randomUUID().toString()),
                role = o.optString("role", "assistant"),
                text = o.optString("text", ""),
                reasoning = o.optString("reasoning", ""),
                traces = tr,
                attachmentNote = o.optString("attachmentNote").takeIf { it.isNotBlank() },
                createdAt = o.optLong("createdAt", System.currentTimeMillis()),
                learnedMemories = lm
            )
        }
    }
}

data class AiConversation(
    val id: String = "main_stream",
    val title: String = "小墨主线",
    val thinkingLevel: ThinkingLevel = ThinkingLevel.MEDIUM,
    val messages: List<AiChatMsg> = emptyList(),
    val compactedSummary: String = "",
    val compactedBeforeCount: Int = 0,
    val lastPromptTokens: Int = 0,
    val updatedAt: Long = System.currentTimeMillis()
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id); put("title", title); put("thinkingLevel", thinkingLevel.wireKey)
        put("messages", JSONArray().apply { messages.takeLast(400).forEach { put(it.toJson()) } })
        put("compactedSummary", compactedSummary)
        put("compactedBeforeCount", compactedBeforeCount)
        put("lastPromptTokens", lastPromptTokens)
        put("updatedAt", updatedAt)
    }

    companion object {
        fun fromJson(o: JSONObject): AiConversation {
            val msgs = mutableListOf<AiChatMsg>()
            o.optJSONArray("messages")?.let { arr -> for (i in 0 until arr.length()) msgs.add(AiChatMsg.fromJson(arr.getJSONObject(i))) }
            return AiConversation(
                id = o.optString("id", "main_stream"),
                title = o.optString("title", "小墨主线"),
                thinkingLevel = ThinkingLevel.parse(o.optString("thinkingLevel", "medium")) ?: ThinkingLevel.MEDIUM,
                messages = msgs,
                compactedSummary = o.optString("compactedSummary", ""),
                compactedBeforeCount = o.optInt("compactedBeforeCount", 0),
                lastPromptTokens = o.optInt("lastPromptTokens", 0),
                updatedAt = o.optLong("updatedAt", System.currentTimeMillis())
            )
        }
    }
}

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
