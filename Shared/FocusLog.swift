import Foundation

// MARK: - 专注计时记录（独立于计划与完成记录，保存在 focus.json）
//
// 正计时：从 0 往上数，没有时间上限，超过计划时间也不会停止。
// 暂停时把这一段记成一条 FocusSession；同一个任务一天可以开始多次，时间累加。
// 同一时间只有一个正在运行的计时（active）。导入计划永不覆盖本文件。

struct FocusSession: Codable, Hashable, Identifiable {
    var id: String
    /// 任务实例 ID 与任务所在日期（与完成记录的 key 规则一致）
    var instanceID: String
    var taskDate: String
    /// 记录时的任务名与项目：任务之后被移动、改名、删除，统计仍然保留
    var title: String
    var projectId: String?
    var startedAt: Date
    var endedAt: Date
    /// 手动补记的（忘了开始计时）。旧记录没有这个字段，视为 false。
    var manual: Bool?

    var seconds: Int { max(0, Int(endedAt.timeIntervalSince(startedAt))) }
    /// 统计归属日（日本时间，按开始时刻；跨午夜的一段整段算在开始那天）
    var day: String { PlanDate.key(startedAt) }
}

struct ActiveFocus: Codable, Hashable {
    var instanceID: String
    var taskDate: String
    var title: String
    var projectId: String?
    var startedAt: Date
}

struct FocusLog: Codable {
    var schemaVersion = 1
    var sessions: [FocusSession] = []
    var active: ActiveFocus?

    /// 短于这个秒数的一段视为误点，不记录
    static let minimumSessionSeconds = 3
}

/// 统计范围：全部项目／某一个项目／临时任务（没有项目的）
enum ProjectScope: Hashable {
    case all
    case project(String)
    case temporary

    func matches(_ projectId: String?) -> Bool {
        switch self {
        case .all: return true
        case .project(let id): return projectId == id
        case .temporary: return projectId == nil
        }
    }
}

// MARK: - 统计

extension FocusLog {
    /// 某任务实例今天累计（已结束的各段之和，不含正在运行的这一段）
    func recordedSeconds(instanceID: String, taskDate: String) -> Int {
        sessions.filter { $0.instanceID == instanceID && $0.taskDate == taskDate }.reduce(0) { $0 + $1.seconds }
    }

    func isRunning(instanceID: String, taskDate: String) -> Bool {
        active?.instanceID == instanceID && active?.taskDate == taskDate
    }

    /// 某天的专注总秒数（已结束的各段）
    func seconds(on day: String) -> Int { seconds(on: day, scope: .all) }

    /// 某天在某个范围（全部／某项目／临时任务）内的专注秒数
    func seconds(on day: String, scope: ProjectScope) -> Int {
        sessions.filter { $0.day == day && scope.matches($0.projectId) }.reduce(0) { $0 + $1.seconds }
    }

    /// 以 endDay 结尾的连续 n 天（含 endDay），按日期从早到晚
    func dailyTotals(endingOn endDay: String, days n: Int, scope: ProjectScope = .all) -> [(day: String, seconds: Int)] {
        (0..<n).reversed().compactMap { offset in
            PlanDate.adding(days: -offset, to: endDay).map { ($0, seconds(on: $0, scope: scope)) }
        }
    }

    struct CategoryTotal: Hashable {
        var projectId: String?
        var seconds: Int
    }

    /// 某几天按项目汇总，秒数多的在前；projectId 为 nil 的是临时任务
    func categoryTotals(days: Set<String>) -> [CategoryTotal] {
        var dict: [String?: Int] = [:]
        for s in sessions where days.contains(s.day) { dict[s.projectId, default: 0] += s.seconds }
        return dict.map { CategoryTotal(projectId: $0.key, seconds: $0.value) }
            .sorted { ($0.seconds, $1.projectId ?? "") > ($1.seconds, $0.projectId ?? "") }
    }

    func sessions(on day: String) -> [FocusSession] {
        sessions.filter { $0.day == day }.sorted { $0.startedAt < $1.startedAt }
    }

    // MARK: 变更（纯函数式，便于测试；仓库负责读写文件）

    /// 结束正在运行的计时（如有）。太短的一段丢弃。
    mutating func stopActive(at now: Date) {
        guard let a = active else { return }
        active = nil
        let session = FocusSession(id: UUID().uuidString, instanceID: a.instanceID, taskDate: a.taskDate,
                                   title: a.title, projectId: a.projectId, startedAt: a.startedAt, endedAt: max(now, a.startedAt))
        if session.seconds >= Self.minimumSessionSeconds { sessions.append(session) }
    }

    /// 开始计时。如果另一个任务正在计时，先把它结束并记录。对同一个任务再次开始则不做任何事。
    mutating func start(instanceID: String, taskDate: String, title: String, projectId: String?, at now: Date) {
        if isRunning(instanceID: instanceID, taskDate: taskDate) { return }
        stopActive(at: now)
        active = ActiveFocus(instanceID: instanceID, taskDate: taskDate, title: title, projectId: projectId, startedAt: now)
    }

