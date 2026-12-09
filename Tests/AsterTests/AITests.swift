@testable import AsterAI
import AsterAwareness
@testable import AsterBehavior
import AsterCharacter
import AsterStorage
import XCTest

/// Fake network: every request gets the canned response.
final class MockURLProtocol: URLProtocol {
    nonisolated(unsafe) static var respond: ((URLRequest) -> (Int, [String: String], Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let respond = Self.respond else { return }
        let (status, headers, body) = respond(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
}

final class AITests: XCTestCase {
    private func client(_ status: Int, _ body: String, headers: [String: String] = [:], key: String = "test-key") -> GroqClient {
        MockURLProtocol.respond = { _ in (status, headers, Data(body.utf8)) }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        return GroqClient(apiKey: key, session: URLSession(configuration: config))
    }

    private let ok = #"{"object":"chat.completion","choices":[{"message":{"role":"assistant","content":"Tests green! Treat yourself 🎉"}}]}"#

    // MARK: Requests

    func testRequestShape() throws {
        let gpt = GroqClient(apiKey: "test-key")
        let request = try gpt.makeRequest([.user("hi")], maxTokens: 123, temperature: 0.5)
        XCTAssertEqual(request.url?.absoluteString, "https://api.groq.com/openai/v1/chat/completions")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-key")
        let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
        XCTAssertEqual(body["model"] as? String, "openai/gpt-oss-20b")
        XCTAssertEqual(body["max_completion_tokens"] as? Int, 123)
        XCTAssertEqual(body["reasoning_effort"] as? String, "low")
        XCTAssertEqual(body["include_reasoning"] as? Bool, false)
        XCTAssertEqual((body["messages"] as? [[String: String]])?.first?["content"], "hi")

        let qwen = try GroqClient(apiKey: "k", model: "qwen/qwen3.8-27b").makeRequest([.user("x")], maxTokens: 9, temperature: 1)
        let qBody = try JSONSerialization.jsonObject(with: qwen.httpBody!) as! [String: Any]
        XCTAssertEqual(qBody["reasoning_effort"] as? String, "none")
        XCTAssertNil(qBody["include_reasoning"])
    }

    // MARK: Responses

    func testSuccess() async throws {
        let text = try await client(200, ok).complete([.user("hi")])
        XCTAssertEqual(text, "Tests green! Treat yourself 🎉")
    }

    func testBadKey() async {
        do {
            _ = try await client(401, #"{"error":{"message":"Invalid API Key","type":"invalid_request_error"}}"#).complete([.user("x")])
            XCTFail()
        } catch { XCTAssertEqual(error as? AIError, .invalidKey) }
    }

    func testRateLimit() async {
        do {
            _ = try await client(429, "{}", headers: ["retry-after": "7"]).complete([.user("x")])
            XCTFail()
        } catch { XCTAssertEqual(error as? AIError, .rateLimited(retryAfter: 7)) }
    }

    func testServerErrorMessageIsKept() async {
        do {
            _ = try await client(400, #"{"error":{"message":"model not found","type":"invalid_request_error"}}"#).complete([.user("x")])
            XCTFail()
        } catch { XCTAssertEqual(error as? AIError, .http(400, "model not found")) }
    }

    func testEmptyReplyAndMissingKey() async {
        do {
            _ = try await client(200, #"{"choices":[{"message":{"content":"  "}}]}"#).complete([.user("x")])
            XCTFail()
        } catch { XCTAssertEqual(error as? AIError, .badResponse) }
        do {
            _ = try await client(200, ok, key: "").complete([.user("x")])
            XCTFail()
        } catch { XCTAssertEqual(error as? AIError, .noKey) }
    }

    // MARK: Cleaning

    func testLineCleaner() {
        XCTAssertEqual(LineCleaner.line(from: "\"Aster: Ship it, boss!\"\nExtra line"), "Ship it, boss!")
        XCTAssertEqual(LineCleaner.line(from: "<think>hmm</think>\n  «يلا بينا يا وحش»  "), "يلا بينا يا وحش")
        XCTAssertNil(LineCleaner.line(from: "As an AI language model, I can't do that."))
        XCTAssertNil(LineCleaner.line(from: "   \n  "))
        let long = LineCleaner.line(from: String(repeating: "word ", count: 40), maxLength: 30)!
        XCTAssertLessThanOrEqual(long.count, 30)
        XCTAssertTrue(long.hasSuffix("…"))
    }

    func testPhraseParsing() {
        let json = #"Sure! {"phrases": ["كمّل يا وحش", "Ship it 🚀", "كمّل يا وحش", "this one is way way way too long for the touch bar"]}"#
        XCTAssertEqual(LineCleaner.phrases(from: json), ["كمّل يا وحش", "Ship it 🚀"])
        XCTAssertEqual(LineCleaner.phrases(from: "1. Keep going\n2) Drink water\n- Breathe"), ["Keep going", "Drink water", "Breathe"])
    }

    // MARK: Limits & prompts

    func testRateLimiter() {
        var limiter = AIRateLimiter(maxPerHour: 3, minInterval: 10)
        let t = Date(timeIntervalSince1970: 0)
        XCTAssertTrue(limiter.allow(now: t))
        XCTAssertFalse(limiter.allow(now: t + 5), "too soon")
        XCTAssertTrue(limiter.allow(now: t + 11))
        XCTAssertTrue(limiter.allow(now: t + 22))
        XCTAssertFalse(limiter.allow(now: t + 40), "hourly cap")
        XCTAssertTrue(limiter.allow(now: t + 3700))
        limiter.backOff(until: t + 5000)
        XCTAssertFalse(limiter.allow(now: t + 4000), "after a 429")
    }

    func testPrompts() {
        let reaction = Prompts.reaction(situation: "the user's tests passed", background: ["it's Monday 10:00"],
                                        toneExample: "All green!", language: .egyptian)
        // Egyptian: an Arabic persona, then real Egyptian replies as earlier turns, then the ask.
        XCTAssertEqual(reaction.first?.role, "system")
        XCTAssertEqual(reaction.last?.role, "user")
        XCTAssertTrue(reaction.contains { $0.role == "assistant" })
        XCTAssertTrue(reaction[0].content.contains("العامية المصرية"))
        XCTAssertTrue(reaction[0].content.contains("at most 60 characters"))
        XCTAssertTrue(reaction[0].content.contains("NEVER formal Arabic"))
        XCTAssertTrue(reaction.last!.content.contains("the user's tests passed"))
        XCTAssertTrue(reaction.last!.content.contains("Monday 10:00"))
        XCTAssertTrue(Prompts.egyptianExamples.allSatisfy { EgyptianCheck.soundsEgyptian($0.line) })
        let english = Prompts.reaction(situation: "x", background: [], toneExample: "y", language: .english)
        XCTAssertEqual(english.map(\.role), ["system", "user"])
        let phrases = Prompts.phrases(count: 30, examples: ["كمّل"], language: .english)
        XCTAssertTrue(phrases[1].content.contains("30 NEW phrases"))
        XCTAssertTrue(phrases[1].content.contains("- كمّل"))
    }

    func testEgyptianCheck() {
        for line in ["يلا بينا، النهارده يومك", "إنت أجمد من أي bug", "ماتقلقش، هنقومه", "لا يا عم، كمّل",
                     "الـ build وقع؟ عادي", "اقفل السوشيال وافتح الـ IDE", "ولا يهمك يا معلم"] {
            XCTAssertTrue(EgyptianCheck.soundsEgyptian(line), line)
        }
        for line in ["خذ استراحة، العين تحسّن", "لا تتسرع، أعد ترتيب", "توقف لحظة، ثم استمر", "هذا الكود جميل جداً",
                     "سوف تنجح", "ولكن الخطأ يعلّم", "أنت أفضل من خطأ واحد", "شو هالكود؟", "ليش وقف الـ build؟"] {
            XCTAssertFalse(EgyptianCheck.soundsEgyptian(line), line)
        }
    }

    // MARK: Situations from the brain

    private func engine() -> BehaviorEngine {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let noon = cal.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 12))!
        let e = BehaviorEngine(config: BehaviorConfig(), seed: 9, now: noon)
        e.calendar = cal
        return e
    }

    private func speeches(_ d: [Directive]) -> [Speech] {
        d.compactMap { if case .say(let s) = $0 { return s } else { return nil } }
    }

    func testReactionsCarryASituationForTheAI() {
        let e = engine()
        let now = Date(timeIntervalSince1970: 1_796_126_400)
        let passed = speeches(e.handle(.testsFinished(tool: "flutter", outcome: .passed), now: now))
        XCTAssertEqual(passed.first?.context, "the user's tests passed")
        let launch = speeches(e.handle(.appLaunched(AppInfo(bundleID: "com.google.antigravity-ide", name: "Antigravity IDE", kind: .aiEditor)),
                                       now: now + 100))
        XCTAssertTrue(launch.first?.context?.contains("Antigravity") ?? false)
    }

    func testPrivateTextNeverBecomesContext() {
        let e = engine()
        let now = Date(timeIntervalSince1970: 1_796_126_400)
        e.updateNotes(NotesParser.parse("# Reminders\n- Call the doctor about results"))
        let reminder = speeches(e.interact(.nextReminder, now: now))
        XCTAssertNil(reminder.first?.context, "notes are said as written, never sent to AI")
        let task = speeches(e.handle(.taskCompleted("Call the doctor about results"), now: now + 200))
        XCTAssertTrue(task.first?.text.contains("doctor") ?? false, "the line names the task…")
        XCTAssertNil(task.first?.context, "…so it never goes to the AI, not even as a tone example")
        for i in 0..<6 {
            // Pokes can get AI words too, but a reminder is always said as written.
            let poke = speeches(e.interact(.poke, now: now + 300 + Double(i) * 30)).first
            if poke?.text.contains("doctor") ?? false { XCTAssertNil(poke?.context) }
            XCTAssertFalse(poke?.toneExample?.contains("doctor") ?? false)
        }
    }

    func testUserLinesReachTheAIOnlyAsASituation() {
        let e = engine()
        let start = Date(timeIntervalSince1970: 1_796_126_400)
        e.updateNotes(NotesParser.parse("# React: tests-passed\n- Project Falcon is green\n"))
        var sawOwnLine = false
        for i in 0..<20 {
            for s in speeches(e.handle(.testsFinished(tool: "flutter", outcome: .passed), now: start + Double(i) * 900)) {
                XCTAssertEqual(s.context, "the user's tests passed")
                XCTAssertFalse((s.toneExample ?? s.text).contains("Falcon"), "the AI never sees the user's words")
                if s.text.contains("Falcon") { sawOwnLine = true; XCTAssertNotNil(s.toneExample) }
            }
        }
        XCTAssertTrue(sawOwnLine)
    }

    func testMusicSituationNamesTheSong() {
        let s = BehaviorEngine.situation(.musicStarted, ["player": "Spotify", "track": "Tamally Maak", "artist": "Amr Diab"])
        XCTAssertEqual(s, #"music started on Spotify: "Tamally Maak" by Amr Diab"#)
        XCTAssertEqual(BehaviorEngine.situation(.poke, [:]), "the user poked Aster again")
        XCTAssertNil(BehaviorEngine.situation(.sleepTalk, [:]))
    }
}
