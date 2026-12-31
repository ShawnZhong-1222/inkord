package com.zhshly01.inkord

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import android.os.Build
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.text.style.RelativeSizeSpan
import android.text.style.StyleSpan
import android.widget.RemoteViews
import androidx.core.content.ContextCompat
import java.util.Calendar
import java.util.TimeZone

// MARK: - Shared Widget Theme Palette & Rich-Text Spannable Builders (4 Android Home Widgets)

internal data class InkWidgetPalette(
    val isDark: Boolean,
    val bgColor: Int,
    val cardColor: Int,
    val pillColor: Int,
    val primaryText: Int,
    val mutedText: Int,
    val accentColor: Int,
    val onAccentColor: Int,
    val okColor: Int,
    val warnColor: Int
)

internal object InkWidgetStyle {
    fun resolve(context: Context): InkWidgetPalette {
        val prefs = context.getSharedPreferences("inkord_v5_prefs", Context.MODE_PRIVATE)
        val mode = AndroidAppearanceMode.fromKey(prefs.getString("appearance_mode", "system") ?: "system")
        val theme = AndroidThemeStyle.fromKey(prefs.getString("theme_style", "ink") ?: "ink")
        val isSystemDark = (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
        val isDark = when (mode) {
            AndroidAppearanceMode.DARK -> true
            AndroidAppearanceMode.LIGHT -> false
            AndroidAppearanceMode.SYSTEM -> isSystemDark
        }
        return InkWidgetPalette(
            isDark = isDark,
            bgColor = (if (isDark) theme.darkBgHex else theme.lightBgHex).toInt(),
            cardColor = (if (isDark) theme.darkSurfaceHex else 0xFFFFF5DFL).toInt(),
            pillColor = (if (isDark) 0xFF403126L else 0xFFE8D3B2L).toInt(),
            primaryText = (if (isDark) 0xFFF8EAD4L else 0xFF2B2016L).toInt(),
            mutedText = (if (isDark) 0xFFC7AE92L else 0xFF6B513AL).toInt(),
            accentColor = (if (isDark) theme.darkPrimaryHex else theme.lightPrimaryHex).toInt(),
            onAccentColor = (if (isDark) 0xFF0A0D0CL else 0xFFFFFFFFL).toInt(),
            okColor = (if (isDark) 0xFF56C988L else 0xFF1E8750L).toInt(),
            warnColor = (if (isDark) 0xFFEF6C5BL else 0xFFC6362BL).toInt()
        )
    }

    fun pixelBackdrop(views: RemoteViews, p: InkWidgetPalette) {
        val b = android.graphics.Bitmap.createBitmap(384, 224, android.graphics.Bitmap.Config.ARGB_8888)
        val canvas = android.graphics.Canvas(b)
        val paint = android.graphics.Paint().apply { isAntiAlias = false }
        canvas.drawColor(p.bgColor)
        val edge = if (p.isDark) 0xFF806044.toInt() else 0xFFB38A5B.toInt()
        paint.color = edge
        paint.alpha = 50
        for (y in 0 until 224 step 24) {
            canvas.drawRect(0f,y.toFloat(),384f,y+1f,paint)
            for (x in (if(y / 24 % 2 == 0) 0 else -32) until 384 step 64) {
                canvas.drawRect(x.toFloat(),y.toFloat(),x+1f,y+24f,paint)
            }
        }
        paint.alpha = 255; paint.color = edge
        canvas.drawRect(5f,2f,379f,5f,paint); canvas.drawRect(5f,219f,379f,222f,paint)
        canvas.drawRect(2f,5f,5f,219f,paint); canvas.drawRect(379f,5f,382f,219f,paint)
        paint.color = p.accentColor
        for (x in listOf(6f,366f)) for (y in listOf(6f,206f)) {
            canvas.drawRect(x,y,x+12,y+3,paint); canvas.drawRect(x,y,x+3,y+12,paint)
            canvas.drawRect(x+6,y+6,x+9,y+9,paint)
        }
        views.setImageViewBitmap(R.id.widgetPixelBackdrop,b)
    }

    fun tintBg(views: RemoteViews, viewId: Int, colorInt: Int) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            views.setColorStateList(viewId, "setBackgroundTintList", ColorStateList.valueOf(colorInt))
        } else {
            views.setInt(viewId, "setBackgroundColor", colorInt)
        }
    }

    fun openIntent(context: Context, path: String, requestCode: Int): PendingIntent {
        val intent = Intent(Intent.ACTION_VIEW, InkordRoutes.buildDeepLinkUri(path)).apply {
            setClass(context, MainActivity::class.java)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        return PendingIntent.getActivity(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    fun appendStyledLine(
        sb: SpannableStringBuilder,
        text: String,
        color: Int,
        bold: Boolean = false,
        relSize: Float = 1.0f
    ) {
        val start = sb.length
        sb.append(text)
        val end = sb.length
        sb.setSpan(ForegroundColorSpan(color), start, end, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        if (bold) sb.setSpan(StyleSpan(Typeface.BOLD), start, end, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        if (relSize != 1.0f) sb.setSpan(RelativeSizeSpan(relSize), start, end, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
    }

    fun buildGroupedReminderSpannable(
        items: List<TodoItem>,
        p: InkWidgetPalette,
        todayLimit: Int,
        laterLimit: Int
    ): CharSequence {
        val todayItems = items.filter { it.isToday }
        val laterItems = items.filter { !it.isToday }
        val sb = SpannableStringBuilder()

        appendStyledLine(sb, "今日事项", p.accentColor, bold = true, relSize = 0.94f)
        if (todayItems.isEmpty()) {
            sb.append("\n")
            appendStyledLine(sb, "✓ 今日已清", p.okColor, bold = false, relSize = 0.95f)
        } else {
            todayItems.take(todayLimit).forEach { item ->
                sb.append("\n")
                val mark = if (item.kind == "repeat") "↻ " else "○ "
                appendStyledLine(sb, mark, if (item.isOverdue) p.warnColor else p.accentColor, bold = true)
                appendStyledLine(sb, item.title.take(14), p.primaryText)
                if (item.time.isNotBlank()) {
                    appendStyledLine(sb, " ${item.time}", if (item.isOverdue) p.warnColor else p.mutedText, relSize = 0.86f)
                }
            }
        }

        if (laterItems.isNotEmpty()) {
            sb.append("\n")
            appendStyledLine(sb, "提醒事项", p.mutedText, bold = true, relSize = 0.92f)
            laterItems.take(if (todayItems.isEmpty()) laterLimit + 2 else laterLimit).forEach { item ->
                sb.append("\n")
                val mark = if (item.kind == "repeat") "↻ " else "○ "
                appendStyledLine(sb, mark, p.accentColor, bold = true)
                appendStyledLine(sb, item.title.take(13), p.primaryText)
                if (item.time.isNotBlank()) {
                    appendStyledLine(sb, " ${item.time}", p.mutedText, relSize = 0.84f)
                }
            }
        }
        return sb
    }

    fun buildSingleListSpannable(
        items: List<TodoItem>,
        emptyText: String,
        emptyOk: Boolean,
        p: InkWidgetPalette,
        limit: Int
    ): CharSequence {
        val sb = SpannableStringBuilder()
        if (items.isEmpty()) {
            appendStyledLine(sb, emptyText, if (emptyOk) p.okColor else p.mutedText, bold = emptyOk)
            return sb
        }
        items.take(limit).forEachIndexed { idx, item ->
            if (idx > 0) sb.append("\n")
            val mark = if (item.kind == "repeat") "↻ " else "○ "
            appendStyledLine(sb, mark, if (item.isOverdue) p.warnColor else p.accentColor, bold = true)
            appendStyledLine(sb, item.title.take(13), p.primaryText)
            if (item.time.isNotBlank()) {
                appendStyledLine(sb, " ${item.time}", if (item.isOverdue) p.warnColor else p.mutedText, relSize = 0.84f)
            }
        }
        return sb
    }
}

// MARK: - Widget 1: 墨序总览 (今日事项/提醒事项 + 小厨房 + 快捷入口)

class InkordWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        for (appWidgetId in appWidgetIds) updateWidget(context, appWidgetManager, appWidgetId)
    }

    companion object {
        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val component = ComponentName(context, InkordWidgetProvider::class.java)
            val ids = manager.getAppWidgetIds(component)
            if (ids.isEmpty()) return
            for (id in ids) updateWidget(context, manager, id)
        }

        private fun updateWidget(context: Context, manager: AppWidgetManager, appWidgetId: Int) {
            val views = RemoteViews(context.packageName, R.layout.widget_inkord)
            val summary = InkordStore.load(context)
            val p = InkWidgetStyle.resolve(context)

            InkWidgetStyle.pixelBackdrop(views, p)
            InkWidgetStyle.tintBg(views, R.id.widgetTodoCard, p.cardColor)
            InkWidgetStyle.tintBg(views, R.id.widgetKitchenCard, p.cardColor)
            InkWidgetStyle.tintBg(views, R.id.btnChat, p.pillColor)
            InkWidgetStyle.tintBg(views, R.id.btnWiki, p.pillColor)
            InkWidgetStyle.tintBg(views, R.id.btnToday, p.pillColor)
            InkWidgetStyle.tintBg(views, R.id.btnDashboard, p.pillColor)

            views.setTextColor(R.id.widgetBrand, p.accentColor)
            views.setTextColor(R.id.widgetDate, p.mutedText)
            views.setTextColor(R.id.widgetTodoTitle, p.accentColor)
            views.setTextColor(R.id.widgetTodoBody, p.primaryText)
            views.setTextColor(R.id.widgetKitchenTitle, p.accentColor)
            views.setTextColor(R.id.widgetKitchenBody, p.primaryText)
            views.setTextColor(R.id.btnChat, p.primaryText)
            views.setTextColor(R.id.btnWiki, p.primaryText)
            views.setTextColor(R.id.btnToday, p.primaryText)
            views.setTextColor(R.id.btnDashboard, p.primaryText)
            views.setTextViewText(R.id.btnDashboard, "记账")

            if (summary != null) {
                views.setTextViewText(R.id.widgetDate, "${summary.shortDate} ${summary.weekday} · ${summary.updatedTimeText}")
                val serverText = when {
                    summary.alerts.isNotEmpty() -> "⚠ ${summary.alerts.size} 项"
                    summary.serverOk -> "● 在线"
                    else -> "● 离线"
                }
                views.setTextViewText(R.id.widgetServerBadge, serverText)
                views.setTextColor(R.id.widgetServerBadge, if (summary.alerts.isNotEmpty() || !summary.serverOk) p.warnColor else p.okColor)

                views.setTextViewText(R.id.widgetTodoTitle, "今日 ${summary.todayOpenCount} · 提醒 ${summary.laterOpenCount}")
                views.setTextViewText(
                    R.id.widgetTodoBody,
                    InkWidgetStyle.buildGroupedReminderSpannable(summary.todoItems, p, todayLimit = 2, laterLimit = 2)
                )

                val firstMeal = summary.meals.firstOrNull()
                views.setTextViewText(R.id.widgetKitchenTitle, if (firstMeal != null && firstMeal.status.isNotBlank()) "小厨房 · ${firstMeal.status}" else "小厨房")
                val kitchenParts = mutableListOf<String>()
                if (summary.meals.isEmpty()) {
                    kitchenParts.add("今日暂未点单")
                } else {
                    summary.meals.take(2).forEach { meal ->
                        val dishes = if (meal.dishes.isNotEmpty()) {
                            meal.dishes.joinToString("、") { (n, q) -> if (q > 1) "$n×$q" else n }
                        } else if (meal.decide) "交给对方决定" else "查看详情"
                        kitchenParts.add("${meal.meal}：$dishes")
                    }
                }
                summary.alerts.firstOrNull()?.let { kitchenParts.add("⚠ $it") }
                views.setTextViewText(R.id.widgetKitchenBody, kitchenParts.joinToString("\n"))
            } else {
                views.setTextViewText(R.id.widgetDate, "未同步")
                views.setTextViewText(R.id.widgetServerBadge, "● 本地")
                views.setTextColor(R.id.widgetServerBadge, ContextCompat.getColor(context, R.color.ink_muted))
                views.setTextViewText(R.id.widgetTodoTitle, "今日事项")
                views.setTextViewText(R.id.widgetTodoBody, "点下方入口打开墨序同步摘要")
                views.setTextViewText(R.id.widgetKitchenTitle, "小厨房")
                views.setTextViewText(R.id.widgetKitchenBody, "同步后显示今日餐单")
            }

            views.setOnClickPendingIntent(R.id.widgetServerBadge, InkWidgetStyle.openIntent(context, "/wiki/personal#sync", 101))
            views.setOnClickPendingIntent(R.id.widgetTodoCard, InkWidgetStyle.openIntent(context, "/wiki/personal#reminders", 102))
            views.setOnClickPendingIntent(R.id.widgetKitchenCard, InkWidgetStyle.openIntent(context, "/menu", 103))
            views.setOnClickPendingIntent(R.id.btnChat, InkWidgetStyle.openIntent(context, "/wiki/chat", 201))
            views.setOnClickPendingIntent(R.id.btnWiki, InkWidgetStyle.openIntent(context, "/wiki", 202))
            views.setOnClickPendingIntent(R.id.btnToday, InkWidgetStyle.openIntent(context, "/wiki/today#calendar", 203))
            views.setOnClickPendingIntent(R.id.btnDashboard, InkWidgetStyle.openIntent(context, "/wiki/personal#ledger", 204))

            manager.updateAppWidget(appWidgetId, views)
        }
    }
}

// MARK: - Widget 2: 墨序 · 月历与提醒 (Adaptive 5/6-Week Mini Calendar + Rich-Text Split Reminders)

class InkordCalendarWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        for (id in appWidgetIds) updateWidget(context, appWidgetManager, id)
    }

    companion object {
        fun updateAll(context: Context) {
            val mgr = AppWidgetManager.getInstance(context)
            val comp = ComponentName(context, InkordCalendarWidgetProvider::class.java)
            val ids = mgr.getAppWidgetIds(comp)
            for (id in ids) updateWidget(context, mgr, id)
        }

        private fun updateWidget(context: Context, mgr: AppWidgetManager, appWidgetId: Int) {
            val views = RemoteViews(context.packageName, R.layout.widget_calendar)
            val summary = InkordStore.load(context)
            val p = InkWidgetStyle.resolve(context)

            InkWidgetStyle.pixelBackdrop(views, p)
            InkWidgetStyle.tintBg(views, R.id.calWidgetLeftCard, p.cardColor)
            InkWidgetStyle.tintBg(views, R.id.calWidgetRightCard, p.cardColor)

            views.setTextColor(R.id.calWidgetTitle, p.accentColor)
            views.setTextColor(R.id.calWidgetBody, p.primaryText)

            val marked = (summary?.calendarMarkedDays ?: emptyList()).toSet()
            val badgesMap = mutableMapOf<String, CalendarDayBadge>()
            (summary?.calendarBadges ?: emptyList()).forEach { b ->
                if (!badgesMap.containsKey(b.day) || b.kind == "holiday" || b.kind == "workday") {
                    badgesMap[b.day] = b
                }
            }
            val calBmp = renderMiniCalendarBitmap(marked, badgesMap, p)
            views.setImageViewBitmap(R.id.calWidgetImage, calBmp)

            val todayCnt = summary?.todayOpenCount ?: 0
            val laterCnt = summary?.laterOpenCount ?: 0
            views.setTextViewText(R.id.calWidgetTitle, "今日 $todayCnt · 提醒 $laterCnt")
            val body: CharSequence = if (summary == null) {
                "点击打开墨序同步"
            } else {
                InkWidgetStyle.buildGroupedReminderSpannable(summary.todoItems, p, todayLimit = 3, laterLimit = 3)
            }
            views.setTextViewText(R.id.calWidgetBody, body)

            views.setOnClickPendingIntent(R.id.calWidgetLeftCard, InkWidgetStyle.openIntent(context, "/wiki/today#calendar", 301))
            views.setOnClickPendingIntent(R.id.calWidgetRightCard, InkWidgetStyle.openIntent(context, "/wiki/personal#reminders", 302))
            mgr.updateAppWidget(appWidgetId, views)
        }

        private fun renderMiniCalendarBitmap(
            markedDays: Set<String>,
            badgesByDay: Map<String, CalendarDayBadge>,
            p: InkWidgetPalette
        ): Bitmap {
            val w = 440
            val h = 360
            val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bmp)
            val tz = TimeZone.getTimeZone("Asia/Shanghai")
            val nowCal = Calendar.getInstance(tz)
            val year = nowCal.get(Calendar.YEAR)
            val month = nowCal.get(Calendar.MONTH) + 1
            val todayDay = nowCal.get(Calendar.DAY_OF_MONTH)
            val grid = AndroidReminderCalendarProjector.monthGrid(year, month)
            val weekRows = maxOf(5, grid.size / 7)
            val isSixWeek = weekRows >= 6

            val titlePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = p.primaryText; textSize = 30f; typeface = Typeface.DEFAULT_BOLD
            }
            canvas.drawText("${year}年${month}月", 12f, 34f, titlePaint)
            if (markedDays.isNotEmpty()) {
                val badgePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = p.accentColor; textSize = 20f; textAlign = Paint.Align.RIGHT; typeface = Typeface.DEFAULT_BOLD
                }
                canvas.drawText("${markedDays.size}天", w - 12f, 32f, badgePaint)
            }

            val colW = w / 7f
            val wdPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                textSize = 19f; textAlign = Paint.Align.CENTER; typeface = Typeface.DEFAULT_BOLD
            }
            val headers = listOf("一", "二", "三", "四", "五", "六", "日")
            headers.forEachIndexed { idx, s ->
                wdPaint.color = p.mutedText
                wdPaint.alpha = if (idx >= 5) 160 else 255
                canvas.drawText(s, colW * idx + colW / 2f, 68f, wdPaint)
            }

            val topY = 82f
            val rowH = (h - topY - 6f) / weekRows
            val dayPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                textSize = if (isSixWeek) 20f else 22f
                textAlign = Paint.Align.CENTER
            }
            val circlePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = p.accentColor }

            grid.forEachIndexed { idx, d ->
                if (d == null) return@forEachIndexed
                val r = idx / 7
                val c = idx % 7
                val cx = colW * c + colW / 2f
                val cy = topY + rowH * r + rowH * 0.48f
                val dStr = AndroidReminderCalendarProjector.dayString(year, month, d)
                val isToday = d == todayDay
                val calBadge = badgesByDay[dStr]
                val badgeColor = when (calBadge?.kind) {
                    "holiday" -> 0xFFD93025.toInt()
                    "off" -> p.okColor
                    "workday" -> 0xFFF97316.toInt()
                    else -> p.accentColor
                }
                if (isToday) {
                    canvas.drawCircle(cx, cy - 6.5f, if (isSixWeek) 15f else 17f, circlePaint)
                    dayPaint.color = p.onAccentColor
                    dayPaint.typeface = Typeface.DEFAULT_BOLD
                } else {
                    dayPaint.color = if (calBadge != null) badgeColor else p.primaryText
                    dayPaint.typeface = if (calBadge != null) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
                }
                canvas.drawText("$d", cx, cy, dayPaint)
                if (calBadge != null) {
                    val bTextPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        color = badgeColor
                        textSize = if (isSixWeek) 12.5f else 13.5f
                        typeface = Typeface.DEFAULT_BOLD
                        textAlign = Paint.Align.RIGHT
                    }
                    canvas.drawText(calBadge.badge.take(1), cx + colW * 0.44f, cy - (if (isSixWeek) 11f else 13f), bTextPaint)
                }
                if (markedDays.contains(dStr)) {
                    canvas.drawCircle(cx, cy + (if (isSixWeek) 12f else 14f), 3.6f, circlePaint)
                }
            }
            return bmp
        }
    }
}

