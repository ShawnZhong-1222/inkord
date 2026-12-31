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

// MARK: - HTTP Helper

object InkordNetwork {
    data class HttpResult(val code: Int, val body: String) {
        fun json(): JSONObject? = runCatching { JSONObject(body) }.getOrNull()
    }

    suspend fun request(
        urlStr: String,
        method: String = "GET",
        headers: Map<String, String> = emptyMap(),
        bodyJson: String? = null,
        timeoutMs: Int = 25000
    ): HttpResult = withContext(Dispatchers.IO) {
        val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
            requestMethod = method
            connectTimeout = timeoutMs
            readTimeout = timeoutMs
            doInput = true
            headers.forEach { (k, v) -> setRequestProperty(k, v) }
            if (bodyJson != null) {
                setRequestProperty("Content-Type", "application/json; charset=utf-8")
                doOutput = true
            }
        }
        try {
            if (bodyJson != null) {
                OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { it.write(bodyJson) }
            }
            val code = conn.responseCode
            val stream = if (code in 200..399) conn.inputStream else conn.errorStream
            val text = if (stream != null) BufferedReader(InputStreamReader(stream, Charsets.UTF_8)).use { it.readText() } else ""
            HttpResult(code, text)
        } finally {
            conn.disconnect()
        }
    }
}

// MARK: - Inkord Hub v5.1 Client (Real-Time Family SSE + Email-Match Password Reset)

object InkordHubApi {
    private var sseJob: Job? = null

    private fun base(repo: InkordRepository): String = repo.hubServerUrl.trim().trimEnd('/')

    private fun authHeaders(repo: InkordRepository): Map<String, String> =
        if (repo.hubToken.isNotBlank()) mapOf("Authorization" to "Bearer ${repo.hubToken}") else emptyMap()

    fun stopRealtime(repo: InkordRepository) {
        sseJob?.cancel()
        sseJob = null
        repo.isRealtimeConnected = false
    }

    fun startRealtime(scope: CoroutineScope, repo: InkordRepository) {
        stopRealtime(repo)
        if (!repo.isLoggedIn) return
        val fam = repo.activeFamily
        val ssePath = if (fam != null) "/api/v5/family/${fam.id}/events" else "/api/v5/workbench/events"

        sseJob = scope.launch(Dispatchers.IO) {
            while (isActive && repo.isLoggedIn) {
                var conn: HttpURLConnection? = null
                try {
                    val url = URL("${base(repo)}$ssePath")
                    conn = (url.openConnection() as HttpURLConnection).apply {
                        requestMethod = "GET"
                        connectTimeout = 15000
                        readTimeout = 65000
                        setRequestProperty("Authorization", "Bearer ${repo.hubToken}")
                        setRequestProperty("Accept", "text/event-stream")
                    }
                    if (conn.responseCode == 200) {
                        withContext(Dispatchers.Main) { repo.isRealtimeConnected = true; loadDirectFamilyReminders(repo) }
                        BufferedReader(InputStreamReader(conn.inputStream, Charsets.UTF_8)).use { reader ->
                            var curEvent = ""
                            while (isActive) {
                                val line = reader.readLine() ?: break
                                val trimmed = line.trim()
                                if (trimmed.startsWith("event:")) {
                                    curEvent = trimmed.removePrefix("event:").trim()
                                } else if (trimmed.startsWith("data:") && curEvent == "family_update") {
                                    val json = runCatching { JSONObject(trimmed.removePrefix("data:").trim()) }.getOrNull()
                                    val kind = json?.optString("type", "") ?: ""
                                    val summary = json?.optString("summary", "家庭数据已实时更新") ?: "家庭数据已实时更新"
                                    withContext(Dispatchers.Main) {
                                        syncFamilyAll(repo)
                                        AndroidPixelStudioBus.emit(JSONObject().put("type", "family_update").put("kind", kind).put("summary", summary))
                                        repo.showToast(summary)
                                    }
                                    curEvent = ""
                                } else if (trimmed.startsWith("data:") && (curEvent == "workbench_presence" || curEvent == "workbench_event" || curEvent == "family_poke")) {
                                    val json = runCatching { JSONObject(trimmed.removePrefix("data:").trim()) }.getOrNull()
                                    if (json != null) {
                                        if (curEvent == "workbench_presence") {
                                            json.put("mode", json.optString("type", ""))
                                        }
                                        json.put("type", curEvent)
                                        withContext(Dispatchers.Main) {
                                            AndroidPixelStudioBus.emit(json)
                                            if (curEvent == "family_poke" && json.optString("fromUserId") != repo.hubUser?.id) {
                                                repo.showToast("${json.optString("fromName", "家人")} ${json.optString("emoji", "👋")}")
                                            }
                                        }
                                    }
                                    curEvent = ""
                                } else if (trimmed.startsWith("data:") && curEvent == "family_reminder") {
                                    withContext(Dispatchers.Main) {
                                        loadDirectFamilyReminders(repo)
                                        repo.showToast("家庭互发提醒已更新")
                                    }
                                    curEvent = ""
                                } else if (trimmed.startsWith("data:") && curEvent == "app_update") {
                                    withContext(Dispatchers.Main) {
                                        repo.promptedUpdateBuildInSession = 0
                                        checkAppUpdate(repo, silent = true, autoPrompt = true)
                                    }
                                    curEvent = ""
                                }
                            }
                        }
                    }
                } catch (_: Exception) {
                } finally {
                    runCatching { conn?.disconnect() }
                    withContext(Dispatchers.Main) { repo.isRealtimeConnected = false }
                }
                if (!isActive) break
                delay(5000)
            }
        }
    }

