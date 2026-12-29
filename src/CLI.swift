// What you see: the dashboard, the conversation and the log.
import Foundation
import Darwin

let fancy = isatty(1) == 1 && getenv("NO_COLOR") == nil && String(cString: getenv("TERM") ?? strdup("dumb")) != "dumb"
func paint(_ s: String, _ c: String) -> String { fancy ? "\u{1B}[\(c)m\(s)\u{1B}[0m" : s }
func aqua(_ s: String) -> String { paint(s, "38;5;80") }
func dim(_ s: String) -> String { paint(s, "38;5;245") }
func faint(_ s: String) -> String { paint(s, "38;5;239") }
func green(_ s: String) -> String { paint(s, "38;5;114") }
func red(_ s: String) -> String { paint(s, "38;5;210") }
func gold(_ s: String) -> String { paint(s, "38;5;222") }
func bold(_ s: String) -> String { paint(s, "1") }

func cells(_ s: String) -> Int {
    s.replacingOccurrences(of: "\u{1B}\\[[0-9;]*m", with: "", options: .regularExpression).unicodeScalars.reduce(0) { $0 + max(0, Int(wcwidth(wchar_t($1.value)))) }
}
func cut(_ s: String, _ n: Int) -> String { let t = tidy(s, 400); if cells(t) <= n { return t }; var o = ""; for ch in t { if cells(o + String(ch)) >= n { break }; o.append(ch) }; return o + "…" }
func pad(_ s: String, _ n: Int) -> String { s + String(repeating: " ", count: max(0, n - cells(s))) }
func wrap(_ s: String, _ n: Int) -> [String] {
    var lines: [String] = [], line = ""
    for w in tidy(s, 2000).split(separator: " ") {
        if !line.isEmpty && cells(line) + 1 + cells(String(w)) > n { lines.append(line); line = "" }
        line += (line.isEmpty ? "" : " ") + w
    }
    return lines + (line.isEmpty ? [] : [line])
}
let width: Int = { var w = winsize(); return ioctl(1, TIOCGWINSZ, &w) == 0 && w.ws_col > 0 ? max(44, min(76, Int(w.ws_col) - 2)) : 76 }()
func panel(_ title: String, _ lines: [String]) {
    let inner = width - 4
    print(faint("╭─ ") + bold(title) + " " + faint(String(repeating: "─", count: max(0, inner - cells(title) - 1)) + "╮"))
    for l in lines { print(faint("│ ") + pad(l, inner) + faint(" │")) }
    print(faint("╰" + String(repeating: "─", count: width - 2) + "╯"))
}
func bar(_ part: Int, _ whole: Int, _ n: Int) -> String {
    let k = whole == 0 ? n : min(n, part * n / whole), color = part * 4 >= whole * 3 ? red : part * 2 >= whole ? gold : green
    return color(String(repeating: "━", count: k)) + faint(String(repeating: "━", count: n - k))
}
func spinning<T>(_ label: String, _ f: () throws -> T) rethrows -> T {
    guard fancy else { return try f() }
    var on = true; let gate = NSLock(), ended = DispatchSemaphore(value: 0)
    Thread.detachNewThread {
        let frames = Array("⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏"); var i = 0
        while gate.withLock({ on }) { print("\r  " + aqua(String(frames[i % 10])) + " " + dim(label), terminator: ""); fflush(stdout); i += 1; usleep(80_000) }
        print("\r\u{1B}[2K", terminator: ""); fflush(stdout); ended.signal()
    }
    defer { gate.withLock { on = false }; ended.wait() }
    return try f()
}
func prompt(_ label: String) -> String? {
    print(label, terminator: ""); fflush(stdout)
    return Swift.readLine()?.trimmingCharacters(in: .whitespaces)
}

