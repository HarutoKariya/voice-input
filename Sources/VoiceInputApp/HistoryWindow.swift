import AppKit

@MainActor final class HistoryWindow: NSObject, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private let app: AppCoordinator
    private let registerInDictionary: (String) -> Void
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 750, height: 510),
                                  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    private let search = NSSearchField()
    private let table = NSTableView()
    private let detail = NSTextView()
    private let status = NSTextField(labelWithString: "")
    private lazy var copy = NSButton(title: "コピー", target: self, action: #selector(copySelected))
    private lazy var register = NSButton(title: "辞書に登録…", target: self, action: #selector(registerSelected))
    private lazy var delete = NSButton(title: "選択した履歴を削除", target: self, action: #selector(deleteSelected))
    private lazy var clear = NSButton(title: "すべて削除…", target: self, action: #selector(clearAll))
    private var allEntries: [HistoryEntry] = []
    private var rows: [HistoryEntry] = []

    init(app: AppCoordinator, registerInDictionary: @escaping (String) -> Void) {
        self.app = app
        self.registerInDictionary = registerInDictionary
        super.init()
        window.title = "文字起こし履歴"
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 520, height: 385)
        search.placeholderString = "テキストまたはアプリ名で検索"
        search.delegate = self
        table.delegate = self
        table.dataSource = self
        table.usesAlternatingRowBackgroundColors = true
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        for (id, title, width) in [("date", "日時", 149.0), ("app", "入力先アプリ", 135.0), ("text", "テキスト", 390.0)] {
            let column = NSTableColumn(identifier: .init(id))
            column.title = title
            column.width = width
            table.addTableColumn(column)
        }
        detail.isEditable = false
        detail.font = .systemFont(ofSize: 14)
        detail.isRichText = false
        detail.isVerticallyResizable = true
        detail.autoresizingMask = [.width]
        detail.textContainer?.widthTracksTextView = true
        detail.textContainerInset = NSSize(width: 7, height: 7)

        let toolbar = NSStackView(views: [copy, register, delete, clear, status])
        toolbar.spacing = 8
        let root = NSStackView(views: [search, scroll(table), scroll(detail), toolbar])
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 10
        root.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        window.contentView = root
        let tableScroll = root.arrangedSubviews[1]
        let detailScroll = root.arrangedSubviews[2]
        NSLayoutConstraint.activate([
            search.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -28),
            tableScroll.widthAnchor.constraint(equalTo: search.widthAnchor),
            tableScroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 160),
            detailScroll.widthAnchor.constraint(equalTo: search.widthAnchor),
            detailScroll.heightAnchor.constraint(equalToConstant: 112),
        ])
        app.historyChanged = { [weak self] in self?.refreshIfOpen() }
        window.center()
    }

    func show() {
        reload()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeFirstResponder(search)
    }

    func refreshIfOpen() {
        if window.isVisible { reload() }
    }

    func windowWillClose(_ notification: Notification) {
        allEntries = []
        rows = []
        search.stringValue = ""
        refreshRows()
    }

    func controlTextDidChange(_ notification: Notification) { refreshRows() }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let entry = rows[row]
        let value: String
        switch column?.identifier.rawValue {
        case "date": value = entry.date.formatted(date: .abbreviated, time: .shortened)
        case "app": value = entry.appName ?? "—"
        default: value = entry.text.split(whereSeparator: \.isNewline).joined(separator: " ")
        }
        let label = NSTextField(labelWithString: value)
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        return label
    }

    func tableViewSelectionDidChange(_ notification: Notification) { updateSelection() }

    private var selection: HistoryEntry? {
        rows.indices.contains(table.selectedRow) ? rows[table.selectedRow] : nil
    }

    private func scroll(_ view: NSView) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.documentView = view
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.autohidesScrollers = true
        return scroll
    }

    private func reload() {
        do {
            allEntries = try app.history.entries(retention: app.settings.historyRetention)
            refreshRows()
        } catch {
            allEntries = []
            refreshRows()
            clear.isEnabled = true
            status.stringValue = "履歴を読み込めませんでした"
        }
    }

    private func refreshRows() {
        let selectedID = selection?.id
        rows = HistoryStore.search(search.stringValue, in: allEntries)
        table.deselectAll(nil)
        table.reloadData()
        if let index = rows.firstIndex(where: { $0.id == selectedID }) {
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        }
        clear.isEnabled = !allEntries.isEmpty
        status.stringValue = "\(rows.count) 件"
        updateSelection()
    }

    private func updateSelection() {
        let entry = selection
        detail.string = entry?.text ?? ""
        copy.isEnabled = entry != nil
        register.isEnabled = entry != nil
        delete.isEnabled = entry != nil
    }

    @objc private func copySelected() {
        if let selection { app.copy(selection.text) }
    }

    @objc private func registerSelected() {
        guard let selection else { return }
        let range = Range(detail.selectedRange(), in: selection.text)
        let word = range.flatMap { $0.isEmpty ? nil : String(selection.text[$0]) } ?? selection.text
        registerInDictionary(word)
    }

    @objc private func deleteSelected() {
        guard let selection else { return }
        do {
            try app.deleteHistory(id: selection.id)
            reload()
        } catch {
            status.stringValue = "履歴を削除できませんでした"
        }
    }

    @objc private func clearAll() {
        let alert = NSAlert()
        alert.messageText = "文字起こし履歴をすべて削除しますか？"
        alert.informativeText = "削除した履歴は元に戻せません。"
        alert.addButton(withTitle: "すべて削除").hasDestructiveAction = true
        alert.addButton(withTitle: "キャンセル").keyEquivalent = "\u{1b}"
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn, let self else { return }
            do {
                try self.app.clearHistory()
                self.reload()
            } catch {
                self.status.stringValue = "履歴を削除できませんでした"
            }
        }
    }
}
