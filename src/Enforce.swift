// Applies the blocks. Everything here runs as root in the background service.
import Foundation
import Darwin

let beginMark = "# >>> Holdup", endMark = "# <<< Holdup"

// MARK: websites
func setHosts(_ sites: Set<String>) throws {
    let old = try String(contentsOfFile: hostsPath, encoding: .utf8)
    var text = old
    while let b = text.range(of: beginMark), let e = text.range(of: endMark + "\n", range: b.upperBound..<text.endIndex) {
        text.removeSubrange(b.lowerBound..<e.upperBound)
    }
    if !sites.isEmpty {
        if !text.hasSuffix("\n") { text += "\n" }
        let names = Set(sites.flatMap { [$0, "www." + $0] }).sorted()
        text += beginMark + "\n" + names.map { "0.0.0.0 \($0)\n:: \($0)\n" }.joined() + endMark + "\n"
    }
    guard text != old else { return }
    try text.write(toFile: hostsPath, atomically: true, encoding: .utf8)
    chmod(hostsPath, 0o644)
    if hostsOverride == nil { run("/usr/bin/dscacheutil", ["-flushcache"]); run("/usr/bin/killall", ["-HUP", "mDNSResponder"]) }
    log("blocked websites: \(sites.count)")
}

// MARK: folders. Symlinks are never followed, so the user cannot aim root at another folder.
func openDir(_ path: String) -> (Int32, stat)? {
    let fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
    guard fd >= 0 else { return nil }
    var st = stat()
    guard fstat(fd, &st) == 0 else { close(fd); return nil }
    return (fd, st)
}
/// "Dev/*" means every folder in Dev that no other resource names itself.
func folders(_ r: Resource, _ c: Config) -> [String] {
    let named = Set(c.resources.flatMap { $0.folders ?? [] }.filter { !$0.hasSuffix("/*") })
    return (r.folders ?? []).flatMap { f -> [String] in
        guard f.hasSuffix("/*") else { return [f] }
        let dir = String(f.dropLast(2))
        return ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { !$0.hasPrefix(".") }.map { dir + "/" + $0 }.filter { !named.contains($0) }
    }
}
func lockFolders(_ c: Config, _ active: [Resource], _ s: inout State) throws {
    let uid = getpwnam(c.user).pointee.pw_uid
    for r in active { for path in folders(r, c) {
        guard let (fd, st) = openDir(path) else { continue }
        defer { close(fd) }
        guard st.st_uid == uid, !s.folders.contains(where: { $0.ino == st.st_ino }) else { continue }
        s.folders.append(LockedFolder(path: path, resource: r.id, ino: st.st_ino, uid: st.st_uid, gid: st.st_gid, mode: st.st_mode & 0o7777))
        try saveState(s)   // recorded before the change, so a crash can always be undone
        if geteuid() == 0 { fchown(fd, 0, 0); fchmod(fd, 0o700) } else { fchmod(fd, 0) }
        log("locked \(path)")
    } }
}
func unlockFolders(_ s: inout State, where match: (LockedFolder) -> Bool) throws {
    var left: [LockedFolder] = []
    for f in s.folders {
        guard match(f) else { left.append(f); continue }
        // Look it up by file number first, so it is still found if it was renamed.
        var parent = stat()
        stat((f.path as NSString).deletingLastPathComponent, &parent)
        var done = false
        for p in ["/.vol/\(parent.st_dev)/\(f.ino)", f.path] where !done {
            // A test run is not root and cannot open a mode-0 folder.
            if geteuid() != 0 { var st = stat(); if lstat(p, &st) == 0, st.st_ino == f.ino { chmod(p, f.mode); done = true }; continue }
            guard let (fd, st) = openDir(p) else { continue }
            if st.st_ino == f.ino { done = fchown(fd, f.uid, f.gid) == 0 && fchmod(fd, f.mode) == 0 }
            close(fd)
        }
        if done { log("unlocked \(f.path)") } else { left.append(f) }
    }
    if left != s.folders { s.folders = left; try saveState(s) }
}

