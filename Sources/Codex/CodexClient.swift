import Foundation
import JSONRPC
import Transport

public typealias CodexTransportFactory = @Sendable (URL, String, CodexRequestTimeouts) -> any RPCTransport

public actor CodexClient {
    public static let allowedRPCMethods: Set<String> = [
        "thread/list",
        "thread/read",
        "thread/turns/list",
        "thread/items/list",
        "thread/loaded/list",
        "thread/goal/get",
        "thread/attachment/list",
        "threadSection/list",
        "model/list",
        "modelProvider/list",
        "mcpServerStatus/list",
    ]

    public static let clientInfoName = "codex-connector"
    public static let clientInfoTitle = "Codex Connector"
    public static let clientVersion = "1.0.0"

    private let configuration: CodexClientConfiguration
    private let pendingOperationStore: (any PendingOperationStore)?
    private let transportFactory: CodexTransportFactory

    public init(
        configuration: CodexClientConfiguration,
        pendingOperationStore: (any PendingOperationStore)? = nil,
        transportFactory: CodexTransportFactory? = nil
    ) {
        self.configuration = configuration
        self.pendingOperationStore = pendingOperationStore
        self.transportFactory = transportFactory ?? { url, token, timeouts in
            WebSocketTransport(
                url: url,
                bearerToken: token,
                connectTimeout: timeouts.connectDuration,
                sendTimeout: timeouts.sendDuration
            )
        }
    }

    public func testConnection() async throws -> CodexServerInfo {
        let (session, info) = try await openSession()
        await session.close()
        return info
    }

    public func listThreads(projectFilter: String? = nil) async throws -> [CodexThread] {
        try await withSession { session in
            var collected: [CodexThread] = []
            var cursor: String?
            var pageCount = 0
            let filter = projectFilter?.trimmingCharacters(in: .whitespacesAndNewlines)

            repeat {
                var params: [String: JSONValue] = [
                    "limit": .integer(100),
                    "sortKey": .string("updated_at"),
                    "sortDirection": .string("desc"),
                ]
                if let filter, !filter.isEmpty {
                    params["cwd"] = .string(filter)
                }
                if let cursor {
                    params["cursor"] = .string(cursor)
                }

                let result = try await session.rpc.request("thread/list", params: .object(params))
                let page = try decode(ThreadListResponseWire.self, from: result)
                collected.append(contentsOf: page.data)
                cursor = page.nextCursor
                pageCount += 1
                if page.data.isEmpty {
                    cursor = nil
                }
            } while cursor != nil && pageCount < 10

            return collected
        }
    }

    public func startThread(workingDirectory: String, model: String? = nil) async throws -> CodexThread {
        try await withSession { session in
            var params: [String: JSONValue] = [
                "cwd": .string(workingDirectory),
            ]
            if let model = model?.trimmingCharacters(in: .whitespacesAndNewlines), !model.isEmpty {
                params["model"] = .string(model)
            }

            let result = try await session.rpc.request("thread/start", params: .object(params))
            let response = try decode(ThreadStartResponseWire.self, from: result)
            return response.thread
        }
    }

    public func resumeThread(threadID: String) async throws -> CodexThread {
        try await withSession { session in
            try await resumeThread(rpc: session.rpc, threadID: threadID)
        }
    }

    public func readThread(threadID: String, includeTurns: Bool = true) async throws -> CodexThread {
        try await withSession { session in
            try await fetchThread(rpc: session.rpc, threadID: threadID, includeTurns: includeTurns)
        }
    }

    public func getStatus(threadID: String) async throws -> CodexExecutionStatus {
        try await withSession { session in
            let thread = try await fetchThread(rpc: session.rpc, threadID: threadID, includeTurns: true)
            return CodexExecutionStatus(thread: thread)
        }
    }

    public func getResponse(threadID: String, turnID: String? = nil) async throws -> CodexResponse {
        try await withSession { session in
            let thread = try await fetchThread(rpc: session.rpc, threadID: threadID, includeTurns: true)
            return try Self.makeResponse(from: thread, turnID: turnID)
        }
    }

    public func steerTurn(
        threadID: String,
        expectedTurnID: String,
        instructions: String
    ) async throws -> CodexAcknowledgment {
        let trimmed = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw CodexClientError.invalidParameters("Steering instructions are empty.")
        }

        return try await withSession { session in
            _ = try await resumeThread(rpc: session.rpc, threadID: threadID)
            let result = try await session.rpc.request(
                "turn/steer",
                params: .object([
                    "threadId": .string(threadID),
                    "expectedTurnId": .string(expectedTurnID),
                    "input": .array([
                        .object([
                            "type": .string("text"),
                            "text": .string(trimmed),
                        ]),
                    ]),
                ])
            )
            let response = try decode(TurnSteerResponseWire.self, from: result)
            return CodexAcknowledgment(
                threadID: threadID,
                turnID: response.turnId,
                action: .steered,
                message: "Steering instructions delivered."
            )
        }
    }

    public func interruptTurn(threadID: String, turnID: String) async throws -> CodexAcknowledgment {
        try await withSession { session in
            _ = try await resumeThread(rpc: session.rpc, threadID: threadID)
            _ = try await session.rpc.request(
                "turn/interrupt",
                params: .object([
                    "threadId": .string(threadID),
                    "turnId": .string(turnID),
                ])
            )
            return CodexAcknowledgment(
                threadID: threadID,
                turnID: turnID,
                action: .interrupted,
                message: "Interrupt requested."
            )
        }
    }

    public func executeRPC(method: String, parameters: JSONValue) async throws -> JSONValue {
        guard Self.allowedRPCMethods.contains(method) else {
            throw CodexClientError.methodNotAllowed(method)
        }
        guard parameters.objectValue != nil else {
            throw CodexClientError.invalidParameters("RPC parameters must be a JSON object.")
        }

        return try await withSession { session in
            try await session.rpc.request(method, params: parameters)
        }
    }

    public func submitPrompt(threadID: String, prompt: String) async -> TurnSubmissionResult {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let operationID = UUID().uuidString.lowercased()

        guard !trimmed.isEmpty else {
            return TurnSubmissionResult(
                operationID: operationID,
                threadID: threadID,
                state: .failed,
                message: "The prompt is empty."
            )
        }

        let opened: (CodexSession, CodexServerInfo)
        do {
            opened = try await openSession()
        } catch {
            return failedResult(operationID: operationID, threadID: threadID, error: error)
        }
        let session = opened.0

        let snapshot: CodexThread
        do {
            snapshot = try await fetchThread(rpc: session.rpc, threadID: threadID, includeTurns: true)
        } catch {
            await session.close()
            return failedResult(operationID: operationID, threadID: threadID, error: error)
        }

        if snapshot.status.isWaitingOnApproval {
            await session.close()
            return TurnSubmissionResult(
                operationID: operationID,
                threadID: threadID,
                state: .failed,
                message: CodexClientError.threadWaitingOnApproval.errorDescription ?? "Thread is waiting for approval."
            )
        }
        if snapshot.status.isWaitingOnUserInput {
            await session.close()
            return TurnSubmissionResult(
                operationID: operationID,
                threadID: threadID,
                state: .failed,
                message: CodexClientError.threadWaitingOnUserInput.errorDescription ?? "Thread is waiting for input."
            )
        }
        if snapshot.turns.contains(where: { $0.status == .inProgress }) {
            await session.close()
            return TurnSubmissionResult(
                operationID: operationID,
                threadID: threadID,
                state: .failed,
                message: CodexClientError.activeTurnExists(threadID: threadID, turnID: snapshot.turns.last?.id ?? "").errorDescription
                    ?? "A turn is already active."
            )
        }

        let receipt = PendingOperationReceipt(
            operationID: operationID,
            threadID: threadID,
            preSubmitTurnIDs: snapshot.turns.map(\.id)
        )
        await pendingOperationStore?.save(receipt)

        let resumed: CodexThread
        do {
            resumed = try await resumeThread(rpc: session.rpc, threadID: threadID)
        } catch {
            await session.close()
            await pendingOperationStore?.clear(operationID: operationID)
            return failedResult(operationID: operationID, threadID: threadID, error: error)
        }

        let replayedRequests = await session.recorder.blockingRequests()
        if resumed.status.isWaitingOnApproval
            || resumed.status.isWaitingOnUserInput
            || resumed.status.isActive
            || !replayedRequests.isEmpty
            || resumed.turns.contains(where: { $0.status == .inProgress }) {
            await session.close()
            await pendingOperationStore?.clear(operationID: operationID)
            let message: String
            if resumed.status.isWaitingOnApproval || replayedRequests.contains(where: { $0.method == "item/commandExecution/requestApproval" || $0.method == "item/fileChange/requestApproval" || $0.method == "item/permissions/requestApproval" || $0.method == "applyPatchApproval" || $0.method == "execCommandApproval" }) {
                message = CodexClientError.threadWaitingOnApproval.errorDescription ?? "Thread is waiting for approval."
            } else if resumed.status.isWaitingOnUserInput || replayedRequests.contains(where: { $0.method == "item/tool/requestUserInput" || $0.method == "mcpServer/elicitation/request" }) {
                message = CodexClientError.threadWaitingOnUserInput.errorDescription ?? "Thread is waiting for input."
            } else {
                message = CodexClientError.activeTurnExists(threadID: threadID, turnID: resumed.turns.last?.id ?? "").errorDescription
                    ?? "A turn is already active."
            }
            return TurnSubmissionResult(
                operationID: operationID,
                threadID: threadID,
                state: .failed,
                message: message
            )
        }

        do {
            let result = try await session.rpc.request(
                "turn/start",
                params: .object([
                    "threadId": .string(threadID),
                    "clientUserMessageId": .string(operationID),
                    "input": .array([
                        .object([
                            "type": .string("text"),
                            "text": .string(trimmed),
                        ]),
                    ]),
                ])
            )
            let response = try decode(TurnStartResponseWire.self, from: result)
            await session.close()

            if receipt.preSubmitTurnIDs.contains(response.turn.id) {
                return TurnSubmissionResult(
                    operationID: operationID,
                    threadID: threadID,
                    state: .ambiguous,
                    turnID: response.turn.id,
                    message: "Codex reported an existing turn instead of a new turn. Check status before retrying."
                )
            }

            await pendingOperationStore?.clear(operationID: operationID)
            return TurnSubmissionResult(
                operationID: operationID,
                threadID: threadID,
                state: .acknowledged,
                turnID: response.turn.id,
                message: "Prompt delivered."
            )
        } catch {
            await session.close()
            if let rpcError = error as? JSONRPCClientError, case .remote(let remote) = rpcError {
                await pendingOperationStore?.clear(operationID: operationID)
                return TurnSubmissionResult(
                    operationID: operationID,
                    threadID: threadID,
                    state: .rejected,
                    message: remote.errorDescription ?? "Codex rejected the request."
                )
            }
            return await reconcile(receipt)
        }
    }

    public func reconcilePendingOperation(threadID: String) async -> TurnSubmissionResult? {
        guard let store = pendingOperationStore, let receipt = await store.load(threadID: threadID) else {
            return nil
        }
        return await reconcile(receipt)
    }

    private func reconcile(_ receipt: PendingOperationReceipt) async -> TurnSubmissionResult {
        let opened: (CodexSession, CodexServerInfo)
        do {
            opened = try await openSession()
        } catch {
            return TurnSubmissionResult(
                operationID: receipt.operationID,
                threadID: receipt.threadID,
                state: .ambiguous,
                message: "Delivery is uncertain. Check status before retrying."
            )
        }
        let session = opened.0

        do {
            let thread = try await fetchThread(rpc: session.rpc, threadID: receipt.threadID, includeTurns: true)
            await session.close()

            let matchingTurn = thread.turns.first { turn in
                guard !receipt.preSubmitTurnIDs.contains(turn.id) else { return false }
                return turn.clientTurnId == receipt.operationID
                    || turn.userMessageClientIDs.contains(receipt.operationID)
            }

            if let matchingTurn {
                await pendingOperationStore?.clear(operationID: receipt.operationID)
                return TurnSubmissionResult(
                    operationID: receipt.operationID,
                    threadID: receipt.threadID,
                    state: .acknowledged,
                    turnID: matchingTurn.id,
                    message: "Prompt delivered.",
                    reconciled: true
                )
            }

            return TurnSubmissionResult(
                operationID: receipt.operationID,
                threadID: receipt.threadID,
                state: .ambiguous,
                message: "Delivery is uncertain. Check status before retrying."
            )
        } catch {
            await session.close()
            return TurnSubmissionResult(
                operationID: receipt.operationID,
                threadID: receipt.threadID,
                state: .ambiguous,
                message: "Delivery is uncertain. Check status before retrying."
            )
        }
    }

    private func failedResult(
        operationID: String,
        threadID: String,
        error: Error
    ) -> TurnSubmissionResult {
        let mapped = mapError(error)
        return TurnSubmissionResult(
            operationID: operationID,
            threadID: threadID,
            state: .failed,
            message: mapped.errorDescription ?? "The prompt was not sent."
        )
    }

    private func openSession() async throws -> (CodexSession, CodexServerInfo) {
        let transport = transportFactory(configuration.serverURL, configuration.bearerToken, configuration.timeouts)
        let recorder = ServerRequestRecorder()
        let rpc = JSONRPCClient(
            transport: transport,
            defaultRequestTimeout: configuration.timeouts.requestDuration,
            serverRequestHandler: { request in
                await recorder.record(request)
                return .ignore
            }
        )

        do {
            try await rpc.connect()
            let info = try await initialize(rpc: rpc)
            return (CodexSession(rpc: rpc, recorder: recorder), info)
        } catch {
            await rpc.close()
            throw mapError(error)
        }
    }

    private func withSession<T: Sendable>(
        _ body: (CodexSession) async throws -> T
    ) async throws -> T {
        let (session, _) = try await openSession()
        do {
            let value = try await body(session)
            await session.close()
            return value
        } catch {
            await session.close()
            throw mapError(error)
        }
    }

    private func initialize(rpc: JSONRPCClient) async throws -> CodexServerInfo {
        let params: JSONValue = .object([
            "clientInfo": .object([
                "name": .string(Self.clientInfoName),
                "title": .string(Self.clientInfoTitle),
                "version": .string(Self.clientVersion),
            ]),
            "capabilities": .object([
                "experimentalApi": .bool(false),
            ]),
        ])
        let result = try await rpc.request("initialize", params: params)
        let info = try decode(CodexServerInfo.self, from: result)
        try await rpc.notify("initialized")
        return info
    }

    private func fetchThread(
        rpc: JSONRPCClient,
        threadID: String,
        includeTurns: Bool
    ) async throws -> CodexThread {
        let result = try await rpc.request(
            "thread/read",
            params: .object([
                "threadId": .string(threadID),
                "includeTurns": .bool(includeTurns),
            ])
        )
        let response = try decode(ThreadReadResponseWire.self, from: result)
        return response.thread
    }

    private func resumeThread(rpc: JSONRPCClient, threadID: String) async throws -> CodexThread {
        let result = try await rpc.request(
            "thread/resume",
            params: .object([
                "threadId": .string(threadID),
                "excludeTurns": .bool(true),
            ])
        )
        let response = try decode(ThreadResumeResponseWire.self, from: result)
        return response.thread
    }

    private static func makeResponse(from thread: CodexThread, turnID: String?) throws -> CodexResponse {
        let selectedTurn: CodexTurn?
        if let turnID {
            guard let match = thread.turns.first(where: { $0.id == turnID }) else {
                throw CodexClientError.turnNotFound(turnID)
            }
            selectedTurn = match
        } else {
            selectedTurn = thread.turns.last
        }

        guard let turn = selectedTurn else {
            return CodexResponse(
                threadID: thread.id,
                turnID: nil,
                turnStatus: nil,
                text: "",
                isFinal: false,
                errorMessage: nil,
                updatedAt: thread.updatedAt
            )
        }

        let finalMessage = turn.finalAgentMessage
        return CodexResponse(
            threadID: thread.id,
            turnID: turn.id,
            turnStatus: turn.status,
            text: finalMessage?.text ?? "",
            isFinal: turn.status != .inProgress && finalMessage != nil,
            errorMessage: turn.error?.message,
            updatedAt: thread.updatedAt
        )
    }

    private func decode<T: Decodable>(_ type: T.Type, from value: JSONValue) throws -> T {
        do {
            let data = try JSONEncoder().encode(value)
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw CodexClientError.decoding(String(describing: error))
        }
    }

    private func mapError(_ error: Error) -> CodexClientError {
        if let error = error as? CodexClientError {
            return error
        }
        if let error = error as? JSONRPCClientError {
            switch error {
            case .notConnected, .disconnected:
                return .disconnected
            case .timeout:
                return .timeout
            case .remote(let rpcError):
                return .remote(rpcError)
            case .transport(let reason):
                return .transport(reason)
            case .protocolViolation(let reason):
                return .protocolError(reason)
            case .cancelled:
                return .cancelled
            }
        }
        if let error = error as? LocalizedError, let description = error.errorDescription {
            return .transport(description)
        }
        return .transport(error.localizedDescription)
    }
}

