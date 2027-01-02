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

// MARK: - Tab 4: Knowledge Base (1:1 Matched: Folders + Multi-Format Import + Native PDF Reader)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun WikiScreen(repo: InkordRepository) {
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
