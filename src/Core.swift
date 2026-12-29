// Settings, saved state, schedule and log.
import Foundation
import Darwin

struct Fail: Error, CustomStringConvertible { let description: String; init(_ s: String) { description = s } }

/// Something you can ask for. It is blocked whenever an active mode lists it, unless it has been granted.
struct Resource: Codable, Equatable {
    var id: String, name: String
    var apps: [String]?, commands: [String]?, websites: [String]?, folders: [String]?
}
struct Limits: Codable, Equatable {
    var allowanceMinutes, maxSessionMinutes, cooldownMinutes, emergencyMinutes, maxMessages: Int
    var urgentMinutes: Int?                          // kept aside for real urgent fixes, on top of the allowance
    var urgent: Int { urgentMinutes ?? 15 }
}
/// A named stretch of time with its own blocks and rules: uni, bedtime, family dinner...
struct Mode: Codable, Equatable {
    var id: String, name: String, on: Bool
    var days: [String], start: String, end: String   // an end before the start means the next morning
    var from: String?                                // first day it applies, yyyy-MM-dd
    var block: [String]                              // resource ids, or ["*"] for everything
    var warn: [Int]                                  // minutes before the start to send a reminder
    var rules: String                                // guidance for the AI, in plain words
    var limits: Limits
    var nudges: [String]?                            // popup lines for this mode, instead of the general ones
    var holiday: String?                             // during a holiday: "gentle" (the default), "off" or "same"
    func blocks(_ r: Resource) -> Bool { block.contains("*") || block.contains(r.id) }
}
/// Looser rules until a date. It always has an end, so it can't quietly become the normal setting.
struct Holiday: Codable, Equatable {
    var until: String                                // the last day, yyyy-MM-dd
    var laterMinutes: Int?                           // how much later evenings start
    var later: Int { laterMinutes ?? 60 }
}
struct Config: Codable, Equatable {
    var user: String, timezone: String, model: String, about: String
    var suspendAdmin: Bool, editLockMinutes: Int
    var calendars: [String], reminderLists: [String]
    var modes: [Mode], resources: [Resource]
    var firstName: String?, nudges: [String]?        // used in popups
    var holiday: Holiday?
    var breakMinutes: Int?, goalMinutes: Int?        // screen time reminders. Only holidays have them unless set; 0 is off
    var trackSites: Bool?                            // also count time per website
    var tz: TimeZone { TimeZone(identifier: timezone)! }
    func name(_ id: String) -> String { resources.first { $0.id == id }?.name ?? id }
    func names(_ ids: [String]) -> String { ids.map(name).joined(separator: " + ") }
    func onHoliday(_ day: Date) -> Bool { holiday.map { format(day, "yyyy-MM-dd", tz) <= $0.until } ?? false }
}

struct LockedFolder: Codable, Equatable { var path: String, resource: String; var ino: UInt64; var uid: UInt32, gid: UInt32; var mode: UInt16 }
/// One session. It opens everything a job needs, and `kind` says which minutes it used.
struct Grant: Codable, Equatable { var resources: [String], reason: String; var from: Double, until: Double; var kind = "normal", warned = false; var wrapUp: String? }
struct FollowUp: Codable, Equatable { var resources: [String], reason: String }
/// The one message on screen. A new one replaces it, so they can never pile up.
struct Notice: Codable, Equatable { var id: Int, rank: Int, time: Double, title: String, text: String; var until: Double?; var canFinish = false }
struct State: Codable, Equatable {
    var pausedUntil: Double = 0
    var folders: [LockedFolder] = []
    var adminSuspended = false
    var grants: [Grant] = []
    var period = "", usedMinutes = 0, emergencyUsed = false, urgentUsed = 0
    var cooldownUntil: Double = 0, urgentWaitUntil: Double = 0
    var followUp: FollowUp?
    var notice: Notice?
    var announced: [String] = []                     // so a restart doesn't say things twice
    init() {}
    /// Reads each part separately, so an older or partly damaged file never loses track of locked folders.
    init(from d: Decoder) throws {
        let b = try d.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ k: CodingKeys, _ other: T) -> T { (try? b.decodeIfPresent(T.self, forKey: k)) ?? other }
        folders = try b.decodeIfPresent([LockedFolder].self, forKey: .folders) ?? []
        adminSuspended = try b.decodeIfPresent(Bool.self, forKey: .adminSuspended) ?? false
        pausedUntil = get(.pausedUntil, 0); grants = get(.grants, []); period = get(.period, "")
        usedMinutes = get(.usedMinutes, 0); emergencyUsed = get(.emergencyUsed, false); urgentUsed = get(.urgentUsed, 0)
        cooldownUntil = get(.cooldownUntil, 0); urgentWaitUntil = get(.urgentWaitUntil, 0)
        followUp = get(.followUp, nil); notice = get(.notice, nil); announced = get(.announced, [])
    }
}
struct Entry: Codable { var time: Double; var kind: String; var mode: String?; var resource = "", reason = "", category = "", note = ""; var minutes = 0 }

