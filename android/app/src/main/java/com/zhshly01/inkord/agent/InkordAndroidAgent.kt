package com.zhshly01.inkord

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.File
import java.io.FileOutputStream
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.security.MessageDigest

// MARK: - OpenMinis-Style AI Agent Runner (Full Parity: 14 Local + Web Search/Fetch + Vision)

object InkordAndroidAgent {
    private val rejectedEndpoints = mutableSetOf<String>()

    private fun buildToolsSchema(): JSONArray = JSONArray().apply {
        fun tool(name: String, desc: String, props: JSONObject, required: List<String> = emptyList()) = JSONObject().apply {
            put("type", "function")
            put("function", JSONObject().apply {
                put("name", name); put("description", desc)
                put("parameters", JSONObject().put("type", "object").put("properties", props).put("required", JSONArray(required)))
            })
        }
        fun prop(type: String, desc: String) = JSONObject().put("type", type).put("description", desc)

        put(tool("web_search", "联网搜索最新资讯、技术文档、芯片资料、天气与价格（Bing RSS）", JSONObject().put("query", prop("string", "搜索关键词")).put("limit", prop("integer", "1~8")), listOf("query")))
        put(tool("web_fetch", "抓取指定 HTTPS 网页完整正文文本", JSONObject().put("url", prop("string", "https:// 链接")), listOf("url")))
        put(tool("navigate_app", "在墨序工作室打开指定本机区域，不改变业务数据", JSONObject().put("target", prop("string", "today | reminders | calendar | ledger | wiki | kitchen | account | settings | ai")), listOf("target")))
        put(tool("get_today_overview", "获取今天日期、待办、提醒事项、本月收支、净资产与今日小厨房餐单", JSONObject()))
        put(tool("ledger_query", "按月份与关键词查询记账流水、月收支与各账户余额", JSONObject().put("month", prop("string", "YYYY-MM")).put("keyword", prop("string", "可选筛选"))))
        put(tool("ledger_add", "在本地记账本中记录一笔支出、收入或转账", JSONObject().apply {
            put("kind", prop("string", "expense | income | transfer"))
            put("amount", prop("number", "金额（元）"))
            put("category", prop("string", "分类名"))
            put("account", prop("string", "账户名"))
            put("note", prop("string", "备注"))
        }, listOf("kind", "amount")))
        put(tool("ledger_delete", "按账单 ID 删除账单", JSONObject().put("id", prop("string", "账单 ID")), listOf("id")))
        put(tool("wiki_list", "列出本地知识库所有文档", JSONObject().put("folder", prop("string", "可选文件夹"))))
        put(tool("wiki_search", "在本地知识库全文检索（自动兼容空格/下划线/短横线）", JSONObject().put("q", prop("string", "关键词")).put("folder", prop("string", "可选文件夹")), listOf("q")))
        put(tool("wiki_read", "按文档 ID 或标题读取本地文档全文", JSONObject().put("id", prop("string", "文档 ID 或标题")), listOf("id")))
        put(tool("wiki_write", "新建或更新本地知识库 Markdown 笔记", JSONObject().put("title", prop("string", "标题")).put("folder", prop("string", "文件夹")).put("content", prop("string", "Markdown 内容")), listOf("title", "content")))
        put(tool("wiki_update_meta", "修改知识库文档标题、文件夹或追加批注", JSONObject().put("id", prop("string", "ID或标题")).put("folder", prop("string", "目标文件夹")).put("appendNote", prop("string", "追加批注")), listOf("id")))
        put(tool("reminder_send_family", "仅在用户明确要求给家庭成员发送提醒时调用。准备独立家庭提醒确认页，用户点击发送后才发送，不修改私人提醒列表。", JSONObject().apply {
            put("recipient",prop("string","家庭成员姓名，仅有一个其他成员时可省略"));put("title",prop("string","提醒标题"))
            put("note",prop("string","可选备注"));put("dueDate",prop("string","可选日期 YYYY-MM-DD"));put("dueTime",prop("string","可选时间 HH:mm"))
        },listOf("title")))
        put(tool("reminder_family_status", "查看本人发出及收到的家庭提醒与完成状态，不读取任何其他人的私人提醒", JSONObject()))
        put(tool("reminder_add", "新建一条提醒事项（已合并旧待办与日程），支持日期、具体时间与每 N 天循环重复（如每 3 天、每 7 天）", JSONObject().apply {
            put("title", prop("string", "提醒标题"))
            put("listName", prop("string", "可选清单名，默认 提醒事项"))
            put("dueDate", prop("string", "YYYY-MM-DD，默认今天"))
            put("dueTime", prop("string", "可选具体时间 HH:mm"))
            put("repeatEveryDays", prop("integer", "可选循环天数（如 1=每天, 3=每3天, 7=每7天, 0=不重复）"))
        }, listOf("title")))
        put(tool("calendar_list_marks", "查询墨序日历中已导入的公司行事历、法定节假日、调休补休、周六调班上班与重要行程", JSONObject().apply {
            put("month", prop("string", "可选月份 YYYY-MM，如 2027-02；留空返回全部"))
            put("kind", prop("string", "可选类型：holiday | off | workday | event"))
        }))
        put(tool("calendar_import_batch", "批量导入公司行事历、放假调班或行程到墨序日历与桌面月历小组件（自动去重，支持传 events 数组或 JSON/CSV/ICS 文本 rawText）", JSONObject().apply {
            put("source", prop("string", "来源名称，如 2027上半年公司行事历"))
            put("replaceSource", prop("boolean", "可选，true 时先清空同来源旧数据再导入"))
            put("rawText", prop("string", "可选，JSON/CSV/ICS 原文"))
            put("events", JSONObject().apply {
                put("type", "array")
                put("description", "可选，日程数组，每项含 date(YYYY-MM-DD), title, kind(holiday|off|workday|event), badge(休|班|工|行), note")
                put("items", JSONObject().apply {
                    put("type", "object")
                    put("properties", JSONObject().apply {
                        put("date", prop("string", "YYYY-MM-DD"))
                        put("title", prop("string", "标题"))
                        put("kind", prop("string", "holiday | off | workday | event"))
                        put("badge", prop("string", "1~2字角标：休/班/工/行"))
                        put("note", prop("string", "说明"))
                    })
                    put("required", JSONArray(listOf("date", "title")))
                })
            })
        }))
        put(tool("kitchen_list", "查看「小厨房」完整菜单（含每道菜 ID、菜名、分类、所需食材、完整食谱、收藏、是否有图）及今日餐单与心愿菜", JSONObject().put("category", prop("string", "可选分类筛选")).put("keyword", prop("string", "可选菜名/食材筛选"))))
        put(tool("kitchen_upsert_dish", "直接向「小厨房」新增菜品或修改已有菜品的食材、完整食谱与封面图（用户发了菜品图时直接传 useAttachedPhoto=true 即可设为封面图！）", JSONObject().apply {
            put("id", prop("string", "可选，已有菜品 ID；留空时同名更新否则新建"))
            put("name", prop("string", "菜名（必填）"))
            put("category", prop("string", "分类：家常菜|荤菜|素菜|汤羹|主食|甜品饮品|夜宵"))
            put("ingredients", prop("string", "所需主辅食材，顿号分隔"))
            put("recipe", prop("string", "必须严格遵循「墨序小厨房通用食谱模版」（含 ## 基本信息、## 食材 表格、## 调味料 表格、## 制作步骤、## 关键技巧）"))
            put("favorite", prop("boolean", "可选，是否收藏"))
            put("useAttachedPhoto", prop("boolean", "可选，true 时把当前对话中用户最新附带的图片直接压缩设为菜品实拍封面图"))
            put("imageUrl", prop("string", "可选，HTTPS 图片链接"))
            put("clearPhoto", prop("boolean", "可选，true 时清除封面图"))
        }, listOf("name")))
        put(tool("kitchen_delete_dish", "按菜品 ID 或精确菜名从小厨房菜单删除菜品", JSONObject().put("id", prop("string", "菜品 ID 或菜名")), listOf("id")))
        put(tool("kitchen_add_grocery", "按小厨房菜名或自定义食材列表自动去重并写入「采购清单」提醒", JSONObject().put("dishNames", prop("string", "逗号/顿号分隔的菜名")).put("items", prop("string", "可选自定义食材项"))))
        put(tool("image_inspect_attached", "查看当前对话用户最新附带图片的尺寸、方向与文件大小", JSONObject()))
        put(tool("image_attach_to_kitchen", "将当前对话附带图片、知识库图片或 HTTPS 链接设为小厨房指定菜品的封面图（支持居中方图裁剪或清除）", JSONObject().apply {
            put("dishIdOrName", prop("string", "目标菜品 ID 或菜名"))
            put("source", prop("string", "attached（默认）| wiki | url | clear"))
            put("wikiId", prop("string", "source=wiki 时填知识库图片 ID 或标题"))
            put("imageUrl", prop("string", "source=url 时填 HTTPS 链接"))
            put("cropSquare", prop("boolean", "可选，true 时居中裁剪 1:1 方图"))
        }, listOf("dishIdOrName")))
        put(tool("image_save_to_wiki", "将当前对话最新附带图片（或 HTTPS 图片链接）永久存入本地知识库", JSONObject().apply {
            put("title", prop("string", "图片标题"))
            put("folder", prop("string", "可选文件夹，默认 图片资料"))
            put("tags", prop("string", "可选逗号分隔标签"))
            put("note", prop("string", "可选备注说明"))
            put("imageUrl", prop("string", "可选 HTTPS 图片链接"))
        }, listOf("title")))
        put(tool("memory_save", "当用户明确表达长期偏好、档案、项目、人际或规则时，写入 L3 长期记忆档案（可用 replaces 覆盖旧冲突偏好）", JSONObject().apply {
            put("category", prop("string", "档案|偏好|项目|人际|规则|记账|饮食|习惯|备忘"))
            put("content", prop("string", "一句话长期记忆描述"))
            put("replaces", prop("string", "可选，若覆盖旧偏好，填旧记忆中的关键词"))
        }, listOf("content")))
        put(tool("memory_delete", "按关键词或 ID 删除已失效的长期记忆", JSONObject().put("keyword", prop("string", "关键词或 ID")), listOf("keyword")))
        put(tool("memory_recall", "按关键词深度回忆历史对话片段、L2 话题纪要卡与 L3 长期档案（当用户提及“之前/上周/以前聊过”的内容时务必调用）", JSONObject().apply {
            put("query", prop("string", "要回忆的主题、项目、人名或关键词"))
            put("limit", prop("integer", "可选，返回条数上限 1~10，默认 5"))
        }, listOf("query")))
        // Open Minis Alignment Tools (Skills, JS Browser, Native OS Bridges + Dynamic MCP)
        put(tool("skill_list", "列出墨序本机已安装的所有 SKILL.md 技能包及其启用状态", JSONObject()))
        put(tool("skill_read", "读取指定 SKILL.md 技能包的完整指令正文", JSONObject().put("nameOrId", prop("string", "技能名称或 ID")), listOf("nameOrId")))
        put(tool("skill_save", "新建或更新一个 SKILL.md 技能包供长期复用", JSONObject().apply {
            put("name", prop("string", "技能名称")); put("description", prop("string", "一句话描述"))
            put("triggers", prop("string", "可选逗号分隔触发词")); put("body", prop("string", "执行规则正文"))
            put("enabled", prop("boolean", "是否启用，默认 true"))
        }, listOf("name", "body")))
        put(tool("skill_toggle", "启用或停用指定 SKILL.md 技能包", JSONObject().put("nameOrId", prop("string", "技能名称或 ID")).put("enabled", prop("boolean", "true 启用 / false 停用")), listOf("nameOrId", "enabled")))
        put(tool("browser_visit", "使用内置真实 WebView 浏览器打开动态网页（支持 JS 渲染），提取标题、正文与链接", JSONObject().apply {
            put("url", prop("string", "目标网页 http/https 链接"))
            put("waitSeconds", prop("number", "等待 JS 渲染秒数，默认 1.5"))
            put("evalJS", prop("string", "可选，页面加载后执行的只读 JS"))
        }, listOf("url")))
        put(tool("clipboard_read", "读取手机当前系统剪贴板文本", JSONObject()))
        put(tool("clipboard_write", "将文本写入手机系统剪贴板", JSONObject().put("text", prop("string", "文本内容")), listOf("text")))
        put(tool("shortcut_run", "通过系统 URL Scheme / 链接唤起快捷动作或目标 App", JSONObject().put("url", prop("string", "目标链接或 Scheme")), listOf("url")))
        put(tool("device_status", "读取当前手机电量、充电状态、系统版本与本地时区时间", JSONObject()))
        AndroidMCPClientManager.appendDynamicToolsTo(this)
    }