    // Point-to-point reminders: authenticated explicit sends, no personal vault writes.
    suspend fun loadDirectFamilyReminders(repo: InkordRepository, more: Boolean = false) {
        val fam = repo.activeFamily
        val uid = repo.hubUser?.id
        if (!repo.isLoggedIn || fam == null || uid == null) {
            repo.directFamilyReminderRows.clear(); repo.directFamilyReminderContext = ""; repo.directFamilyReminderHasMore = false
            return
        }
        val key = "$uid:${fam.id}"
        if (repo.directFamilyReminderContext != key) {
            repo.directFamilyReminderRows.clear(); repo.directFamilyReminderContext = key; repo.directFamilyReminderHasMore = false
        }
        val generation = ++repo.directReminderLoadGeneration
        val offset = if (more) repo.directFamilyReminderRows.size else 0
        try {
            val res = InkordNetwork.request("${base(repo)}/api/v5/family/${fam.id}/reminders?limit=100&offset=$offset","GET",authHeaders(repo))
            if (repo.hubUser?.id != uid || repo.activeFamily?.id != fam.id || repo.directReminderLoadGeneration != generation) return
            val data=res.json()
            val arr=data?.optJSONArray("items")
            if (res.code != 200 || data?.optBoolean("ok") != true || arr==null) {
                repo.directFamilyReminderError=data?.optString("error","家庭提醒暂不可用") ?: "家庭提醒暂不可用";return
            }
            val items=List(arr.length()){ DirectFamilyReminder.fromJson(arr.getJSONObject(it)) }
            val next=(if(more) repo.directFamilyReminderRows.toList()+items else items).associateBy { it.id }.values.sortedByDescending { it.createdAt }
            repo.directFamilyReminderRows.clear();repo.directFamilyReminderRows.addAll(next)
            repo.directFamilyReminderHasMore=data.optBoolean("hasMore")
            repo.directFamilyReminderError=""
        } catch (_: Exception) {
            if(repo.directReminderLoadGeneration==generation) repo.directFamilyReminderError="网络异常，保留上次提醒记录；请刷新"
        }
    }

    suspend fun sendDirectFamilyReminder(repo: InkordRepository, recipientId: String, title: String, note: String, dueDate: String, dueTime: String, clientId: String): Pair<Boolean,String> {
        val fam=repo.activeFamily ?: return false to "请先加入家庭"
        val uid=repo.hubUser?.id ?: return false to "请先登录"
        if (!repo.isLoggedIn || fam.members.none { it.userId==recipientId && it.userId!=uid }) return false to "请选择同一家庭的其他成员"
        return try {
            val payload=JSONObject().put("recipientId",recipientId).put("title",title).put("note",note).put("dueDate",dueDate).put("dueTime",dueTime).put("clientId",clientId)
            val response=InkordNetwork.request("${base(repo)}/api/v5/family/${fam.id}/reminders","POST",authHeaders(repo),payload.toString())
            if(repo.hubUser?.id!=uid || repo.activeFamily?.id!=fam.id) return false to "账号或家庭已切换，请核对记录"
            if(response.code==200 && response.json()?.optBoolean("ok")==true) { loadDirectFamilyReminders(repo); true to "已发送提醒" }
            else false to (response.json()?.optString("error","发送失败") ?: "发送失败")
        } catch(_:Exception) { loadDirectFamilyReminders(repo);false to "发送结果未确认，先核对发送记录；原编号保留，可重试" }
    }

    suspend fun completeDirectFamilyReminder(repo: InkordRepository,item: DirectFamilyReminder): Pair<Boolean,String> {
        val fam=repo.activeFamily ?: return false to "请先加入家庭"
        if(repo.hubUser?.id!=item.recipientId) return false to "只有接收方可完成"
        return try {
            val response=InkordNetwork.request("${base(repo)}/api/v5/family/${fam.id}/reminders/${item.id}/complete","POST",authHeaders(repo),"{}")
            if(response.code==200 && response.json()?.optBoolean("ok")==true){loadDirectFamilyReminders(repo);true to "已完成"}
            else false to (response.json()?.optString("error","完成失败") ?: "完成失败")
        } catch(_:Exception){loadDirectFamilyReminders(repo);false to "结果未确认，请刷新核对"}
    }

    suspend fun sendWorkbenchActivity(repo: InkordRepository, zone: String, detailText: String, coarseText: String, actorKind: String = "me") {
        if (!repo.isLoggedIn) return
        runCatching {
            val payload = JSONObject()
                .put("zone", zone)
                .put("actorKind", actorKind)
                .put("detailText", detailText.take(80))
                .put("coarseText", coarseText.take(24))
            InkordNetwork.request("${base(repo)}/api/v5/workbench/activity", "POST", authHeaders(repo), payload.toString())
        }
    }

    suspend fun sendFamilyPoke(repo: InkordRepository, targetUserId: String, emoji: String) {
        val fam = repo.activeFamily ?: return
        if (!repo.isLoggedIn) return
        runCatching {
            val payload = JSONObject()
                .put("targetUserId", targetUserId)
                .put("emoji", emoji.take(24))
            InkordNetwork.request("${base(repo)}/api/v5/family/${fam.id}/poke", "POST", authHeaders(repo), payload.toString())
        }
    }

    suspend fun resetPassword(repo: InkordRepository, username: String, email: String, newPassword: String): Pair<Boolean, String> {
        repo.hubBusy = true; repo.hubError = null
        return try {
            val payload = JSONObject()
                .put("username", username.trim())
                .put("email", email.trim())
                .put("newPassword", newPassword)
            val res = InkordNetwork.request("${base(repo)}/api/v5/auth/reset-password", "POST", bodyJson = payload.toString())
            val j = res.json()
            if (res.code == 200 && j?.optBoolean("ok") == true) {
                true to (j.optString("message", "密码已重置，请用新密码登录"))
            } else {
                val err = j?.optString("error", "重置失败 (HTTP ${res.code})") ?: "重置失败"
                repo.hubError = err
                false to err
            }
        } catch (e: Exception) {
            val err = "无法连接服务器：${e.message}"
            repo.hubError = err
            false to err
        } finally {
            repo.hubBusy = false
        }
    }

    suspend fun register(
        repo: InkordRepository,
        username: String,
        password: String,
        displayName: String,
        email: String,
        inviteCode: String
    ): Boolean {
        repo.hubBusy = true; repo.hubError = null
        return try {
            val payload = JSONObject().apply {
                put("username", username.trim())
                put("password", password)
                put("displayName", displayName.trim().ifBlank { username.trim() })
                put("email", email.trim())
                put("inviteCode", inviteCode.trim())
                put("deviceName", "${Build.MANUFACTURER} ${Build.MODEL}")
            }
            val res = InkordNetwork.request("${base(repo)}/api/v5/auth/register", "POST", bodyJson = payload.toString())
            val j = res.json()
            if (res.code == 200 && j?.optBoolean("ok") == true) {
                repo.hubToken = j.optString("token", "")
                parseUser(j.optJSONObject("user"))?.let { repo.hubUser = it }
                repo.saveHubPrefs()
                refreshMe(repo)
                true
            } else {
                repo.hubError = j?.optString("error", "注册失败 (HTTP ${res.code})") ?: "注册失败"
                false
            }
        } catch (e: Exception) {
            repo.hubError = "无法连接服务器：${e.message}"
            false
        } finally {
            repo.hubBusy = false
        }
    }

