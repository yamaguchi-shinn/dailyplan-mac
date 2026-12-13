import SwiftUI

// MARK: - 今天

struct TodayView: View {
    @EnvironmentObject var store: PlanStore
    @State private var newTitle = ""
    @State private var showNewTask = false
    @State private var showRoutines = false

    private var day: String { store.day }
    private var all: [TaskInstance] { store.instances(on: day) }
    private var active: [TaskInstance] { all.filter { !$0.isCancelled } }
    private var cancelled: [TaskInstance] { all.filter(\.isCancelled) }
    private var scheduled: [TaskInstance] { active.filter { $0.startTime != nil } }
    private var unscheduled: [TaskInstance] { active.filter { $0.startTime == nil } }

    var body: some View {
        // 清单永远占满宽度；点开任务时，详情像抽屉一样从右边盖上来（点空白处、按 Esc 或点 ✕ 关闭），不再把清单挤窄
        ZStack(alignment: .trailing) {
            ZStack(alignment: .top) { list.frame(minWidth: 380, maxWidth: 720) }
                .frame(maxWidth: .infinity).background(Theme.bg)
            if let id = store.selectedTaskID, let inst = store.instance(id, on: day) {
                Color.black.opacity(0.35).contentShape(Rectangle())
                    .onTapGesture { store.selectedTaskID = nil }
                    .transition(.opacity)
                TaskDetailView(instance: inst).id(inst.id + inst.date)
                    .frame(width: 440).frame(maxHeight: .infinity)
                    .background(Theme.card)
                    .overlay(alignment: .topTrailing) {
                        Button { store.selectedTaskID = nil } label: {
                            Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(Theme.secondary)
                        }.buttonStyle(.plain).padding(8).help("关闭（Esc）").accessibilityLabel("关闭详情")
                    }
                    .shadow(color: .black.opacity(0.4), radius: 24, x: -6)
                    .transition(.move(edge: .trailing))
            }
        }
        .animation(.easeOut(duration: 0.2), value: store.selectedTaskID)
        .onExitCommand { store.selectedTaskID = nil }
        .sheet(isPresented: $showNewTask) {
            TaskEditor(mode: .newTask(date: day, projectID: nil)).environmentObject(store)
        }
        .sheet(isPresented: $showRoutines) { RoutineSetupView().environmentObject(store) }
    }

    private var previousDayHasTasks: Bool {
        guard let prev = PlanDate.adding(days: -1, to: day) else { return false }
        return store.instances(on: prev).contains { !$0.isCancelled }
    }

    /// 今天还没做的任务，按清单顺序（没写开始时间的没有先后）
    private var pendingTasks: [TaskInstance] {
        (scheduled + unscheduled).filter { !store.isDone($0.id, on: $0.date) }
    }

