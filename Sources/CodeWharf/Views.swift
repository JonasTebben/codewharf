import AppKit
import LauncherCore
import SwiftUI
import UniformTypeIdentifiers

@main
struct CodeWharfApp: App {
    // Plain let: the @State macro plugin ships only with Xcode, not Command Line Tools.
    let model = AppModel()

    var body: some Scene {
        Window("CodeWharf", id: "main") {
            ContentView()
                .environment(model)
                .frame(minWidth: 560, minHeight: Screen.visible.height * 0.5)
        }
        .defaultSize(width: min(Screen.visible.width * 0.7, 1400), height: Screen.visible.height * 0.85)
        .defaultPosition(.center)

        .commands { AppCommands(model: model) }

        Window("Keyboard Shortcuts", id: "shortcuts") {
            ShortcutsView().environment(model)
        }
        .windowResizability(.contentSize)

        Settings {
            SettingsView().environment(model)
        }
    }
}

enum Screen {
    static var visible: CGRect { NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900) }
}

struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if !model.query.isEmpty { SearchResults() }
                else if !model.library.groups.isEmpty { FavoritesSection() }
                if model.query.isEmpty { ForEach(model.library.visibleChildren(of: nil)) { GroupSection(group: $0, depth: 0) } }
                if model.library.groups.isEmpty {
                    ContentUnavailableView {
                        Label("No Groups Yet", systemImage: "square.grid.2x2")
                    } description: {
                        Text("Create a group, then add your project folders to it.")
                    } actions: {
                        Button("New Group") { model.newGroup() }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(20)
        }
        .themed(model.library)
        .searchable(text: $model.query, placement: .toolbar, prompt: "Search Projects")
        // Return opens the top hit: a few letters and Return open a project.
        .onSubmit(of: .search) { if let p = model.library.search(model.query).first { model.open(p) } }
        .toolbar {
            Picker("View", selection: $model.library.listView) {
                Label("Tiles", systemImage: "square.grid.2x2").tag(false)
                Label("List", systemImage: "list.bullet").tag(true)
            }
            .pickerStyle(.segmented)
            .help("Switch between tiles and list")
            if model.library.listView {
                Picker("Columns", selection: $model.library.listColumns) {
                    ForEach(1...3, id: \.self) { Text("\($0)").tag($0) }
                }
                .pickerStyle(.segmented)
                .help("List columns")
            }
            Menu("Theme", systemImage: "paintpalette") {
                Picker("Style", selection: $model.library.theme) {
                    ForEach(Theme.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.inline)
                Picker("Appearance", selection: $model.library.appearance) {
                    ForEach(Appearance.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.inline)
                Picker("Tile Size", selection: $model.library.tileSize) {
                    ForEach(TileSize.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.inline)
            }
            if let fp = model.fetchProgress {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Fetching \(fp.done)/\(fp.total)").font(.callout).monospacedDigit()
                }
                .padding(.horizontal, 6)
                .accessibilityElement(children: .combine)
            } else {
                Button("Fetch All", systemImage: "arrow.clockwise") { model.fetchAll() }
                    .help("Fetch all projects and show new commits (doesn't change your files)")
            }
            if model.library.hasHidden {
                Toggle(isOn: $model.library.showHidden) {
                    Label("Show Hidden", systemImage: model.library.showHidden ? "eye" : "eye.slash")
                }
                .help("Show hidden groups and projects (dimmed) so you can unhide them")
            }
            Button("New Group", systemImage: "folder.badge.plus") { model.newGroup() }
        }
        .confirmationDialog("Delete “\(model.confirmDelete?.name ?? "")” with its subgroups and project entries?",
                            isPresented: Binding(get: { model.confirmDelete != nil }, set: { if !$0 { model.confirmDelete = nil } }),
                            presenting: model.confirmDelete) { g in
            Button("Delete", role: .destructive) { model.deleteGroup(g) }
        } message: { _ in
            Text("The project folders on disk are not touched.")
        }
        .alert("Error", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK") {}
        } message: {
            Text(model.error ?? "")
        }
    }
}

struct GroupSection: View {
    let group: ProjectGroup
    let depth: Int
    @Environment(AppModel.self) private var model

    var body: some View {
        let subgroups = model.library.visibleChildren(of: group.id)
        let siblings = model.library.visibleChildren(of: group.parentID).map(\.id)
        let index = siblings.firstIndex(of: group.id) ?? 0
        let total = model.library.subtree(of: group.id).count - 1
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                // Tap gesture, not a Button: a Button swallows the mouse-down, so the header could not be dragged.
                Label(group.name, systemImage: group.collapsed ? "chevron.right" : "chevron.down")
                    .font(depth == 0 ? .title2.bold() : depth == 1 ? .title3.bold() : .headline)
                    .contentShape(Rectangle())
                    .onTapGesture { model.library.updateGroup(group.id) { $0.collapsed.toggle() } }
                    .accessibilityAddTraits([.isButton, .isHeader]) // VoiceOver can jump between groups
                    .accessibilityAction { model.library.updateGroup(group.id) { $0.collapsed.toggle() } }
                    .accessibilityValue(group.collapsed ? "collapsed" : "expanded")
                if group.hidden == true {
                    Image(systemName: "eye.slash").foregroundStyle(.secondary).help("Hidden group")
                }
                if group.collapsed {
                    Text("\(group.projects.count) projects" + (total > 0 ? ", \(total) subgroups" : ""))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if !group.collapsed {
                    Picker("Sort by", selection: Binding(get: { group.sort },
                                                         set: { s in model.library.updateGroup(group.id) { $0.sort = s } })) {
                        ForEach(SortMode.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    .fixedSize()
                    Menu {
                        groupActions(siblings: siblings, index: index)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .accessibilityLabel("Group actions")
                }
            }
            .contentShape(Rectangle())
            .contextMenu { groupActions(siblings: siblings, index: index) } // also works while collapsed
            .onHover { inside in // target of the "while pointing" shortcuts
                if inside { model.hoveredGroup = group.id } else if model.hoveredGroup == group.id { model.hoveredGroup = nil }
            }
            .onDrag {
                model.draggingGroup = group.id
                let item = NSItemProvider()
                item.registerDataRepresentation(forTypeIdentifier: LauncherDrop.groupType, visibility: .ownProcess) { done in
                    done(Data(group.id.uuidString.utf8), nil)
                    return nil
                }
                return item
            }
            .onDrop(of: LauncherDrop.types, delegate: LauncherDrop(model: model, container: .group(group.id), target: nil, header: true))

            if group.collapsed {
                EmptyView()
            } else if group.projects.isEmpty && subgroups.isEmpty {
                Text("Drop folders from Finder here, or use ⋯ → Add Projects…")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .background(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary, style: StrokeStyle(dash: [5])))
            } else {
                let shown = model.library.visible(group.displayed())
                if !shown.isEmpty { ProjectGrid(projects: shown, container: .group(group.id)) }
                ForEach(subgroups) { GroupSection(group: $0, depth: depth + 1) }
                    .padding(.leading, 16)
                    .overlay(alignment: .leading) { Rectangle().fill(.quaternary).frame(width: 2) }
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor, lineWidth: 2)
            .opacity(model.dropTarget == group.id ? 1 : 0))
        .opacity(group.hidden == true ? 0.5 : 1)
        // Anywhere in the section outside a tile or subgroup appends to the end.
        .onDrop(of: LauncherDrop.types, delegate: LauncherDrop(model: model, container: .group(group.id), target: nil))
    }


    /// Shared by the ⋯ button and the header's right-click menu.
    @ViewBuilder private func groupActions(siblings: [UUID], index: Int) -> some View {
        Button("Add Projects…") { model.addProjects(to: group.id) }
        Button("New Subgroup…") { model.newGroup(in: group.id) }
        Divider()
        Button("Rename…") { model.renameGroup(group) }
        Button(group.hidden == true ? "Unhide Group" : "Hide Group") {
            model.library.updateGroup(group.id) { $0.hidden = $0.hidden == true ? nil : true }
        }
        Divider()
        // Keyboard/VoiceOver alternative to dragging headers; moving a neighbour keeps it one call.
        Button("Move Up") { model.library.placeGroup(group.id, before: siblings[index - 1], parent: nil) }
            .disabled(index == 0)
        Button("Move Down") { model.library.placeGroup(siblings[index + 1], before: group.id, parent: nil) }
            .disabled(index + 1 >= siblings.count)
        Menu("Move Into") {
            Button("Top Level") { model.library.moveGroup(group.id, toParent: nil) }
                .disabled(group.parentID == nil)
            let blocked = Set(model.library.subtree(of: group.id))
            ForEach(model.library.groups.filter { !blocked.contains($0.id) }) { g in
                Button(model.library.path(of: g.id)) { model.library.moveGroup(group.id, toParent: g.id) }
            }
        }
        if group.parentID == nil { // subgroups follow their parent's "Sort by"
            Picker("Order Top-Level Groups By", selection: Binding(get: { model.library.groupsSort }, set: { model.library.groupsSort = $0 })) {
                ForEach(SortMode.allCases.filter { $0 != .type }, id: \.self) { Text($0.rawValue) }
            }
        }
        Divider()
        Button("Delete Group…", role: .destructive) { model.confirmDelete = group }
    }
}

struct FavoritesSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let favorites = model.library.visible(model.library.favorites)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button {
                    model.library.favoritesCollapsed.toggle()
                } label: {
                    Label("Favorites", systemImage: model.library.favoritesCollapsed ? "chevron.right" : "chevron.down")
                        .font(.title2.bold())
                }
                .buttonStyle(.plain)
                .accessibilityValue(model.library.favoritesCollapsed ? "collapsed" : "expanded")
                Spacer()
                Picker("Sort by", selection: Binding(get: { model.library.favoritesSort },
                                                     set: { model.library.favoritesSort = $0 })) {
                    ForEach(SortMode.allCases, id: \.self) { Text($0.rawValue) }
                }
                .fixedSize()
            }
            if model.library.favoritesCollapsed {
                EmptyView()
            } else if favorites.isEmpty {
                Text("Drag projects here, or right-click a project → Add to Favorites.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .background(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary, style: StrokeStyle(dash: [5])))
            } else {
                ProjectGrid(projects: favorites, container: .favorites)
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor, lineWidth: 2)
            .opacity(model.dropTarget == Container.favoritesID ? 1 : 0))
        .onDrop(of: LauncherDrop.types, delegate: LauncherDrop(model: model, container: .favorites, target: nil))
    }
}

