import Foundation

public struct CodexServerInfo: Codable, Equatable, Sendable {
    public let userAgent: String
    public let codexHome: String
    public let platformFamily: String
    public let platformOs: String

    public init(userAgent: String, codexHome: String, platformFamily: String, platformOs: String) {
        self.userAgent = userAgent
        self.codexHome = codexHome
        self.platformFamily = platformFamily
        self.platformOs = platformOs
    }
}

public enum CodexActiveFlag: Hashable, Sendable {
    case waitingOnApproval
    case waitingOnUserInput
    case other(String)

    public init(rawValue: String) {
        switch rawValue {
        case "waitingOnApproval":
            self = .waitingOnApproval
        case "waitingOnUserInput":
            self = .waitingOnUserInput
        default:
            self = .other(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .waitingOnApproval:
            return "waitingOnApproval"
        case .waitingOnUserInput:
            return "waitingOnUserInput"
        case .other(let value):
            return value
        }
    }
}

extension CodexActiveFlag: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(rawValue: try container.decode(String.self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public enum CodexThreadRuntimeStatus: Equatable, Sendable {
    case notLoaded
    case idle
    case systemError
    case active(activeFlags: [CodexActiveFlag])
    case other(String)

    public var activeFlags: [CodexActiveFlag] {
        guard case .active(let flags) = self else { return [] }
        return flags
    }

    public var isWaitingOnApproval: Bool {
        activeFlags.contains(.waitingOnApproval)
    }

    public var isWaitingOnUserInput: Bool {
        activeFlags.contains(.waitingOnUserInput)
    }

    public var isActive: Bool {
        if case .active = self { return true }
        return false
    }
}

extension CodexThreadRuntimeStatus: Codable {
    private enum CodingKeys: String, CodingKey {
        case type
        case activeFlags
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "notLoaded":
            self = .notLoaded
        case "idle":
            self = .idle
        case "systemError":
            self = .systemError
        case "active":
            let flags = try container.decodeIfPresent([CodexActiveFlag].self, forKey: .activeFlags) ?? []
            self = .active(activeFlags: flags)
        default:
            self = .other(type)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .notLoaded:
            try container.encode("notLoaded", forKey: .type)
        case .idle:
            try container.encode("idle", forKey: .type)
        case .systemError:
            try container.encode("systemError", forKey: .type)
        case .active(let activeFlags):
            try container.encode("active", forKey: .type)
            try container.encode(activeFlags, forKey: .activeFlags)
        case .other(let type):
            try container.encode(type, forKey: .type)
        }
    }
}

public enum CodexTurnStatus: Equatable, Hashable, Sendable {
    case completed
    case interrupted
    case failed
    case inProgress
    case other(String)

    public init(rawValue: String) {
        switch rawValue {
        case "completed":
            self = .completed
        case "interrupted":
            self = .interrupted
        case "failed":
            self = .failed
        case "inProgress":
            self = .inProgress
        default:
            self = .other(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .completed:
            return "completed"
        case .interrupted:
            return "interrupted"
        case .failed:
            return "failed"
        case .inProgress:
            return "inProgress"
        case .other(let value):
            return value
        }
    }
}

extension CodexTurnStatus: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(rawValue: try container.decode(String.self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct CodexItemType: Codable, Equatable, Hashable, Sendable {
    public let rawValue: String

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        rawValue = try container.decode(String.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static let userMessage = CodexItemType("userMessage")
    public static let agentMessage = CodexItemType("agentMessage")
    public static let commandExecution = CodexItemType("commandExecution")
    public static let fileChange = CodexItemType("fileChange")
    public static let reasoning = CodexItemType("reasoning")
}

public struct CodexContentPart: Codable, Equatable, Sendable {
    public let type: String
    public let text: String?

    public init(type: String, text: String?) {
        self.type = type
        self.text = text
    }
}

public struct CodexItem: Codable, Equatable, Sendable {
    public let id: String
    public let type: CodexItemType
    public let text: String?
    public let clientId: String?
    public let content: [CodexContentPart]?
    public let status: String?
    public let command: String?
    public let phase: String?

    public init(
        id: String,
        type: CodexItemType,
        text: String? = nil,
        clientId: String? = nil,
        content: [CodexContentPart]? = nil,
        status: String? = nil,
        command: String? = nil,
        phase: String? = nil
    ) {
        self.id = id
        self.type = type
        self.text = text
        self.clientId = clientId
        self.content = content
        self.status = status
        self.command = command
        self.phase = phase
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case type
        case text
        case clientId
        case content
        case status
        case command
        case phase
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        type = try container.decode(CodexItemType.self, forKey: .type)
        text = try container.decodeIfPresent(String.self, forKey: .text)
        clientId = try container.decodeIfPresent(String.self, forKey: .clientId)
        content = try container.decodeIfPresent([CodexContentPart].self, forKey: .content)
        status = try container.decodeIfPresent(String.self, forKey: .status)
        command = try container.decodeIfPresent(String.self, forKey: .command)
        phase = try container.decodeIfPresent(String.self, forKey: .phase)
    }

    public var userMessageText: String? {
        guard type == .userMessage else { return nil }
        let parts = (content ?? []).compactMap(\.text)
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    public var isAgentMessage: Bool {
        type == .agentMessage
    }

    public var isFinalAnswer: Bool {
        type == .agentMessage && phase == "final_answer"
    }
}

public struct CodexTurnError: Codable, Equatable, Sendable {
    public let message: String
    public let additionalDetails: String?

    public init(message: String, additionalDetails: String? = nil) {
        self.message = message
        self.additionalDetails = additionalDetails
    }
}

public struct CodexTurn: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let clientTurnId: String?
    public let status: CodexTurnStatus
    public let items: [CodexItem]
    public let error: CodexTurnError?
    public let startedAt: Int64?
    public let completedAt: Int64?

    public init(
        id: String,
        clientTurnId: String? = nil,
        status: CodexTurnStatus,
        items: [CodexItem] = [],
        error: CodexTurnError? = nil,
        startedAt: Int64? = nil,
        completedAt: Int64? = nil
    ) {
        self.id = id
        self.clientTurnId = clientTurnId
        self.status = status
        self.items = items
        self.error = error
        self.startedAt = startedAt
        self.completedAt = completedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case clientTurnId
        case status
        case items
        case error
        case startedAt
        case completedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        clientTurnId = try container.decodeIfPresent(String.self, forKey: .clientTurnId)
        status = try container.decode(CodexTurnStatus.self, forKey: .status)
        items = try container.decodeIfPresent([CodexItem].self, forKey: .items) ?? []
        error = try container.decodeIfPresent(CodexTurnError.self, forKey: .error)
        startedAt = try container.decodeIfPresent(Int64.self, forKey: .startedAt)
        completedAt = try container.decodeIfPresent(Int64.self, forKey: .completedAt)
    }

    public var agentMessages: [CodexItem] {
        items.filter(\.isAgentMessage)
    }

    public var finalAgentMessage: CodexItem? {
        items.last(where: \.isFinalAnswer) ?? items.last(where: \.isAgentMessage)
    }

    public var userMessageClientIDs: [String] {
        items.compactMap { item in
            guard item.type == .userMessage else { return nil }
            return item.clientId
        }
    }
}

public struct CodexThread: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let name: String?
    public let preview: String
    public let cwd: String
    public let createdAt: Int64
    public let updatedAt: Int64
    public let status: CodexThreadRuntimeStatus
    public let turns: [CodexTurn]
    public let model: String?

    public init(
        id: String,
        name: String? = nil,
        preview: String = "",
        cwd: String,
        createdAt: Int64 = 0,
        updatedAt: Int64 = 0,
        status: CodexThreadRuntimeStatus = .idle,
        turns: [CodexTurn] = [],
        model: String? = nil
    ) {
        self.id = id
        self.name = name
        self.preview = preview
        self.cwd = cwd
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.status = status
        self.turns = turns
        self.model = model
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case preview
        case cwd
        case createdAt
        case updatedAt
        case status
        case turns
        case model
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        preview = try container.decodeIfPresent(String.self, forKey: .preview) ?? ""
        cwd = try container.decode(String.self, forKey: .cwd)
        createdAt = try container.decodeIfPresent(Int64.self, forKey: .createdAt) ?? 0
        updatedAt = try container.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? createdAt
        status = try container.decode(CodexThreadRuntimeStatus.self, forKey: .status)
        turns = try container.decodeIfPresent([CodexTurn].self, forKey: .turns) ?? []
        model = try container.decodeIfPresent(String.self, forKey: .model)
    }

    public var displayName: String {
        if let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return name
        }
        let trimmedPreview = preview.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedPreview.isEmpty {
            return String(trimmedPreview.prefix(60))
        }
        let directoryName = URL(fileURLWithPath: cwd).lastPathComponent
        return directoryName.isEmpty ? id : directoryName
    }
}

public enum CodexExecutionState: String, Codable, Equatable, Sendable {
    case idle
    case active
    case waitingOnApproval
    case waitingOnUserInput
    case systemError
}

public struct CodexExecutionStatus: Codable, Equatable, Sendable {
    public let threadID: String
    public let threadName: String?
    public let workingDirectory: String
    public let state: CodexExecutionState
    public let runtimeStatus: CodexThreadRuntimeStatus
    public let activeTurnID: String?
    public let latestTurnID: String?
    public let latestTurnStatus: CodexTurnStatus?
    public let waitingOnApproval: Bool
    public let waitingOnUserInput: Bool
    public let errorMessage: String?
    public let updatedAt: Int64?

    public init(thread: CodexThread) {
        threadID = thread.id
        threadName = thread.name
        workingDirectory = thread.cwd
        runtimeStatus = thread.status
        let activeTurn = thread.turns.last(where: { $0.status == .inProgress })
        let latestTurn = thread.turns.last
        activeTurnID = activeTurn?.id
        latestTurnID = latestTurn?.id
        latestTurnStatus = latestTurn?.status
        waitingOnApproval = thread.status.isWaitingOnApproval
        waitingOnUserInput = thread.status.isWaitingOnUserInput
        errorMessage = activeTurn?.error?.message ?? latestTurn?.error?.message
        updatedAt = thread.updatedAt

        if waitingOnApproval {
            state = .waitingOnApproval
        } else if waitingOnUserInput {
            state = .waitingOnUserInput
        } else if activeTurn != nil || thread.status.isActive {
            state = .active
        } else if thread.status == .systemError {
            state = .systemError
        } else {
            state = .idle
        }
    }
}

public struct CodexResponse: Codable, Equatable, Sendable {
    public let threadID: String
    public let turnID: String?
    public let turnStatus: CodexTurnStatus?
    public let text: String
    public let isFinal: Bool
    public let errorMessage: String?
    public let updatedAt: Int64?

    public init(
        threadID: String,
        turnID: String?,
        turnStatus: CodexTurnStatus?,
        text: String,
        isFinal: Bool,
        errorMessage: String?,
        updatedAt: Int64?
    ) {
        self.threadID = threadID
        self.turnID = turnID
        self.turnStatus = turnStatus
        self.text = text
        self.isFinal = isFinal
        self.errorMessage = errorMessage
        self.updatedAt = updatedAt
    }
}

public enum TurnDeliveryState: String, Codable, Equatable, Sendable {
    case acknowledged
    case ambiguous
    case rejected
    case failed
}

public struct TurnSubmissionResult: Codable, Equatable, Sendable {
    public let operationID: String
    public let threadID: String
    public let state: TurnDeliveryState
    public let turnID: String?
    public let message: String
    public let reconciled: Bool

    public init(
        operationID: String,
        threadID: String,
        state: TurnDeliveryState,
        turnID: String? = nil,
        message: String,
        reconciled: Bool = false
    ) {
        self.operationID = operationID
        self.threadID = threadID
        self.state = state
        self.turnID = turnID
        self.message = message
        self.reconciled = reconciled
    }
}

public enum CodexAcknowledgmentAction: String, Codable, Equatable, Sendable {
    case steered
    case interrupted
}

public struct CodexAcknowledgment: Codable, Equatable, Sendable {
    public let threadID: String
    public let turnID: String
    public let action: CodexAcknowledgmentAction
    public let message: String

    public init(threadID: String, turnID: String, action: CodexAcknowledgmentAction, message: String) {
        self.threadID = threadID
        self.turnID = turnID
        self.action = action
        self.message = message
    }
}

public struct CodexPendingServerRequest: Codable, Equatable, Sendable {
    public let method: String
    public let threadID: String?
    public let turnID: String?
    public let summary: String

    public init(method: String, threadID: String?, turnID: String?, summary: String) {
        self.method = method
        self.threadID = threadID
        self.turnID = turnID
        self.summary = summary
    }
}