    suspend fun login(repo: InkordRepository, identifier: String, password: String): Boolean {
        repo.hubBusy = true; repo.hubError = null
        return try {
            val payload = JSONObject().apply {
                put("username", identifier.trim())
                put("password", password)
                put("deviceName", "${Build.MANUFACTURER} ${Build.MODEL}")
            }
            val res = InkordNetwork.request("${base(repo)}/api/v5/auth/login", "POST", bodyJson = payload.toString())
            val j = res.json()
            if (res.code == 200 && j?.optBoolean("ok") == true) {
                repo.hubToken = j.optString("token", "")
                parseUser(j.optJSONObject("user"))?.let { repo.hubUser = it }
                repo.saveHubPrefs()
                refreshMe(repo)
                true
            } else {
                repo.hubError = j?.optString("error", "登录失败 (HTTP ${res.code})") ?: "登录失败"
                false
            }
        } catch (e: Exception) {
            repo.hubError = "无法连接服务器：${e.message}"
            false
        } finally {
            repo.hubBusy = false
        }
    }

    suspend fun logout(repo: InkordRepository) {
        stopRealtime(repo)
        runCatching {
            if (repo.hubToken.isNotBlank()) {
                InkordNetwork.request("${base(repo)}/api/v5/auth/logout", "POST", authHeaders(repo), "{}")
            }
        }
        repo.hubToken = ""
        repo.hubUser = null
        repo.hubFamilies.clear()
        repo.ownerInvites.clear()
        repo.saveHubPrefs()
        repo.refreshHomeWidget()
    }

    suspend fun updateProfile(
        repo: InkordRepository,
        displayName: String,
        email: String,
        currentPassword: String,
        newPassword: String
    ): Pair<Boolean, String> {
        if (!repo.isLoggedIn) return false to "请先登录"
        repo.hubBusy = true
        return try {
            val payload = JSONObject().apply {
                if (displayName.trim().isNotEmpty()) put("displayName", displayName.trim())
                if (email.trim().isNotEmpty()) put("email", email.trim())
                if (newPassword.isNotEmpty()) {
                    put("currentPassword", currentPassword)
                    put("newPassword", newPassword)
                }
            }
            val res = InkordNetwork.request("${base(repo)}/api/v5/me/profile", "POST", authHeaders(repo), payload.toString())
            val j = res.json()
            if (res.code == 200 && j?.optBoolean("ok") == true) {
                parseUser(j.optJSONObject("user"))?.let { repo.hubUser = it }
                repo.saveHubPrefs()
                true to "账号资料与密保邮箱已保存"
            } else {
                false to (j?.optString("error", "保存失败") ?: "保存失败")
            }
        } catch (e: Exception) {
            false to (e.message ?: "网络异常")
        } finally {
            repo.hubBusy = false
        }
    }

    suspend fun refreshMe(repo: InkordRepository) {
        if (repo.hubToken.isBlank()) return
        runCatching {
            val res = InkordNetwork.request("${base(repo)}/api/v5/me", "GET", authHeaders(repo))
            if (res.code == 401) { logout(repo); return }
            val j = res.json() ?: return
            parseUser(j.optJSONObject("user"))?.let { repo.hubUser = it }
            parseFamilies(j.optJSONArray("families")).let { fams ->
                repo.hubFamilies.clear(); repo.hubFamilies.addAll(fams)
                if (repo.activeFamilyId.isBlank() || fams.none { it.id == repo.activeFamilyId }) {
                    repo.activeFamilyId = fams.firstOrNull()?.id ?: ""
                }
                fams.flatMap { it.sharedBookIds }.forEach { bid ->
                    if (!repo.sharedBookIds.contains(bid)) repo.sharedBookIds.add(bid)
                }
            }
            repo.saveHubPrefs()
            if (repo.hubUser?.isOwner == true) loadInvites(repo)
        }
    }

    suspend fun pushPersonalBackup(repo: InkordRepository): Boolean {
        if (!repo.isLoggedIn) return false
        repo.hubBusy = true
        return try {
            val kitchenPayload = JSONObject().apply {
                put("dishes", JSONArray().apply { repo.kitchenDishes.forEach { put(it.toJson()) } })
                put("orders", JSONArray().apply { repo.kitchenOrders.forEach { put(it.toJson()) } })
                put("wishes", JSONArray().apply { repo.kitchenWishes.forEach { put(it.toJson()) } })
            }
            val r1 = InkordNetwork.request(
                "${base(repo)}/api/v5/sync/push", "POST", authHeaders(repo),
                JSONObject().put("namespace", "kitchen").put("payload", kitchenPayload).toString()
            )
            val ledgerPayload = JSONObject().apply {
                put("entries", JSONArray().apply { repo.entries.forEach { put(it.toJson()) } })
                put("books", JSONArray().apply {
                    repo.books.forEach { put(JSONObject().put("id", it.id).put("name", it.name).put("budgetCents", it.budgetCents)) }
                })
                put("reminders", JSONArray().apply {
                    repo.reminders.forEach { put(JSONObject().put("id", it.id).put("title", it.title).put("listName", it.listName).put("dueDate", it.dueDate).put("done", it.done).put("updatedAt", it.updatedAt).put("repeatEveryDays", it.repeatEveryDays).put("dueTime", it.dueTime)) }
                })
                put("planner", JSONArray().apply {
                    repo.planner.forEach { put(JSONObject().put("id", it.id).put("title", it.title).put("day", it.day).put("kind", it.kind).put("time", it.time).put("done", it.done)) }
                })
                put("memories", JSONArray().apply { repo.memories.forEach { put(it.toJson()) } })
                put("calendarMarks", JSONArray().apply { repo.calendarMarks.forEach { put(it.toJson()) } })
            }
            val r2 = InkordNetwork.request(
                "${base(repo)}/api/v5/sync/push", "POST", authHeaders(repo),
                JSONObject().put("namespace", "vault").put("payload", ledgerPayload).toString()
            )
            val ok = r1.code == 200 && r2.code == 200
            if (ok) {
                repo.lastSyncLabel = "${InkFmt.todayString()} ${InkFmt.hmString()}"
                repo.lastAutoSyncMs = System.currentTimeMillis()
                repo.saveHubPrefs()
            }
            ok
        } catch (_: Exception) { false } finally { repo.hubBusy = false }
    }

