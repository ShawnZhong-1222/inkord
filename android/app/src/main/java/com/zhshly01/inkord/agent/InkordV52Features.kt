package com.zhshly01.inkord

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.Base64
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.Photo
import androidx.compose.material.icons.outlined.ShoppingCart
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.UUID
import kotlin.math.abs
import kotlin.math.min
import kotlin.math.roundToInt

// MARK: - 0. Appearance Mode, 5 Themes (Synced to Widget), Standard Recipe Template, Image Ops & Recurrence

enum class AndroidAppearanceMode(val key: String, val label: String) {
    SYSTEM("system", "跟随系统"),
    LIGHT("light", "浅色"),
    DARK("dark", "深色");

    companion object {
        fun fromKey(k: String): AndroidAppearanceMode = entries.firstOrNull { it.key == k } ?: SYSTEM
    }
}

enum class AndroidThemeStyle(
    val key: String,
    val label: String,
    val swatchHex: Long,
    val darkPrimaryHex: Long,
    val lightPrimaryHex: Long,
    val darkBgHex: Long,
    val darkSurfaceHex: Long,
    val lightBgHex: Long
) {
    INK("ink", "木色工作室", 0xFFC18B50, 0xFFF4BF77, 0xFF855022, 0xFF211B16, 0xFF30251D, 0xFFF2E6D2),
    BAMBOO("bamboo", "青竹森绿", 0xFF298F66, 0xFF52C794, 0xFF1F8059, 0xFF211B16, 0xFF30251D, 0xFFF2E6D2),
    OCEAN("ocean", "深海蔚蓝", 0xFF2475DB, 0xFF6BB3FA, 0xFF1F70D6, 0xFF211B16, 0xFF30251D, 0xFFF2E6D2),
    AMBER("amber", "暖橘焦糖", 0xFFDB7529, 0xFFF59E47, 0xFFAA5316, 0xFF211B16, 0xFF30251D, 0xFFF2E6D2),
    PLUM("plum", "暮紫霞光", 0xFF8F57D1, 0xFFBD8FF5, 0xFF8547C7, 0xFF211B16, 0xFF30251D, 0xFFF2E6D2);

    fun toColorScheme(dark: Boolean): ColorScheme = if (dark) {
        darkColorScheme(
            primary = Color(darkPrimaryHex),
            onPrimary = Color(0xFF211B16),
            secondary = Color(0xFFC7AE92),
            background = Color(darkBgHex),
            surface = Color(darkSurfaceHex),
            surfaceContainer = Color(0xFF30251D), surfaceContainerHigh = Color(0xFF403126), surfaceContainerHighest = Color(0xFF403126), surfaceContainerLow = Color(0xFF30251D), surfaceContainerLowest = Color(0xFF211B16),
            surfaceVariant = Color(0xFF403126),
            onBackground = Color(0xFFF8EAD4),
            onSurface = Color(0xFFF8EAD4),
            onSurfaceVariant = Color(0xFFC7AE92),
            outline = Color(0xFF806044)
        )
    } else {
        lightColorScheme(
            primary = Color(lightPrimaryHex),
            onPrimary = Color(0xFFFFF5DF),
            secondary = Color(0xFF6B513A),
            background = Color(lightBgHex),
            surface = Color(0xFFFFF5DF),
            surfaceContainer = Color(0xFFFFF5DF), surfaceContainerHigh = Color(0xFFE8D3B2), surfaceContainerHighest = Color(0xFFE8D3B2), surfaceContainerLow = Color(0xFFFFF5DF), surfaceContainerLowest = Color(0xFFF2E6D2),
            surfaceVariant = Color(0xFFE8D3B2),
            onBackground = Color(0xFF2B2016),
            onSurface = Color(0xFF2B2016),
            onSurfaceVariant = Color(0xFF6B513A),
            outline = Color(0xFFB38A5B)
        )
    }

    companion object {
        fun fromKey(k: String): AndroidThemeStyle = entries.firstOrNull { it.key == k } ?: INK
    }
}

