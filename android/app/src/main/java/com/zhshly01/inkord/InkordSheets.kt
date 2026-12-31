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

// MARK: - iOS-Identical Shared UI Primitives

@Composable
fun InkSegmentedControl(
    items: List<String>,
    selectedIndex: Int,
    onSelect: (Int) -> Unit,
    modifier: Modifier = Modifier
) {
    Row(
        modifier = modifier
            .fillMaxWidth()
            .clip(StudioPixel)
            .background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.07f))
            .padding(3.dp),
        horizontalArrangement = Arrangement.spacedBy(2.dp)
    ) {
        items.forEachIndexed { idx, label ->
            val selected = idx == selectedIndex
            Box(
                modifier = Modifier
                    .weight(1f)
                    .clip(StudioPixel)
                    .background(if (selected) MaterialTheme.colorScheme.surface else Color.Transparent)
                    .clickable { onSelect(idx) }
                    .padding(vertical = 7.dp),
                contentAlignment = Alignment.Center
            ) {
                Text(
                    label,
                    fontSize = 13.sp,
                    fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
                    color = if (selected) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
    }
}

@Composable
fun InkGroupCard(
    title: String? = null,
    footer: String? = null,
    content: @Composable ColumnScope.() -> Unit
) {
    Column(modifier = Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        if (!title.isNullOrBlank()) {
            Text(
                title,
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 6.dp)
            )
        }
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(StudioPixel)
                .background(MaterialTheme.colorScheme.surface)
                .padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
            content = content
        )
        if (!footer.isNullOrBlank()) {
            Text(
                footer,
                fontSize = 11.sp,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 6.dp)
            )
        }
    }
}

@Composable
fun InkSettingsRow(
    icon: ImageVector,
    iconBg: Color,
    title: String,
    detail: String = "",
    onClick: (() -> Unit)? = null
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier)
            .padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Box(
            modifier = Modifier
                .size(28.dp)
                .clip(StudioPixel)
                .background(iconBg),
            contentAlignment = Alignment.Center
        ) {
            Icon(icon, contentDescription = null, tint = Color.White, modifier = Modifier.size(16.dp))
        }
        Text(title, fontSize = 14.sp, modifier = Modifier.weight(1f))
        if (detail.isNotBlank()) {
            Text(detail, fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        if (onClick != null) {
            Icon(Icons.Outlined.ChevronRight, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(18.dp))
        }
    }
}

@Composable
fun LedgerCategoryBadge(categoryName: String, sizeDp: Int = 34) {
    val (icon, bg) = when (categoryName) {
        "餐饮" -> Icons.Filled.Restaurant to Color(0xFFF97316)
        "交通" -> Icons.Filled.DirectionsCar to Color(0xFF0EA5E9)
        "生活" -> Icons.Filled.ShoppingBag to Color(0xFF8B5CF6)
        "住房" -> Icons.Filled.Home to Color(0xFF10B981)
        "娱乐" -> Icons.Filled.SportsEsports to Color(0xFFEC4899)
        "通讯" -> Icons.Filled.PhoneAndroid to Color(0xFF3B82F6)
        "医疗" -> Icons.Filled.LocalHospital to Color(0xFFEF4444)
        "办公" -> Icons.Filled.Computer to Color(0xFF6366F1)
        "人情" -> Icons.Filled.CardGiftcard to Color(0xFFF43F5E)
        "旅行" -> Icons.Filled.Flight to Color(0xFF14B8A6)
        "工资", "奖金", "福利", "公积金" -> Icons.Filled.Payments to Color(0xFF22C55E)
        "红包", "退税", "意外收入" -> Icons.Filled.Savings to Color(0xFFEAB308)
        "转账" -> Icons.Filled.SwapHoriz to Color(0xFF3B82F6)
        else -> Icons.Filled.Label to Color(0xFF64748B)
    }
    Box(
        modifier = Modifier
            .size(sizeDp.dp)
            .clip(StudioPixel)
            .background(bg.copy(alpha = 0.16f)),
        contentAlignment = Alignment.Center
    ) {
        Icon(icon, contentDescription = null, tint = bg, modifier = Modifier.size((sizeDp * 0.54f).dp))
    }
}

