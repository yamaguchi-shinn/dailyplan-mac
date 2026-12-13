import Foundation

// 简化使用：一句话添加任务、复制昨天、从明天起每天重复。
// 都是纯逻辑（不读写文件），界面与存储在 App/ 与 PlanRepository 里。

struct QuickTask: Equatable {
    var title: String
    var startTime: String?
    var minutes: Int?
    var projectId: String?
    /// 0 = 当天，1 = 明天，2 = 后天（输入以“明天 ”“后天 ”开头时）
    var dayOffset = 0
}

enum QuickAdd {
    private static let tail = try! NSRegularExpression(pattern: #"\s+(\d+(?:\.\d+)?)\s*(小时|时|h|H|分钟|分|min|m)?$"#)
    private static let hourUnits: Set<String> = ["小时", "时", "h", "H"]

    /// 解析一行输入：
    ///  “读书 30”→ 读书、30 分钟；“16:30 整理桌面 15”→ 16:30 开始；“写作 1小时”“读书 1.5h”。
    /// 数字必须和标题之间隔一个空格；时长只认 1～720 分钟，其他情况整行当作标题。
    /// 标题和现有（未归档）项目同名或以项目名开头时，自动归到该项目，这样专注统计会按项目汇总。
    static func parse(_ raw: String, projects: [Project] = []) -> QuickTask? {
        let whole = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !whole.isEmpty else { return nil }
        var text = whole
        var start: String?
        var offset = 0
        if let r = text.range(of: #"^(明天|后天)\s*"#, options: .regularExpression), r.upperBound < text.endIndex {
            offset = text[r].hasPrefix("明天") ? 1 : 2
            text = String(text[r.upperBound...])
        }
        if let r = text.range(of: #"^\d{1,2}:\d{2}(?=\s|$)"#, options: .regularExpression) {
            var t = String(text[r])
            if t.count == 4 { t = "0" + t }
            if PlanDate.isValidTime(t) {
                start = t
                text = String(text[r.upperBound...]).trimmingCharacters(in: .whitespaces)
            }
        }
        var minutes: Int?
        let ns = text as NSString
        if let m = tail.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
           let num = Double(ns.substring(with: m.range(at: 1))) {
            let unit = m.range(at: 2).location != NSNotFound ? ns.substring(with: m.range(at: 2)) : ""
            let mins = Int((hourUnits.contains(unit) ? num * 60 : num).rounded())
            let rest = ns.substring(to: m.range.location).trimmingCharacters(in: .whitespaces)
            if (1...720).contains(mins), !rest.isEmpty { minutes = mins; text = rest }
        }
        if text.isEmpty { return QuickTask(title: whole, startTime: nil, minutes: nil, projectId: nil) }
        let project = projects.first { p in
            p.archivedAt == nil && (p.title == text
                || (p.title.count >= 2 && text.hasPrefix(p.title))
                || (text.count >= 2 && p.title.hasPrefix(text)))
        }
        return QuickTask(title: text, startTime: start, minutes: minutes, projectId: project?.id, dayOffset: offset)
    }
}

extension PlanDocument {
    /// 把某天未取消的任务复制到另一天。目标日已有同名任务的跳过，避免重复。
    func copying(from src: String, to dst: String, newID: () -> String) -> (plan: PlanDocument, count: Int) {
        var copy = self
        let existing = Set(activeInstances(on: dst).map(\.title))
        var n = 0
        for inst in activeInstances(on: src) where !existing.contains(inst.title) {
            copy.tasks.append(DatedTask(id: newID(), projectId: inst.projectId, date: dst, title: inst.title,
                                        startTime: inst.startTime, durationMinutes: inst.durationMinutes, minimumMinutes: inst.minimumMinutes,
                                        details: inst.details, status: .scheduled, contentStatus: inst.contentStatus))
            n += 1
        }
        return (copy, n)
    }

    /// 从次日起每天重复 days 天。当天的任务和它的完成记录保持不变。
    func makingDaily(_ inst: TaskInstance, days: Int = 90, ruleID: String) -> PlanDocument? {
        guard let start = PlanDate.adding(days: 1, to: inst.date), let end = PlanDate.adding(days: days, to: inst.date) else { return nil }
        var copy = self
        copy.recurringTasks.append(RecurringTask(id: ruleID, projectId: inst.projectId, title: inst.title,
                                                 weekdays: [1, 2, 3, 4, 5, 6, 7], startDate: start, endDate: end,
                                                 startTime: inst.startTime, durationMinutes: inst.durationMinutes, minimumMinutes: inst.minimumMinutes,
                                                 details: inst.details, contentStatus: inst.contentStatus))
        return copy
    }
}
