import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Unified Reminders View (Merged Today Todos + Reminders + Recurring + Alarm Time)

struct RemindersNativeView: View {
    @ObservedObject var engine: InkordEngine
    var embedded: Bool = false
    @State private var selectedList = "全部"
    @State private var newTitle = ""
    @State private var newRepeatDays: Int = 0
    @State private var newHasTime = false
    @State private var newAlarmTime = Date()
    @State private var customRepeatInput = "3"
    @State private var showCustomRepeatAlert = false
    @State private var showCompleted = false

    // Edit sheet for existing reminder (due date + HH:mm alarm + recurrence + list)
    @State private var editingReminder: PCReminder? = nil
    @State private var editTitle = ""
    @State private var editList = "提醒事项"
    @State private var editHasDueDate = false
    @State private var editDueDate = Date()
    @State private var editHasTime = false
    @State private var editAlarmTime = Date()
    @State private var editRepeatDays = 0

    private let repeatPresets: [(label: String, days: Int)] = [
        ("不重复", 0),
        ("每天", 1),
        ("每 2 天", 2),
        ("每 3 天", 3),
        ("每 7 天（每周）", 7),
        ("每 14 天", 14),
        ("每 30 天", 30)
    ]

    private var allLists: [String] {
        var seen: [String] = ["全部"]
        for r in engine.snapshot.reminders {
            let name = r.list_name.isEmpty ? "提醒事项" : r.list_name
            if !seen.contains(name) { seen.append(name) }
        }
        return seen
    }

    private func repeatBadgeText(_ days: Int) -> String {
        if days <= 0 { return "不重复" }
        if days == 1 { return "每天" }
        return "每 \(days) 天"
    }

    var body: some View {
        let today = InkordFmt.todayString()
        let filtered = engine.snapshot.reminders.filter {
            selectedList == "全部" || ($0.list_name.isEmpty ? "提醒事项" : $0.list_name) == selectedList
        }
        let open = filtered.filter { $0.done == 0 }.sorted { a, b in
            let da = a.due_date.isEmpty ? "9999-99-99" : a.due_date
            let db = b.due_date.isEmpty ? "9999-99-99" : b.due_date
            if da != db { return da < db }
            let ta = a.effectiveDueTime.isEmpty ? "99:99" : a.effectiveDueTime
            let tb = b.effectiveDueTime.isEmpty ? "99:99" : b.effectiveDueTime
            return ta < tb
        }
        let todayOpen = open.filter { $0.isTodayOrOverdue(today: today) }
        let laterOpen = open.filter { !$0.isTodayOrOverdue(today: today) }
        let completed = filtered.filter { $0.done != 0 }

        return ScrollView {
            VStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("提醒事项 (\(open.count))").font(.headline)
                        Spacer()
                        Text("点击条目可设日期、时间与循环")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(allLists, id: \.self) { list in
                                Button(list) { selectedList = list }
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .foregroundStyle(selectedList == list ? Color(.systemBackground) : Color.primary)
                                    .background(selectedList == list ? Color.primary : Color.primary.opacity(0.07), in: Capsule())
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        TextField("新建提醒（如：换鱼缸水 / 14:30 开会）", text: $newTitle)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                        Button("添加") {
                            let t = newTitle
                            let rep = newRepeatDays
                            let timeStr = newHasTime ? InkordFmt.hmString(newAlarmTime) : ""
                            newTitle = ""
                            let targetList = selectedList == "全部" ? "提醒事项" : selectedList
                            let due = (rep > 0 || !timeStr.isEmpty) ? InkordFmt.todayString() : InkordFmt.todayString()
                            Task {
                                await engine.addReminder(
                                    title: t,
                                    listName: targetList,
                                    dueDate: due,
                                    dueTime: timeStr,
                                    repeatEveryDays: rep
                                )
                            }
                        }
                        .buttonStyle(.bordered)
                        .tint(.primary)
                        .disabled(newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    HStack(spacing: 8) {
                        Menu {
                            ForEach(repeatPresets, id: \.days) { preset in
                                Button {
                                    newRepeatDays = preset.days
                                } label: {
                                    if newRepeatDays == preset.days {
                                        Label(preset.label, systemImage: "checkmark")
                                    } else {
                                        Text(preset.label)
                                    }
                                }
                            }
                            Divider()
                            Button {
                                customRepeatInput = newRepeatDays > 0 ? "\(newRepeatDays)" : "3"
                                showCustomRepeatAlert = true
                            } label: {
                                Label("自定义每隔 N 天…", systemImage: "calendar.badge.clock")
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "repeat")
                                    .font(.caption2.weight(.semibold))
                                Text("循环：\(repeatBadgeText(newRepeatDays))")
                                    .font(.caption.weight(.semibold))
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 9))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .foregroundStyle(newRepeatDays > 0 ? Color(.systemBackground) : Color.primary)
                            .background(newRepeatDays > 0 ? Color.primary : Color.primary.opacity(0.07), in: Capsule())
                        }

                        Button {
                            newHasTime.toggle()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: newHasTime ? "bell.fill" : "clock")
                                    .font(.caption2.weight(.semibold))
                                Text(newHasTime ? InkordFmt.hmString(newAlarmTime) : "时间")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .foregroundStyle(newHasTime ? Color(.systemBackground) : Color.primary)
                            .background(newHasTime ? Color.primary : Color.primary.opacity(0.07), in: Capsule())
                        }
                        .buttonStyle(.plain)

                        if newHasTime {
                            DatePicker("", selection: $newAlarmTime, displayedComponents: .hourAndMinute)
                                .labelsHidden()
                                .controlSize(.small)
                        }
                        Spacer()
                    }
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

                // Section 1: 今日事项 (Today + Overdue)
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("今日事项")
                            .font(.subheadline.weight(.bold))
                        Text("\(todayOpen.count)")
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(.tint)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                        Spacer()
                        Text("含今日及已逾期")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 6)

