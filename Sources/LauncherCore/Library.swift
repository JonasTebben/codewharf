import Foundation

public enum SortMode: String, Codable, CaseIterable {
    case name = "Name"
    case recent = "Recently Opened"
    case updated = "Recently Updated"
    case type = "Type"
    case custom = "Custom"
}

public enum Theme: String, Codable, CaseIterable {
    case glass = "Glass"
    case classic = "Classic"
    case ocean = "Ocean"
    case forest = "Forest"
    case sunset = "Sunset"
    case grape = "Grape"
    case graphite = "Graphite"
}

public enum TileSize: String, Codable, CaseIterable {
    case small = "Small", medium = "Medium", large = "Large"
}

public enum Appearance: String, Codable, CaseIterable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"
}

public enum ProjectType: String, Codable, CaseIterable {
    case typescript, javascript, java, swift, rust, go, elixir, godot, csharp, python, php, ruby, folder

    public var label: String {
        switch self {
        case .typescript: "TS"
        case .javascript: "JS"
        case .java: "Java"
        case .swift: "Swift"
        case .rust: "RS"
        case .go: "Go"
        case .elixir: "Ex"
        case .godot: "Godot"
        case .csharp: "C#"
        case .python: "Py"
        case .php: "PHP"
        case .ruby: "Rb"
        case .folder: ""
        }
    }

    /// Looks at marker files in the folder's top level. Order matters: more specific markers win
    /// (a TS project also has package.json, a Java project may ship a frontend package.json).
    public static func detect(at path: String) -> ProjectType {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []
        func has(_ names: String...) -> Bool { files.contains { names.contains($0) } }
        func ext(_ suffix: String) -> Bool { files.contains { $0.hasSuffix(suffix) } }

        if has("tsconfig.json") { return .typescript }
        if has("pom.xml", "build.gradle", "build.gradle.kts", "settings.gradle") { return .java }
        if has("Package.swift") || ext(".xcodeproj") { return .swift }
        if has("Cargo.toml") { return .rust }
        if has("go.mod") { return .go }
        if has("mix.exs") { return .elixir }
        if has("project.godot") { return .godot }
        if ext(".csproj") || ext(".sln") { return .csharp }
        if has("pyproject.toml", "requirements.txt", "setup.py") { return .python }
        if has("composer.json") { return .php }
        if has("Gemfile") { return .ruby }
        if has("package.json") { return .javascript }
        return .folder
    }
}

public struct Project: Codable, Identifiable, Hashable {
    public var id = UUID()
    public var path: String
    public var customName: String?
    /// File name inside `Storage.iconsDir`.
    public var iconFile: String?
    public var isFavorite = false
    public var lastOpened: Date?
    /// Date of the last git commit, cached so "Recently Updated" sorting works before git is re-read.
    public var lastCommit: Date?
    /// Optional so older files (without the key) still decode; nil means auto-update is on.
    public var autoUpdateOff: Bool?
    /// Optional so older files still decode.
    public var hidden: Bool?
    /// Editor for this project only; nil uses the default from Settings.
    public var editorBundleID: String?
    public var autoUpdate: Bool {
        get { autoUpdateOff != true }
        set { autoUpdateOff = newValue ? nil : true }
    }
    // shortcut: detected once when added; re-add the project if its type changes.
    public var type: ProjectType

    public init(path: String) {
        self.path = path
        self.type = .detect(at: path)
    }

    public var name: String {
        if let customName, !customName.isEmpty { return customName }
        return URL(fileURLWithPath: path).lastPathComponent
    }
}

/// A key plus `NSEvent.ModifierFlags` raw value; an empty key means "no shortcut".
public struct Shortcut: Codable, Equatable {
    public var key: String
    public var modifiers: UInt
    public init(key: String, modifiers: UInt) { self.key = key; self.modifiers = modifiers }
}

public struct ProjectGroup: Codable, Identifiable {
    public var id = UUID()
    public var name: String
    /// nil = top level. A flat list with parent links keeps every update a simple index lookup.
    public var parentID: UUID?
    public var collapsed = false
    /// Optional so library files written before this key still decode.
    public var hidden: Bool?
    public var sort: SortMode = .name
    public var projects: [Project] = []

    public init(name: String, parentID: UUID? = nil) {
        self.name = name
        self.parentID = parentID
    }

    public func displayed() -> [Project] {
        sorted(projects, by: sort)
    }
}

