package com.zhshly01.inkord

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.TimeZone
import java.util.UUID
import kotlin.coroutines.resume

// MARK: - 1. Open Minis Compatible SKILL.md Engine (1:1 with iOS AgentSkillStore)

data class AndroidSkillItem(
    val id: String = "skill_${UUID.randomUUID().toString().take(8)}",
    val name: String,
    val description: String = "",
    val triggers: List<String> = emptyList(),
    val body: String,
    val enabled: Boolean = true,
    val updatedAt: Long = System.currentTimeMillis()
) {
    fun toSkillMarkdown(): String = buildString {
        append("---\n")
        append("name: $name\n")
        append("description: $description\n")
        append("triggers: ${triggers.joinToString(", ")}\n")
        append("enabled: $enabled\n")
        append("---\n\n")
        append(body)
    }

    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id); put("name", name); put("description", description)
        put("triggers", JSONArray(triggers)); put("body", body)
        put("enabled", enabled); put("updatedAt", updatedAt)
    }

    companion object {
        fun fromJson(o: JSONObject): AndroidSkillItem {
            val trigs = mutableListOf<String>()
            o.optJSONArray("triggers")?.let { arr -> for (i in 0 until arr.length()) arr.optString(i).takeIf { it.isNotBlank() }?.let { trigs.add(it) } }
            return AndroidSkillItem(
                id = o.optString("id", "skill_${UUID.randomUUID().toString().take(8)}"),
                name = o.optString("name", "未命名技能"),
                description = o.optString("description", ""),
                triggers = trigs,
                body = o.optString("body", ""),
                enabled = o.optBoolean("enabled", true),
                updatedAt = o.optLong("updatedAt", System.currentTimeMillis())
            )
        }

        fun parseMarkdown(raw: String, fallbackName: String = "自定义技能"): AndroidSkillItem {
            val norm = raw.replace("\r\n", "\n").trim()
            var name = fallbackName
            var desc = ""
            var trigs = emptyList<String>()
            var enabled = true
            var body = norm
            if (norm.startsWith("---\n")) {
                val rest = norm.drop(4)
                val closeIdx = rest.indexOf("\n---")
                if (closeIdx >= 0) {
                    val header = rest.substring(0, closeIdx)
                    body = rest.substring(closeIdx + 4).trim()
                    header.lines().forEach { line ->
                        val c = line.indexOf(':')
                        if (c > 0) {
                            val k = line.substring(0, c).trim().lowercase()
                            val v = line.substring(c + 1).trim()
                            when (k) {
                                "name" -> if (v.isNotEmpty()) name = v
                                "description" -> desc = v
                                "triggers" -> trigs = v.replace("，", ",").split(",").map { it.trim() }.filter { it.isNotEmpty() }
                                "enabled" -> enabled = v.lowercase() != "false" && v != "0"
                            }
                        }
                    }
                }
            }
            return AndroidSkillItem(name = name, description = desc, triggers = trigs, body = body, enabled = enabled)
        }
    }
}

object AndroidSkillStore {
    val skills = mutableStateListOf<AndroidSkillItem>()
    private var file: File? = null

    fun init(context: Context) {
        if (file != null && skills.isNotEmpty()) return
        file = File(context.filesDir, "inkord-agent-skills-v1.json")
        load()
    }

    fun activeSkills(): List<AndroidSkillItem> = skills.filter { it.enabled }

    fun load() {
        val f = file ?: return
        if (f.exists()) {
            runCatching {
                val arr = JSONArray(f.readText(Charsets.UTF_8))
                val loaded = mutableListOf<AndroidSkillItem>()
                for (i in 0 until arr.length()) loaded.add(AndroidSkillItem.fromJson(arr.getJSONObject(i)))
                if (loaded.isNotEmpty()) {
                    skills.clear(); skills.addAll(loaded); return
                }
            }
        }
        skills.clear()
        skills.addAll(starterSkills())
        save()
    }

    fun save() {
        val f = file ?: return
        val arr = JSONArray()
        skills.forEach { arr.put(it.toJson()) }
        runCatching { f.writeText(arr.toString(), Charsets.UTF_8) }
    }