                    if todayOpen.isEmpty {
                        Text("今日事项已全部清空。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        ForEach(todayOpen) { rem in
                            reminderRow(rem, today: today)
                            if rem.id != todayOpen.last?.id { Divider().padding(.leading, 50) }
                        }
                    }
                }
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

                // Section 2: 提醒事项 (Future Scheduled + Undated)
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("提醒事项")
                            .font(.subheadline.weight(.bold))
                        Text("\(laterOpen.count)")
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.primary.opacity(0.07), in: Capsule())
                        Spacer()
                        Text("后续计划与无日期")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 6)

                    if laterOpen.isEmpty {
                        Text("暂无后续计划或无日期提醒事项。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        ForEach(laterOpen) { rem in
                            reminderRow(rem, today: today)
                            if rem.id != laterOpen.last?.id { Divider().padding(.leading, 50) }
                        }
                    }
                }
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

                if !completed.isEmpty {
                    DisclosureGroup("已完成 (\(completed.count))", isExpanded: $showCompleted) {
                        VStack(spacing: 0) {
                            ForEach(completed.prefix(40)) { rem in
                                reminderRow(rem, today: today)
                                if rem.id != completed.prefix(40).last?.id { Divider().padding(.leading, 50) }
                            }
                        }
                    }
                    .padding(14)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background(Color(.systemGroupedBackground))
        .modifier(EmbeddedNavModifier(embedded: embedded, onOpenSettings: { engine.openGlobalSettings() }))
        .alert("自定义循环周期（天）", isPresented: $showCustomRepeatAlert) {
            TextField("输入天数，如 3、5、7", text: $customRepeatInput)
                .keyboardType(.numberPad)
            Button("取消", role: .cancel) {}
            Button("确定") {
                if let n = Int(customRepeatInput.trimmingCharacters(in: .whitespacesAndNewlines)), n > 0 {
                    newRepeatDays = min(365, n)
                }
            }
        } message: {
            Text("每隔多少天自动循环一次（支持 1~365 天）")
        }
        .sheet(item: $editingReminder) { rem in
            ReminderEditorSheet(
                engine: engine,
                existing: rem,
                initialDateStr: rem.due_date,
                onDismiss: { editingReminder = nil }
            )
        }
    }

    private func reminderRow(_ rem: PCReminder, today: String) -> some View {
        let overdue = rem.done == 0 && rem.isOverdue(today: today)
        return HStack(spacing: 10) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                Task { await engine.toggleReminder(rem) }
            } label: {
                Image(systemName: rem.done != 0 ? "checkmark.circle.fill" : (rem.effectiveRepeatDays > 0 ? "repeat.circle" : "circle"))
                    .font(.title3)
                    .foregroundStyle(rem.done != 0 ? Color.secondary : (overdue ? Color.red : Color.primary))
            }
            .buttonStyle(.plain)

            Button {
                editingReminder = rem
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(rem.title)
                        .font(.subheadline.weight(.medium))
                        .strikethrough(rem.done != 0)
                        .foregroundStyle(rem.done != 0 ? .secondary : .primary)
                    HStack(spacing: 6) {
                        if overdue {
                            Text("逾期")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.red)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.red.opacity(0.12), in: Capsule())
                        }
                        let dateLabel = rem.due_date.isEmpty ? "无日期" : rem.due_date
                        let meta = [rem.list_name, dateLabel, rem.effectiveDueTime].filter { !$0.isEmpty }.joined(separator: " · ")
                        if !meta.isEmpty {
                            Text(meta).font(.caption2).foregroundStyle(overdue ? Color.red : Color.secondary)
                        }
                        if rem.effectiveRepeatDays > 0 {
                            Label(rem.repeatLabel, systemImage: "repeat")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tint)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Color.primary.opacity(0.07), in: Capsule())
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contextMenu {
            Button {
                editingReminder = rem
            } label: {
                Label("编辑日期、时间与循环", systemImage: "pencil")
            }
            Button {
                Task { await engine.addReminderToAppleCalendar(rem) }
            } label: {
                Label("添加到 iPhone 系统日历", systemImage: "calendar.badge.plus")
            }
            if rem.effectiveRepeatDays > 0 {
                Button {
                    engine.updateReminder(rem, title: rem.title, listName: rem.list_name, dueDate: rem.due_date, dueTime: rem.effectiveDueTime, repeatEveryDays: 0)
                } label: {
                    Label("停止循环", systemImage: "stop.circle")
                }
            }
            Button("删除", role: .destructive) {
                Task { await engine.deleteReminder(rem) }
            }
        }
    }
}