// MARK: apps and commands
var asked: [pid_t: Date] = [:]
func stopApps(_ ids: Set<String>, _ commands: Set<String>, _ uid: uid_t) {
    var pids = [pid_t](repeating: 0, count: 8192), known: [String: String] = [:], hits: [(pid_t, String)] = []
    let n = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
    for pid in pids.prefix(max(0, n)) where pid > 1 && pid != getpid() {
        var buf = [CChar](repeating: 0, count: 4096)
        var info = proc_bsdshortinfo(); let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        // Only this user's own programs, never anyone else's or the system's.
        guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size, info.pbsi_uid == uid, proc_pidpath(pid, &buf, 4096) > 0 else { continue }
        let path = String(cString: buf), file = (path as NSString).lastPathComponent
        var nameBuf = [CChar](repeating: 0, count: 256); proc_name(pid, &nameBuf, 256)
        if commands.contains(file) || commands.contains(String(cString: nameBuf)) { hits.append((pid, file)); continue }
        guard let r = path.range(of: ".app/") else { continue }
        // Match on the outermost app's identifier: renaming or copying the app does not help.
        let app = String(path[..<r.lowerBound]) + ".app"
        if known[app] == nil { known[app] = (NSDictionary(contentsOfFile: app + "/Contents/Info.plist")?["CFBundleIdentifier"] as? String) ?? "" }
        if ids.contains(known[app]!) { hits.append((pid, known[app]!)) }
    }
    let t = Date(), live = Set(hits.map(\.0))
    asked = asked.filter { live.contains($0.key) }
    for (pid, id) in hits {
        if let first = asked[pid] { if t.timeIntervalSince(first) > 15 { kill(pid, SIGKILL) } }
        else { asked[pid] = t; kill(pid, SIGTERM); log("closing \(id) (\(pid))") }
    }
}

// MARK: admin rights
func admins() throws -> [String] {
    if let f = adminFile { return try String(contentsOfFile: f, encoding: .utf8).split(whereSeparator: \.isWhitespace).map(String.init) }
    let p = Process(), out = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/dscl"); p.arguments = [".", "-read", "/Groups/admin", "GroupMembership"]; p.standardOutput = out
    try p.run()
    let text = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    p.waitUntilExit()
    guard p.terminationStatus == 0 else { throw Fail("could not read the admin group") }
    return text.split(whereSeparator: \.isWhitespace).dropFirst().map(String.init)
}
func setAdmin(_ user: String, _ on: Bool) throws {
    if let f = adminFile {
        let rest = try admins().filter { $0 != user }
        try (on ? rest + [user] : rest).joined(separator: " ").write(toFile: f, atomically: true, encoding: .utf8)
    } else { run("/usr/sbin/dseditgroup", ["-o", "edit", on ? "-a" : "-d", user, "-t", "user", "admin"]) }
    guard try admins().contains(user) == on else { throw Fail("could not change admin rights for \(user)") }
}
func suspendAdmin(_ c: Config, _ s: inout State) throws {
    let all = try admins()
    guard all.contains(c.user) else { return }
    // Never leave the Mac without a working administrator.
    guard all.contains(where: { $0 != c.user && $0 != "root" && !$0.hasPrefix("_") && getpwnam($0) != nil }) else {
        throw Fail("admin rights kept: there is no other administrator account")
    }
    s.adminSuspended = true; try saveState(s)   // recorded first, so it is always given back
    try setAdmin(c.user, false); log("admin suspended for \(c.user)")
}
func restoreAdmin(_ user: String, _ s: inout State) throws {
    guard s.adminSuspended else { return }
    try setAdmin(user, true)
    s.adminSuspended = false; try saveState(s); log("admin restored for \(user)")
}

// MARK: popups
func popup(_ c: Config, _ p: Popup) {
    log("popup: \(p.title) | \(p.text)")
    guard geteuid() == 0, let d = try? JSONEncoder().encode(p) else { return }
    let r = Process(); r.executableURL = URL(fileURLWithPath: "/bin/launchctl")
    r.arguments = ["asuser", "\(getpwnam(c.user).pointee.pw_uid)", "/usr/bin/sudo", "-u", c.user, "/Library/Holdup/holdup", "_popup", String(data: d, encoding: .utf8)!]
    r.standardOutput = FileHandle.nullDevice; r.standardError = FileHandle.nullDevice
    try? r.run()   // not waited for: it stays on screen for a while
}
func nudge(_ c: Config, _ m: Mode?) -> String {
    for list in [m?.nudges, c.nudges, generalNudges] { if let n = list?.randomElement() { return tidy(n, 160) } }
    return ""
}
func named(_ c: Config, _ s: String) -> String { c.firstName.map { "\(s), \(tidy($0, 30))" } ?? s }
func plural(_ n: Int) -> String { n == 1 ? "1 minute" : "\(n) minutes" }

