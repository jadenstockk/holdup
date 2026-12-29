// Active screen time. Counts what you really use, not what happens to be open, and never leaves this Mac.
import AppKit
import IOKit.pwr_mgt

struct Usage: Codable { var name: String; var active = 0.0, watching = 0.0 }
struct Day: Codable {
    var date: String
    var apps: [String: Usage] = [:], sites: [String: Double] = [:], hours = [Double](repeating: 0, count: 24)
    var told: Int?   // how many daily goal reminders were shown
    var active: Double { apps.values.reduce(0) { $0 + $1.active } }
    var watching: Double { apps.values.reduce(0) { $0 + $1.watching } }
}

// MARK: deciding what counts
struct Place: Equatable { var app: String, name: String; var site: String? }
struct Sample { var time: Double, place: Place?, idle: Double, watching: Bool }   // no place: locked, asleep or switched away
struct Credit: Equatable { var place: Place, seconds: Double, watching: Bool }
/// Time counts once a key, click or scroll shows you were there. A pause to read is held back,
/// and counts if you carry on within `grace` seconds. If you don't, you had left, and none of it counts.
struct Meter {
    let grace = 120.0, gap = 20.0
    var last: Double?, held: [Credit] = []
    mutating func feed(_ s: Sample) -> [Credit] {
        defer { last = s.time }
        guard let place = s.place, let l = last, s.time > l, s.time - l <= gap else { held = []; return [] }
        let step = s.time - l
        held.append(Credit(place: place, seconds: step, watching: false))
        if s.idle <= step + 0.5 { defer { held = [] }; return held }
        if s.watching { defer { held = [] }; return held.map { Credit(place: $0.place, seconds: $0.seconds, watching: true) } }
        if s.idle > grace { held = [] }
        return []
    }
}
/// How long you've gone without a real break of five minutes.
struct Streak {
    var seconds = 0.0, lastSeen = 0.0
    mutating func add(_ s: Double, at t: Double) { if t - lastSeen > 300 { seconds = 0 }; seconds += s; lastSeen = t }
}

// MARK: files, one per day, readable only by you
let activityDir = option("--activity") ?? NSHomeDirectory() + "/Library/Application Support/Holdup/activity"
func dayName(_ d: Date) -> String { format(d, "yyyy-MM-dd", .current) }
func loadDay(_ name: String) -> Day {
    FileManager.default.contents(atPath: "\(activityDir)/\(name).json").flatMap { try? JSONDecoder().decode(Day.self, from: $0) } ?? Day(date: name)
}
func saveDay(_ d: Day) {
    let fm = FileManager.default, path = "\(activityDir)/\(d.date).json"
    try? fm.createDirectory(atPath: activityDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    try? JSONEncoder().encode(d).write(to: URL(fileURLWithPath: path), options: .atomic); chmod(path, 0o600)
}
/// Keeps three months.
func pruneDays() {
    let oldest = dayName(now().addingTimeInterval(-90 * 86400)) + ".json"
    for f in (try? FileManager.default.contentsOfDirectory(atPath: activityDir)) ?? [] where f.range(of: "^\\d{4}-\\d{2}-\\d{2}\\.json$", options: .regularExpression) != nil && f < oldest {
        unlink("\(activityDir)/\(f)")
    }
}
func lastDays(_ n: Int) -> [Day] {
    (0..<n).reversed().map { loadDay(dayName(Calendar.current.date(byAdding: .day, value: -$0, to: now())!)) }
}
func ranked(_ days: [Day]) -> (apps: [Usage], sites: [(String, Double)]) {
    var apps: [String: Usage] = [:], sites: [String: Double] = [:]
    for d in days {
        for (k, u) in d.apps { var a = apps[k] ?? Usage(name: u.name); a.active += u.active; a.watching += u.watching; apps[k] = a }
        for (k, v) in d.sites { sites[k, default: 0] += v }
    }
    return (apps.values.sorted { $0.active + $0.watching > $1.active + $1.watching }, sites.sorted { $0.value > $1.value }.map { ($0.key, $0.value) })
}
func duration(_ s: Double) -> String { let m = Int(s / 60); return m < 1 ? "<1 min" : m < 60 ? "\(m) min" : "\(m / 60) h \(m % 60) min" }

// MARK: watching the Mac
/// Browsers that can say which page is in front, and how to ask. Private windows are skipped where the browser says so.
let chromium = "try\nif mode of front window is \"incognito\" then return \"\"\nend try\nreturn URL of active tab of front window"
let browsers: [String: String] = [
    "com.apple.Safari": "return URL of front document",
    "com.ardia.browser": "if incognito of front window then return \"\"\nreturn URL of active tab of front window",
    "com.google.Chrome": chromium, "com.brave.Browser": chromium, "com.microsoft.edgemac": chromium, "com.vivaldi.Vivaldi": chromium, "company.thebrowser.Browser": chromium,
]
/// Only the site's name, never the page.
func siteName(_ url: String) -> String? {
    guard let u = URLComponents(string: url.trimmingCharacters(in: .whitespacesAndNewlines)), ["http", "https"].contains(u.scheme ?? ""), let h = u.host?.lowercased(), !h.isEmpty else { return nil }
    return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
}
func askBrowser(_ id: String) -> String? {
    guard let how = browsers[id] else { return nil }
    let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    p.arguments = ["-e", "with timeout of 3 seconds\ntell application id \"\(id)\"\n\(how)\nend tell\nend timeout"]
    p.standardOutput = out; p.standardError = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return nil }
    let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
    return siteName(String(data: d, encoding: .utf8) ?? "")
}
func idleSeconds() -> Double { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: CGEventType(rawValue: ~0)!) }
func screenInUse() -> Bool {
    let s = CGSessionCopyCurrentDictionary() as? [String: Any]
    return s?["kCGSSessionOnConsoleKey"] as? Bool ?? false && !(s?["CGSSessionScreenIsLocked"] as? Bool ?? false) && CGDisplayIsAsleep(CGMainDisplayID()) == 0
}
/// Is this app, or one of its helpers, keeping the display awake? That's how a playing video or a call looks.
func keepsDisplayOn(_ app: NSRunningApplication) -> Bool {
    var found: Unmanaged<CFDictionary>?
    guard IOPMCopyAssertionsByProcess(&found) == kIOReturnSuccess, let all = found?.takeRetainedValue() as? [NSNumber: [[String: Any]]], let home = app.bundleURL?.path else { return false }
    return all.contains { pid, list in
        guard list.contains(where: { ["NoDisplaySleepAssertion", "PreventUserIdleDisplaySleep"].contains($0["AssertType"] as? String ?? "") }) else { return false }
        if pid.int32Value == app.processIdentifier { return true }
        var buf = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid.int32Value, &buf, 4096) > 0 && String(cString: buf).hasPrefix(home + "/")
    }
}
final class Tracker {
    var meter = Meter(), streak = Streak(), day = loadDay(dayName(now())), trackSites = false
    private var site: (app: String, name: String?, at: Double)?, asking = false, saved = 0.0
    private let queue = DispatchQueue(label: "holdup.sites")
    func place(_ app: NSRunningApplication, _ t: Double) -> Place {
        let id = app.bundleIdentifier ?? "unknown"
        if trackSites, browsers[id] != nil, !asking, site?.app != id || t - site!.at > 4 {
            asking = true
            queue.async { let s = askBrowser(id); DispatchQueue.main.async { self.site = (id, s, ProcessInfo.processInfo.systemUptime); self.asking = false } }
        }
        return Place(app: id, name: app.localizedName ?? id, site: trackSites && site?.app == id ? site?.name : nil)
    }
    /// Called every two seconds.
    func sample() {
        let t = ProcessInfo.processInfo.systemUptime, idle = idleSeconds(), app = screenInUse() ? NSWorkspace.shared.frontmostApplication : nil
        let here = app.flatMap { $0.bundleIdentifier == "com.apple.loginwindow" ? nil : place($0, t) }
        add(meter.feed(Sample(time: t, place: here, idle: idle, watching: idle > 20 && app.map(keepsDisplayOn) ?? false)), t)
    }
    func add(_ credits: [Credit], _ t: Double) {
        let today = dayName(now())
        if day.date != today { saveDay(day); day = loadDay(today); pruneDays() }
        let hour = Calendar.current.component(.hour, from: now())
        for c in credits {
            var u = day.apps[c.place.app] ?? Usage(name: c.place.name)
            if c.watching { u.watching += c.seconds } else { u.active += c.seconds }
            day.apps[c.place.app] = u; day.hours[hour] += c.seconds
            if let s = c.place.site { day.sites[s, default: 0] += c.seconds }
            streak.add(c.seconds, at: t)
        }
        if t - saved > 20, !credits.isEmpty { saved = t; saveDay(day) }
    }
}

