import Foundation

/// 主应用与组件共享的数据仓库。数据以 JSON 文件保存在 App Group 共享容器中：
///
/// - plan.json            当前有效计划（导入 + 主应用编辑）
/// - plan.previous.json   上一个有效版本（每次写入前保留）
/// - plan.base.json       最近一次导入的文件内容，用于判断导入是否会覆盖本地编辑
/// - completions.json     完成记录（instanceID + 日期 + completedAt），导入永不覆盖
///
/// 所有写入均为原子写入，并通过 NSFileCoordinator 与另一进程协调。
final class PlanRepository {
    static let widgetKind = "DailyPlanWidget"

    enum StorageError: LocalizedError {
        case groupUnavailable(String)
        case unreadable(file: String, underlying: Error)
        case writeFailed(file: String, underlying: Error)

        var errorDescription: String? {
            switch self {
            case .groupUnavailable(let id):
                return "无法读写共享目录 “\(id)”。主应用与桌面组件无法共享数据，为避免记录丢失，本次不会保存任何更改。请确认应用签名包含对应的沙盒权限。"
            case .unreadable(let file, let e):
                return "读取 \(file) 失败：\(e.localizedDescription)。现有文件未被修改，可在“导入／导出”中恢复上一个有效版本。"
            case .writeFailed(let file, let e):
                return "保存 \(file) 失败：\(e.localizedDescription)。原有数据保持不变。"
            }
        }
    }

    let directory: URL

    init(directory: URL) { self.directory = directory }