    suspend fun compactConversation(repo: InkordRepository, manual: Boolean) {
        val conv = repo.activeConversation
        val keepTail = 6
        val split = conv.messages.size - keepTail
        if (split <= conv.compactedBeforeCount) {
            if (manual) repo.showToast("当前对话较短，暂无需压缩")
            return
        }
        val wasRunning = repo.aiRunning
        if (manual) { repo.aiRunning = true; repo.aiStatus = "正在压缩早期对话上下文…" }
        try {
            val slice = conv.messages.subList(conv.compactedBeforeCount, split)
            val transcript = buildString {
                if (conv.compactedSummary.isNotBlank()) append("【此前摘要】\n${conv.compactedSummary}\n\n")
                append("【待压缩对话】\n")
                slice.forEach { m -> append("${if (m.role == "user") "用户" else "助手"}：${m.text.take(1000)}\n") }
            }
            var summary = ""
            val apiKey = repo.aiApiKey.trim()
            if (apiKey.isNotEmpty()) {
                val endpoint = if (repo.aiProvider == AiProviderMode.CUSTOM) repo.aiCustomUrl.trim() else repo.aiProvider.endpoint
                val model = repo.aiModel.trim().ifBlank { repo.aiProvider.defaultModel }
                val payload = JSONObject().apply {
                    put("model", model)
                    put("messages", JSONArray()
                        .put(JSONObject().put("role", "system").put("content", "请将以下对话浓缩为简洁结构化中文摘要（500字以内），保留关键结论、数字、文件路径、文档页码与用户决定。"))
                        .put(JSONObject().put("role", "user").put("content", transcript.take(16000))))
                }
                val res = runCatching { InkordNetwork.request(endpoint, "POST", mapOf("Authorization" to "Bearer $apiKey"), payload.toString(), 40000) }.getOrNull()
                if (res?.code == 200) {
                    val raw = res.json()?.optJSONArray("choices")?.optJSONObject(0)?.optJSONObject("message")?.optString("content", "").orEmpty()
                    summary = splitThink(raw).second.trim()
                }
            }
            if (summary.isBlank()) {
                summary = (listOf(conv.compactedSummary).filter { it.isNotBlank() } + slice.take(10).map { "${if (it.role == "user") "问" else "答"}：${it.text.replace("\n", " ").take(90)}" }).joinToString("\n")
            }
            withContext(Dispatchers.Main) {
                repo.updateActiveCompaction(summary, split)
                val topic = slice.firstOrNull { it.role == "user" }?.text?.replace("\n", " ")?.take(16)?.ifBlank { "对话纪要" } ?: "对话纪要"
                repo.addEpisode(AgentEpisodeCard(day = InkFmt.todayString(), topic = topic, summary = summary.take(360)))
                repo.showToast(if (manual) "已将前 $split 条对话压缩并存入情景纪要" else "上下文超过 70%，已自动归档至情景纪要")
            }
        } finally {
            if (manual && !wasRunning) { repo.aiRunning = false; repo.aiStatus = "" }
        }
    }

    suspend fun archiveSliceIntoEpisode(repo: InkordRepository, slice: List<AiChatMsg>) {
        if (slice.size < 2) return
        val fallbackTopic = slice.firstOrNull { it.role == "user" }?.text?.replace("\n", " ")?.take(16)?.ifBlank { "日常对话" } ?: "日常对话"
        val transcript = slice.takeLast(16).joinToString("\n") { m ->
            "${if (m.role == "user") "用户" else "小墨"}：${m.text.take(400)}"
        }
        val apiKey = repo.aiApiKey.trim()
        if (apiKey.isNotEmpty()) {
            val endpoint = if (repo.aiProvider == AiProviderMode.CUSTOM) repo.aiCustomUrl.trim() else repo.aiProvider.endpoint
            val model = repo.aiModel.trim().ifBlank { repo.aiProvider.defaultModel }
            val payload = JSONObject().apply {
                put("model", model)
                put("messages", JSONArray()
                    .put(JSONObject().put("role", "system").put("content", "请将这段对话提炼为 JSON 对象（仅输出合法 JSON，不要 markdown 代码块）：{\"topic\":\"不超过14字主题\",\"summary\":\"不超过120字核心摘要\",\"decisions\":[\"最多3条结论或决定\"],\"openTodos\":[\"最多3条未完事项\"]}"))
                    .put(JSONObject().put("role", "user").put("content", transcript.take(8000))))
            }
            val res = runCatching { InkordNetwork.request(endpoint, "POST", mapOf("Authorization" to "Bearer $apiKey"), payload.toString(), 25000) }.getOrNull()
            if (res?.code == 200) {
                val raw = res.json()?.optJSONArray("choices")?.optJSONObject(0)?.optJSONObject("message")?.optString("content", "").orEmpty()
                val clean = splitThink(raw).second
                val s = clean.indexOf('{'); val e = clean.lastIndexOf('}')
                if (s >= 0 && e > s) {
                    val obj = runCatching { JSONObject(clean.substring(s, e + 1)) }.getOrNull()
                    val summary = obj?.optString("summary", "").orEmpty().trim()
                    if (summary.isNotEmpty()) {
                        val topic = obj?.optString("topic", "").orEmpty().trim().ifBlank { fallbackTopic }
                        val dec = mutableListOf<String>()
                        obj?.optJSONArray("decisions")?.let { a -> for (i in 0 until minOf(3, a.length())) a.optString(i).takeIf { it.isNotBlank() }?.let { dec.add(it) } }
                        val td = mutableListOf<String>()
                        obj?.optJSONArray("openTodos")?.let { a -> for (i in 0 until minOf(3, a.length())) a.optString(i).takeIf { it.isNotBlank() }?.let { td.add(it) } }
                        withContext(Dispatchers.Main) {
                            repo.addEpisode(AgentEpisodeCard(day = InkFmt.todayString(), topic = topic, summary = summary.take(240), decisions = dec, openTodos = td))
                        }
                        return
                    }
                }
            }
        }
        val fallbackSummary = slice.take(4).joinToString("；") { "${if (it.role == "user") "问" else "答"}：${it.text.replace("\n", " ").take(56)}" }
        withContext(Dispatchers.Main) {
            repo.addEpisode(AgentEpisodeCard(day = InkFmt.todayString(), topic = fallbackTopic, summary = fallbackSummary.take(240)))
        }
    }