object AndroidKitchenRecipeTemplate {
    val standardMarkdown: String = """
        ## 基本信息
        - 分类：家常菜 / 炒菜
        - 份量：1~2 人份
        - 耗时：约 15 分钟

        ## 食材
        | 食材 | 用量 | 备注 |
        | --- | --- | --- |
        | 主料 | 适量 | 洗净切配 |
        | 辅料 | 适量 | 备用 |

        ## 调味料
        | 调味料 | 用量 | 备注 |
        | --- | --- | --- |
        | 生抽 | 1 勺 | 提鲜调味 |
        | 盐 | 适量 | 出锅前调味 |
        | 食用油 | 适量 | 炒制用 |

        ## 制作步骤
        1. **准备食材：** 主料与辅料洗净切配备用。
        2. **炒香配料：** 起锅热油，下入蒜片/配料炒出香味。
        3. **烹制主料：** 下入主料翻炒至熟透，按顺序加入调味料。
        4. **收汁出锅：** 翻炒均匀后盛出装盘。

        ## 关键技巧
        - 火候与调味关键点写在这里。
    """.trimIndent()

    val promptRuleBlock: String = """
        【墨序小厨房通用食谱模版（写/改食谱时必须严格遵循）】
        1. ingredients 参数只放主辅食材（顿号分隔，如 土豆2个、尖椒3根、猪肉末200g、大蒜3瓣），方便一键生成买菜清单；调味料放在 recipe 表格中。
        2. recipe 参数必须严格按以下 5 个固定二级标题与表格格式输出，不可随意删减模块或换格式：
        ## 基本信息
        - 分类：<主分类 / 细分>
        - 份量：<如 1~2 人份>
        - 耗时：<如 约 15 分钟>

        ## 食材
        | 食材 | 用量 | 备注 |
        | --- | --- | --- |
        | 食材名 | 用量 | 处理方式 |

        ## 调味料
        | 调味料 | 用量 | 备注 |
        | --- | --- | --- |
        | 调味料名 | 用量 | 用途 |

        ## 制作步骤
        1. **步骤小标题：** 具体做法说明。
        2. **步骤小标题：** 具体做法说明。

        ## 关键技巧
        - 核心火候/调味/避坑要点。
    """.trimIndent()
}

data class ImageInspectInfo(val width: Int, val height: Int, val sizeKB: Int, val orientation: String)

object AndroidImageProcessor {
    fun decodeBase64Bytes(b64: String): ByteArray? = runCatching { Base64.decode(b64, Base64.DEFAULT) }.getOrNull()

    fun inspectBytes(bytes: ByteArray): ImageInspectInfo? {
        val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)
        val w = opts.outWidth
        val h = opts.outHeight
        if (w <= 0 || h <= 0) return null
        val orient = when {
            abs(w - h) <= maxOf(w, h) / 12 -> "方形"
            w > h -> "横图"
            else -> "竖图"
        }
        return ImageInspectInfo(w, h, maxOf(1, (bytes.size / 1024.0).roundToInt()), orient)
    }

    fun compressForDishCover(bytes: ByteArray, cropSquare: Boolean = false, maxSide: Int = 480, quality: Int = 78): String? {
        val raw = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: return null
        val cropped = if (cropSquare) {
            val side = minOf(raw.width, raw.height)
            val x = (raw.width - side) / 2
            val y = (raw.height - side) / 2
            Bitmap.createBitmap(raw, x, y, side, side)
        } else raw
        val scale = min(1f, maxSide.toFloat() / maxOf(cropped.width, cropped.height).toFloat())
        val w = maxOf(1, (cropped.width * scale).roundToInt())
        val h = maxOf(1, (cropped.height * scale).roundToInt())
        val scaled = if (scale < 1f) Bitmap.createScaledBitmap(cropped, w, h, true) else cropped
        val out = ByteArrayOutputStream()
        scaled.compress(Bitmap.CompressFormat.JPEG, quality, out)
        return Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP)
    }

    fun compressForWikiBytes(bytes: ByteArray, maxSide: Int = 1440, quality: Int = 82): ByteArray? {
        val raw = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: return null
        val scale = min(1f, maxSide.toFloat() / maxOf(raw.width, raw.height).toFloat())
        val w = maxOf(1, (raw.width * scale).roundToInt())
        val h = maxOf(1, (raw.height * scale).roundToInt())
        val scaled = if (scale < 1f) Bitmap.createScaledBitmap(raw, w, h, true) else raw
        val out = ByteArrayOutputStream()
        scaled.compress(Bitmap.CompressFormat.JPEG, quality, out)
        return out.toByteArray()
    }
}

object AndroidRecurrence {
    fun nextRecurringDueDate(fromDue: String, repeatEveryDays: Int, referenceToday: String = InkFmt.todayString()): String {
        val step = maxOf(1, repeatEveryDays)
        val tz = TimeZone.getTimeZone("Asia/Shanghai")
        val fmt = SimpleDateFormat("yyyy-MM-dd", Locale.US).apply { timeZone = tz }
        val cal = Calendar.getInstance(tz)
        val baseDate = runCatching { if (fromDue.length == 10) fmt.parse(fromDue) else null }.getOrNull()
            ?: runCatching { fmt.parse(referenceToday) }.getOrNull()
            ?: Date()
        cal.time = baseDate
        do {
            cal.add(Calendar.DAY_OF_YEAR, step)
        } while (fmt.format(cal.time) <= referenceToday)
        return fmt.format(cal.time)
    }
}

