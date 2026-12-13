import SwiftUI
import Charts

// 专注计时的界面。每个元素只做一件事：
//  · RunningFocusBar  顶部「正在专注」条：看读数、暂停
//  · FocusSummaryBar  顶部细进度条：今天专注多少 / 计划多少
//  · FocusRowButton   任务行右侧 ▶/⏸：开始或暂停这一项
//  · FocusMiniText    任务行第二行：这项已专注多少
//  · FocusPanel       任务详情里的面板：计时、累计、补记
//  · FocusView        「专注」页：折线图（计划 vs 实际）、一句话反馈、分类汇总、今天的记录

/// 每秒刷新的包装：只有正在计时才每秒重绘，不计时时不重绘
struct Ticking<Content: View>: View {
    let active: Bool
    let content: (Date) -> Content
    init(active: Bool, @ViewBuilder content: @escaping (Date) -> Content) { self.active = active; self.content = content }
    var body: some View {
        if active {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in content(ctx.date) }
        } else {
            content(Date())
        }
    }
}

extension PlanStore {
    func runElapsed(at now: Date) -> Int {
        focus.active.map { max(0, Int(now.timeIntervalSince($0.startedAt))) } ?? 0
    }

    /// 某天的专注秒数（含正在计时的这一段）
    func liveSeconds(on day: String, now: Date) -> Int {
        let running = focus.active.map { PlanDate.key($0.startedAt) == day } ?? false
        return focus.seconds(on: day) + (running ? runElapsed(at: now) : 0)
    }

    /// 某任务实例的累计秒数（含正在计时的这一段）
    func liveSeconds(for inst: TaskInstance, now: Date) -> Int {
        focus.recordedSeconds(instanceID: inst.id, taskDate: inst.date) + (isRunning(inst) ? runElapsed(at: now) : 0)
    }

    func categoryName(_ id: String?) -> String {
        guard let id else { return "临时任务" }
        return plan.project(id)?.title ?? id
    }
}

/// “已超 5 分钟”：超过计划不是错误，只用灰色安静地显示
private func overText(spentSeconds: Int, plannedMinutes: Int) -> String? {
    guard plannedMinutes > 0, spentSeconds > plannedMinutes * 60 else { return nil }
    return "已超 \((spentSeconds - plannedMinutes * 60) / 60) 分钟"
}

// MARK: - 顶部「正在专注」条

struct RunningFocusBar: View {
    @EnvironmentObject var store: PlanStore
    /// true：只显示「睡眠后已暂停」之类的提示，不显示计时条（计时由大卡片显示）
    var noticeOnly = false
    @AppStorage(FocusLog.restHintDefaultsKey) private var restMinutes = FocusLog.restHintDefaultMinutes

    var body: some View {
        if !noticeOnly, let a = store.focus.active {
            Ticking(active: true) { now in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Image(systemName: "record.circle").foregroundStyle(sage)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("正在专注").font(.caption).foregroundStyle(Theme.secondary)
                            Text(a.title).lineLimit(1)
                        }
                        Spacer()
                        Text(FocusLog.clockText(store.runElapsed(at: now)))
                            .font(.title2.monospacedDigit().weight(.medium)).foregroundStyle(sage)
                        Button { store.pauseFocus() } label: { Label("暂停", systemImage: "pause.fill") }
                            .buttonStyle(PrimaryButtonStyle())
                    }
                    if store.focus.isForgotten(now: now) {
                        Text("已经计时超过 3 小时。如果是忘了暂停，点“暂停”后，到“专注”页可以删除这一段并补记实际时间。")
                            .font(.caption).foregroundStyle(.orange)
                    } else if let hint = FocusLog.restHint(elapsedSeconds: store.runElapsed(at: now), thresholdMinutes: restMinutes) {
                        Text(hint).font(.caption).foregroundStyle(Theme.secondary)
                    }
                }
                .padding(10).background(sage.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            }
        } else if store.focus.active == nil, let notice = store.focusNotice {
            HStack(alignment: .top) {
                Image(systemName: "moon.zzz").foregroundStyle(Theme.secondary)
                Text(notice).font(.caption).foregroundStyle(Theme.secondary)
                Spacer()
                Button("知道了") { store.focusNotice = nil }.buttonStyle(.borderless).font(.caption)
            }
            .padding(10).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
        }
    }
}

