import Carbon.HIToolbox
import Foundation

/// 系统级快捷键：应用在后台、窗口被盖住时也能触发。
/// 用 Carbon 的 RegisterEventHotKey，不需要额外的辅助功能授权。
final class GlobalHotKey {
    private static var action: (() -> Void)?
    private static var handlerInstalled = false
    private var ref: EventHotKeyRef?

    init(keyCode: Int, modifiers: Int, action: @escaping () -> Void) {
        GlobalHotKey.action = action
        if !GlobalHotKey.handlerInstalled {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                DispatchQueue.main.async { GlobalHotKey.action?() }
                return noErr
            }, 1, &spec, nil, nil)
            GlobalHotKey.handlerInstalled = true
        }
        let id = EventHotKeyID(signature: OSType(0x44504C4E), id: 1)
        RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &ref)
    }

    deinit { if let ref { UnregisterEventHotKey(ref) } }

    /// 本应用使用的快捷键：⌃⌥空格
    static let displayText = "⌃⌥空格"
    static let keyCode = kVK_Space
    static let modifiers = controlKey | optionKey
}
