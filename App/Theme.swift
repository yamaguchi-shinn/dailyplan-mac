import SwiftUI
import AppKit

// 界面的颜色与层次集中在这里。原则：
//  · 界面本身黑白：背景最深，卡片比背景亮一档，输入框再亮一档；
//  · 次要文字也要读得清（深色下约 6:1 对比度），不用极细字体承载信息；
//  · 唯一的彩色是「项目色点」，同一个项目在清单、统计里颜色一致。

private func dyn(light: NSColor, dark: NSColor) -> Color {
    Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light })
}

enum Theme {
    /// 页面底色
    static let bg = dyn(light: NSColor(white: 0.955, alpha: 1), dark: NSColor(white: 0.065, alpha: 1))
    /// 卡片、清单行
    static let card = dyn(light: .white, dark: NSColor(white: 0.115, alpha: 1))
    /// 卡片里再抬高一档（输入框、选中行）
    static let raised = dyn(light: NSColor(white: 0.92, alpha: 1), dark: NSColor(white: 0.17, alpha: 1))
    /// 次要文字（比系统 secondary 更清楚）
    static let secondary = dyn(light: NSColor(white: 0.38, alpha: 1), dark: NSColor(white: 0.66, alpha: 1))
    /// 强调（黑白界面里的“主色”）：深色下近白，浅色下近黑
    static let accent = dyn(light: NSColor(white: 0.08, alpha: 1), dark: NSColor(white: 0.94, alpha: 1))
    /// 强调色上的文字
    static let onAccent = dyn(light: .white, dark: NSColor(white: 0.07, alpha: 1))

    private static let palette: [Color] = [
        Color(red: 0.45, green: 0.72, blue: 0.98), Color(red: 0.98, green: 0.72, blue: 0.35),
        Color(red: 0.55, green: 0.84, blue: 0.58), Color(red: 0.84, green: 0.62, blue: 0.95),
        Color(red: 0.98, green: 0.60, blue: 0.66), Color(red: 0.48, green: 0.84, blue: 0.84),
    ]

    /// 项目色：用户在项目里选过颜色就用那个，否则按项目顺序自动分配；没有项目（临时任务）用灰色
    static func projectColor(_ id: String?, in plan: PlanDocument) -> Color {
        guard let id, let idx = plan.projects.firstIndex(where: { $0.id == id }) else { return .gray }
        let named: [String: Color] = ["blue": .blue, "orange": .orange, "purple": .purple, "pink": .pink, "gray": .gray]
        if let c = plan.projects[idx].color, let color = named[c] { return color }
        return palette[idx % palette.count]
    }
}

/// 以前的「鼠尾草绿」强调色，现在统一为黑白强调
let sage = Theme.accent

/// 主按钮：强调色底、对比色字（深色下白底黑字，浅色下黑底白字）
struct PrimaryButtonStyle: ButtonStyle {
    var muted = false
    @Environment(\.controlSize) private var size
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let big = size == .large
        configuration.label
            .font(big ? .headline : (size == .small ? .caption.weight(.semibold) : .body.weight(.semibold)))
            .foregroundStyle(muted ? Theme.secondary : Theme.onAccent)
            .padding(.horizontal, big ? 20 : (size == .small ? 10 : 14))
            .padding(.vertical, big ? 8 : (size == .small ? 3 : 6))
            .background(muted ? Theme.raised : Theme.accent, in: Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
    }
}

extension PlanStore {
    func projectColor(_ id: String?) -> Color { Theme.projectColor(id, in: plan) }
}
