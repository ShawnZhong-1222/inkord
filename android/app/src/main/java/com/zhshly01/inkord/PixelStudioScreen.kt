package com.zhshly01.inkord

import android.annotation.SuppressLint
import android.graphics.Color as AndroidColor
import android.os.Handler
import android.os.Looper
import android.view.View
import android.webkit.JavascriptInterface
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.viewinterop.AndroidView
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.launch
import org.json.JSONObject

object AndroidPixelStudioBus {
    val events = MutableSharedFlow<JSONObject>(extraBufferCapacity = 32)

    fun emit(obj: JSONObject) {
        events.tryEmit(obj)
    }

    fun zoneForTool(name: String): String {
        val low = name.lowercase()
        return when {
            low.startsWith("wiki_") || low.contains("ocr") -> "wiki"
            low.startsWith("ledger_") || low.contains("budget") -> "ledger"
            low.startsWith("kitchen_") || low.contains("dish") || low.contains("recipe") -> "kitchen"
            low.startsWith("calendar_") || low.startsWith("reminder_") || low.startsWith("todo_") || low == "get_today_overview" -> "reminders"
            low.startsWith("web_") || low.startsWith("browser_") || low.startsWith("mcp_") -> "mcp"
            else -> "ai"
        }
    }

    fun coarseStatusForZone(zone: String): String = when (zone) {
        "wiki" -> "正在看书学习"
        "ledger" -> "正在算账整理"
        "kitchen" -> "正在小厨房忙活"
        "reminders" -> "正在整理日程"
        "ai" -> "正在忙 AI 工作"
        "mcp" -> "正在联网同步"
        else -> "休息喝咖啡中"
    }

    fun toolLabel(name: String): String = when (name) {
        "wiki_list" -> "翻阅知识库清单"
        "wiki_search" -> "深搜本地知识库"
        "wiki_read" -> "细读文档正文"
        "wiki_write" -> "撰写知识库笔记"
        "ledger_query" -> "查询账单与预算"
        "ledger_add" -> "记一笔新账单"
        "kitchen_list_dishes" -> "翻看小厨房菜单"
        "kitchen_upsert_dish" -> "编写小厨房菜谱"
        "kitchen_add_grocery" -> "汇总买菜采购清单"
        "calendar_import_batch" -> "批量导入行事历"
        "calendar_list_marks" -> "查询日历排班角标"
        "reminder_add" -> "新增提醒事项"
        "web_search" -> "联网检索资料"
        "browser_visit" -> "内置浏览器查网页"
        else -> "执行工具：$name"
    }
}

