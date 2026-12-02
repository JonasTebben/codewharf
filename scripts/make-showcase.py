"""Builds a fictional showcase tree with real git repos and a CodeWharf library for the README screenshots.

usage: python3 scripts/make-showcase.py <data dir> [setting=value ...]
       e.g. appearance=Light listView=true tileSize=Small showHidden=true collapse=Work
then:  CODEWHARF_DATA_DIR=<data dir> build/CodeWharf.app/Contents/MacOS/CodeWharf
Projects → Fetch All shows the ↓N counts of the two repos whose remote is ahead.
"""
import json, os, shutil, subprocess, sys, time, uuid
from datetime import datetime, timezone

ROOT = "/Users/Shared/CodeWharf-Showcase"
REMOTES = ROOT + "/.remotes"
DATA = sys.argv[1]  # CODEWHARF_DATA_DIR
HIDDEN_GROUPS, HIDDEN_PROJECTS = {"Archive"}, {"dotfiles"}
NOW = time.time()
H, D = 3600, 86400

def git(cwd, *args, when=None):
    env = dict(os.environ, GIT_AUTHOR_NAME="Demo Dev", GIT_AUTHOR_EMAIL="demo@example.com",
               GIT_COMMITTER_NAME="Demo Dev", GIT_COMMITTER_EMAIL="demo@example.com")
    if when is not None:
        env["GIT_AUTHOR_DATE"] = env["GIT_COMMITTER_DATE"] = f"@{int(when)} +0000"
    subprocess.run(["git", *args], cwd=cwd, env=env, check=True, capture_output=True)

def commit(repo, msg, ago, n):
    with open(os.path.join(repo, "CHANGELOG.md"), "a") as f:
        f.write(f"- {msg}\n")
    git(repo, "add", "-A")
    git(repo, "commit", "-m", msg, when=NOW - ago - n)

# (group path, name, marker files, commits newest-first as (message, seconds ago), favorite, behind)
P = [
    ("Work/Acme Corp/Platform", "api-gateway", ["go.mod"], [("feat: rate limiting per API key", 2*H), ("chore: bump Go to 1.23", 3*D)], True, 3),
    ("Work/Acme Corp/Platform", "billing-service", ["pom.xml"], [("fix: round VAT per line item", 5*H), ("feat: SEPA direct debit", 6*D)], False, 0),
    ("Work/Acme Corp/Platform", "web-dashboard", ["package.json", "tsconfig.json"], [("feat: dark mode for charts", 40*60), ("refactor: split settings page", 2*D)], True, 1),
    ("Work/Acme Corp/Mobile", "ios-app", ["Package.swift"], [("feat: widgets for order status", 1*D), ("fix: crash on empty cart", 4*D)], False, 0),
    ("Work/Acme Corp/Mobile", "android-app", ["build.gradle.kts"], [("chore: target SDK 35", 2*D), ("feat: biometric login", 9*D)], False, 0),
    ("Work/Globex/Data", "data-pipeline", ["pyproject.toml"], [("perf: parallel Parquet export", 3*H), ("feat: nightly backfill job", 5*D)], False, 0),
    ("Work/Globex/Data", "ml-models", ["requirements.txt"], [("feat: retrain churn model", 8*D), ("docs: model cards", 20*D)], False, 0),
    ("Open Source", "fast-grep", ["Cargo.toml"], [("release: v0.9.0", 12*H), ("feat: --json output", 7*D)], False, 0),
    ("Open Source", "chat-server", ["mix.exs"], [("feat: presence tracking", 4*D), ("test: channel edge cases", 11*D)], False, 0),
    ("Open Source", "blog-engine", ["composer.json"], [("fix: RSS dates in UTC", 30*D), ("feat: tag pages", 60*D)], False, 0),
    ("Open Source", "markdown-gem", ["Gemfile"], [("chore: Ruby 3.4", 45*D), ("feat: footnotes", 90*D)], False, 0),
    ("Private", "space-shooter", ["project.godot"], [("feat: boss fight in level 3", 6*H), ("art: new ship sprites", 3*D)], True, 0),
    ("Private", "personal-site", ["package.json"], [("post: notes from the conference", 2*D), ("style: new typography", 15*D)], False, 0),
    ("Private", "invoice-tool", ["Invoices.csproj"], [("feat: PDF export", 10*D), ("fix: currency format", 25*D)], False, 0),
    ("Private", "dotfiles", [], [("zsh: faster prompt", 1*D), ("git: aliases", 40*D)], False, 0),
    ("Archive", "old-website", ["package.json"], [("chore: archive", 400*D), ("feat: guestbook", 900*D)], False, 0),
]
# Working-tree states shown on the tiles: a feature branch, uncommitted changes (orange dot), unpushed commits (↑N).
BRANCH = {"ios-app": "feat/widgets", "data-pipeline": "perf/parquet"}
DIRTY = {"web-dashboard", "space-shooter", "ios-app"}
AHEAD = {"billing-service": [("feat: payment reminders", 25 * 60)]}

