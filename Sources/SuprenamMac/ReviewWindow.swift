import AppKit
import RenameCore

enum ReviewMode: Sendable {
    case rename(RenamePreview)
    case undo(RenameHistory)
}

@MainActor
final class ReviewWindow: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private let mode: ReviewMode
    private let session: RenameSession
    private let onSelectEditor: () -> Void
    private let onClose: () -> Void
    private let isUndo: Bool
    private let changes: [(source: String, target: String)]
    private let showsLocations: Bool
    private var busy = false
    private lazy var applyButton = NSButton(title: isUndo ? "Undo Rename" : "Rename", target: self, action: #selector(apply))
    private lazy var editorButton = NSButton(title: "Select Editor…", target: self, action: #selector(selectEditor))

    init(mode: ReviewMode, session: RenameSession, onSelectEditor: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.mode = mode
        self.session = session
        self.onSelectEditor = onSelectEditor
        self.onClose = onClose
        switch mode {
        case .rename(let preview):
            isUndo = false
            changes = preview.changes.map { ($0.source, $0.target) }
        case .undo(let history):
            isUndo = true
            changes = history.changes.map { ($0.target, $0.source) }
        }
        let sourceFolders = Set(changes.map { ($0.source as NSString).deletingLastPathComponent })
        let targetFolders = Set(changes.map { ($0.target as NSString).deletingLastPathComponent })
        showsLocations = sourceFolders != targetFolders || sourceFolders.count > 1

        let height = max(240, 66 + 20 * min(changes.count, 18))
        let window = SuprenamWindow(contentRect: NSRect(x: 0, y: 0, width: 740, height: CGFloat(height)),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        super.init(window: window)
        window.title = isUndo ? "Undo Last Batch" : "Review Renames"
        window.contentMinSize = NSSize(width: 440, height: 200)
        window.collectionBehavior.insert(.moveToActiveSpace)
        if !isUndo { window.collectionBehavior.insert(.fullScreenAuxiliary) }
        window.isReleasedWhenClosed = false
        window.delegate = self
        configure(window)
        window.center()
    }

    required init?(coder: NSCoder) { nil }

    func present() {
        guard let window else { return }
        // Keep the preview above the editor while macOS handles the activation request.
        if !isUndo && !NSApp.isActive { window.level = .floating }
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        NSApp.activate()
        restoreNormalLevelIfFocused()
    }

    func restoreNormalLevelIfFocused() {
        guard let window, window.level == .floating, window.isKeyWindow, NSApp.isActive else { return }
        window.level = .normal
    }

    private func configure(_ window: NSWindow) {
        guard let content = window.contentView else { return }
        let scroll = makeTable()
        let divider = NSBox()
        divider.boxType = .separator
        let count = changes.count
        let status = NSTextField(labelWithString: count == 1 ? "1 item" : "\(count) items")
        status.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        status.textColor = .secondaryLabelColor
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow - 1, for: .horizontal)
        applyButton.keyEquivalent = "\r"
        window.defaultButtonCell = applyButton.cell as? NSButtonCell
        let actions = isUndo ? [editorButton, applyButton] : [applyButton]
        let footer = NSStackView(views: [status, spacer] + actions)
        footer.alignment = .centerY
        footer.spacing = 8

        for view in [scroll, divider, footer] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: content.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: divider.topAnchor),
            divider.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            divider.heightAnchor.constraint(equalToConstant: 1),
            divider.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -10),
            footer.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            footer.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            footer.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -10),
        ])
    }

    private func makeTable() -> NSScrollView {
        let table = NSTableView()
        table.delegate = self
        table.dataSource = self
        table.headerView = NSTableHeaderView()
        table.autoresizingMask = [.width]
        table.style = .fullWidth
        table.usesAlternatingRowBackgroundColors = true
        table.allowsColumnReordering = false
        table.allowsColumnResizing = true
        table.allowsMultipleSelection = true
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.rowHeight = 20
        for (id, label) in [("source", isUndo ? "Current Name" : "Original Name"),
                            ("target", isUndo ? "Restored Name" : "New Name")] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            column.title = label
            column.width = 370
            column.minWidth = 140
            table.addTableColumn(column)
        }

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        return scroll
    }

    func numberOfRows(in tableView: NSTableView) -> Int { changes.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row index: Int) -> NSView? {
        let change = changes[index]
        let path = (column?.identifier.rawValue == "source" ? change.source : change.target) as NSString
        let cell = NSTableCellView()
        let name = NSTextField(labelWithString: path.lastPathComponent)
        name.lineBreakMode = .byTruncatingMiddle
        if showsLocations {
            let location = (path.deletingLastPathComponent as NSString).abbreviatingWithTildeInPath
            let text = NSMutableAttributedString(string: path.lastPathComponent)
            text.append(NSAttributedString(string: "   —   \(location)", attributes: [.foregroundColor: NSColor.secondaryLabelColor]))
            name.attributedStringValue = text
        }
        name.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(name)
        cell.textField = name
        cell.toolTip = path as String
        NSLayoutConstraint.activate([
            name.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8),
            name.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -8),
            name.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    @objc private func apply() {
        guard !busy, let window else { return }
        setBusy(true)
        let session = session
        let mode = mode
        Task {
            let result = await Task.detached {
                Result {
                    switch mode {
                    case .rename(let preview): try session.apply(preview)
                    case .undo(let history): try session.undo(history)
                    }
                }
            }.value
            switch result {
            case .success(let count):
                if isUndo {
                    let alert = NSAlert()
                    alert.messageText = "Names Restored"
                    alert.informativeText = count == 1 ? "1 item restored." : "\(count) items restored."
                    alert.addButton(withTitle: "OK")
                    await alert.beginSheetModal(for: window)
                }
                busy = false
                close()
            case .failure(let error):
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = isUndo ? "Undo Failed" : "Rename Failed"
                alert.informativeText = error.localizedDescription
                alert.addButton(withTitle: "OK")
                await alert.beginSheetModal(for: window)
                setBusy(false)
            }
        }
    }

    private func setBusy(_ busy: Bool) {
        self.busy = busy
        applyButton.isEnabled = !busy
        if isUndo { editorButton.isEnabled = !busy }
    }

    @objc private func selectEditor() { onSelectEditor() }

    func closeUnconfirmedUndo() {
        if isUndo && !busy { close() }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { !busy }
    func windowDidBecomeKey(_ notification: Notification) { restoreNormalLevelIfFocused() }
    func windowWillClose(_ notification: Notification) { DispatchQueue.main.async { self.onClose() } }
}
