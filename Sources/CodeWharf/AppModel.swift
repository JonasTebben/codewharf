import AppKit
import LauncherCore
import Observation
import UniformTypeIdentifiers

@Observable
final class AppModel {
    var library: Library {
        didSet {
            save()
            if library.appearance != oldValue.appearance { applyAppearance() }
        }
    }

    /// Set on NSApp instead of SwiftUI's preferredColorScheme, which only reverts to System once the window loses focus.
    func applyAppearance() {
        NSApp.appearance = switch library.appearance {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
    // Not persisted: git state is re-read on launch and after each pull.
    var git: [UUID: GitInfo] = [:]
    var pulling: Set<UUID> = []
    /// Briefly shows a checkmark after a successful pull.
    var pulled: Set<UUID> = []
    /// Results of the last auto-update: commits waiting (fetch-only mode) and failures shown on the tile.
    var behind: [UUID: Int] = [:]
    var autoUpdateErrors: [UUID: String] = [:]
    var lastAutoUpdate = Date()
    private let autoQueue = DispatchQueue(label: "auto-update") // one project at a time
    /// Toolbar "Fetch All" progress; nil when idle.
    var fetchProgress: (done: Int, total: Int)?
    private let fetchQueue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 6 // parallel, but don't open dozens of connections at once
        return q
    }()
    var error: String?
    /// Toolbar search; non-empty shows a flat list of hits instead of the groups.
    var query = ""
    var confirmDelete: ProjectGroup?
    var hovered: UUID?
    var hoveredGroup: UUID?
    /// The action whose new shortcut is being typed in Help → Keyboard Shortcuts.
    var recording: ShortcutAction?
    var dropTarget: UUID?
    /// The tile being dragged inside the app. Drop targets read it to reorder live while hovering.
    var dragging: UUID?
    var draggingGroup: UUID?
    /// Where the dragged tile started and that section's sort. Live reordering on the way out switches
    /// the section to Custom, so it gets its sort back when the tile is dropped somewhere else.
    var dragOrigin: (container: Container, sort: SortMode)?

    func beginDrag(_ id: UUID, from c: Container) {
        dragging = id
        let sort = switch c {
        case .favorites: library.favoritesSort
        case .group(let g): library.groups.first { $0.id == g }?.sort ?? .name
        }
        dragOrigin = (c, sort)
    }

    func restoreOriginSort(droppedIn c: Container) {
        guard let o = dragOrigin, o.container != c else { return }
        switch o.container {
        case .favorites: library.favoritesSort = o.sort
        case .group(let g): library.updateGroup(g) { $0.sort = o.sort }
        }
    }

    func setDropTarget(_ id: UUID, _ on: Bool) {
        if on { dropTarget = id } else if dropTarget == id { dropTarget = nil }
    }

    init() {
        Storage.migrateLegacyData()
        library = Storage.load()
        DispatchQueue.main.async { self.applyAppearance() } // NSApp exists only once the app has started
        if library.refreshGitOnLaunch { refreshAllGit() }
        // Back from the editor: re-read branch and uncommitted changes (local git only, no network).
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refreshAllGit()
        }
        // Checks once a minute whether the configured interval has passed.
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.autoUpdateIfDue() }
        // Records shortcuts; local monitors see keys before the menus, so the old shortcut doesn't fire.
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self else { return e }
            guard let a = self.recording else {
                // Pointer actions have no menu item, so their shortcuts are matched here,
                // and only in the main window (not while a dialog or Settings is in front).
                guard NSApp.keyWindow?.title == "CodeWharf" else { return e }
                let pressed = Shortcut(event: e)
                for a in ShortcutAction.allCases where a.place == .pointer && pressed != nil && self.library.shortcut(for: a) == pressed {
                    self.perform(a)
                    return nil
                }
                return e
            }
            switch e.keyCode {
            case 53: self.recording = nil // Esc
            case 51, 117: self.library.setShortcut(nil, for: a); self.recording = nil // Delete
            default:
                guard let s = Shortcut(event: e) else { NSSound.beep(); return nil }
                self.library.setShortcut(s, for: a)
                self.recording = nil
            }
            return nil
        }
    }

    private func save() {
        do { try Storage.save(library) } catch { self.error = "Could not save: \(error.localizedDescription)" }
    }

    /// AppKit alert because a SwiftUI alert can't start with the text field focused.
    func ask(_ title: String, initial: String = "", message: String = "", apply: @escaping (String) -> Void) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(string: initial)
        field.placeholderString = "Name"
        field.frame = NSRect(x: 0, y: 0, width: 240, height: 24)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        if alert.runModal() == .alertFirstButtonReturn { apply(field.stringValue) }
    }

    // MARK: Groups

    func newGroup(in parentID: UUID? = nil) {
        let title = parentID.map { "New Group in “\(library.path(of: $0))”" } ?? "New Group"
        ask(title) { name in
            let name = name.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return }
            var g = ProjectGroup(name: name, parentID: parentID)
            g.sort = self.library.defaultSort
            self.library.groups.append(g)
        }
    }

    func renameGroup(_ g: ProjectGroup) {
        ask("Rename Group", initial: g.name) { name in
            let name = name.trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { self.library.updateGroup(g.id) { $0.name = name } }
        }
    }

    func deleteGroup(_ g: ProjectGroup) {
        library.removeGroup(g.id).forEach(deleteIcon)
    }

    // MARK: Projects

    func addProjects(to groupID: UUID) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        guard panel.runModal() == .OK else { return }
        add(paths: panel.urls.map(\.path), to: groupID)
    }

    @discardableResult
    private func add(paths: [String], to groupID: UUID) -> [Project] {
        var new: [Project] = []
        for (path, gid) in paths.flatMap({ expandWorkspace($0, into: groupID) }) {
            let existing = library.groups.first { $0.id == gid }?.projects.map(\.path) ?? []
            guard !existing.contains(path), !new.contains(where: { $0.path == path }) else { continue }
            let p = Project(path: path)
            library.updateGroup(gid) { $0.projects.append(p) }
            new.append(p)
        }
        new.forEach(refreshGit)
        return new
    }

    /// A folder that is no git repo but holds repos (up to 4 levels down): let the user pick which to add,
    /// and optionally recreate the folders in between as subgroups. Returns (path, group) pairs.
    private func expandWorkspace(_ path: String, into groupID: UUID) -> [(String, UUID)] {
        let found = Git.subprojects(in: path)
        guard !found.isEmpty else { return [(path, groupID)] }
        // Only offer repos that aren't in the launcher yet (in any group).
        let known = Set(library.groups.flatMap(\.projects).map(\.path))
        let inside = found.filter { !known.contains($0) }
        let alert = NSAlert()
        alert.messageText = "“\((path as NSString).lastPathComponent)” is not a git project"
        if inside.isEmpty {
            alert.informativeText = "All \(found.count) git projects inside it are already in the launcher."
            alert.addButton(withTitle: "Add Folder Itself")
            alert.addButton(withTitle: "Cancel")
            return alert.runModal() == .alertFirstButtonReturn ? [(path, groupID)] : []
        }
        let skipped = found.count - inside.count
        alert.informativeText = "It contains \(inside.count) git projects you haven't added yet"
            + (skipped > 0 ? " (\(skipped) already added)" : "") + ". Choose the ones to add, or add the folder itself."

        let relative = inside.map { String($0.dropFirst(path.count + 1)) } // "Client/Team/api"
        let example = relative.first { $0.contains("/") }.map { $0.split(separator: "/").dropLast().joined(separator: " › ") }
        let picker = ProjectPicker(titles: relative, tooltips: inside, groupsExample: example)
        alert.accessoryView = picker.view

        alert.addButton(withTitle: "Add Selected")
        alert.addButton(withTitle: "Add Folder Itself")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            let groups = picker.makeGroups?.state == .on
            return picker.selected.map { i in
                let folders = relative[i].split(separator: "/").dropLast().map(String.init)
                let gid = groups ? library.ensureGroupPath(folders, under: groupID, sort: library.defaultSort) : groupID
                return (inside[i], gid)
            }
        case .alertSecondButtonReturn: return [(path, groupID)]
        default: return []
        }
    }

    // MARK: Drag & drop

    func contains(_ c: Container, _ id: UUID) -> Bool {
        switch c {
        case .favorites: library.project(id)?.isFavorite == true
        case .group(let g): library.group(containing: id) == g
        }
    }

    /// Moves a project in front of `target` (nil = end). Dropping into Favorites also marks it as favorite.
    func place(_ id: UUID, in c: Container, before target: UUID?) {
        switch c {
        case .favorites: library.moveFavorite(id, before: target)
        case .group(let g): library.move(id, toGroup: g, before: target)
        }
    }

    /// Folders dragged in from Finder.
    func dropFiles(_ providers: [NSItemProvider], in groupID: UUID, before target: UUID?) {
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { return }
                DispatchQueue.main.async {
                    // Projects placed into new subgroups stay there; only direct ones go to the drop position.
                    for p in self.add(paths: [url.standardizedFileURL.path], to: groupID)
                    where self.library.group(containing: p.id) == groupID {
                        self.library.move(p.id, toGroup: groupID, before: target)
                    }
                }
            }
        }
    }

    /// Opens with the editor from Settings, or `bundleID` for a one-off "Open With".
    func editorName(_ bundleID: String) -> String {
        editors.first { $0.bundleID == bundleID }?.name ?? bundleID
    }

    func open(_ p: Project, with bundleID: String? = nil) {
        guard FileManager.default.fileExists(atPath: p.path) else { error = "Folder not found:\n\(p.path)"; return }
        let id = bundleID ?? p.editorBundleID ?? library.editorBundleID
        guard let vscode = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else {
            error = "The editor \(editors.first { $0.bundleID == id }?.name ?? id) is not installed."; return
        }
        NSWorkspace.shared.open([URL(fileURLWithPath: p.path)], withApplicationAt: vscode,
                                configuration: NSWorkspace.OpenConfiguration()) { _, err in
            if let err { DispatchQueue.main.async { self.error = err.localizedDescription } }
        }
        library.updateProject(p.id) { $0.lastOpened = Date() }
    }

    func openInTerminal(_ p: Project, bundleID: String) {
        guard let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.open([URL(fileURLWithPath: p.path)], withApplicationAt: terminal,
                                configuration: NSWorkspace.OpenConfiguration()) { _, err in
            if let err { DispatchQueue.main.async { self.error = err.localizedDescription } }
        }
    }

    func rename(_ p: Project) {
        ask("Rename Project", initial: p.customName ?? p.name, message: "Leave empty to use the folder name.") { name in
            let name = name.trimmingCharacters(in: .whitespaces)
            self.library.updateProject(p.id) { $0.customName = name.isEmpty ? nil : name }
        }
    }

    func chooseIcon(_ p: Project) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK, let src = panel.url else { return }
        let name = "\(p.id.uuidString)-\(UUID().uuidString).\(src.pathExtension)"
        do {
            try FileManager.default.createDirectory(at: Storage.iconsDir, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: src, to: Storage.iconsDir.appendingPathComponent(name))
        } catch {
            self.error = "Could not copy icon: \(error.localizedDescription)"; return
        }
        deleteIcon(p)
        library.updateProject(p.id) { $0.iconFile = name }
    }

    func resetIcon(_ p: Project) {
        deleteIcon(p)
        library.updateProject(p.id) { $0.iconFile = nil }
    }

    func remove(_ p: Project) {
        deleteIcon(p)
        library.removeProject(p.id)
    }

    private func deleteIcon(_ p: Project) {
        if let f = p.iconFile { try? FileManager.default.removeItem(at: Storage.iconsDir.appendingPathComponent(f)) }
    }

    // MARK: Git

    /// Fetches every git project and shows how many commits are waiting. Never touches working trees.
    func fetchAll() {
        guard fetchProgress == nil else { return }
        let projects = library.groups.flatMap(\.projects).filter { git[$0.id] != nil }
        guard !projects.isEmpty else { refreshAllGit(); return }
        fetchProgress = (0, projects.count)
        for p in projects {
            fetchQueue.addOperation {
                let result = Result { try Git.fetch(at: p.path) }
                let info = Git.lastCommit(at: p.path), behind = Git.behind(at: p.path)
                DispatchQueue.main.async {
                    self.setGit(p.id, info)
                    self.behind[p.id] = behind
                    if case .failure(let e) = result { self.autoUpdateErrors[p.id] = e.localizedDescription }
                    else { self.autoUpdateErrors[p.id] = nil }
                    if let fp = self.fetchProgress {
                        self.fetchProgress = fp.done + 1 == fp.total ? nil : (fp.done + 1, fp.total)
                    }
                }
            }
        }
    }

    func refreshAllGit() {
        library.groups.flatMap(\.projects).forEach(refreshGit)
    }

    func refreshGit(_ p: Project) {
        fetchQueue.addOperation {
            let info = Git.lastCommit(at: p.path)
            DispatchQueue.main.async { self.setGit(p.id, info) }
        }
    }

    func autoUpdateIfDue() {
        guard library.autoUpdateEnabled,
              Date().timeIntervalSince(lastAutoUpdate) >= Double(library.autoUpdateMinutes) * 60 else { return }
        autoUpdateNow()
    }

    func autoUpdateNow() {
        lastAutoUpdate = Date()
        let pull = library.autoUpdatePull, rebase = library.pullRebase
        for p in library.groups.flatMap(\.projects) where p.autoUpdate && git[p.id] != nil {
            autoQueue.async {
                let result = Result { pull ? try Git.pull(at: p.path, rebase: rebase) : try Git.fetch(at: p.path) }
                let info = Git.lastCommit(at: p.path), behind = Git.behind(at: p.path)
                DispatchQueue.main.async {
                    self.setGit(p.id, info)
                    self.behind[p.id] = behind
                    if case .failure(let e) = result { self.autoUpdateErrors[p.id] = e.localizedDescription }
                    else { self.autoUpdateErrors[p.id] = nil }
                }
            }
        }
    }

    private func setGit(_ id: UUID, _ info: GitInfo?) {
        git[id] = info
        // Only write when it changed, so a refresh doesn't rewrite library.json for every project.
        if library.project(id)?.lastCommit != info?.date { library.updateProject(id) { $0.lastCommit = info?.date } }
    }

    /// SwiftUI's `searchFocused` needs macOS 15, so ⌘F reaches the toolbar's search field through AppKit.
    private func focusSearch() {
        guard let window = NSApp.windows.first(where: { $0.title == "CodeWharf" }) else { return }
        window.makeKeyAndOrderFront(nil)
        let item = window.toolbar?.items.first { $0 is NSSearchToolbarItem || $0.view is NSSearchField }
        if let s = item as? NSSearchToolbarItem { s.beginSearchInteraction() }
        else if let field = item?.view { window.makeFirstResponder(field) }
    }

    func canPerform(_ a: ShortcutAction) -> Bool {
        let sizes = TileSize.allCases, i = sizes.firstIndex(of: library.tileSize)!
        switch a {
        case .largerTiles: return i + 1 < sizes.count
        case .smallerTiles: return i > 0
        case .fetchAll, .pullAll: return fetchProgress == nil && !git.isEmpty
        default: return true
        }
    }

    func perform(_ a: ShortcutAction) {
        let toggle: (inout Bool?) -> Void = { $0 = $0 == true ? nil : true }
        let sizes = TileSize.allCases, i = sizes.firstIndex(of: library.tileSize)!
        switch a {
        case .newGroup: newGroup()
        case .find: focusSearch()
        case .showTiles: library.listView = false
        case .showList: library.listView = true
        case .largerTiles: library.tileSize = sizes[min(i + 1, sizes.count - 1)]
        case .smallerTiles: library.tileSize = sizes[max(i - 1, 0)]
        case .fetchAll: fetchAll()
        case .pullAll: library.groups.flatMap(\.projects).filter { git[$0.id] != nil }.forEach(pull)
        case .pullHovered: if let id = hovered, let p = library.project(id), git[id] != nil { pull(p) }
        case .toggleHidden:
            if let id = hovered { library.updateProject(id) { toggle(&$0.hidden) } }
            else if let g = hoveredGroup { library.updateGroup(g) { toggle(&$0.hidden) } }
        case .toggleShowHidden: library.showHidden.toggle()
        }
    }

    /// `pull` brings a base branch up to date after the switch; switching back leaves the branch as it was.
    func switchBranch(_ p: Project, to branch: String, pull: Bool) {
        guard !pulling.contains(p.id) else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try Git.switchBranch(at: p.path, to: branch) }
            DispatchQueue.main.async {
                if case .failure(let e) = result {
                    self.error = "Switching \(p.name) to \(branch) failed:\n\(e.localizedDescription)"
                }
                if case .success = result, pull { self.pull(p) } else { self.refreshGit(p) }
            }
        }
    }

    func pull(_ p: Project) {
        guard !pulling.contains(p.id) else { return }
        pulling.insert(p.id)
        let rebase = library.pullRebase
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try Git.pull(at: p.path, rebase: rebase) }
            let info = Git.lastCommit(at: p.path)
            DispatchQueue.main.async {
                self.pulling.remove(p.id)
                self.setGit(p.id, info)
                switch result {
                case .success:
                    self.behind[p.id] = nil
                    self.autoUpdateErrors[p.id] = nil
                    self.pulled.insert(p.id)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { self.pulled.remove(p.id) }
                case .failure(let e):
                    // Appended, so Pull All shows every failure, not only the last one.
                    self.error = (self.error.map { $0 + "\n\n" } ?? "") + "Pull failed for \(p.name):\n\(e.localizedDescription)"
                }
            }
        }
    }
}