data class AndroidCalendarOccurrence(
    val key: String,
    val reminder: ReminderItem,
    val isProjectedCycle: Boolean
)

object AndroidReminderCalendarProjector {
    private val tz: TimeZone = TimeZone.getTimeZone("Asia/Shanghai")
    private fun fmt(): SimpleDateFormat = SimpleDateFormat("yyyy-MM-dd", Locale.US).apply { timeZone = tz }

    fun dayString(year: Int, month: Int, day: Int): String = String.format(Locale.US, "%04d-%02d-%02d", year, month, day)

    fun monthGrid(year: Int, month: Int): List<Int?> {
        val cal = Calendar.getInstance(tz).apply {
            set(Calendar.YEAR, year); set(Calendar.MONTH, month - 1); set(Calendar.DAY_OF_MONTH, 1)
            set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
        }
        val maxDays = cal.getActualMaximum(Calendar.DAY_OF_MONTH)
        val wd = cal.get(Calendar.DAY_OF_WEEK) // 1=Sun, 2=Mon..7=Sat
        val lead = (wd + 5) % 7
        val cells = MutableList<Int?>(lead) { null }
        for (d in 1..maxDays) cells.add(d)
        while (cells.size % 7 != 0) cells.add(null)
        return cells
    }

    fun occurrences(dayStr: String, reminders: List<ReminderItem>): List<AndroidCalendarOccurrence> {
        val f = fmt()
        val targetMs = runCatching { f.parse(dayStr)?.time }.getOrNull() ?: return emptyList()
        val out = mutableListOf<AndroidCalendarOccurrence>()
        for (rem in reminders) {
            if (rem.done) continue
            if (rem.dueDate == dayStr) {
                out.add(AndroidCalendarOccurrence("${rem.id}::exact", rem, false))
                continue
            }
            if (rem.repeatEveryDays > 0 && rem.dueDate.length == 10) {
                val baseMs = runCatching { f.parse(rem.dueDate)?.time }.getOrNull() ?: continue
                val diffDays = ((targetMs - baseMs) / 86_400_000L).toInt()
                if (diffDays > 0 && diffDays % rem.repeatEveryDays == 0) {
                    out.add(AndroidCalendarOccurrence("${rem.id}::proj::$dayStr", rem, true))
                }
            }
        }
        return out.sortedWith(compareBy<AndroidCalendarOccurrence> { it.reminder.dueTime.ifBlank { "99:99" } }
            .thenBy { it.isProjectedCycle }
            .thenBy { it.reminder.title })
    }

    fun markedDays(year: Int, month: Int, reminders: List<ReminderItem>): Set<String> {
        val f = fmt()
        val cal = Calendar.getInstance(tz).apply {
            set(Calendar.YEAR, year); set(Calendar.MONTH, month - 1); set(Calendar.DAY_OF_MONTH, 1)
            set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
        }
        val firstMs = cal.timeInMillis
        val maxDays = cal.getActualMaximum(Calendar.DAY_OF_MONTH)
        val lastCal = (cal.clone() as Calendar).apply { set(Calendar.DAY_OF_MONTH, maxDays) }
        val lastMs = lastCal.timeInMillis
        val prefix = String.format(Locale.US, "%04d-%02d-", year, month)
        val res = linkedSetOf<String>()
        for (rem in reminders) {
            if (rem.done || rem.dueDate.length != 10) continue
            if (rem.dueDate.startsWith(prefix)) res.add(rem.dueDate)
            val step = rem.repeatEveryDays
            if (step > 0) {
                val baseMs = runCatching { f.parse(rem.dueDate)?.time }.getOrNull() ?: continue
                if (baseMs <= lastMs) {
                    val curCal = Calendar.getInstance(tz).apply { timeInMillis = baseMs }
                    if (baseMs < firstMs) {
                        val diff = ((firstMs - baseMs) / 86_400_000L).toInt()
                        val jumps = (diff + step - 1) / step
                        curCal.add(Calendar.DAY_OF_YEAR, jumps * step)
                    } else {
                        curCal.add(Calendar.DAY_OF_YEAR, step)
                    }
                    while (curCal.timeInMillis <= lastMs) {
                        res.add(f.format(curCal.time))
                        curCal.add(Calendar.DAY_OF_YEAR, step)
                    }
                }
            }
        }
        return res
    }
}

