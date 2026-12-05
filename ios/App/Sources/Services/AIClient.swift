import Foundation
import CryptoKit
import DeviceCheck
import Security
import OfferboundCore

/// The app's side of the AI service (docs/12 §2.1, §5): registers this device with App Attest, keeps its token in
/// the keychain, and streams AI feedback. Without a configured server it reports `isConfigured == false` and the app
/// keeps its offline feedback.
actor AIClient {
    static let shared = AIClient()

    enum Failure: Error, Equatable {
        case notConfigured
        case quotaExhausted(resetsAt: Date?)
        case disabled
        case unauthorized
        case server(Int)
    }

    nonisolated let baseURL: URL?
    private let session: URLSession
    /// Fetched where it's used, never stored: it isn't Sendable, so it mustn't belong to the actor.
    private var attest: DCAppAttestService { DCAppAttestService.shared }

    init(baseURL: URL? = AIClient.configuredURL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    nonisolated var isConfigured: Bool { baseURL != nil }

    /// OFFERBOUND_API_URL in the build settings, through Info.plist.
    static var configuredURL: URL? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "OBAPIBaseURL") as? String,
              !raw.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return URL(string: raw)
    }

    // MARK: Feedback

    /// Streams AI feedback events for one answer to `onEvent`, in order, returning when the stream ends. Registers
    /// the device first if needed, and once more if the server no longer knows its token.
    func feedback(pointID: String, questionID: String, answer: String,
                  onEvent: @Sendable (ServerSentEvent) async -> Void) async throws {
        guard baseURL != nil else { throw Failure.notConfigured }
        let body = try JSONEncoder().encode(["pointId": pointID, "questionId": questionID, "answer": answer, "pressure": pressure.rawValue])
        do {
            try await stream(body: body, onEvent: onEvent)
        } catch Failure.unauthorized {
            Keychain.delete(Keys.token)
            try await stream(body: body, onEvent: onEvent)
        }
    }

    /// A POST with the bearer token and, where App Attest works, an assertion over the exact body.
    private func signedPost(_ path: String, body: Data) async throws -> URLRequest {
        var request = try await authorized(path: path)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let service = attest
        if let keyID = Keychain.read(Keys.keyID), service.isSupported {
            let assertion = try await service.generateAssertion(keyID, clientDataHash: Data(SHA256.hash(data: body)))
            request.setValue(assertion.base64EncodedString(), forHTTPHeaderField: "X-App-Assertion")
        }
        return request
    }

    // MARK: Materials

    func materials() async throws -> MaterialsState {
        try await send { try await self.authorized(path: "api/v1/profile") }
    }

    func addDocument(kind: MaterialsState.Kind, title: String, text: String) async throws -> MaterialsState {
        let body = try JSONEncoder().encode(["kind": kind.rawValue, "title": title, "text": text])
        var state: MaterialsState = try await send { try await self.signedPost("api/v1/profile/documents", body: body) }
        state.documents.sort { $0.createdAt < $1.createdAt }
        return state
    }

    func deleteDocument(id: String) async throws -> MaterialsState {
        try await send {
            var request = try await self.signedPost("api/v1/profile/documents/\(id)", body: Data())
            request.httpMethod = "DELETE"
            request.httpBody = nil
            return request
        }
    }

    /// Questions about the candidate's own projects; counts as one AI feedback.
    func writeQuestions() async throws -> MaterialsState {
        try await send { try await self.signedPost("api/v1/profile/questions", body: Data()) }
    }

    func forgetMaterials() async throws {
        var request = try await authorized(path: "api/v1/profile")
        request.httpMethod = "DELETE"
        let (_, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 204 else { throw Failure.server(status) }
    }

    /// Sends a request, retrying once with a new token if the server has forgotten this device. A 503 that still
    /// carries the state (the document was saved, the profile couldn't be rebuilt) counts as an answer.
    private func send<T: Decodable>(_ make: () async throws -> URLRequest) async throws -> T {
        for attempt in 0..<2 {
            var request = try await make()
            // Writing a set of personal questions can take the server over a minute when a model fails over.
            request.timeoutInterval = 150
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(status) || status == 503, let value = try? JSONDecoder().decode(T.self, from: data) {
                return value
            }
            if status == 401 && attempt == 0 {
                Keychain.delete(Keys.token)
                continue
            }
            throw Self.failure(status: status, body: data)
        }
        throw Failure.unauthorized
    }

    // MARK: Interviewer

    struct VoiceAccess: Decodable, Sendable { let url: String; let token: String; let room: String }

    /// A LiveKit room with the interviewer on its way in (docs/12 §4.8). Throws `server(503)` when voice is off.
    func voiceSession(slots: [(pointID: String, questionID: String)], pressure: MockInterview.Pressure) async throws -> VoiceAccess {
        struct Body: Encodable { let slots: [[String: String]]; let pressure: String }
        let body = try JSONEncoder().encode(Body(slots: slots.map { ["pointId": $0.pointID, "questionId": $0.questionID] }, pressure: pressure.rawValue))
        return try await send { try await self.signedPost("api/v1/voice/session", body: body) }
    }

    /// Tells the server why a voice room couldn't be used, so the failure shows up in its logs. Best effort.
    func reportVoiceFailure(room: String, stage: String, error: String) async {
        struct Body: Encodable { let room: String; let stage: String; let error: String }
        guard let body = try? JSONEncoder().encode(Body(room: room, stage: stage, error: String(error.prefix(1000)))),
              var request = try? await signedPost("api/v1/voice/failed", body: body) else { return }
        request.timeoutInterval = 8
        _ = try? await session.data(for: request)
    }

    /// The interviewer's turn after an answer: its reaction to what was said, then a follow-up or nil to move on.
    struct InterviewerTurn: Decodable, Sendable, Equatable {
        let reaction: String?
        let followUp: String?
    }

    /// The interviewer's own lines for one interview, written for its questions.
    struct InterviewLines: Decodable, Sendable, Equatable {
        let opening: String
        let transitions: [String]
        let closing: String
    }

    /// Throws when the AI can't decide, so the caller falls back to its offline rule.
    func followUp(pointID: String, questionID: String, answer: String, pressure: MockInterview.Pressure) async throws -> InterviewerTurn {
        let body = try JSONEncoder().encode(["pointId": pointID, "questionId": questionID, "answer": answer])
        return try await quick("api/v1/mock/follow-up", body: body, timeout: 6)
    }

    func interviewLines(slots: [(pointID: String, questionID: String)]) async throws -> InterviewLines {
        struct Body: Encodable { let slots: [[String: String]] }
        let body = try JSONEncoder().encode(Body(slots: slots.map { ["pointId": $0.pointID, "questionId": $0.questionID] }))
        return try await quick("api/v1/mock/lines", body: body, timeout: 8)
    }

    /// A short signed POST that must answer 200 in time, retried once with a new token if the server forgot us.
    private func quick<T: Decodable>(_ path: String, body: Data, timeout: TimeInterval) async throws -> T {
        guard baseURL != nil else { throw Failure.notConfigured }
        func send() async throws -> T {
            var request = try await signedPost(path, body: body)
            request.timeoutInterval = timeout
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else { throw Self.failure(status: status, body: data) }
            return try JSONDecoder().decode(T.self, from: data)
        }
        do {
            return try await send()
        } catch Failure.unauthorized {
            Keychain.delete(Keys.token)
            return try await send()
        }
    }

    private func stream(body: Data, onEvent: @Sendable (ServerSentEvent) async -> Void) async throws {
        var request = try await signedPost("api/v1/feedback", body: body)
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            var data = Data()
            for try await byte in bytes { data.append(byte) }
            throw Self.failure(status: status, body: data)
        }
        var parser = EventStreamParser()
        for try await line in bytes.lines {
            try Task.checkCancellation()
            if let event = parser.feed(line) { await onEvent(event) }
        }
    }

    static func failure(status: Int, body: Data) -> Failure {
        struct Coded: Decodable {
            struct Quota: Decodable { let resetsAt: String }
            let code: String
            let quota: Quota?
        }
        let coded = try? JSONDecoder().decode(Coded.self, from: body)
        switch (status, coded?.code) {
        case (429, _): return .quotaExhausted(resetsAt: coded?.quota.flatMap { ISO8601DateFormatter().date(from: $0.resetsAt) })
        case (503, _): return .disabled
        case (401, _): return .unauthorized
        default: return .server(status)
        }
    }

    // MARK: Device session

    private enum Keys {
        static let keyID = "ai.keyID"
        static let token = "ai.token"
    }

    private func authorized(path: String) async throws -> URLRequest {
        guard let baseURL else { throw Failure.notConfigured }
        let token = try await currentToken()
        var request = URLRequest(url: baseURL.appending(path: path))
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 90
        return request
    }

    private func currentToken() async throws -> String {
        if let token = Keychain.read(Keys.token) { return token }
        let token = try await register()
        Keychain.write(Keys.token, token)
        return token
    }

    private struct Session: Decodable { let token: String }

    /// A new token: by assertion for a key the server already has, else by attesting a new key. Without App Attest
    /// (simulator) the server decides whether an unattested device may register.
    private func register() async throws -> String {
        let service = attest
        guard service.isSupported else { return try await post("api/v1/devices", [:] as [String: String]).token }
        let challenge = try await newChallenge()
        let challengeHash = Data(SHA256.hash(data: challenge))
        if let keyID = Keychain.read(Keys.keyID) {
            do {
                let assertion = try await service.generateAssertion(keyID, clientDataHash: challengeHash)
                return try await post("api/v1/devices/session", [
                    "keyId": keyID, "challenge": challenge.base64EncodedString(),
                    "assertion": assertion.base64EncodedString(),
                ]).token
            } catch {
                // The key is gone (reinstall, restore to a new phone) or unknown to the server: attest a new one.
                Keychain.delete(Keys.keyID)
                return try await register()
            }
        }
        let keyID = try await service.generateKey()
        let attestation = try await service.attestKey(keyID, clientDataHash: challengeHash)
        let token = try await post("api/v1/devices", [
            "keyId": keyID, "attestation": attestation.base64EncodedString(),
            "challenge": challenge.base64EncodedString(),
        ]).token
        Keychain.write(Keys.keyID, keyID)
        return token
    }

    private func newChallenge() async throws -> Data {
        struct Challenge: Decodable { let challenge: String }
        guard let baseURL else { throw Failure.notConfigured }
        var request = URLRequest(url: baseURL.appending(path: "api/v1/devices/challenge"))
        request.httpMethod = "POST"
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let value = Data(base64Encoded: try JSONDecoder().decode(Challenge.self, from: data).challenge)
        else { throw Failure.server((response as? HTTPURLResponse)?.statusCode ?? 0) }
        return value
    }

    private func post(_ path: String, _ body: [String: String]) async throws -> Session {
        guard let baseURL else { throw Failure.notConfigured }
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = "POST"
        request.httpBody = try JSONEncoder().encode(body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw Self.failure(status: status, body: data) }
        return try JSONDecoder().decode(Session.self, from: data)
    }
}

/// Small generic-password keychain store, this device only.
enum Keychain {
    private static let service = "com.offerbound.ai"

    private static func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key]
    }

    static func read(_ key: String) -> String? {
        var query = query(key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ key: String, _ value: String) {
        delete(key)
        var item = query(key)
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    static func delete(_ key: String) {
        SecItemDelete(query(key) as CFDictionary)
    }
}