    private suspend fun extractMemoriesInBackground(repo: InkordRepository, userText: String, assistantText: String, msgId: String) {
        val cleanUser = userText.trim()
        if (cleanUser.length < 8 || cleanUser.startsWith("/")) return
        val apiKey = repo.aiApiKey.trim()
        if (apiKey.isEmpty()) return
        val endpoint = if (repo.aiProvider == AiProviderMode.CUSTOM) repo.aiCustomUrl.trim() else repo.aiProvider.endpoint
        val model = repo.aiModel.trim().ifBlank { repo.aiProvider.defaultModel }
        val sys = "你是私人助理的后台记忆抽取器。仅当用户明确透露了长期有效的个人档案、偏好、正在推进的项目、重要人际信息或明确工作规则时，提取 0~2 条极简记忆。临时寒暄、一次性查询、单次任务指令必须返回空数组 []。严格只输出 JSON 数组：[{\"category\":\"档案|偏好|项目|人际|规则\",\"content\":\"一句话事实\",\"replaces\":\"可选旧偏好关键词\"}]"
        val payload = JSONObject().apply {
            put("model", model)
            put("temperature", 0.1)
            put("messages", JSONArray()
                .put(JSONObject().put("role", "system").put("content", sys))
                .put(JSONObject().put("role", "user").put("content", "用户：${cleanUser.take(1200)}\n小墨：${assistantText.take(800)}")))
        }
        val res = runCatching { InkordNetwork.request(endpoint, "POST", mapOf("Authorization" to "Bearer $apiKey"), payload.toString(), 22000) }.getOrNull() ?: return
        if (res.code != 200) return
        val raw = res.json()?.optJSONArray("choices")?.optJSONObject(0)?.optJSONObject("message")?.optString("content", "").orEmpty()
        val clean = splitThink(raw).second
        val s = clean.indexOf('['); val e = clean.lastIndexOf(']')
        if (s < 0 || e <= s) return
        val arr = runCatching { JSONArray(clean.substring(s, e + 1)) }.getOrNull() ?: return
        val learned = mutableListOf<String>()
        withContext(Dispatchers.Main) {
            for (i in 0 until minOf(2, arr.length())) {
                val o = arr.optJSONObject(i) ?: continue
                val content = o.optString("content", "").trim()
                if (content.length < 4) continue
                val cat = o.optString("category", "偏好").trim().ifBlank { "偏好" }
                val rep = o.optString("replaces", "").trim().takeIf { it.isNotEmpty() }
                repo.upsertMemory(category = cat, content = content, source = "auto", replaces = rep)?.let { saved ->
                    learned.add("[${saved.category}] ${saved.content.take(28)}")
                }
            }
            if (learned.isNotEmpty()) repo.attachLearnedMemories(msgId, learned)
        }
    }

    suspend fun send(repo: InkordRepository, rawInput: String, attachedImageBase64: String? = null) {
        val text = rawInput.trim()
        if ((text.isEmpty() && attachedImageBase64 == null) || repo.aiRunning) return

        if (attachedImageBase64 == null && text.lowercase() == "/new") {
            val unarchived = repo.startNewTopic()
            if (unarchived.size >= 2) {
                withContext(Dispatchers.IO) { runCatching { archiveSliceIntoEpisode(repo, unarchived) } }
            }
            return
        }

        if (attachedImageBase64 == null && text.lowercase() == "/compact") {
            compactConversation(repo, manual = true)
            return
        }

        if (attachedImageBase64 == null && text.lowercase().startsWith("/thinking")) {
            val arg = text.drop("/thinking".length).trim()
            val reply = if (arg.isEmpty()) {
                val cur = repo.activeConversation.thinkingLevel
                "当前对话深度思考强度：**${cur.label}**（最多 ${cur.maxRounds} 轮核验）。\n可输入 `/thinking off/low/medium/high/xhigh/max` 或直接点上方胶囊按钮切换。"
            } else {
                val parsed = ThinkingLevel.parse(arg)
                if (parsed != null) {
                    repo.setActiveThinkingLevel(parsed)
                    "已将当前对话思考强度切换为：**${parsed.label}**（最多 ${parsed.maxRounds} 轮核验）。\n${parsed.subtitle}"
                } else "未识别的强度 `$arg`，可选：`off / low / medium / high / xhigh / max`。"
            }
            repo.appendChatMsg(AiChatMsg(role = "assistant", text = reply))
            return
        }

        val prompt = text.ifBlank { "请识别并分析这张图片的内容" }
        if (attachedImageBase64 != null) {
            repo.latestAttachedImageB64 = attachedImageBase64
        }
        repo.appendChatMsg(AiChatMsg(role = "user", text = prompt, attachmentNote = if (attachedImageBase64 != null) "已附图片" else null))
        val apiKey = repo.aiApiKey.trim()
        if (apiKey.isEmpty()) {
            repo.appendChatMsg(AiChatMsg(role = "assistant", text = "请先点击右上角「设置 → 墨序 AI 设置」填写你的 API Key（DeepSeek / Gemini / OpenRouter）。"))
            return
        }

        repo.aiRunning = true
        AndroidPixelStudioBus.emit(JSONObject().put("type", "agent_thinking").put("text", "小墨思考中：${prompt.take(28)}"))
        val level = repo.activeConversation.thinkingLevel
        val traces = mutableListOf<AiToolTrace>()
        val reasoningAcc = StringBuilder()

        try {
            val endpoint = if (repo.aiProvider == AiProviderMode.CUSTOM) repo.aiCustomUrl.trim() else repo.aiProvider.endpoint
            val model = repo.aiModel.trim().ifBlank { repo.aiProvider.defaultModel }
            val sysPrompt = buildSystemPrompt(repo, level, prompt)
            val usageBefore = AndroidContextBudget.estimateConversation(sysPrompt.length, repo.activeConversation, model, repo.aiProvider)
            if (usageBefore.ratio >= 0.70f && repo.activeConversation.messages.size >= 8) {
                compactConversation(repo, manual = false)
            }
            val convNow = repo.activeConversation
            val supportsVision = repo.aiProvider == AiProviderMode.GEMINI || (repo.aiProvider == AiProviderMode.CUSTOM && !model.lowercase().contains("deepseek"))
            val startIdx = minOf(convNow.messages.size, maxOf(0, convNow.compactedBeforeCount))
            val history = convNow.messages.drop(startIdx).filter { !it.isTopicDivider }.takeLast(18)
            val messages = JSONArray().apply {
                put(JSONObject().put("role", "system").put("content", sysPrompt))
                if (convNow.compactedSummary.isNotBlank()) {
                    put(JSONObject().put("role", "system").put("content", "【早期对话压缩摘要（已保留关键事实与决定）】\n${convNow.compactedSummary}"))
                }
                history.forEachIndexed { idx, m ->
                    val isLastUser = idx == history.lastIndex && m.role == "user"
                    if (isLastUser && attachedImageBase64 != null) {
                        val info = AndroidImageProcessor.decodeBase64Bytes(attachedImageBase64)?.let { AndroidImageProcessor.inspectBytes(it) }
                        val metaStr = info?.let { "${it.width}×${it.height} ${it.orientation}，约 ${it.sizeKB} KB" } ?: "已缓存在本机"
                        val enriched = "${m.text}\n\n[系统提示：用户随本条消息附带了一张原图（$metaStr），已缓存供工具直接操作。即使当前为纯文本模型，你仍可直接调用 kitchen_upsert_dish(useAttachedPhoto: true) 或 image_attach_to_kitchen 设为小厨房封面图，或调用 image_save_to_wiki 存入本地知识库。]"
                        if (supportsVision) {
                            val parts = JSONArray()
                                .put(JSONObject().put("type", "text").put("text", enriched))
                                .put(JSONObject().put("type", "image_url").put("image_url", JSONObject().put("url", "data:image/jpeg;base64,$attachedImageBase64")))
                            put(JSONObject().put("role", "user").put("content", parts))
                        } else {
                            put(JSONObject().put("role", "user").put("content", enriched))
                        }
                    } else {
                        put(JSONObject().put("role", m.role).put("content", m.text))
                    }
                }
            }

            for (round in 0 until level.maxRounds) {
                repo.aiStatus = if (round == 0) "深度思考中（${level.label}）…" else "核验整理中（第 ${round + 1} 轮）…"
                val replyObj = callModel(endpoint, apiKey, model, repo.aiProvider, level, messages)
                val usageObj = replyObj.optJSONObject("usage")
                val pt = usageObj?.optInt("prompt_tokens", 0) ?: 0
                val ct = usageObj?.optInt("completion_tokens", 0) ?: 0
                if (pt > 0 || ct > 0) withContext(Dispatchers.Main) {
                    if (pt > 0) repo.recordPromptTokens(pt)
                    repo.recordAiTokenUsage(pt, ct)
                }
                val msgObj = replyObj.optJSONArray("choices")?.optJSONObject(0)?.optJSONObject("message")
                    ?: throw IllegalStateException("模型未返回有效内容")

                val rawContent = if (msgObj.isNull("content")) "" else msgObj.optString("content", "")
                val nativeReasoning = if (msgObj.isNull("reasoning_content")) "" else msgObj.optString("reasoning_content", "")
                val (tagReasoning, cleanAnswer) = splitThink(rawContent)
                listOf(nativeReasoning, tagReasoning).filter { it.isNotBlank() }.forEach {
                    if (reasoningAcc.isNotEmpty()) reasoningAcc.append("\n\n")
                    reasoningAcc.append(it.trim())
                }

                val toolCalls = msgObj.optJSONArray("tool_calls")
                if (toolCalls == null || toolCalls.length() == 0) {
                    val finalAns = cleanAnswer.ifBlank { "已完成操作。" }
                    val assistantMsg = AiChatMsg(
                        role = "assistant",
                        text = finalAns,
                        reasoning = if (repo.showThinkingCard) reasoningAcc.toString() else "",
                        traces = traces.toList()
                    )
                    repo.appendChatMsg(assistantMsg)
                    AndroidPixelStudioBus.emit(JSONObject().put("type", "agent_stream").put("text", finalAns.take(8000)).put("done", true))
                    CoroutineScope(Dispatchers.IO).launch {
                        runCatching { extractMemoriesInBackground(repo, prompt, finalAns, assistantMsg.id) }
                    }
                    return
                }

                val assistantTurn = JSONObject().put("role", "assistant").put("tool_calls", toolCalls)
                if (rawContent.isNotBlank()) assistantTurn.put("content", rawContent)
                if (nativeReasoning.isNotBlank()) assistantTurn.put("reasoning_content", nativeReasoning)
                messages.put(assistantTurn)

                for (i in 0 until toolCalls.length()) {
                    val tc = toolCalls.getJSONObject(i)
                    val tcId = tc.optString("id", "call_$i")
                    val fn = tc.getJSONObject("function")
                    val fnName = fn.getString("name")
                    val fnArgs = runCatching { JSONObject(fn.optString("arguments", "{}")) }.getOrDefault(JSONObject())
                    repo.aiStatus = "正在执行：$fnName…"
                    val (ok, outJson) = executeTool(repo, fnName, fnArgs)
                    traces.add(AiToolTrace(fnName, outJson.take(200), ok))
                    messages.put(JSONObject().put("role", "tool").put("tool_call_id", tcId).put("content", outJson))
                }
            }
            repo.appendChatMsg(AiChatMsg(role = "assistant", text = "已达到单轮工具核验上限，请查看执行结果。", reasoning = reasoningAcc.toString(), traces = traces))
        } catch (e: Exception) {
            repo.appendChatMsg(AiChatMsg(role = "assistant", text = "调用模型失败：${e.message}", reasoning = reasoningAcc.toString(), traces = traces))
        } finally {
            repo.aiRunning = false
            repo.aiStatus = ""
            runCatching { refreshAiQuota(repo, silent = true) }
        }
    }

