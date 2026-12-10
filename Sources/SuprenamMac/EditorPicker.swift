import AppKit

@MainActor
final class SuprenamWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) {
        performClose(sender)
    }
}

@MainActor
final class EditorPicker: NSWindowController, NSWindowDelegate {
    private let editors: [ExternalEditor]
    private let choices = NSPopUpButton(frame: .zero, pullsDown: false)

    init(editors: [ExternalEditor], current: String?) {
        self.editors = editors
        let window = SuprenamWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 100),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init(window: window)
        window.title = "Select Editor"
        window.collectionBehavior.insert(.moveToActiveSpace)
        window.isReleasedWhenClosed = false
        window.delegate = self

        choices.bezelStyle = .push
        choices.addItems(withTitles: editors.map(\.name))
        choices.selectItem(at: editors.firstIndex(where: { $0.id == current }) ?? 0)
        choices.setAccessibilityLabel("Text Editor")

        let select = NSButton(title: "Select", target: self, action: #selector(confirm))
        select.keyEquivalent = "\r"
        window.defaultButtonCell = select.cell as? NSButtonCell
        window.initialFirstResponder = choices

        let divider = NSBox()
        divider.boxType = .separator
        guard let content = window.contentView else { return }
        for view in [choices, divider, select] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            choices.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            choices.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            choices.centerYAnchor.constraint(equalTo: content.topAnchor, constant: 28),
            divider.topAnchor.constraint(equalTo: content.topAnchor, constant: 57),
            divider.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            divider.heightAnchor.constraint(equalToConstant: 1),
            select.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            select.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -10),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func run(above parent: NSWindow?) -> ExternalEditor? {
        guard let window else { return nil }
        if let parent {
            let frame = window.frame
            window.setFrameOrigin(NSPoint(x: parent.frame.midX - frame.width / 2, y: parent.frame.midY - frame.height / 2))
        } else {
            window.center()
        }
        window.orderFrontRegardless()
        NSApp.activate()
        let response = NSApp.runModal(for: window)
        window.close()

        guard response == .OK, editors.indices.contains(choices.indexOfSelectedItem) else { return nil }
        return editors[choices.indexOfSelectedItem]
    }

    @objc private func confirm() {
        NSApp.stopModal(withCode: .OK)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // Leave the actual close to run(above:) after the modal loop returns.
        NSApp.stopModal(withCode: .cancel)
        return false
    }
}
