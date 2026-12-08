import Foundation
import Combine

struct ChatMessage: Identifiable, Equatable {
    enum Role: String { case user, assistant }
    let id = UUID()
    let role: Role
    var text: String
}

/// A small chat with Claude through the Anthropic Messages API (streaming).
/// The API key is stored in the keychain.
final class ChatService: ObservableObject {
    @Published private(set) var messages: [ChatMessage] = []
    @Published private(set) var isStreaming = false
    @Published var errorMessage: String?

    private var task: Task<Void, Never>?
    static let keychainAccount = "anthropic-api-key"

    var hasAPIKey: Bool { !(Keychain.read(Self.keychainAccount) ?? "").isEmpty }

    func send(_ text: String) {
        let prompt = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, !isStreaming else { return }
        guard let key = Keychain.read(Self.keychainAccount), !key.isEmpty else {
            errorMessage = L("Add your Anthropic API key in Settings → AI.")
            return
        }

        errorMessage = nil
        messages.append(ChatMessage(role: .user, text: prompt))
        messages.append(ChatMessage(role: .assistant, text: ""))
        isStreaming = true

        let history = messages.dropLast().map { ["role": $0.role.rawValue, "content": $0.text] }
        let body: [String: Any] = [
            "model": AppSettings.shared.chatModel,
            "max_tokens": 1024,
            "stream": true,
            "system": "You are a helpful assistant living in the MacBook notch. Keep answers short and to the point. Reply in the user's language.",
            "messages": history,
        ]

        task = Task { [weak self] in
            await self?.stream(body: body, key: key)
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        isStreaming = false
    }

    func clear() {
        stop()
        messages.removeAll()
        errorMessage = nil
    }

    private func stream(body: [String: Any], key: String) async {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        do {
            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                var raw = ""
                for try await line in bytes.lines { raw += line }
                let message = (try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any])
                    .flatMap { ($0["error"] as? [String: Any])?["message"] as? String }
                await finish(error: message ?? "HTTP \(http.statusCode)")
                return
            }

            for try await line in bytes.lines {
                if Task.isCancelled { break }
                guard line.hasPrefix("data: "),
                      let data = line.dropFirst(6).data(using: .utf8),
                      let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }

                if event["type"] as? String == "content_block_delta",
                   let delta = event["delta"] as? [String: Any],
                   let text = delta["text"] as? String {
                    await append(text)
                } else if event["type"] as? String == "error",
                          let error = event["error"] as? [String: Any] {
                    await finish(error: error["message"] as? String ?? L("Unknown error"))
                    return
                }
            }
            await finish(error: nil)
        } catch {
            if !Task.isCancelled { await finish(error: error.localizedDescription) }
        }
    }

    @MainActor private func append(_ text: String) {
        guard let index = messages.indices.last else { return }
        messages[index].text += text
    }

    @MainActor private func finish(error: String?) {
        isStreaming = false
        if let error {
            errorMessage = error
            if messages.last?.role == .assistant, messages.last?.text.isEmpty == true { messages.removeLast() }
        }
    }
}
