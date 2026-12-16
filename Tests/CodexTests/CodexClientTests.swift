import Foundation
import XCTest
import Transport
import JSONRPC
@testable import Codex

final class MockCodexTransport: RPCTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var inboundQueue: [Result<String, Error>] = []
    private var inboundWaiter: CheckedContinuation<String, Error>?
    private var sentMessages: [String] = []
    private var connectError: Error?
    private var didConnect = false
    private var didDisconnect = false

    var autoRespondToInitialize = true
    var onRequest: (@Sendable (MockCodexTransport, JSONValue) -> Void)?

    private func withLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    func setConnectError(_ error: Error?) {
        withLock { connectError = error }
    }

    func connect() async throws {
        let error = withLock { () -> Error? in
            didConnect = true
            return connectError
        }
        if let error { throw error }
    }

    func send(_ text: String) async throws {
        withLock { sentMessages.append(text) }
        guard let message = try? JSONValue.parse(text) else { return }
        let method = message["method"]?.stringValue
        if method == "initialize", autoRespondToInitialize {
            respond(
                to: message,
                result: .object([
                    "codexHome": .string("/tmp/codex-home"),
                    "platformFamily": .string("unix"),
                    "platformOs": .string("macos"),
                    "userAgent": .string("codex-test/1.0"),
                ])
            )
            return
        }
        if method == "initialized" {
            return
        }
        onRequest?(self, message)
    }

    func receive() async throws -> String {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let next: Result<String, Error>? = withLock {
                    if !inboundQueue.isEmpty {
                        return inboundQueue.removeFirst()
                    }
                    inboundWaiter = continuation
                    return nil
                }
                if let next {
                    continuation.resume(with: next)
                }
            }
        } onCancel: {
            self.failInbound(WebSocketTransportError.closed)
        }
    }

    func disconnect() async {
        withLock { didDisconnect = true }
        failInbound(WebSocketTransportError.closed)
    }

    func respond(to request: JSONValue, result: JSONValue) {
        let id = request["id"] ?? .null
        push(JSONValue.object(["id": id, "result": result]).encodedStringOrNull())
    }

    func respondError(to request: JSONValue, code: Int = -32600, message: String) {
        let id = request["id"] ?? .null
        push(
            JSONValue.object([
                "id": id,
                "error": .object([
                    "code": .integer(Int64(code)),
                    "message": .string(message),
                ]),
            ]).encodedStringOrNull()
        )
    }

    func pushServerRequest(id: Int64, method: String, params: JSONValue) {
        push(
            JSONValue.object([
                "id": .integer(id),
                "method": .string(method),
                "params": params,
            ]).encodedStringOrNull()
        )
    }

    func push(_ text: String) {
        let waiter: CheckedContinuation<String, Error>? = withLock {
            if let waiter = inboundWaiter {
                inboundWaiter = nil
                return waiter
            }
            inboundQueue.append(.success(text))
            return nil
        }
        waiter?.resume(returning: text)
    }

    func expireConnection() {
        failInbound(WebSocketTransportError.closed)
    }

    private func failInbound(_ error: Error) {
        let waiter: CheckedContinuation<String, Error>? = withLock {
            let waiter = inboundWaiter
            inboundWaiter = nil
            inboundQueue.removeAll()
            return waiter
        }
        waiter?.resume(throwing: error)
    }

    func sentValues() -> [JSONValue] {
        withLock { sentMessages }.compactMap { try? JSONValue.parse($0) }
    }

    func sentMethods() -> [String] {
        sentValues().compactMap { $0["method"]?.stringValue }
    }

    func requests(method: String) -> [JSONValue] {
        sentValues().filter { $0["method"]?.stringValue == method }
    }

    func wasDisconnected() -> Bool {
        withLock { didDisconnect }
    }

    func waitForRequest(_ method: String, count: Int = 1, timeout: Duration = .seconds(2)) async throws {
        let deadline = ContinuousClock.now + timeout
        while requests(method: method).count < count {
            if ContinuousClock.now >= deadline {
                XCTFail("Timed out waiting for request \(method)")
                return
            }
            try await Task.sleep(for: .milliseconds(5))
        }
    }
}

final class MockTransportFactory: @unchecked Sendable {
    private let lock = NSLock()
    private var queued: [MockCodexTransport] = []
    private var created: [MockCodexTransport] = []
    private var tokens: [String] = []

    func enqueue(_ transport: MockCodexTransport) {
        lock.lock()
        queued.append(transport)
        lock.unlock()
    }

