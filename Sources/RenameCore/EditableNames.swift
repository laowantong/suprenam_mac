import Foundation

/// A tab-separated document whose numbered rows can be reordered or removed.
public struct EditableNames: Sendable {
    private let items: [SelectedItem]

    public init(items: [SelectedItem]) {
        self.items = items
    }

    public var text: String {
        let groups = Dictionary(grouping: items.indices) { parent(of: items[$0].path) }
        let width = String(items.count).count
        let directories = groups.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let blocks = directories.map { directory in
            var lines = groups[directory, default: []].map { index in
                let number = String(index + 1)
                let id = String(repeating: "0", count: width - number.count) + number
                return "\(id)\t\(singleLine(items[index].name))"
            }
            if groups.count > 1 { lines.insert(singleLine(directory), at: 0) }
            return lines.joined(separator: "\n")
        }
        return blocks.isEmpty ? "" : blocks.joined(separator: "\n\n") + "\n"
    }

    public func requests(from text: String) throws -> [Rename] {
        var seen = Set<Int>()
        var requests: [Rename] = []
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        for line in lines {
            guard let tab = line.firstIndex(of: "\t") else { continue }
            let id = line[..<tab]
            guard !id.isEmpty, id.utf8.allSatisfy({ (48...57).contains($0) }) else { continue }
            guard let number = Int(id), number > 0, number <= items.count else {
                throw EditError.unknownID(String(id))
            }
            let item = items[number - 1]
            guard seen.insert(number).inserted else { throw RenameError.duplicateSource(item.path) }
            let name = String(line[line.index(after: tab)...])
            // Compare against the displayed spelling so escaped line breaks survive unchanged rows.
            if !name.utf8.elementsEqual(singleLine(item.name).utf8) {
                try RenamePlanner.validate(name)
                requests.append(Rename(source: item.path, name: name))
            }
        }
        return requests
    }

    private func singleLine(_ text: String) -> String {
        text.replacingOccurrences(of: "\r", with: "\\r").replacingOccurrences(of: "\n", with: "\\n")
    }

    enum EditError: LocalizedError {
        case unknownID(String)

        var errorDescription: String? {
            switch self {
            case .unknownID(let id): "No item in the list has ID \(id)."
            }
        }
    }
}
