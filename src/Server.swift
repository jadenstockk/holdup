// Requests between the `holdup` command and the background service, over a local socket.
import Foundation
import Darwin

struct Request: Codable { var cmd: String; var text: String?, resource: String?, answer: String?; var facts: Facts?; var minutes: Int?; var config: Config? }
struct Named: Codable { var id: String, name: String; var until: Double? }
struct Status: Codable {
    var config: Config; var mode: Mode?, modeEnd: Double?, next: Named?
    var pausedUntil: Double?, cooldownUntil: Double?
    var used: Int, emergencyUsed: Bool, locked: Bool, hasKey: Bool, talking: Bool
    var grants: [Named], resources: [Named]; var followUp: Named?
}
struct Reply: Codable { var error: String?; var status: Status?; var decision: Decision?; var entries: [Entry]? }

var chat: Chat?, busy = false

func status(_ c: Config, _ s: State) -> Status {
    let t = epoch(), w = activeWindow(c, now()), suspended = c.suspendAdmin && !((try? admins().contains(c.user)) ?? true)
    return Status(config: c, mode: w?.mode, modeEnd: w?.end.timeIntervalSince1970,
        next: nextWindow(c, now()).map { Named(id: $0.mode.id, name: $0.mode.name, until: $0.start.timeIntervalSince1970) },
        pausedUntil: s.pausedUntil > t ? s.pausedUntil : nil, cooldownUntil: s.cooldownUntil > t ? s.cooldownUntil : nil,
        used: s.usedMinutes, emergencyUsed: s.emergencyUsed, locked: suspended,
        hasKey: access(base + "/openrouter.key", F_OK) == 0, talking: chat != nil,
        grants: s.grants.map { Named(id: $0.resource, name: c.name($0.resource), until: $0.until) },
        resources: c.resources.filter { w?.mode.blocks($0) ?? true }.map { Named(id: $0.id, name: $0.name) },
        followUp: s.followUp.map { Named(id: $0.reason, name: c.name($0.resource)) })
}
func grant(_ id: String, _ reason: String, _ mins: Int, emergency: Bool, wrapUp: String? = nil, _ s: inout State) throws {
    s.grants.removeAll { $0.resource == id }
    s.grants.append(Grant(resource: id, reason: reason, from: epoch(), until: epoch() + Double(mins) * 60, emergency: emergency, wrapUp: wrapUp))
    try saveState(s)
}
func dropStaleChat() {
    if let old = chat, epoch() - old.started > 900 { record(Entry(time: epoch(), kind: "abandoned", reason: old.reason)); chat = nil }
}
func handle(_ r: Request, admin: Bool) throws -> Reply {
    lock.lock(); defer { lock.unlock() }
    let c = try currentConfig(); var s = loadState(); let window = activeWindow(c, now())
    try expireGrants(c, &s, window); dropStaleChat()
    switch r.cmd {
    case "status": return Reply(status: status(c, s))
    case "log": return Reply(status: status(c, s), entries: entries(days: 28))
    case "say":
        guard let w = window else { throw Fail("No mode is running, so nothing is blocked.") }
        guard !busy else { throw Fail("Still thinking about your last message.") }
        guard s.followUp == nil else { throw Fail("Say how your last session went first.") }
        guard s.cooldownUntil <= epoch() else { throw Fail("You can ask again at \(format(s.cooldownUntil, "HH:mm", c.tz)).") }
        guard s.usedMinutes < w.mode.limits.allowanceMinutes else { throw Fail("Your \(w.mode.limits.allowanceMinutes) minutes for \(w.mode.name) are used up.") }
        let text = tidy(r.text ?? "", 1000)
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { throw Fail("Say what you need.") }
        var talk = chat ?? Chat(started: epoch(), reason: text, facts: r.facts ?? Facts())
        talk.turns.append(Turn(role: "user", text: text))
        busy = true; lock.unlock()
        let answer = Result { try askAI(c, s, talk, w) }
        lock.lock(); busy = false
        // If the AI fails, the message doesn't count.
        s = loadState()
        guard activeWindow(c, now())?.key == w.key else { chat = nil; throw Fail("\(w.mode.name) just ended.") }
        let d = enforceLimits(try answer.get(), c, s, talk, w.mode)
        talk.turns.append(Turn(role: "assistant", text: d.message))
        if d.decision == "ask" { chat = talk } else {
            chat = nil
            let said = talk.turns.filter { $0.role == "user" }.map(\.text).joined(separator: " / ")
            record(Entry(time: epoch(), kind: d.decision, mode: w.mode.id, resource: d.resource, reason: said, category: d.category, note: d.message, minutes: d.minutes))
            if d.decision == "grant" { s.usedMinutes += d.minutes; try grant(d.resource, talk.reason, d.minutes, emergency: false, wrapUp: d.wrapUp, &s) }
            else { s.cooldownUntil = epoch() + Double(w.mode.limits.cooldownMinutes) * 60; try saveState(s) }
        }
        return Reply(status: status(c, s), decision: d)
    case "emergency":
        guard let w = window else { throw Fail("No mode is running, so nothing is blocked.") }
        guard !s.emergencyUsed, w.mode.limits.emergencyMinutes > 0 else { throw Fail("The emergency pass is used. Your friend can still approve a break: holdup friend 15") }
        guard let id = r.resource, c.resources.contains(where: { $0.id == id && w.mode.blocks($0) }) else { throw Fail("Choose one of: \(c.resources.filter(w.mode.blocks).map(\.id).joined(separator: ", "))") }
        s.emergencyUsed = true; try grant(id, tidy(r.text ?? "", 300), w.mode.limits.emergencyMinutes, emergency: true, &s)
        record(Entry(time: epoch(), kind: "emergency", mode: w.mode.id, resource: id, reason: tidy(r.text ?? "", 300), category: "other", minutes: w.mode.limits.emergencyMinutes))
        return Reply(status: status(c, s))
    case "done":
        guard !s.grants.isEmpty else { throw Fail("Nothing is open.") }
        for g in s.grants {
            if !g.emergency { s.usedMinutes = max(0, s.usedMinutes - Int((g.until - epoch()) / 60)) }   // unused minutes come back
            s.followUp = FollowUp(resource: g.resource, reason: g.reason)
        }
        s.grants = []; try saveState(s); return Reply(status: status(c, s))
    case "followup":
        guard let f = s.followUp else { return Reply(status: status(c, s)) }
        record(Entry(time: epoch(), kind: "followup", resource: f.resource, reason: f.reason, note: "did what they said: \(tidy(r.answer ?? "", 200))"))
        s.followUp = nil; try saveState(s); return Reply(status: status(c, s))
    case "pause":
        guard admin else { throw Fail("Only an administrator can do that.") }
        let m = max(0, min(480, r.minutes ?? 0))
        s.pausedUntil = m == 0 ? 0 : epoch() + Double(m) * 60; try saveState(s)
        record(Entry(time: epoch(), kind: "friend", reason: m == 0 ? "ended break" : "approved break", minutes: m))
        return Reply(status: status(c, s))
    case "configure":
        guard let n = r.config else { throw Fail("no settings sent") }
        if !admin {
            if let why = editLock(c, now()) { throw Fail(why) }
            guard n.user == c.user else { throw Fail("Only an administrator can change the user.") }
        }
        try validate(n); try writeConfig(n, base + "/config.json"); chmod(base + "/config.json", 0o644); log("settings changed")
        return Reply(status: status(n, s))
    default: throw Fail("unknown request")
    }
}

