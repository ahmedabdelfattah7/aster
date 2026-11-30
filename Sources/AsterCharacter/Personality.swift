// Aster's built-in voice: curious, playful, a bit sarcastic, occasionally lazy.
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
            "Xcode! Let me find my reading glasses.",
            "Ah, Xcode. Indexing… still indexing…",
            "Have you tried Clean Build Folder? It's always Clean Build Folder.",
            "Provisioning profiles. My ancient nemesis.",
            "Swift time. I'll supervise the optionals.",
        ],
        .vscode: [
            "VS Code! How many extensions are we at now?",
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
            "Oh, an AI editor. Should I be worried about my job?",
            "Pair programming! I'll do the watching part.",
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
            "Is that a tiny phone? Adorable.",
            "The simulator! Shake gesture, anyone?",
        ],
        .claude: [
            "Oh hey, family!",
            "Say hi to the big one for me.",
            "Ooh, asking the expert?",
            "Claude again? Good choice.",
            "Tell Claude I said hi. Coral to coral.",
        ],
        .claudeOpened: [
            "Claude's here! My favorite. 🧡",
            "Oh hey, it's the big sibling!",
            "Claude just woke up. Ask it something cool.",
            "Family reunion! Hi Claude!",
            "Opening Claude? Smart human.",
        ],
        .antigravity: [
            "Antigravity again. Hold on to something.",
            "Back in Antigravity. Feet off the ground!",
            "Gravity is optional in here.",
        ],
        .antigravityOpened: [
            "Antigravity! I feel lighter already.",
            "Whoa, I'm floating! Is that you, Antigravity?",
            "Gravity? Never heard of her.",
            "Antigravity is open. Nobody look down.",
            "Up, up, and… compiling.",
        ],
        .musicStarted: [
            "Ooh, {track}! Good pick.",
            "{artist}? Okay, I'll dance.",
            "Music on {player}! Headphones: on.",
            "Is this a banger? It's a banger.",
            "Coding with music hits different.",
        ],
        .musicTrack: [
            "Ooh, {track}.",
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
            "Gossip break?",
            "Tell them I said hi.",
            "Is that a 'quick question'? It's never quick.",
        ],
        .meeting: [
            "Meeting mode. I'll be quiet. Mostly.",
            "Shh. I'm on mute too.",
        ],
        .music: [
            "Ooh, is this a banger?",
            "Music! Permission to dance?",
        ],
        .video: [
            "Movie time? Pass the popcorn.",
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
            "Writing things down? Smart human.",
        ],
        .youtube: [
            "YouTube? …I'm not mad. Just disappointed.",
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
            "Bored. Entertain me.",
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
            "Tests running… I can't watch.",
            "Fingers crossed. I don't have fingers.",
            "Ooh, tests. Nervous.",
        ],
        .testsPassed: [
            "All green! Ship it!",
            "Tests passed! I never doubted you.",
            "Green! Do a little dance.",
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
            "Build succeeded! Look at that.",
        ],
        .buildFailed: [
            "The compiler has… feedback.",
            "Build failed. Have you tried a semicolon?",
        ],
        .commit: [
            "Committed! No take-backs.",
            "Another commit for the history books.",
            "Commit message: 'fix stuff'? I'm not judging.",
        ],
        .taskDone: [
            "Done: {task}! 🎉",
            "Checked off '{task}'. Look at you go!",
        ],
        .poke: [
            "Hehe.",
            "That tickles!",
            "Yes?",
            "Boop.",
        ],
        .pokeSpam: [
            "Hey!",
            "Personal space, please.",
            "I bite. Not really. Maybe.",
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
            "Whoa! Put me down!",
            "I can fly!",
            "Wheee!",
        ],
        .dropped: [
            "Oof.",
            "10/10 landing.",
            "I meant to do that.",
        ],
        .hello: [
            "Hi! I live here now.",
            "Hello! Did you miss me?",
            "Aster online. Ready to judge your code.",
        ],
        .morning: [
            "Good morning! Coffee first.",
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
            "Quiet hours. Goodnight!",
        ],
        .goodMorningAfterQuiet: [
            "Rise and shine!",
        ],
        .quip: [
            "I wonder what the Esc key does.",
            "Is it lunch yet?",
            "I'm not lazy. I'm in energy-saving mode.",
            "Do you ever think about pixels?",
            "I counted your open tabs. Don't ask.",
            "Fun fact: I'm made of 140 pixels.",
            "*hums in 8-bit*",
            "If you need me, I'll be here. Obviously. I live here.",
            "Your code looks great. From here. I can't actually see it.",
            "I'm watching. Supportively.",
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
            "Got it! One less bug.",
            "Bug squashed. You're welcome.",
        ],
        .bugEscaped: [
            "It got away. Typical.",
        ],
        .noReminders: [
            "No reminders in your notes. Lucky you.",
        ],
        .timerSet: [
            "Okay! I'll remind you in {minutes} min.",
        ],
        .timerDone: [
            "⏰ {task}",
        ],
        .systemWake: [
            "Oh! Morning already? Or whatever time it is.",
        ],
    ]
}