/// Free text with its line breaks, but nothing that could upset a terminal.
func prose(_ s: String, _ max: Int) -> String { String(s.split(separator: "\n", omittingEmptySubsequences: false).map { tidy(String($0), max) }.joined(separator: "\n").prefix(max)) }
let maxAbout = 6000

// MARK: options (the overrides exist for testing)
var args = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    let v = args[i + 1]; args.removeSubrange(i...(i + 1)); return v
}
let base = option("--base") ?? "/Library/Holdup"
let socketPath = option("--socket") ?? "/private/var/run/holdup.sock"
let hostsOverride = option("--hosts")
let hostsPath = hostsOverride ?? "/private/etc/hosts"
let adminFile = option("--admin-file")   // tests use a text file instead of the real admin group
let appsIn = option("--apps-in")          // tests may only close programs inside this folder
let aiURL = URL(string: option("--ai-url") ?? "https://openrouter.ai/api/v1/chat/completions")!
let clockOffset = option("--now").flatMap { ISO8601DateFormatter().date(from: $0) }.map { $0.timeIntervalSinceNow } ?? 0
func now() -> Date { Date().addingTimeInterval(clockOffset) }
func epoch() -> Double { now().timeIntervalSince1970 }
func log(_ s: String) { print("\(ISO8601DateFormatter().string(from: now())) \(s)"); fflush(stdout) }

func format(_ d: Date, _ f: String, _ tz: TimeZone) -> String {
    let df = DateFormatter(); df.locale = Locale(identifier: "en_GB"); df.timeZone = tz; df.dateFormat = f; return df.string(from: d)
}
func format(_ t: Double, _ f: String, _ tz: TimeZone) -> String { format(Date(timeIntervalSince1970: t), f, tz) }

// MARK: settings
let dayNames = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
let neverApps: Set<String> = ["com.apple.finder", "com.apple.dock", "com.apple.loginwindow", "com.apple.systempreferences", "com.apple.Terminal"]
let neverCommands: Set<String> = ["launchd", "zsh", "bash", "sh", "login", "sudo", "holdup", "Terminal", "Finder", "WindowServer"]

