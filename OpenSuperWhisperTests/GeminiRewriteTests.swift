import XCTest
import AppKit
import GRDB
@testable import OpenSuperWhisper

final class GeminiRewriterTests: XCTestCase {
    private func response(_ status: Int = 200) -> URLResponse {
        HTTPURLResponse(url: URL(string: "https://example.invalid")!, statusCode: status, httpVersion: nil, headerFields: nil)!
    }

    private func rewriter(key: String? = "secret", model: String = "gemini-test",
                          transport: @escaping GeminiRewriter.Transport) -> GeminiRewriter {
        GeminiRewriter(shortTextModel: model, longTextModel: model, loadKey: { key }, transport: transport)
    }

    private func assertFailure(_ expected: GeminiRewriter.Failure, _ rewriter: GeminiRewriter) async {
        do {
            _ = try await rewriter.rewrite("text")
            XCTFail("Expected \(expected)")
        } catch {
            XCTAssertEqual(error as? GeminiRewriter.Failure, expected)
        }
    }

    func testRequestCarriesDictationAndKeepsKeyOutOfURL() throws {
        let request = try GeminiRewriter.makeRequest(text: "fix \"this\" pls", model: "gemini-test", key: "secret")
        XCTAssertEqual(request.url?.absoluteString,
                       "https://generativelanguage.googleapis.com/v1beta/models/gemini-test:generateContent")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-goog-api-key"), "secret")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        let contents = try XCTUnwrap(body["contents"] as? [[String: Any]])
        let parts = try XCTUnwrap(contents.first?["parts"] as? [[String: Any]])
        XCTAssertEqual(parts.first?["text"] as? String, "<dictation>\nfix \"this\" pls\n</dictation>")
        XCTAssertNotNil(body["systemInstruction"])
    }

    func testReturnsTextWithoutThoughts() async throws {
        let json = """
            {"candidates":[{"content":{"parts":[{"text":"thinking","thought":true},{"text":"Please "},{"text":"fix this.\\n"}]},"finishReason":"STOP"}]}
            """
        let result = try await rewriter { _, _ in (Data(json.utf8), self.response()) }.rewrite("text")
        XCTAssertEqual(result, "Please fix this.")
    }

    func testCutOffBlockedAndEmptyAnswersAreRejected() async {
        for json in [
            #"{"candidates":[{"content":{"parts":[{"text":"half a"}]},"finishReason":"MAX_TOKENS"}]}"#,
            #"{"promptFeedback":{"blockReason":"SAFETY"}}"#,
            #"{"candidates":[{"content":{"parts":[{"text":"  "}]},"finishReason":"STOP"}]}"#,
            "not json"
        ] {
            await assertFailure(.incompleteResponse, rewriter { _, _ in (Data(json.utf8), self.response()) })
        }
    }

    func testFailuresAreReported() async {
        await assertFailure(.missingKey, rewriter(key: nil) { _, _ in XCTFail("Must not send"); throw URLError(.unknown) })
        await assertFailure(.invalidModel, rewriter(model: "../x?y") { _, _ in XCTFail("Must not send"); throw URLError(.unknown) })
        await assertFailure(.http(429), rewriter { _, _ in (Data(), self.response(429)) })
        await assertFailure(.timedOut, rewriter { _, _ in throw URLError(.timedOut) })
    }