/// Flat search hits from every group, without drag and drop: their order is not the user's to change.
struct SearchResults: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let hits = model.library.search(model.query)
        if hits.isEmpty {
            ContentUnavailableView.search(text: model.query)
        } else {
            let columns = model.library.listView
                ? Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: max(1, model.library.listColumns))
                : [GridItem(.adaptive(minimum: model.library.tileSize.minWidth), spacing: 12, alignment: .top)]
            LazyVGrid(columns: columns, alignment: .leading, spacing: model.library.listView ? 6 : 12) {
                ForEach(hits) { p in
                    ProjectTile(project: p, container: .group(model.library.group(containing: p.id)!), previous: nil, next: nil)
                }
            }
        }
    }
}

struct ProjectGrid: View {
    let projects: [Project]
    let container: Container
    @Environment(AppModel.self) private var model

    var body: some View {
        let list = model.library.listView
        let items = ForEach(Array(projects.enumerated()), id: \.element.id) { i, p in
                ProjectTile(project: p, container: container,
                            previous: i > 0 ? projects[i - 1].id : nil,
                            next: i + 1 < projects.count ? projects[i + 1].id : nil)
                    .onDrag {
                        model.beginDrag(p.id, from: container)
                        let item = NSItemProvider()
                        item.registerDataRepresentation(forTypeIdentifier: LauncherDrop.projectType, visibility: .ownProcess) { done in
                            done(Data(p.id.uuidString.utf8), nil)
                            return nil
                        }
                        return item
                    }
                    .onDrop(of: LauncherDrop.types, delegate: LauncherDrop(model: model, container: container, target: p.id))
                    // Insertion marker for drops that are not reordered live (other section, Finder).
                    .overlay(alignment: list ? .top : .leading) {
                        if model.dropTarget == p.id && model.dragging != p.id {
                            Capsule().fill(Color.accentColor)
                                .frame(width: list ? nil : 3, height: list ? 3 : nil)
                                .offset(x: list ? 0 : -6, y: list ? -3 : 0)
                        }
                    }
        }
        if list {
            let columns = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: max(1, model.library.listColumns))
            LazyVGrid(columns: columns, alignment: .leading, spacing: 6) { items }
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: model.library.tileSize.minWidth), spacing: 12, alignment: .top)],
                      alignment: .leading, spacing: 12) { items }
        }
    }
}

