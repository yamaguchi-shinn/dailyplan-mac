import SwiftUI
import WidgetKit
import AppIntents

// MARK: - 勾选（不打开主应用）

struct ToggleTaskIntent: AppIntent {
    static var title: LocalizedStringResource = "切换任务完成状态"
    static var isDiscoverable = false

    @Parameter(title: "任务") var instanceID: String
    @Parameter(title: "日期") var date: String

    init() {}
    init(instanceID: String, date: String) {
        self.instanceID = instanceID
        self.date = date
    }

    func perform() async throws -> some IntentResult {
        try PlanRepository.shared().toggleCompletion(instanceID: instanceID, date: date)
        return .result()
    }
}

// MARK: - 开始／暂停计时（不打开主应用）

struct ToggleFocusIntent: AppIntent {
    static var title: LocalizedStringResource = "开始或暂停计时"
    static var isDiscoverable = false

    @Parameter(title: "任务") var instanceID: String
    @Parameter(title: "日期") var date: String
    @Parameter(title: "名称") var taskTitle: String
    @Parameter(title: "项目") var projectId: String?

    init() {}
    init(instanceID: String, date: String, title: String, projectId: String?) {
        self.instanceID = instanceID
        self.date = date
        self.taskTitle = title
        self.projectId = projectId
    }

    func perform() async throws -> some IntentResult {
        let repo = try PlanRepository.shared()
        if try repo.loadFocus().isRunning(instanceID: instanceID, taskDate: date) {
            try repo.stopFocus()
        } else if date == PlanDate.todayKey {   // 只给今天的任务计时
            try repo.startFocus(instanceID: instanceID, taskDate: date, title: taskTitle, projectId: projectId)
        }
        return .result()
    }
}

// MARK: - 时间线

struct DayEntry: TimelineEntry {
    enum State {
        case ready(tasks: [TaskInstance], done: Set<String>)
        case noPlan
        case failed(String)
    }
    var date: Date
    var day: String
    var state: State
    /// 正在计时的任务（没有则为 nil）
    var active: ActiveFocus? = nil
    /// 当天每个任务已记录的专注秒数（不含正在计时的这一段）
    var focusSeconds: [String: Int] = [:]
    /// 当天已记录的专注总秒数（不含正在计时的这一段）
    var recordedToday: Int = 0
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> DayEntry {
        DayEntry(date: Date(), day: PlanDate.todayKey, state: .ready(tasks: [], done: []))
    }

    func getSnapshot(in context: Context, completion: @escaping (DayEntry) -> Void) {
        completion(entry(for: Date()))
    }

    /// 当前一条 + 下一个日本时间 0 点一条；到点后系统再请求新的时间线。
    func getTimeline(in context: Context, completion: @escaping (Timeline<DayEntry>) -> Void) {
        let now = Date()
        let midnight = PlanDate.nextMidnight(after: now)
        let entries = [entry(for: now), entry(for: midnight)]
        completion(Timeline(entries: entries, policy: .after(midnight.addingTimeInterval(60))))
    }

    private func entry(for date: Date) -> DayEntry {
        let day = PlanDate.key(date)
        do {
            let repo = try PlanRepository.shared()
            guard let plan = try repo.loadPlan() else { return DayEntry(date: date, day: day, state: .noPlan) }
            // 显示当天所有未取消的任务（不再限定项目，计划里有什么就显示什么）
            let tasks = plan.activeInstances(on: day)
            let done = Set(try repo.loadCompletions().values.filter { $0.date == day }.map(\.instanceID))
            // 专注记录读不出来时不影响小组件的其他显示
            let focus = (try? repo.loadFocus()) ?? FocusLog()
            let perTask = Dictionary(grouping: focus.sessions.filter { $0.taskDate == day }, by: \.instanceID)
                .mapValues { $0.reduce(0) { $0 + $1.seconds } }
            return DayEntry(date: date, day: day, state: .ready(tasks: tasks, done: done),
                            active: focus.active, focusSeconds: perTask, recordedToday: focus.seconds(on: day))
        } catch {
            return DayEntry(date: date, day: day, state: .failed(error.localizedDescription))
        }
    }
}

// MARK: - 视图

struct TaskWidgetView: View {
    var entry: DayEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode

    /// 柔和灰绿，仅在全彩模式使用；染色／单色模式交由系统处理
    private var accent: Color {
        renderingMode == .fullColor ? Color(red: 0.39, green: 0.50, blue: 0.40) : .primary
    }

