// One program: the command you talk to, and with `run`, the background service.
import Foundation
import Darwin

var here = stat(); if stat(".", &here) != 0 || access(".", R_OK) != 0 { chdir("/") }   // still works from inside a locked folder
_ = (base, activityDir, socketPath, hostsPath, adminFile, appsIn, thinker, aiURL, clockOffset)   // take the options out of `args` first
do {
    switch args.first {
    case "run":
        try serve(); log("started")
        while true { lock.lock(); attempt("tick") { try tick() }; lock.unlock(); sleep(3) }
    case "_think": think()
    case "_ready": if try loadConfig().model == "apple" { prepareApple() }   // asked by the installer
    case "needs-key": exit(try loadConfig().model == "apple" ? 1 : 0)   // asked by the installer
    case "check": _ = try loadConfig(); print("settings OK")
    case "key":   // typed by the user, never shown
        guard let p = getpass("OpenRouter API key (hidden): ") else { throw Fail("no key") }
        let k = String(cString: p).trimmingCharacters(in: .whitespacesAndNewlines)
        guard k.hasPrefix("sk-or-") else { throw Fail("that doesn't look like an OpenRouter key (sk-or-...)") }
        let path = base + "/openrouter.key"; unlink(path)
        let fd = open(path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard fd >= 0 else { throw Fail("could not save the key. Use sudo.") }
        _ = k.withCString { write(fd, $0, strlen($0)) }; close(fd); print("Key saved.")
    case "menubar": try menuBar()
    case "_render": guard args.count > 2 else { throw Fail("usage: _render menu|card FILE [dark]") }; try render(args[1], args[2], dark: args.contains("dark"))
    case "pause":
        guard args.count == 2, let m = Int(args[1]), (0...480).contains(m) else { throw Fail("usage: holdup pause MINUTES (0 ends a break)") }
        _ = try call(Request(cmd: "pause", minutes: m)); print(m == 0 ? "Break ended" : "Break for \(m) minutes")
    case "release":   // used by the uninstaller, after the service has stopped
        let c = try loadConfig(); var s = loadState()
        s.grants = []; try restoreAdmin(c.user, &s); try setHosts([]); try unlockFolders(&s) { _ in true }
        guard s.folders.isEmpty else { throw Fail("could not restore: \(s.folders.map(\.path))") }
        print("Everything restored.")
    default: try cli()
    }
} catch { say("\(error)", red); exit(1) }
