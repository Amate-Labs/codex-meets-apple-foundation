import AppIntents
import Foundation
import Codex
import Transport

public enum ConnectorIntentError: Error, Equatable, Sendable, LocalizedError {
    case invalidServerURL
    case missingCredential
    case credentialStore(String)
    case serverMismatch
    case invalidJSONParameters(String)

    public var errorDescription: String? {
        switch self {
        case .invalidServerURL:
            return "The saved server address is not a valid WebSocket URL."
        case .missingCredential:
            return "Save the Codex server credential in the Codex Connector app first."
        case .credentialStore(let reason):
            return "Could not read the saved credential: \(reason)"
        case .serverMismatch:
            return "That Codex thread belongs to a different configured server. Pick a thread from the current server."
        case .invalidJSONParameters(let reason):
            return "JSON parameters are invalid: \(reason)"
        }
    }
}

public struct ResolvedConnector: Sendable {
    public let serverURL: URL
    public let client: CodexClient

    public init(serverURL: URL, client: CodexClient) {
        self.serverURL = serverURL
        self.client = client
    }
}

public struct ConnectorRuntime: Sendable {
    public static let shared = ConnectorRuntime()

    private let configurationStore: SharedConfigurationStore
    private let credentialStore: KeychainCredentialStore

    public init(
        configurationStore: SharedConfigurationStore = SharedConfigurationStore(),
        credentialStore: KeychainCredentialStore = KeychainCredentialStore()
    ) {
        self.configurationStore = configurationStore
        self.credentialStore = credentialStore
    }

    public func resolve() throws -> ResolvedConnector {
        guard let rawURL = configurationStore.loadServerURLString()?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawURL.isEmpty
        else {
            throw CodexClientError.notConfigured
        }
        guard let url = URL(string: rawURL),
              let scheme = url.scheme?.lowercased(), scheme == "ws" || scheme == "wss",
              let host = url.host, !host.isEmpty
        else {
            throw ConnectorIntentError.invalidServerURL
        }

        let token: String
        do {
            guard let stored = try credentialStore.loadToken()?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !stored.isEmpty
            else {
                throw ConnectorIntentError.missingCredential
            }
            token = stored
        } catch let error as ConnectorIntentError {
            throw error
        } catch {
            throw ConnectorIntentError.credentialStore(error.localizedDescription)
        }

        let configuration = try CodexClientConfiguration(serverURL: url, bearerToken: token)
        let client = CodexClient(
            configuration: configuration,
            pendingOperationStore: configurationStore.makePendingOperationStore()
        )
        return ResolvedConnector(serverURL: url, client: client)
    }
}

enum IntentSupport {
    static func dialog(_ text: String) -> IntentDialog {
        IntentDialog(LocalizedStringResource(stringLiteral: text))
    }

    static func resolveThread(
        _ entity: CodexThreadEntity,
        runtime: ConnectorRuntime = .shared
    ) throws -> (resolved: ResolvedConnector, threadID: String) {
        let resolved = try runtime.resolve()
        let configuredServerKey = CodexServerIdentity.canonicalString(for: resolved.serverURL)
        guard entity.serverURLString == configuredServerKey else {
            throw ConnectorIntentError.serverMismatch
        }
        return (resolved, entity.threadID)
    }

    static func statusDialog(status: CodexExecutionStatus, reconciliation: TurnSubmissionResult?) -> String {
        if let reconciliation, reconciliation.state == .acknowledged {
            return "Codex confirmed the earlier prompt was delivered."
        }

        switch status.state {
        case .waitingOnApproval:
            return "Codex is waiting for approval. Open Codex to review it."
        case .waitingOnUserInput:
            return "Codex is waiting for your input. Open Codex to answer."
        case .active:
            return "Codex is working."
        case .systemError:
            if let error = status.errorMessage, !error.isEmpty {
                return "Codex reported a system error: \(error)"
            }
            return "Codex reported a system error."
        case .idle:
            if let error = status.errorMessage, !error.isEmpty {
                return "Codex is idle. The last turn failed: \(error)"
            }
            return "Codex is idle."
        }
    }
}
