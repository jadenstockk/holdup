<p align="center"><img src="assets/banner.png" width="800" alt="holdup: ask before you open it"></p>
<h1 align="center">holdup</h1>
<p align="center">A gentle Mac blocker you negotiate with.<br>Built for students who get distracted easily, and flexible enough for anyone.</p>

<p align="center"><img src="assets/menu.png" width="330" alt="The menu bar panel: a session with a countdown, a short conversation and today's active time"></p>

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

## Who it's for

Mainly students. Out of the box it protects study hours and bedtime, checks your calendar and reminders for classes, exams and deadlines, and relaxes in the holidays.

Not studying? Say no when setup asks, and you get focus hours for work instead. Every mode, rule, app, website and reminder can be changed, and you can add modes of your own.

## Install

You need an Apple silicon Mac with macOS 26 or later. It's free, with no account and no key: Apple Intelligence on your Mac does the judging.

```bash
xcode-select --install    # Apple's command line tools, if you don't have them
git clone https://github.com/jadenstockk/holdup.git
cd holdup
./install.sh
```

It asks a few questions, then for an administrator's password. If your Mac is still downloading Apple Intelligence, setup tells you and can wait with you. A little hand appears in your menu bar. Click it to ask for something, see what's left, or check your active time.

Remove it with `sudo ./uninstall.sh`, which restores everything. Your settings and log are saved in this folder, so installing again picks up where you left off.

### Prefer a stronger AI, or have an older Mac?

Apple's on-device model is small, so it only works out what kind of request you're making, like a deadline or a whim. holdup turns that into a yes or no. It gets most requests right, but a bigger model understands more and explains itself better. You can use any [OpenRouter](https://openrouter.ai/keys) model instead, on macOS 14 or later. That costs a little per request, so give the key a small spending limit.

```bash
holdup ai anthropic/claude-sonnet-5.6
sudo holdup key
```

`holdup ai apple` switches back. On a Mac that can't run Apple Intelligence, setup suggests OpenRouter by itself.

## Use

| Command | What it does |
|---|---|
| `holdup` | See where you are and ask for something |
| `holdup urgent "why"` | Something live is broken. Works even after a no |
| `holdup done` | Finish early and get your minutes back |
| `holdup time` | Active screen time today, or `holdup time week` |
| `holdup log` | Past requests and patterns |
| `holdup emergency` | One short pass per mode, without the AI |
| `holdup ai` | Who judges your requests, and whether it's ready |
| `holdup modes` | See your schedule |
| `holdup set bedtime 22:30-06:00 daily` | Change a mode, or make a new one |
| `holdup holiday 2027-02-07` | Gentler rules until that day |
| `holdup rules bedtime "..."` | Tell the AI how to judge |
| `holdup about me.txt` | Tell the AI about you: priorities, traps, what counts as a good reason |

`holdup help` lists everything.

## When something is really broken

Each mode keeps 15 minutes aside for urgent fixes, on top of the normal allowance. `holdup urgent` skips the wait after a no, but the AI only says yes when something live is broken for real people. One yes opens everything the job needs: the project, the editor and the site an app depends on. If the AI can't be reached, there is still one emergency pass per mode.

## Holidays

`holdup holiday 2027-02-07`, or the menu, makes everything gentler until that day:

- Study modes are off. Evening modes start an hour later, with three times the allowance and longer sessions.
- The AI leans towards yes, and suggests something away from the screen.
- You get a nudge after 45 minutes without a break, and at 3 hours in a day.

Then it goes back to normal by itself. Choose what each mode does with `"holiday": "gentle"`, `"off"` or `"same"` in your settings. `holdup breaks 45` and `holdup goal 180` turn on the nudges all year.

## Active screen time

`holdup time` shows where your attention went, not which windows were open. Time counts when a key, click or scroll shows you were there. A pause to read counts if you carry on within two minutes. If you walked away, none of it does. Videos and calls are listed separately, as watching.

`holdup sites on` adds time per website, for Safari, Chrome, Edge, Brave, Vivaldi, Arc and Ardia. Your Mac asks once for each browser. Private windows are skipped in browsers that say which ones they are. Safari doesn't.

## Reminders

<p align="center"><img src="assets/card.png" width="372" alt="A reminder card: 3 minutes left"></p>

A card appears when a session is nearly over, before a mode starts, and when one begins or ends. There is only ever one, and it leaves by itself. The countdown stays in the menu bar. Try `holdup popup`.

## Making it hard to bypass

An administrator can always remove a blocker. So:

1. Ask a friend to create a second administrator account on your Mac, with a password only they know. Keep a sealed copy somewhere safe.
2. holdup then suspends your own admin rights while a mode is running, and gives them back afterwards. It never does this without a second administrator.
3. For a break, run `holdup friend 30` and have your friend enter their password.

Settings lock during a mode and for an hour before one (`editLockMinutes`), so you can't push bedtime back at 22:25. It still isn't unbeatable. Your phone, a VPN, unlisted sites and macOS Recovery all get around it.

## Make it yours

Run `holdup config > my.json`, edit it, then `holdup apply my.json`.

- **modes**: times, days, what they block, limits, `rules`, which guide the AI in plain words, `holiday`, and `nudges`, the lines its popups use
- **about**, **firstName**, **nudges**: who you are, and lines for popups
- **resources**: groups of `apps` (bundle ids), `websites`, `folders` and `commands`. `"~/Projects/*"` style folders are written in full, like `/Users/you/Projects/*`
- **model**: `apple`, or any OpenRouter model with structured outputs
- **calendars**, **reminderLists**: names to read. Empty means all

If two modes overlap, the first one listed wins.

To find an app's bundle id: `osascript -e 'id of app "Safari"'`

## Privacy

With Apple Intelligence, requests are judged on your Mac and nothing leaves it.

If you choose OpenRouter, each request sends it your messages, what you wrote about yourself, recent requests, and the titles and times of your reminders and next two weeks of calendar events. It asks for providers that don't collect data. The key and log are readable only by an administrator.

Active screen time is never sent anywhere, including to the AI. It keeps app names, and site names if you turn that on, never pages or titles. It is stored for 90 days in `~/Library/Application Support/Holdup`, readable only by you.

## Code

| File | Job |
|---|---|
| `Catalog.swift` | What setup offers to block, and ready-made modes. Start here to add your own |
| `Schedule.swift` | When modes run, and when settings are locked |
| `Judge.swift` | The OpenRouter prompt, and the limits applied to every answer |
| `Apple.swift` | Apple Intelligence: whether it's ready, its prompt, and what each kind of request gets |
| `Enforce.swift` | Blocking apps, sites and folders, and admin rights |
| `Server.swift` | The service the command talks to |
| `App.swift`, `Popup.swift` | The menu bar app and its reminder card |
| `Activity.swift` | What counts as active time |
| `Setup.swift`, `CLI.swift`, `Facts.swift` | Setup, screens, Calendar and Reminders |

The AI only recommends. The service, which runs as root, applies the limits. `./test/run.sh` tests it all with a mock AI and changes nothing real. `./assets/icon.sh` rebuilds the icon from its drawing.
