import AppKit

@MainActor final class DictionaryWindow: NSObject, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    private let store: DictionaryStore
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 590, height: 345),
                                  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    private let table = NSTableView()
    private let status = NSTextField(labelWithString: "")
    private lazy var add = NSButton(title: "＋", target: self, action: #selector(addRow))
    private lazy var remove = NSButton(title: "−", target: self, action: #selector(removeRow))
    private lazy var save = NSButton(title: "保存", target: self, action: #selector(saveRows))
    private var rows: [DictionaryEntry] = []
    private var savedRows: [DictionaryEntry] = []
    private var canEdit = false

    init(store: DictionaryStore = DictionaryStore()) {
        self.store = store
        super.init()
        window.title = "ユーザー辞書"
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 480, height: 275)

        table.dataSource = self
        table.delegate = self
        table.usesAlternatingRowBackgroundColors = true
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.rowHeight = 26
        for (key, title) in [("source", "聞き取られた言葉"), ("replacement", "直したい表記")] {
            let column = NSTableColumn(identifier: .init(key))
            column.title = title
            column.width = 270
            table.addTableColumn(column)
        }
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.borderType = .bezelBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true

        add.setAccessibilityLabel("登録行を追加")
        remove.setAccessibilityLabel("選択した行を削除")
        save.keyEquivalent = "s"
        save.keyEquivalentModifierMask = .command
        let hint = NSTextField(labelWithString: "セルを編集して保存すると、次の文字起こしから反映されます。")
        hint.textColor = .secondaryLabelColor
        status.textColor = .secondaryLabelColor
        let buttons = NSStackView(views: [add, remove, save, status])
        buttons.spacing = 8
        let root = NSStackView(views: [hint, scroll, buttons])
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 10
        root.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        window.contentView = root
        NSLayoutConstraint.activate([
            scroll.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -28),
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 130),
        ])
        window.center()
    }

    func show(source: String? = nil) {
        if !window.isVisible { reload() }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        if let source, canEdit {
            let seed = source.split(whereSeparator: \.isNewline).joined(separator: " ")
            if let index = rows.firstIndex(where: { $0.normalized.source == seed.trimmingCharacters(in: .whitespaces) }) {
                edit(row: index, column: 1)
            } else {
                insertRow(source: seed)
            }
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard let column else { return nil }
        let value = column.identifier.rawValue == "source" ? rows[row].source : rows[row].replacement
        let field = NSTextField(string: value)
        field.identifier = column.identifier
        field.setAccessibilityLabel(column.title)
        field.isEditable = canEdit
        field.isBordered = false
        field.drawsBackground = false
        field.usesSingleLineMode = true
        field.delegate = self
        return field
    }

    func tableViewSelectionDidChange(_ notification: Notification) { updateButtons() }

    func controlTextDidBeginEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        let row = table.row(for: field)
        if rows.indices.contains(row), table.selectedRow != row {
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        let row = table.row(for: field)
        guard rows.indices.contains(row) else { return }
        let value = field.currentEditor()?.string ?? field.stringValue
        if field.identifier?.rawValue == "source" { rows[row].source = value }
        else { rows[row].replacement = value }
        status.stringValue = ""
        updateButtons()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        window.makeFirstResponder(nil)
        guard rows != savedRows else { return true }
        let alert = NSAlert()
        alert.messageText = "辞書の変更を破棄しますか？"
        alert.addButton(withTitle: "編集を続ける")
        alert.addButton(withTitle: "破棄").hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn
    }

    private func reload() {
        do {
            rows = try store.load()
            canEdit = true
            status.stringValue = ""
        } catch {
            rows = []
            canEdit = false
            status.stringValue = "辞書を読み込めませんでした。"
        }
        savedRows = rows
        table.reloadData()
        updateButtons()
    }

    private func updateButtons() {
        add.isEnabled = canEdit
        remove.isEnabled = canEdit && rows.indices.contains(table.selectedRow)
        save.isEnabled = canEdit && rows != savedRows
    }

    private func edit(row: Int, column: Int) {
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        table.scrollRowToVisible(row)
        if let field = table.view(atColumn: column, row: row, makeIfNecessary: true) {
            window.makeFirstResponder(field)
        }
    }

    @objc private func addRow() { insertRow(source: "") }

    private func insertRow(source: String) {
        window.makeFirstResponder(nil)
        rows.append(DictionaryEntry(source: source, replacement: ""))
        table.reloadData()
        edit(row: rows.count - 1, column: source.isEmpty ? 0 : 1)
        status.stringValue = ""
        updateButtons()
    }

    @objc private func removeRow() {
        let row = table.selectedRow
        guard rows.indices.contains(row) else { return }
        window.makeFirstResponder(nil)
        table.deselectAll(nil)
        rows.remove(at: row)
        table.reloadData()
        status.stringValue = ""
        updateButtons()
    }

    @objc private func saveRows() {
        window.makeFirstResponder(nil)
        do {
            try store.save(rows)
            rows = rows.map(\.normalized)
            savedRows = rows
            table.reloadData()
            status.stringValue = "保存しました。"
            updateButtons()
        } catch let error as DictionaryStore.InvalidEntry {
            status.stringValue = error.localizedDescription
        } catch {
            status.stringValue = "辞書を保存できませんでした。"
        }
    }
}
