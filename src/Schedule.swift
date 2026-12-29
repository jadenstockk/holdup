// When modes run. Uses the timezone in the settings, so changing the Mac's has no effect.
import Foundation

struct Window { let mode: Mode, start: Date, end: Date; var key: String { "\(mode.id)@\(Int(start.timeIntervalSince1970))" } }

/// Every window that starts from yesterday to a week ahead, in order. A window belongs to the day it starts on.
func windows(_ c: Config, _ date: Date) -> [Window] {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = c.tz
    let today = cal.startOfDay(for: date)
    return c.modes.filter(\.on).flatMap { m -> [Window] in
        guard let s = try? minutes(m.start), let e = try? minutes(m.end) else { return [] }
        return (-1...7).compactMap { offset -> Window? in
            let day = cal.date(byAdding: .day, value: offset, to: today)!
            let holiday = c.onHoliday(day), later = holiday && m.holiday != "same" ? c.holiday!.later : 0
            if holiday && m.holiday == "off" { return nil }
            guard m.days.contains(dayNames[cal.component(.weekday, from: day) - 1]) else { return nil }
            if let f = m.from, format(day, "yyyy-MM-dd", c.tz) < f { return nil }
            let endDay = e > s ? day : cal.date(byAdding: .day, value: 1, to: day)!
            guard let a = cal.date(bySettingHour: s / 60, minute: s % 60, second: 0, of: day), let b = cal.date(bySettingHour: e / 60, minute: e % 60, second: 0, of: endDay) else { return nil }
            guard holiday, m.holiday != "same" else { return Window(mode: m, start: a, end: b) }
            // Evenings start later. A mode that runs into the morning still ends when it did.
            let evening = s >= 17 * 60, start = evening ? a.addingTimeInterval(Double(later) * 60) : a
            let end = evening && endDay == day ? b.addingTimeInterval(Double(later) * 60) : b
            return start < end ? Window(mode: gentle(m), start: start, end: end) : nil
        }
    }.sorted { $0.start < $1.start }
}
/// The holiday version of a mode: the same idea, with more room.
func gentle(_ m: Mode) -> Mode {
    var m = m, l = m.limits
    l.allowanceMinutes *= 3; l.maxSessionMinutes = max(l.maxSessionMinutes, min(60, l.maxSessionMinutes * 2)); l.cooldownMinutes /= 3
    l.emergencyMinutes = max(l.emergencyMinutes, min(30, l.emergencyMinutes * 2)); l.maxMessages = min(20, l.maxMessages + 2)
    m.limits = l; return m
}
/// If two modes overlap, the one listed first in the settings wins.
func activeWindow(_ c: Config, _ date: Date) -> Window? {
    let live = windows(c, date).filter { $0.start <= date && date < $0.end }
    for m in c.modes { if let w = live.first(where: { $0.mode.id == m.id }) { return w } }
    return nil
}
func nextWindow(_ c: Config, _ date: Date) -> Window? { windows(c, date).first { $0.start > date } }
/// You can change your settings freely, but not during a mode or just before one. Returns why not.
func editLock(_ c: Config, _ date: Date) -> String? {
    let gap = Double(c.editLockMinutes) * 60
    // Modes can follow each other closely, so find when settings really open again.
    func free(_ w: Window) -> String {
        var end = w.end
        for n in windows(c, date) where n.start > w.start && n.start.timeIntervalSince(end) < gap { end = max(end, n.end) }
        return format(end, "HH:mm", c.tz)
    }
    if let w = activeWindow(c, date) { return "Settings are locked during \(w.mode.name). Try after \(free(w))." }
    if let w = nextWindow(c, date), w.start.timeIntervalSince(date) < gap {
        return "\(w.mode.name) starts at \(format(w.start, "HH:mm", c.tz)), and settings lock \(c.editLockMinutes) minutes before. Try after \(free(w))."
    }
    return nil
}
let weekOrder = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
func parseDays(_ s: String) throws -> [String] {
    switch s.lowercased() { case "daily", "everyday": return weekOrder; case "weekdays": return Array(weekOrder.prefix(5)); case "weekends": return ["sat", "sun"]; default: break }
    var out = Set<String>()
    for part in s.lowercased().split(separator: ",") {
        let ends = part.split(separator: "-").map { String($0.trimmingCharacters(in: .whitespaces).prefix(3)) }
        guard (1...2).contains(ends.count), let a = weekOrder.firstIndex(of: ends[0]), let b = weekOrder.firstIndex(of: ends.last!) else { throw Fail("bad days '\(s)', use e.g. mon-fri, mon,wed or daily") }
        var i = a; out.insert(weekOrder[i]); while i != b { i = (i + 1) % 7; out.insert(weekOrder[i]) }
    }
    guard !out.isEmpty else { throw Fail("which days? e.g. mon-fri") }
    return weekOrder.filter(out.contains)
}
func describeDays(_ d: [String]) -> String {
    let n = weekOrder.indices.filter { d.contains(weekOrder[$0]) }
    if n.count == 7 { return "every day" }
    if n.count > 2, n.last! - n.first! == n.count - 1 { return "\(weekOrder[n.first!])-\(weekOrder[n.last!])" }
    return n.map { weekOrder[$0] }.joined(separator: ", ")
}
/// "22:30-06:30"
func parseTimes(_ s: String) throws -> (String, String) {
    let p = s.split(separator: "-").map { $0.trimmingCharacters(in: .whitespaces) }
    guard p.count == 2 else { throw Fail("bad times '\(s)', use e.g. 22:30-06:30") }
    let t = try p.map { x -> String in let m = try minutes(x); return String(format: "%02d:%02d", m / 60, m % 60) }
    guard t[0] != t[1] else { throw Fail("start and end are the same") }
    return (t[0], t[1])
}
