import SwiftUI
import UIKit

// MARK: - Login, Cloud Sync & Family Connection Center (Replaces Legacy Personal Center)

struct AccountCenterView: View {
    @ObservedObject var engine: InkordEngine
    @ObservedObject var hub: InkordHubManager
    @Environment(\.dismiss) private var dismiss

    // Auth form
    @State private var authMode: Int = 0 // 0 = 登录, 1 = 注册, 2 = 忘记密码
    @State private var usernameInput = ""
    @State private var displayNameInput = ""
    @State private var passwordInput = ""
    @State private var emailInput = ""
    @State private var inviteCodeInput = ""
    @State private var showServerEditor = false

    // Family alerts
    @State private var showCreateFamilyAlert = false
    @State private var newFamilyName = ""
    @State private var showJoinFamilyAlert = false
    @State private var joinCodeInput = ""

    // Profile editor
    @State private var showProfileSheet = false
    @State private var editDisplayName = ""
    @State private var editEmail = ""
    @State private var editCurrentPw = ""
    @State private var editNewPw = ""

    var body: some View {
        NavigationStack {
            Group {
                if hub.isLoggedIn, let user = hub.currentUser {
                    loggedInContent(user: user)
                } else {
                    guestAuthContent
                }
            }
            .navigationTitle("登录中心")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.studioPanel, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .task {
                await hub.fetchCapabilities()
                if hub.isLoggedIn {
                    await hub.refreshMe()
                    if hub.currentUser?.isOwner == true {
                        await hub.loadAdminPanel()
                    }
                }
            }
            .alert("创建家庭", isPresented: $showCreateFamilyAlert) {
                TextField("家庭名称（如 我们的小家）", text: $newFamilyName)
                Button("取消", role: .cancel) {}
                Button("创建") {
                    Task {
                        if await hub.createFamily(name: newFamilyName.isEmpty ? "我的家庭" : newFamilyName) {
                            hub.startFamilyRealtime(engine: engine)
                            engine.showToast("已创建家庭，复制加入码发给家人即可实时组队")
                        }
                    }
                }
            }
            .alert("加入家庭", isPresented: $showJoinFamilyAlert) {
                TextField("输入 6 位家庭加入码", text: $joinCodeInput)
                    .textInputAutocapitalization(.characters)
                Button("取消", role: .cancel) {}
                Button("加入") {
                    Task {
                        if await hub.joinFamily(code: joinCodeInput) {
                            await hub.syncAllSharedBooks(engine: engine, silent: true)
                            await hub.syncFamilyKitchen(kitchen: engine.kitchenStore, engine: engine, silent: true)
                            hub.startFamilyRealtime(engine: engine)
                            engine.showToast("已加入家庭并开启实时同步")
                        } else if let err = hub.statusError {
                            engine.showToast(err)
                        }
                    }
                }
            }
            .sheet(isPresented: $showProfileSheet) { profileEditorSheet }
        }
    }

    // MARK: - Guest Login / Register View

