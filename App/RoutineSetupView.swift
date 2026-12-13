import SwiftUI

/// 「每天固定的事」：一次设好，之后每天自动出现在“今天”。
/// 内容全部由用户自己填写，程序里不预置任何个人计划。
struct RoutineSetupView: View {
    @EnvironmentObject var store: PlanStore
    @Environment(\.dismiss) private var dismiss

    struct Row: Identifiable {
        let id = UUID()
        var title = ""
        var minutes = ""
        var minimum = ""
        var projectID = ""
        var workdaysOnly = false
    }

    @State private var rows = [Row()]
    @State private var problem: String?

    private var validRows: [Row] { rows.filter { !$0.title.trimmingCharacters(in: .whitespaces).isEmpty } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("每天固定的事").font(.title2.weight(.semibold))
                Text("写一次，之后从今天起每天自动出现，持续 90 天。想改随时到“计划”页修改。").font(.callout).foregroundStyle(Theme.secondary)
            }
            ScrollView {
                VStack(spacing: 10) {
                    ForEach($rows) { $row in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                TextField("做什么，例如：读书", text: $row.title).textFieldStyle(.roundedBorder)
                                if rows.count > 1 {
                                    Button { rows.removeAll { $0.id == row.id } } label: { Image(systemName: "minus.circle") }
                                        .buttonStyle(.borderless).help("删除这一行")
                                }
                            }
                            HStack(spacing: 10) {
                                TextField("计划分钟", text: $row.minutes).textFieldStyle(.roundedBorder).frame(width: 90)
                                TextField("最低分钟", text: $row.minimum).textFieldStyle(.roundedBorder).frame(width: 90)
                                    .help("累的时候做到这个分钟数也算数（可留空）")
                                Picker("项目", selection: $row.projectID) {
                                    Text("不属于项目").tag("")
                                    ForEach(store.plan.projects) { Text($0.title).tag($0.id) }
                                }.labelsHidden().frame(width: 140)
                                Picker("频率", selection: $row.workdaysOnly) {
                                    Text("每天").tag(false); Text("周一到周五").tag(true)
                                }.labelsHidden().pickerStyle(.segmented).frame(width: 170)
                            }
                        }
                        .padding(12).background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                    }
                    Button { rows.append(Row()) } label: { Label("再加一项", systemImage: "plus") }
                        .buttonStyle(.borderless).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if let problem { Text(problem).foregroundStyle(.red).font(.callout) }
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("保存") { save() }.keyboardShortcut(.defaultAction).disabled(validRows.isEmpty)
            }
        }
        .padding(20).frame(width: 560, height: 460)
    }

    private func save() {
        var rules: [RecurringTask] = []
        let start = PlanDate.todayKey
        guard let end = PlanDate.adding(days: 89, to: start) else { return }
        for r in validRows {
            var planned: Int?
            var minimum: Int?
            let m = r.minutes.trimmingCharacters(in: .whitespaces)
            if !m.isEmpty {
                guard let v = Int(m), (1...1440).contains(v) else { problem = "「\(r.title)」的计划分钟请填 1—1440 的整数。"; return }
                planned = v
            }
            let mm = r.minimum.trimmingCharacters(in: .whitespaces)
            if !mm.isEmpty {
                guard let v = Int(mm), (1...1440).contains(v) else { problem = "「\(r.title)」的最低分钟请填 1—1440 的整数。"; return }
                if let p = planned, v > p { problem = "「\(r.title)」的最低分钟不能大于计划分钟。"; return }
                minimum = v
            }
            rules.append(RecurringTask(id: store.newTaskID(prefix: "daily"), projectId: r.projectID.isEmpty ? nil : r.projectID,
                                       title: r.title.trimmingCharacters(in: .whitespaces),
                                       weekdays: r.workdaysOnly ? [1, 2, 3, 4, 5] : [1, 2, 3, 4, 5, 6, 7],
                                       startDate: start, endDate: end, durationMinutes: planned, minimumMinutes: minimum,
                                       details: TaskDetails(summary: "每天固定的事", completionCriteria: "按自己的安排完成即可。")))
        }
        problem = nil
        store.addRoutines(rules)
        if store.errorMessage == nil { dismiss() }
    }
}