// MARK: one pass, every 3 seconds. The caller holds the lock.
let lock = NSLock()
var lastGood: Config?, lastError = "", reminded: Set<String> = [], lastWindow: Window?, seenWindow = false
func attempt(_ what: String, _ f: () throws -> Void) {
    do { try f() } catch { let e = "\(what): \(error)"; if e != lastError { lastError = e; log(e) } }
}
func currentConfig() throws -> Config {
    attempt("settings") { lastGood = try loadConfig() }
    guard let c = lastGood else { throw Fail("no valid settings") }
    return c
}
func expireGrants(_ c: Config, _ s: inout State, _ w: Window?) throws {
    let before = s, newPeriod = w != nil && s.period != w!.key
    let over = { (g: Grant) in g.until <= epoch() || w == nil || newPeriod }
    for g in s.grants where over(g) {
        s.followUp = FollowUp(resource: g.resource, reason: g.reason)
        if let w = w, !newPeriod { popup(c, Popup(title: named(c, "Time's up"), text: nudge(c, w.mode))) }
    }
    s.grants.removeAll(where: over)
    // Allowances belong to one run of a mode, so bedtime doesn't get a fresh one at midnight.
    if newPeriod { s.period = w!.key; s.usedMinutes = 0; s.emergencyUsed = false; s.cooldownUntil = 0; chat = nil }
    for i in s.grants.indices where !s.grants[i].warned {
        // Three minutes before the end, or for the last third of a very short session.
        let g = s.grants[i], left = g.until - epoch(); guard left <= min(180, (g.until - g.from) / 3) else { continue }
        s.grants[i].warned = true
        let text = g.wrapUp.flatMap { $0.isEmpty ? nil : $0 } ?? "Save your work. \(c.name(g.resource)) locks soon."
        popup(c, Popup(title: named(c, "\(plural(max(1, Int((left / 60).rounded())))) left"), text: text, until: g.until, canFinish: true))
    }
    if s != before { try saveState(s) }
}
func tick() throws {
    let c = try currentConfig(), w = activeWindow(c, now())
    var s = loadState()
    try expireGrants(c, &s, w)
    // Admin rights follow the timetable even during a break, so a break cannot be extended without the friend.
    attempt("admin") { if c.suspendAdmin && w != nil { try suspendAdmin(c, &s) } else { try restoreAdmin(c.user, &s) } }
    let blocking = w != nil && epoch() >= s.pausedUntil
    let open = Set(s.grants.map(\.resource))
    let active = blocking ? c.resources.filter { w!.mode.blocks($0) && !open.contains($0.id) } : []
    let allowed = c.resources.filter { open.contains($0.id) }
    // An app or site listed under two resources is open when either one is.
    func blocked(_ k: (Resource) -> [String]?) -> Set<String> { Set(active.flatMap { k($0) ?? [] }).subtracting(allowed.flatMap { k($0) ?? [] }) }
    attempt("websites") { try setHosts(blocked(\.websites)) }
    attempt("folders") {
        let ids = Set(active.map(\.id))
        try unlockFolders(&s) { !ids.contains($0.resource) }
        try lockFolders(c, active, &s)
    }
    if blocking { stopApps(blocked(\.apps), blocked(\.commands), getpwnam(c.user).pointee.pw_uid) } else { asked = [:] }
    if seenWindow, w?.key != lastWindow?.key {
        if let w = w { popup(c, Popup(title: "\(w.mode.name) until \(format(w.end, "HH:mm", c.tz))", text: nudge(c, w.mode))) }
        else if let old = lastWindow, format(old.start, "d", c.tz) == format(old.end, "d", c.tz) { popup(c, Popup(title: named(c, "\(old.mode.name) is over"), text: nudge(c, nil))) }
    }
    seenWindow = true; lastWindow = w
    if w == nil, let next = nextWindow(c, now()) {
        let left = Int((next.start.timeIntervalSince(now()) / 60).rounded(.up))
        // Only the closest reminder that applies, once.
        if let m = next.mode.warn.filter({ left <= $0 }).min(), reminded.insert("\(next.key)/\(m)").inserted {
            popup(c, Popup(title: "\(next.mode.name) in \(plural(left))", text: left > 10 ? nudge(c, next.mode) : named(c, "Time to save your work") + ".", until: left <= 15 ? next.start.timeIntervalSince1970 : nil))
        }
    }
}
