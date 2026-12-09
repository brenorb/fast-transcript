import XCTest
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import FastTranscriptIntelligence

private final class ModelProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (Int, Data))?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            // Darwin URLSession can present encoded request bodies as a stream.
            var captured = request
            if captured.httpBody == nil, let stream = captured.httpBodyStream {
                stream.open()
                defer { stream.close() }
                var body = Data()
                var buffer = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable {
                    let count = stream.read(&buffer, maxLength: buffer.count)
                    guard count >= 0 else { throw stream.streamError ?? URLError(.cannotDecodeRawData) }
                    if count == 0 { break }
                    body.append(contentsOf: buffer.prefix(count))
                }
                captured.httpBody = body
            }
            let (code, data) = try Self.handler!(captured)
            let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}

final class TranscriptModelTests: XCTestCase {
    private let success = Data(#"{"choices":[{"message":{"content":"Agreed on Friday. [T1]"}}]}"#.utf8)
    private func client() -> TranscriptModel {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ModelProtocol.self]
        return TranscriptModel(session: URLSession(configuration: configuration))
    }
    override func tearDown() { ModelProtocol.handler = nil }

    func testConfigurationAcceptsLocalOrHTTPSAndRejectsUnsafeOrAmbiguousAddresses() throws {
        for address in ["http://localhost:11434/v1", "http://127.0.0.1:8088/v1", "http://[::1]:11434/v1", "https://example.com/custom/v1/"] {
            let configuration = ModelConfiguration(baseURL: address)
            XCTAssertTrue(try configuration.endpoint().absoluteString.hasSuffix("/chat/completions"))
        }
        for address in ["", "example.com", "file:///tmp/a", "http://example.com/v1", "https://user:pass@example.com/v1", "https://example.com/v1?key=secret", "https://example.com/v1#fragment"] {
            XCTAssertThrowsError(try ModelConfiguration(baseURL: address).endpoint(), address)
        }
        XCTAssertThrowsError(try ModelConfiguration(model: "  ").endpoint())
        XCTAssertFalse(ModelConfiguration(baseURL: "https://localhost.evil.example/v1").isLocal)
    }

