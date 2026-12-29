// The menu bar app. Runs as you, never as root: it shows things, asks the service, and counts active time.
import AppKit
import SwiftUI

struct Line: Identifiable { let id = UUID(); var mine: Bool, text: String }

final class Model: ObservableObject {
    @Published var status: Status?
    @Published var problem: String?
    @Published var judge: String?      // why the AI can't answer yet
    @Published var lines: [Line] = []
    @Published var thinking = false
    @Published var today = Day(date: "")
    @Published var draft = ""
    @Published var urgent = false
    @Published var clock = epoch()
    let tracker = Tracker(), presenter = Presenter()
    private var seen: Int?, polling = false, breaks = 0
    private let queue = DispatchQueue(label: "holdup.calls", attributes: .concurrent)

    /// Runs a request away from the main thread, so the menu never freezes.
    func ask(_ r: Request, then: @escaping (Result<Reply, Error>) -> Void) {
        queue.async { let a = Result { try call(r) }; DispatchQueue.main.async { then(a) } }
    }
    func poll() {
        guard !polling else { return }; polling = true
        ask(Request(cmd: "status")) { [self] a in
            polling = false
            switch a {
            case .success(let r): problem = nil; status = r.status; tracker.trackSites = r.status?.config.trackSites ?? false; notices(); checkJudge()
            case .failure(let e): problem = "\(e)"; status = nil
            }
        }
    }
    func checkJudge() {
        guard let s = status, s.mode != nil || s.config.model == "apple" else { judge = nil; return }
        queue.async { let p = judgeProblem(s.config.model, hasKey: s.hasKey); DispatchQueue.main.async { if self.judge != p { self.judge = p } } }
    }
    func notices() {
        guard let n = status?.notice else { seen = seen ?? 0; if presenter.showing?.canFinish == true { presenter.hide() }; return }
        defer { seen = n.id }
        if n.id != seen, epoch() - n.time < 30 { presenter.show(n) { [self] in done() } }
    }
    func tick() {
        clock = epoch(); tracker.sample(); today = tracker.day; poll(); screenTime()
    }
    /// Breaks and a daily goal. On by default only during a holiday, when nothing else is holding you back.
    func screenTime() {
        guard let c = status?.config, let holiday = status?.holiday else { return }
        func remind(_ title: String) { presenter.show(Notice(id: 0, rank: 0, time: epoch(), title: title, text: (holiday ? holidayNudges : c.nudges ?? generalNudges).randomElement() ?? "")) {} }
        let quiet = presenter.showing == nil
        let every = Double(c.breakMinutes ?? (holiday ? 45 : 0)) * 60, n = every > 0 ? Int(tracker.streak.seconds / every) : 0
        if n > breaks, quiet { remind(named(c, "\(duration(tracker.streak.seconds)) without a break")) }
        if n < breaks || quiet { breaks = n }
        let goal = Double(c.goalMinutes ?? (holiday ? 180 : 0)) * 60, spent = tracker.day.active + tracker.day.watching
        // Once at the goal, then every hour past it.
        let step = goal > 0 && spent >= goal ? 1 + Int((spent - goal) / 3600) : 0
        if step > tracker.day.told ?? 0, presenter.showing == nil { tracker.day.told = step; saveDay(tracker.day); remind("\(duration(spent)) of screen today") }
    }
    func say() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines); guard !text.isEmpty, !thinking, let st = status else { return }
        draft = ""; lines.append(Line(mine: true, text: text)); thinking = true; let hurry = urgent
        queue.async {
            let f = readFacts(st), a = Result { try call(Request(cmd: "say", text: text, facts: f, urgent: hurry ? true : nil)) }
            DispatchQueue.main.async { [self] in
                thinking = false
                switch a {
                case .success(let r): status = r.status; lines.append(Line(mine: false, text: r.decision?.message ?? "")); if r.decision?.decision != "ask" { urgent = false }
                case .failure(let e): lines.append(Line(mine: false, text: "\(e)"))
                }
            }
        }
    }
    func done() { act(Request(cmd: "done")) }
    func act(_ r: Request) { ask(r) { [self] a in switch a { case .success(let r): status = r.status; case .failure(let e): lines.append(Line(mine: false, text: "\(e)")) } } }
    func change(_ f: (inout Config) -> Void) { guard var c = status?.config else { return }; f(&c); act(Request(cmd: "configure", config: c)) }
    func holiday(_ days: Int?) { change { c in c.holiday = days.map { Holiday(until: format(now().addingTimeInterval(Double($0) * 86400), "yyyy-MM-dd", c.tz)) } } }
    /// Shown beside the icon: what's left of a session, or a mode that is nearly here.
    var badge: String {
        guard let s = status else { return "" }
        if let g = s.grants.compactMap(\.until).min() { return holdupClock(g) }
        if s.mode == nil, let n = s.next, let u = n.until, u - clock < 900 { return "\(n.name) \(holdupClock(u))" }
        return ""
    }
    func holdupClock(_ t: Double) -> String { let s = Int(max(0, t - clock).rounded(.up)); return String(format: "%d:%02d", s / 60, s % 60) }
}

