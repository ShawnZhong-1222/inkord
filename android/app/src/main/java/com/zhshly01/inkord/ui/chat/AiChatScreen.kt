package com.zhshly01.inkord

import android.graphics.BitmapFactory
import android.util.Base64
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.shape.GenericShape
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.zIndex
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import java.io.File

// MARK: - Tab 3: AI Center (1:1 Matched: Markdown Tables + Thinking Pill + Photo Picker)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun AiChatScreen(repo: InkordRepository, embedded: Boolean = false, showEmbeddedSettings: Boolean = true) {
    val scope = rememberCoroutineScope()
    val focus = LocalFocusManager.current
    val isExpandedChat = !embedded || repo.studioPanel == InkTab.AI
    LaunchedEffect(repo.studioPanel) {
        if (embedded && repo.studioPanel != null && repo.studioPanel != InkTab.AI) focus.clearFocus()
    }
    var inputText by remember { mutableStateOf("") }
    var attachedImageB64 by remember { mutableStateOf<String?>(null) }
    var attachedFileDoc by remember { mutableStateOf<WikiDoc?>(null) }
    var showBrainDialog by remember { mutableStateOf(false) }
    var brainTab by remember { mutableIntStateOf(0) }
    var showSearchBar by remember { mutableStateOf(false) }
    var searchQuery by remember { mutableStateOf("") }
    var newMemCat by remember { mutableStateOf("偏好") }
    var newMemText by remember { mutableStateOf("") }
    var showThinkingMenu by remember { mutableStateOf(false) }
    var showContextMenu by remember { mutableStateOf(false) }
    var expandCompacted by remember { mutableStateOf(false) }
    val conv = repo.activeConversation
    val listState = rememberLazyListState()

    val photoPicker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) {
            attachedImageB64 = repo.compressUriToBase64(uri, maxSide = 1280, quality = 72)
        }
    }
    val filePicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) {
            val imported = repo.importWikiUri(uri, targetFolder = "对话附件")
            if (imported != null) {
                attachedFileDoc = imported
            } else {
                repo.showToast("读取所选文件失败")
            }
        }
    }

    LaunchedEffect(conv.id, conv.messages.size) {
        if (conv.messages.isNotEmpty()) {
            listState.scrollToItem(conv.messages.size)
        }
    }
    LaunchedEffect(conv.messages.lastOrNull()?.text?.length) {
        if (conv.messages.isNotEmpty() && repo.aiRunning) {
            listState.scrollToItem(conv.messages.size)
        }
    }

    Column(modifier = Modifier.fillMaxSize().studioBrickPaper(MaterialTheme.colorScheme.background,MaterialTheme.colorScheme.outline).then(if (embedded) Modifier else Modifier.imePadding())) {
        if (embedded) {
            Column(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.surfaceVariant)) {
                Row(Modifier.fillMaxWidth().heightIn(min = 40.dp).padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                    IconButton(onClick = { focus.clearFocus(); if (isExpandedChat) repo.closeStudioPanel() else repo.openStudioPanel(InkTab.AI) }, modifier = Modifier.size(36.dp)) {
                        Icon(if (isExpandedChat) Icons.Outlined.CloseFullscreen else Icons.Outlined.OpenInFull, contentDescription = if (isExpandedChat) "显示工作室" else "全屏展开对话", modifier = Modifier.size(18.dp))
                    }
                    TextButton(onClick = { focus.clearFocus(); showBrainDialog = true }, modifier = Modifier.weight(1f), contentPadding = PaddingValues(horizontal = 4.dp, vertical = 2.dp)) {
                        StudioGlyph("ai", Modifier.size(22.dp))
                        Spacer(Modifier.width(7.dp))
                        Column(Modifier.weight(1f), horizontalAlignment = Alignment.Start) {
                            Text("小墨", fontWeight = FontWeight.Bold, fontSize = 15.sp)
                            val sub = when {
                                repo.aiRunning -> "正在处理任务"
                                repo.memories.isNotEmpty() || repo.episodes.isNotEmpty() -> "${repo.memories.size} 记忆 · ${repo.episodes.size} 纪要"
                                else -> "单一主线 · 同屏直聊"
                            }
                            Text(sub, fontSize = 10.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                    IconButton(onClick = { showSearchBar = !showSearchBar; if (!showSearchBar) searchQuery = "" }, modifier = Modifier.size(34.dp)) {
                        Icon(if (showSearchBar) Icons.Outlined.Close else Icons.Outlined.Search, contentDescription = "搜索对话", modifier = Modifier.size(18.dp))
                    }
                    IconButton(onClick = {
                        focus.clearFocus()
                        val unarchived = repo.startNewTopic()
                        if (unarchived.size >= 2) scope.launch(kotlinx.coroutines.Dispatchers.IO) { InkordAndroidAgent.archiveSliceIntoEpisode(repo, unarchived) }
                    }, modifier = Modifier.size(34.dp)) {
                        Icon(Icons.Outlined.PlaylistAdd, contentDescription = "开启新话题", modifier = Modifier.size(18.dp))
                    }
                    IconButton(onClick = { focus.clearFocus(); showBrainDialog = true }, modifier = Modifier.size(34.dp)) {
                        Icon(Icons.Outlined.Psychology, contentDescription = "小墨大脑", modifier = Modifier.size(18.dp))
                    }
                    if (showEmbeddedSettings) { IconButton(onClick = { repo.showGlobalSettings = true }, modifier = Modifier.size(34.dp)) { Icon(Icons.Outlined.Settings, contentDescription = "设置", modifier = Modifier.size(18.dp)) } }
                }
                if (showSearchBar) {
                    Row(
                        Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.surface).padding(horizontal = 10.dp, vertical = 5.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Icon(Icons.Outlined.Search, contentDescription = null, modifier = Modifier.size(15.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
                        BasicTextField(
                            value = searchQuery,
                            onValueChange = { searchQuery = it },
                            singleLine = true,
                            textStyle = TextStyle(color = MaterialTheme.colorScheme.onSurface, fontSize = 12.sp),
                            cursorBrush = SolidColor(MaterialTheme.colorScheme.primary),
                            modifier = Modifier.weight(1f),
                            decorationBox = { inner ->
                                if (searchQuery.isEmpty()) Text("搜索小墨聊天主线…", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                inner()
                            }
                        )
                        if (searchQuery.isNotEmpty()) {
                            IconButton(onClick = { searchQuery = "" }, modifier = Modifier.size(22.dp)) {
                                Icon(Icons.Filled.Cancel, contentDescription = "清空搜索", modifier = Modifier.size(15.dp))
                            }
                        }
                    }
                }
            }
        } else CenterAlignedTopAppBar(
            title = {
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.clickable { showBrainDialog = true }) {
                    Text("小墨 · ${repo.memories.size}记忆", fontWeight = FontWeight.Bold, fontSize = 16.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            },
            navigationIcon = { AccountAvatarButton(repo) },
            actions = {
                IconButton(onClick = { showSearchBar = !showSearchBar; if (!showSearchBar) searchQuery = "" }) { Icon(Icons.Outlined.Search, contentDescription = "搜索") }
                IconButton(onClick = {
                    val unarchived = repo.startNewTopic()
                    if (unarchived.size >= 2) scope.launch(kotlinx.coroutines.Dispatchers.IO) { InkordAndroidAgent.archiveSliceIntoEpisode(repo, unarchived) }
                }) { Icon(Icons.Outlined.PlaylistAdd, contentDescription = "开启新话题") }
                IconButton(onClick = { showBrainDialog = true }) { Icon(Icons.Outlined.Psychology, contentDescription = "小墨大脑") }
                IconButton(onClick = { repo.showGlobalSettings = true }) { Icon(Icons.Outlined.Settings, contentDescription = "设置") }
            }
        )

        LazyColumn(
            state = listState,
            modifier = Modifier.weight(1f).fillMaxWidth(),
            contentPadding = PaddingValues(14.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            if (conv.messages.isEmpty() && embedded) {
                item {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text("开始和小墨对话", fontWeight = FontWeight.Bold, fontSize = 16.sp)
                        Text("对话记录会在这里持续显示。可以提问、交办任务或添加附件。", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        if (repo.aiApiKey.isBlank()) TextButton(onClick = { repo.showGlobalSettings = true }) { Text("配置 AI 模型") }
                        Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            listOf("查今日安排", "查本月账单", "今晚吃啥", "查知识库").forEach { prompt ->
                                OutlinedButton(onClick = { inputText = prompt }, shape = StudioPixel) { Text(prompt, fontSize = 12.sp) }
                            }
                        }
                    }
                }
            } else if (conv.messages.isEmpty()) {
                item {
                    InkGroupCard {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            Icon(Icons.Filled.AutoAwesome, contentDescription = null, modifier = Modifier.size(20.dp))
                            Text("墨序 AI 核心大脑", fontWeight = FontWeight.Bold, fontSize = 17.sp)
                        }
                        Text("支持多对话切换、发图识图、6 档深度思考强度、联网搜索与网页正文抓取，直接联动记账、全格式知识库、提醒与小厨房。", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                            Text("${repo.aiProvider.label} · ${repo.aiModel}", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.weight(1f))
                            TextButton(onClick = { repo.showGlobalSettings = true }) { Text("切换模型", fontSize = 12.sp) }
                        }
                    }
                }
                if (repo.aiApiKey.isBlank()) {
                    item {
                        InkGroupCard {
                            Text("尚未配置 API Key", fontWeight = FontWeight.Bold, fontSize = 14.sp, color = Color(0xFFF97316))
                            Text("支持 DeepSeek、Gemini 或任意 OpenAI 兼容接口，密钥仅保存在本机。", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            Button(onClick = { repo.showGlobalSettings = true }) { Text("前往全局设置配置 API Key") }
                        }
                    }
                }
                val starters = listOf("汇总今天待办、本月支出与净资产", "帮我联网搜一下今天最新的科技新闻", "帮我记一笔午饭 32 元，用微信付款", "看看小厨房里有什么菜")
                items(starters) { prompt ->
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(StudioPixel)
                            .background(MaterialTheme.colorScheme.surface)
                            .clickable { scope.launch { InkordAndroidAgent.send(repo, prompt) } }
                            .padding(13.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(prompt, fontSize = 14.sp, modifier = Modifier.weight(1f))
                        Icon(Icons.Outlined.NorthEast, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(16.dp))
                    }
                }
            } else {
                val qClean = searchQuery.trim().lowercase()
                val visibleList = if (qClean.isEmpty()) conv.messages else conv.messages.filter { !it.isTopicDivider && it.text.lowercase().contains(qClean) }
                if (qClean.isNotEmpty()) {
                    item(key = "__search_count__") {
                        Text("找到 ${visibleList.size} 条匹配消息", fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
                items(visibleList.indices.toList(), key = { visibleList[it].id }) { msgIdx ->
                    val msg = visibleList[msgIdx]
                    val msgDay = InkFmt.todayString(java.util.Date(msg.createdAt))
                    val prevDay = if (msgIdx > 0) InkFmt.todayString(java.util.Date(visibleList[msgIdx - 1].createdAt)) else ""
                    if (qClean.isEmpty() && msgDay != prevDay) {
                        val todayStr = InkFmt.todayString()
                        Box(Modifier.fillMaxWidth().padding(vertical = 2.dp), contentAlignment = Alignment.Center) {
                            Text(
                                if (msgDay == todayStr) "今天 · $msgDay" else msgDay,
                                fontSize = 10.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.clip(StudioPixel).background(MaterialTheme.colorScheme.surfaceVariant).padding(horizontal = 10.dp, vertical = 3.dp)
                            )
                        }
                    }
                    if (msg.isTopicDivider) {
                        Row(Modifier.fillMaxWidth().padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            HorizontalDivider(Modifier.weight(1f), thickness = 1.dp, color = MaterialTheme.colorScheme.outline.copy(alpha = 0.5f))
                            Text(msg.text, fontSize = 10.sp, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.primary)
                            HorizontalDivider(Modifier.weight(1f), thickness = 1.dp, color = MaterialTheme.colorScheme.outline.copy(alpha = 0.5f))
                        }
                        return@items
                    }
                    val isUser = msg.role == "user"
                    var expandThink by remember(msg.id) { mutableStateOf(false) }
                    Column(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalAlignment = if (isUser) Alignment.End else Alignment.Start,
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        if (!isUser && msg.reasoning.isNotBlank()) {
                            Column(
                                modifier = Modifier
                                    .fillMaxWidth(0.94f)
                                    .clip(StudioPixel)
                                    .background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.05f))
                                    .border(0.7.dp, MaterialTheme.colorScheme.onSurface.copy(alpha = 0.08f), StudioPixel)
                                    .clickable { expandThink = !expandThink }
                                    .padding(10.dp)
                            ) {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Icon(Icons.Outlined.Psychology, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(14.dp))
                                    Spacer(Modifier.width(5.dp))
                                    Text("思考过程（${msg.reasoning.length} 字）", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.weight(1f))
                                    Icon(if (expandThink) Icons.Outlined.KeyboardArrowUp else Icons.Outlined.KeyboardArrowDown, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(16.dp))
                                }
                                if (expandThink) {
                                    HorizontalDivider(modifier = Modifier.padding(vertical = 6.dp), thickness = 0.5.dp)
                                    Text(msg.reasoning, fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, lineHeight = 18.sp)
                                }
                            }
                        }
                        if (!isUser && msg.traces.isNotEmpty()) {
                            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                msg.traces.forEach { tr ->
                                    Row(
                                        modifier = Modifier.clip(StudioPixel).background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.05f)).padding(horizontal = 10.dp, vertical = 5.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(5.dp)
                                    ) {
                                        Icon(if (tr.ok) Icons.Filled.CheckCircle else Icons.Filled.Error, contentDescription = null, tint = if (tr.ok) Color(0xFF22C55E) else Color(0xFFF97316), modifier = Modifier.size(14.dp))
                                        Text(tr.name, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                                    }
                                }
                            }
                        }
                        Surface(
                            shape = StudioPixel,
                            border = androidx.compose.foundation.BorderStroke(1.5.dp, MaterialTheme.colorScheme.outline),
                            color = if (isUser) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.surface,
                            modifier = Modifier.widthIn(max = 330.dp)
                        ) {
                            Column(modifier = Modifier.padding(horizontal = 13.dp, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                if (isUser && !msg.attachmentNote.isNullOrBlank()) {
                                    Text("📷 ${msg.attachmentNote}", fontSize = 11.sp, color = MaterialTheme.colorScheme.onPrimary.copy(alpha = 0.8f))
                                }
                                if (isUser) {
                                    Text(msg.text, color = MaterialTheme.colorScheme.onPrimary, fontSize = 14.sp)
                                } else {
                                    SelectionContainer { SimpleMarkdownView(msg.text) }
                                }
                            }
                        }
                        if (!isUser && msg.traces.isNotEmpty()) {
                            val jumpItems = remember(msg.traces) {
                                val seen = mutableSetOf<String>()
                                val out = mutableListOf<Triple<String, String, () -> Unit>>()
                                msg.traces.filter { it.ok }.forEach { tr ->
                                    val low = tr.name.lowercase()
                                    when {
                                        low == "reminder_send_family" || low == "reminder_family_status" ->
                                            if (seen.add("fam_rem")) out.add(Triple("today", "查看家庭提醒 →") { repo.showFamilyReminderCenter = true })
                                        low.startsWith("ledger_") || low.contains("budget") ->
                                            if (seen.add("ledger")) out.add(Triple("ledger", "去记账查看 →") { repo.openStudioPanel(InkTab.LEDGER, "list") })
                                        low.startsWith("kitchen_") || low.contains("dish") || low.contains("recipe") -> {
                                            val sec = if (low.contains("order")) "orders" else "menu"
                                            if (seen.add("kitchen_$sec")) out.add(Triple("kitchen", if (sec == "orders") "看今日餐单 →" else "去小厨房查看 →") { repo.openStudioPanel(InkTab.KITCHEN, sec) })
                                        }
                                        low.startsWith("wiki_") ->
                                            if (seen.add("wiki")) out.add(Triple("wiki", "去知识库查看 →") { repo.openStudioPanel(InkTab.WIKI) })
                                        low.startsWith("reminder_") || low.startsWith("calendar_") || low.startsWith("todo_") ->
                                            if (seen.add("today")) out.add(Triple("today", "去今天日程 →") { repo.openStudioPanel(InkTab.TODAY, "reminders") })
                                    }
                                }
                                out
                            }
                            if (jumpItems.isNotEmpty()) {
                                Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                    jumpItems.forEach { (glyph, label, onJump) ->
                                        Surface(
                                            shape = StudioPixel,
                                            color = MaterialTheme.colorScheme.surfaceVariant,
                                            border = androidx.compose.foundation.BorderStroke(1.2.dp, MaterialTheme.colorScheme.primary),
                                            modifier = Modifier.clickable { focus.clearFocus(); onJump() }
                                        ) {
                                            Row(
                                                Modifier.padding(horizontal = 9.dp, vertical = 5.dp),
                                                verticalAlignment = Alignment.CenterVertically,
                                                horizontalArrangement = Arrangement.spacedBy(4.dp)
                                            ) {
                                                StudioGlyph(glyph, Modifier.size(14.dp))
                                                Text(label, fontSize = 11.sp, fontWeight = FontWeight.Bold)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        if (!isUser && msg.learnedMemories.isNotEmpty()) {
                            Row(
                                modifier = Modifier.horizontalScroll(rememberScrollState()),
                                horizontalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                msg.learnedMemories.forEach { memLabel ->
                                    Surface(
                                        shape = StudioPixel,
                                        color = MaterialTheme.colorScheme.surfaceVariant,
                                        modifier = Modifier.clickable { brainTab = 0; showBrainDialog = true }
                                    ) {
                                        Row(
                                            Modifier.padding(horizontal = 8.dp, vertical = 4.dp),
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.spacedBy(4.dp)
                                        ) {
                                            Icon(Icons.Outlined.Psychology, contentDescription = null, modifier = Modifier.size(13.dp), tint = MaterialTheme.colorScheme.primary)
                                            Text("已记住：$memLabel", fontSize = 10.sp, fontWeight = FontWeight.Medium, color = MaterialTheme.colorScheme.primary, maxLines = 1)
                                        }
                                    }
                                }
                            }
                        }
                        if (qClean.isEmpty() && conv.compactedBeforeCount > 0 && msgIdx == conv.compactedBeforeCount - 1 && conv.compactedSummary.isNotBlank()) {
                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clip(StudioPixel)
                                    .background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.05f))
                                    .clickable { expandCompacted = !expandCompacted }
                                    .padding(horizontal = 12.dp, vertical = 8.dp),
                                verticalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Icon(Icons.Outlined.Compress, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(14.dp))
                                    Spacer(Modifier.width(6.dp))
                                    Text("以上 ${conv.compactedBeforeCount} 条对话已压缩为摘要（点击${if (expandCompacted) "收起" else "查看"}）", fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.weight(1f))
                                }
                                if (expandCompacted) {
                                    HorizontalDivider(thickness = 0.5.dp)
                                    Text(conv.compactedSummary, fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                }
                            }
                        }
                    }
                }
                item(key = "__chat_bottom__") {
                    Spacer(Modifier.height(2.dp))
                }
            }
        }

        if (repo.aiRunning) {
            Row(modifier = Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.surface).padding(horizontal = 16.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                CircularProgressIndicator(modifier = Modifier.size(15.dp), strokeWidth = 2.dp)
                Text(repo.aiStatus.ifBlank { "思考中…" }, fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }

        // Bottom Composer: iOS-Matched Thinking Pill + Context + Quota + Model + Input + Send
        LaunchedEffect(repo.aiApiKey, repo.aiProvider, repo.aiCustomUrl) {
            InkordAndroidAgent.refreshAiQuota(repo, silent = true)
        }
        var showQuotaMenu by remember { mutableStateOf(false) }
        repo.studioChatContext?.let { ctx ->
            Surface(color = MaterialTheme.colorScheme.surfaceVariant, border = androidx.compose.foundation.BorderStroke(1.dp, MaterialTheme.colorScheme.outline)) {
                Column(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp), verticalArrangement = Arrangement.spacedBy(5.dp)) {
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        Text(ctx.badgeTitle, fontSize = 11.sp, fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.primary, modifier = Modifier.weight(1f))
                        IconButton(onClick = { repo.studioChatContext = null }, modifier = Modifier.size(22.dp)) {
                            Icon(Icons.Filled.Cancel, contentDescription = "清除上下文", modifier = Modifier.size(16.dp))
                        }
                    }
                    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        ctx.quickPrompts.forEach { qp ->
                            Surface(
                                shape = StudioPixel,
                                color = MaterialTheme.colorScheme.surface,
                                border = androidx.compose.foundation.BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
                                modifier = Modifier.clickable {
                                    val fullPrompt = "[${ctx.contextPrompt}]\n$qp"
                                    repo.studioChatContext = null
                                    focus.clearFocus()
                                    scope.launch { InkordAndroidAgent.send(repo, fullPrompt) }
                                }
                            ) {
                                Text(qp, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp))
                            }
                        }
                    }
                }
            }
        }
        Surface(color = MaterialTheme.colorScheme.surfaceVariant, border = androidx.compose.foundation.BorderStroke(1.dp, MaterialTheme.colorScheme.outline)) {
            Column(modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Row(
                    modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Box {
                        val active = conv.thinkingLevel != ThinkingLevel.OFF
                        Surface(
                            shape = StudioPixel,
                            color = if (active) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.surfaceVariant,
                            modifier = Modifier.clickable { showThinkingMenu = true }
                        ) {
                            Row(modifier = Modifier.padding(horizontal = 10.dp, vertical = 5.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                                Icon(Icons.Outlined.Psychology, contentDescription = null, tint = if (active) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(14.dp))
                                Text(conv.thinkingLevel.badge, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = if (active) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurfaceVariant)
                                Icon(Icons.Outlined.UnfoldMore, contentDescription = null, tint = if (active) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(12.dp))
                            }
                        }
                        DropdownMenu(expanded = showThinkingMenu, onDismissRequest = { showThinkingMenu = false }) {
                            ThinkingLevel.entries.forEach { lvl ->
                                DropdownMenuItem(
                                    text = {
                                        Column {
                                            Text("${lvl.label} · 最多 ${lvl.maxRounds} 轮", fontWeight = if (lvl == conv.thinkingLevel) FontWeight.Bold else FontWeight.Normal)
                                            Text(lvl.subtitle, fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                        }
                                    },
                                    onClick = { repo.setActiveThinkingLevel(lvl); showThinkingMenu = false }
                                )
                            }
                        }
                    }
                    val ctxUsage = AndroidContextBudget.estimateConversation(400, conv, repo.aiModel, repo.aiProvider)
                    val ctxDotColor = when { ctxUsage.ratio >= 0.85f -> Color(0xFFEF4444); ctxUsage.ratio >= 0.70f -> Color(0xFFF97316); else -> Color(0xFF22C55E) }
                    Box {
                        Surface(
                            shape = StudioPixel,
                            color = MaterialTheme.colorScheme.surfaceVariant,
                            modifier = Modifier.clickable { showContextMenu = true }
                        ) {
                            Row(modifier = Modifier.padding(horizontal = 8.dp, vertical = 5.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                                Box(modifier = Modifier.size(6.dp).clip(StudioPixel).background(ctxDotColor))
                                Text(ctxUsage.shortLabel, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                        }
                        DropdownMenu(expanded = showContextMenu, onDismissRequest = { showContextMenu = false }) {
                            DropdownMenuItem(
                                text = { Text("立即压缩早期上下文 (/compact)") },
                                enabled = !repo.aiRunning && conv.messages.size >= 8,
                                onClick = { showContextMenu = false; scope.launch { InkordAndroidAgent.compactConversation(repo, true) } }
                            )
                            DropdownMenuItem(
                                text = { Text("管理 AI 长期记忆（${repo.memories.size} 条）") },
                                onClick = { showContextMenu = false; repo.showGlobalSettings = true }
                            )
                        }
                    }
                    // AI Quota & Balance Pill (Right Next to Context Indicator)
                    val qState = repo.aiQuotaState
                    val hasAiKey = repo.aiApiKey.isNotBlank()
                    val qDotColor = when {
                        !hasAiKey -> Color(0xFF9CA3AF)
                        qState.isLow -> Color(0xFFEF4444)
                        qState.hasBalance -> Color(0xFF22C55E)
                        else -> Color(0xFF3B82F6)
                    }
                    Box {
                        Surface(
                            shape = StudioPixel,
                            color = MaterialTheme.colorScheme.surfaceVariant,
                            modifier = Modifier.clickable { showQuotaMenu = true }
                        ) {
                            Row(modifier = Modifier.padding(horizontal = 8.dp, vertical = 5.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                                Box(modifier = Modifier.size(6.dp).clip(StudioPixel).background(qDotColor))
                                Text(
                                    if (repo.aiQuotaLoading) "查询中…" else qState.shortLabel(repo.todayAiTotalTokens, hasAiKey),
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = if (qState.isLow) Color(0xFFEF4444) else MaterialTheme.colorScheme.onSurface
                                )
                            }
                        }
                        DropdownMenu(expanded = showQuotaMenu, onDismissRequest = { showQuotaMenu = false }) {
                            DropdownMenuItem(
                                text = {
                                    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                        Text(qState.detailLine, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                                        Text(
                                            "今日消耗：输入 ${AndroidAiQuotaState.formatTokens(repo.todayAiPromptTokens)} · 输出 ${AndroidAiQuotaState.formatTokens(repo.todayAiCompletionTokens)}（${repo.todayAiRequests} 次）",
                                            fontSize = 11.sp,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant
                                        )
                                        if (qState.updatedAtLabel.isNotBlank()) {
                                            Text("上次刷新：${qState.updatedAtLabel}", fontSize = 10.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                        }
                                    }
                                },
                                onClick = { showQuotaMenu = false }
                            )
                            DropdownMenuItem(
                                text = { Text(if (repo.aiQuotaLoading) "正在刷新余额…" else "立即刷新账户额度") },
                                enabled = !repo.aiQuotaLoading,
                                onClick = {
                                    showQuotaMenu = false
                                    scope.launch { InkordAndroidAgent.refreshAiQuota(repo, silent = false) }
                                }
                            )
                            DropdownMenuItem(
                                text = { Text("配置 API Key 与供应商") },
                                onClick = { showQuotaMenu = false; repo.showGlobalSettings = true }
                            )
                        }
                    }
                    var showModelMenu by remember { mutableStateOf(false) }
                    Box {
                        Surface(
                            shape = StudioPixel,
                            color = MaterialTheme.colorScheme.surfaceVariant,
                            modifier = Modifier.clickable { showModelMenu = true }
                        ) {
                            Row(modifier = Modifier.padding(horizontal = 8.dp, vertical = 5.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                                Icon(Icons.Outlined.Memory, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(12.dp))
                                Text(repo.aiModel.substringAfterLast("/").take(12), fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.onSurface)
                            }
                        }
                        DropdownMenu(expanded = showModelMenu, onDismissRequest = { showModelMenu = false }) {
                            AndroidModelProfileStore.profiles.forEach { prof ->
                                DropdownMenuItem(
                                    text = { Text("${prof.name} (${prof.model.take(16)})", fontWeight = if (AndroidModelProfileStore.activeProfileId == prof.id) FontWeight.Bold else FontWeight.Normal) },
                                    onClick = { AndroidModelProfileStore.applyProfile(prof, repo); showModelMenu = false; repo.showToast("已切换模型：${prof.name}") }
                                )
                            }
                            DropdownMenuItem(
                                text = { Text("管理多模型 / 技能 (${AndroidSkillStore.activeSkills().size}) / MCP (${AndroidMCPClientManager.allEnabledTools().size})…") },
                                onClick = { showModelMenu = false; repo.showGlobalSettings = true }
                            )
                        }
                    }
                    if (conv.thinkingLevel != ThinkingLevel.OFF) {
                        Text("≤${conv.thinkingLevel.maxRounds}轮", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }

                if (attachedImageB64 != null) {
                    Row(
                        modifier = Modifier.fillMaxWidth().clip(StudioPixel).background(MaterialTheme.colorScheme.surfaceVariant).padding(8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Text("已附加图片（多模态模型同步识图）", fontSize = 12.sp, modifier = Modifier.weight(1f))
                        IconButton(onClick = { attachedImageB64 = null }, modifier = Modifier.size(24.dp)) {
                            Icon(Icons.Filled.Cancel, contentDescription = "清除", modifier = Modifier.size(18.dp))
                        }
                    }
                }

                attachedFileDoc?.let { fDoc ->
                    Row(
                        modifier = Modifier.fillMaxWidth().clip(StudioPixel).background(MaterialTheme.colorScheme.surfaceVariant).padding(8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Icon(Icons.Outlined.Description, contentDescription = null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(18.dp))
                        Text("已附加：${fDoc.title} (${fDoc.format} · ${fDoc.content.length}字)", fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                        IconButton(onClick = { attachedFileDoc = null }, modifier = Modifier.size(24.dp)) {
                            Icon(Icons.Filled.Cancel, contentDescription = "清除", modifier = Modifier.size(18.dp))
                        }
                    }
                }

                Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    IconButton(onClick = { filePicker.launch(arrayOf("*/*")) }, modifier = Modifier.size(40.dp)) {
                        Icon(Icons.Outlined.AttachFile, contentDescription = "附加文件", tint = if (attachedFileDoc != null) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    IconButton(onClick = { photoPicker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }, modifier = Modifier.size(40.dp)) {
                        Icon(Icons.Outlined.AddPhotoAlternate, contentDescription = "附加图片", tint = if (attachedImageB64 != null) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    OutlinedTextField(
                        value = inputText,
                        onValueChange = { inputText = it },
                        placeholder = { Text("给小墨发消息", fontSize = 13.sp) },
                        maxLines = 3,
                        shape = StudioPixel,
                        modifier = Modifier.weight(1f)
                    )
                    FilledIconButton(
                        onClick = {
                            var q = inputText.trim()
                            val img = attachedImageB64
                            val fDoc = attachedFileDoc
                            inputText = ""; attachedImageB64 = null; attachedFileDoc = null
                            if (fDoc != null) {
                                val baseQ = q.ifBlank { "请阅读并分析我附上的文件《${fDoc.title}》" }
                                val snip = fDoc.content.take(10_000)
                                val bodyNote = if (snip.isBlank()) "（如需深入检索可调用 wiki_read(id=\"${fDoc.id}\")）"
                                else "已提取正文摘录（知识库ID=${fDoc.id}）：\n```\n$snip\n```"
                                q = "$baseQ\n\n【用户附加文件：${fDoc.title}｜格式：${fDoc.format}】\n$bodyNote"
                            }
                            repo.studioChatContext?.let { ctx ->
                                repo.studioChatContext = null
                                q = "[${ctx.contextPrompt}]\n$q"
                            }
                            focus.clearFocus()
                            scope.launch { InkordAndroidAgent.send(repo, q, img) }
                        },
                        enabled = !repo.aiRunning && (inputText.isNotBlank() || attachedImageB64 != null || attachedFileDoc != null)
                    ) {
                        Icon(Icons.Filled.ArrowUpward, contentDescription = "发送")
                    }
                }
            }
        }
    }

    if (showBrainDialog) {
        AlertDialog(
            onDismissRequest = { showBrainDialog = false },
            title = { Text("小墨大脑", fontWeight = FontWeight.Bold) },
            text = {
                Column(modifier = Modifier.fillMaxWidth().heightIn(max = 430.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    InkSegmentedControl(
                        items = listOf("记忆(${repo.memories.size})", "纪要(${repo.episodes.size})", "上下文"),
                        selectedIndex = brainTab,
                        onSelect = { brainTab = it }
                    )
                    Column(modifier = Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        when (brainTab) {
                            0 -> {
                                Row(horizontalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.horizontalScroll(rememberScrollState())) {
                                    listOf("档案", "偏好", "项目", "人际", "规则", "记账", "饮食", "习惯").forEach { cat ->
                                        val sel = newMemCat == cat
                                        Surface(
                                            shape = StudioPixel,
                                            color = if (sel) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.surfaceVariant,
                                            modifier = Modifier.clickable { newMemCat = cat }
                                        ) {
                                            Text(cat, fontSize = 11.sp, color = if (sel) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurface, modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp))
                                        }
                                    }
                                }
                                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                    OutlinedTextField(
                                        value = newMemText,
                                        onValueChange = { newMemText = it },
                                        placeholder = { Text("添加一条长期记忆…", fontSize = 12.sp) },
                                        singleLine = true,
                                        modifier = Modifier.weight(1f)
                                    )
                                    Button(
                                        onClick = {
                                            if (repo.upsertMemory(newMemCat, newMemText, source = "manual") != null) newMemText = ""
                                        },
                                        enabled = newMemText.isNotBlank(),
                                        shape = StudioPixel
                                    ) { Text("记住", fontSize = 12.sp) }
                                }
                                if (repo.memories.isEmpty()) {
                                    Text("暂无长期记忆。聊天中提及偏好、项目或规则时，小墨会在后台自动记住。", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                } else {
                                    repo.memories.forEach { m ->
                                        Row(
                                            modifier = Modifier.fillMaxWidth().clip(StudioPixel).background(MaterialTheme.colorScheme.surfaceVariant).padding(8.dp),
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                                        ) {
                                            IconButton(onClick = { repo.toggleMemoryPin(m.id) }, modifier = Modifier.size(28.dp)) {
                                                Icon(if (m.pinned) Icons.Filled.PushPin else Icons.Outlined.PushPin, contentDescription = "置顶", tint = if (m.pinned) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(16.dp))
                                            }
                                            Column(modifier = Modifier.weight(1f)) {
                                                Text("${m.category}${if (m.source == "auto") " · 自动抽取" else ""}", fontSize = 10.sp, fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.primary)
                                                Text(m.content, fontSize = 12.sp)
                                            }
                                            IconButton(onClick = { repo.deleteMemory(m.id) }, modifier = Modifier.size(28.dp)) {
                                                Icon(Icons.Outlined.DeleteOutline, contentDescription = "删除", modifier = Modifier.size(16.dp))
                                            }
                                        }
                                    }
                                }
                            }
                            1 -> {
                                if (repo.episodes.isEmpty()) {
                                    Text("暂无情景纪要。开启新话题或上下文自动压缩时，小墨会自动沉淀纪要卡供随时回忆。", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                } else {
                                    repo.episodes.forEach { ep ->
                                        Column(
                                            modifier = Modifier.fillMaxWidth().clip(StudioPixel).background(MaterialTheme.colorScheme.surfaceVariant).padding(9.dp),
                                            verticalArrangement = Arrangement.spacedBy(4.dp)
                                        ) {
                                            Row(verticalAlignment = Alignment.CenterVertically) {
                                                Text(ep.topic, fontWeight = FontWeight.Bold, fontSize = 13.sp, modifier = Modifier.weight(1f))
                                                Text(ep.day, fontSize = 10.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                                IconButton(onClick = { repo.deleteEpisode(ep.id) }, modifier = Modifier.size(24.dp)) {
                                                    Icon(Icons.Outlined.DeleteOutline, contentDescription = "删除纪要", modifier = Modifier.size(15.dp))
                                                }
                                            }
                                            Text(ep.summary, fontSize = 12.sp)
                                            if (ep.decisions.isNotEmpty()) {
                                                Text("结论：" + ep.decisions.joinToString(" · "), fontSize = 11.sp, color = MaterialTheme.colorScheme.primary)
                                            }
                                        }
                                    }
                                }
                            }
                            else -> {
                                val ctxUsage = AndroidContextBudget.estimateConversation(2800, conv, repo.aiModel, repo.aiProvider)
                                Text("当前上下文占用：${ctxUsage.shortLabel}", fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                                LinearProgressIndicator(progress = { ctxUsage.ratio.coerceIn(0f, 1f) }, modifier = Modifier.fillMaxWidth())
                                Text("主线消息：${conv.messages.count { !it.isTopicDivider }} 条 · 长期记忆：${repo.memories.size} 条 · 情景纪要：${repo.episodes.size} 篇", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                OutlinedButton(
                                    onClick = {
                                        showBrainDialog = false
                                        val unarchived = repo.startNewTopic()
                                        if (unarchived.size >= 2) scope.launch(kotlinx.coroutines.Dispatchers.IO) { InkordAndroidAgent.archiveSliceIntoEpisode(repo, unarchived) }
                                    },
                                    modifier = Modifier.fillMaxWidth(),
                                    shape = StudioPixel
                                ) { Text("开启新话题分割线（沉淀当前纪要）", fontSize = 12.sp) }
                                OutlinedButton(
                                    onClick = {
                                        showBrainDialog = false
                                        scope.launch { InkordAndroidAgent.compactConversation(repo, manual = true) }
                                    },
                                    modifier = Modifier.fillMaxWidth(),
                                    shape = StudioPixel
                                ) { Text("立即压缩当前工作记忆", fontSize = 12.sp) }
                            }
                        }
                    }
                }
            },
            confirmButton = { TextButton(onClick = { showBrainDialog = false }) { Text("完成") } }
        )
    }
}

private val markdownInlineToken = Regex("""(\*\*[^*]+\*\*|__[^_]+__|`[^`]+`|\*[^*\n]+\*|_[^_\n]+_)""")
private fun markdownInline(raw: String) = buildAnnotatedString {
    var end = 0
    markdownInlineToken.findAll(raw).forEach { token ->
        append(raw.substring(end, token.range.first))
        val v = token.value
        when {
            v.startsWith("**") || v.startsWith("__") -> withStyle(SpanStyle(fontWeight = FontWeight.Bold)) { append(v.drop(2).dropLast(2)) }
            v.startsWith("`") -> withStyle(SpanStyle(fontFamily = FontFamily.Monospace)) { append(v.drop(1).dropLast(1)) }
            else -> withStyle(SpanStyle(fontStyle = FontStyle.Italic)) { append(v.drop(1).dropLast(1)) }
        }
        end = token.range.last + 1
    }
    append(raw.substring(end))
}

@Composable
fun SimpleMarkdownView(raw: String) {
    val lines = raw.replace("\r\n", "\n").split("\n")
    Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
        var i = 0
        while (i < lines.size) {
            val trimmed = lines[i].trim()
            if (trimmed.startsWith("```")) {
                val buf = mutableListOf<String>()
                i++
                while (i < lines.size && !lines[i].trim().startsWith("```")) { buf.add(lines[i]); i++ }
                Surface(shape = StudioPixel, color = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.07f), modifier = Modifier.fillMaxWidth()) {
                    Text(buf.joinToString("\n"), fontFamily = FontFamily.Monospace, fontSize = 12.sp, modifier = Modifier.padding(8.dp))
                }
            } else if (trimmed.startsWith("|") && trimmed.endsWith("|") && trimmed.length > 2) {
                val rows = mutableListOf<List<String>>()
                while (i < lines.size && lines[i].trim().startsWith("|") && lines[i].trim().endsWith("|")) {
                    val cells = lines[i].trim().drop(1).dropLast(1).split("|").map { it.trim() }
                    val isSep = cells.all { it.replace("-", "").replace(":", "").isEmpty() && it.isNotEmpty() }
                    if (!isSep) rows.add(cells)
                    i++
                }
                i--
                if (rows.isNotEmpty()) {
                    Column(
                        modifier = Modifier.fillMaxWidth().clip(StudioPixel)
                            .background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.04f))
                            .border(0.6.dp, MaterialTheme.colorScheme.onSurface.copy(alpha = 0.12f), StudioPixel)
                    ) {
                        rows.forEachIndexed { rIdx, cols ->
                            Row(
                                modifier = Modifier.fillMaxWidth().background(if (rIdx == 0) MaterialTheme.colorScheme.onSurface.copy(alpha = 0.08f) else Color.Transparent).padding(horizontal = 8.dp, vertical = 5.dp),
                                horizontalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                cols.forEach { cell ->
                                    Text(markdownInline(cell), fontSize = 12.sp, fontWeight = if (rIdx == 0) FontWeight.Bold else FontWeight.Normal, modifier = Modifier.weight(1f))
                                }
                            }
                            if (rIdx < rows.lastIndex) HorizontalDivider(thickness = 0.5.dp)
                        }
                    }
                }
            } else if (trimmed.startsWith("### ") || trimmed.startsWith("## ") || trimmed.startsWith("# ")) {
                Text(markdownInline(trimmed.trimStart('#').trim()), fontWeight = FontWeight.Bold, fontSize = 14.sp)
            } else if (trimmed.startsWith("- ") || trimmed.startsWith("* ")) {
                Text(markdownInline("• ${trimmed.drop(2)}"), fontSize = 14.sp)
            } else if (trimmed.startsWith("> ")) {
                Row(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.05f)).padding(8.dp)) {
                    Text(markdownInline(trimmed.drop(2)), fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            } else if (trimmed == "---" || trimmed == "***") {
                HorizontalDivider()
            } else if (trimmed.isNotEmpty()) {
                Text(markdownInline(trimmed), fontSize = 14.sp, lineHeight = 20.sp)
            }
            i++
        }
    }
}
