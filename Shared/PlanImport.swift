import Foundation

// MARK: - 校验

struct PlanValidationErrors: Error {
    var messages: [String]
}

enum PlanValidator {
    /// 解析并校验整个文件。任何一处错误都会使整个文件不可导入。
    static func validate(_ data: Data, existingProjectIDs: Set<String> = [],
                         existingRuleIDs: Set<String> = []) -> Result<PlanDocument, PlanValidationErrors> {
        let plan: PlanDocument
        do {
            plan = try PlanRepository.decoder.decode(PlanDocument.self, from: data)
        } catch let DecodingError.dataCorrupted(ctx) {
            return .failure(.init(messages: ["不是有效的 JSON：\(describe(ctx))"]))
        } catch let DecodingError.keyNotFound(key, ctx) {
            return .failure(.init(messages: ["缺少字段 “\(key.stringValue)”（位置：\(path(ctx.codingPath))）"]))
        } catch let DecodingError.typeMismatch(_, ctx) {
            return .failure(.init(messages: ["字段类型错误：\(describe(ctx))"]))
        } catch let DecodingError.valueNotFound(_, ctx) {
            return .failure(.init(messages: ["字段不能为空：\(describe(ctx))"]))
        } catch {
            return .failure(.init(messages: ["无法读取文件：\(error.localizedDescription)"]))
        }
        let errors = check(plan, existingProjectIDs: existingProjectIDs, existingRuleIDs: existingRuleIDs)
        return errors.isEmpty ? .success(plan) : .failure(.init(messages: errors))
    }

    static func check(_ plan: PlanDocument, existingProjectIDs: Set<String> = [],
                      existingRuleIDs: Set<String> = []) -> [String] {
        var errors: [String] = []
        if plan.schemaVersion != PlanSchema.version {
            errors.append("schemaVersion 为 \(plan.schemaVersion)，本应用只支持 \(PlanSchema.version)。")
        }
        if plan.timezone != PlanSchema.timezone {
            errors.append("timezone 必须是 \(PlanSchema.timezone)，文件中为 “\(plan.timezone)”。")
        }
        if let u = plan.updatedAt, !PlanDate.isValid(String(u.prefix(10))) {
            errors.append("updatedAt “\(u)” 不是有效日期。")
        }

        func duplicates(_ ids: [String], _ label: String) {
            var seen = Set<String>()
            for id in ids where !seen.insert(id).inserted { errors.append("\(label) ID 重复：\(id)") }
        }
        duplicates(plan.projects.map(\.id), "项目")
        duplicates(plan.tasks.map(\.id), "任务")
        duplicates(plan.recurringTasks.map(\.id), "重复任务")

        let projectIDs = Set(plan.projects.map(\.id)).union(existingProjectIDs)
        let ruleIDs = Set(plan.recurringTasks.map(\.id)).union(existingRuleIDs)

        for p in plan.projects {
            let where_ = "项目 \(p.id)"
            if p.id.trimmingCharacters(in: .whitespaces).isEmpty { errors.append("项目 ID 不能为空") }
            if p.title.trimmingCharacters(in: .whitespaces).isEmpty { errors.append("\(where_)：名称不能为空") }
            for (name, value) in [("startDate", p.startDate), ("endDate", p.endDate), ("archivedAt", p.archivedAt)] {
                if let v = value, !PlanDate.isValid(v) { errors.append("\(where_)：\(name) “\(v)” 不是 YYYY-MM-DD 日期") }
            }
            if let s = p.startDate, let e = p.endDate, s > e { errors.append("\(where_)：开始日期晚于结束日期") }
        }

        func common(_ where_: String, id: String, title: String, projectId: String?, startTime: String?,
                    duration: Int?, details: TaskDetails) {
            if id.trimmingCharacters(in: .whitespaces).isEmpty { errors.append("\(where_)：ID 不能为空") }
            if title.trimmingCharacters(in: .whitespaces).isEmpty { errors.append("\(where_)：标题不能为空") }
            if let p = projectId, !projectIDs.contains(p) { errors.append("\(where_)：引用了不存在的项目 “\(p)”") }
            if let t = startTime, !PlanDate.isValidTime(t) { errors.append("\(where_)：时间 “\(t)” 不是 HH:mm") }
            if let d = duration, !(0...(24 * 60)).contains(d) { errors.append("\(where_)：预计时长 \(d) 分钟不合理") }
            for m in details.materials where !isValidLink(m) {
                errors.append("\(where_)：材料链接 “\(m)” 不是有效的 http(s) 地址")
            }
        }

        for t in plan.tasks {
            let where_ = "任务 \(t.id)"
            common(where_, id: t.id, title: t.title, projectId: t.projectId, startTime: t.startTime,
                   duration: t.durationMinutes, details: t.details)
            if !PlanDate.isValid(t.date) { errors.append("\(where_)：日期 “\(t.date)” 不是 YYYY-MM-DD") }
            if let occ = t.overriddenOccurrence {
                if !ruleIDs.contains(occ.ruleID) { errors.append("\(where_)：覆盖的重复任务 “\(occ.ruleID)” 不存在") }
                if !PlanDate.isValid(occ.date) { errors.append("\(where_)：@ 后的日期 “\(occ.date)” 无效") }
            }
        }
        for r in plan.recurringTasks {
            let where_ = "重复任务 \(r.id)"
            common(where_, id: r.id, title: r.title, projectId: r.projectId, startTime: r.startTime,
                   duration: r.durationMinutes, details: r.details)
            if r.id.contains("@") { errors.append("\(where_)：重复任务 ID 不能包含 @") }
            if r.weekdays.isEmpty || r.weekdays.contains(where: { !(1...7).contains($0) }) {
                errors.append("\(where_)：weekdays 必须是 1（周一）到 7（周日）")
            }
            if !PlanDate.isValid(r.startDate) { errors.append("\(where_)：startDate “\(r.startDate)” 无效") }
            if !PlanDate.isValid(r.endDate) { errors.append("\(where_)：endDate “\(r.endDate)” 无效") }
            if r.startDate > r.endDate { errors.append("\(where_)：开始日期晚于结束日期") }
        }
        return errors
    }