// MARK: - 顶部细进度条：今天专注多少 / 计划多少

struct FocusSummaryBar: View {
    @EnvironmentObject var store: PlanStore
    let day: String

    var body: some View {
        let planned = store.plan.plannedMinutes(on: day)
        let running = store.focus.active.map { PlanDate.key($0.startedAt) == day } ?? false
        if planned > 0 || store.focus.seconds(on: day) > 0 || running {
            Ticking(active: running) { now in
                let spent = store.liveSeconds(on: day, now: now)
                let ratio = planned > 0 ? min(1.0, Double(spent) / Double(planned * 60)) : 1.0
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(day == PlanDate.todayKey ? "今日专注" : "当天专注").font(.caption).foregroundStyle(Theme.secondary)
                        Spacer()
                        Text(summaryText(spent: spent, planned: planned)).font(.caption.monospacedDigit())
                    }
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.raised)
                            Capsule().fill(sage).frame(width: g.size.width * ratio).animation(.easeOut(duration: 0.4), value: ratio)
                        }
                    }.frame(height: 5)
                }
            }
        }
    }

    private func summaryText(spent: Int, planned: Int) -> String {
        var t = FocusLog.durationText(spent)
        if planned > 0 { t += " / 计划 \(planned)分" }
        if let over = overText(spentSeconds: spent, plannedMinutes: planned) { t += " · " + over }
        return t
    }
}

// MARK: - 任务行：▶/⏸ 与已专注时间

struct FocusRowButton: View {
    @EnvironmentObject var store: PlanStore
    let instance: TaskInstance

    var body: some View {
        // 只给今天、未取消的任务计时；其他日期在详情里补记
        if !instance.isCancelled && instance.date == PlanDate.todayKey {
            let running = store.isRunning(instance)
            Button { store.toggleFocus(instance) } label: {
                Image(systemName: running ? "pause.circle.fill" : "play.circle")
                    .font(.title2).foregroundStyle(running ? sage : Theme.secondary)
            }
            .buttonStyle(.plain)
            .help(running ? "暂停计时" : "开始计时")
            .accessibilityLabel((running ? "暂停计时：" : "开始计时：") + instance.title)
        }
    }
}

struct FocusMiniText: View {
    @EnvironmentObject var store: PlanStore
    let instance: TaskInstance

    var body: some View {
        let recorded = store.focus.recordedSeconds(instanceID: instance.id, taskDate: instance.date)
        let running = store.isRunning(instance)
        if recorded > 0 || running {
            Ticking(active: running) { now in
                let spent = store.liveSeconds(for: instance, now: now)
                var t = "已专注 " + FocusLog.durationText(spent)
                if let d = instance.durationMinutes, d > 0 { t += " / \(d)分" }
                if let over = overText(spentSeconds: spent, plannedMinutes: instance.durationMinutes ?? 0) { t += " · " + over }
                else if let m = instance.minimumMinutes, spent >= m * 60 { t += " · 已达最低量" }
                return Text(t).font(.caption.monospacedDigit()).foregroundStyle(running ? sage : Theme.secondary)
            }
        }
    }
}

// MARK: - 任务详情里的专注面板

struct FocusPanel: View {
    @EnvironmentObject var store: PlanStore
    let instance: TaskInstance
    @State private var showManual = false
    @State private var manualMinutes = 15