    suspend fun checkAndRunScheduledBackup(repo: InkordRepository) {
        if (!repo.isLoggedIn || repo.hubBusy) return
        if (!AndroidAutoSyncClock.isScheduledBackupDue(
                enabled = repo.autoCloudSyncEnabled,
                mode = repo.autoCloudSyncMode,
                hour = repo.autoCloudSyncHour,
                minute = repo.autoCloudSyncMinute,
                intervalHours = repo.autoCloudSyncIntervalHours,
                lastSyncMs = repo.lastAutoSyncMs
            )
        ) return
        if (pushPersonalBackup(repo)) {
            repo.showToast("已按计划自动备份个人数据到服务器")
        }
    }

    suspend fun pullPersonalBackup(repo: InkordRepository): Boolean {
        if (!repo.isLoggedIn) return false
        repo.hubBusy = true
        return try {
            val res = InkordNetwork.request("${base(repo)}/api/v5/sync/pull", "GET", authHeaders(repo))
            val blobs = res.json()?.optJSONObject("blobs") ?: return false
            blobs.optJSONObject("kitchen")?.optJSONObject("payload")?.let { k ->
                repo.applyMergedKitchen(parseDishes(k.optJSONArray("dishes")), parseOrders(k.optJSONArray("orders")), parseWishes(k.optJSONArray("wishes")),
                    preserveLocalRecipes = repo.activeFamily != null && repo.familyKitchenSync && repo.hubUser?.isOwner != true)
            }
            blobs.optJSONObject("vault")?.optJSONObject("payload")?.let { v ->
                val arr = v.optJSONArray("entries")
                if (arr != null) {
                    val map = linkedMapOf<String, LedgerEntry>()
                    repo.entries.forEach { map[it.id] = it }
                    for (i in 0 until arr.length()) {
                        val e = LedgerEntry.fromJson(arr.getJSONObject(i))
                        val prev = map[e.id]
                        if (prev == null || e.updatedAt >= prev.updatedAt) map[e.id] = e
                    }
                    repo.entries.clear()
                    repo.entries.addAll(map.values.sortedWith(compareByDescending<LedgerEntry> { it.day }.thenByDescending { it.hm }))
                    repo.persist()
                }
                v.optJSONArray("reminders")?.let { rArr ->
                    val rMap = linkedMapOf<String, ReminderItem>()
                    repo.reminders.forEach { rMap[it.id] = it }
                    for (i in 0 until rArr.length()) {
                        val r = rArr.getJSONObject(i)
                        val item = ReminderItem(
                            id = r.optString("id", "r_${i}"),
                            title = r.optString("title", ""),
                            listName = r.optString("listName", "提醒事项"),
                            dueDate = r.optString("dueDate", ""),
                            done = r.optBoolean("done", false),
                            updatedAt = r.optLong("updatedAt", 0L),
                            repeatEveryDays = r.optInt("repeatEveryDays", 0),
                            dueTime = r.optString("dueTime", "")
                        )
                        val prev = rMap[item.id]
                        if (prev == null || item.updatedAt >= prev.updatedAt) rMap[item.id] = item
                    }
                    repo.reminders.clear(); repo.reminders.addAll(rMap.values); repo.persist()
                }
                v.optJSONArray("memories")?.let { mArr ->
                    for (i in 0 until mArr.length()) {
                        val m = AgentMemoryItem.fromJson(mArr.getJSONObject(i))
                        repo.upsertMemory(m.category, m.content)
                    }
                }
                v.optJSONArray("calendarMarks")?.let { cArr ->
                    val parsed = mutableListOf<CalendarMark>()
                    for (i in 0 until cArr.length()) {
                        CalendarMark.fromJson(cArr.getJSONObject(i))?.let { parsed.add(it) }
                    }
                    if (parsed.isNotEmpty()) repo.importCalendarMarks(parsed, replaceSource = null)
                }
            }
            repo.lastSyncLabel = InkFmt.hmString()
            true
        } catch (_: Exception) { false } finally { repo.hubBusy = false }
    }

    suspend fun createFamily(repo: InkordRepository, name: String): Boolean {
        repo.hubBusy = true; repo.hubError = null
        return try {
            val res = InkordNetwork.request("${base(repo)}/api/v5/family/create", "POST", authHeaders(repo), JSONObject().put("name", name).toString())
            val j = res.json()
            if (res.code == 200 && j?.optBoolean("ok") == true) {
                parseFamilies(j.optJSONArray("families")).let { repo.hubFamilies.clear(); repo.hubFamilies.addAll(it) }
                repo.activeFamilyId = j.optString("familyId", repo.hubFamilies.firstOrNull()?.id ?: "")
                repo.saveHubPrefs()
                true
            } else { repo.hubError = j?.optString("error", "创建家庭失败"); false }
        } catch (e: Exception) { repo.hubError = e.message; false } finally { repo.hubBusy = false }
    }

    suspend fun joinFamily(repo: InkordRepository, code: String): Boolean {
        repo.hubBusy = true; repo.hubError = null
        return try {
            val res = InkordNetwork.request("${base(repo)}/api/v5/family/join", "POST", authHeaders(repo), JSONObject().put("joinCode", code.trim()).toString())
            val j = res.json()
            if (res.code == 200 && j?.optBoolean("ok") == true) {
                parseFamilies(j.optJSONArray("families")).let { repo.hubFamilies.clear(); repo.hubFamilies.addAll(it) }
                repo.activeFamilyId = j.optString("familyId", repo.hubFamilies.firstOrNull()?.id ?: "")
                repo.saveHubPrefs()
                syncFamilyAll(repo)
                true
            } else { repo.hubError = j?.optString("error", "加入失败"); false }
        } catch (e: Exception) { repo.hubError = e.message; false } finally { repo.hubBusy = false }
    }

    suspend fun leaveFamily(repo: InkordRepository, familyId: String) {
        stopRealtime(repo)
        runCatching {
            val res = InkordNetwork.request("${base(repo)}/api/v5/family/leave", "POST", authHeaders(repo), JSONObject().put("familyId", familyId).toString())
            res.json()?.optJSONArray("families")?.let { arr ->
                val fams = parseFamilies(arr)
                repo.hubFamilies.clear(); repo.hubFamilies.addAll(fams)
                if (repo.activeFamilyId == familyId) repo.activeFamilyId = fams.firstOrNull()?.id ?: ""
                repo.familyAiConfig = FamilyAiConfigState()
                AndroidModelProfileStore.clearFamilyProfile(repo)
                repo.saveHubPrefs()
            }
        }
    }

