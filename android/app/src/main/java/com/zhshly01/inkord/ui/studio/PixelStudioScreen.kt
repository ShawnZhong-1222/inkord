package com.zhshly01.inkord

import android.graphics.Paint
import android.graphics.Color as AndroidColor
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.VectorConverter
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.launch
import org.json.JSONObject
import java.time.ZoneId
import java.time.ZonedDateTime
import kotlin.math.abs
import kotlin.math.roundToInt

object AndroidPixelStudioBus {
    val events = MutableSharedFlow<JSONObject>(extraBufferCapacity = 32)

    fun emit(obj: JSONObject) {
        events.tryEmit(obj)
    }

    fun zoneForTool(name: String): String {
        val low = name.lowercase()
        return when {
            low.startsWith("wiki_") || low.contains("ocr") -> "wiki"
            low.startsWith("ledger_") || low.contains("budget") -> "ledger"
            low.startsWith("kitchen_") || low.contains("dish") || low.contains("recipe") -> "kitchen"
            low.startsWith("calendar_") || low.startsWith("reminder_") || low.startsWith("todo_") || low == "get_today_overview" -> "reminders"
            low.startsWith("web_") || low.startsWith("browser_") || low.startsWith("mcp_") -> "mcp"
            else -> "ai"
        }
    }

    fun coarseStatusForZone(zone: String): String = when (zone) {
        "wiki" -> "正在看书学习"
        "ledger" -> "正在算账整理"
        "kitchen" -> "正在小厨房忙活"
        "reminders" -> "正在整理日程"
        "ai" -> "正在忙 AI 工作"
        "mcp" -> "正在联网同步"
        else -> "休息喝咖啡中"
    }

    fun toolLabel(name: String): String = when (name) {
        "wiki_list" -> "翻阅知识库清单"
        "wiki_search" -> "深搜本地知识库"
        "wiki_read" -> "细读文档正文"
        "wiki_write" -> "撰写知识库笔记"
        "ledger_query" -> "查询账单与预算"
        "ledger_add" -> "记一笔新账单"
        "kitchen_list_dishes" -> "翻看小厨房菜单"
        "kitchen_upsert_dish" -> "编写小厨房菜谱"
        "kitchen_add_grocery" -> "汇总买菜采购清单"
        "calendar_import_batch" -> "批量导入行事历"
        "calendar_list_marks" -> "查询日历排班角标"
        "reminder_add" -> "新增提醒事项"
        "web_search" -> "联网检索资料"
        "browser_visit" -> "内置浏览器查网页"
        else -> "执行工具：$name"
    }
}

// Android draws the shared pixel artwork in Compose, without a WebView surface.
// The room PNGs are rendered from the canonical 480×336 scene with actors hidden.
private data class StudioGridCell(val c: Int, val r: Int) {
    val pos: Offset get() = Offset(c * 24f + 12f, r * 24f + 17.28f)
}
private data class StudioRoomZone(val key: String, val label: String, val stand: StudioGridCell, val other: StudioGridCell,
                                  val left: Float,val top: Float,val right: Float,val bottom: Float)
