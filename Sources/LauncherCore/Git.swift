import Foundation

public struct GitInfo: Equatable {
    public var date: Date
    public var hash: String
    public var subject: String
    /// nil on a detached HEAD.
    public var branch: String?
    /// Local commits not pushed to the upstream yet.
    public var ahead = 0
    /// Uncommitted changes, untracked files included.
    public var dirty = false

    public init(date: Date, hash: String, subject: String) {
        self.date = date; self.hash = hash; self.subject = subject
    }

    /// Adds branch, ahead and dirty from `git status --porcelain=v2 --branch`.
    public mutating func applyStatus(_ output: String) {
        for line in output.split(separator: "\n") {
            if line.hasPrefix("# branch.head ") {
                let head = String(line.dropFirst("# branch.head ".count))
                branch = head == "(detached)" ? nil : head
            } else if line.hasPrefix("# branch.ab +") {
                ahead = Int(line.dropFirst("# branch.ab +".count).prefix { $0.isNumber }) ?? 0
            } else if !line.hasPrefix("#") {
                dirty = true
            }
        }
    }

    /// Parses `git log -1 --format=%ct%x09%h%x09%s`.
    public static func parse(_ output: String) -> GitInfo? {
        let parts = output.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\t", maxSplits: 2)
        guard parts.count >= 2, let ts = TimeInterval(parts[0]) else { return nil }
        return GitInfo(date: Date(timeIntervalSince1970: ts), hash: String(parts[1]),
                       subject: parts.count > 2 ? String(parts[2]) : "")
    }
}

public enum Git {
    /// Blocking; call off the main thread. Returns nil when the folder is not a git repo or has no commits.
    public static func lastCommit(at path: String) -> GitInfo? {
        guard let r = try? run(["log", "-1", "--format=%ct%x09%h%x09%s"], in: path), r.status == 0,
              var info = GitInfo.parse(r.output) else { return nil }
        if let s = try? run(["status", "--porcelain=v2", "--branch"], in: path), s.status == 0 { info.applyStatus(s.output) }
        return info
    }

    /// Fast-forward only by default, so a one-click pull never creates merge commits. Throws git's message on failure.
    public static func pull(at path: String, rebase: Bool = false) throws {
        let r = try run(["pull", rebase ? "--rebase" : "--ff-only"], in: path)
        if r.status != 0 { throw GitError(message: r.output.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    /// `.git` is a folder in normal clones and a file in worktrees and submodules.
    public static func isRepo(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: (path as NSString).appendingPathComponent(".git"))
    }

    /// Git repos below a folder that is not a repo itself, searching up to `maxDepth` levels and not
    /// descending into repos, hidden folders or node_modules. Empty when `path` is a repo.
    public static func subprojects(in path: String, maxDepth: Int = 4) -> [String] {
        guard !isRepo(path), maxDepth > 0,
              let names = try? FileManager.default.contentsOfDirectory(atPath: path) else { return [] }
        return names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .filter { !$0.hasPrefix(".") && $0 != "node_modules" }
            .map { (path as NSString).appendingPathComponent($0) }
            .flatMap { sub -> [String] in
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: sub, isDirectory: &isDir), isDir.boolValue else { return [] }
                return isRepo(sub) ? [sub] : subprojects(in: sub, maxDepth: maxDepth - 1)
            }
    }

    public static func fetch(at path: String) throws {
        let r = try run(["fetch", "--quiet"], in: path)
        if r.status != 0 { throw GitError(message: r.output.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    /// Commits on the upstream branch that are not local yet; nil without an upstream.
    public static func behind(at path: String) -> Int? {
        guard let r = try? run(["rev-list", "--count", "HEAD..@{u}"], in: path), r.status == 0 else { return nil }
        return Int(r.output.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    @discardableResult
    public static func run(_ args: [String], in path: String) throws -> (status: Int32, output: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = ["-C", path] + args
        // GUI apps get no terminal: never wait for a password prompt.
        p.environment = ProcessInfo.processInfo.environment.merging(["GIT_TERMINAL_PROMPT": "0"]) { $1 }
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        p.standardInput = FileHandle.nullDevice
        try p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}

public struct GitError: LocalizedError {
    public var message: String
    public var errorDescription: String? { message }
}
