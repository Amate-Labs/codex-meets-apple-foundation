import Foundation

public enum WebSocketTransportError: Error, Equatable, Sendable, LocalizedError {
    case invalidURL
    case insecureURL
    case invalidToken
    case authenticationFailed(statusCode: Int)
    case handshakeFailed(statusCode: Int?)
    case connectionFailed(String)
    case connectionTimedOut
    case sendTimedOut
    case closed
    case invalidMessage

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "The server address must be a WebSocket URL."
        case .insecureURL:
            return "Use wss:// for remote servers. Plain ws:// is limited to localhost."
        case .invalidToken:
            return "The server credential is missing."
        case .authenticationFailed:
            return "The server rejected the credential."
        case .handshakeFailed(let statusCode):
            if let statusCode {
                return "The WebSocket handshake failed with HTTP \(statusCode)."
            }
            return "The WebSocket handshake failed."
        case .connectionFailed(let reason):
            return "Could not connect to Codex: \(reason)"
        case .connectionTimedOut:
            return "The connection to Codex timed out."
        case .sendTimedOut:
            return "Sending the request to Codex timed out."
        case .closed:
            return "The connection to Codex is closed."
        case .invalidMessage:
            return "Codex sent a message that is not valid UTF-8 text."
        }
    }
}

public protocol RPCTransport: Sendable {
    func connect() async throws
    func send(_ text: String) async throws
    func receive() async throws -> String
    func disconnect() async
}

public enum TransportSecurity {
    public static func validatedWebSocketURL(_ url: URL) throws -> URL {
        guard
            let scheme = url.scheme?.lowercased(),
            scheme == "ws" || scheme == "wss",
            let host = url.host,
            !host.isEmpty
        else {
            throw WebSocketTransportError.invalidURL
        }

        if scheme == "ws", !isLoopback(host) {
            throw WebSocketTransportError.insecureURL
        }

        return url
    }

    private static func isLoopback(_ host: String) -> Bool {
        let normalized = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        return normalized == "localhost" || normalized == "127.0.0.1" || normalized == "::1"
    }
}

public final class WebSocketTransport: NSObject, RPCTransport, @unchecked Sendable {
    private struct State {
        var session: URLSession?
        var task: URLSessionWebSocketTask?
        var openWaiter: Waiter<Void>?
        var connected = false
        var isClosed = false
    }

    private let url: URL
    private let bearerToken: String
    private let connectTimeout: Duration
    private let sendTimeout: Duration

    private let lock = NSLock()
    private var state = State()

    public init(
        url: URL,
        bearerToken: String,
        connectTimeout: Duration = .seconds(10),
        sendTimeout: Duration = .seconds(10)
    ) {
        self.url = url
        self.bearerToken = bearerToken
        self.connectTimeout = connectTimeout
        self.sendTimeout = sendTimeout
        super.init()
    }

    deinit {
        let resources = withState { state in
            let current = (state.task, state.session)
            state.task = nil
            state.session = nil
            return current
        }
        resources.0?.cancel(with: .goingAway, reason: nil)
        resources.1?.invalidateAndCancel()
    }

    public static func makeRequest(url: URL, bearerToken: String) throws -> URLRequest {
        let validatedURL = try TransportSecurity.validatedWebSocketURL(url)
        let trimmedToken = bearerToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedToken.isEmpty else {
            throw WebSocketTransportError.invalidToken
        }

        var request = URLRequest(url: validatedURL)
        request.setValue("Bearer \(trimmedToken)", forHTTPHeaderField: "Authorization")
        return request
    }

    public func connect() async throws {
        let request = try Self.makeRequest(url: url, bearerToken: bearerToken)

        let configuration = URLSessionConfiguration.ephemeral
        configuration.waitsForConnectivity = false
        configuration.timeoutIntervalForRequest = seconds(from: connectTimeout)
        configuration.timeoutIntervalForResource = seconds(from: sendTimeout) + seconds(from: connectTimeout) + 5

        let queue = OperationQueue()
        queue.name = "CodexConnector.WebSocketTransport"
        queue.maxConcurrentOperationCount = 1

        let newSession = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
        let newTask = newSession.webSocketTask(with: request)

        let waiter = Waiter<Void>()
        let isAlreadyClosed = withState { state -> Bool in
            if state.isClosed { return true }
            state.session = newSession
            state.task = newTask
            state.openWaiter = waiter
            state.connected = false
            return false
        }
        guard !isAlreadyClosed else {
            newSession.invalidateAndCancel()
            throw WebSocketTransportError.closed
        }

        newTask.resume()

        let timeout = connectTimeout
        let timeoutTask = Task { [weak self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            self?.failConnect(with: WebSocketTransportError.connectionTimedOut)
        }

        do {
            try await withTaskCancellationHandler {
                try await waiter.wait()
            } onCancel: {
                timeoutTask.cancel()
                self.failConnect(with: CancellationError())
            }
            timeoutTask.cancel()
            withState { state in
                state.connected = true
            }
        } catch {
            timeoutTask.cancel()
            withState { state in
                state.connected = false
                state.openWaiter = nil
            }
            disconnectResources()
            throw error
        }
    }

    public func send(_ text: String) async throws {
        let currentTask = try activeTask()
        let timeout = sendTimeout

        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                try await currentTask.send(.string(text))
            }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw WebSocketTransportError.sendTimedOut
            }