// MARK: - Widget 3 (NEW): 墨序 · 账单与预算 (Month Expense + Budget Progress + Quick Add)

class InkordLedgerWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        for (id in appWidgetIds) updateWidget(context, appWidgetManager, id)
    }

    companion object {
        fun updateAll(context: Context) {
            val mgr = AppWidgetManager.getInstance(context)
            val comp = ComponentName(context, InkordLedgerWidgetProvider::class.java)
            val ids = mgr.getAppWidgetIds(comp)
            for (id in ids) updateWidget(context, mgr, id)
        }

        private fun updateWidget(context: Context, mgr: AppWidgetManager, appWidgetId: Int) {
            val views = RemoteViews(context.packageName, R.layout.widget_ledger)
            val summary = InkordStore.load(context)
            val p = InkWidgetStyle.resolve(context)

            InkWidgetStyle.pixelBackdrop(views, p)
            InkWidgetStyle.tintBg(views, R.id.ledgerWidgetCard, p.cardColor)
            InkWidgetStyle.tintBg(views, R.id.ledgerWidgetAddBtn, p.accentColor)

            views.setTextColor(R.id.ledgerWidgetTitle, p.mutedText)
            views.setTextColor(R.id.ledgerWidgetMonthExp, p.primaryText)
            views.setTextColor(R.id.ledgerWidgetSub, p.mutedText)
            views.setTextColor(R.id.ledgerWidgetAddBtn, p.onAccentColor)

            if (summary != null) {
                val monthLbl = summary.day.split("-").getOrNull(1)?.trimStart('0')?.let { "${it}月" } ?: "本月"
                views.setTextViewText(R.id.ledgerWidgetTitle, "墨序 · ${monthLbl}支出")
                views.setTextViewText(R.id.ledgerWidgetMonthExp, "¥${summary.monthExpenseYuan}")
                views.setTextViewText(R.id.ledgerWidgetSub, "今日 ¥${summary.todayExpenseYuan} · 净资产 ¥${summary.netAssetsYuan}")
                val pct = summary.budgetPercent.coerceIn(0, 100)
                views.setProgressBar(R.id.ledgerWidgetBudgetBar, 100, pct, false)
                val hasBudget = summary.budgetYuan != "0.00" && summary.budgetYuan.isNotBlank()
                val budgetText = if (!hasBudget) {
                    "点击查看账单统计与资产"
                } else if (summary.isOverBudget) {
                    "已超预算（预算 ¥${summary.budgetYuan} · ${summary.budgetPercent}%）"
                } else {
                    "月预算 ¥${summary.budgetYuan} · 已用 ${summary.budgetPercent}%"
                }
                views.setTextViewText(R.id.ledgerWidgetBudgetLabel, budgetText)
                views.setTextColor(R.id.ledgerWidgetBudgetLabel, if (summary.isOverBudget) p.warnColor else p.mutedText)
            }

            views.setOnClickPendingIntent(R.id.ledgerWidgetCard, InkWidgetStyle.openIntent(context, "/wiki/personal#ledger", 401))
            views.setOnClickPendingIntent(R.id.ledgerWidgetAddBtn, InkWidgetStyle.openIntent(context, "/wiki/personal#ledger-add", 402))
            mgr.updateAppWidget(appWidgetId, views)
        }
    }
}

