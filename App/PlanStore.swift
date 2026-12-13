import SwiftUI
import AppKit
import WidgetKit

enum SidebarItem: String, CaseIterable, Identifiable {
    case today = "今天", focus = "专注", plan = "计划", transfer = "导入／导出"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .today: return "checklist"
        case .focus: return "chart.xyaxis.line"
        case .plan: return "books.vertical"
        case .transfer: return "arrow.up.arrow.down.square"
        }
    }
}

/// 主应用的状态。所有修改都写入共享容器后再更新界面；写入失败时保留原状并显示错误。
@MainActor
final class PlanStore: ObservableObject {
    @Published private(set) var plan = PlanDocument()
    @Published private(set) var completions: [String: CompletionRecord] = [:]
    @Published private(set) var notes: [String: TaskNote] = [:]
    /// 专注计时记录（focus.json），与计划、完成记录分开保存
    @Published private(set) var focus = FocusLog()
    /// 自动暂停等需要告诉用户的提示（不是错误）
    @Published var focusNotice: String?
    /// 短暂的操作结果提示（复制了几项等），几秒后自动消失
    @Published var toast: String?
    @Published var errorMessage: String?
    @Published var storageAvailable = true
    @Published var sidebar: SidebarItem = .today
    @Published var day: String = PlanDate.todayKey
    @Published var selectedTaskID: String?
    @Published var lastImportSummary: String?
    /// 计时中每秒更新一次，供菜单栏读数使用（菜单栏标签里不能用 Text 的自动计时样式，会让应用卡死）
    @Published private(set) var tick = Date()

    private var repo: PlanRepository?

    private var watcher: Timer?
    private var keyMonitor: Any?
    private var hotKey: GlobalHotKey?
    private var lastBackupDay = ""
    private var lastTodayKey = PlanDate.todayKey
    private var lastStamp: [Date?] = []