    func make(_ url: URL, _ token: String, _ timeouts: CodexRequestTimeouts) -> MockCodexTransport {
        lock.lock()
        tokens.append(token)
        let transport: MockCodexTransport
        if !queued.isEmpty {
            transport = queued.removeFirst()
        } else {
            transport = MockCodexTransport()
        }
        created.append(transport)
        lock.unlock()
        return transport
    }

    var factory: CodexTransportFactory {
        { [weak self] url, token, timeouts in
            guard let self else { fatalError("Factory released") }
            return self.make(url, token, timeouts)
        }
    }

    func createdTransports() -> [MockCodexTransport] {
        lock.lock()
        defer { lock.unlock() }
        return created
    }

    func seenTokens() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return tokens
    }

    func createdCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return created.count
    }
}

private extension JSONValue {
    func encodedStringOrNull() -> String {
        (try? encodedString()) ?? "null"
    }
}

final class CodexClientTests: XCTestCase, @unchecked Sendable {
    private func makeClient(
        transport: MockCodexTransport,
        store: (any PendingOperationStore)? = nil,
        factory: MockTransportFactory? = nil
    ) throws -> CodexClient {
        let configuration = try CodexClientConfiguration(
            serverURL: URL(string: "wss://codex.example.com/ws")!,
            bearerToken: "secret-token"
        )
        let transportFactory: CodexTransportFactory
        if let factory {
            factory.enqueue(transport)
            transportFactory = factory.factory
        } else {
            transportFactory = { _, _, _ in transport }
        }
        return CodexClient(
            configuration: configuration,
            pendingOperationStore: store,
            transportFactory: transportFactory
        )
    }

    private func threadResult(id: String = "t1", status: JSONValue = .object(["type": .string("idle")]), turns: [JSONValue] = [], name: String? = "Test thread", cwd: String = "/tmp/project") -> JSONValue {
        var thread: [String: JSONValue] = [
            "id": .string(id),
            "preview": .string("Preview text"),
            "cwd": .string(cwd),
            "createdAt": .integer(100),
            "updatedAt": .integer(200),
            "status": status,
            "turns": .array(turns),
        ]
        if let name { thread["name"] = .string(name) }
        return .object(thread)
    }

    private func turnResult(id: String, status: String = "completed", items: [JSONValue] = []) -> JSONValue {
        .object([
            "id": .string(id),
            "status": .string(status),
            "items": .array(items),
        ])
    }

    private func agentMessage(_ text: String, phase: String? = nil) -> JSONValue {
        var item: [String: JSONValue] = [
            "id": .string("msg-\(text.prefix(4))"),
            "type": .string("agentMessage"),
            "text": .string(text),
        ]
        if let phase { item["phase"] = .string(phase) }
        return .object(item)
    }

    private func userMessage(_ text: String, clientId: String? = nil) -> JSONValue {
        var item: [String: JSONValue] = [
            "id": .string("user-msg"),
            "type": .string("userMessage"),
            "content": .array([.object(["type": .string("text"), "text": .string(text)])]),
        ]
        if let clientId { item["clientId"] = .string(clientId) }
        return .object(item)
    }

    func testConnectionPerformsHandshakeAndReturnsServerInfo() async throws {
        let transport = MockCodexTransport()
        let factory = MockTransportFactory()
        let client = try makeClient(transport: transport, factory: factory)

        let info = try await client.testConnection()

        XCTAssertEqual(info.userAgent, "codex-test/1.0")
        XCTAssertEqual(info.platformOs, "macos")
        XCTAssertEqual(transport.sentMethods(), ["initialize", "initialized"])
        let initialize = try XCTUnwrap(transport.requests(method: "initialize").first)
        XCTAssertEqual(initialize["params"]?["clientInfo"]?["name"], .string("codex-connector"))
        XCTAssertEqual(initialize["params"]?["clientInfo"]?["title"], .string("Codex Connector"))
        XCTAssertEqual(initialize["params"]?["capabilities"]?["experimentalApi"], .bool(false))
        XCTAssertEqual(factory.seenTokens(), ["secret-token"])
        XCTAssertTrue(transport.wasDisconnected())
    }