    suspend fun rotateJoinCode(repo: InkordRepository, familyId: String) {
        runCatching {
            val res = InkordNetwork.request("${base(repo)}/api/v5/family/rotate-code", "POST", authHeaders(repo), JSONObject().put("familyId", familyId).toString())
            res.json()?.optJSONArray("families")?.let { arr ->
                repo.hubFamilies.clear(); repo.hubFamilies.addAll(parseFamilies(arr))
            }
        }
    }

    suspend fun setBookShared(repo: InkordRepository, book: LedgerBook, shared: Boolean) {
        val fam = repo.activeFamily ?: return
        if (shared) {
            if (!repo.sharedBookIds.contains(book.id)) repo.sharedBookIds.add(book.id)
            repo.saveHubPrefs()
            syncSingleSharedBook(repo, fam.id, book)
        } else {
            repo.sharedBookIds.remove(book.id)
            repo.saveHubPrefs()
            runCatching {
                InkordNetwork.request("${base(repo)}/api/v5/family/${fam.id}/books/unshare", "POST", authHeaders(repo), JSONObject().put("bookId", book.id).toString())
            }
        }
        refreshMe(repo)
    }

    suspend fun syncFamilyAll(repo: InkordRepository) {
        val fam = repo.activeFamily ?: return
        if (!repo.isLoggedIn) return
        repo.hubBusy = true
        try {
            repo.books.filter { repo.sharedBookIds.contains(it.id) }.forEach { b -> syncSingleSharedBook(repo, fam.id, b) }
            val booksRes = InkordNetwork.request("${base(repo)}/api/v5/family/${fam.id}/books", "GET", authHeaders(repo))
            booksRes.json()?.optJSONArray("books")?.let { arr ->
                for (i in 0 until arr.length()) {
                    val b = arr.getJSONObject(i)
                    val bid = b.getString("id")
                    if (!repo.sharedBookIds.contains(bid)) repo.sharedBookIds.add(bid)
                    val entList = mutableListOf<LedgerEntry>()
                    b.optJSONArray("entries")?.let { ea -> for (j in 0 until ea.length()) entList.add(LedgerEntry.fromJson(ea.getJSONObject(j))) }
                    val delSet = mutableSetOf<String>()
                    b.optJSONArray("deletedIds")?.let { da -> for (j in 0 until da.length()) delSet.add(da.optString(j)) }
                    repo.mergeRemoteSharedBook(bid, b.optString("name", "家庭账本"), b.optInt("budgetCents", 0), entList, delSet)
                }
            }
            if (repo.familyKitchenSync && repo.vaultHealthy) {
                val localDishes = repo.kitchenDishes.toList()
                val localDeleted = repo.deletedDishIds.toList()
                var mayWrite = repo.hubUser?.isOwner == true
                if (!mayWrite && fam.isOwner) {
                    val check = InkordNetwork.request("${base(repo)}/api/v5/family/${fam.id}/kitchen", "GET", authHeaders(repo))
                    mayWrite = check.json()?.optBoolean("canWriteRecipes", false) == true
                }
                val payload = JSONObject().apply {
                    put("dishes", JSONArray().apply { if (mayWrite) localDishes.forEach { put(it.toJson()) } })
                    put("orders", JSONArray().apply { repo.kitchenOrders.forEach { put(it.toJson()) } })
                    put("wishes", JSONArray().apply { repo.kitchenWishes.forEach { put(it.toJson()) } })
                    put("deletedDishIds", JSONArray(if (mayWrite) localDeleted else emptyList<String>()))
                    put("deletedOrderIds", JSONArray(repo.deletedOrderIds))
                    put("deletedWishIds", JSONArray(repo.deletedWishIds))
                }
                val kRes = InkordNetwork.request("${base(repo)}/api/v5/family/${fam.id}/kitchen/sync", "POST", authHeaders(repo), payload.toString())
                kRes.json()?.let { j ->
                    if (j.optBoolean("ok") && j.optJSONArray("dishes") != null && repo.activeFamily?.id == fam.id) {
                        fun ids(key: String): List<String> = j.optJSONArray(key)?.let { arr -> (0 until arr.length()).map { arr.getString(it) } } ?: emptyList()
                        val authority = j.optString("recipeAuthority") == "owner"
                        val edited = mayWrite && (repo.kitchenDishes.toList() != localDishes || repo.deletedDishIds.toList() != localDeleted)
                        repo.applyMergedKitchen(parseDishes(j.optJSONArray("dishes")), parseOrders(j.optJSONArray("orders")), parseWishes(j.optJSONArray("wishes")),
                            ids("deletedDishIds"), ids("deletedOrderIds"), ids("deletedWishIds"),
                            authoritativeRecipes = authority, preserveLocalRecipes = edited || (!mayWrite && !authority))
                    }
                }
            }
            pullFamilyAiConfig(repo, autoApply = true)
            repo.lastSyncLabel = InkFmt.hmString()
            repo.saveHubPrefs()
        } catch (_: Exception) {
        } finally { repo.hubBusy = false }
    }

    private suspend fun syncSingleSharedBook(repo: InkordRepository, familyId: String, book: LedgerBook) {
        runCatching {
            val localEntries = JSONArray().apply { repo.entries.filter { it.bookId == book.id }.forEach { put(it.toJson()) } }
            val payload = JSONObject().apply {
                put("bookId", book.id); put("name", book.name); put("icon", "icon:book")
                put("budgetCents", book.budgetCents); put("entries", localEntries)
                put("deletedIds", JSONArray(repo.deletedSharedEntryIds))
            }
            val res = InkordNetwork.request("${base(repo)}/api/v5/family/$familyId/books/sync", "POST", authHeaders(repo), payload.toString())
            res.json()?.optJSONObject("book")?.let { b ->
                val entList = mutableListOf<LedgerEntry>()
                b.optJSONArray("entries")?.let { ea -> for (j in 0 until ea.length()) entList.add(LedgerEntry.fromJson(ea.getJSONObject(j))) }
                val delSet = mutableSetOf<String>()
                b.optJSONArray("deletedIds")?.let { da -> for (j in 0 until da.length()) delSet.add(da.optString(j)) }
                repo.mergeRemoteSharedBook(book.id, b.optString("name", book.name), b.optInt("budgetCents", book.budgetCents), entList, delSet)
            }
        }
    }

