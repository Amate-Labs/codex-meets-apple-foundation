import Foundation
import JSONRPC
import Transport

public struct CodexRequestTimeouts: Codable, Equatable, Sendable {
    public let connectSeconds: Double
    public let requestSeconds: Double
    public let sendSeconds: Double

    public init(connectSeconds: Double = 8, sendSeconds: Double = 8, requestSeconds: Double = 15) {
        self.connectSeconds = connectSeconds
        self.sendSeconds = sendSeconds
        self.requestSeconds = requestSeconds
    }

    public var connectDuration: Duration {
        .milliseconds(Int64(max(0.05, connectSeconds) * 1000))
    }

    public var sendDuration: Duration {
        .milliseconds(Int64(max(0.05, sendSeconds) * 1000))
    }

    public var requestDuration: Duration {
        .milliseconds(Int64(max(0.05, requestSeconds) * 1000))
    }
}

public struct CodexClientConfiguration: Sendable, Equatable {
    public let serverURL: URL
    public let bearerToken: String
    public let timeouts: CodexRequestTimeouts

    public init(
        serverURL: URL,
        bearerToken: String,
        timeouts: CodexRequestTimeouts = CodexRequestTimeouts()
    ) throws {
        _ = try TransportSecurity.validatedWebSocketURL(serverURL)
        let trimmedToken = bearerToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedToken.isEmpty else {
            throw WebSocketTransportError.invalidToken
        }
        self.serverURL = serverURL
        self.bearerToken = trimmedToken
        self.timeouts = timeouts
    }
}

public struct PendingOperationReceipt: Codable, Equatable, Sendable {
    public let operationID: String
    public let threadID: String
    public let preSubmitTurnIDs: [String]
    public let createdAt: Date

    public init(operationID: String, threadID: String, preSubmitTurnIDs: [String], createdAt: Date = Date()) {
        self.operationID = operationID
        self.threadID = threadID
        self.preSubmitTurnIDs = preSubmitTurnIDs
        self.createdAt = createdAt
    }
}

public protocol PendingOperationStore: Sendable {
    func save(_ receipt: PendingOperationReceipt) async
    func load(threadID: String) async -> PendingOperationReceipt?
    func clear(operationID: String) async
}

public actor InMemoryPendingOperationStore: PendingOperationStore {
    private var receiptsByThread: [String: PendingOperationReceipt] = [:]

    public init() {}

    public func save(_ receipt: PendingOperationReceipt) {
        receiptsByThread[receipt.threadID] = receipt
    }

    public func load(threadID: String) -> PendingOperationReceipt? {
        receiptsByThread[threadID]
    }

    public func clear(operationID: String) {
        receiptsByThread = receiptsByThread.filter { $0.value.operationID != operationID }
    }
}

public actor UserDefaultsPendingOperationStore: PendingOperationStore {
    private let defaults: UserDefaults
    private let storageKey: String

    public init(suiteName: String? = nil, storageKey: String = "codexConnector.pendingOperations") {
        if let suiteName, let defaults = UserDefaults(suiteName: suiteName) {
            self.defaults = defaults
        } else {
            self.defaults = .standard
        }
        self.storageKey = storageKey
    }

    public func save(_ receipt: PendingOperationReceipt) {
        var receipts = loadAll()
        receipts[receipt.threadID] = receipt
        if let data = try? JSONEncoder().encode(receipts) {
            defaults.set(data, forKey: storageKey)
        }
    }

    public func load(threadID: String) -> PendingOperationReceipt? {
        loadAll()[threadID]
    }

    public func clear(operationID: String) {
        let receipts = loadAll().filter { $0.value.operationID != operationID }
        if let data = try? JSONEncoder().encode(receipts) {
            defaults.set(data, forKey: storageKey)
        }
    }

    private func loadAll() -> [String: PendingOperationReceipt] {
        guard let data = defaults.data(forKey: storageKey) else { return [:] }
        return (try? JSONDecoder().decode([String: PendingOperationReceipt].self, from: data)) ?? [:]
    }
}

public enum CodexClientError: Error, Equatable, Sendable, LocalizedError {
    case notConfigured
    case remote(JSONRPCError)
    case transport(String)
    case timeout
    case disconnected
    case cancelled
    case protocolError(String)
    case decoding(String)
    case threadNotFound(String)
    case turnNotFound(String)
    case threadWaitingOnApproval
    case threadWaitingOnUserInput
    case activeTurnExists(threadID: String, turnID: String)
    case methodNotAllowed(String)
    case invalidParameters(String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Configure the Codex server in the Codex Connector app first."
        case .remote(let error):
            return error.errorDescription
        case .transport(let reason):
            return reason.isEmpty ? "Could not reach Codex." : reason
        case .timeout:
            return "The Codex request timed out."
        case .disconnected:
            return "The connection to Codex closed before the request finished."
        case .cancelled:
            return "The Codex request was cancelled."
        case .protocolError(let reason):
            return "Codex returned an unexpected response: \(reason)"
        case .decoding:
            return "Codex returned a response in an unexpected format."
        case .threadNotFound:
            return "That Codex thread was not found on the configured server."
        case .turnNotFound:
            return "That Codex turn was not found in the thread."
        case .threadWaitingOnApproval:
            return "This thread is waiting for approval in Codex. Open Codex to review it."
        case .threadWaitingOnUserInput:
            return "This thread is waiting for input in Codex. Open Codex to answer it."
        case .activeTurnExists:
            return "A turn is already active. Steer it or wait before sending another prompt."
        case .methodNotAllowed(let method):
            return "The RPC method \(method) is not on the allowlist."
        case .invalidParameters(let reason):
            return reason
        }
    }
}
