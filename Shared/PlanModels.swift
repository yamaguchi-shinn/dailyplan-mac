import Foundation

// MARK: - 计划文件（schemaVersion 1）
//
// 课程与任务内容全部来自导入的 JSON 计划文件或主应用中的编辑，
// 代码里不再写任何具体课程。完成记录单独保存（见 CompletionRecord）。

enum PlanSchema {
    static let version = 1
    static let timezone = "Asia/Tokyo"
}

enum TaskStatus: String, Codable, Hashable, CaseIterable {
    case scheduled
    case cancelled
}

enum ContentStatus: String, Codable, Hashable, CaseIterable {
    case ready
    case materialPending = "material_pending"
}

struct TaskDetails: Codable, Hashable {
    var summary = ""
    var steps: [String] = []
    var materials: [String] = []
    var exercise = ""
    var completionCriteria = ""
    var notes: [String] = []

    init(summary: String = "", steps: [String] = [], materials: [String] = [], exercise: String = "",
         completionCriteria: String = "", notes: [String] = []) {
        self.summary = summary; self.steps = steps; self.materials = materials
        self.exercise = exercise; self.completionCriteria = completionCriteria; self.notes = notes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        steps = try c.decodeIfPresent([String].self, forKey: .steps) ?? []
        materials = try c.decodeIfPresent([String].self, forKey: .materials) ?? []
        exercise = try c.decodeIfPresent(String.self, forKey: .exercise) ?? ""
        completionCriteria = try c.decodeIfPresent(String.self, forKey: .completionCriteria) ?? ""
        notes = try c.decodeIfPresent([String].self, forKey: .notes) ?? []
    }
}

struct Project: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var goal = ""
    /// 可选：SF Symbol 名称
    var icon: String?
    /// 可选：颜色名（sage / blue / orange / purple / pink / gray）
    var color: String?
    var startDate: String?
    var endDate: String?
    /// 归档日期（含当天起不再显示该项目的任务；历史保留）
    var archivedAt: String?

    init(id: String, title: String, goal: String = "", icon: String? = nil, color: String? = nil,
         startDate: String? = nil, endDate: String? = nil, archivedAt: String? = nil) {
        self.id = id; self.title = title; self.goal = goal; self.icon = icon; self.color = color
        self.startDate = startDate; self.endDate = endDate; self.archivedAt = archivedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        goal = try c.decodeIfPresent(String.self, forKey: .goal) ?? ""
        icon = try c.decodeIfPresent(String.self, forKey: .icon)
        color = try c.decodeIfPresent(String.self, forKey: .color)
        startDate = try c.decodeIfPresent(String.self, forKey: .startDate)
        endDate = try c.decodeIfPresent(String.self, forKey: .endDate)
        archivedAt = try c.decodeIfPresent(String.self, forKey: .archivedAt)
    }
}

/// 指定日期的任务。id 形如 “规则ID@YYYY-MM-DD” 时，表示覆盖该重复规则在那一天的实例
/// （date 可以与 @ 后的日期不同，表示把那次实例移动到另一天）。
/// projectId 为 nil 表示主应用中添加的临时任务。
struct DatedTask: Codable, Hashable, Identifiable {
    var id: String
    var projectId: String?
    var date: String
    var title: String
    var startTime: String?
    var durationMinutes: Int?
    /// 累的时候只做到这个分钟数也算数（可选）
    var minimumMinutes: Int?
    var details = TaskDetails()
    var status = TaskStatus.scheduled
    var contentStatus = ContentStatus.ready

    init(id: String, projectId: String?, date: String, title: String, startTime: String? = nil,
         durationMinutes: Int? = nil, minimumMinutes: Int? = nil, details: TaskDetails = TaskDetails(),
         status: TaskStatus = .scheduled, contentStatus: ContentStatus = .ready) {
        self.id = id; self.projectId = projectId; self.date = date; self.title = title
        self.minimumMinutes = minimumMinutes
        self.startTime = startTime; self.durationMinutes = durationMinutes; self.details = details
        self.status = status; self.contentStatus = contentStatus
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        projectId = try c.decodeIfPresent(String.self, forKey: .projectId)
        date = try c.decode(String.self, forKey: .date)
        title = try c.decode(String.self, forKey: .title)
        startTime = try c.decodeIfPresent(String.self, forKey: .startTime)
        durationMinutes = try c.decodeIfPresent(Int.self, forKey: .durationMinutes)
        minimumMinutes = try c.decodeIfPresent(Int.self, forKey: .minimumMinutes)
        details = try c.decodeIfPresent(TaskDetails.self, forKey: .details) ?? TaskDetails()
        status = try c.decodeIfPresent(TaskStatus.self, forKey: .status) ?? .scheduled
        contentStatus = try c.decodeIfPresent(ContentStatus.self, forKey: .contentStatus) ?? .ready
    }

