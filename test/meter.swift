import Foundation
_ = activityDir
var bad = false
func ok(_ what: String, _ good: Bool) { print(good ? "PASS" : "FAIL", what); if !good { bad = true } }
let here = Place(app: "a", name: "A", site: nil), other = Place(app: "b", name: "B", site: nil)
/// One sample every two seconds. `keys` are the seconds at which a key was pressed.
func total(_ seconds: Int, keys: Set<Int>, watching: Bool = false, place: (Int) -> Place? = { _ in here }) -> [Credit] {
    var m = Meter(), out: [Credit] = [], idle = 0.0
    for t in stride(from: 0, through: seconds, by: 2) {
        idle = keys.contains(t) ? 0 : idle + 2
        out += m.feed(Sample(time: Double(t), place: place(t), idle: idle, watching: watching && idle > 20))
    }
    return out
}
func sum(_ c: [Credit], watching: Bool = false, _ p: Place? = nil) -> Double { c.filter { $0.watching == watching && (p == nil || $0.place == p) }.reduce(0) { $0 + $1.seconds } }
let typing = Set(stride(from: 2, through: 600, by: 2))
ok("ten minutes of typing is ten minutes", sum(total(600, keys: typing)) == 600)
ok("an app left open counts nothing", sum(total(3600, keys: [])) <= 4)
ok("reading for 90 seconds between scrolls counts", sum(total(600, keys: Set(stride(from: 90, through: 600, by: 90)))) >= 540)
ok("a four minute walk away does not", sum(total(600, keys: typing.subtracting(302...540))) < 370)
ok("a video counts as watching, not active", { let c = total(600, keys: [2], watching: true); return sum(c) <= 4 && sum(c, watching: true) > 590 }())
ok("switching apps splits the time", { let c = total(600, keys: typing) { $0 <= 300 ? here : other }; return sum(c, here) == 300 && sum(c, other) == 300 }())
ok("a locked screen counts nothing", sum(total(600, keys: typing) { _ in nil }) == 0)
var m = Meter(); _ = m.feed(Sample(time: 0, place: here, idle: 0, watching: false))
ok("sleep is not counted", m.feed(Sample(time: 5000, place: here, idle: 0, watching: false)).isEmpty)
var s = Streak(); s.add(60, at: 60); s.add(60, at: 120); ok("a streak adds up", s.seconds == 120); s.add(2, at: 500); ok("five minutes off resets it", s.seconds == 2)
ok("only the site name is kept", siteName("https://www.youtube.com/watch?v=x") == "youtube.com" && siteName("file:///a") == nil && siteName("") == nil)
var d = Day(date: "2026-12-29"); d.apps["a"] = Usage(name: "A", active: 90, watching: 5); saveDay(d)
ok("days are saved, for you only", loadDay("2026-12-29").active == 90 && ((try? FileManager.default.attributesOfItem(atPath: activityDir + "/2026-12-29.json"))?[.posixPermissions] as? Int) == 0o600)
exit(bad ? 1 : 0)