    private var list: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 16) {
                    // 1. 日期切换 + 进度
                    HStack(spacing: 10) {
                        DayNavigator(day: Binding(get: { day }, set: { store.day = $0; store.selectedTaskID = nil }))
                        if day != PlanDate.todayKey {
                            Button("回到今天") { store.day = PlanDate.todayKey; store.selectedTaskID = nil }
                                .buttonStyle(.borderless)
                        }
                        Spacer()
                        let p = store.progress(on: day)
                        if p.total > 14 {
                            Text("\(p.done) / \(p.total)").font(.title3.monospacedDigit().weight(.medium)).foregroundStyle(Theme.secondary)
                        }
                    }
                    ToastBar()
                    RunningFocusBar(noticeOnly: true)

                    // 2. 主卡片：现在该做什么
                    FocusHeroCard(day: day, pending: pendingTasks, activeCount: active.count,
                                  doneCount: store.progress(on: day).done,
                                  plannedMinutes: store.plan.plannedMinutes(on: day),
                                  canCopy: previousDayHasTasks,
                                  onCopy: { store.copyFromPreviousDay(to: day) },
                                  onNew: { showNewTask = true },
                                  onRoutines: { showRoutines = true })

                    // 3. 进度小格 + 今日专注
                    if active.count > 0 && active.count <= 14 {
                        HStack(spacing: 6) {
                            ForEach(active) { t in
                                Capsule().fill(store.isDone(t.id, on: t.date) ? Theme.accent : Theme.raised)
                                    .frame(width: 30, height: 4)
                            }
                        }
                        .animation(.easeOut(duration: 0.3), value: store.progress(on: day).done)
                    }
                    FocusSummaryBar(day: day)

                    // 4. 清单
                    if !all.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(day == PlanDate.todayKey ? "今天的清单" : "这一天的清单")
                                    .font(.caption).tracking(1).foregroundStyle(Theme.secondary)
                                Spacer()
                                Button("复制前一天") { store.copyFromPreviousDay(to: day) }
                                    .disabled(!previousDayHasTasks).help("把前一天的任务复制到这一天，已有同名任务的会跳过")
                                Button("每天固定") { showRoutines = true }.help("一次设好每天都做的事")
                                Button("详细新增") { showNewTask = true }.help("需要设置步骤、完成标准、所属项目时使用")
                            }.buttonStyle(.borderless).font(.caption).padding(.horizontal, 4).padding(.bottom, 4)
                            ForEach(scheduled) { TaskRow(instance: $0) }
                            if !unscheduled.isEmpty {
                                Text("时间待安排").font(.caption).foregroundStyle(Theme.secondary).padding(.top, 10).padding(.leading, 8)
                                ForEach(unscheduled) { TaskRow(instance: $0) }
                            }
                            if day < PlanDate.todayKey && !cancelled.isEmpty {
                                Text("已取消").font(.caption).foregroundStyle(Theme.secondary).padding(.top, 10).padding(.leading, 8)
                                ForEach(cancelled) { TaskRow(instance: $0) }
                            }
                        }
                    }
                }
                .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 12)
            }

            // 5. 底部输入栏：最常用的入口，固定在下面
            VStack(alignment: .leading, spacing: 6) {
                if let q = QuickAdd.parse(newTitle, projects: store.plan.projects) {
                    Text(previewText(q)).font(.caption).foregroundStyle(Theme.secondary).padding(.leading, 6)
                }
                HStack(spacing: 10) {
                    Image(systemName: "plus").foregroundStyle(Theme.secondary)
                    TextField("添加任务，例如：读书 30　·　16:30 整理桌面 15　·　明天 写日记 20", text: $newTitle)
                        .textFieldStyle(.plain).onSubmit(addTemp)
                    if !newTitle.trimmingCharacters(in: .whitespaces).isEmpty {
                        Button("添加", action: addTemp).buttonStyle(PrimaryButtonStyle()).controlSize(.small)
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(Theme.raised, in: RoundedRectangle(cornerRadius: 14))
                Text("空格键或 \(GlobalHotKey.displayText)：开始／暂停计时　·　日本时间　·　数据只保存在这台 Mac")
                    .font(.caption).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 24).padding(.bottom, 14).padding(.top, 4)
        }
    }

    private func previewText(_ q: QuickTask) -> String {
        var parts = [q.dayOffset == 0 ? "将添加：" : (q.dayOffset == 1 ? "将添加到明天：" : "将添加到后天："), q.title]
        if let t = q.startTime { parts.insert(t + " ", at: 1) }
        if let m = q.minutes { parts.append(" · \(m) 分钟") } else { parts.append(" · 没写时长，不会算进计划线（例：读书 30）") }
        if let id = q.projectId, let p = store.plan.project(id) { parts.append(" · 归入「\(p.title)」") }
        else { parts.append(" · 临时任务") }
        return parts.joined()
    }

    private func shift(_ n: Int) {
        if let d = PlanDate.adding(days: n, to: day) { store.day = d; store.selectedTaskID = nil }
    }

    private func addTemp() {
        let t = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        store.addQuick(t, date: day)
        newTitle = ""
    }
}

/// 「‹  12月12日 周六 ▾  ›」：点中间弹出月历，点箭头前后一天
struct DayNavigator: View {
    @EnvironmentObject var store: PlanStore
    @Binding var day: String
    @State private var showCalendar = false

    private var label: String {
        guard let d = PlanDate.date(day) else { return day }
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN"); f.timeZone = PlanDate.timeZone
        f.dateFormat = "M月d日 EEE"
        return (day == PlanDate.todayKey ? "今天 · " : "") + f.string(from: d)
    }