    func testListThreadsFiltersAndPaginates() async throws {
        let transport = MockCodexTransport()
        let pageOne: JSONValue = .object([
            "data": .array([
                threadResult(id: "t1", name: "First"),
            ]),
            "nextCursor": .string("cursor-2"),
        ])
        let pageTwo: JSONValue = .object([
            "data": .array([
                threadResult(
                    id: "t2",
                    status: .object(["type": .string("active"), "activeFlags": .array([.string("waitingOnApproval")])]),
                    name: nil
                ),
            ]),
            "nextCursor": .null,
        ])
        transport.onRequest = { transport, message in
            if message["method"]?.stringValue == "thread/list" {
                let hasCursor = message["params"]?["cursor"] != nil
                transport.respond(to: message, result: hasCursor ? pageTwo : pageOne)
            }
        }
        let client = try makeClient(transport: transport)

        let threads = try await client.listThreads(projectFilter: "/tmp/project")

        XCTAssertEqual(threads.map(\.id), ["t1", "t2"])
        XCTAssertEqual(threads[0].name, "First")
        XCTAssertEqual(threads[0].cwd, "/tmp/project")
        XCTAssertEqual(threads[1].displayName, "Preview text")
        XCTAssertEqual(threads[1].status, .active(activeFlags: [.waitingOnApproval]))
        let listRequests = transport.requests(method: "thread/list")
        XCTAssertEqual(listRequests.count, 2)
        XCTAssertEqual(listRequests[0]["params"]?["cwd"], .string("/tmp/project"))
        XCTAssertEqual(listRequests[0]["params"]?["limit"], .integer(100))
        XCTAssertEqual(listRequests[1]["params"]?["cursor"], .string("cursor-2"))
    }

    func testStartThreadSendsOnlySafeParameters() async throws {
        let transport = MockCodexTransport()
        let createdThread = threadResult(id: "new-1", name: nil)
        transport.onRequest = { transport, message in
            if message["method"]?.stringValue == "thread/start" {
                transport.respond(to: message, result: .object(["thread": createdThread]))
            }
        }
        let client = try makeClient(transport: transport)

        let thread = try await client.startThread(workingDirectory: "/tmp/project", model: "gpt-test")

        XCTAssertEqual(thread.id, "new-1")
        let request = try XCTUnwrap(transport.requests(method: "thread/start").first)
        let params = try XCTUnwrap(request["params"]?.objectValue)
        XCTAssertEqual(params["cwd"], .string("/tmp/project"))
        XCTAssertEqual(params["model"], .string("gpt-test"))
        XCTAssertNil(params["approvalPolicy"])
        XCTAssertNil(params["sandbox"])
        XCTAssertNil(params["approvalsReviewer"])
        XCTAssertTrue(transport.wasDisconnected())
    }

    func testStartThreadOmitsModelWhenBlank() async throws {
        let transport = MockCodexTransport()
        transport.onRequest = { transport, message in
            if message["method"]?.stringValue == "thread/start" {
                transport.respond(to: message, result: .object(["thread": self.threadResult(id: "new-2")]))
            }
        }
        let client = try makeClient(transport: transport)

        _ = try await client.startThread(workingDirectory: "/tmp/project", model: "   ")

        let request = try XCTUnwrap(transport.requests(method: "thread/start").first)
        XCTAssertNil(request["params"]?["model"])
    }

    func testGetStatusReportsWaitingOnApproval() async throws {
        let transport = MockCodexTransport()
        let activeThread = threadResult(
            id: "t-approval",
            status: .object(["type": .string("active"), "activeFlags": .array([.string("waitingOnApproval")])]),
            turns: [turnResult(id: "u1", status: "inProgress")]
        )
        transport.onRequest = { transport, message in
            if message["method"]?.stringValue == "thread/read" {
                transport.respond(to: message, result: .object(["thread": activeThread]))
            }
        }
        let client = try makeClient(transport: transport)

        let status = try await client.getStatus(threadID: "t-approval")

        XCTAssertEqual(status.state, .waitingOnApproval)
        XCTAssertTrue(status.waitingOnApproval)
        XCTAssertFalse(status.waitingOnUserInput)
        XCTAssertEqual(status.activeTurnID, "u1")
        XCTAssertEqual(status.latestTurnID, "u1")
        XCTAssertEqual(status.latestTurnStatus, .inProgress)
        let request = try XCTUnwrap(transport.requests(method: "thread/read").first)
        XCTAssertEqual(request["params"]?["includeTurns"], .bool(true))
    }

