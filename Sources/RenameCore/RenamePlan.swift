import Foundation

public struct Rename: Codable, Equatable, Sendable {
    public let source: String
    public let name: String

    public init(source: String, name: String) {
        self.source = source
        self.name = name
    }
}

public struct Move: Codable, Equatable, Sendable {
    public let source: String
    public let target: String
    // The original path identifies the same item through temporary moves and undo.
    let item: String

    init(source: String, target: String, item: String) {
        self.source = source
        self.target = target
        self.item = item
    }

    var reversed: Move { Move(source: target, target: source, item: item) }
}

public struct RenamePlan: Sendable {
    /// Ordered filesystem operations, including temporary moves.
    public let moves: [Move]
    /// Original and final paths for the preview and undo table.
    public let changes: [Move]
}

public enum RenameError: LocalizedError, Equatable {
    case emptyPathList(String)
    case invalidName(String)
    case duplicateSource(String)
    case missingSource(String)
    case occupied(String)
    case changed(String)
    case staleHistory
    case busy
    case rollback(String, [String])

    public var errorDescription: String? {
        switch self {
        case .emptyPathList(let path):
            "The path list “\(path)” is empty."
        case .invalidName(let name):
            "“\(name)” is not a valid name."
        case .duplicateSource(let path):
            "More than one rename was requested for “\(path)”."
        case .missingSource(let path):
            "Could not find “\(path)”."
        case .occupied(let path):
            "“\(path)” is already in use."
        case .changed(let path):
            "“\(path)” changed after it was selected."
        case .staleHistory:
            "The most recent batch has changed. Reopen Suprenam to see what can be undone."
        case .busy:
            "Another Suprenam operation is in progress."
        case .rollback(let original, let failures):
            "The operation failed and some changes could not be undone.\n\n"
                + ([original] + failures).joined(separator: "\n")
        }
    }
}

public struct DirectorySnapshot: Sendable {
    public let names: [String]
    public let caseSensitive: Bool

    public init(names: [String], caseSensitive: Bool) {
        self.names = names
        self.caseSensitive = caseSensitive
    }

    func key(_ name: String) -> String {
        let canonical = name.precomposedStringWithCanonicalMapping
        return caseSensitive ? canonical : canonical.folding(options: [.caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}

public enum RenamePlanner {
    public static func plan(
        _ requests: [Rename], directory: (String) throws -> DirectorySnapshot
    ) throws -> RenamePlan {
        var seen = Set<String>()
        for request in requests {
            guard seen.insert(request.source).inserted else { throw RenameError.duplicateSource(request.source) }
            try validate(request.name)
        }

        let groups = Dictionary(grouping: requests, by: { parent(of: $0.source) })
        // Rename children while their parent paths still exist.
        let orderedParents = groups.keys.sorted {
            let lhs = ($0 as NSString).pathComponents.count
            let rhs = ($1 as NSString).pathComponents.count
            return lhs == rhs ? $0 < $1 : lhs > rhs
        }
        let moves = try orderedParents.flatMap { path in
            try planSiblings(groups[path, default: []], in: path, snapshot: directory(path))
        }

        let changed = requests.filter { !sameSpelling(name(of: $0.source), $0.name) }
        let names = Dictionary(uniqueKeysWithValues: changed.map { ($0.source, $0.name) })
        let changes = changed.map { request in
            Move(source: request.source, target: finalPath(request.source, names: names), item: request.source)
        }
        return RenamePlan(moves: moves, changes: changes)
    }

    private struct Pending {
        let item: String
        var current: String
        let target: String
    }

    private static func planSiblings(
        _ requests: [Rename], in parent: String, snapshot: DirectorySnapshot
    ) throws -> [Move] {
        var occupied = Set(snapshot.names.map(snapshot.key))
        var sources = Set<String>()
        var targets = Set<String>()
        var pending: [Pending] = []
        for request in requests {
            let current = name(of: request.source)
            let currentKey = snapshot.key(current)
            guard occupied.contains(currentKey) else { throw RenameError.missingSource(request.source) }
            guard sources.insert(currentKey).inserted else { throw RenameError.duplicateSource(request.source) }
            guard targets.insert(snapshot.key(request.name)).inserted else {
                throw RenameError.occupied(join(parent, request.name))
            }
            if !sameSpelling(current, request.name) {
                pending.append(Pending(item: request.source, current: current, target: request.name))
            }
        }
        let stationary = occupied.subtracting(pending.map { snapshot.key($0.current) })
        if let blocked = pending.first(where: { stationary.contains(snapshot.key($0.target)) }) {
            throw RenameError.occupied(join(parent, blocked.target))
        }

        var moves: [Move] = []
        while !pending.isEmpty {
            if let index = pending.firstIndex(where: { !occupied.contains(snapshot.key($0.target)) }) {
                let change = pending.remove(at: index)
                moves.append(Move(source: join(parent, change.current), target: join(parent, change.target), item: change.item))
                occupied.remove(snapshot.key(change.current))
                occupied.insert(snapshot.key(change.target))
            } else {
                // A temporary name frees a destination in a cycle or a case-only rename.
                var temporary: String
                repeat {
                    temporary = ".suprenam-" + UUID().uuidString
                } while occupied.contains(snapshot.key(temporary)) || targets.contains(snapshot.key(temporary))
                let change = pending[0]
                moves.append(Move(source: join(parent, change.current), target: join(parent, temporary), item: change.item))
                occupied.remove(snapshot.key(change.current))
                occupied.insert(snapshot.key(temporary))
                pending[0].current = temporary
            }
        }
        return moves
    }

    public static func validate(_ name: String) throws {
        if name.isEmpty || name == "." || name == ".." || name.utf8.count > 255
            || name.contains("/") || name.contains(":") || name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) {
            throw RenameError.invalidName(name)
        }
    }

    private static func finalPath(_ source: String, names: [String: String]) -> String {
        var path = source
        var components: [String] = []
        while path != "/" && !path.isEmpty {
            components.append(names[path] ?? name(of: path))
            path = parent(of: path)
        }
        return "/" + components.reversed().joined(separator: "/")
    }
}

func name(of path: String) -> String { (path as NSString).lastPathComponent }
func parent(of path: String) -> String { (path as NSString).deletingLastPathComponent }
func join(_ path: String, _ component: String) -> String { (path as NSString).appendingPathComponent(component) }

private func sameSpelling(_ a: String, _ b: String) -> Bool { a.utf8.elementsEqual(b.utf8) }
