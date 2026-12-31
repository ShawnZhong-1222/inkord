package com.zhshly01.inkord

import android.annotation.SuppressLint
import android.graphics.Color as AndroidColor
import android.os.Handler
import android.os.Looper
import android.view.View
import android.webkit.JavascriptInterface
import android.webkit.WebView
import android.webkit.WebViewClient
import android.webkit.WebResourceRequest
import android.webkit.WebResourceError
import android.webkit.RenderProcessGoneDetail
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import androidx.compose.foundation.isSystemInDarkTheme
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
    var engineReady by remember { mutableStateOf(false) }
    var visualReady by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    var generation by remember { mutableIntStateOf(0) }
    val latestVisible by rememberUpdatedState(visible)
    val queuedEvents = remember { ArrayDeque<JSONObject>() }
    val systemDark = isSystemInDarkTheme()
    val isDark = when (repo.appearanceMode) {
        AndroidAppearanceMode.DARK -> true
        AndroidAppearanceMode.LIGHT -> false
        AndroidAppearanceMode.SYSTEM -> systemDark
    }

    fun buildStateJson(): JSONObject {
        val today = InkFmt.todayString()
        val monthExp = repo.entries.filter { it.kind == "expense" && it.day.startsWith("${repo.selectedMonth}-") }.sumOf { it.amountCents }
        val todayOpen = repo.reminders.count { !it.done && it.isTodayOrOverdue(today) }
        val todayMark = repo.calendarMarks.firstOrNull { it.date == today }
        val meals = repo.kitchenOrders.filter { it.day == today && it.status != "cancelled" }
            .flatMap { it.items.map { item -> item.name } }.take(3).joinToString("、")
        val displayName = repo.hubUser?.displayName?.ifBlank { "我" } ?: "我"
        return JSONObject().apply {
            put("userName", displayName)
            put("userInitial", displayName.take(1))
            put("selfUserId", repo.hubUser?.id ?: "")
            put("online", repo.isRealtimeConnected)
            put("isDark", isDark)
            put("themeStyle", repo.themeStyle.key)
            put("todayTodoCount", todayOpen)
            put("todayBadge", todayMark?.let { "${it.effectiveBadge}·${it.title}" } ?: "")
            put("monthExpense", "¥${InkFmt.yuan(monthExp)}")
            put("wikiCount", repo.wikiDocs.size)
            put("kitchenDishesCount", repo.kitchenDishes.size)
            put("todayMealsText", meals)
            put("aiBusy", repo.aiRunning)
            put("aiModelLabel", if (repo.aiRunning) "处理中…" else repo.aiModel.trim().ifBlank { "小墨就绪" }.take(12))
            put("familyName", repo.activeFamily?.name ?: "")
            put("familyId", repo.activeFamily?.id ?: "")
        }
    }

    val stateJson = buildStateJson()
    val fingerprint = stateJson.toString()
    fun openRoom(tab: String, section: String? = null) {
        val panel = when (tab) {
            "today" -> InkTab.TODAY
            "ledger" -> InkTab.LEDGER
            "wiki" -> InkTab.WIKI
            "kitchen" -> InkTab.KITCHEN
            "ai" -> InkTab.AI
            else -> return
        }
        repo.openStudioPanel(panel, section?.takeIf { it.isNotBlank() })
        val zone = if (tab == "today") "reminders" else tab
        val coarse = AndroidPixelStudioBus.coarseStatusForZone(zone)
        scope.launch { InkordHubApi.sendWorkbenchActivity(repo, zone, coarse, coarse, "me") }
    }

    fun fail(view: WebView) {
        if (webViewRef !== view) return
        visualReady = false
        engineReady = false
        failed = true
        android.util.Log.w("InkordStudio", "scene-fallback")
    }

    // A loaded document is not proof that a frame was rendered. Wait for the actual
    // JS render acknowledgement and Android's visual-state callback.
    LaunchedEffect(engineReady, visible, generation, failed) {
        val view = webViewRef ?: return@LaunchedEffect
        if (!engineReady || failed) return@LaunchedEffect
        if (visible) view.onResume() else view.onPause()
        view.evaluateJavascript("window.InkordStudioBridge && window.InkordStudioBridge.setPaused(${!visible});", null)
        if (visible && !visualReady) {
            view.postVisualStateCallback(generation.toLong(), object : WebView.VisualStateCallback() {
                override fun onComplete(requestId: Long) {
                    if (webViewRef === view && requestId == generation.toLong() && latestVisible && !failed) {
                        visualReady = true
                        android.util.Log.i("InkordStudio", "scene-visual-ready")
                    }
                }
            })
        }
    }

    LaunchedEffect(engineReady, fingerprint, visible) {
        if (!engineReady || !visible) return@LaunchedEffect
        webViewRef?.evaluateJavascript("window.InkordStudioBridge && window.InkordStudioBridge.applyState($fingerprint);", null)
    }
    LaunchedEffect(engineReady, generation) {
        val view = webViewRef ?: return@LaunchedEffect
        if (!engineReady) return@LaunchedEffect
        while (queuedEvents.isNotEmpty()) {
            val event = queuedEvents.removeFirst()
            view.evaluateJavascript("window.InkordStudioBridge && window.InkordStudioBridge.pushEvent($event);", null)
        }
    }
    LaunchedEffect(Unit) {
        AndroidPixelStudioBus.events.collect { evt ->
            val sceneEvent = runCatching { JSONObject(evt.toString()) }.getOrNull() ?: return@collect
            if (sceneEvent.optString("type") in setOf("agent_stream", "agent_thinking")) sceneEvent.remove("text")
            val view = webViewRef
            if (engineReady && view != null && !failed) {
                view.evaluateJavascript("window.InkordStudioBridge && window.InkordStudioBridge.pushEvent($sceneEvent);", null)
            } else {
                if (queuedEvents.size >= 32) queuedEvents.removeFirst()
                queuedEvents.addLast(sceneEvent)
            }
        }
    }
    LaunchedEffect(visible, visualReady, generation, failed) {
        if (visible && !visualReady && !failed) {
            delay(4500L)
            if (!visualReady && latestVisible) {
                visualReady = false
                engineReady = false
                failed = true
                android.util.Log.w("InkordStudio", "scene-start-timeout")
            }
        }
    }

    Column(Modifier.fillMaxSize().clipToBounds()) {
        // These controls never depend on Chromium or a successful canvas frame.
        if (visible) {
            Row(Modifier.fillMaxWidth().heightIn(min = 44.dp).background(MaterialTheme.colorScheme.surfaceVariant).padding(horizontal = 4.dp),
                verticalAlignment = Alignment.CenterVertically) {
                TextButton(onClick = { repo.showAccountCenter = true }, modifier = Modifier.heightIn(min = 44.dp)) {
                    Text(stateJson.optString("userInitial", "墨"), fontWeight = FontWeight.Bold)
                }
                Column(Modifier.weight(1f)) {
                    Text("墨序 · 工作室", fontSize = 14.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(if (repo.isRealtimeConnected) "在线" else "本地模式", fontSize = 10.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                TextButton(onClick = {
                    if (!failed && visualReady) {
                        // A device may fail to composite even after a visual callback.
                        // Keep a usable, native static scene available on demand.
                        failed = true; engineReady = false; visualReady = false
                    } else {
                        failed = false; engineReady = false; visualReady = false; generation++
                    }
                }, modifier = Modifier.heightIn(min = 44.dp)) {
                    Text(if (failed) "恢复动态" else if (visualReady) "静态画面" else "重试", fontSize = 11.sp)
                }
                TextButton(onClick = { repo.showGlobalSettings = true }, modifier = Modifier.heightIn(min = 44.dp)) { Text("设置", fontSize = 12.sp) }
            }
        }
        Box(Modifier.weight(1f).fillMaxWidth().clipToBounds().background(MaterialTheme.colorScheme.background)) {
            if (!failed) {
                key(generation) {
                    AndroidView(
                        modifier = Modifier.fillMaxSize(),
                        onReset = null,
                        onRelease = { view ->
                            if (webViewRef === view) webViewRef = null
                            view.removeJavascriptInterface("InkordAndroidStudio")
                            view.stopLoading()
                            view.destroy()
                        },
                        update = { view ->
                            view.visibility = if (visible) View.VISIBLE else View.INVISIBLE
                            view.setBackgroundColor(AndroidColor.parseColor(if (isDark) "#211B16" else "#F2E6D2"))
                        },
                        factory = { ctx ->
                            WebView(ctx).apply {
                                val ownView = this
                                webViewRef = this
                                // A small canvas and opaque software layer avoid OEM
                                // hardware/Compose transparency composition failures.
                                setLayerType(View.LAYER_TYPE_SOFTWARE, null)
                                setBackgroundColor(AndroidColor.parseColor(if (isDark) "#211B16" else "#F2E6D2"))
                                settings.javaScriptEnabled = true
                                settings.domStorageEnabled = false
                                settings.allowFileAccess = false
                                settings.allowContentAccess = false
                                settings.blockNetworkLoads = true
                                isHorizontalScrollBarEnabled = false
                                isVerticalScrollBarEnabled = false
                                webViewClient = object : WebViewClient() {
                                    override fun shouldOverrideUrlLoading(view: WebView?, request: WebResourceRequest?): Boolean = true
                                    override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                                        if (request.isForMainFrame) fail(view)
                                    }
                                    override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                                        fail(view)
                                        return true
                                    }
                                    override fun onPageFinished(view: WebView, url: String?) {
                                        view.evaluateJavascript("Boolean(window.InkordStudioBridge && window.InkordStudioBridge.ready)", { result ->
                                            if (webViewRef === view && !failed && result == "true") engineReady = true
                                        })
                                    }
                                }
                                addJavascriptInterface(object {
                                    @JavascriptInterface
                                    fun postMessage(rawJson: String) {
                                        if (rawJson.length > 16384) return
                                        mainHandler.post {
                                            if (webViewRef !== ownView || failed) return@post
                                            val obj = runCatching { JSONObject(rawJson) }.getOrNull() ?: return@post
                                            when (obj.optString("action")) {
                                                "studio_ready" -> engineReady = true
                                                "studio_error" -> fail(ownView)
                                                "open_account" -> repo.showAccountCenter = true
                                                "open_settings" -> repo.showGlobalSettings = true
                                                "open_full_chat" -> repo.openStudioPanel(InkTab.AI)
                                                "navigate" -> openRoom(obj.optString("tab"), obj.optString("section"))
                                                "poke_family" -> {
                                                    val targetUid = obj.optString("targetUserId")
                                                    val emoji = obj.optString("emoji", "👋 拍了拍你")
                                                    scope.launch {
                                                        InkordHubApi.sendFamilyPoke(repo, targetUid, emoji)
                                                        repo.showToast("已发送像素互动：$emoji")
                                                    }
                                                }
                                                "self_activity" -> {
                                                    val zone = obj.optString("zone", "lounge")
                                                    val coarse = AndroidPixelStudioBus.coarseStatusForZone(zone)
                                                    scope.launch { InkordHubApi.sendWorkbenchActivity(repo, zone, obj.optString("detailText"), coarse, "me") }
                                                }
                                            }
                                        }
                                    }
                                }, "InkordAndroidStudio")
                                try {
                                    // All assets are embedded. No file URI, external hosts,
                                    // storage permission or network access is required.
                                    val html = ctx.assets.open("InkordPixelStudio.html").bufferedReader(Charsets.UTF_8).use { it.readText() }
                                        .replace("<html lang=\"zh-CN\" class=\"theme-light\" data-theme=\"ink\">",
                                            "<html lang=\"zh-CN\" class=\"native-android${if (isDark) "" else " theme-light"}\" data-theme=\"ink\">")
                                    loadDataWithBaseURL("https://inkord.invalid/studio/", html, "text/html", "UTF-8", null)
                                } catch (_: Exception) {
                                    mainHandler.post { fail(ownView) }
                                }
                            }
                        }
                    )
                }
            }
            if (visible && !visualReady) {
                Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background), contentAlignment = Alignment.Center) {
                    Image(painter = painterResource(if (isDark) R.drawable.studio_fallback_night else R.drawable.studio_fallback_day),
                        contentDescription = "像素工作室静态画面", modifier = Modifier.fillMaxSize(), contentScale = ContentScale.Fit)
                    Text(if (failed) "静态画面 · 房间可正常进入" else "工作室加载中…",
                        modifier = Modifier.align(Alignment.BottomCenter).background(MaterialTheme.colorScheme.surface).padding(4.dp),
                        fontSize = 10.sp, color = MaterialTheme.colorScheme.onSurface)
                }
            }
        }
        if (visible) {
            val rooms = listOf("today" to "今天", "ledger" to "记账", "wiki" to "知识库", "kitchen" to "小厨房")
            Row(Modifier.fillMaxWidth().padding(horizontal = 5.dp, vertical = 3.dp), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                rooms.forEach { (key, name) ->
                    Column(Modifier.weight(1f).heightIn(min = 48.dp)
                        .background(MaterialTheme.colorScheme.surface, StudioPixel)
                        .border(1.5.dp, MaterialTheme.colorScheme.outline, StudioPixel)
                        .clickable { openRoom(key) }.padding(3.dp), horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center) {
                        StudioGlyph(key, Modifier.size(20.dp))
                        Text(name, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
                    }
                }
            }
        }
    }
}