    func testGetStatusMapsRunningIdleAndErrorStates() async throws {
        let cases: [(JSONValue, [JSONValue], CodexExecutionState)] = [
            (
                .object(["type": .string("active"), "activeFlags": .array([])]),
                [turnResult(id: "u1", status: "inProgress")],
                .active
            ),
            (
                .object(["type": .string("notLoaded")]),
                [turnResult(id: "u0", status: "completed", items: [agentMessage("done", phase: "final_answer")])],
                .idle
            ),
            (
                .object(["type": .string("systemError")]),
                [],
                .systemError
            ),
            (
                .object(["type": .string("active"), "activeFlags": .array([.string("waitingOnUserInput")])]),
                [turnResult(id: "u1", status: "inProgress")],
                .waitingOnUserInput
            ),
        ]

        for (statusJSON, turns, expectedState) in cases {
            let transport = MockCodexTransport()
            let thread = threadResult(status: statusJSON, turns: turns)
            transport.onRequest = { transport, message in
                if message["method"]?.stringValue == "thread/read" {
                    transport.respond(to: message, result: .object(["thread": thread]))
                }
            }
            let client = try makeClient(transport: transport)
            let status = try await client.getStatus(threadID: "t1")
            XCTAssertEqual(status.state, expectedState)
        }
    }

    func testGetResponseExtractsFinalAnswerAndSpecificTurn() async throws {
        let transport = MockCodexTransport()
        let thread = threadResult(
            turns: [
                turnResult(id: "u1", items: [agentMessage("working", phase: "commentary"), agentMessage("final one", phase: "final_answer")]),
                turnResult(id: "u2", items: [agentMessage("final two", phase: "final_answer")]),
            ]
        )
        transport.onRequest = { transport, message in
            if message["method"]?.stringValue == "thread/read" {
                transport.respond(to: message, result: .object(["thread": thread]))
            }
        }
        let client = try makeClient(transport: transport)

        let latest = try await client.getResponse(threadID: "t1")
        XCTAssertEqual(latest.turnID, "u2")
        XCTAssertEqual(latest.text, "final two")
        XCTAssertTrue(latest.isFinal)

        let first = try await client.getResponse(threadID: "t1", turnID: "u1")
        XCTAssertEqual(first.turnID, "u1")
        XCTAssertEqual(first.text, "final one")

        do {
            _ = try await client.getResponse(threadID: "t1", turnID: "missing")
            XCTFail("Expected turnNotFound")
        } catch let error as CodexClientError {
            XCTAssertEqual(error, .turnNotFound("missing"))
        }
    }

    func testGetResponseFallsBackToLastAgentMessageAndReportsTurnError() async throws {
        let transport = MockCodexTransport()
        let failedTurn: JSONValue = .object([
            "id": .string("u1"),
            "status": .string("failed"),
            "items": .array([agentMessage("partial answer", phase: "commentary")]),
            "error": .object(["message": .string("model failed")]),
        ])
        let thread = threadResult(turns: [failedTurn])
        transport.onRequest = { transport, message in
            if message["method"]?.stringValue == "thread/read" {
                transport.respond(to: message, result: .object(["thread": thread]))
            }
        }
        let client = try makeClient(transport: transport)

        let response = try await client.getResponse(threadID: "t1")

        XCTAssertEqual(response.text, "partial answer")
        XCTAssertEqual(response.errorMessage, "model failed")
        XCTAssertEqual(response.turnStatus, .failed)
        XCTAssertTrue(response.isFinal)
    }

    func testSteerTurnResumesThenSendsExpectedTurnIDAndInput() async throws {
        let transport = MockCodexTransport()
        let thread = threadResult()
        transport.onRequest = { transport, message in
            switch message["method"]?.stringValue {
            case "thread/resume":
                transport.respond(to: message, result: .object(["thread": thread]))
            case "turn/steer":
                transport.respond(to: message, result: .object(["turnId": .string("u-active")]))
            default:
                break
            }
        }
        let client = try makeClient(transport: transport)

        let acknowledgment = try await client.steerTurn(
            threadID: "t1",
            expectedTurnID: "u-active",
            instructions: "Focus on tests"
        )

        XCTAssertEqual(acknowledgment.action, .steered)
        XCTAssertEqual(acknowledgment.turnID, "u-active")
        XCTAssertEqual(acknowledgment.threadID, "t1")
        XCTAssertEqual(
            transport.sentMethods(),
            ["initialize", "initialized", "thread/resume", "turn/steer"]
        )
        let steer = try XCTUnwrap(transport.requests(method: "turn/steer").first)
        XCTAssertEqual(steer["params"]?["threadId"], .string("t1"))
        XCTAssertEqual(steer["params"]?["expectedTurnId"], .string("u-active"))
        XCTAssertEqual(steer["params"]?["input"]?[0]?["text"], .string("Focus on tests"))
        XCTAssertTrue(transport.wasDisconnected())
    }