    init() {
        reload()
        // 组件在另一个进程里改动完成记录；这里每秒检查文件修改时间，有变化才重读
        watcher = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshIfChanged()
                self?.rollOverDayIfNeeded()
                if self?.focus.active != nil { self?.tick = Date() }
            }
        }
        // 空格键：开始／暂停计时。只在没有输入文字、也不在弹窗里时生效（输入框里的空格照常输入）
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 49, !event.isARepeat,
                  event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty,
                  let window = event.window ?? NSApp.keyWindow, window.sheetParent == nil,
                  !(window.firstResponder is NSTextView) else { return event }
            Task { @MainActor in self?.toggleFocusShortcut() }
            return nil
        }
        // 系统级快捷键 ⌃⌥空格：不在本应用里也能开始／暂停
        hotKey = GlobalHotKey(keyCode: GlobalHotKey.keyCode, modifiers: GlobalHotKey.modifiers) { [weak self] in
            Task { @MainActor in self?.toggleFocusShortcut(fromGlobal: true) }
        }
        // 电脑进入睡眠时自动暂停计时，避免睡着的时间被记成专注
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.pauseBecauseOfSleep() }
        }
    }

    /// 过了零点：如果正看着「旧的今天」，就自动切到新的今天；看别的日子时不动
    private func rollOverDayIfNeeded() {
        let now = PlanDate.todayKey
        guard now != lastTodayKey else { return }
        let wasViewingToday = day == lastTodayKey
        lastTodayKey = now
        if wasViewingToday { day = now; selectedTaskID = nil }
        reload() // 顺便做新一天的自动备份
    }

    private func refreshIfChanged() {
        guard let repo else { return }
        let stamp = [repo.planURL, repo.completionsURL, repo.focusURL, repo.notesURL].map {
            (try? FileManager.default.attributesOfItem(atPath: $0.path)[.modificationDate]) as? Date
        }
        if stamp != lastStamp { lastStamp = stamp; reload() }
    }

    // MARK: 读取

    func reload() {
        do {
            let r = try repo ?? PlanRepository.shared()
            repo = r
            plan = try r.loadPlan() ?? PlanDocument()
            completions = try r.loadCompletions()
            notes = (try? r.loadNotes()) ?? notes
            storageAvailable = true
            refreshFocus(r)
            if lastBackupDay != PlanDate.todayKey { lastBackupDay = PlanDate.todayKey; r.backupIfNeeded(today: PlanDate.todayKey) }
        } catch {
            storageAvailable = false
            errorMessage = error.localizedDescription
        }
    }

    /// 专注记录读不出来（例如文件损坏）时只提示，不影响计划和完成记录的使用
    private func refreshFocus(_ r: PlanRepository) {
        do { focus = try r.loadFocus() } catch { errorMessage = error.localizedDescription }
    }

    var hasPlan: Bool { !plan.isEmpty }

    func instances(on d: String) -> [TaskInstance] { plan.instances(on: d) }
    func note(_ id: String, on d: String) -> String? { notes[CompletionRecord.key(id, d)]?.text }

    func setNote(_ text: String, for inst: TaskInstance) {
        guard text.trimmingCharacters(in: .whitespacesAndNewlines) != (note(inst.id, on: inst.date) ?? "") else { return }
        perform { r in try r.setNote(text, instanceID: inst.id, date: inst.date) }
    }

    func isDone(_ id: String, on d: String) -> Bool { completions[CompletionRecord.key(id, d)] != nil }
    func completedAt(_ id: String, on d: String) -> Date? { completions[CompletionRecord.key(id, d)]?.completedAt }

    func progress(on d: String) -> (done: Int, total: Int) {
        let active = plan.activeInstances(on: d)
        return (active.filter { isDone($0.id, on: d) }.count, active.count)
    }

    func instance(_ id: String, on d: String) -> TaskInstance? { plan.instances(on: d).first { $0.id == id } }

    // MARK: 完成记录

    func toggle(_ inst: TaskInstance) {
        // 标记完成时，如果这项任务正在计时，先自动暂停并记录这一段
        if !isDone(inst.id, on: inst.date), focus.isRunning(instanceID: inst.id, taskDate: inst.date) { pauseFocus() }
        perform { r in try r.toggleCompletion(instanceID: inst.id, date: inst.date) }
    }

    // MARK: 专注计时

    func isRunning(_ inst: TaskInstance) -> Bool { focus.isRunning(instanceID: inst.id, taskDate: inst.date) }

    /// 只给“今天”的任务计时；其他日期用补记
    func startFocus(_ inst: TaskInstance) {
        guard inst.date == PlanDate.todayKey, !inst.isCancelled else { return }
        focusNotice = nil
        perform { r in try r.startFocus(instanceID: inst.id, taskDate: inst.date, title: inst.title, projectId: inst.projectId) }
    }

    func pauseFocus() {
        perform { r in try r.stopFocus() }
    }

    func toggleFocus(_ inst: TaskInstance) {
        if isRunning(inst) { pauseFocus() } else { startFocus(inst) }
    }

    func addManualFocus(minutes: Int, for inst: TaskInstance) {
        perform { r in
            try r.addManualFocus(minutes: minutes, instanceID: inst.id, taskDate: inst.date, title: inst.title, projectId: inst.projectId)
        }
    }

    func deleteFocusSession(_ id: String) {
        perform { r in try r.deleteFocusSession(id: id) }
    }

    private func pauseBecauseOfSleep() {
        guard let a = focus.active else { return }
        let time = Self.clock.string(from: Date())
        pauseFocus()
        focusNotice = "电脑进入睡眠，已在 \(time) 自动暂停「\(a.title)」的计时。"
    }

    static let clock: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; f.timeZone = PlanDate.timeZone; return f
    }()

    func exportCompletions() -> Data? {
        do { return try repo?.exportCompletions() } catch { errorMessage = error.localizedDescription; return nil }
    }

    func importCompletions(_ data: Data) {
        do {
            let log = try PlanRepository.decoder.decode(CompletionLog.self, from: data)
            guard log.schemaVersion == 1, log.records.allSatisfy({ PlanDate.isValid($0.date) && !$0.instanceID.isEmpty }) else {
                errorMessage = "完成记录备份格式不正确，未做任何修改。"; return
            }
            // 合并而不是替换，避免丢失现有记录
            var merged = completions
            for r in log.records where merged[r.key] == nil { merged[r.key] = r }
            perform { r in try r.replaceCompletions(Array(merged.values)) }
        } catch {
            errorMessage = "无法读取完成记录备份：\(error.localizedDescription)"
        }
    }

    // MARK: 计划编辑

    /// 修改计划：先在副本上修改，保存成功后才替换内存中的数据
    func mutate(_ change: (inout PlanDocument) -> Void) {
        var copy = plan
        change(&copy)
        let errors = PlanValidator.check(copy)
        guard errors.isEmpty else { errorMessage = errors.joined(separator: "\n"); return }
        copy.updatedAt = PlanDate.todayKey
        perform { r in try r.savePlan(copy) }
    }

    func saveProject(_ project: Project) {
        mutate { p in
            if let i = p.projects.firstIndex(where: { $0.id == project.id }) { p.projects[i] = project }
            else { p.projects.append(project) }
        }
    }

    func setArchived(_ project: Project, archived: Bool) {
        var p = project
        p.archivedAt = archived ? PlanDate.todayKey : nil
        saveProject(p)
    }

    func newProjectID(for title: String) -> String {
        let base = title.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) && $0.isASCII }
            .map(String.init).joined().lowercased()
        var id = base.isEmpty ? "project" : base
        var n = 2
        while plan.projects.contains(where: { $0.id == id }) { id = "\(base.isEmpty ? "project" : base)-\(n)"; n += 1 }
        return id
    }

    /// 保存指定日期的任务（新增或修改）
    func saveTask(_ task: DatedTask) {
        mutate { p in
            if let i = p.tasks.firstIndex(where: { $0.id == task.id }) { p.tasks[i] = task } else { p.tasks.append(task) }
        }
    }

    func saveRule(_ rule: RecurringTask) {
        mutate { p in
            if let i = p.recurringTasks.firstIndex(where: { $0.id == rule.id }) { p.recurringTasks[i] = rule }
            else { p.recurringTasks.append(rule) }
        }
    }

    /// 一次添加多条“每天固定”的重复任务
    func addRoutines(_ rules: [RecurringTask]) {
        guard !rules.isEmpty else { return }
        errorMessage = nil
        mutate { $0.recurringTasks.append(contentsOf: rules) }
        if errorMessage == nil { toast = "已设好 \(rules.count) 项每天固定的事，从今天起自动出现。" }
    }

    func newTaskID(prefix: String = "task") -> String { prefix + "-" + UUID().uuidString.prefix(8).lowercased() }

    /// 一句话添加：“英语 30”“16:30 素描 15”。名字和现有项目对得上就归到该项目。
    func addQuick(_ raw: String, date: String) {
        guard let q = QuickAdd.parse(raw, projects: plan.projects) else { return }
        let target = q.dayOffset > 0 ? (PlanDate.adding(days: q.dayOffset, to: date) ?? date) : date
        if target != date { toast = "已添加到" + (q.dayOffset == 1 ? "明天" : "后天") + "：「\(q.title)」。" }
        saveTask(DatedTask(id: newTaskID(prefix: q.projectId == nil ? "temp" : "quick"), projectId: q.projectId, date: target,
                           title: q.title, startTime: q.startTime, durationMinutes: q.minutes,
                           details: TaskDetails(summary: q.projectId == nil ? "临时任务" : "快速添加",
                                                completionCriteria: "按自己的安排完成即可。")))
    }

    /// 把前一天的任务复制到 day；已有同名任务的跳过
    func copyFromPreviousDay(to day: String) {
        guard let prev = PlanDate.adding(days: -1, to: day) else { return }
        let result = plan.copying(from: prev, to: day, newID: { self.newTaskID(prefix: "copy") })
        guard result.count > 0 else { toast = "没有可复制的任务：前一天没有任务，或这一天已经有同名任务。"; return }
        errorMessage = nil
        mutate { $0 = result.plan }
        if errorMessage == nil { toast = "已从前一天复制 \(result.count) 项任务。" }
    }

    /// 从明天起每天重复（90 天）。今天的任务和完成记录不变。
    func makeDaily(_ inst: TaskInstance) {
        guard let p = plan.makingDaily(inst, ruleID: newTaskID(prefix: "daily")) else { return }
        errorMessage = nil
        mutate { $0 = p }
        if errorMessage == nil { toast = "已设为从明天起每天重复 90 天：「\(inst.shortTitle)」。" }
    }

    /// 空格键：有任务在计时就暂停；否则开始选中的任务，没选中就开始今天第一个没完成的任务
    func toggleFocusShortcut(fromGlobal: Bool = false) {
        if focus.active != nil { pauseFocus(); return }
        let today = PlanDate.todayKey
        guard day == today || fromGlobal else { toast = "空格键只能给今天的任务计时。先点“今天”。"; return }
        let active = plan.activeInstances(on: today)
        if let id = selectedTaskID, let inst = active.first(where: { $0.id == id }) { startFocus(inst); return }
        if let inst = active.first(where: { !isDone($0.id, on: today) }) { startFocus(inst) }
        else { toast = "今天没有可以开始计时的任务。" }
    }

    /// 只有写了开始时间的任务才有先后：返回开始时间晚于 inst 的下一件；没写时间的不算（用于“完成并接着做”）
    func nextTask(after inst: TaskInstance) -> TaskInstance? {
        guard inst.date == PlanDate.todayKey else { return nil }
        guard let t = inst.startTime else { return nil }
        return plan.activeInstances(on: inst.date).first { $0.id != inst.id && !isDone($0.id, on: $0.date) && ($0.startTime ?? "") > t }
    }

    func addTemporaryTask(title: String, date: String) {
        saveTask(DatedTask(id: newTaskID(prefix: "temp"), projectId: nil, date: date, title: title,
                           details: TaskDetails(summary: "临时任务", completionCriteria: "按自己的安排完成即可。")))
    }

    /// 把一个实例转换成可编辑的指定日期任务。重复规则的实例会生成“规则ID@日期”的覆盖任务。
    func editableTask(for inst: TaskInstance) -> DatedTask {
        DatedTask(id: inst.id, projectId: inst.projectId, date: inst.date, title: inst.title,
                  startTime: inst.startTime, durationMinutes: inst.durationMinutes, minimumMinutes: inst.minimumMinutes, details: inst.details,
                  status: inst.status, contentStatus: inst.contentStatus)
    }

    func cancel(_ inst: TaskInstance) {
        var t = editableTask(for: inst); t.status = .cancelled; saveTask(t)
    }

    func restore(_ inst: TaskInstance) {
        var t = editableTask(for: inst); t.status = .scheduled; saveTask(t)
    }

    /// 移动到另一天。已有的完成记录保留在原日期（历史不抹去），新日期重新开始。
    func move(_ inst: TaskInstance, to newDate: String) {
        guard PlanDate.isValid(newDate), newDate != inst.date else { return }
        var t = editableTask(for: inst); t.date = newDate
        saveTask(t)
        if selectedTaskID == inst.id { selectedTaskID = nil }
    }

    func deleteTemporary(_ inst: TaskInstance) {
        guard inst.isTemporary, case .dated(let id) = inst.source else { return }
        mutate { $0.tasks.removeAll { $0.id == id } }
        selectedTaskID = nil
    }

    // MARK: 导入

    func previewImport(_ data: Data) -> Result<ImportPreview, PlanValidationErrors> {
        let existingProjects = Set(plan.projects.map(\.id))
        let existingRules = Set(plan.recurringTasks.map(\.id))
        switch PlanValidator.validate(data, existingProjectIDs: existingProjects, existingRuleIDs: existingRules) {
        case .failure(let e): return .failure(e)
        case .success(let incoming):
            let base = try? repo?.loadBase()
            return .success(PlanImporter.preview(current: hasPlan ? plan : nil, base: base, incoming: incoming))
        }
    }

    func applyImport(_ preview: ImportPreview) {
        let merged = PlanImporter.apply(preview, to: hasPlan ? plan : nil)
        let errors = PlanValidator.check(merged)
        guard errors.isEmpty else { errorMessage = "合并后的计划校验失败，未写入：\n" + errors.joined(separator: "\n"); return }
        let before = plan
        let ok = perform { r in try r.savePlan(merged, base: preview.incoming) }
        if ok {
            let added = preview.count(.added), changed = preview.changes.filter {
                [.modified, .moved, .cancelled].contains($0.category) || ($0.category == .conflict && $0.decision == .useImported)
            }.count
            lastImportSummary = "已导入：新增 \(added) 项，更新 \(changed) 项。完成记录未改动。"
            _ = before
        }
    }

    func restorePrevious() {
        perform { r in _ = try r.restorePreviousPlan() }
    }

    func exportPlan() -> Data? {
        do { return try PlanRepository.encoder.encode(plan) } catch { errorMessage = error.localizedDescription; return nil }
    }

    var canRestorePrevious: Bool {
        guard let repo else { return false }
        return FileManager.default.fileExists(atPath: repo.previousPlanURL.path)
    }

    // MARK: 深链

    func open(url: URL) {
        guard let link = PlanLink.parse(url) else { return }
        sidebar = .today
        if let d = link.date { day = d }
        selectedTaskID = link.task
    }

    // MARK: 内部

    @discardableResult
    private func perform(_ body: (PlanRepository) throws -> Void) -> Bool {
        do {
            let r = try repo ?? PlanRepository.shared()
            repo = r
            try body(r)
            plan = try r.loadPlan() ?? PlanDocument()
            completions = try r.loadCompletions()
            notes = (try? r.loadNotes()) ?? notes
            storageAvailable = true
            refreshFocus(r)
            WidgetCenter.shared.reloadTimelines(ofKind: PlanRepository.widgetKind)
            return true
        } catch {
            errorMessage = error.localizedDescription
            reload()
            return false
        }
    }
}
