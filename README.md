<p align="center">
  <img src="docs/icon.png" width="128" alt="Aster app icon">
</p>

<h1 align="center">Aster</h1>

<p align="center">
  <b>A tiny pixel creature that lives in your MacBook's Touch Bar.</b><br>
  It watches you code, reacts to your apps, naps when you leave, sweats through your test runs,<br>
  throws confetti when they pass, and reminds you of the things you wrote down.
</p>

<p align="center">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-111?logo=apple&logoColor=white">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white">
  <img alt="Touch Bar" src="https://img.shields.io/badge/Touch%20Bar-native-D97757">
  <img alt="No dependencies" src="https://img.shields.io/badge/dependencies-0-2ea44f">
  <img alt="98 tests" src="https://img.shields.io/badge/tests-98%20passing-2ea44f">
  <img alt="Idle CPU" src="https://img.shields.io/badge/idle%20CPU-~0.3%25-blue">
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/badge/license-MIT-yellow"></a>
</p>

<p align="center">
  <img src="docs/demo.gif" alt="Aster on the Touch Bar: says hello, puts on glasses for Xcode, gets nervous during tests, celebrates, falls asleep" width="100%">
</p>

---

Aster is a coral pixel blob with a starburst tuft, inspired by Claude's visual identity. It's curious,
playful, a little sarcastic, and occasionally lazy. It lives in the Touch Bar's Control Strip, visible
over every app, and steps out onto a full-width stage when it has something to say. Macs without a
Touch Bar get a floating desktop companion instead.

> [!NOTE]
> A fan project, not affiliated with or endorsed by Anthropic.

## Table of contents