    func testSteerRejectsEmptyInstructionsWithoutConnecting() async throws {
        let factory = MockTransportFactory()
        let transport = MockCodexTransport()
        let client = try makeClient(transport: transport, factory: factory)

        do {
            _ = try await client.steerTurn(threadID: "t1", expectedTurnID: "u1", instructions: "  ")
            XCTFail("Expected invalidParameters")
        } catch let error as CodexClientError {
            XCTAssertEqual(error, .invalidParameters("Steering instructions are empty."))
        }
        XCTAssertEqual(factory.createdCount(), 0)
    }

    func testInterruptTurnResumesThenInterrupts() async throws {
        let transport = MockCodexTransport()
        let thread = threadResult()
        transport.onRequest = { transport, message in
            switch message["method"]?.stringValue {
            case "thread/resume":
                transport.respond(to: message, result: .object(["thread": thread]))
            case "turn/interrupt":
                transport.respond(to: message, result: .object([:]))
            default:
                break
            }
        }
        let client = try makeClient(transport: transport)

        let acknowledgment = try await client.interruptTurn(threadID: "t1", turnID: "u-active")

        XCTAssertEqual(acknowledgment.action, .interrupted)
        XCTAssertEqual(acknowledgment.turnID, "u-active")
        XCTAssertEqual(
            transport.sentMethods(),
            ["initialize", "initialized", "thread/resume", "turn/interrupt"]
        )
        let interrupt = try XCTUnwrap(transport.requests(method: "turn/interrupt").first)
        XCTAssertEqual(interrupt["params"]?["threadId"], .string("t1"))
        XCTAssertEqual(interrupt["params"]?["turnId"], .string("u-active"))
        XCTAssertTrue(transport.wasDisconnected())
    }

    func testSubmitPromptAcknowledgedFlowUsesClientMessageIDAndClearsReceipt() async throws {
        let transport = MockCodexTransport()
        let store = InMemoryPendingOperationStore()
        let existingThread = threadResult(turns: [turnResult(id: "u0")])
        let idleThread = threadResult()
        transport.onRequest = { transport, message in
            switch message["method"]?.stringValue {
            case "thread/read":
                transport.respond(to: message, result: .object(["thread": existingThread]))
            case "thread/resume":
                transport.respond(to: message, result: .object(["thread": idleThread]))
            case "turn/start":
                transport.respond(to: message, result: .object(["turn": self.turnResult(id: "u1", status: "inProgress")]))
            default:
                break
            }
        }
        let client = try makeClient(transport: transport, store: store)

        let result = await client.submitPrompt(threadID: "t1", prompt: "  Fix the failing test  ")

        XCTAssertEqual(result.state, .acknowledged)
        XCTAssertEqual(result.turnID, "u1")
        XCTAssertFalse(result.reconciled)
        XCTAssertFalse(result.operationID.isEmpty)
        let storedt1 = await store.load(threadID: "t1"); XCTAssertNil(storedt1)
        XCTAssertEqual(
            transport.sentMethods(),
            ["initialize", "initialized", "thread/read", "thread/resume", "turn/start"]
        )
        let turnStart = try XCTUnwrap(transport.requests(method: "turn/start").first)
        XCTAssertEqual(turnStart["params"]?["threadId"], .string("t1"))
        XCTAssertEqual(turnStart["params"]?["clientUserMessageId"], .string(result.operationID))
        XCTAssertEqual(turnStart["params"]?["input"]?[0]?["type"], .string("text"))
        XCTAssertEqual(turnStart["params"]?["input"]?[0]?["text"], .string("Fix the failing test"))
        XCTAssertTrue(transport.wasDisconnected())
    }

    func testSubmitPromptRejectsActiveTurnBeforeSending() async throws {
        let transport = MockCodexTransport()
        let store = InMemoryPendingOperationStore()
        let activeThread = threadResult(turns: [turnResult(id: "u-active", status: "inProgress")])
        transport.onRequest = { transport, message in
            if message["method"]?.stringValue == "thread/read" {
                transport.respond(to: message, result: .object(["thread": activeThread]))
            }
        }
        let client = try makeClient(transport: transport, store: store)

        let result = await client.submitPrompt(threadID: "t1", prompt: "Hello")

        XCTAssertEqual(result.state, .failed)
        XCTAssertTrue(result.message.contains("already active"))
        XCTAssertTrue(transport.requests(method: "turn/start").isEmpty)
        let storedt1 = await store.load(threadID: "t1"); XCTAssertNil(storedt1)
        XCTAssertTrue(transport.wasDisconnected())
    }

