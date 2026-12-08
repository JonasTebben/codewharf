import Foundation
import LauncherCore

let fm = FileManager.default
let tmp = fm.temporaryDirectory.appendingPathComponent("codewharf-selftest-\(UUID())")
defer { try? fm.removeItem(at: tmp) }

func folder(_ name: String, _ files: [String]) -> String {
    let url = tmp.appendingPathComponent(name)
    try! fm.createDirectory(at: url, withIntermediateDirectories: true)
    for f in files { fm.createFile(atPath: url.appendingPathComponent(f).path, contents: nil) }
    return url.path
}

// Type detection
assert(ProjectType.detect(at: folder("ts", ["package.json", "tsconfig.json"])) == .typescript)
assert(ProjectType.detect(at: folder("js", ["package.json"])) == .javascript)
assert(ProjectType.detect(at: folder("java", ["pom.xml", "package.json"])) == .java)
assert(ProjectType.detect(at: folder("cs", ["App.csproj"])) == .csharp)
assert(ProjectType.detect(at: folder("plain", ["notes.md"])) == .folder)
assert(ProjectType.detect(at: tmp.appendingPathComponent("missing").path) == .folder)

// Names
var a = Project(path: folder("alpha", [])), b = Project(path: folder("beta", [])), c = Project(path: folder("Gamma", []))
assert(a.name == "alpha")
c.customName = "aardvark"
assert(c.name == "aardvark")
c.customName = ""
assert(c.name == "Gamma")

// Sorting
a.lastOpened = Date(timeIntervalSince1970: 100)
b.lastOpened = Date(timeIntervalSince1970: 200)
var g = ProjectGroup(name: "G")
g.projects = [c, b, a]
assert(g.displayed().map(\.name) == ["alpha", "beta", "Gamma"])
g.sort = .recent
assert(g.displayed().map(\.name) == ["beta", "alpha", "Gamma"])
g.projects[0].lastCommit = Date(timeIntervalSince1970: 300) // Gamma: newest commit
g.sort = .updated
assert(g.displayed().map(\.name) == ["Gamma", "beta", "alpha"])
var tg = ProjectGroup(name: "T")
tg.sort = .type
tg.projects = [Project(path: folder("plain", [])), Project(path: folder("ts", [])), Project(path: folder("java", [])),
               Project(path: folder("js", []))]
// The folders were created with marker files above; plain folders go last
assert(tg.displayed().map(\.type) == [.java, .javascript, .typescript, .folder])

// Favorites and moving
var lib = Library()
lib.groups = [g, ProjectGroup(name: "Other")]
lib.updateProject(c.id) { $0.isFavorite = true }
assert(lib.favorites.map(\.id) == [c.id])

lib.groups[0].sort = .name // alpha, beta, Gamma
lib.move(a.id, toGroup: g.id, before: c.id) // forward: lands after Gamma
assert(lib.groups[0].sort == .custom)
assert(lib.groups[0].projects.map(\.name) == ["beta", "Gamma", "alpha"])
lib.move(a.id, toGroup: g.id, before: b.id) // backward: lands before beta
assert(lib.groups[0].projects.map(\.name) == ["alpha", "beta", "Gamma"])
lib.move(b.id, toGroup: lib.groups[1].id, before: nil) // to another group
assert(lib.groups[0].projects.map(\.name) == ["alpha", "Gamma"])
assert(lib.groups[1].projects.map(\.name) == ["beta"])