object AndroidAutoSyncClock {
    fun isScheduledBackupDue(
        enabled: Boolean,
        mode: String,
        hour: Int,
        minute: Int,
        intervalHours: Int,
        lastSyncMs: Long,
        nowMs: Long = System.currentTimeMillis()
    ): Boolean {
        if (!enabled) return false
        return if (mode == "interval") {
            val ivMs = maxOf(1, intervalHours) * 3600_000L
            lastSyncMs <= 0L || (nowMs - lastSyncMs) >= ivMs
        } else {
            val tz = TimeZone.getTimeZone("Asia/Shanghai")
            val cal = Calendar.getInstance(tz).apply {
                timeInMillis = nowMs
                set(Calendar.HOUR_OF_DAY, hour)
                set(Calendar.MINUTE, minute)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            val todayTarget = cal.timeInMillis
            nowMs >= todayTarget && (lastSyncMs <= 0L || lastSyncMs < todayTarget)
        }
    }
}

// MARK: - 1. Parcel SMS Smart Extractor (1:1 with iOS ParcelSMSParser)

data class ParcelParseResult(val title: String, val note: String, val matched: Boolean)

object AndroidParcelSMSParser {
    private val codePatterns = listOf(
        Regex("""(?:取件码|取货码|提货码|提取码|凭码|凭|验证码)[：:\s为是]*([A-Za-z0-9]{1,3}(?:-[A-Za-z0-9]{1,5}){1,3})"""),
        Regex("""(?:取件码|取货码|提货码|提取码|凭码|凭)[：:\s为是]*([A-Za-z]?\d{4,8})"""),
        Regex("""\b(\d{1,2}-\d{1,2}-\d{3,5})\b"""),
        Regex("""\b([A-Za-z]\d{3,6})\b""")
    )
    private val stationPatterns = listOf(
        Regex("""(?:到|至|在|已到达|已放入)([^\s，。,；;！!？?【】\[\]()（）]{2,20}(?:驿站|菜鸟|丰巢|快递柜|速递易|妈妈驿站|兔喜|代收点|快递点|物业|门卫|北门|南门|东门|西门|店))"""),
        Regex("""【([^】]{2,16})】""")
    )

    fun parse(rawText: String): ParcelParseResult {
        val trimmed = rawText.trim()
        if (trimmed.isEmpty()) return ParcelParseResult("", "", false)

        val code = codePatterns.firstNotNullOfOrNull { rx -> rx.find(trimmed)?.groupValues?.getOrNull(1)?.trim()?.takeIf { it.isNotEmpty() } } ?: ""
        val station = stationPatterns.firstNotNullOfOrNull { rx -> rx.find(trimmed)?.groupValues?.getOrNull(1)?.trim()?.takeIf { it.isNotEmpty() } } ?: ""

        return if (code.isNotEmpty()) {
            val prefix = station.ifBlank { "快递取件" }
            ParcelParseResult("$prefix · 取件码 $code", trimmed, true)
        } else {
            ParcelParseResult(trimmed.take(80), if (trimmed.length > 80) trimmed else "", false)
        }
    }
}

// MARK: - 2. AI Context Window Budget & Token Estimator (1:1 with iOS ContextWindowBudget)

data class ContextUsageSnapshot(
    val usedTokens: Int,
    val maxTokens: Int,
    val isMeasured: Boolean
) {
    val ratio: Float get() = if (maxTokens > 0) (usedTokens.toFloat() / maxTokens.toFloat()).coerceIn(0f, 1f) else 0f
    val percentInt: Int get() = (ratio * 100f).roundToInt()
    val shortLabel: String get() = "${fmtK(usedTokens)}/${fmtK(maxTokens)} · $percentInt%"

    companion object {
        fun fmtK(n: Int): String = when {
            n >= 1_000_000 -> String.format(Locale.US, "%.1fM", n / 1_000_000.0)
            n >= 1_000 -> String.format(Locale.US, "%.1fk", n / 1_000.0)
            else -> "$n"
        }
    }
}

object AndroidContextBudget {
    fun maxTokens(model: String, provider: AiProviderMode): Int {
        val m = model.lowercase(Locale.US)
        return when {
            m.contains("gemini-2.5") || m.contains("gemini-2.0") || m.contains("gemini-1.5") -> 1_000_000
            m.contains("gpt-4.1") || m.contains("gpt-5") -> 400_000
            m.contains("claude") -> 200_000
            m.contains("deepseek") || m.contains("qwen") || m.contains("kimi") -> 128_000
            provider == AiProviderMode.GEMINI -> 1_000_000
            else -> 128_000
        }
    }