    func testSubmitPromptBlocksThreadWaitingOnApproval() async throws {
        let transport = MockCodexTransport()
        let waitingThread = threadResult(
            status: .object(["type": .string("active"), "activeFlags": .array([.string("waitingOnApproval")])]),
            turns: [turnResult(id: "u1", status: "inProgress")]
        )
        transport.onRequest = { transport, message in
            if message["method"]?.stringValue == "thread/read" {
                transport.respond(to: message, result: .object(["thread": waitingThread]))
            }
        }
        let client = try makeClient(transport: transport)

        let result = await client.submitPrompt(threadID: "t1", prompt: "Hello")

        XCTAssertEqual(result.state, .failed)
        XCTAssertTrue(result.message.contains("approval"))
        XCTAssertTrue(transport.requests(method: "thread/resume").isEmpty)
        XCTAssertTrue(transport.requests(method: "turn/start").isEmpty)
        XCTAssertTrue(transport.wasDisconnected())
    }

    func testSubmitPromptBlocksWhenResumeShowsActiveTurnRace() async throws {
        let transport = MockCodexTransport()
        let thread = threadResult()
        let activeThread = threadResult(status: .object(["type": .string("active"), "activeFlags": .array([])]))
        transport.onRequest = { transport, message in
            switch message["method"]?.stringValue {
            case "thread/read":
                transport.respond(to: message, result: .object(["thread": thread]))
            case "thread/resume":
                transport.respond(to: message, result: .object(["thread": activeThread]))
            case "turn/start":
                XCTFail("turn/start must not be sent when resume reports an active thread")
            default:
                break
            }
        }
        let client = try makeClient(transport: transport)

        let result = await client.submitPrompt(threadID: "t1", prompt: "Hello")

        XCTAssertEqual(result.state, .failed)
        XCTAssertTrue(result.message.contains("already active"))
        XCTAssertTrue(transport.requests(method: "turn/start").isEmpty)
    }

    func testSubmitPromptRemoteErrorReturnsRejectedWithoutRetry() async throws {
        let transport = MockCodexTransport()
        let store = InMemoryPendingOperationStore()
        let thread = threadResult()
        transport.onRequest = { transport, message in
            switch message["method"]?.stringValue {
            case "thread/read", "thread/resume":
                transport.respond(to: message, result: .object(["thread": thread]))
            case "turn/start":
                transport.respondError(to: message, code: -32600, message: "thread rejected the turn")
            default:
                break
            }
        }
        let client = try makeClient(transport: transport, store: store)

        let result = await client.submitPrompt(threadID: "t1", prompt: "Hello")

        XCTAssertEqual(result.state, .rejected)
        XCTAssertEqual(result.message, "thread rejected the turn")
        XCTAssertEqual(transport.requests(method: "turn/start").count, 1)
        let storedt1 = await store.load(threadID: "t1"); XCTAssertNil(storedt1)
    }

    func testSubmitPromptAmbiguousDisconnectReconcilesMatchingClientID() async throws {
        let first = MockCodexTransport()
        let second = MockCodexTransport()
        let factory = MockTransportFactory()
        factory.enqueue(first)
        factory.enqueue(second)
        let store = InMemoryPendingOperationStore()
        let thread = threadResult()
        let operationIDBox = LockedBox<String?>(nil)

        first.onRequest = { transport, message in
            switch message["method"]?.stringValue {
            case "thread/read", "thread/resume":
                transport.respond(to: message, result: .object(["thread": thread]))
            case "turn/start":
                operationIDBox.withValue { $0 = message["params"]?["clientUserMessageId"]?.stringValue }
                transport.expireConnection()
            default:
                break
            }
        }
        second.onRequest = { transport, message in
            if message["method"]?.stringValue == "thread/read" {
                let operationID = operationIDBox.value ?? "missing"
                let reconciledThread = self.threadResult(
                    turns: [
                        self.turnResult(id: "u0"),
                        self.turnResult(id: "u1", status: "inProgress", items: [self.userMessage("Hello", clientId: operationID)]),
                    ]
                )
                transport.respond(to: message, result: .object(["thread": reconciledThread]))
            }
        }
        let client = try makeClient(transport: first, store: store, factory: factory)

        let result = await client.submitPrompt(threadID: "t1", prompt: "Hello")

        XCTAssertEqual(result.state, .acknowledged)
        XCTAssertEqual(result.turnID, "u1")
        XCTAssertTrue(result.reconciled)
        XCTAssertEqual(first.requests(method: "turn/start").count, 1)
        let storedt1 = await store.load(threadID: "t1"); XCTAssertNil(storedt1)
        XCTAssertEqual(factory.createdCount(), 2)
        XCTAssertTrue(second.wasDisconnected())
    }