// MARK: - Full-Screen Login & Family Center Sheet (1:1 Matched with iOS AccountCenterView)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AccountCenterSheet(repo: InkordRepository, onDismiss: () -> Unit) {
    val scope = rememberCoroutineScope()
    val ctx = LocalContext.current
    var authMode by remember { mutableIntStateOf(0) } // 0=登录, 1=注册, 2=忘记密码
    var username by remember { mutableStateOf("") }
    var displayName by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var email by remember { mutableStateOf("") }
    var inviteCode by remember { mutableStateOf("") }
    var showCreateFam by remember { mutableStateOf(false) }
    var famNameInput by remember { mutableStateOf("") }
    var showJoinFam by remember { mutableStateOf(false) }
    var joinCodeInput by remember { mutableStateOf("") }

    fun copyText(label: String, txt: String) {
        val cm = ctx.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        cm.setPrimaryClip(ClipData.newPlainText(label, txt))
        repo.showToast("已复制：$txt")
    }

    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        Scaffold(
            modifier = Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background).safeDrawingPadding().imePadding(),
            contentWindowInsets = WindowInsets(0, 0, 0, 0),
            topBar = {
                CenterAlignedTopAppBar(
                    title = { Text("登录中心", fontWeight = FontWeight.Bold, fontSize = 17.sp) },
                    actions = { TextButton(onClick = onDismiss) { Text("完成", fontWeight = FontWeight.SemiBold) } }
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
                    .padding(horizontal = 14.dp, vertical = 12.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp)
            ) {
                val user = repo.hubUser
                if (repo.isLoggedIn && user != null) {
                    // 1. User Profile Card (with Edit Profile & Bind Email)
                    var showProfileEdit by remember { mutableStateOf(false) }
                    var pDisplay by remember { mutableStateOf(user.displayName) }
                    var pEmail by remember { mutableStateOf(user.email) }
                    var pCurPw by remember { mutableStateOf("") }
                    var pNewPw by remember { mutableStateOf("") }
                    InkGroupCard {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            Box(
                                modifier = Modifier.size(48.dp).clip(StudioPixel).background(MaterialTheme.colorScheme.primary),
                                contentAlignment = Alignment.Center
                            ) {
                                Text(user.initial, color = MaterialTheme.colorScheme.onPrimary, fontSize = 20.sp, fontWeight = FontWeight.Bold)
                            }
                            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                    Text(user.displayName, fontWeight = FontWeight.Bold, fontSize = 16.sp)
                                    Text(
                                        if (user.isOwner) "站主" else "成员",
                                        fontSize = 10.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        color = if (user.isOwner) Color(0xFFF97316) else Color(0xFF3B82F6),
                                        modifier = Modifier
                                            .clip(StudioPixel)
                                            .background((if (user.isOwner) Color(0xFFF97316) else Color(0xFF3B82F6)).copy(alpha = 0.14f))
                                            .padding(horizontal = 7.dp, vertical = 2.dp)
                                    )
                                }
                                Text(
                                    "@${user.username}${if (user.email.isNotBlank()) " · ${user.email}" else " · 未绑定密保邮箱"}",
                                    fontSize = 12.sp,
                                    color = if (user.email.isBlank()) Color(0xFFF97316) else MaterialTheme.colorScheme.onSurfaceVariant
                                )
                            }
                            TextButton(onClick = {
                                pDisplay = user.displayName; pEmail = user.email; pCurPw = ""; pNewPw = ""
                                showProfileEdit = true
                            }) { Text("编辑", fontSize = 13.sp, fontWeight = FontWeight.SemiBold) }
                        }
                    }
                    if (showProfileEdit) {
                        AlertDialog(
                            onDismissRequest = { showProfileEdit = false },
                            title = { Text("编辑账号资料与密保邮箱") },
                            text = {
                                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                    OutlinedTextField(value = pDisplay, onValueChange = { pDisplay = it }, label = { Text("显示昵称") }, singleLine = true)
                                    OutlinedTextField(value = pEmail, onValueChange = { pEmail = it }, label = { Text("密保邮箱（忘记密码验证用）") }, singleLine = true)
                                    OutlinedTextField(value = pCurPw, onValueChange = { pCurPw = it }, label = { Text("当前密码（改密时必填）") }, visualTransformation = PasswordVisualTransformation(), singleLine = true)
                                    OutlinedTextField(value = pNewPw, onValueChange = { pNewPw = it }, label = { Text("新密码（留空不改）") }, visualTransformation = PasswordVisualTransformation(), singleLine = true)
                                }
                            },
                            confirmButton = {
                                Button(onClick = {
                                    scope.launch {
                                        val (ok, msg) = InkordHubApi.updateProfile(repo, pDisplay, pEmail, pCurPw, pNewPw)
                                        repo.showToast(msg)
                                        if (ok) showProfileEdit = false
                                    }
                                }) { Text("保存") }
                            },
                            dismissButton = { TextButton(onClick = { showProfileEdit = false }) { Text("取消") } }
                        )
                    }

                    // 2. Personal Cloud Sync + Scheduled Auto Sync
                    InkGroupCard(title = "个人云同步", footer = "支持按设定时间自动同步账单、提醒事项（含循环周期）、待办、AI 长期记忆与小厨房至服务器，账号间严格私有隔离。") {
                        Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                            Text("定时自动同步到服务器", fontSize = 14.sp, modifier = Modifier.weight(1f))
                            Switch(checked = repo.autoCloudSyncEnabled, onCheckedChange = {
                                repo.autoCloudSyncEnabled = it; repo.saveHubPrefs()
                            })
                        }
                        if (repo.autoCloudSyncEnabled) {
                            InkSegmentedControl(
                                items = listOf("每天定时", "按间隔小时"),
                                selectedIndex = if (repo.autoCloudSyncMode == "interval") 1 else 0,
                                onSelect = { repo.autoCloudSyncMode = if (it == 1) "interval" else "daily"; repo.saveHubPrefs() }
                            )
                            if (repo.autoCloudSyncMode == "daily") {
                                Text("每日同步时间（小时）", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                Row(modifier = Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                    listOf(8, 12, 18, 21, 22, 23).forEach { h ->
                                        FilterChip(
                                            selected = repo.autoCloudSyncHour == h && repo.autoCloudSyncMinute == 0,
                                            onClick = { repo.autoCloudSyncHour = h; repo.autoCloudSyncMinute = 0; repo.saveHubPrefs() },
                                            label = { Text(String.format("%02d:00", h), fontSize = 12.sp) }
                                        )
                                    }
                                }
                            } else {
                                Row(modifier = Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                    listOf(1, 3, 6, 12, 24).forEach { h ->
                                        FilterChip(
                                            selected = repo.autoCloudSyncIntervalHours == h,
                                            onClick = { repo.autoCloudSyncIntervalHours = h; repo.saveHubPrefs() },
                                            label = { Text("每 ${h} 小时", fontSize = 12.sp) }
                                        )
                                    }
                                }
                            }
                        }
                        HorizontalDivider(thickness = 0.5.dp)
                        InkSettingsRow(Icons.Filled.CloudUpload, Color(0xFF3B82F6), "立即上传备份到服务器", repo.lastSyncLabel) {
                            scope.launch {
                                val ok = InkordHubApi.pushPersonalBackup(repo)
                                repo.showToast(if (ok) "已上传个人云备份" else "上传失败")
                            }
                        }
                        HorizontalDivider(thickness = 0.5.dp)
                        InkSettingsRow(Icons.Filled.CloudDownload, Color(0xFF6366F1), "从服务器拉取恢复个人数据") {
                            scope.launch {
                                val ok = InkordHubApi.pullPersonalBackup(repo)
                                repo.showToast(if (ok) "已拉取恢复个人数据" else "拉取失败")
                            }
                        }
                    }

                    // 3. Family Connection Hub
                    InkGroupCard(title = "我的家庭（实时共享账本与小厨房）") {
                        val fam = repo.activeFamily
                        if (fam == null) {
                            Text("尚未加入任何家庭", fontWeight = FontWeight.SemiBold, fontSize = 14.sp)
                            Text("创建家庭生成 6 位加入码发给家人，即可 1 秒实时共享指定账本与小厨房。", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                Button(onClick = { famNameInput = "${user.displayName}的家"; showCreateFam = true }) { Text("创建家庭") }
                                OutlinedButton(onClick = { joinCodeInput = ""; showJoinFam = true }) { Text("输入加入码") }
                            }
                        } else {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Column(modifier = Modifier.weight(1f)) {
                                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                        Text(fam.name, fontWeight = FontWeight.Bold, fontSize = 16.sp)
                                        if (repo.isRealtimeConnected) {
                                            Text("实时在线", fontSize = 10.sp, fontWeight = FontWeight.SemiBold, color = Color(0xFF22C55E),
                                                modifier = Modifier.clip(StudioPixel).background(Color(0x2222C55E)).padding(horizontal = 6.dp, vertical = 2.dp))
                                        }
                                    }
                                    Text("成员 ${fam.members.size} 人 · 共享账本 ${fam.sharedBookIds.size} 个", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                }
                                if (fam.joinCode.isNotBlank()) {
                                    Surface(
                                        shape = StudioPixel,
                                        color = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.08f),
                                        modifier = Modifier.clickable { copyText("家庭加入码", fam.joinCode) }
                                    ) {
                                        Row(modifier = Modifier.padding(horizontal = 10.dp, vertical = 5.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                                            Text(fam.joinCode, fontFamily = FontFamily.Monospace, fontWeight = FontWeight.Bold, fontSize = 12.sp)
                                            Icon(Icons.Outlined.ContentCopy, contentDescription = null, modifier = Modifier.size(13.dp))
                                        }
                                    }
                                }
                            }
                            HorizontalDivider(thickness = 0.5.dp)
                            fam.members.forEach { m ->
                                Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                                    Text(m.displayName, fontSize = 14.sp, fontWeight = FontWeight.Medium)
                                    Spacer(Modifier.width(6.dp))
                                    Text("@${m.username}", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.weight(1f))
                                    if (m.role == "owner") Text("创建者", fontSize = 11.sp, color = Color(0xFFF97316))
                                }
                            }
                            HorizontalDivider(thickness = 0.5.dp)
                            Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                                Text("与「${fam.name}」共享小厨房", fontSize = 14.sp, modifier = Modifier.weight(1f))
                                Switch(checked = repo.familyKitchenSync, onCheckedChange = { repo.familyKitchenSync = it; repo.saveHubPrefs() })
                            }
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                Button(onClick = {
                                    scope.launch {
                                        InkordHubApi.syncFamilyAll(repo)
                                        InkordHubApi.startRealtime(scope, repo)
                                        repo.showToast("已同步家庭数据")
                                    }
                                }, enabled = !repo.hubBusy, modifier = Modifier.weight(1f)) { Text("立即同步") }
                                if (fam.isOwner) {
                                    OutlinedButton(onClick = { scope.launch { InkordHubApi.rotateJoinCode(repo, fam.id); repo.showToast("已重置加入码") } }) { Text("重置码") }
                                }
                            }
                            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                                TextButton(onClick = { joinCodeInput = ""; showJoinFam = true }) { Text("加入其他家庭") }
                                TextButton(onClick = { scope.launch { InkordHubApi.leaveFamily(repo, fam.id); repo.showToast("已退出家庭") } }) {
                                    Text("退出家庭", color = Color(0xFFEF4444))
                                }
                            }
                        }
                    }

                    // 3.5 Family Shared AI API Key
                    repo.activeFamily?.let { fam ->
                        LaunchedEffect(fam.id) { InkordHubApi.pullFamilyAiConfig(repo, autoApply = true) }
                        val ai = repo.familyAiConfig
                        InkGroupCard(title = "家庭共享 AI API Key", footer = "加入家庭的成员可直接共用此 API Key 与模型配置，退出家庭后自动撤销。") {
                            if (ai.enabled) {
                                Text("已开启共享 · 模型：${ai.model.ifBlank { ai.provider }} · Key：${ai.maskedKey}", fontSize = 12.sp, color = Color(0xFF22C55E))
                                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    Button(
                                        onClick = {
                                            AndroidModelProfileStore.syncFamilyProfile(repo, ai.provider, ai.baseUrl, ai.model, ai.apiKey, ai.updatedBy, autoApplyIfEmpty = false)
                                            AndroidModelProfileStore.profiles.firstOrNull { it.id == AndroidModelProfileStore.FAMILY_PROFILE_ID }?.let {
                                                AndroidModelProfileStore.applyProfile(it, repo)
                                            }
                                            repo.showToast("已切换到家庭共享 AI 配置")
                                        },
                                        modifier = Modifier.weight(1f)
                                    ) { Text("使用家庭共享 Key", fontSize = 12.sp) }
                                    OutlinedButton(onClick = {
                                        scope.launch {
                                            val (_, msg) = InkordHubApi.pushFamilyAiConfig(repo, false)
                                            repo.showToast(msg)
                                        }
                                    }) { Text("停止共享", fontSize = 12.sp, color = Color(0xFFEF4444)) }
                                }
                            } else {
                                Text("当前尚未共享 AI Key，点下方按钮把你的本机配置共享给「${fam.name}」成员。", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                Button(
                                    onClick = {
                                        scope.launch {
                                            val (_, msg) = InkordHubApi.pushFamilyAiConfig(repo, true)
                                            repo.showToast(msg)
                                        }
                                    },
                                    modifier = Modifier.fillMaxWidth()
                                ) { Text("将我的 AI Key 共享给家庭成员", fontSize = 13.sp) }
                            }
                        }
                    }

                    // 4. Selective Shared Books
                    repo.activeFamily?.let { fam ->
                        InkGroupCard(title = "选择要共享给家庭的账本", footer = "只同步你主动开启开关的账本，未勾选的个人账本绝不会共享。") {
                            repo.books.forEachIndexed { idx, b ->
                                val shared = repo.sharedBookIds.contains(b.id)
                                Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text(b.name, fontSize = 14.sp, fontWeight = FontWeight.Medium)
                                        Text(if (shared) "已共享给「${fam.name}」" else "仅本机私有", fontSize = 11.sp, color = if (shared) Color(0xFF22C55E) else MaterialTheme.colorScheme.onSurfaceVariant)
                                    }
                                    Switch(checked = shared, onCheckedChange = { checked ->
                                        scope.launch {
                                            InkordHubApi.setBookShared(repo, b, checked)
                                            repo.showToast(if (checked) "已共享「${b.name}」" else "已取消共享「${b.name}」")
                                        }
                                    })
                                }
                                if (idx < repo.books.lastIndex) HorizontalDivider(thickness = 0.5.dp)
                            }
                        }
                    }

                    // 5. Owner Invite Management (Zero SMTP)
                    if (user.isOwner) {
                        InkGroupCard(title = "站主管理（注册邀请码）") {
                            Button(
                                onClick = { scope.launch { InkordHubApi.createInvite(repo)?.let { copyText("邀请码", it) } } },
                                modifier = Modifier.fillMaxWidth()
                            ) { Text("生成新的注册邀请码（自动复制）") }
                            repo.ownerInvites.filter { it.active }.take(8).forEach { inv ->
                                Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text(inv.code, fontFamily = FontFamily.Monospace, fontWeight = FontWeight.Bold, fontSize = 14.sp)
                                        Text("${inv.note} · 已用 ${inv.uses}/${inv.maxUses}", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                    }
                                    OutlinedButton(onClick = { copyText("邀请码", inv.code) }) { Text("复制", fontSize = 12.sp) }
                                    IconButton(onClick = { scope.launch { InkordHubApi.revokeInvite(repo, inv.code) } }) {
                                        Icon(Icons.Outlined.DeleteOutline, contentDescription = "停用", tint = Color(0xFFEF4444), modifier = Modifier.size(18.dp))
                                    }
                                }
                            }
                        }
                    }

                    // 5.5 Server URL Editor (Always accessible even when logged in)
                    InkGroupCard(title = "连接中心地址") {
                        OutlinedTextField(
                            value = repo.hubServerUrl,
                            onValueChange = { repo.hubServerUrl = it; repo.saveHubPrefs() },
                            label = { Text("服务器地址") },
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth()
                        )
                    }

                    // 6. Logout
                    InkGroupCard {
                        TextButton(
                            onClick = { scope.launch { InkordHubApi.logout(repo); repo.showToast("已退出登录，切回纯本地离线") } },
                            modifier = Modifier.fillMaxWidth()
                        ) { Text("退出登录（切回纯本地离线模式）", color = Color(0xFFEF4444), fontWeight = FontWeight.SemiBold) }
                    }
                } else {
                    // Guest Auth View (Matches iOS 3-Tab Segmented: 登录 | 注册账号 | 忘记密码)
                    InkGroupCard {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Icon(Icons.Filled.Groups, contentDescription = null)
                            Text("墨序账号与家庭连接中心", fontWeight = FontWeight.Bold, fontSize = 16.sp)
                        }
                        Text("不登录也可 100% 离线使用记账、AI、知识库与小厨房；登录后可云同步并与家人实时共享指定账本与小厨房。", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        InkSegmentedControl(listOf("登录", "注册账号", "忘记密码"), authMode, onSelect = { authMode = it; repo.hubError = null })
                    }

                    when (authMode) {
                        0 -> InkGroupCard(title = "账号密码登录") {
                            OutlinedTextField(value = username, onValueChange = { username = it }, label = { Text("用户名或绑定邮箱") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                            OutlinedTextField(value = password, onValueChange = { password = it }, label = { Text("密码") }, visualTransformation = PasswordVisualTransformation(), singleLine = true, modifier = Modifier.fillMaxWidth())
                            repo.hubError?.let { Text(it, color = Color(0xFFEF4444), fontSize = 12.sp) }
                            Button(
                                onClick = {
                                    scope.launch {
                                        if (InkordHubApi.login(repo, username, password)) {
                                            repo.showToast("登录成功，欢迎回来")
                                            if (repo.activeFamily != null) {
                                                InkordHubApi.syncFamilyAll(repo)
                                                InkordHubApi.startRealtime(scope, repo)
                                            }
                                        }
                                    }
                                },
                                enabled = !repo.hubBusy && username.isNotBlank() && password.isNotBlank(),
                                modifier = Modifier.fillMaxWidth()
                            ) { Text(if (repo.hubBusy) "正在登录…" else "登录") }
                        }
                        1 -> InkGroupCard(title = "注册新账号", footer = "邮箱无需收信或联网验证，仅作为日后忘记密码时的身份核对凭证。") {
                            OutlinedTextField(value = username, onValueChange = { username = it }, label = { Text("用户名（2~24位）") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                            OutlinedTextField(value = displayName, onValueChange = { displayName = it }, label = { Text("昵称（家庭中显示，可选）") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                            OutlinedTextField(value = password, onValueChange = { password = it }, label = { Text("设置密码（至少 6 位）") }, visualTransformation = PasswordVisualTransformation(), singleLine = true, modifier = Modifier.fillMaxWidth())
                            OutlinedTextField(value = email, onValueChange = { email = it }, label = { Text("密保邮箱号（仅用于找回密码）") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                            OutlinedTextField(value = inviteCode, onValueChange = { inviteCode = it }, label = { Text("注册邀请码（如 INK-XXXXXX）") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                            repo.hubError?.let { Text(it, color = Color(0xFFEF4444), fontSize = 12.sp) }
                            Button(
                                onClick = {
                                    scope.launch {
                                        if (InkordHubApi.register(repo, username, password, displayName, email, inviteCode)) {
                                            repo.showToast("注册成功并已登录")
                                        }
                                    }
                                },
                                enabled = !repo.hubBusy && username.isNotBlank() && password.length >= 6 && email.isNotBlank() && inviteCode.isNotBlank(),
                                modifier = Modifier.fillMaxWidth()
                            ) { Text(if (repo.hubBusy) "正在注册…" else "注册并登录") }
                        }
                        else -> InkGroupCard(title = "忘记密码（邮箱号验证重置）") {
                            OutlinedTextField(value = username, onValueChange = { username = it }, label = { Text("注册时的用户名") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                            OutlinedTextField(value = email, onValueChange = { email = it }, label = { Text("注册时绑定的邮箱号") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                            OutlinedTextField(value = password, onValueChange = { password = it }, label = { Text("设置新密码（至少 6 位）") }, visualTransformation = PasswordVisualTransformation(), singleLine = true, modifier = Modifier.fillMaxWidth())
                            repo.hubError?.let { Text(it, color = Color(0xFFEF4444), fontSize = 12.sp) }
                            Button(
                                onClick = {
                                    scope.launch {
                                        val (ok, msg) = InkordHubApi.resetPassword(repo, username, email, password)
                                        repo.showToast(msg)
                                        if (ok) { authMode = 0; password = "" }
                                    }
                                },
                                enabled = !repo.hubBusy && username.isNotBlank() && email.isNotBlank() && password.length >= 6,
                                modifier = Modifier.fillMaxWidth()
                            ) { Text(if (repo.hubBusy) "正在验证重置…" else "验证邮箱号并重置密码") }
                        }
                    }

                    InkGroupCard(title = "连接中心地址") {
                        OutlinedTextField(
                            value = repo.hubServerUrl,
                            onValueChange = { repo.hubServerUrl = it; repo.saveHubPrefs() },
                            label = { Text("服务器地址") },
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth()
                        )
                    }
                }
            }
        }
    }

    if (showCreateFam) {
        AlertDialog(
            onDismissRequest = { showCreateFam = false },
            title = { Text("创建家庭") },
            text = { OutlinedTextField(value = famNameInput, onValueChange = { famNameInput = it }, label = { Text("家庭名称") }, singleLine = true) },
            confirmButton = {
                Button(onClick = {
                    showCreateFam = false
                    scope.launch {
                        if (InkordHubApi.createFamily(repo, famNameInput.ifBlank { "我的家庭" })) {
                            InkordHubApi.startRealtime(scope, repo)
                            repo.showToast("已创建家庭并开启实时同步")
                        }
                    }
                }) { Text("创建") }
            },
            dismissButton = { TextButton(onClick = { showCreateFam = false }) { Text("取消") } }
        )
    }

    if (showJoinFam) {
        AlertDialog(
            onDismissRequest = { showJoinFam = false },
            title = { Text("加入家庭") },
            text = { OutlinedTextField(value = joinCodeInput, onValueChange = { joinCodeInput = it }, label = { Text("输入 6 位家庭加入码") }, singleLine = true) },
            confirmButton = {
                Button(onClick = {
                    showJoinFam = false
                    scope.launch {
                        if (InkordHubApi.joinFamily(repo, joinCodeInput)) {
                            InkordHubApi.startRealtime(scope, repo)
                            repo.showToast("已加入家庭并开启实时同步")
                        } else repo.hubError?.let { repo.showToast(it) }
                    }
                }) { Text("加入") }
            },
            dismissButton = { TextButton(onClick = { showJoinFam = false }) { Text("取消") } }
        )
    }
}

// MARK: - Full-Screen Global Settings Sheet (1:1 Matched with iOS GlobalSettingsView)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun GlobalSettingsSheet(repo: InkordRepository, onDismiss: () -> Unit) {
    val ctx = LocalContext.current
    val scope = rememberCoroutineScope()
    var showBudgetAlert by remember { mutableStateOf(false) }
    var budgetDraft by remember { mutableStateOf("3000") }
    var newMemCat by remember { mutableStateOf("偏好") }
    var newMemText by remember { mutableStateOf("") }

    val exportJsonLauncher = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/json")) { uri ->
        if (uri != null) {
            runCatching { ctx.contentResolver.openOutputStream(uri)?.use { it.write(AndroidLedgerCodec.exportJson(repo).toByteArray(Charsets.UTF_8)) } }
            repo.showToast("已导出墨序账单 JSON（与 iOS 互通）")
        }
    }
    val exportCsvLauncher = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("text/csv")) { uri ->
        if (uri != null) {
            runCatching { ctx.contentResolver.openOutputStream(uri)?.use { it.write(("\uFEFF" + AndroidLedgerCodec.exportCsv(repo)).toByteArray(Charsets.UTF_8)) } }
            repo.showToast("已导出账单 CSV 表格")
        }
    }
    val importLedgerLauncher = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) {
            val raw = runCatching { ctx.contentResolver.openInputStream(uri)?.bufferedReader(Charsets.UTF_8)?.use { it.readText() } }.getOrNull()
            if (raw != null) {
                val n = runCatching { AndroidLedgerCodec.importEntries(raw, repo) }.getOrDefault(0)
                repo.showToast(if (n > 0) "成功导入 $n 笔账单" else "未发现可导入的新账单")
            }
        }
    }

    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        Scaffold(
            modifier = Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background).safeDrawingPadding().imePadding(),
            contentWindowInsets = WindowInsets(0, 0, 0, 0),
            topBar = {
                CenterAlignedTopAppBar(
                    title = { Text("全局设置", fontWeight = FontWeight.Bold, fontSize = 17.sp) },
                    actions = {
                        TextButton(onClick = { repo.saveAiPrefs(); repo.saveHubPrefs(); onDismiss() }) {
                            Text("完成", fontWeight = FontWeight.SemiBold)
                        }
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
                    .padding(horizontal = 14.dp, vertical = 12.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp)
            ) {
                // 0. Login Center Top Priority Entry
                InkGroupCard(title = "账号与家庭连接中心") {
                    val detail = if (repo.isLoggedIn) {
                        val u = repo.hubUser?.displayName ?: "已登录"
                        repo.activeFamily?.let { "$u · ${it.name}" } ?: "$u · 已登录"
                    } else "未登录 · 点击注册/登录"
                    InkSettingsRow(
                        icon = Icons.Filled.Groups,
                        iconBg = if (repo.isLoggedIn) Color(0xFF22C55E) else Color(0xFF3B82F6),
                        title = "登录中心（云同步与家庭共享）",
                        detail = detail
                    ) { onDismiss(); repo.showAccountCenter = true }
                }

                // 0.5 Appearance, Theme & Pixel Studio Landing
                InkGroupCard(title = "外观与工作室主题", footer = "工作室是唯一首页；深浅色与主题配色同步到桌面墨序小组件。") {
                    InkSegmentedControl(
                        items = AndroidAppearanceMode.entries.map { it.label },
                        selectedIndex = AndroidAppearanceMode.entries.indexOf(repo.appearanceMode).coerceAtLeast(0),
                        onSelect = { idx ->
                            repo.appearanceMode = AndroidAppearanceMode.entries[idx]
                            repo.saveAppearancePrefs()
                        }
                    )
                    Text("主题配色", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Row(modifier = Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        AndroidThemeStyle.entries.forEach { st ->
                            val selected = repo.themeStyle == st
                            Surface(
                                shape = StudioPixel,
                                color = if (selected) Color(st.swatchHex) else MaterialTheme.colorScheme.onSurface.copy(alpha = 0.07f),
                                modifier = Modifier.clickable {
                                    repo.themeStyle = st
                                    repo.saveAppearancePrefs()
                                }
                            ) {
                                Row(
                                    modifier = Modifier.padding(horizontal = 11.dp, vertical = 7.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                                ) {
                                    Box(modifier = Modifier.size(12.dp).clip(StudioPixel).background(Color(st.swatchHex)))
                                    Text(
                                        st.label,
                                        fontSize = 12.sp,
                                        fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium,
                                        color = if (selected) Color.White else MaterialTheme.colorScheme.onSurface
                                    )
                                }
                            }
                        }
                    }
                }

                // 1. Ledger Settings
                InkGroupCard(title = "记账与账本设置") {
                    val curBook = repo.books.firstOrNull { it.id == repo.activeBookId } ?: repo.books.firstOrNull()
                    InkSettingsRow(
                        icon = Icons.Filled.BarChart,
                        iconBg = Color(0xFF22C55E),
                        title = "月度预算设置",
                        detail = if ((curBook?.budgetCents ?: 0) > 0) "¥${InkFmt.yuan(curBook?.budgetCents ?: 0)}" else "未设置"
                    ) {
                        budgetDraft = if ((curBook?.budgetCents ?: 0) > 0) InkFmt.yuan(curBook?.budgetCents ?: 0) else "3000"
                        showBudgetAlert = true
                    }
                    HorizontalDivider(thickness = 0.5.dp)
                    InkSettingsRow(Icons.Outlined.FileDownload, Color(0xFF0EA5E9), "导出账单 JSON（与 iOS 互通）", "${repo.entries.size} 笔") {
                        exportJsonLauncher.launch("inkord-ledger-${InkFmt.todayString()}.json")
                    }
                    HorizontalDivider(thickness = 0.5.dp)
                    InkSettingsRow(Icons.Outlined.FileDownload, Color(0xFF14B8A6), "导出账单 CSV 表格", "Excel 兼容") {
                        exportCsvLauncher.launch("inkord-ledger-${InkFmt.todayString()}.csv")
                    }
                    HorizontalDivider(thickness = 0.5.dp)
                    InkSettingsRow(Icons.Outlined.FileUpload, Color(0xFF6366F1), "导入账单（墨序 JSON / iCost CSV）") {
                        importLedgerLauncher.launch(arrayOf("*/*"))
                    }
                }

                // 2. AI Agent & Deep Thinking Settings
                InkGroupCard(title = "墨序 AI 模型与深度思考（参考 OpenMinis）") {
                    Row(modifier = Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        AiProviderMode.entries.forEach { p ->
                            FilterChip(
                                selected = repo.aiProvider == p,
                                onClick = { repo.aiProvider = p; repo.aiModel = p.defaultModel; repo.saveAiPrefs() },
                                label = { Text(p.label, fontSize = 12.sp) }
                            )
                        }
                    }
                    OutlinedTextField(value = repo.aiModel, onValueChange = { repo.aiModel = it; repo.saveAiPrefs() }, label = { Text("模型名称") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                    Row(modifier = Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        repo.aiProvider.presets.forEach { preset ->
                            AssistChip(onClick = { repo.aiModel = preset; repo.saveAiPrefs() }, label = { Text(preset, fontSize = 11.sp) })
                        }
                    }
                    if (repo.aiProvider == AiProviderMode.CUSTOM) {
                        OutlinedTextField(value = repo.aiCustomUrl, onValueChange = { repo.aiCustomUrl = it; repo.saveAiPrefs() }, label = { Text("HTTPS 接口地址") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                    }
                    OutlinedTextField(
                        value = repo.aiApiKey,
                        onValueChange = { repo.aiApiKey = it; repo.saveAiPrefs() },
                        label = { Text("API Key（仅保存在本机）") },
                        visualTransformation = PasswordVisualTransformation(),
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )
                    Text("新对话默认思考强度", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Row(modifier = Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        ThinkingLevel.entries.forEach { lvl ->
                            FilterChip(selected = repo.defaultThinkingLevel == lvl, onClick = { repo.defaultThinkingLevel = lvl; repo.saveAiPrefs() }, label = { Text("${lvl.label} ≤${lvl.maxRounds}轮", fontSize = 12.sp) })
                        }
                    }
                    Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        Text("展示实时思考过程（折叠卡片）", fontSize = 14.sp, modifier = Modifier.weight(1f))
                        Switch(checked = repo.showThinkingCard, onCheckedChange = { repo.showThinkingCard = it; repo.saveAiPrefs() })
                    }
                    OutlinedTextField(
                        value = repo.customSkillPrompt,
                        onValueChange = { repo.customSkillPrompt = it; repo.saveAiPrefs() },
                        label = { Text("自定义技能指令（SKILL 规则，可选）") },
                        minLines = 2,
                        maxLines = 4,
                        modifier = Modifier.fillMaxWidth()
                    )
                    Button(
                        onClick = {
                            val prof = AndroidModelProfile(
                                name = "${repo.aiProvider.label.take(8)} · ${repo.aiModel.substringAfterLast("/").take(12)}",
                                provider = repo.aiProvider,
                                model = repo.aiModel,
                                customUrl = repo.aiCustomUrl,
                                apiKey = repo.aiApiKey
                            )
                            AndroidModelProfileStore.upsert(repo.appContext, prof)
                            AndroidModelProfileStore.applyProfile(prof, repo)
                            repo.showToast("已保存为模型档案：${prof.name}")
                        },
                        modifier = Modifier.fillMaxWidth()
                    ) { Text("将当前模型保存为快捷切换档案（已存 ${AndroidModelProfileStore.profiles.size} 套）", fontSize = 12.sp) }
                }

                // 2.2 Open Minis SKILL.md Library
                var newSkillName by remember { mutableStateOf("") }
                var newSkillBody by remember { mutableStateOf("") }
                InkGroupCard(title = "SKILL.md 技能库（${AndroidSkillStore.activeSkills().size}/${AndroidSkillStore.skills.size} 启用）") {
                    AndroidSkillStore.skills.forEachIndexed { idx, sk ->
                        Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text(sk.name, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                                if (sk.description.isNotBlank()) Text(sk.description, fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            }
                            Switch(checked = sk.enabled, onCheckedChange = { AndroidSkillStore.toggle(sk.id, it) })
                            IconButton(onClick = { AndroidSkillStore.delete(sk.id) }) { Icon(Icons.Outlined.Close, contentDescription = "删除", modifier = Modifier.size(16.dp)) }
                        }
                        if (idx < AndroidSkillStore.skills.lastIndex) HorizontalDivider(thickness = 0.5.dp)
                    }
                    OutlinedTextField(value = newSkillName, onValueChange = { newSkillName = it }, placeholder = { Text("新建技能名称（如 code-review）", fontSize = 12.sp) }, singleLine = true, modifier = Modifier.fillMaxWidth())
                    OutlinedTextField(value = newSkillBody, onValueChange = { newSkillBody = it }, placeholder = { Text("输入 SKILL.md 执行规则正文…", fontSize = 12.sp) }, minLines = 2, maxLines = 4, modifier = Modifier.fillMaxWidth())
                    Button(
                        onClick = {
                            if (newSkillName.isNotBlank() && newSkillBody.isNotBlank()) {
                                AndroidSkillStore.upsert(name = newSkillName, description = "用户自定义技能", triggers = emptyList(), body = newSkillBody)
                                newSkillName = ""; newSkillBody = ""
                                repo.showToast("已保存技能包")
                            }
                        },
                        enabled = newSkillName.isNotBlank() && newSkillBody.isNotBlank(),
                        modifier = Modifier.fillMaxWidth()
                    ) { Text("添加 SKILL.md 技能", fontSize = 12.sp) }
                }

                // 2.3 Bidirectional MCP Center (Outbound Client + Inbound Server)
                var mcpSrvName by remember { mutableStateOf("") }
                var mcpSrvUrl by remember { mutableStateOf("") }
                var mcpSrvToken by remember { mutableStateOf("") }
                var mcpImportJson by remember { mutableStateOf("") }
                var latestMcpTok by remember { mutableStateOf("") }
                LaunchedEffect(repo.isLoggedIn) { if (repo.isLoggedIn) InkordHubApi.loadInboundMcpStatus(repo) }
                InkGroupCard(title = "双向 MCP 中心（出站 ${AndroidMCPClientManager.allEnabledTools().size} 工具 · 入站 /mcp）") {
                    Text("1. 出站 MCP 客户端（连接外部 Streamable HTTP MCP）", fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                    AndroidMCPClientManager.servers.forEach { srv ->
                        Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text("${srv.name} (${srv.cachedTools.size} 工具)", fontSize = 13.sp, fontWeight = FontWeight.Medium)
                                Text(srv.url, fontSize = 10.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                if (srv.lastError.isNotBlank()) Text("错误：${srv.lastError}", fontSize = 10.sp, color = Color(0xFFEF4444))
                            }
                            TextButton(onClick = { scope.launch { AndroidMCPClientManager.refreshServer(srv.id) } }) { Text("刷新", fontSize = 11.sp) }
                            Switch(checked = srv.enabled, onCheckedChange = { AndroidMCPClientManager.toggleServer(srv.id, it) })
                            IconButton(onClick = { AndroidMCPClientManager.removeServer(srv.id) }) { Icon(Icons.Outlined.Close, contentDescription = "删除", modifier = Modifier.size(16.dp)) }
                        }
                    }
                    OutlinedTextField(value = mcpSrvName, onValueChange = { mcpSrvName = it }, placeholder = { Text("外部 MCP 名称", fontSize = 12.sp) }, singleLine = true, modifier = Modifier.fillMaxWidth())
                    OutlinedTextField(value = mcpSrvUrl, onValueChange = { mcpSrvUrl = it }, placeholder = { Text("URL（https://.../mcp）", fontSize = 12.sp) }, singleLine = true, modifier = Modifier.fillMaxWidth())
                    OutlinedTextField(value = mcpSrvToken, onValueChange = { mcpSrvToken = it }, placeholder = { Text("Bearer Token（可选）", fontSize = 12.sp) }, visualTransformation = PasswordVisualTransformation(), singleLine = true, modifier = Modifier.fillMaxWidth())
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Button(
                            onClick = {
                                if (mcpSrvUrl.isNotBlank()) {
                                    val s = AndroidMCPClientManager.upsertServer(mcpSrvName, mcpSrvUrl, mcpSrvToken)
                                    mcpSrvName = ""; mcpSrvUrl = ""; mcpSrvToken = ""
                                    scope.launch { AndroidMCPClientManager.refreshServer(s.id) }
                                }
                            },
                            enabled = mcpSrvUrl.isNotBlank(),
                            modifier = Modifier.weight(1f)
                        ) { Text("添加并拉取工具", fontSize = 12.sp) }
                    }
                    OutlinedTextField(value = mcpImportJson, onValueChange = { mcpImportJson = it }, placeholder = { Text("或粘贴 Claude Desktop / Open Minis JSON 一键导入…", fontSize = 11.sp) }, minLines = 2, maxLines = 3, modifier = Modifier.fillMaxWidth())
                    if (mcpImportJson.isNotBlank()) {
                        OutlinedButton(onClick = {
                            val n = AndroidMCPClientManager.importClaudeDesktopJson(mcpImportJson)
                            mcpImportJson = ""
                            repo.showToast("已导入 $n 台 MCP 服务器")
                            scope.launch { AndroidMCPClientManager.servers.forEach { AndroidMCPClientManager.refreshServer(it.id) } }
                        }, modifier = Modifier.fillMaxWidth()) { Text("导入 JSON 配置", fontSize = 12.sp) }
                    }

                    HorizontalDivider(thickness = 0.5.dp)
                    Text("2. 入站 MCP 服务端（供 Gemini / Claude 调用墨序）", fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                    if (!repo.isLoggedIn) {
                        Text("请先登录墨序账号以生成专属入站 MCP Token。", fontSize = 11.sp, color = Color(0xFFF97316))
                    } else {
                        val mcpEndpoint = "${repo.hubServerUrl.trimEnd('/')}/mcp"
                        Text("接入点：$mcpEndpoint · Token：${if (repo.mcpTokenConfigured) repo.mcpTokenPrefix else "未生成"}", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Button(onClick = {
                                scope.launch {
                                    InkordHubApi.issueInboundMcpToken(repo)?.let { tok ->
                                        latestMcpTok = tok
                                        val cfg = """{"mcpServers":{"inkord":{"url":"$mcpEndpoint","headers":{"Authorization":"Bearer $tok"}}}}"""
                                        AndroidDeviceBridge.writeClipboard(repo.appContext, cfg)
                                        repo.showToast("已生成 MCP Token 并复制标准配置 JSON！")
                                    }
                                }
                            }, modifier = Modifier.weight(1f)) { Text("生成并复制 MCP JSON", fontSize = 11.sp) }
                            OutlinedButton(onClick = {
                                scope.launch {
                                    val ok = InkordHubApi.pushWikiIndexForMcp(repo)
                                    repo.showToast(if (ok) "已同步知识库索引供外部 MCP 检索" else "同步失败")
                                }
                            }) { Text("同步知识库索引", fontSize = 11.sp) }
                        }
                        if (repo.mcpTokenConfigured) {
                            TextButton(onClick = { scope.launch { InkordHubApi.revokeInboundMcpToken(repo); latestMcpTok = ""; repo.showToast("已吊销入站 MCP Token") } }) {
                                Text("吊销入站 MCP Token", fontSize = 11.sp, color = Color(0xFFEF4444))
                            }
                        }
                    }
                }

                // 2.5 AI Long-Term Memory Card (1:1 with iOS AgentMemoryManagerView)
                InkGroupCard(title = "AI 长期记忆（${repo.memories.size} 条 · 跨对话自动生效）") {
                    Row(modifier = Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        listOf("偏好", "记账", "饮食", "习惯", "备忘").forEach { c ->
                            FilterChip(selected = newMemCat == c, onClick = { newMemCat = c }, label = { Text(c, fontSize = 12.sp) })
                        }
                    }
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedTextField(
                            value = newMemText,
                            onValueChange = { newMemText = it },
                            placeholder = { Text("例如：默认用日用卡 / 不吃香菜", fontSize = 13.sp) },
                            singleLine = true,
                            modifier = Modifier.weight(1f)
                        )
                        Button(onClick = {
                            if (repo.upsertMemory(newMemCat, newMemText) != null) { newMemText = ""; repo.showToast("已保存长期记忆") }
                        }, enabled = newMemText.isNotBlank()) { Text("添加") }
                    }
                    if (repo.memories.isEmpty()) {
                        Text("对话中说出长期偏好时 AI 会自动记录，也可在此手动维护。", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    } else {
                        repo.memories.forEachIndexed { idx, mem ->
                            Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                Text(mem.category, fontSize = 10.sp, fontWeight = FontWeight.SemiBold,
                                    modifier = Modifier.clip(StudioPixel).background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.08f)).padding(horizontal = 7.dp, vertical = 2.dp))
                                Text(mem.content, fontSize = 13.sp, modifier = Modifier.weight(1f))
                                IconButton(onClick = { repo.deleteMemory(mem.id) }, modifier = Modifier.size(26.dp)) {
                                    Icon(Icons.Outlined.DeleteOutline, contentDescription = "删除", tint = Color(0xFFEF4444), modifier = Modifier.size(16.dp))
                                }
                            }
                            if (idx < repo.memories.lastIndex) HorizontalDivider(thickness = 0.5.dp)
                        }
                    }
                }

                // 3. About & Direct Server Self-Update
                InkGroupCard(title = "关于墨序与服务器直连更新") {
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                        Text("当前版本", fontSize = 14.sp)
                        Text(
                            "v${repo.currentAppVersionName()} (Build ${repo.currentAppVersionCode()} · 一加 13)",
                            fontSize = 13.sp,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                    HorizontalDivider(thickness = 0.5.dp)
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        OutlinedButton(
                            onClick = { scope.launch { InkordHubApi.checkAppUpdate(repo, silent = false) } },
                            enabled = !repo.updateChecking && !repo.updateDownloading,
                            modifier = Modifier.weight(1f)
                        ) {
                            Text(if (repo.updateChecking) "检查中…" else "检查服务器更新", fontSize = 12.sp)
                        }
                        if (repo.latestAndroidRelease != null) {
                            val rel = repo.latestAndroidRelease!!
                            Button(
                                onClick = { scope.launch { InkordHubApi.downloadAndInstallAndroidApk(repo) } },
                                enabled = !repo.updateDownloading,
                                modifier = Modifier.weight(1f)
                            ) {
                                Text(
                                    if (repo.updateDownloading) "下载中 ${(repo.updateProgress * 100).toInt()}%"
                                    else if (repo.hasAvailableAppUpdate) "一键更新 v${rel.version}"
                                    else "重新下载 v${rel.version}",
                                    fontSize = 12.sp
                                )
                            }
                        }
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
                            color = if (repo.hasAvailableAppUpdate) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                    repo.latestAndroidRelease?.let { rel ->
                        val mb = "%.2f MB".format(rel.size / (1024.0 * 1024.0))
                        Text(
                            "服务器托管：v${rel.version} (Build ${rel.build}) · $mb${if (rel.notes.isNotBlank()) "\n${rel.notes}" else ""}",
                            fontSize = 11.sp,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                    HorizontalDivider(thickness = 0.5.dp)
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        Text("本机账单", fontSize = 14.sp)
                        Text("${repo.entries.size} 笔 · ${repo.accounts.size} 个账户", fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    HorizontalDivider(thickness = 0.5.dp)
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        Text("本地知识库", fontSize = 14.sp)
                        Text("${repo.wikiDocs.size} 份文档", fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    HorizontalDivider(thickness = 0.5.dp)
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        Text("本地小厨房", fontSize = 14.sp)
                        Text("${repo.kitchenDishes.size} 道菜 · ${repo.kitchenOrders.size} 份餐单", fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    HorizontalDivider(thickness = 0.5.dp)
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        Text("连接中心", fontSize = 14.sp)
                        Text(
                            if (repo.isLoggedIn) (if (repo.isRealtimeConnected) "已登录 · 实时家庭协同" else "已登录 · 云同步") else "纯本地离线",
                            fontSize = 13.sp,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                }
                // Scrollable bottom buffer keeps the final status fully above gesture navigation.
                Spacer(Modifier.height(24.dp))
            }
        }
    }

    if (showBudgetAlert) {
        AlertDialog(
            onDismissRequest = { showBudgetAlert = false },
            title = { Text("设置月度预算（元）") },
            text = { OutlinedTextField(value = budgetDraft, onValueChange = { budgetDraft = it }, label = { Text("填 0 关闭预算") }, singleLine = true) },
            confirmButton = {
                Button(onClick = {
                    repo.updateActiveBookBudget(budgetDraft.toDoubleOrNull() ?: 0.0)
                    showBudgetAlert = false
                    repo.showToast("已更新月度预算")
                }) { Text("保存") }
            },
            dismissButton = { TextButton(onClick = { showBudgetAlert = false }) { Text("取消") } }
        )
    }
}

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

// MARK: - Native Inline PDF Page Viewer (Android PdfRenderer, Zero External Dependency)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun InlinePdfViewerSheet(file: File, title: String, onDismiss: () -> Unit) {
    var pageIndex by remember { mutableIntStateOf(0) }
    var pageCount by remember { mutableIntStateOf(0) }
    var pageBitmap by remember { mutableStateOf<Bitmap?>(null) }

    LaunchedEffect(file.path, pageIndex) {
        runCatching {
            ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY).use { pfd ->
                PdfRenderer(pfd).use { renderer ->
                    pageCount = renderer.pageCount
                    if (pageCount > 0) {
                        val safeIdx = pageIndex.coerceIn(0, pageCount - 1)
                        renderer.openPage(safeIdx).use { page ->
                            val scale = 2.0f
                            val w = (page.width * scale).toInt().coerceAtMost(1800)
                            val h = (page.height * scale).toInt().coerceAtMost(2400)
                            val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                            bmp.eraseColor(android.graphics.Color.WHITE)
                            page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                            pageBitmap = bmp
                        }
                    }
                }
            }
        }
    }

    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        Scaffold(
            modifier = Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background).safeDrawingPadding().imePadding(),
            contentWindowInsets = WindowInsets(0, 0, 0, 0),
            topBar = {
                TopAppBar(
                    title = { Text(title, maxLines = 1, overflow = TextOverflow.Ellipsis, fontSize = 16.sp, fontWeight = FontWeight.Bold) },
                    actions = { TextButton(onClick = onDismiss) { Text("完成") } }
                )
            },
            bottomBar = {
                if (pageCount > 1) {
                    Surface(tonalElevation = 2.dp) {
                        Row(
                            modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            OutlinedButton(onClick = { if (pageIndex > 0) pageIndex -= 1 }, enabled = pageIndex > 0) { Text("上一页") }
                            Text("第 ${pageIndex + 1} / $pageCount 页", fontWeight = FontWeight.SemiBold, fontSize = 13.sp)
                            OutlinedButton(onClick = { if (pageIndex < pageCount - 1) pageIndex += 1 }, enabled = pageIndex < pageCount - 1) { Text("下一页") }
                        }
                    }
                }
            }
        ) { pad ->
            Box(
                modifier = Modifier.fillMaxSize().padding(pad).background(Color(0xFF1A1C22)).verticalScroll(rememberScrollState()),
                contentAlignment = Alignment.Center
            ) {
                val bmp = pageBitmap
                if (bmp != null) {
                    Image(
                        bitmap = bmp.asImageBitmap(),
                        contentDescription = title,
                        contentScale = ContentScale.FillWidth,
                        modifier = Modifier.fillMaxWidth().padding(8.dp)
                    )
                } else {
                    Text("正在渲染 PDF 页面…", color = Color.White, fontSize = 14.sp)
                }
            }
        }
    }
}