    var body: some View {
        HStack(spacing: 0) {
            step(-1, "chevron.left", "前一天")
            Button {
                showCalendar = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "calendar").foregroundStyle(sage)
                    Text(label).font(.body.weight(.medium)).monospacedDigit()
                }
                .padding(.horizontal, 12).frame(height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showCalendar, arrowEdge: .bottom) {
                MiniCalendar(selected: day) { day = $0; showCalendar = false }
                    .environmentObject(store)
            }
            step(1, "chevron.right", "后一天")
        }
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }

    private func step(_ n: Int, _ icon: String, _ help: String) -> some View {
        Button { if let d = PlanDate.adding(days: n, to: day) { day = d } } label: {
            Image(systemName: icon).font(.callout.weight(.semibold)).frame(width: 30, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(help)
    }
}

/// 自己画的小月历：没有焦点框，今天有圆环，有任务的日子下面一个小点
struct MiniCalendar: View {
    @EnvironmentObject var store: PlanStore
    let selected: String
    let onPick: (String) -> Void
    @State private var month: Date

    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian); c.timeZone = PlanDate.timeZone; c.firstWeekday = 1; return c
    }()

    init(selected: String, onPick: @escaping (String) -> Void) {
        self.selected = selected; self.onPick = onPick
        _month = State(initialValue: PlanDate.date(selected) ?? Date())
    }

    private var title: String {
        let c = cal.dateComponents([.year, .month], from: month)
        return "\(c.year ?? 0)年\(c.month ?? 0)月"
    }

    /// 6 周 × 7 天，前后补上相邻月份的日期
    private var cells: [Date] {
        guard let first = cal.date(from: cal.dateComponents([.year, .month], from: month)) else { return [] }
        let lead = (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7
        guard let start = cal.date(byAdding: .day, value: -lead, to: first) else { return [] }
        return (0..<42).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                navButton("chevron.left") { shiftMonth(-1) }
                Button("今天") { month = Date(); onPick(PlanDate.todayKey) }
                    .buttonStyle(.plain).font(.caption.weight(.medium)).foregroundStyle(sage)
                navButton("chevron.right") { shiftMonth(1) }
            }
            HStack(spacing: 0) {
                ForEach(["日", "一", "二", "三", "四", "五", "六"], id: \.self) {
                    Text($0).font(.caption2).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity)
                }
            }
            let days = cells
            VStack(spacing: 2) {
                ForEach(0..<6, id: \.self) { row in
                    HStack(spacing: 2) {
                        ForEach(0..<7, id: \.self) { col in
                            if row * 7 + col < days.count { dayCell(days[row * 7 + col]) }
                        }
                    }
                }
            }
        }
        .padding(12).frame(width: 252)
    }

    private func dayCell(_ date: Date) -> some View {
        let key = PlanDate.key(date)
        let inMonth = cal.isDate(date, equalTo: month, toGranularity: .month)
        let isSel = key == selected, isToday = key == PlanDate.todayKey
        let hasTasks = store.instances(on: key).contains { !$0.isCancelled }
        return Button { onPick(key) } label: {
            VStack(spacing: 1) {
                Text("\(cal.component(.day, from: date))").font(.callout.monospacedDigit())
                Circle().fill(hasTasks ? (isSel ? Color.white : sage) : Color.clear).frame(width: 4, height: 4)
            }
            .frame(maxWidth: .infinity).frame(height: 34)
            .foregroundStyle(isSel ? Color.white : (inMonth ? Color.primary : Color.secondary.opacity(0.45)))
            .background(isSel ? sage : Color.clear, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(isToday && !isSel ? sage : Color.clear, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func navButton(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.caption.weight(.semibold)).frame(width: 24, height: 24).contentShape(Rectangle()) }
            .buttonStyle(.plain)
    }

    private func shiftMonth(_ n: Int) {
        if let m = cal.date(byAdding: .month, value: n, to: month) { month = m }
    }
}

struct TaskRow: View {
    @EnvironmentObject var store: PlanStore
    let instance: TaskInstance

    var body: some View {
        let done = store.isDone(instance.id, on: instance.date)
        let selected = store.selectedTaskID == instance.id
        HStack(spacing: 12) {
            if instance.isCancelled {
                Image(systemName: "xmark.circle").font(.title3).foregroundStyle(Theme.secondary)
            } else {
                Button { store.toggle(instance) } label: {
                    Image(systemName: done ? "checkmark.circle.fill" : "circle")
                        .font(.title3).foregroundStyle(done ? sage : Theme.secondary)
                        .contentTransition(.symbolEffect(.replace))
                        .symbolEffect(.bounce, value: done)
                }
                .buttonStyle(.plain)
                .accessibilityLabel((done ? "取消完成：" : "标记完成：") + instance.title)
            }
            Button { store.selectedTaskID = instance.id } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(instance.title).strikethrough(instance.isCancelled)
                        .foregroundStyle(done || instance.isCancelled ? .secondary : .primary).lineLimit(2)
                    HStack(spacing: 6) {
                        if let p = store.plan.project(instance.projectId) { Text(p.title).foregroundStyle(store.projectColor(p.id)) }
                        Text(instance.timeText)
                        if let m = instance.minimumMinutes { Text("最低 \(m) 分") }
                        if instance.isMaterialPending { Text("材料待选").foregroundStyle(.orange) }
                    }.font(.caption).foregroundStyle(Theme.secondary)
                    FocusMiniText(instance: instance)
                    if let n = store.note(instance.id, on: instance.date) {
                        Text("“\(n)”").font(.caption).foregroundStyle(Theme.secondary).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
            FocusRowButton(instance: instance)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(selected ? Theme.raised : Theme.card, in: RoundedRectangle(cornerRadius: 12))
        .opacity(done ? 0.75 : 1)
        .animation(.easeOut(duration: 0.25), value: done)
        .overlay(alignment: .leading) {
            Capsule().fill(store.projectColor(instance.projectId)).frame(width: 3).padding(.vertical, 10).padding(.leading, 4)
        }
    }
}

// MARK: - 任务详情

struct TaskDetailView: View {
    @EnvironmentObject var store: PlanStore
    let instance: TaskInstance
    @State private var editing: TaskEditor.Mode?
    @State private var showMovePicker = false
    @State private var moveDate = Date()

    private var project: Project? { store.plan.project(instance.projectId) }

    var body: some View {
        let done = store.isDone(instance.id, on: instance.date)
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(instance.title).font(.title.weight(.semibold))
                            Text([instance.timeText, project?.title ?? (instance.isTemporary ? "临时任务" : nil)]
                                .compactMap { $0 }.joined(separator: " · "))
                                .foregroundStyle(Theme.secondary)
                        }
                        Spacer()
                        if let d = instance.durationText {
                            Text(d).font(.callout).padding(.horizontal, 12).padding(.vertical, 5)
                                .overlay(Capsule().strokeBorder(sage.opacity(0.6)))
                        }
                    }
                    if instance.isCancelled {
                        banner("已取消的任务，保留在历史中。", icon: "xmark.circle", color: .secondary)
                    }
                    if instance.isMaterialPending {
                        banner("材料待选：具体视频与片段尚未确定。确定后用同一任务 ID 更新。", icon: "questionmark.circle", color: .orange)
                    }
                    if let at = store.completedAt(instance.id, on: instance.date) {
                        Label("已于 \(at.formatted(.dateTime.locale(Locale(identifier: "zh_CN")).month().day().hour().minute())) 标记完成",
                              systemImage: "checkmark.circle.fill").foregroundStyle(sage).font(.callout)
                    }
                    FocusPanel(instance: instance)
                    NoteField(instance: instance)
                    DetailBody(details: instance.details)
                }.padding(28)
            }
            Divider()
            HStack {
                Menu {
                    Button("编辑", systemImage: "pencil") { edit() }
                    if case .recurring(let ruleID) = instance.source, let rule = store.plan.recurringTasks.first(where: { $0.id == ruleID }) {
                        Button("编辑整个重复任务", systemImage: "repeat") { editing = .editRule(rule) }
                    }
                    if case .override(_, let ruleID) = instance.source, let rule = store.plan.recurringTasks.first(where: { $0.id == ruleID }) {
                        Button("编辑整个重复任务", systemImage: "repeat") { editing = .editRule(rule) }
                    }
                    Divider()
                    Button("移到明天", systemImage: "arrow.right.circle") {
                        if let t = PlanDate.adding(days: 1, to: instance.date) { store.move(instance, to: t) }
                    }
                    Button("选择日期…", systemImage: "calendar") {
                        moveDate = PlanDate.date(instance.date) ?? Date(); showMovePicker = true
                    }
                    if case .dated = instance.source, !instance.isCancelled {
                        Button("从明天起每天重复（90 天）", systemImage: "repeat") { store.makeDaily(instance) }
                    }
                    Divider()
                    if instance.isCancelled {
                        Button("恢复任务", systemImage: "arrow.uturn.backward") { store.restore(instance) }
                    } else {
                        Button("取消此任务", systemImage: "xmark.circle") { store.cancel(instance) }
                    }
                    if instance.isTemporary {
                        Button("删除临时任务", systemImage: "trash", role: .destructive) { store.deleteTemporary(instance) }
                    }
                } label: { Label("更多", systemImage: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).fixedSize()
                Button("编辑") { edit() }
                Spacer()
                if !instance.isCancelled {
                    Button { store.toggle(instance) } label: {
                        Text(done ? "取消完成" : "标记完成").frame(minWidth: 84)
                    }
                    .buttonStyle(PrimaryButtonStyle(muted: done)).controlSize(.large)
                }
            }.padding(16)
        }
        .background(.regularMaterial)
        .sheet(item: Binding(get: { editing.map(EditingBox.init) }, set: { editing = $0?.mode })) { box in
            TaskEditor(mode: box.mode).environmentObject(store)
        }
        .sheet(isPresented: $showMovePicker) {
            VStack(spacing: 16) {
                Text("移动到").font(.headline)
                DatePicker("日期", selection: $moveDate, displayedComponents: .date)
                    .datePickerStyle(.graphical).labelsHidden().environment(\.timeZone, PlanDate.timeZone)
                Text("完成记录保留在原日期，新日期重新开始。").font(.caption).foregroundStyle(Theme.secondary)
                HStack {
                    Spacer()
                    Button("取消") { showMovePicker = false }
                    Button("移动") { store.move(instance, to: PlanDate.key(moveDate)); showMovePicker = false }
                        .keyboardShortcut(.defaultAction)
                }
            }.padding(20).frame(width: 320)
        }
    }

    private func edit() {
        switch instance.source {
        case .recurring: editing = .editTask(store.editableTask(for: instance), isRecurringInstance: true)
        case .override: editing = .editTask(store.editableTask(for: instance), isRecurringInstance: true)
        case .dated: editing = .editTask(store.editableTask(for: instance), isRecurringInstance: false)
        }
    }

    private func banner(_ text: String, icon: String, color: Color) -> some View {
        Label(text, systemImage: icon).font(.callout).foregroundStyle(color)
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct EditingBox: Identifiable {
    let mode: TaskEditor.Mode
    var id: String {
        switch mode {
        case .newTask: return "new"
        case .editTask(let t, _): return "task-" + t.id
        case .editRule(let r): return "rule-" + r.id
        }
    }
}

/// 「今天的小记」：每个任务每天一句话，比如“读到第 30 页”。写完按回车或点到别处就保存。
struct NoteField: View {
    @EnvironmentObject var store: PlanStore
    let instance: TaskInstance
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(instance.date == PlanDate.todayKey ? "今天的小记" : "这一天的小记").font(.caption).foregroundStyle(Theme.secondary)
            TextField("写一句话，例如：读到第 30 页", text: $text, axis: .vertical)
                .lineLimit(1...3).textFieldStyle(.plain).focused($focused)
                .padding(10).background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                .onSubmit(commit)
                .onChange(of: text) { _, new in if new.count > TaskNote.maximumLength { text = String(new.prefix(TaskNote.maximumLength)) } }
                .onChange(of: focused) { _, now in if !now { commit() } }
        }
        .onAppear { text = store.note(instance.id, on: instance.date) ?? "" }
        .onDisappear(perform: commit)
    }

    private func commit() { store.setNote(text, for: instance) }
}