    private var maxRows: Int {
        switch family {
        case .systemSmall: return 2
        case .systemMedium: return 3
        default: return 5   // 大尺寸：上面有圆环，下面最多列 5 行
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !showsRing { header }
            switch entry.state {
            case .ready(let tasks, let done):
                if tasks.isEmpty {
                    message(icon: "calendar", title: "今天尚未安排", subtitle: "在主应用的“计划”中添加任务",
                            link: PlanLink.url(date: entry.day), linkTitle: "打开计划")
                } else if tasks.allSatisfy({ done.contains($0.id) }) {
                    allDone
                } else {
                    ringLayout(tasks, done: done)
                }
            case .noPlan:
                message(icon: "square.and.arrow.down", title: "尚未导入计划", subtitle: nil,
                        link: PlanLink.url(date: entry.day), linkTitle: "打开主应用导入")
            case .failed(let error):
                message(icon: "exclamationmark.triangle", title: "无法读取任务", subtitle: error,
                        link: PlanLink.url(date: entry.day), linkTitle: "打开主应用")
            }
        }
        .containerBackground(for: .widget) { Color.clear }
    }

    private var counts: (done: Int, total: Int)? {
        guard case .ready(let tasks, let done) = entry.state else { return nil }
        return (tasks.filter { done.contains($0.id) }.count, tasks.count)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
                Text("今日任务")
                    .font(family == .systemSmall ? .headline : .title3.weight(.semibold))
                HStack(spacing: 4) {
                    Text(PlanDate.display(entry.day))
                    if family != .systemSmall, entry.recordedToday >= 60 {
                        Text("· 已专注 " + FocusLog.durationText(entry.recordedToday))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if let c = counts, c.total > 0 {
                Text("\(c.done) / \(c.total)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("已完成 \(c.done) 项，共 \(c.total) 项")
            }
        }
        .padding(.bottom, family == .systemSmall ? 6 : 8)
    }

    @ViewBuilder
    private func list(_ tasks: [TaskInstance], done: Set<String>) -> some View {
        // 按计划顺序显示，打勾后位置不变；放不下的通过“查看全部”进入主应用
        let overflow = tasks.count > maxRows
        let shown: [TaskInstance] = Array(tasks.prefix(maxRows))
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, task in
                if index > 0 && family != .systemSmall {
                    Divider().padding(.leading, 28)
                }
                row(task, isDone: done.contains(task.id))
            }
            Spacer(minLength: 0)
            if overflow {
                Link(destination: PlanLink.url(date: entry.day)) {
                    HStack(spacing: 2) {
                        Text("查看全部 \(tasks.count) 项")
                        Image(systemName: "chevron.right").imageScale(.small)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: family == .systemSmall ? .leading : .center)
                }
            }
        }
    }