private val sceneZones = listOf(
    StudioRoomZone("wiki","知识库",StudioGridCell(3,5),StudioGridCell(4,5),26f,30f,146f,112f),
    StudioRoomZone("reminders","日程提醒",StudioGridCell(8,4),StudioGridCell(9,4),162f,24f,246f,92f),
    StudioRoomZone("ai","AI 工位",StudioGridCell(13,6),StudioGridCell(12,6),264f,62f,382f,140f),
    StudioRoomZone("mcp","MCP",StudioGridCell(16,5),StudioGridCell(16,6),398f,28f,460f,120f),
    StudioRoomZone("ledger","记账桌",StudioGridCell(6,10),StudioGridCell(3,8),26f,204f,146f,288f),
    StudioRoomZone("kitchen","小厨房",StudioGridCell(13,10),StudioGridCell(15,8),332f,198f,456f,290f),
    StudioRoomZone("lounge","休息角",StudioGridCell(9,9),StudioGridCell(10,11),184f,222f,298f,288f)
)
private fun sceneZone(key:String) = sceneZones.firstOrNull { it.key==key } ?: sceneZones.first{it.key=="ai"}
private fun cellAt(p: Offset)=StudioGridCell((p.x/24).toInt().coerceIn(0,19),((p.y-6)/24).toInt().coerceIn(0,13))
private fun walkable(p:StudioGridCell):Boolean {
    val c=p.c;val r=p.r
    if(r==6&&c==0)return true
    return r in 4..12 && c in 1..18 && !(r==4&&c in 1..5) &&
        !(r in 4..5&&c in 11..15) && !(r==4&&c in 17..18) &&
        !(r in 9..11&&c in 1..5) && !(r in 9..11&&c in 14..18) && !(r==10&&c in 8..11)
}
private fun scenePath(start:StudioGridCell,goal:StudioGridCell):List<StudioGridCell>{
    if(start==goal)return listOf(goal)
    val queue=ArrayDeque<StudioGridCell>();val previous=mutableMapOf<StudioGridCell,StudioGridCell?>()
    queue.add(start);previous[start]=null
    while(queue.isNotEmpty()){
        val v=queue.removeFirst()
        if(v==goal){
            val out=mutableListOf<StudioGridCell>();var at:StudioGridCell?=goal
            while(at!=null&&at!=start){out.add(at);at=previous[at]}
            return out.asReversed()
        }
        for(n in listOf(StudioGridCell(v.c+1,v.r),StudioGridCell(v.c-1,v.r),StudioGridCell(v.c,v.r+1),StudioGridCell(v.c,v.r-1))){
            if(n.c !in 0..19 || n.r !in 0..13 || (!walkable(n)&&n!=goal) || previous.containsKey(n))continue
            previous[n]=v;queue.add(n)
        }
    }
    return listOf(goal)
}
private data class SceneGuest(val id:String,val name:String,val zone:String,val status:String)

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun PixelStudioScreen(repo: InkordRepository, visible: Boolean, compact: Boolean = false) {
    val scope=rememberCoroutineScope()
    var clock by remember { mutableStateOf(ZonedDateTime.now(ZoneId.of("Asia/Shanghai"))) }
    var activeZone by remember { mutableStateOf("ai") }
    var returning by remember { mutableStateOf(false) }
    var taskStatus by remember { mutableStateOf("小墨在电脑工位") }
    var toolLabel by remember { mutableStateOf("") }
    var selfEchoLabel by remember { mutableStateOf("") }
    var selfEchoEpoch by remember { mutableIntStateOf(0) }
    var eventVersion by remember { mutableIntStateOf(0) }
    var visitor by remember { mutableStateOf(false) }
    var visitorEpoch by remember { mutableIntStateOf(0) }
    var focusedGuest by remember { mutableStateOf<SceneGuest?>(null) }
    var quickActionRoom by remember { mutableStateOf<String?>(null) }
    val guests=remember{mutableStateMapOf<String,SceneGuest>()}
    val ai=remember{Animatable(sceneZone("ai").stand.pos,Offset.VectorConverter)}
    val me=remember{Animatable(sceneZone("lounge").stand.pos,Offset.VectorConverter)}
    var selfTarget by remember{mutableStateOf(sceneZone("lounge").stand)}
    val paint=remember{Paint()}
    val textPaint=remember{Paint(Paint.ANTI_ALIAS_FLAG)}
    val busy=repo.aiRunning
    var previousBusy by remember { mutableStateOf(false) }
    val palette=MaterialTheme.colorScheme
    val actorName=repo.hubUser?.displayName?.ifBlank{"我"} ?: "我"

    val todayStr = InkFmt.todayString()
    val todayOpen = repo.reminders.count { !it.done && it.dueDate.isNotBlank() && it.dueDate <= todayStr }
    val overdueCount = repo.reminders.count { !it.done && it.dueDate.isNotBlank() && it.dueDate < todayStr }
    val unreadFamRem = repo.visibleDirectFamilyReminders.count { !it.done && it.recipientId == repo.hubUser?.id }
    val monthExpCents = repo.entries.filter { it.kind == "expense" && it.day.startsWith("${repo.selectedMonth}-") }.sumOf { it.amountCents }
    val budgetCents = repo.books.firstOrNull { it.id == repo.activeBookId }?.budgetCents ?: 0
    val budgetRatio = if (budgetCents > 0) monthExpCents.toDouble() / budgetCents.toDouble() else 0.0
    val todayOrderCount = repo.kitchenOrders.count { it.day == todayStr }
    val wikiCount = repo.wikiDocs.size

    fun badgeForRoom(key: String): Pair<String, Boolean> = when (key) {
        "today", "reminders" -> when {
            unreadFamRem > 0 -> "💌$unreadFamRem" to true
            overdueCount > 0 -> "${overdueCount}逾期" to true
            todayOpen > 0 -> "${todayOpen}待办" to false
            else -> "清零" to false
        }
        "ledger" -> when {
            budgetRatio > 0.0 -> "${(budgetRatio * 100).roundToInt()}%" to (budgetRatio >= 0.85)
            monthExpCents > 0 -> "¥${(monthExpCents / 100)}" to false
            else -> "本月记账" to false
        }
        "kitchen" -> if (todayOrderCount > 0) "${todayOrderCount}单" to false else "${repo.kitchenDishes.size}道菜" to false
        "wiki" -> if (wikiCount > 0) "${wikiCount}篇" to false else "笔记" to false
        else -> "" to false
    }

    fun openRoom(key:String, section:String? = null){
        val tab=when(key){
            "reminders","today","lounge" -> InkTab.TODAY
            "ledger" -> InkTab.LEDGER
            "wiki" -> InkTab.WIKI
            "kitchen" -> InkTab.KITCHEN
            "ai","mcp" -> InkTab.AI
            else -> return
        }
        repo.openStudioPanel(tab, section)
        val zone=if(key=="today")"reminders" else key
        val coarse=AndroidPixelStudioBus.coarseStatusForZone(zone)
        scope.launch{InkordHubApi.sendWorkbenchActivity(repo,zone,coarse,coarse,"me")}
    }
    LaunchedEffect(repo.hubUser?.id,repo.activeFamily?.id){guests.clear();focusedGuest=null;visitor=false}
    LaunchedEffect(visible){
        if(visible){
            repo.consumePendingStudioEcho()?.let { echo ->
                selfTarget = sceneZone(echo.zone).other
                selfEchoLabel = echo.label.take(20)
                selfEchoEpoch++
                if (!busy) taskStatus = echo.label
            }
            while(true){clock=ZonedDateTime.now(ZoneId.of("Asia/Shanghai"));delay(60_000)}
        }
    }
    LaunchedEffect(selfEchoEpoch){if(selfEchoLabel.isNotBlank()){delay(3800);selfEchoLabel=""}}
    LaunchedEffect(busy){
        if(previousBusy && !busy && activeZone!="ai"){returning=true;eventVersion++}
        if(!busy && activeZone=="ai") taskStatus="小墨在电脑工位"
        previousBusy=busy
    }
    LaunchedEffect(Unit){
        AndroidPixelStudioBus.events.collect{evt->
            when(evt.optString("type")){
                "agent_thinking" -> {activeZone="ai";returning=false;taskStatus="小墨在电脑前回答";toolLabel="";eventVersion++}
                "agent_tool" -> {activeZone=sceneZone(evt.optString("zone")).key;returning=false;toolLabel=evt.optString("label").take(34);taskStatus=toolLabel.ifBlank{"小墨正在执行任务"};eventVersion++}
                "agent_stream" -> if(evt.optBoolean("done")){returning=true;taskStatus="任务完成，返回工位";eventVersion++}
                "workbench_presence" -> {
                    if(evt.optString("mode")=="snapshot"){
                        val keep=mutableSetOf<String>();val a=evt.optJSONArray("members")
                        if(a!=null)for(i in 0 until a.length()){
                            val o=a.optJSONObject(i)?:continue;val id=o.optString("userId")
                            if(id.isEmpty()||id==repo.hubUser?.id)continue
                            keep.add(id);guests[id]=SceneGuest(id,o.optString("displayName","家人"),o.optString("zone","lounge"),o.optString("coarseText").take(30))
                        }
                        guests.keys.toList().filter{it !in keep}.forEach{guests.remove(it)}
                    } else {
                        val id=evt.optString("userId")
                        if(id.isNotEmpty()&&id!=repo.hubUser?.id){
                            if(evt.optBoolean("online"))guests[id]=SceneGuest(id,evt.optString("displayName","家人"),evt.optString("zone","lounge"),"在线")
                            else guests.remove(id)
                        }
                    }
                }
                "workbench_event" -> {
                    if(evt.optString("actorKind")=="mcp"){visitor=true;visitorEpoch++}
                    else if(evt.optString("actorKind")=="family"){
                        val id=evt.optString("userId")
                        if(id.isNotEmpty()&&id!=repo.hubUser?.id)guests[id]=SceneGuest(id,evt.optString("displayName","家人"),evt.optString("zone","lounge"),evt.optString("coarseText").take(30))
                    }
                }
                "family_update" -> if(!busy)taskStatus="家庭数据已同步"
                "family_poke" -> if(!busy)taskStatus="收到家人的互动"
                "family_reminder" -> {
                    val sender = evt.optString("senderName").ifBlank { "家人" }
                    val title = evt.optString("title").take(16)
                    if (!busy) taskStatus = "💌 $sender 发来提醒：$title"
                    selfEchoLabel = "💌 $title"
                    selfEchoEpoch++
                }
                "user_action_echo" -> {
                    val z = evt.optString("zone").ifBlank { "lounge" }
                    val lbl = evt.optString("label").take(20)
                    selfTarget = sceneZone(z).other
                    if (lbl.isNotBlank()) {
                        selfEchoLabel = lbl
                        selfEchoEpoch++
                        if (!busy) taskStatus = lbl
                    }
                }
            }
        }
    }
    LaunchedEffect(visitorEpoch){if(visitor){delay(5400);visitor=false}}
    // Walk across the same room grid, not through the furniture. Animate only while visible.
    LaunchedEffect(activeZone,returning,eventVersion,visible){
        if(!visible)return@LaunchedEffect
        val goal=sceneZone(activeZone).stand
        for(cell in scenePath(cellAt(ai.value),goal)){
            if((ai.value-cell.pos).getDistance()>1f)ai.animateTo(cell.pos,tween(160,easing=LinearEasing))
        }
        if(returning){
            if(activeZone!="ai")delay(450)
            activeZone="ai";returning=false;toolLabel="";taskStatus="小墨在电脑工位";eventVersion++
        }
    }
    LaunchedEffect(selfTarget,visible){
        if(!visible)return@LaunchedEffect
        for(cell in scenePath(cellAt(me.value),selfTarget))if((me.value-cell.pos).getDistance()>1f)me.animateTo(cell.pos,tween(140,easing=LinearEasing))
    }
    val phase=when(repo.studioTimeMode){"day","sunset","night"->repo.studioTimeMode;else->when(clock.hour){in 6..16->"day";in 17..19->"sunset";else->"night"}}
    val background=when(phase){"night"->R.drawable.studio_room_night;"sunset"->R.drawable.studio_room_sunset;else->R.drawable.studio_room_day}
    val userAvatar = AndroidPixelAvatar.fromId(repo.userAvatarId)
    val pulseTransition = rememberInfiniteTransition(label = "onlinePulse")
    val livePulse by pulseTransition.animateFloat(
        initialValue = 1f,
        targetValue = 0.45f,
        animationSpec = infiniteRepeatable(tween(1200), RepeatMode.Reverse),
        label = "pulseAlpha"
    )
    Column(Modifier.fillMaxSize().clipToBounds()){
        if(visible && !compact){
            Row(
                Modifier.fillMaxWidth().heightIn(min=42.dp).background(palette.surfaceVariant)
                    .semantics { contentDescription = "工作室顶栏" }
                    .padding(horizontal=6.dp, vertical=3.dp),
                verticalAlignment=Alignment.CenterVertically,
                horizontalArrangement=Arrangement.spacedBy(8.dp)
            ){
                Box(
                    modifier = Modifier.clickable { repo.showAccountCenter = true }.semantics { contentDescription = "登录中心" },
                    contentAlignment = Alignment.BottomEnd
                ) {
                    PixelAvatarBox(avatar = userAvatar, initial = actorName, modifier = Modifier.size(34.dp))
                    Box(
                        Modifier.size(9.dp).clip(StudioPixel)
                            .background(if (repo.isRealtimeConnected) Color(0xFF22C55E) else Color(0xFF94A3B8))
                            .alpha(if (repo.isRealtimeConnected) livePulse else 1f)
                    )
                }
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(1.dp)){
                    AnimatedContent(
                        targetState = taskStatus,
                        transitionSpec = { (fadeIn(tween(180)) + slideInVertically { it / 3 }).togetherWith(fadeOut(tween(140)) + slideOutVertically { -it / 3 }) },
                        label = "studioStatusTicker"
                    ) { statusText ->
                        Text(statusText, fontSize = 12.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                        Text(
                            if(repo.isRealtimeConnected) "在线" else "本地",
                            fontSize = 9.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = if(repo.isRealtimeConnected) Color(0xFF16A34A) else palette.onSurfaceVariant
                        )
                        val subInfo = buildString {
                            if (guests.isNotEmpty()) append("家庭在线 ${guests.size} 人")
                            else append(repo.activeFamily?.name?.ifBlank { "单人工作室" } ?: "单人工作室")
                            if (todayOpen > 0) append(" · 今日 $todayOpen 提醒")
                        }
                        Text(subInfo, fontSize = 10.sp, color = palette.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }
                TextButton(onClick={repo.showGlobalSettings=true},modifier=Modifier.heightIn(min=36.dp),contentPadding=PaddingValues(horizontal=8.dp,vertical=2.dp)){
                    Text("设置",fontSize=12.sp,fontWeight=FontWeight.SemiBold)
                }
            }
        }
        BoxWithConstraints(Modifier.weight(1f).fillMaxWidth().background(palette.background).clipToBounds(),contentAlignment=Alignment.Center){
            if(visible && maxHeight>0.dp && maxWidth>0.dp){
                val sceneWidth=minOf(maxWidth,maxHeight*(480f/336f))
                val sceneHeight=sceneWidth*(336f/480f)
                Box(Modifier.size(sceneWidth,sceneHeight).clipToBounds()){
                    Image(painterResource(background),contentDescription="工作室像素场景",modifier=Modifier.fillMaxSize(),contentScale=ContentScale.FillBounds)
                    Canvas(Modifier.fillMaxSize().pointerInput(visible){
                        detectTapGestures(
                            onTap = { tap ->
                                val x=tap.x/size.width*480f;val y=tap.y/size.height*336f
                                val r=ai.value
                                if(abs(x-r.x)<20&&y in (r.y-40)..(r.y+12)){openRoom("ai");return@detectTapGestures}
                                val g=guests.values.firstOrNull{val pos=sceneZone(it.zone).other.pos;abs(x-pos.x)<20&&y in (pos.y-40)..(pos.y+12)}
                                if(g!=null){focusedGuest=g;return@detectTapGestures}
                                val zone=sceneZones.firstOrNull{x>=it.left&&x<=it.right&&y>=it.top&&y<=it.bottom}
                                if(zone!=null){selfTarget=zone.other;openRoom(zone.key)}
                                else {val cell=cellAt(Offset(x,y));if(walkable(cell))selfTarget=cell}
                            },
                            onLongPress = { tap ->
                                val x=tap.x/size.width*480f;val y=tap.y/size.height*336f
                                val zone=sceneZones.firstOrNull{x>=it.left&&x<=it.right&&y>=it.top&&y<=it.bottom}
                                if(zone!=null && zone.key in setOf("reminders","ledger","wiki","kitchen")){
                                    quickActionRoom = if(zone.key=="reminders") "today" else zone.key
                                }
                            }
                        )
                    }){
                        drawIntoCanvas{composeCanvas->
                            val cv=composeCanvas.nativeCanvas
                            cv.save();cv.scale(size.width/480f,size.height/336f)
                            fun rect(x:Float,y:Float,w:Float,h:Float,color:String){
                                paint.color=AndroidColor.parseColor(color);paint.isAntiAlias=false;cv.drawRect(x,y,x+w,y+h,paint)
                            }
                            fun caption(str:String,x:Float,y:Float,color:String="#FFF5DF"){
                                val label=str.take(18);textPaint.color=AndroidColor.parseColor(color);textPaint.textSize=11f;textPaint.textAlign=Paint.Align.CENTER
                                textPaint.setShadowLayer(2f,1f,1f,AndroidColor.BLACK);cv.drawText(label,x.coerceIn(40f,440f),y,textPaint);textPaint.clearShadowLayer()
                            }
                            fun human(pos:Offset,name:String,robot:Boolean,accent:String="#D39A51"){
                                val x=pos.x.roundToInt().toFloat();val y=pos.y.roundToInt().toFloat()
                                rect(x-10,y+1,20f,3f,"#633C1E")
                                if(robot){
                                    // Iconic Chat-Header Chibi Pixel "小墨" (matches StudioGlyph("ai") 8x8 @ 3px/u)
                                    val u = 3f
                                    val ox = x - 4f * u
                                    val oy = y - 8f * u - 1f
                                    val eyeHex = if (busy) "#86EFAC" else "#7DAA75"
                                    val rows = listOf(
                                        "00111100",
                                        "01111110",
                                        "11222211",
                                        "12433421",
                                        "12222221",
                                        "11111111",
                                        "01000010",
                                        "01000010"
                                    )
                                    rows.forEachIndexed { ry, row ->
                                        row.forEachIndexed { rx, ch ->
                                            val col = when(ch) {
                                                '1' -> "#2B2016"
                                                '2' -> "#D39A51"
                                                '3' -> eyeHex
                                                '4' -> "#1C140D"
                                                else -> null
                                            }
                                            if (col != null) rect(ox + rx * u, oy + ry * u, u, u, col)
                                        }
                                    }
                                    rect(ox + 2 * u, oy + u, u, 1f, "#524030")
                                    rect(ox + 3 * u, oy + 3 * u, 1f, 1f, "#ECFCCB")
                                    rect(ox + 4 * u, oy + 3 * u, 1f, 1f, "#ECFCCB")
                                    if(activeZone=="ai"){rect(x-10,oy+15,20f,3f,"#DFBA83");rect(x-8,oy+15,3f,1f,"#6B513A");rect(x+2,oy+15,3f,1f,"#6B513A")}
                                    else if(activeZone=="wiki"){rect(x+11,oy+9,8f,7f,"#FEF3C7")}
                                    else if(activeZone=="kitchen"){rect(x-8,oy-5,16f,4f,"#FFF5DF");rect(x-9,oy-10,18f,5f,"#F8FAFC")}
                                    else if(activeZone=="ledger"){rect(x+11,oy+10,8f,6f,"#FBBF24")}
                                }else{
                                    rect(x-8,y-29,16f,9f,"#3D3024");rect(x-6,y-22,12f,10f,"#FCD5B5");rect(x-4,y-21,2f,3f,"#2B2016");rect(x+2,y-21,2f,3f,"#2B2016")
                                    rect(x-8,y-12,16f,9f,accent);rect(x-5,y-3,4f,6f,"#40515A");rect(x+1,y-3,4f,6f,"#40515A")
                                }
                                caption(name,x,y+14)
                            }
                            for(z in sceneZones.filter{it.key!="lounge"}){
                                val (bText, bAlert) = badgeForRoom(z.key)
                                val zoneLabel = if (bText.isNotBlank() && z.key in setOf("reminders","ledger","kitchen","wiki")) "${z.label}·$bText" else z.label
                                caption(zoneLabel,(z.left+z.right)/2,z.top-3, if (bAlert) "#FCA5A5" else "#FFF5DF")
                            }
                            human(me.value,actorName,false,"#7DAA75")
                            if(selfEchoLabel.isNotBlank())caption(selfEchoLabel,me.value.x,me.value.y-36,"#BBF7D0")
                            guests.values.forEach{g->human(sceneZone(g.zone).other.pos,g.name,false,"#D39A51")}
                            if(visitor)human(sceneZone("mcp").other.pos,"MCP访客",false,"#6BB3FA")
                            human(ai.value,"小墨 AI",true)
                            if(toolLabel.isNotBlank()&&!returning)caption(toolLabel,ai.value.x,ai.value.y-32)
                            cv.restore()
                        }
                    }
                }
            }
        }
        if(visible && !compact){
            Row(Modifier.fillMaxWidth().padding(horizontal=5.dp,vertical=3.dp),horizontalArrangement=Arrangement.spacedBy(4.dp)){
                listOf("today" to "今天","ledger" to "记账","wiki" to "知识库","kitchen" to "小厨房").forEach{(key,name)->
                    val (badge, alert) = badgeForRoom(key)
                    Row(
                        Modifier.weight(1f).heightIn(min=34.dp)
                            .background(palette.surface,StudioPixel)
                            .border(1.5.dp,if(alert) palette.error else palette.outline,StudioPixel)
                            .combinedClickable(onClick={openRoom(key)}, onLongClick={quickActionRoom=key})
                            .padding(horizontal=3.dp, vertical=4.dp),
                        horizontalArrangement=Arrangement.spacedBy(3.dp, Alignment.CenterHorizontally),
                        verticalAlignment=Alignment.CenterVertically
                    ){
                        StudioGlyph(key,Modifier.size(14.dp))
                        Text(name,fontSize=11.sp,fontWeight=FontWeight.Bold,maxLines=1)
                        if(badge.isNotBlank() && badge != "清零" && badge != "本月记账" && badge != "笔记"){
                            Text(badge,fontSize=9.sp,fontWeight=FontWeight.SemiBold,color=if(alert) palette.error else palette.primary,maxLines=1,overflow=TextOverflow.Ellipsis)
                        }
                    }
                }
            }
        }
    }
    quickActionRoom?.let { roomKey ->
        val (title, actions) = when (roomKey) {
            "today" -> "今天 · 快捷直达" to listOf(
                "➕ 新建提醒" to { openRoom("today", "add") },
                "📅 打开日历" to { openRoom("today", "calendar") },
                "💌 家庭提醒中心" to { repo.showFamilyReminderCenter = true },
                "✨ 问小墨今天安排" to { repo.askXiaomoFromRoom(InkTab.TODAY) }
            )
            "ledger" -> "记账 · 快捷直达" to listOf(
                "➕ 记一笔" to { openRoom("ledger", "add") },
                "📊 本月统计" to { openRoom("ledger", "stats") },
                "💳 资产与账户" to { openRoom("ledger", "assets") },
                "✨ 让小墨分析账单" to { repo.askXiaomoFromRoom(InkTab.LEDGER) }
            )
            "wiki" -> "知识库 · 快捷直达" to listOf(
                "➕ 新建笔记" to { openRoom("wiki", "new") },
                "📚 浏览全部笔记" to { openRoom("wiki") },
                "✨ 让小墨检索知识库" to { repo.askXiaomoFromRoom(InkTab.WIKI) }
            )
            else -> "小厨房 · 快捷直达" to listOf(
                "🍽️ 翻看菜单" to { openRoom("kitchen", "menu") },
                "📝 今日点单" to { openRoom("kitchen", "orders") },
                "💭 想吃心愿" to { openRoom("kitchen", "wishes") },
                "✨ 让小墨推荐今晚吃啥" to { repo.askXiaomoFromRoom(InkTab.KITCHEN) }
            )
        }
        AlertDialog(
            onDismissRequest = { quickActionRoom = null },
            title = { Text(title, fontWeight = FontWeight.Bold, fontSize = 16.sp) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    actions.forEach { (label, act) ->
                        OutlinedButton(
                            onClick = { quickActionRoom = null; act() },
                            modifier = Modifier.fillMaxWidth().heightIn(min = 42.dp),
                            shape = StudioPixel
                        ) { Text(label) }
                    }
                }
            },
            confirmButton = { TextButton(onClick = { quickActionRoom = null }) { Text("关闭") } }
        )
    }
    focusedGuest?.let{ guest->
        AlertDialog(onDismissRequest={focusedGuest=null},title={Text(guest.name)},text={Column(verticalArrangement=Arrangement.spacedBy(8.dp)){Text(guest.status.ifBlank{"在线室友"})
            Button(
                onClick = {
                    repo.familyReminderDraft = DirectFamilyReminderDraft(recipient = guest.id)
                    repo.showFamilyReminderCenter = true
                    focusedGuest = null
                },
                modifier = Modifier.fillMaxWidth().heightIn(min = 44.dp),
                shape = StudioPixel
            ) { Text("💌 给 TA 发一条提醒") }
            OutlinedButton(
                onClick = { openRoom("kitchen", "orders"); focusedGuest = null },
                modifier = Modifier.fillMaxWidth().heightIn(min = 44.dp),
                shape = StudioPixel
            ) { Text("🍲 看看共享小厨房") }
            listOf("👋 拍一拍" to "👋 拍了拍你","🍜 催饭" to "🍜 今晚吃啥呀","☕ 辛苦了" to "☕ 辛苦啦","❤️ 比心" to "❤️ 比心").forEach{(label,emoji)->
                OutlinedButton(onClick={scope.launch{InkordHubApi.sendFamilyPoke(repo,guest.id,emoji)};focusedGuest=null},modifier=Modifier.fillMaxWidth().heightIn(min=44.dp),shape=StudioPixel){Text(label)}
            }
        }},confirmButton={TextButton(onClick={focusedGuest=null}){Text("关闭")}})
    }
}