    fun estimateTokens(text: String): Int {
        if (text.isEmpty()) return 0
        var cjk = 0
        var other = 0
        for (ch in text) {
            val code = ch.code
            if (code in 0x4E00..0x9FFF || code in 0x3400..0x4DBF || code in 0x3000..0x303F || code in 0xFF00..0xFFEF) cjk++ else other++
        }
        return maxOf(1, (cjk * 0.72 + other * 0.28).toInt())
    }

    fun estimateConversation(
        systemPromptLen: Int,
        conv: AiConversation,
        model: String,
        provider: AiProviderMode
    ): ContextUsageSnapshot {
        val limit = maxTokens(model, provider)
        val startIdx = min(conv.messages.size, maxOf(0, conv.compactedBeforeCount))
        var est = (systemPromptLen * 0.5).toInt() + 600
        if (conv.compactedSummary.isNotBlank()) est += estimateTokens(conv.compactedSummary) + 40
        conv.messages.drop(startIdx).forEach { m ->
            est += estimateTokens(m.text) + 12
            if (m.reasoning.isNotBlank()) est += min(400, estimateTokens(m.reasoning) / 4)
            m.traces.forEach { est += estimateTokens(it.summary) + 20 }
        }
        return if (conv.lastPromptTokens > 0) {
            ContextUsageSnapshot(maxOf(conv.lastPromptTokens, est), limit, conv.lastPromptTokens >= est)
        } else {
            ContextUsageSnapshot(est, limit, false)
        }
    }
}

// MARK: - 3. AI Three-Tier Memory OS Models (1:1 with iOS AgentMemoryAndContext)

data class AgentMemoryItem(
    val id: String = "mem_${UUID.randomUUID().toString().take(8)}",
    val category: String = "偏好",
    val content: String,
    val updatedAt: Long = System.currentTimeMillis(),
    val pinned: Boolean = false,
    val source: String = "tool"
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id); put("category", category); put("content", content)
        put("updatedAt", updatedAt); put("pinned", pinned); put("source", source)
    }

    companion object {
        fun fromJson(o: JSONObject): AgentMemoryItem = AgentMemoryItem(
            id = o.optString("id", "mem_${UUID.randomUUID().toString().take(8)}"),
            category = o.optString("category", "偏好"),
            content = o.optString("content", ""),
            updatedAt = o.optLong("updatedAt", System.currentTimeMillis()),
            pinned = o.optBoolean("pinned", false),
            source = o.optString("source", "tool")
        )
    }
}

data class AgentEpisodeCard(
    val id: String = "ep_${UUID.randomUUID().toString().take(8)}",
    val day: String = InkFmt.todayString(),
    val topic: String,
    val summary: String,
    val decisions: List<String> = emptyList(),
    val openTodos: List<String> = emptyList(),
    val createdAt: Long = System.currentTimeMillis()
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id); put("day", day); put("topic", topic); put("summary", summary)
        put("decisions", JSONArray(decisions)); put("openTodos", JSONArray(openTodos))
        put("createdAt", createdAt)
    }

    companion object {
        fun fromJson(o: JSONObject): AgentEpisodeCard {
            val dec = mutableListOf<String>()
            o.optJSONArray("decisions")?.let { a -> for (i in 0 until a.length()) a.optString(i).takeIf { it.isNotBlank() }?.let { dec.add(it) } }
            val td = mutableListOf<String>()
            o.optJSONArray("openTodos")?.let { a -> for (i in 0 until a.length()) a.optString(i).takeIf { it.isNotBlank() }?.let { td.add(it) } }
            return AgentEpisodeCard(
                id = o.optString("id", "ep_${UUID.randomUUID().toString().take(8)}"),
                day = o.optString("day", InkFmt.todayString()),
                topic = o.optString("topic", "话题纪要"),
                summary = o.optString("summary", ""),
                decisions = dec,
                openTodos = td,
                createdAt = o.optLong("createdAt", System.currentTimeMillis())
            )
        }
    }
}

object AndroidMemoryScorer {
    private val splitRx = Regex("[^\\p{L}\\p{N}]+")