/// No sliding tiles when the user asked macOS to reduce motion.
var moveAnimation: Animation? {
    NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .snappy(duration: 0.2)
}

struct LauncherDrop: DropDelegate {
    static let projectType = "de.jonastebben.codewharf.project"
    static let groupType = "de.jonastebben.codewharf.group"
    static let types = [projectType, groupType, UTType.fileURL.identifier]

    let model: AppModel
    let container: Container
    /// The tile dropped on; nil for the section background (append).
    let target: UUID?
    /// A group header: a dragged group lands in front of it instead of inside it.
    var header = false

    private var highlight: UUID { target ?? container.id }
    private func isInternal(_ info: DropInfo) -> Bool {
        model.dragging != nil && info.hasItemsConforming(to: [Self.projectType])
    }
    private var isGroup: Bool { if case .group = container { true } else { false } }
    private func draggedGroup(_ info: DropInfo) -> UUID? {
        info.hasItemsConforming(to: [Self.groupType]) ? model.draggingGroup : nil
    }

    func validateDrop(info: DropInfo) -> Bool {
        if let id = draggedGroup(info) { // not into Favorites, and not into itself or its own subgroups
            guard case .group(let g) = container else { return false }
            return header || !model.library.subtree(of: id).contains(g)
        }
        return isInternal(info) || (isGroup && info.hasItemsConforming(to: [.fileURL]))
    }