    func testModelDependsOnWordCount() async throws {
        func words(_ count: Int) -> String { Array(repeating: "word,", count: count).joined(separator: " ") }
        var urls: [String] = []
        let rewriter = GeminiRewriter(shortTextModel: "short", longTextModel: " long ", loadKey: { "secret" }) { request, _ in
            urls.append(request.url?.lastPathComponent ?? "")
            return (Data(#"{"candidates":[{"content":{"parts":[{"text":"ok"}]},"finishReason":"STOP"}]}"#.utf8), self.response())
        }
        for count in [1, 29, 30, 200] { _ = try await rewriter.rewrite(words(count)) }
        XCTAssertEqual(urls, ["short:generateContent", "short:generateContent", "long:generateContent", "long:generateContent"])

        let blank = GeminiRewriter(shortTextModel: "", longTextModel: " ")
        XCTAssertEqual(blank.model(for: words(29)), "gemini-3.1-flash-lite")
        XCTAssertEqual(blank.model(for: words(30)), "gemini-3.5-flash-lite")
        XCTAssertEqual(GeminiRewriter.wordCount("don't stop, नमस्ते दोस्त"), 4)
        XCTAssertGreaterThan(GeminiRewriter.wordCount("今天天气很好我们去公园吧"), 3)
    }

    func testEnvironmentKeyIsTrimmed() {
        XCTAssertEqual(GeminiAPIKeyStore.environmentKey(["GEMINI_API_KEY": " abc\n"]), "abc")
        XCTAssertNil(GeminiAPIKeyStore.environmentKey(["GEMINI_API_KEY": " "]))
        XCTAssertNil(GeminiAPIKeyStore.environmentKey([:]))
    }
}

@MainActor
final class RewriteCompanionTests: XCTestCase {
    private func companionReports(trigger: ModifierKey, events: [(ModifierKey, CGEventFlags)]) async throws -> Int {
        let monitor = ModifierKeyMonitor(modifierKey: trigger)
        var count = 0
        monitor.onCompanionDown = { count += 1 }
        for (key, flags) in events {
            let event = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: key.keyCode, keyDown: true))
            event.type = .flagsChanged
            event.flags = flags
            monitor.handleFlagsChanged(event: event)
        }
        try await Task.sleep(nanoseconds: 50_000_000)
        return count
    }

    private func down(_ keys: ModifierKey...) -> CGEventFlags {
        keys.reduce(into: []) { $0.formUnion([$1.cgEventFlag, $1.physicalEventFlag]) }
    }

    func testCompanionIsReportedOnceInEitherOrder() async throws {
        let triggerFirst = try await companionReports(trigger: .rightOption, events: [
            (.rightOption, down(.rightOption)), (.leftCommand, down(.rightOption, .leftCommand)),
            (.leftCommand, down(.rightOption)), (.leftCommand, down(.rightOption, .leftCommand))])
        XCTAssertEqual(triggerFirst, 1)
        let companionFirst = try await companionReports(trigger: .rightOption, events: [
            (.rightCommand, down(.rightCommand)), (.rightOption, down(.rightOption, .rightCommand))])
        XCTAssertEqual(companionFirst, 1)
        let commandTrigger = try await companionReports(trigger: .leftCommand, events: [
            (.leftCommand, down(.leftCommand)), (.leftOption, down(.leftCommand, .leftOption))])
        XCTAssertEqual(commandTrigger, 1)
    }

    func testCompanionIsIgnoredWhenKeyIsAloneOrReleased() async throws {
        let count = try await companionReports(trigger: .rightOption, events: [
            (.rightOption, down(.rightOption)), (.rightOption, []),
            (.leftCommand, down(.leftCommand)), (.leftOption, down(.leftCommand, .leftOption))])
        XCTAssertEqual(count, 0)
    }
}

@MainActor
private final class PasteTrackingIndicator: IndicatorViewModel {
    var inserted: [String] = []
    override func insertText(_ text: String) { inserted.append(text) }
}

@MainActor
private final class FinishTracker: IndicatorViewDelegate {
    var isFinished = false
    func didFinishDecoding(from viewModel: IndicatorViewModel) -> Bool {
        isFinished = true
        return true
    }
}