    fun upsert(id: String? = null, name: String, description: String, triggers: List<String>, body: String, enabled: Boolean = true): AndroidSkillItem {
        val cleanName = name.trim().ifBlank { "新技能" }
        val now = System.currentTimeMillis()
        val existingIdx = if (!id.isNullOrBlank()) skills.indexOfFirst { it.id == id } else skills.indexOfFirst { it.name.equals(cleanName, ignoreCase = true) }
        return if (existingIdx >= 0) {
            val cur = skills[existingIdx]
            val updated = cur.copy(name = cleanName, description = description.trim(), triggers = triggers, body = body.trim(), enabled = enabled, updatedAt = now)
            skills[existingIdx] = updated
            save()
            updated
        } else {
            val item = AndroidSkillItem(name = cleanName, description = description.trim(), triggers = triggers, body = body.trim(), enabled = enabled, updatedAt = now)
            skills.add(0, item)
            save()
            item
        }
    }

    fun toggle(id: String, enabled: Boolean? = null) {
        val idx = skills.indexOfFirst { it.id == id }
        if (idx >= 0) {
            skills[idx] = skills[idx].copy(enabled = enabled ?: !skills[idx].enabled, updatedAt = System.currentTimeMillis())
            save()
        }
    }

    fun delete(id: String) {
        skills.removeAll { it.id == id }
        save()
    }

    fun promptInjectionBlock(): String {
        val active = activeSkills()
        if (active.isEmpty()) return ""
        return buildString {
            append("\n【已启用 SKILL.md 技能包（执行相关任务时严格遵循）】")
            active.take(8).forEach { s ->
                val trig = if (s.triggers.isEmpty()) "" else "（触发词：${s.triggers.joinToString("/")}）"
                append("\n- **${s.name}**$trig：${s.description}")
                if (s.body.isNotBlank()) append("\n  执行规则：${s.body.take(900).replace("\n", " ")}")
            }
        }
    }

    private fun starterSkills(): List<AndroidSkillItem> = listOf(
        AndroidSkillItem(
            id = "skill_pdg_review",
            name = "hardware-pdg-review",
            description = "查阅芯片手册、PDG 或原理图规范时的严谨核验 SOP",
            triggers = listOf("PDG", "手册", "datasheet", "原理图", "信号", "引脚"),
            body = "1. 检索信号或寄存器时同时尝试全称、缩写与下划线变体（如 Global Reset / GLB_RST）。2. 必须先定位定义页再下结论。3. 结论附带文档名与页码，常识与文档冲突时以文档原文为准。"
        ),
        AndroidSkillItem(
            id = "skill_finance_audit",
            name = "monthly-finance-audit",
            description = "月度记账复盘、预算预警与消费结构分析 SOP",
            triggers = listOf("复盘", "月报", "花了多少", "消费分析", "预算"),
            body = "1. 先调用 ledger_summary 获取本月收支、预算与分类排行。2. 输出核心结论表与 2 条可执行节流建议。"
        ),
        AndroidSkillItem(
            id = "skill_meal_plan",
            name = "meal-plan-grocery",
            description = "小厨房配餐规划与一键采购清单 SOP",
            triggers = listOf("吃什么", "菜单", "配菜", "买菜", "食谱"),
            body = "1. 先调用 kitchen_list 从现有菜品库优先搭配。2. 新增菜品或改食谱严格套用 5 段式表格模版，确认后调 kitchen_add_grocery 生成采购提醒。"
        )
    )
}

// MARK: - 2. Multi-Model BYOM Profiles (1:1 with iOS AgentModelProfileStore)

data class AndroidModelProfile(
    val id: String = "prof_${UUID.randomUUID().toString().take(8)}",
    val name: String,
    val provider: AiProviderMode,
    val model: String,
    val customUrl: String = "",
    val apiKey: String = "",
    val isFamilyShared: Boolean = false
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id); put("name", name); put("provider", provider.id)
        put("model", model); put("customUrl", customUrl); put("apiKey", apiKey)
        put("isFamilyShared", isFamilyShared)
    }

    companion object {
        fun fromJson(o: JSONObject): AndroidModelProfile = AndroidModelProfile(
            id = o.optString("id", "prof_${UUID.randomUUID().toString().take(8)}"),
            name = o.optString("name", "模型档案"),
            provider = AiProviderMode.fromId(o.optString("provider", "deepseek_direct")),
            model = o.optString("model", "deepseek-chat"),
            customUrl = o.optString("customUrl", ""),
            apiKey = o.optString("apiKey", ""),
            isFamilyShared = o.optBoolean("isFamilyShared", false)
        )
    }
}