    func dropEntered(info: DropInfo) {
        if let id = draggedGroup(info), case .group(let g) = container {
            if header {
                // Moves live (the preview is the real position), so the drop lands exactly where it is shown.
                if id != g { withAnimation(moveAnimation) { model.library.placeGroup(id, before: g, parent: nil) } }
            } else if !model.library.subtree(of: id).contains(g) {
                model.dropTarget = g // outline: dropping here makes it a subgroup
            }
            return
        }
        model.dropTarget = highlight
        // Inside the same section the tile moves live, so it lands exactly where it is shown.
        if let target, isInternal(info), let id = model.dragging, model.contains(container, id) {
            withAnimation(moveAnimation) { model.place(id, in: container, before: target) }
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: isInternal(info) || draggedGroup(info) != nil ? .move : .copy)
    }

    func dropExited(info: DropInfo) {
        model.setDropTarget(highlight, false)
        if draggedGroup(info) != nil { model.setDropTarget(container.id, false) }
    }

    func performDrop(info: DropInfo) -> Bool {
        defer { model.dropTarget = nil; model.dragging = nil; model.draggingGroup = nil; model.dragOrigin = nil }
        if let id = draggedGroup(info), case .group(let g) = container {
            // Header drops were already applied while hovering; the section area nests the group.
            if !header { withAnimation(moveAnimation) { model.library.placeGroup(id, before: nil, parent: g) } }
            return true
        }
        if isInternal(info), let id = model.dragging {
            // Same-section tile drops were already applied while hovering.
            if target == nil || !model.contains(container, id) { model.place(id, in: container, before: target) }
            model.restoreOriginSort(droppedIn: container)
            return true
        }
        guard case .group(let g) = container else { return false }
        model.dropFiles(info.itemProviders(for: [.fileURL]), in: g, before: target)
        return true
    }
}

struct ProjectTile: View {
    let project: Project
    let container: Container
    let previous: UUID?
    let next: UUID?
    @Environment(AppModel.self) private var model