    static func isValidLink(_ s: String) -> Bool {
        guard let u = URL(string: s), let scheme = u.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = u.host, !host.isEmpty else { return false }
        return true
    }

    private static func path(_ p: [CodingKey]) -> String {
        p.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }.joined(separator: ".")
    }
    private static func describe(_ ctx: DecodingError.Context) -> String {
        let p = path(ctx.codingPath)
        return p.isEmpty ? ctx.debugDescription : "\(p)：\(ctx.debugDescription)"
    }
}

// MARK: - 导入预览与合并

enum ItemKind: String, Hashable {
    case project = "项目", task = "任务", rule = "重复任务"
}

enum ChangeCategory: String, CaseIterable, Hashable {
    case added = "新增"
    case modified = "修改"
    case moved = "移动任务"
    case cancelled = "取消"
    case conflict = "与本地编辑冲突"
    case keptLocal = "保留本地编辑"
    case unchanged = "无变化"
}

enum ImportDecision: Hashable {
    case useImported, keepLocal
}

struct ImportChange: Identifiable, Hashable {
    var kind: ItemKind
    var itemID: String
    var title: String
    var category: ChangeCategory
    /// 变化的字段说明
    var fields: [String]
    var decision: ImportDecision
    var id: String { kind.rawValue + ":" + itemID }
}

struct ImportPreview {
    var incoming: PlanDocument
    var changes: [ImportChange]
    /// 现有数据中存在、但文件中没有的条目数（保留，不删除）
    var retainedCount: Int
    var isFirstImport: Bool

    func count(_ c: ChangeCategory) -> Int { changes.filter { $0.category == c }.count }
    var hasEffect: Bool { changes.contains { $0.category != .unchanged && $0.category != .keptLocal } }
}

protocol PlanItem: Hashable, Identifiable where ID == String {
    var displayTitle: String { get }
    var isCancelled: Bool { get }
}
extension Project: PlanItem {
    var displayTitle: String { title }
    var isCancelled: Bool { false }
}
extension DatedTask: PlanItem {
    var displayTitle: String { title }
    var isCancelled: Bool { status == .cancelled }
}
extension RecurringTask: PlanItem {
    var displayTitle: String { title }
    var isCancelled: Bool { status == .cancelled }
}

enum PlanImporter {
    /// 三方比较：current = 当前有效数据，base = 上次导入的文件，incoming = 本次文件。
    /// - current 与 base 相同：未在本地编辑过，直接采用导入版本。
    /// - current 被本地编辑、incoming 与 base 相同：文件没改这一项，保留本地编辑。
    /// - 两边都改且不同：列为冲突，由用户选择（默认保留本地）。
    static func preview(current: PlanDocument?, base: PlanDocument?, incoming: PlanDocument) -> ImportPreview {
        let cur = current ?? PlanDocument()
        var changes: [ImportChange] = []
        changes += diff(cur.projects, base?.projects, incoming.projects, kind: .project, hasBase: base != nil,
                        fieldsOf: projectFields)
        changes += diff(cur.recurringTasks, base?.recurringTasks, incoming.recurringTasks, kind: .rule,
                        hasBase: base != nil, fieldsOf: ruleFields)
        changes += diff(cur.tasks, base?.tasks, incoming.tasks, kind: .task, hasBase: base != nil,
                        fieldsOf: taskFields)
        let incomingIDs = Set(incoming.projects.map { "p:" + $0.id } + incoming.tasks.map { "t:" + $0.id }
                              + incoming.recurringTasks.map { "r:" + $0.id })
        let currentIDs = cur.projects.map { "p:" + $0.id } + cur.tasks.map { "t:" + $0.id }
            + cur.recurringTasks.map { "r:" + $0.id }
        let retained = currentIDs.filter { !incomingIDs.contains($0) }.count
        return ImportPreview(incoming: incoming, changes: changes, retainedCount: retained,
                             isFirstImport: current == nil || cur.isEmpty)
    }