/// `.custom` keeps the given order.
func sorted(_ projects: [Project], by sort: SortMode) -> [Project] {
    switch sort {
    case .custom: projects
    case .name: projects.sorted(by: byName)
    case .recent: projects.sorted { ($0.lastOpened ?? .distantPast) > ($1.lastOpened ?? .distantPast) }
    case .updated: projects.sorted { ($0.lastCommit ?? .distantPast) > ($1.lastCommit ?? .distantPast) }
    // Grouped by type (alphabetical, plain folders last), by name within a type.
    case .type: projects.sorted { a, b in
        let ka = (a.type == .folder, a.type.rawValue), kb = (b.type == .folder, b.type.rawValue)
        return ka == kb ? byName(a, b) : (ka.0 ? 1 : 0, ka.1) < (kb.0 ? 1 : 0, kb.1)
    }
    }
}

/// Moves `id` in front of `target` (or to the end). Moving forward lands after the target instead,
/// otherwise the last slot would be unreachable and live drag-reordering would oscillate.
public func reinsert(_ ids: [UUID], _ id: UUID, before target: UUID?) -> [UUID] {
    let from = ids.firstIndex(of: id), to = target.flatMap { ids.firstIndex(of: $0) }
    var out = ids.filter { $0 != id }
    var idx = target.flatMap { out.firstIndex(of: $0) } ?? out.endIndex
    if let from, let to, from < to { idx += 1 }
    out.insert(id, at: idx)
    return out
}

private func byGroupName(_ a: ProjectGroup, _ b: ProjectGroup) -> Bool {
    a.name.localizedStandardCompare(b.name) == .orderedAscending
}

private func byName(_ a: Project, _ b: Project) -> Bool {
    a.name.localizedStandardCompare(b.name) == .orderedAscending
}

public struct Library: Codable {
    public var groups: [ProjectGroup] = []
    public var favoritesSort: SortMode = .name
    /// Only used when `favoritesSort == .custom`; favorites missing from it go last, by name.
    public var favoriteOrder: [UUID] = []
    public var favoritesCollapsed = false
    public var listView = false
    public var listColumns = 1
    public var tileSize: TileSize = .medium
    public var theme: Theme = .glass
    public var appearance: Appearance = .system
    public var editorBundleID = "com.microsoft.VSCode"
    /// false: `git pull --ff-only`, true: `git pull --rebase`.
    public var pullRebase = false
    public var refreshGitOnLaunch = true
    public var defaultSort: SortMode = .name
    /// Order of the top-level groups; subgroups follow their parent's `sort`.
    public var groupsSort: SortMode = .name
    public var showHidden = false
    /// Changed keyboard shortcuts by action name; actions not listed use their default.
    public var shortcuts: [String: Shortcut] = [:]
    public var autoUpdateEnabled = true
    public var autoUpdateMinutes = 15
    /// false: fetch only and show how many commits are waiting.
    public var autoUpdatePull = true

    public init() {}