    private var icon: some View {
        ProjectIcon(project: project)
            .overlay(alignment: .topTrailing) {
                if project.isFavorite {
                    Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow).shadow(radius: 1).offset(x: 5, y: -5)
                }
            }
    }

    var body: some View {
        let missing = !FileManager.default.fileExists(atPath: project.path)
        let info = missing ? nil : model.git[project.id]
        Group {
            if model.library.listView {
                HStack(spacing: 12) {
                    icon.frame(width: model.library.tileSize.listIcon, height: model.library.tileSize.listIcon)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(project.name).font(.body.weight(.medium)).lineLimit(1)
                        Text(missing ? "Folder missing" : project.path)
                            .font(.caption).foregroundStyle(missing ? AnyShapeStyle(.red) : AnyShapeStyle(.tertiary))
                            .lineLimit(1).truncationMode(.middle)
                        // Multi-column rows are too narrow for a third column: put the commit under the path.
                        if let info, model.library.listColumns > 1 {
                            GitLine(project: project, info: info, alignment: .leading, showPull: false)
                        }
                    }
                    Spacer(minLength: 12)
                    if let info {
                        if model.library.listColumns == 1 {
                            GitLine(project: project, info: info, alignment: .trailing, showPull: false)
                                .frame(maxWidth: 320, alignment: .trailing)
                                .layoutPriority(-1) // the name wins when the window gets narrow
                        }
                        PullButton(project: project)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(spacing: 6) {
                    icon.frame(width: model.library.tileSize.icon, height: model.library.tileSize.icon)
                    Text(project.name)
                        .font(.callout.weight(.medium))
                        .lineLimit(2, reservesSpace: true) // same height for every tile in a row
                        .multilineTextAlignment(.center)
                    if missing {
                        Text("Folder missing").font(.caption2).foregroundStyle(.red)
                    } else if let info {
                        GitLine(project: project, info: info, alignment: .center, showPull: true)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, minHeight: model.library.tileSize.minHeight, alignment: .top)
            }
        }
        .modifier(TileBackground(theme: model.library.theme, hovered: model.hovered == project.id))
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .opacity(missing || project.hidden == true ? 0.5 : 1)
        .onHover { inside in
            if inside { model.hovered = project.id } else if model.hovered == project.id { model.hovered = nil }
        }
        .onTapGesture { model.open(project) }
        // Reachable with Tab when keyboard navigation is on; Return or Space opens the project.
        .focusable()
        .onKeyPress(keys: [.return, .space]) { _ in model.open(project); return .handled }
        .help(project.path + (project.editorBundleID.map { "\nOpens with \(model.editorName($0))" } ?? ""))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue([project.isFavorite ? "Favorite" : nil, project.hidden == true ? "Hidden" : nil,
                             missing ? "Folder missing" : nil].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint("Opens in \(model.editorName(project.editorBundleID ?? model.library.editorBundleID))")
        .accessibilityAction { model.open(project) }
        // The combined element hides the inner Pull button and the context menu from VoiceOver.
        .accessibilityAction(named: "Pull") { model.pull(project) }
        .accessibilityAction(named: project.isFavorite ? "Remove from Favorites" : "Add to Favorites") {
            model.library.updateProject(project.id) { $0.isFavorite.toggle() }
        }
        .accessibilityAction(named: project.hidden == true ? "Unhide" : "Hide") {
            model.library.updateProject(project.id) { $0.hidden = $0.hidden == true ? nil : true }
        }
        .contextMenu {
            Menu("Open With") {
                ForEach(installedEditors, id: \.bundleID) { e in
                    Button(e.name) { model.open(project, with: e.bundleID) }
                }
            }
            Picker("Always Open With", selection: Binding(get: { project.editorBundleID },
                                                          set: { id in model.library.updateProject(project.id) { $0.editorBundleID = id } })) {
                Text("Default (\(model.editorName(model.library.editorBundleID)))").tag(String?.none)
                Divider()
                ForEach(installedEditors, id: \.bundleID) { Text($0.name).tag(Optional($0.bundleID)) }
                if let id = project.editorBundleID, !installedEditors.contains(where: { $0.bundleID == id }) {
                    Text("\(model.editorName(id)) (not installed)").tag(Optional(id))
                }
            }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: project.path)]) }
            if installedTerminals.count > 1 {
                Menu("Open in Terminal") {
                    ForEach(installedTerminals, id: \.1) { t in Button(t.0) { model.openInTerminal(project, bundleID: t.1) } }
                }
            } else if let t = installedTerminals.first {
                Button("Open in Terminal") { model.openInTerminal(project, bundleID: t.1) }
            }
            if let info = model.git[project.id] {
                Divider()
                Button("Pull") { model.pull(project) }
                ForEach(info.baseBranches.filter { $0 != info.branch }, id: \.self) { b in
                    Button("Switch to \(b) and Pull") { model.switchBranch(project, to: b, pull: true) }
                }
                if let prev = info.previous, prev != info.branch {
                    Button("Switch Back to \(prev)") { model.switchBranch(project, to: prev, pull: false) }
                }
                Toggle("Auto-update", isOn: Binding(get: { project.autoUpdate },
                                                    set: { v in model.library.updateProject(project.id) { $0.autoUpdate = v } }))
            }
            Divider()
            Button(project.isFavorite ? "Remove from Favorites" : "Add to Favorites") {
                model.library.updateProject(project.id) { $0.isFavorite.toggle() }
            }
            Button(project.hidden == true ? "Unhide Project" : "Hide Project") {
                model.library.updateProject(project.id) { $0.hidden = $0.hidden == true ? nil : true }
            }
            Divider()
            Button("Rename…") { model.rename(project) }
            Button("Choose Icon…") { model.chooseIcon(project) }
            if project.iconFile != nil { Button("Use Default Icon") { model.resetIcon(project) } }
            Divider()
            // Keyboard/VoiceOver alternative to drag reordering.
            Button("Move Earlier") { if let previous { model.place(project.id, in: container, before: previous) } }
                .disabled(previous == nil)
            Button("Move Later") { if let next { model.place(project.id, in: container, before: next) } }
                .disabled(next == nil)
            Menu("Move to Group") {
                let current = model.library.group(containing: project.id)
                ForEach(model.library.groups.filter { $0.id != current }) { g in
                    Button(model.library.path(of: g.id)) { model.library.move(project.id, toGroup: g.id, before: nil) }
                }
            }
            Divider()
            Button("Remove from Launcher", role: .destructive) { model.remove(project) }
        }
    }
}

