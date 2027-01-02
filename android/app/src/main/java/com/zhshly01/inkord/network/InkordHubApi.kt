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
                                        AndroidPixelStudioBus.emit(JSONObject().put("type", "family_reminder").put("label", "💌 收到新家庭提醒"))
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
