import AppKit
import RenameCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private enum LaunchResult: Sendable {
        case review(ReviewMode)
        case noChanges
        case selectEditor
    }

    private let session = RenameSession(directory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Suprenam Mac", isDirectory: true))
    private let editorPreference = "preferredEditor"
    private var ready = false
    private var wantsUndo = false
    private var opening = false
    private var editingIn: String?
    private var pending: [[URL]] = []
    private var panel: ReviewWindow?

    // Grouping delay for open events. This is to avoid opening multiple windows when the user drags multiple files at once.
    private var openDebounceTimer: Timer?
    private let openDebounceDelay: TimeInterval = 0.25  // Increase this if the app is too eager to open multiple windows when dragging files.

    func applicationDidFinishLaunching(_ notification: Notification) {
        ready = true
        if pending.isEmpty {
            wantsUndo = true
            next()
        } else {
            // More open events from the same drop may still arrive.
            scheduleFlush()
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard NSApp.modalWindow == nil else { return }
        panel?.window?.makeKeyAndOrderFront(nil)
        panel?.restoreNormalLevelIfFocused()
    }

    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        guard !filenames.isEmpty else { sender.reply(toOpenOrPrint: .failure); return }
        wantsUndo = false

        let urls = filenames.map { URL(fileURLWithPath: $0).standardizedFileURL }
        pending.append(urls)

        sender.reply(toOpenOrPrint: .success)

        // Events arriving close together are grouped.
        scheduleFlush()
    }

    private func scheduleFlush() {
        openDebounceTimer?.invalidate()
        openDebounceTimer = Timer.scheduledTimer(withTimeInterval: openDebounceDelay, repeats: false) { [weak self] _ in
            // Run synchronously: hopping through a Task would let another event slip in between.
            MainActor.assumeIsolated {
                self?.flushPendingAndProceed()
            }
        }
    }

    private func flushPendingAndProceed() {
        openDebounceTimer = nil
        guard !pending.isEmpty else { return }

        // Merge all accumulated batches and remove duplicates.
        var seen = Set<URL>()
        let merged = pending.flatMap { $0 }.filter { seen.insert($0).inserted }
        pending = [merged]

        if !opening { panel?.closeUnconfirmedUndo() }
        next()
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        pending.isEmpty && panel == nil && !opening
    }

    func applicationOpenUntitledFile(_ sender: NSApplication) -> Bool {
        guard applicationShouldOpenUntitledFile(sender) else { return false }
        wantsUndo = true
        next()
        return true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if let modal = sender.modalWindow {
            modal.orderFrontRegardless()
            modal.makeKeyAndOrderFront(nil)
        } else if let panel {
            panel.present()
        } else if let editingIn {
            notice("Rename in Progress", "Finish editing the names in \(editingIn) to review the proposed changes.")
        } else {
            _ = applicationOpenUntitledFile(sender)
        }
        return false
    }

    private func next() {
        guard ready, panel == nil, !opening, openDebounceTimer == nil,
              wantsUndo || !pending.isEmpty else { return }

        let session = session
        if !pending.isEmpty {
            guard let editor = selectedEditor ?? chooseEditor() else {
                NSApp.terminate(nil)
                return
            }
            wantsUndo = false
            let urls = pending.removeFirst()
            editingIn = editor.name
            open {
                let items = try RenameSession.selection(urls)
                let requests = try editor.edit(EditableNames(items: items))
                guard let preview = try session.previewRename(requests, selected: items) else { return .noChanges }
                return .review(.rename(preview))
            }
        } else {
            wantsUndo = false
            open {
                guard let history = try session.history(), !history.changes.isEmpty else { return .selectEditor }
                return .review(.undo(history))
            }
        }
    }

    private var selectedEditor: ExternalEditor? {
        guard let saved = UserDefaults.standard.string(forKey: editorPreference) else { return nil }
        return ExternalEditor.installed().first { $0.id == saved }
    }

    @discardableResult
    private func chooseEditor() -> ExternalEditor? {
        opening = true
        defer {
            opening = false
            if !pending.isEmpty { panel?.closeUnconfirmedUndo() }
        }
        let current = UserDefaults.standard.string(forKey: editorPreference)
        guard let editor = ExternalEditor.choose(current: current, parent: panel?.window) else { return nil }
        UserDefaults.standard.set(editor.id, forKey: editorPreference)
        return editor
    }

    private func open(loading: @escaping @Sendable () throws -> LaunchResult) {
        opening = true
        Task {
            let result = await Task.detached { Result { try loading() } }.value
            opening = false
            editingIn = nil
            switch result {
            case .success(.review(let mode)):
                if !pending.isEmpty, case .undo = mode {
                    next()
                    return
                }
                let window = ReviewWindow(mode: mode, session: session,
                    onSelectEditor: { [weak self] in _ = self?.chooseEditor() },
                    onClose: { [weak self] in self?.finished() })
                panel = window
                window.present()
                if case .rename = mode { activateRenameReview() }
            case .success(.selectEditor):
                if pending.isEmpty { chooseEditor() }
                finished()
            case .success(.noChanges):
                if pending.isEmpty { notice("No Changes", "No items to rename.") }
                finished()
            case .failure(let error):
                notice("Rename Failed", error.localizedDescription)
                finished()
            }
        }
    }

    private func activateRenameReview() {
        let bundleURL = Bundle.main.bundleURL
        guard bundleURL.pathExtension == "app" else { return }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.addsToRecentItems = false
        configuration.allowsRunningApplicationSubstitution = false
        configuration.promptsUserIfNeeded = false
        NSWorkspace.shared.openApplication(at: bundleURL, configuration: configuration, completionHandler: nil)
    }

    private func notice(_ title: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: "OK")
        NSApp.activate()
        alert.runModal()
    }

    private func finished() {
        panel = nil
        if pending.isEmpty { NSApp.terminate(nil) } else { next() }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
