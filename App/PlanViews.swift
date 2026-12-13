import SwiftUI

// MARK: - 计划（项目列表）

struct PlanView: View {
    @EnvironmentObject var store: PlanStore
    @State private var selected: String?
    @State private var editingProject: ProjectSheet?
    @State private var showArchived = false

    private var projects: [Project] {
        store.plan.projects.filter { showArchived || $0.archivedAt == nil }
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("计划").font(.largeTitle.weight(.semibold))
                    Spacer()
                    Button { editingProject = .new } label: { Label("新增项目", systemImage: "plus") }
                }
                List(selection: $selected) {
                    ForEach(projects) { p in
                        HStack(spacing: 10) {
                            Image(systemName: p.icon ?? "book").foregroundStyle(color(p)).frame(width: 22)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.title)
                                if !p.goal.isEmpty { Text(p.goal).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                            }
                            Spacer()
                            if p.archivedAt != nil { Text("已归档").font(.caption).foregroundStyle(.secondary) }
                        }.tag(p.id)
                    }
                }.listStyle(.inset)
                Toggle("显示已归档项目", isOn: $showArchived).font(.caption)
            }.padding(20).frame(minWidth: 300, idealWidth: 340, maxWidth: 400)
            Divider()
            Group {
                if let id = selected, let p = store.plan.project(id) {
                    ProjectDetailView(project: p, edit: { editingProject = .edit(p) }).id(p.id)
                } else {
                    ContentUnavailableView("选择项目", systemImage: "books.vertical",
                                           description: Text("查看项目每天的课程，或添加、编辑、归档项目。"))
                }
            }.frame(maxWidth: .infinity)
        }
        .sheet(item: $editingProject) { sheet in
            ProjectEditor(existing: sheet.project).environmentObject(store)
        }
    }

    private func color(_ p: Project) -> Color {
        Theme.projectColor(p.id, in: store.plan)
    }
}

enum ProjectSheet: Identifiable {
    case new, edit(Project)
    var id: String { if case .edit(let p) = self { return p.id } else { return "new" } }
    var project: Project? { if case .edit(let p) = self { return p } else { return nil } }
}

struct ProjectDetailView: View {
    @EnvironmentObject var store: PlanStore
    let project: Project
    var edit: () -> Void
    @State private var sheet: TaskEditor.Mode?

    private var dated: [DatedTask] {
        store.plan.tasks.filter { $0.projectId == project.id && $0.overriddenOccurrence == nil }.sorted { $0.date < $1.date }
    }
    private var rules: [RecurringTask] { store.plan.recurringTasks.filter { $0.projectId == project.id } }
    private var overrides: [DatedTask] {
        store.plan.tasks.filter { $0.projectId == project.id && $0.overriddenOccurrence != nil }.sorted { $0.date < $1.date }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(project.title).font(.title.weight(.semibold))
                        if !project.goal.isEmpty { Text(project.goal).foregroundStyle(.secondary) }
                        if let s = project.startDate, let e = project.endDate {
                            Text("周期：\(s) ～ \(e)").font(.caption).foregroundStyle(.secondary)
                        }
                        if let a = project.archivedAt { Text("自 \(a) 起已归档，历史记录保留。").font(.caption).foregroundStyle(.orange) }
                    }
                    Spacer()
                    Button("编辑", action: edit)
                    Button(project.archivedAt == nil ? "归档" : "取消归档") {
                        store.setArchived(project, archived: project.archivedAt == nil)
                    }
                    Button { sheet = .newTask(date: PlanDate.todayKey, projectID: project.id) } label: {
                        Label("新增任务", systemImage: "plus")
                    }.buttonStyle(PrimaryButtonStyle())
                }

                if !rules.isEmpty {
                    group("重复任务") {
                        ForEach(rules) { r in
                            Button { sheet = .editRule(r) } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(r.title)
                                        Text("\(r.weekdays.map { PlanDate.weekdayNames[$0] }.joined(separator: "、")) · \(r.startTime ?? "时间待安排") · \(r.startDate)～\(r.endDate)")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if r.contentStatus == .materialPending { Text("材料待选").font(.caption).foregroundStyle(.orange) }
                                    if r.status == .cancelled { Text("已取消").font(.caption).foregroundStyle(.secondary) }
                                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            Divider()
                        }
                    }
                }

                group("每日课程（\(dated.count)）") {
                    if dated.isEmpty { Text("还没有指定日期的任务。").foregroundStyle(.secondary) }
                    ForEach(dated) { t in
                        Button { store.sidebar = .today; store.day = t.date; store.selectedTaskID = t.id } label: {
                            HStack {
                                Text(PlanDate.display(t.date)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                                    .frame(width: 96, alignment: .leading)
                                Text(t.title).strikethrough(t.status == .cancelled)
                                Spacer()
                                if store.isDone(t.id, on: t.date) { Image(systemName: "checkmark.circle.fill").foregroundStyle(sage) }
                                if t.contentStatus == .materialPending { Text("材料待选").font(.caption).foregroundStyle(.orange) }
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        Divider()
                    }
                }

                if !overrides.isEmpty {
                    group("单日调整（\(overrides.count)）") {
                        ForEach(overrides) { t in
                            Button { store.sidebar = .today; store.day = t.date; store.selectedTaskID = t.id } label: {
                                HStack {
                                    Text(PlanDate.display(t.date)).font(.callout).foregroundStyle(.secondary).frame(width: 96, alignment: .leading)
                                    Text(t.title); Spacer()
                                    Text(t.id).font(.caption2).foregroundStyle(.tertiary)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            Divider()
                        }
                    }
                }
            }.padding(28)
        }
        .background(.regularMaterial)
        .sheet(item: Binding(get: { sheet.map(SheetBox.init) }, set: { sheet = $0?.mode })) { box in
            TaskEditor(mode: box.mode).environmentObject(store)
        }
    }

    private struct SheetBox: Identifiable {
        let mode: TaskEditor.Mode
        var id: String {
            switch mode {
            case .newTask: return "new"
            case .editTask(let t, _): return t.id
            case .editRule(let r): return r.id
            }
        }
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            Divider()
            content()
        }
    }
}
