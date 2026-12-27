// Reads Apple Calendar and Reminders. Runs as the user, never as root, and only reads.
import Foundation
import EventKit
import Darwin

/// `holdup _facts`: prints what the AI needs as JSON.
func printFacts(_ calendars: [String], _ lists: [String]) {
    let store = EKEventStore(), wait = DispatchSemaphore(value: 0)
    var f = Facts(), missing: [String] = []
    store.requestFullAccessToEvents { ok, _ in if !ok { missing.append("Calendar") }; wait.signal() }; wait.wait()
    store.requestFullAccessToReminders { ok, _ in if !ok { missing.append("Reminders") }; wait.signal() }; wait.wait()
    func pick(_ type: EKEntityType, _ names: [String]) -> [EKCalendar] { store.calendars(for: type).filter { names.isEmpty || names.contains($0.title) } }
    let day = Calendar.current.startOfDay(for: Date()), end = day.addingTimeInterval(14 * 86400)
    if !missing.contains("Calendar") {
        let cals = pick(.event, calendars)
        f.events = cals.isEmpty ? [] : store.events(matching: store.predicateForEvents(withStart: day, end: end, calendars: cals))
            .filter { $0.status != .canceled }.sorted { $0.startDate < $1.startDate }.prefix(40)
            .map { Item(title: $0.title ?? "Untitled", start: $0.startDate.timeIntervalSince1970, end: $0.endDate.timeIntervalSince1970, allDay: $0.isAllDay, list: $0.calendar.title) }
    }
    if !missing.contains("Reminders") {
        let cals = pick(.reminder, lists)
        if !cals.isEmpty {
            store.fetchReminders(matching: store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: end, calendars: cals)) { rs in
                let all = (rs ?? []).map { r in
                    let due = r.dueDateComponents.flatMap { Calendar.current.date(from: $0) }
                    return Item(title: r.title ?? "Untitled", start: due?.timeIntervalSince1970, end: nil, allDay: r.dueDateComponents?.hour == nil, list: r.calendar.title)
                }
                // Upcoming first, then the 8 most recently overdue, then undated: old leftovers must not hide a deadline.
                let today = day.timeIntervalSince1970
                let dated = all.filter { $0.start != nil }.sorted { $0.start! < $1.start! }
                let ahead = dated.filter { $0.start! >= today }.prefix(24)
                let late = dated.filter { $0.start! < today }.reversed().prefix(8)
                f.reminders = Array(ahead) + Array(late)
                f.reminders += all.filter { $0.start == nil }.prefix(8)
                wait.signal()
            }
            wait.wait()
        }
    }
    if !missing.isEmpty { f.problem = "No access to \(missing.joined(separator: " and "))" }
    print(String(data: try! JSONEncoder().encode(f), encoding: .utf8)!)
}
func selfPath() -> String {
    var n = UInt32(4096), buf = [CChar](repeating: 0, count: 4096)
    _NSGetExecutablePath(&buf, &n); return URL(fileURLWithPath: String(cString: buf)).resolvingSymlinksInPath().path
}
/// Runs `_facts` as its own app in macOS's eyes, so the permission belongs to holdup and not to whichever terminal is open.
func readFacts(_ st: Status, timeout: Double = 60) -> Facts {
    var fds: [Int32] = [0, 0]; guard pipe(&fds) == 0 else { return Facts(problem: "pipe failed") }
    var attr: posix_spawnattr_t?, acts: posix_spawn_file_actions_t?
    posix_spawnattr_init(&attr); posix_spawn_file_actions_init(&acts)
    defer { posix_spawnattr_destroy(&attr); posix_spawn_file_actions_destroy(&acts); close(fds[0]) }
    typealias Disclaim = @convention(c) (UnsafeMutablePointer<posix_spawnattr_t?>, Int32) -> Int32
    if let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_spawnattrs_setdisclaim") { _ = unsafeBitCast(f, to: Disclaim.self)(&attr, 1) }
    posix_spawn_file_actions_adddup2(&acts, fds[1], 1); posix_spawn_file_actions_addclose(&acts, fds[0])
    let filter = String(data: try! JSONEncoder().encode([st.config.calendars, st.config.reminderLists]), encoding: .utf8)!
    var argv: [UnsafeMutablePointer<CChar>?] = ["holdup", "_facts", filter].map { strdup($0) } + [nil], pid = pid_t()
    defer { argv.forEach { free($0) } }
    let rc = posix_spawn(&pid, selfPath(), &acts, &attr, &argv, environ); close(fds[1])
    guard rc == 0 else { return Facts(problem: "could not start the calendar reader") }
    let killer = DispatchWorkItem { kill(pid, SIGKILL) }
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
    let data = FileHandle(fileDescriptor: fds[0]).readDataToEndOfFile()
    var code: Int32 = 0; waitpid(pid, &code, 0); killer.cancel()
    return (try? JSONDecoder().decode(Facts.self, from: data)) ?? Facts(problem: "Calendar and Reminders didn't answer")
}