    private var guestAuthContent: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: "person.2.wave.2.fill")
                            .font(.title3)
                        Text("墨序账号与家庭连接中心")
                            .font(.headline)
                    }
                    Text("不登录也可 100% 离线使用记账、AI、知识库与小厨房；登录账号后可开启个人云同步，并与家人组队共享指定账本与小厨房。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)

                StudioSegmented(selection: $authMode, choices: [(0, "登录"), (1, "注册账号"), (2, "忘记密码")])
            }

            Section("我的像素头像") {
                PixelAvatarPickerStrip(selected: engine.userAvatar, initial: "墨") { avatar in
                    engine.setUserAvatar(avatar)
                }
            }

            if authMode == 0 {
                Section("账号密码登录") {
                    TextField("用户名或绑定邮箱", text: $usernameInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("密码", text: $passwordInput)

                    if let err = hub.statusError {
                        Text(err).font(.caption).foregroundStyle(.red)
                    }

                    Button {
                        Task {
                            if await hub.login(identifier: usernameInput, password: passwordInput) {
                                engine.showToast("登录成功，欢迎回来")
                                if hub.activeFamily != nil {
                                    await hub.syncAllSharedBooks(engine: engine, silent: true)
                                    await hub.syncFamilyKitchen(kitchen: engine.kitchenStore, engine: engine, silent: true)
                                    hub.startFamilyRealtime(engine: engine)
                                }
                            }
                        }
                    } label: {
                        HStack {
                            if hub.isBusy { ProgressView().padding(.trailing, 4) }
                            Text(hub.isBusy ? "正在登录…" : "登录")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(InkPrimaryButtonStyle(compact: true))
                    .listRowBackground(Color.clear)
                    .disabled(hub.isBusy || usernameInput.isEmpty || passwordInput.isEmpty)
                }
            } else if authMode == 1 {
                Section("注册新账号") {
                    TextField("用户名（2~24位，用于登录）", text: $usernameInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("昵称（家庭中显示的名字，可选）", text: $displayNameInput)
                    SecureField("设置密码（至少 6 位）", text: $passwordInput)
                    TextField("密保邮箱号（仅用于忘记密码核对）", text: $emailInput)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("注册邀请码（如 INK-XXXXXX）", text: $inviteCodeInput)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    Text("邮箱无需接收邮件或联网验证，仅作为日后忘记密码时的身份核对凭证。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    if let err = hub.statusError {
                        Text(err).font(.caption).foregroundStyle(.red)
                    }

                    Button {
                        Task {
                            let ok = await hub.register(
                                username: usernameInput,
                                password: passwordInput,
                                displayName: displayNameInput.isEmpty ? usernameInput : displayNameInput,
                                email: emailInput,
                                inviteCode: inviteCodeInput
                            )
                            if ok {
                                engine.showToast("注册成功并已登录")
                            }
                        }
                    } label: {
                        HStack {
                            if hub.isBusy { ProgressView().padding(.trailing, 4) }
                            Text(hub.isBusy ? "正在注册…" : "注册并登录")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(InkPrimaryButtonStyle(compact: true))
                    .listRowBackground(Color.clear)
                    .disabled(hub.isBusy || usernameInput.isEmpty || passwordInput.count < 6 || emailInput.isEmpty || inviteCodeInput.isEmpty)
                }
            } else {
                Section("忘记密码（邮箱号验证重置）") {
                    TextField("注册时的用户名", text: $usernameInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("注册时绑定的邮箱号", text: $emailInput)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("设置新密码（至少 6 位）", text: $passwordInput)

                    if let err = hub.statusError {
                        Text(err).font(.caption).foregroundStyle(.red)
                    }

                    Button {
                        Task {
                            let res = await hub.resetPassword(
                                username: usernameInput,
                                email: emailInput,
                                newPassword: passwordInput
                            )
                            engine.showToast(res.message)
                            if res.ok {
                                authMode = 0
                                passwordInput = ""
                            }
                        }
                    } label: {
                        HStack {
                            if hub.isBusy { ProgressView().padding(.trailing, 4) }
                            Text(hub.isBusy ? "正在验证重置…" : "验证邮箱号并重置密码")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(InkPrimaryButtonStyle(compact: true))
                    .listRowBackground(Color.clear)
                    .disabled(hub.isBusy || usernameInput.isEmpty || emailInput.isEmpty || passwordInput.count < 6)
                }
            }

            Section("连接中心地址") {
                DisclosureGroup(isExpanded: $showServerEditor) {
                    TextField("https://your-inkord-hub.example.com", text: $hub.serverURLString)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.caption.monospaced())
                    Button("恢复默认地址") {
                        hub.serverURLString = InkordConfig.baseURL.absoluteString
                    }
                    .font(.caption)
                } label: {
                    HStack {
                        Text("服务器")
                        Spacer()
                        Text(hub.serverURLString)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.studioFloor)
    }

    // MARK: - Logged-In Account + Cloud Sync + Family Hub

    private func loggedInContent(user: HubUser) -> some View {
        List {
            // 1. User Profile Card
            Section {
                HStack(spacing: 12) {
                    PixelAvatarView(avatar: engine.userAvatar, initial: user.avatarInitial, size: 50)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(user.displayName)
                                .font(.headline)
                            Text(user.isOwner ? "站主" : "成员")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(user.isOwner ? Color.orange : Color.blue)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background((user.isOwner ? Color.orange : Color.blue).opacity(0.14), in: StudioPixelShape())
                        }
                        Text("@\(user.username)\(user.email.isEmpty ? " · 未绑定密保邮箱" : " · \(user.email)")")
                            .font(.caption)
                            .foregroundStyle(user.email.isEmpty ? Color.orange : Color.secondary)
                    }
                    Spacer()
                    Button("编辑") {
                        editDisplayName = user.displayName
                        editEmail = user.email
                        editCurrentPw = ""
                        editNewPw = ""
                        showProfileSheet = true
                    }
                    .font(.caption.weight(.semibold))
                }
                .padding(.vertical, 4)

                VStack(alignment: .leading, spacing: 6) {
                    Text("更换像素头像")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    PixelAvatarPickerStrip(selected: engine.userAvatar, initial: user.avatarInitial) { avatar in
                        engine.setUserAvatar(avatar)
                    }
                }
                .padding(.vertical, 2)
            }

            // 2. Personal Cloud Backup Sync + Scheduled Auto Sync
            Section {
                Toggle("定时自动同步到服务器", isOn: $hub.autoCloudSyncEnabled)
                    .onChange(of: hub.autoCloudSyncEnabled) { _, on in
                        if on {
                            hub.startAutoSyncScheduler(engine: engine)
                            Task { await hub.checkAndRunScheduledBackup(engine: engine) }
                        } else {
                            hub.stopAutoSyncScheduler()
                        }
                    }

                if hub.autoCloudSyncEnabled {
                    StudioSegmented(selection: $hub.autoCloudSyncMode, choices: [("daily", "每天定时"), ("interval", "按间隔小时")])

                    if hub.autoCloudSyncMode == "daily" {
                        DatePicker(
                            "每日同步时间",
                            selection: Binding(
                                get: {
                                    var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
                                    comps.hour = hub.autoCloudSyncHour
                                    comps.minute = hub.autoCloudSyncMinute
                                    return Calendar.current.date(from: comps) ?? Date()
                                },
                                set: { d in
                                    let comps = Calendar.current.dateComponents([.hour, .minute], from: d)
                                    hub.autoCloudSyncHour = comps.hour ?? 22
                                    hub.autoCloudSyncMinute = comps.minute ?? 0
                                }
                            ),
                            displayedComponents: .hourAndMinute
                        )
                    } else {
                        Picker("同步间隔", selection: $hub.autoCloudSyncIntervalHours) {
                            Text("每 1 小时").tag(1)
                            Text("每 3 小时").tag(3)
                            Text("每 6 小时").tag(6)
                            Text("每 12 小时").tag(12)
                            Text("每 24 小时").tag(24)
                        }
                    }
                }

                Button {
                    Task { _ = await hub.pushPersonalBackup(engine: engine) }
                } label: {
                    Label("立即上传备份到服务器", systemImage: "icloud.and.arrow.up")
                }
                .disabled(hub.isSyncing)

                Button {
                    Task { _ = await hub.pullPersonalBackup(engine: engine) }
                } label: {
                    Label("从服务器拉取恢复个人数据", systemImage: "icloud.and.arrow.down")
                }
                .disabled(hub.isSyncing)

                if let last = hub.lastAutoSyncAt ?? hub.lastSyncAt {
                    LabeledContent("上次同步", value: "\(InkordFmt.todayString(last)) \(InkordFmt.hmString(last))")
                }
            } header: {
                Text("个人云同步")
            } footer: {
                Text("支持按设定时间自动同步账单、提醒事项（含循环周期）、今日待办、AI 长期记忆与小厨房至服务器；App 前台运行或切回前台到达设定时刻即自动触发，账号间严格私有隔离。")
            }

            // 3. Family Connection Hub
            Section {
                if hub.families.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("尚未加入任何家庭")
                            .font(.subheadline.weight(.semibold))
                        Text("创建家庭生成 6 位加入码发给家人，即可共同维护指定的共享账本和家庭小厨房。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 10) {
                            Button("创建家庭") {
                                newFamilyName = "\(user.displayName)的家"
                                showCreateFamilyAlert = true
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(InkPrimaryButtonStyle(compact: true))

                            Button("输入加入码") {
                                joinCodeInput = ""
                                showJoinFamilyAlert = true
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(StudioOutlineButtonStyle())
                            .tint(.primary)
                        }
                    }
                    .padding(.vertical, 4)
                } else {
                    if hub.families.count > 1 {
                        Picker("当前协同家庭", selection: $hub.activeFamilyId) {
                            ForEach(hub.families) { f in
                                Text(f.name).tag(f.id)
                            }
                        }
                    }

                    if let fam = hub.activeFamily {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(fam.name).font(.headline)
                                    if hub.isRealtimeConnected {
                                        Text("实时在线")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.green)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.green.opacity(0.14), in: StudioPixelShape())
                                    }
                                }
                                Text("成员 \(fam.members.count) 人 · 共享账本 \(fam.sharedBooks.count) 个")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if !fam.joinCode.isEmpty {
                                Button {
                                    UIPasteboard.general.string = fam.joinCode
                                    engine.showToast("已复制家庭加入码：\(fam.joinCode)")
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(fam.joinCode)
                                            .font(.caption.bold().monospaced())
                                        Image(systemName: "doc.on.doc")
                                            .font(.caption2)
                                    }
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(Color.primary.opacity(0.08), in: StudioPixelShape())
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        // Members list
                        ForEach(fam.members) { m in
                            HStack {
                                Text(m.displayName)
                                    .font(.subheadline)
                                Text("@\(m.username)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                if m.role == "owner" {
                                    Text("创建者")
                                        .font(.caption2)
                                        .foregroundStyle(.orange)
                                }
                            }
                        }

                        // Shared Kitchen toggle + sync
                        Toggle("与「\(fam.name)」共享小厨房", isOn: $hub.familyKitchenSyncEnabled)

                        // Family Shared AI API Key
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Label("家庭共享 AI API Key", systemImage: "sparkles")
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                if let ai = hub.familyAIConfig, ai.enabled {
                                    Text("已开启")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(.green)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Color.green.opacity(0.14), in: StudioPixelShape())
                                } else {
                                    Text("未开启")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            if let ai = hub.familyAIConfig, ai.enabled {
                                Text("模型：\(ai.model.isEmpty ? ai.provider : ai.model) · Key：\(ai.maskedKey)\(ai.updatedBy.isEmpty ? "" : "（由 \(ai.updatedBy) 共享）")")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                HStack(spacing: 8) {
                                    Button("使用家庭共享 Key") {
                                        hub.applyFamilyAIConfigToLocal(ai)
                                        engine.showToast("已切换到家庭共享 AI 配置")
                                    }
                                    .font(.caption.weight(.semibold))
                                    .buttonStyle(StudioOutlineButtonStyle())
                                    .controlSize(.mini)

                                    Button("停止共享", role: .destructive) {
                                        Task {
                                            let (_, msg) = await hub.pushFamilyAIConfig(enabled: false)
                                            engine.showToast(msg)
                                        }
                                    }
                                    .font(.caption.weight(.semibold))
                                    .buttonStyle(StudioOutlineButtonStyle())
                                    .controlSize(.mini)
                                }
                            } else {
                                Button("将我的 AI Key 共享给家庭成员") {
                                    Task {
                                        let (_, msg) = await hub.pushFamilyAIConfig(enabled: true)
                                        engine.showToast(msg)
                                    }
                                }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(StudioOutlineButtonStyle())
                                .controlSize(.mini)
                            }
                        }
                        .padding(.vertical, 3)

                        Button {
                            Task {
                                await hub.syncAllSharedBooks(engine: engine)
                                if hub.familyKitchenSyncEnabled {
                                    await hub.syncFamilyKitchen(kitchen: engine.kitchenStore, engine: engine)
                                }
                                await hub.loadFamilyAIConfig(autoApply: true)
                                await hub.refreshMe()
                            }
                        } label: {
                            Label(hub.isSyncing ? "正在同步家庭数据…" : "立即同步家庭账本、小厨房与 AI Key", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .disabled(hub.isSyncing)
                        .task {
                            await hub.loadFamilyAIConfig(autoApply: true)
                        }

                        if fam.isOwner {
                            Button("重置家庭加入码") {
                                Task {
                                    await hub.rotateFamilyJoinCode(familyId: fam.id)
                                    engine.showToast("已生成新的家庭加入码")
                                }
                            }
                            .font(.subheadline)
                        }

                        HStack {
                            Button("加入其他家庭") {
                                joinCodeInput = ""
                                showJoinFamilyAlert = true
                            }
                            .font(.caption.weight(.semibold))
                            Spacer()
                            Button("退出当前家庭", role: .destructive) {
                                Task {
                                    await hub.leaveFamily(familyId: fam.id)
                                    engine.showToast("已退出家庭")
                                }
                            }
                            .font(.caption.weight(.semibold))
                        }
                    }
                }
            } header: {
                Text("我的家庭（共享账本与小厨房）")
            }

            // 4. Selective Shared Ledger Books Picker
            if let fam = hub.activeFamily {
                Section {
                    ForEach(engine.snapshot.resolvedBooks) { book in
                        let isShared = hub.sharedBookIds.contains(book.id)
                        Toggle(isOn: Binding(
                            get: { isShared },
                            set: { newVal in
                                Task { await hub.setBookShared(book, shared: newVal, engine: engine) }
                            }
                        )) {
                            HStack(spacing: 8) {
                                LedgerIconBadge(rawIcon: book.icon, name: book.name, size: 24)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(book.name).font(.subheadline)
                                    Text(isShared ? "已共享给「\(fam.name)」" : "仅本机私有")
                                        .font(.caption2)
                                        .foregroundStyle(isShared ? .green : .secondary)
                                }
                            }
                        }
                    }
                } header: {
                    Text("选择要共享给家庭的账本")
                } footer: {
                    Text("只同步你主动开启开关的账本，未勾选的个人账本绝不会共享给其他家庭成员。")
                }
            }

            // 5. Owner Admin: Invites Only (No SMTP needed)
            if user.isOwner {
                Section("站主管理（注册邀请码）") {
                    Button {
                        Task {
                            if let code = await hub.createInviteCode(note: "家人注册邀请码", maxUses: 5) {
                                UIPasteboard.general.string = code
                                engine.showToast("已生成并复制邀请码：\(code)")
                            }
                        }
                    } label: {
                        Label("生成新的注册邀请码（自动复制）", systemImage: "ticket.fill")
                    }

                    ForEach(hub.invites.filter(\.active).prefix(8)) { inv in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(inv.code).font(.subheadline.bold().monospaced())
                                Text("\(inv.note) · 已用 \(inv.uses)/\(inv.maxUses)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("复制") {
                                UIPasteboard.general.string = inv.code
                                engine.showToast("已复制 \(inv.code)")
                            }
                            .font(.caption)
                            .buttonStyle(StudioOutlineButtonStyle())
                            .tint(.primary)
                        }
                        .swipeActions(edge: .trailing) {
                            Button("停用", role: .destructive) {
                                Task { await hub.revokeInviteCode(inv.code) }
                            }
                        }
                    }
                }
            }

            // 5.5 Server URL Editor (Always accessible even when logged in)
            Section("连接中心地址") {
                DisclosureGroup(isExpanded: $showServerEditor) {
                    TextField("https://your-inkord-hub.example.com", text: $hub.serverURLString)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.caption.monospaced())
                    Button("恢复默认地址") {
                        hub.serverURLString = InkordConfig.baseURL.absoluteString
                    }
                    .font(.caption)
                } label: {
                    HStack {
                        Text("服务器")
                        Spacer()
                        Text(hub.serverURLString)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }

            // 6. Logout
            Section {
                Button("退出登录（切回纯本地离线模式）", role: .destructive) {
                    Task {
                        await hub.logout()
                        engine.showToast("已退出登录，本地数据完好保留")
                    }
                }
            }
        }
        .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.studioFloor)
        .refreshable {
            await hub.refreshMe()
            if hub.currentUser?.isOwner == true {
                await hub.loadAdminPanel()
            }
        }
    }

    private var profileEditorSheet: some View {
        NavigationStack {
            Form {
                Section("显示昵称") {
                    TextField("昵称", text: $editDisplayName)
                }
                Section {
                    TextField("绑定或修改密保邮箱（如 name@example.com）", text: $editEmail)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("密保邮箱")
                } footer: {
                    Text("无需收信验证，仅在忘记密码时核对用户名与邮箱号。")
                }
                Section("修改密码（留空不改）") {
                    SecureField("当前密码", text: $editCurrentPw)
                    SecureField("新密码（至少 6 位）", text: $editNewPw)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.studioFloor)
            .navigationTitle("编辑账号资料")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.studioPanel, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { showProfileSheet = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        Task {
                            let res = await hub.updateProfile(
                                displayName: editDisplayName,
                                email: editEmail,
                                currentPassword: editCurrentPw.isEmpty ? nil : editCurrentPw,
                                newPassword: editNewPw.isEmpty ? nil : editNewPw
                            )
                            engine.showToast(res.message)
                            if res.ok { showProfileSheet = false }
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