object AndroidModelProfileStore {
    const val FAMILY_PROFILE_ID = "__family_shared__"
    val profiles = mutableStateListOf<AndroidModelProfile>()
    var activeProfileId by mutableStateOf("")
    private var file: File? = null

    fun init(context: Context) {
        if (file != null) return
        file = File(context.filesDir, "inkord-agent-profiles-v1.json")
        activeProfileId = context.getSharedPreferences("inkord_v5_prefs", Context.MODE_PRIVATE).getString("active_model_profile", "") ?: ""
        runCatching {
            if (file!!.exists()) {
                val arr = JSONArray(file!!.readText(Charsets.UTF_8))
                profiles.clear()
                for (i in 0 until arr.length()) profiles.add(AndroidModelProfile.fromJson(arr.getJSONObject(i)))
            }
        }
    }

    private fun save(context: Context) {
        context.getSharedPreferences("inkord_v5_prefs", Context.MODE_PRIVATE).edit().putString("active_model_profile", activeProfileId).apply()
        val f = file ?: return
        val arr = JSONArray()
        profiles.forEach { arr.put(it.toJson()) }
        runCatching { f.writeText(arr.toString(), Charsets.UTF_8) }
    }

    fun upsert(context: Context, profile: AndroidModelProfile) {
        val idx = profiles.indexOfFirst { it.id == profile.id }
        if (idx >= 0) profiles[idx] = profile else profiles.add(profile)
        save(context)
    }

    fun remove(context: Context, id: String) {
        profiles.removeAll { it.id == id }
        if (activeProfileId == id) activeProfileId = ""
        save(context)
    }

    fun applyProfile(profile: AndroidModelProfile, repo: InkordRepository) {
        repo.aiProvider = profile.provider
        repo.aiModel = profile.model.ifBlank { profile.provider.defaultModel }
        if (profile.customUrl.isNotBlank()) repo.aiCustomUrl = profile.customUrl
        if (profile.apiKey.isNotBlank()) repo.aiApiKey = profile.apiKey
        repo.saveAiPrefs()
        activeProfileId = profile.id
        save(repo.appContext)
    }

    fun syncFamilyProfile(
        repo: InkordRepository,
        providerId: String,
        baseUrl: String,
        model: String,
        apiKey: String,
        updatedBy: String,
        autoApplyIfEmpty: Boolean
    ) {
        val pMode = AiProviderMode.fromId(providerId)
        val prof = AndroidModelProfile(
            id = FAMILY_PROFILE_ID,
            name = if (updatedBy.isBlank()) "家庭共享模型" else "家庭共享 · $updatedBy",
            provider = pMode,
            model = model.ifBlank { pMode.defaultModel },
            customUrl = baseUrl.ifBlank { pMode.endpoint },
            apiKey = apiKey,
            isFamilyShared = true
        )
        upsert(repo.appContext, prof)
        if ((autoApplyIfEmpty && repo.aiApiKey.isBlank()) || activeProfileId == FAMILY_PROFILE_ID) {
            applyProfile(prof, repo)
        }
    }

    fun clearFamilyProfile(repo: InkordRepository) {
        val wasUsing = activeProfileId == FAMILY_PROFILE_ID
        remove(repo.appContext, FAMILY_PROFILE_ID)
        if (wasUsing) {
            repo.aiApiKey = ""
            repo.saveAiPrefs()
        }
    }
}

// MARK: - 3. Family Shared AI Config State & Outbound MCP Client (Streamable HTTP JSON-RPC 2.0)

data class FamilyAiConfigState(
    val enabled: Boolean = false,
    val provider: String = "deepseek_direct",
    val baseUrl: String = "",
    val apiKey: String = "",
    val model: String = "",
    val maskedKey: String = "",
    val updatedBy: String = ""
)

data class AndroidMCPTool(
    val serverId: String,
    val serverName: String,
    val name: String,
    val description: String,
    val inputSchemaJson: String
) {
    val qualifiedName: String
        get() {
            val s = serverId.replace(Regex("[^A-Za-z0-9_]"), "_")
            val t = name.replace(Regex("[^A-Za-z0-9_]"), "_")
            return "mcp__${s}__${t}"
        }

    fun toJson(): JSONObject = JSONObject().apply {
        put("serverId", serverId); put("serverName", serverName); put("name", name)
        put("description", description); put("inputSchemaJson", inputSchemaJson)
    }

    companion object {
        fun fromJson(o: JSONObject): AndroidMCPTool = AndroidMCPTool(
            o.optString("serverId"), o.optString("serverName"), o.optString("name"),
            o.optString("description"), o.optString("inputSchemaJson", """{"type":"object","properties":{}}""")
        )
    }
}

