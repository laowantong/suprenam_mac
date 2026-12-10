import Foundation
@testable import RenameCore

@main
struct RenameCoreTests {
    static func main() throws {
        let suite = Self()
        let cases: [(String, () throws -> Void)] = [
            ("34 original scenarios in every request order", suite.testOriginalExamplesInAllRequestOrders),
            ("Editable names and ID validation", suite.testEditableNames),
            ("Case, Unicode, and invalid names", suite.testCaseAndUnicodeCollisions),
            ("Read-only preview and validation on confirmation", suite.testPreviewRequiresConfirmation),
            ("Swapping names, undo, and stale previews", suite.testSwapUndoAndStalePreview),
            ("Rollback after a partial failure", suite.testRollbackRestoresCompletedWork),
            ("Undo with an occupied destination", suite.testUndoPreservesAnOccupiedDestination),
            ("Folder selection and nested renames", suite.testFolderSelectionAndActualNestedRename),
            ("Path lists select and rename the listed items", suite.testTextFileSuppliesPaths),
            ("Renaming and restoring Git-tracked files", suite.testGitRenameAndUndoPreserveIndex),
        ]
        for (name, test) in cases {
            try test()
            print("✓ \(name)")
        }
        print("\(cases.count) test groups passed.")
    }

    struct Fixtures: Decodable {
        struct Example: Decodable {
            let title: String
            let requests: [[String]]
            let changes: [[String]]?
            let error: String?
        }
        let paths: [String]
        let cases: [Example]
    }

