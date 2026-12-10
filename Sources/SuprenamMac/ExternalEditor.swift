import AppKit
import RenameCore

struct ExternalEditor: Sendable {
    private static let textEditID = "com.apple.TextEdit"
    let id: String
    let name: String
    let executable: URL
    let arguments: [String]

    @MainActor
    static func installed() -> [Self] {
        let profiles: [(String, String, String, String, [String])] = [
            ("com.microsoft.VSCode", "Visual Studio Code", "Contents/Resources/app/bin/code", "code", ["--wait"]),
            ("com.visualstudio.code.oss", "VSCodium", "Contents/Resources/app/bin/codium", "codium", ["--wait"]),
            ("com.todesktop.230313mzl4w4u92", "Cursor", "Contents/Resources/app/bin/cursor", "cursor", ["--wait"]),
            ("com.sublimetext.4", "Sublime Text", "Contents/SharedSupport/bin/subl", "subl", ["--wait"]),
            ("com.barebones.bbedit", "BBEdit", "Contents/Helpers/bbedit", "bbedit", ["--wait"]),
            ("com.macromates.TextMate", "TextMate", "Contents/Resources/mate", "mate", ["-w"]),
            ("com.panic.Nova", "Nova", "Contents/SharedSupport/nova", "nova", ["--wait"]),
            ("org.vim.MacVim", "MacVim", "Contents/bin/mvim", "mvim", ["-g", "--nofork"]),
        ]
        // Finder launches may lack the shell's PATH, so check the usual install locations.
        let folders = ["/opt/homebrew/bin", "/usr/local/bin"]
        let applications = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true),
        ]
        var editors = profiles.compactMap { id, name, relativePath, command, arguments -> Self? in
            let registered = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            let appLocations = [registered].compactMap { $0 } + applications.map { $0.appendingPathComponent("\(name).app") }
            let candidates = appLocations.map { $0.appendingPathComponent(relativePath) }
                + folders.map { URL(fileURLWithPath: $0).appendingPathComponent(command) }
            guard let executable = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0.path) })
            else { return nil }
            return Self(id: id, name: name, executable: executable, arguments: arguments)
        }
        let textEdit = NSWorkspace.shared.urlForApplication(withBundleIdentifier: textEditID)
            ?? URL(fileURLWithPath: "/System/Applications/TextEdit.app", isDirectory: true)
        if FileManager.default.fileExists(atPath: textEdit.path) {
            // Give TextEdit a separate instance so open can wait for it to quit.
            editors.append(Self(id: textEditID, name: "TextEdit",
                executable: URL(fileURLWithPath: "/usr/bin/open"), arguments: ["-n", "-W", "-a", textEdit.path]))
        }
        return editors
    }

    func edit(_ document: EditableNames) throws -> [Rename] {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent("Suprenam-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: folder) }

        let file = folder.appendingPathComponent("Names to Rename.txt")
        try document.text.write(to: file, atomically: true, encoding: .utf8)
        let editor = Process()
        editor.executableURL = executable
        editor.arguments = arguments + [file.path]
        try editor.run()
        editor.waitUntilExit()
        guard editor.terminationReason == .exit, editor.terminationStatus == 0 else {
            throw EditorError.failed(name, editor.terminationStatus)
        }

        let text = try String(contentsOf: file, encoding: .utf8)
        return try document.requests(from: text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text)
    }

    enum EditorError: LocalizedError {
        case failed(String, Int32)

        var errorDescription: String? {
            switch self {
            case .failed(let name, let code): "\(name) exited with status \(code)."
            }
        }
    }

    @MainActor
    static func choose(current: String?, parent: NSWindow?) -> Self? {
        let editors = installed()
        guard !editors.isEmpty else {
            let alert = NSAlert()
            alert.messageText = "No Compatible Editor Found"
            alert.addButton(withTitle: "OK")
            NSApp.activate()
            alert.runModal()
            return nil
        }

        guard let editor = EditorPicker(editors: editors, current: current).run(above: parent) else { return nil }
        if editor.id == textEditID {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Quit TextEdit When You’re Done"
            alert.informativeText = "Save the document, then quit the TextEdit instance that Suprenam opened to review your changes."
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
        return editor
    }
}