    mutating func deleteSession(id: String) { sessions.removeAll { $0.id == id } }

    // MARK: 显示

    /// “1小时05分”“12分”“不到1分”“0分”
    static func durationText(_ seconds: Int) -> String {
        if seconds <= 0 { return "0分" }
        if seconds < 60 { return "不到1分" }
        let m = seconds / 60
        return m >= 60 ? String(format: "%d小时%02d分", m / 60, m % 60) : "\(m)分"
    }

    /// 计时器读数：“05:07”或“1:05:07”
    static func clockText(_ seconds: Int) -> String {
        let s = max(0, seconds)
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%02d:%02d", m, sec)
    }
}

// MARK: - 使用流程：补记、忘记暂停提醒

extension FocusLog {
    /// 计时超过这个时长时提醒“是不是忘了暂停”（只提醒，不自动改记录）
    static let forgottenThresholdSeconds = 3 * 3600
    /// 手动补记的上限（防止输错）
    static let maximumManualMinutes = 12 * 60

    /// 补记一段时间。今天的任务按“刚刚结束”记；其他日期的任务记在那天中午。
    mutating func addManual(minutes: Int, instanceID: String, taskDate: String, title: String, projectId: String?, now: Date) {
        guard (1...Self.maximumManualMinutes).contains(minutes) else { return }
        let end: Date
        if taskDate == PlanDate.key(now) {
            end = now
        } else if let noon = PlanDate.date(taskDate).map({ $0.addingTimeInterval(12 * 3600) }) {
            end = noon.addingTimeInterval(Double(minutes) * 60)
        } else { return }
        sessions.append(FocusSession(id: UUID().uuidString, instanceID: instanceID, taskDate: taskDate, title: title,
                                     projectId: projectId, startedAt: end.addingTimeInterval(-Double(minutes) * 60),
                                     endedAt: end, manual: true))
    }

    /// 连续专注多久后，轻轻提示一下可以休息（分钟；0 = 关闭）。只是一行字，不弹窗、不响。
    static let restHintOptions = [0, 30, 45, 60, 90]
    static let restHintDefaultsKey = "restHintMinutes"
    static let restHintDefaultMinutes = 60

    /// 这一段已连续计时 elapsedSeconds 秒。到了设定的分钟数就给一句话；
    /// 超过「忘了暂停」的 3 小时后，改由那条提醒负责，这里不再出现。
    static func restHint(elapsedSeconds: Int, thresholdMinutes: Int) -> String? {
        guard thresholdMinutes > 0, elapsedSeconds >= thresholdMinutes * 60, elapsedSeconds < forgottenThresholdSeconds else { return nil }
        return "已经连续专注 \(elapsedSeconds / 60) 分钟了，可以起来动一动、喝口水。暂停后再开始，会重新计算。"
    }

    func isForgotten(now: Date) -> Bool {
        guard let a = active else { return false }
        return Int(now.timeIntervalSince(a.startedAt)) >= Self.forgottenThresholdSeconds
    }
}

extension PlanDocument {
    /// 某天计划的总分钟数（只算未取消、写了预计时长的任务）
    func plannedMinutes(on day: String, scope: ProjectScope = .all) -> Int {
        activeInstances(on: day).filter { scope.matches($0.projectId) }.reduce(0) { $0 + ($1.durationMinutes ?? 0) }
    }
}

// MARK: - 折线图数据与反馈

extension FocusLog {
    struct DayPoint: Hashable, Identifiable {
        var day: String
        var plannedMinutes: Int
        var focusMinutes: Double
        var id: String { day }
    }

    /// 以 endDay 结尾的连续 n 天：每天的计划分钟数与实际专注分钟数
    func dayPoints(plan: PlanDocument, endingOn endDay: String, days n: Int, scope: ProjectScope = .all) -> [DayPoint] {
        dailyTotals(endingOn: endDay, days: n, scope: scope).map {
            DayPoint(day: $0.day, plannedMinutes: plan.plannedMinutes(on: $0.day, scope: scope), focusMinutes: Double($0.seconds) / 60)
        }
    }

    /// 某天设了最低量的任务是否全部做到：nil = 那天没有设最低量的任务
    func minimumMet(plan: PlanDocument, on day: String, scope: ProjectScope = .all) -> Bool? {
        let list = plan.activeInstances(on: day).filter { ($0.minimumMinutes ?? 0) > 0 && scope.matches($0.projectId) }
        guard !list.isEmpty else { return nil }
        return list.allSatisfy { recordedSeconds(instanceID: $0.id, taskDate: day) >= ($0.minimumMinutes ?? 0) * 60 }
    }

    /// 最近 n 天里：设了最低量的任务所在的日子共几天（total），其中全部做到最低量的有几天（met）。
    func minimumDays(plan: PlanDocument, endingOn endDay: String, days n: Int) -> (met: Int, total: Int) {
        var met = 0, total = 0
        for offset in 0..<n {
            guard let day = PlanDate.adding(days: -offset, to: endDay), let ok = minimumMet(plan: plan, on: day) else { continue }
            total += 1
            if ok { met += 1 }
        }
        return (met, total)
    }

