# holdup

Ask before you open it. A small Mac command line tool for people who get distracted easily.

You choose times to protect, such as study hours or bedtime. During them, the apps, websites and folders you picked are blocked. To open one, you tell an AI what you need and why. It knows your calendar, your deadlines and what you said last time. It can open one thing on a timer, or talk you out of it.

```
  ╭─ Now ──────────────────────────────────────────────────╮
  │ ● Bedtime until 06:00  ·  7 h 12 min left              │
  ╰────────────────────────────────────────────────────────╯
  What do you need, and why now?
  › I just want to finish this one feature

  ┃ It'll still be there tomorrow, and your lecture is at 08:00.
  ┃ Want to write down where you stopped? Goodnight.
```

## Install

You need a Mac with macOS 14 or later, Apple's command line tools (`xcode-select --install`) and an [OpenRouter](https://openrouter.ai/keys) key. Using the AI costs money on your OpenRouter account, so give the key a small spending limit.

```bash
./install.sh
```

It asks a few questions, then for an administrator's password. Remove it with `sudo ./uninstall.sh`, which restores everything.

## Use

| Command | What it does |
|---|---|
| `holdup` | See where you are and ask for something |
| `holdup done` | Finish early and get your minutes back |
| `holdup log` | Past requests and patterns |
| `holdup emergency` | One short pass per mode, without the AI |
| `holdup modes` | See your schedule |
| `holdup set bedtime 22:30-06:00 daily` | Change a mode, or make a new one |
| `holdup rules bedtime "..."` | Tell the AI how to judge |
| `holdup about me.txt` | Tell the AI about you: priorities, traps, what counts as a good reason |

`holdup help` lists everything.

## Popups

A card appears when a session is nearly over, with a countdown and a line about what you were doing. It shrinks to a small timer, and "I'm done" gives back the minutes you didn't use. You also get reminders before a mode starts, and a nudge when one begins or ends. Try `holdup popup`.

## Making it hard to bypass

An administrator can always remove a blocker. So:

1. Ask a friend to create a second administrator account on your Mac, with a password only they know. Keep a sealed copy somewhere safe.
2. holdup then suspends your own admin rights while a mode is running, and gives them back afterwards. It never does this without a second administrator.
3. For a break, run `holdup friend 30` and have your friend enter their password.

Settings lock during a mode and for an hour before one (`editLockMinutes`), so you can't push bedtime back at 22:25. It still isn't unbeatable. Your phone, a VPN, unlisted sites and macOS Recovery all get around it.

## Make it yours

Run `holdup config > my.json`, edit it, then `holdup apply my.json`.

- **modes**: times, days, what they block, limits, `rules`, which guide the AI in plain words, and `nudges`, the lines its popups use
- **about**, **firstName**, **nudges**: who you are, and lines for popups
- **resources**: groups of `apps` (bundle ids), `websites`, `folders` and `commands`. `"~/Projects/*"` style folders are written in full, like `/Users/you/Projects/*`
- **model**: any OpenRouter model with structured outputs
- **calendars**, **reminderLists**: names to read. Empty means all

If two modes overlap, the first one listed wins.

To find an app's bundle id: `osascript -e 'id of app "Safari"'`

## Privacy

Each request sends OpenRouter your messages, what you wrote about yourself, recent requests, and the titles and times of your reminders and next two weeks of calendar events. It asks for providers that don't collect data. Nothing else leaves your Mac. The key and log are readable only by an administrator.

## Code

| File | Job |
|---|---|
| `Catalog.swift` | What setup offers to block, and ready-made modes. Start here to add your own |
| `Schedule.swift` | When modes run, and when settings are locked |
| `Judge.swift` | The AI prompt, and the limits applied to its answers |
| `Enforce.swift` | Blocking apps, sites and folders, and admin rights |
| `Server.swift` | The service the command talks to |
| `Popup.swift` | The on-screen cards |
| `Setup.swift`, `CLI.swift`, `Facts.swift` | Setup, screens, Calendar and Reminders |

The AI only recommends. The service, which runs as root, applies the limits. `./test/run.sh` tests it all with a mock AI and changes nothing real.
