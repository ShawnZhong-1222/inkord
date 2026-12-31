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

// MARK: - Shared pixel studio palette
@Composable
fun InkordTheme(
    appearanceMode: AndroidAppearanceMode = AndroidAppearanceMode.SYSTEM,
    themeStyle: AndroidThemeStyle = AndroidThemeStyle.INK,
    content: @Composable () -> Unit
) {
    val isDark = when (appearanceMode) {
        AndroidAppearanceMode.DARK -> true
        AndroidAppearanceMode.LIGHT -> false
        AndroidAppearanceMode.SYSTEM -> isSystemInDarkTheme()
    }
    MaterialTheme(colorScheme = themeStyle.toColorScheme(isDark),
        shapes = Shapes(extraSmall = RoundedCornerShape(0.dp), small = RoundedCornerShape(0.dp), medium = RoundedCornerShape(0.dp), large = RoundedCornerShape(0.dp), extraLarge = RoundedCornerShape(0.dp)),
        content = content)
}

// Shared pixel room surfaces. Long text and photos remain at native resolution.
val StudioPixel = GenericShape { size, _ ->
    val c = minOf(5f, size.width / 4f, size.height / 4f)
    moveTo(c, 0f); lineTo(size.width-c, 0f); lineTo(size.width-c,c); lineTo(size.width,c)
    lineTo(size.width,size.height-c); lineTo(size.width-c,size.height-c); lineTo(size.width-c,size.height)
    lineTo(c,size.height); lineTo(c,size.height-c); lineTo(0f,size.height-c); lineTo(0f,c); lineTo(c,c); close()
}
fun Modifier.studioBrickPaper(fill: Color, edge: Color): Modifier = drawBehind {
    drawRect(fill)
    val row = 24.dp.toPx(); val col = 64.dp.toPx()
    var y = 0f; var n = 0
    while (y < size.height) {
        drawLine(edge.copy(alpha = 0.13f), Offset(0f,y), Offset(size.width,y), 1.dp.toPx())
        var x = if (n % 2 == 0) 0f else -col/2
        while (x < size.width) {
            drawLine(edge.copy(alpha=0.13f),Offset(x,y),Offset(x,y+row),1.dp.toPx()); x += col
        }
        y += row; n++
    }
}
@Composable
fun StudioGlyph(kind: String, modifier: Modifier = Modifier.size(24.dp)) {
    val ink = MaterialTheme.colorScheme.onSurface
    val rows = when(kind) {
        "today" -> listOf("01100110","11111111","12222221","13333331","13003031","13333331","13003031","11111111")
        "ledger" -> listOf("00111100","01222210","12233221","12322321","12233221","12232221","01222210","00111100")
        "wiki" -> listOf("00000000","01110110","01210121","01210121","01210121","01110110","11111111","11111111")
        "kitchen" -> listOf("00100100","00100100","00000000","11111110","12222211","12222211","01222100","00111000")
        else -> listOf("00111100","01111110","11222211","12033021","12222221","11111111","01000010","01000010")
    }
    Canvas(modifier) {
        val unit = minOf(size.width,size.height)/8
        rows.forEachIndexed { y, row -> row.forEachIndexed { x, v ->
            val c = when(v) { '1' -> ink; '2' -> Color(0xFFD39A51); '3' -> Color(0xFF7DAA75); else -> Color.Transparent }
            if (v != '0') drawRect(c,Offset(x*unit,y*unit),Size(unit,unit))
        } }
    }
}
// MARK: - Single Pixel Studio Scaffold (persistent native room panels)