    // MARK: 热力图（一列一周，周一在上；一格一天）

    /// 0 没记录 · 1 有记录 · 2 做到最低量 · 3 做到计划时长
    struct HeatCell: Hashable, Identifiable {
        var day: String
        var seconds: Int
        var level: Int
        var isFuture: Bool
        var id: String { day }
    }

    /// 以 endDay 所在那一周结尾的 weeks 周。最后一列里 endDay 之后的格子标为 isFuture。
    /// todayExtraSeconds：正在计时、还没写进记录的那一段（算进 endDay 这一格）。
    func heatmap(plan: PlanDocument, endingOn endDay: String, weeks: Int, scope: ProjectScope = .all,
                 todayExtraSeconds: Int = 0) -> [[HeatCell]] {
        guard weeks > 0, let wd = PlanDate.isoWeekday(endDay),
              let lastMonday = PlanDate.adding(days: -(wd - 1), to: endDay),
              let firstMonday = PlanDate.adding(days: -7 * (weeks - 1), to: lastMonday) else { return [] }
        var columns: [[HeatCell]] = []
        for w in 0..<weeks {
            var column: [HeatCell] = []
            for d in 0..<7 {
                guard let day = PlanDate.adding(days: w * 7 + d, to: firstMonday) else { continue }
                if day > endDay { column.append(HeatCell(day: day, seconds: 0, level: 0, isFuture: true)); continue }
                let secs = seconds(on: day, scope: scope) + (day == endDay ? todayExtraSeconds : 0)
                var level = 0
                if secs > 0 {
                    level = 1
                    if minimumMet(plan: plan, on: day, scope: scope) == true { level = 2 }
                    let planned = plan.plannedMinutes(on: day, scope: scope)
                    if planned > 0 && secs >= planned * 60 { level = 3 }
                }
                column.append(HeatCell(day: day, seconds: secs, level: level, isFuture: false))
            }
            columns.append(column)
        }
        return columns
    }

    /// 最长的连续天数（每天至少 minSeconds 秒），只看 endDay 之前最近 days 天
    func bestStreak(endingOn endDay: String, days: Int = 365, minSeconds: Int = 600) -> Int {
        var best = 0, run = 0
        for item in dailyTotals(endingOn: endDay, days: days) {
            if item.seconds >= minSeconds { run += 1; best = max(best, run) } else { run = 0 }
        }
        return best
    }

    /// 连续有专注记录的天数（每天至少 minSeconds 秒）。今天还没达到时不算断，从昨天往回数。
    func streak(endingOn today: String, minSeconds: Int = 600) -> Int {
        var count = 0
        var day = today
        if seconds(on: day) >= minSeconds { count += 1 }
        while let prev = PlanDate.adding(days: -1, to: day) {
            day = prev
            if seconds(on: day) >= minSeconds { count += 1 } else { break }
            if count > 3650 { break }
        }
        return count
    }

    /// 回顾一句话：专注最多的项目，以及有计划却没记录的项目。只陈述，不批评。
    static func reviewLine(totals: [(name: String, seconds: Int)], untouched: [String], days: Int) -> String? {
        let all = totals.reduce(0) { $0 + $1.seconds }
        var parts: [String] = []
        if let top = totals.max(by: { $0.seconds < $1.seconds }), all > 0 {
            let pct = Int((Double(top.seconds) / Double(all) * 100).rounded())
            parts.append("最近 \(days) 天花得最多的是「\(top.name)」，占 \(pct)%。")
        }
        if !untouched.isEmpty { parts.append("「" + untouched.joined(separator: "」「") + "」有计划，但这段时间没有专注记录。") }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// 给用户的一句话反馈：只陈述事实，不批评。
    static func feedback(points: [DayPoint]) -> String {
        let n = points.count
        let totalFocus = points.reduce(0.0) { $0 + $1.focusMinutes }
        guard totalFocus >= 1 else { return "这段时间还没有专注记录。到“今天”点任务右边的 ▶ 开始计时。" }
        let daysWithFocus = points.filter { $0.focusMinutes >= 1 }.count
        let avg = Int((totalFocus / Double(n)).rounded())
        var text = "最近 \(n) 天共专注 \(durationText(Int(totalFocus * 60)))，平均每天 \(avg) 分钟，有记录的有 \(daysWithFocus) 天。"
        let planned = points.filter { $0.plannedMinutes > 0 }
        let plannedTotal = planned.reduce(0) { $0 + $1.plannedMinutes }
        if plannedTotal > 0 {
            let doneInPlannedDays = planned.reduce(0.0) { $0 + $1.focusMinutes }
            let pct = Int((doneInPlannedDays / Double(plannedTotal) * 100).rounded())
            text += " 有计划的日子里，计划共 \(durationText(plannedTotal * 60))，实际专注约为计划的 \(pct)%。"
        }
        return text
    }
}
