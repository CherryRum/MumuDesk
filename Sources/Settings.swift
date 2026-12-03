import AppKit
import Carbon
import ServiceManagement

final class Settings: NSObject {
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 380),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
    private let days = NSTextField()
    private let status = NSTextField(wrappingLabelWithString: "")
    private let letter = NSPopUpButton()
    private let login = NSButton(checkboxWithTitle: "登录时启动 MumuDesk", target: nil, action: nil)
    private let modifiers = [(controlKey, "⌃ Control"), (optionKey, "⌥ Option"), (shiftKey, "⇧ Shift"), (cmdKey, "⌘ Command")]
    private var checks: [NSButton] = []
    var save: (Int, Shortcut) throws -> Void = { _, _ in }

    override init() {
        super.init()
        window.title = "MumuDesk 设置"
        window.isReleasedWhenClosed = false
        window.center()
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        let content = window.contentView!
        content.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -22),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20)
        ])
        days.widthAnchor.constraint(equalToConstant: 55).isActive = true
        days.setAccessibilityLabel("剪贴板历史保留天数")
        stack.addArrangedSubview(NSStackView(views: [NSTextField(labelWithString: "历史保留"), days,
                                                     NSTextField(labelWithString: "天（1–90）")]))
        stack.addArrangedSubview(NSTextField(labelWithString: "打开剪贴板历史的快捷键"))
        checks = modifiers.map { NSButton(checkboxWithTitle: $0.1, target: nil, action: nil) }
        letter.addItems(withTitles: Shortcut.letters.map(\.0))
        letter.setAccessibilityLabel("快捷键字母")
        stack.addArrangedSubview(NSStackView(views: checks + [letter as NSView]))
        stack.addArrangedSubview(NSButton(title: "保存设置", target: self, action: #selector(apply)))
        login.target = self
        login.action = #selector(toggleLogin)
        stack.addArrangedSubview(login)
        stack.addArrangedSubview(NSButton(title: "授权直接粘贴…", target: self, action: #selector(access)))
        status.font = .systemFont(ofSize: 12)
        status.textColor = .secondaryLabelColor
        stack.addArrangedSubview(status)
        status.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    func show(days value: Int, shortcut: Shortcut) {
        days.stringValue = String(value)
        letter.selectItem(withTitle: Shortcut.letters.first(where: { $0.1 == shortcut.key })?.0 ?? "V")
        for (i, flag) in modifiers.enumerated() { checks[i].state = shortcut.modifiers & flag.0 == 0 ? .off : .on }
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        status.stringValue = AXIsProcessTrusted() ? "直接粘贴已授权。" : "未授权时，选中历史记录后可回到原应用按 ⌘V。"
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func apply() {
        guard let value = Int(days.stringValue), (1...90).contains(value) else {
            status.stringValue = "请输入 1 到 90 之间的整数。"
            return
        }
        var flags = 0
        for (i, flag) in modifiers.enumerated() where checks[i].state == .on { flags |= flag.0 }
        guard flags & (controlKey | cmdKey | optionKey) != 0 else {
            status.stringValue = "请至少选择 Control、Option 或 Command。"
            return
        }
        do {
            try save(value, Shortcut(key: Shortcut.letters[letter.indexOfSelectedItem].1, modifiers: flags))
            status.stringValue = "已保存。过期记录将自动清理。"
        } catch { status.stringValue = error.localizedDescription }
    }

    @objc private func access() {
        if AXIsProcessTrusted() { status.stringValue = "直接粘贴已授权。"; return }
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        status.stringValue = "请在“隐私与安全性 → 辅助功能”中启用 MumuDesk。"
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if login.state == .on { try service.register() } else { try service.unregister() }
            status.stringValue = service.status == .requiresApproval ? "请在系统设置的“登录项”中允许启动。" : "登录项设置已保存。"
        } catch { status.stringValue = "系统未能更改登录项。请将应用放在“应用程序”文件夹后重试。" }
        login.state = service.status == .enabled ? .on : .off
    }
}