private final class CodexSession: Sendable {
    let rpc: JSONRPCClient
    let recorder: ServerRequestRecorder

    init(rpc: JSONRPCClient, recorder: ServerRequestRecorder) {
        self.rpc = rpc
        self.recorder = recorder
    }

    func close() async {
        await rpc.close()
    }
}

private actor ServerRequestRecorder {
    private static let blockingMethods: Set<String> = [
        "item/commandExecution/requestApproval",
        "item/fileChange/requestApproval",
        "item/permissions/requestApproval",
        "item/tool/requestUserInput",
        "mcpServer/elicitation/request",
        "applyPatchApproval",
        "execCommandApproval",
    ]

    private var requests: [JSONRPCRequest] = []

    func record(_ request: JSONRPCRequest) {
        requests.append(request)
    }

    func blockingRequests() -> [CodexPendingServerRequest] {
        requests.compactMap { request in
            guard Self.blockingMethods.contains(request.method) else { return nil }
            let threadID = request.params?["threadId"]?.stringValue
            let turnID = request.params?["turnId"]?.stringValue
            let summary = request.params?["reason"]?.stringValue
                ?? request.params?["command"]?.stringValue
                ?? request.method
            return CodexPendingServerRequest(
                method: request.method,
                threadID: threadID,
                turnID: turnID,
                summary: summary
            )
        }
    }
}

private struct ThreadListResponseWire: Decodable {
    let data: [CodexThread]
    let nextCursor: String?
}

private struct ThreadStartResponseWire: Decodable {
    let thread: CodexThread
}

private struct ThreadResumeResponseWire: Decodable {
    let thread: CodexThread
}

private struct ThreadReadResponseWire: Decodable {
    let thread: CodexThread
}

private struct TurnStartResponseWire: Decodable {
    let turn: CodexTurn
}

private struct TurnSteerResponseWire: Decodable {
    let turnId: String
}
