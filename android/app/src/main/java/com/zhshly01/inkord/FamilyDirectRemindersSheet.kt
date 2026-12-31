package com.zhshly01.inkord

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import kotlinx.coroutines.launch
import java.util.UUID

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun FamilyDirectRemindersSheet(repo: InkordRepository, onDismiss: () -> Unit) {
    val scope=rememberCoroutineScope()
    var tab by remember { mutableIntStateOf(0) }
    var recipient by remember { mutableStateOf("") }
    var title by remember { mutableStateOf("") }
    var note by remember { mutableStateOf("") }
    var day by remember { mutableStateOf("") }
    var time by remember { mutableStateOf("") }
    var clientId by remember { mutableStateOf(UUID.randomUUID().toString()) }
    var feedback by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var choosing by remember { mutableStateOf(false) }
    val members=repo.activeFamily?.members.orEmpty().filter { it.userId != repo.hubUser?.id }
    val draft=repo.familyReminderDraft
    LaunchedEffect(draft?.id, repo.activeFamily?.id) {
        if(draft!=null){
            title=draft.title;note=draft.note;day=draft.dueDate;time=draft.dueTime
            val matches=members.filter { it.userId==draft.recipient || it.displayName==draft.recipient || it.username==draft.recipient }
            recipient=matches.singleOrNull()?.userId ?: members.singleOrNull()?.userId.orEmpty()
            repo.familyReminderDraft=null;tab=0;clientId=UUID.randomUUID().toString()
        } else if(recipient.isEmpty()) recipient=members.singleOrNull()?.userId.orEmpty()
        InkordHubApi.loadDirectFamilyReminders(repo)
    }
    val rows=repo.visibleDirectFamilyReminders.filter { if(tab==0) it.senderId==repo.hubUser?.id else it.recipientId==repo.hubUser?.id }
    fun changeDraft() { clientId=UUID.randomUUID().toString() }
    Dialog(onDismissRequest={if(!busy)onDismiss()}, properties=DialogProperties(usePlatformDefaultWidth=false,decorFitsSystemWindows=false)) {
        Scaffold(modifier=Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background).safeDrawingPadding().imePadding(),
            contentWindowInsets=WindowInsets(0,0,0,0),
            topBar={CenterAlignedTopAppBar(title={Text("家庭互发提醒",fontWeight=FontWeight.Bold)},actions={TextButton(onClick=onDismiss,enabled=!busy){Text("完成")}})}) { pad ->
            Column(Modifier.fillMaxSize().padding(pad).consumeWindowInsets(pad).padding(horizontal=14.dp)) {
                InkSegmentedControl(listOf("发给对方","收到的提醒"),tab,onSelect={tab=it},modifier=Modifier.padding(vertical=8.dp))
                Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(bottom=24.dp),verticalArrangement=Arrangement.spacedBy(12.dp)) {
                    Text("私人提醒不共享，仅显示主动互发的事项。",fontSize=12.sp,color=MaterialTheme.colorScheme.onSurfaceVariant)
                    if(tab==0 && members.isNotEmpty()){
                        InkGroupCard(title="给家人发提醒") {
                            Box {
                                OutlinedButton(onClick={choosing=true},enabled=!busy,shape=StudioPixel){Text(members.firstOrNull{it.userId==recipient}?.displayName ?: "选择接收人")}
                                DropdownMenu(expanded=choosing,onDismissRequest={choosing=false}){
                                    members.forEach{m->DropdownMenuItem(text={Text(m.displayName.ifBlank{m.username})},onClick={recipient=m.userId;choosing=false;changeDraft()})}
                                }
                            }
                            OutlinedTextField(title,{title=it;changeDraft()},label={Text("提醒标题")},enabled=!busy,modifier=Modifier.fillMaxWidth())
                            OutlinedTextField(note,{note=it;changeDraft()},label={Text("备注（可选）")},enabled=!busy,modifier=Modifier.fillMaxWidth())
                            OutlinedTextField(day,{day=it;changeDraft()},label={Text("日期 YYYY-MM-DD（可选）")},enabled=!busy,singleLine=true,modifier=Modifier.fillMaxWidth())
                            OutlinedTextField(time,{time=it;changeDraft()},label={Text("时间 HH:mm（可选）")},enabled=!busy,singleLine=true,modifier=Modifier.fillMaxWidth())
                            Button(onClick={busy=true;scope.launch{
                                val result=InkordHubApi.sendDirectFamilyReminder(repo,recipient,title,note,day,time,clientId)
                                feedback=result.second;if(result.first){title="";note="";day="";time="";changeDraft()};busy=false
                            }},enabled=!busy&&title.isNotBlank()&&recipient.isNotBlank(),shape=StudioPixel,modifier=Modifier.fillMaxWidth().heightIn(min=44.dp)){Text(if(busy)"处理中…" else "确认发送")}
                        }
                    }
                    if(feedback.isNotBlank())Text(feedback,fontSize=12.sp)
                    if(repo.directFamilyReminderError.isNotBlank())Text(repo.directFamilyReminderError,fontSize=12.sp,color=MaterialTheme.colorScheme.onSurfaceVariant)
                    TextButton(onClick={scope.launch{InkordHubApi.loadDirectFamilyReminders(repo)}},enabled=!busy){Text("刷新记录")}
                    if(rows.isEmpty())Text(if(tab==0)"暂无发送记录" else "暂无收到的提醒",color=MaterialTheme.colorScheme.onSurfaceVariant)
                    rows.forEach{r->
                        InkGroupCard {
                            Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                                Text(r.title,fontWeight=FontWeight.Bold,modifier=Modifier.weight(1f));Text(if(r.done)"已完成" else "待完成",fontSize=12.sp)
                            }
                            Text((if(tab==0)"发给 "+r.recipientName else "来自 "+r.senderName)+if(r.dueDate.isBlank())"" else " · "+r.dueDate+" "+r.dueTime,fontSize=12.sp,color=MaterialTheme.colorScheme.onSurfaceVariant)
                            if(r.note.isNotBlank())Text(r.note,fontSize=14.sp)
                            if(tab==1 && !r.done)OutlinedButton(onClick={busy=true;scope.launch{val result=InkordHubApi.completeDirectFamilyReminder(repo,r);feedback=result.second;busy=false}},enabled=!busy,shape=StudioPixel,modifier=Modifier.heightIn(min=44.dp)){Text("标记完成")}
                        }
                    }
                    if(repo.directFamilyReminderHasMore)TextButton(onClick={scope.launch{InkordHubApi.loadDirectFamilyReminders(repo,more=true)}},enabled=!busy){Text("加载更多")}
                }
            }
        }
    }
}
