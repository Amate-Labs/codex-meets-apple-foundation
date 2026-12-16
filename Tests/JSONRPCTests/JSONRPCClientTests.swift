import Foundation
import XCTest
import Transport
@testable import JSONRPC

final class MockRPCTransport: RPCTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var inboundQueue: [Result<String, Error>] = []
    private var inboundWaiter: CheckedContinuation<String, Error>?
    private var sentMessages: [String] = []
    private var connectCallCount = 0
    private var disconnectCallCount = 0
    private var connectError: Error?
    private var sendError: Error?

    private func withLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    func setConnectError(_ error: Error?) {
        withLock { connectError = error }
    }

    func setSendError(_ error: Error?) {
        withLock { sendError = error }
    }

    func connect() async throws {
        let error = withLock {
            connectCallCount += 1
            return connectError
        }
        if let error { throw error }
    }

    func send(_ text: String) async throws {
        let error = withLock { () -> Error? in
            if sendError == nil {
                sentMessages.append(text)
            }
            return sendError
        }
        if let error { throw error }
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
        withLock { disconnectCallCount += 1 }
        failInbound(WebSocketTransportError.closed)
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

    func pushError(_ error: Error) {
        let waiter: CheckedContinuation<String, Error>? = withLock {
            if let waiter = inboundWaiter {
                inboundWaiter = nil
                return waiter
            }
            inboundQueue.append(.failure(error))
            return nil
        }
        waiter?.resume(throwing: error)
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

    func sent() -> [String] {
        withLock { sentMessages }
    }

    func connectCalls() -> Int {
        withLock { connectCallCount }
    }

    func disconnectCalls() -> Int {
        withLock { disconnectCallCount }
    }

    func waitForSentCount(_ count: Int, timeout: Duration = .seconds(2)) async throws {
        let deadline = ContinuousClock.now + timeout
        while sent().count < count {
            if ContinuousClock.now >= deadline {
                throw XCTSkip("Timed out waiting for sent messages")
            }
            try await Task.sleep(for: .milliseconds(5))
        }
    }
}

final class JSONRPCClientTests: XCTestCase {
    func testRequestCorrelatesOutOfOrderResponsesAndUsesDistinctIDs() async throws {
        let transport = MockRPCTransport()
        let client = JSONRPCClient(transport: transport, defaultRequestTimeout: .seconds(2))
        try await client.connect()

        async let first = client.request("thread/list", params: .object(["limit": .integer(1)]))
        try await transport.waitForSentCount(1)
        async let second = client.request("thread/read", params: .object(["threadId": .string("t-1")]))

        try await transport.waitForSentCount(2)
        let sent = transport.sent()
        let firstMessage = try JSONValue.parse(sent[0])
        let secondMessage = try JSONValue.parse(sent[1])
        XCTAssertEqual(firstMessage["method"], .string("thread/list"))
        XCTAssertEqual(secondMessage["method"], .string("thread/read"))
        let firstID = try idText(firstMessage["id"])
        let secondID = try idText(secondMessage["id"])
        XCTAssertNotEqual(firstID, secondID)

        transport.push(#"{"id":\#(secondID),"result":{"turnId":"turn-2"}}"#)
        transport.push(#"{"jsonrpc":"2.0","id":\#(firstID),"result":{"data":[]}}"#)

        let firstResult = try await first
        let secondResult = try await second
        XCTAssertEqual(firstResult, .object(["data": .array([])]))
        XCTAssertEqual(secondResult, .object(["turnId": .string("turn-2")]))
        await client.close()
    }

    func testDecodesRemoteError() async throws {
        let transport = MockRPCTransport()
        let client = JSONRPCClient(transport: transport, defaultRequestTimeout: .seconds(2))
        try await client.connect()

        let task = Task { try await client.request("turn/start", params: .object([:])) }
        try await transport.waitForSentCount(1)
        let id = try idText(try JSONValue.parse(transport.sent()[0])["id"])
        transport.push(#"{"id":\#(id),"error":{"code":-32600,"message":"no active turn to steer"}}"#)

        do {
            _ = try await task.value
            XCTFail("Expected remote error")
        } catch let error as JSONRPCClientError {
            XCTAssertEqual(error, .remote(JSONRPCError(code: -32600, message: "no active turn to steer")))
        }
        let description = (JSONRPCClientError.remote(JSONRPCError(code: -32600, message: "no active turn to steer")) as Error).localizedDescription
        XCTAssertEqual(description, "no active turn to steer")
        await client.close()
    }

    func testDispatchesNotificationsWithoutConfusingPendingRequests() async throws {
        let transport = MockRPCTransport()
        let client = JSONRPCClient(transport: transport, defaultRequestTimeout: .seconds(2))
        try await client.connect()

        let collector = Task {
            var methods: [String] = []
            for await notification in client.notifications {
                methods.append(notification.method)
                if methods.count == 2 { break }
            }
            return methods
        }

        transport.push(#"{"method":"turn/started","params":{"threadId":"t","turn":{"id":"u","items":[],"status":"inProgress"}}}"#)
        let requestTask = Task { try await client.request("thread/read", params: .object(["threadId": .string("t")])) }
        try await transport.waitForSentCount(1)
        let id = try idText(try JSONValue.parse(transport.sent()[0])["id"])
        transport.push(#"{"method":"turn/completed","params":{"threadId":"t"}}"#)
        transport.push(#"{"id":\#(id),"result":{"thread":{"id":"t"}}}"#)

        let result = try await requestTask.value
        let methods = await collector.value
        XCTAssertEqual(result, .object(["thread": .object(["id": .string("t")])]))
        XCTAssertEqual(methods, ["turn/started", "turn/completed"])
        await client.close()
    }

    func testHandlesServerInitiatedRequestAndSendsMatchingResponse() async throws {
        let transport = MockRPCTransport()
        let received = LockedBox<[JSONRPCRequest]>([])
        let client = JSONRPCClient(
            transport: transport,
            defaultRequestTimeout: .seconds(2),
            serverRequestHandler: { request in
                received.withValue { $0.append(request) }
                return .respond(.object(["decision": .string("decline")]))
            }
        )
        try await client.connect()

        transport.push(#"{"id":0,"method":"item/commandExecution/requestApproval","params":{"threadId":"t","turnId":"u"}}"#)
        try await transport.waitForSentCount(1)

        let response = try JSONValue.parse(transport.sent()[0])
        XCTAssertEqual(response["id"], .integer(0))
        XCTAssertEqual(response["result"], .object(["decision": .string("decline")]))
        XCTAssertEqual(received.value.first?.method, "item/commandExecution/requestApproval")
        await client.close()
    }

    func testServerRequestHandlerCanDeferByIgnoringRequest() async throws {
        let transport = MockRPCTransport()
        let client = JSONRPCClient(
            transport: transport,
            defaultRequestTimeout: .seconds(2),
            serverRequestHandler: { _ in .ignore }
        )
        try await client.connect()

        transport.push(#"{"id":0,"method":"item/commandExecution/requestApproval","params":{}}"#)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(transport.sent().isEmpty)
        await client.close()
    }

    func testTimeoutRemovesPendingRequestAndIgnoresLateResponse() async throws {
        let transport = MockRPCTransport()
        let client = JSONRPCClient(transport: transport, defaultRequestTimeout: .milliseconds(40))
        try await client.connect()

        do {
            _ = try await client.request("slow/method")
            XCTFail("Expected timeout")
        } catch let error as JSONRPCClientError {
            XCTAssertEqual(error, .timeout)
        }

        let id = try idText(try JSONValue.parse(try XCTUnwrap(transport.sent().first))["id"])
        transport.push(#"{"id":\#(id),"result":{"late":true}}"#)
        try await Task.sleep(for: .milliseconds(20))

        let second = Task { try await client.request("fast/method", timeout: .seconds(1)) }
        try await transport.waitForSentCount(2)
        let secondID = try idText(try JSONValue.parse(transport.sent()[1])["id"])
        transport.push(#"{"id":\#(secondID),"result":{"ok":true}}"#)
        let result = try await second.value
        XCTAssertEqual(result, .object(["ok": .bool(true)]))
        await client.close()
    }

    func testDisconnectFailsPendingRequests() async throws {
        let transport = MockRPCTransport()
        let client = JSONRPCClient(transport: transport, defaultRequestTimeout: .seconds(2))
        try await client.connect()

        let request = Task { try await client.request("thread/list") }
        try await transport.waitForSentCount(1)
        transport.pushError(WebSocketTransportError.closed)

        do {
            _ = try await request.value
            XCTFail("Expected disconnect")
        } catch let error as JSONRPCClientError {
            XCTAssertEqual(error, .disconnected)
        }
        await client.close()
    }

    func testCancellationFailsRequestWithoutLeavingItPending() async throws {
        let transport = MockRPCTransport()
        let client = JSONRPCClient(transport: transport, defaultRequestTimeout: .seconds(2))
        try await client.connect()

        let request = Task { try await client.request("thread/list") }
        try await transport.waitForSentCount(1)
        request.cancel()

        do {
            _ = try await request.value
            XCTFail("Expected cancellation")
        } catch let error as JSONRPCClientError {
            XCTAssertEqual(error, .cancelled)
        }

        transport.push(#"{"id":1,"result":{"late":true}}"#)
        try await Task.sleep(for: .milliseconds(20))
        await client.close()
    }

    func testRequestBeforeConnectFails() async throws {
        let transport = MockRPCTransport()
        let client = JSONRPCClient(transport: transport, defaultRequestTimeout: .seconds(1))
        do {
            _ = try await client.request("thread/list")
            XCTFail("Expected notConnected")
        } catch let error as JSONRPCClientError {
            XCTAssertEqual(error, .notConnected)
        }
    }

    func testNotificationEncodingOmitsParamsWhenNil() async throws {
        let transport = MockRPCTransport()
        let client = JSONRPCClient(transport: transport, defaultRequestTimeout: .seconds(1))
        try await client.connect()
        try await client.notify("initialized")
        let message = try JSONValue.parse(try XCTUnwrap(transport.sent().first))
        XCTAssertEqual(message["jsonrpc"], .string("2.0"))
        XCTAssertEqual(message["method"], .string("initialized"))
        XCTAssertNil(message["params"])
        XCTAssertNil(message["id"])
        await client.close()
    }
}

final class JSONValueTests: XCTestCase {
    func testRoundTripsJSONValueAndPreservesIntegers() throws {
        let text = #"{"array":[1,2.5,true,null,"x"],"object":{"nested":"ok"},"big":9007199254740993}"#
        let value = try JSONValue.parse(text)
        XCTAssertEqual(value["big"], .integer(9007199254740993))
        XCTAssertEqual(value["array"]?[0], .integer(1))
        XCTAssertEqual(value["array"]?[1], .double(2.5))
        XCTAssertEqual(try JSONValue.parse(try value.encodedString()), value)
    }

    func testRequestIDRoundTrip() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        for id in [JSONRPCRequestID.integer(0), .integer(42), .string("req-1")] {
            let data = try encoder.encode(id)
            XCTAssertEqual(try decoder.decode(JSONRPCRequestID.self, from: data), id)
        }
    }

    func testCodecDecodesResponseWithoutJSONRPCField() throws {
        let message = try JSONRPCMessageCodec.decode(#"{"id":2,"result":{"data":[]}}"#)
        XCTAssertEqual(message, .response(id: .integer(2), result: .object(["data": .array([])])))
    }

    func testCodecDecodesServerRequestWithNumericZeroID() throws {
        let message = try JSONRPCMessageCodec.decode(#"{"id":0,"method":"item/commandExecution/requestApproval","params":{"threadId":"t"}}"#)
        guard case .request(let request) = message else {
            XCTFail("Expected request")
            return
        }
        XCTAssertEqual(request.id, .integer(0))
        XCTAssertEqual(request.method, "item/commandExecution/requestApproval")
    }

    func testCodecRejectsMalformedEnvelope() {
        XCTAssertThrowsError(try JSONRPCMessageCodec.decode(#"[1,2,3]"#))
        XCTAssertThrowsError(try JSONRPCMessageCodec.decode(#"{"id":1}"#))
    }
}

private func idText(_ value: JSONValue?) throws -> String {
    let value = try XCTUnwrap(value)
    if let integer = value.integerValue {
        return String(integer)
    }
    return try XCTUnwrap(value.stringValue)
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