    // MARK: - Family Shared AI Key & Inbound MCP Server Token

    suspend fun pullFamilyAiConfig(repo: InkordRepository, autoApply: Boolean = false) {
        val fam = repo.activeFamily ?: return
        if (!repo.isLoggedIn) return
        runCatching {
            val res = InkordNetwork.request("${base(repo)}/api/v5/family/${fam.id}/ai-config", "GET", authHeaders(repo))
            val cfg = res.json()?.optJSONObject("config") ?: return
            val state = FamilyAiConfigState(
                enabled = cfg.optBoolean("enabled", false),
                provider = cfg.optString("provider", "deepseek_direct"),
                baseUrl = cfg.optString("baseUrl", ""),
                apiKey = cfg.optString("apiKey", ""),
                model = cfg.optString("model", ""),
                maskedKey = cfg.optString("maskedKey", ""),
                updatedBy = cfg.optString("updatedBy", "")
            )
            repo.familyAiConfig = state
            if (state.enabled && state.apiKey.isNotBlank()) {
                AndroidModelProfileStore.syncFamilyProfile(repo, state.provider, state.baseUrl, state.model, state.apiKey, state.updatedBy, autoApply)
            } else {
                AndroidModelProfileStore.clearFamilyProfile(repo)
            }
        }
    }

    suspend fun pushFamilyAiConfig(repo: InkordRepository, enabled: Boolean): Pair<Boolean, String> {
        val fam = repo.activeFamily ?: return false to "请先创建或加入家庭"
        if (!repo.isLoggedIn) return false to "请先登录墨序账号"
        if (enabled && repo.aiApiKey.trim().isEmpty()) return false to "请先在「全局设置 → AI」配置本机 API Key 后再开启共享"
        val endpoint = if (repo.aiProvider == AiProviderMode.CUSTOM) repo.aiCustomUrl.trim() else repo.aiProvider.endpoint
        val payload = JSONObject()
            .put("enabled", enabled)
            .put("provider", repo.aiProvider.id)
            .put("baseUrl", endpoint)
            .put("apiKey", if (enabled) repo.aiApiKey.trim() else "")
            .put("model", repo.aiModel.trim().ifBlank { repo.aiProvider.defaultModel })
        return try {
            val res = InkordNetwork.request("${base(repo)}/api/v5/family/${fam.id}/ai-config", "POST", authHeaders(repo), payload.toString())
            val cfg = res.json()?.optJSONObject("config")
            if (res.code == 200 && cfg != null) {
                repo.familyAiConfig = FamilyAiConfigState(
                    enabled = cfg.optBoolean("enabled", false),
                    provider = cfg.optString("provider", "deepseek_direct"),
                    baseUrl = cfg.optString("baseUrl", ""),
                    apiKey = cfg.optString("apiKey", ""),
                    model = cfg.optString("model", ""),
                    maskedKey = cfg.optString("maskedKey", ""),
                    updatedBy = cfg.optString("updatedBy", "")
                )
                true to if (enabled) "已将当前 AI Key 与模型共享给「${fam.name}」成员" else "已停止家庭 AI 共享"
            } else {
                false to (res.json()?.optString("error", "更新失败") ?: "更新失败")
            }
        } catch (e: Exception) {
            false to (e.message ?: "网络异常")
        }
    }

    suspend fun loadInboundMcpStatus(repo: InkordRepository) {
        if (!repo.isLoggedIn) return
        runCatching {
            val res = InkordNetwork.request("${base(repo)}/api/v5/mcp/token", "GET", authHeaders(repo))
            res.json()?.let { j ->
                repo.mcpTokenConfigured = j.optBoolean("configured", false)
                repo.mcpTokenPrefix = j.optString("prefix", "")
            }
        }
    }

    suspend fun issueInboundMcpToken(repo: InkordRepository): String? {
        if (!repo.isLoggedIn) return null
        return runCatching {
            val res = InkordNetwork.request("${base(repo)}/api/v5/mcp/token", "POST", authHeaders(repo), "{}")
            val j = res.json()
            if (res.code == 200 && j?.optBoolean("ok") == true) {
                repo.mcpTokenConfigured = true
                repo.mcpTokenPrefix = j.optString("prefix", "")
                j.optString("token", "").ifBlank { null }
            } else null
        }.getOrNull()
    }

    suspend fun revokeInboundMcpToken(repo: InkordRepository) {
        if (!repo.isLoggedIn) return
        runCatching {
            InkordNetwork.request("${base(repo)}/api/v5/mcp/token", "DELETE", authHeaders(repo))
            repo.mcpTokenConfigured = false
            repo.mcpTokenPrefix = ""
        }
    }

    // MARK: - Server Direct App Update (Check + Stream Download + SHA-256 Verify + Install)

    suspend fun checkAppUpdate(repo: InkordRepository, silent: Boolean = false, autoPrompt: Boolean = true): HubReleaseInfo? {
        if (!repo.isLoggedIn) {
            if (!silent) {
                repo.updateStatusMsg = "请先登录墨序账号后再检查服务器更新"
                repo.showToast(repo.updateStatusMsg)
            }
            return null
        }
        if (!silent) repo.updateChecking = true
        return try {
            val res = InkordNetwork.request("${base(repo)}/api/v5/releases/latest", "GET", authHeaders(repo))
            val j = res.json()
            if (res.code == 200 && j?.optBoolean("ok") == true) {
                val a = j.optJSONObject("android")
                if (a != null && a.optString("downloadUrl", "").isNotBlank()) {
                    val info = HubReleaseInfo(
                        version = a.optString("version", ""),
                        build = a.optInt("build", 0),
                        filename = a.optString("filename", "Inkord-Android-latest.apk"),
                        size = a.optLong("size", 0L),
                        sha256 = a.optString("sha256", ""),
                        notes = a.optString("notes", ""),
                        date = a.optString("date", ""),
                        downloadUrl = a.optString("downloadUrl", "")
                    )
                    repo.latestAndroidRelease = info
                    val curBuild = repo.currentAppVersionCode()
                    if (info.build > curBuild) {
                        repo.updateStatusMsg = "发现新版本 v${info.version} (Build ${info.build})"
                        val shouldPop = !silent || (autoPrompt && info.build != repo.skippedUpdateBuild && info.build != repo.promptedUpdateBuildInSession)
                        if (shouldPop) {
                            repo.promptedUpdateBuildInSession = info.build
                            repo.showUpdatePrompt = true
                        }
                    } else if (!silent) {
                        repo.updateStatusMsg = "当前已是最新版本 v${repo.currentAppVersionName()} (Build $curBuild)"
                        repo.showToast(repo.updateStatusMsg)
                    }
                    info
                } else {
                    if (!silent) {
                        repo.updateStatusMsg = "服务端暂未托管 Android 安装包"
                        repo.showToast(repo.updateStatusMsg)
                    }
                    null
                }
            } else {
                if (!silent) {
                    repo.updateStatusMsg = j?.optString("error", "检查更新失败 (HTTP ${res.code})") ?: "检查更新失败"
                    repo.showToast(repo.updateStatusMsg)
                }
                null
            }
        } catch (e: Exception) {
            if (!silent) {
                repo.updateStatusMsg = "检查更新失败：${e.message}"
                repo.showToast(repo.updateStatusMsg)
            }
            null
        } finally {
            if (!silent) repo.updateChecking = false
        }
    }