    /// 覆盖重复规则时的 (规则ID, 原日期)
    var overriddenOccurrence: (ruleID: String, date: String)? {
        guard let at = id.lastIndex(of: "@") else { return nil }
        return (String(id[..<at]), String(id[id.index(after: at)...]))
    }
}

struct RecurringTask: Codable, Hashable, Identifiable {
    var id: String
    var projectId: String?
    var title: String
    /// ISO 星期：周一 = 1 … 周日 = 7
    var weekdays: [Int]
    var startDate: String
    var endDate: String
    var startTime: String?
    var durationMinutes: Int?
    var minimumMinutes: Int?
    var details = TaskDetails()
    var status = TaskStatus.scheduled
    var contentStatus = ContentStatus.ready

    init(id: String, projectId: String?, title: String, weekdays: [Int], startDate: String, endDate: String,
         startTime: String? = nil, durationMinutes: Int? = nil, minimumMinutes: Int? = nil, details: TaskDetails = TaskDetails(),
         status: TaskStatus = .scheduled, contentStatus: ContentStatus = .ready) {
        self.minimumMinutes = minimumMinutes
        self.id = id; self.projectId = projectId; self.title = title; self.weekdays = weekdays
        self.startDate = startDate; self.endDate = endDate; self.startTime = startTime
        self.durationMinutes = durationMinutes; self.details = details; self.status = status
        self.contentStatus = contentStatus
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        projectId = try c.decodeIfPresent(String.self, forKey: .projectId)
        title = try c.decode(String.self, forKey: .title)
        weekdays = try c.decode([Int].self, forKey: .weekdays)
        startDate = try c.decode(String.self, forKey: .startDate)
        endDate = try c.decode(String.self, forKey: .endDate)
        startTime = try c.decodeIfPresent(String.self, forKey: .startTime)
        durationMinutes = try c.decodeIfPresent(Int.self, forKey: .durationMinutes)
        minimumMinutes = try c.decodeIfPresent(Int.self, forKey: .minimumMinutes)
        details = try c.decodeIfPresent(TaskDetails.self, forKey: .details) ?? TaskDetails()
        status = try c.decodeIfPresent(TaskStatus.self, forKey: .status) ?? .scheduled
        contentStatus = try c.decodeIfPresent(ContentStatus.self, forKey: .contentStatus) ?? .ready
    }

    static func instanceID(rule: String, date: String) -> String { rule + "@" + date }
}

struct PlanDocument: Codable, Hashable {
    var schemaVersion = PlanSchema.version
    var timezone = PlanSchema.timezone
    var updatedAt: String?
    var projects: [Project] = []
    var tasks: [DatedTask] = []
    var recurringTasks: [RecurringTask] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        timezone = try c.decodeIfPresent(String.self, forKey: .timezone) ?? PlanSchema.timezone
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt)
        projects = try c.decodeIfPresent([Project].self, forKey: .projects) ?? []
        tasks = try c.decodeIfPresent([DatedTask].self, forKey: .tasks) ?? []
        recurringTasks = try c.decodeIfPresent([RecurringTask].self, forKey: .recurringTasks) ?? []
    }

    var isEmpty: Bool { projects.isEmpty && tasks.isEmpty && recurringTasks.isEmpty }

    func project(_ id: String?) -> Project? {
        guard let id else { return nil }
        return projects.first { $0.id == id }
    }

    /// 计划覆盖的日期范围
    var dateRange: ClosedRange<String>? {
        let dates = tasks.map(\.date) + recurringTasks.flatMap { [$0.startDate, $0.endDate] }
        guard let lo = dates.min(), let hi = dates.max() else { return nil }
        return lo...hi
    }
}

