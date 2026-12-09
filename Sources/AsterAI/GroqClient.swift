import Foundation

public struct ChatMessage: Codable, Equatable, Sendable {
    public var role: String
    public var content: String

    public init(role: String, content: String) {
        self.role = role
        self.content = content
    }

    public static func system(_ text: String) -> ChatMessage { ChatMessage(role: "system", content: text) }
    public static func user(_ text: String) -> ChatMessage { ChatMessage(role: "user", content: text) }
    public static func assistant(_ text: String) -> ChatMessage { ChatMessage(role: "assistant", content: text) }
}

public enum AIError: Error, Equatable, CustomStringConvertible, Sendable {
    case noKey
    case invalidKey
    case rateLimited(retryAfter: Double?)
    case http(Int, String)
    case badResponse
    case network(String)
    /// Not an error from Groq: Aster chose not to ask (and says why).
    case unavailable(String)

    public var description: String {
        switch self {
        case .noKey: "No Groq API key saved."
        case .invalidKey: "Groq rejected the API key (401). Check or regenerate it."
        case .rateLimited(let after): "Groq rate limit reached" + (after.map { ", retry in \(Int($0)) s." } ?? ".")
        case .http(let code, let message): "Groq error \(code): \(message)"
        case .badResponse: "Groq sent an empty or unreadable reply."
        case .network(let message): "Network problem: \(message)"
        case .unavailable(let reason): reason
        }
    }
}

/// Minimal client for Groq's OpenAI-compatible chat completions API.
/// One request, one reply — no streaming, no tools, no retries.
public struct GroqClient: Sendable {
    public static let endpoint = URL(string: "https://api.groq.com/openai/v1/chat/completions")!
    public static let defaultModel = "openai/gpt-oss-20b"

    public var apiKey: String
    public var model: String
    public var timeout: TimeInterval
    /// How hard GPT-OSS models think first: "low" for quick lines, "medium"
    /// when quality matters more than speed.
    public var reasoningEffort: String
    private let session: URLSession

    public init(apiKey: String, model: String = GroqClient.defaultModel, timeout: TimeInterval = 8,
                reasoningEffort: String = "low", session: URLSession = .shared) {
        self.apiKey = apiKey
        self.model = model.isEmpty ? Self.defaultModel : model
        self.timeout = timeout
        self.reasoningEffort = reasoningEffort
        self.session = session
    }

    public func makeRequest(_ messages: [ChatMessage], maxTokens: Int, temperature: Double) throws -> URLRequest {
        var request = URLRequest(url: Self.endpoint, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = [
            "model": model,
            "messages": messages.map { ["role": $0.role, "content": $0.content] },
            "temperature": temperature,
            "max_completion_tokens": maxTokens,
        ]
        // Reasoning models: think briefly and don't send the thinking back.
        if model.hasPrefix("openai/gpt-oss") {
            body["reasoning_effort"] = reasoningEffort
            body["include_reasoning"] = false
        } else if model.hasPrefix("qwen/") {
            body["reasoning_effort"] = "none"
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    public func complete(_ messages: [ChatMessage], maxTokens: Int = 400, temperature: Double = 0.95) async throws -> String {
        guard !apiKey.isEmpty else { throw AIError.noKey }
        let request = try makeRequest(messages, maxTokens: maxTokens, temperature: temperature)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw AIError.network(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else { throw AIError.badResponse }
        return try Self.parse(data: data, response: http)
    }

    static func parse(data: Data, response: HTTPURLResponse) throws -> String {
        switch response.statusCode {
        case 200..<300:
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = json["choices"] as? [[String: Any]],
                  let message = choices.first?["message"] as? [String: Any],
                  let content = message["content"] as? String,
                  !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw AIError.badResponse
            }
            return content
        case 401:
            throw AIError.invalidKey
        case 429:
            let after = response.value(forHTTPHeaderField: "retry-after").flatMap(Double.init)
            throw AIError.rateLimited(retryAfter: after)
        default:
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])
                .flatMap { $0["error"] as? [String: Any] }
                .flatMap { $0["message"] as? String } ?? HTTPURLResponse.localizedString(forStatusCode: response.statusCode)
            throw AIError.http(response.statusCode, message)
        }
    }
}

/// Keeps AI calls cheap and polite: an hourly cap, a minimum gap, and a
/// pause after Groq says "slow down".
public struct AIRateLimiter: Sendable {
    public var maxPerHour: Int
    public var minInterval: TimeInterval
    private var stamps: [Date] = []
    private var blockedUntil = Date.distantPast

    public init(maxPerHour: Int = 20, minInterval: TimeInterval = 20) {
        self.maxPerHour = maxPerHour
        self.minInterval = minInterval
    }

    public mutating func allow(now: Date) -> Bool {
        stamps.removeAll { now.timeIntervalSince($0) > 3600 }
        guard now >= blockedUntil, stamps.count < maxPerHour,
              stamps.last.map({ now.timeIntervalSince($0) >= minInterval }) ?? true else { return false }
        stamps.append(now)
        return true
    }

    public mutating func backOff(until date: Date) {
        blockedUntil = max(blockedUntil, date)
    }
}
