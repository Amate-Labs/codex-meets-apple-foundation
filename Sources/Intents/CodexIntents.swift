import AppIntents
import Foundation
import Codex
import JSONRPC

public struct ListCodexThreadsIntent: AppIntent {
    public static var title: LocalizedStringResource { "List Codex Threads" }
    public static var description: IntentDescription? {
        IntentDescription("List threads from the configured Codex App Server.")
    }
    public static var supportedModes: IntentModes { .background }
    public static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }

    @Parameter(title: "Project Filter")
    public var projectFilter: String?

    public init() {}

    public func perform() async throws -> some IntentResult & ReturnsValue<[CodexThreadEntity]> & ProvidesDialog {
        let resolved = try ConnectorRuntime.shared.resolve()
        let threads = try await resolved.client.listThreads(projectFilter: projectFilter)
        let entities = threads.map { CodexThreadEntity(thread: $0, serverURL: resolved.serverURL) }
        let dialogText = entities.isEmpty ? "No Codex threads found." : "\(entities.count) Codex threads found."
        return .result(value: entities, dialog: IntentSupport.dialog(dialogText))
    }
}

public struct StartCodexThreadIntent: AppIntent {
    public static var title: LocalizedStringResource { "Start Codex Thread" }
    public static var description: IntentDescription? {
        IntentDescription("Start a new thread in a working directory on the configured Codex App Server.")
    }
    public static var supportedModes: IntentModes { .background }
    public static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }

    @Parameter(title: "Working Directory")
    public var workingDirectory: String

    @Parameter(title: "Model")
    public var model: String?

    public init() {}

    public func perform() async throws -> some IntentResult & ReturnsValue<CodexThreadEntity> & ProvidesDialog {
        let resolved = try ConnectorRuntime.shared.resolve()
        let thread = try await resolved.client.startThread(
            workingDirectory: workingDirectory,
            model: model
        )
        let entity = CodexThreadEntity(thread: thread, serverURL: resolved.serverURL)
        return .result(
            value: entity,
            dialog: IntentSupport.dialog("Started Codex thread \(thread.displayName).")
        )
    }
}

public struct SendCodexPromptIntent: AppIntent {
    public static var title: LocalizedStringResource { "Send Codex Prompt" }
    public static var description: IntentDescription? {
        IntentDescription("Submit a compiled prompt to a Codex thread and return the turn ID and delivery status.")
    }
    public static var supportedModes: IntentModes { .background }
    public static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }

    @Parameter(title: "Thread")
    public var thread: CodexThreadEntity

    @Parameter(title: "Prompt")
    public var prompt: String

    public init() {}

    public func perform() async throws -> some IntentResult & ReturnsValue<CodexTurnSubmissionEntity> & ProvidesDialog {
        let (resolved, threadID) = try IntentSupport.resolveThread(thread)
        let result = await resolved.client.submitPrompt(threadID: threadID, prompt: prompt)
        let entity = CodexTurnSubmissionEntity(result: result)
        let dialogText: String
        switch result.state {
        case .acknowledged:
            dialogText = "Task submitted."
        case .ambiguous:
            dialogText = "Delivery is uncertain. Check status before retrying."
        case .rejected:
            dialogText = "Codex rejected the prompt: \(result.message)"
        case .failed:
            dialogText = "Prompt not sent: \(result.message)"
        }
        return .result(value: entity, dialog: IntentSupport.dialog(dialogText))
    }
}

public struct GetCodexStatusIntent: AppIntent {
    public static var title: LocalizedStringResource { "Get Codex Status" }
    public static var description: IntentDescription? {
        IntentDescription("Read the execution status of a Codex thread.")
    }
    public static var supportedModes: IntentModes { .background }
    public static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }

    @Parameter(title: "Thread")
    public var thread: CodexThreadEntity

    public init() {}

    public func perform() async throws -> some IntentResult & ReturnsValue<CodexStatusEntity> & ProvidesDialog {
        let (resolved, threadID) = try IntentSupport.resolveThread(thread)
        let reconciliation = await resolved.client.reconcilePendingOperation(threadID: threadID)
        let status = try await resolved.client.getStatus(threadID: threadID)
        let entity = CodexStatusEntity(status: status, reconciliation: reconciliation)
        return .result(
            value: entity,
            dialog: IntentSupport.dialog(IntentSupport.statusDialog(status: status, reconciliation: reconciliation))
        )
    }
}