// Favorites order
var favLib = Library()
var fg = ProjectGroup(name: "F")
let f1 = Project(path: folder("f1", [])), f2 = Project(path: folder("f2", [])), f3 = Project(path: folder("f3", []))
fg.projects = [f1, f2, f3]
favLib.groups = [fg]
favLib.updateProject(f1.id) { $0.isFavorite = true }
favLib.updateProject(f2.id) { $0.isFavorite = true }
favLib.moveFavorite(f3.id, before: f1.id) // drop a non-favorite in front of f1
assert(favLib.favoritesSort == .custom)
assert(favLib.favorites.map(\.name) == ["f3", "f1", "f2"])
favLib.moveFavorite(f3.id, before: f2.id) // forward: lands after f2
assert(favLib.favorites.map(\.name) == ["f1", "f2", "f3"])
favLib.updateProject(f1.id) { $0.isFavorite = false }
assert(favLib.favorites.map(\.name) == ["f2", "f3"])
// Older files without the favorites keys still load
assert((try? JSONDecoder().decode(Library.self, from: Data(#"{"groups":[]}"#.utf8))) != nil)

// Nested groups: Business/Client/Team
var tree = Library()
let biz = ProjectGroup(name: "Business"), client = ProjectGroup(name: "Client", parentID: biz.id)
var team = ProjectGroup(name: "Team", parentID: client.id)
team.projects = [Project(path: folder("api-service", []))]
let priv = ProjectGroup(name: "Private")
tree.groups = [biz, client, team, priv]
assert(tree.path(of: team.id) == "Business/Client/Team")
assert(tree.children(of: nil).map(\.name) == ["Business", "Private"])
tree.moveGroup(biz.id, toParent: team.id) // cycle: refused
assert(tree.groups[0].parentID == nil)
tree.moveGroup(client.id, toParent: priv.id)
assert(tree.path(of: team.id) == "Private/Client/Team")
// Group drag & drop: reorder among siblings, change level, no cycles
var glib = Library()
let ga = ProjectGroup(name: "A"), gb = ProjectGroup(name: "B"), gc = ProjectGroup(name: "C", parentID: ga.id)
glib.groups = [gb, gc, ga]
assert(glib.children(of: nil).map(\.name) == ["A", "B"]) // by name
glib.placeGroup(gb.id, before: ga.id, parent: nil)
assert(glib.groupsSort == .custom && glib.children(of: nil).map(\.name) == ["B", "A"])
glib.placeGroup(gb.id, before: ga.id, parent: nil) // forward: lands after A
assert(glib.children(of: nil).map(\.name) == ["A", "B"])
glib.placeGroup(gb.id, before: ga.id, parent: nil) // backward again
assert(glib.children(of: nil).map(\.name) == ["B", "A"])
glib.placeGroup(gb.id, before: gc.id, parent: nil) // onto a subgroup's header: joins that level
assert(glib.path(of: gb.id) == "A/B" && glib.children(of: ga.id).map(\.name) == ["B", "C"])
glib.placeGroup(gc.id, before: nil, parent: nil) // to the top level, at the end
assert(glib.children(of: nil).map(\.name) == ["A", "C"])
glib.placeGroup(ga.id, before: nil, parent: gb.id) // into its own child: refused
// Subgroups follow the parent's sort; "recent" uses the newest project anywhere inside
var rlib = Library()
var top = ProjectGroup(name: "Top"); top.sort = .recent
var old = ProjectGroup(name: "Aaa", parentID: top.id), zgroup = ProjectGroup(name: "Zzz", parentID: top.id)
var leaf = ProjectGroup(name: "Leaf", parentID: zgroup.id)
old.projects = [Project(path: folder("r1", []))]
var opened = Project(path: folder("r2", [])); opened.lastOpened = Date()
leaf.projects = [opened]
rlib.groups = [top, old, zgroup, leaf]
assert(rlib.children(of: top.id).map(\.name) == ["Zzz", "Aaa"])
rlib.placeGroup(old.id, before: zgroup.id, parent: nil) // dragging freezes what was shown, then moves
assert(rlib.groups[0].sort == .custom && rlib.children(of: top.id).map(\.name) == ["Aaa", "Zzz"])
assert(glib.groups.first { $0.id == ga.id }?.parentID == nil)
tree.updateGroup(priv.id) { $0.hidden = true }
assert(tree.visibleChildren(of: nil).map(\.name) == ["Business"] && tree.children(of: nil).count == 2)
tree.showHidden = true
assert(tree.visibleChildren(of: nil).count == 2)
tree.showHidden = false
let apiID = tree.groups[2].projects[0].id
assert(tree.hasHidden && tree.visible(tree.groups[2].projects).count == 1)
tree.updateProject(apiID) { $0.hidden = true }
assert(tree.visible(tree.groups[2].projects).isEmpty)
assert(tree.removeGroup(priv.id).count == 1)
assert(tree.groups.map(\.name) == ["Business"])

// Persistence round trip; broken files are kept aside, not overwritten
let file = tmp.appendingPathComponent("lib.json")
lib.shortcuts["fetchAll"] = Shortcut(key: "f", modifiers: 1 << 20)
let editorProject = lib.groups[0].projects[0].id
lib.updateProject(editorProject) { $0.editorBundleID = "com.example.editor" }
try! Storage.save(lib, to: file)
assert(Storage.load(from: file).shortcuts["fetchAll"] == Shortcut(key: "f", modifiers: 1 << 20))
assert(Storage.load(from: file).project(editorProject)?.editorBundleID == "com.example.editor")
lib.updateProject(editorProject) { $0.editorBundleID = nil }
try! Storage.save(lib, to: file)
assert(Storage.load(from: file).groups.map(\.projects.count) == [2, 1])
try! Data("garbage".utf8).write(to: file)
assert(Storage.load(from: file).groups.isEmpty)
assert(!fm.fileExists(atPath: file.path))
assert(try! fm.contentsOfDirectory(atPath: tmp.path).contains { $0.hasPrefix("lib.json.broken-") })

// Git
assert(GitInfo.parse("1700000000\tabc1234\tFix: tabs\tin subject") == GitInfo(date: Date(timeIntervalSince1970: 1700000000), hash: "abc1234", subject: "Fix: tabs\tin subject"))
assert(GitInfo.parse("fatal: not a git repository") == nil)
let repo = folder("repo", ["README.md"])
assert(Git.lastCommit(at: repo) == nil)
try! Git.run(["init", "-q"], in: repo)
try! Git.run(["add", "."], in: repo)
try! Git.run(["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "first commit"], in: repo)
let info = Git.lastCommit(at: repo)
assert(info?.subject == "first commit" && info?.hash.count ?? 0 >= 7)
assert(info?.branch != nil && info?.dirty == false && info?.ahead == 0)
fm.createFile(atPath: repo + "/new.txt", contents: nil)
assert(Git.lastCommit(at: repo)?.dirty == true)
var st = GitInfo(date: Date(), hash: "abc", subject: "")
st.applyStatus("# branch.oid abc\n# branch.head (detached)\n# branch.upstream origin/main\n# branch.ab +3 -1\n")
assert(st.branch == nil && st.ahead == 3 && !st.dirty)

assert(Git.behind(at: repo) == nil) // no upstream
try! Git.pull(at: repo) // no upstream: no error
try! Git.run(["branch", "gone"], in: repo)
let clone = repo + "-clone"
try! Git.run(["clone", "-q", "-b", "gone", repo, clone], in: repo)
try! Git.run(["branch", "-D", "gone"], in: repo)
try! Git.pull(at: clone) // upstream branch deleted on the remote: no error
try! Git.pull(at: clone, rebase: true)
let dirty = repo + "-dirty"
try! Git.run(["clone", "-q", repo, dirty], in: repo)
try! Git.run(["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "second", "--allow-empty"], in: repo)
try! "local".write(toFile: dirty + "/README.md", atomically: true, encoding: .utf8)
try! Git.pull(at: dirty, rebase: true) // uncommitted changes: stashed and reapplied
assert(Git.lastCommit(at: dirty)?.subject == "second" && (try! String(contentsOfFile: dirty + "/README.md")) == "local")
try! "remote".write(toFile: repo + "/README.md", atomically: true, encoding: .utf8)
try! Git.run(["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qam", "third"], in: repo)
do { try Git.pull(at: dirty, rebase: true); assertionFailure("conflicting autostash must throw") } catch {}
assert(try! Git.run(["stash", "list"], in: dirty).output.contains("autostash")) // local change kept in the stash
try! Git.run(["remote", "set-url", "origin", clone + "-missing"], in: clone)
let sw = repo + "-switch"
try! Git.run(["clone", "-q", repo, sw], in: repo)
let start = Git.lastCommit(at: sw)!.branch! // main or master, depending on git's config
assert(Git.lastCommit(at: sw)?.baseBranches == [start] && Git.lastCommit(at: sw)?.previous == nil)
try! Git.run(["switch", "-qc", "feature"], in: sw)
try! Git.run(["branch", "develop"], in: sw)
assert(Git.lastCommit(at: sw)?.baseBranches == [start, "develop"])
fm.createFile(atPath: sw + "/wip.txt", contents: nil)
try! Git.switchBranch(at: sw, to: "develop") // uncommitted changes come along
assert(Git.lastCommit(at: sw)?.branch == "develop" && Git.lastCommit(at: sw)?.previous == "feature")
try! Git.switchBranch(at: sw, to: "feature")
assert(Git.lastCommit(at: sw)?.previous == "develop")
assert((try? Git.switchBranch(at: sw, to: "nope")) == nil)
assert((try? Git.pull(at: clone)) == nil) // real failures still throw

// Search: name or path, case-insensitive, recently opened first, hidden only while shown
var sl = Library()
var sg = ProjectGroup(name: "S")
var p1 = Project(path: "/x/Alpha"); p1.lastOpened = Date(timeIntervalSince1970: 1)
var p2 = Project(path: "/x/alphabet"); p2.lastOpened = Date(timeIntervalSince1970: 2)
var p3 = Project(path: "/y/beta"); p3.hidden = true
sg.projects = [p1, p2, p3]
sl.groups = [sg]
assert(sl.search("ALPHA").map(\.path) == ["/x/alphabet", "/x/Alpha"])
assert(sl.search("/y/").isEmpty)
sl.showHidden = true
assert(sl.search("/y/").map(\.path) == ["/y/beta"])

// Workspace folder containing repos
let ws = folder("workspace", ["notes.md"])
try! fm.createDirectory(atPath: ws + "/b-repo/.git", withIntermediateDirectories: true)
try! fm.createDirectory(atPath: ws + "/a-repo/.git", withIntermediateDirectories: true)
try! fm.createDirectory(atPath: ws + "/plain", withIntermediateDirectories: true)
fm.createFile(atPath: ws + "/worktree/.git", contents: nil) // worktree: .git is a file
try! fm.createDirectory(atPath: ws + "/worktree", withIntermediateDirectories: true)
let deep = ws + "/plain/one/two/deep-repo"
try! fm.createDirectory(atPath: deep + "/.git", withIntermediateDirectories: true)
try! fm.createDirectory(atPath: ws + "/plain/one/two/three/too-deep/.git", withIntermediateDirectories: true)
try! fm.createDirectory(atPath: ws + "/a-repo/nested/.git", withIntermediateDirectories: true) // inside a repo: ignored
try! fm.createDirectory(atPath: ws + "/node_modules/pkg/.git", withIntermediateDirectories: true)
assert(Git.subprojects(in: ws).map { String($0.dropFirst(ws.count + 1)) }
       == ["a-repo", "b-repo", "plain/one/two/deep-repo"])

// Groups from folder structure: reuses existing subgroups
var gl = Library()
let root = ProjectGroup(name: "Business")
gl.groups = [root]
let teamID = gl.ensureGroupPath(["Client", "Team"], under: root.id)
assert(gl.path(of: teamID) == "Business/Client/Team")
assert(gl.ensureGroupPath(["Client", "Team"], under: root.id) == teamID)
assert(gl.groups.count == 3)
assert(gl.ensureGroupPath([], under: root.id) == root.id)

// Auto-update flag: default on, survives a round trip, old files without the key decode as on
var au = Project(path: repo)
assert(au.autoUpdate)
au.autoUpdate = false
let auData = try! JSONEncoder().encode(au)
assert(try! JSONDecoder().decode(Project.self, from: auData).autoUpdate == false)
let legacy = #"{"id":"\#(UUID())","path":"/x","isFavorite":false,"type":"folder"}"#
assert(try! JSONDecoder().decode(Project.self, from: Data(legacy.utf8)).autoUpdate)

// Data migration from the old app name: moves once, never overwrites
let legacyDir = tmp.appendingPathComponent("legacy"), newDir = tmp.appendingPathComponent("new")
try! fm.createDirectory(at: legacyDir, withIntermediateDirectories: true)
try! Storage.save(lib, to: legacyDir.appendingPathComponent("library.json"))
Storage.migrateLegacyData(from: legacyDir, to: newDir)
assert(fm.fileExists(atPath: newDir.appendingPathComponent("library.json").path) && !fm.fileExists(atPath: legacyDir.path))
try! fm.createDirectory(at: legacyDir, withIntermediateDirectories: true)
Storage.migrateLegacyData(from: legacyDir, to: newDir) // target exists: leave both alone
assert(fm.fileExists(atPath: legacyDir.path))

print("SelfTest passed")
