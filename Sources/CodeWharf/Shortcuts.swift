import AppKit
import LauncherCore
import SwiftUI

/// Commands with user-configurable shortcuts (Help → Keyboard Shortcuts…).
enum ShortcutAction: String, CaseIterable, Identifiable {
    case newGroup, find, showTiles, showList, largerTiles, smallerTiles, toggleShowHidden, fetchAll, pullAll
    case pullHovered, toggleHidden

    enum Place: String, CaseIterable {
        case file = "File", view = "View", git = "Git"
        /// Keyboard only: acting on whatever is under the pointer makes no sense in the menu bar.
        case pointer = "While pointing at a project or group"
    }

    var id: String { rawValue }

    var place: Place {
        switch self {
        case .newGroup: .file
        case .find, .showTiles, .showList, .largerTiles, .smallerTiles, .toggleShowHidden: .view
        case .fetchAll, .pullAll: .git
        case .pullHovered, .toggleHidden: .pointer
        }
    }

    var title: String {
        switch self {
        case .newGroup: "New Group…"
        case .find: "Search Projects"
        case .showTiles: "as Tiles"
        case .showList: "as List"
        case .largerTiles: "Larger Tiles"
        case .smallerTiles: "Smaller Tiles"
        case .toggleShowHidden: "Show Hidden"
        case .fetchAll: "Fetch All"
        case .pullAll: "Pull All"
        case .pullHovered: "Pull Project"
        case .toggleHidden: "Hide/Unhide Project or Group"
        }
    }

    var defaultShortcut: Shortcut {
        let cmd = NSEvent.ModifierFlags.command.rawValue, shift = NSEvent.ModifierFlags.shift.rawValue
        return switch self {
        case .newGroup: Shortcut(key: "n", modifiers: cmd)
        case .find: Shortcut(key: "f", modifiers: cmd)
        case .showTiles: Shortcut(key: "1", modifiers: cmd)
        case .showList: Shortcut(key: "2", modifiers: cmd)
        case .largerTiles: Shortcut(key: "=", modifiers: cmd)
        case .smallerTiles: Shortcut(key: "-", modifiers: cmd)
        case .toggleShowHidden: Shortcut(key: ".", modifiers: cmd | shift) // like Finder's "show hidden files"
        case .fetchAll: Shortcut(key: "r", modifiers: cmd)
        case .pullAll: Shortcut(key: "p", modifiers: cmd | shift)
        case .pullHovered: Shortcut(key: "p", modifiers: cmd)
        case .toggleHidden: Shortcut(key: "h", modifiers: cmd | shift)
        }
    }
}

extension Library {
    /// The user's shortcut, else the default; nil when the user removed it.
    func shortcut(for a: ShortcutAction) -> Shortcut? {
        let s = shortcuts[a.rawValue] ?? a.defaultShortcut
        return s.key.isEmpty ? nil : s
    }

    /// Assigning a shortcut takes it away from any other action that had it.
    mutating func setShortcut(_ s: Shortcut?, for a: ShortcutAction) {
        if let s {
            for other in ShortcutAction.allCases where other != a && shortcut(for: other) == s {
                shortcuts[other.rawValue] = Shortcut(key: "", modifiers: 0)
            }
        }
        shortcuts[a.rawValue] = s ?? Shortcut(key: "", modifiers: 0)
    }
}

extension Shortcut {
    private var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }

    var display: String {
        let mods = [(NSEvent.ModifierFlags.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return mods.filter { flags.contains($0.0) }.map(\.1).joined() + (key == " " ? "Space" : key.uppercased())
    }

    var keyboardShortcut: KeyboardShortcut? {
        guard let c = key.first else { return nil }
        var m: EventModifiers = []
        if flags.contains(.command) { m.insert(.command) }
        if flags.contains(.shift) { m.insert(.shift) }
        if flags.contains(.option) { m.insert(.option) }
        if flags.contains(.control) { m.insert(.control) }
        return KeyboardShortcut(KeyEquivalent(c), modifiers: m)
    }

    /// nil for keys that can't be a shortcut here: no ⌘/⌃, or no printable character.
    init?(event e: NSEvent) {
        let mods = e.modifierFlags.intersection([.command, .shift, .option, .control])
        // Unshifted character, so ⌘⇧. is stored as "." and not ">".
        guard !mods.isDisjoint(with: [.command, .control]),
              let c = e.characters(byApplyingModifiers: [])?.lowercased(), c.count == 1,
              c.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else { return nil }
        self.init(key: c, modifiers: mods.rawValue)
    }
}

private let repo = URL(string: "https://github.com/JonasTebben/codewharf")!

struct AppCommands: Commands {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    @ViewBuilder private func buttons(_ place: ShortcutAction.Place) -> some View {
        ForEach(ShortcutAction.allCases.filter { $0.place == place }) { a in
            Button(a == .toggleShowHidden && model.library.showHidden ? "Don't Show Hidden" : a.title) { model.perform(a) }
                .keyboardShortcut(model.library.shortcut(for: a)?.keyboardShortcut)
                .disabled(!model.canPerform(a))
        }
    }

    var body: some Commands {
        CommandGroup(replacing: .newItem) { buttons(.file) }
        CommandGroup(before: .toolbar) {
            buttons(.view)
            Divider()
        }
        CommandMenu("Git") { buttons(.git) }
        CommandGroup(replacing: .help) {
            Button("Keyboard Shortcuts…") { openWindow(id: "shortcuts") }
            Divider()
            Link("CodeWharf on GitHub", destination: repo)
            Link("Release Notes", destination: repo.appendingPathComponent("releases"))
            Link("Report an Issue…", destination: repo.appendingPathComponent("issues/new"))
        }
    }
}

struct ShortcutsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            ForEach(ShortcutAction.Place.allCases, id: \.self) { place in
                Section(place.rawValue) {
                    ForEach(ShortcutAction.allCases.filter { $0.place == place }) { a in
                        LabeledContent(a.title) {
                            Button(model.recording == a ? "Type shortcut…" : model.library.shortcut(for: a)?.display ?? "None") {
                                model.recording = model.recording == a ? nil : a
                            }
                            .frame(minWidth: 120)
                            .accessibilityHint("Click, then press the new key combination")
                        }
                    }
                }
            }
            Section {
                Button("Restore Defaults") { model.library.shortcuts = [:] }
            } footer: {
                Text("Click a shortcut, then press the new keys (with ⌘ or ⌃). Esc cancels, Delete removes the shortcut.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .onDisappear { model.recording = nil }
    }
}