    var body: some View {
        if !instance.isCancelled {
            let running = store.isRunning(instance)
            let isToday = instance.date == PlanDate.todayKey
            Ticking(active: running) { now in
                let total = store.liveSeconds(for: instance, now: now)
                let planned = instance.durationMinutes ?? 0
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(running ? "本次计时" : "专注计时").font(.caption).foregroundStyle(Theme.secondary)
                            Text(FocusLog.clockText(running ? store.runElapsed(at: now) : 0))
                                .font(.system(size: 34, weight: .light).monospacedDigit())
                                .foregroundStyle(running ? sage : Theme.secondary)
                        }
                        Spacer()
                        if isToday {
                            Button { store.toggleFocus(instance) } label: {
                                Label(running ? "暂停" : "开始", systemImage: running ? "pause.fill" : "play.fill")
                                    .frame(minWidth: 64)
                            }
                            .buttonStyle(PrimaryButtonStyle()).controlSize(.large)
                        }
                    }
                    HStack(spacing: 6) {
                        Text("累计 " + FocusLog.durationText(total))
                        if planned > 0 { Text("· 计划 \(planned)分") }
                        if let over = overText(spentSeconds: total, plannedMinutes: planned) { Text("· " + over) }
                        Spacer()
                        Button("补记时间…") { showManual = true }.buttonStyle(.borderless)
                    }
                    .font(.callout.monospacedDigit()).foregroundStyle(Theme.secondary)
                    if !isToday {
                        Text("只能给今天的任务计时；其他日期的任务可以用“补记时间”。").font(.caption).foregroundStyle(Theme.secondary)
                    }
                }
                .padding(14).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
            }
            .popover(isPresented: $showManual, arrowEdge: .bottom) { manualEntry }
        }
    }

    private var manualEntry: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("补记这项任务的专注时间").font(.headline)
            Text("忘了开始计时时使用。记录会出现在“专注”页，也可以删除。").font(.caption).foregroundStyle(Theme.secondary)
            HStack {
                ForEach([10, 15, 30, 60], id: \.self) { m in
                    Button("\(m)分") { manualMinutes = m }
                        .buttonStyle(.bordered).tint(manualMinutes == m ? sage : nil)
                }
            }
            Stepper("\(manualMinutes) 分钟", value: $manualMinutes, in: 1...FocusLog.maximumManualMinutes, step: 5)
            HStack {
                Spacer()
                Button("取消") { showManual = false }
                Button("记录") { store.addManualFocus(minutes: manualMinutes, for: instance); showManual = false }
                    .keyboardShortcut(.defaultAction)
            }
        }.padding(16).frame(width: 320)
    }
}

// MARK: - 「专注」页

struct FocusView: View {
    @EnvironmentObject var store: PlanStore
    @State private var range = 7
    @State private var scope: ProjectScope = .all
    @State private var pendingDelete: FocusSession?

    var body: some View {
        let running = store.focus.active != nil
        ScrollView {
            Ticking(active: running) { now in content(now: now) }
                .padding(24).frame(maxWidth: 820, alignment: .leading)
        }
        .confirmationDialog("删除这条专注记录？", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            presenting: pendingDelete) { s in
            Button("删除", role: .destructive) { store.deleteFocusSession(s.id); pendingDelete = nil }
            Button("取消", role: .cancel) { pendingDelete = nil }
        } message: { s in
            Text("\(s.title)：\(FocusLog.durationText(s.seconds))。删除后不能恢复。")
        }
    }

    private func content(now: Date) -> some View {
        let today = PlanDate.todayKey
        var points = store.focus.dayPoints(plan: store.plan, endingOn: today, days: range, scope: scope)
        // 正在计时的这一段也算进今天，折线随之更新
        if let a = store.focus.active, PlanDate.key(a.startedAt) == today, scope.matches(a.projectId), let last = points.indices.last {
            points[last].focusMinutes += Double(store.runElapsed(at: now)) / 60
        }
        let todaySeconds = Int(((points.last?.focusMinutes ?? 0) * 60).rounded())
        let totalFocus = points.reduce(0.0) { $0 + $1.focusMinutes }
        let avg = Int((totalFocus / Double(max(points.count, 1))).rounded())
        let streak = store.focus.streak(endingOn: today)
        let best = store.focus.bestStreak(endingOn: today)
        let isEmpty = store.focus.sessions.isEmpty && store.focus.active == nil

        return VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 2) {
                Text("专注").font(.largeTitle.weight(.semibold))
                Text("时间来自“今天”页的计时。日本时间。").foregroundStyle(Theme.secondary)
            }
            RunningFocusBar()
            HStack(spacing: 12) {
                StatCard(title: scope == .all ? "今天" : "今天 · " + scopeName, value: FocusLog.durationText(todaySeconds), caption: planCaption(today))
                StatCard(title: "连续", value: "\(streak) 天", caption: "每天至少专注 10 分钟 · 最长 \(max(best, streak)) 天")
                StatCard(title: "最近 \(range) 天平均", value: "\(avg) 分/天", caption: "含没有记录的日子")
            }
            let mins = store.focus.minimumDays(plan: store.plan, endingOn: today, days: range)
            if mins.total > 0 {
                Text("最近 \(range) 天设了最低量的日子有 \(mins.total) 天，其中 \(mins.met) 天全部做到了最低量。")
                    .font(.callout).foregroundStyle(Theme.secondary)
            }
            if isEmpty { howTo }