// MARK: - 某一天的任务实例

struct TaskInstance: Identifiable, Hashable {
    enum Source: Hashable {
        case dated(taskID: String)
        case recurring(ruleID: String)
        /// 覆盖某条重复规则在某天的实例（内容或日期被单独修改过）
        case override(taskID: String, ruleID: String)
    }

    /// 实例ID：指定日期任务为任务ID，重复规则为 “规则ID@日期”
    var id: String
    var date: String
    var projectId: String?
    var title: String
    var startTime: String?
    var durationMinutes: Int?
    var minimumMinutes: Int? = nil
    var details: TaskDetails
    var status: TaskStatus
    var contentStatus: ContentStatus
    var source: Source

    var isCancelled: Bool { status == .cancelled }
    var isTemporary: Bool { projectId == nil }
    var isMaterialPending: Bool { contentStatus == .materialPending }

    /// 组件中使用的简短标题：去掉末尾的“（材料待选）”之类括注
    var shortTitle: String {
        var t = title
        if let r = t.range(of: "（", options: .backwards), t.hasSuffix("）") { t = String(t[..<r.lowerBound]) }
        if let r = t.range(of: " (", options: .backwards), t.hasSuffix(")") { t = String(t[..<r.lowerBound]) }
        return t.trimmingCharacters(in: .whitespaces)
    }

    /// “16:30—17:05”、“16:30开始”、“时间待安排”
    var timeText: String {
        guard let start = startTime else { return "时间待安排" }
        if let d = durationMinutes, d > 0, let end = PlanDate.addMinutes(d, to: start) { return start + "—" + end }
        return start
    }

    var durationText: String? {
        guard let d = durationMinutes, d > 0 else { return nil }
        return "\(d)分钟"
    }
}

extension PlanDocument {
    /// 合并重复规则与指定日期任务，得到某天的全部实例（含已取消，按时间排序，待定时间在后）。
    func instances(on day: String) -> [TaskInstance] {
        let weekday = PlanDate.isoWeekday(day)
        var overridden = Set<String>()
        for t in tasks where t.overriddenOccurrence != nil { overridden.insert(t.id) }

        var result: [TaskInstance] = []
        for r in recurringTasks where r.startDate <= day && day <= r.endDate && r.weekdays.contains(weekday ?? 0) {
            let iid = RecurringTask.instanceID(rule: r.id, date: day)
            if overridden.contains(iid) { continue }
            result.append(TaskInstance(id: iid, date: day, projectId: r.projectId, title: r.title,
                                       startTime: r.startTime, durationMinutes: r.durationMinutes, minimumMinutes: r.minimumMinutes, details: r.details,
                                       status: r.status, contentStatus: r.contentStatus, source: .recurring(ruleID: r.id)))
        }
        for t in tasks where t.date == day {
            let source: TaskInstance.Source = t.overriddenOccurrence.map { .override(taskID: t.id, ruleID: $0.ruleID) }
                ?? .dated(taskID: t.id)
            result.append(TaskInstance(id: t.id, date: day, projectId: t.projectId, title: t.title,
                                       startTime: t.startTime, durationMinutes: t.durationMinutes, minimumMinutes: t.minimumMinutes, details: t.details,
                                       status: t.status, contentStatus: t.contentStatus, source: source))
        }
        // 已归档项目：归档日（含）之后不再出现
        result.removeAll { inst in
            guard let archived = project(inst.projectId)?.archivedAt else { return false }
            return day >= archived
        }
        return result.sorted(by: TaskInstance.planOrder)
    }

    /// 某天需要完成的（未取消）任务
    func activeInstances(on day: String) -> [TaskInstance] {
        instances(on: day).filter { !$0.isCancelled }
    }
}

extension TaskInstance {
    static func planOrder(_ a: TaskInstance, _ b: TaskInstance) -> Bool {
        switch (a.startTime, b.startTime) {
        case let (x?, y?) where x != y: return x < y
        case (_?, nil): return true
        case (nil, _?): return false
        default: return a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
    }
}

// MARK: - 完成记录（独立于计划文件保存）

struct CompletionRecord: Codable, Hashable {
    var instanceID: String
    var date: String
    var completedAt: Date