    private func row(_ task: TaskInstance, isDone: Bool) -> some View {
        HStack(spacing: 8) {
            Link(destination: PlanLink.url(date: entry.day, task: task.id)) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(desktopTitle(task))
                            .font(family == .systemSmall ? .subheadline : .body)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .foregroundStyle(isDone ? .secondary : .primary)
                        Spacer(minLength: 4)
                        if isDone {
                            Image(systemName: "checkmark")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(accent)
                                .widgetAccentable()
                        } else if isRunning(task), let a = entry.active {
                            // 走动的时钟：由系统自己刷新，不需要小组件不停重绘
                            Text(a.startedAt, style: .timer)
                                .font(.caption.monospacedDigit().weight(.medium))
                                .foregroundStyle(accent)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 52, alignment: .trailing)
                        } else if family != .systemSmall, let secs = entry.focusSeconds[task.id], secs >= 60 {
                            Text(FocusLog.durationText(secs))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        } else if family != .systemSmall, let time = task.startTime {
                            Text(time)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                    }
                    progressBar(task, isDone: isDone)
                }
                .contentShape(Rectangle())
            }

            // 开始／暂停计时：只给今天、没完成的任务
            if !isDone, entry.day == PlanDate.todayKey {
                let running = isRunning(task)
                Button(intent: ToggleFocusIntent(instanceID: task.id, date: entry.day, title: task.title, projectId: task.projectId)) {
                    Image(systemName: running ? "pause.circle.fill" : "play.circle")
                        .font(.system(size: family == .systemSmall ? 17 : 19, weight: .regular))
                        .foregroundStyle(running ? accent : Color.secondary)
                        .widgetAccentable(running)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .accessibilityLabel((running ? "暂停计时：" : "开始计时：") + task.title)
            }
        }
        .padding(.vertical, family == .systemSmall ? 3 : (family == .systemLarge ? 6 : 4))
    }

    /// 每个任务一条细进度条：今天已计时 ÷ 计划时长。没写时长的任务只在完成后显示满条。
    @ViewBuilder
    private func progressBar(_ task: TaskInstance, isDone: Bool) -> some View {
        let planned = Double((task.durationMinutes ?? 0) * 60)
        let recorded = Double(entry.focusSeconds[task.id] ?? 0)
        if isDone {
            ProgressView(value: 1).progressViewStyle(.linear).tint(accent).widgetAccentable()
        } else if planned > 0 {
            if isRunning(task), let a = entry.active {
                // 正在计时：进度条自己走动（起点 = 开始时间 − 今天已记的秒数）
                let start = a.startedAt.addingTimeInterval(-recorded)
                ProgressView(timerInterval: start...start.addingTimeInterval(planned), countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                    .progressViewStyle(.linear).tint(accent).widgetAccentable()
            } else {
                ProgressView(value: min(1, recorded / planned)).progressViewStyle(.linear).tint(accent).widgetAccentable()
            }
        } else {
            ProgressView(value: 0).progressViewStyle(.linear).opacity(0.35)
        }
    }

    // MARK: 大圆环布局

    /// 有任务且没全部做完时，用圆环布局（不显示上面的「今日任务」标题行）
    private var showsRing: Bool {
        guard case .ready(let tasks, let done) = entry.state else { return false }
        return !tasks.isEmpty && !tasks.allSatisfy { done.contains($0.id) }
    }

    private func plannedSeconds(_ t: TaskInstance) -> Int { (t.durationMinutes ?? 0) * 60 }

    /// 今天整体进度：已计时 ÷ 计划时长（做完的按满算；都没写时长就退回「完成件数 ÷ 总数」）
    private func overall(_ tasks: [TaskInstance], done: Set<String>) -> Double {
        let planned = tasks.reduce(0) { $0 + plannedSeconds($1) }
        guard planned > 0 else {
            return tasks.isEmpty ? 0 : Double(tasks.filter { done.contains($0.id) }.count) / Double(tasks.count)
        }
        var got = 0
        for t in tasks {
            let p = plannedSeconds(t)
            if done.contains(t.id) { got += p; continue }
            var secs = entry.focusSeconds[t.id] ?? 0
            if isRunning(t), let a = entry.active { secs += max(0, Int(entry.date.timeIntervalSince(a.startedAt))) }
            got += min(p, secs)
        }
        return min(1, Double(got) / Double(planned))
    }

    private func ring(_ value: Double, size: CGFloat, line: CGFloat) -> some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.12), lineWidth: line)
            Circle().trim(from: 0, to: max(0.004, value))
                .stroke(accent, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
            VStack(spacing: 0) {
                Text("\(Int((value * 100).rounded()))%")
                    .font(.system(size: size * 0.26, weight: .bold).monospacedDigit())
                Text("今天").font(.system(size: size * 0.12)).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
    }

    private func currentTask(_ tasks: [TaskInstance], done: Set<String>) -> TaskInstance? {
        tasks.first(where: { isRunning($0) }) ?? tasks.first(where: { !done.contains($0.id) })
    }

    @ViewBuilder
    private func ringLayout(_ tasks: [TaskInstance], done: Set<String>) -> some View {
        let value = overall(tasks, done: done)
        let cur = currentTask(tasks, done: done)
        let rest = tasks.filter { !done.contains($0.id) && $0.id != cur?.id }
        switch family {
        case .systemSmall:
            VStack(spacing: 6) {
                Spacer(minLength: 0)
                ring(value, size: 88, line: 9)
                if let cur {
                    HStack(spacing: 4) {
                        Text(cur.shortTitle).font(.subheadline.weight(.semibold)).lineLimit(1)
                        if entry.day == PlanDate.todayKey { focusButton(cur, size: 18) }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
        case .systemMedium:
            HStack(spacing: 14) {
                ring(value, size: 92, line: 10)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(tasks.prefix(4).enumerated()), id: \.element.id) { _, t in
                        pickRow(t, isDone: done.contains(t.id))
                    }
                    if tasks.count > 4 {
                        Link(destination: PlanLink.url(date: entry.day)) {
                            Text("还有 \(tasks.count - 4) 项 ›").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .frame(maxHeight: .infinity)
        default:
            VStack(alignment: .leading, spacing: 8) {
                ringTop(value: value, cur: cur, rest: [], ringSize: 96, line: 10)
                Divider()
                list(tasks, done: done)
            }
        }
    }

    private func ringTop(value: Double, cur: TaskInstance?, rest: [TaskInstance], ringSize: CGFloat, line: CGFloat) -> some View {
        HStack(spacing: 16) {
            ring(value, size: ringSize, line: line)
            VStack(alignment: .leading, spacing: 2) {
                if let cur {
                    Text(isRunning(cur) ? "正在做" : "下一件").font(.caption).foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        Text(cur.title).font(.title3.weight(.semibold)).lineLimit(1)
                        if entry.day == PlanDate.todayKey { focusButton(cur, size: 20) }
                    }
                    if isRunning(cur), let a = entry.active {
                        Text(a.startedAt, style: .timer).font(.subheadline.monospacedDigit()).foregroundStyle(accent)
                    } else if let p = cur.durationMinutes {
                        let secs = (entry.focusSeconds[cur.id] ?? 0) / 60
                        Text("\(secs) / \(p) 分").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                if !rest.isEmpty {
                    Text("接下来").font(.caption).foregroundStyle(.secondary).padding(.top, 6)
                    Text(rest.map(\.title).joined(separator: " · ")).font(.footnote).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
    }

    /// 中尺寸右边的一行：任务名＋进度文字＋▶（每个任务都能自己选着开始）
    private func pickRow(_ t: TaskInstance, isDone: Bool) -> some View {
        let running = isRunning(t)
        return HStack(spacing: 6) {
            Link(destination: PlanLink.url(date: entry.day, task: t.id)) {
                HStack(spacing: 6) {
                    Text(t.title)
                        .font(.callout.weight(running ? .semibold : .regular))
                        .foregroundStyle(isDone ? .secondary : .primary)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if isDone {
                        Image(systemName: "checkmark").font(.caption2.weight(.semibold)).foregroundStyle(accent).widgetAccentable()
                    } else if running, let a = entry.active {
                        Text(a.startedAt, style: .timer).font(.caption.monospacedDigit()).foregroundStyle(accent)
                            .multilineTextAlignment(.trailing).frame(width: 48, alignment: .trailing)
                    } else if let p = t.durationMinutes {
                        Text("\((entry.focusSeconds[t.id] ?? 0) / 60)/\(p)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            if !isDone, entry.day == PlanDate.todayKey { focusButton(t, size: 19) }
        }
        .padding(.vertical, 4)
    }

    private func focusButton(_ task: TaskInstance, size: CGFloat) -> some View {
        let running = isRunning(task)
        return Button(intent: ToggleFocusIntent(instanceID: task.id, date: entry.day, title: task.title, projectId: task.projectId)) {
            Image(systemName: running ? "pause.circle.fill" : "play.circle")
                .font(.system(size: size, weight: .regular))
                .foregroundStyle(running ? accent : Color.secondary)
                .widgetAccentable(running)
        }
        .buttonStyle(.plain)
        .accessibilityLabel((running ? "暂停计时：" : "开始计时：") + task.title)
    }

    private func isRunning(_ task: TaskInstance) -> Bool {
        entry.active?.instanceID == task.id && entry.active?.taskDate == entry.day
    }

    private func desktopTitle(_ task: TaskInstance) -> String {
        let title = family == .systemSmall ? task.shortTitle : task.title
        return title
    }

    private var allDone: some View {
        VStack(spacing: family == .systemSmall ? 4 : 6) {
            Spacer(minLength: 0)
            if family != .systemSmall {
                Image(systemName: "checkmark.circle")
                    .font(.system(size: family == .systemLarge ? 48 : 30, weight: .light))
                    .foregroundStyle(accent)
                    .widgetAccentable()
            }
            Text("今天的事都做完了")
                .font(family == .systemSmall ? .subheadline.weight(.semibold) : .headline)
            if family != .systemSmall {
                Text("明天继续，今晚好好休息")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Link(destination: PlanLink.url(date: entry.day)) {
                Text("查看任务")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
    }

    private func message(icon: String, title: String, subtitle: String?, link: URL, linkTitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Spacer(minLength: 0)
            Label(title, systemImage: icon).font(.subheadline.weight(.medium))
            if let subtitle {
                Text(subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(3)
            }
            Link(destination: link) {
                Text(linkTitle + " ›").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@main
struct DailyPlanWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PlanRepository.widgetKind, provider: Provider()) { entry in
            TaskWidgetView(entry: entry)
        }
        .configurationDisplayName("今日任务")
        .description("显示今天计划里的所有任务，左边大圆环显示今天整体进度（已计时 ÷ 计划时长），右边是正在做和接下来的事。点 ▶ 开始计时，点任务名查看详情。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .containerBackgroundRemovable(true)
    }
}
