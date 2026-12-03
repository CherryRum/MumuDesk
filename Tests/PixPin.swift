import AppKit

// Explicit opt-in smoke test using an installed PixPin and a solid test window.
// Capture only the tiny rectangle inside that window. Leave the general pasteboard alone.
func testPixPin(in dir: URL, board: NSPasteboard) throws {
    let url = dir.appendingPathComponent("pixpin.png")
    guard let primary = NSScreen.screens.first else { throw DeskError.message("没有可用屏幕") }
    let window = NSWindow(contentRect: NSRect(x: 80, y: primary.frame.maxY - 220, width: 180, height: 140),
                          styleMask: [.borderless], backing: .buffered, defer: false)
    window.backgroundColor = NSColor(srgbRed: 0.12, green: 0.84, blue: 0.24, alpha: 1)
    window.level = .screenSaver
    window.isReleasedWhenClosed = false
    window.hasShadow = false
    window.orderFrontRegardless()
    defer { window.close() }
    settle(0.6)
    guard window.isVisible, window.occlusionState.contains(.visible) else { throw DeskError.message("测试色块不可见") }
    // A secondary invocation of some PixPin versions stays alive instead of forwarding.
    let existing = NSRunningApplication.runningApplications(withBundleIdentifier:
        Bundle(url: URL(fileURLWithPath: "/Applications/PixPin.app"))?.bundleIdentifier ?? "")
    guard !existing.isEmpty else { throw DeskError.message("请先启动 PixPin，再运行可选的集成测试。") }
    let path = String(decoding: try JSONEncoder().encode(url.path), as: UTF8.self)
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/Applications/PixPin.app/Contents/MacOS/PixPin")
    process.arguments = ["-r", "pixpin.directScreenShotAndSaveTo(pixpin.genRect(120,120,64,48),\(path));"]
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    defer { if process.isRunning { process.terminate() } }
    let timeout = Date().addingTimeInterval(6)
    var png: Data?
    while Date() < timeout {
        if let data = try? Data(contentsOf: url), NSBitmapImageRep(data: data) != nil {
            png = data
            break
        }
        settle(0.1)
    }
    guard let png else {
        throw DeskError.message("PixPin 命令行未生成图片。可用交互截图检查当前版本和授权。")
    }
    guard let rep = NSBitmapImageRep(data: png),
          let color = rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2)?.usingColorSpace(.sRGB),
          color.greenComponent - color.redComponent > 0.4 else {
        throw DeskError.message("PixPin 未返回测试色块；请检查其脚本功能和屏幕录制授权。")
    }
    let clipboard = Clipboard(board: board)
    let library = try HistoryStore(directory: dir.appendingPathComponent("pixpin-history"))
    var result: Clip?
    clipboard.onCopy = { result = $0 }
    let item = NSPasteboardItem()
    item.setData(png, forType: .png)
    board.clearContents()
    board.writeObjects([item])
    clipboard.poll()
    guard let capture = result else { throw DeskError.message("未收到 PixPin 图片") }
    try library.insert(capture)
    guard let id = try library.rows(search: "").first?.id, let clip = try library.get(id) else {
        throw DeskError.message("无法找回 PixPin 图片")
    }
    try clipboard.restore(clip)
    try check(board.data(forType: .png) == png, "PixPin PNG 回贴")
    print("PASS PixPin 实际截取测试色块 → 独立剪贴板 → SQLite 历史 → PNG 回贴")
}