@MainActor
final class RewriteDictationTests: XCTestCase {
    private func dictate(_ spoken: String = "spoken", requestRewrite: Bool,
                         rewrite: @escaping (String) async throws -> String) async throws -> (PasteTrackingIndicator, [Recording]) {
        let store = try RecordingStore(databaseQueue: DatabaseQueue())
        let source = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        try Data([1]).write(to: source)
        let vm = PasteTrackingIndicator(transcriptionService: TranscriptionService(engine: NamedTestEngine(spoken)),
            recordingStore: store, stopRecording: { RecordedAudio(url: source, samples: []) },
            cancelAudioRecording: {}, rewrite: rewrite)
        let tracker = FinishTracker()
        vm.delegate = tracker
        vm.state = .recording
        if requestRewrite { vm.requestRewrite() }
        vm.startDecoding()
        for _ in 0..<200 where !tracker.isFinished && vm.state != .rewriteFailed {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertTrue(tracker.isFinished || vm.state == .rewriteFailed)
        let rows = try await store.fetchRecordings(limit: 10, offset: 0)
        rows.forEach { try? FileManager.default.removeItem(at: $0.url) }
        vm.cleanup()
        return (vm, rows)
    }

    func testRewriteIsPastedAndOriginalIsKept() async throws {
        let (vm, rows) = try await dictate(requestRewrite: true) { "polite \($0)" }
        XCTAssertEqual(vm.inserted, ["polite spoken"])
        XCTAssertEqual(rows.map(\.transcription), ["polite spoken"])
        XCTAssertEqual(rows.map(\.originalTranscription), ["spoken"])
    }

    func testFailedRewritePastesOriginal() async throws {
        let (vm, rows) = try await dictate(requestRewrite: true) { _ in throw GeminiRewriter.Failure.timedOut }
        XCTAssertEqual(vm.inserted, ["spoken"])
        XCTAssertEqual(rows.map(\.transcription), ["spoken"])
        XCTAssertEqual(rows.map(\.originalTranscription), [nil])
        XCTAssertEqual(vm.state, .rewriteFailed)
        XCTAssertEqual(vm.rewriteFailureMessage, "Gemini timed out")
    }

    func testEscDuringRewritePastesNothingAndRemovesRecording() async throws {
        let store = try RecordingStore(databaseQueue: DatabaseQueue())
        let source = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        try Data([1]).write(to: source)
        let vm = PasteTrackingIndicator(transcriptionService: TranscriptionService(engine: NamedTestEngine("spoken")),
            recordingStore: store, stopRecording: { RecordedAudio(url: source, samples: []) },
            cancelAudioRecording: {}, rewrite: { _ in
                try await Task.sleep(nanoseconds: 5_000_000_000)
                return "late"
            })
        defer { vm.cleanup() }
        vm.state = .recording
        vm.requestRewrite()
        vm.startDecoding()
        for _ in 0..<200 where !vm.isRewriting { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertTrue(vm.isRewriting)
        let saved = try await store.fetchRecordings(limit: 10, offset: 0)
        XCTAssertEqual(saved.map(\.transcription), ["spoken"])

        vm.cancelRecording()
        var rows = saved
        for _ in 0..<200 where !rows.isEmpty {
            try await Task.sleep(nanoseconds: 10_000_000)
            rows = try await store.fetchRecordings(limit: 10, offset: 0)
        }
        XCTAssertTrue(rows.isEmpty)
        XCTAssertTrue(vm.inserted.isEmpty)
        XCTAssertFalse(vm.state == .rewriteFailed)
    }

    func testNoWordsPastesNothingAndNeverReachesGemini() async throws {
        for spoken in ["", " \n", ".", "..."] {
            for requestRewrite in [true, false] {
                let (vm, rows) = try await dictate(spoken, requestRewrite: requestRewrite) { _ in
                    XCTFail("Gemini must not be called without words")
                    return "invented"
                }
                XCTAssertTrue(vm.inserted.isEmpty)
                XCTAssertTrue(rows.isEmpty)
            }
        }
        for spoken in ["ok", "42", "नमस्ते", "你好"] { XCTAssertTrue(IndicatorViewModel.containsWords(spoken)) }
    }

    func testPlainDictationNeverReachesGemini() async throws {
        let (vm, _) = try await dictate(requestRewrite: false) { _ in
            XCTFail("Plain dictation must stay local")
            return ""
        }
        XCTAssertEqual(vm.inserted, ["spoken"])
    }
}