    private static func diff<T: PlanItem>(_ current: [T], _ base: [T]?, _ incoming: [T], kind: ItemKind, hasBase: Bool,
                                         fieldsOf: (T, T) -> [String]) -> [ImportChange] {
        let curByID = Dictionary(current.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let baseByID = Dictionary((base ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return incoming.map { x in
            guard let c = curByID[x.id] else {
                return ImportChange(kind: kind, itemID: x.id, title: x.displayTitle, category: .added, fields: [],
                                    decision: .useImported)
            }
            if c == x {
                return ImportChange(kind: kind, itemID: x.id, title: x.displayTitle, category: .unchanged, fields: [],
                                    decision: .useImported)
            }
            let b = baseByID[x.id]
            // 当前数据与上次导入一致 → 未在本地编辑
            let locallyEdited = b.map { $0 != c } ?? true
            let fields = fieldsOf(c, x)
            if locallyEdited {
                if let b, b == x {
                    return ImportChange(kind: kind, itemID: x.id, title: c.displayTitle, category: .keptLocal,
                                        fields: fieldsOf(x, c), decision: .keepLocal)
                }
                return ImportChange(kind: kind, itemID: x.id, title: x.displayTitle, category: .conflict,
                                    fields: fields, decision: .keepLocal)
            }
            let category: ChangeCategory
            if x.isCancelled && !c.isCancelled { category = .cancelled }
            else if fields.contains(where: { $0.hasPrefix("日期") }) { category = .moved }
            else { category = .modified }
            return ImportChange(kind: kind, itemID: x.id, title: x.displayTitle, category: category, fields: fields,
                                decision: .useImported)
        }
    }

    /// 按用户的选择生成新的有效计划。文件中没有的条目一律保留。
    static func apply(_ preview: ImportPreview, to current: PlanDocument?) -> PlanDocument {
        var result = current ?? PlanDocument()
        let use = Set(preview.changes.filter { $0.decision == .useImported && $0.category != .unchanged }.map(\.id))
        func merge<T: PlanItem>(_ items: inout [T], _ incoming: [T], _ kind: ItemKind) {
            for x in incoming where use.contains(kind.rawValue + ":" + x.id) {
                if let i = items.firstIndex(where: { $0.id == x.id }) { items[i] = x } else { items.append(x) }
            }
        }
        merge(&result.projects, preview.incoming.projects, .project)
        merge(&result.recurringTasks, preview.incoming.recurringTasks, .rule)
        merge(&result.tasks, preview.incoming.tasks, .task)
        result.schemaVersion = PlanSchema.version
        result.timezone = PlanSchema.timezone
        result.updatedAt = preview.incoming.updatedAt ?? result.updatedAt
        return result
    }

    // MARK: 字段差异说明

    static func projectFields(_ a: Project, _ b: Project) -> [String] {
        var f: [String] = []
        if a.title != b.title { f.append("名称：\(a.title) → \(b.title)") }
        if a.goal != b.goal { f.append("目标") }
        if a.icon != b.icon || a.color != b.color { f.append("图标／颜色") }
        if a.startDate != b.startDate || a.endDate != b.endDate { f.append("周期") }
        if a.archivedAt != b.archivedAt { f.append(b.archivedAt == nil ? "取消归档" : "归档") }
        return f
    }

    static func taskFields(_ a: DatedTask, _ b: DatedTask) -> [String] {
        var f: [String] = []
        if a.date != b.date { f.append("日期：\(a.date) → \(b.date)") }
        if a.title != b.title { f.append("标题：\(a.title) → \(b.title)") }
        if a.startTime != b.startTime { f.append("时间：\(a.startTime ?? "待定") → \(b.startTime ?? "待定")") }
        if a.durationMinutes != b.durationMinutes { f.append("时长") }
        if a.projectId != b.projectId { f.append("所属项目") }
        if a.details != b.details { f.append("详情") }
        if a.status != b.status { f.append(b.status == .cancelled ? "状态：取消" : "状态：恢复") }
        if a.contentStatus != b.contentStatus { f.append(b.contentStatus == .ready ? "材料：已确定" : "材料：待选") }
        return f
    }

    static func ruleFields(_ a: RecurringTask, _ b: RecurringTask) -> [String] {
        var f: [String] = []
        if a.title != b.title { f.append("标题：\(a.title) → \(b.title)") }
        if a.weekdays != b.weekdays { f.append("星期") }
        if a.startDate != b.startDate || a.endDate != b.endDate {
            f.append("期间：\(a.startDate)～\(a.endDate) → \(b.startDate)～\(b.endDate)")
        }
        if a.startTime != b.startTime { f.append("时间：\(a.startTime ?? "待定") → \(b.startTime ?? "待定")") }
        if a.durationMinutes != b.durationMinutes { f.append("时长") }
        if a.projectId != b.projectId { f.append("所属项目") }
        if a.details != b.details { f.append("详情") }
        if a.status != b.status { f.append(b.status == .cancelled ? "状态：取消" : "状态：恢复") }
        if a.contentStatus != b.contentStatus { f.append(b.contentStatus == .ready ? "材料：已确定" : "材料：待选") }
        return f
    }
}