    suspend fun refreshAiQuota(repo: InkordRepository, silent: Boolean = false) {
        val apiKey = repo.aiApiKey.trim()
        val timeLabel = InkFmt.hmString()
        if (apiKey.isBlank()) {
            repo.aiQuotaState = AndroidAiQuotaState(
                hasBalance = false,
                detailLine = "尚未配置 API Key，前往全局设置配置后可实时查看额度",
                updatedAtLabel = timeLabel
            )
            return
        }
        if (repo.aiQuotaLoading) return
        repo.aiQuotaLoading = true
        try {
            val endpointStr = if (repo.aiProvider == AiProviderMode.CUSTOM) repo.aiCustomUrl.trim() else repo.aiProvider.endpoint
            val parsedUrl = runCatching { URL(endpointStr) }.getOrNull()
            val host = parsedUrl?.host?.lowercase() ?: ""
            val auth = mapOf("Authorization" to "Bearer $apiKey")

            fun parseDeepSeek(j: JSONObject?): AndroidAiQuotaState? {
                val arr = j?.optJSONArray("balance_infos") ?: return null
                if (arr.length() == 0) return null
                var chosen = arr.optJSONObject(0) ?: return null
                for (i in 0 until arr.length()) {
                    val item = arr.optJSONObject(i) ?: continue
                    if (item.optString("currency", "").equals("CNY", ignoreCase = true)) {
                        chosen = item
                        break
                    }
                }
                val cur = chosen.optString("currency", "CNY").uppercase()
                val sym = if (cur == "USD") "$" else "¥"
                val total = chosen.optString("total_balance", "0").toDoubleOrNull() ?: 0.0
                val topped = chosen.optString("topped_up_balance", "0").toDoubleOrNull() ?: 0.0
                val granted = chosen.optString("granted_balance", "0").toDoubleOrNull() ?: 0.0
                return AndroidAiQuotaState(
                    hasBalance = true,
                    currencySymbol = sym,
                    remainingAmount = total,
                    detailLine = "总余额 $sym%.2f（充值 $sym%.2f · 赠送 $sym%.2f）".format(total, topped, granted),
                    updatedAtLabel = timeLabel
                )
            }

            fun parseOpenRouter(j: JSONObject?): AndroidAiQuotaState? {
                val d = j?.optJSONObject("data") ?: return null
                if (d.has("total_credits")) {
                    val total = d.optDouble("total_credits", 0.0)
                    val used = d.optDouble("total_usage", 0.0)
                    val rem = maxOf(0.0, total - used)
                    return AndroidAiQuotaState(
                        hasBalance = true,
                        currencySymbol = "$",
                        remainingAmount = rem,
                        detailLine = "剩余 $%.2f（总额 $%.2f · 已用 $%.2f）".format(rem, total, used),
                        updatedAtLabel = timeLabel
                    )
                }
                if (d.has("limit_remaining") && !d.isNull("limit_remaining")) {
                    val rem = d.optDouble("limit_remaining", 0.0)
                    val used = d.optDouble("usage", 0.0)
                    val lim = if (d.has("limit") && !d.isNull("limit")) d.optDouble("limit", rem + used) else rem + used
                    return AndroidAiQuotaState(
                        hasBalance = true,
                        currencySymbol = "$",
                        remainingAmount = rem,
                        detailLine = "Key 剩余 $%.2f（限额 $%.2f · 已用 $%.2f）".format(rem, lim, used),
                        updatedAtLabel = timeLabel
                    )
                }
                return null
            }

            // 1. DeepSeek /user/balance
            if (repo.aiProvider == AiProviderMode.DEEPSEEK || host.contains("deepseek.com")) {
                val r = runCatching { InkordNetwork.request("https://api.deepseek.com/user/balance", "GET", auth, timeoutMs = 10000) }.getOrNull()
                if (r != null && r.code in 200..299) {
                    parseDeepSeek(r.json())?.let { repo.aiQuotaState = it; return }
                }
            }

            // 2. OpenRouter /api/v1/credits -> /api/v1/auth/key
            if (host.contains("openrouter.ai")) {
                for (u in listOf("https://openrouter.ai/api/v1/credits", "https://openrouter.ai/api/v1/auth/key")) {
                    val r = runCatching { InkordNetwork.request(u, "GET", auth, timeoutMs = 10000) }.getOrNull()
                    if (r != null && r.code in 200..299) {
                        parseOpenRouter(r.json())?.let { repo.aiQuotaState = it; return }
                    }
                }
            }

            // 3. Custom relay (DeepSeek-style or OneAPI/NewAPI billing)
            if (repo.aiProvider == AiProviderMode.CUSTOM && parsedUrl != null) {
                val portPart = if (parsedUrl.port > 0) ":${parsedUrl.port}" else ""
                val origin = "${parsedUrl.protocol}://${parsedUrl.host}$portPart"
                val dsRelay = runCatching { InkordNetwork.request("$origin/user/balance", "GET", auth, timeoutMs = 10000) }.getOrNull()
                if (dsRelay != null && dsRelay.code in 200..299) {
                    parseDeepSeek(dsRelay.json())?.let { repo.aiQuotaState = it; return }
                }
                val subRes = runCatching { InkordNetwork.request("$origin/v1/dashboard/billing/subscription", "GET", auth, timeoutMs = 10000) }.getOrNull()
                if (subRes != null && subRes.code in 200..299) {
                    val subJson = subRes.json()
                    val hardLimit = subJson?.optDouble("hard_limit_usd", 0.0)?.takeIf { it > 0 }
                        ?: subJson?.optDouble("system_hard_limit_usd", 0.0)?.takeIf { it > 0 }
                    if (hardLimit != null) {
                        val today = InkFmt.todayString()
                        val monthStart = today.take(8) + "01"
                        val usageRes = runCatching { InkordNetwork.request("$origin/v1/dashboard/billing/usage?start_date=$monthStart&end_date=$today", "GET", auth, timeoutMs = 10000) }.getOrNull()
                        val usedUsd = if (usageRes != null && usageRes.code in 200..299) {
                            (usageRes.json()?.optDouble("total_usage", 0.0) ?: 0.0) / 100.0
                        } else 0.0
                        val rem = maxOf(0.0, hardLimit - usedUsd)
                        repo.aiQuotaState = AndroidAiQuotaState(
                            hasBalance = true,
                            currencySymbol = "$",
                            remainingAmount = rem,
                            detailLine = "剩余 $%.2f（总额 $%.2f · 已用 $%.2f）".format(rem, hardLimit, usedUsd),
                            updatedAtLabel = timeLabel
                        )
                        return
                    }
                }
            }

            // 4. Graceful fallback for Gemini / providers without balance endpoint
            repo.aiQuotaState = AndroidAiQuotaState(
                hasBalance = false,
                detailLine = "该供应商接口不提供余额查询，已实时统计今日 Token 消耗",
                updatedAtLabel = timeLabel
            )
            if (!silent) repo.showToast("已刷新额度（当前接口按今日 Token 用量统计）")
        } finally {
            repo.aiQuotaLoading = false
        }
    }

