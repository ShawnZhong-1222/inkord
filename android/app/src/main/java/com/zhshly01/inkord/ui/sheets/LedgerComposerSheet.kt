package com.zhshly01.inkord

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.graphics.Bitmap
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import kotlinx.coroutines.launch
import java.io.File

// MARK: - Full-Screen Ledger Composer Sheet (iCost-Style 1:1 with iOS)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun LedgerComposerSheet(repo: InkordRepository, onDismiss: () -> Unit) {
    val scope = rememberCoroutineScope()
    var kindIdx by remember { mutableIntStateOf(0) } // 0=支出, 1=收入, 2=转账
    val kind = when (kindIdx) { 1 -> "income"; 2 -> "transfer"; else -> "expense" }
    var amountStr by remember { mutableStateOf("") }
    var parentCat by remember { mutableStateOf("餐饮") }
    var subCat by remember { mutableStateOf("") }
    var accountId by remember { mutableStateOf(repo.accounts.firstOrNull()?.id ?: "wechat") }
    var toAccountId by remember { mutableStateOf(repo.accounts.drop(1).firstOrNull()?.id ?: "alipay") }
    var note by remember { mutableStateOf("") }
    var dayStr by remember { mutableStateOf(InkFmt.todayString()) }

    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        Scaffold(
            modifier = Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background).safeDrawingPadding().imePadding(),
            contentWindowInsets = WindowInsets(0, 0, 0, 0),
            topBar = {
                CenterAlignedTopAppBar(
                    title = { Text("记一笔", fontWeight = FontWeight.Bold, fontSize = 17.sp) },
                    navigationIcon = { TextButton(onClick = onDismiss) { Text("取消") } },
                    actions = {
                        TextButton(
                            onClick = {
                                val amt = amountStr.toDoubleOrNull() ?: 0.0
                                val saved = repo.addLedgerEntry(kind, amt, if (kind == "transfer") "转账" else parentCat, if (kind == "expense") subCat else "", accountId, if (kind == "transfer") toAccountId else "", dayStr, note)
                                if (saved != null) {
                                    if (repo.isLoggedIn && repo.activeFamily != null && repo.sharedBookIds.contains(saved.bookId)) {
                                        scope.launch { InkordHubApi.syncFamilyAll(repo) }
                                    }
                                    repo.showToast("已入账 ¥${InkFmt.yuan(saved.amountCents)}")
                                    onDismiss()
                                }
                            },
                            enabled = (amountStr.toDoubleOrNull() ?: 0.0) > 0.0
                        ) { Text("保存", fontWeight = FontWeight.Bold) }
                    }
                )
            },
            containerColor = MaterialTheme.colorScheme.background
        ) { pad ->
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(pad)
                    .consumeWindowInsets(pad)
                    .verticalScroll(rememberScrollState())
                    .padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp)
            ) {
                InkSegmentedControl(listOf("支出", "收入", "转账"), kindIdx, onSelect = {
                    kindIdx = it
                    parentCat = when (it) { 1 -> "工资"; 2 -> "转账"; else -> "餐饮" }
                    subCat = ""
                })

                InkGroupCard {
                    OutlinedTextField(
                        value = amountStr,
                        onValueChange = { amountStr = it },
                        label = { Text("金额（¥ 元）") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )
                    OutlinedTextField(
                        value = note,
                        onValueChange = { note = it },
                        label = { Text("备注（可选，如 瑞幸拿铁）") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )
                    OutlinedTextField(
                        value = dayStr,
                        onValueChange = { dayStr = it },
                        label = { Text("日期 (YYYY-MM-DD)") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )
                }

                if (kind != "transfer") {
                    val cats = if (kind == "income") InkordRepository.incomeCategories else InkordRepository.expenseCategories
                    InkGroupCard(title = "选择分类") {
                        cats.chunked(4).forEach { row ->
                            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                row.forEach { cat ->
                                    val selected = parentCat == cat
                                    Column(
                                        modifier = Modifier
                                            .weight(1f)
                                            .clip(StudioPixel)
                                            .background(if (selected) MaterialTheme.colorScheme.primary.copy(alpha = 0.10f) else Color.Transparent)
                                            .border(if (selected) 1.dp else 0.dp, if (selected) MaterialTheme.colorScheme.primary else Color.Transparent, StudioPixel)
                                            .clickable { parentCat = cat; subCat = "" }
                                            .padding(vertical = 8.dp),
                                        horizontalAlignment = Alignment.CenterHorizontally,
                                        verticalArrangement = Arrangement.spacedBy(4.dp)
                                    ) {
                                        LedgerCategoryBadge(cat, sizeDp = 34)
                                        Text(cat, fontSize = 11.sp, fontWeight = if (selected) FontWeight.Bold else FontWeight.Normal, maxLines = 1)
                                    }
                                }
                                repeat(4 - row.size) { Spacer(Modifier.weight(1f)) }
                            }
                        }

                        if (kind == "expense") {
                            val subs = InkordRepository.expenseCategoryTree[parentCat].orEmpty()
                            if (subs.isNotEmpty()) {
                                HorizontalDivider(thickness = 0.5.dp)
                                Text("细分「$parentCat」子分类（可选）", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                Row(modifier = Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                    FilterChip(selected = subCat.isEmpty(), onClick = { subCat = "" }, label = { Text("不细分", fontSize = 12.sp) })
                                    subs.forEach { s ->
                                        FilterChip(selected = subCat == s, onClick = { subCat = s }, label = { Text(s, fontSize = 12.sp) })
                                    }
                                }
                            }
                        }
                    }
                }

                InkGroupCard(title = if (kind == "transfer") "转出与转入账户" else "选择账户") {
                    Row(modifier = Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        repo.accounts.forEach { a ->
                            FilterChip(selected = accountId == a.id, onClick = { accountId = a.id }, label = { Text(a.name) })
                        }
                    }
                    if (kind == "transfer") {
                        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Center) {
                            OutlinedButton(onClick = { val t = accountId; accountId = toAccountId; toAccountId = t }) {
                                Icon(Icons.Filled.SwapVert, contentDescription = null, modifier = Modifier.size(16.dp))
                                Spacer(Modifier.width(4.dp))
                                Text("互换转出 / 转入账户", fontSize = 12.sp)
                            }
                        }
                        Row(modifier = Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            repo.accounts.forEach { a ->
                                FilterChip(selected = toAccountId == a.id, onClick = { toAccountId = a.id }, label = { Text(a.name) })
                            }
                        }
                    }
                }
            }
        }
    }
}
