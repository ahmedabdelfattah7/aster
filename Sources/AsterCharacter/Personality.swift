// Aster's built-in voice: a chill, confident coding buddy — witty, a bit
// sarcastic, minds his business, occasionally judges your code.
//
// Every trigger has a pool of lines. Users can add their own lines for any
// trigger from the notes file with a heading like `# React: xcode`.
// Placeholders: {minutes} {hours} {duration} {task} {app} {tool}

/// Situations Aster has something to say about. The raw value is the key
/// used in the notes file (`# React: <key>`).
public enum Trigger: String, CaseIterable, Sendable {
    // Apps
    case xcode, vscode, antigravity
    case claudeOpened = "claude-open"
    case antigravityOpened = "antigravity-open"
    case musicStarted = "music-started"
    case musicTrack = "music-track"
    case musicStopped = "music-stopped"
    case androidStudio = "android-studio"
    case jetbrains, cursor, editor, terminal, simulator, claude
    case browser, chat, meeting, music, video, design, mail, finder, notesApp = "notes-app"
    // Websites (opt-in browser awareness)
    case youtube, social
    case stackOverflow = "stackoverflow"
    case github, docs
    // You
    case idle, sleepy, back, bored
    case longSession = "long-session"
    case stoppedCoding = "stopped-coding"
    case rapidSwitch = "rapid-switch"
    // Dev events
    case testsStarted = "tests-started"
    case testsPassed = "tests-passed"
    case testsFailed = "tests-failed"
    case testsDone = "tests-done"
    case buildPassed = "build-passed"
    case buildFailed = "build-failed"
    case commit
    case taskDone = "task-done"
    // Being touched
    case poke
    case pokeSpam = "poke-spam"
    case pokeOverload = "poke-overload"
    case woken
    case pickedUp = "picked-up"
    case dropped
    // Time
    case hello, morning, lunch
    case lateNight = "late-night"
    case friday, goodnight, goodMorningAfterQuiet = "quiet-over"
    // Spontaneous
    case quip, sleepTalk = "sleep-talk", peekaboo, bugCaught = "bug-caught", bugEscaped = "bug-escaped"
    case noReminders = "no-reminders", timerSet = "timer-set", timerDone = "timer-done"
    case systemWake = "system-wake"
}

public enum Lines {
    public static func pool(for trigger: Trigger) -> [String] {
        table[trigger] ?? []
    }

    /// Replaces `{key}` placeholders. Unknown placeholders are left alone.
    public static func fill(_ line: String, _ values: [String: String]) -> String {
        var out = line
        for (key, value) in values {
            out = out.replacingOccurrences(of: "{\(key)}", with: value)
        }
        return out
    }

