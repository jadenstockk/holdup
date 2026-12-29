// `holdup setup`: a few questions, then a complete settings file. Existing answers are offered as defaults.
import Foundation
import Darwin

func ask(_ q: String, _ hint: String, _ current: String, paste: Bool = false) throws -> String {
    print("\n  " + bold(q) + "\n  " + dim(hint))
    guard var a = prompt("  " + (current.isEmpty ? "" : dim("[\(cut(current, width - 12))] ")) + blue("› ")) else { throw Fail("Setup cancelled. Nothing was saved.") }
    // Pasted lines arrive together, so take the rest before asking the next question.
    var p = pollfd(fd: 0, events: Int16(POLLIN), revents: 0)
    while paste, isatty(0) == 1, poll(&p, 1, 200) > 0, let more = Swift.readLine() { a += "\n" + more }
    return a.isEmpty ? current : a
}
/// Asks again until the answer makes sense.
func askUntil<T>(_ q: String, _ hint: String, _ current: String, _ parse: (String) throws -> T) throws -> T {
    while true { let a = try ask(q, hint, current); do { return try parse(a) } catch { print("  " + red("\(error)")) } }
}
func parseWhen(_ s: String) throws -> (String, String, [String])? {
    if ["off", "none", "no"].contains(s.lowercased()) { return nil }
    let p = s.split(separator: " ", maxSplits: 1).map(String.init)
    let t = try parseTimes(p.first ?? ""); return (t.0, t.1, try parseDays(p.count > 1 ? p[1] : "daily"))
}
func parseDate(_ s: String) throws -> String? {
    if ["", "now", "today"].contains(s.lowercased()) { return nil }
    let df = DateFormatter(); df.locale = Locale(identifier: "en_US_POSIX"); df.dateFormat = "yyyy-MM-dd"; df.isLenient = false
    guard s.count == 10, df.date(from: s) != nil else { throw Fail("bad date '\(s)', use YYYY-MM-DD or now") }
    return s
}
func when(_ m: Mode) -> String { m.on ? "\(m.start)-\(m.end) \(m.days.count == 7 ? "daily" : describeDays(m.days).replacingOccurrences(of: " ", with: ""))" : "off" }