enum Container: Equatable {
    case favorites
    case group(UUID)

    static let favoritesID = UUID()
    var id: UUID {
        switch self {
        case .favorites: Container.favoritesID
        case .group(let g): g
        }
    }
}

/// Terminals that open a new window in a folder handed to them, read once at startup.
let installedTerminals = [
    ("Terminal", "com.apple.Terminal"), ("iTerm", "com.googlecode.iterm2"), ("Ghostty", "com.mitchellh.ghostty"),
    ("Warp", "dev.warp.Warp-Stable"), ("WezTerm", "com.github.wez.wezterm"), ("Kitty", "net.kovidgoyal.kitty"),
].filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.1) != nil }

/// Editors that open a folder like VS Code. Settings lists the installed ones.
let editors: [(name: String, bundleID: String)] = [
    ("Visual Studio Code", "com.microsoft.VSCode"),
    ("VS Code Insiders", "com.microsoft.VSCodeInsiders"),
    ("VSCodium", "com.vscodium"),
    ("Cursor", "com.todesktop.230313mzl4w4u92"),
    ("Windsurf", "com.exafunction.windsurf"),
    ("Kiro", "dev.kiro.desktop"),
    ("Trae", "com.trae.app"),
    ("Zed", "dev.zed.Zed"),
    ("IntelliJ IDEA", "com.jetbrains.intellij"),
    ("IntelliJ IDEA CE", "com.jetbrains.intellij.ce"),
    ("WebStorm", "com.jetbrains.WebStorm"),
    ("PyCharm", "com.jetbrains.pycharm"),
    ("PyCharm CE", "com.jetbrains.pycharm.ce"),
    ("GoLand", "com.jetbrains.goland"),
    ("PhpStorm", "com.jetbrains.PhpStorm"),
    ("RubyMine", "com.jetbrains.rubymine"),
    ("CLion", "com.jetbrains.CLion"),
    ("Rider", "com.jetbrains.rider"),
    ("RustRover", "com.jetbrains.rustrover"),
    ("Fleet", "com.jetbrains.fleet"),
    ("Android Studio", "com.google.android.studio"),
    ("Xcode", "com.apple.dt.Xcode"),
    ("Sublime Text", "com.sublimetext.4"),
    ("Nova", "com.panic.Nova"),
    ("BBEdit", "com.barebones.bbedit"),
    ("TextMate", "com.macromates.TextMate"),
    ("MacVim", "org.vim.MacVim"),
]

/// Editors from the list above that Launch Services knows about, read once at startup.
let installedEditors = editors.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundleID) != nil }
