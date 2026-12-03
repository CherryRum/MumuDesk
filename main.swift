import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let prefs = UserDefaults.standard
    private let sleep = SleepSession()
    private let hotKey = HotKey()
    private let clipboard = Clipboard()
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var library: Library?
    private var panel: HistoryPanel?
    private lazy var settings: Settings = {
        let controller = Settings()
        controller.save = { [weak self] days, binding in
            guard let self else { return }
            try self.hotKey.set(binding)
            self.prefs.set(binding.key, forKey: "key")
            self.prefs.set(binding.modifiers, forKey: "modifiers")
            self.prefs.set(days, forKey: "days")
            self.prune()
        }
        return controller
    }()
    private var cleanup: Timer?
    private var lastApp: NSRunningApplication?
    private var days: Int { prefs.integer(forKey: "days") }
    private var recording: Bool { !prefs.bool(forKey: "paused") }
    private var shortcut: Shortcut { Shortcut(key: prefs.integer(forKey: "key"), modifiers: prefs.integer(forKey: "modifiers")) }
    private var lastError: String?
    private var switchingSleep = false

    func applicationDidFinishLaunching(_ note: Notification) {
        prefs.register(defaults: ["days": 7, "key": Shortcut.standard.key, "modifiers": Shortcut.standard.modifiers])
        configureEditing()
        let button = status.button!
        button.target = self
        button.action = #selector(clickIcon)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(woke), name: NSWorkspace.didWakeNotification, object: nil)
        center.addObserver(self, selector: #selector(activated(_:)), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        remember(NSWorkspace.shared.frontmostApplication)
        do { try sleep.restore() } catch { report(error.localizedDescription) }
        refreshIcon()
        do {
            let folder = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                      appropriateFor: nil, create: true).appendingPathComponent("MumuDesk")
            let lib = try Library(directory: folder)
            library = lib
            lib.onError = { [weak self] message in self?.report(message) }
            clipboard.onCopy = { [weak self] clip in
                let date = Date()
                lib.perform({ try $0.insert(clip, at: date) }) { self?.panel?.reload() }
            }
            prune()
            clipboard.record(recording)
            let t = Timer(timeInterval: 3600, repeats: true) { [weak self] _ in self?.prune() }
            t.tolerance = 30
            RunLoop.main.add(t, forMode: .common)
            cleanup = t
        } catch { report(error.localizedDescription) }
        hotKey.action = { [weak self] in self?.showHistory() }
        do { try hotKey.set(shortcut) } catch { report(error.localizedDescription) }

    }

    private func configureEditing() {
        let bar = NSMenu()
        let edit = NSMenu(title: "编辑")
        for (title, selector, key) in [("剪切", "cut:", "x"), ("复制", "copy:", "c"), ("粘贴", "paste:", "v"),
                                       ("全选", "selectAll:", "a"), ("撤销", "undo:", "z")] {
            edit.addItem(withTitle: title, action: NSSelectorFromString(selector), keyEquivalent: key)
        }
        let item = NSMenuItem()
        item.submenu = edit
        bar.addItem(item)
        NSApp.mainMenu = bar
    }

    private func report(_ message: String) {
        lastError = message
        status.button?.toolTip = message + "（右键查看）"
    }

    private func remember(_ app: NSRunningApplication?) {
        if let app, app.processIdentifier != ProcessInfo.processInfo.processIdentifier { lastApp = app }
    }
    @objc private func activated(_ note: Notification) { remember(note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication) }

    private func refreshIcon() {
        let on = try? sleep.control.read()
        let name = on.map { $0 ? "cup.and.saucer.fill" : "cup.and.saucer" } ?? "questionmark.circle"
        status.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: "MumuDesk")
        status.button?.image?.isTemplate = true
        status.button?.toolTip = (on.map { $0 ? "合盖继续运行" : "正常休眠" } ?? "休眠状态未知") + " · 左键切换，右键打开菜单"
    }

    @objc private func clickIcon() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true { openMenu() }
        else { toggleSleep() }
    }

    private func openMenu() {
        refreshIcon()
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector) -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            return item
        }
        let toggle = add("合盖继续运行", #selector(toggleSleep))
        toggle.state = (try? sleep.control.read()) == true ? .on : .off
        menu.addItem(.separator())
        _ = add("剪贴板历史" + (hotKey.current.map { "    " + $0.title } ?? ""), #selector(showHistory))
        _ = add(recording ? "暂停记录" : "继续记录", #selector(toggleRecording))
        _ = add("清空历史…", #selector(clear))
        menu.addItem(.separator())
        _ = add("设置…", #selector(showSettings))
        if lastError != nil { _ = add("查看提示…", #selector(showError)) }
        _ = add("退出 MumuDesk", #selector(quit))
        if let button = status.button { menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -3), in: button) }
    }

    private func prune() {
        let keep = days
        library?.perform({ try $0.prune(days: keep) }) { [weak self] in self?.panel?.reload() }
    }
    @objc private func woke() { prune(); refreshIcon() }

    @objc private func showHistory() {
        guard let library else { showError(); return }
        if panel?.window.isKeyWindow == true { panel?.window.close(); return }
        remember(NSWorkspace.shared.frontmostApplication)
        if panel == nil { panel = HistoryPanel(library: library, clipboard: clipboard) }
        prune()
        panel?.show(target: lastApp)
    }
    @objc private func showSettings() { settings.show(days: days, shortcut: shortcut) }
    @objc private func toggleRecording() {
        prefs.set(recording, forKey: "paused")
        clipboard.record(recording)
    }
    @objc private func clear() {
        let alert = NSAlert()
        alert.messageText = "清空所有剪贴板历史？"
        alert.informativeText = "这会删除 MumuDesk 保存的记录和图片，原始文件保留。"
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "清空")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn {
            library?.perform({ try $0.clear() }) { [weak self] in self?.panel?.reload() }
        }
    }

    @objc private func toggleSleep() {
        guard !switchingSleep else { return }
        switchingSleep = true
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let result = Result { try sleep.toggle(authorize: PowerControl.authorize) }
            DispatchQueue.main.async { [self] in
                switchingSleep = false
                refreshIcon()
                if case .failure(let error) = result {
                    if case PowerAuthorizationError.cancelled = error { return }
                    let alert = NSAlert()
                    alert.messageText = "未能切换合盖设置"
                    alert.informativeText = error.localizedDescription
                    alert.addButton(withTitle: "好")
                    NSApp.activate(ignoringOtherApps: true)
                    alert.runModal()
                }
            }
        }
    }

    @objc private func showError() {
        let alert = NSAlert()
        alert.messageText = "MumuDesk 提示"
        alert.informativeText = lastError ?? "历史暂不可用，请重新打开 MumuDesk。"
        alert.addButton(withTitle: "好")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
        lastError = nil
    }
    @objc private func quit() { NSApp.terminate(nil) }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !switchingSleep else { return .terminateCancel }
        do { try sleep.restore() }
        catch {
            let alert = NSAlert()
            alert.messageText = "未能恢复原休眠状态"
            alert.informativeText = "请检查合盖授权后再退出。下次启动也会尝试恢复。"
            alert.addButton(withTitle: "返回")
            alert.addButton(withTitle: "仍然退出")
            if alert.runModal() == .alertFirstButtonReturn { return .terminateCancel }
        }
        clipboard.record(false)
        library?.drain()
        return .terminateNow
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