            scopeChips
            HStack {
                Text(scope == .all ? "每天的计划与实际" : "每天的计划与实际 · " + scopeName).font(.headline)
                Spacer()
                Picker("范围", selection: $range) {
                    Text("7天").tag(7); Text("14天").tag(14); Text("30天").tag(30)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 180)
            }
            chart(points)
            Text(FocusLog.feedback(points: points)).font(.callout).foregroundStyle(Theme.secondary)

            if scope == .all, let line = reviewLine(points) { Text(line).font(.callout).foregroundStyle(Theme.secondary) }
            heatmapSection(now: now)
            categorySection(points)
            sessionSection(today)
            restHintSetting
        }
    }

    // MARK: 热力图

    private static let heatWeeks = 16

    private func heatColor(_ level: Int) -> Color {
        switch level {
        case 0: return Color.primary.opacity(0.08)
        case 1: return sage.opacity(0.35)
        case 2: return sage.opacity(0.65)
        default: return sage
        }
    }

    private func heatmapSection(now: Date) -> some View {
        let today = PlanDate.todayKey
        var extra = 0
        if let a = store.focus.active, PlanDate.key(a.startedAt) == today, scope.matches(a.projectId) { extra = store.runElapsed(at: now) }
        let cols = store.focus.heatmap(plan: store.plan, endingOn: today, weeks: Self.heatWeeks, scope: scope, todayExtraSeconds: extra)
        let activeDays = cols.flatMap { $0 }.filter { !$0.isFuture && $0.level > 0 }.count
        let labels = ["一", "", "三", "", "五", "", "日"]
        return VStack(alignment: .leading, spacing: 10) {
            Text(scope == .all ? "最近 \(Self.heatWeeks) 周" : "最近 \(Self.heatWeeks) 周 · " + scopeName).font(.headline)
            HStack(alignment: .top, spacing: 4) {
                VStack(spacing: 4) {
                    ForEach(0..<7, id: \.self) { i in
                        Text(labels[i]).font(.system(size: 10)).foregroundStyle(Theme.secondary).frame(width: 14, height: 16)
                    }
                }
                ForEach(cols.indices, id: \.self) { c in
                    VStack(spacing: 4) {
                        ForEach(cols[c]) { cell in
                            RoundedRectangle(cornerRadius: 3).fill(heatColor(cell.level)).frame(width: 16, height: 16)
                                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.primary.opacity(cell.day == today ? 0.55 : 0), lineWidth: 1.5))
                                .opacity(cell.isFuture ? 0 : 1)
                                .help(PlanDate.display(cell.day) + (cell.seconds > 0 ? " · " + FocusLog.durationText(cell.seconds) : " · 没有记录"))
                        }
                    }
                }
            }
            HStack(spacing: 6) {
                ForEach([(0, "没记录"), (1, "有记录"), (2, "做到最低量"), (3, "做到计划时长")], id: \.0) { item in
                    RoundedRectangle(cornerRadius: 3).fill(heatColor(item.0)).frame(width: 12, height: 12)
                    Text(item.1).font(.caption).foregroundStyle(Theme.secondary).padding(.trailing, 8)
                }
            }
            Text("最近 \(Self.heatWeeks) 周里，有 \(activeDays) 天有专注记录。鼠标放在格子上能看到当天的时间。")
                .font(.callout).foregroundStyle(Theme.secondary)
        }
    }

    // MARK: 连续专注提示设置

    @AppStorage(FocusLog.restHintDefaultsKey) private var restMinutes = FocusLog.restHintDefaultMinutes

    private var restHintSetting: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("连续专注提示").font(.headline)
                Text("连续计时到这个时间，计时处会出现一行字提醒休息。不弹窗、不出声；暂停后再开始会重新计算。")
                    .font(.caption).foregroundStyle(Theme.secondary)
            }
            Spacer()
            Picker("连续专注提示", selection: $restMinutes) {
                ForEach(FocusLog.restHintOptions, id: \.self) { m in Text(m == 0 ? "关闭" : "\(m) 分钟").tag(m) }
            }.labelsHidden().frame(width: 110)
        }
        .padding(.top, 8)
    }

    private func planCaption(_ day: String) -> String {
        let planned = store.plan.plannedMinutes(on: day, scope: scope)
        return planned > 0 ? "今天计划 \(planned) 分钟" : "今天没有写预计时长的任务"
    }

    // MARK: 项目筛选

    private var scopeName: String {
        switch scope {
        case .all: return "全部"
        case .temporary: return "临时任务"
        case .project(let id): return store.categoryName(id)
        }
    }

    /// 图表上方的筛选：全部 / 各项目 / 临时任务（有记录或有任务时才出现）
    private var scopeChips: some View {
        let hasTemp = store.focus.sessions.contains { $0.projectId == nil }
        var options: [(String, ProjectScope)] = [("全部", .all)]
        options += store.plan.projects.map { ($0.title, ProjectScope.project($0.id)) }
        if hasTemp { options.append(("临时任务", .temporary)) }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(options.enumerated()), id: \.offset) { _, o in
                    let on = scope == o.1
                    Button { scope = o.1 } label: {
                        Text(o.0).font(.callout).padding(.horizontal, 14).padding(.vertical, 6)
                            .background(on ? Color.primary : Color.primary.opacity(0.08), in: Capsule())
                            .foregroundStyle(on ? Color(nsColor: .windowBackgroundColor) : Color.primary)
                    }.buttonStyle(.plain)
                }
            }
        }
        .onChange(of: store.plan.projects.map(\.id)) { _, ids in
            if case .project(let id) = scope, !ids.contains(id) { scope = .all }
        }
    }

    // MARK: 折线图

    private func chart(_ points: [FocusLog.DayPoint]) -> some View {
        let dated: [(point: FocusLog.DayPoint, date: Date)] = points.compactMap { p in PlanDate.date(p.day).map { (p, $0) } }
        let yMax = max(30.0, (points.map { max(Double($0.plannedMinutes), $0.focusMinutes) }.max() ?? 0) * 1.2)
        let step = range <= 7 ? 1 : (range <= 14 ? 2 : 5)
        return Chart {
            ForEach(dated, id: \.point.day) { item in
                LineMark(x: .value("日期", item.date, unit: .day), y: .value("分钟", item.point.plannedMinutes),
                         series: .value("系列", "计划"))
                    .foregroundStyle(by: .value("类型", "计划"))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 5]))
                    .interpolationMethod(.monotone)
                AreaMark(x: .value("日期", item.date, unit: .day), y: .value("分钟", item.point.focusMinutes),
                         series: .value("系列", "面积"))
                    .foregroundStyle(LinearGradient(colors: [sage.opacity(0.22), sage.opacity(0)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("日期", item.date, unit: .day), y: .value("分钟", item.point.focusMinutes),
                         series: .value("系列", "实际专注"))
                    .foregroundStyle(by: .value("类型", "实际专注"))
                    .lineStyle(StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
                PointMark(x: .value("日期", item.date, unit: .day), y: .value("分钟", item.point.focusMinutes))
                    .foregroundStyle(by: .value("类型", "实际专注"))
                    .symbolSize(range <= 14 ? 70 : 18)
            }
        }
        .chartForegroundStyleScale(["计划": Theme.secondary.opacity(0.7), "实际专注": sage])
        .chartYScale(domain: 0...yMax)
        .chartYAxisLabel("分钟")
        .chartLegend(position: .top, alignment: .trailing, spacing: 10)
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: step)) { _ in
                AxisGridLine().foregroundStyle(Theme.raised); AxisTick().foregroundStyle(Theme.raised)
                AxisValueLabel(format: .dateTime.month().day(), centered: true)
            }
        }
        .environment(\.timeZone, PlanDate.timeZone)
        .frame(height: 240)
        .padding(12).background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: 回顾一句话

    private func reviewLine(_ points: [FocusLog.DayPoint]) -> String? {
        let days = points.map(\.day)
        let cats = store.focus.categoryTotals(days: Set(days))
        let totals = cats.map { (name: store.categoryName($0.projectId), seconds: $0.seconds) }
        let focused = Set(cats.compactMap(\.projectId))
        let untouched = store.plan.projects.filter { $0.archivedAt == nil && !focused.contains($0.id) }
            .filter { p in days.contains { store.plan.plannedMinutes(on: $0, scope: .project(p.id)) > 0 } }
            .map(\.title)
        return FocusLog.reviewLine(totals: totals, untouched: untouched, days: range)
    }

    // MARK: 分类汇总

    @ViewBuilder
    private func categorySection(_ points: [FocusLog.DayPoint]) -> some View {
        let cats = store.focus.categoryTotals(days: Set(points.map(\.day)))
        if !cats.isEmpty && scope == .all {
            let maxSeconds = Double(cats.map(\.seconds).max() ?? 1)
            VStack(alignment: .leading, spacing: 8) {
                Text("时间花在哪里（最近 \(range) 天）").font(.headline)
                ForEach(cats, id: \.self) { c in
                    HStack(spacing: 10) {
                        Text(store.categoryName(c.projectId)).lineLimit(1).frame(width: 110, alignment: .leading)
                        GeometryReader { g in
                            Capsule().fill(store.projectColor(c.projectId)).frame(width: max(4, g.size.width * Double(c.seconds) / maxSeconds))
                        }.frame(height: 8)
                        Text(FocusLog.durationText(c.seconds)).font(.callout.monospacedDigit()).foregroundStyle(Theme.secondary)
                            .frame(width: 80, alignment: .trailing)
                    }
                }
            }
        }
    }

    // MARK: 今天的记录

    @ViewBuilder
    private func sessionSection(_ today: String) -> some View {
        let list = store.focus.sessions(on: today)
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("今天的记录").font(.headline)
                ForEach(list) { s in
                    HStack(spacing: 10) {
                        Text(s.manual == true ? "补记" : PlanPeriod.text(s)).font(.callout.monospacedDigit()).foregroundStyle(Theme.secondary)
                            .frame(width: 110, alignment: .leading)
                        Text(s.title).lineLimit(1)
                        Spacer()
                        Text(FocusLog.durationText(s.seconds)).font(.callout.monospacedDigit()).foregroundStyle(Theme.secondary)
                        Button { pendingDelete = s } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless).help("删除这条记录").accessibilityLabel("删除：" + s.title)
                    }
                    Divider()
                }
            }
        }
    }

    // MARK: 怎么记录

    private var howTo: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("怎么把时间记下来").font(.headline)
            Text("1. 到“今天”页，点任务右边的 ▶ 开始计时（从 0 往上数，超过计划也不会停）。")
            Text("2. 做完点 ⏸ 暂停，或直接点“完成”，会自动暂停并记录。")
            Text("3. 忘了开始？打开任务，点“补记时间”。电脑睡眠时会自动暂停。")
            Text("4. 回到这里，看每天计划与实际的折线图。").foregroundStyle(Theme.secondary)
        }
        .font(.callout).padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(sage.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct StatCard: View {
    let title: String, value: String, caption: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(Theme.secondary)
            Text(value).font(.title2.monospacedDigit().weight(.semibold))
            Text(caption).font(.caption2).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(12)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// “16:30–16:55”（日本时间）
private enum PlanPeriod {
    static func text(_ s: FocusSession) -> String {
        PlanStore.clock.string(from: s.startedAt) + "–" + PlanStore.clock.string(from: s.endedAt)
    }
}

// MARK: - 短暂提示条（复制了几项等），几秒后自动消失

struct ToastBar: View {
    @EnvironmentObject var store: PlanStore

    var body: some View {
        if let t = store.toast {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "info.circle").foregroundStyle(sage)
                Text(t).font(.caption)
                Spacer()
                Button("好") { store.toast = nil }.buttonStyle(.borderless).font(.caption)
            }
            .padding(10).background(sage.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
            .task(id: t) {
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                if store.toast == t { store.toast = nil }
            }
        }
    }
}


// MARK: - 今天页的主卡片（方案 C：专注）

/// 今天页中间那张大卡片：只回答「现在该做什么」
struct FocusHeroCard: View {
    @EnvironmentObject var store: PlanStore
    @AppStorage(FocusLog.restHintDefaultsKey) private var restMinutes = FocusLog.restHintDefaultMinutes
    let day: String
    /// 今天还没做的任务（没有先后顺序，除非写了开始时间）
    let pending: [TaskInstance]
    let activeCount: Int
    let doneCount: Int
    let plannedMinutes: Int
    let canCopy: Bool
    let onCopy: () -> Void
    let onNew: () -> Void
    let onRoutines: () -> Void
    /// 「先做哪个」里点开的那一项（点开后才出现「开始计时」，避免误点就开始）
    @State private var picked: String?

    /// 卡片处于哪种状态；状态变了就淡入淡出，不是瞬间跳变
    private var stateKey: String {
        if let a = store.focus.active { return "run-" + a.instanceID }
        if day == PlanDate.todayKey, !pending.isEmpty { return "pick-\(pending.count)" }
        return activeCount > 0 ? "done" : "empty"
    }

    var body: some View {
        VStack(spacing: 8) { content }
            .id(stateKey).transition(.opacity)
            .animation(.easeInOut(duration: 0.22), value: stateKey)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 26).padding(.horizontal, 28)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 22))
    }

    @ViewBuilder private var content: some View {
        if let a = store.focus.active {
            running(a)
        } else if day == PlanDate.todayKey, let n = pending.first(where: { $0.startTime != nil }) {
            // 只有写了开始时间的任务才有「下一件」的先后
            label("下一件")
            Text(n.title).font(.title2.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center)
            Text([n.startTime, n.durationText, n.minimumMinutes.map { "最低 \($0) 分" }].compactMap { $0 }.joined(separator: " · "))
                .font(.system(size: 24, weight: .regular)).foregroundStyle(Theme.secondary).padding(.vertical, 6)
            Button { store.startFocus(n) } label: {
                Label("开始", systemImage: "play.fill").font(.headline).padding(.horizontal, 22).padding(.vertical, 4)
            }.buttonStyle(PrimaryButtonStyle()).controlSize(.large)
        } else if day == PlanDate.todayKey, !pending.isEmpty {
            // 没有先后顺序：让用户自己选先做哪个
            label(pending.count == 1 ? "最后一件" : "今天还有 \(pending.count) 件，先做哪个？")
            VStack(spacing: 8) {
                ForEach(pending.prefix(6)) { t in
                    let open = picked == t.id
                    VStack(spacing: 10) {
                        Button { withAnimation(.easeOut(duration: 0.18)) { picked = open ? nil : t.id } } label: {
                            HStack(spacing: 10) {
                                Circle().fill(store.projectColor(t.projectId)).frame(width: 8, height: 8)
                                Text(t.title).lineLimit(1)
                                Spacer()
                                Text([t.durationText, t.minimumMinutes.map { "最低 \($0) 分" }].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(Theme.secondary)
                                Image(systemName: "chevron.down").font(.caption2).foregroundStyle(Theme.secondary)
                                    .rotationEffect(.degrees(open ? 180 : 0))
                            }
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        if open {
                            HStack(spacing: 10) {
                                Button { store.startFocus(t) } label: { Label("开始计时", systemImage: "play.fill") }
                                    .buttonStyle(PrimaryButtonStyle()).controlSize(.large)
                                Button("看详情") { store.selectedTaskID = t.id }
                                    .buttonStyle(.bordered).controlSize(.large)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 2)
                            .transition(.opacity)
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12).frame(maxWidth: .infinity)
                    .background(open ? Theme.raised : Theme.raised.opacity(0.7), in: RoundedRectangle(cornerRadius: 10))
                }
                if pending.count > 6 { Text("还有 \(pending.count - 6) 件在下面的清单里").font(.caption).foregroundStyle(Theme.secondary) }
            }.padding(.top, 6)
        } else if activeCount > 0 {
            label(day == PlanDate.todayKey ? "今天" : "这一天")
            Text(doneCount == activeCount ? "都做完了" : "完成 \(doneCount) / \(activeCount)")
                .font(.title2.weight(.semibold)).padding(.top, 4)
            Text(doneCount == activeCount ? "休息一下吧" : "计划共 \(plannedMinutes) 分钟")
                .foregroundStyle(Theme.secondary)
        } else {
            label(day == PlanDate.todayKey ? "今天" : "这一天")
            Text("还没有任务").font(.title2.weight(.semibold)).padding(.top, 4)
            Text("在下面写一句话就能添加，例如「读书 30」。").foregroundStyle(Theme.secondary).font(.callout)
            HStack(spacing: 10) {
                Button(action: onCopy) { Label("复制前一天", systemImage: "doc.on.doc") }.disabled(!canCopy)
                Button(action: onNew) { Label("详细新增", systemImage: "square.and.pencil") }
            }.buttonStyle(.bordered).controlSize(.large).padding(.top, 8)
            Button(action: onRoutines) { Label("设置每天固定的事", systemImage: "repeat") }
                .buttonStyle(PrimaryButtonStyle())
                .controlSize(.large).padding(.top, 4)
        }
    }

    /// 最低量提示：只陈述，不催促
    private func minimumHint(_ inst: TaskInstance, spent: Int, planned: Int) -> String {
        guard let m = inst.minimumMinutes, m > 0 else { return "计划 \(planned) 分钟，超过也没关系" }
        if spent >= m * 60 { return "已达到最低量（\(m) 分钟）· 计划 \(planned) 分钟，想继续就继续" }
        return "最低量 \(m) 分钟，还差 \(max(1, (m * 60 - spent + 59) / 60)) 分钟 · 计划 \(planned) 分钟"
    }

    private func label(_ t: String) -> some View {
        Text(t).font(.caption).tracking(2).foregroundStyle(Theme.secondary)
    }

    private func running(_ a: ActiveFocus) -> some View {
        let inst = store.instance(a.instanceID, on: a.taskDate)
        return Ticking(active: true) { now in
            VStack(spacing: 6) {
                label("正在做")
                Text(a.title).font(.title2.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center)
                Text(FocusLog.clockText(store.runElapsed(at: now)))
                    .font(.system(size: 64, weight: .light).monospacedDigit()).padding(.vertical, 4)
                HStack(spacing: 10) {
                    Button { store.pauseFocus() } label: { Label("暂停", systemImage: "pause.fill").padding(.horizontal, 10) }
                        .buttonStyle(.bordered)
                    if let inst {
                        Button { store.toggle(inst) } label: { Label("完成", systemImage: "checkmark").padding(.horizontal, 10) }
                            .buttonStyle(PrimaryButtonStyle())
                    }
                }.controlSize(.large)
                if let inst, let n = store.nextTask(after: inst) {
                    Button { store.toggle(inst); store.startFocus(n) } label: {
                        Label("完成，接着做「\(n.title)」", systemImage: "forward.end.fill")
                    }.buttonStyle(.borderless).font(.callout).padding(.top, 4)
                }
                if let inst, let m = inst.durationMinutes {
                    let spent = store.liveSeconds(for: inst, now: now)
                    Text(overText(spentSeconds: spent, plannedMinutes: m) ?? minimumHint(inst, spent: spent, planned: m))
                        .font(.caption).foregroundStyle(Theme.secondary).padding(.top, 6)
                }
                if store.focus.isForgotten(now: now) {
                    Text("已经计时超过 3 小时。如果是忘了暂停，点“暂停”后，到“专注”页可以删除这一段并补记实际时间。")
                        .font(.caption).foregroundStyle(.orange).multilineTextAlignment(.center)
                } else if let hint = FocusLog.restHint(elapsedSeconds: store.runElapsed(at: now), thresholdMinutes: restMinutes) {
                    Text(hint).font(.caption).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
                }
            }
        }
    }
}