// MARK: screens
func header(_ st: Status) {
    let tz = st.config.tz, left = bold(aqua("holdup")), right = dim(format(now(), "EEE d MMM · HH:mm", tz))
    print("\n  " + left + String(repeating: " ", count: max(1, width - 4 - cells(left) - cells(right))) + right + "\n")
}
func dashboard(_ st: Status, _ f: Facts?) {
    let tz = st.config.tz, inner = width - 4
    header(st)
    var l: [String] = []
    if let p = st.pausedUntil { l.append(gold("● ") + "Break until \(format(p, "HH:mm", tz)), approved by your friend") }
    else if let m = st.mode, let e = st.modeEnd {
        let left = Int((e - epoch()) / 60)
        l.append(aqua("● ") + "\(m.name) until " + bold(format(e, "HH:mm", tz)) + dim("  ·  \(left / 60) h \(left % 60) min left"))
    } else {
        l.append(green("● ") + "Free time. Nothing is blocked.")
        if let n = st.next { l.append(dim("  Next: \(n.name), \(format(n.until ?? 0, "EEE d MMM HH:mm", tz))")) }
    }
    for g in st.grants { l.append(green("● ") + cut(g.name, inner - 26) + dim(" open until ") + bold(format(g.until ?? 0, "HH:mm", tz))) }
    if let m = st.mode {
        l.append(""); l.append(dim(pad("Allowance", 11)) + bar(st.used, m.limits.allowanceMinutes, 20) + dim("  \(st.used) of \(m.limits.allowanceMinutes) min used"))
        l.append(dim(pad("Emergency", 11)) + (st.emergencyUsed ? dim("used") : "\(m.limits.emergencyMinutes) min pass available"))
        if !st.locked { l.append(gold("! ") + dim("You're an admin right now, so this can be bypassed.")) }
    }
    panel("Now", l)
    guard let f = f else { return }
    var cal = Calendar(identifier: .gregorian); cal.timeZone = tz
    // Before midnight in an overnight mode, tomorrow matters more than what's left of today.
    let end = Date(timeIntervalSince1970: st.modeEnd ?? epoch()), tomorrow = st.mode != nil && !cal.isDate(end, inSameDayAs: now()), shownDay = tomorrow ? end : now()
    let today = f.events.filter { cal.isDate(Date(timeIntervalSince1970: $0.start ?? 0), inSameDayAs: shownDay) }
    var t: [String] = today.prefix(7).map { e in
        let past = (e.end ?? 0) < epoch(), live = !past && (e.start ?? 0) <= epoch() && !e.allDay
        let text = pad(e.allDay ? "all day" : format(e.start ?? 0, "HH:mm", tz), 9) + cut(e.title, inner - 12)
        return (live ? aqua("▸ ") : "  ") + (past ? faint(text) : text)
    }
    if t.isEmpty { t = [dim(f.problem ?? "Nothing in your calendar")] }
    panel(tomorrow ? "Tomorrow" : "Today", t)
    let words = ["exam", "test", "quiz", "assignment", "due", "deadline", "submission", "essay", "project", "practical"]
    let big = f.events.filter { e in !today.contains { $0.title == e.title && $0.start == e.start } && words.contains { e.title.lowercased().contains($0) } }
    let dayStart = cal.startOfDay(for: now()).timeIntervalSince1970
    let ahead = (f.reminders.filter { ($0.start ?? 0) >= dayStart } + big).sorted { $0.start! < $1.start! }.prefix(5)
    let next = ahead + f.reminders.filter { $0.start != nil && $0.start! < dayStart }.prefix(max(2, 5 - ahead.count))
    if !next.isEmpty {
        panel("Coming up", next.map { r in
            let start = r.start ?? 0, late = r.start != nil && (r.allDay ? start + 86400 : start) < epoch()
            return (late ? red(pad("overdue", 11)) : dim(pad(r.start == nil ? "no date" : format(start, "EEE d MMM", tz), 11))) + cut(r.title, inner - 12)
        })
    }
}
func say(_ text: String, _ color: (String) -> String = aqua) {
    print(""); for l in wrap(text, width - 6) { print("  " + color("┃ ") + l) }; print("")
}
func followUp(_ st: Status) throws {
    guard let f = st.followUp else { return }
    say("Your last session: \(f.name). You said: \"\(cut(f.id, 160))\" Did you stick to it?")
    guard let a = prompt("  " + aqua("yes / partly / no") + dim("  (add a few words if you like)") + "\n  " + aqua("› ")), !a.isEmpty else { throw Fail("Answer that first, then ask again.") }
    _ = try call(Request(cmd: "followup", answer: a)); print("  " + dim("Noted. That's how you'll spot patterns.") + "\n")
}
func negotiate(_ first: String?) throws {
    var st = try call(Request(cmd: "status")).status!
    let f = spinning("Checking your calendar and reminders") { readFacts(st) }
    dashboard(st, f)
    guard let mode = st.mode, let end = st.modeEnd, st.pausedUntil == nil else { print(""); return }
    let tz = st.config.tz
    try followUp(st); st = try call(Request(cmd: "status")).status!
    if let c = st.cooldownUntil { say("Take a breather. You can ask again at \(format(c, "HH:mm", tz)).", gold); return }
    guard st.used < mode.limits.allowanceMinutes else { say("Your allowance is used up. Everything opens at \(format(end, "HH:mm", tz)).", gold); return }
    guard st.hasKey else { throw Fail("No OpenRouter key yet. An admin can add it with: sudo holdup key") }
    print("\n  " + (st.talking ? "Let's carry on. What's your answer?" : bold("What do you need, and why now?")) + dim("  Enter to leave"))
    var next = first
    while true {
        let text: String
        if let n = next { text = n; next = nil; print("  " + aqua("› ") + n) } else { guard let t = prompt("  " + aqua("› ")), !t.isEmpty else { print("\n  " + dim("Good call.") + "\n"); return }; text = t }
        let d: Decision
        do { d = try spinning("Thinking it over") { try call(Request(cmd: "say", text: text, facts: f)).decision! } }
        catch { say("\(error)", red); print("  " + dim("Really urgent? holdup emergency") + "\n"); return }
        switch d.decision {
        case "ask": say(d.message)
        case "grant":
            say(d.message, green)
            let now = try call(Request(cmd: "status")).status!, g = now.grants.first { $0.id == d.resource }
            panel("Open", [green("● ") + cut(g?.name ?? d.resource, width - 6), dim("Locks at ") + bold(format(g?.until ?? 0, "HH:mm", tz)) + dim("  ·  \(d.minutes) min  ·  finished early? ") + aqua("holdup done")]); print(""); return
        default: say(d.message, d.decision == "later" ? gold : red); print("  " + dim("You can ask again in \(mode.limits.cooldownMinutes) minutes.") + "\n"); return
        }
    }
}
func emergency(_ id: String?) throws {
    let st = try call(Request(cmd: "status")).status!
    guard let mode = st.mode else { throw Fail("No mode is running, so nothing is blocked.") }
    guard !st.emergencyUsed else { throw Fail("The emergency pass is used. Your friend can still approve a break: holdup friend 15") }
    header(st)
    var pick = id
    if pick == nil {
        panel("Emergency pass · \(mode.limits.emergencyMinutes) minutes, once per mode", st.resources.enumerated().map { aqua(pad("\($0.offset + 1)", 4)) + cut($0.element.name, width - 8) })
        guard let a = prompt("\n  Which one? " + aqua("› ")), let n = Int(a), st.resources.indices.contains(n - 1) else { print("  " + dim("Nothing opened.") + "\n"); return }
        pick = st.resources[n - 1].id
    }
    guard let why = prompt("  What's the emergency? " + aqua("› ")), !why.isEmpty else { print("  " + dim("Nothing opened.") + "\n"); return }
    let r = try call(Request(cmd: "emergency", text: why, resource: pick)).status!
    say("Open until \(format(r.grants.first { $0.id == pick }?.until ?? 0, "HH:mm", st.config.tz)). It's in your log.", green)
}
func history() throws {
    let r = try call(Request(cmd: "log")), st = r.status!, tz = st.config.tz, all = r.entries ?? []
    let names = Dictionary(uniqueKeysWithValues: st.config.resources.map { ($0.id, $0.name) })
    header(st)
    let shown = all.filter { $0.kind != "followup" }.suffix(15)
    guard !shown.isEmpty else { panel("Requests", [dim("Nothing yet.")]); print(""); return }
    let label: [String: (String, (String) -> String)] = ["grant": ("yes", green), "deny": ("no", red), "later": ("later", gold), "emergency": ("pass", gold), "friend": ("friend", aqua), "abandoned": ("left", dim)]
    panel("Requests", shown.flatMap { e -> [String] in
        let (w, c) = label[e.kind] ?? (e.kind, dim)
        return [dim(pad(format(e.time, "d MMM HH:mm", tz), 14)) + c(pad(w, 8)) + cut(names[e.resource] ?? "", width - 36) + dim(e.minutes > 0 ? "  \(e.minutes) min" : ""), pad("", 14) + faint(cut(e.reason, width - 19))]
    })
    let asks = all.filter { ["grant", "deny", "later", "emergency"].contains($0.kind) }
    guard asks.count >= 3 else { print("\n  " + dim("Patterns show up after a few requests.") + "\n"); return }
    func top<K: Hashable>(_ k: (Entry) -> K) -> [(K, Int)] { Dictionary(grouping: asks, by: k).map { ($0.key, $0.value.count) }.sorted { $0.1 > $1.1 } }
    var p = top(\.category).prefix(5).map { dim(pad(cut($0.0.replacingOccurrences(of: "_", with: " "), 13), 14)) + aqua(String(repeating: "━", count: max(1, $0.1 * 24 / asks.count))) + "  \($0.1)" }
    let hour = top { format($0.time, "HH", tz) }[0], day = top { format($0.time, "EEEE", tz) }[0]
    p += ["", dim("You ask most around ") + bold(hour.0 + ":00") + dim(", and on ") + bold(day.0 + "s") + dim(".")]
    let checks = all.filter { $0.kind == "followup" }, kept = checks.filter { $0.note.lowercased().contains(": y") }.count
    if !checks.isEmpty { p.append(dim("You did what you said ") + bold("\(kept) of \(checks.count)") + dim(" times.")) }
    panel("Patterns · last 4 weeks", p); print("")
}
func showHelp() {
    print("\n  " + bold(aqua("holdup")) + dim("  ask before you open it"))
    for (title, rows) in [
        ("Every day", [("holdup", "see where you are and ask for something"), ("holdup \"why\"", "ask straight away"), ("holdup done", "finish early, get your minutes back"), ("holdup log", "past requests and patterns"), ("holdup emergency", "one short pass, no questions"), ("holdup friend 30", "your friend approves a break")]),
        ("Your schedule", [("holdup modes", "see your modes"), ("holdup set bedtime 22:30-06:00 daily", "change a mode, or make a new one"), ("holdup from focus 2027-02-08", "start it on a date"), ("holdup off bedtime", "switch one off, or on"), ("holdup block bedtime social", "block or allow something in a mode"), ("holdup allowance bedtime 10", "minutes the AI can give"), ("holdup rules bedtime \"...\"", "tell the AI how to judge"), ("holdup remove dinner", "delete a mode")]),
        ("Settings", [("holdup setup", "answer the questions again"), ("holdup about me.txt", "what the AI knows about you, from a file"), ("holdup popup", "see what a reminder looks like"), ("holdup config > my.json", "save everything to a file"), ("holdup apply my.json", "use an edited file"), ("sudo holdup key", "change the OpenRouter key")]),
    ] { print("\n  " + bold(title)); for (x, y) in rows { print("  " + aqua(pad(x, 39)) + dim(y)) } }
    print("")
}
func cli() throws {
    setlocale(LC_ALL, "en_US.UTF-8")
    signal(SIGPIPE, SIG_IGN)
    switch args.first {
    case "_facts":
        let f = (try? JSONDecoder().decode([[String]].self, from: Data((args.count > 1 ? args[1] : "").utf8))) ?? [[], []]
        printFacts(f[0], f[1])
    case "_popup": showPopup(try JSONDecoder().decode(Popup.self, from: Data((args.count > 1 ? args[1] : "").utf8)))
    case "popup":   // see what one looks like
        let c = try? call(Request(cmd: "status")).status!.config
        showPopup(Popup(title: (c.map { named($0, "1 minute left") }) ?? "1 minute left", text: "Finish that sentence and save. This is what a reminder looks like.", until: Date().timeIntervalSince1970 + 60))
    case nil: try negotiate(nil)
    case "status": let st = try call(Request(cmd: "status")).status!; dashboard(st, spinning("Checking your calendar and reminders") { readFacts(st) }); print("")
    case "log": try history()
    case "done": let st = try call(Request(cmd: "done")).status!; say("Locked again. Nice work finishing early.", green); try followUp(st)
    case "emergency": try emergency(args.count > 1 ? args[1] : nil)
    case "friend": exit(friendBreak(args.count > 1 ? args[1] : ""))
    case "modes": print(""); showModes(try call(Request(cmd: "status")).status!.config); print("")
    case "set", "from", "on", "off", "remove", "rules", "block", "allow", "allowance": try modeCommand(args)
    case "setup":
        if args.count > 1 { try writeConfig(setup(try? readConfig(args[1])), args[1]) }   // the installer uses this
        else { let c = try setup(call(Request(cmd: "status")).status!.config); _ = try call(Request(cmd: "configure", config: c)); say("Saved.", green) }
    case "about":
        guard args.count > 1 else { print("\n" + prose(try call(Request(cmd: "status")).status!.config.about, maxAbout) + "\n"); return }
        let text = try String(contentsOfFile: args[1], encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines); try edit { $0.about = text }
    case "config": print(try configText(call(Request(cmd: "status")).status!.config))
    case "apply":
        guard args.count == 2 else { throw Fail("Like this: holdup apply my.json") }
        let c = try readConfig(args[1]); try validate(c); try edit { $0 = c }
    case "help", "-h", "--help": showHelp()
    default: try negotiate(args.joined(separator: " "))
    }
}
/// macOS asks for an administrator's name and password. This program never sees it.
func friendBreak(_ m: String) -> Int32 {
    guard let n = Int(m), (1...480).contains(n) else { fputs("usage: holdup friend MINUTES (1-480)\n", stderr); return 1 }
    return run("/usr/bin/osascript", ["-e", "do shell script \"/Library/Holdup/holdup pause \(n)\" with prompt \"Your friend needs to approve a \(n)-minute break from holdup.\" with administrator privileges"])
}