    fun tokens(raw: String): List<String> {
        val low = raw.lowercase(Locale.US)
        val out = linkedSetOf<String>()
        low.split(splitRx).filter { it.length >= 2 }.forEach { out.add(it) }
        val cjk = low.filter { it.code in 0x4E00..0x9FFF }
        if (cjk.length >= 2) {
            for (i in 0 until cjk.length - 1) out.add(cjk.substring(i, i + 2))
        }
        return out.toList()
    }

    fun score(queryTokens: List<String>, haystack: String): Int {
        if (queryTokens.isEmpty()) return 0
        val low = haystack.lowercase(Locale.US)
        var hits = 0
        for (tk in queryTokens) {
            if (low.contains(tk)) hits += if (tk.length >= 3) 3 else 2
        }
        return hits
    }
}

// MARK: - 4. Kitchen Grocery Merger + Dish Vector Art Cover + Photo Lightbox

object AndroidKitchenGroceryBuilder {
    fun buildGroceryItems(dishes: List<KitchenDish>): List<String> {
        val seen = linkedSetOf<String>()
        val out = mutableListOf<String>()
        val splitRx = Regex("[、，,;；\r\n]+")
        for (d in dishes) {
            for (raw in d.ingredients.split(splitRx)) {
                val item = raw.trim()
                if (item.isNotEmpty() && seen.add(item.lowercase(Locale.US))) {
                    out.add(item)
                }
            }
        }
        return out
    }
}