public struct GetCodexResponseIntent: AppIntent {
    public static var title: LocalizedStringResource { "Get Codex Response" }
    public static var description: IntentDescription? {
        IntentDescription("Read the response text from a Codex thread turn.")
    }
    public static var supportedModes: IntentModes { .background }
    public static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }

    @Parameter(title: "Thread")
    public var thread: CodexThreadEntity

    @Parameter(title: "Turn ID")
    public var turnID: String?

    public init() {}

    public func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let (resolved, threadID) = try IntentSupport.resolveThread(thread)
        let trimmedTurnID = turnID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveTurnID = (trimmedTurnID?.isEmpty == false) ? trimmedTurnID : nil
        let response = try await resolved.client.getResponse(threadID: threadID, turnID: effectiveTurnID)
        let dialogText: String
        if !response.text.isEmpty {
            dialogText = "Response ready."
        } else if response.turnStatus == .inProgress {
            dialogText = "Codex is still working."
        } else if let error = response.errorMessage, !error.isEmpty {
            dialogText = "The turn failed: \(error)"
        } else if response.turnID == nil {
            dialogText = "This thread has no turns yet."
        } else {
            dialogText = "No response text yet."
        }
        return .result(value: response.text, dialog: IntentSupport.dialog(dialogText))
    }
}

public struct SteerCodexTurnIntent: AppIntent {
    public static var title: LocalizedStringResource { "Steer Codex Turn" }
    public static var description: IntentDescription? {
        IntentDescription("Send steering instructions to the active turn of a Codex thread.")
    }
    public static var supportedModes: IntentModes { .background }
    public static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }

    @Parameter(title: "Thread")
    public var thread: CodexThreadEntity

    @Parameter(title: "Active Turn ID")
    public var activeTurnID: String

    @Parameter(title: "Instructions")
    public var instructions: String

    public init() {}

    public func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let (resolved, threadID) = try IntentSupport.resolveThread(thread)
        let acknowledgment = try await resolved.client.steerTurn(
            threadID: threadID,
            expectedTurnID: activeTurnID,
            instructions: instructions
        )
        return .result(
            value: acknowledgment.message,
            dialog: IntentSupport.dialog(acknowledgment.message)
        )
    }
}

public struct InterruptCodexTurnIntent: AppIntent {
    public static var title: LocalizedStringResource { "Interrupt Codex Turn" }
    public static var description: IntentDescription? {
        IntentDescription("Interrupt the active turn of a Codex thread.")
    }
    public static var supportedModes: IntentModes { .background }
    public static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }

    @Parameter(title: "Thread")
    public var thread: CodexThreadEntity

    @Parameter(title: "Active Turn ID")
    public var activeTurnID: String

    public init() {}

    public func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let (resolved, threadID) = try IntentSupport.resolveThread(thread)
        let acknowledgment = try await resolved.client.interruptTurn(
            threadID: threadID,
            turnID: activeTurnID
        )
        return .result(
            value: acknowledgment.message,
            dialog: IntentSupport.dialog(acknowledgment.message)
        )
    }
}

public struct ExecuteCodexRPCIntent: AppIntent {
    public static var title: LocalizedStringResource { "Execute Codex RPC" }
    public static var description: IntentDescription? {
        IntentDescription("Call an allowlisted read-only Codex App Server RPC method.")
    }
    public static var supportedModes: IntentModes { .background }
    public static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }

    @Parameter(title: "Method")
    public var method: String

    @Parameter(title: "JSON Parameters")
    public var parameters: String

    public init() {
        parameters = "{}"
    }

    public func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard CodexClient.allowedRPCMethods.contains(method) else {
            throw CodexClientError.methodNotAllowed(method)
        }
        let parsedParameters: JSONValue
        do {
            parsedParameters = try JSONValue.parse(parameters.isEmpty ? "{}" : parameters)
        } catch {
            throw ConnectorIntentError.invalidJSONParameters("The value is not valid JSON.")
        }
        guard parsedParameters.objectValue != nil else {
            throw CodexClientError.invalidParameters("RPC parameters must be a JSON object.")
        }

        let resolved = try ConnectorRuntime.shared.resolve()
        let result = try await resolved.client.executeRPC(method: method, parameters: parsedParameters)
        let encoded = try result.encodedString()
        return .result(value: encoded, dialog: IntentSupport.dialog("RPC completed."))
    }
}
