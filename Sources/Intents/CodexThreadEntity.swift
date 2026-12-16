import AppIntents
import Foundation
import Codex

public enum CodexServerIdentity {
    public static func canonicalString(for url: URL) -> String {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: true) else {
            return url.absoluteString
        }

        let scheme = components.scheme?.lowercased() ?? ""
        components.scheme = scheme.isEmpty ? nil : scheme
        components.host = components.host?.lowercased()
        components.user = nil
        components.password = nil
        components.fragment = nil

        if let port = components.port {
            if (scheme == "wss" && port == 443) || (scheme == "ws" && port == 80) {
                components.port = nil
            }
        }

        var path = components.path
        if path == "/" {
            path = ""
        }
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        components.path = path

        return components.string ?? url.absoluteString
    }
}

public struct CodexThreadEntityID: Hashable, Codable, Sendable, CustomStringConvertible {
    public let serverKey: String
    public let threadID: String

    public init(serverURL: URL, threadID: String) {
        self.serverKey = CodexServerIdentity.canonicalString(for: serverURL)
        self.threadID = threadID
    }

    public init?(rawValue: String) {
        let parts = rawValue.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        guard let serverData = Self.base64URLDecode(String(parts[0])),
              let serverKey = String(data: serverData, encoding: .utf8),
              !serverKey.isEmpty
        else {
            return nil
        }
        let threadID = String(parts[1])
        guard !threadID.isEmpty else { return nil }
        self.serverKey = serverKey
        self.threadID = threadID
    }

    public var rawValue: String {
        let encodedServer = Self.base64URLEncode(Data(serverKey.utf8))
        return "\(encodedServer).\(threadID)"
    }

    public var description: String {
        rawValue
    }

    private static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func base64URLDecode(_ value: String) -> Data? {
        var base64 = value
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = base64.count % 4
        if remainder > 0 {
            base64.append(String(repeating: "=", count: 4 - remainder))
        }
        return Data(base64Encoded: base64)
    }
}

public enum CodexThreadMatcher {
    public static func match(query: String, threads: [CodexThread]) -> [CodexThread] {
        let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedQuery.isEmpty else {
            return sorted(threads)
        }

        var scored: [(thread: CodexThread, score: Int)] = []
        for thread in threads {
            let name = thread.displayName.lowercased()
            let directoryName = URL(fileURLWithPath: thread.cwd).lastPathComponent.lowercased()
            let cwd = thread.cwd.lowercased()
            let preview = thread.preview.lowercased()
            let id = thread.id.lowercased()

            let score: Int
            if name == normalizedQuery
                || id == normalizedQuery
                || cwd == normalizedQuery
                || directoryName == normalizedQuery {
                score = 100
            } else if name.hasPrefix(normalizedQuery) {
                score = 80
            } else if name.contains(normalizedQuery) {
                score = 60
            } else if directoryName.contains(normalizedQuery) || cwd.contains(normalizedQuery) {
                score = 50
            } else if preview.contains(normalizedQuery) {
                score = 40
            } else if id.hasPrefix(normalizedQuery) {
                score = 30
            } else {
                score = 0
            }

            if score > 0 {
                scored.append((thread, score))
            }
        }

        let exactMatches = scored.filter { $0.score == 100 }
        let pool = exactMatches.isEmpty ? scored : exactMatches
        return pool
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                if lhs.thread.updatedAt != rhs.thread.updatedAt { return lhs.thread.updatedAt > rhs.thread.updatedAt }
                return lhs.thread.id < rhs.thread.id
            }
            .map(\.thread)
    }

    private static func sorted(_ threads: [CodexThread]) -> [CodexThread] {
        threads.sorted { lhs, rhs in
            if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
            return lhs.id < rhs.id
        }
    }
}

public struct CodexThreadEntity: AppEntity, Sendable {
    public static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Codex Thread")
    }

    public static var defaultQuery: CodexThreadQuery {
        CodexThreadQuery()
    }

    public static var authenticationPolicy: IntentAuthenticationPolicy {
        .requiresLocalDeviceAuthentication
    }

    public let id: String
    public let serverURLString: String
    public let updatedAt: Int64
    @Property(identifier: "threadID", title: "Thread ID")
    public var threadID: String
    @Property(identifier: "name", title: "Name")
    public var name: String
    @Property(identifier: "workingDirectory", title: "Working Directory")
    public var workingDirectory: String
    @Property(identifier: "preview", title: "Preview")
    public var preview: String

    public init(thread: CodexThread, serverURL: URL) {
        let identity = CodexThreadEntityID(serverURL: serverURL, threadID: thread.id)
        self.id = identity.rawValue
        self.serverURLString = identity.serverKey
        self.updatedAt = thread.updatedAt
        self._threadID = Property(identifier: "threadID", title: "Thread ID")
        self._name = Property(identifier: "name", title: "Name")
        self._workingDirectory = Property(identifier: "workingDirectory", title: "Working Directory")
        self._preview = Property(identifier: "preview", title: "Preview")
        self._threadID.wrappedValue = thread.id
        self._name.wrappedValue = thread.displayName
        self._workingDirectory.wrappedValue = thread.cwd
        self._preview.wrappedValue = thread.preview
    }

    public var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(workingDirectory)")
    }
}

public struct CodexThreadQuery: EntityQuery, EntityStringQuery {
    public init() {}

    public func entities(for identifiers: [String]) async throws -> [CodexThreadEntity] {
        let resolved = try ConnectorRuntime.shared.resolve()
        let configuredServerKey = CodexServerIdentity.canonicalString(for: resolved.serverURL)
        let requested = identifiers.compactMap { rawValue -> CodexThreadEntityID? in
            guard let identity = CodexThreadEntityID(rawValue: rawValue),
                  identity.serverKey == configuredServerKey
            else {
                return nil
            }
            return identity
        }
        guard !requested.isEmpty else { return [] }

        let threads = try await resolved.client.listThreads()
        var threadsByID: [String: CodexThread] = [:]
        for thread in threads {
            threadsByID[thread.id] = thread
        }

        return requested.compactMap { identity in
            guard let thread = threadsByID[identity.threadID] else { return nil }
            return CodexThreadEntity(thread: thread, serverURL: resolved.serverURL)
        }
    }

    public func suggestedEntities() async throws -> [CodexThreadEntity] {
        let resolved = try ConnectorRuntime.shared.resolve()
        let threads = try await resolved.client.listThreads()
        return threads.map { CodexThreadEntity(thread: $0, serverURL: resolved.serverURL) }
    }

    public func entities(matching string: String) async throws -> [CodexThreadEntity] {
        let resolved = try ConnectorRuntime.shared.resolve()
        let threads = try await resolved.client.listThreads()
        let matches = CodexThreadMatcher.match(query: string, threads: threads)
        return matches.map { CodexThreadEntity(thread: $0, serverURL: resolved.serverURL) }
    }
}
