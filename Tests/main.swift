import AppKit
import Carbon

// All clipboard operations use a unique named pasteboard. The test never reads the general board.
func check(_ ok: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try ok() else { throw DeskError.message("测试失败：" + message) }
}

func settle(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

func bitmap() throws -> Data {
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 640, pixelsHigh: 400, bitsPerSample: 8,
                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
                                     bitsPerPixel: 0), let bytes = rep.bitmapData else { throw DeskError.message("创建图片失败") }
    memset(bytes, 0xAA, rep.bytesPerRow * rep.pixelsHigh)
    guard let png = rep.representation(using: .png, properties: [:]) else { throw DeskError.message("生成 PNG 失败") }
    return png
}

func test(in dir: URL, board: NSPasteboard) throws {
    let clipboard = Clipboard(board: board)
    var captured: [Clip] = []
    clipboard.onCopy = { captured.append($0) }
    func copy(_ items: [NSPasteboardWriting]) throws {
        board.clearContents()
        try check(board.writeObjects(items), "写测试剪贴板")
        clipboard.poll()
    }

    try copy(["中文 MumuDesk ✓" as NSString])
    try check(captured.last?.label == "中文 MumuDesk ✓", "中文文本")
    clipboard.poll()
    try check(captured.count == 1, "同一次复制只收一次")
    let url = NSPasteboardItem()
    url.setString("https://example.com", forType: .URL)
    try copy([url])
    try clipboard.restore(captured.last!)
    try check(board.string(forType: .URL) == "https://example.com", "链接回贴")
    let hidden = NSPasteboardItem()
    hidden.setString("测试用敏感标记", forType: .string)
    hidden.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
    let prior = captured.count
    try copy([hidden])
    try check(captured.count == prior, "过滤敏感标记")
    clipboard.record(false)
    board.clearContents()
    board.writeObjects(["暂停时复制" as NSString])
    settle(0.7)
    clipboard.record(true)
    settle(0.7)
    try check(captured.count == prior, "暂停期间内容不补录")
    board.clearContents()
    board.writeObjects(["恢复后复制" as NSString])
    settle(0.9)
    try check(captured.last?.label == "恢复后复制", "恢复后采集")
    clipboard.record(false)

    let firstFile = dir.appendingPathComponent("空 格.txt")
    let nextFile = dir.appendingPathComponent("fixture.txt")
    try Data().write(to: firstFile)
    try Data().write(to: nextFile)
    try copy([firstFile as NSURL, nextFile as NSURL])
    let files = captured.last!
    try check(files.kind == .files, "访达多文件表示")
    try clipboard.restore(files)
    try check(board.pasteboardItems?.count == 2, "粘回两份文件引用")
    try FileManager.default.removeItem(at: firstFile)
    let previous = board.changeCount
    do {
        try clipboard.restore(files)
        throw DeskError.message("应拒绝缺失文件")
    } catch {
        try check(error.localizedDescription.contains("已移动"), "缺失文件提示")
    }
    try check(previous == board.changeCount, "缺失文件时原剪贴板保留")

    let png = try bitmap()
    let item = NSPasteboardItem()
    item.setData(png, forType: .png)
    item.setString(firstFile.absoluteString, forType: .fileURL)
    try copy([item])
    let image = captured.last!
    try check(image.kind == .image && image.bytes == png, "PNG 与临时 URL 同时出现时保留像素")
    try clipboard.restore(image)
    try check(board.data(forType: .png) == png, "图片回贴")
    let restoredCount = captured.count
    clipboard.poll()
    try check(captured.count == restoredCount, "历史回贴不再入库")
    try check(Clipboard.thumbnail(image)?.width == 96, "按需缩略图")

    let now = Date()
    let historyDir = dir.appendingPathComponent("library")
    do {
        let store = try HistoryStore(directory: historyDir)
        try store.insert(files, at: now.addingTimeInterval(-7 * 86400))
        try store.insert(image, at: now)
        try store.insert(Clip(kind: .text, label: "中文搜索 \(String(repeating: "字", count: 300)) 末尾关键字"), at: now)
        try store.prune(days: 7, now: now)
    }
    let store = try HistoryStore(directory: historyDir)
    try check(try store.rows(search: "").count == 2, "保留期限边界与重新打开")
    let match = try store.rows(search: "末尾关键字")
    try check(match.count == 1, "全文搜索超过展示长度")
    try check(try store.get(match[0].id)?.label.hasSuffix("末尾关键字") == true, "恢复完整内容")
    try store.remove(match[0].id)
    let images = try store.rows(search: "图片")
    try check(try store.get(images[0].id)?.bytes == png, "重新打开图片")
    try store.prune(days: 1, now: now.addingTimeInterval(86400))
    try check(try store.rows(search: "").isEmpty, "缩短期限立即清理")
    for n in 0..<105 { try store.insert(Clip(kind: .text, label: "第 \(n) 条")) }
    let page = try store.rows(search: "")
    try check(page.count == 100 && (try store.rows(search: "", before: page.last!.id)).count == 5, "分页不重叠")
    try store.clear()
    try check(try store.rows(search: "").isEmpty && FileManager.default.fileExists(atPath: nextFile.path), "清空历史保留文件")

    let suite = "MumuDeskTests." + UUID().uuidString
    let prefs = UserDefaults(suiteName: suite)!
    defer { prefs.removePersistentDomain(forName: suite) }
    var actual = false
    var refused = false
    let control = PowerControl(read: { actual }, write: {
        if refused { throw PowerAuthorizationError.required }
        actual = $0
    })
    let session = SleepSession(control: control, prefs: prefs)
    try session.toggle()
    try check(actual, "开启合盖保持")
    try SleepSession(control: control, prefs: prefs).restore()
    try check(!actual, "重新启动恢复原值")
    actual = true
    try session.toggle()
    try check(!actual, "关闭已有保持")
    try session.restore()
    try check(actual, "恢复最初开启状态")
    refused = true
    do { try session.toggle() } catch { /* Expected denial. */ }
    try check(actual, "权限拒绝不改变状态")
    try session.restore()
    var prompts = 0
    do {
        try session.toggle {
            prompts += 1
            throw PowerAuthorizationError.cancelled
        }
        throw DeskError.message("预期取消授权")
    } catch PowerAuthorizationError.cancelled {}
    try check(actual && prompts == 1, "取消一次性授权时保留原值")
    try session.toggle { prompts += 1; refused = false }
    try check(!actual && prompts == 2, "授权后完成同一次点击")
    try session.toggle { prompts += 1 }
    try check(actual && prompts == 2, "已授权账户直接切换")
    refused = true
    try session.toggle { actual = false; refused = false }
    try session.restore()
    try check(!actual, "等待系统授权期间尊重外部切换")
    print("PASS 合盖会话原值、拒绝和中断恢复；本机 pmset 只读状态 \(try PowerControl.system.read())")

    let binding = Shortcut(key: 23, modifiers: controlKey | optionKey | cmdKey | shiftKey)
    let first = HotKey()
    try first.set(binding)
    let second = HotKey()
    var conflict = false
    do { try second.set(binding) } catch { conflict = true }
    try check(conflict && second.current == nil && first.current == binding, "快捷键冲突")
    print("PASS 剪贴板、图片、文件、保留期、重启、搜索、分页、快捷键冲突")
}

