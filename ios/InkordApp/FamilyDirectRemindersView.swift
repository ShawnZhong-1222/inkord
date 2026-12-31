import SwiftUI

struct FamilyDirectRemindersView: View {
    @ObservedObject var hub: InkordHubManager
    @Environment(\.dismiss) private var dismiss
    @State private var tab = 0
    @State private var recipientId = ""
    @State private var title = ""
    @State private var note = ""
    @State private var date = ""
    @State private var time = ""
    @State private var clientId = UUID().uuidString
    @State private var busy = false
    @State private var feedback = ""
    private var members: [HubFamilyMember] { (hub.activeFamily?.members ?? []).filter { $0.userId != hub.currentUser?.id } }
    private var fingerprint: [String] { [recipientId,title,note,date,time] }
    private var rows: [HubDirectReminder] {
        hub.visibleDirectFamilyReminders.filter { tab == 0 ? $0.senderId == hub.currentUser?.id : $0.recipientId == hub.currentUser?.id }
    }
    private func reminderCaption(_ row: HubDirectReminder) -> String {
        let person = tab == 0 ? "发给 \(row.recipientName)" : "来自 \(row.senderName)"
        guard !row.dueDate.isEmpty else { return person }
        return "\(person) · \(row.dueDate) \(row.dueTime)"
    }
    private func fill() {
        if let draft = hub.familyReminderDraft {
            title=draft.title; note=draft.note; date=draft.dueDate; time=draft.dueTime
            let name=draft.recipient
            let matches=members.filter { $0.userId == name || $0.displayName == name || $0.username == name }
            recipientId=matches.count == 1 ? matches[0].userId : (members.count == 1 ? members[0].userId : "")
            hub.familyReminderDraft=nil
            tab=0
        } else if recipientId.isEmpty && members.count == 1 { recipientId=members[0].userId }
    }
    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                StudioSegmented(selection: $tab, choices: [(0,"发给对方"),(1,"收到的提醒")]).padding(.horizontal,12)
                ScrollView {
                    VStack(alignment:.leading,spacing:12) {
                        Text("双方私人提醒不共享，仅显示主动互发的事项。").font(.caption).foregroundStyle(.secondary)
                        if tab == 0 && !members.isEmpty {
                            VStack(alignment:.leading,spacing:8) {
                                Picker("接收人", selection:$recipientId) {
                                    Text("请选择").tag("")
                                    ForEach(members) { member in Text(member.displayName.isEmpty ? member.username : member.displayName).tag(member.userId) }
                                }
                                TextField("提醒事项",text:$title).textFieldStyle(.roundedBorder)
                                TextField("备注（可选）",text:$note).textFieldStyle(.roundedBorder)
                                TextField("日期 YYYY-MM-DD（可选）",text:$date).textFieldStyle(.roundedBorder)
                                TextField("时间 HH:mm（可选）",text:$time).textFieldStyle(.roundedBorder)
                                Button(busy ? "发送中…" : "确认发送") {
                                    busy=true
                                    Task { let result=await hub.sendDirectFamilyReminder(recipientId:recipientId,title:title,note:note,dueDate:date,dueTime:time,clientId:clientId)
                                        feedback=result.1; if result.0 { title="";note="";date="";time="";clientId=UUID().uuidString };busy=false }
                                }.buttonStyle(StudioOutlineButtonStyle()).disabled(busy || title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || recipientId.isEmpty)
                            }.padding(12).studioTile().disabled(busy)
                        }
                        if !feedback.isEmpty { Text(feedback).font(.caption).foregroundStyle(.secondary) }
                        if !hub.directFamilyReminderError.isEmpty { Text(hub.directFamilyReminderError).font(.caption).foregroundStyle(.secondary) }
                        if rows.isEmpty { Text(tab == 0 ? "暂无发送记录" : "暂无收到的提醒").font(.subheadline).padding(12) }
                        ForEach(rows) { row in
                            VStack(alignment:.leading,spacing:6) {
                                HStack { Text(row.title).font(.headline); Spacer(); Text(row.done ? "已完成" : "待完成").font(.caption.weight(.semibold)) }
                                Text(reminderCaption(row)).font(.caption).foregroundStyle(.secondary)
                                if !row.note.isEmpty { Text(row.note).font(.subheadline) }
                                if tab == 1 && !row.done { Button("标记完成") {
                                    busy=true;Task { let result=await hub.completeDirectFamilyReminder(row);feedback=result.1;busy=false }
                                }.buttonStyle(StudioOutlineButtonStyle()).disabled(busy) }
                            }.padding(12).studioTile()
                        }
                        if hub.directFamilyReminderHasMore { Button("加载更多") { Task { await hub.loadDirectFamilyReminders(more:true) } }.buttonStyle(StudioOutlineButtonStyle()) }
                    }.padding(14).padding(.bottom,24)
                }.refreshable { await hub.loadDirectFamilyReminders() }
            }.background(StudioBrickPaper()).navigationTitle("家庭互发提醒").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.topBarTrailing) { Button("完成") { dismiss() } } }
                .task { fill(); await hub.loadDirectFamilyReminders() }
                .onChange(of:hub.familyReminderDraft?.id) { _,_ in if hub.familyReminderDraft != nil { fill() } }
                .onChange(of:fingerprint) { _,_ in if !busy { clientId=UUID().uuidString } }
        }
    }
}