// MARK: - Reusable Reminder Create / Edit Sheet (With Date, Optional HH:mm Push Alarm & Recurrence)

struct ReminderEditorSheet: View {
    @ObservedObject var engine: InkordEngine
    let existing: PCReminder?
    let initialDateStr: String
    let onDismiss: () -> Void

    @State private var title: String = ""
    @State private var listName: String = "提醒事项"
    @State private var hasDueDate: Bool = true
    @State private var dueDate: Date = Date()
    @State private var hasTime: Bool = false
    @State private var alarmTime: Date = Date()
    @State private var repeatDays: Int = 0

    var body: some View {
        NavigationStack {
            Form {
                Section("提醒内容") {
                    TextField("标题（必填）", text: $title)
                    TextField("所属清单（如 提醒事项 / 待取件 / 采购清单）", text: $listName)
                }
                Section {
                    Toggle("设置日期", isOn: $hasDueDate)
                    if hasDueDate {
                        DatePicker("日期", selection: $dueDate, displayedComponents: .date)
                    }
                    Toggle("具体时间与到点通知", isOn: $hasTime)
                    if hasTime {
                        DatePicker("提醒时间", selection: $alarmTime, displayedComponents: .hourAndMinute)
                    }
                    Picker("重复周期", selection: $repeatDays) {
                        Text("不重复").tag(0)
                        Text("每天").tag(1)
                        Text("每 2 天").tag(2)
                        Text("每 3 天").tag(3)
                        Text("每 5 天").tag(5)
                        Text("每 7 天（每周）").tag(7)
                        Text("每 14 天").tag(14)
                        Text("每 30 天").tag(30)
                    }
                    Stepper("自定义间隔：\(repeatDays > 0 ? "每 \(repeatDays) 天" : "不重复")", value: $repeatDays, in: 0...365)
                } header: {
                    Text("日期、时间与循环周期")
                } footer: {
                    Text("设置具体时间后将自动注册本机定时通知；循环提醒勾选后自动顺延并重排下一次通知。")
                }
            }
            .navigationTitle(existing == nil ? "新建提醒事项" : "编辑提醒事项")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { onDismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let due = hasDueDate ? InkordFmt.todayString(dueDate) : ""
                        let tm = hasTime ? InkordFmt.hmString(alarmTime) : ""
                        if let existing {
                            engine.updateReminder(existing, title: title, listName: listName, dueDate: due, dueTime: tm, repeatEveryDays: repeatDays)
                        } else {
                            Task { await engine.addReminder(title: title, listName: listName, dueDate: due, dueTime: tm, repeatEveryDays: repeatDays) }
                        }
                        onDismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                let df = DateFormatter()
                df.calendar = Calendar(identifier: .gregorian)
                df.timeZone = InkordFmt.shanghaiTZ
                df.dateFormat = "yyyy-MM-dd"

                let tf = DateFormatter()
                tf.calendar = Calendar(identifier: .gregorian)
                tf.timeZone = InkordFmt.shanghaiTZ
                tf.dateFormat = "HH:mm"

                if let existing {
                    title = existing.title
                    listName = existing.list_name.isEmpty ? "提醒事项" : existing.list_name
                    repeatDays = existing.effectiveRepeatDays
                    if existing.due_date.count == 10, let d = df.date(from: existing.due_date) {
                        hasDueDate = true
                        dueDate = d
                    } else {
                        hasDueDate = false
                        dueDate = Date()
                    }
                    if !existing.effectiveDueTime.isEmpty, let t = tf.date(from: existing.effectiveDueTime) {
                        hasTime = true
                        alarmTime = t
                    } else {
                        hasTime = false
                    }
                } else {
                    title = ""
                    listName = "提醒事项"
                    repeatDays = 0
                    if initialDateStr.count == 10, let d = df.date(from: initialDateStr) {
                        hasDueDate = true
                        dueDate = d
                    } else {
                        hasDueDate = true
                        dueDate = Date()
                    }
                    hasTime = false
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Native Month Calendar View (Shows Reminders + Projected Future Recurring Cycles)

struct RemindersCalendarView: View {
    @ObservedObject var engine: InkordEngine

    @State private var displayYear: Int
    @State private var displayMonth: Int
    @State private var selectedDay: String
    @State private var showAddForDay = false
    @State private var showImportSheet = false
    @State private var editingReminder: PCReminder? = nil

    private let weekHeaders = ["一", "二", "三", "四", "五", "六", "日"]

    init(engine: InkordEngine) {
        self.engine = engine
        let today = InkordFmt.todayString()
        let parts = today.split(separator: "-").compactMap { Int($0) }
        _displayYear = State(initialValue: parts.count == 3 ? parts[0] : 2026)
        _displayMonth = State(initialValue: parts.count == 3 ? parts[1] : 12)
        _selectedDay = State(initialValue: today)
    }

    private var todayStr: String { InkordFmt.todayString() }

    private var isViewingTodayMonth: Bool {
        let prefix = String(format: "%04d-%02d-", displayYear, displayMonth)
        return todayStr.hasPrefix(prefix)
    }

    private func shiftMonth(by delta: Int) {
        var y = displayYear
        var m = displayMonth + delta
        while m > 12 { m -= 12; y += 1 }
        while m < 1 { m += 12; y -= 1 }
        displayYear = y
        displayMonth = m
    }

    private func jumpToToday() {
        let t = todayStr
        let parts = t.split(separator: "-").compactMap { Int($0) }
        if parts.count == 3 {
            displayYear = parts[0]
            displayMonth = parts[1]
        }
        selectedDay = t
    }

    var body: some View {
        let grid = ReminderCalendarProjector.monthGrid(year: displayYear, month: displayMonth)
        let marked = ReminderCalendarProjector.markedDays(year: displayYear, month: displayMonth, from: engine.snapshot.reminders)
        let dayItems = ReminderCalendarProjector.occurrences(on: selectedDay, from: engine.snapshot.reminders)
        let monthPrefix = String(format: "%04d-%02d-", displayYear, displayMonth)
        let allMarks = engine.snapshot.resolvedCalendarMarks
        var monthMarkByDay: [String: PCCalendarMark] = [:]
        for m in allMarks where m.date.hasPrefix(monthPrefix) {
            if monthMarkByDay[m.date] == nil || m.kind == "holiday" || m.kind == "workday" {
                monthMarkByDay[m.date] = m
            }
        }
        let selectedDayMarks = allMarks.filter { $0.date == selectedDay }

        return ScrollView {
            VStack(spacing: 12) {
                // Month Calendar Card
                VStack(spacing: 10) {
                    HStack {
                        Button { shiftMonth(by: -1) } label: {
                            Image(systemName: "chevron.left")
                                .font(.subheadline.weight(.semibold))
                                .frame(width: 30, height: 30)
                        }
                        .buttonStyle(.plain)

                        Spacer()
                        Text("\(displayYear)年\(displayMonth)月")
                            .font(.headline.monospacedDigit())
                        Spacer()

                        if !isViewingTodayMonth || selectedDay != todayStr {
                            Button("今天") { jumpToToday() }
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.primary.opacity(0.08), in: Capsule())
                        }

                        Button {
                            showImportSheet = true
                        } label: {
                            Label("导入", systemImage: "square.and.arrow.down")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.primary.opacity(0.08), in: Capsule())
                        }
                        .buttonStyle(.plain)

                        Button { shiftMonth(by: 1) } label: {
                            Image(systemName: "chevron.right")
                                .font(.subheadline.weight(.semibold))
                                .frame(width: 30, height: 30)
                        }
                        .buttonStyle(.plain)
                    }

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                        ForEach(weekHeaders, id: \.self) { wd in
                            Text(wd)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }

                        ForEach(Array(grid.enumerated()), id: \.offset) { _, dayNum in
                            if let d = dayNum {
                                let dStr = ReminderCalendarProjector.dayString(year: displayYear, month: displayMonth, day: d)
                                let isSel = dStr == selectedDay
                                let isToday = dStr == todayStr
                                let hasDot = marked.contains(dStr)
                                let calMark = monthMarkByDay[dStr]
                                let badgeColor: Color = {
                                    guard let cm = calMark else { return .clear }
                                    switch cm.kind {
                                    case "holiday": return .red
                                    case "off": return .green
                                    case "workday": return .orange
                                    default: return .accentColor
                                    }
                                }()

                                Button {
                                    selectedDay = dStr
                                } label: {
                                    VStack(spacing: 2) {
                                        ZStack(alignment: .topTrailing) {
                                            Text("\(d)")
                                                .font(.subheadline.weight(isSel || isToday ? .bold : .regular).monospacedDigit())
                                                .foregroundStyle(isSel ? Color(.systemBackground) : (isToday ? Color.accentColor : Color.primary))
                                                .frame(width: 32, height: 32)
                                                .background {
                                                    if isSel {
                                                        Circle().fill(Color.primary)
                                                    } else if isToday {
                                                        Circle().stroke(Color.accentColor, lineWidth: 1.5)
                                                    } else if calMark != nil {
                                                        Circle().fill(badgeColor.opacity(0.11))
                                                    }
                                                }

                                            if let cm = calMark {
                                                Text(cm.effectiveBadge)
                                                    .font(.system(size: 8.5, weight: .bold))
                                                    .foregroundStyle(Color.white)
                                                    .padding(.horizontal, 3)
                                                    .padding(.vertical, 0.5)
                                                    .background(badgeColor, in: Capsule())
                                                    .offset(x: 4, y: -3)
                                            }
                                        }
                                        Circle()
                                            .fill(hasDot ? (isSel ? Color.primary : Color.accentColor) : Color.clear)
                                            .frame(width: 5, height: 5)
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.plain)
                            } else {
                                Color.clear.frame(height: 40)
                            }
                        }
                    }
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

                // Selected Day Reminders Card
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(selectedDay) \(InkordFmt.weekdayShort(day: selectedDay))")
                                .font(.headline.monospacedDigit())
                            Text(dayItems.isEmpty ? "当天暂无安排提醒" : "共 \(dayItems.count) 项提醒")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("＋ 新建提醒") {
                            showAddForDay = true
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(InkPrimaryButtonStyle(compact: true))
                    }

                    if !selectedDayMarks.isEmpty {
                        VStack(spacing: 8) {
                            ForEach(selectedDayMarks) { mark in
                                let tagColor: Color = {
                                    switch mark.kind {
                                    case "holiday": return .red
                                    case "off": return .green
                                    case "workday": return .orange
                                    default: return .accentColor
                                    }
                                }()
                                HStack(alignment: .top, spacing: 10) {
                                    Text(mark.effectiveBadge)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(Color.white)
                                        .frame(width: 24, height: 24)
                                        .background(tagColor, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text(mark.title)
                                                .font(.subheadline.weight(.semibold))
                                            Text(mark.kindLabel)
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(tagColor)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 1.5)
                                                .background(tagColor.opacity(0.12), in: Capsule())
                                        }
                                        if !mark.note.isEmpty {
                                            Text(mark.note)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Text("来源：\(mark.source)")
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                    Spacer()
                                }
                                .padding(10)
                                .background(tagColor.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .contextMenu {
                                    Button("删除此行事历标记", role: .destructive) {
                                        engine.deleteCalendarMark(mark.id)
                                    }
                                }
                            }
                        }
                        if !dayItems.isEmpty { Divider() }
                    }

                    if dayItems.isEmpty && selectedDayMarks.isEmpty {
                        Text("点击右上角「＋ 新建提醒」直接为这一天安排事项或循环提醒。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 8)
                    } else {
                        ForEach(dayItems) { occ in
                            let rem = occ.reminder
                            HStack(spacing: 10) {
                                if occ.isProjectedCycle {
                                    Image(systemName: "repeat.circle")
                                        .font(.title3)
                                        .foregroundStyle(.secondary)
                                } else {
                                    Button {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        Task { await engine.toggleReminder(rem) }
                                    } label: {
                                        Image(systemName: rem.effectiveRepeatDays > 0 ? "repeat.circle" : "circle")
                                            .font(.title3)
                                            .foregroundStyle(.primary)
                                    }
                                    .buttonStyle(.plain)
                                }

                                Button {
                                    editingReminder = rem
                                } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(rem.title)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(occ.isProjectedCycle ? .secondary : .primary)
                                        HStack(spacing: 6) {
                                            let meta = [rem.list_name, rem.effectiveDueTime.isEmpty ? "全天" : rem.effectiveDueTime].filter { !$0.isEmpty }.joined(separator: " · ")
                                            Text(meta).font(.caption2).foregroundStyle(.secondary)
                                            if occ.isProjectedCycle {
                                                Text("计划循环 · \(rem.repeatLabel)")
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(.secondary)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 1.5)
                                                    .background(Color.primary.opacity(0.06), in: Capsule())
                                            } else if rem.effectiveRepeatDays > 0 {
                                                Label(rem.repeatLabel, systemImage: "repeat")
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(.tint)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 1.5)
                                                    .background(Color.primary.opacity(0.07), in: Capsule())
                                            }
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 4)
                            if occ.id != dayItems.last?.id { Divider().padding(.leading, 36) }
                        }
                    }
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background(Color(.systemGroupedBackground))
        .sheet(isPresented: $showAddForDay) {
            ReminderEditorSheet(engine: engine, existing: nil, initialDateStr: selectedDay, onDismiss: { showAddForDay = false })
        }
        .sheet(item: $editingReminder) { rem in
            ReminderEditorSheet(engine: engine, existing: rem, initialDateStr: rem.due_date, onDismiss: { editingReminder = nil })
        }
        .sheet(isPresented: $showImportSheet) {
            CalendarScheduleImportSheet(engine: engine)
        }
    }
}

struct CalendarScheduleImportSheet: View {
    @ObservedObject var engine: InkordEngine
    @Environment(\.dismiss) private var dismiss

    @State private var showFileImporter = false
    @State private var pasteText = ""
    @State private var sourceName = "公司行事历"
    @State private var replaceSameSource = true
    @State private var previewMarks: [PCCalendarMark] = []
    @State private var statusMsg = ""

    private var groupedSources: [(String, Int)] {
        let dict = Dictionary(grouping: engine.snapshot.resolvedCalendarMarks, by: { $0.source })
        return dict.map { ($0.key, $0.value.count) }.sorted { $0.0 < $1.0 }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("来源名称（如 2027上半年公司行事历）", text: $sourceName)
                    Toggle("替换同来源旧数据（防重复）", isOn: $replaceSameSource)

                    Button {
                        showFileImporter = true
                    } label: {
                        Label("从文件导入（JSON / CSV / ICS）", systemImage: "doc.badge.plus")
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("或直接粘贴 JSON / CSV / ICS 内容：")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextEditor(text: $pasteText)
                            .frame(minHeight: 90, maxHeight: 150)
                            .font(.system(.caption, design: .monospaced))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(Color.primary.opacity(0.12), lineWidth: 0.8)
                            )
                            .onChange(of: pasteText) { _, newVal in
                                previewMarks = CalendarScheduleImporter.parse(text: newVal, defaultSource: sourceName)
                            }
                    }

                    if !previewMarks.isEmpty {
                        Button("确认导入识别到的 \(previewMarks.count) 条行程") {
                            let src = previewMarks.first?.source ?? sourceName
                            let res = engine.importCalendarMarks(previewMarks, replaceSource: replaceSameSource ? src : nil)
                            engine.showToast("已导入 \(res.added + res.updated) 条日历行程")
                            pasteText = ""
                            previewMarks = []
                            dismiss()
                        }
                        .buttonStyle(InkPrimaryButtonStyle())
                    }

                    if !statusMsg.isEmpty {
                        Text(statusMsg)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("通用导入（兼容 AI 生成与外部日历）")
                } footer: {
                    Text("也可以直接把 HR 发来的 PDF / 截图 / 邮件正文发给「墨序 AI」，说「帮我导进日历」，AI 会调用 calendar_import_batch 自动识别写入。")
                }

                if !groupedSources.isEmpty {
                    Section("已导入来源管理（共 \(engine.snapshot.resolvedCalendarMarks.count) 条）") {
                        ForEach(groupedSources, id: \.0) { item in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.0).font(.subheadline)
                                    Text("\(item.1) 条日期标记").font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("删除", role: .destructive) {
                                    engine.clearCalendarMarks(source: item.0)
                                }
                                .font(.caption)
                            }
                        }

                        Button {
                            let json = CalendarScheduleImporter.exportJSON(marks: engine.snapshot.resolvedCalendarMarks)
                            UIPasteboard.general.string = json
                            engine.showToast("已复制全部行事历 JSON 到剪贴板")
                        } label: {
                            Label("复制导出当前行事历 JSON", systemImage: "doc.on.doc")
                        }
                    }
                }
            }
            .navigationTitle("导入公司行事历与行程")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.json, .commaSeparatedText, .plainText, UTType(filenameExtension: "ics") ?? .data],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url),
                       let txt = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .unicode) {
                        let baseName = url.deletingPathExtension().lastPathComponent
                        let parsed = CalendarScheduleImporter.parse(text: txt, fileExtension: url.pathExtension, defaultSource: baseName.isEmpty ? sourceName : baseName)
                        if parsed.isEmpty {
                            statusMsg = "未能从「\(url.lastPathComponent)」识别出有效日期记录，请检查格式。"
                        } else {
                            let src = parsed.first?.source ?? baseName
                            let res = engine.importCalendarMarks(parsed, replaceSource: replaceSameSource ? src : nil)
                            engine.showToast("已从文件导入 \(res.added + res.updated) 条日历行程")
                            dismiss()
                        }
                    } else {
                        statusMsg = "读取文件失败"
                    }
                case .failure(let err):
                    statusMsg = "选择文件失败：\(err.localizedDescription)"
                }
            }
        }
    }
}

private struct EmbeddedNavModifier: ViewModifier {
    let embedded: Bool
    let onOpenSettings: () -> Void

    func body(content: Content) -> some View {
        if embedded {
            content
        } else {
            content
                .navigationTitle("提醒事项")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(action: onOpenSettings) {
                            Image(systemName: "gearshape")
                        }
                        .accessibilityLabel("全局设置")
                    }
                }
        }
    }
}
