import Foundation
func check(_ c: Bool, _ m: String) { print((c ? "PASS " : "FAIL ") + m); if !c { failures += 1 } }
var failures = 0
let planURL = URL(fileURLWithPath: CommandLine.arguments[1])
let data = try! Data(contentsOf: planURL)
guard case .success(let plan) = PlanValidator.validate(data) else { fatalError("invalid") }
func titles(_ d: String, _ p: PlanDocument) -> [String] { p.activeInstances(on: d).map(\.title) }
check(titles("2026-10-16", plan).contains("架构 · 前端的职责"), "10/16 前端的职责")
check(titles("2026-10-17", plan).contains("架构 · 网络与域名"), "10/17 网络与域名")
check(titles("2026-10-18", plan).contains("架构 · 复习①"), "10/18 复习①")
check(!titles("2026-11-02", plan).contains { $0.hasPrefix("架构") }, "11月无架构课")
print(titles("2026-10-16", plan))
print(titles("2026-10-15", plan))
print(plan.activeInstances(on: "2026-10-15").map(\.timeText))
let dir = URL(fileURLWithPath: CommandLine.arguments[2]); try? FileManager.default.removeItem(at: dir)
try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
let repo = PlanRepository(directory: dir)
// 第一次导入
var p1 = PlanImporter.preview(current: nil, base: nil, incoming: plan)
check(p1.isFirstImport && p1.count(.added) == plan.projects.count + plan.tasks.count + plan.recurringTasks.count, "首次导入全部为新增")
var cur = PlanImporter.apply(p1, to: nil); try! repo.savePlan(cur, base: plan)
try! repo.toggleCompletion(instanceID: "architecture-202610-16", date: "2026-10-16")
try! repo.toggleCompletion(instanceID: "food@2026-10-16", date: "2026-10-16")
// 同一文件导入两次
let p2 = PlanImporter.preview(current: try! repo.loadPlan(), base: try! repo.loadBase(), incoming: plan)
check(!p2.hasEffect && p2.count(.unchanged) == p2.changes.count, "同一文件再次导入无变化")
cur = PlanImporter.apply(p2, to: try! repo.loadPlan()); try! repo.savePlan(cur, base: plan)
check(cur.tasks.count == 17 && cur.recurringTasks.count == plan.recurringTasks.count, "不重复")
// 修改课程详情
var plan3 = plan; plan3.tasks[1].details.summary = "改过的说明"; plan3.tasks[2].date = "2026-10-20"
plan3.recurringTasks[0].status = .cancelled
let p3 = PlanImporter.preview(current: try! repo.loadPlan(), base: try! repo.loadBase(), incoming: plan3)
check(p3.count(.modified) == 1 && p3.count(.moved) == 1 && p3.count(.cancelled) == 1, "修改／移动／取消分类")
cur = PlanImporter.apply(p3, to: try! repo.loadPlan()); try! repo.savePlan(cur, base: plan3)
check(try! repo.loadCompletions()[CompletionRecord.key("architecture-202610-16", "2026-10-16")] != nil, "修改详情后勾选保留")
check(try! repo.loadPlan()!.activeInstances(on: "2026-10-16").first { $0.id == "architecture-202610-16" }?.details.summary == "改过的说明", "详情已更新")
check(try! repo.loadPlan()!.instances(on: "2026-10-16").contains { $0.id == "jp-ordinary@2026-10-16" && $0.isCancelled }, "显式取消保留在历史中")
// 本地编辑后冲突
var local = try! repo.loadPlan()!; local.tasks[3].title = "本地标题"; try! repo.savePlan(local)
let p4 = PlanImporter.preview(current: local, base: try! repo.loadBase(), incoming: plan3)
check(p4.count(.keptLocal) == 1 && !p4.hasEffect, "文件未改动时保留本地编辑")
var plan5 = plan3; plan5.tasks[3].title = "文件标题"
let p5 = PlanImporter.preview(current: local, base: try! repo.loadBase(), incoming: plan5)
check(p5.count(.conflict) == 1, "双方修改列为冲突")
// 无效 JSON
var bad = plan; bad.tasks[0].date = "2026-13-01"; bad.tasks[1].startTime = "25:00"; bad.tasks[2].id = bad.tasks[3].id
bad.tasks[4].projectId = "nope"; bad.tasks[5].details.materials = ["ftp:/x"]; bad.tasks[6].durationMinutes = -5
if case .failure(let e) = PlanValidator.validate(try! JSONEncoder().encode(bad)) { print(e.messages); check(e.messages.count == 6, "无效数据报错 \(e.messages.count) 处") } else { check(false, "无效") }
if case .failure = PlanValidator.validate(Data("{oops".utf8)) { check(true, "坏 JSON 被拒绝") }
// 重复规则覆盖（移动实例）
var mv = try! repo.loadPlan()!
mv.tasks.append(DatedTask(id: "strength@2026-10-16", projectId: "movement", date: "2026-10-17", title: "全身力量＋腹部"))
check(!mv.instances(on: "2026-10-16").contains { $0.title == "全身力量＋腹部" } && mv.instances(on: "2026-10-17").contains { $0.id == "strength@2026-10-16" }, "实例移动不重复")
check(PlanDate.isoWeekday("2026-10-16") == 5 && PlanDate.display("2026-10-16") == "10月16日 周五", "星期")
// 跨午夜：日本时间 10/15 23:59:30 → 下一个 0 点为 10/16 00:00 JST，当天任务随之切换
let jst = PlanDate.calendar
let late = jst.date(from: DateComponents(year: 2026, month: 10, day: 15, hour: 23, minute: 59, second: 30))!
let mid = PlanDate.nextMidnight(after: late)
check(PlanDate.key(late) == "2026-10-15" && PlanDate.key(mid) == "2026-10-16", "午夜前后日期键切换")
check(jst.dateComponents([.hour, .minute, .second], from: mid) == DateComponents(hour: 0, minute: 0, second: 0), "下一个午夜为 0:00 JST")
check(mid.timeIntervalSince(late) == 30, "距午夜 30 秒")
check(titles(PlanDate.key(late), plan) != titles(PlanDate.key(mid), plan) && titles(PlanDate.key(mid), plan).contains("架构 · 前端的职责"), "跨午夜后显示 10/16 任务")
let earlyMorning = jst.date(from: DateComponents(year: 2026, month: 10, day: 16, hour: 0, minute: 0, second: 1))!
check(PlanDate.nextMidnight(after: earlyMorning) == PlanDate.nextMidnight(after: mid) && PlanDate.key(PlanDate.nextMidnight(after: mid)) == "2026-10-17", "午夜整点之后的下一个午夜是次日")