struct GitLine: View {
    let project: Project
    let info: GitInfo
    let alignment: HorizontalAlignment
    let showPull: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: alignment, spacing: 2) {
            HStack(spacing: 4) {
                Text(info.date, format: .relative(presentation: .named))
                Text("·")
                // The usual default branch would only repeat itself on every tile: show the hash there instead.
                if let b = info.branch, b != "main", b != "master" {
                    Text("\(Image(systemName: "arrow.triangle.branch"))\u{2009}\(b)").truncationMode(.middle)
                        .help("Branch \(b)").accessibilityLabel("Branch \(b)")
                } else {
                    Text(info.hash).monospaced()
                }
                if info.dirty {
                    Image(systemName: "circle.fill").font(.system(size: 6)).foregroundStyle(.orange)
                        .help("Uncommitted changes").accessibilityLabel("Uncommitted changes")
                }
                if info.ahead > 0 {
                    Text("↑\(info.ahead)").foregroundStyle(.orange).help("\(info.ahead) local commits not pushed yet")
                        .accessibilityLabel("\(info.ahead) commits to push")
                }
                if let n = model.behind[project.id], n > 0 {
                    Text("↓\(n)").foregroundStyle(Color.accentColor).help("\(n) new commits on the remote; click Pull to get them")
                        .accessibilityLabel("\(n) new commits to pull")
                }
                if let err = model.autoUpdateErrors[project.id] {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        .help("Auto-update failed: \(err)")
                        .accessibilityLabel("Auto-update failed")
                }
            }
            Text(info.subject).lineLimit(1).truncationMode(.tail)
            if showPull { PullButton(project: project).padding(.top, 2) }
        }
        .lineLimit(1) // truncate, never wrap letter by letter when squeezed
        .font(.caption2)
        .foregroundStyle(.secondary)
        .help("\(info.date.formatted(date: .abbreviated, time: .shortened)) · \(info.branch.map { "\($0) · " } ?? "")\(info.hash)\n\(info.subject)")
    }
}

extension TileSize {
    var icon: CGFloat { switch self { case .small: 40; case .medium: 56; case .large: 84 } }
    var listIcon: CGFloat { switch self { case .small: 24; case .medium: 32; case .large: 44 } }
    var minWidth: CGFloat { switch self { case .small: 150; case .medium: 170; case .large: 230 } }
    var minHeight: CGFloat { switch self { case .small: 110; case .medium: 130; case .large: 170 } }
}