data class AndroidMCPServer(
    val id: String = "s${UUID.randomUUID().toString().take(6)}",
    val name: String,
    val url: String,
    val bearerToken: String = "",
    val enabled: Boolean = true,
    val cachedTools: List<AndroidMCPTool> = emptyList(),
    val lastError: String = ""
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id); put("name", name); put("url", url); put("bearerToken", bearerToken)
        put("enabled", enabled); put("lastError", lastError)
        put("cachedTools", JSONArray().apply { cachedTools.forEach { put(it.toJson()) } })
    }

    companion object {
        fun fromJson(o: JSONObject): AndroidMCPServer {
            val tools = mutableListOf<AndroidMCPTool>()
            o.optJSONArray("cachedTools")?.let { arr -> for (i in 0 until arr.length()) tools.add(AndroidMCPTool.fromJson(arr.getJSONObject(i))) }
            return AndroidMCPServer(
                id = o.optString("id", "s${UUID.randomUUID().toString().take(6)}"),
                name = o.optString("name", "MCP 服务"),
                url = o.optString("url", ""),
                bearerToken = o.optString("bearerToken", ""),
                enabled = o.optBoolean("enabled", true),
                cachedTools = tools,
                lastError = o.optString("lastError", "")
            )
        }
    }
}

object AndroidMCPClientManager {
    val servers = mutableStateListOf<AndroidMCPServer>()
    var isRefreshing by mutableStateOf(false)
    private var file: File? = null

    fun init(context: Context) {
        if (file != null) return
        file = File(context.filesDir, "inkord-mcp-servers-v1.json")
        runCatching {
            if (file!!.exists()) {
                val arr = JSONArray(file!!.readText(Charsets.UTF_8))
                servers.clear()
                for (i in 0 until arr.length()) servers.add(AndroidMCPServer.fromJson(arr.getJSONObject(i)))
            }
        }
    }

    private fun save() {
        val f = file ?: return
        val arr = JSONArray()
        servers.forEach { arr.put(it.toJson()) }
        runCatching { f.writeText(arr.toString(), Charsets.UTF_8) }
    }

    fun allEnabledTools(): List<AndroidMCPTool> = servers.filter { it.enabled }.flatMap { it.cachedTools }

    fun upsertServer(name: String, url: String, bearerToken: String): AndroidMCPServer {
        val item = AndroidMCPServer(name = name.trim().ifBlank { "MCP 服务" }, url = url.trim(), bearerToken = bearerToken.trim())
        servers.add(item)
        save()
        return item
    }

    fun toggleServer(id: String, enabled: Boolean) {
        val idx = servers.indexOfFirst { it.id == id }
        if (idx >= 0) { servers[idx] = servers[idx].copy(enabled = enabled); save() }
    }

    fun removeServer(id: String) {
        servers.removeAll { it.id == id }
        save()
    }

    fun importClaudeDesktopJson(raw: String): Int {
        val root = runCatching { JSONObject(raw.trim()) }.getOrNull() ?: return 0
        val map = root.optJSONObject("mcpServers") ?: root
        var count = 0
        val keys = map.keys()
        while (keys.hasNext()) {
            val name = keys.next()
            val cfg = map.optJSONObject(name) ?: continue
            val url = cfg.optString("url", cfg.optString("serverUrl", "")).trim()
            if (!url.startsWith("http://") && !url.startsWith("https://")) continue
            var token = cfg.optString("bearerToken", "")
            if (token.isBlank()) {
                val hdrs = cfg.optJSONObject("headers")
                val auth = hdrs?.optString("Authorization", hdrs.optString("authorization", "")) ?: ""
                if (auth.lowercase().startsWith("bearer ")) token = auth.drop(7).trim()
            }
            upsertServer(name, url, token)
            count++
        }
        return count
    }

    fun appendDynamicToolsTo(arr: JSONArray) {
        allEnabledTools().forEach { t ->
            val schema = runCatching { JSONObject(t.inputSchemaJson) }.getOrElse { JSONObject().put("type", "object").put("properties", JSONObject()) }
            arr.put(JSONObject().put("type", "function").put("function", JSONObject()
                .put("name", t.qualifiedName)
                .put("description", "[MCP:${t.serverName}] ${t.description}")
                .put("parameters", schema)))
        }
    }

