import AppIntents
import Foundation
import Codex

public struct CodexTurnSubmissionQuery: EntityQuery {
    public init() {}

    public func entities(for identifiers: [String]) async throws -> [CodexTurnSubmissionEntity] {
        []
    }

    public func suggestedEntities() async throws -> [CodexTurnSubmissionEntity] {
        []
    }
}

public struct CodexStatusQuery: EntityQuery {
    public init() {}

    public func entities(for identifiers: [String]) async throws -> [CodexStatusEntity] {
        []
    }

    public func suggestedEntities() async throws -> [CodexStatusEntity] {
        []
    }
}

public struct CodexTurnSubmissionEntity: AppEntity, Sendable {
    public static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Codex Turn Submission")
    }

    public static var defaultQuery: CodexTurnSubmissionQuery {
        CodexTurnSubmissionQuery()
    }

    public let id: String
    @Property(identifier: "threadID", title: "Thread ID")
    public var threadID: String
    @Property(identifier: "turnID", title: "Turn ID")
    public var turnID: String
    @Property(identifier: "deliveryStatus", title: "Delivery Status")
    public var deliveryStatus: String
    @Property(identifier: "message", title: "Message")
    public var message: String
    @Property(identifier: "reconciled", title: "Reconciled")
    public var reconciled: Bool

    public init(result: TurnSubmissionResult) {
        self.id = result.operationID
        self._threadID = Property(identifier: "threadID", title: "Thread ID")
        self._turnID = Property(identifier: "turnID", title: "Turn ID")
        self._deliveryStatus = Property(identifier: "deliveryStatus", title: "Delivery Status")
        self._message = Property(identifier: "message", title: "Message")
        self._reconciled = Property(identifier: "reconciled", title: "Reconciled")
        self._threadID.wrappedValue = result.threadID
        self._turnID.wrappedValue = result.turnID ?? ""
        self._deliveryStatus.wrappedValue = result.state.rawValue
        self._message.wrappedValue = result.message
        self._reconciled.wrappedValue = result.reconciled
    }

    public var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(deliveryStatus)",
            subtitle: "\(message)"
        )
    }
}

public struct CodexStatusEntity: AppEntity, Sendable {
    public static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Codex Status")
    }

    public static var defaultQuery: CodexStatusQuery {
        CodexStatusQuery()
    }

    public let id: String
    @Property(identifier: "threadID", title: "Thread ID")
    public var threadID: String
    @Property(identifier: "threadName", title: "Thread Name")
    public var threadName: String
    @Property(identifier: "state", title: "State")
    public var state: String
    @Property(identifier: "activeTurnID", title: "Active Turn ID")
    public var activeTurnID: String
    @Property(identifier: "latestTurnID", title: "Latest Turn ID")
    public var latestTurnID: String
    @Property(identifier: "latestTurnStatus", title: "Latest Turn Status")
    public var latestTurnStatus: String
    @Property(identifier: "waitingOnApproval", title: "Waiting On Approval")
    public var waitingOnApproval: Bool
    @Property(identifier: "waitingOnUserInput", title: "Waiting On User Input")
    public var waitingOnUserInput: Bool
    @Property(identifier: "errorMessage", title: "Error Message")
    public var errorMessage: String
    @Property(identifier: "pendingOperationState", title: "Pending Operation State")
    public var pendingOperationState: String
    @Property(identifier: "pendingOperationTurnID", title: "Pending Operation Turn ID")
    public var pendingOperationTurnID: String
    @Property(identifier: "pendingOperationMessage", title: "Pending Operation Message")
    public var pendingOperationMessage: String

    public init(status: CodexExecutionStatus, reconciliation: TurnSubmissionResult? = nil) {
        self.id = "\(status.threadID):\(status.activeTurnID ?? status.latestTurnID ?? "none"):\(status.state.rawValue):\(status.updatedAt ?? 0)"
        self._threadID = Property(identifier: "threadID", title: "Thread ID")
        self._threadName = Property(identifier: "threadName", title: "Thread Name")
        self._state = Property(identifier: "state", title: "State")
        self._activeTurnID = Property(identifier: "activeTurnID", title: "Active Turn ID")
        self._latestTurnID = Property(identifier: "latestTurnID", title: "Latest Turn ID")
        self._latestTurnStatus = Property(identifier: "latestTurnStatus", title: "Latest Turn Status")
        self._waitingOnApproval = Property(identifier: "waitingOnApproval", title: "Waiting On Approval")
        self._waitingOnUserInput = Property(identifier: "waitingOnUserInput", title: "Waiting On User Input")
        self._errorMessage = Property(identifier: "errorMessage", title: "Error Message")
        self._pendingOperationState = Property(identifier: "pendingOperationState", title: "Pending Operation State")
        self._pendingOperationTurnID = Property(identifier: "pendingOperationTurnID", title: "Pending Operation Turn ID")
        self._pendingOperationMessage = Property(identifier: "pendingOperationMessage", title: "Pending Operation Message")
        self._threadID.wrappedValue = status.threadID
        self._threadName.wrappedValue = status.threadName ?? status.threadID
        self._state.wrappedValue = status.state.rawValue
        self._activeTurnID.wrappedValue = status.activeTurnID ?? ""
        self._latestTurnID.wrappedValue = status.latestTurnID ?? ""
        self._latestTurnStatus.wrappedValue = status.latestTurnStatus?.rawValue ?? ""
        self._waitingOnApproval.wrappedValue = status.waitingOnApproval
        self._waitingOnUserInput.wrappedValue = status.waitingOnUserInput
        self._errorMessage.wrappedValue = status.errorMessage ?? ""
        self._pendingOperationState.wrappedValue = reconciliation?.state.rawValue ?? ""
        self._pendingOperationTurnID.wrappedValue = reconciliation?.turnID ?? ""
        self._pendingOperationMessage.wrappedValue = reconciliation?.message ?? ""
    }

    public var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(state)",
            subtitle: "\(threadName)"
        )
    }
}