@Composable
fun InkordAppRoot(repo: InkordRepository) {
    val snackbarHost = remember { SnackbarHostState() }
    val scope = rememberCoroutineScope()

    LaunchedEffect(repo.toastText) {
        val t = repo.toastText
        if (t != null) {
            snackbarHost.showSnackbar(t, duration = SnackbarDuration.Short)
            repo.toastText = null
        }
    }

    LaunchedEffect(repo.isLoggedIn, repo.activeFamilyId) {
        if (repo.isLoggedIn) {
            InkordHubApi.refreshMe(repo)
            InkordHubApi.checkAppUpdate(repo, silent = true, autoPrompt = true)
            if (repo.activeFamily != null) {
                InkordHubApi.syncFamilyAll(repo)
            }
            InkordHubApi.startRealtime(scope, repo)
        } else {
            InkordHubApi.stopRealtime(repo)
        }
    }

    LaunchedEffect(repo.isLoggedIn, repo.autoCloudSyncEnabled, repo.autoCloudSyncMode, repo.autoCloudSyncHour, repo.autoCloudSyncMinute, repo.autoCloudSyncIntervalHours) {
        if (repo.isLoggedIn && repo.autoCloudSyncEnabled) {
            while (true) {
                InkordHubApi.checkAndRunScheduledBackup(repo)
                kotlinx.coroutines.delay(60_000L)
            }
        }
    }

    InkordTheme(appearanceMode = repo.appearanceMode, themeStyle = repo.themeStyle) {
        val focus = LocalFocusManager.current
        BackHandler(enabled = repo.studioPanel != null && !repo.showAccountCenter && !repo.showGlobalSettings && !repo.showUpdatePrompt) {
            focus.clearFocus()
            repo.closeStudioPanel()
        }
        Scaffold(snackbarHost = { SnackbarHost(snackbarHost) }) { innerPadding ->
            Box(Modifier.fillMaxSize()) {
                // Keep a single chat instance and scene mounted. Only an explicit route opens the agent.
                val showWorkspace = repo.studioPanel == null || repo.studioPanel == InkTab.AI
                BoxWithConstraints(Modifier.fillMaxSize().zIndex(0f).padding(innerPadding)
                    .consumeWindowInsets(innerPadding)
                    .then(if (repo.studioPanel == InkTab.AI) Modifier.imePadding() else Modifier)
                    .then(if (showWorkspace) Modifier else Modifier.alpha(0f).clearAndSetSemantics {})) {
                    // IME insets never decide navigation or collapse the home scene.
                    val agentOpen = repo.studioPanel == InkTab.AI
                    val stageHeight = if (agentOpen) 0.dp else minOf(maxHeight * 0.49f, 440.dp)
                    Column(Modifier.fillMaxSize().studioBrickPaper(MaterialTheme.colorScheme.background, MaterialTheme.colorScheme.outline)) {
                        Box(Modifier.fillMaxWidth().height(stageHeight)) {
                            PixelStudioScreen(repo = repo, visible = repo.studioPanel == null && stageHeight > 0.dp)
                        }
                        if (stageHeight > 0.dp) HorizontalDivider(thickness = 3.dp, color = MaterialTheme.colorScheme.outline)
                        Box(Modifier.weight(1f).fillMaxWidth()) {
                            AiChatScreen(repo, embedded = true, showEmbeddedSettings = agentOpen)
                        }
                    }
                }
                // Keep a room's Compose state (search, cart, scroll, draft) for the current app session.
                InkTab.entries.forEach { panel ->
                    if (panel != InkTab.AI && repo.studioVisitedPanels.contains(panel)) {
                        key(panel) {
                            val active = repo.studioPanel == panel
                            Box(
                                Modifier.fillMaxSize()
                                    .zIndex(if (active) 1f else -1f)
                                    .alpha(if (active) 1f else 0f)
                                    .then(if (active) Modifier else Modifier.clearAndSetSemantics {})
                                    .padding(innerPadding)
                                    .background(MaterialTheme.colorScheme.background)
                            ) {
                                StudioRoomPanel(repo, panel)
                            }
                        }
                    }
                }
            }
        }

        if (repo.showAccountCenter) AccountCenterSheet(repo = repo, onDismiss = { repo.showAccountCenter = false })
        if (repo.showFamilyReminderCenter) FamilyDirectRemindersSheet(repo) { repo.showFamilyReminderCenter = false }
        if (repo.showGlobalSettings) GlobalSettingsSheet(repo = repo, onDismiss = { repo.showGlobalSettings = false })

        val updateRel = repo.latestAndroidRelease
        if (repo.showUpdatePrompt && updateRel != null) {
            val mb = "%.2f MB".format(updateRel.size / (1024.0 * 1024.0))
            AlertDialog(
                onDismissRequest = { if (!repo.updateDownloading) repo.showUpdatePrompt = false },
                icon = { Icon(Icons.Filled.SystemUpdate, contentDescription = null) },
                title = { Text("发现墨序新版本 v${updateRel.version}", fontWeight = FontWeight.Bold, fontSize = 17.sp) },
                text = {
                    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Text(
                            "v${repo.currentAppVersionName()} → v${updateRel.version} (Build ${updateRel.build} · $mb)",
                            fontSize = 12.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = MaterialTheme.colorScheme.primary
                        )
                        if (updateRel.notes.isNotBlank()) {
                            Text(
                                updateRel.notes,
                                fontSize = 13.sp,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .heightIn(max = 180.dp)
                                    .verticalScroll(rememberScrollState())
                            )
                        }
                        if (repo.updateDownloading) {
                            LinearProgressIndicator(
                                progress = { repo.updateProgress },
                                modifier = Modifier.fillMaxWidth()
                            )
                        }
                        if (repo.updateStatusMsg.isNotBlank()) {
                            Text(
                                repo.updateStatusMsg,
                                fontSize = 11.sp,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                    }
                },
                confirmButton = {
                    Button(
                        onClick = { scope.launch { InkordHubApi.downloadAndInstallAndroidApk(repo) } },
                        enabled = !repo.updateDownloading
                    ) {
                        Text(if (repo.updateDownloading) "下载中 ${(repo.updateProgress * 100).toInt()}%" else "立即下载并安装")
                    }
                },
                dismissButton = {
                    if (!repo.updateDownloading) {
                        Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                            TextButton(onClick = { repo.skipUpdateBuild(updateRel.build) }) {
                                Text("跳过此版", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                            TextButton(onClick = { repo.showUpdatePrompt = false }) {
                                Text("稍后再说", fontSize = 12.sp)
                            }
                        }
                    }
                }
            )
        }
    }
}

@Composable
private fun StudioRoomPanel(repo: InkordRepository, panel: InkTab) {
    val focus = LocalFocusManager.current
    val (room, icon) = when (panel) {
        InkTab.TODAY -> "日历墙" to Icons.Outlined.CalendarToday
        InkTab.LEDGER -> "财务桌" to Icons.Outlined.AccountBalanceWallet
        InkTab.AI -> "小墨工位" to Icons.Outlined.AutoAwesome
        InkTab.WIKI -> "书架" to Icons.Outlined.MenuBook
        InkTab.KITCHEN -> "小厨房" to Icons.Outlined.Restaurant
    }
    Column(Modifier.fillMaxSize()) {
        Row(
            Modifier.fillMaxWidth().heightIn(min = 48.dp)
                .background(MaterialTheme.colorScheme.surfaceVariant).padding(horizontal = 12.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            TextButton(onClick = { focus.clearFocus(); repo.closeStudioPanel() }, modifier = Modifier.heightIn(min = 44.dp)) {
                Icon(Icons.Outlined.ChevronLeft, contentDescription = "返回工作室")
                Text("工作室", fontWeight = FontWeight.SemiBold)
            }
            Spacer(Modifier.weight(1f))
            Surface(shape = StudioPixel, color = MaterialTheme.colorScheme.surfaceVariant, border = androidx.compose.foundation.BorderStroke(1.5.dp, MaterialTheme.colorScheme.outline)) {
                Row(Modifier.padding(horizontal = 10.dp, vertical = 5.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    StudioGlyph(when(panel) { InkTab.TODAY -> "today"; InkTab.LEDGER -> "ledger"; InkTab.WIKI -> "wiki"; InkTab.KITCHEN -> "kitchen"; else -> "ai" }, Modifier.size(22.dp))
                    Text(room, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                }
            }
        }
        HorizontalDivider(thickness = 3.dp, color = MaterialTheme.colorScheme.outline)
        Box(Modifier.weight(1f).fillMaxWidth().studioBrickPaper(MaterialTheme.colorScheme.background, MaterialTheme.colorScheme.outline)) {
            when (panel) {
                InkTab.TODAY -> TodayScreen(repo)
                InkTab.LEDGER -> LedgerScreen(repo)
                InkTab.AI -> Unit
                InkTab.WIKI -> WikiScreen(repo)
                InkTab.KITCHEN -> KitchenScreen(repo)
            }
        }
    }
}

@Composable
private fun AccountAvatarButton(repo: InkordRepository) {
    IconButton(onClick = { repo.showAccountCenter = true }) {
        val u = repo.hubUser
        if (repo.isLoggedIn && u != null) {
            Box(contentAlignment = Alignment.BottomEnd) {
                Box(
                    modifier = Modifier.size(28.dp).clip(StudioPixel).background(MaterialTheme.colorScheme.primary),
                    contentAlignment = Alignment.Center
                ) {
                    Text(u.initial, color = MaterialTheme.colorScheme.onPrimary, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                }
                Box(
                    modifier = Modifier.size(9.dp).clip(StudioPixel).background(if (repo.isRealtimeConnected) Color(0xFF22C55E) else Color(0xFFF59E0B))
                )
            }
        } else {
            Icon(Icons.Outlined.AccountCircle, contentDescription = "登录中心")
        }
    }
}

// MARK: - Tab 1: Today (1:1 Matched with iOS TodayNativeView — Unified Reminders + Month Calendar)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun TodayScreen(repo: InkordRepository) {
    val scope = rememberCoroutineScope()
    var newRemTitle by remember { mutableStateOf("") }
    var newRemTime by remember { mutableStateOf("") }
    var newRemRepeatDays by remember { mutableIntStateOf(0) }
    var showRemRepeatMenu by remember { mutableStateOf(false) }
    var showCustomRemRepeat by remember { mutableStateOf(false) }
    var customRemRepeatInput by remember { mutableStateOf("3") }
    var editingReminder by remember { mutableStateOf<ReminderItem?>(null) }
    var addDialogInitialDay by remember { mutableStateOf<String?>(null) }
    var remListFilter by remember { mutableStateOf("全部") }
    LaunchedEffect(repo.studioPanel, repo.studioRequest) {
        if (repo.consumeStudioSection(InkTab.TODAY) == "add") addDialogInitialDay = InkFmt.todayString()
    }

    // Calendar state
    val todayStr = InkFmt.todayString()
    val todayParts = remember(todayStr) { todayStr.split("-").mapNotNull { it.toIntOrNull() } }
    var calYear by remember { mutableIntStateOf(todayParts.getOrElse(0) { 2026 }) }
    var calMonth by remember { mutableIntStateOf(todayParts.getOrElse(1) { 12 }) }
    var calSelectedDay by remember { mutableStateOf(todayStr) }

    val monthExp = repo.entries.filter { it.kind == "expense" && it.day.startsWith("${repo.selectedMonth}-") }.sumOf { it.amountCents }
    val netAssets = repo.accounts.filter { !it.excludeAssets }.sumOf { it.balanceCents }
    val openRems = repo.reminders.filter { !it.done }.sortedWith(
        compareBy<ReminderItem> { it.dueDate.ifBlank { "9999-99-99" } }
            .thenBy { it.dueTime.ifBlank { "99:99" } }
    )
    val doneRems = repo.reminders.filter { it.done }
    val todayMeals = repo.kitchenOrders.filter { it.day == todayStr && it.status != "cancelled" }

    Column(modifier = Modifier.fillMaxSize()) {
        CenterAlignedTopAppBar(
            title = { Text("今天 · ${todayStr.drop(5)}", fontWeight = FontWeight.Bold, fontSize = 17.sp) },
            navigationIcon = { AccountAvatarButton(repo) },
            actions = {
                if (repo.isLoggedIn && repo.activeFamily != null) {
                    IconButton(onClick = { scope.launch { InkordHubApi.syncFamilyAll(repo); repo.showToast("已同步家庭数据") } }) {
                        Icon(Icons.Outlined.CloudUpload, contentDescription = "同步")
                    }
                }
                IconButton(onClick = { repo.showGlobalSettings = true }) {
                    Icon(Icons.Outlined.Settings, contentDescription = "全局设置")
                }
            }
        )

        if (repo.isLoggedIn && repo.activeFamily != null) {
            val count=repo.visibleDirectFamilyReminders.count { it.recipientId==repo.hubUser?.id && !it.done }
            OutlinedButton(onClick={repo.showFamilyReminderCenter=true}, shape=StudioPixel, modifier=Modifier.fillMaxWidth().padding(horizontal=14.dp).heightIn(min=44.dp)) {
                Text("家庭提醒 · 发给对方 / 收到的提醒" + if(count>0) " ($count)" else "",fontSize=12.sp)
            }
        }
        InkSegmentedControl(
            items = listOf("概览", "提醒事项 (${openRems.size})", "日历"),
            selectedIndex = repo.todaySubTab,
            onSelect = { repo.todaySubTab = it },
            modifier = Modifier.padding(horizontal = 14.dp, vertical = 6.dp)
        )

        when (repo.todaySubTab) {
            1 -> {
                val lists = remember(repo.reminders.size) { listOf("全部") + repo.reminders.map { it.listName.ifBlank { "提醒事项" } }.distinct() }
                val scopedOpen = openRems.filter { remListFilter == "全部" || it.listName == remListFilter }
                val scopedToday = scopedOpen.filter { it.isTodayOrOverdue(todayStr) }
                val scopedLater = scopedOpen.filter { !it.isTodayOrOverdue(todayStr) }
                val scopedDone = doneRems.filter { remListFilter == "全部" || it.listName == remListFilter }

                LazyColumn(
                    modifier = Modifier.fillMaxSize(),
                    contentPadding = PaddingValues(14.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    item {
                        InkGroupCard {
                            Row(modifier = Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                lists.forEach { l -> FilterChip(selected = remListFilter == l, onClick = { remListFilter = l }, label = { Text(l, fontSize = 12.sp) }) }
                            }
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                OutlinedTextField(
                                    value = newRemTitle,
                                    onValueChange = { newRemTitle = it },
                                    placeholder = { Text("新建提醒或粘贴快递短信…", fontSize = 13.sp) },
                                    singleLine = true,
                                    modifier = Modifier.weight(1f)
                                )
                                Button(
                                    onClick = {
                                        val targetList = if (remListFilter == "全部") "提醒事项" else remListFilter
                                        val parsedTitle = repo.addSmartReminder(newRemTitle, targetList, todayStr, newRemRepeatDays == 0 && newRemTime.isBlank(), newRemRepeatDays, newRemTime)
                                        newRemTitle = ""; newRemTime = ""
                                        repo.showToast(if (newRemRepeatDays > 0) "已添加循环提醒（每 ${newRemRepeatDays} 天）：$parsedTitle" else "已添加提醒：$parsedTitle")
                                    },
                                    enabled = newRemTitle.isNotBlank()
                                ) { Text("添加") }
                            }
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                Box {
                                    FilterChip(
                                        selected = newRemRepeatDays > 0,
                                        onClick = { showRemRepeatMenu = true },
                                        label = {
                                            Text(
                                                when {
                                                    newRemRepeatDays <= 0 -> "循环：不重复"
                                                    newRemRepeatDays == 1 -> "循环：每天"
                                                    else -> "循环：每 $newRemRepeatDays 天"
                                                },
                                                fontSize = 11.sp
                                            )
                                        }
                                    )
                                    DropdownMenu(expanded = showRemRepeatMenu, onDismissRequest = { showRemRepeatMenu = false }) {
                                        listOf("不重复" to 0, "每天" to 1, "每 2 天" to 2, "每 3 天" to 3, "每 7 天（每周）" to 7, "每 14 天" to 14, "每 30 天" to 30).forEach { (lbl, days) ->
                                            DropdownMenuItem(text = { Text(lbl) }, onClick = { newRemRepeatDays = days; showRemRepeatMenu = false })
                                        }
                                        DropdownMenuItem(text = { Text("自定义每隔 N 天…") }, onClick = {
                                            showRemRepeatMenu = false
                                            customRemRepeatInput = if (newRemRepeatDays > 0) "$newRemRepeatDays" else "3"
                                            showCustomRemRepeat = true
                                        })
                                    }
                                }
                                OutlinedTextField(
                                    value = newRemTime,
                                    onValueChange = { newRemTime = it.take(5) },
                                    placeholder = { Text("时间 HH:mm", fontSize = 11.sp) },
                                    singleLine = true,
                                    modifier = Modifier.width(105.dp)
                                )
                            }
                        }
                    }
                    item {
                        InkGroupCard {
                            Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                                Text("今日事项 (${scopedToday.size})", fontWeight = FontWeight.Bold, fontSize = 15.sp, modifier = Modifier.weight(1f))
                                Text("含今日及已逾期", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                            if (scopedToday.isEmpty()) {
                                Text("今日事项已全部清空。", fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            } else {
                                scopedToday.forEachIndexed { idx, rem ->
                                    val overdue = rem.isOverdue(todayStr)
                                    Row(
                                        modifier = Modifier.fillMaxWidth().clickable { editingReminder = rem },
                                        verticalAlignment = Alignment.CenterVertically
                                    ) {
                                        Checkbox(checked = false, onCheckedChange = { repo.toggleReminder(rem.id) })
                                        Column(modifier = Modifier.weight(1f)) {
                                            Text(rem.title, fontSize = 14.sp, fontWeight = FontWeight.Medium)
                                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                                if (overdue) {
                                                    Text(
                                                        "逾期",
                                                        fontSize = 10.sp,
                                                        fontWeight = FontWeight.Bold,
                                                        color = Color(0xFFD93025),
                                                        modifier = Modifier.clip(StudioPixel).background(Color(0xFFD93025).copy(alpha = 0.12f)).padding(horizontal = 6.dp, vertical = 1.dp)
                                                    )
                                                }
                                                Text(
                                                    listOf(rem.listName, rem.dueDate, rem.dueTime).filter { it.isNotBlank() }.joinToString(" · "),
                                                    fontSize = 11.sp,
                                                    color = if (overdue) Color(0xFFD93025) else MaterialTheme.colorScheme.onSurfaceVariant
                                                )
                                                if (rem.repeatEveryDays > 0) {
                                                    Text(
                                                        "↻ ${rem.repeatLabel}",
                                                        fontSize = 10.sp,
                                                        fontWeight = FontWeight.SemiBold,
                                                        color = MaterialTheme.colorScheme.primary,
                                                        modifier = Modifier.clip(StudioPixel).background(MaterialTheme.colorScheme.primary.copy(alpha = 0.12f)).padding(horizontal = 6.dp, vertical = 1.dp)
                                                    )
                                                }
                                            }
                                        }
                                        IconButton(onClick = { repo.deleteReminder(rem.id) }) { Icon(Icons.Outlined.DeleteOutline, contentDescription = "删除", modifier = Modifier.size(18.dp)) }
                                    }
                                    if (idx < scopedToday.lastIndex) HorizontalDivider(thickness = 0.5.dp)
                                }
                            }
                        }
                    }
                    item {
                        InkGroupCard {
                            Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                                Text("提醒事项 (${scopedLater.size})", fontWeight = FontWeight.Bold, fontSize = 15.sp, modifier = Modifier.weight(1f))
                                Text("后续计划与无日期", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                            if (scopedLater.isEmpty()) {
                                Text("暂无后续计划或无日期提醒事项。", fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            } else {
                                scopedLater.forEachIndexed { idx, rem ->
                                    Row(
                                        modifier = Modifier.fillMaxWidth().clickable { editingReminder = rem },
                                        verticalAlignment = Alignment.CenterVertically
                                    ) {
                                        Checkbox(checked = false, onCheckedChange = { repo.toggleReminder(rem.id) })
                                        Column(modifier = Modifier.weight(1f)) {
                                            Text(rem.title, fontSize = 14.sp, fontWeight = FontWeight.Medium)
                                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                                Text(
                                                    listOf(rem.listName, rem.dueDate.ifBlank { "无日期" }, rem.dueTime).filter { it.isNotBlank() }.joinToString(" · "),
                                                    fontSize = 11.sp,
                                                    color = MaterialTheme.colorScheme.onSurfaceVariant
                                                )
                                                if (rem.repeatEveryDays > 0) {
                                                    Text(
                                                        "↻ ${rem.repeatLabel}",
                                                        fontSize = 10.sp,
                                                        fontWeight = FontWeight.SemiBold,
                                                        color = MaterialTheme.colorScheme.primary,
                                                        modifier = Modifier.clip(StudioPixel).background(MaterialTheme.colorScheme.primary.copy(alpha = 0.12f)).padding(horizontal = 6.dp, vertical = 1.dp)
                                                    )
                                                }
                                            }
                                        }
                                        IconButton(onClick = { repo.deleteReminder(rem.id) }) { Icon(Icons.Outlined.DeleteOutline, contentDescription = "删除", modifier = Modifier.size(18.dp)) }
                                    }
                                    if (idx < scopedLater.lastIndex) HorizontalDivider(thickness = 0.5.dp)
                                }
                            }
                        }
                    }
                    if (scopedDone.isNotEmpty()) {
                        item {
                            InkGroupCard(title = "已完成 (${scopedDone.size})") {
                                scopedDone.take(25).forEachIndexed { idx, rem ->
                                    Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                                        Checkbox(checked = true, onCheckedChange = { repo.toggleReminder(rem.id) })
                                        Text(rem.title, textDecoration = TextDecoration.LineThrough, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.weight(1f))
                                        IconButton(onClick = { repo.deleteReminder(rem.id) }) { Icon(Icons.Outlined.Close, contentDescription = "删除", modifier = Modifier.size(18.dp)) }
                                    }
                                    if (idx < minOf(25, scopedDone.size) - 1) HorizontalDivider(thickness = 0.5.dp)
                                }
                            }
                        }
                    }
                }
            }
            2 -> {
                var showCalImportDialog by remember { mutableStateOf(false) }
                val grid = remember(calYear, calMonth) { AndroidReminderCalendarProjector.monthGrid(calYear, calMonth) }
                val marked = AndroidReminderCalendarProjector.markedDays(calYear, calMonth, repo.reminders)
                val dayItems = AndroidReminderCalendarProjector.occurrences(calSelectedDay, repo.reminders)
                val monthPrefix = "%04d-%02d-".format(calYear, calMonth)
                val monthMarkByDay = remember(calYear, calMonth, repo.calendarMarks.size, repo.calendarMarks.toList()) {
                    val mMap = linkedMapOf<String, CalendarMark>()
                    repo.calendarMarks.filter { it.date.startsWith(monthPrefix) }.forEach { m ->
                        if (!mMap.containsKey(m.date) || m.kind == "holiday" || m.kind == "workday") {
                            mMap[m.date] = m
                        }
                    }
                    mMap
                }
                val selectedDayMarks = repo.calendarMarks.filter { it.date == calSelectedDay }
                val headers = listOf("一", "二", "三", "四", "五", "六", "日")

                LazyColumn(
                    modifier = Modifier.fillMaxSize(),
                    contentPadding = PaddingValues(14.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    item {
                        InkGroupCard {
                            Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                                IconButton(onClick = {
                                    if (calMonth == 1) { calMonth = 12; calYear -= 1 } else calMonth -= 1
                                }) { Icon(Icons.Outlined.ChevronLeft, contentDescription = "上月") }
                                Text("${calYear}年${calMonth}月", fontWeight = FontWeight.Bold, fontSize = 16.sp, modifier = Modifier.weight(1f))
                                if (calSelectedDay != todayStr || calYear != todayParts.getOrElse(0) { 2026 } || calMonth != todayParts.getOrElse(1) { 12 }) {
                                    TextButton(onClick = {
                                        calYear = todayParts.getOrElse(0) { 2026 }
                                        calMonth = todayParts.getOrElse(1) { 12 }
                                        calSelectedDay = todayStr
                                    }) { Text("今天", fontSize = 12.sp) }
                                }
                                TextButton(onClick = { showCalImportDialog = true }) {
                                    Text("导入", fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                                }
                                IconButton(onClick = {
                                    if (calMonth == 12) { calMonth = 1; calYear += 1 } else calMonth += 1
                                }) { Icon(Icons.Outlined.ChevronRight, contentDescription = "下月") }
                            }
                            Row(modifier = Modifier.fillMaxWidth()) {
                                headers.forEach { wd ->
                                    Box(modifier = Modifier.weight(1f), contentAlignment = Alignment.Center) {
                                        Text(wd, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                    }
                                }
                            }
                            grid.chunked(7).forEach { week ->
                                Row(modifier = Modifier.fillMaxWidth().padding(vertical = 3.dp)) {
                                    week.forEach { d ->
                                        Box(modifier = Modifier.weight(1f), contentAlignment = Alignment.Center) {
                                            if (d != null) {
                                                val dStr = AndroidReminderCalendarProjector.dayString(calYear, calMonth, d)
                                                val isSel = dStr == calSelectedDay
                                                val isToday = dStr == todayStr
                                                val hasDot = marked.contains(dStr)
                                                val calMark = monthMarkByDay[dStr]
                                                val badgeColor = when (calMark?.kind) {
                                                    "holiday" -> Color(0xFFD93025)
                                                    "off" -> Color(0xFF16A34A)
                                                    "workday" -> Color(0xFFF97316)
                                                    else -> MaterialTheme.colorScheme.primary
                                                }
                                                Column(
                                                    horizontalAlignment = Alignment.CenterHorizontally,
                                                    verticalArrangement = Arrangement.spacedBy(2.dp),
                                                    modifier = Modifier.clip(StudioPixel).clickable { calSelectedDay = dStr }.padding(vertical = 2.dp, horizontal = 2.dp)
                                                ) {
                                                    Box(modifier = Modifier.size(34.dp), contentAlignment = Alignment.Center) {
                                                        Box(
                                                            modifier = Modifier
                                                                .size(30.dp)
                                                                .clip(StudioPixel)
                                                                .background(
                                                                    when {
                                                                        isSel -> MaterialTheme.colorScheme.primary
                                                                        calMark != null -> badgeColor.copy(alpha = 0.12f)
                                                                        else -> Color.Transparent
                                                                    }
                                                                )
                                                                .border(if (!isSel && isToday) 1.5.dp else 0.dp, if (!isSel && isToday) MaterialTheme.colorScheme.primary else Color.Transparent, CircleShape),
                                                            contentAlignment = Alignment.Center
                                                        ) {
                                                            Text(
                                                                "$d",
                                                                fontSize = 13.sp,
                                                                fontWeight = if (isSel || isToday || calMark != null) FontWeight.Bold else FontWeight.Normal,
                                                                color = when {
                                                                    isSel -> MaterialTheme.colorScheme.onPrimary
                                                                    isToday -> MaterialTheme.colorScheme.primary
                                                                    calMark != null -> badgeColor
                                                                    else -> MaterialTheme.colorScheme.onSurface
                                                                }
                                                            )
                                                        }
                                                        if (calMark != null) {
                                                            Text(
                                                                calMark.effectiveBadge.take(1),
                                                                fontSize = 8.sp,
                                                                fontWeight = FontWeight.Bold,
                                                                color = Color.White,
                                                                lineHeight = 9.sp,
                                                                modifier = Modifier
                                                                    .align(Alignment.TopEnd)
                                                                    .clip(StudioPixel)
                                                                    .background(badgeColor)
                                                                    .padding(horizontal = 3.dp, vertical = 0.5.dp)
                                                            )
                                                        }
                                                    }
                                                    Box(
                                                        modifier = Modifier
                                                            .size(5.dp)
                                                            .clip(StudioPixel)
                                                            .background(if (hasDot) MaterialTheme.colorScheme.primary else Color.Transparent)
                                                    )
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    item {
                        InkGroupCard {
                            Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                                Column(modifier = Modifier.weight(1f)) {
                                    Text(calSelectedDay, fontWeight = FontWeight.Bold, fontSize = 15.sp)
                                    Text(
                                        if (dayItems.isEmpty() && selectedDayMarks.isEmpty()) "当天暂无安排"
                                        else listOfNotNull(
                                            if (selectedDayMarks.isNotEmpty()) "${selectedDayMarks.size} 条行事历" else null,
                                            if (dayItems.isNotEmpty()) "${dayItems.size} 项提醒" else null
                                        ).joinToString(" · "),
                                        fontSize = 11.sp,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant
                                    )
                                }
                                Button(onClick = { addDialogInitialDay = calSelectedDay }, contentPadding = PaddingValues(horizontal = 12.dp, vertical = 4.dp)) {
                                    Text("＋ 新建提醒", fontSize = 12.sp)
                                }
                            }
                            if (selectedDayMarks.isNotEmpty()) {
                                selectedDayMarks.forEach { mark ->
                                    val tagColor = when (mark.kind) {
                                        "holiday" -> Color(0xFFD93025)
                                        "off" -> Color(0xFF16A34A)
                                        "workday" -> Color(0xFFF97316)
                                        else -> MaterialTheme.colorScheme.primary
                                    }
                                    Row(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .clip(StudioPixel)
                                            .background(tagColor.copy(alpha = 0.08f))
                                            .padding(10.dp),
                                        verticalAlignment = Alignment.Top,
                                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                                    ) {
                                        Box(
                                            modifier = Modifier.size(24.dp).clip(StudioPixel).background(tagColor),
                                            contentAlignment = Alignment.Center
                                        ) {
                                            Text(mark.effectiveBadge.take(1), fontSize = 11.sp, fontWeight = FontWeight.Bold, color = Color.White)
                                        }
                                        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                                Text(mark.title, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                                                Text(
                                                    mark.kindLabel,
                                                    fontSize = 10.sp,
                                                    fontWeight = FontWeight.SemiBold,
                                                    color = tagColor,
                                                    modifier = Modifier.clip(StudioPixel).background(tagColor.copy(alpha = 0.14f)).padding(horizontal = 6.dp, vertical = 1.dp)
                                                )
                                            }
                                            if (mark.note.isNotBlank()) {
                                                Text(mark.note, fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                            }
                                            Text("来源：${mark.source}", fontSize = 10.sp, color = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.75f))
                                        }
                                        IconButton(onClick = { repo.deleteCalendarMark(mark.id) }, modifier = Modifier.size(24.dp)) {
                                            Icon(Icons.Outlined.Close, contentDescription = "删除", modifier = Modifier.size(15.dp))
                                        }
                                    }
                                }
                                if (dayItems.isNotEmpty()) HorizontalDivider(thickness = 0.5.dp)
                            }
                            if (dayItems.isEmpty() && selectedDayMarks.isEmpty()) {
                                Text("点击右上角「＋ 新建提醒」安排事项，或点月历「导入」导入公司行事历。", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            } else {
                                dayItems.forEachIndexed { idx, occ ->
                                    val rem = occ.reminder
                                    Row(
                                        modifier = Modifier.fillMaxWidth().clickable { editingReminder = rem }.padding(vertical = 4.dp),
                                        verticalAlignment = Alignment.CenterVertically
                                    ) {
                                        if (occ.isProjectedCycle) {
                                            Icon(Icons.Outlined.Repeat, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(horizontal = 10.dp).size(18.dp))
                                        } else {
                                            Checkbox(checked = false, onCheckedChange = { repo.toggleReminder(rem.id) })
                                        }
                                        Column(modifier = Modifier.weight(1f)) {
                                            Text(rem.title, fontSize = 14.sp, fontWeight = FontWeight.Medium, color = if (occ.isProjectedCycle) MaterialTheme.colorScheme.onSurfaceVariant else MaterialTheme.colorScheme.onSurface)
                                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                                Text(listOf(rem.listName, rem.dueTime.ifBlank { "全天" }).joinToString(" · "), fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                                if (occ.isProjectedCycle) {
                                                    Text("计划循环 · ${rem.repeatLabel}", fontSize = 10.sp, color = MaterialTheme.colorScheme.onSurfaceVariant,
                                                        modifier = Modifier.clip(StudioPixel).background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.07f)).padding(horizontal = 6.dp, vertical = 1.dp))
                                                } else if (rem.repeatEveryDays > 0) {
                                                    Text("↻ ${rem.repeatLabel}", fontSize = 10.sp, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.primary)
                                                }
                                            }
                                        }
                                    }
                                    if (idx < dayItems.lastIndex) HorizontalDivider(thickness = 0.5.dp)
                                }
                            }
                        }
                    }
                }

                if (showCalImportDialog) {
                    var sourceName by remember { mutableStateOf("公司行事历") }
                    var pasteText by remember { mutableStateOf("") }
                    var replaceSameSrc by remember { mutableStateOf(true) }
                    val parsedPreview = remember(pasteText, sourceName) {
                        AndroidCalendarScheduleImporter.parse(pasteText, defaultSource = sourceName)
                    }
                    val fileLauncher = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
                        if (uri != null) {
                            runCatching {
                                val txt = repo.appContext.contentResolver.openInputStream(uri)?.bufferedReader(Charsets.UTF_8)?.use { it.readText() } ?: ""
                                val parsed = AndroidCalendarScheduleImporter.parse(txt, defaultSource = sourceName)
                                if (parsed.isEmpty()) {
                                    repo.showToast("未能识别该文件中的有效日期记录")
                                } else {
                                    val src = parsed.firstOrNull()?.source ?: sourceName
                                    val (added, updated, _) = repo.importCalendarMarks(parsed, replaceSource = if (replaceSameSrc) src else null)
                                    repo.showToast("已从文件导入 ${added + updated} 条日历行程")
                                    showCalImportDialog = false
                                }
                            }.onFailure { repo.showToast("读取文件失败：${it.message}") }
                        }
                    }
                    val groupedSources = repo.calendarMarks.groupBy { it.source }.entries.sortedBy { it.key }
                    AlertDialog(
                        onDismissRequest = { showCalImportDialog = false },
                        title = { Text("导入公司行事历与行程", fontWeight = FontWeight.Bold, fontSize = 17.sp) },
                        text = {
                            Column(
                                modifier = Modifier.fillMaxWidth().heightIn(max = 420.dp).verticalScroll(rememberScrollState()),
                                verticalArrangement = Arrangement.spacedBy(10.dp)
                            ) {
                                OutlinedTextField(
                                    value = sourceName,
                                    onValueChange = { sourceName = it },
                                    label = { Text("来源名称", fontSize = 12.sp) },
                                    singleLine = true,
                                    modifier = Modifier.fillMaxWidth()
                                )
                                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                                    Text("替换同来源旧数据", fontSize = 12.sp, modifier = Modifier.weight(1f))
                                    Switch(checked = replaceSameSrc, onCheckedChange = { replaceSameSrc = it })
                                }
                                OutlinedButton(
                                    onClick = { fileLauncher.launch(arrayOf("*/*")) },
                                    modifier = Modifier.fillMaxWidth()
                                ) {
                                    Text("选择文件导入（JSON / CSV / ICS）", fontSize = 12.sp)
                                }
                                OutlinedTextField(
                                    value = pasteText,
                                    onValueChange = { pasteText = it },
                                    placeholder = { Text("或直接粘贴 JSON / CSV / ICS 内容…", fontSize = 11.sp) },
                                    minLines = 3,
                                    maxLines = 5,
                                    modifier = Modifier.fillMaxWidth()
                                )
                                if (parsedPreview.isNotEmpty()) {
                                    Button(
                                        onClick = {
                                            val src = parsedPreview.firstOrNull()?.source ?: sourceName
                                            val (added, updated, _) = repo.importCalendarMarks(parsedPreview, replaceSource = if (replaceSameSrc) src else null)
                                            repo.showToast("已导入 ${added + updated} 条日历行程")
                                            showCalImportDialog = false
                                        },
                                        modifier = Modifier.fillMaxWidth()
                                    ) {
                                        Text("确认导入识别到的 ${parsedPreview.size} 条行程", fontSize = 12.sp)
                                    }
                                }
                                Text(
                                    "提示：也可把 HR 发来的 PDF/截图/文字直接发给墨序 AI，让 AI 调用 calendar_import_batch 自动写入。",
                                    fontSize = 11.sp,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant
                                )
                                if (groupedSources.isNotEmpty()) {
                                    HorizontalDivider(thickness = 0.5.dp)
                                    Text("已导入来源（共 ${repo.calendarMarks.size} 条）", fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                                    groupedSources.forEach { (src, list) ->
                                        Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                                            Text("$src (${list.size})", fontSize = 12.sp, modifier = Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                                            TextButton(onClick = { repo.clearCalendarMarks(src) }) { Text("清除", fontSize = 11.sp, color = Color(0xFFEF4444)) }
                                        }
                                    }
                                    OutlinedButton(
                                        onClick = {
                                            val json = AndroidCalendarScheduleImporter.exportJson(repo.calendarMarks.toList())
                                            scope.launch {
                                                AndroidDeviceBridge.writeClipboard(repo.appContext, json)
                                                repo.showToast("已复制当前行事历 JSON 到剪贴板")
                                            }
                                        },
                                        modifier = Modifier.fillMaxWidth()
                                    ) {
                                        Text("复制导出当前行事历 JSON", fontSize = 12.sp)
                                    }
                                }
                            }
                        },
                        confirmButton = {
                            TextButton(onClick = { showCalImportDialog = false }) { Text("关闭") }
                        }
                    )
                }
            }
            else -> {
                val todayOpenRems = openRems.filter { it.isTodayOrOverdue(todayStr) }
                val laterOpenRems = openRems.filter { !it.isTodayOrOverdue(todayStr) }
                LazyColumn(
                    modifier = Modifier.fillMaxSize(),
                    contentPadding = PaddingValues(14.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    item {
                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.fillMaxWidth()) {
                            GlanceTile("本月支出", "¥${InkFmt.yuan(monthExp)}", Modifier.weight(1f)) { repo.openStudioPanel(InkTab.LEDGER) }
                            GlanceTile("净资产", "¥${InkFmt.yuan(netAssets)}", Modifier.weight(1f)) { repo.openStudioPanel(InkTab.LEDGER) }
                            GlanceTile("今日事项", "${todayOpenRems.size} 项", Modifier.weight(1f)) { repo.todaySubTab = 1 }
                        }
                    }
                    item {
                        InkGroupCard {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text("今日事项 (${todayOpenRems.size})", fontWeight = FontWeight.Bold, fontSize = 15.sp, modifier = Modifier.weight(1f))
                                TextButton(onClick = { repo.todaySubTab = 2 }) { Text("日历", fontSize = 12.sp) }
                                Button(onClick = { addDialogInitialDay = todayStr }, contentPadding = PaddingValues(horizontal = 10.dp, vertical = 4.dp)) { Text("＋ 新增", fontSize = 12.sp) }
                            }
                            if (todayOpenRems.isEmpty()) {
                                Text("今日事项已清空，点击「＋ 新增」添加或查看下方提醒事项。", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            } else {
                                todayOpenRems.take(6).forEachIndexed { idx, rem ->
                                    val overdue = rem.isOverdue(todayStr)
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        modifier = Modifier.fillMaxWidth().clickable { editingReminder = rem }
                                    ) {
                                        Checkbox(checked = false, onCheckedChange = { repo.toggleReminder(rem.id) })
                                        Column(modifier = Modifier.weight(1f)) {
                                            Text(rem.title, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                                                if (overdue) Text("逾期", fontSize = 10.sp, fontWeight = FontWeight.Bold, color = Color(0xFFD93025))
                                                val datePiece = if (overdue) (if (rem.dueDate.length >= 10) rem.dueDate.drop(5) else rem.dueDate) else ""
                                                val meta = listOf(rem.listName, datePiece, rem.dueTime).filter { it.isNotBlank() }.joinToString(" · ")
                                                if (meta.isNotBlank()) Text(meta, fontSize = 11.sp, color = if (overdue) Color(0xFFD93025) else MaterialTheme.colorScheme.onSurfaceVariant)
                                                if (rem.repeatEveryDays > 0) Text("↻ ${rem.repeatLabel}", fontSize = 10.sp, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.primary)
                                            }
                                        }
                                    }
                                    if (idx < minOf(6, todayOpenRems.size) - 1) HorizontalDivider(thickness = 0.5.dp)
                                }
                                if (todayOpenRems.size > 6) {
                                    TextButton(onClick = { repo.todaySubTab = 1 }) { Text("查看全部 ${todayOpenRems.size} 项今日事项 →", fontSize = 12.sp) }
                                }
                            }
                        }
                    }
                    item {
                        InkGroupCard {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text("提醒事项 (${laterOpenRems.size})", fontWeight = FontWeight.Bold, fontSize = 15.sp, modifier = Modifier.weight(1f))
                                TextButton(onClick = { repo.todaySubTab = 1 }) { Text("查看全部", fontSize = 12.sp) }
                            }
                            if (laterOpenRems.isEmpty()) {
                                Text("暂无后续计划或无日期提醒事项。", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            } else {
                                laterOpenRems.take(5).forEachIndexed { idx, rem ->
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        modifier = Modifier.fillMaxWidth().clickable { editingReminder = rem }
                                    ) {
                                        Checkbox(checked = false, onCheckedChange = { repo.toggleReminder(rem.id) })
                                        Column(modifier = Modifier.weight(1f)) {
                                            Text(rem.title, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                                                val dateStr = if (rem.dueDate.length >= 10) rem.dueDate.drop(5) else rem.dueDate.ifBlank { "无日期" }
                                                val meta = listOf(rem.listName, dateStr, rem.dueTime).filter { it.isNotBlank() }.joinToString(" · ")
                                                if (meta.isNotBlank()) Text(meta, fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                                if (rem.repeatEveryDays > 0) Text("↻ ${rem.repeatLabel}", fontSize = 10.sp, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.primary)
                                            }
                                        }
                                    }
                                    if (idx < minOf(5, laterOpenRems.size) - 1) HorizontalDivider(thickness = 0.5.dp)
                                }
                                if (laterOpenRems.size > 5) {
                                    TextButton(onClick = { repo.todaySubTab = 1 }) { Text("还有 ${laterOpenRems.size - 5} 项提醒事项 →", fontSize = 12.sp) }
                                }
                            }
                        }
                    }
                    item {
                        InkGroupCard {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text("今日小厨房餐单", fontWeight = FontWeight.Bold, fontSize = 15.sp, modifier = Modifier.weight(1f))
                                TextButton(onClick = { repo.openStudioPanel(InkTab.KITCHEN) }) { Text("去点菜", fontSize = 12.sp) }
                            }
                            if (todayMeals.isEmpty()) {
                                Text("今天还没有点菜，去「小厨房」选几道想吃的菜吧。", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            } else {
                                todayMeals.forEach { ord ->
                                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                                        Text("${ord.meal} · ${ord.statusEnum.label}", fontWeight = FontWeight.SemiBold, fontSize = 14.sp)
                                        Text(ord.items.joinToString("、") { if (it.qty > 1) "${it.name}×${it.qty}" else it.name }, fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    addDialogInitialDay?.let { initDay ->
        var aTitle by remember(initDay) { mutableStateOf("") }
        var aList by remember(initDay) { mutableStateOf("提醒事项") }
        var aDue by remember(initDay) { mutableStateOf(initDay) }
        var aTime by remember(initDay) { mutableStateOf("") }
        var aRep by remember(initDay) { mutableStateOf("0") }
        AlertDialog(
            onDismissRequest = { addDialogInitialDay = null },
            title = { Text("新建提醒事项") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(value = aTitle, onValueChange = { aTitle = it }, label = { Text("标题（必填）") }, singleLine = true)
                    OutlinedTextField(value = aList, onValueChange = { aList = it }, label = { Text("清单（提醒事项/待取件/采购清单）") }, singleLine = true)
                    OutlinedTextField(value = aDue, onValueChange = { aDue = it }, label = { Text("日期 (YYYY-MM-DD)") }, singleLine = true)
                    OutlinedTextField(value = aTime, onValueChange = { aTime = it.take(5) }, label = { Text("具体时间（可选，如 14:30）") }, singleLine = true)
                    OutlinedTextField(value = aRep, onValueChange = { aRep = it.filter(Char::isDigit) }, label = { Text("每隔 N 天循环（0 为不重复）") }, singleLine = true)
                    Row(modifier = Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        listOf("不重复" to 0, "每天" to 1, "每3天" to 3, "每7天" to 7, "每30天" to 30).forEach { (lbl, d) ->
                            FilterChip(selected = (aRep.toIntOrNull() ?: 0) == d, onClick = { aRep = d.toString() }, label = { Text(lbl, fontSize = 11.sp) })
                        }
                    }
                }
            },
            confirmButton = {
                Button(onClick = {
                    val rep = aRep.toIntOrNull() ?: 0
                    repo.addReminder(aTitle, aList, aDue, rep, aTime)
                    addDialogInitialDay = null
                    repo.showToast(if (rep > 0) "已添加循环提醒（每 ${rep} 天）" else "已添加提醒事项")
                }, enabled = aTitle.isNotBlank()) { Text("保存") }
            },
            dismissButton = { TextButton(onClick = { addDialogInitialDay = null }) { Text("取消") } }
        )
    }

    if (showCustomRemRepeat) {
        AlertDialog(
            onDismissRequest = { showCustomRemRepeat = false },
            title = { Text("自定义循环周期（天）") },
            text = { OutlinedTextField(value = customRemRepeatInput, onValueChange = { customRemRepeatInput = it.filter(Char::isDigit) }, label = { Text("每隔多少天（如 3、5、7）") }, singleLine = true) },
            confirmButton = {
                Button(onClick = {
                    val n = customRemRepeatInput.toIntOrNull() ?: 0
                    if (n > 0) newRemRepeatDays = minOf(365, n)
                    showCustomRemRepeat = false
                }) { Text("确定") }
            },
            dismissButton = { TextButton(onClick = { showCustomRemRepeat = false }) { Text("取消") } }
        )
    }

    editingReminder?.let { rem ->
        var eTitle by remember(rem) { mutableStateOf(rem.title) }
        var eList by remember(rem) { mutableStateOf(rem.listName) }
        var eDue by remember(rem) { mutableStateOf(rem.dueDate) }
        var eTime by remember(rem) { mutableStateOf(rem.dueTime) }
        var eRep by remember(rem) { mutableStateOf(rem.repeatEveryDays.toString()) }
        AlertDialog(
            onDismissRequest = { editingReminder = null },
            title = { Text("编辑提醒与循环周期") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(value = eTitle, onValueChange = { eTitle = it }, label = { Text("标题") }, singleLine = true)
                    OutlinedTextField(value = eList, onValueChange = { eList = it }, label = { Text("清单") }, singleLine = true)
                    OutlinedTextField(value = eDue, onValueChange = { eDue = it }, label = { Text("截止日期 (YYYY-MM-DD)") }, singleLine = true)
                    OutlinedTextField(value = eTime, onValueChange = { eTime = it.take(5) }, label = { Text("具体时间（可选，如 14:30）") }, singleLine = true)
                    OutlinedTextField(value = eRep, onValueChange = { eRep = it.filter(Char::isDigit) }, label = { Text("每隔 N 天循环（0 为不重复）") }, singleLine = true)
                    Row(modifier = Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        listOf("不重复" to 0, "每天" to 1, "每3天" to 3, "每7天" to 7, "每30天" to 30).forEach { (lbl, d) ->
                            FilterChip(selected = (eRep.toIntOrNull() ?: 0) == d, onClick = { eRep = d.toString() }, label = { Text(lbl, fontSize = 11.sp) })
                        }
                    }
                }
            },
            confirmButton = {
                Button(onClick = {
                    repo.updateReminder(rem.id, eTitle, eList, eDue, eRep.toIntOrNull() ?: 0, eTime)
                    editingReminder = null
                    repo.showToast("已更新提醒事项")
                }) { Text("保存") }
            },
            dismissButton = { TextButton(onClick = { editingReminder = null }) { Text("取消") } }
        )
    }
}

@Composable
private fun GlanceTile(title: String, value: String, modifier: Modifier, onClick: () -> Unit) {
    Column(
        modifier = modifier
            .clip(StudioPixel)
            .background(MaterialTheme.colorScheme.surface)
            .clickable(onClick = onClick)
            .padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        Text(title, fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(value, fontWeight = FontWeight.Bold, fontSize = 15.sp, maxLines = 1)
    }
}

// MARK: - Tab 2: Ledger (1:1 Matched iCost Layout + Vector Badges + Budget Bar + Subcategories)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun LedgerScreen(repo: InkordRepository) {
    val scope = rememberCoroutineScope()
    var subTab by remember { mutableIntStateOf(0) } // 0=账单, 1=统计, 2=资产
    var statsKind by remember { mutableIntStateOf(0) } // 0=支出, 1=收入
    var showComposer by remember { mutableStateOf(false) }
    var showAddBook by remember { mutableStateOf(false) }
    var newBookName by remember { mutableStateOf("") }
    var newBookBudget by remember { mutableStateOf("3000") }
    var editingAccount by remember { mutableStateOf<LedgerAccount?>(null) }
    var showAcctDialog by remember { mutableStateOf(false) }
    LaunchedEffect(repo.studioPanel, repo.studioRequest) {
        when (repo.consumeStudioSection(InkTab.LEDGER)) {
            "list" -> subTab = 0
            "stats" -> subTab = 1
            "assets" -> subTab = 2
            "add" -> { subTab = 0; showComposer = true }
            else -> Unit
        }
    }

    val scopedEntries = repo.entries.filter {
        it.day.startsWith("${repo.selectedMonth}-") && (repo.activeBookId == "__all__" || it.bookId == repo.activeBookId)
    }
    val expCents = scopedEntries.filter { it.kind == "expense" }.sumOf { it.amountCents }
    val incCents = scopedEntries.filter { it.kind == "income" }.sumOf { it.amountCents }
    val curBook = repo.books.firstOrNull { it.id == repo.activeBookId }
    val budgetCents = if (repo.activeBookId == "__all__") repo.books.sumOf { it.budgetCents } else (curBook?.budgetCents ?: 0)
    val budgetRatio = if (budgetCents > 0) (expCents.toFloat() / budgetCents.toFloat()).coerceIn(0f, 1f) else 0f

    Box(modifier = Modifier.fillMaxSize()) {
        Column(modifier = Modifier.fillMaxSize()) {
            CenterAlignedTopAppBar(
                title = {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        IconButton(onClick = { repo.selectedMonth = InkFmt.shiftMonth(repo.selectedMonth, -1) }, modifier = Modifier.size(28.dp)) {
                            Icon(Icons.Outlined.ChevronLeft, contentDescription = "上月", modifier = Modifier.size(18.dp))
                        }
                        Text(repo.selectedMonth, fontWeight = FontWeight.Bold, fontSize = 16.sp)
                        IconButton(onClick = { repo.selectedMonth = InkFmt.shiftMonth(repo.selectedMonth, +1) }, modifier = Modifier.size(28.dp)) {
                            Icon(Icons.Outlined.ChevronRight, contentDescription = "下月", modifier = Modifier.size(18.dp))
                        }
                    }
                },
                navigationIcon = { AccountAvatarButton(repo) },
                actions = {
                    IconButton(onClick = { showAddBook = true }) { Icon(Icons.Outlined.LibraryAdd, contentDescription = "新建账本") }
                    IconButton(onClick = { repo.showGlobalSettings = true }) { Icon(Icons.Outlined.Settings, contentDescription = "设置") }
                }
            )

            // Book switcher strip
            Row(
                modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 14.dp, vertical = 2.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                FilterChip(selected = repo.activeBookId == "__all__", onClick = { repo.activeBookId = "__all__" }, label = { Text("全部账本", fontSize = 12.sp) })
                repo.books.forEach { b ->
                    val shared = repo.sharedBookIds.contains(b.id)
                    FilterChip(
                        selected = repo.activeBookId == b.id,
                        onClick = { repo.activeBookId = b.id },
                        label = { Text(if (shared) "${b.name} · 共享" else b.name, fontSize = 12.sp) }
                    )
                }
            }

            // iCost-Style Hero Summary + Budget Progress Bar
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 14.dp, vertical = 6.dp)
                    .clip(StudioPixel)
                    .background(MaterialTheme.colorScheme.surface)
                    .padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                    Column {
                        Text("本月支出", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        Text("¥${InkFmt.yuan(expCents)}", fontWeight = FontWeight.Bold, fontSize = 22.sp)
                    }
                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        Text("本月收入", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        Text("¥${InkFmt.yuan(incCents)}", fontWeight = FontWeight.SemiBold, fontSize = 16.sp, color = Color(0xFF22C55E))
                    }
                    Column(horizontalAlignment = Alignment.End) {
                        Text("月结余", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        Text("¥${InkFmt.yuan(incCents - expCents)}", fontWeight = FontWeight.SemiBold, fontSize = 16.sp)
                    }
                }
                if (budgetCents > 0) {
                    val rem = budgetCents - expCents
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                            Text("月度预算 ¥${InkFmt.yuan(budgetCents)}", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            Text(if (rem >= 0) "剩余 ¥${InkFmt.yuan(rem)}" else "超支 ¥${InkFmt.yuan(-rem)}", fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = if (rem < 0) Color(0xFFEF4444) else MaterialTheme.colorScheme.onSurface)
                        }
                        LinearProgressIndicator(
                            progress = { budgetRatio },
                            color = if (rem < 0) Color(0xFFEF4444) else MaterialTheme.colorScheme.primary,
                            modifier = Modifier.fillMaxWidth().height(5.dp).clip(StudioPixel)
                        )
                    }
                }
            }

            InkSegmentedControl(
                items = listOf("账单", "统计", "资产"),
                selectedIndex = subTab,
                onSelect = { subTab = it },
                modifier = Modifier.padding(horizontal = 14.dp, vertical = 4.dp)
            )

            when (subTab) {
                0 -> {
                    val groupedByDay = scopedEntries.groupBy { it.day }.entries.sortedByDescending { it.key }
                    LazyColumn(
                        modifier = Modifier.fillMaxSize(),
                        contentPadding = PaddingValues(start = 14.dp, end = 14.dp, top = 6.dp, bottom = 84.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        if (groupedByDay.isEmpty()) {
                            item { Text("本月暂无账单，点右下角「＋ 记一笔」开始记录。", fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(16.dp)) }
                        } else {
                            items(groupedByDay, key = { it.key }) { (day, list) ->
                                val dayExp = list.filter { it.kind == "expense" }.sumOf { it.amountCents }
                                val dayInc = list.filter { it.kind == "income" }.sumOf { it.amountCents }
                                val header = buildString {
                                    append(day.drop(5))
                                    if (dayExp > 0) append(" · 支 ¥${InkFmt.yuan(dayExp)}")
                                    if (dayInc > 0) append(" · 收 ¥${InkFmt.yuan(dayInc)}")
                                }
                                InkGroupCard(title = header) {
                                    list.forEachIndexed { idx, e ->
                                        val acctName = repo.accounts.firstOrNull { it.id == e.accountId }?.name ?: e.accountId
                                        val toName = repo.accounts.firstOrNull { it.id == e.toAccountId }?.name ?: e.toAccountId
                                        Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                            LedgerCategoryBadge(if (e.kind == "transfer") "转账" else e.categoryName, sizeDp = 34)
                                            Column(modifier = Modifier.weight(1f)) {
                                                Text(e.displayCategory, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                                                val sub = buildString {
                                                    append("${e.hm} · ")
                                                    if (e.kind == "transfer") append("$acctName → $toName") else append(acctName)
                                                    if (e.authorName.isNotBlank()) append(" · 记:${e.authorName}")
                                                    if (e.note.isNotBlank()) append(" · ${e.note}")
                                                }
                                                Text(sub, fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                            }
                                            val prefix = when (e.kind) { "income" -> "+"; "transfer" -> "⇄"; else -> "-" }
                                            val amtColor = when (e.kind) { "income" -> Color(0xFF22C55E); "transfer" -> Color(0xFF3B82F6); else -> MaterialTheme.colorScheme.onSurface }
                                            Text("${prefix}¥${InkFmt.yuan(e.amountCents)}", fontWeight = FontWeight.Bold, fontSize = 14.sp, color = amtColor)
                                            IconButton(onClick = {
                                                repo.deleteLedgerEntry(e.id)
                                                if (repo.isLoggedIn && repo.activeFamily != null && repo.sharedBookIds.contains(e.bookId)) {
                                                    scope.launch { InkordHubApi.syncFamilyAll(repo) }
                                                }
                                            }, modifier = Modifier.size(28.dp)) {
                                                Icon(Icons.Outlined.DeleteOutline, contentDescription = "删除", tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(16.dp))
                                            }
                                        }
                                        if (idx < list.lastIndex) HorizontalDivider(thickness = 0.5.dp)
                                    }
                                }
                            }
                        }
                    }
                }
                1 -> {
                    var statsAuthor by remember { mutableStateOf("__all__") }
                    val authors = scopedEntries.map { it.authorName.trim() }.filter { it.isNotEmpty() }.distinct().sorted()
                    val effAuthor = if (authors.contains(statsAuthor)) statsAuthor else "__all__"
                    val authorFiltered = if (effAuthor == "__all__") scopedEntries else scopedEntries.filter { it.authorName.trim() == effAuthor }
                    val targetKind = if (statsKind == 1) "income" else "expense"
                    val total = authorFiltered.filter { it.kind == targetKind }.sumOf { it.amountCents }
                    val grouped = authorFiltered.filter { it.kind == targetKind }
                        .groupBy { it.categoryName }
                        .mapValues { (_, list) -> list.sumOf { it.amountCents } }
                        .entries.sortedByDescending { it.value }

                    LazyColumn(contentPadding = PaddingValues(14.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        item { InkSegmentedControl(listOf("支出排行", "收入排行"), statsKind, onSelect = { statsKind = it }) }
                        if (authors.size > 1) {
                            item {
                                Row(modifier = Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                    FilterChip(selected = effAuthor == "__all__", onClick = { statsAuthor = "__all__" }, label = { Text("全部成员", fontSize = 12.sp) })
                                    authors.forEach { au ->
                                        FilterChip(selected = effAuthor == au, onClick = { statsAuthor = au }, label = { Text(au, fontSize = 12.sp) })
                                    }
                                }
                            }
                        }
                        item {
                            InkGroupCard {
                                if (grouped.isEmpty()) {
                                    Text("本月暂无数据", fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                } else {
                                    grouped.forEachIndexed { idx, (cat, cents) ->
                                        val ratio = if (total > 0) cents.toFloat() / total.toFloat() else 0f
                                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                            LedgerCategoryBadge(cat, sizeDp = 30)
                                            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                                                    Text("$cat (${(ratio * 100).toInt()}%)", fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                                                    Text("¥${InkFmt.yuan(cents)}", fontSize = 13.sp, fontWeight = FontWeight.Bold)
                                                }
                                                LinearProgressIndicator(progress = { ratio }, modifier = Modifier.fillMaxWidth().height(5.dp).clip(StudioPixel))
                                            }
                                        }
                                        if (idx < grouped.lastIndex) HorizontalDivider(thickness = 0.5.dp)
                                    }
                                }
                            }
                        }
                    }
                }
                2 -> {
                    val included = repo.accounts.filter { !it.excludeAssets }
                    val assets = included.filter { it.kind != "credit" }.sumOf { it.balanceCents }
                    val debt = included.filter { it.kind == "credit" }.sumOf { it.balanceCents }
                    LazyColumn(contentPadding = PaddingValues(start = 14.dp, end = 14.dp, top = 8.dp, bottom = 84.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        item {
                            Row(horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.fillMaxWidth()) {
                                GlanceTile("净资产", "¥${InkFmt.yuan(assets + debt)}", Modifier.weight(1f)) {}
                                GlanceTile("总资产", "¥${InkFmt.yuan(assets)}", Modifier.weight(1f)) {}
                                GlanceTile("总负债", "¥${InkFmt.yuan(kotlin.math.abs(debt))}", Modifier.weight(1f)) {}
                            }
                        }
                        item {
                            InkGroupCard(title = "账户列表（点击修改余额）") {
                                repo.accounts.forEachIndexed { idx, a ->
                                    Row(
                                        modifier = Modifier.fillMaxWidth().clickable { editingAccount = a; showAcctDialog = true }.padding(vertical = 4.dp),
                                        verticalAlignment = Alignment.CenterVertically
                                    ) {
                                        Column(modifier = Modifier.weight(1f)) {
                                            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                                                Text(a.name, fontWeight = FontWeight.SemiBold, fontSize = 14.sp)
                                                if (a.excludeAssets) Text("不计入", fontSize = 10.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                            }
                                            Text(if (a.kind == "credit") "信用账户" else "资产账户", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                        }
                                        Text("¥${InkFmt.yuan(a.balanceCents)}", fontWeight = FontWeight.Bold, fontSize = 15.sp)
                                    }
                                    if (idx < repo.accounts.lastIndex) HorizontalDivider(thickness = 0.5.dp)
                                }
                                TextButton(onClick = { editingAccount = null; showAcctDialog = true }, modifier = Modifier.fillMaxWidth()) { Text("＋ 新增账户") }
                            }
                        }
                    }
                }
            }
        }

        // iOS-Matched Floating Capsule "记一笔" FAB
        ExtendedFloatingActionButton(
            onClick = { showComposer = true },
            containerColor = MaterialTheme.colorScheme.primary,
            contentColor = MaterialTheme.colorScheme.onPrimary,
            shape = StudioPixel,
            modifier = Modifier.align(Alignment.BottomEnd).padding(16.dp)
        ) {
            Icon(Icons.Filled.Add, contentDescription = null)
            Spacer(Modifier.width(4.dp))
            Text("记一笔", fontWeight = FontWeight.Bold)
        }
    }

    if (showComposer) LedgerComposerSheet(repo = repo, onDismiss = { showComposer = false })

    if (showAddBook) {
        AlertDialog(
            onDismissRequest = { showAddBook = false },
            title = { Text("新建账本") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(value = newBookName, onValueChange = { newBookName = it }, label = { Text("账本名称（如 旅行/双人）") }, singleLine = true)
                    OutlinedTextField(value = newBookBudget, onValueChange = { newBookBudget = it }, label = { Text("月预算（元）") }, singleLine = true)
                }
            },
            confirmButton = { Button(onClick = { repo.addBook(newBookName, newBookBudget.toDoubleOrNull() ?: 0.0); newBookName = ""; showAddBook = false }) { Text("创建") } },
            dismissButton = { TextButton(onClick = { showAddBook = false }) { Text("取消") } }
        )
    }

    if (showAcctDialog) {
        var name by remember(editingAccount) { mutableStateOf(editingAccount?.name ?: "") }
        var bal by remember(editingAccount) { mutableStateOf(editingAccount?.let { InkFmt.yuan(it.balanceCents) } ?: "0") }
        var isCredit by remember(editingAccount) { mutableStateOf(editingAccount?.kind == "credit") }
        var excl by remember(editingAccount) { mutableStateOf(editingAccount?.excludeAssets ?: false) }
        AlertDialog(
            onDismissRequest = { showAcctDialog = false },
            title = { Text(if (editingAccount == null) "新增账户" else "编辑账户") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(value = name, onValueChange = { name = it }, label = { Text("账户名称") }, singleLine = true)
                    OutlinedTextField(value = bal, onValueChange = { bal = it }, label = { Text("当前余额（元，负债填负数）") }, singleLine = true)
                    Row(verticalAlignment = Alignment.CenterVertically) { Checkbox(checked = isCredit, onCheckedChange = { isCredit = it }); Text("信用/负债账户", fontSize = 13.sp) }
                    Row(verticalAlignment = Alignment.CenterVertically) { Checkbox(checked = excl, onCheckedChange = { excl = it }); Text("不计入净资产", fontSize = 13.sp) }
                }
            },
            confirmButton = {
                Button(onClick = {
                    repo.upsertAccount(editingAccount?.id, name, if (isCredit) "credit" else "asset", bal.toDoubleOrNull() ?: 0.0, excl)
                    showAcctDialog = false
                }) { Text("保存") }
            },
            dismissButton = { TextButton(onClick = { showAcctDialog = false }) { Text("取消") } }
        )
    }
}

// MARK: - Tab 3: AI Center (1:1 Matched: Markdown Tables + Thinking Pill + Photo Picker)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun AiChatScreen(repo: InkordRepository, embedded: Boolean = false, showEmbeddedSettings: Boolean = true) {
    val scope = rememberCoroutineScope()
    val focus = LocalFocusManager.current
    val agentOpen = !embedded || repo.studioPanel == InkTab.AI
    LaunchedEffect(agentOpen) {
        if (!agentOpen) focus.clearFocus()
    }
    var inputText by remember { mutableStateOf("") }
    var attachedImageB64 by remember { mutableStateOf<String?>(null) }
    var attachedFileDoc by remember { mutableStateOf<WikiDoc?>(null) }
    var showConvDialog by remember { mutableStateOf(false) }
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
            Row(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.surfaceVariant).heightIn(min = 44.dp).padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClick = { focus.clearFocus(); if (agentOpen) repo.closeStudioPanel() else repo.openStudioPanel(InkTab.AI) }) {
                    Icon(if (agentOpen) Icons.Outlined.ArrowBack else Icons.Outlined.ChatBubbleOutline, contentDescription = if (agentOpen) "显示工作室" else "扩大对话区域")
                }
                TextButton(onClick = { if (agentOpen) { focus.clearFocus(); showConvDialog = true } else repo.openStudioPanel(InkTab.AI) }, modifier = Modifier.weight(1f)) {
                    StudioGlyph("ai", Modifier.size(24.dp))
                    Spacer(Modifier.width(8.dp))
                    Column(Modifier.weight(1f), horizontalAlignment = Alignment.Start) {
                        Text("小墨", fontWeight = FontWeight.Bold, fontSize = 16.sp)
                        Text(if (repo.aiRunning) "正在处理任务" else if (agentOpen && conv.messages.isNotEmpty()) conv.title else "私人智能体 · 随时交谈", fontSize = 11.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    if (agentOpen) Icon(Icons.Outlined.KeyboardArrowDown, contentDescription = "切换对话", modifier = Modifier.size(16.dp))
                }
                if (agentOpen) IconButton(onClick = { focus.clearFocus(); repo.createNewConversation() }) { Icon(Icons.Outlined.Edit, contentDescription = "新建对话") }
                if (showEmbeddedSettings) { IconButton(onClick = { repo.showGlobalSettings = true }) { Icon(Icons.Outlined.Settings, contentDescription = "设置") } }
            }
        } else CenterAlignedTopAppBar(
            title = {
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.clickable { showConvDialog = true }) {
                    Text(if (conv.messages.isEmpty()) "墨序 AI" else conv.title, fontWeight = FontWeight.Bold, fontSize = 16.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Icon(Icons.Outlined.KeyboardArrowDown, contentDescription = null, modifier = Modifier.size(16.dp))
                }
            },
            navigationIcon = { AccountAvatarButton(repo) },
            actions = {
                IconButton(onClick = { showConvDialog = true }) { Icon(Icons.Outlined.Forum, contentDescription = "对话列表") }
                IconButton(onClick = { repo.createNewConversation() }) { Icon(Icons.Outlined.Edit, contentDescription = "新建对话") }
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
                                OutlinedButton(onClick = { inputText = prompt; if (!agentOpen) repo.openStudioPanel(InkTab.AI) }, shape = StudioPixel) { Text(prompt, fontSize = 12.sp) }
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
                items(conv.messages.indices.toList(), key = { conv.messages[it].id }) { msgIdx ->
                    val msg = conv.messages[msgIdx]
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
                        if (conv.compactedBeforeCount > 0 && msgIdx == conv.compactedBeforeCount - 1 && conv.compactedSummary.isNotBlank()) {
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
        if (!agentOpen) {
            // A button, never an editable text field, on the home scene. No keyboard-driven layout jump.
            Surface(color = MaterialTheme.colorScheme.surfaceVariant, border = androidx.compose.foundation.BorderStroke(1.dp, MaterialTheme.colorScheme.outline)) {
                Row(Modifier.fillMaxWidth().heightIn(min = 54.dp).clickable { repo.openStudioPanel(InkTab.AI) }.padding(horizontal = 14.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                    StudioGlyph("ai", Modifier.size(24.dp))
                    Spacer(Modifier.width(9.dp))
                    Text(if (inputText.isNotBlank() || attachedImageB64 != null || attachedFileDoc != null) "继续未发送草稿" else "和小墨对话", Modifier.weight(1f), fontWeight = FontWeight.SemiBold)
                    Icon(Icons.Outlined.ChevronRight, contentDescription = null)
                }
            }
        } else Surface(color = MaterialTheme.colorScheme.surfaceVariant, border = androidx.compose.foundation.BorderStroke(1.dp, MaterialTheme.colorScheme.outline)) {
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

    if (showConvDialog) {
        AlertDialog(
            onDismissRequest = { showConvDialog = false },
            title = { Text("墨序 AI 对话 (${repo.conversations.size})") },
            text = {
                Column(modifier = Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Button(onClick = { repo.createNewConversation(); showConvDialog = false }, modifier = Modifier.fillMaxWidth()) { Text("＋ 新建对话") }
                    repo.conversations.forEach { c ->
                        Row(
                            modifier = Modifier.fillMaxWidth().clip(StudioPixel)
                                .background(if (c.id == repo.activeConvId) MaterialTheme.colorScheme.surfaceVariant else Color.Transparent)
                                .clickable { repo.activeConvId = c.id; showConvDialog = false }
                                .padding(10.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text(c.title, fontWeight = FontWeight.SemiBold, maxLines = 1)
                                Text("${c.thinkingLevel.badge} · ${c.messages.size} 条", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                            IconButton(onClick = { repo.deleteConversation(c.id) }) { Icon(Icons.Outlined.DeleteOutline, contentDescription = "删除", modifier = Modifier.size(18.dp)) }
                        }
                    }
                }
            },
            confirmButton = { TextButton(onClick = { showConvDialog = false }) { Text("完成") } }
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

// MARK: - Tab 4: Knowledge Base (1:1 Matched: Folders + Multi-Format Import + Native PDF Reader)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun WikiScreen(repo: InkordRepository) {
    var query by remember { mutableStateOf("") }
    var folderFilter by remember { mutableStateOf("全部") }
    var editingDoc by remember { mutableStateOf<WikiDoc?>(null) }
    var showEditor by remember { mutableStateOf(false) }
    var showPlusMenu by remember { mutableStateOf(false) }
    var showAddFolder by remember { mutableStateOf(false) }
    var newFolderName by remember { mutableStateOf("") }
    var viewingPdfDoc by remember { mutableStateOf<WikiDoc?>(null) }
    var viewingRichDoc by remember { mutableStateOf<WikiDoc?>(null) }
    LaunchedEffect(repo.studioPanel, repo.studioRequest) {
        if (repo.consumeStudioSection(InkTab.WIKI) == "new") {
            editingDoc = null; showEditor = true
        }
    }

    val fileImporter = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) {
            val target = if (folderFilter == "全部") "文档资料" else folderFilter
            val imported = repo.importWikiUri(uri, target)
            repo.showToast(if (imported != null) "已存入「${imported.title}」(${imported.format})" else "导入文件失败")
        }
    }

    val folders = remember(repo.wikiDocs.size, repo.customFolders.size) {
        listOf("全部") + (repo.wikiDocs.map { it.folder } + repo.customFolders).distinct().sorted()
    }
    val filtered = repo.wikiDocs.filter { d ->
        (folderFilter == "全部" || d.folder == folderFilter) &&
            (query.isBlank() || "${d.title} ${d.folder} ${d.format} ${d.content}".contains(query.trim(), ignoreCase = true))
    }.sortedWith(compareByDescending<WikiDoc> { it.pinned }.thenByDescending { it.updatedAt })

    Column(modifier = Modifier.fillMaxSize()) {
        CenterAlignedTopAppBar(
            title = { Text("知识库", fontWeight = FontWeight.Bold, fontSize = 17.sp) },
            navigationIcon = { AccountAvatarButton(repo) },
            actions = {
                Box {
                    IconButton(onClick = { showPlusMenu = true }) { Icon(Icons.Filled.Add, contentDescription = "新增或导入") }
                    DropdownMenu(expanded = showPlusMenu, onDismissRequest = { showPlusMenu = false }) {
                        DropdownMenuItem(text = { Text("新建 Markdown 笔记") }, onClick = { showPlusMenu = false; editingDoc = null; showEditor = true })
                        DropdownMenuItem(text = { Text("导入本机文档 (PDF/Word/Excel/PPT/TXT)") }, onClick = { showPlusMenu = false; fileImporter.launch(arrayOf("*/*")) })
                        DropdownMenuItem(text = { Text("新建知识库分类") }, onClick = { showPlusMenu = false; showAddFolder = true })
                    }
                }
                IconButton(onClick = { repo.showGlobalSettings = true }) { Icon(Icons.Outlined.Settings, contentDescription = "设置") }
            }
        )

        // Permanently pinned slim search bar (34dp height, matching iOS)
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 4.dp)
                .height(34.dp)
                .clip(StudioPixel)
                .background(MaterialTheme.colorScheme.surface)
                .padding(horizontal = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            Icon(
                Icons.Outlined.Search,
                contentDescription = "搜索",
                tint = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.size(16.dp)
            )
            Box(modifier = Modifier.weight(1f), contentAlignment = Alignment.CenterStart) {
                if (query.isEmpty()) {
                    Text(
                        "搜索标题、格式（PDF/Word…）、标签或正文",
                        fontSize = 12.sp,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
                BasicTextField(
                    value = query,
                    onValueChange = { query = it },
                    singleLine = true,
                    textStyle = TextStyle(color = MaterialTheme.colorScheme.onSurface, fontSize = 13.sp),
                    cursorBrush = SolidColor(MaterialTheme.colorScheme.primary),
                    modifier = Modifier.fillMaxWidth()
                )
            }
            if (query.isNotEmpty()) {
                Icon(
                    Icons.Outlined.Cancel,
                    contentDescription = "清空",
                    tint = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.size(16.dp).clickable { query = "" }
                )
            }
        }

        Row(modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 14.dp, vertical = 2.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            folders.forEach { f ->
                val count = if (f == "全部") repo.wikiDocs.size else repo.wikiDocs.count { it.folder == f }
                FilterChip(selected = folderFilter == f, onClick = { folderFilter = f }, label = { Text("$f $count", fontSize = 12.sp) })
            }
        }

        LazyColumn(contentPadding = PaddingValues(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            items(filtered, key = { it.id }) { doc ->
                val badgeColor = when (doc.format) {
                    "PDF" -> Color(0xFFEF4444); "WORD" -> Color(0xFF2563EB); "EXCEL" -> Color(0xFF16A34A); "PPT" -> Color(0xFFF97316); else -> Color(0xFF64748B)
                }
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(StudioPixel)
                        .background(MaterialTheme.colorScheme.surface)
                        .clickable {
                            if (doc.format == "PDF" && doc.localFileName.isNotBlank()) viewingPdfDoc = doc
                            else if (doc.format in listOf("WORD", "EXCEL", "PPT")) viewingRichDoc = doc
                            else { editingDoc = doc; showEditor = true }
                        }
                        .padding(13.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Box(
                        modifier = Modifier.size(36.dp).clip(StudioPixel).background(badgeColor.copy(alpha = 0.14f)),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(doc.format.take(4), fontSize = 9.sp, fontWeight = FontWeight.Bold, color = badgeColor)
                    }
                    Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        Text(doc.title, fontWeight = FontWeight.Bold, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(doc.content.replace("\n", " ").ifBlank { "点击打开本地文档查看" }.take(80), fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            Text(doc.format, fontSize = 10.sp, fontWeight = FontWeight.SemiBold, color = badgeColor)
                            Text(doc.folder, fontSize = 10.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            if (doc.fileSize > 0) Text(String.format("%.1f KB", doc.fileSize / 1024.0), fontSize = 10.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                    Icon(Icons.Outlined.ChevronRight, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(18.dp))
                }
            }
        }
    }

    viewingPdfDoc?.let { pdf ->
        val file = File(repo.wikiFilesDir, pdf.localFileName)
        if (file.exists()) {
            InlinePdfViewerSheet(file = file, title = pdf.title, onDismiss = { viewingPdfDoc = null })
        } else {
            viewingPdfDoc = null
        }
    }

    viewingRichDoc?.let { doc ->
        AlertDialog(
            onDismissRequest = { viewingRichDoc = null },
            title = {
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(doc.title, fontWeight = FontWeight.Bold, fontSize = 16.sp, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    Text("${doc.format} · ${doc.folder}", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            },
            text = {
                Column(
                    modifier = Modifier.heightIn(max = 460.dp).verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    if (doc.content.isBlank()) {
                        Text("该文档暂无可提取文本内容。", fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    } else {
                        SimpleMarkdownView(doc.content)
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = { viewingRichDoc = null }) { Text("关闭") }
            },
            dismissButton = {
                TextButton(onClick = {
                    val target = doc
                    viewingRichDoc = null
                    editingDoc = target
                    showEditor = true
                }) { Text("编辑文本") }
            }
        )
    }

    if (showAddFolder) {
        AlertDialog(
            onDismissRequest = { showAddFolder = false },
            title = { Text("新建知识库分类") },
            text = { OutlinedTextField(value = newFolderName, onValueChange = { newFolderName = it }, label = { Text("分类名（如 CPU / 芯片手册）") }, singleLine = true) },
            confirmButton = { Button(onClick = { repo.addWikiFolder(newFolderName); newFolderName = ""; showAddFolder = false }) { Text("创建") } },
            dismissButton = { TextButton(onClick = { showAddFolder = false }) { Text("取消") } }
        )
    }

    if (showEditor) {
        var title by remember(editingDoc) { mutableStateOf(editingDoc?.title ?: "") }
        var folder by remember(editingDoc) { mutableStateOf(editingDoc?.folder ?: "日常") }
        var content by remember(editingDoc) { mutableStateOf(editingDoc?.content ?: "") }
        AlertDialog(
            onDismissRequest = { showEditor = false },
            title = { Text(if (editingDoc == null) "新建本地笔记" else editingDoc!!.title) },
            text = {
                Column(modifier = Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(value = title, onValueChange = { title = it }, label = { Text("标题") }, singleLine = true)
                    OutlinedTextField(value = folder, onValueChange = { folder = it }, label = { Text("分类文件夹") }, singleLine = true)
                    OutlinedTextField(value = content, onValueChange = { content = it }, label = { Text("正文内容") }, minLines = 6, maxLines = 12)
                }
            },
            confirmButton = { Button(onClick = { repo.upsertWiki(editingDoc?.id, title, folder, editingDoc?.tags ?: emptyList(), content, editingDoc?.format ?: "MD"); showEditor = false }) { Text("保存") } },
            dismissButton = {
                Row {
                    if (editingDoc != null) TextButton(onClick = { repo.deleteWiki(editingDoc!!.id); showEditor = false }) { Text("删除", color = Color(0xFFEF4444)) }
                    TextButton(onClick = { showEditor = false }) { Text("取消") }
                }
            }
        )
    }
}

// MARK: - Tab 5: Pure Local-First Kitchen (1:1 Matched with iOS KitchenNativeView)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun KitchenScreen(repo: InkordRepository) {
    val scope = rememberCoroutineScope()
    var subTab by remember { mutableIntStateOf(0) } // 0=点菜, 1=餐单, 2=许愿
    var selectedCat by remember { mutableStateOf("全部") }
    var onlyFav by remember { mutableStateOf(false) }
    var dishSearch by remember { mutableStateOf("") }
    val cart = remember { mutableStateMapOf<String, Int>() }
    var showCheckout by remember { mutableStateOf(false) }
    var showAddDish by remember { mutableStateOf(false) }
    var editingDish by remember { mutableStateOf<KitchenDish?>(null) }
    var newDishName by remember { mutableStateOf("") }
    var newDishCat by remember { mutableStateOf("家常菜") }
    var newDishIng by remember { mutableStateOf("") }
    var newDishNote by remember { mutableStateOf("") }
    var newDishImgB64 by remember { mutableStateOf<String?>(null) }
    var newWishTitle by remember { mutableStateOf("") }
    var newWishNote by remember { mutableStateOf("") }
    var orderMeal by remember { mutableStateOf("晚餐") }
    var orderNote by remember { mutableStateOf("") }
    var reviewingOrder by remember { mutableStateOf<KitchenOrder?>(null) }
    var reviewReply by remember { mutableStateOf("") }
    var reviewRating by remember { mutableIntStateOf(5) }
    var previewingDish by remember { mutableStateOf<KitchenDish?>(null) }
    var replaceTargetDish by remember { mutableStateOf<KitchenDish?>(null) }
    LaunchedEffect(repo.studioPanel, repo.studioRequest) {
        when (repo.consumeStudioSection(InkTab.KITCHEN)) {
            "menu" -> subTab = 0
            "orders" -> subTab = 1
            "wishes" -> subTab = 2
            else -> Unit
        }
    }

    val dishPhotoPicker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) newDishImgB64 = repo.compressUriToBase64(uri, maxSide = 480, quality = 75)
    }
    val replacePhotoPicker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        val target = replaceTargetDish
        if (uri != null && target != null) {
            val b64 = repo.compressUriToBase64(uri, maxSide = 480, quality = 75)
            if (b64 != null) {
                repo.upsertDish(target.id, target.name, target.category, target.ingredients, target.notes, target.favorite, b64)
                if (repo.isLoggedIn && repo.activeFamily != null && repo.familyKitchenSync) {
                    scope.launch { InkordHubApi.syncFamilyAll(repo) }
                }
                repo.showToast("已更新「${target.name}」封面图")
            }
            replaceTargetDish = null
        }
    }

    fun exportGroceries(dishes: List<KitchenDish>) {
        val items = AndroidKitchenGroceryBuilder.buildGroceryItems(dishes)
        if (items.isEmpty()) { repo.showToast("所选菜品暂未填写食材"); return }
        val added = repo.addGroceryItemsToReminders(items, "采购清单")
        repo.showToast(if (added > 0) "已将 $added 项食材加入「采购清单」提醒" else "所需食材已在「采购清单」中")
    }

    val cartTotal = cart.values.sum()
    val filteredDishes = repo.kitchenDishes.filter { d ->
        (selectedCat == "全部" || d.category == selectedCat) &&
            (!onlyFav || d.favorite) &&
            (dishSearch.isBlank() || "${d.name} ${d.ingredients} ${d.notes}".contains(dishSearch.trim(), ignoreCase = true))
    }

    fun triggerFamilySync() {
        if (repo.isLoggedIn && repo.activeFamily != null && repo.familyKitchenSync) {
            scope.launch { InkordHubApi.syncFamilyAll(repo) }
        }
    }

    Box(modifier = Modifier.fillMaxSize()) {
        Column(modifier = Modifier.fillMaxSize()) {
            CenterAlignedTopAppBar(
                title = { Text("小厨房", fontWeight = FontWeight.Bold, fontSize = 17.sp) },
                navigationIcon = { AccountAvatarButton(repo) },
                actions = {
                    if (subTab == 0) {
                        IconButton(onClick = {
                            val pick = filteredDishes.randomOrNull()
                            if (pick != null) {
                                cart[pick.id] = (cart[pick.id] ?: 0) + 1
                                repo.showToast("随机推荐：已将「${pick.name}」加入已选")
                            }
                        }) { Icon(Icons.Outlined.Casino, contentDescription = "随机推荐") }
                        IconButton(onClick = {
                            editingDish = null; newDishName = ""; newDishCat = "家常菜"; newDishIng = ""; newDishNote = ""; newDishImgB64 = null; showAddDish = true
                        }) { Icon(Icons.Filled.Add, contentDescription = "新增菜品") }
                    }
                    IconButton(onClick = { repo.showGlobalSettings = true }) { Icon(Icons.Outlined.Settings, contentDescription = "设置") }
                }
            )

            InkSegmentedControl(
                items = listOf("点菜 (${repo.kitchenDishes.size})", "餐单 (${repo.kitchenOrders.size})", "许愿 (${repo.kitchenWishes.count { !it.done }})"),
                selectedIndex = subTab,
                onSelect = { subTab = it },
                modifier = Modifier.padding(horizontal = 14.dp, vertical = 6.dp)
            )

            repo.activeFamily?.takeIf { repo.isLoggedIn && repo.familyKitchenSync }?.let { fam ->
                Row(
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 2.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Box(modifier = Modifier.size(7.dp).clip(StudioPixel).background(if (repo.isRealtimeConnected) Color(0xFF22C55E) else Color(0xFFF59E0B)))
                    Text("与「${fam.name}」${if (repo.isRealtimeConnected) "实时共享中" else "共享小厨房"}（${fam.members.size}人）", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.weight(1f))
                    TextButton(onClick = { scope.launch { InkordHubApi.syncFamilyAll(repo); repo.showToast("已同步家庭小厨房") } }, contentPadding = PaddingValues(horizontal = 6.dp)) { Text("同步", fontSize = 11.sp) }
                }
            }

            when (subTab) {
                0 -> {
                    OutlinedTextField(
                        value = dishSearch,
                        onValueChange = { dishSearch = it },
                        placeholder = { Text("搜菜名或食材…", fontSize = 13.sp) },
                        singleLine = true,
                        shape = StudioPixel,
                        modifier = Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 4.dp)
                    )
                    Row(modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 14.dp, vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        FilterChip(selected = selectedCat == "全部", onClick = { selectedCat = "全部" }, label = { Text("全部", fontSize = 12.sp) })
                        FilterChip(selected = onlyFav, onClick = { onlyFav = !onlyFav }, label = { Text("收藏", fontSize = 12.sp) })
                        InkordRepository.kitchenCategories.forEach { c -> FilterChip(selected = selectedCat == c, onClick = { selectedCat = c }, label = { Text(c, fontSize = 12.sp) }) }
                    }
                    LazyColumn(
                        modifier = Modifier.fillMaxSize(),
                        contentPadding = PaddingValues(start = 14.dp, end = 14.dp, top = 6.dp, bottom = if (cartTotal > 0) 90.dp else 24.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        items(filteredDishes, key = { it.id }) { dish ->
                            val qty = cart[dish.id] ?: 0
                            Row(
                                modifier = Modifier.fillMaxWidth().clip(StudioPixel).background(MaterialTheme.colorScheme.surface).padding(12.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(12.dp)
                            ) {
                                Box(modifier = Modifier.clickable { previewingDish = dish }) {
                                    DishThumbnail(dish)
                                }
                                Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                        Text(dish.name, fontWeight = FontWeight.Bold, fontSize = 14.sp, maxLines = 1)
                                        Text(dish.category, fontSize = 10.sp, color = MaterialTheme.colorScheme.onSurfaceVariant,
                                            modifier = Modifier.clip(StudioPixel).background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.06f)).padding(horizontal = 6.dp, vertical = 2.dp))
                                    }
                                    if (dish.ingredients.isNotBlank()) Text("食材：${dish.ingredients}", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 2)
                                }
                                Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                    Icon(
                                        if (dish.favorite) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder,
                                        contentDescription = "收藏",
                                        tint = if (dish.favorite) Color(0xFFEC4899) else MaterialTheme.colorScheme.onSurfaceVariant,
                                        modifier = Modifier.size(18.dp).clickable { repo.toggleDishFavorite(dish.id); triggerFamilySync() }
                                    )
                                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                        if (qty > 0) {
                                            Icon(Icons.Outlined.RemoveCircleOutline, contentDescription = "减", modifier = Modifier.size(22.dp).clickable { if (qty <= 1) cart.remove(dish.id) else cart[dish.id] = qty - 1 })
                                            Text("$qty", fontWeight = FontWeight.Bold, fontSize = 14.sp)
                                        }
                                        Icon(Icons.Filled.AddCircle, contentDescription = "加", modifier = Modifier.size(22.dp).clickable { cart[dish.id] = qty + 1 })
                                    }
                                }
                            }
                        }
                    }
                }
                1 -> LazyColumn(contentPadding = PaddingValues(14.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    if (repo.kitchenOrders.isEmpty()) {
                        item { Text("还没有点过餐单，去「点菜」选几道想吃的菜吧。", fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(16.dp)) }
                    } else {
                        items(repo.kitchenOrders, key = { it.id }) { ord ->
                            val st = ord.statusEnum
                            InkGroupCard {
                                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                                    Text("${ord.day} · ${ord.meal}  by ${ord.orderedBy}", fontWeight = FontWeight.Bold, fontSize = 14.sp, modifier = Modifier.weight(1f))
                                    TextButton(onClick = {
                                        val matched = ord.items.mapNotNull { it -> repo.kitchenDishes.firstOrNull { d -> d.id == it.dishId || d.name == it.name } }
                                        exportGroceries(matched)
                                    }, contentPadding = PaddingValues(horizontal = 6.dp)) { Text("买菜清单", fontSize = 11.sp) }
                                    Text(st.label, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = Color(0xFF22C55E),
                                        modifier = Modifier.clip(StudioPixel).background(Color(0x2222C55E)).padding(horizontal = 8.dp, vertical = 3.dp))
                                }
                                ord.items.forEach { it ->
                                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                                        Text("• ${it.name}", fontSize = 14.sp)
                                        Text("×${it.qty}", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                    }
                                }
                                if (ord.note.isNotBlank()) Text("备注：${ord.note}", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                if (ord.rating > 0 || ord.chefReply.isNotBlank()) {
                                    Row(modifier = Modifier.fillMaxWidth().clip(StudioPixel).background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.05f)).padding(8.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                        if (ord.rating > 0) Text("★".repeat(ord.rating), color = Color(0xFFF97316), fontSize = 12.sp)
                                        if (ord.chefReply.isNotBlank()) Text(ord.chefReply, fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                    }
                                }
                                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    if (st.nextKey != null && st.nextAction != null) {
                                        Button(onClick = { repo.updateOrderStatus(ord.id, st.nextKey); triggerFamilySync() }, contentPadding = PaddingValues(horizontal = 12.dp, vertical = 4.dp)) { Text(st.nextAction, fontSize = 12.sp) }
                                    }
                                    if (st == KitchenStatus.DONE || st == KitchenStatus.READY) {
                                        OutlinedButton(onClick = { reviewingOrder = ord; reviewReply = ord.chefReply; reviewRating = if (ord.rating > 0) ord.rating else 5 }, contentPadding = PaddingValues(horizontal = 10.dp, vertical = 4.dp)) {
                                            Text(if (ord.rating > 0) "修改评价" else "餐后留言", fontSize = 12.sp)
                                        }
                                    }
                                    Spacer(Modifier.weight(1f))
                                    TextButton(onClick = { repo.deleteOrder(ord.id); triggerFamilySync() }) { Text("删除", fontSize = 12.sp, color = Color(0xFFEF4444)) }
                                }
                            }
                        }
                    }
                }
                2 -> LazyColumn(contentPadding = PaddingValues(14.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    item {
                        InkGroupCard {
                            Text("想吃什么？许个愿", fontWeight = FontWeight.Bold, fontSize = 14.sp)
                            OutlinedTextField(value = newWishTitle, onValueChange = { newWishTitle = it }, placeholder = { Text("例如：周末想吃潮汕牛肉火锅") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                                OutlinedTextField(value = newWishNote, onValueChange = { newWishNote = it }, placeholder = { Text("口味备注（可选）", fontSize = 12.sp) }, singleLine = true, modifier = Modifier.weight(1f))
                                Button(onClick = { repo.addWish(newWishTitle, newWishNote); newWishTitle = ""; newWishNote = ""; triggerFamilySync() }, enabled = newWishTitle.isNotBlank()) { Text("许愿") }
                            }
                        }
                    }
                    item {
                        InkGroupCard {
                            if (repo.kitchenWishes.isEmpty()) {
                                Text("还没有心愿菜，在上面写下最近馋的菜吧。", fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            } else {
                                repo.kitchenWishes.forEachIndexed { idx, w ->
                                    Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                                        Checkbox(checked = w.done, onCheckedChange = { repo.toggleWish(w.id); triggerFamilySync() })
                                        Column(modifier = Modifier.weight(1f)) {
                                            Text(w.title, fontSize = 14.sp, textDecoration = if (w.done) TextDecoration.LineThrough else TextDecoration.None)
                                            Text(listOf(w.author, w.note).filter { it.isNotBlank() }.joinToString(" · "), fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                        }
                                        if (!w.done) {
                                            OutlinedButton(onClick = {
                                                repo.upsertDish(null, w.title, "家常菜", "", w.note, false)
                                                repo.toggleWish(w.id)
                                                triggerFamilySync()
                                                repo.showToast("已上架到菜单")
                                            }, contentPadding = PaddingValues(horizontal = 8.dp, vertical = 2.dp)) { Text("上架", fontSize = 11.sp) }
                                        }
                                        IconButton(onClick = { repo.deleteWish(w.id); triggerFamilySync() }) { Icon(Icons.Outlined.Close, contentDescription = "删除", modifier = Modifier.size(16.dp)) }
                                    }
                                    if (idx < repo.kitchenWishes.lastIndex) HorizontalDivider(thickness = 0.5.dp)
                                }
                            }
                        }
                    }
                }
            }
        }

        if (subTab == 0 && cartTotal > 0) {
            Surface(
                shape = StudioPixel,
                color = MaterialTheme.colorScheme.primary,
                modifier = Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp)
            ) {
                Row(modifier = Modifier.padding(horizontal = 16.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text("已选 $cartTotal 道菜", color = MaterialTheme.colorScheme.onPrimary, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
                    IconButton(onClick = {
                        val picked = cart.keys.mapNotNull { id -> repo.kitchenDishes.firstOrNull { it.id == id } }
                        exportGroceries(picked)
                    }) { Icon(Icons.Outlined.ShoppingCart, contentDescription = "生成买菜清单", tint = MaterialTheme.colorScheme.onPrimary) }
                    TextButton(onClick = { cart.clear() }) { Text("清空", color = MaterialTheme.colorScheme.onPrimary) }
                    Button(
                        onClick = { showCheckout = true },
                        colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.onPrimary, contentColor = MaterialTheme.colorScheme.primary),
                        shape = StudioPixel
                    ) { Text("去下单", fontWeight = FontWeight.Bold) }
                }
            }
        }
    }

    if (showCheckout) {
        AlertDialog(
            onDismissRequest = { showCheckout = false },
            title = { Text("确认餐单") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    InkSegmentedControl(InkordRepository.mealSlots, InkordRepository.mealSlots.indexOf(orderMeal).coerceAtLeast(0), onSelect = { orderMeal = InkordRepository.mealSlots[it] })
                    OutlinedTextField(value = orderNote, onValueChange = { orderNote = it }, label = { Text("口味备注（少辣/晚点开饭）") }, singleLine = true)
                }
            },
            confirmButton = {
                Button(onClick = {
                    val items = cart.mapNotNull { (id, qty) -> repo.kitchenDishes.firstOrNull { it.id == id }?.let { KitchenOrderItem(it.id, it.name, qty) } }
                    repo.placeOrder(InkFmt.todayString(), orderMeal, items, orderNote)
                    cart.clear(); orderNote = ""; showCheckout = false; subTab = 1
                    triggerFamilySync()
                    repo.showToast("已下单 $orderMeal 餐单")
                }) { Text("确认下单") }
            },
            dismissButton = { TextButton(onClick = { showCheckout = false }) { Text("取消") } }
        )
    }

    if (showAddDish) {
        AlertDialog(
            onDismissRequest = { showAddDish = false; editingDish = null },
            title = { Text(if (editingDish == null) "新增菜品" else "编辑菜品与食谱") },
            text = {
                Column(modifier = Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(value = newDishName, onValueChange = { newDishName = it }, label = { Text("菜名（必填）") }, singleLine = true)
                    Row(modifier = Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        InkordRepository.kitchenCategories.forEach { c -> FilterChip(selected = newDishCat == c, onClick = { newDishCat = c }, label = { Text(c, fontSize = 12.sp) }) }
                    }
                    OutlinedTextField(value = newDishIng, onValueChange = { newDishIng = it }, label = { Text("所需食材（顿号分隔）") }, minLines = 2, maxLines = 4)
                    OutlinedTextField(value = newDishNote, onValueChange = { newDishNote = it }, label = { Text("完整食谱与制作步骤（支持 Markdown）") }, minLines = 5, maxLines = 12)
                    TextButton(onClick = {
                        newDishNote = if (newDishNote.isBlank()) AndroidKitchenRecipeTemplate.standardMarkdown
                        else "$newDishNote\n\n${AndroidKitchenRecipeTemplate.standardMarkdown}"
                    }) { Text("套用墨序通用食谱模版", fontSize = 12.sp) }
                    OutlinedButton(onClick = { dishPhotoPicker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }) {
                        Icon(Icons.Outlined.Photo, contentDescription = null, modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(6.dp))
                        Text(if (newDishImgB64 == null) "选一张成品封面图（可选）" else "已选封面图 ✓")
                    }
                }
            },
            confirmButton = {
                Button(onClick = {
                    val target = editingDish
                    repo.upsertDish(target?.id, newDishName, newDishCat, newDishIng, newDishNote, target?.favorite ?: false, newDishImgB64)
                    editingDish = null; newDishName = ""; newDishIng = ""; newDishNote = ""; newDishImgB64 = null; showAddDish = false
                    triggerFamilySync()
                    repo.showToast(if (target == null) "已添加菜品" else "已更新菜谱")
                }, enabled = newDishName.isNotBlank()) { Text("保存") }
            },
            dismissButton = { TextButton(onClick = { showAddDish = false; editingDish = null }) { Text("取消") } }
        )
    }

    reviewingOrder?.let { ord ->
        AlertDialog(
            onDismissRequest = { reviewingOrder = null },
            title = { Text("餐后评价") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        (1..5).forEach { star ->
                            FilterChip(selected = reviewRating == star, onClick = { reviewRating = star }, label = { Text("${star}★") })
                        }
                    }
                    OutlinedTextField(value = reviewReply, onValueChange = { reviewReply = it }, label = { Text("夸夸大厨或记录下次改进点…") })
                }
            },
            confirmButton = {
                Button(onClick = {
                    repo.updateOrderFeedback(ord.id, reviewReply, reviewRating)
                    reviewingOrder = null
                    triggerFamilySync()
                    repo.showToast("已保存餐后评价")
                }) { Text("保存") }
            },
            dismissButton = { TextButton(onClick = { reviewingOrder = null }) { Text("取消") } }
        )
    }
    previewingDish?.let { dish ->
        val latest = repo.kitchenDishes.firstOrNull { it.id == dish.id } ?: dish
        DishPhotoLightboxDialog(
            dish = latest,
            onReplacePhoto = {
                replaceTargetDish = latest
                replacePhotoPicker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
            },
            onEditDish = {
                editingDish = latest
                newDishName = latest.name
                newDishCat = latest.category
                newDishIng = latest.ingredients
                newDishNote = latest.notes
                newDishImgB64 = latest.imageBase64
                showAddDish = true
            },
            onAddToCart = {
                cart[latest.id] = (cart[latest.id] ?: 0) + 1
                repo.showToast("已将「${latest.name}」加入已选")
            },
            onAddGroceries = {
                exportGroceries(listOf(latest))
            },
            onDismiss = { previewingDish = null }
        )
    }
}

@Composable
private fun DishThumbnail(dish: KitchenDish) {
    val bmp = remember(dish.imageBase64) {
        dish.imageBase64?.let { b64 ->
            runCatching {
                val bytes = Base64.decode(b64, Base64.DEFAULT)
                BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
            }.getOrNull()
        }
    }
    if (bmp != null) {
        Image(bitmap = bmp.asImageBitmap(), contentDescription = dish.name, contentScale = ContentScale.Crop, modifier = Modifier.size(60.dp).clip(StudioPixel))
    } else {
        DishArtCover(dish = dish, sizeDp = 60, cornerDp = 12)
    }
}
