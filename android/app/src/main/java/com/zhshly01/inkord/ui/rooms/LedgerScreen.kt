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

// MARK: - Tab 2: Ledger (1:1 Matched iCost Layout + Vector Badges + Budget Bar + Subcategories)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun LedgerScreen(repo: InkordRepository) {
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