// MARK: `holdup time`
func showTime(_ week: Bool) {
    let days = week ? lastDays(7) : [loadDay(dayName(now()))], (apps, sites) = ranked(days)
    let active = days.reduce(0) { $0 + $1.active }, watching = days.reduce(0) { $0 + $1.watching }
    logo(week ? "active time, last 7 days" : "active time today")
    guard let top = apps.first else { panel("Screen time", [dim("Nothing yet. It counts while the menu bar app is running.")]); print(""); return }
    let inner = width - 4, most = top.active + top.watching
    func row(_ name: String, _ s: Double, _ of: Double, _ note: String = "") -> String {
        let room = min(18, inner - 38), n = max(1, Int(s / of * Double(room)))
        return pad(cut(name, 21), 22) + coral(String(repeating: "━", count: n)) + pad("", room - n) + "  " + pad(duration(s), 12) + dim(note)
    }
    panel(week ? "This week" : "Today", [bold(duration(active)) + dim(" active") + (watching > 60 ? dim("  ·  ") + duration(watching) + dim(" watching") : "") + (week ? dim("  ·  \(duration(active / 7)) a day") : "")])
    panel("Apps", apps.prefix(8).map { row($0.name, $0.active + $0.watching, most, $0.watching > 60 && inner > 64 ? "\(duration($0.watching)) watched" : "") })
    if let s = sites.first { panel("Websites", sites.prefix(8).map { row($0.0, $0.1, s.1) }) }
    if week {
        let peak = max(1, days.map { $0.active + $0.watching }.max()!), df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
        panel("Days", days.map { d in row(df.date(from: d.date).map { format($0, "EEE d MMM", .current) } ?? d.date, d.active + d.watching, peak) })
    } else {
        let peak = max(1, days[0].hours.max()!), bars = Array(" ▁▂▃▄▅▆▇█")
        let line = days[0].hours.map { $0 == 0 ? faint("··") : coral(String(repeating: bars[max(1, Int(($0 / peak * 8).rounded()))], count: 2)) }.joined()
        panel("By hour", [line, dim(pad("0", 12) + pad("6", 12) + pad("12", 12) + "18")])
    }
    print("")
}