@SuppressLint("SetJavaScriptEnabled")
@Composable
fun PixelStudioScreen(repo: InkordRepository, visible: Boolean) {
    val scope = rememberCoroutineScope()
    val mainHandler = remember { Handler(Looper.getMainLooper()) }
    var webViewRef by remember { mutableStateOf<WebView?>(null) }
    var pageLoaded by remember { mutableStateOf(false) }

    val isDark = when (repo.appearanceMode) {
        AndroidAppearanceMode.DARK -> true
        AndroidAppearanceMode.LIGHT -> false
        AndroidAppearanceMode.SYSTEM -> isSystemInDarkTheme()
    }

    fun buildStateJson(): JSONObject {
        val today = InkFmt.todayString()
        val monthExp = repo.entries
            .filter { it.kind == "expense" && it.day.startsWith("${repo.selectedMonth}-") }
            .sumOf { it.amountCents }
        val todayOpen = repo.reminders.count { !it.done && it.isTodayOrOverdue(today) }
        val todayMark = repo.calendarMarks.firstOrNull { it.date == today }
        val todayBadge = todayMark?.let { "${it.effectiveBadge}·${it.title}" } ?: ""
        val meals = repo.kitchenOrders
            .filter { it.day == today && it.status != "cancelled" }
            .flatMap { it.items.map { item -> item.name } }
            .take(3)
            .joinToString("、")
        val displayName = repo.hubUser?.displayName?.ifBlank { "我" } ?: "我"
        val initial = displayName.take(1)
        val modelLabel = if (repo.aiRunning) "思考中…" else repo.aiModel.trim().ifBlank { "小墨就绪" }.take(12)

        return JSONObject().apply {
            put("userName", displayName)
            put("userInitial", initial)
            put("selfUserId", repo.hubUser?.id ?: "")
            put("online", repo.isRealtimeConnected)
            put("isDark", isDark)
            put("themeStyle", repo.themeStyle.key)
            put("todayTodoCount", todayOpen)
            put("todayBadge", todayBadge)
            put("monthExpense", "¥${InkFmt.yuan(monthExp)}")
            put("wikiCount", repo.wikiDocs.size)
            put("kitchenDishesCount", repo.kitchenDishes.size)
            put("todayMealsText", meals)
            put("aiBusy", repo.aiRunning)
            put("aiModelLabel", modelLabel)
            put("familyName", repo.activeFamily?.name ?: "")
            put("familyId", repo.activeFamily?.id ?: "")
        }
    }

    fun pushStateNow() {
        val wv = webViewRef ?: return
        if (!pageLoaded) return
        val js = "window.InkordStudioBridge && window.InkordStudioBridge.applyState(${buildStateJson()});"
        wv.evaluateJavascript(js, null)
    }

    // Observe actual summary values, not just list sizes: edits/completions also refresh the room.
    val stateFingerprint = buildStateJson().toString()
    LaunchedEffect(pageLoaded, stateFingerprint) {
        pushStateNow()
    }

    LaunchedEffect(pageLoaded, visible) {
        if (pageLoaded) webViewRef?.evaluateJavascript("window.InkordStudioBridge && window.InkordStudioBridge.setPaused(" + (!visible) + ");", null)
        if (visible) pushStateNow()
    }

    LaunchedEffect(pageLoaded) {
        if (!pageLoaded) return@LaunchedEffect
        AndroidPixelStudioBus.events.collect { evt ->
            val wv = webViewRef ?: return@collect
            wv.evaluateJavascript("window.InkordStudioBridge && window.InkordStudioBridge.pushEvent($evt);", null)
        }
    }

    DisposableEffect(Unit) {
        onDispose {
            webViewRef?.evaluateJavascript("window.InkordStudioBridge && window.InkordStudioBridge.setPaused(true);", null)
        }
    }

    Box(modifier = Modifier.fillMaxSize().systemBarsPadding()) {
        AndroidView(
            modifier = Modifier.fillMaxSize(),
            update = { view -> view.visibility = if (visible) View.VISIBLE else View.INVISIBLE },
            factory = { ctx ->
                WebView(ctx).apply {
                    setBackgroundColor(AndroidColor.TRANSPARENT)
                    settings.javaScriptEnabled = true
                    settings.domStorageEnabled = true
                    settings.allowFileAccess = true
                    webViewClient = object : WebViewClient() {
                        override fun onPageFinished(view: WebView?, url: String?) {
                            pageLoaded = true
                            pushStateNow()
                        }
                    }
                    addJavascriptInterface(object {
                        @JavascriptInterface
                        fun postMessage(rawJson: String) {
                            mainHandler.post {
                                val obj = runCatching { JSONObject(rawJson) }.getOrNull() ?: return@post
                                when (obj.optString("action")) {
                                    "open_account" -> repo.showAccountCenter = true
                                    "open_settings" -> repo.showGlobalSettings = true
                                    "open_full_chat" -> {
                                        repo.openStudioPanel(InkTab.AI)
                                    }
                                    "navigate" -> {
                                        val tab = obj.optString("tab", "today")
                                        val panel = when (tab) {
                                            "ledger" -> InkTab.LEDGER
                                            "ai" -> InkTab.AI
                                            "wiki" -> InkTab.WIKI
                                            "kitchen" -> InkTab.KITCHEN
                                            "today" -> InkTab.TODAY
                                            else -> return@post
                                        }
                                        repo.openStudioPanel(panel, obj.optString("section").takeIf { it.isNotBlank() })
                                        val zone = if (tab == "today") "reminders" else tab
                                        val coarse = AndroidPixelStudioBus.coarseStatusForZone(zone)
                                        scope.launch { InkordHubApi.sendWorkbenchActivity(repo, zone, coarse, coarse, "me") }
                                    }
                                    "dispatch_prompt" -> {
                                        val text = obj.optString("text", "").trim()
                                        if (text.isNotEmpty()) {
                                            if (repo.aiRunning) {
                                                val evt = JSONObject().put("type", "dispatch_rejected").put("text", text)
                                                webViewRef?.evaluateJavascript("window.InkordStudioBridge.pushEvent($evt);", null)
                                            } else {
                                                scope.launch {
                                                    val conversationId = repo.activeConversation.id
                                                    val previousLastId = repo.activeConversation.messages.lastOrNull()?.id
                                                    InkordAndroidAgent.send(repo, text)
                                                    val last = repo.activeConversation.messages.lastOrNull()
                                                    if (repo.activeConversation.id == conversationId && last != null &&
                                                        last.id != previousLastId && last.role == "assistant") {
                                                        val evt = JSONObject().put("type", "agent_stream").put("text", last.text.take(8000)).put("done", true)
                                                        webViewRef?.evaluateJavascript("window.InkordStudioBridge.pushEvent($evt);", null)
                                                    }
                                                    pushStateNow()
                                                }
                                            }
                                        }
                                    }
                                    "poke_family" -> {
                                        val targetUid = obj.optString("targetUserId", "")
                                        val emoji = obj.optString("emoji", "👋 拍了拍你")
                                        scope.launch {
                                            InkordHubApi.sendFamilyPoke(repo, targetUid, emoji)
                                            repo.showToast("已发送像素互动：$emoji")
                                        }
                                    }
                                    "self_activity" -> {
                                        val zone = obj.optString("zone", "lounge")
                                        val detail = obj.optString("detailText", "")
                                        val coarse = obj.optString("coarseText", AndroidPixelStudioBus.coarseStatusForZone(zone))
                                        scope.launch { InkordHubApi.sendWorkbenchActivity(repo, zone, detail, coarse, "me") }
                                    }
                                }
                            }
                        }
                    }, "InkordAndroidStudio")
                    loadUrl("file:///android_asset/InkordPixelStudio.html")
                    webViewRef = this
                }
            }
        )
    }
}