    // Missing keys fall back to defaults, so files from older versions still load.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        groups = try c.decodeIfPresent([ProjectGroup].self, forKey: .groups) ?? []
        favoritesSort = try c.decodeIfPresent(SortMode.self, forKey: .favoritesSort) ?? .name
        favoriteOrder = try c.decodeIfPresent([UUID].self, forKey: .favoriteOrder) ?? []
        favoritesCollapsed = try c.decodeIfPresent(Bool.self, forKey: .favoritesCollapsed) ?? false
        listView = try c.decodeIfPresent(Bool.self, forKey: .listView) ?? false
        listColumns = try c.decodeIfPresent(Int.self, forKey: .listColumns) ?? 1
        tileSize = try c.decodeIfPresent(TileSize.self, forKey: .tileSize) ?? .medium
        theme = try c.decodeIfPresent(Theme.self, forKey: .theme) ?? .glass
        appearance = try c.decodeIfPresent(Appearance.self, forKey: .appearance) ?? .system
        editorBundleID = try c.decodeIfPresent(String.self, forKey: .editorBundleID) ?? "com.microsoft.VSCode"
        pullRebase = try c.decodeIfPresent(Bool.self, forKey: .pullRebase) ?? false
        refreshGitOnLaunch = try c.decodeIfPresent(Bool.self, forKey: .refreshGitOnLaunch) ?? true
        defaultSort = try c.decodeIfPresent(SortMode.self, forKey: .defaultSort) ?? .name
        groupsSort = try c.decodeIfPresent(SortMode.self, forKey: .groupsSort) ?? .name
        showHidden = try c.decodeIfPresent(Bool.self, forKey: .showHidden) ?? false
        shortcuts = try c.decodeIfPresent([String: Shortcut].self, forKey: .shortcuts) ?? [:]
        autoUpdateEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoUpdateEnabled) ?? true
        autoUpdateMinutes = try c.decodeIfPresent(Int.self, forKey: .autoUpdateMinutes) ?? 15
        autoUpdatePull = try c.decodeIfPresent(Bool.self, forKey: .autoUpdatePull) ?? true
    }

    public var favorites: [Project] {
        let favs = groups.flatMap(\.projects).filter(\.isFavorite)
        guard favoritesSort == .custom else { return sorted(favs, by: favoritesSort) }
        let rank = Dictionary(favoriteOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return favs.sorted(by: byName).enumerated()
            .sorted { (rank[$0.element.id] ?? Int.max, $0.offset) < (rank[$1.element.id] ?? Int.max, $1.offset) }
            .map(\.element)
    }

    /// Drag & drop into Favorites: marks the project as favorite and switches Favorites to custom order.
    public mutating func moveFavorite(_ id: UUID, before target: UUID?) {
        guard id != target, project(id) != nil else { return }
        favoriteOrder = reinsert(favorites.map(\.id), id, before: target)
        favoritesSort = .custom
        updateProject(id) { $0.isFavorite = true }
    }

    /// Subgroups in the order the parent's sort mode gives (top level: `groupsSort`). Recently opened/updated
    /// use the newest project anywhere inside a group; `.custom` is the array order, set by dragging.
    public func children(of parentID: UUID?) -> [ProjectGroup] {
        let c = groups.filter { $0.parentID == parentID }
        let mode = parentID.flatMap { p in groups.first { $0.id == p }?.sort } ?? groupsSort
        func newest(_ date: (Project) -> Date?) -> [ProjectGroup] {
            let key = Dictionary(uniqueKeysWithValues: c.map { g in
                (g.id, projects(under: g.id).compactMap(date).max() ?? .distantPast)
            })
            return c.sorted { key[$0.id]! != key[$1.id]! ? key[$0.id]! > key[$1.id]! : byGroupName($0, $1) }
        }
        switch mode {
        case .custom: return c
        case .recent: return newest(\.lastOpened)
        case .updated: return newest(\.lastCommit)
        case .name, .type: return c.sorted(by: byGroupName)
        }
    }

    /// Projects of a group and all its subgroups (unsorted, so `children(of:)` can use it).
    private func projects(under id: UUID) -> [Project] {
        groups.filter { $0.id == id }.flatMap(\.projects) + groups.filter { $0.parentID == id }.flatMap { projects(under: $0.id) }
    }

    /// Writes the order a level shows into the array and switches that level to `.custom`, so a drag starts
    /// from what the user sees. A parent's projects keep their shown order too, as `.custom` applies to both.
    private mutating func freezeOrder(of parent: UUID?) {
        let shown = children(of: parent), ids = Set(shown.map(\.id))
        var next = shown.makeIterator()
        groups = groups.map { ids.contains($0.id) ? next.next()! : $0 }
        if let parent { updateGroup(parent) { $0.projects = $0.displayed(); $0.sort = .custom } } else { groupsSort = .custom }
    }

    /// What the main window lists: hidden groups only while "Show Hidden Groups" is on.
    public func visibleChildren(of parentID: UUID?) -> [ProjectGroup] {
        children(of: parentID).filter { showHidden || $0.hidden != true }
    }

    /// Projects the main window lists: hidden ones only while "Show Hidden" is on.
    public func visible(_ projects: [Project]) -> [Project] {
        showHidden ? projects : projects.filter { $0.hidden != true }
    }

    /// Projects whose name or path contains `query`, recently opened first. Respects "Show Hidden",
    /// for hidden groups too.
    public func search(_ query: String) -> [Project] {
        let hiddenGroups = showHidden ? [] : Set(groups.filter { $0.hidden == true }.flatMap { subtree(of: $0.id) })
        return visible(groups.filter { !hiddenGroups.contains($0.id) }.flatMap(\.projects))
            .filter { $0.name.localizedCaseInsensitiveContains(query) || $0.path.localizedCaseInsensitiveContains(query) }
            .sorted { ($0.lastOpened ?? .distantPast, $1.name) > ($1.lastOpened ?? .distantPast, $0.name) }
    }

    public var hasHidden: Bool {
        groups.contains { $0.hidden == true || $0.projects.contains { $0.hidden == true } }
    }

    /// The group itself plus everything nested below it.
    public func subtree(of id: UUID) -> [UUID] {
        [id] + children(of: id).flatMap { subtree(of: $0.id) }
    }

    /// "Business/Client/Team"
    public func path(of id: UUID) -> String {
        guard let g = groups.first(where: { $0.id == id }) else { return "" }
        return g.parentID.map { path(of: $0) + "/" + g.name } ?? g.name
    }

    /// Removes the group with all subgroups and returns the projects that were in them.
    @discardableResult
    public mutating func removeGroup(_ id: UUID) -> [Project] {
        let ids = Set(subtree(of: id))
        let removed = groups.filter { ids.contains($0.id) }.flatMap(\.projects)
        groups.removeAll { ids.contains($0.id) }
        return removed
    }

    /// Re-parents a group; refuses to move it into itself or its own descendants.
    public mutating func moveGroup(_ id: UUID, toParent parentID: UUID?) {
        if let parentID, subtree(of: id).contains(parentID) { return }
        updateGroup(id) { $0.parentID = parentID }
    }

    /// Drag & drop: puts group `id` in front of `target`, on the target's level, or with no target
    /// at the end of `parentID` (nil = top level). Refuses moves into its own subtree.
    /// Like `reinsert`, moving forward among siblings lands after the target, so the last slot is reachable
    /// and live reordering while hovering does not oscillate.
    public mutating func placeGroup(_ id: UUID, before target: UUID?, parent parentID: UUID?) {
        var parent = parentID
        if let target {
            guard target != id, let t = groups.first(where: { $0.id == target }) else { return }
            parent = t.parentID
        }
        if let parent, subtree(of: id).contains(parent) { return }
        guard var g = groups.first(where: { $0.id == id }) else { return }
        freezeOrder(of: parent)
        let siblings = children(of: parent).map(\.id)
        let forward = target.flatMap { t in siblings.firstIndex(of: id).flatMap { f in siblings.firstIndex(of: t).map { f < $0 } } } ?? false
        groups.removeAll { $0.id == id }
        g.parentID = parent
        let at = target.flatMap { t in groups.firstIndex { $0.id == t } }.map { forward ? $0 + 1 : $0 }
        groups.insert(g, at: at ?? groups.endIndex)
    }

    public func project(_ id: UUID) -> Project? {
        groups.lazy.flatMap(\.projects).first { $0.id == id }
    }

    public mutating func updateProject(_ id: UUID, _ change: (inout Project) -> Void) {
        for g in groups.indices {
            if let p = groups[g].projects.firstIndex(where: { $0.id == id }) { change(&groups[g].projects[p]) }
        }
    }

    public mutating func updateGroup(_ id: UUID, _ change: (inout ProjectGroup) -> Void) {
        if let g = groups.firstIndex(where: { $0.id == id }) { change(&groups[g]) }
    }

    public mutating func removeProject(_ id: UUID) {
        for g in groups.indices { groups[g].projects.removeAll { $0.id == id } }
    }

    /// Drag & drop: moves a project (from any group) into `groupID`, before `target` or at the end.
    /// The destination switches to custom sorting, keeping the order the user currently sees.
    public mutating func move(_ id: UUID, toGroup groupID: UUID, before target: UUID?) {
        guard id != target, let p = project(id),
              let gi = groups.firstIndex(where: { $0.id == groupID }) else { return }
        let shown = groups[gi].displayed()
        let order = reinsert(shown.map(\.id), id, before: target)
        let byID = Dictionary((shown + [p]).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        removeProject(id)
        groups[gi].projects = order.compactMap { byID[$0] }
        groups[gi].sort = .custom
    }

    /// Finds or creates nested subgroups named `names` below `root` and returns the deepest one.
    public mutating func ensureGroupPath(_ names: [String], under root: UUID, sort: SortMode = .name) -> UUID {
        names.reduce(root) { parent, name in
            if let g = children(of: parent).first(where: { $0.name == name }) { return g.id }
            var g = ProjectGroup(name: name, parentID: parent)
            g.sort = sort
            groups.append(g)
            return g.id
        }
    }

    public func group(containing id: UUID) -> UUID? {
        groups.first { $0.projects.contains { $0.id == id } }?.id
    }
}

public enum Storage {
    public static let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    // CODEWHARF_DATA_DIR lets a test run use a throwaway library instead of the real one.
    public static let dir = ProcessInfo.processInfo.environment["CODEWHARF_DATA_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        ?? appSupport.appendingPathComponent("CodeWharf", isDirectory: true)

    /// The app was called "VS Code Launcher" before; move its data over once so nothing is lost.
    public static func migrateLegacyData(from legacy: URL = appSupport.appendingPathComponent("VSCodeLauncher", isDirectory: true),
                                         to target: URL = dir) {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: target.path), fm.fileExists(atPath: legacy.path) else { return }
        try? fm.moveItem(at: legacy, to: target)
    }
    public static let iconsDir = dir.appendingPathComponent("icons", isDirectory: true)
    public static let dataFile = dir.appendingPathComponent("library.json")

    /// A file that cannot be decoded is moved aside instead of being overwritten on the next save.
    public static func load(from url: URL = dataFile) -> Library {
        guard let data = try? Data(contentsOf: url) else { return Library() }
        do {
            return try decoder.decode(Library.self, from: data)
        } catch {
            let backup = url.appendingPathExtension("broken-\(Int(Date().timeIntervalSince1970))")
            try? FileManager.default.moveItem(at: url, to: backup)
            return Library()
        }
    }

    public static func save(_ library: Library, to url: URL = dataFile) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(library).write(to: url, options: .atomic)
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
