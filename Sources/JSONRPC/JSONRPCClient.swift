import Foundation
import Transport

public enum JSONRPCClientError: Error, Equatable, Sendable, LocalizedError {
    case notConnected
    case disconnected
    case timeout
    case remote(JSONRPCError)
    case transport(String)
    case protocolViolation(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .notConnected:
            return "Not connected to Codex."
        case .disconnected:
            return "The connection to Codex closed before a response arrived."
        case .timeout:
            return "The Codex request timed out."
        case .remote(let error):
            return error.errorDescription
        case .transport(let reason):
            return "Connection error: \(reason)"
        case .protocolViolation(let reason):
            return "Unexpected response from Codex: \(reason)"
        case .cancelled:
            return "The Codex request was cancelled."
        }
    }
}

public enum ServerRequestDisposition: Equatable, Sendable {
    case respond(JSONValue)
    case respondError(JSONRPCError)
    case ignore
}

public typealias ServerRequestHandler = @Sendable (JSONRPCRequest) async -> ServerRequestDisposition

public actor JSONRPCClient {
    public nonisolated let notifications: AsyncStream<JSONRPCNotification>

    private let transport: any RPCTransport
    private let defaultRequestTimeout: Duration
    private let serverRequestHandler: ServerRequestHandler
    private let notificationsContinuation: AsyncStream<JSONRPCNotification>.Continuation

    private var nextRequestID: Int64 = 1
    private var pending: [JSONRPCRequestID: PendingRequest] = [:]
    private var receiveTask: Task<Void, Never>?
    private var isConnected = false
    private var isClosed = false

    public init(
        transport: any RPCTransport,
        defaultRequestTimeout: Duration = .seconds(20),
        serverRequestHandler: @escaping ServerRequestHandler = { _ in
            .respondError(JSONRPCError(code: -32601, message: "Method not supported by this client."))
        }
    ) {
        self.transport = transport
        self.defaultRequestTimeout = defaultRequestTimeout
        self.serverRequestHandler = serverRequestHandler
        var continuation: AsyncStream<JSONRPCNotification>.Continuation!
        self.notifications = AsyncStream(bufferingPolicy: .bufferingNewest(128)) { streamContinuation in
            continuation = streamContinuation
        }
        self.notificationsContinuation = continuation
    }

    public func connect() async throws {
        guard !isClosed else {
            throw JSONRPCClientError.disconnected
        }
        guard !isConnected else { return }

        try await transport.connect()
        guard !isClosed else {
            await transport.disconnect()
            throw JSONRPCClientError.disconnected
        }
        isConnected = true
        receiveTask = Task { [weak self] in
            await self?.receiveLoop()
        }
    }

    public func request(_ method: String, params: JSONValue? = nil, timeout: Duration? = nil) async throws -> JSONValue {
        guard isConnected, !isClosed else {
            throw JSONRPCClientError.notConnected
        }

        let id = JSONRPCRequestID.integer(nextRequestID)
        nextRequestID += 1

        let message: String
        do {
            message = try JSONRPCMessageCodec.encodeRequest(id: id, method: method, params: params)
        } catch {
            throw JSONRPCClientError.protocolViolation("Could not encode the request.")
        }

        let waiter = Waiter<JSONValue>()
        pending[id] = PendingRequest(waiter: waiter)
        let effectiveTimeout = timeout ?? defaultRequestTimeout
        let timeoutTask = Task { [weak self] in
            try? await Task.sleep(for: effectiveTimeout)
            guard !Task.isCancelled else { return }
            await self?.resolvePending(id, with: .failure(JSONRPCClientError.timeout))
        }
        pending[id]?.timeoutTask = timeoutTask

        do {
            try await transport.send(message)
        } catch {
            timeoutTask.cancel()
            let mapped = mapTransportError(error)
            resolvePending(id, with: .failure(mapped))
            throw mapped
        }

        return try await withTaskCancellationHandler {
            try await waiter.wait()
        } onCancel: {
            timeoutTask.cancel()
            Task { [weak self] in
                await self?.resolvePending(id, with: .failure(JSONRPCClientError.cancelled))
            }
        }
    }

    public func notify(_ method: String, params: JSONValue? = nil) async throws {
        guard isConnected, !isClosed else {
            throw JSONRPCClientError.notConnected
        }
        let message = try JSONRPCMessageCodec.encodeNotification(method: method, params: params)
        do {
            try await transport.send(message)
        } catch {
            throw mapTransportError(error)
        }
    }

    public func close() async {
        await finish(with: .disconnected, disconnectTransport: true)
    }

    public func close(with error: JSONRPCClientError) async {
        await finish(with: error, disconnectTransport: true)
    }

    private func receiveLoop() async {
        do {
            while !Task.isCancelled {
                let text = try await transport.receive()
                try await handleIncoming(text)
            }
            await finish(with: .disconnected, disconnectTransport: false)
        } catch let error as JSONRPCClientError {
            await finish(with: error, disconnectTransport: true)
        } catch is CancellationError {
            await finish(with: .disconnected, disconnectTransport: false)
        } catch {
            await finish(with: .disconnected, disconnectTransport: true)
        }
    }

    private func handleIncoming(_ text: String) async throws {
        let message = try JSONRPCMessageCodec.decode(text)
        switch message {
        case .response(let id, let result):
            resolvePending(id, with: .success(result))
        case .errorResponse(let id, let error):
            guard let id else {
                throw JSONRPCClientError.protocolViolation("Error response is missing an id.")
            }
            resolvePending(id, with: .failure(JSONRPCClientError.remote(error)))
        case .notification(let notification):
            notificationsContinuation.yield(notification)
        case .request(let request):
            let disposition = await serverRequestHandler(request)
            await sendServerDisposition(disposition, for: request.id)
        }
    }

    private func sendServerDisposition(_ disposition: ServerRequestDisposition, for id: JSONRPCRequestID) async {
        guard isConnected, !isClosed else { return }
        let message: String
        do {
            switch disposition {
            case .ignore:
                return
            case .respond(let result):
                message = try JSONRPCMessageCodec.encodeSuccessResponse(id: id, result: result)
            case .respondError(let error):
                message = try JSONRPCMessageCodec.encodeErrorResponse(id: id, error: error)
            }
        } catch {
            await finish(with: .protocolViolation("Could not encode a response to the server."), disconnectTransport: true)
            return
        }
        do {
            try await transport.send(message)
        } catch {
            await finish(with: .transport(error.localizedDescription), disconnectTransport: true)
        }
    }

    private func resolvePending(_ id: JSONRPCRequestID, with result: Result<JSONValue, Error>) {
        guard let request = pending.removeValue(forKey: id) else { return }
        request.timeoutTask?.cancel()
        request.waiter.resolve(result)
    }

    private func finish(with error: JSONRPCClientError, disconnectTransport: Bool) async {
        guard !isClosed else { return }
        isClosed = true
        isConnected = false
        let task = receiveTask
        receiveTask = nil
        task?.cancel()

        let waiting = pending
        pending.removeAll()
        for request in waiting.values {
            request.timeoutTask?.cancel()
            request.waiter.resolve(.failure(error))
        }
        notificationsContinuation.finish()

        if disconnectTransport {
            await transport.disconnect()
        }
    }

    private func mapTransportError(_ error: Error) -> JSONRPCClientError {
        if let error = error as? JSONRPCClientError {
            return error
        }
        if error is CancellationError {
            return .cancelled
        }
        if let localized = error as? LocalizedError, let description = localized.errorDescription {
            return .transport(description)
        }
        return .transport(error.localizedDescription)
    }
}

private final class PendingRequest: @unchecked Sendable {
    let waiter: Waiter<JSONValue>
    var timeoutTask: Task<Void, Never>?

    init(waiter: Waiter<JSONValue>) {
        self.waiter = waiter
    }
}

private final class Waiter<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Error>?
    private var result: Result<Value, Error>?

    func wait() async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            if let result {
                lock.unlock()
                continuation.resume(with: result)
            } else {
                self.continuation = continuation
                lock.unlock()
            }
        }
    }

    func resolve(_ result: Result<Value, Error>) {
        lock.lock()
        if let continuation {
            self.continuation = nil
            lock.unlock()
            continuation.resume(with: result)
        } else if case .none = self.result {
            self.result = result
            lock.unlock()
        } else {
            lock.unlock()
        }
    }
}