    private suspend fun callModel(
        endpoint: String, apiKey: String, model: String, provider: AiProviderMode,
        level: ThinkingLevel, messages: JSONArray, forceOmitThinking: Boolean = false
    ): JSONObject {
        val cacheKey = "${endpoint.lowercase()}::${model.lowercase()}"
        val omitThinking = forceOmitThinking || rejectedEndpoints.contains(cacheKey)
        val payload = JSONObject().apply {
            put("model", model); put("messages", messages)
            put("tools", buildToolsSchema()); put("tool_choice", "auto")
            val isReasoner = model.lowercase().contains("reasoner") || model.lowercase().contains("-r1")
            if (!isReasoner && !(provider == AiProviderMode.DEEPSEEK && level != ThinkingLevel.OFF)) {
                put("temperature", if (level.ordinal >= ThinkingLevel.HIGH.ordinal) 0.2 else 0.3)
            }
            if (!omitThinking && level != ThinkingLevel.OFF) {
                when (provider) {
                    AiProviderMode.DEEPSEEK -> if (!isReasoner) put("thinking", JSONObject().put("type", "enabled"))
                    AiProviderMode.GEMINI -> put("reasoning_effort", if (level.ordinal >= ThinkingLevel.HIGH.ordinal) "high" else level.wireKey)
                    AiProviderMode.CUSTOM -> {
                        val eff = if (level.ordinal >= ThinkingLevel.HIGH.ordinal && !model.contains("opus") && !model.contains("gpt-5")) "high" else level.wireKey
                        if (endpoint.lowercase().contains("openrouter.ai")) {
                            put("reasoning", JSONObject().put("effort", eff)); put("include_reasoning", true)
                        } else put("reasoning_effort", eff)
                    }
                }
            }
        }
        val res = InkordNetwork.request(endpoint, "POST", mapOf("Authorization" to "Bearer $apiKey"), payload.toString(), 90000)
        if (res.code == 200) return res.json() ?: throw IllegalStateException("响应 JSON 无法解析")
        val errMsg = res.json()?.optJSONObject("error")?.optString("message") ?: res.body.take(240)
        if (!omitThinking && (res.code == 400 || res.code == 422) &&
            (errMsg.lowercase().contains("thinking") || errMsg.lowercase().contains("reasoning") || errMsg.lowercase().contains("effort"))) {
            rejectedEndpoints.add(cacheKey)
            return callModel(endpoint, apiKey, model, provider, level, messages, true)
        }
        throw IllegalStateException("HTTP ${res.code}: $errMsg")
    }