struct ProjectIcon: View {
    let project: Project

    var body: some View {
        if let f = project.iconFile, let img = NSImage(contentsOf: Storage.iconsDir.appendingPathComponent(f)) {
            Image(nsImage: img).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 12))
        } else if project.type == .folder {
            Image(systemName: "folder.fill").resizable().scaledToFit().padding(4).foregroundStyle(.secondary)
        } else {
            let (bg, fg) = project.type.colors
            GeometryReader { geo in // label and corners scale with the tile size
                let w = geo.size.width
                RoundedRectangle(cornerRadius: w * 0.22)
                    .fill(bg.gradient)
                    .overlay(
                        Text(project.type.label)
                            .font(.system(size: w * 0.36, weight: .bold, design: .rounded))
                            .lineLimit(1)
                            .foregroundStyle(fg)
                            .minimumScaleFactor(0.3)
                            .padding(w * 0.07)
                    )
            }
            .accessibilityLabel("\(project.type.rawValue.capitalized) project")
        }
    }
}

extension ProjectType {
    var colors: (Color, Color) {
        switch self {
        case .typescript: (Color(red: 0.19, green: 0.47, blue: 0.78), .white)
        case .javascript: (Color(red: 0.97, green: 0.87, blue: 0.12), .black)
        case .java: (Color(red: 0.89, green: 0.45, blue: 0.13), .white)
        case .swift: (Color(red: 0.98, green: 0.33, blue: 0.2), .white)
        case .rust: (Color(red: 0.25, green: 0.2, blue: 0.18), .white)
        case .go: (Color(red: 0.0, green: 0.68, blue: 0.85), .white)
        case .elixir: (Color(red: 0.29, green: 0.17, blue: 0.4), .white)
        case .godot: (Color(red: 0.28, green: 0.55, blue: 0.75), .white)
        case .csharp: (Color(red: 0.41, green: 0.15, blue: 0.53), .white)
        case .python: (Color(red: 0.21, green: 0.45, blue: 0.65), Color(red: 1, green: 0.85, blue: 0.27))
        case .php: (Color(red: 0.47, green: 0.48, blue: 0.7), .white)
        case .ruby: (Color(red: 0.8, green: 0.1, blue: 0.1), .white)
        case .folder: (.gray, .white)
        }
    }
}

extension Theme {
    /// Two-stop gradient laid over the translucent window; nil = plain glass or classic.
    var gradient: [Color]? {
        switch self {
        case .glass, .classic: nil
        case .ocean: [Color(red: 0.0, green: 0.6, blue: 0.8), Color(red: 0.15, green: 0.25, blue: 0.75)]
        case .forest: [Color(red: 0.2, green: 0.65, blue: 0.4), Color(red: 0.05, green: 0.35, blue: 0.3)]
        case .sunset: [Color(red: 1.0, green: 0.6, blue: 0.25), Color(red: 0.85, green: 0.25, blue: 0.5)]
        case .grape: [Color(red: 0.6, green: 0.35, blue: 0.9), Color(red: 0.3, green: 0.2, blue: 0.7)]
        case .graphite: [Color(red: 0.45, green: 0.47, blue: 0.5), Color(red: 0.15, green: 0.16, blue: 0.18)]
        }
    }

    var accent: Color? { gradient?.first }
}

/// Glass-based themes: Liquid Glass tiles on macOS 26 (material on older systems). Classic: flat with a hover tint.
struct TileBackground: ViewModifier {
    let theme: Theme
    let hovered: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14)
        if theme != .classic {
            if #available(macOS 26, *) {
                content.glassEffect(.regular.interactive(), in: shape)
            } else {
                content.background(.regularMaterial, in: shape)
            }
        } else {
            content.background(shape.fill(hovered ? Color.primary.opacity(0.07) : .clear))
        }
    }
}

extension View {
    func themed(_ library: Library) -> some View {
        tint(library.theme.accent)
            .background {
                if library.theme != .classic {
                    // Translucent window so the desktop shows through behind the glass tiles.
                    VisualEffect().ignoresSafeArea()
                    if let colors = library.theme.gradient {
                        // Partly transparent so it works with both light and dark appearance.
                        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                            .opacity(0.45)
                            .ignoresSafeArea()
                    }
                }
            }
    }
}

struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .underWindowBackground
        v.blendingMode = .behindWindow
        v.state = .followsWindowActiveState
        return v
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct PullButton: View {
    let project: Project
    @Environment(AppModel.self) private var model

    var body: some View {
        let busy = model.pulling.contains(project.id), done = model.pulled.contains(project.id)
        Button {
            model.pull(project)
        } label: {
            HStack(spacing: 4) {
                if busy { ProgressView().controlSize(.mini) } else {
                    Image(systemName: done ? "checkmark.circle.fill" : "arrow.down.circle.fill")
                }
                Text(busy ? "Pulling…" : done ? "Up to date" : "Pull")
            }
            .font(.caption.weight(.medium))
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .tint(done ? .green : nil)
        .disabled(busy)
        .help(model.library.pullRebase ? "git pull --rebase" : "git pull --ff-only")
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let installed = installedEditors
        Form {
            Section("Appearance") {
                Picker("Style", selection: $model.library.theme) {
                    ForEach(Theme.allCases, id: \.self) { Text($0.rawValue) }
                }
                Picker("Appearance", selection: $model.library.appearance) {
                    ForEach(Appearance.allCases, id: \.self) { Text($0.rawValue) }
                }
                Picker("Layout", selection: $model.library.listView) {
                    Text("Tiles").tag(false)
                    Text("List").tag(true)
                }
                Picker("List columns", selection: $model.library.listColumns) {
                    ForEach(1...3, id: \.self) { Text("\($0)").tag($0) }
                }
                .disabled(!model.library.listView)
                Picker("Tile and icon size", selection: $model.library.tileSize) {
                    ForEach(TileSize.allCases, id: \.self) { Text($0.rawValue) }
                }
            }
            Section("Projects") {
                Picker("Open projects with", selection: $model.library.editorBundleID) {
                    ForEach(installed, id: \.bundleID) { Text($0.name).tag($0.bundleID) }
                    if !installed.contains(where: { $0.bundleID == model.library.editorBundleID }) {
                        Text("\(model.library.editorBundleID) (not installed)").tag(model.library.editorBundleID)
                    }
                }
                Picker("Order top-level groups by", selection: $model.library.groupsSort) {
                    ForEach(SortMode.allCases.filter { $0 != .type }, id: \.self) { Text($0.rawValue) }
                }
                .help("Subgroups follow their parent group's Sort by. Dragging a group switches its level to Custom.")
                Picker("Sort new groups by", selection: $model.library.defaultSort) {
                    ForEach(SortMode.allCases, id: \.self) { Text($0.rawValue) }
                }
            }
            Section("Git") {
                Picker("Pull button runs", selection: $model.library.pullRebase) {
                    Text("git pull --ff-only (never merges)").tag(false)
                    Text("git pull --rebase").tag(true)
                }
                Toggle("Read git status of all projects on launch", isOn: $model.library.refreshGitOnLaunch)
            }
            Section("Auto-update") {
                Toggle("Update projects automatically", isOn: $model.library.autoUpdateEnabled)
                Picker("Every", selection: $model.library.autoUpdateMinutes) {
                    ForEach([5, 15, 30, 60, 180], id: \.self) { Text($0 < 60 ? "\($0) minutes" : "\($0 / 60) hours").tag($0) }
                }
                .disabled(!model.library.autoUpdateEnabled)
                Picker("Action", selection: $model.library.autoUpdatePull) {
                    Text("Pull (uses the pull setting above)").tag(true)
                    Text("Fetch only, show new commits").tag(false)
                }
                .disabled(!model.library.autoUpdateEnabled)
                LabeledContent("Run now") {
                    Button("Update All") { model.autoUpdateNow() }
                }
                DisclosureGroup("Projects") {
                    ForEach(model.library.groups) { g in
                        ForEach(g.projects) { p in
                            Toggle(isOn: Binding(get: { p.autoUpdate },
                                                 set: { v in model.library.updateProject(p.id) { $0.autoUpdate = v } })) {
                                Text(p.name)
                                Text(model.library.path(of: g.id))
                            }
                        }
                    }
                }
            }
            Section("Data") {
                LabeledContent("Library") {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([Storage.dataFile]) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
    }
}