    var key: String { CompletionRecord.key(instanceID, date) }
    static func key(_ instanceID: String, _ date: String) -> String { date + "|" + instanceID }
}

struct CompletionLog: Codable {
    var schemaVersion = 1
    var records: [CompletionRecord] = []
}

// MARK: - 备注（每个任务每天一句，独立于计划文件保存）

struct TaskNote: Codable, Hashable {
    var instanceID: String
    var date: String
    var text: String
    var updatedAt: Date

    var key: String { CompletionRecord.key(instanceID, date) }
    static let maximumLength = 200
}

struct NoteLog: Codable {
    var schemaVersion = 1
    var notes: [TaskNote] = []
}

// MARK: - 日本时间日期工具（日期一律用 “YYYY-MM-DD” 字符串表示）

enum PlanDate {
    static let timeZone = TimeZone(identifier: PlanSchema.timezone)!

    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        c.locale = Locale(identifier: "zh_CN")
        return c
    }

    static func key(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    static var todayKey: String { key(Date()) }

    /// 严格解析 YYYY-MM-DD；返回该日日本时间 0 点
    static func date(_ key: String) -> Date? {
        let parts = key.split(separator: "-", omittingEmptySubsequences: false)
        guard key.count == 10, parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        let cal = calendar
        guard let date = cal.date(from: DateComponents(year: y, month: m, day: d)) else { return nil }
        let back = cal.dateComponents([.year, .month, .day], from: date)
        guard back.year == y, back.month == m, back.day == d else { return nil }
        return date
    }

    static func isValid(_ key: String) -> Bool { date(key) != nil }

    static func adding(days: Int, to key: String) -> String? {
        guard let d = date(key), let n = calendar.date(byAdding: .day, value: days, to: d) else { return nil }
        return self.key(n)
    }

    /// ISO 星期（周一 = 1 … 周日 = 7）
    static func isoWeekday(_ key: String) -> Int? {
        guard let d = date(key) else { return nil }
        let w = calendar.component(.weekday, from: d)
        return (w + 5) % 7 + 1
    }

    static let weekdayNames = ["", "周一", "周二", "周三", "周四", "周五", "周六", "周日"]

    /// “10月16日 周五”
    static func display(_ key: String) -> String {
        guard let d = date(key), let w = isoWeekday(key) else { return key }
        let c = calendar.dateComponents([.month, .day], from: d)
        return "\(c.month!)月\(c.day!)日 \(weekdayNames[w])"
    }

    static func displayWithYear(_ key: String) -> String {
        guard let d = date(key) else { return key }
        return "\(calendar.component(.year, from: d))年" + display(key)
    }

    /// 严格解析 HH:mm
    static func isValidTime(_ t: String) -> Bool { minutes(t) != nil }

    static func minutes(_ t: String) -> Int? {
        let p = t.split(separator: ":", omittingEmptySubsequences: false)
        guard t.count == 5, p.count == 2, p[0].count == 2, p[1].count == 2,
              let h = Int(p[0]), let m = Int(p[1]), (0..<24).contains(h), (0..<60).contains(m) else { return nil }
        return h * 60 + m
    }

    static func addMinutes(_ n: Int, to t: String) -> String? {
        guard let m = minutes(t) else { return nil }
        let total = (m + n) % (24 * 60)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    /// 下一个日本时间 0 点
    static func nextMidnight(after date: Date) -> Date {
        let cal = calendar
        let start = cal.startOfDay(for: date)
        return cal.date(byAdding: .day, value: 1, to: start)!
    }
}

// MARK: - 深链接

enum PlanLink {
    static let scheme = "dailyplan"

    static func url(date: String, task: String? = nil) -> URL {
        var c = URLComponents()
        c.scheme = scheme
        c.host = "today"
        c.queryItems = [URLQueryItem(name: "date", value: date)]
        if let task { c.queryItems?.append(URLQueryItem(name: "task", value: task)) }
        return c.url!
    }

    static func parse(_ url: URL) -> (date: String?, task: String?)? {
        guard url.scheme == scheme, let c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let date = c.queryItems?.first { $0.name == "date" }?.value.flatMap { PlanDate.isValid($0) ? $0 : nil }
        let task = c.queryItems?.first { $0.name == "task" }?.value
        return (date, task)
    }
}
