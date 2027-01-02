package com.zhshly01.inkord

import android.content.Context
import android.net.Uri
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

object InkordConfig {
    const val BASE_URL = "https://your-inkord-hub.example.com"
    val ALLOWED_HOSTS = setOf("your-inkord-hub.example.com")
}

data class TodoItem(
    val title: String,
    val kind: String,
    val time: String,
    val done: Boolean,
    val isToday: Boolean = false,
    val isOverdue: Boolean = false
)

data class MealEntry(
    val meal: String,
    val status: String,
    val attention: Boolean,
    val decide: Boolean,
    val dishes: List<Pair<String, Int>>
)

data class CalendarDayBadge(
    val day: String,
    val badge: String,
    val kind: String,
    val title: String
)

data class InkordSummary(
    val day: String,
    val weekday: String,
    val generatedAt: Long,
    val openTodoCount: Int,
    val todayOpenCount: Int = 0,
    val laterOpenCount: Int = 0,
    val doneTodoCount: Int,
    val eventCount: Int,
    val todoItems: List<TodoItem>,
    val meals: List<MealEntry>,
    val serverOk: Boolean,
    val serverStale: Boolean,
    val serverCpu: Int?,
    val serverRam: Int?,
    val alerts: List<String>,
    val calendarMarkedDays: List<String> = emptyList(),
    val calendarBadges: List<CalendarDayBadge> = emptyList(),
    val monthExpenseYuan: String = "0.00",
    val todayExpenseYuan: String = "0.00",
    val netAssetsYuan: String = "0.00",
    val budgetYuan: String = "0.00",
    val budgetPercent: Int = 0,
    val isOverBudget: Boolean = false
) {
    val shortDate: String
        get() {
            val parts = day.split("-")
            return if (parts.size == 3) "${parts[1]}/${parts[2]}" else day
        }

    val updatedTimeText: String
        get() {
            val fmt = SimpleDateFormat("HH:mm", Locale.CHINA)
            fmt.timeZone = TimeZone.getTimeZone("Asia/Shanghai")
            return fmt.format(Date(generatedAt))
        }

    companion object {
        fun parse(raw: String): InkordSummary? {
            return try {
                val root = JSONObject(raw)
                val day = root.optString("day", "")
                if (day.isBlank()) return null
                val weekday = root.optString("weekday", "")
                val generatedAt = root.optLong("generatedAt", System.currentTimeMillis())

                val todosObj = root.optJSONObject("todos") ?: return null
                val todoItems = mutableListOf<TodoItem>()
                val itemsArr = todosObj.optJSONArray("items")
                if (itemsArr != null) {
                    for (i in 0 until itemsArr.length()) {
                        val it = itemsArr.optJSONObject(i) ?: continue
                        todoItems.add(
                            TodoItem(
                                title = it.optString("title", ""),
                                kind = it.optString("kind", "todo"),
                                time = it.optString("time", ""),
                                done = it.optBoolean("done", false),
                                isToday = it.optBoolean("isToday", false),
                                isOverdue = it.optBoolean("isOverdue", false)
                            )
                        )
                    }
                }

                val kitchenObj = root.optJSONObject("kitchen") ?: return null
                val meals = mutableListOf<MealEntry>()
                val mealsArr = kitchenObj.optJSONArray("meals")
                if (mealsArr != null) {
                    for (i in 0 until mealsArr.length()) {
                        val m = mealsArr.optJSONObject(i) ?: continue
                        val dishes = mutableListOf<Pair<String, Int>>()
                        val dishArr = m.optJSONArray("dishes")
                        if (dishArr != null) {
                            for (j in 0 until dishArr.length()) {
                                val d = dishArr.optJSONObject(j) ?: continue
                                dishes.add(d.optString("name", "") to d.optInt("qty", 1))
                            }
                        }
                        meals.add(
                            MealEntry(
                                meal = m.optString("meal", "餐单"),
                                status = m.optString("status", ""),
                                attention = m.optBoolean("attention", false),
                                decide = m.optBoolean("decide", false),
                                dishes = dishes
                            )
                        )
                    }
                }

                val serverObj = root.optJSONObject("server") ?: return null
                val alerts = mutableListOf<String>()
                val alertsArr = serverObj.optJSONArray("alerts")
                if (alertsArr != null) {
                    for (i in 0 until alertsArr.length()) {
                        val a = alertsArr.optString(i, "")
                        if (a.isNotBlank()) alerts.add(a)
                    }
                }

                val calDays = mutableListOf<String>()
                root.optJSONArray("calendarMarkedDays")?.let { arr ->
                    for (i in 0 until arr.length()) {
                        val s = arr.optString(i, "")
                        if (s.isNotBlank()) calDays.add(s)
                    }
                }
                val calBadges = mutableListOf<CalendarDayBadge>()
                root.optJSONArray("calendarBadges")?.let { arr ->
                    for (i in 0 until arr.length()) {
                        val o = arr.optJSONObject(i) ?: continue
                        val d = o.optString("day", "")
                        val b = o.optString("badge", "")
                        if (d.isNotBlank() && b.isNotBlank()) {
                            calBadges.add(CalendarDayBadge(d, b, o.optString("kind", "event"), o.optString("title", "")))
                        }
                    }
                }

                val openCount = todosObj.optInt("openCount", 0)
                val todayCount = if (todosObj.has("todayOpenCount")) todosObj.optInt("todayOpenCount", 0) else todoItems.count { it.isToday }
                val laterCount = if (todosObj.has("laterOpenCount")) todosObj.optInt("laterOpenCount", 0) else maxOf(0, openCount - todayCount)
                val ledgerObj = root.optJSONObject("ledger")
                InkordSummary(
                    day = day,
                    weekday = weekday,
                    generatedAt = generatedAt,
                    openTodoCount = openCount,
                    todayOpenCount = todayCount,
                    laterOpenCount = laterCount,
                    doneTodoCount = todosObj.optInt("doneCount", 0),
                    eventCount = todosObj.optInt("eventCount", 0),
                    todoItems = todoItems,
                    meals = meals,
                    serverOk = serverObj.optBoolean("ok", false),
                    serverStale = serverObj.optBoolean("stale", true),
                    serverCpu = if (serverObj.isNull("cpu")) null else serverObj.optInt("cpu"),
                    serverRam = if (serverObj.isNull("ram")) null else serverObj.optInt("ram"),
                    alerts = alerts,
                    calendarMarkedDays = calDays,
                    calendarBadges = calBadges,
                    monthExpenseYuan = ledgerObj?.optString("monthExpenseYuan", "0.00") ?: "0.00",
                    todayExpenseYuan = ledgerObj?.optString("todayExpenseYuan", "0.00") ?: "0.00",
                    netAssetsYuan = ledgerObj?.optString("netAssetsYuan", "0.00") ?: "0.00",
                    budgetYuan = ledgerObj?.optString("budgetYuan", "0.00") ?: "0.00",
                    budgetPercent = ledgerObj?.optInt("budgetPercent", 0) ?: 0,
                    isOverBudget = ledgerObj?.optBoolean("isOverBudget", false) ?: false
                )
            } catch (_: Exception) {
                null
            }
        }
    }
}

object InkordStore {
    private const val PREFS_NAME = "inkord_widget_store"
    private const val KEY_JSON = "summary_v1"

    fun save(context: Context, rawJson: String): Boolean {
        if (InkordSummary.parse(rawJson) == null) return false
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_JSON, rawJson)
            .apply()
        return true
    }

    fun load(context: Context): InkordSummary? {
        val raw = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getString(KEY_JSON, null) ?: return null
        return InkordSummary.parse(raw)
    }
}

object InkordRoutes {
    fun buildDeepLinkUri(path: String): Uri {
        return Uri.Builder()
            .scheme("inkord")
            .authority("open")
            .appendQueryParameter("path", path)
            .build()
    }

    fun resolveTargetUrl(uri: Uri?): String? {
        if (uri == null || !uri.scheme.equals("inkord", ignoreCase = true)) return null
        val path = uri.getQueryParameter("path")?.trim() ?: "/wiki/today"
        if (!path.startsWith("/") || path.startsWith("//") || path.contains("..") || path.contains("\\")) {
            return null
        }
        return InkordConfig.BASE_URL + path
    }
}