    static let table: [Trigger: [String]] = [
        .xcode: [
            "Xcode. Glasses on.",
            "Ah, Xcode. Indexing… still indexing…",
            "Have you tried Clean Build Folder? It's always Clean Build Folder.",
            "Provisioning profiles. My ancient nemesis.",
            "Swift time. I'll keep an eye on those optionals.",
        ],
        .vscode: [
            "VS Code. How many extensions now, fifty?",
            "Glasses on. Let's write some bugs— I mean features.",
            "Another tab? Bold.",
        ],
        .androidStudio: [
            "Android Studio. I'll get a coffee while Gradle syncs.",
            "Gradle sync started. See you next week.",
            "Is the emulator warm yet? No? Coffee it is.",
        ],
        .jetbrains: [
            "A JetBrains IDE. Fancy.",
            "So many tool windows. So little screen.",
        ],
        .cursor: [
            "An AI editor. Should I be worried about my job?",
            "Pair programming. I'll handle the watching part.",
        ],
        .editor: [
            "Code time. I'll supervise.",
            "Typing intensifies.",
        ],
        .terminal: [
            "Terminal. Serious business.",
            "Careful with that rm -rf.",
            "I see you, command-line wizard.",
            "Green text on black. Very hacker.",
        ],
        .simulator: [
            "Testing on a fake phone. Bold.",
            "The simulator. Tiny phone, big problems.",
        ],
        .claude: [
            "Ah. The big sibling.",
            "Say hi to the big one for me.",
            "Asking the expert. Respect.",
            "Claude again? Good choice.",
            "Tell Claude I said what's up.",
        ],
        .claudeOpened: [
            "Claude's here. Respect.",
            "Big sibling's online.",
            "Claude's up. Ask it something hard.",
            "Family's here. Act cool.",
            "Opening Claude? Smart move.",
        ],
        .antigravity: [
            "Antigravity again. Hold on to something.",
            "Back in Antigravity. Feet off the ground!",
            "Gravity is optional in here.",
        ],
        .antigravityOpened: [
            "Antigravity. I feel lighter already.",
            "Floating. Must be Antigravity.",
            "Gravity? Never heard of her.",
            "Antigravity is open. Nobody look down.",
            "Up, up, and… compiling.",
        ],
        .musicStarted: [
            "{track}. Solid pick.",
            "{artist}? Respect.",
            "Music on {player}. Headphones up.",
            "Is this a banger? It's a banger.",
            "Coding with music hits different.",
        ],
        .musicTrack: [
            "{track}. Nice.",
            "Now playing: {track}. I approve.",
            "{artist}! You've got taste.",
            "New song, new energy.",
        ],
        .musicStopped: [
            "Aww, the music stopped.",
            "Silence. Focus mode?",
            "Taking off the headphones.",
        ],
        .browser: [
            "Researching, or 'researching'?",
        ],
        .chat: [
            "Chat break. Sure.",
            "Tell them I said hi.",
            "A 'quick question'? It's never quick.",
        ],
        .meeting: [
            "Meeting mode. I'll be quiet. Mostly.",
            "Shh. I'm on mute too.",
        ],
        .music: [
            "Okay, this one slaps.",
            "Music on. Vibes acquired.",
        ],
        .video: [
            "Movie break. Fair.",
        ],
        .design: [
            "Make the button bigger. Trust me.",
            "Add more padding. No, more.",
        ],
        .mail: [
            "Inbox zero is a myth.",
            "Ah, email. Where tasks go to multiply.",
        ],
        .finder: [
            "Looking for something?",
        ],
        .notesApp: [
            "Writing it down. Smart.",
        ],
        .youtube: [
            "YouTube. Sure. I'll just wait here.",
            "One video. Just one. Right?",
            "Is this a tutorial? It better be a tutorial.",
        ],
        .social: [
            "Doomscrolling detected.",
            "The feed will still be there later. Promise.",
            "Back to work in 5? 10? 30?",
        ],
        .stackOverflow: [
            "Ah, the ancient scrolls.",
            "Copy, paste, pray.",
            "Marked as duplicate. Classic.",
        ],
        .github: [
            "Reviewing PRs? Be kind.",
            "LGTM. (I didn't read it.)",
        ],
        .docs: [
            "Reading the docs? Look at you, being responsible.",
        ],
        .idle: [
            "Yawn… wake me if anything compiles.",
            "Nap time. Don't tell anyone.",
            "Guess I'll just… close my eyes for a sec.",
        ],
        .sleepy: [
            "So… sleepy…",
        ],
        .back: [
            "Oh! You're back. I totally wasn't sleeping.",
            "Welcome back. I guarded the cursor.",
            "There you are! I counted the pixels while you were gone.",
        ],
        .bored: [
            "Bored. Do something interesting.",
            "So… what are we doing?",
            "I've counted all 2170 Touch Bar pixels. Twice.",
        ],
        .longSession: [
            "{duration} of coding. Water break?",
            "{duration} in. Your spine just called.",
            "Bro, you've been at it for {duration}.",
            "{duration}! Even the compiler needs a break.",
            "I'm tired just watching. {duration}, wow.",
        ],
        .stoppedCoding: [
            "Nice session: {duration} of coding. Stretch time!",
            "{duration} of code. Not bad, human.",
        ],
        .rapidSwitch: [
            "Make up your mind!",
            "I'm getting dizzy here.",
            "Cmd-Tab Olympics? Gold medal.",
        ],
        .testsStarted: [
            "Tests running. Not nervous. You're nervous.",
            "Fingers crossed. Metaphorically.",
            "Tests. Let's see what you've got.",
        ],
        .testsPassed: [
            "All green! Ship it!",
            "Green. Never doubted you. Mostly.",
            "All green. Too easy.",
        ],
        .testsFailed: [
            "It's fine. Everything is fine.",
            "Red is a nice color too.",
            "The tests have… opinions.",
            "Have you tried making the test less strict? (Don't.)",
        ],
        .testsDone: [
            "Tests finished. I didn't look. Did we win?",
            "Tests done! I'm choosing to believe they passed.",
        ],
        .buildPassed: [
            "Build's green. Look at you.",
        ],
        .buildFailed: [
            "The compiler has… feedback.",
            "Build failed. Have you tried a semicolon?",
        ],
        .commit: [
            "Committed. No take-backs.",
            "Another commit for the history books.",
            "Commit message: 'fix stuff'? I'm not judging.",
        ],
        .taskDone: [
            "{task}: done. Clean.",
            "Checked off '{task}'. Respect.",
        ],
        .poke: [
            "Yo.",
            "Easy, man.",
            "Sup?",
            "…can I help you?",
        ],
        .pokeSpam: [
            "Bro.",
            "Personal space, please.",
            "Keep poking. See what happens.",
        ],
        .pokeOverload: [
            "Everything is spinning…",
            "Too… many… pokes…",
        ],
        .woken: [
            "Five more minutes…",
            "I was dreaming about semicolons.",
            "Wha—? I'm up! I'm up.",
        ],
        .pickedUp: [
            "Bro. Put me down.",
            "Okay, I'm airborne. Cool.",
            "Smooth ride, I guess.",
        ],
        .dropped: [
            "Oof.",
            "10/10 landing.",
            "I meant to do that.",
        ],
        .hello: [
            "Yo. I live here now.",
            "Back on the bar. Miss me?",
            "Aster online. Ready to judge your code.",
        ],
        .morning: [
            "Morning. Caffeine first, code later.",
            "Morning! Today's bugs won't fix themselves.",
        ],
        .lunch: [
            "Lunch? I could eat a byte.",
            "Food break? You've earned it.",
        ],
        .lateNight: [
            "It's getting late. Even bugs sleep.",
            "Late night coding? Bold choice.",
        ],
        .friday: [
            "It's Friday. Don't deploy.",
            "Are we shipping this or what?",
        ],
        .goodnight: [
            "Quiet hours. Hood up. Night.",
        ],
        .goodMorningAfterQuiet: [
            "Morning. Let's go.",
        ],
        .quip: [
            "I wonder what the Esc key does.",
            "Is it lunch yet?",
            "I'm not lazy. I'm in energy-saving mode.",
            "Do you ever think about pixels?",
            "I counted your open tabs. Don't ask.",
            "Fun fact: I'm made of 140 pixels.",
            "*nods to the beat*",
            "If you need me, I'll be here. Obviously. I live here.",
            "Your code looks great. From here. I can't actually see it.",
            "I'm watching. Quietly judging.",
        ],
        .sleepTalk: [
            "…no… not another merge conflict…",
            "…five more minutes…",
            "…semicolons…",
        ],
        .peekaboo: [
            "Peekaboo!",
        ],
        .bugCaught: [
            "Got it. One less bug.",
            "Bug squashed. You're welcome.",
        ],
        .bugEscaped: [
            "It got away. Typical.",
        ],
        .noReminders: [
            "No reminders in your notes. Lucky you.",
        ],
        .timerSet: [
            "Got it. {minutes} min.",
        ],
        .timerDone: [
            "⏰ {task}",
        ],
        .systemWake: [
            "Back already? Cool.",
        ],
    ]
}
