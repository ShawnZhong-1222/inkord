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
                            PixelAvatarBox(
                                avatar = AndroidPixelAvatar.fromId(repo.userAvatarId),
                                initial = user.initial,
                                modifier = Modifier.size(50.dp)
                            )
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
                        HorizontalDivider()
                        Text("更换像素头像", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        PixelAvatarPickerRow(
                            selected = AndroidPixelAvatar.fromId(repo.userAvatarId),
                            initial = user.initial,
                            onSelect = { av -> repo.userAvatarId = av.id; repo.saveAppearancePrefs() }
                        )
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

                    InkGroupCard(title = "我的像素头像") {
                        PixelAvatarPickerRow(
                            selected = AndroidPixelAvatar.fromId(repo.userAvatarId),
                            initial = "墨",
                            onSelect = { av -> repo.userAvatarId = av.id; repo.saveAppearancePrefs() }
                        )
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
