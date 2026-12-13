import SwiftUI

// 菜单栏里的计时：不用切回应用窗口，也能看到时间、暂停、开始下一件。

/// 菜单栏上的小标签：计时中显示 沙漏 + 走动的读数；否则只显示沙漏
struct MenuBarLabel: View {
    @EnvironmentObject var store: PlanStore

    var body: some View {
        if let a = store.focus.active {
            HStack(spacing: 4) {
                Image(systemName: "hourglass")
                Text(FocusLog.clockText(store.runElapsed(at: store.tick))).monospacedDigit()
            }
        } else {
            Image(systemName: "hourglass")
        }
    }
}

/// 点开菜单栏图标后出现的小面板
struct MenuBarPanel: View {
    @EnvironmentObject var store: PlanStore
    @Environment(\.openWindow) private var openWindow

    private var today: String { PlanDate.todayKey }
    private var pending: [TaskInstance] {
        store.plan.activeInstances(on: today).filter { !store.isDone($0.id, on: $0.date) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let a = store.focus.active {
                VStack(alignment: .leading, spacing: 6) {
                    Text("正在做").font(.caption).foregroundStyle(Theme.secondary)
                    Text(a.title).font(.headline).lineLimit(2)
                    Text(FocusLog.clockText(store.runElapsed(at: store.tick)))
                        .font(.system(size: 34, weight: .light).monospacedDigit())
                    HStack {
                        Button { store.pauseFocus() } label: { Label("暂停", systemImage: "pause.fill") }
                        if let inst = store.instance(a.instanceID, on: a.taskDate) {
                            Button { store.toggle(inst) } label: { Label("完成", systemImage: "checkmark") }
                                .buttonStyle(PrimaryButtonStyle())
                        }
                    }.controlSize(.regular)
                }
            } else if pending.isEmpty {
                Text(store.plan.activeInstances(on: today).isEmpty ? "今天还没有任务" : "今天的任务都做完了")
                    .foregroundStyle(Theme.secondary)
            } else {
                Text("今天还没做").font(.caption).foregroundStyle(Theme.secondary)
                ForEach(pending.prefix(5)) { inst in
                    HStack {
                        Circle().fill(store.projectColor(inst.projectId)).frame(width: 8, height: 8)
                        Text(inst.title).lineLimit(1)
                        Spacer()
                        if let d = inst.durationText { Text(d).font(.caption).foregroundStyle(Theme.secondary) }
                        Button { store.startFocus(inst) } label: { Image(systemName: "play.fill") }
                            .buttonStyle(.borderless).help("开始计时")
                    }
                }
                if pending.count > 5 { Text("还有 \(pending.count - 5) 项……").font(.caption).foregroundStyle(Theme.secondary) }
            }
            Divider()
            HStack {
                Button("打开 DailyPlan") {
                    NSApp.activate(ignoringOtherApps: true)
                    if NSApp.windows.filter({ $0.canBecomeMain }).isEmpty { openWindow(id: "main") }
                    else { NSApp.windows.first(where: { $0.canBecomeMain })?.makeKeyAndOrderFront(nil) }
                }.buttonStyle(.borderless)
                Spacer()
                Text("快捷键 \(GlobalHotKey.displayText)").font(.caption2).foregroundStyle(Theme.secondary)
            }
        }
        .padding(14).frame(width: 280)
    }
}