// MARK: socket
func address(_ path: String) -> sockaddr_un {
    var a = sockaddr_un(); a.sun_family = sa_family_t(AF_UNIX)
    withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: path.utf8.prefix(103)) }
    return a
}
func withAddress(_ path: String, _ f: (UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Int32 {
    var a = address(path)
    return withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { f($0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
}
func readLine(_ fd: Int32) -> Data? {
    var out = Data(), buf = [UInt8](repeating: 0, count: 8192)
    while out.count < 512_000 {
        let n = read(fd, &buf, buf.count)
        if n <= 0 { return nil }
        out.append(contentsOf: buf[0..<n])
        if let i = out.firstIndex(of: 10) { return out[..<i] }
    }
    return nil
}
func send(_ fd: Int32, _ d: Data) {
    (d + [10]).withUnsafeBytes { p in var i = 0; while i < p.count { let n = write(fd, p.baseAddress! + i, p.count - i); if n <= 0 { break }; i += n } }
}
func serve() throws {
    signal(SIGPIPE, SIG_IGN); unlink(socketPath)
    let s = socket(AF_UNIX, SOCK_STREAM, 0); _ = fcntl(s, F_SETFD, FD_CLOEXEC)
    guard s >= 0, withAddress(socketPath, { bind(s, $0, $1) }) == 0, listen(s, 8) == 0 else { throw Fail("socket: \(String(cString: strerror(errno)))") }
    chmod(socketPath, 0o666)   // who is calling is checked below
    Thread.detachNewThread {
        while true {
            let fd = accept(s, nil, nil); guard fd >= 0 else { usleep(100_000); continue }
            _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
            DispatchQueue.global().async {
                defer { close(fd) }
                var wait = timeval(tv_sec: 5, tv_usec: 0); setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
                var uid = uid_t(), gid = gid_t()
                guard getpeereid(fd, &uid, &gid) == 0, uid == geteuid() || uid == (try? loadConfig()).flatMap({ getpwnam($0.user)?.pointee.pw_uid }) else { return }
                guard let line = readLine(fd), let r = try? JSONDecoder().decode(Request.self, from: line) else { return }
                var reply: Reply
                do { reply = try handle(r, admin: uid == 0) } catch { reply = Reply(error: "\(error)") }
                if r.cmd != "status" && r.cmd != "log" { lock.lock(); attempt("apply") { try tick() }; lock.unlock() }   // take effect at once
                if let d = try? JSONEncoder().encode(reply) { send(fd, d) }
            }
        }
    }
}
func call(_ r: Request) throws -> Reply {
    let s = socket(AF_UNIX, SOCK_STREAM, 0); defer { close(s) }
    guard withAddress(socketPath, { connect(s, $0, $1) }) == 0 else { throw Fail("holdup isn't running. Is it installed?") }
    send(s, try JSONEncoder().encode(r))
    guard let line = readLine(s) else { throw Fail("holdup didn't answer.") }
    let reply = try JSONDecoder().decode(Reply.self, from: line)
    if let e = reply.error { throw Fail(e) }
    return reply
}
