import Foundation
import Synchronization
import Testing
@testable import FluFlu

nonisolated final class OllamaStubProtocol: URLProtocol {
    struct State: Sendable {
        var requests: [URLRequest] = []
        var status = 200
        var content = "Hola."
    }
    static let state = Mutex(State())
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let (status, content) = Self.state.withLock {
            $0.requests.append(request)
            return ($0.status, $0.content)
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil,
                                       headerFields: status == 302 ? ["Location": "https://redirect.invalid/api/chat"] : [:])!
        let data = try! JSONSerialization.data(withJSONObject: ["message": ["content": content]])
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Suite(.serialized)
@MainActor
struct OllamaBoundaryTests {
    private let spanish = Locale(identifier: "es-ES")

    private func session(status: Int = 200, content: String = "Hola.") -> URLSession {
        OllamaStubProtocol.state.withLock { $0 = .init(status: status, content: content) }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [OllamaStubProtocol.self]
        return URLSession(configuration: config)
    }

    @Test func canonicalCloudReadsAndSendsKey() async throws {
        let session = session()
        defer { session.invalidateAndCancel() }
        var reads = 0
        let cleaner = OllamaTranscriptCleaner(
            endpoint: { OllamaEndpoint(host: .cloud, baseURL: URL(string: "https://ollama.com:443")!, model: "fake") },
            apiKey: { reads += 1; return " synthetic-key " }, consent: { _ in true }, locale: spanish, session: session)
        #expect(try await cleaner.clean("hola", vocabulary: []) == "Hola.")
        #expect(reads == 1)
        #expect(OllamaStubProtocol.state.withLock { $0.requests.first?.value(forHTTPHeaderField: "Authorization") } == "Bearer synthetic-key")
    }

    @Test(arguments: ["http://localhost:11434", "https://custom.invalid", "https://ollama.com"])
    func localOptionNeverReadsOrSendsCloudKey(url: String) async throws {
        let session = session()
        defer { session.invalidateAndCancel() }
        var reads = 0
        let cleaner = OllamaTranscriptCleaner(endpoint: { OllamaEndpoint(host: .local, baseURL: URL(string: url)!, model: "fake") },
                                              apiKey: { reads += 1; return "synthetic-key" }, consent: { _ in true }, locale: spanish, session: session)
        _ = try await cleaner.clean("hola", vocabulary: [])
        #expect(reads == 0)
        #expect(OllamaStubProtocol.state.withLock { $0.requests.first?.value(forHTTPHeaderField: "Authorization") } == nil)
    }

    @Test(arguments: ["http://ollama.com", "https://ollama.com:444", "https://ollama.com.evil.invalid",
                      "https://user@ollama.com", "https://ollama.com/path", "https://ollama.com?x=1",
                      "https://ollama.com#fragment", "https://ollama.com.", "https://%6fllama.com"])
    func cloudLabelCannotAuthorizeAnAlternativeURL(url: String) async {
        let session = session()
        defer { session.invalidateAndCancel() }
        var reads = 0
        let cleaner = OllamaTranscriptCleaner(endpoint: { OllamaEndpoint(host: .cloud, baseURL: URL(string: url)!, model: "fake") },
                                              apiKey: { reads += 1; return "synthetic-key" }, consent: { _ in true }, locale: spanish, session: session)
        await #expect(throws: OllamaFailure.invalidEndpoint) { try await cleaner.clean("hola", vocabulary: []) }
        #expect(reads == 0)
        #expect(OllamaStubProtocol.state.withLock { $0.requests.isEmpty })
    }

    @Test func consentAndEndpointAreRecheckedOnEveryCall() async throws {
        let session = session()
        defer { session.invalidateAndCancel() }
        let consent = Mutex(false)
        var endpoint = OllamaEndpoint(host: .cloud, baseURL: OllamaEndpoint.cloudBaseURL, model: "fake")
        var reads = 0
        let cleaner = OllamaTranscriptCleaner(endpoint: { endpoint }, apiKey: { reads += 1; return "synthetic-key" },
                                              consent: { _ in consent.withLock { $0 } }, locale: spanish, session: session)
        await #expect(throws: OllamaFailure.consentMissing) { try await cleaner.clean("hola", vocabulary: []) }
        #expect(reads == 0)
        #expect(OllamaStubProtocol.state.withLock { $0.requests.isEmpty })
        consent.withLock { $0 = true }
        _ = try await cleaner.clean("hola", vocabulary: [])
        consent.withLock { $0 = false }
        await #expect(throws: OllamaFailure.consentMissing) { try await cleaner.clean("hola", vocabulary: []) }
        endpoint = OllamaEndpoint(host: .local, baseURL: OllamaEndpoint.defaultLocalBaseURL, model: "fake")
        _ = try await cleaner.clean("hola", vocabulary: [])
        #expect(reads == 1)
        #expect(OllamaStubProtocol.state.withLock { $0.requests.count } == 2)
    }

    @Test func changingDestinationBlocksTransportUntilItsOriginIsGranted() async throws {
        let session = session()
        defer { session.invalidateAndCancel() }
        let suite = "FluFluTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        let cloud = try #require(settings.ollamaEndpoint)
        settings.setConsent(true, for: cloud)
        var keyReads = 0
        let cleaner = OllamaTranscriptCleaner(endpoint: { settings.ollamaEndpoint },
            apiKey: { keyReads += 1; return "synthetic" }, consent: settings.hasConsent(for:), locale: spanish, session: session)
        _ = try await cleaner.clean("hola", vocabulary: [])
        settings.ollamaHost = .local
        settings.ollamaLocalURL = "https://custom.invalid"
        await #expect(throws: OllamaFailure.consentMissing) { try await cleaner.clean("hola", vocabulary: []) }
        #expect(OllamaStubProtocol.state.withLock { $0.requests.count } == 1)
        settings.setConsent(true, for: try #require(settings.ollamaEndpoint))
        _ = try await cleaner.clean("hola", vocabulary: [])
        #expect(keyReads == 1)
        let requests = OllamaStubProtocol.state.withLock { $0.requests }
        #expect(requests.map { $0.url?.host() } == ["ollama.com", "custom.invalid"])
        #expect(requests.last?.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func redirectResponseIsActionableAndNoFollowupIsSent() async {
        let session = session(status: 302)
        defer { session.invalidateAndCancel() }
        let cleaner = OllamaTranscriptCleaner(endpoint: { OllamaEndpoint(host: .local, baseURL: OllamaEndpoint.defaultLocalBaseURL, model: "fake") },
                                              apiKey: { Issue.record("Local accessed key"); return nil }, consent: { _ in false }, locale: spanish, session: session)
        await #expect(throws: OllamaFailure.redirect) { try await cleaner.clean("hola", vocabulary: []) }
        #expect(OllamaStubProtocol.state.withLock { $0.requests.count } == 1)
    }

    @Test(arguments: ["https://different.invalid/api/chat", "http://ollama.com/api/chat", "https://ollama.com/other"])
    func redirectDelegateRefusesEveryDestination(url: String) async {
        let session = session()
        defer { session.invalidateAndCancel() }
        let original = URL(string: "https://ollama.com/api/chat")!
        let result = await withCheckedContinuation { continuation in
            RejectOllamaRedirects().urlSession(session, task: session.dataTask(with: original),
                willPerformHTTPRedirection: HTTPURLResponse(url: original, statusCode: 307, httpVersion: nil, headerFields: nil)!,
                newRequest: URLRequest(url: URL(string: url)!)) { continuation.resume(returning: $0) }
        }
        #expect(result == nil)
        #expect(OllamaStubProtocol.state.withLock { $0.requests.isEmpty })
    }

    @Test(arguments: [
        ("necesito treinta y dos unidades", "Necesito 32 unidades."),
        ("necesito dieciséis unidades", "Necesito 16 unidades."),
        ("necesito 1 unidad", "Necesito una unidad.")
    ])
    func numericFormattingPassesClientBoundary(raw: String, cleaned: String) async throws {
        let session = session(content: cleaned)
        defer { session.invalidateAndCancel() }
        let cleaner = OllamaTranscriptCleaner(endpoint: { OllamaEndpoint(host: .local, baseURL: OllamaEndpoint.defaultLocalBaseURL, model: "fake") },
                                              apiKey: { nil }, consent: { _ in false }, locale: spanish, session: session)
        #expect(try await cleaner.clean(raw, vocabulary: []) == cleaned)
    }

    @Test(arguments: [("hay 12 tareas", "Hay 13 tareas."), ("Mide 1,125 metros", "Mide 1125 metros."),
                      ("Dosis ,5 mg", "Dosis 5 mg")])
    func unsafeModelOutputIsRejectedAtClientBoundary(raw: String, cleaned: String) async {
        let session = session(content: cleaned)
        defer { session.invalidateAndCancel() }
        let cleaner = OllamaTranscriptCleaner(endpoint: { OllamaEndpoint(host: .local, baseURL: OllamaEndpoint.defaultLocalBaseURL, model: "fake") },
                                              apiKey: { nil }, consent: { _ in false }, locale: spanish, session: session)
        await #expect(throws: OllamaFailure.changedContent) { try await cleaner.clean(raw, vocabulary: []) }
    }
}
