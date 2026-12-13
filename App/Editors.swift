import SwiftUI

private func lines(_ s: String) -> [String] {
    s.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
}

// MARK: - 项目表单

struct ProjectEditor: View {
    @EnvironmentObject var store: PlanStore
    @Environment(\.dismiss) private var dismiss
    let existing: Project?

    @State private var title = ""
    @State private var goal = ""
    @State private var icon = "book"
    @State private var color = "sage"
    @State private var hasPeriod = false
    @State private var start = Date()
    @State private var end = Date()

    static let icons = ["book", "figure.run", "globe", "chevron.left.forwardslash.chevron.right", "pencil.and.list.clipboard",
                        "music.note", "house", "fork.knife", "moon"]
    static let colors: [(String, Color)] = [("sage", Color(red: 0.39, green: 0.50, blue: 0.40)), ("blue", .blue),
                                            ("orange", .orange), ("purple", .purple), ("pink", .pink), ("gray", .gray)]

    var body: some View {
        VStack(spacing: 0) {
            Form {
                TextField("项目名称", text: $title)
                TextField("目标", text: $goal, axis: .vertical).lineLimit(2...4)
                Picker("图标", selection: $icon) {
                    ForEach(Self.icons, id: \.self) { Label($0, systemImage: $0).labelStyle(.iconOnly).tag($0) }
                }.pickerStyle(.segmented)
                Picker("颜色", selection: $color) {
                    ForEach(Self.colors, id: \.0) { c in Label(c.0, systemImage: "circle.fill").foregroundStyle(c.1).tag(c.0) }
                }
                Toggle("设置周期", isOn: $hasPeriod)
                if hasPeriod {
                    DatePicker("开始", selection: $start, displayedComponents: .date)
                    DatePicker("结束", selection: $end, in: start..., displayedComponents: .date)
                }
            }
            .formStyle(.grouped)
            EditorButtons(canSave: !title.trimmingCharacters(in: .whitespaces).isEmpty, save: save)
        }
        .environment(\.timeZone, PlanDate.timeZone)
        .frame(width: 460, height: 460)
        .navigationTitle(existing == nil ? "新增项目" : "编辑项目")
        .onAppear {
            guard let p = existing else { return }
            title = p.title; goal = p.goal; icon = p.icon ?? "book"; color = p.color ?? "sage"
            if let s = p.startDate, let e = p.endDate, let sd = PlanDate.date(s), let ed = PlanDate.date(e) {
                hasPeriod = true; start = sd; end = ed
            }
        }
    }

    private func save() {
        var p = existing ?? Project(id: store.newProjectID(for: title), title: title)
        p.title = title.trimmingCharacters(in: .whitespaces); p.goal = goal; p.icon = icon; p.color = color
        p.startDate = hasPeriod ? PlanDate.key(start) : nil
        p.endDate = hasPeriod ? PlanDate.key(max(start, end)) : nil
        store.saveProject(p)
        dismiss()
    }
}

struct EditorButtons: View {
    @Environment(\.dismiss) private var dismiss
    var canSave: Bool
    var save: () -> Void
    var body: some View {
        HStack {
            Spacer()
            Button("取消", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            Button("保存", action: save).keyboardShortcut(.defaultAction).disabled(!canSave)
        }.padding([.horizontal, .bottom], 20).padding(.top, 8)
    }
}

// MARK: - 任务表单

struct TaskEditor: View {
    enum Mode {
        case newTask(date: String, projectID: String?)
        case editTask(DatedTask, isRecurringInstance: Bool)
        case editRule(RecurringTask)
    }

    @EnvironmentObject var store: PlanStore
    @Environment(\.dismiss) private var dismiss
    let mode: Mode

    @State private var projectID = ""          // "" = 临时任务
    @State private var date = Date()
    @State private var hasTime = false
    @State private var time = Calendar.current.date(from: DateComponents(hour: 20, minute: 30))!
    @State private var title = ""
    @State private var durationText = ""
    @State private var minimumText = ""
    @State private var summary = ""
    @State private var steps = ""
    @State private var materials = ""
    @State private var exercise = ""
    @State private var criteria = ""
    @State private var notes = ""
    @State private var materialPending = false
    @State private var repeats = false
    @State private var weekdays: Set<Int> = []
    @State private var rangeStart = Date()
    @State private var rangeEnd = Date()
    @State private var problem: String?