// MARK: 专注计时（正计时、可多次、可超时、独立于计划与完成记录）
do {
    let t0 = jst.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 16, minute: 30, second: 0))!
    func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }
    let fdir = URL(fileURLWithPath: CommandLine.arguments[2]).appendingPathComponent("focus-test")
    try? FileManager.default.removeItem(at: fdir)
    try! FileManager.default.createDirectory(at: fdir, withIntermediateDirectories: true)
    let frepo = PlanRepository(directory: fdir)
    check(try! frepo.loadFocus().sessions.isEmpty && !FileManager.default.fileExists(atPath: frepo.focusURL.path), "没有记录文件时为空，读取不创建文件")

    // 开始 → 暂停：记 10 分钟
    try! frepo.startFocus(instanceID: "eng@2026-12-09", taskDate: "2026-12-09", title: "英语", projectId: "english", at: at(0))
    check(try! frepo.loadFocus().isRunning(instanceID: "eng@2026-12-09", taskDate: "2026-12-09"), "开始后处于计时中")
    try! frepo.stopFocus(at: at(600))
    var f = try! frepo.loadFocus()
    check(f.active == nil && f.sessions.count == 1 && f.sessions[0].seconds == 600, "暂停后记录 10 分钟")
    // 同一任务再开始一次：累加，并且可以超过计划的 30 分钟
    try! frepo.startFocus(instanceID: "eng@2026-12-09", taskDate: "2026-12-09", title: "英语", projectId: "english", at: at(1200))
    try! frepo.stopFocus(at: at(1200 + 40 * 60))
    f = try! frepo.loadFocus()
    check(f.recordedSeconds(instanceID: "eng@2026-12-09", taskDate: "2026-12-09") == 600 + 2400, "同一任务多次计时累加，超过计划 30 分钟也记录")
    // 对同一任务重复点“开始”不会重置
    try! frepo.startFocus(instanceID: "jp@2026-12-09", taskDate: "2026-12-09", title: "日语", projectId: "japanese", at: at(4000))
    try! frepo.startFocus(instanceID: "jp@2026-12-09", taskDate: "2026-12-09", title: "日语", projectId: "japanese", at: at(4100))
    check(try! frepo.loadFocus().active?.startedAt == at(4000), "重复开始同一任务不重置起点")
    // 开始另一个任务：先结束前一个并记录
    try! frepo.startFocus(instanceID: "draw@2026-12-09", taskDate: "2026-12-09", title: "素描", projectId: "drawing", at: at(4000 + 900))
    f = try! frepo.loadFocus()
    check(f.active?.instanceID == "draw@2026-12-09" && f.recordedSeconds(instanceID: "jp@2026-12-09", taskDate: "2026-12-09") == 900, "切换任务时前一个自动结束并记录 15 分钟")
    // 误点（不足 3 秒）不记录
    try! frepo.stopFocus(at: at(4000 + 900 + 2))
    check(try! frepo.loadFocus().recordedSeconds(instanceID: "draw@2026-12-09", taskDate: "2026-12-09") == 0, "不足 3 秒的误点不记录")
    // 统计
    f = try! frepo.loadFocus()
    check(f.seconds(on: "2026-12-09") == 600 + 2400 + 900, "当天总专注 = 各段之和")
    let week = f.dailyTotals(endingOn: "2026-12-09", days: 7)
    check(week.count == 7 && week.first?.day == "2026-12-03" && week.last?.seconds == 3900 && week.dropLast().allSatisfy { $0.seconds == 0 }, "最近 7 天：日期从早到晚，只有今天有时间")
    let cat = f.categoryTotals(days: Set(week.map(\.day)))
    check(cat.map(\.projectId) == ["english", "japanese"] && cat[0].seconds == 3000, "按项目汇总，多的在前")
    // 跨午夜：整段算在开始那天
    var g = FocusLog()
    g.start(instanceID: "x", taskDate: "2026-12-09", title: "x", projectId: nil, at: jst.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 23, minute: 50))!)
    g.stopActive(at: jst.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 0, minute: 20))!)
    check(g.seconds(on: "2026-12-09") == 1800 && g.seconds(on: "2026-12-10") == 0, "跨午夜整段算在开始那天")
    // 删除记录
    let delID = f.sessions[0].id
    try! frepo.deleteFocusSession(id: delID)
    check(try! frepo.loadFocus().sessions.count == f.sessions.count - 1, "可以删除一条误记的记录")
    // 独立于计划/完成记录：导入或改计划不会碰 focus.json
    let before = try! Data(contentsOf: frepo.focusURL)
    var plan6 = plan; plan6.tasks[0].title = "改名"
    let p6 = PlanImporter.preview(current: plan, base: plan, incoming: plan6)
    try! frepo.savePlan(PlanImporter.apply(p6, to: plan), base: plan6)
    check(try! Data(contentsOf: frepo.focusURL) == before, "导入计划不改动 focus.json")
    // 记录文件损坏时：报错且不覆盖
    try! Data("{broken".utf8).write(to: frepo.focusURL)
    var refused = false
    do { try frepo.startFocus(instanceID: "a", taskDate: "2026-12-09", title: "a", projectId: nil) } catch { refused = true }
    check(refused && (try! Data(contentsOf: frepo.focusURL)) == Data("{broken".utf8), "记录文件损坏时拒绝写入且不覆盖")
    // 显示
    check(FocusLog.durationText(0) == "0分" && FocusLog.durationText(45) == "不到1分" && FocusLog.durationText(720) == "12分" && FocusLog.durationText(3900) == "1小时05分", "时长文字")
    check(FocusLog.clockText(307) == "05:07" && FocusLog.clockText(3907) == "1:05:07" && FocusLog.clockText(-5) == "00:00", "读数文字")

    // MARK: 使用流程与折线图
    let now = jst.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 21, minute: 0))!
    var h = FocusLog()
    // 补记：今天的任务记在“刚刚结束”；其他日期记在那天中午
    h.addManual(minutes: 25, instanceID: "eng@2026-12-09", taskDate: "2026-12-09", title: "英语", projectId: "english", now: now)
    h.addManual(minutes: 30, instanceID: "eng@2026-12-08", taskDate: "2026-12-08", title: "英语", projectId: "english", now: now)
    check(h.seconds(on: "2026-12-09") == 1500 && h.seconds(on: "2026-12-08") == 1800 && h.sessions.allSatisfy { $0.manual == true }, "补记：今天与其他日期各归各的那天，并标记为手动")
    h.addManual(minutes: 0, instanceID: "x", taskDate: "2026-12-09", title: "x", projectId: nil, now: now)
    h.addManual(minutes: 13 * 60, instanceID: "x", taskDate: "2026-12-09", title: "x", projectId: nil, now: now)
    check(h.sessions.count == 2, "补记 0 分钟或超过 12 小时被拒绝")
    // 忘记暂停提醒
    var r = FocusLog()
    r.start(instanceID: "a", taskDate: "2026-12-09", title: "a", projectId: nil, at: now)
    check(!r.isForgotten(now: now.addingTimeInterval(2 * 3600)) && r.isForgotten(now: now.addingTimeInterval(3 * 3600)), "计时满 3 小时才提醒是否忘了暂停")
    check(r.active != nil && r.sessions.isEmpty, "提醒不会自动改动记录")
    // 计划分钟数与折线图数据
    var pl = PlanDocument()
    pl.tasks = [DatedTask(id: "t1", projectId: nil, date: "2026-12-09", title: "英语", durationMinutes: 30),
                DatedTask(id: "t2", projectId: nil, date: "2026-12-09", title: "日语", durationMinutes: 30),
                DatedTask(id: "t3", projectId: nil, date: "2026-12-09", title: "已取消", durationMinutes: 60, status: .cancelled),
                DatedTask(id: "t4", projectId: nil, date: "2026-12-08", title: "素描", durationMinutes: 15)]
    check(pl.plannedMinutes(on: "2026-12-09") == 60 && pl.plannedMinutes(on: "2026-12-08") == 15 && pl.plannedMinutes(on: "2026-12-07") == 0, "计划分钟数：不含已取消、无计划为 0")
    let pts = h.dayPoints(plan: pl, endingOn: "2026-12-09", days: 3)
    check(pts.map(\.day) == ["2026-12-07", "2026-12-08", "2026-12-09"] && pts.map(\.plannedMinutes) == [0, 15, 60] && pts.map(\.focusMinutes) == [0, 30, 25], "折线图数据：计划与实际按天对应")
    // 按项目筛选：计划与实际都只算该项目
    var sc = FocusLog()
    var sp = PlanDocument()
    sp.tasks = [DatedTask(id: "e1", projectId: "en", date: "2026-12-09", title: "英语", durationMinutes: 30),
                DatedTask(id: "j1", projectId: "jp", date: "2026-12-09", title: "日语", durationMinutes: 20),
                DatedTask(id: "x1", projectId: nil, date: "2026-12-09", title: "临时", durationMinutes: 10)]
    sc.addManual(minutes: 12, instanceID: "e1", taskDate: "2026-12-09", title: "英语", projectId: "en", now: now)
    sc.addManual(minutes: 8, instanceID: "j1", taskDate: "2026-12-09", title: "日语", projectId: "jp", now: now)
    sc.addManual(minutes: 5, instanceID: "x1", taskDate: "2026-12-09", title: "临时", projectId: nil, now: now)
    let pAll = sc.dayPoints(plan: sp, endingOn: "2026-12-09", days: 1).first!
    let pEn = sc.dayPoints(plan: sp, endingOn: "2026-12-09", days: 1, scope: .project("en")).first!
    let pTmp = sc.dayPoints(plan: sp, endingOn: "2026-12-09", days: 1, scope: .temporary).first!
    check(pAll.plannedMinutes == 60 && pAll.focusMinutes == 25, "筛选「全部」等于所有项目之和")
    check(pEn.plannedMinutes == 30 && pEn.focusMinutes == 12, "筛选某个项目：只算该项目的计划与实际")
    check(pTmp.plannedMinutes == 10 && pTmp.focusMinutes == 5, "筛选临时任务：只算没有项目的")
    // 最低量：做到最低量就算数
    var mp = PlanDocument()
    mp.tasks = [DatedTask(id: "m1", projectId: nil, date: "2026-12-09", title: "英语", durationMinutes: 30, minimumMinutes: 10),
                DatedTask(id: "m2", projectId: nil, date: "2026-12-08", title: "英语", durationMinutes: 30, minimumMinutes: 10)]
    var mf = FocusLog()
    mf.addManual(minutes: 12, instanceID: "m1", taskDate: "2026-12-09", title: "英语", projectId: nil, now: now)
    mf.addManual(minutes: 5, instanceID: "m2", taskDate: "2026-12-08", title: "英语", projectId: nil, now: now)
    let md = mf.minimumDays(plan: mp, endingOn: "2026-12-09", days: 3)
    check(md.total == 2 && md.met == 1, "最低量：12 分钟达到 10 分钟的最低量，5 分钟没达到")
    let decoded = try! JSONDecoder().decode(DatedTask.self, from: #"{"id":"a","date":"2026-12-09","title":"x"}"#.data(using: .utf8)!)
    check(decoded.minimumMinutes == nil, "旧计划文件没有最低量字段也能读取")
    check(mp.instances(on: "2026-12-09").first?.minimumMinutes == 10, "最低量会带到当天的任务实例")
    // 热力图：周一在上，未来的格子不算，等级 0/1/2/3
    var hp = PlanDocument()
    hp.tasks = [DatedTask(id: "h1", projectId: nil, date: "2026-12-09", title: "英语", durationMinutes: 30, minimumMinutes: 10),
                DatedTask(id: "h2", projectId: nil, date: "2026-12-08", title: "英语", durationMinutes: 30, minimumMinutes: 10),
                DatedTask(id: "h3", projectId: nil, date: "2026-12-07", title: "英语", durationMinutes: 30, minimumMinutes: 10)]
    var hf = FocusLog()
    hf.addManual(minutes: 30, instanceID: "h1", taskDate: "2026-12-09", title: "英语", projectId: nil, now: now) // 做满计划
    hf.addManual(minutes: 12, instanceID: "h2", taskDate: "2026-12-08", title: "英语", projectId: nil, now: now) // 只到最低量
    hf.addManual(minutes: 5, instanceID: "h3", taskDate: "2026-12-07", title: "英语", projectId: nil, now: now)  // 有记录但没到
    let heat = hf.heatmap(plan: hp, endingOn: "2026-12-09", weeks: 2)  // 2026-12-09 是周三
    check(heat.count == 2 && heat.allSatisfy { $0.count == 7 }, "热力图：2 周 × 7 天")
    check(heat[1][0].day == "2026-12-07" && heat[0][0].day == "2026-11-30", "热力图：每列从周一开始")
    check(heat[1][2].level == 3 && heat[1][1].level == 2 && heat[1][0].level == 1 && heat[0][3].level == 0, "热力图：等级 3 / 2 / 1 / 0")
    check(heat[1][3].isFuture && heat[1][6].isFuture && !heat[1][2].isFuture, "热力图：最后一天之后的格子是未来")
    check(hf.heatmap(plan: hp, endingOn: "2026-12-09", weeks: 2, todayExtraSeconds: 60)[1][2].seconds == 30 * 60 + 60, "热力图：正在计时的一段算进今天")
    // 最长连续天数
    var bf = FocusLog()
    for (i, id) in ["b1", "b2", "b3"].enumerated() { bf.addManual(minutes: 20, instanceID: id, taskDate: ["2026-12-01", "2026-12-02", "2026-12-04"][i], title: "x", projectId: nil, now: now) }
    check(bf.bestStreak(endingOn: "2026-12-09", days: 20) == 2, "最长连续：12/1–12/2 共 2 天，12/4 单独 1 天")
    // 连续专注休息提示
    check(FocusLog.restHint(elapsedSeconds: 59 * 60, thresholdMinutes: 60) == nil, "休息提示：没到时间不出现")
    check(FocusLog.restHint(elapsedSeconds: 60 * 60, thresholdMinutes: 60)?.contains("60 分钟") == true, "休息提示：到时间出现")
    check(FocusLog.restHint(elapsedSeconds: 2 * 3600, thresholdMinutes: 0) == nil, "休息提示：设为 0 就是关闭")
    check(FocusLog.restHint(elapsedSeconds: 3 * 3600 + 1, thresholdMinutes: 60) == nil, "休息提示：超过 3 小时交给「忘了暂停」提醒")
    // 「明天」快速添加
    let qa = QuickAdd.parse("明天 读书 30")!
    check(qa.dayOffset == 1 && qa.title == "读书" && qa.minutes == 30, "快速添加：「明天 读书 30」→ 明天、读书、30 分钟")
    check(QuickAdd.parse("后天16:30 素描 15")!.dayOffset == 2 && QuickAdd.parse("明天")!.dayOffset == 0, "快速添加：后天可用；只写「明天」当作标题")
    // 回顾一句话
    let rv = FocusLog.reviewLine(totals: [("英语", 3600), ("日语", 1200)], untouched: ["素描"], days: 7)!
    check(rv.contains("「英语」") && rv.contains("75%") && rv.contains("「素描」有计划"), "回顾：专注最多的项目与有计划却没记录的项目")
    check(FocusLog.reviewLine(totals: [], untouched: [], days: 7) == nil, "回顾：没有数据时不显示")
    // 自动备份
    let bdir = FileManager.default.temporaryDirectory.appendingPathComponent("dp-backup-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: bdir, withIntermediateDirectories: true)
    try! "{}".write(to: bdir.appendingPathComponent("plan.json"), atomically: true, encoding: .utf8)
    let brepo = PlanRepository(directory: bdir)
    check(brepo.backupIfNeeded(today: "2026-12-01") && !brepo.backupIfNeeded(today: "2026-12-01"), "自动备份：同一天只备份一次")
    for d in 2...5 { _ = brepo.backupIfNeeded(today: "2026-12-0\(d)") }
    _ = brepo.backupIfNeeded(today: "2026-12-06", keep: 3)
    let kept = (try? FileManager.default.contentsOfDirectory(atPath: bdir.appendingPathComponent("Backups").path))?.sorted() ?? []
    check(kept == ["2026-12-04", "2026-12-05", "2026-12-06"], "自动备份：只保留最近几天")
    check(FileManager.default.fileExists(atPath: bdir.appendingPathComponent("Backups/2026-12-06/plan.json").path), "自动备份：文件已复制")
    // 备注：每个任务每天一句，独立文件
    let ndir = FileManager.default.temporaryDirectory.appendingPathComponent("dp-notes-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: ndir, withIntermediateDirectories: true)
    let nrepo = PlanRepository(directory: ndir)
    try! nrepo.setNote("  读到第 30 页  ", instanceID: "t1", date: "2026-12-09")
    try! nrepo.setNote("明天继续", instanceID: "t1", date: "2026-12-10")
    var ns = try! nrepo.loadNotes()
    check(ns["2026-12-09|t1"]?.text == "读到第 30 页" && ns["2026-12-10|t1"]?.text == "明天继续" && ns.count == 2, "备注：同一任务不同日期各存一句，首尾空白去掉")
    try! nrepo.setNote("改成这样", instanceID: "t1", date: "2026-12-09")
    try! nrepo.setNote("   ", instanceID: "t1", date: "2026-12-10")
    ns = try! nrepo.loadNotes()
    check(ns["2026-12-09|t1"]?.text == "改成这样" && ns["2026-12-10|t1"] == nil && ns.count == 1, "备注：再写覆盖；写空等于删除")
    try! nrepo.setNote(String(repeating: "长", count: 500), instanceID: "t2", date: "2026-12-09")
    check((try! nrepo.loadNotes())["2026-12-09|t2"]?.text.count == 200, "备注：最多 200 字")
    try! "不是 JSON".write(to: nrepo.notesURL, atomically: true, encoding: .utf8)
    var overwritten = false
    do { try nrepo.setNote("x", instanceID: "t3", date: "2026-12-09") } catch { overwritten = false; _ = error }
    check((try? String(contentsOf: nrepo.notesURL, encoding: .utf8)) == "不是 JSON", "备注：文件损坏时不覆盖，只报错")
    _ = overwritten
    // 连续天数（每天 ≥10 分钟）：今天未达标不算断
    var s = FocusLog()
    for d in ["2026-12-07", "2026-12-08"] { s.addManual(minutes: 15, instanceID: d, taskDate: d, title: "x", projectId: nil, now: now) }
    check(s.streak(endingOn: "2026-12-09") == 2, "今天还没记录时，从昨天往回数连续 2 天")
    s.addManual(minutes: 5, instanceID: "today", taskDate: "2026-12-09", title: "x", projectId: nil, now: now)
    check(s.streak(endingOn: "2026-12-09") == 2, "今天只有 5 分钟（不足 10 分钟）不算")
    s.addManual(minutes: 10, instanceID: "today2", taskDate: "2026-12-09", title: "x", projectId: nil, now: now)
    check(s.streak(endingOn: "2026-12-09") == 3, "今天达到 10 分钟后连续 3 天")
    check(FocusLog().streak(endingOn: "2026-12-09") == 0, "没有记录时为 0")
    // 反馈文字
    check(FocusLog.feedback(points: []).contains("还没有专注记录") && FocusLog.feedback(points: FocusLog().dayPoints(plan: pl, endingOn: "2026-12-09", days: 7)).contains("还没有专注记录"), "没有记录时提示怎么开始")
    let fb = FocusLog.feedback(points: pts)
    print(fb)
    check(fb.contains("共专注 55分") && fb.contains("平均每天 18 分钟") && fb.contains("有记录的有 2 天") && fb.contains("约为计划的 73%"), "反馈文字：总计、平均、天数、完成度")
}

// MARK: 简化使用：一句话添加、复制前一天、每天重复
do {
    let projs = [Project(id: "en", title: "英语"), Project(id: "jp", title: "日语"), Project(id: "old", title: "旧项目", archivedAt: "2026-01-01")]
    check(QuickAdd.parse("英语 30", projects: projs) == QuickTask(title: "英语", startTime: nil, minutes: 30, projectId: "en"), "快速添加：英语 30 → 归入英语项目、30 分钟")
    check(QuickAdd.parse("16:30 素描 15", projects: projs) == QuickTask(title: "素描", startTime: "16:30", minutes: 15, projectId: nil), "快速添加：开头时间 + 时长")
    check(QuickAdd.parse("9:05 读书 1.5h")?.startTime == "09:05" && QuickAdd.parse("9:05 读书 1.5h")?.minutes == 90, "快速添加：9:05 补零、1.5h = 90 分钟")
    check(QuickAdd.parse("日语 1小时", projects: projs)?.minutes == 60 && QuickAdd.parse("日语 45分钟")?.minutes == 45 && QuickAdd.parse("日语 20min")?.minutes == 20, "快速添加：小时／分钟／min 单位")
    check(QuickAdd.parse("日语练习 20", projects: projs)?.projectId == "jp", "快速添加：以项目名开头也归入该项目")
    check(QuickAdd.parse("素描", projects: projs) == QuickTask(title: "素描", startTime: nil, minutes: nil, projectId: nil), "快速添加：只有标题")
    check(QuickAdd.parse("30")?.title == "30" && QuickAdd.parse("30")?.minutes == nil, "快速添加：只有数字时当作标题")
    check(QuickAdd.parse("整理资料 0")?.minutes == nil && QuickAdd.parse("整理资料 0")?.title == "整理资料 0", "快速添加：0 分钟不识别")
    check(QuickAdd.parse("整理资料 721")?.minutes == nil, "快速添加：超过 12 小时不识别")
    check(QuickAdd.parse("   ") == nil && QuickAdd.parse("") == nil, "快速添加：空输入不生成")
    check(QuickAdd.parse("旧项目 10", projects: projs)?.projectId == nil, "快速添加：已归档的项目不匹配")
    check(QuickAdd.parse("25:00 英语 30")?.startTime == nil, "快速添加：无效时间不当作开始时间")

    var base = PlanDocument()
    base.projects = [Project(id: "en", title: "英语")]
    base.tasks = [DatedTask(id: "a", projectId: "en", date: "2026-12-08", title: "英语", startTime: "16:30", durationMinutes: 30),
                  DatedTask(id: "b", projectId: nil, date: "2026-12-08", title: "素描", durationMinutes: 15),
                  DatedTask(id: "c", projectId: nil, date: "2026-12-08", title: "已取消的", durationMinutes: 15, status: .cancelled),
                  DatedTask(id: "d", projectId: "en", date: "2026-12-09", title: "素描", durationMinutes: 20)]
    var counter = 0
    let (copied, n) = base.copying(from: "2026-12-08", to: "2026-12-09", newID: { counter += 1; return "copy-\(counter)" })
    check(n == 1 && copied.activeInstances(on: "2026-12-09").map(\.title).sorted() == ["素描", "英语"], "复制前一天：跳过已取消和同名任务，只复制 1 项")
    check(copied.tasks.filter { $0.date == "2026-12-09" && $0.title == "英语" }.first?.startTime == "16:30" && copied.activeInstances(on: "2026-12-08").count == 2, "复制前一天：保留时间与时长，原来那天不变")
    check(base.copying(from: "2026-12-01", to: "2026-12-09", newID: { "x" }).count == 0, "复制前一天：前一天没有任务时为 0")
    check(PlanValidator.check(copied).isEmpty, "复制后的计划通过校验")

    let inst = base.activeInstances(on: "2026-12-08").first { $0.id == "a" }!
    let daily = base.makingDaily(inst, ruleID: "daily-1")!
    check(daily.activeInstances(on: "2026-12-09").contains { $0.title == "英语" && $0.startTime == "16:30" } && daily.activeInstances(on: "2026-12-08").filter { $0.title == "英语" }.count == 1, "每天重复：从次日起出现，当天不重复")
    check(!daily.activeInstances(on: "2027-03-09").contains { $0.title == "英语" } && daily.activeInstances(on: "2027-03-08").contains { $0.title == "英语" } && daily.recurringTasks[0].startDate == "2026-12-09", "每天重复：12/9 起共 90 天（到 2027-03-08 含）")
    check(daily.activeInstances(on: "2026-12-30").contains { $0.title == "英语" } && daily.tasks.contains { $0.id == "a" }, "每天重复：原任务（和它的完成记录）保留")
    check(PlanValidator.check(daily).isEmpty, "每天重复后的计划通过校验")
    // 「每天固定的事」：工作日规则 + 最低量，通过校验，周末不出现
    var rt = PlanDocument()
    rt.recurringTasks = [RecurringTask(id: "daily-x", projectId: nil, title: "读书", weekdays: [1, 2, 3, 4, 5], startDate: "2026-12-07",
                                       endDate: "2027-03-06", durationMinutes: 30, minimumMinutes: 10)]
    check(PlanValidator.check(rt).isEmpty, "每天固定的事（带最低量）通过校验")
    check(rt.activeInstances(on: "2026-12-09").first?.minimumMinutes == 10 && rt.activeInstances(on: "2026-12-12").isEmpty, "工作日规则：周三有、周六没有")
}

print(failures == 0 ? "ALL PASS" : "\(failures) FAILED")