- [Highlights](#highlights)
- [Quick start](#quick-start)
- [Meet Aster](#meet-aster)
- [Using Aster](#using-aster)
- [Your notes file](#your-notes-file)
- [Alerts & phrases](#alerts--phrases)
- [Screen awareness & privacy](#screen-awareness--privacy)
- [Configuration](#configuration)
- [Shell hook & URL scheme](#shell-hook--url-scheme)
- [How it works](#how-it-works)
- [Development](#development)
- [Limitations](#limitations)
- [Troubleshooting](#troubleshooting)
- [License](#license)

## Highlights

|  |  |
|---|---|
| 🎛 **Real Touch Bar app** | Lives in the Control Strip over every app, and pops out a full-width stage. Detects the hardware via IOKit and never fakes a Touch Bar with a window. |
| 🐣 **Feels alive** | 16 faces, 7 accessories, 19 moves. It blinks, breathes, looks around, chases bugs, plays peekaboo, sneezes and talks in its sleep. |
| 👀 **Watches you work, privately** | Reacts to Xcode, Android Studio, VS Code, Terminal and Zoom using only the frontmost app's bundle ID. Opening **Claude** or **Antigravity** gets a special hello, and it grooves along when **Spotify** or **Apple Music** plays. No screenshots, no network. |
| ⏱ **Looks after you** | Break reminders after 1, 2 and 3 hours of real coding time. Naps when you step away and stretches when you're back. |
| 📝 **Your notes, your voice** | A plain Markdown file of reminders, jokes and quotes, with `@every 30m` and `@at 9:45` schedules. Check off a `[ ]` task and Aster celebrates. Edits reload instantly. |
| ⏰ **Alerts you can trust** | Timed alerts from a JSON file, such as medicine, daily goals or water. Each one shows a colored banner with a **Done** button on the Touch Bar and sends a macOS notification with sound. It re-appears every 15 min until done, up to 4 times. Encouraging phrases rotate in between. |
| 🧪 **Test & build feedback** | An optional zsh hook: `flutter test` goes green → confetti on your Touch Bar. |
| 🤫 **Never annoying** | Quiet hours, Do Not Disturb, meeting mode, an hourly speech budget, per-reaction cooldowns, and no pop-ups while you're typing. |
| 🪶 **Featherweight** | Native Swift with zero dependencies. ~0.3% CPU at rest, ~14 MB memory, a 2 MB app. |

## Quick start

> [!IMPORTANT]
> Requires **macOS 14 or later** and Swift 6 (Xcode or the Command Line Tools). No Touch Bar? It still works, as a floating desktop companion.

```bash
git clone https://github.com/ahmedabdelfattah7/aster.git
```

```bash
cd aster && ./scripts/build-app.sh --install --run
```

That compiles a release build, assembles and signs `Aster.app`, copies it to `~/Applications`, and
launches it. Look for Aster on the right side of your Touch Bar and for the little coral face in the
menu bar. There's no Dock icon.

| Script flag | What it does |
|---|---|
| *(none)* | build `build/Aster.app` only |
| `--install` | also copy it to `~/Applications` |
| `--run` | also launch it |

**Start automatically:** menu bar icon → **Open at Login**, or run
`open -g "aster://login?enable=1"`. Aster then starts every time you log in, including after a
restart. It's a standard macOS login item, listed under System Settings → General → Login Items,
and it survives rebuilds with `--install`. Install to `~/Applications` first, because the login item
remembers where the app was when you turned it on.
**Quit:** menu bar icon → *Quit Aster*.

> [!TIP]
> The app is signed ad-hoc, so macOS forgets granted permissions after each rebuild. Sign with your
> own certificate to keep them:
> `ASTER_SIGN_IDENTITY="Apple Development: You (TEAMID)" ./scripts/build-app.sh --install`

## Meet Aster

<p align="center"><img src="docs/gallery.png" alt="All 16 faces, outfits and moves" width="100%"></p>

**Faces:** 🙂 Neutral · 😊 Happy · 😴 Sleeping · 😕 Confused · 😮 Surprised · 🤔 Thinking · 😂 Laughing ·
😤 Annoyed · 🥳 Celebrating · 💻 Working · 😑 Bored · 😬 Nervous · 😐 Serious · 😞 Disappointed · 😵 Dizzy · 😍 Love

**Outfits:** reading glasses (editors), sunglasses (sometimes in Terminal), headphones (music and
meetings), party hat (celebrations), nightcap (quiet hours), coffee (mornings, Android Studio), and a
tiny laptop (coding).

**Moves:** look around, hop, wander, stretch, yawn, dance, spin, sneeze, peekaboo, chase a bug, wave,
facepalm, faint, shiver, nod, shake head, celebrate, twinkle, levitate. Plus a head-bobbing groove while
music plays.

<details>
<summary><b>Screenshots from a real Touch Bar</b></summary>

Living in the Control Strip:

![Control Strip](docs/touchbar-control-strip.png)

Talking on the stage:

![Stage](docs/touchbar-stage-talking.png)

Celebrating, with the stage buttons:

![Celebrating](docs/touchbar-stage-celebrate.png)

Picking a face, a trick, or a reminder:

![Faces](docs/touchbar-faces.png)
![Tricks](docs/touchbar-tricks.png)
![Reminders](docs/touchbar-remind.png)

The floating companion in light mode:

![Floating](docs/gallery-light.png)

</details>

## Using Aster

### In the Touch Bar

| Where | What you see |
|---|---|
| **Control Strip** (always visible) | A tiny animated Aster. It blinks, wears glasses in Xcode, snores when you're away, and shows a `…` bubble when it has something to say. **Tap it** to open the stage. |
| **The stage** (full width) | Aster walks, talks and reacts. **Tap** it to poke it, **drag** it to pick it up, or **tap empty space** to call it over. Buttons: 💬 say something · ⏰ reminders · 🙂 faces · ✨ tricks · 🚶 autonomous on/off · 📝 notes. |

The stage pops out when Aster talks, **waits until you stop typing** first, and **folds itself back**
afterwards so your Esc key and app controls return.

### Everywhere

| Action | Touch Bar | Floating | Shortcut |
|---|---|---|---|
| Random sentence | tap Aster / 💬 | click Aster | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>Space</kbd> |
| Next reminder from your notes | ⏰ → Next reminder | right-click → Remind Me | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>R</kbd> |
| Timer (10 / 25 / 60 min) | ⏰ | right-click → Remind Me | — |
| Custom "remind me to X in N min" | — | menu → Remind Me → Custom… | — |
| Make a face | 🙂 | right-click → Make a Face | — |
| Do a trick | ✨ | right-click → Do a Trick | — |
| Autonomous mode on/off | 🚶 | menu | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>A</kbd> |
| Do Not Disturb (1 hour) | — | menu | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>D</kbd> |
| Open the notes file | 📝 | menu | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>N</kbd> |
| Show/hide the floating companion | — | menu | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>F</kbd> |
| Open/fold the stage | tap the tray Aster / `»` | — | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>T</kbd> |

Global shortcuts use Carbon hot keys, so they **don't** need Accessibility permission. You can turn
them off in Settings.

### The floating companion

On Macs without a Touch Bar, or whenever you press <kbd>⌃</kbd><kbd>⌥</kbd><kbd>F</kbd>, Aster
lives in a small transparent window:

- **Click** to poke it, **drag** to pick it up, **right-click** for the full menu.
- Clicks on empty space pass through to the apps underneath.
- Its eyes follow your cursor.
- It follows light and dark mode.
- *Keep on Top* is a toggle.

> 🥚 **Easter eggs:** poke Aster seven times in a row, wake it from a nap, hold it in the air for a
> while, or leave it alone long enough that it goes bug-hunting.

## Your notes file

Aster reads a plain Markdown file that it creates on first launch:

```text
~/Library/Application Support/Aster/notes.md
```

Open it with <kbd>⌃</kbd><kbd>⌥</kbd><kbd>N</kbd>. **Edit it any time and Aster reloads it within a
fraction of a second**, including editors that save by replacing the file. No restart needed.

```markdown
# My Notes
- Remember to take a break.
- Don't forget to review the pull request.
- Drink some water. @every 60m
- Stand-up @at 9:45
- [ ] Finish today's Flutter task.

# Funny Sentences
- Bro, you've been debugging for 3 hours.
- Even the compiler needs a break.

# Motivational
- Small progress is still progress.

# Flutter wisdom
- Have you tried `flutter clean`?

# React: android-studio
- Gradle is just a state of mind.
```

| You write | Meaning |
|---|---|
| `# My Notes` · `# Reminders` · `# Todo` | **reminders**: one at a time, on the reminder interval (default 45 min) |
| `# Funny…` · `# Jokes` · `# Sentences` | **funny** |
| `# Motivational` · `# Quotes` | **motivational** |
| any other heading | **custom**: said at random too |
| `# Anything [funny]` | force a category: `[reminders]` `[funny]` `[motivational]` `[custom]` |
| `# React: <situation>` | extra lines for a moment, e.g. `xcode`, `terminal`, `tests-passed`, `long-session`, `morning` |
| `- text` · `* text` · `1. text` | one sentence. Paragraphs, code blocks and `<!-- comments -->` are ignored |
| `- … @every 30m` | its own interval (`90s`, `45m`, `2h`, `1h30m`). Works on a heading too |
| `- … @at 9:45` | a daily reminder (`17:30`, `9am`, `5:30pm`; you can repeat it) |
| `- [ ] task` → `- [x] task` | Aster **celebrates** when you check it off 🎉 |

**Fresh sentences, not repeats.** Lines it has never shown get priority, so anything you add turns up
soon. Recently shown lines are held back for a while. Removing a line takes effect immediately.

<details>
<summary><b>All <code># React:</code> situations</b></summary>

`xcode` · `vscode` · `android-studio` · `antigravity` · `antigravity-open` · `jetbrains` · `cursor` · `editor` ·
`terminal` · `simulator` · `claude` · `claude-open` · `music-started` · `music-track` · `music-stopped` · `chat` · `meeting` · `music` · `video` · `design` · `mail` · `finder` · `notes-app` ·
`youtube` · `social` · `stackoverflow` · `github` · `docs` · `idle` · `back` · `bored` · `long-session` ·
`stopped-coding` · `rapid-switch` · `tests-started` · `tests-passed` · `tests-failed` · `tests-done` ·
`build-passed` · `build-failed` · `commit` · `task-done` · `poke` · `poke-spam` · `woken` ·
`picked-up` · `dropped` · `hello` · `morning` · `lunch` · `late-night` · `friday` · `goodnight` ·
`quip` · `sleep-talk` · `peekaboo` · `bug-caught` · `bug-escaped`

Placeholders: `{duration}` · `{task}` · `{minutes}` · `{track}` · `{artist}` · `{player}`.
Lines whose placeholder has no value, such as `{track}` on the radio, are skipped automatically.

</details>

Want the file somewhere else, like your dotfiles or a synced notes vault? Use **Settings → Notes →
Choose Another File…**.

## Alerts & phrases

Your own timed alerts, from a JSON file you can edit without touching code. Everything runs on your
Mac with timers. There are no network calls and no AI calls.

<p align="center"><img src="docs/touchbar-alert.png" alt="An alert on the Touch Bar with a Done button" width="100%"></p>

**When an alert is due:**

1. The Touch Bar stage pops open with a **colored banner** and a green **Done ✓** button.
2. A **macOS notification with sound** appears. It has its own **Done ✓** button too.
3. If you don't press Done, it **re-appears every 15 minutes, at most 4 times**, then stops. The
   banner shows which re-appearance it is (`2/4`).
4. It **never carries into the next dose**: alerts in the same `group` never overlap, so a newer one
   replaces an older one that wasn't dismissed.

Press Done on the Touch Bar, in the notification, from the menu bar (**✓ Done: …**), or with
`open -g aster://alerts/done`.

Between alerts, a phrase from `phrases.json` rotates every 60 seconds next to Aster. Tap it to get
the next one.

### alerts.json

The file lives at `~/Library/Application Support/Aster/alerts.json`. Open it from **menu → Open
Alerts File**. Aster reloads it as soon as you save. If an edit breaks the JSON, Aster keeps the last
good version and logs the error.

```json
{
  "timezone": "Africa/Cairo",
  "repeatEveryMinutes": 15,
  "maxRepeats": 4,
  "showOnTouchBarSeconds": 60,
  "phrasesFile": "phrases.json",
  "rotatePhrasesEverySeconds": 60,
  "alerts": [
    { "id": "meds-heads-up", "label": "Medicine in 10 minutes", "time": ["09:50", "21:50"],
      "days": "daily", "color": "#F5A524", "priority": 2, "group": "meds", "enabled": true },
    { "id": "meds-morning", "label": "Morning medicine 💊", "time": "10:00",
      "days": "daily", "color": "#E5484D", "priority": 3, "group": "meds", "enabled": true },
    { "id": "arrived-at-work", "label": "وصلت الشغل؟", "every": 60, "from": "08:00", "to": "12:00",
      "days": ["sun", "mon", "tue", "wed", "thu"], "doneEndsDay": true, "enabled": true },
    { "id": "water", "label": "اشرب مياه 💧", "every": 15, "from": "09:00", "to": "22:00",
      "days": "daily", "color": "#3E9BFF", "enabled": true }
  ]
}
```

| Key | Meaning |
|---|---|
| `id` | a unique name |
| `label` | what the banner and notification say. Arabic and emoji are fine |
| `time` | `"10:00"`, or several times: `["09:50", "21:50"]` (24-hour, in `timezone`) |
| `every` + `from` + `to` | an interval in minutes between two times. `to` is included |
| `days` | `"daily"` or a list: `["sun", "mon", "tue", "wed", "thu", "fri", "sat"]` |
| `enabled` | `false` turns an alert off without deleting it |
| `color` | banner color, `#RRGGBB` |
| `priority` | when several alerts are active, the highest shows first (the others wait their turn) |
| `group` | alerts in a group never overlap. Use it for doses, e.g. the heads-up stops when the dose arrives |
| `doneEndsDay` | pressing Done stops this alert for the rest of the day |
| `repeatEveryMinutes` · `maxRepeats` | override the global re-appearance rule for one alert |

Top-level keys: `timezone`; the re-appearance rule (`repeatEveryMinutes`, `maxRepeats`); how long
the stage stays open per showing (`showOnTouchBarSeconds`); and the phrase file and its rotation
speed (`phrasesFile`, `rotatePhrasesEverySeconds`).

### phrases.json

The file sits next to `alerts.json`. Phrases can be objects or plain strings:

```json
{"phrases": [
  {"text": "يلا بينا، النهارده يومك", "category": "motivation"},
  "خطوة خطوة، مفيش استعجال"
]}
```

The default file has 80 short phrases in Egyptian Arabic, all under 35 characters, split evenly
across five categories: motivation, focus, rest, humor and calm. Every phrase is shown once before
any repeats.

### Good to know

- **Alerts ignore quiet hours and Do Not Disturb**, because they're your own reminders. To turn one
  off, set `"enabled": false`.
- **Keep the stage open** (menu → *Keep Stage Open*, or Settings) to see the alert or phrase all the
  time. This covers the Esc key, so the stage gets its own Esc button.
- **Missed alerts while the Mac was asleep** show up on wake if they're still within their
  re-appearance window. Done and "done for today" are remembered across restarts in
  `alerts-state.json`.
- Aster keeps its timers exact. It opts out of App Nap, which would otherwise delay alerts in the
  background, and still lets the Mac sleep.
- macOS asks once for permission to show notifications.

> [!IMPORTANT]
> Aster can only alert you while your Mac is awake and Aster is running. For medication, keep a
> phone alarm as your primary reminder and treat Aster as a helpful extra.

## Screen awareness & privacy

Aster asks *which app is in front*. It never looks at your screen. **There are no screenshots and no
network code**, and by default **no permissions** at all.

| Signal | How | Permission |
|---|---|---|
| Frontmost app, app launches | `NSWorkspace` notifications: bundle ID only, never window titles | none |
| Music playing | the "playback changed" broadcasts Spotify and Apple Music send to every app (play/pause, track, artist). Read in memory, never stored | none |
| Idle / back | IOKit `HIDIdleTime`: seconds since the last input, never *which* keys | none |
| Coding-session length | the two signals above | none |
| Tests running | names of your own processes (`flutter_tester`, `xctest`, …), matched in memory, never stored | none |
| Test pass/fail, builds, commits | the optional [shell hook](#shell-hook--url-scheme) reports exit codes | none |
| Current **website** | **opt-in**: AppleScript asks the browser for the tab's URL and only the *hostname* is used | Automation, asked only when you click **Allow** |
| Mouse position | so the eyes can follow your cursor | none |
| Esc button on the stage | **opt-in**: sends a real Esc key press | Accessibility, asked only when you use it |

<details>
<summary><b>What Aster does with all that</b></summary>

- **Xcode, VS Code, Cursor, JetBrains** → reading glasses, a tiny laptop, the *working* face
- **Android Studio** → glasses and coffee: "Gradle sync? See you next week."
- **Terminal, iTerm, Warp, Ghostty** → *serious*, sometimes sunglasses
- **YouTube** (opt-in) → *disappointed*; **Stack Overflow** → *thinking*; **Claude** → *love*
- **Open Claude** → heart eyes, hearts and a wave: "Claude's here! My favorite. 🧡"
- **Open Antigravity** → Aster **levitates**: "Antigravity! I feel lighter already."
- **Switching back** to Claude or Antigravity → its own lines, at most once every 10 min
- **Music starts** on Spotify or Apple Music → headphones on, a dance, and maybe a word about the track
  ("Ooh, {track}! Good pick."). While it plays, Aster **bobs to the beat** with little notes.
  New tracks get the occasional comment; pausing takes the headphones off.
- **Zoom, FaceTime** → goes quiet (meeting mode)
- **⌘-Tab frenzy** → a dizzy spin: "Make up your mind!"
- **5 min idle** → yawns and falls asleep; **you're back** → wakes up and stretches
- **1 h / 2 h / 3 h of coding** → break reminders; **4 h** → naps at its desk
- **Tests running** → nervous and sweating; **pass** → party hat and confetti; **fail** → facepalm
- **Long session ends** → stretches and tells you how long you worked
- **Morning** → coffee; **lunch**, **late night** and **Friday afternoon** each get a comment

</details>

Switch all of it off with **menu → Screen Awareness**, or switch signals off one by one in
**Settings → Awareness**.

## Configuration

Everything is in **Settings** (menu → *Settings…*). Settings are stored as readable JSON in
`~/Library/Application Support/Aster/settings.json`. Missing keys fall back to defaults. Quit Aster
before editing the file by hand.

| Setting | Default | Notes |
|---|---|---|
| `autonomous` | `true` | does things on its own |
| `activityLevel` | `0.5` | 0 calm … 1 hyper (a spontaneous move every ~3 min … ~25 s) |
| `chattiness` | `0.4` | unprompted speech budget = 3 + 9 × chattiness per hour, at least 75 s apart |
| `reminderIntervalMinutes` | `45` | rotation for `# Reminders` items |
| `sleepAfterIdleMinutes` | `5` | naps after this much inactivity |
| `quietHoursEnabled` · `quietStart` · `quietEnd` | `true` · 23:00 · 07:00 | sleeps in a nightcap and says nothing unprompted |
| `meetingMode` | `true` | quiet while Zoom, FaceTime, Webex or Meet is in front |
| `touchBarPopOut` | `true` | open the stage when Aster talks (otherwise show a `…` hint) |
| `touchBarAutoCollapse` | `45` | seconds before a stage you opened folds back |
| `touchBarEscButton` | `false` | Esc key on the stage (needs Accessibility) |
| `touchBarPinned` | `false` | keep the stage open so the alert or phrase is always visible |
| `floatingMode` | `auto` | `auto` (only without a Touch Bar) · `always` · `never` |
| `floatingAlwaysOnTop` · `floatingScale` | `true` · `4` | |
| `awarenessEnabled` · `reactToApps` · `reactToMusic` · `trackCodingSessions` · `detectTests` · `watchCursor` | `true` | |
| `browserAwareness` | `false` | opt-in |
| `notesPath` | — | a custom notes file |
| `hotkeysEnabled` | `true` | |

**Settings → Diary** shows what Aster recently said and did.

## Shell hook & URL scheme

To get pass/fail reactions for tests and builds, add one line to `~/.zshrc`:

```bash
source ~/StudioProjects/aster/scripts/aster-hook.zsh
```

Adjust the path to wherever you cloned the repo. After that, `flutter test`, `swift test`,
`xcodebuild test`, `npm test`, `pytest`, `./gradlew test`, `cargo test`, `go test`, builds and
`git commit` all reach Aster. Only the category, the tool name and pass/fail are sent, never the
command text. Nothing is sent when Aster isn't running.

The hook also adds an `aster` command:

```bash
aster say "Deploying to prod, wish me luck"
```

```bash
aster remind 25 "stand up and stretch"
```

```bash
aster done "Fix the login bug"
```

<details>
<summary><b><code>aster://</code> URLs, for scripts, Shortcuts or Raycast</b></summary>

| URL | Effect |
|---|---|
| `aster://say?text=Hello` | say something |
| `aster://next` | a random sentence |
| `aster://remind` · `aster://remind?in=25&text=Stretch` | the next reminder · a timer |
| `aster://face/love` · `aster://do/dance` · `aster://celebrate` | faces and tricks |
| `aster://stage` | toggle the Touch Bar stage |
| `aster://login?enable=1` · `aster://login?enable=0` | start at login: on · off |
| `aster://alerts/done` · `aster://alerts/phrase` | Done for the current alert · next phrase |
| `aster://event/tests?status=start\|pass\|fail&tool=flutter` | test runs |
| `aster://event/build?status=pass\|fail` · `aster://event/commit` · `aster://event/task?name=…` | dev events |
| `aster://debug/app?bundle=com.apple.dt.Xcode` | simulate switching apps |
| `aster://debug/launch?bundle=com.google.antigravity-ide` | simulate opening an app |
| `aster://debug/music?player=spotify&state=playing&track=…&artist=…` | simulate music (`state=paused` to stop) |
| `aster://debug/site?host=youtube.com` · `aster://debug/idle?seconds=600` · `aster://debug/back` · `aster://debug/session?minutes=180` | simulate signals |
| `aster://debug/page?name=faces` | open a stage page (`main` · `faces` · `tricks` · `remind`) |

Use `open -g "aster://…"` so focus stays where it is.

</details>

## How it works

```
 NSWorkspace · IOKit · processes · notes.md · shell hook
                       │ AwarenessEvent
                       ▼
 you ──Interaction──▶ BehaviorEngine ──Directive──▶ Animator × N ──CharacterFrame──▶ SpriteRenderer ──▶ views
                       ▲ tick(now, idle) every 1 s          ▲ update(dt) at 4–12 fps
```

| Module | Role | Key types |
|---|---|---|
| `AsterCharacter` | what Aster **is** | `Face`, `Outfit`, `CharacterAction`, `Directive`, personality lines |
| `AsterAnimation` | how it **moves** | `SpriteRenderer` (pure: frame → pixels), `Animator` (walking, actions, particles, drag & drop) |
| `AsterStorage` | what it **remembers** | `NotesParser`, `NotesStore` (file watching), `SentencePicker` (no repeats), `SettingsStore` |
| `AsterAwareness` | what it **notices** | `ActivityMonitor`, idle/session/switch/moment trackers, `TestRunDetector`, `BrowserPeek` |
| `AsterBehavior` | what it **decides** | `BehaviorEngine`: events + interactions + clock → directives |
| `AsterAlerts` | your **alerts** | `AlertsConfig`, `AlertSchedule` (pure rules), `AlertTracker`, `PhraseDeck` |
| `Aster` | the **macOS app** | `Companion`, `TouchBarSurface`, `FloatingSurface`, menu, SwiftUI settings, hot keys |

- **The brain is pure.** `BehaviorEngine` has no timers and no AppKit: give it a clock, events and a
  seeded RNG, get directives back. Every behavior is unit-tested.
- **The renderer is pure.** One `SpriteRenderer` draws the Touch Bar, the floating window, the menu
  bar icon, the app icon, and every image in this README.
- **It's cheap to run.** Views redraw only when the frame changes. Animation runs at 12 fps while
  moving, 6 for particles and 4 at rest, and stops while the screen sleeps.
- **It stays crisp.** One art pixel is 1.5 pt, exactly 3 device pixels on the Touch Bar.

### About the Touch Bar APIs

Public `NSTouchBar` content only shows **while its own app is in front**, which is useless for a
companion that watches you work in Xcode. Like MTMR and Pock, Aster uses a few **private** calls to
stay in the Control Strip:

- `addSystemTrayItem:` and `DFRElementSetControlStripPresenceForIdentifier` keep it in the Control Strip
- `presentSystemModalTouchBar:placement:systemTrayItemIdentifier:` and `minimizeSystemModalTouchBar:` open and fold the stage

Everything else is public API: `NSTouchBar`, `NSCustomTouchBarItem`, and real `NSView`s with direct
touch handling. The private calls are looked up at runtime. If a future macOS removes them, Aster
falls back to the floating companion and says so in Settings, rather than crashing.

## Development

```bash
swift test
```

The 98 tests cover:

- **notes:** parsing, schedules, checkboxes, comments, live reload with atomic saves
- **picker:** no-repeat guarantees
- **settings:** lenient JSON
- **awareness:** app and site catalogs, test-process detection, idle/session/switch/moment trackers, scan speed
- **brain:** quiet hours, DND, speech budget and spacing, cooldowns, sleep and wake, long sessions, test reactions, reminders, timers, poke escalation
- **reactions:** Claude and Antigravity launches (one hello, not two), music start, track changes and pause, radio without track names
- **alerts:** the default files, Cairo time, repeats, never carrying into the next dose, water not stacking, Sunday–Thursday, done-for-today, catch-up after sleep, restarts, the phrase deck
- **animation:** all 16 faces are distinct, the sprite stays in bounds, every action finishes, drag and drop, determinism

The app binary can also render images offscreen:

```bash
.build/debug/Aster --render-gallery docs/gallery.png
```

```bash
.build/debug/Aster --render-demo docs/demo.gif
```

```bash
.build/debug/Aster --snapshot-touchbar docs/touchbar-offscreen-render.png
```

These produce every face, outfit and move; the animated demo above; and the real Touch Bar views.
To try alerts without touching your real ones, point Aster at a test folder containing its own
`alerts.json`:

```bash
open ~/Applications/Aster.app --args --alerts-dir ~/aster-test
```

To grab your actual Touch Bar, use `screencapture -b touchbar.png`.

To follow the logs:

```bash
log stream --predicate 'subsystem == "dev.aster.companion"' --level debug
```

## Limitations

- **Private Touch Bar APIs.** That means no Mac App Store, and a future macOS could break the Touch
  Bar part. The floating companion still works.
- **One Control Strip slot.** If another app takes it (a dictation meter, MTMR…), Aster takes it back
  on your next app switch, at most every 30 s.
- **Touch Bar modes.** "F-keys only" and "App Controls only" hide the Control Strip. Settings detects
  this and tells you.
- **The Esc key** is covered while the stage is open. The stage folds away quickly, and you can add an
  Esc button (needs Accessibility).
- **Test results.** Watching processes tells Aster that tests *ran*. Use the shell hook for pass/fail.
  Results of Xcode's own ⌘U runs aren't visible to other apps.
- **Browser awareness** supports Safari and Chromium browsers (Chrome, Arc, Brave, Edge, Vivaldi,
  Opera), not Firefox.
- **Focus modes** can't be read without special entitlements, so use quiet hours or DND.
- **Music is noticed on change.** Players only announce play, pause and track changes, so music that
  was already playing when Aster started is noticed at the next change.
- **Quiet hours win.** At night, launch and music reactions are silent and Aster keeps sleeping.
- **Timers** like "remind me in 25 min" don't survive quitting the app.
- **Alerts need an awake Mac.** Nothing fires while it sleeps or is shut down. Missed alerts catch up
  on wake only within their re-appearance window.
- **Now Playing takes the Control Strip slot.** While music or video plays, macOS shows its Now
  Playing button where the small Aster usually sits. Alerts still pop the stage open.

## Troubleshooting

| Problem | Fix |
|---|---|
| Aster isn't in the Touch Bar | System Settings → Keyboard → Touch Bar Settings → *App Controls* with **Show Control Strip** on. Then switch apps once, or press <kbd>⌃</kbd><kbd>⌥</kbd><kbd>T</kbd>. |
| `screencapture -b` gives a black image | The Touch Bar turns off after a minute without input. Touch the keyboard. |
| Permissions keep resetting | Ad-hoc signing changes on every build. See the tip in [Quick start](#quick-start). |
| Aster doesn't start after a restart | Menu → **Open at Login** should be checked. If macOS says it's *waiting for approval*, switch Aster on in System Settings → General → Login Items. |
| Start fresh | Quit Aster and delete `~/Library/Application Support/Aster/`. |

## License

Aster is released under the [MIT License](LICENSE): use it, change it, share it, just keep the copyright notice.