@Composable
fun DishArtCover(dish: KitchenDish, sizeDp: Int = 60, cornerDp: Int = 12) {
    val (colors, icon) = when (dish.category) {
        "荤菜" -> listOf(Color(0xFFE65C38), Color(0xFFAD2E24)) to Icons.Filled.LocalFireDepartment
        "素菜" -> listOf(Color(0xFF38AD6B), Color(0xFF1E7A4D)) to Icons.Filled.Eco
        "汤羹" -> listOf(Color(0xFFF0A333), Color(0xFFC76B1E)) to Icons.Filled.SoupKitchen
        "主食" -> listOf(Color(0xFFD68F3D), Color(0xFF9E5C24)) to Icons.Filled.RiceBowl
        "甜品饮品" -> listOf(Color(0xFFDB6194), Color(0xFF9E3370)) to Icons.Filled.Cake
        "夜宵" -> listOf(Color(0xFF5761AD), Color(0xFF2E336B)) to Icons.Filled.NightlightRound
        else -> listOf(Color(0xFFEB7A33), Color(0xFFBD471F)) to Icons.Filled.Restaurant
    }
    Box(
        modifier = Modifier
            .size(sizeDp.dp)
            .clip(StudioPixel)
            .background(Brush.linearGradient(colors)),
        contentAlignment = Alignment.Center
    ) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Icon(icon, contentDescription = null, tint = Color.White.copy(alpha = 0.95f), modifier = Modifier.size((sizeDp * 0.36f).dp))
            if (sizeDp >= 52) {
                Text(dish.name.take(2), fontSize = maxOf(9f, sizeDp * 0.17f).sp, fontWeight = FontWeight.Bold, color = Color.White.copy(alpha = 0.92f), maxLines = 1)
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DishPhotoLightboxDialog(
    dish: KitchenDish,
    onReplacePhoto: () -> Unit,
    onEditDish: () -> Unit = {},
    onAddToCart: () -> Unit = {},
    onAddGroceries: () -> Unit = {},
    onDismiss: () -> Unit
) {
    val bmp = remember(dish.imageBase64) {
        dish.imageBase64?.let { b64 ->
            runCatching {
                val bytes = Base64.decode(b64, Base64.DEFAULT)
                BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
            }.getOrNull()
        }
    }
    val ingredientItems = remember(dish.ingredients) {
        AndroidKitchenGroceryBuilder.buildGroceryItems(listOf(dish))
    }
    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Scaffold(
            topBar = {
                CenterAlignedTopAppBar(
                    title = { Text(dish.name, fontWeight = FontWeight.Bold, fontSize = 17.sp) },
                    actions = { TextButton(onClick = onDismiss) { Text("完成", fontWeight = FontWeight.SemiBold) } }
                )
            },
            containerColor = MaterialTheme.colorScheme.background
        ) { pad ->
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(pad)
                    .verticalScroll(rememberScrollState())
                    .padding(horizontal = 14.dp, vertical = 12.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                // Hero Photo + Photo Replace Button
                InkGroupCard {
                    Column(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        if (bmp != null) {
                            Image(
                                bitmap = bmp.asImageBitmap(),
                                contentDescription = dish.name,
                                contentScale = ContentScale.Fit,
                                modifier = Modifier.fillMaxWidth().heightIn(max = 260.dp).clip(StudioPixel)
                            )
                        } else {
                            DishArtCover(dish = dish, sizeDp = 160, cornerDp = 24)
                            Text("暂未上传实拍成品图，可从相册选一张图作为封面", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                        OutlinedButton(
                            onClick = { onDismiss(); onReplacePhoto() },
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            Icon(Icons.Outlined.Photo, contentDescription = null, modifier = Modifier.size(16.dp))
                            Spacer(Modifier.width(6.dp))
                            Text(if (dish.imageBase64.isNullOrBlank()) "从相册选成品图" else "更换封面图", fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                        }
                    }
                }

                // Title + Quick Actions
                InkGroupCard {
                    Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(dish.name, fontWeight = FontWeight.Bold, fontSize = 20.sp)
                        Text(
                            dish.category, fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.clip(StudioPixel).background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.08f)).padding(horizontal = 8.dp, vertical = 3.dp)
                        )
                        if (dish.favorite) {
                            Icon(Icons.Filled.Favorite, contentDescription = null, tint = Color(0xFFEC4899), modifier = Modifier.size(16.dp))
                        }
                    }
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Button(
                            onClick = { onAddToCart(); onDismiss() },
                            modifier = Modifier.weight(1f)
                        ) {
                            Icon(Icons.Filled.AddCircle, contentDescription = null, modifier = Modifier.size(16.dp))
                            Spacer(Modifier.width(5.dp))
                            Text("加入点菜", fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                        }
                        OutlinedButton(
                            onClick = { onDismiss(); onEditDish() },
                            modifier = Modifier.weight(1f)
                        ) {
                            Icon(Icons.Outlined.Edit, contentDescription = null, modifier = Modifier.size(16.dp))
                            Spacer(Modifier.width(5.dp))
                            Text("编辑食谱", fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                        }
                    }
                }

                // Required Ingredients Card
                InkGroupCard {
                    Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        Text("所需食材", fontWeight = FontWeight.Bold, fontSize = 16.sp, modifier = Modifier.weight(1f))
                        if (ingredientItems.isNotEmpty()) {
                            OutlinedButton(
                                onClick = onAddGroceries,
                                contentPadding = PaddingValues(horizontal = 10.dp, vertical = 4.dp)
                            ) {
                                Icon(Icons.Outlined.ShoppingCart, contentDescription = null, modifier = Modifier.size(14.dp))
                                Spacer(Modifier.width(4.dp))
                                Text("加入买菜清单", fontSize = 11.sp, fontWeight = FontWeight.SemiBold)
                            }
                        }
                    }
                    if (ingredientItems.isEmpty()) {
                        Text("暂未填写所需食材，可点上方「编辑食谱」补充，或直接让「墨序 AI」帮你写入。", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    } else {
                        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            ingredientItems.chunked(2).forEach { pair ->
                                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                    pair.forEach { item ->
                                        Text(
                                            item,
                                            fontSize = 12.sp,
                                            fontWeight = FontWeight.Medium,
                                            modifier = Modifier
                                                .weight(1f)
                                                .clip(StudioPixel)
                                                .background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.06f))
                                                .padding(horizontal = 10.dp, vertical = 7.dp)
                                        )
                                    }
                                    if (pair.size == 1) Spacer(Modifier.weight(1f))
                                }
                            }
                        }
                    }
                }

                // Complete Recipe Card
                InkGroupCard {
                    Text("完整食谱与做法", fontWeight = FontWeight.Bold, fontSize = 16.sp)
                    val cleanNotes = dish.notes.trim()
                    if (cleanNotes.isEmpty()) {
                        Text("这道菜还没有记录完整食谱步骤。", fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        Text("点上方「编辑食谱」填写，或在「AI」页直接说：帮我把「${dish.name}」的完整食谱写进小厨房。", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    } else {
                        SimpleMarkdownView(cleanNotes)
                    }
                }
            }
        }
    }
}

// MARK: - 5. Cross-Platform Ledger JSON / CSV Export & Import (100% Compatible with iOS Inkord)