    suspend fun refreshServer(id: String) {
        val idx = servers.indexOfFirst { it.id == id }
        if (idx < 0) return
        val srv = servers[idx]
        isRefreshing = true
        try {
            jsonRpc(srv, "initialize", JSONObject()
                .put("protocolVersion", "2025-03-26")
                .put("capabilities", JSONObject())
                .put("clientInfo", JSONObject().put("name", "Inkord-Android").put("version", "5.5.0")))
            val listRes = jsonRpc(srv, "tools/list", JSONObject())
            val toolsArr = listRes.optJSONArray("tools") ?: JSONArray()
            val parsed = mutableListOf<AndroidMCPTool>()
            for (i in 0 until toolsArr.length()) {
                val o = toolsArr.optJSONObject(i) ?: continue
                val tName = o.optString("name", "")
                if (tName.isBlank()) continue
                val schema = o.optJSONObject("inputSchema")?.toString() ?: """{"type":"object","properties":{}}"""
                parsed.add(AndroidMCPTool(srv.id, srv.name, tName, o.optString("description", tName), schema))
            }
            val cur = servers.indexOfFirst { it.id == id }
            if (cur >= 0) { servers[cur] = servers[cur].copy(cachedTools = parsed, lastError = ""); save() }
        } catch (e: Exception) {
            val cur = servers.indexOfFirst { it.id == id }
            if (cur >= 0) { servers[cur] = servers[cur].copy(lastError = e.message ?: "连接失败"); save() }
        } finally {
            isRefreshing = false
        }
    }

    suspend fun callQualifiedTool(qualifiedName: String, args: JSONObject): Pair<Boolean, String> {
        val tool = allEnabledTools().firstOrNull { it.qualifiedName == qualifiedName }
            ?: return false to """{"error":"未找到对应的已启用 MCP 工具"}"""
        val srv = servers.firstOrNull { it.id == tool.serverId && it.enabled }
            ?: return false to """{"error":"MCP 服务器未启用"}"""
        return try {
            val res = jsonRpc(srv, "tools/call", JSONObject().put("name", tool.name).put("arguments", args))
            val isErr = res.optBoolean("isError", false)
            val contentArr = res.optJSONArray("content")
            if (contentArr != null && contentArr.length() > 0) {
                val sb = StringBuilder()
                for (i in 0 until contentArr.length()) {
                    val c = contentArr.optJSONObject(i)
                    val txt = c?.optString("text", "") ?: ""
                    if (txt.isNotEmpty()) sb.append(txt).append("\n")
                }
                val text = sb.toString().trim()
                if (text.isNotEmpty()) return !isErr to text.take(12_000)
            }
            !isErr to res.toString().take(12_000)
        } catch (e: Exception) {
            false to """{"error":"MCP 调用失败：${e.message}"}"""
        }
    }

    private suspend fun jsonRpc(srv: AndroidMCPServer, method: String, params: JSONObject): JSONObject {
        val headers = mutableMapOf("Accept" to "application/json, text/event-stream")
        if (srv.bearerToken.isNotBlank()) headers["Authorization"] = "Bearer ${srv.bearerToken}"
        val body = JSONObject()
            .put("jsonrpc", "2.0")
            .put("id", (1..999_999).random())
            .put("method", method)
            .put("params", params)
            .toString()
        val resp = InkordNetwork.request(srv.url, "POST", headers, body)
        if (resp.code !in 200..299) throw IllegalStateException("HTTP ${resp.code}: ${resp.body.take(140)}")
        val raw = resp.body.trim()
        val jsonStr = if (raw.contains("data:") && !raw.startsWith("{")) {
            raw.lines().lastOrNull { it.trim().startsWith("data:") }?.trim()?.removePrefix("data:")?.trim() ?: "{}"
        } else raw
        val root = JSONObject(jsonStr)
        root.optJSONObject("error")?.let { err -> throw IllegalStateException(err.optString("message", "MCP Error")) }
        return root.optJSONObject("result") ?: JSONObject()
    }
}

// MARK: - 4. Built-in JS-Rendered WebView Browser + Native Android Device Bridges

