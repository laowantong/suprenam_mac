import Darwin
import Foundation

public struct SelectedItem: Sendable {
    public let path: String
    public let name: String
    let identity: FileIdentity
}

struct FileIdentity: Codable, Equatable, Sendable {
    let device: Int32
    let inode: UInt64

    static func at(_ path: String) throws -> FileIdentity {
        var info = stat()
        // For symbolic links, track the identity of the link itself.
        guard lstat(path, &info) == 0 else {
            if errno == ENOENT { throw RenameError.missingSource(path) }
            throw posixError(path)
        }
        return FileIdentity(device: info.st_dev, inode: info.st_ino)
    }
}

public struct RenameHistory: Codable, Sendable {
    public let id: UUID
    public let changes: [Move]
    let moves: [Move]
    let identities: [String: FileIdentity]
}

public struct RenamePreview: Sendable {
    public let changes: [Move]
    fileprivate let requests: [Rename]
    fileprivate let selected: [SelectedItem]
}

public struct RenameSession: Sendable {
    private let directory: URL
    private let mover: @Sendable (Move) throws -> Void

    public init(directory: URL) {
        self.init(directory: directory, mover: Self.move)
    }

    init(directory: URL, mover: @escaping @Sendable (Move) throws -> Void) {
        self.directory = directory
        self.mover = mover
    }