    func testSubmitPromptAmbiguousDoesNotUsePromptTextAsIdentity() async throws {
        let first = MockCodexTransport()
        let second = MockCodexTransport()
        let factory = MockTransportFactory()
        factory.enqueue(first)
        factory.enqueue(second)
        let store = InMemoryPendingOperationStore()
        let thread = threadResult()

        first.onRequest = { transport, message in
            switch message["method"]?.stringValue {
            case "thread/read", "thread/resume":
                transport.respond(to: message, result: .object(["thread": thread]))
            case "turn/start":
                transport.expireConnection()
            default:
                break
            }
        }
        second.onRequest = { transport, message in
            if message["method"]?.stringValue == "thread/read" {
                let matchingTextThread = self.threadResult(
                    turns: [
                        self.turnResult(id: "u0"),
                        self.turnResult(id: "u1", status: "inProgress", items: [self.userMessage("Hello", clientId: "some-other-operation")]),
                    ]
                )
                transport.respond(to: message, result: .object(["thread": matchingTextThread]))
            }
        }
        let client = try makeClient(transport: first, store: store, factory: factory)

        let result = await client.submitPrompt(threadID: "t1", prompt: "Hello")

        XCTAssertEqual(result.state, .ambiguous)
        XCTAssertNil(result.turnID)
        XCTAssertFalse(result.reconciled)
        XCTAssertEqual(first.requests(method: "turn/start").count, 1)
        let storedt1 = await store.load(threadID: "t1"); XCTAssertNotNil(storedt1)
    }

    func testSubmitPromptAmbiguousWhenReconciliationFails() async throws {
        let first = MockCodexTransport()
        let second = MockCodexTransport()
        second.setConnectError(WebSocketTransportError.connectionTimedOut)
        let factory = MockTransportFactory()
        factory.enqueue(first)
        factory.enqueue(second)
        let store = InMemoryPendingOperationStore()
        let thread = threadResult()

        first.onRequest = { transport, message in
            switch message["method"]?.stringValue {
            case "thread/read", "thread/resume":
                transport.respond(to: message, result: .object(["thread": thread]))
            case "turn/start":
                transport.expireConnection()
            default:
                break
            }
        }
        let client = try makeClient(transport: first, store: store, factory: factory)

        let result = await client.submitPrompt(threadID: "t1", prompt: "Hello")

        XCTAssertEqual(result.state, .ambiguous)
        XCTAssertEqual(first.requests(method: "turn/start").count, 1)
        let storedt1 = await store.load(threadID: "t1"); XCTAssertNotNil(storedt1)
    }

    func testSubmitPromptFailedBeforeSendWhenConnectFails() async throws {
        let transport = MockCodexTransport()
        transport.setConnectError(WebSocketTransportError.authenticationFailed(statusCode: 401))
        let store = InMemoryPendingOperationStore()
        let client = try makeClient(transport: transport, store: store)

        let result = await client.submitPrompt(threadID: "t1", prompt: "Hello")

        XCTAssertEqual(result.state, .failed)
        XCTAssertTrue(result.message.contains("credential"))
        XCTAssertTrue(transport.sentMethods().isEmpty)
        let storedt1 = await store.load(threadID: "t1"); XCTAssertNil(storedt1)
    }

    func testSubmitPromptBlocksWhenResumeReplaysApprovalRequestWithoutAnswering() async throws {
        let transport = MockCodexTransport()
        let thread = threadResult()
        transport.onRequest = { transport, message in
            switch message["method"]?.stringValue {
            case "thread/read":
                transport.respond(to: message, result: .object(["thread": thread]))
            case "thread/resume":
                transport.pushServerRequest(
                    id: 0,
                    method: "item/commandExecution/requestApproval",
                    params: .object([
                        "threadId": .string("t1"),
                        "turnId": .string("u1"),
                        "reason": .string("Allow touch?"),
                    ])
                )
                transport.respond(to: message, result: .object(["thread": self.threadResult(status: .object(["type": .string("active"), "activeFlags": .array([.string("waitingOnApproval")])]))]))
            case "turn/start":
                XCTFail("turn/start must not be sent while approval is pending")
            default:
                break
            }
        }
        let client = try makeClient(transport: transport)

        let result = await client.submitPrompt(threadID: "t1", prompt: "Hello")

        XCTAssertEqual(result.state, .failed)
        XCTAssertTrue(result.message.contains("approval"))
        XCTAssertTrue(transport.requests(method: "turn/start").isEmpty)
        let responses = transport.sentValues().filter { $0["id"]?.integerValue == 0 }
        XCTAssertTrue(responses.isEmpty, "Pending approval requests must never be answered automatically")
        XCTAssertTrue(transport.wasDisconnected())
    }