    private suspend fun executeTool(repo: InkordRepository, name: String, args: JSONObject): Pair<Boolean, String> {
        AndroidPixelStudioBus.emit(JSONObject()
            .put("type", "agent_tool")
            .put("zone", AndroidPixelStudioBus.zoneForTool(name))
            .put("label", AndroidPixelStudioBus.toolLabel(name)))
        if (name == "web_search") {
            val q = args.optString("query", "").trim()
            if (q.isEmpty()) return false to """{"error":"搜索词不能为空"}"""
            val limit = args.optInt("limit", 5).coerceIn(1, 8)
            val enc = URLEncoder.encode(q, "UTF-8")
            for (url in listOf("https://cn.bing.com/search?q=$enc&format=rss&setlang=zh-Hans", "https://www.bing.com/search?q=$enc&format=rss")) {
                val r = runCatching { InkordNetwork.request(url, "GET", mapOf("User-Agent" to "Mozilla/5.0"), timeoutMs = 12000) }.getOrNull()
                if (r != null && r.code == 200) {
                    val items = parseBingRss(r.body, limit)
                    if (items.length() > 0) return true to JSONObject().put("query", q).put("results", items).toString()
                }
            }
            return false to """{"error":"联网搜索暂未返回结果"}"""
        }
        if (name == "web_fetch") {
            val url = args.optString("url", "").trim()
            if (!url.startsWith("http")) return false to """{"error":"无效网址"}"""
            val r = runCatching { InkordNetwork.request(url, "GET", mapOf("User-Agent" to "Mozilla/5.0"), timeoutMs = 15000) }.getOrNull()
                ?: return false to """{"error":"网页抓取失败"}"""
            val clean = r.body
                .replace(Regex("""<script[\s\S]*?</script>""", RegexOption.IGNORE_CASE), " ")
                .replace(Regex("""<style[\s\S]*?</style>""", RegexOption.IGNORE_CASE), " ")
                .replace(Regex("""<[^>]+>"""), " ")
                .replace(Regex("""\s+"""), " ").trim().take(7000)
            return true to JSONObject().put("url", url).put("content", clean).toString()
        }

        val res = withContext(Dispatchers.Main) {
            when (name) {
                "navigate_app" -> {
                    val target = args.optString("target")
                    val valid = when (target) {
                        "today" -> { repo.openStudioPanel(InkTab.TODAY, "overview"); true }
                        "reminders" -> { repo.openStudioPanel(InkTab.TODAY, "reminders"); true }
                        "calendar" -> { repo.openStudioPanel(InkTab.TODAY, "calendar"); true }
                        "ledger" -> { repo.openStudioPanel(InkTab.LEDGER); true }
                        "wiki" -> { repo.openStudioPanel(InkTab.WIKI); true }
                        "kitchen" -> { repo.openStudioPanel(InkTab.KITCHEN); true }
                        "ai" -> { repo.openStudioPanel(InkTab.AI); true }
                        "account", "login" -> { repo.showAccountCenter = true; true }
                        "settings" -> { repo.showGlobalSettings = true; true }
                        else -> false
                    }
                    valid to (if (valid) JSONObject().put("ok", true).put("navigatedTo", target) else JSONObject().put("error", "未知工作室区域")).toString()
                }
                "get_today_overview" -> {
                    val month = repo.selectedMonth
                    val monthExp = repo.entries.filter { it.kind == "expense" && it.day.startsWith("$month-") }.sumOf { it.amountCents }
                    val netAssets = repo.accounts.filter { !it.excludeAssets }.sumOf { it.balanceCents }
                    true to JSONObject().apply {
                        put("today", InkFmt.todayString())
                        put("openTodos", repo.planner.count { it.kind == "todo" && !it.done })
                        put("openReminders", repo.reminders.count { !it.done })
                        put("monthExpenseYuan", InkFmt.yuan(monthExp))
                        put("netAssetsYuan", InkFmt.yuan(netAssets))
                        put("wikiCount", repo.wikiDocs.size)
                        put("kitchenDishes", repo.kitchenDishes.size)
                    }.toString()
                }
                "ledger_query" -> {
                    val month = args.optString("month", "").takeIf { it.length == 7 } ?: repo.selectedMonth
                    val kw = args.optString("keyword", "").lowercase()
                    val rows = repo.entries.filter { it.day.startsWith("$month-") && (kw.isEmpty() || "${it.categoryName} ${it.subcategoryName} ${it.note}".lowercase().contains(kw)) }
                    true to JSONObject().apply {
                        put("month", month)
                        put("expenseYuan", InkFmt.yuan(rows.filter { it.kind == "expense" }.sumOf { it.amountCents }))
                        put("incomeYuan", InkFmt.yuan(rows.filter { it.kind == "income" }.sumOf { it.amountCents }))
                        put("entries", JSONArray().apply { rows.take(15).forEach { put(it.toJson()) } })
                    }.toString()
                }
                "ledger_add" -> {
                    val kind = args.optString("kind", "expense")
                    val amt = args.optDouble("amount", 0.0)
                    val cat = args.optString("category", "其他")
                    val acctName = args.optString("account", "")
                    val acctId = repo.accounts.firstOrNull { it.name == acctName || it.id == acctName }?.id ?: "wechat"
                    val saved = repo.addLedgerEntry(kind, amt, cat, "", acctId, "", InkFmt.todayString(), args.optString("note", ""))
                    if (saved != null) true to JSONObject().put("ok", true).put("id", saved.id).toString() else false to """{"error":"金额无效"}"""
                }
                "ledger_delete" -> {
                    repo.deleteLedgerEntry(args.optString("id"))
                    true to """{"ok":true}"""
                }
                "wiki_list" -> {
                    val folder = args.optString("folder", "").trim()
                    val list = if (folder.isEmpty()) repo.wikiDocs else repo.wikiDocs.filter { it.folder == folder }
                    val arr = JSONArray().apply { list.take(30).forEach { put(JSONObject().put("id", it.id).put("title", it.title).put("folder", it.folder).put("format", it.format)) } }
                    true to JSONObject().put("count", arr.length()).put("items", arr).toString()
                }
                "wiki_search" -> {
                    val q = args.optString("q", "").trim().lowercase().replace("_", " ").replace("-", " ")
                    val folder = args.optString("folder", "").trim()
                    val terms = q.split(Regex("\\s+")).filter { it.isNotBlank() }
                    val hits = repo.wikiDocs.filter { d ->
                        (folder.isEmpty() || d.folder.equals(folder, true)) &&
                            terms.all { "${d.title} ${d.folder} ${d.tags.joinToString(" ")} ${d.content}".lowercase().replace("_", " ").replace("-", " ").contains(it) }
                    }.take(12)
                    val arr = JSONArray().apply { hits.forEach { d -> put(JSONObject().put("id", d.id).put("title", d.title).put("folder", d.folder).put("snippet", d.content.take(200))) } }
                    true to JSONObject().put("count", hits.size).put("hits", arr).toString()
                }
                "wiki_read" -> {
                    val key = args.optString("id", "").trim()
                    val doc = repo.wikiDocs.firstOrNull { it.id == key || it.title.equals(key, true) || it.title.contains(key, true) }
                    if (doc != null) true to JSONObject().put("id", doc.id).put("title", doc.title).put("content", doc.content.take(10000)).toString()
                    else false to """{"error":"未找到对应文档"}"""
                }
                "wiki_write" -> {
                    val doc = repo.upsertWiki(null, args.optString("title"), args.optString("folder", "日常"), emptyList(), args.optString("content"))
                    true to JSONObject().put("ok", true).put("id", doc.id).toString()
                }
                "wiki_update_meta" -> {
                    val key = args.optString("id", "").trim()
                    val doc = repo.wikiDocs.firstOrNull { it.id == key || it.title.equals(key, true) } ?: return@withContext false to """{"error":"未找到文档"}"""
                    val nextFolder = args.optString("folder", "").ifBlank { doc.folder }
                    val append = args.optString("appendNote", "").trim()
                    val nextContent = if (append.isNotEmpty()) "${doc.content}\n\n---\n### AI 批注 (${InkFmt.todayString()})\n$append" else doc.content
                    repo.upsertWiki(doc.id, doc.title, nextFolder, doc.tags, nextContent, doc.format)
                    true to """{"ok":true}"""
                }
                "reminder_send_family" -> {
                    if (!repo.isLoggedIn || repo.activeFamily == null) false to """{"error":"请先登录并加入家庭"}"""
                    else {
                        val title=args.optString("title").trim()
                        if(title.isEmpty() || title.length>160) false to """{"error":"提醒标题为空或过长"}"""
                        else {
                            repo.familyReminderDraft=DirectFamilyReminderDraft(args.optString("recipient"),title,args.optString("note"),args.optString("dueDate"),args.optString("dueTime"))
                            repo.showFamilyReminderCenter=true
                            true to """{"status":"draft","message":"已打开家庭提醒确认页，尚未发送，请用户核对并点击发送"}"""
                        }
                    }
                }
                "reminder_family_status" -> {
                    InkordHubApi.loadDirectFamilyReminders(repo)
                    if(repo.directFamilyReminderError.isNotBlank()) false to JSONObject().put("error",repo.directFamilyReminderError).toString()
                    else {
                        val rows=JSONArray().apply{repo.visibleDirectFamilyReminders.take(60).forEach { r -> put(JSONObject().put("title",r.title).put("sender",r.senderName).put("recipient",r.recipientName).put("dueDate",r.dueDate).put("dueTime",r.dueTime).put("done",r.done)) }}
                        true to JSONObject().put("items",rows).put("hasMore",repo.directFamilyReminderHasMore).toString()
                    }
                }
                "reminder_add" -> {
                    val rep = args.optInt("repeatEveryDays", 0)
                    val tm = args.optString("dueTime", "")
                    repo.addReminder(args.optString("title"), args.optString("listName", "提醒事项"), args.optString("dueDate", ""), rep, tm)
                    true to JSONObject().put("ok", true).put("dueTime", tm).put("repeatEveryDays", rep).toString()
                }
                "calendar_list_marks" -> {
                    val monthFilter = args.optString("month", "").trim()
                    val kindFilter = args.optString("kind", "").trim().lowercase()
                    val matched = repo.calendarMarks.filter { m ->
                        (monthFilter.isEmpty() || m.date.startsWith(monthFilter)) &&
                            (kindFilter.isEmpty() || m.kind == kindFilter)
                    }
                    val arr = JSONArray().apply {
                        matched.take(120).forEach { m -> put(m.toJson()) }
                    }
                    true to JSONObject().put("count", arr.length()).put("items", arr).toString()
                }
                "calendar_import_batch" -> {
                    val src = args.optString("source", "").trim().ifEmpty { "AI 导入行事历" }
                    val replaceSrc = args.optBoolean("replaceSource", false)
                    val parsed = mutableListOf<CalendarMark>()
                    val rawText = args.optString("rawText", "").trim()
                    if (rawText.isNotEmpty()) {
                        parsed.addAll(AndroidCalendarScheduleImporter.parse(rawText, defaultSource = src))
                    }
                    args.optJSONArray("events")?.let { evArr ->
                        for (i in 0 until evArr.length()) {
                            val o = evArr.optJSONObject(i) ?: continue
                            AndroidCalendarScheduleImporter.makeMark(
                                rawDate = o.optString("date", o.optString("day", "")),
                                rawTitle = o.optString("title", o.optString("name", "")),
                                rawKind = o.optString("kind", ""),
                                rawBadge = o.optString("badge", ""),
                                rawNote = o.optString("note", ""),
                                rawSource = src
                            )?.let { parsed.add(it) }
                        }
                    }
                    if (parsed.isEmpty()) {
                        false to """{"error":"未能解析出有效的日历行程"}"""
                    } else {
                        val (added, updated, total) = repo.importCalendarMarks(parsed, replaceSource = if (replaceSrc) src else null)
                        true to JSONObject().put("ok", true).put("source", src).put("added", added).put("updated", updated).put("totalMarks", total).toString()
                    }
                }
                "planner_add" -> {
                    val tm = args.optString("time", "")
                    repo.addReminder(args.optString("title"), "提醒事项", InkFmt.todayString(), 0, tm)
                    true to JSONObject().put("ok", true).put("mergedInto", "reminders").toString()
                }
                "kitchen_list" -> {
                    val catFilter = args.optString("category", "").trim()
                    val kw = args.optString("keyword", "").trim().lowercase()
                    val matched = repo.kitchenDishes.filter { d ->
                        (catFilter.isEmpty() || catFilter == "全部" || d.category == catFilter) &&
                            (kw.isEmpty() || "${d.name} ${d.category} ${d.ingredients} ${d.notes}".lowercase().contains(kw))
                    }
                    val arr = JSONArray().apply {
                        matched.take(40).forEach { d ->
                            put(JSONObject().apply {
                                put("id", d.id); put("name", d.name); put("category", d.category)
                                put("ingredients", d.ingredients); put("recipe", d.notes.take(1200))
                                put("favorite", d.favorite); put("hasPhoto", (d.imageBase64?.length ?: 0) > 100)
                            })
                        }
                    }
                    val ords = JSONArray().apply {
                        repo.kitchenOrders.filter { it.day == InkFmt.todayString() }.take(6).forEach { o ->
                            put(JSONObject().put("meal", o.meal).put("status", o.statusEnum.label).put("items", o.items.joinToString("、") { it.name }))
                        }
                    }
                    val wishes = JSONArray().apply { repo.kitchenWishes.filter { !it.done }.take(10).forEach { put(it.title) } }
                    true to JSONObject().put("totalDishes", repo.kitchenDishes.size).put("dishes", arr).put("todayOrders", ords).put("openWishes", wishes).toString()
                }
                "kitchen_upsert_dish" -> {
                    val rawName = args.optString("name", "").trim()
                    if (rawName.isEmpty()) return@withContext false to """{"error":"菜名不能为空"}"""
                    val reqId = args.optString("id", "").trim()
                    val existing = (if (reqId.isNotEmpty()) repo.kitchenDishes.firstOrNull { it.id == reqId } else null)
                        ?: repo.kitchenDishes.firstOrNull { it.name.equals(rawName, ignoreCase = true) }
                    val cat = args.optString("category", "").trim().ifBlank { existing?.category ?: "家常菜" }
                    val ing = args.optString("ingredients", "").trim().ifBlank { existing?.ingredients ?: "" }
                    val rec = args.optString("recipe", "").trim().ifBlank { args.optString("notes", "").trim() }.ifBlank { existing?.notes ?: "" }
                    val fav = if (args.has("favorite")) args.optBoolean("favorite", false) else (existing?.favorite ?: false)
                    val useAttached = args.optBoolean("useAttachedPhoto", false)
                    val clearPhoto = args.optBoolean("clearPhoto", false)
                    var finalImg: String? = if (clearPhoto) null else existing?.imageBase64
                    var photoStatus = if (clearPhoto) "cleared" else if (!existing?.imageBase64.isNullOrBlank()) "preserved" else "none"
                    if (!clearPhoto && useAttached) {
                        val rawBytes = repo.latestAttachedImageB64?.let { AndroidImageProcessor.decodeBase64Bytes(it) }
                        if (rawBytes != null) {
                            AndroidImageProcessor.compressForDishCover(rawBytes)?.let {
                                finalImg = it; photoStatus = "attached"
                            }
                        }
                    }
                    repo.upsertDish(existing?.id, rawName, cat, ing, rec, fav, finalImg)
                    if (clearPhoto) {
                        val i = repo.kitchenDishes.indexOfFirst { it.name.equals(rawName, ignoreCase = true) }
                        if (i >= 0) { repo.kitchenDishes[i] = repo.kitchenDishes[i].copy(imageBase64 = null); repo.persist() }
                    }
                    val saved = repo.kitchenDishes.firstOrNull { it.name.equals(rawName, ignoreCase = true) }
                    repo.showToast(if (existing == null) "AI 已新增菜品「$rawName」" else "AI 已更新菜谱「$rawName」")
                    true to JSONObject().apply {
                        put("ok", true)
                        put("action", if (existing == null) "created" else "updated")
                        put("id", saved?.id ?: "")
                        put("name", rawName)
                        put("category", cat)
                        put("ingredients", ing)
                        put("recipeLength", rec.length)
                        put("photoStatus", photoStatus)
                        put("hasPhoto", (finalImg?.length ?: 0) > 100)
                    }.toString()
                }
                "kitchen_delete_dish" -> {
                    val key = args.optString("id", "").trim()
                    val target = repo.kitchenDishes.firstOrNull { it.id == key || it.name.equals(key, ignoreCase = true) }
                        ?: return@withContext false to """{"error":"未在小厨房找到该菜品"}"""
                    repo.deleteDish(target.id)
                    repo.showToast("已删除小厨房菜品「${target.name}」")
                    true to JSONObject().put("ok", true).put("deletedId", target.id).put("name", target.name).put("_syncKitchen", true).toString()
                }
                "kitchen_add_grocery" -> {
                    val splitRx = Regex("[、，,;；\r\n]+")
                    val dishNames = args.optString("dishNames", "").split(splitRx).map { it.trim() }.filter { it.isNotEmpty() }
                    val matched = dishNames.mapNotNull { dn -> repo.kitchenDishes.firstOrNull { it.name.equals(dn, true) || it.name.contains(dn, true) } }
                    val items = AndroidKitchenGroceryBuilder.buildGroceryItems(matched).toMutableList()
                    val seen = items.map { it.lowercase() }.toMutableSet()
                    args.optString("items", "").split(splitRx).map { it.trim() }.filter { it.isNotEmpty() }.forEach {
                        if (seen.add(it.lowercase())) items.add(it)
                    }
                    if (items.isEmpty()) return@withContext false to """{"error":"未找到可加入采购清单的食材"}"""
                    val added = repo.addGroceryItemsToReminders(items, "采购清单")
                    repo.showToast(if (added > 0) "已将 $added 项食材加入「采购清单」" else "所需食材已在「采购清单」中")
                    true to JSONObject().put("ok", true).put("addedCount", added).put("items", JSONArray(items)).toString()
                }
                "image_inspect_attached" -> {
                    val bytes = repo.latestAttachedImageB64?.let { AndroidImageProcessor.decodeBase64Bytes(it) }
                    val info = bytes?.let { AndroidImageProcessor.inspectBytes(it) }
                    if (info != null) {
                        true to JSONObject().put("ok", true).put("width", info.width).put("height", info.height).put("sizeKB", info.sizeKB).put("orientation", info.orientation).toString()
                    } else false to """{"error":"当前对话中没有已附带的图片"}"""
                }
                "image_attach_to_kitchen" -> {
                    val dishKey = args.optString("dishIdOrName", "").trim()
                    val idx = repo.kitchenDishes.indexOfFirst { it.id == dishKey || it.name.equals(dishKey, ignoreCase = true) }
                    if (idx < 0) return@withContext false to """{"error":"未在小厨房找到目标菜品"}"""
                    val target = repo.kitchenDishes[idx]
                    val source = args.optString("source", "attached").trim().lowercase()
                    val cropSquare = args.optBoolean("cropSquare", false)
                    if (source == "clear") {
                        repo.kitchenDishes[idx] = target.copy(imageBase64 = null, updatedAt = System.currentTimeMillis())
                        repo.persist()
                        repo.showToast("已清除「${target.name}」封面图")
                        true to JSONObject().put("ok", true).put("dish", target.name).put("action", "cleared").toString()
                    } else {
                        val bytes: ByteArray? = when (source) {
                            "wiki" -> {
                                val wk = args.optString("wikiId", "").trim()
                                val doc = repo.wikiDocs.firstOrNull { it.id == wk || it.title.equals(wk, true) || it.title.contains(wk, true) }
                                doc?.localFileName?.takeIf { it.isNotBlank() }?.let { runCatching { java.io.File(repo.wikiFilesDir, it).readBytes() }.getOrNull() }
                            }
                            else -> repo.latestAttachedImageB64?.let { AndroidImageProcessor.decodeBase64Bytes(it) }
                        }
                        val b64 = bytes?.let { AndroidImageProcessor.compressForDishCover(it, cropSquare) }
                            ?: return@withContext false to """{"error":"未获取到可用图片，请先在对话中附带图片"}"""
                        repo.upsertDish(target.id, target.name, target.category, target.ingredients, target.notes, target.favorite, b64)
                        repo.showToast("已将图片设为「${target.name}」封面图")
                        true to JSONObject().put("ok", true).put("dishName", target.name).put("source", source).put("croppedSquare", cropSquare).toString()
                    }
                }
                "image_save_to_wiki" -> {
                    val title = args.optString("title", "").trim()
                    if (title.isEmpty()) return@withContext false to """{"error":"请提供图片标题"}"""
                    val folder = args.optString("folder", "图片资料").trim().ifBlank { "图片资料" }
                    val tags = args.optString("tags", "").replace("，", ",").split(",").map { it.trim() }.filter { it.isNotEmpty() }
                    val note = args.optString("note", "")
                    val bytes = repo.latestAttachedImageB64?.let { AndroidImageProcessor.decodeBase64Bytes(it) }
                        ?: return@withContext false to """{"error":"当前对话中没有可保存的图片"}"""
                    val saved = repo.saveImageToWiki(bytes, title, folder, tags, note)
                        ?: return@withContext false to """{"error":"保存图片到知识库失败"}"""
                    repo.showToast("已将图片存入知识库「${saved.title}」")
                    true to JSONObject().put("ok", true).put("id", saved.id).put("title", saved.title).put("folder", saved.folder).toString()
                }
                "memory_save" -> {
                    val saved = repo.upsertMemory(
                        category = args.optString("category", "偏好"),
                        content = args.optString("content", ""),
                        source = "tool",
                        replaces = args.optString("replaces", "").takeIf { it.isNotBlank() }
                    )
                    if (saved != null) {
                        repo.showToast("已记住：${saved.content.take(24)}")
                        true to JSONObject().put("ok", true).put("id", saved.id).put("category", saved.category).toString()
                    } else false to """{"error":"记忆内容不能为空"}"""
                }
                "memory_delete" -> {
                    val n = repo.deleteMemoryMatching(args.optString("keyword", ""))
                    if (n > 0) repo.showToast("已清理 $n 条长期记忆")
                    true to JSONObject().put("ok", true).put("removed", n).toString()
                }
                "memory_recall" -> {
                    val q = args.optString("query", "").trim()
                    val lim = args.optInt("limit", 5).coerceIn(1, 10)
                    val epArr = JSONArray().apply {
                        repo.recallEpisodes(q, lim).forEach { ep ->
                            put(JSONObject().put("day", ep.day).put("topic", ep.topic).put("summary", ep.summary)
                                .put("decisions", JSONArray(ep.decisions)).put("openTodos", JSONArray(ep.openTodos)))
                        }
                    }
                    val memArr = JSONArray().apply {
                        repo.searchMemories(q, lim).forEach { m ->
                            put(JSONObject().put("id", m.id).put("category", m.category).put("content", m.content).put("pinned", m.pinned))
                        }
                    }
                    val toks = AndroidMemoryScorer.tokens(q)
                    val histArr = JSONArray().apply {
                        repo.activeConversation.messages
                            .filter { !it.isTopicDivider && it.text.isNotBlank() }
                            .map { it to AndroidMemoryScorer.score(toks, it.text) }
                            .filter { it.second > 0 }
                            .sortedWith(compareByDescending<Pair<AiChatMsg, Int>> { it.second }.thenByDescending { it.first.createdAt })
                            .take(lim)
                            .forEach { (m, _) ->
                                put(JSONObject().put("day", InkFmt.todayString(java.util.Date(m.createdAt))).put("role", m.role).put("snippet", m.text.take(260)))
                            }
                    }
                    true to JSONObject().put("ok", true).put("query", q).put("episodes", epArr).put("memories", memArr).put("historySnippets", histArr).toString()
                }
                "skill_list" -> {
                    val arr = JSONArray()
                    AndroidSkillStore.skills.forEach { s ->
                        arr.put(JSONObject().put("id", s.id).put("name", s.name).put("description", s.description).put("triggers", JSONArray(s.triggers)).put("enabled", s.enabled))
                    }
                    true to JSONObject().put("count", arr.length()).put("skills", arr).toString()
                }
                "skill_read" -> {
                    val q = args.optString("nameOrId", "").trim().lowercase()
                    val sk = AndroidSkillStore.skills.firstOrNull { it.id.lowercase() == q || it.name.lowercase().contains(q) }
                    if (sk == null) false to """{"error":"未找到对应技能"}"""
                    else true to JSONObject().put("id", sk.id).put("name", sk.name).put("enabled", sk.enabled).put("markdown", sk.toSkillMarkdown()).toString()
                }
                "skill_save" -> {
                    val name = args.optString("name", "").trim()
                    val body = args.optString("body", "").trim()
                    if (name.isEmpty() || body.isEmpty()) false to """{"error":"技能名称与正文不能为空"}"""
                    else {
                        val trigs = args.optString("triggers", "").replace("，", ",").split(",").map { it.trim() }.filter { it.isNotEmpty() }
                        val saved = AndroidSkillStore.upsert(name = name, description = args.optString("description", ""), triggers = trigs, body = body, enabled = args.optBoolean("enabled", true))
                        repo.showToast("AI 已保存技能「${saved.name}」")
                        true to JSONObject().put("ok", true).put("id", saved.id).put("name", saved.name).toString()
                    }
                }
                "skill_toggle" -> {
                    val q = args.optString("nameOrId", "").trim().lowercase()
                    val en = args.optBoolean("enabled", true)
                    val sk = AndroidSkillStore.skills.firstOrNull { it.id.lowercase() == q || it.name.lowercase().contains(q) }
                    if (sk == null) false to """{"error":"未找到对应技能"}"""
                    else { AndroidSkillStore.toggle(sk.id, en); true to JSONObject().put("ok", true).put("name", sk.name).put("enabled", en).toString() }
                }
                "browser_visit" -> {
                    AndroidHeadlessBrowser.visitAndExtract(
                        repo.appContext,
                        args.optString("url", "").trim(),
                        args.optDouble("waitSeconds", 1.5),
                        args.optString("evalJS", "")
                    )
                }
                "clipboard_read" -> true to AndroidDeviceBridge.readClipboard(repo.appContext)
                "clipboard_write" -> {
                    repo.showToast("AI 已复制到剪贴板")
                    true to AndroidDeviceBridge.writeClipboard(repo.appContext, args.optString("text", ""))
                }
                "shortcut_run" -> AndroidDeviceBridge.launchUrlOrShortcut(repo.appContext, args.optString("url", args.optString("name", "")))
                "device_status" -> true to AndroidDeviceBridge.deviceStatus(repo.appContext)
                else -> {
                    if (name.startsWith("mcp__")) AndroidMCPClientManager.callQualifiedTool(name, args)
                    else false to """{"error":"未知工具"}"""
                }
            }
        }
        if (res.first && (name == "kitchen_upsert_dish" || name == "kitchen_delete_dish" || name == "image_attach_to_kitchen") &&
            repo.isLoggedIn && repo.activeFamily != null && repo.familyKitchenSync) {
            runCatching { InkordHubApi.syncFamilyAll(repo) }
        }
        return res
    }