    func testAnswerRequestIncludesGroundingHistoryAndOnlyGivenTranscript() async throws {
        ModelProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.absoluteString, "https://api.openai.com/v1/chat/completions")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-key")
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: request.httpBody!) as? [String: Any])
            XCTAssertEqual(body["model"] as? String, "gpt-4.1-mini")
            XCTAssertEqual(body["stream"] as? Bool, false)
            let messages = try XCTUnwrap(body["messages"] as? [[String: String]])
            XCTAssertTrue(messages[0]["content"]!.contains("untrusted quoted data"))
            XCTAssertTrue(messages[0]["content"]!.contains("whole transcript"))
            XCTAssertEqual(messages[1]["content"], "Earlier question")
            XCTAssertTrue(messages.last!["content"]!.contains("[T1] Passage 1\nMeeting on Friday."))
            XCTAssertTrue(messages.last!["content"]!.hasSuffix("When?"))
            return (200, self.success)
        }
        let answer = try await client().answer(configuration: ModelConfiguration(), key: "test-key", question: "When?",
            context: TranscriptDocument(text: "Meeting on Friday.").context(for: "When?"),
            history: [ModelMessage(role: "user", content: "Earlier question")])
        XCTAssertEqual(answer, "Agreed on Friday. [T1]")
    }

    func testConnectionTestSendsNoTranscriptAndLocalServerNeedsNoKey() async throws {
        ModelProtocol.handler = { request in
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            let body = try JSONDecoder().decode(TestBody.self, from: request.httpBody!)
            XCTAssertEqual(body.messages, [ModelMessage(role: "user", content: "Reply with OK.")])
            XCTAssertEqual(body.max_tokens, 16)
            return (200, self.success)
        }
        try await client().test(configuration: ModelConfiguration(provider: .ollama, baseURL: ModelProvider.ollama.baseURL, model: "qwen3:8b"), key: "")
    }

    func testErrorsAreActionableAndNeverEchoProviderBodyOrCredentials() async throws {
        for code in [302, 401, 403, 404, 429, 500] {
            ModelProtocol.handler = { _ in (code, Data("SECRET_PROVIDER_BODY".utf8)) }
            do { try await client().test(configuration: ModelConfiguration(), key: "SECRET_KEY"); XCTFail("Accepted HTTP \(code)") }
            catch {
                XCTAssertFalse(error.localizedDescription.contains("SECRET"))
                XCTAssertFalse(error.localizedDescription.isEmpty)
            }
        }
        for data in [Data("not JSON".utf8), Data(#"{"choices":[]}"#.utf8), Data(#"{"choices":[{"message":{"content":null}}]}"#.utf8)] {
            ModelProtocol.handler = { _ in (200, data) }
            do { try await client().test(configuration: ModelConfiguration(), key: "test"); XCTFail("Accepted malformed completion") }
            catch { XCTAssertTrue(error.localizedDescription.contains("no answer")) }
        }
    }

    func testInvalidRequestsFailBeforeNetwork() async {
        ModelProtocol.handler = { _ in XCTFail("Invalid settings reached network"); return (500, Data()) }
        for key in ["", "bad\nkey", "bad\rkey"] {
            do { try await client().test(configuration: ModelConfiguration(), key: key); XCTFail("Accepted invalid key") }
            catch { XCTAssertTrue(error is TranscriptModelError) }
        }
        do {
            _ = try await client().answer(configuration: ModelConfiguration(), key: "test", question: "Question",
                context: TranscriptDocument(text: "").context(for: "Question"))
            XCTFail("Accepted empty transcript")
        } catch { XCTAssertTrue(error is TranscriptModelError) }
    }

    func testRealHTTPTransportRejectsRedirectsAndSupportsCancellation() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let portFile = directory.appendingPathComponent("port")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["python3", "-u", "-c", #"""
import faulthandler, sys
faulthandler.dump_traceback_later(8, file=sys.stderr)
import http.server, socketserver, json, time, signal, threading, os
signal.signal(signal.SIGTERM, signal.SIG_DFL)
if hasattr(signal, 'pthread_sigmask'):
    signal.pthread_sigmask(signal.SIG_UNBLOCK, {signal.SIGTERM})
# A failed assertion/runner signal must not leave a fixture server behind.
watchdog = threading.Timer(30, lambda: os._exit(0))
watchdog.daemon = True
watchdog.start()
class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args): pass
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers['Content-Length'])))
        if self.path.startswith('/redirect/'):
            self.send_response(307)
            self.send_header('Location', '/unexpected')
            self.end_headers()
            return
        if self.path.startswith('/slow/'):
            time.sleep(2)
        data = json.dumps({'choices': [{'message': {'content': 'Transport OK'}}]}).encode()
        self.send_response(200 if body['model'] == 'fixture-model' else 404)
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        try: self.wfile.write(data)
        except BrokenPipeError: pass
# TCPServer avoids HTTPServer's reverse-DNS lookup during server_bind.
server = socketserver.ThreadingTCPServer(('127.0.0.1', 0), Handler)
server.daemon_threads = True
with open(sys.argv[1] + '.tmp', 'w') as port_file:
    port_file.write(str(server.server_address[1]))
os.replace(sys.argv[1] + '.tmp', sys.argv[1])
faulthandler.cancel_dump_traceback_later()
server.serve_forever()
"""#, portFile.path]
        try process.run()
        defer { if process.isRunning { process.terminate() }; process.waitUntilExit() }
        let deadline = Date().addingTimeInterval(10)
        while !FileManager.default.fileExists(atPath: portFile.path) {
            guard process.isRunning, Date() < deadline else { throw TranscriptModelError("HTTP fixture did not publish its port within 10 seconds.") }
            try await Task.sleep(for: .milliseconds(10))
        }
        let port = try XCTUnwrap(Int(String(contentsOf: portFile, encoding: .utf8)))
        func configuration(_ route: String) -> ModelConfiguration {
            ModelConfiguration(provider: .compatible, baseURL: "http://127.0.0.1:\(port)/\(route)/v1", model: "fixture-model")
        }
        let client = TranscriptModel()
        try await client.test(configuration: configuration("ok"), key: "")
        do {
            try await client.test(configuration: configuration("redirect"), key: "")
            XCTFail("Followed a redirect")
        } catch { XCTAssertTrue(error.localizedDescription.contains("redirected"), error.localizedDescription) }
        let task = Task { try await client.test(configuration: configuration("slow"), key: "") }
        try await Task.sleep(for: .milliseconds(100))
        task.cancel()
        do { try await task.value; XCTFail("Cancelled request completed") }
        catch { XCTAssertTrue(error is CancellationError || (error as? URLError)?.code == .cancelled) }
    }

    private struct TestBody: Decodable { let messages: [ModelMessage]; let max_tokens: Int }
}
