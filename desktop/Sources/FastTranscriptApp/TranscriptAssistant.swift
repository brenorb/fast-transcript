import Foundation
import Observation
import Security
import FastTranscriptIntelligence

enum ModelKeychain {
    private static let service = "com.brenorb.fast-transcript.transcript-model"
    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }
    static func read(_ account: String) throws -> String {
        var request = query(account)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return "" }
        guard status == errSecSuccess, let data = item as? Data else {
            throw TranscriptModelError("Could not read the API key from Keychain (\(status)). Unlock your login keychain and try again.")
        }
        return String(decoding: data, as: UTF8.self)
    }
    static func save(_ value: String, account: String) throws {
        let request = query(account)
        let status: OSStatus
        if value.isEmpty {
            status = SecItemDelete(request as CFDictionary)
        } else {
            let update = [kSecValueData as String: Data(value.utf8)]
            let existing = SecItemUpdate(request as CFDictionary, update as CFDictionary)
            if existing == errSecItemNotFound {
                var addition = request.merging(update) { _, new in new }
                addition[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
                status = SecItemAdd(addition as CFDictionary, nil)
            } else { status = existing }
        }
        guard status == errSecSuccess || (value.isEmpty && status == errSecItemNotFound) else {
            throw TranscriptModelError("Could not save the API key in Keychain (\(status)). Settings were not saved.")
        }
    }
}

struct TranscriptAnswer: Identifiable {
    let id = UUID()
    let question: String
    let text: String
    let sources: [TranscriptPassage]
    let partial: Bool
    let model: String
}

@MainActor @Observable
final class TranscriptAssistant {
    private(set) var configuration: ModelConfiguration
    private(set) var configured: Bool
    private(set) var answers: [TranscriptAnswer] = []
    private(set) var asking = false
    var question = ""
    var error: String?
    @ObservationIgnored private let preferences: UserDefaults
    @ObservationIgnored private let client: any TranscriptModelServing
    @ObservationIgnored private let readKey: (String) throws -> String
    @ObservationIgnored private let saveKey: (String, String) throws -> Void
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var generation = UUID()

    init(preferences: UserDefaults = .standard, client: any TranscriptModelServing = TranscriptModel(),
         readKey: @escaping (String) throws -> String = ModelKeychain.read,
         saveKey: @escaping (String, String) throws -> Void = { try ModelKeychain.save($0, account: $1) }) {
        self.preferences = preferences; self.client = client; self.readKey = readKey; self.saveKey = saveKey
        let saved = preferences.data(forKey: "transcriptModelConfiguration").flatMap { try? JSONDecoder().decode(ModelConfiguration.self, from: $0) }
        configuration = saved ?? ModelConfiguration()
        configured = saved != nil
    }

    func key(for configuration: ModelConfiguration) throws -> String { try readKey(configuration.credentialAccount) }

    func save(_ configuration: ModelConfiguration, key: String) throws {
        _ = try configuration.endpoint()
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard configuration.isLocal || !key.isEmpty else { throw TranscriptModelError("Enter your provider's API key before saving.") }
        guard !key.contains("\n"), !key.contains("\r") else { throw TranscriptModelError("Paste an API key without line breaks.") }
        let data = try JSONEncoder().encode(configuration)
        try saveKey(key, configuration.credentialAccount)
        cancel()
        preferences.set(data, forKey: "transcriptModelConfiguration")
        self.configuration = configuration; configured = true; error = nil
    }

    func test(_ configuration: ModelConfiguration, key: String) async throws {
        try await client.test(configuration: configuration, key: key)
    }

    func ask(document: TranscriptDocument) {
        guard !asking, configured, !document.passages.isEmpty else { return }
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return }
        guard question.count <= 4000 else { error = "Keep your question under 4,000 characters."; return }
        let configuration = configuration
        let history = answers.suffix(3).flatMap { [ModelMessage(role: "user", content: $0.question), ModelMessage(role: "assistant", content: $0.text)] }
        let context = document.context(for: (answers.last?.question ?? "") + " " + question)
        let token = UUID(); generation = token
        asking = true; error = nil
        task = Task {
            defer { if generation == token { asking = false; task = nil } }
            do {
                let key = try key(for: configuration)
                let text = try await client.answer(configuration: configuration, key: key, question: question, context: context, history: history)
                guard generation == token, !Task.isCancelled else { return }
                answers.append(TranscriptAnswer(question: question, text: text,
                    sources: document.citedPassages(in: text, allowed: context.passages), partial: context.isPartial, model: configuration.model))
                self.question = ""
            } catch {
                guard generation == token, !Task.isCancelled else { return }
                self.error = error.localizedDescription
            }
        }
    }

    func cancel() { generation = UUID(); task?.cancel(); task = nil; asking = false }
    func reset() { cancel(); answers = []; question = ""; error = nil }
}