    private var isRule: Bool { if case .editRule = mode { return true } else { return false } }
    private var isNew: Bool { if case .newTask = mode { return true } else { return false } }
    private var heading: String {
        switch mode {
        case .newTask: return "新增任务"
        case .editTask(_, let recurring): return recurring ? "编辑任务（仅这一天）" : "编辑任务"
        case .editRule: return "编辑重复任务（所有日期）"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(heading).font(.headline).padding(.top, 16)
            Form {
                Section {
                    Picker("所属项目", selection: $projectID) {
                        Text("临时任务（无项目）").tag("")
                        ForEach(store.plan.projects.filter { $0.archivedAt == nil || $0.id == projectID }) { Text($0.title).tag($0.id) }
                    }
                    TextField("标题", text: $title)
                    if !isRule { DatePicker("日期", selection: $date, displayedComponents: .date) }
                    Toggle("指定时间（关闭为“时间待安排”）", isOn: $hasTime)
                    if hasTime { DatePicker("开始时间", selection: $time, displayedComponents: .hourAndMinute) }
                    TextField("预计时长（分钟，可留空）", text: $durationText)
                    TextField("最低量（分钟，累的时候做到这个也算数，可留空）", text: $minimumText)
                }
                if isNew || isRule {
                    Section(isRule ? "重复" : "重复（可选）") {
                        if isNew { Toggle("每周重复", isOn: $repeats) }
                        if repeats || isRule {
                            HStack {
                                ForEach(1...7, id: \.self) { d in
                                    Toggle(PlanDate.weekdayNames[d].replacingOccurrences(of: "周", with: ""),
                                           isOn: Binding(get: { weekdays.contains(d) },
                                                         set: { if $0 { weekdays.insert(d) } else { weekdays.remove(d) } }))
                                        .toggleStyle(.button)
                                }
                            }
                            DatePicker("开始日期", selection: $rangeStart, displayedComponents: .date)
                            DatePicker("结束日期", selection: $rangeEnd, in: rangeStart..., displayedComponents: .date)
                        }
                    }
                }
                Section("内容") {
                    Toggle("材料待选（尚未确定具体内容）", isOn: $materialPending)
                    TextField("简介", text: $summary, axis: .vertical).lineLimit(1...3)
                    labeled("步骤（每行一步）", text: $steps)
                    labeled("材料链接（每行一个 http／https）", text: $materials)
                    TextField("练习", text: $exercise, axis: .vertical).lineLimit(1...3)
                    TextField("完成标准", text: $criteria, axis: .vertical).lineLimit(1...3)
                    labeled("备注（每行一条）", text: $notes)
                }
                if let problem { Text(problem).foregroundStyle(.red).font(.callout) }
            }
            .formStyle(.grouped)
            EditorButtons(canSave: !title.trimmingCharacters(in: .whitespaces).isEmpty, save: save)
        }
        .environment(\.timeZone, PlanDate.timeZone)
        .frame(width: 540, height: 720)
        .onAppear(perform: load)
    }

    private func labeled(_ label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            TextEditor(text: text).font(.body).frame(minHeight: 56).scrollContentBackground(.hidden)
                .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
        }
    }

