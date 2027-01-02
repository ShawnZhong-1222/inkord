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

// MARK: - Tab 1: Today (1:1 Matched with iOS TodayNativeView — Unified Reminders + Month Calendar)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun TodayScreen(repo: InkordRepository) {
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
internal fun GlanceTile(title: String, value: String, modifier: Modifier, onClick: () -> Unit) {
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