    /// 本机自用、免费签名方案：主应用与组件都是沙盒进程，通过 temporary-exception 授权共同读写
    /// ~/Library/Application Support/DailyPlan。（没有开发者 Team 的描述文件时，App Group 容器对组件不可用。）
    static var sharedDirectoryURL: URL {
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home, isDirectory: true)
            .appendingPathComponent("Library/Application Support/DailyPlan", isDirectory: true)
    }

    /// 打开共享目录；不可用时抛出错误，不悄悄改用应用私有目录（否则组件看不到记录）。
    static func shared() throws -> PlanRepository {
        let dir = sharedDirectoryURL
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            // 确认当前进程确实可写，否则明确报错
            let probe = dir.appendingPathComponent(".probe")
            try Data().write(to: probe)
            try? FileManager.default.removeItem(at: probe)
        } catch {
            throw StorageError.groupUnavailable(dir.path)
        }
        return PlanRepository(directory: dir)
    }

    /// 每天第一次打开时，把计划、完成记录、专注记录各留一份到 Backups/日期/，只保留最近 keep 天。
    /// 备份出错不影响正常使用，返回是否新建了今天的备份。
    @discardableResult
    func backupIfNeeded(today: String, keep: Int = 14) -> Bool {
        let fm = FileManager.default
        let root = directory.appendingPathComponent("Backups", isDirectory: true)
        let dest = root.appendingPathComponent(today, isDirectory: true)
        guard !fm.fileExists(atPath: dest.path) else { return false }
        let sources = [planURL, baseURL, previousPlanURL, completionsURL, focusURL, notesURL].filter { fm.fileExists(atPath: $0.path) }
        guard !sources.isEmpty else { return false }
        do {
            try fm.createDirectory(at: dest, withIntermediateDirectories: true)
            for u in sources { try fm.copyItem(at: u, to: dest.appendingPathComponent(u.lastPathComponent)) }
            let old = ((try? fm.contentsOfDirectory(atPath: root.path)) ?? []).sorted()
            for name in old.dropLast(keep) { try? fm.removeItem(at: root.appendingPathComponent(name)) }
            return true
        } catch {
            try? fm.removeItem(at: dest)
            return false
        }
    }

    var planURL: URL { directory.appendingPathComponent("plan.json") }
    var previousPlanURL: URL { directory.appendingPathComponent("plan.previous.json") }
    var baseURL: URL { directory.appendingPathComponent("plan.base.json") }
    var completionsURL: URL { directory.appendingPathComponent("completions.json") }
    var notesURL: URL { directory.appendingPathComponent("notes.json") }
    var focusURL: URL { directory.appendingPathComponent("focus.json") }

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    // MARK: 计划

    /// 尚未导入时返回 nil
    func loadPlan() throws -> PlanDocument? { try read(PlanDocument.self, from: planURL) }
    func loadPreviousPlan() throws -> PlanDocument? { try read(PlanDocument.self, from: previousPlanURL) }
    func loadBase() throws -> PlanDocument? { try read(PlanDocument.self, from: baseURL) }

    /// 写入新计划：先把当前有效版本复制为 plan.previous.json，再原子替换。
    func savePlan(_ plan: PlanDocument, base: PlanDocument? = nil) throws {
        let data = try encode(plan, file: "plan.json")
        let baseData = try base.map { try encode($0, file: "plan.base.json") }
        try coordinateWrite(planURL) { url in
            if FileManager.default.fileExists(atPath: url.path) {
                let old = try Data(contentsOf: url)
                // 只有能正常解析的版本才作为“上一个有效版本”
                if (try? Self.decoder.decode(PlanDocument.self, from: old)) != nil {
                    try old.write(to: previousPlanURL, options: .atomic)
                }
            }
            try data.write(to: url, options: .atomic)
            if let baseData { try baseData.write(to: baseURL, options: .atomic) }
        }
    }

    /// 用 plan.previous.json 恢复
    func restorePreviousPlan() throws -> PlanDocument {
        guard let prev = try loadPreviousPlan() else {
            throw StorageError.unreadable(file: "plan.previous.json", underlying: CocoaError(.fileNoSuchFile))
        }
        try savePlan(prev)
        return prev
    }

    // MARK: 完成记录

    func loadCompletions() throws -> [String: CompletionRecord] {
        let log = try read(CompletionLog.self, from: completionsURL) ?? CompletionLog()
        return Dictionary(log.records.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// 切换完成状态，返回切换后的状态
    @discardableResult
    func toggleCompletion(instanceID: String, date: String) throws -> Bool {
        var result = false
        try updateCompletions { records in
            let key = CompletionRecord.key(instanceID, date)
            if records[key] != nil {
                records[key] = nil
            } else {
                records[key] = CompletionRecord(instanceID: instanceID, date: date, completedAt: Date())
            }
            result = records[key] != nil
        }
        return result
    }

    func setCompletion(_ done: Bool, instanceID: String, date: String) throws {
        try updateCompletions { records in
            let key = CompletionRecord.key(instanceID, date)
            if done {
                if records[key] == nil {
                    records[key] = CompletionRecord(instanceID: instanceID, date: date, completedAt: Date())
                }
            } else {
                records[key] = nil
            }
        }
    }

    func replaceCompletions(_ records: [CompletionRecord]) throws {
        try updateCompletions { dict in
            dict = Dictionary(records.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        }
    }

    func exportCompletions() throws -> Data {
        let records = try loadCompletions().values.sorted { ($0.date, $0.instanceID) < ($1.date, $1.instanceID) }
        return try encode(CompletionLog(records: records), file: "completions.json")
    }

    private func updateCompletions(_ change: (inout [String: CompletionRecord]) -> Void) throws {
        try coordinateWrite(completionsURL) { url in
            var records: [String: CompletionRecord] = [:]
            if FileManager.default.fileExists(atPath: url.path) {
                let data = try Data(contentsOf: url)
                do {
                    let log = try Self.decoder.decode(CompletionLog.self, from: data)
                    records = Dictionary(log.records.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
                } catch {
                    // 不覆盖无法解析的记录文件
                    throw StorageError.unreadable(file: "completions.json", underlying: error)
                }
            }
            change(&records)
            let sorted = records.values.sorted { ($0.date, $0.instanceID) < ($1.date, $1.instanceID) }
            let data = try encode(CompletionLog(records: sorted), file: "completions.json")
            try data.write(to: url, options: .atomic)
        }
    }

    // MARK: 备注（notes.json）：每个任务每天一句，导入新计划不会碰它

    func loadNotes() throws -> [String: TaskNote] {
        let log = try read(NoteLog.self, from: notesURL) ?? NoteLog()
        return Dictionary(log.notes.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// 写入备注；内容为空（去掉首尾空白后）就删除这条备注。超长部分截断。
    func setNote(_ text: String, instanceID: String, date: String, at now: Date = Date()) throws {
        let clean = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(TaskNote.maximumLength))
        try coordinateWrite(notesURL) { url in
            var notes: [String: TaskNote] = [:]
            if FileManager.default.fileExists(atPath: url.path) {
                do {
                    let log = try Self.decoder.decode(NoteLog.self, from: try Data(contentsOf: url))
                    notes = Dictionary(log.notes.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
                } catch { throw StorageError.unreadable(file: "notes.json", underlying: error) }  // 不覆盖读不懂的文件
            }
            let key = CompletionRecord.key(instanceID, date)
            if clean.isEmpty { notes[key] = nil }
            else { notes[key] = TaskNote(instanceID: instanceID, date: date, text: clean, updatedAt: now) }
            let sorted = notes.values.sorted { ($0.date, $0.instanceID) < ($1.date, $1.instanceID) }
            try encode(NoteLog(notes: sorted), file: "notes.json").write(to: url, options: .atomic)
        }
    }

    // MARK: 专注计时记录（focus.json）

    func loadFocus() throws -> FocusLog { try read(FocusLog.self, from: focusURL) ?? FocusLog() }

    func startFocus(instanceID: String, taskDate: String, title: String, projectId: String?, at now: Date = Date()) throws {
        try updateFocus { $0.start(instanceID: instanceID, taskDate: taskDate, title: title, projectId: projectId, at: now) }
    }

    func stopFocus(at now: Date = Date()) throws {
        try updateFocus { $0.stopActive(at: now) }
    }

    func addManualFocus(minutes: Int, instanceID: String, taskDate: String, title: String, projectId: String?, at now: Date = Date()) throws {
        try updateFocus { $0.addManual(minutes: minutes, instanceID: instanceID, taskDate: taskDate, title: title, projectId: projectId, now: now) }
    }

    func deleteFocusSession(id: String) throws {
        try updateFocus { $0.deleteSession(id: id) }
    }

    private func updateFocus(_ change: (inout FocusLog) -> Void) throws {
        try coordinateWrite(focusURL) { url in
            var log = FocusLog()
            if FileManager.default.fileExists(atPath: url.path) {
                let data = try Data(contentsOf: url)
                do { log = try Self.decoder.decode(FocusLog.self, from: data) }
                catch { throw StorageError.unreadable(file: "focus.json", underlying: error) }  // 不覆盖无法解析的文件
            }
            change(&log)
            let data = try encode(log, file: "focus.json")
            try data.write(to: url, options: .atomic)
        }
    }

    // MARK: 文件读写

    private func encode<T: Encodable>(_ value: T, file: String) throws -> Data {
        do { return try Self.encoder.encode(value) } catch { throw StorageError.writeFailed(file: file, underlying: error) }
    }

    private func read<T: Decodable>(_ type: T.Type, from url: URL) throws -> T? {
        var result: Result<T?, Error> = .success(nil)
        var coordError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordError) { url in
            guard FileManager.default.fileExists(atPath: url.path) else { result = .success(nil); return }
            do {
                let data = try Data(contentsOf: url)
                result = .success(try Self.decoder.decode(T.self, from: data))
            } catch {
                result = .failure(StorageError.unreadable(file: url.lastPathComponent, underlying: error))
            }
        }
        if let coordError { throw StorageError.unreadable(file: url.lastPathComponent, underlying: coordError) }
        return try result.get()
    }

    private func coordinateWrite(_ url: URL, _ body: (URL) throws -> Void) throws {
        var inner: Error?
        var coordError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: [], error: &coordError) { url in
            do { try body(url) } catch { inner = error }
        }
        if let error = coordError ?? inner {
            if error is StorageError { throw error }
            throw StorageError.writeFailed(file: url.lastPathComponent, underlying: error)
        }
    }
}