TYPES = {"go.mod": "go", "pom.xml": "java", "tsconfig.json": "typescript", "Package.swift": "swift",
         "build.gradle.kts": "java", "pyproject.toml": "python", "requirements.txt": "python", "Cargo.toml": "rust",
         "mix.exs": "elixir", "composer.json": "php", "Gemfile": "ruby", "project.godot": "godot",
         "Invoices.csproj": "csharp", "package.json": "javascript"}

shutil.rmtree(ROOT, ignore_errors=True)
os.makedirs(REMOTES)
groups = {}  # path -> group dict

def group(path):
    if path in groups:
        return groups[path]
    parent = path.rsplit("/", 1)[0] if "/" in path else None
    g = {"id": str(uuid.uuid4()).upper(), "name": path.rsplit("/", 1)[-1], "collapsed": False, "sort": "Name", "projects": []}
    if g["name"] in HIDDEN_GROUPS:
        g["hidden"] = True
    if parent:
        g["parentID"] = group(parent)["id"]
    groups[path] = g
    return g

def iso(t):
    return datetime.fromtimestamp(t, timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

for i, (gpath, name, markers, commits, fav, behind) in enumerate(P):
    repo = os.path.join(ROOT, gpath, name)
    os.makedirs(repo)
    for m in markers:
        open(os.path.join(repo, m), "w").close()
    git(repo, "init", "-q", "-b", "main")
    for n, (msg, ago) in enumerate(reversed(commits)):
        commit(repo, msg, ago, n)
    if behind or name in AHEAD:  # a remote with newer commits, so the app shows ↓N and the Pull button matters
        bare = os.path.join(REMOTES, name + ".git")
        git(ROOT, "clone", "-q", "--bare", repo, bare)
        git(repo, "remote", "add", "origin", bare)
        git(repo, "fetch", "-q", "origin")
        git(repo, "branch", "-q", "--set-upstream-to=origin/main", "main")
        other = os.path.join(REMOTES, name + "-teammate")
        git(ROOT, "clone", "-q", bare, other)
        for k in range(behind):
            commit(other, f"feat: teammate change {k + 1}", 10 * 60 - k, 0)
        git(other, "push", "-q", "origin", "main")
        shutil.rmtree(other)
    for n, (msg, ago) in enumerate(AHEAD.get(name, [])):
        commit(repo, msg, ago, n)
        commits = [(msg, ago)] + commits
    if name in BRANCH:
        git(repo, "checkout", "-q", "-b", BRANCH[name])
    if name in DIRTY:
        with open(os.path.join(repo, "NOTES.md"), "w") as f:
            f.write("work in progress\n")
    ptype = next((TYPES[m] for m in reversed(markers) if m in TYPES), "folder")
    if "tsconfig.json" in markers:
        ptype = "typescript"
    group(gpath)["projects"].append({
        "id": str(uuid.uuid4()).upper(), "path": repo, "isFavorite": fav, "type": ptype,
        "lastOpened": iso(NOW - i * H), "lastCommit": iso(NOW - commits[0][1]),
        **({"hidden": True} if name in HIDDEN_PROJECTS else {}),
    })

def value(v):
    return {"true": True, "false": False}.get(v, int(v) if v.isdigit() else v)

lib = {
    "groups": list(groups.values()),
    "theme": "Ocean", "appearance": "Dark", "listView": False, "listColumns": 2,
    "autoUpdateEnabled": False, "groupsSort": "Custom", "refreshGitOnLaunch": True,
    **dict((k, value(v)) for k, v in (a.split("=", 1) for a in sys.argv[2:])),
}
for name in str(lib.pop("collapse", "")).split(","):  # collapse=Work,Open Source
    for g in lib["groups"]:
        if g["name"] == name:
            g["collapsed"] = True
os.makedirs(DATA, exist_ok=True)
with open(os.path.join(DATA, "library.json"), "w") as f:
    json.dump(lib, f, indent=1)
print(len(P), "projects in", len(groups), "groups")