struct Box<V: View>: View {
    @ViewBuilder var content: V
    var body: some View { VStack(alignment: .leading, spacing: 8) { content }.padding(13).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Look.card)) }
}
struct MenuView: View {
    @ObservedObject var m: Model
    func text(_ s: String, _ size: CGFloat = 13, _ w: Font.Weight = .regular, _ c: Color = Look.ink) -> some View { Text(s).font(.system(size: size, weight: w, design: .rounded)).foregroundStyle(c) }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if let s = m.status { now(s)
                if let p = m.judge { Box { text(p, 12, .regular, Look.soft).fixedSize(horizontal: false, vertical: true); if s.config.model == "apple" { Button("Open settings", action: openAppleSettings).buttonStyle(Pill()) } } }
                if s.mode != nil, s.pausedUntil == nil { talk(s) } } else { Box { text("The holdup service isn't answering.", 13, .semibold); text(m.problem ?? "Starting…", 12, .regular, Look.soft) } }
            time
            if let s = m.status { footer(s) }
        }.padding(14).frame(width: 330).background(Look.back)
    }
    var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: iconImage).resizable().frame(width: 44, height: 44)
            text("holdup", 21, .bold, .white); Spacer()
            if m.status?.holiday == true { text("Holiday", 11, .semibold, Color(nsColor: rgb(0x1D3FD8))).padding(.horizontal, 9).padding(.vertical, 4).background(Capsule().fill(.white)) }
            else { Star().fill(.white).frame(width: 13, height: 17).rotationEffect(.degrees(12)); Star().fill(.white.opacity(0.7)).frame(width: 8, height: 11).offset(x: -5, y: 9) }
        }.padding(.horizontal, 11).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(LinearGradient(colors: [Color(nsColor: rgb(0x1636CF)), Color(nsColor: rgb(0x3F6DF6))], startPoint: .leading, endPoint: .trailing)))
    }
    @ViewBuilder func now(_ s: Status) -> some View {
        let tz = s.config.tz
        Box {
            if let p = s.pausedUntil { text("Break until \(format(p, "HH:mm", tz))", 15, .bold) }
            else if let mode = s.mode, let end = s.modeEnd {
                text("\(mode.name) until \(format(end, "HH:mm", tz))", 15, .bold)
                meter(Double(s.used), Double(max(1, mode.limits.allowanceMinutes)))
                text("\(s.used) of \(mode.limits.allowanceMinutes) minutes used  ·  \(s.urgentLeft) kept for urgent fixes", 11, .regular, Look.soft)
            } else {
                text("Free time", 15, .bold)
                if let n = s.next, let u = n.until { text("Next: \(n.name), \(format(u, u - m.clock < 86400 ? "HH:mm" : "EEE d MMM HH:mm", tz))", 12, .regular, Look.soft) }
            }
            ForEach(s.grants, id: \.id) { g in
                HStack { Circle().fill(Look.sky).frame(width: 7, height: 7); text(g.name, 12, .semibold).lineLimit(2); Spacer(); text(m.holdupClock(g.until ?? 0), 13, .bold, Look.accent).monospacedDigit() }
            }
            if !s.grants.isEmpty { Button("I'm done", action: m.done).buttonStyle(Pill(strong: true)) }
        }
    }
    func meter(_ a: Double, _ b: Double) -> some View {
        GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(Look.tint); Capsule().fill(Look.accent).frame(width: max(a > 0 ? 7 : 0, g.size.width * min(1, a / b))) } }.frame(height: 7)
    }
    @ViewBuilder func talk(_ s: Status) -> some View {
        Box {
            if m.lines.isEmpty { text("What do you need, and why now?", 13, .semibold) }
            ForEach(m.lines.suffix(4)) { l in
                HStack { if l.mine { Spacer(minLength: 30) }
                    text(l.text, 12).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 11).padding(.vertical, 7).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(l.mine ? Look.tint : Look.back))
                    if !l.mine { Spacer(minLength: 30) } }
            }
            if m.thinking { text("Thinking it over…", 12, .regular, Look.soft) }
            HStack(spacing: 7) {
                TextField("Type here", text: $m.draft).textFieldStyle(.plain).font(.system(size: 13, design: .rounded)).foregroundStyle(Look.ink).onSubmit(m.say)
                    .padding(.horizontal, 12).padding(.vertical, 7).background(Capsule().fill(Look.back)).overlay(Capsule().strokeBorder(Look.line))
                Button("Ask", action: m.say).buttonStyle(Pill(strong: true)).disabled(m.thinking)
            }
            HStack {
                Toggle(isOn: $m.urgent) { text("Something live is broken", 11, .regular, Look.soft) }.toggleStyle(.checkbox).disabled(s.urgentLeft == 0)
                Spacer()
                if !s.emergencyUsed, let mode = s.mode, mode.limits.emergencyMinutes > 0 {
                    Menu { ForEach(s.resources, id: \.id) { r in Button(r.name) { m.act(Request(cmd: "emergency", text: m.draft.isEmpty ? "from the menu bar" : m.draft, resource: r.id)) } } }
                        label: { text("Emergency pass", 11) }.menuStyle(.borderlessButton).fixedSize()
                }
            }
        }
    }
    var time: some View {
        let (apps, sites) = ranked([m.today]), top = apps.prefix(4), most = top.first.map { $0.active + $0.watching } ?? 1
        return Box {
            HStack(alignment: .firstTextBaseline) { text("Active today", 13, .semibold); Spacer(); text(duration(m.today.active), 15, .bold, Look.accent) }
            if top.isEmpty { text("Counting starts now.", 12, .regular, Look.soft) }
            ForEach(top, id: \.name) { a in bar(a.name, a.active + a.watching, most) }
            if let s = sites.first { Divider().overlay(Look.line); ForEach(sites.prefix(3), id: \.0) { bar($0.0, $0.1, s.1) } }
            if m.today.watching > 60 { text("Plus \(duration(m.today.watching)) watching", 11, .regular, Look.soft) }
        }
    }
    func bar(_ name: String, _ s: Double, _ most: Double) -> some View {
        HStack(spacing: 8) { text(name, 12).lineLimit(1).frame(width: 96, alignment: .leading); meter(s, most); text(duration(s), 11, .regular, Look.soft).frame(width: 62, alignment: .trailing) }
    }
    func footer(_ s: Status) -> some View {
        HStack {
            Menu {
                if s.config.holiday != nil && s.holiday { Text("Until \(s.config.holiday!.until)"); Button("End the holiday") { m.holiday(nil) } }
                else { ForEach([(6, "1 week"), (13, "2 weeks"), (29, "1 month"), (41, "6 weeks")], id: \.0) { d, name in Button(name) { m.holiday(d) } } }
            } label: { text(s.holiday ? "Holiday" : "Start a holiday", 12) }.menuStyle(.borderlessButton).fixedSize()
            Spacer()
            Menu {
                Toggle("Count time per website", isOn: Binding(get: { s.config.trackSites ?? false }, set: { on in m.change { $0.trackSites = on } }))
                Button("Show a sample reminder") { m.act(Request(cmd: "demo")) }
            } label: { text("More", 12) }.menuStyle(.borderlessButton).fixedSize()
        }.padding(.horizontal, 5)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Model(), popover = NSPopover()
    var item: NSStatusItem!, timer: Timer?
    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let image = picture("menubar", "svg") ?? NSImage(systemSymbolName: "hand.raised.fill", accessibilityDescription: nil)!
        image.isTemplate = true; image.size = NSSize(width: 18, height: 18)
        item.button?.image = image; item.button?.imagePosition = .imageLeading; item.button?.setAccessibilityLabel("holdup")
        item.button?.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        item.button?.target = self; item.button?.action = #selector(toggle)
        popover.behavior = .transient; let host = NSHostingController(rootView: MenuView(m: model)); host.sizingOptions = .preferredContentSize; popover.contentViewController = host
        let t = Timer(timeInterval: 1, repeats: true) { [self] _ in
            model.clock = epoch(); let b = model.badge; if item.button?.title != b { item.button?.title = b }
            beat += 1; if beat % 2 == 0 { model.tick() }
        }
        RunLoop.main.add(t, forMode: .common); timer = t; model.tick()
    }
    var beat = 0
    @objc func toggle() {
        if popover.isShown { popover.performClose(nil); return }
        guard let b = item.button else { return }
        popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY); NSApp.activate(ignoringOtherApps: true); popover.contentViewController?.view.window?.makeKey()
    }
    func applicationWillTerminate(_ n: Notification) { saveDay(model.tracker.day) }
}
func menuBar() throws {
    if let c = try? readConfig(base + "/config.json"), c.user != NSUserName() { return }   // another person's account
    try FileManager.default.createDirectory(atPath: activityDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let one = open(activityDir + "/.running", O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
    guard one >= 0, flock(one, LOCK_EX | LOCK_NB) == 0 else { throw Fail("The menu bar app is already running.") }
    let app = NSApplication.shared, d = AppDelegate(); app.setActivationPolicy(.accessory); app.delegate = d
    signal(SIGTERM, SIG_IGN); let stop = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main); stop.setEventHandler { app.terminate(nil) }; stop.resume()
    withExtendedLifetime((d, stop)) { app.run() }
}

/// `holdup _render menu|card FILE [dark]`: draws a view with made-up data, for the README and for checking changes.
func render(_ what: String, _ file: String, dark: Bool) throws {
    _ = NSApplication.shared
    var c = Config(user: "sam", timezone: TimeZone.current.identifier, model: "apple", about: "", suspendAdmin: true, editLockMinutes: 60, calendars: [], reminderLists: [], modes: [], resources: [], firstName: "Sam")
    let t = epoch(), mode = gentle(winddownMode()); c.modes = [mode]
    let m = Model(); m.lines = [Line(mine: true, text: "My essay is due at midnight and my notes are in Drive"), Line(mine: false, text: "Go for it. I've opened what you need. Finish the conclusion first.")]
    m.status = Status(config: c, mode: mode, modeEnd: t + 5400, next: nil, pausedUntil: nil, cooldownUntil: nil, used: 10, urgentLeft: 15, emergencyUsed: false, locked: true, hasKey: true, talking: false, holiday: true,
        grants: [Named(id: "a", name: "Notes + writing", until: t + 582)], resources: catalog.map { Named(id: $0.id, name: $0.name) }, followUp: nil, notice: nil)
    m.today.apps = ["a": Usage(name: "Safari", active: 4380, watching: 1500), "b": Usage(name: "Obsidian", active: 2700), "c": Usage(name: "Xcode", active: 1980), "d": Usage(name: "Messages", active: 840)]
    m.today.sites = ["youtube.com": 2100, "github.com": 1260, "wikipedia.org": 540]
    let view: NSView = what == "card" ? NSHostingView(rootView: CardView(notice: Notice(id: 1, rank: 4, time: t, title: "3 minutes left, Sam", text: "Finish that last paragraph, then hand it in.", until: t + 174, canFinish: true), close: {}, finish: {}))
        : NSHostingView(rootView: MenuView(m: m).clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous)))
    let w = NSWindow(contentRect: NSRect(origin: .zero, size: view.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
    w.isOpaque = false; w.backgroundColor = .clear; w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); w.contentView = view; view.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    let s = view.bounds.size, r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(s.width * 2), pixelsHigh: Int(s.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    r.size = s; view.cacheDisplay(in: view.bounds, to: r)
    try r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: file))
}
