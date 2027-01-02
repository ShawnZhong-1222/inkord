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
                InkGroupCard(title = "外观与工作室主题", footer = "工作室是唯一首页；深浅色与主题配色同步到桌面墨序小组件，时段场景与像素头像可随时切换。") {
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
                    Text("工作室时段场景", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    val timeKeys = listOf("auto", "day", "sunset", "night")
                    InkSegmentedControl(
                        items = listOf("自动", "白天", "黄昏", "夜晚"),
                        selectedIndex = timeKeys.indexOf(repo.studioTimeMode).coerceAtLeast(0),
                        onSelect = { idx ->
                            repo.studioTimeMode = timeKeys[idx]
                            repo.saveAppearancePrefs()
                        }
                    )
                    Text("我的像素头像", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    PixelAvatarPickerRow(
                        selected = AndroidPixelAvatar.fromId(repo.userAvatarId),
                        initial = repo.hubUser?.initial ?: "墨",
                        onSelect = { av ->
                            repo.userAvatarId = av.id
                            repo.saveAppearancePrefs()
                        }
                    )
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