struct DetailBody: View {
    let details: TaskDetails

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if !details.summary.isEmpty { Text(details.summary).font(.body).textSelection(.enabled) }
            if !details.steps.isEmpty {
                section("步骤") {
                    ForEach(Array(details.steps.enumerated()), id: \.offset) { i, step in
                        HStack(alignment: .firstTextBaseline, spacing: 14) {
                            Text(String(format: "%02d", i + 1)).font(.callout.monospacedDigit()).foregroundStyle(Theme.secondary)
                            Text(step).textSelection(.enabled)
                            Spacer(minLength: 0)
                        }.padding(.vertical, 8)
                        Divider()
                    }
                }
            }
            if !details.materials.isEmpty {
                section("材料") {
                    ForEach(details.materials, id: \.self) { m in
                        if let url = URL(string: m) { Link(m, destination: url).lineLimit(1) } else { Text(m) }
                    }
                }
            }
            if !details.exercise.isEmpty { section("练习") { Text(details.exercise).textSelection(.enabled) } }
            if !details.completionCriteria.isEmpty {
                section("完成标准") { Text(details.completionCriteria).textSelection(.enabled) }
            }
            if !details.notes.isEmpty {
                section("备注") {
                    ForEach(details.notes, id: \.self) { Text($0).foregroundStyle(Theme.secondary).textSelection(.enabled) }
                }
            }
        }
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(Theme.secondary)
            content()
        }
    }
}