    func testExecuteRPCRejectsDisallowedMethodBeforeConnecting() async throws {
        let factory = MockTransportFactory()
        let transport = MockCodexTransport()
        let client = try makeClient(transport: transport, factory: factory)

        for method in ["thread/delete", "fs/writeFile", "turn/start", "initialize"] {
            do {
                _ = try await client.executeRPC(method: method, parameters: .object([:]))
                XCTFail("Expected \(method) to be rejected")
            } catch let error as CodexClientError {
                XCTAssertEqual(error, .methodNotAllowed(method))
            }
        }
        XCTAssertEqual(factory.createdCount(), 0)
    }

    func testExecuteRPCAllowsAllowlistedMethodAndReturnsJSON() async throws {
        let transport = MockCodexTransport()
        transport.onRequest = { transport, message in
            if message["method"]?.stringValue == "thread/read" {
                transport.respond(to: message, result: .object(["thread": self.threadResult(id: "t1")]))
            }
        }
        let client = try makeClient(transport: transport)

        let result = try await client.executeRPC(
            method: "thread/read",
            parameters: .object(["threadId": .string("t1"), "includeTurns": .bool(false)])
        )

        XCTAssertEqual(result["thread"]?["id"], .string("t1"))
        let request = try XCTUnwrap(transport.requests(method: "thread/read").first)
        XCTAssertEqual(request["params"]?["threadId"], .string("t1"))
        XCTAssertTrue(transport.wasDisconnected())
    }

    func testExecuteRPCRejectsNonObjectParameters() async throws {
        let factory = MockTransportFactory()
        let transport = MockCodexTransport()
        let client = try makeClient(transport: transport, factory: factory)
        do {
            _ = try await client.executeRPC(method: "thread/list", parameters: .array([]))
            XCTFail("Expected invalidParameters")
        } catch let error as CodexClientError {
            XCTAssertEqual(error, .invalidParameters("RPC parameters must be a JSON object."))
        }
        XCTAssertEqual(factory.createdCount(), 0)
    }

    func testReconcilePendingOperationUsesSavedReceiptAndClearsIt() async throws {
        let transport = MockCodexTransport()
        let store = InMemoryPendingOperationStore()
        let receipt = PendingOperationReceipt(operationID: "op-stored", threadID: "t1", preSubmitTurnIDs: ["u0"])
        await store.save(receipt)
        let reconciledThread = threadResult(
            turns: [
                turnResult(id: "u0"),
                turnResult(id: "u9", items: [userMessage("Hello", clientId: "op-stored")]),
            ]
        )
        transport.onRequest = { transport, message in
            if message["method"]?.stringValue == "thread/read" {
                transport.respond(to: message, result: .object(["thread": reconciledThread]))
            }
        }
        let client = try makeClient(transport: transport, store: store)

        let result = await client.reconcilePendingOperation(threadID: "t1")

        XCTAssertEqual(result?.state, .acknowledged)
        XCTAssertEqual(result?.turnID, "u9")
        XCTAssertEqual(result?.reconciled, true)
        let storedt1 = await store.load(threadID: "t1"); XCTAssertNil(storedt1)
    }

    func testReconcilePendingOperationReturnsNilWithoutReceipt() async throws {
        let factory = MockTransportFactory()
        let store = InMemoryPendingOperationStore()
        let client = try makeClient(transport: MockCodexTransport(), store: store, factory: factory)

        let result = await client.reconcilePendingOperation(threadID: "t1")

        XCTAssertNil(result)
        XCTAssertEqual(factory.createdCount(), 0)
    }

    func testUserDefaultsPendingOperationStoreRoundTripsAndClears() async throws {
        let suite = "CodexConnectorTests.\(UUID().uuidString)"
        let store = UserDefaultsPendingOperationStore(suiteName: suite)
        let receipt = PendingOperationReceipt(operationID: "op-1", threadID: "t1", preSubmitTurnIDs: ["u0"])

        await store.save(receipt)
        let loaded = await store.load(threadID: "t1")
        XCTAssertEqual(loaded?.operationID, "op-1")
        XCTAssertEqual(loaded?.preSubmitTurnIDs, ["u0"])

        await store.clear(operationID: "op-1")
        let cleared = await store.load(threadID: "t1")
        XCTAssertNil(cleared)
        UserDefaults().removePersistentDomain(forName: suite)
    }
}

final class LockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: Value

    init(_ value: Value) {
        storage = value
    }

    var value: Value {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func withValue(_ body: (inout Value) -> Void) {
        lock.lock()
        body(&storage)
        lock.unlock()
    }
}