    func testOriginalExamplesInAllRequestOrders() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/examples.json")
        let data = try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: fixture))
        let original = Set(data.paths)
        let directories = Dictionary(grouping: original, by: parent(of:))
        for example in data.cases {
            for order in permutations(example.requests) {
                let requests = order.map { Rename(source: $0[0], name: $0[1]) }
                let location: (String) -> DirectorySnapshot = {
                    DirectorySnapshot(names: directories[$0, default: []].map(name(of:)), caseSensitive: true)
                }
                if let failure = example.error {
                    try expectError(try RenamePlanner.plan(requests, directory: location), example.title) { error in
                        switch (failure, error as? RenameError) {
                        case ("FileNotFoundError", .missingSource),
                             ("SeveralTargetsError", .duplicateSource),
                             ("SeveralSourcesError", .occupied),
                             ("DuplicatedClauseError", .duplicateSource):
                            break
                        default:
                            throw TestFailure("\(example.title): unexpected error \(error)")
                        }
                    }
                    continue
                }
                let plan = try RenamePlanner.plan(requests, directory: location)
                var paths = original
                for move in plan.moves {
                    try expect(paths.contains(move.source), example.title)
                    try expectFalse(paths.contains(move.target), example.title)
                    let descendants = paths.filter { $0 == move.source || $0.hasPrefix(move.source + "/") }
                    paths.subtract(descendants)
                    paths.formUnion(descendants.map { move.target + $0.dropFirst(move.source.count) })
                }
                let changes = try unwrap(example.changes)
                let added = Set(changes.map { $0[1] })
                let removed = Set(changes.map { $0[0] })
                try expectEqual(paths.subtracting(original), added.subtracting(removed), example.title)
                try expectEqual(original.subtracting(paths), removed.subtracting(added), example.title)
            }
        }
    }

    func testEditableNames() throws {
        let first = SelectedItem(path: "/a/Photo 2", name: "Photo 2", identity: .init(device: 1, inode: 10))
        let second = SelectedItem(path: "/b/Photo 2", name: "Photo 2", identity: .init(device: 2, inode: 10))
        let third = SelectedItem(path: "/b/Photo 10", name: "Photo 10", identity: .init(device: 2, inode: 11))
        let document = EditableNames(items: [first, second, third])

        try expectEqual(document.text, "/a\n1\tPhoto 2\n\n/b\n2\tPhoto 2\n3\tPhoto 10\n")
        try expectEqual(EditableNames(items: [first]).text, "1\tPhoto 2\n")
        try expectEqual(try document.requests(from: document.text), [])
        try expectEqual(try document.requests(from: "Heading\r\n03\tCafé 10\r\n1\t  Café 2  \r\n"), [
            Rename(source: third.path, name: "Café 10"),
            Rename(source: first.path, name: "  Café 2  "),
        ])
        try expectError(try document.requests(from: "3\tPhoto 10\n03\tOther"))
        try expectError(try document.requests(from: "4\tUnknown"))
        try expectError(try document.requests(from: "1\t"))
        try expectError(try document.requests(from: "1\tInvalid\tName"))
    }

    func testCaseAndUnicodeCollisions() throws {
        let plan = try RenamePlanner.plan([Rename(source: "/folder/notes", name: "Notes")]) { _ in
            DirectorySnapshot(names: ["notes"], caseSensitive: false)
        }
        try expectEqual(plan.moves.count, 2)
        try expectEqual(plan.changes.first?.target, "/folder/Notes")
        try expectError(try RenamePlanner.plan([
            Rename(source: "/folder/one", name: "Café"),
            Rename(source: "/folder/two", name: "Cafe\u{301}")
        ]) { _ in DirectorySnapshot(names: ["one", "two"], caseSensitive: false) })
        for name in ["", ".", "..", "a/b", "a:b", "a\n"] {
            try expectError(try RenamePlanner.validate(name))
        }
    }

    func testPreviewRequiresConfirmation() throws {
        try withDirectory { root in
            let source = try item("original", text: "original contents", at: root)
            let destination = root.appendingPathComponent("renamed")
            let state = root.appendingPathComponent("state")
            let session = RenameSession(directory: state)
            let selected = try RenameSession.selection([source])
            let requests = [Rename(source: source.path, name: "renamed")]

            try expectNil(try session.previewRename([], selected: selected))
            let preview = try unwrap(session.previewRename(requests, selected: selected))
            try expectEqual(preview.changes.map(\.source), [source.path])
            try expectEqual(preview.changes.map(\.target), [destination.path])
            try expectEqual(try read(source), "original contents")
            try expectFalse(FileManager.default.fileExists(atPath: destination.path))
            try expectFalse(FileManager.default.fileExists(atPath: state.path))

            _ = try item("renamed", text: "new occupant", at: root)
            try expectError(try session.apply(preview)) { try expectEqual($0 as? RenameError, .occupied(destination.path)) }
            try expectEqual(try read(destination), "new occupant")
            try FileManager.default.removeItem(at: destination)

            let saved = root.appendingPathComponent("saved")
            try FileManager.default.moveItem(at: source, to: saved)
            _ = try item("original", text: "replacement", at: root)
            try expectError(try session.apply(preview)) { try expectEqual($0 as? RenameError, .changed(source.path)) }
            try expectEqual(try read(source), "replacement")
            try expectFalse(FileManager.default.fileExists(atPath: destination.path))
            try expectNil(try session.history())

            try FileManager.default.removeItem(at: source)
            try FileManager.default.moveItem(at: saved, to: source)
            try expectEqual(try session.apply(preview), 1)
            try expectEqual(try read(destination), "original contents")
            let history = try unwrap(session.history())
            try expectEqual(try session.undo(history), 1)
            try expectEqual(try read(source), "original contents")
        }
    }

    func testSwapUndoAndStalePreview() throws {
        try withDirectory { root in
            let first = try item("first", text: "one", at: root)
            let second = try item("second", text: "two", at: root)
            let session = RenameSession(directory: root.appendingPathComponent("state"))
            let selected = try RenameSession.selection([first, second])
            try expectEqual(try session.history()?.id, nil)
            let preview = try unwrap(session.renameWithHistory([
                Rename(source: first.path, name: "second"),
                Rename(source: second.path, name: "first")
            ], selected: selected))
            try expectEqual(try read(first), "two")
            try expectEqual(try read(second), "one")
            try expectEqual(try session.renameWithHistory([], selected: selected)?.id, nil)
            try expectEqual(try session.history()?.id, preview.id)
            try expectEqual(preview.changes.count, 2)
            try expectFalse(preview.changes.contains { $0.target.contains(".suprenam-") })
            try expectEqual(try session.undo(preview), 2)
            try expectEqual(try read(first), "one")
            try expectEqual(try read(second), "two")
            try expectError(try session.undo(preview)) { try expectEqual($0 as? RenameError, .staleHistory) }
        }
    }

    func testRollbackRestoresCompletedWork() throws {
        try withDirectory { root in
            let first = try item("first", text: "one", at: root)
            let second = try item("second", text: "two", at: root)
            let session = RenameSession(directory: root.appendingPathComponent("state")) { move in
                if move.source == second.path { throw RenameError.occupied(move.target) }
                try FileManager.default.moveItem(atPath: move.source, toPath: move.target)
            }
            let selected = try RenameSession.selection([first, second])
            try expectError(try session.rename([
                Rename(source: first.path, name: "other"),
                Rename(source: second.path, name: "failure")
            ], selected: selected))
            try expectEqual(try read(first), "one")
            try expectEqual(try read(second), "two")
            try expectNil(try session.history())
            try expectFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("other").path))
        }
    }

    func testUndoPreservesAnOccupiedDestination() throws {
        try withDirectory { root in
            let source = try item("first", text: "one", at: root)
            let session = RenameSession(directory: root.appendingPathComponent("state"))
            let selected = try RenameSession.selection([source])
            _ = try session.rename([Rename(source: source.path, name: "second")], selected: selected)
            let preview = try unwrap(session.history())
            _ = try item("first", text: "new contents", at: root)
            try expectError(try session.undo(preview))
            try expectEqual(try read(source), "new contents")
            try expectEqual(try read(root.appendingPathComponent("second")), "one")
            try expectEqual(try session.history()?.id, preview.id)
        }
    }

    func testFolderSelectionAndActualNestedRename() throws {
        try withDirectory { root in
            let folder = root.appendingPathComponent("original")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            let file = try item(".example.txt", text: "visible", at: folder)
            let selected = try RenameSession.selection([folder])
            try expectEqual(Set(selected.map(\.name)), ["original", ".example.txt"])
            let session = RenameSession(directory: root.appendingPathComponent("state"))
            _ = try session.rename([Rename(source: folder.path, name: "renamed"), Rename(source: file.path, name: "example.txt")], selected: selected)
            let moved = root.appendingPathComponent("renamed/example.txt")
            try expectEqual(try read(moved), "visible")
            let preview = try unwrap(session.history())
            try expect(preview.changes.contains { $0.source == file.path && $0.target == moved.path })
            _ = try session.undo(preview)
            try expectEqual(try read(file), "visible")
        }
    }

    func testTextFileSuppliesPaths() throws {
        try withDirectory { root in
            let photo = try item("Photo 2.jpg", text: "photo", at: root)
            let notes = try item("Notes.txt", text: "notes", at: root)
            let folder = root.appendingPathComponent("Drafts", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            _ = try item("child.txt", text: "child", at: folder)
            let contents = "\u{FEFF}\r\n\(photo.path)\r\nNotes.txt\r\nDrafts\r\nPhoto 2.jpg\r\n"
            let list = try item("batch.txt", text: contents, at: root)
            let selected = try RenameSession.selection([list])
            let droppedItems = try RenameSession.selection([photo, notes, folder])
            try expectEqual(selected.map(\.path), droppedItems.map(\.path))
            try expectEqual(Set(selected.map(\.name)), ["Photo 2.jpg", "Notes.txt", "Drafts"])

            let lists = root.appendingPathComponent("Lists", isDirectory: true)
            try FileManager.default.createDirectory(at: lists, withIntermediateDirectories: false)
            let absolutePaths = [photo, notes, folder].map(\.path).joined(separator: "\n")
            let separateList = try item("batch.txt", text: absolutePaths, at: lists)
            try expectEqual(try RenameSession.selection([separateList]).map(\.path), droppedItems.map(\.path))

            let document = EditableNames(items: selected)
            let requests = try document.requests(from: document.text.replacingOccurrences(of: "Notes.txt", with: "Archive.txt"))
            let session = RenameSession(directory: root.appendingPathComponent("state"))
            let preview = try unwrap(session.previewRename(requests, selected: selected))
            let renamed = root.appendingPathComponent("Archive.txt")
            try expectEqual(preview.changes.map(\.target), [renamed.path])
            try expectEqual(try session.apply(preview), 1)
            try expectFalse(FileManager.default.fileExists(atPath: notes.path))
            try expectEqual(try read(renamed), "notes")
            try expectEqual(try read(list), contents)

            let folderList = try item("folder.txt", text: "Drafts\n", at: root)
            try expectEqual(try RenameSession.selection([folderList]).map(\.name), ["Drafts"])
            let direct = try RenameSession.selection([list, photo])
            try expectEqual(Set(direct.map(\.name)), ["batch.txt", "Photo 2.jpg"])
            let empty = try item("empty.txt", text: "\r\n\n", at: root)
            try expectError(try RenameSession.selection([empty])) {
                try expectEqual($0 as? RenameError, .emptyPathList(empty.path))
            }
            let missing = root.appendingPathComponent("missing.jpg")
            let invalid = try item("invalid.txt", text: "Photo 2.jpg\nmissing.jpg\n", at: root)
            try expectError(try RenameSession.selection([invalid])) {
                try expectEqual($0 as? RenameError, .missingSource(missing.path))
            }
        }
    }

    func testGitRenameAndUndoPreserveIndex() throws {
        try withDirectory { root in
            try git(root, ["init", "--quiet"])
            let source = try item("tracked.md", text: "tracked", at: root)
            try git(root, ["add", "tracked.md"])
            let journal = root.appendingPathComponent(".git/state")
            let session = RenameSession(directory: journal)
            let preview = try unwrap(session.previewRename(
                [Rename(source: source.path, name: "new.md")], selected: RenameSession.selection([source])))
            try git(root, ["ls-files", "--error-unmatch", "tracked.md"])
            try expectEqual(try session.apply(preview), 1)
            try git(root, ["ls-files", "--error-unmatch", "new.md"])
            _ = try session.undo(unwrap(session.history()))
            try git(root, ["ls-files", "--error-unmatch", "tracked.md"])
            try expectEqual(try read(source), "tracked")
        }
    }

    private func git(_ root: URL, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-C", root.path] + arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        try expectEqual(process.terminationStatus, 0)
    }

    private func item(_ name: String, text: String, at root: URL) throws -> URL {
        let url = root.appendingPathComponent(name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func read(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }

    private func withDirectory(_ body: (URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(root)
    }

    private func permutations<T>(_ values: [T]) -> [[T]] {
        if values.isEmpty { return [[]] }
        return values.indices.flatMap { index in
            var tail = values
            let head = tail.remove(at: index)
            return permutations(tail).map { [head] + $0 }
        }
    }
}

private struct TestFailure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

private func expect(
    _ value: @autoclosure () throws -> Bool, _ detail: String = "",
    file: String = #fileID, line: Int = #line
) throws {
    guard try value() else { throw TestFailure("\(file):\(line) \(detail)") }
}

private func expectFalse(
    _ value: @autoclosure () throws -> Bool, _ detail: String = "",
    file: String = #fileID, line: Int = #line
) throws {
    try expect(!value(), detail, file: file, line: line)
}

private func expectEqual<T: Equatable>(
    _ left: @autoclosure () throws -> T, _ right: @autoclosure () throws -> T,
    _ detail: String = "", file: String = #fileID, line: Int = #line
) throws {
    let actual = try left()
    let expected = try right()
    try expect(actual == expected, "\(detail) \(actual) != \(expected)", file: file, line: line)
}

private func expectNil<T>(
    _ value: @autoclosure () throws -> T?, file: String = #fileID, line: Int = #line
) throws {
    try expect(value() == nil, file: file, line: line)
}

private func unwrap<T>(_ value: T?, file: String = #fileID, line: Int = #line) throws -> T {
    guard let value else { throw TestFailure("\(file):\(line) Missing value.") }
    return value
}

private func expectError(
    _ operation: @autoclosure () throws -> Any, _ detail: String = "",
    file: String = #fileID, line: Int = #line, validate: (Error) throws -> Void = { _ in }
) throws {
    do { _ = try operation() }
    catch {
        try validate(error)
        return
    }
    throw TestFailure("\(file):\(line) Expected an error. \(detail)")
}
