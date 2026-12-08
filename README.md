# CodeWharf

<img src="Resources/icon-source.jpg" alt="CodeWharf icon" width="160" align="right">

A native macOS app (SwiftUI) that keeps all your local projects in one place: grouped, sorted, with their git status, and one click away from your editor or IDE.

![CodeWharf main window: favorites at the top, then nested groups (Work › Acme Corp › Platform) with a tile per project showing its type icon, last commit and a Pull button. Ocean theme, dark.](docs/screenshots/tiles-dark.png)

*Favorites on top, then your groups, nested as deep as you like. Every project shows its type, its last commit (time, short hash or feature branch, message), uncommitted changes (orange dot), commits you haven't pushed (↑1) and new commits waiting on the remote (↓3). One click opens it in your editor; one click on Pull updates it.*

## Download

Get `CodeWharf.zip` from the [latest release](https://github.com/JonasTebben/codewharf/releases/latest), unzip it and move `CodeWharf.app` to Applications.

The app is open source and ad-hoc signed, but not notarized by Apple. The first time you open it, macOS blocks it: open **System Settings → Privacy & Security** and click **Open Anyway** (or run `xattr -dr com.apple.quarantine /Applications/CodeWharf.app`). You can also [build it yourself](#build--install).

## Features

### Organize

- **Nested groups** with no depth limit (e.g. `Work/Client/Team`, `Private`). Open/closed state is saved.
- **Favorites** at the top, with their own order.
- **Custom names** (right-click → *Rename…*); the folder name is the default.
- **Icons** by project type (TypeScript, JavaScript, Java, Swift, Rust, Go, Elixir, Godot, C#, Python, PHP, Ruby) or any image you choose.
- **Hide** groups and projects you rarely need (right-click → *Hide*). The eye button in the toolbar shows them again, dimmed, so you can unhide them.

![Small tiles with "Show Hidden" on: the hidden project "dotfiles" and the hidden group "Archive" appear dimmed, the hidden group with an eye-slash icon. The Work and Open Source groups are collapsed and show their project counts.](docs/screenshots/hidden-small-dark.png)

*Small tiles with **Show Hidden** on: the hidden project `dotfiles` and the hidden group `Archive` appear dimmed. Collapsed groups show how many projects they contain.*

### Find

- **Search** (⌘F) filters all projects by name or path, recently opened first. Return opens the top hit, Esc clears the search.

![Search for "app" in the dark Ocean theme: two hits, ios-app on the branch feat/widgets with uncommitted changes, and android-app.](docs/screenshots/search-dark.png)

### Sort and arrange

- **Sort** each group and Favorites by name, recently opened, recently updated (last commit), type, or your own order.
- **Subgroups follow their parent's sort**, using the newest project inside them, so the subgroup you just worked in comes first.
- **Drag & drop**: tiles move live while you drag and land exactly where they are shown. Drag projects into another group or into Favorites; drag group headers to reorder groups or move them to another level; drop folders from Finder to add them.
- **Without a mouse**: right-click → *Move Earlier/Later*, *Move to Group*, *Move Up/Down*, *Move Into*.

### Add projects

- **Add a folder that is not a git repo** and CodeWharf searches up to 4 levels deep for repos, then lets you tick which ones to add (repos already added are left out). Optionally the folders in between become subgroups, e.g. adding `Work` creates `Client › Team` with `api-service` inside.

### Git

- **Last commit** under each project: relative time, short hash and message. On a branch other than `main`/`master` the branch name takes the hash's place.
- **Uncommitted changes** show as an orange dot, **unpushed commits** as ↑N. Both are re-read whenever you switch back to CodeWharf.
- **One-click Pull** (`--ff-only` by default, so it never creates merge commits; `--rebase` in Settings, which stashes uncommitted changes and reapplies them). A branch without an upstream, or whose upstream was deleted after a merge, is skipped instead of reported as an error.
- **Switch to main, master or develop and pull** from the context menu, and **Switch Back** to the branch you were on before. Git itself remembers that branch, so it also works after switching in a terminal or editor.
- **Fetch All** with progress, showing how many commits are waiting (↓N) without touching your files.
- **Auto-update**: pull or fetch all projects periodically (default every 15 minutes); turn it off per project.

### Look

- **Tiles or list** (1–3 columns), **three tile sizes**, seven themes (Glass, Classic, Ocean, Forest, Sunset, Grape, Graphite) and System/Light/Dark appearance.

![List view with two columns in the Ocean theme, light appearance: each row shows the icon, name, path, last commit and a Pull button.](docs/screenshots/list-light.png)

*List view with two columns: name, path and last commit per row.*

![Large tiles in the Ocean theme, light appearance, with Favorites collapsed: ios-app on a feature branch with uncommitted changes, billing-service with one unpushed commit (↑1), api-gateway three commits behind (↓3).](docs/screenshots/large-light.png)

*Large tiles, with the git state at a glance.*

### Keyboard and accessibility

- **Shortcuts** for search, new group, tiles/list, tile size, show hidden, fetch all and pull all, plus *pull* and *hide* for the project or group under the pointer. See and change them under **Help → Keyboard Shortcuts…**.
- **VoiceOver**: every project is one element with its name, type, last commit and state (favorite, hidden, folder missing), with actions for *Pull*, *Favorite* and *Hide*. Group headers are headings, so the rotor jumps between groups.
- **Full keyboard access**: Tab to a project, Return or Space opens it.
- **Reduce Motion** turns off the sliding animations while dragging.

### Settings

- Editor or IDE to open projects with: VS Code, Cursor, Kiro, Zed, all JetBrains IDEs, Xcode, Sublime Text and more, whichever are installed.
- **Per-project editor**: right-click → *Always Open With* to open a project in a different editor than the default (e.g. a Java service in IntelliJ IDEA, everything else in VS Code); *Default* switches back. Right-click → *Open With* opens it once in another editor, *Open in Terminal* in Terminal, iTerm, Ghostty, Warp, WezTerm or Kitty, whichever are installed.
- Pull strategy, sort order for new groups and top-level groups, git refresh on launch, auto-update interval and per-project switches.

<p>
  <img src="docs/screenshots/settings-light.png" alt="Settings window with sections Appearance, Projects, Git, Auto-update and Data." width="380">
  <img src="docs/screenshots/shortcuts-light.png" alt="Keyboard Shortcuts window listing the shortcuts by menu: File, View, Git, and actions while pointing at a project or group." width="380">
</p>

*Settings (⌘,) and Help → Keyboard Shortcuts.*

All screenshots show a fictional demo setup made by `scripts/make-showcase.py`.

## VS Code extension

[CodeWharf for VS Code](https://github.com/JonasTebben/codewharf-vscode) brings the core of the app into a VS Code tab (on any platform) and reads the same `library.json` format.

## Requirements

- macOS 14 Sonoma or later (Liquid Glass tiles on macOS 26, a material fallback before)
- The download is for Apple Silicon; on Intel Macs build it yourself
- Xcode or just the Command Line Tools (`xcode-select --install`) to build
- `git` at `/usr/bin/git`

## Build & install

```sh
./build.sh            # builds build/CodeWharf.app (runs the self-test first)
./build.sh --install  # also copies it to /Applications
```

`build.sh` uses SwiftPM's native build system, because the default one needs a full Xcode installation.

## Development

```sh
swift run --build-system native SelfTest   # assert-based tests for the core logic
CODEWHARF_DATA_DIR=/tmp/cw swift run --build-system native CodeWharf   # run against a throwaway library
```

- `Sources/LauncherCore` – model, sorting, storage and git helpers (no UI)
- `Sources/CodeWharf` – the SwiftUI app
- `Sources/SelfTest` – tests for `LauncherCore` (XCTest isn't available with the Command Line Tools alone)

`python3 scripts/make-showcase.py /tmp/cw-demo` builds the demo projects (real git repos under `/Users/Shared/CodeWharf-Showcase`) used for the screenshots.

The icon is cut out of `Resources/icon-source.jpg`; after replacing that image run `scripts/make-icns.sh`.

## Data & privacy

Everything stays on your Mac. Data lives in `~/Library/Application Support/CodeWharf/` (`library.json` and custom `icons/`).
If `library.json` can't be read, the app renames it to `library.json.broken-<timestamp>` and starts empty, so the old file is never overwritten.

CodeWharf runs `git log`, `git status`, `git fetch`, `git pull` and `git switch` in the folders you add, using your existing git credentials; it never prompts for passwords.

## License

[MIT](LICENSE). Visual Studio Code, IntelliJ IDEA and the other editors mentioned are trademarks of their respective owners; CodeWharf is not affiliated with any of them.