    public static func selection(_ urls: [URL]) throws -> [SelectedItem] {
        var paths = urls.map { $0.standardizedFileURL.path }
        if paths.count == 1, let path = paths.first {
            let url = URL(fileURLWithPath: path)
            let properties = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .isRegularFileKey])
            if url.pathExtension == "txt", properties.isRegularFile == true, properties.isSymbolicLink != true {
                paths = try pathsListed(in: url)
            } else if properties.isDirectory == true && properties.isSymbolicLink != true
                && properties.isPackage != true {
                paths += try FileManager.default.contentsOfDirectory(atPath: path).map { join(path, $0) }
            }
        }
        return try Set(paths).sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map {
            SelectedItem(path: $0, name: name(of: $0), identity: try FileIdentity.at($0))
        }
    }

    private static func pathsListed(in list: URL) throws -> [String] {
        let text = try String(contentsOf: list, encoding: .utf8)
        let contents = text.hasPrefix("\u{FEFF}") ? text.dropFirst() : text[...]
        let lines = contents.split(whereSeparator: \.isNewline)
        guard !lines.isEmpty else { throw RenameError.emptyPathList(list.path) }

        // Resolve relative paths beside the list, independently of the Finder's working directory.
        let directory = list.deletingLastPathComponent()
        return lines.map { URL(fileURLWithPath: String($0), relativeTo: directory).standardizedFileURL.path }
    }

    public func history() throws -> RenameHistory? {
        let data: Data
        do {
            data = try Data(contentsOf: historyURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
        return try JSONDecoder().decode(RenameHistory.self, from: data)
    }

    public func rename(_ requests: [Rename], selected: [SelectedItem]) throws -> Int {
        try renameWithChanges(requests, selected: selected).count
    }

    public func renameWithChanges(_ requests: [Rename], selected: [SelectedItem]) throws -> [Move] {
        try renameWithHistory(requests, selected: selected)?.changes ?? []
    }

    public func renameWithHistory(_ requests: [Rename], selected: [SelectedItem]) throws -> RenameHistory? {
        try withLock {
            let identities = Dictionary(selected.map { ($0.path, $0.identity) }, uniquingKeysWith: { first, _ in first })
            let plan = try plan(requests)
            guard !plan.moves.isEmpty else { return nil }
            let changedItems = Set(plan.changes.map(\.item))
            let changedIdentities = identities.filter { changedItems.contains($0.key) }
            let history = RenameHistory(id: UUID(), changes: plan.changes, moves: plan.moves, identities: changedIdentities)
            try transact(history)
            return history
        }
    }

    /// Validate the proposed changes without writing files or undo history.
    public func previewRename(_ requests: [Rename], selected: [SelectedItem]) throws -> RenamePreview? {
        let changes = try plan(requests).changes
        guard !changes.isEmpty else { return nil }
        let identities = Dictionary(selected.map { ($0.path, $0.identity) }, uniquingKeysWith: { first, _ in first })
        for change in changes {
            try checkIdentity(change.source, expected: identities[change.item])
        }
        return RenamePreview(changes: changes, requests: requests, selected: selected)
    }

    public func apply(_ preview: RenamePreview) throws -> Int {
        // Plan again under the lock because files can change while the preview is open.
        try rename(preview.requests, selected: preview.selected)
    }

    private func plan(_ requests: [Rename]) throws -> RenamePlan {
        try RenamePlanner.plan(requests) { path in
            let url = URL(fileURLWithPath: path)
            let names = try FileManager.default.contentsOfDirectory(atPath: path)
            let caseSensitive = try url.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
                .volumeSupportsCaseSensitiveNames ?? false
            return DirectorySnapshot(names: names, caseSensitive: caseSensitive)
        }
    }

    public func undo(_ preview: RenameHistory) throws -> Int {
        try withLock {
            guard let last = try history(), last.id == preview.id else { throw RenameError.staleHistory }
            // Persisting the inverse also makes the last undo reversible.
            let inverse = RenameHistory(id: UUID(), changes: last.changes.map(\.reversed),
                moves: last.moves.reversed().map(\.reversed), identities: last.identities)
            try transact(inverse)
            return inverse.changes.count
        }
    }

    private var historyURL: URL { directory.appendingPathComponent("history.json") }

    private func withLock<T>(_ operation: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let path = directory.appendingPathComponent("transaction.lock").path
        let fd = open(path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard fd >= 0 else { throw posixError(path) }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            if errno == EWOULDBLOCK { throw RenameError.busy }
            throw posixError(path)
        }
        return try operation()
    }

    private func transact(_ transaction: RenameHistory) throws {
        var completed: [Move] = []
        do {
            for step in transaction.moves {
                try checkIdentity(step.source, expected: transaction.identities[step.item])
                try mover(step)
                completed.append(step)
            }
            // Publish the undo history only after every move succeeds.
            try JSONEncoder().encode(transaction).write(to: historyURL, options: [.atomic])
        } catch {
            var failures: [String] = []
            for step in completed.reversed().map(\.reversed) {
                do {
                    try checkIdentity(step.source, expected: transaction.identities[step.item])
                    try mover(step)
                } catch {
                    failures.append(error.localizedDescription)
                    // Earlier moves may depend on the path this step would have restored.
                    break
                }
            }
            if !failures.isEmpty { throw RenameError.rollback(error.localizedDescription, failures) }
            throw error
        }
    }

    private func checkIdentity(_ path: String, expected: FileIdentity?) throws {
        guard let expected, try FileIdentity.at(path) == expected else {
            throw RenameError.changed(path)
        }
    }

    private static func move(_ step: Move) throws {
        var info = stat()
        if lstat(step.target, &info) == 0 { throw RenameError.occupied(step.target) }
        let folder = parent(of: step.source)
        let source = name(of: step.source)
        let target = name(of: step.target)
        if let git = gitExecutable, checkGit(git, in: folder, arguments: ["ls-files", "--error-unmatch", "--", source]) {
            guard checkGit(git, in: folder, arguments: ["mv", "--", source, target]) else {
                throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "Git could not rename “\(step.source)” to “\(step.target)”."])
            }
            return
        }
        guard renamex_np(step.source, step.target, UInt32(RENAME_EXCL)) == 0 else {
            if errno == EEXIST { throw RenameError.occupied(step.target) }
            throw posixError(step.source)
        }
    }

    private static let gitExecutable: String? = {
        let search = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        let candidates = (search + ["/opt/homebrew/bin", "/usr/local/bin"])
            .filter { $0 != "/usr/bin" }.map { join($0, "git") }
        if let git = candidates.first(where: FileManager.default.isExecutableFile(atPath:)) { return git }

        // /usr/bin/git is a shim that may prompt to install developer tools.
        let command = Process()
        let output = Pipe()
        command.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select")
        command.arguments = ["-p"]
        command.standardOutput = output
        command.standardError = FileHandle.nullDevice
        do { try command.run() } catch { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        command.waitUntilExit()
        guard command.terminationStatus == 0 else { return nil }
        let directory = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        let git = join(directory, "usr/bin/git")
        return FileManager.default.isExecutableFile(atPath: git) ? git : nil
    }()

    private static func checkGit(_ git: String, in folder: String, arguments: [String]) -> Bool {
        let command = Process()
        command.executableURL = URL(fileURLWithPath: git)
        command.arguments = ["--literal-pathspecs", "-C", folder] + arguments
        command.standardOutput = FileHandle.nullDevice
        command.standardError = FileHandle.nullDevice
        do { try command.run() } catch { return false }
        command.waitUntilExit()
        return command.terminationStatus == 0
    }
}

private func posixError(_ path: String) -> NSError {
    NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: path])
}