// MARK: - Widget 4 (NEW): 墨序 · 提醒事项双栏 (Left: 今日事项, Right: 提醒事项)

class InkordRemindersWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        for (id in appWidgetIds) updateWidget(context, appWidgetManager, id)
    }

    companion object {
        fun updateAll(context: Context) {
            val mgr = AppWidgetManager.getInstance(context)
            val comp = ComponentName(context, InkordRemindersWidgetProvider::class.java)
            val ids = mgr.getAppWidgetIds(comp)
            for (id in ids) updateWidget(context, mgr, id)
        }

        private fun updateWidget(context: Context, mgr: AppWidgetManager, appWidgetId: Int) {
            val views = RemoteViews(context.packageName, R.layout.widget_reminders)
            val summary = InkordStore.load(context)
            val p = InkWidgetStyle.resolve(context)

            InkWidgetStyle.pixelBackdrop(views, p)
            InkWidgetStyle.tintBg(views, R.id.remWidgetTodayCard, p.cardColor)
            InkWidgetStyle.tintBg(views, R.id.remWidgetLaterCard, p.cardColor)

            views.setTextColor(R.id.remWidgetTodayTitle, p.accentColor)
            views.setTextColor(R.id.remWidgetLaterTitle, p.mutedText)
            views.setTextColor(R.id.remWidgetTodayBody, p.primaryText)
            views.setTextColor(R.id.remWidgetLaterBody, p.primaryText)

            val todayItems = summary?.todoItems?.filter { it.isToday } ?: emptyList()
            val laterItems = summary?.todoItems?.filter { !it.isToday } ?: emptyList()
            val todayCnt = summary?.todayOpenCount ?: todayItems.size
            val laterCnt = summary?.laterOpenCount ?: laterItems.size

            views.setTextViewText(R.id.remWidgetTodayTitle, "今日事项 · $todayCnt")
            views.setTextViewText(R.id.remWidgetLaterTitle, "提醒事项 · $laterCnt")
            views.setTextViewText(
                R.id.remWidgetTodayBody,
                InkWidgetStyle.buildSingleListSpannable(todayItems, "✓ 今日已清", emptyOk = true, p = p, limit = 6)
            )
            views.setTextViewText(
                R.id.remWidgetLaterBody,
                InkWidgetStyle.buildSingleListSpannable(laterItems, "暂无后续提醒", emptyOk = false, p = p, limit = 6)
            )

            val openRems = InkWidgetStyle.openIntent(context, "/wiki/personal#reminders", 501)
            views.setOnClickPendingIntent(R.id.remWidgetRoot, openRems)
            mgr.updateAppWidget(appWidgetId, views)
        }
    }
}
