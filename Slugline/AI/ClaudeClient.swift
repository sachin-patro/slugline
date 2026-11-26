import Foundation
import Security

/// Minimal Claude Messages API client (there's no official Swift SDK, so this is raw HTTP).
/// Streams the response and returns the concatenated text of a structured-JSON answer.
struct ClaudeClient {
    static let model = "claude-opus-5-5"
    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!

    let apiKey: String

    enum Failure: LocalizedError {
        case noKey
        case http(Int, String)
        case refusal
        case truncated
        case malformed

        var errorDescription: String? {
            switch self {
            case .noKey: "Add your Claude API key in Settings → AI."
            case let .http(code, message):
                code == 401 ? "Claude didn't accept the API key. Check it in Settings → AI." : "Claude returned an error (\(code)): \(message)"
            case .refusal: "Claude declined to respond to this one."
            case .truncated: "The response was cut off. Try again."
            case .malformed: "Claude's response couldn't be read."
            }
        }
    }

    static var stored: ClaudeClient? {
        Keychain.read().map(ClaudeClient.init(apiKey:))
    }

    /// Sends one request and returns the JSON text Claude produced for `schema`.
    func structured(system: String, user: String, schema: [String: Any], effort: String, maxTokens: Int,
                    onProgress: (@MainActor (Int) -> Void)? = nil) async throws -> Data {
        do {
            return try await send(system: system, user: user, schema: schema, effort: effort, maxTokens: maxTokens,
                                  withFallbacks: true, onProgress: onProgress)
        } catch Failure.http(400, let message) where message.localizedCaseInsensitiveContains("fallback") {
            // Account without the server-side fallback beta: plain request instead.
            return try await send(system: system, user: user, schema: schema, effort: effort, maxTokens: maxTokens,
                                  withFallbacks: false, onProgress: onProgress)
        }
    }

    private func send(system: String, user: String, schema: [String: Any], effort: String, maxTokens: Int,
                      withFallbacks: Bool, onProgress: (@MainActor (Int) -> Void)?) async throws -> Data {
        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 600
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        // If a safety classifier declines, let the API retry on a fallback model server-side.
        if withFallbacks {
            request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        }
        var body: [String: Any] = [
            "model": Self.model,
            "max_tokens": maxTokens,
            "stream": true,
            "system": [["type": "text", "text": system, "cache_control": ["type": "ephemeral"]]],
            "messages": [["role": "user", "content": user]],
            "output_config": [
                "effort": effort,
                "format": ["type": "json_schema", "schema": schema],
            ],
        ]
        if withFallbacks { body["fallbacks"] = "default" }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw Failure.malformed }
        if http.statusCode != 200 {
            var data = Data()
            for try await byte in bytes { data.append(byte) }
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])
                .flatMap { ($0["error"] as? [String: Any])?["message"] as? String } ?? String(decoding: data, as: UTF8.self)
            throw Failure.http(http.statusCode, message)
        }

        var text = ""
        var stopReason: String?
        for try await line in bytes.lines {
            guard line.hasPrefix("data: ") else { continue }
            let payload = Data(line.dropFirst(6).utf8)
            guard let event = try? JSONSerialization.jsonObject(with: payload) as? [String: Any],
                  let type = event["type"] as? String else { continue }
            switch type {
            case "content_block_delta":
                if let delta = event["delta"] as? [String: Any], delta["type"] as? String == "text_delta",
                   let piece = delta["text"] as? String {
                    text += piece
                    if let onProgress { await onProgress(text.count) }
                }
            case "message_delta":
                if let delta = event["delta"] as? [String: Any], let reason = delta["stop_reason"] as? String {
                    stopReason = reason
                }
            case "error":
                let message = (event["error"] as? [String: Any])?["message"] as? String ?? "Unknown error"
                throw Failure.http(500, message)
            default:
                break
            }
        }
        switch stopReason {
        case "refusal": throw Failure.refusal
        case "max_tokens": throw Failure.truncated
        default: break
        }
        guard !text.isEmpty else { throw Failure.malformed }
        return Data(text.utf8)
    }
}

/// The Claude API key lives in the login Keychain, never in the repo or preferences.
enum Keychain {
    static let service = "app.slugline.Slugline"
    static let account = "anthropic-api-key"

    static func read() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        let key = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return key.isEmpty ? nil : key
    }

    @discardableResult
    static func save(_ key: String) -> Bool {
        delete()
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrLabel as String: "Slugline – Claude API key",
            kSecValueData as String: Data(trimmed.utf8),
        ]
        return SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess
    }

    static func delete() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