func setup(_ old: Config?) throws -> Config {
    var c = old ?? Config(user: NSUserName(), timezone: TimeZone.current.identifier, model: appleState() == .unsupported ? cloudModel : "apple", about: "", suspendAdmin: true, editLockMinutes: 60,
        calendars: [], reminderLists: [], modes: [focusMode(), winddownMode(), bedtimeMode()], resources: [])
    if c.firstName == nil { c.firstName = NSFullUserName().split(separator: " ").first.map(String.init) }
    logo("a few questions. Enter keeps what's in [brackets].")
    c.firstName = try ask("What should it call you?", "Used in popups.", c.firstName ?? "")
    c.about = try ask("What should the AI know about you?", "What you do, your priorities, what distracts you. You can paste several lines.", c.about, paste: true)
    if old == nil {
        let student = try askUntil("Are you studying at the moment?", "yes sets up study hours around classes. no sets them up for work instead.", "yes") { a -> Bool in
            switch a.lowercased().first { case "y": return true; case "n": return false; default: throw Fail("yes or no?") }
        }
        c.modes = c.modes.map { $0.id == "focus" ? focusMode(student: student) : $0 }
    }
    c.model = try askUntil("Who should judge your requests?", "apple is Apple Intelligence: free, private, no account. Or an OpenRouter model, like \(cloudModel).", c.model) { a -> String in
        let a = a.lowercased() == "apple" ? "apple" : a
        guard a == "apple" || a.contains("/") else { throw Fail("apple, or a model like \(cloudModel)") }
        if a == "apple", appleState() == .unsupported { throw Fail(judgeProblem(a, hasKey: false)!) }
        return a
    }
    if c.model == "apple" { prepareApple() }
    for i in c.modes.indices {
        let m = c.modes[i]
        let w = try askUntil("When is \(m.name)?", "Times and days, like 08:00-16:00 mon-fri, 22:30-06:00 daily, or off.", when(m), parseWhen)
        c.modes[i].on = w != nil
        guard let (s, e, d) = w else { continue }
        c.modes[i].start = s; c.modes[i].end = e; c.modes[i].days = d
        c.modes[i].from = try askUntil("When should \(m.name) start applying?", "A date like 2027-02-08, or now.", m.from ?? "now", parseDate)
    }
    if c.resources.isEmpty {
        print("\n  " + bold("What should be blocked?"))
        for (i, r) in catalog.enumerated() { print("  " + blue(pad("\(i + 1)", 4)) + r.name) }
        c.resources = try askUntil("Which ones?", "Numbers like 1,2,5, or all.", "all") { a in
            if a.lowercased() == "all" { return catalog }
            let n = a.split(whereSeparator: { $0 == "," || $0 == " " }).map { Int($0) }
            guard !n.isEmpty, n.allSatisfy({ $0 != nil && catalog.indices.contains($0! - 1) }) else { throw Fail("use numbers from 1 to \(catalog.count)") }
            return catalog.indices.filter { n.contains($0 + 1) }.map { catalog[$0] }
        }
        let user = c.user
        let folders = try askUntil("Any folders to lock?", "Like ~/Projects/* for each project inside it. Separate with commas, or none.", "none") { a -> [String] in
            if a.lowercased() == "none" { return [] }
            let f = a.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "~/", with: "/Users/\(user)/") }
            var t = Config(user: user, timezone: "UTC", model: "apple", about: "", suspendAdmin: false, editLockMinutes: 0, calendars: [], reminderLists: [], modes: [], resources: [])
            t.resources = [Resource(id: "projects", name: "", folders: f)]; try validate(t); return f
        }
        if !folders.isEmpty { c.resources.append(Resource(id: "projects", name: "My projects", folders: folders)) }
    }
    let until = try askUntil("On holiday at the moment?", "The last day, like 2027-02-07, for gentler rules until then. Or no.", c.holiday?.until ?? "no") { a -> String? in ["no", "none", "off"].contains(a.lowercased()) ? nil : try parseDate(a) }
    c.holiday = until.map { Holiday(until: $0, laterMinutes: c.holiday?.laterMinutes) }
    c.modes = c.modes.map { fit($0, c.resources) }
    try validate(c); print(""); showModes(c); return c
}
/// Shows whether Apple Intelligence is ready, and waits for the download if they'd like to.
func prepareApple() {
    guard let problem = judgeProblem("apple", hasKey: false) else { print("  " + green("● ") + "Apple Intelligence is ready."); return }
    print(""); for l in wrap(problem, width - 6) { print("  " + gold("┃ ") + l) }
    guard isatty(0) == 1 else { return }
    let a = prompt("\n  " + blue("w") + dim(" to open the settings and wait here, or Enter to carry on. It finishes by itself either way.") + "\n  " + blue("› ")) ?? ""
    guard a.lowercased().hasPrefix("w") else { return }
    openAppleSettings(); print("  " + dim("Press Enter to stop waiting."))
    let ready = spinning("Waiting for Apple Intelligence") { () -> Bool in
        while appleState() != .ready { var p = pollfd(fd: 0, events: Int16(POLLIN), revents: 0); if poll(&p, 1, 2000) > 0 { _ = Swift.readLine(); return false } }
        return true
    }
    print("  " + (ready ? green("● ") + "Apple Intelligence is ready." : dim("OK. Until it's ready, blocking works and so does the emergency pass.")))
}
func showModes(_ c: Config) {
    let lines = c.modes.flatMap { m -> [String] in
        let blocks = m.block.contains("*") ? "everything" : m.block.isEmpty ? "nothing" : m.block.joined(separator: ", ")
        return [(m.on ? green("● ") : faint("○ ")) + bold(pad(cut(m.id, 14), 15)) + (m.on ? "\(m.start) – \(m.end)" : dim("off            ")) + dim("  " + describeDays(m.days) + (m.on && m.from != nil ? ", from \(m.from!)" : "")),
                "  " + dim(cut("blocks \(blocks) · \(m.limits.allowanceMinutes) min allowance", width - 8))]
    }
    panel("Modes", lines.isEmpty ? [dim("None yet. Try: holdup set focus 09:00-12:00 weekdays")] : lines)
}
/// Changes the live settings. The service refuses during a mode or just before one.
func edit(_ change: (inout Config) throws -> Void) throws {
    var c = try call(Request(cmd: "status")).status!.config
    try change(&c); try validate(c)
    c = try call(Request(cmd: "configure", config: c)).status!.config
    print(""); showModes(c); print("")
}
func modeCommand(_ a: [String]) throws {
    let need: [String: (Int, String)] = ["set": (3, "holdup set bedtime 22:30-06:00 daily"), "from": (3, "holdup from focus 2027-02-08"), "on": (2, "holdup on bedtime"), "off": (2, "holdup off bedtime"), "remove": (2, "holdup remove dinner"),
        "rules": (3, "holdup rules bedtime \"Only allow alarms\""), "block": (3, "holdup block bedtime social video"), "allow": (3, "holdup allow bedtime music"), "allowance": (3, "holdup allowance bedtime 10")]
    guard let (n, _) = need[a[0]], a.count >= n else { throw Fail("Like this: \(need[a[0]]?.1 ?? "")") }
    try edit { c in
        let id = a[1].lowercased()
        if a[0] == "set" && !c.modes.contains(where: { $0.id == id }) { c.modes.append(fit(id == "bedtime" ? bedtimeMode() : id == "winddown" ? winddownMode() : customMode(id), c.resources)) }
        guard let i = c.modes.firstIndex(where: { $0.id == id }) else { throw Fail("No mode called '\(id)'. You have: \(c.modes.map(\.id).joined(separator: ", "))") }
        let all = c.resources.map(\.id), rest = Array(a.dropFirst(2))
        switch a[0] {
        case "set":
            (c.modes[i].start, c.modes[i].end) = try parseTimes(a[2]); c.modes[i].on = true
            if a.count > 3 { c.modes[i].days = try parseDays(rest.dropFirst().joined(separator: ",")) }
        case "from": c.modes[i].from = try parseDate(a[2])
        case "on": c.modes[i].on = true
        case "off": c.modes[i].on = false
        case "remove": c.modes.remove(at: i)
        case "rules": c.modes[i].rules = rest.joined(separator: " ")
        case "allowance": guard let m = Int(a[2]), (0...600).contains(m) else { throw Fail("minutes must be 0 to 600") }; c.modes[i].limits.allowanceMinutes = m
        default:
            for r in rest where !all.contains(r) && r != "all" { throw Fail("Nothing called '\(r)'. You can use: all, \(all.joined(separator: ", "))") }
            let now = c.modes[i].block.contains("*") ? all : c.modes[i].block
            if a[0] == "block" { c.modes[i].block = rest.contains("all") ? ["*"] : c.modes[i].block.contains("*") ? ["*"] : all.filter { now.contains($0) || rest.contains($0) } }
            else { c.modes[i].block = rest.contains("all") ? [] : now.filter { !rest.contains($0) } }
        }
    }
}