func minutes(_ s: String) throws -> Int {
    let p = s.split(separator: ":", omittingEmptySubsequences: false).map { Int($0) }
    guard p.count == 2, let h = p[0], let m = p[1], (0...23).contains(h), (0...59).contains(m) else { throw Fail("bad time '\(s)', use HH:MM") }
    return h * 60 + m
}
func readConfig(_ path: String) throws -> Config { try JSONDecoder().decode(Config.self, from: Data(contentsOf: URL(fileURLWithPath: path))) }
func configText(_ c: Config) throws -> String {
    let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return String(data: try e.encode(c), encoding: .utf8)!
}
func writeConfig(_ c: Config, _ path: String) throws { try (configText(c) + "\n").write(toFile: path, atomically: true, encoding: .utf8) }
func loadConfig() throws -> Config { let c = try readConfig(base + "/config.json"); try validate(c); return c }
func validate(_ c: Config) throws {
    guard TimeZone(identifier: c.timezone) != nil else { throw Fail("unknown timezone '\(c.timezone)'") }
    guard getpwnam(c.user) != nil else { throw Fail("no such user '\(c.user)'") }
    guard c.model == "apple" || c.model.range(of: "^[^ /]+/[^ ]+$", options: .regularExpression) != nil else { throw Fail("the model must be apple, or an OpenRouter one like \(cloudModel)") }
    guard c.about.count <= maxAbout else { throw Fail("The text about you is too long: \(c.about.count) of \(maxAbout) characters") }
    guard (0...720).contains(c.editLockMinutes) else { throw Fail("editLockMinutes must be 0 to 720") }
    for (what, ids) in [("mode", c.modes.map(\.id)), ("resource", c.resources.map(\.id))] {
        guard Set(ids).count == ids.count else { throw Fail("two \(what)s share an id") }
        for i in ids where i.range(of: "^[a-z0-9-]{1,30}$", options: .regularExpression) == nil { throw Fail("bad \(what) id '\(i)', use letters, numbers and dashes") }
    }
    for m in c.modes {
        for d in m.days where !dayNames.contains(d) { throw Fail("unknown day '\(d)', use mon, tue, ...") }
        guard !m.days.isEmpty, try minutes(m.start) != minutes(m.end) else { throw Fail("\(m.id): needs at least one day, and different start and end times") }
        if let f = m.from, f.range(of: "^\\d{4}-\\d{2}-\\d{2}$", options: .regularExpression) == nil { throw Fail("bad date '\(f)', use YYYY-MM-DD") }
        for b in m.block where b != "*" && !c.resources.contains(where: { $0.id == b }) { throw Fail("\(m.id) blocks '\(b)', which isn't in resources") }
        guard [nil, "gentle", "off", "same"].contains(m.holiday) else { throw Fail("\(m.id): holiday must be gentle, off or same") }
        let l = m.limits
        guard l.allowanceMinutes >= 0, l.maxSessionMinutes > 0, l.cooldownMinutes >= 0, (0...120).contains(l.emergencyMinutes), (0...60).contains(l.urgent), (1...20).contains(l.maxMessages) else { throw Fail("\(m.id): bad limits") }
    }
    if let h = c.holiday {
        guard h.until.range(of: "^\\d{4}-\\d{2}-\\d{2}$", options: .regularExpression) != nil else { throw Fail("bad date '\(h.until)', use YYYY-MM-DD") }
        guard (0...180).contains(h.later) else { throw Fail("laterMinutes must be 0 to 180") }
    }
    guard [nil, 0].contains(c.breakMinutes) || (10...240).contains(c.breakMinutes!) else { throw Fail("breaks must be every 10 to 240 minutes, or off") }
    guard [nil, 0].contains(c.goalMinutes) || (15...960).contains(c.goalMinutes!) else { throw Fail("the daily goal must be 15 to 960 minutes, or off") }
    for r in c.resources {
        for a in r.apps ?? [] where neverApps.contains(a) { throw Fail("refusing to block \(a)") }
        for x in r.commands ?? [] where neverCommands.contains(x) || x.contains("/") || x.isEmpty { throw Fail("refusing to block command '\(x)'") }
        for w in r.websites ?? [] where w.range(of: "^[a-z0-9-]+(\\.[a-z0-9-]+)+$", options: .regularExpression) == nil || w == "openrouter.ai" { throw Fail("bad website '\(w)', use e.g. youtube.com") }
        for f in r.folders ?? [] {
            let p = f.hasSuffix("/*") ? String(f.dropLast(2)) : f, home = "/Users/\(c.user)/"
            guard p.hasPrefix(home), !p.hasSuffix("/"), !p.contains("/.."), !p.contains("*"), !p.hasPrefix(home + "Library") else {
                throw Fail("folder '\(f)' must be inside \(home), outside Library")
            }
        }
    }
}

// MARK: files
let statePath = base + "/state.json"
func loadState() -> State {
    for p in [statePath, statePath + ".old"] {
        if let d = FileManager.default.contents(atPath: p), let s = try? JSONDecoder().decode(State.self, from: d) { return s }
    }
    return State()
}
func saveState(_ s: State) throws {
    // The last good copy is kept, because it is the only record of what to unlock.
    if let d = FileManager.default.contents(atPath: statePath), (try? JSONDecoder().decode(State.self, from: d)) != nil {
        try? d.write(to: URL(fileURLWithPath: statePath + ".old"), options: .atomic); chmod(statePath + ".old", 0o600)
    }
    try JSONEncoder().encode(s).write(to: URL(fileURLWithPath: statePath), options: .atomic)
    chmod(statePath, 0o600)
}
func record(_ e: Entry) {
    guard var d = try? JSONEncoder().encode(e) else { return }
    d.append(10)
    let fd = open(base + "/requests.jsonl", O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC, 0o600)
    guard fd >= 0 else { return }
    _ = d.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }; close(fd)
}
func entries(days: Int) -> [Entry] {
    let text = (try? String(contentsOfFile: base + "/requests.jsonl", encoding: .utf8)) ?? "", cut = epoch() - Double(days) * 86400
    return text.split(separator: "\n").compactMap { try? JSONDecoder().decode(Entry.self, from: Data($0.utf8)) }.filter { $0.time >= cut }
}
@discardableResult func run(_ tool: String, _ a: [String]) -> Int32 {
    let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = a
    p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return -1 }
    p.waitUntilExit(); return p.terminationStatus
}