object AndroidHeadlessBrowser {
    suspend fun visitAndExtract(context: Context, urlString: String, waitSeconds: Double = 1.5, evalJs: String = ""): Pair<Boolean, String> {
        if (!urlString.startsWith("http://") && !urlString.startsWith("https://")) {
            return false to """{"error":"仅支持 http/https 网址"}"""
        }
        return withContext(Dispatchers.Main) {
            try {
                val wv = WebView(context)
                wv.settings.javaScriptEnabled = true
                wv.settings.domStorageEnabled = true
                wv.layout(0, 0, 1080, 1920)
                suspendCancellableCoroutine<Unit> { cont ->
                    wv.webViewClient = object : WebViewClient() {
                        override fun onPageFinished(view: WebView?, url: String?) {
                            if (cont.isActive) cont.resume(Unit)
                        }
                    }
                    wv.loadUrl(urlString)
                }
                delay((waitSeconds.coerceIn(0.3, 5.0) * 1000).toLong())
                suspend fun eval(js: String): String = suspendCancellableCoroutine { c ->
                    wv.evaluateJavascript(js) { value -> if (c.isActive) c.resume(value ?: "") }
                }
                val rawJson = eval(
                    """(function(){
                        var t = document.body ? (document.body.innerText || '') : '';
                        var links = [];
                        var as = document.querySelectorAll('a[href]');
                        for (var i = 0; i < as.length && links.length < 15; i++) {
                          var txt = (as[i].innerText || '').trim().replace(/\s+/g, ' ');
                          var href = as[i].href || '';
                          if (txt.length >= 2 && href.indexOf('http') === 0) links.push(txt.slice(0,40) + ' -> ' + href);
                        }
                        return JSON.stringify({
                          ok: true,
                          url: location.href,
                          title: document.title || '',
                          text: t.replace(/\n{3,}/g, '\n\n').trim().slice(0, 7500),
                          links: links
                        });
                    })()"""
                )
                val decoded = runCatching { JSONObject(JSONObject("{\"v\":$rawJson}").getString("v")) }.getOrNull()
                    ?: JSONObject().put("ok", true).put("url", urlString).put("text", rawJson.take(4000))
                if (evalJs.isNotBlank()) {
                    decoded.put("jsResult", eval(evalJs).take(3000))
                }
                wv.destroy()
                true to decoded.toString()
            } catch (e: Exception) {
                false to JSONObject().put("error", "浏览器加载失败：${e.message}").toString()
            }
        }
    }
}

object AndroidDeviceBridge {
    suspend fun readClipboard(context: Context): String = withContext(Dispatchers.Main) {
        val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
        val txt = cm?.primaryClip?.getItemAt(0)?.coerceToText(context)?.toString() ?: ""
        JSONObject().put("ok", true).put("hasText", txt.isNotEmpty()).put("text", txt.take(6000)).toString()
    }

    suspend fun writeClipboard(context: Context, text: String): String = withContext(Dispatchers.Main) {
        val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
        cm?.setPrimaryClip(ClipData.newPlainText("Inkord AI", text))
        JSONObject().put("ok", true).put("length", text.length).toString()
    }

    fun deviceStatus(context: Context): String {
        val bm = context.getSystemService(Context.BATTERY_SERVICE) as? BatteryManager
        val pct = bm?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY) ?: -1
        val charging = bm?.isCharging ?: false
        return JSONObject()
            .put("ok", true)
            .put("model", "${Build.MANUFACTURER} ${Build.MODEL}")
            .put("system", "Android ${Build.VERSION.RELEASE} (SDK ${Build.VERSION.SDK_INT})")
            .put("batteryPercent", pct)
            .put("batteryState", if (charging) "充电中" else "使用电池")
            .put("localDate", InkFmt.todayString())
            .put("localTime", InkFmt.hmString())
            .put("timeZone", TimeZone.getDefault().id)
            .toString()
    }

    fun launchUrlOrShortcut(context: Context, urlOrName: String): Pair<Boolean, String> {
        val s = urlOrName.trim()
        if (s.isEmpty()) return false to """{"error":"请提供要唤起的链接或 URL Scheme"}"""
        return runCatching {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(s)).apply { flags = Intent.FLAG_ACTIVITY_NEW_TASK }
            context.startActivity(intent)
            true to JSONObject().put("ok", true).put("launched", s).toString()
        }.getOrElse { e -> false to JSONObject().put("error", "无法唤起：${e.message}").toString() }
    }
}
