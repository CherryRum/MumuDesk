import AppKit
import ApplicationServices

private final class ClipTable: NSTableView {
    var choose: () -> Void = {}
    override func keyDown(with event: NSEvent) {
        if [36, 76].contains(event.keyCode) { choose() }
        else { super.keyDown(with: event) }
    }
}

final class HistoryPanel: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate, NSWindowDelegate {
    let window: NSPanel
    private let library: Library
    private let clipboard: Clipboard
    private let table = ClipTable()
    private let search = NSSearchField()
    private let footer = NSTextField(labelWithString: "")
    private let more = NSButton(title: "更多记录", target: nil, action: nil)
    private let thumbnails = NSCache<NSNumber, NSImage>()
    private var loading = Set<Int64>()
    private var rows: [HistoryRow] = []
    private var generation = 0
    private var target: NSRunningApplication?
    private let dateFormat = DateFormatter()

    init(library: Library, clipboard: Clipboard) {
        self.library = library
        self.clipboard = clipboard
        window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 530, height: 380),
                         styleMask: [.titled, .closable, .resizable, .utilityWindow], backing: .buffered, defer: false)
        super.init()
        window.title = "剪贴板历史"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 415, height: 230)
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.delegate = self
        window.center()
        dateFormat.dateFormat = "MM-dd HH:mm"
        thumbnails.countLimit = 60
        search.placeholderString = "搜索文字、图片或文件名"
        search.delegate = self
        search.setAccessibilityLabel("搜索历史")
        let col = NSTableColumn(identifier: .init("clip"))
        table.addTableColumn(col)
        table.headerView = nil
        table.rowHeight = 43
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(choose)
        table.choose = { [weak self] in self?.choose() }
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        footer.font = .systemFont(ofSize: 11)
        footer.textColor = .secondaryLabelColor
        let remove = NSButton(title: "删除选中", target: self, action: #selector(removeSelected))
        more.target = self
        more.action = #selector(loadMore)
        let bottom = NSStackView(views: [footer, NSView(), more, remove])
        bottom.orientation = .horizontal
        let stack = NSStackView(views: [search, scroll, bottom])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        let content = window.contentView!
        content.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12),
            search.widthAnchor.constraint(equalTo: stack.widthAnchor),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
            bottom.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
    }

    func show(target: NSRunningApplication?) {
        self.target = target
        search.stringValue = ""
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(search)
        reload()
    }

    func reload() {
        guard window.isVisible else { return }
        generation += 1
        let version = generation
        let query = search.stringValue
        let selectedID = selected()?.id
        library.perform({ try $0.rows(search: query) }) { [weak self] result in
            guard let self, self.generation == version else { return }
            self.rows = result
            self.table.reloadData()
            self.select(result.firstIndex { $0.id == selectedID } ?? 0)
            self.updateFooter(count: result.count)
        }
    }

    @objc private func loadMore() {
        guard let last = rows.last else { return }
        let query = search.stringValue
        let version = generation
        more.isEnabled = false
        library.perform({ try $0.rows(search: query, before: last.id) }) { [weak self] result in
            guard let self, self.generation == version else { return }
            self.rows += result
            self.table.reloadData()
            self.updateFooter(count: result.count)
        }
    }

    private func updateFooter(count: Int) {
        more.isEnabled = count == 100
        footer.stringValue = rows.isEmpty ? "没有匹配的记录" :
            (AXIsProcessTrusted() ? "回车或双击粘贴" : "回车复制，回原应用按 ⌘V")
    }

    private func selected() -> HistoryRow? {
        rows.indices.contains(table.selectedRow) ? rows[table.selectedRow] : nil
    }

    private func select(_ index: Int) {
        guard rows.indices.contains(index) else { return }
        table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        table.scrollRowToVisible(index)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let entry = rows[row]
        let id = NSNumber(value: entry.id)
        let symbol: String
        switch entry.kind {
        case .image: symbol = "photo"
        case .text: symbol = "text.alignleft"
        case .files: symbol = "folder"
        }
        let img = NSImageView()
        img.imageScaling = .scaleProportionallyUpOrDown
        let placeholder = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        img.image = thumbnails.object(forKey: id) ?? placeholder
        img.widthAnchor.constraint(equalToConstant: 42).isActive = true
        img.heightAnchor.constraint(equalToConstant: 36).isActive = true
        if entry.kind == .image, thumbnails.object(forKey: id) == nil, loading.insert(entry.id).inserted {
            library.perform({ store -> CGImage? in
                guard let clip = try store.get(entry.id) else { return nil }
                return Clipboard.thumbnail(clip)
            }) { [weak self, weak img] cg in
                guard let self else { return }
                self.loading.remove(entry.id)
                guard self.window.isVisible, let cg else { return }
                let preview = NSImage(cgImage: cg, size: .zero)
                self.thumbnails.setObject(preview, forKey: id)
                img?.image = preview
                // A row may have been re-created while its thumbnail was decoding.
                if img == nil, let index = self.rows.firstIndex(where: { $0.id == entry.id }) {
                    self.table.reloadData(forRowIndexes: IndexSet(integer: index), columnIndexes: IndexSet(integer: 0))
                }
            }
        }
        let label = NSTextField(labelWithString: entry.title.replacingOccurrences(of: "\n", with: " "))
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let date = NSTextField(labelWithString: dateFormat.string(from: entry.date))
        date.font = .monospacedDigitSystemFont(ofSize: 10, weight: .regular)
        date.textColor = .secondaryLabelColor
        return NSStackView(views: [img, label, NSView(), date])
    }

    func controlTextDidChange(_ obj: Notification) { reload() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if textView.hasMarkedText() { return false }
        switch selector {
        case #selector(NSResponder.moveDown(_:)): select(min(rows.count - 1, table.selectedRow + 1))
        case #selector(NSResponder.moveUp(_:)): select(max(0, table.selectedRow - 1))
        case #selector(NSResponder.insertNewline(_:)): choose()
        case #selector(NSResponder.cancelOperation(_:)): window.close()
        default: return false
        }
        return true
    }

    @objc private func removeSelected() {
        guard let id = selected()?.id else { return }
        library.perform({ try $0.remove(id) }) { [weak self] in self?.reload() }
    }

    @objc private func choose() {
        guard let id = selected()?.id else { return }
        let destination = target
        let version = generation
        library.perform({ try $0.get(id) }) { [weak self] clip in
            guard let self, self.window.isVisible, self.generation == version, let clip else { return }
            do { try self.clipboard.restore(clip) }
            catch { self.footer.stringValue = error.localizedDescription; return }
            self.window.close()
            guard let dest = destination, !dest.isTerminated else { return }
            if #available(macOS 14, *) {
                NSApp.yieldActivation(to: dest)
                dest.activate()
            } else {
                dest.activate(options: [.activateIgnoringOtherApps])
            }
            guard AXIsProcessTrusted() else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                guard NSWorkspace.shared.frontmostApplication?.processIdentifier == dest.processIdentifier else { return }
                for down in [true, false] {
                    let event = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: down)
                    event?.flags = .maskCommand
                    event?.postToPid(dest.processIdentifier)
                }
            }
        }
    }

    func windowWillClose(_ note: Notification) {
        generation += 1
        rows.removeAll()
        table.reloadData()
        thumbnails.removeAllObjects()
    }
}
