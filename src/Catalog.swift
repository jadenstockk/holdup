// What a new setup offers to block, and the ready-made modes. Adding an app or a mode here is a good first contribution.
import Foundation

let catalog: [Resource] = [
    Resource(id: "social", name: "Social media", websites: ["instagram.com", "tiktok.com", "facebook.com", "m.facebook.com", "x.com", "twitter.com", "reddit.com", "old.reddit.com", "threads.net", "snapchat.com"]),
    Resource(id: "video", name: "Video and streaming", apps: ["com.colliderli.iina", "org.videolan.vlc", "com.apple.TV"], websites: ["youtube.com", "m.youtube.com", "netflix.com", "twitch.tv", "disneyplus.com", "primevideo.com"]),
    Resource(id: "messages", name: "Chat apps", apps: ["net.whatsapp.WhatsApp", "com.hnc.Discord", "ru.keepcoder.Telegram", "com.tinyspeck.slackmacgap"], websites: ["web.whatsapp.com", "discord.com", "web.telegram.org"]),
    Resource(id: "email", name: "Email", apps: ["com.apple.mail", "com.readdle.SparkDesktop.appstore", "com.microsoft.Outlook"], websites: ["mail.google.com", "outlook.live.com"]),
    Resource(id: "games", name: "Games", apps: ["com.valvesoftware.steam", "com.epicgames.EpicGamesLauncher", "org.prismlauncher.PrismLauncher", "com.mojang.minecraftlauncher"]),
    Resource(id: "code", name: "Code editors", apps: ["com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92", "dev.zed.Zed", "com.apple.dt.Xcode", "com.google.antigravity"]),
    Resource(id: "ai", name: "AI apps and coding agents", apps: ["com.anthropic.claudefordesktop", "com.openai.codex", "com.openai.chat"], commands: ["claude", "codex", "gemini"], websites: ["claude.ai", "chatgpt.com", "gemini.google.com"]),
    Resource(id: "design", name: "Design", apps: ["com.figma.Desktop"], websites: ["figma.com", "canva.com"]),
    Resource(id: "news", name: "News", websites: ["news.ycombinator.com", "news.google.com", "bbc.com", "cnn.com"]),
]
/// Apps and commands that need a website to work. Allowing one also opens the site.
let appSites: [String: [String]] = [
    "com.anthropic.claudefordesktop": ["claude.ai"], "claude": ["claude.ai"],
    "com.openai.codex": ["chatgpt.com"], "com.openai.chat": ["chatgpt.com"], "codex": ["chatgpt.com"], "gemini": ["gemini.google.com"],
    "com.figma.Desktop": ["figma.com"], "com.hnc.Discord": ["discord.com"], "net.whatsapp.WhatsApp": ["web.whatsapp.com"],
]
/// Study hours by default. Anyone who isn't studying gets the same mode with rules for work.
func focusMode(student: Bool = true) -> Mode {
    Mode(id: "focus", name: student ? "Study" : "Focus", on: true, days: Array(weekOrder.prefix(5)), start: "08:00", end: "16:00", from: nil, block: ["*"], warn: [5],
        rules: student ? "Classes, coursework and exams come first. Allow anything that clearly serves them. Between classes, suggest reading ahead. Side projects, new features and tidying up can wait until afterwards."
            : "Their main work comes first. Allow anything that clearly serves it. Side projects, new ideas and tidying up can wait until afterwards.",
        limits: Limits(allowanceMinutes: 60, maxSessionMinutes: 25, cooldownMinutes: 10, emergencyMinutes: 10, maxMessages: 5),
        nudges: student ? ["Next class: skim the reading now?", "One small step on the next assignment?", "Find a quiet spot and read ahead?"] : ["What's the one thing that matters today?", "One small step on the hard part?"], holiday: "off")
}
/// The hour or two before bed: no tech projects or feeds, but quieter things stay open.
func winddownMode() -> Mode {
    Mode(id: "winddown", name: "Wind-down", on: false, days: weekOrder, start: "21:00", end: "22:30", from: nil, block: ["code", "ai", "video", "social", "games", "projects"], warn: [10],
        rules: "Tech work and feeds stop before bed. Allow something only if it is truly needed tonight. Building features, side projects and videos are not. Point them to something calm and offline, or people.",
        limits: Limits(allowanceMinutes: 20, maxSessionMinutes: 15, cooldownMinutes: 15, emergencyMinutes: 10, maxMessages: 4),
        nudges: ["Close the laptop and pick up a book?", "Put some music on and get things ready for tomorrow.", "Write down where you stopped. It'll keep."])
}
func bedtimeMode() -> Mode {
    Mode(id: "bedtime", name: "Bedtime", on: true, days: weekOrder, start: "22:30", end: "06:00", from: nil, block: ["*"], warn: [60, 15],
        rules: "The goal is to be asleep earlier. The answer is nearly always no: say goodnight kindly, and mention the first thing in tomorrow's calendar if there is one. Offer to note the idea for the morning. Allow only something that truly can't wait until morning, for as short as possible. Finishing one more thing, being in the zone or not being tired are not reasons. Never suggest exercise or starting anything new.",
        limits: Limits(allowanceMinutes: 15, maxSessionMinutes: 10, cooldownMinutes: 20, emergencyMinutes: 10, maxMessages: 3),
        nudges: ["Lights out soon. Tomorrow will thank you.", "Nothing here gets better after midnight.", "Phone down, brain off. Goodnight."])
}
func customMode(_ id: String) -> Mode {
    var m = focusMode(); m.id = id; m.name = id.replacingOccurrences(of: "-", with: " ").capitalized; m.nudges = nil
    m.rules = "They want this time to themselves. Allow only what clearly can't wait until it ends."
    m.limits.allowanceMinutes = 30; m.holiday = nil; return m
}
/// Shown in popups when nothing more personal is set.
let generalNudges = ["Read a few pages?", "Go for a short walk?", "See who's around for a chat?", "Stretch and get some water.", "Write a few lines about your day?"]
/// Shown on holidays, when the point is to get outside.
let holidayNudges = ["You're on holiday. Go outside for a bit?", "Swim, walk or just sit in the sun?", "Who could you see today?", "That book isn't going to read itself.", "Make something with your hands?"]
/// Drops anything a mode blocks that this setup doesn't have.
func fit(_ m: Mode, _ rs: [Resource]) -> Mode {
    var m = m; guard !m.block.contains("*") else { return m }
    m.block = m.block.filter { b in rs.contains { $0.id == b } }; if m.block.isEmpty { m.block = ["*"] }; return m
}
