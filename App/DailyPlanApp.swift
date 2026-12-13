import SwiftUI
import WidgetKit

@main
struct DailyPlanApp: App {
    @StateObject private var store = PlanStore()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup("DailyPlan", id: "main") {
            RootView()
                .environmentObject(store)
                .onAppear { WidgetCenter.shared.reloadTimelines(ofKind: PlanRepository.widgetKind) }
                .onOpenURL { store.open(url: $0) }
                .onChange(of: phase) { _, new in if new == .active {
                    store.reload()
                    WidgetCenter.shared.reloadTimelines(ofKind: PlanRepository.widgetKind)
                } }
        }
        .defaultSize(width: 1000, height: 700)
        .commands {
            // 低频的维护操作放进菜单，不占工具栏
            CommandGroup(after: .appInfo) {
                Button("刷新桌面组件") {
                    store.reload()
                    WidgetCenter.shared.reloadTimelines(ofKind: PlanRepository.widgetKind)
                }.keyboardShortcut("r", modifiers: .command)
            }
        }

        MenuBarExtra {
            MenuBarPanel().environmentObject(store)
        } label: {
            MenuBarLabel().environmentObject(store)
        }
        .menuBarExtraStyle(.window)
    }
}

struct SidebarTab: View {
    let item: SidebarItem
    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: item.icon).font(.title3)
            Text(item == .transfer ? "导入导出" : item.rawValue).font(.caption)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 4)
        .help(item.rawValue).accessibilityLabel(item.rawValue)
    }
}

struct RootView: View {
    @EnvironmentObject var store: PlanStore
    /// 两种外观：dark（深色，默认）/ light（浅色），记住上次的选择
    @AppStorage("appearance") private var appearance = "dark"

    var body: some View {
        NavigationSplitView {
            // 窄侧边栏：图标在上、文字在下；每月才用一次的「导入导出」沉到最底部
            List(SidebarItem.allCases.filter { $0 != .transfer },
                 selection: Binding(get: { store.sidebar }, set: { store.sidebar = $0 ?? .today })) { item in
                SidebarTab(item: item).tag(item)
            }
            .safeAreaInset(edge: .bottom) {
                Button { store.sidebar = .transfer } label: { SidebarTab(item: .transfer) }
                    .buttonStyle(.plain).padding(6)
                    .background(store.sidebar == .transfer ? Theme.raised : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                    .padding(.horizontal, 8).padding(.bottom, 8)
            }
            .navigationSplitViewColumnWidth(min: 84, ideal: 90, max: 104)
        } detail: {
            VStack(spacing: 0) {
                if !store.storageAvailable {
                    Label("共享容器不可用，计划与完成记录无法保存，也无法与桌面组件同步。", systemImage: "exclamationmark.triangle.fill")
                        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        .background(.red.opacity(0.15))
                }
                switch store.sidebar {
                case .today: TodayView()
                case .focus: FocusView()
                case .plan: PlanView()
                case .transfer: TransferView()
                }
            }
        }
        .frame(minWidth: 900, minHeight: 600)
        .preferredColorScheme(appearance == "light" ? .light : .dark)
        .background(.regularMaterial)
        .toolbar {
            Button(appearance == "light" ? "切换为深色" : "切换为浅色", systemImage: appearance == "light" ? "moon" : "sun.max") {
                appearance = appearance == "light" ? "dark" : "light"
            }
            .help(appearance == "light" ? "切换为深色外观" : "切换为浅色外观")
        }
        .alert("出错了", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
            Button("好") { store.errorMessage = nil }
        } message: { Text(store.errorMessage ?? "") }
    }
}