    suspend fun downloadAndInstallAndroidApk(repo: InkordRepository): Boolean {
        if (repo.updateDownloading) return false
        val info = repo.latestAndroidRelease ?: checkAppUpdate(repo, silent = true) ?: run {
            repo.showToast("未获取到服务器安装包信息")
            return false
        }
        val ctx = repo.appContext
        if (!ctx.packageManager.canRequestPackageInstalls()) {
            repo.updateStatusMsg = "请先在系统设置开启「允许墨序安装应用」，返回后重试"
            repo.showToast(repo.updateStatusMsg)
            runCatching {
                val permIntent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:${ctx.packageName}")
                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                ctx.startActivity(permIntent)
            }
            return false
        }

        repo.updateDownloading = true
        repo.updateProgress = 0f
        repo.updateStatusMsg = "正在从自家服务器下载 v${info.version}…"
        return try {
            val outFile = withContext(Dispatchers.IO) {
                val dir = File(ctx.cacheDir, "updates").apply { mkdirs() }
                val target = File(dir, info.filename.ifBlank { "Inkord-Android-v${info.version}.apk" })
                val tmp = File(dir, "${target.name}.part")
                val conn = (URL(info.downloadUrl).openConnection() as HttpURLConnection).apply {
                    requestMethod = "GET"
                    connectTimeout = 20000
                    readTimeout = 60000
                    if (repo.hubToken.isNotBlank()) setRequestProperty("Authorization", "Bearer ${repo.hubToken}")
                }
                try {
                    val code = conn.responseCode
                    if (code !in 200..299) {
                        throw IllegalStateException("服务器返回 HTTP $code")
                    }
                    val total = if (conn.contentLengthLong > 0) conn.contentLengthLong else info.size
                    val md = MessageDigest.getInstance("SHA-256")
                    var downloaded = 0L
                    var lastReport = 0L
                    conn.inputStream.use { input ->
                        FileOutputStream(tmp).use { output ->
                            val buf = ByteArray(32 * 1024)
                            while (true) {
                                val n = input.read(buf)
                                if (n <= 0) break
                                output.write(buf, 0, n)
                                md.update(buf, 0, n)
                                downloaded += n
                                val now = System.currentTimeMillis()
                                if (total > 0 && now - lastReport >= 120) {
                                    lastReport = now
                                    val ratio = (downloaded.toFloat() / total.toFloat()).coerceIn(0f, 1f)
                                    withContext(Dispatchers.Main) {
                                        repo.updateProgress = ratio
                                        repo.updateStatusMsg = "正在下载 v${info.version}：${(ratio * 100).toInt()}%"
                                    }
                                }
                            }
                        }
                    }
                    val actualSha = md.digest().joinToString("") { "%02x".format(it) }
                    if (info.sha256.isNotBlank() && !actualSha.equals(info.sha256, ignoreCase = true)) {
                        tmp.delete()
                        throw IllegalStateException("安装包 SHA-256 校验未通过，请重试")
                    }
                    if (target.exists()) target.delete()
                    if (!tmp.renameTo(target)) {
                        tmp.copyTo(target, overwrite = true)
                        tmp.delete()
                    }
                    target
                } finally {
                    conn.disconnect()
                }
            }

            repo.updateProgress = 1f
            repo.updateStatusMsg = "校验通过，正在拉起系统安装器…"
            val apkUri = FileProvider.getUriForFile(ctx, "${ctx.packageName}.fileprovider", outFile)
            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(apkUri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            ctx.startActivity(installIntent)
            true
        } catch (e: Exception) {
            repo.updateStatusMsg = "下载失败：${e.message}"
            repo.showToast(repo.updateStatusMsg)
            false
        } finally {
            repo.updateDownloading = false
        }
    }

    suspend fun pushWikiIndexForMcp(repo: InkordRepository): Boolean {
        if (!repo.isLoggedIn) return false
        return runCatching {
            val notes = JSONArray()
            repo.wikiDocs.take(120).forEach { d ->
                notes.put(JSONObject()
                    .put("id", d.id).put("title", d.title).put("folder", d.folder)
                    .put("format", d.format).put("tags", JSONArray(d.tags))
                    .put("content", d.content.take(16_000)))
            }
            val body = JSONObject()
                .put("namespace", "wiki_index")
                .put("payload", JSONObject().put("notes", notes).put("updatedAt", System.currentTimeMillis()))
                .toString()
            InkordNetwork.request("${base(repo)}/api/v5/sync/push", "POST", authHeaders(repo), body).code == 200
        }.getOrDefault(false)
    }

    suspend fun loadInvites(repo: InkordRepository) {
        runCatching {
            val res = InkordNetwork.request("${base(repo)}/api/v5/admin/invites", "GET", authHeaders(repo))
            val arr = res.json()?.optJSONArray("invites") ?: return
            repo.ownerInvites.clear()
            for (i in 0 until arr.length()) {
                val o = arr.getJSONObject(i)
                repo.ownerInvites.add(HubInvite(o.getString("code"), o.optString("note", ""), o.optInt("uses", 0), o.optInt("maxUses", 5), o.optBoolean("active", true)))
            }
        }
    }

    suspend fun createInvite(repo: InkordRepository): String? = runCatching {
        val res = InkordNetwork.request(
            "${base(repo)}/api/v5/admin/invites", "POST", authHeaders(repo),
            JSONObject().put("note", "家人注册邀请码").put("maxUses", 5).toString()
        )
        val code = res.json()?.optString("code", "")?.ifBlank { null }
        if (code != null) loadInvites(repo)
        code
    }.getOrNull()

    suspend fun revokeInvite(repo: InkordRepository, code: String) {
        runCatching {
            InkordNetwork.request("${base(repo)}/api/v5/admin/invites/revoke", "POST", authHeaders(repo), JSONObject().put("code", code).toString())
            loadInvites(repo)
        }
    }

    private fun parseUser(o: JSONObject?): HubUser? = o?.let {
        HubUser(it.optString("id"), it.optString("username"), it.optString("displayName"), it.optString("email"), it.optString("role", "member"))
    }

    private fun parseFamilies(arr: JSONArray?): List<HubFamily> {
        if (arr == null) return emptyList()
        val out = mutableListOf<HubFamily>()
        for (i in 0 until arr.length()) {
            val f = arr.getJSONObject(i)
            val members = mutableListOf<HubFamilyMember>()
            f.optJSONArray("members")?.let { ma ->
                for (j in 0 until ma.length()) {
                    val m = ma.getJSONObject(j)
                    members.add(HubFamilyMember(m.optString("userId"), m.optString("username"), m.optString("displayName"), m.optString("role", "member")))
                }
            }
            val sbs = mutableListOf<String>()
            f.optJSONArray("sharedBooks")?.let { sb -> for (j in 0 until sb.length()) sbs.add(sb.getJSONObject(j).optString("id")) }
            out.add(HubFamily(f.optString("id"), f.optString("name"), f.optString("myRole", "member"), f.optString("joinCode", ""), members, sbs))
        }
        return out
    }

    private fun parseDishes(arr: JSONArray?): List<KitchenDish> = if (arr == null) emptyList() else (0 until arr.length()).map { KitchenDish.fromJson(arr.getJSONObject(it)) }
    private fun parseOrders(arr: JSONArray?): List<KitchenOrder> = if (arr == null) emptyList() else (0 until arr.length()).map { KitchenOrder.fromJson(arr.getJSONObject(it)) }
    private fun parseWishes(arr: JSONArray?): List<KitchenWish> = if (arr == null) emptyList() else (0 until arr.length()).map { KitchenWish.fromJson(arr.getJSONObject(it)) }
}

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
        put(tool("memory_save", "当用户明确表达长期偏好或习惯（如默认账户、饮食禁忌、查手册风格）时，自动写入本机长期记忆卡，跨新对话生效", JSONObject().put("category", prop("string", "偏好|记账|饮食|习惯|备忘")).put("content", prop("string", "一句话偏好描述")), listOf("content")))
        put(tool("memory_delete", "按关键词或 ID 删除已失效的长期记忆", JSONObject().put("keyword", prop("string", "关键词或 ID")), listOf("keyword")))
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
                repo.showToast(if (manual) "已将前 $split 条对话压缩为摘要" else "上下文超过 80%，已自动压缩早期对话")
            }
        } finally {
            if (manual && !wasRunning) { repo.aiRunning = false; repo.aiStatus = "" }
        }
    }

    suspend fun send(repo: InkordRepository, rawInput: String, attachedImageBase64: String? = null) {
        val text = rawInput.trim()
        if ((text.isEmpty() && attachedImageBase64 == null) || repo.aiRunning) return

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
            val sysPrompt = buildSystemPrompt(repo, level)
            val usageBefore = AndroidContextBudget.estimateConversation(sysPrompt.length, repo.activeConversation, model, repo.aiProvider)
            if (usageBefore.ratio >= 0.80f && repo.activeConversation.messages.size >= 8) {
                compactConversation(repo, manual = false)
            }
            val convNow = repo.activeConversation
            val supportsVision = repo.aiProvider == AiProviderMode.GEMINI || (repo.aiProvider == AiProviderMode.CUSTOM && !model.lowercase().contains("deepseek"))
            val startIdx = minOf(convNow.messages.size, maxOf(0, convNow.compactedBeforeCount))
            val history = convNow.messages.drop(startIdx).takeLast(18)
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
                    repo.appendChatMsg(AiChatMsg(
                        role = "assistant",
                        text = finalAns,
                        reasoning = if (repo.showThinkingCard) reasoningAcc.toString() else "",
                        traces = traces.toList()
                    ))
                    AndroidPixelStudioBus.emit(JSONObject().put("type", "agent_stream").put("text", finalAns.take(8000)).put("done", true))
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
                    val saved = repo.upsertMemory(args.optString("category", "偏好"), args.optString("content", ""))
                    if (saved != null) {
                        repo.showToast("已记住偏好：${saved.content.take(24)}")
                        true to JSONObject().put("ok", true).put("id", saved.id).toString()
                    } else false to """{"error":"记忆内容不能为空"}"""
                }
                "memory_delete" -> {
                    val n = repo.deleteMemoryMatching(args.optString("keyword", ""))
                    if (n > 0) repo.showToast("已清理 $n 条长期记忆")
                    true to JSONObject().put("ok", true).put("removed", n).toString()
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

    private fun buildSystemPrompt(repo: InkordRepository, level: ThinkingLevel): String {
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
        val memBlock = repo.memoryPromptBlock()
        return "你是「墨序 AI」，当前日期 ${InkFmt.todayString()}。你可直接联动本机记账、循环提醒（reminder_add 支持 repeatEveryDays 每N天循环）、日历行事历导入与查询（calendar_import_batch 可将公司放假/调班/行程批量导入日历与月历小组件，calendar_list_marks 可查询已导入行事历）、全格式知识库、小厨房（kitchen_list / kitchen_upsert_dish / kitchen_delete_dish / kitchen_add_grocery）、图片操作工具（image_inspect_attached / image_attach_to_kitchen / image_save_to_wiki）、SKILL.md 技能包（skill_list/skill_read/skill_save/skill_toggle）、内置 JS 渲染浏览器（browser_visit）、剪贴板与设备状态（clipboard_read/clipboard_write/device_status/shortcut_run）与联网搜索/网页抓取。$mcpNote 即使当前是纯文本模型，用户附带图片后也可直接传 useAttachedPhoto=true 或调用 image_attach_to_kitchen 设为小厨房封面图，或调用 image_save_to_wiki 存入知识库！\n${AndroidKitchenRecipeTemplate.promptRuleBlock}\n当用户明确表达长期偏好时主动调用 memory_save 记录。$rigor 如当前模型非原生推理流，可在回答前用 <think>...</think> 简述思考步骤。$memBlock$skillBlock$extra"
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
