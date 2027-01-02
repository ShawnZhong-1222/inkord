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
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.ui.draw.scale
import androidx.compose.ui.platform.LocalDensity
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
                // Keep a single chat instance and live Pixel Studio mounted on the same screen.
                val showWorkspace = repo.studioPanel == null || repo.studioPanel == InkTab.AI
                val imeVisible = WindowInsets.ime.getBottom(LocalDensity.current) > 0
                BoxWithConstraints(Modifier.fillMaxSize().zIndex(0f).padding(innerPadding)
                    .consumeWindowInsets(innerPadding)
                    .then(if (showWorkspace) Modifier.imePadding() else Modifier)
                    .then(if (showWorkspace) Modifier else Modifier.alpha(0f).clearAndSetSemantics {})) {
                    val agentOpen = repo.studioPanel == InkTab.AI
                    val compactStage = !agentOpen && imeVisible
                    val targetStageHeight = when {
                        agentOpen -> 0.dp
                        compactStage -> minOf(maxHeight * 0.28f, 146.dp)
                        else -> minOf(maxHeight * 0.50f, 410.dp)
                    }
                    val stageHeight by animateDpAsState(targetValue = targetStageHeight, animationSpec = spring(dampingRatio = 0.86f, stiffness = 420f), label = "stageHeight")
                    Column(Modifier.fillMaxSize().studioBrickPaper(MaterialTheme.colorScheme.background, MaterialTheme.colorScheme.outline)) {
                        Box(Modifier.fillMaxWidth().height(stageHeight)) {
                            PixelStudioScreen(
                                repo = repo,
                                visible = repo.studioPanel == null && stageHeight > 0.dp,
                                compact = compactStage
                            )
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
                            val roomAlpha by animateFloatAsState(targetValue = if (active) 1f else 0f, animationSpec = tween(180), label = "roomAlpha")
                            val roomOffset by animateDpAsState(targetValue = if (active) 0.dp else 18.dp, animationSpec = spring(dampingRatio = 0.86f, stiffness = 420f), label = "roomOffset")
                            val roomScale by animateFloatAsState(targetValue = if (active) 1f else 0.985f, animationSpec = spring(dampingRatio = 0.86f, stiffness = 420f), label = "roomScale")
                            Box(
                                Modifier.fillMaxSize()
                                    .zIndex(if (active) 1f else -1f)
                                    .scale(roomScale)
                                    .offset(y = roomOffset)
                                    .alpha(roomAlpha)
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
    val switcherTabs = listOf(
        Triple(InkTab.TODAY, "today", "今天"),
        Triple(InkTab.LEDGER, "ledger", "记账"),
        Triple(InkTab.WIKI, "wiki", "知识库"),
        Triple(InkTab.KITCHEN, "kitchen", "小厨房")
    )
    Column(Modifier.fillMaxSize()) {
        Row(
            Modifier.fillMaxWidth().heightIn(min = 46.dp)
                .background(MaterialTheme.colorScheme.surfaceVariant).padding(horizontal = 6.dp, vertical = 3.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp)
        ) {
            Row(
                modifier = Modifier
                    .clip(StudioPixel)
                    .clickable { focus.clearFocus(); repo.closeStudioPanel() }
                    .padding(horizontal = 6.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(3.dp)
            ) {
                Icon(Icons.Outlined.ChevronLeft, contentDescription = "返回工作室", modifier = Modifier.size(18.dp))
                Text("工作室", fontSize = 12.sp, fontWeight = FontWeight.Bold)
                if (repo.aiRunning) {
                    Box(Modifier.size(6.dp).clip(StudioPixel).background(MaterialTheme.colorScheme.primary))
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                switcherTabs.forEach { (tab, glyph, label) ->
                    val selected = tab == panel
                    Surface(
                        shape = StudioPixel,
                        color = if (selected) MaterialTheme.colorScheme.primary.copy(alpha = 0.18f) else MaterialTheme.colorScheme.surface,
                        border = androidx.compose.foundation.BorderStroke(1.2.dp, if (selected) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outline),
                        modifier = Modifier.clickable {
                            if (!selected) {
                                focus.clearFocus()
                                repo.openStudioPanel(tab)
                            }
                        }
                    ) {
                        Row(
                            Modifier.padding(horizontal = if (selected) 7.dp else 6.dp, vertical = 5.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(3.dp)
                        ) {
                            StudioGlyph(glyph, Modifier.size(16.dp))
                            if (selected) Text(label, fontSize = 11.sp, fontWeight = FontWeight.Bold, maxLines = 1)
                        }
                    }
                }
            }
            Spacer(Modifier.weight(1f))
            Surface(
                shape = StudioPixel,
                color = MaterialTheme.colorScheme.primary,
                modifier = Modifier.clickable { focus.clearFocus(); repo.askXiaomoFromRoom(panel) }
            ) {
                Row(
                    Modifier.padding(horizontal = 8.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    StudioGlyph("ai", Modifier.size(15.dp))
                    Text("问小墨", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.onPrimary)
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
internal fun AccountAvatarButton(repo: InkordRepository) {
    val avatar = AndroidPixelAvatar.fromId(repo.userAvatarId)
    val initial = repo.hubUser?.initial ?: "墨"
    IconButton(onClick = { repo.showAccountCenter = true }) {
        Box(contentAlignment = Alignment.BottomEnd) {
            PixelAvatarBox(avatar = avatar, initial = initial, modifier = Modifier.size(30.dp))
            if (repo.isLoggedIn) {
                Box(
                    modifier = Modifier.size(9.dp).clip(StudioPixel).background(if (repo.isRealtimeConnected) Color(0xFF22C55E) else Color(0xFFF59E0B))
                )
            }
        }
    }
}