func benchmark(in dir: URL, board: NSPasteboard) throws {
    let clipboard = Clipboard(board: board)
    clipboard.record(true)
    let library = try Library(directory: dir)
    let clip = try Clip(kind: .image, label: "图片 · PNG", format: "public.png", bytes: bitmap())
    library.perform { store in
        for _ in 0..<20 { try store.insert(clip) }
    }
    library.drain()
    func sample(_ stage: String) {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        if result == KERN_SUCCESS { print("\(stage) \(String(format: "%.1f", Double(info.phys_footprint) / 1048576)) MiB footprint") }
    }
    settle(1)
    sample("打开前")
    let panel = HistoryPanel(library: library, clipboard: clipboard)
    panel.show(target: nil)
    settle(1.2)
    guard let root = panel.window.contentView else { throw DeskError.message("面板未创建") }
    func table(_ view: NSView) -> NSTableView? {
        if let table = view as? NSTableView { return table }
        return view.subviews.compactMap(table).first
    }
    guard let rows = table(root), rows.numberOfRows == 20, rows.visibleRect.height > 60 else {
        throw DeskError.message("历史表格未正常布局")
    }
    rows.scrollRowToVisible(19)
    settle(1)
    sample("浏览图片")
    rows.selectRowIndexes(IndexSet(integer: 19), byExtendingSelection: false)
    guard let choose = rows.doubleAction else { throw DeskError.message("历史面板缺少粘贴操作") }
    NSApp.sendAction(choose, to: rows.target, from: rows)
    settle(1)
    try check(!panel.window.isVisible && board.data(forType: .png) == clip.bytes, "从历史面板选取图片回贴")
    sample("选取图片并关闭面板")
    clipboard.record(false)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.finishLaunching()
let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let board = NSPasteboard.withUniqueName()
do {
    try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: temp); board.releaseGlobally() }
    try test(in: temp, board: board)
    if CommandLine.arguments.contains("--pixpin") { try testPixPin(in: temp, board: board) }
    if CommandLine.arguments.contains("--benchmark") {
        try benchmark(in: temp.appendingPathComponent("bench"), board: board)
    }
} catch {
    fputs("\(error.localizedDescription)\n", stderr)
    exit(1)
}