            do {
                _ = try await group.next()
                group.cancelAll()
            } catch {
                group.cancelAll()
                throw mapError(error)
            }
        }
    }

    public func receive() async throws -> String {
        let currentTask = try activeTask()
        do {
            let message = try await currentTask.receive()
            switch message {
            case .string(let text):
                return text
            case .data(let data):
                guard let text = String(data: data, encoding: .utf8) else {
                    throw WebSocketTransportError.invalidMessage
                }
                return text
            @unknown default:
                throw WebSocketTransportError.invalidMessage
            }
        } catch {
            throw mapError(error)
        }
    }

    public func disconnect() async {
        let waiter = withState { state -> Waiter<Void>? in
            state.isClosed = true
            state.connected = false
            let currentWaiter = state.openWaiter
            state.openWaiter = nil
            return currentWaiter
        }

        waiter?.resolve(.failure(CancellationError()))
        disconnectResources()
    }

    private func activeTask() throws -> URLSessionWebSocketTask {
        try withState { state in
            guard !state.isClosed, state.connected, let task = state.task else {
                throw WebSocketTransportError.closed
            }
            return task
        }
    }

    private func disconnectResources() {
        let resources = withState { state -> (URLSessionWebSocketTask?, URLSession?) in
            let current = (state.task, state.session)
            state.task = nil
            state.session = nil
            return current
        }
        resources.0?.cancel(with: .normalClosure, reason: nil)
        resources.1?.invalidateAndCancel()
    }

    private func failConnect(with error: Error) {
        let waiter = withState { state -> Waiter<Void>? in
            let currentWaiter = state.openWaiter
            state.openWaiter = nil
            state.connected = false
            return currentWaiter
        }
        waiter?.resolve(.failure(error))
        disconnectResources()
    }

    private func mapError(_ error: Error) -> Error {
        if let transportError = error as? WebSocketTransportError {
            return transportError
        }
        if error is CancellationError {
            return CancellationError()
        }
        return WebSocketTransportError.connectionFailed(error.localizedDescription)
    }

    private func seconds(from duration: Duration) -> TimeInterval {
        let components = duration.components
        return TimeInterval(components.seconds) + TimeInterval(components.attoseconds) / 1e18
    }

    private func withState<T>(_ body: (inout State) throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body(&state)
    }
}

extension WebSocketTransport: URLSessionWebSocketDelegate {
    public func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didOpenWithProtocol protocol: String?
    ) {
        let waiter = withState { state -> Waiter<Void>? in
            let currentWaiter = state.openWaiter
            state.openWaiter = nil
            return currentWaiter
        }
        waiter?.resolve(.success(()))
    }

    public func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didCloseWith closeCode: URLSessionWebSocketTask.CloseCode,
        reason: Data?
    ) {
        let waiter = withState { state -> Waiter<Void>? in
            state.connected = false
            let currentWaiter = state.openWaiter
            state.openWaiter = nil
            return currentWaiter
        }
        waiter?.resolve(.failure(WebSocketTransportError.closed))
    }

    public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        let waiter = withState { state -> Waiter<Void>? in
            state.connected = false
            let currentWaiter = state.openWaiter
            state.openWaiter = nil
            return currentWaiter
        }
        guard let waiter else { return }

        if let error {
            if let httpResponse = task.response as? HTTPURLResponse,
               httpResponse.statusCode == 401 || httpResponse.statusCode == 403 {
                waiter.resolve(.failure(WebSocketTransportError.authenticationFailed(statusCode: httpResponse.statusCode)))
            } else if let httpResponse = task.response as? HTTPURLResponse,
                      !(200...299).contains(httpResponse.statusCode) {
                waiter.resolve(.failure(WebSocketTransportError.handshakeFailed(statusCode: httpResponse.statusCode)))
            } else {
                waiter.resolve(.failure(WebSocketTransportError.connectionFailed(error.localizedDescription)))
            }
        } else {
            waiter.resolve(.failure(WebSocketTransportError.handshakeFailed(statusCode: nil)))
        }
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