object AndroidLedgerCodec {
    fun exportJson(repo: InkordRepository): String {
        val snap = JSONObject().apply {
            put("today", InkFmt.todayString())
            put("month", repo.selectedMonth)
            put("books", JSONArray().apply {
                repo.books.forEach { put(JSONObject().put("id", it.id).put("name", it.name).put("budget_cents", it.budgetCents)) }
            })
            put("accounts", JSONArray().apply {
                repo.accounts.forEach { put(JSONObject().put("id", it.id).put("name", it.name).put("kind", it.kind).put("balance_cents", it.balanceCents).put("exclude_assets", if (it.excludeAssets) 1 else 0)) }
            })
            put("entries", JSONArray().apply { repo.entries.forEach { put(it.toJson()) } })
        }
        return JSONObject().apply {
            put("version", "5.2.0")
            put("exportedAt", System.currentTimeMillis())
            put("snapshot", snap)
        }.toString(2)
    }

    fun exportCsv(repo: InkordRepository): String {
        val sb = StringBuilder()
        sb.append("日期,时间,类型,金额,主分类,子分类,账户,转入账户,账本,记录人,备注\n")
        val acctMap = repo.accounts.associateBy { it.id }
        val bookMap = repo.books.associateBy { it.id }
        repo.entries.forEach { e ->
            val kindCn = when (e.kind) { "income" -> "收入"; "transfer" -> "转账"; else -> "支出" }
            val cols = listOf(
                e.day, e.hm, kindCn, InkFmt.yuan(e.amountCents),
                e.categoryName, e.subcategoryName,
                acctMap[e.accountId]?.name ?: e.accountId,
                acctMap[e.toAccountId]?.name ?: e.toAccountId,
                bookMap[e.bookId]?.name ?: e.bookId,
                e.authorName,
                e.note
            ).map { "\"${it.replace("\"", "\"\"")}\"" }
            sb.append(cols.joinToString(",")).append("\n")
        }
        return sb.toString()
    }

    fun importEntries(raw: String, repo: InkordRepository): Int {
        val trimmed = raw.trim().removePrefix("\uFEFF")
        if (trimmed.startsWith("{") || trimmed.startsWith("[")) {
            val entriesArr = if (trimmed.startsWith("[")) {
                JSONArray(trimmed)
            } else {
                val root = JSONObject(trimmed)
                root.optJSONObject("snapshot")?.optJSONArray("entries")
                    ?: root.optJSONArray("entries")
                    ?: return 0
            }
            val map = linkedMapOf<String, LedgerEntry>()
            repo.entries.forEach { map[it.id] = it }
            var added = 0
            for (i in 0 until entriesArr.length()) {
                val o = entriesArr.optJSONObject(i) ?: continue
                val e = LedgerEntry.fromJson(o)
                if (!map.containsKey(e.id)) {
                    map[e.id] = e
                    added++
                }
            }
            if (added > 0) {
                repo.entries.clear()
                repo.entries.addAll(map.values.sortedWith(compareByDescending<LedgerEntry> { it.day }.thenByDescending { it.hm }))
                repo.persist()
            }
            return added
        }

        // CSV fallback (Inkord CSV or iCost CSV)
        val lines = trimmed.split(Regex("\r?\n")).filter { it.isNotBlank() }
        if (lines.size < 2) return 0
        var added = 0
        for (line in lines.drop(1)) {
            val cols = parseCsvLine(line)
            if (cols.size < 5) continue
            val day = cols.getOrNull(0)?.take(10)?.takeIf { it.contains("-") } ?: InkFmt.todayString()
            val kindRaw = cols.getOrNull(2).orEmpty()
            val kind = when { kindRaw.contains("收") -> "income"; kindRaw.contains("转") -> "transfer"; else -> "expense" }
            val amt = cols.getOrNull(3)?.replace(Regex("[^0-9.]"), "")?.toDoubleOrNull() ?: continue
            val cat = cols.getOrNull(4)?.ifBlank { "其他" } ?: "其他"
            val sub = cols.getOrNull(5).orEmpty()
            val acctName = cols.getOrNull(6).orEmpty()
            val note = cols.lastOrNull().orEmpty()
            val acctId = repo.accounts.firstOrNull { it.name == acctName }?.id ?: "wechat"
            if (repo.addLedgerEntry(kind, amt, cat, sub, acctId, "", day, note) != null) added++
        }
        return added
    }

    private fun parseCsvLine(line: String): List<String> {
        val out = mutableListOf<String>()
        val cur = StringBuilder()
        var inQuotes = false
        var i = 0
        while (i < line.length) {
            val c = line[i]
            if (c == '"') {
                if (inQuotes && i + 1 < line.length && line[i + 1] == '"') { cur.append('"'); i++ }
                else inQuotes = !inQuotes
            } else if (c == ',' && !inQuotes) {
                out.add(cur.toString().trim()); cur.clear()
            } else cur.append(c)
            i++
        }
        out.add(cur.toString().trim())
        return out
    }
}