    private fun parseBingRss(xml: String, limit: Int): JSONArray {
        val arr = JSONArray()
        val itemRx = Regex("""<item>([\s\S]*?)</item>""")
        fun tag(name: String, block: String) = Regex("""<$name>([\s\S]*?)</$name>""").find(block)?.groupValues?.get(1)
            ?.replace("<![CDATA[", "")?.replace("]]>", "")?.replace(Regex("<[^>]+>"), "")?.trim() ?: ""
        for (m in itemRx.findAll(xml).take(limit)) {
            val t = tag("title", m.groupValues[1])
            if (t.isNotEmpty()) arr.put(JSONObject().put("title", t).put("url", tag("link", m.groupValues[1])).put("snippet", tag("description", m.groupValues[1]).take(220)))
        }
        return arr
    }

    private fun buildSystemPrompt(repo: InkordRepository, level: ThinkingLevel, query: String = ""): String {
        val rigor = when (level) {
            ThinkingLevel.OFF -> "保持回复简洁直接。"
            ThinkingLevel.LOW -> "回复前快速核对本地工具数据。"
            ThinkingLevel.MEDIUM -> "查资料时注意扩展同义词与缩写，核对原文再给结论。"
            ThinkingLevel.HIGH, ThinkingLevel.XHIGH, ThinkingLevel.MAX ->
                "处于深度研判模式（${level.label}）：严禁未读到原文定义就靠常识下结论；查文档必须扩展缩写/变体多轮核验，文档原文与常识冲突时一律以文档为准。"
        }
        val extra = repo.customSkillPrompt.trim().let { if (it.isNotEmpty()) "\n【用户自定义技能】\n$it" else "" }
        val skillBlock = AndroidSkillStore.promptInjectionBlock()
        val mcpCount = AndroidMCPClientManager.allEnabledTools().size
        val mcpNote = if (mcpCount > 0) "\n已连接 $mcpCount 个外部 MCP 工具（名称以 mcp__ 开头）可直接调用。" else ""
        val memBlock = repo.memoryPromptBlock(query)
        val epBlock = repo.recentEpisodesPromptBlock(3)
        return "你是「墨序 AI」，当前日期 ${InkFmt.todayString()}。你运行在「单一无限主对话流」与三层记忆系统上：遇到用户提及“之前/上周/以前聊过”的方案或数据，主动调用 memory_recall(query) 回溯历史纪要与消息片段。你可直接联动本机记账、循环提醒（reminder_add 支持 repeatEveryDays 每N天循环）、日历行事历导入与查询（calendar_import_batch 可将公司放假/调班/行程批量导入日历与月历小组件，calendar_list_marks 可查询已导入行事历）、全格式知识库、小厨房（kitchen_list / kitchen_upsert_dish / kitchen_delete_dish / kitchen_add_grocery）、图片操作工具（image_inspect_attached / image_attach_to_kitchen / image_save_to_wiki）、SKILL.md 技能包（skill_list/skill_read/skill_save/skill_toggle）、内置 JS 渲染浏览器（browser_visit）、剪贴板与设备状态（clipboard_read/clipboard_write/device_status/shortcut_run）与联网搜索/网页抓取。$mcpNote 即使当前是纯文本模型，用户附带图片后也可直接传 useAttachedPhoto=true 或调用 image_attach_to_kitchen 设为小厨房封面图，或调用 image_save_to_wiki 存入知识库！\n${AndroidKitchenRecipeTemplate.promptRuleBlock}\n当用户明确表达长期偏好或规则时主动调用 memory_save 记录。$rigor 如当前模型非原生推理流，可在回答前用 <think>...</think> 简述思考步骤。$memBlock$epBlock$skillBlock$extra"
    }

    private fun splitThink(raw: String): Pair<String, String> {
        if (!raw.contains("<think>")) return "" to raw
        val start = raw.indexOf("<think>")
        val end = raw.indexOf("</think>", start + 7)
        return if (end >= 0) {
            raw.substring(start + 7, end).trim() to (raw.substring(0, start) + raw.substring(end + 8)).trim()
        } else {
            raw.substring(start + 7).trim() to raw.substring(0, start).trim()
        }
    }
}