    private func timeDate(_ t: String?) -> Date? {
        guard let t, let m = PlanDate.minutes(t) else { return nil }
        return Calendar.current.date(from: DateComponents(hour: m / 60, minute: m % 60))
    }
    private func timeString() -> String? {
        guard hasTime else { return nil }
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    private func fill(_ d: TaskDetails, title: String, project: String?, start: String?, duration: Int?, minimum: Int?, pending: Bool) {
        self.title = title; projectID = project ?? ""
        minimumText = minimum.map(String.init) ?? ""
        if let t = timeDate(start) { hasTime = true; time = t }
        durationText = duration.map(String.init) ?? ""
        summary = d.summary; steps = d.steps.joined(separator: "\n"); materials = d.materials.joined(separator: "\n")
        exercise = d.exercise; criteria = d.completionCriteria; notes = d.notes.joined(separator: "\n")
        materialPending = pending
    }

    private func load() {
        switch mode {
        case .newTask(let d, let p):
            date = PlanDate.date(d) ?? Date(); projectID = p ?? ""
            rangeStart = date; rangeEnd = PlanDate.date(PlanDate.adding(days: 27, to: d) ?? d) ?? date
            weekdays = [PlanDate.isoWeekday(d) ?? 1]
        case .editTask(let t, _):
            date = PlanDate.date(t.date) ?? Date()
            fill(t.details, title: t.title, project: t.projectId, start: t.startTime, duration: t.durationMinutes, minimum: t.minimumMinutes,
                 pending: t.contentStatus == .materialPending)
        case .editRule(let r):
            weekdays = Set(r.weekdays)
            rangeStart = PlanDate.date(r.startDate) ?? Date(); rangeEnd = PlanDate.date(r.endDate) ?? Date()
            fill(r.details, title: r.title, project: r.projectId, start: r.startTime, duration: r.durationMinutes, minimum: r.minimumMinutes,
                 pending: r.contentStatus == .materialPending)
        }
    }

    private func save() {
        var duration: Int?
        let trimmed = durationText.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty {
            guard let d = Int(trimmed), (0...1440).contains(d) else { problem = "预计时长请填写 0—1440 的整数分钟。"; return }
            duration = d
        }
        var minimum: Int?
        let mt = minimumText.trimmingCharacters(in: .whitespaces)
        if !mt.isEmpty {
            guard let m = Int(mt), (1...1440).contains(m) else { problem = "最低量请填写 1—1440 的整数分钟。"; return }
            if let d = duration, d > 0, m > d { problem = "最低量不能大于预计时长。"; return }
            minimum = m
        }
        let details = TaskDetails(summary: summary, steps: lines(steps), materials: lines(materials), exercise: exercise,
                                  completionCriteria: criteria, notes: lines(notes))
        if let bad = details.materials.first(where: { !PlanValidator.isValidLink($0) }) {
            problem = "材料链接格式不正确：\(bad)"; return
        }
        let project: String? = projectID.isEmpty ? nil : projectID
        let content: ContentStatus = materialPending ? .materialPending : .ready
        let name = title.trimmingCharacters(in: .whitespaces)
        problem = nil

        switch mode {
        case .newTask:
            if repeats {
                guard !weekdays.isEmpty else { problem = "请选择每周哪些天重复。"; return }
                store.saveRule(RecurringTask(id: store.newTaskID(prefix: "rule"), projectId: project, title: name,
                                             weekdays: weekdays.sorted(), startDate: PlanDate.key(rangeStart),
                                             endDate: PlanDate.key(max(rangeStart, rangeEnd)), startTime: timeString(),
                                             durationMinutes: duration, minimumMinutes: minimum, details: details, contentStatus: content))
            } else {
                store.saveTask(DatedTask(id: store.newTaskID(), projectId: project, date: PlanDate.key(date), title: name,
                                         startTime: timeString(), durationMinutes: duration, minimumMinutes: minimum, details: details,
                                         contentStatus: content))
            }
        case .editTask(let t, _):
            var n = t
            n.projectId = project; n.title = name; n.date = PlanDate.key(date); n.startTime = timeString()
            n.durationMinutes = duration; n.minimumMinutes = minimum; n.details = details; n.contentStatus = content
            store.saveTask(n)
            if n.date != t.date { store.selectedTaskID = nil }
        case .editRule(let r):
            guard !weekdays.isEmpty else { problem = "请选择每周哪些天重复。"; return }
            var n = r
            n.projectId = project; n.title = name; n.weekdays = weekdays.sorted()
            n.startDate = PlanDate.key(rangeStart); n.endDate = PlanDate.key(max(rangeStart, rangeEnd))
            n.startTime = timeString(); n.durationMinutes = duration; n.minimumMinutes = minimum; n.details = details; n.contentStatus = content
            store.saveRule(n)
        }
        if store.errorMessage == nil { dismiss() }
    }
}
