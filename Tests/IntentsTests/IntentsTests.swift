import Foundation
import XCTest
import AppIntents
import Codex
@testable import Intents

final class CodexServerIdentityTests: XCTestCase {
    func testCanonicalizesSchemeHostPortAndTrailingSlash() {
        let first = URL(string: "WSS://Codex.Example.com:443/ws/")!
        let second = URL(string: "wss://codex.example.com/ws")!
        XCTAssertEqual(CodexServerIdentity.canonicalString(for: first), "wss://codex.example.com/ws")
        XCTAssertEqual(CodexServerIdentity.canonicalString(for: first), CodexServerIdentity.canonicalString(for: second))
    }

    func testDistinguishesDifferentPortsAndPaths() {
        let base = URL(string: "wss://codex.example.com/ws")!
        let otherPort = URL(string: "wss://codex.example.com:8443/ws")!
        let otherPath = URL(string: "wss://codex.example.com/other")!
        XCTAssertNotEqual(CodexServerIdentity.canonicalString(for: base), CodexServerIdentity.canonicalString(for: otherPort))
        XCTAssertNotEqual(CodexServerIdentity.canonicalString(for: base), CodexServerIdentity.canonicalString(for: otherPath))
    }

    func testDropsUserInfoAndFragment() {
        let url = URL(string: "wss://user:pass@codex.example.com/ws#frag")!
        XCTAssertEqual(CodexServerIdentity.canonicalString(for: url), "wss://codex.example.com/ws")
    }
}

final class CodexThreadEntityIDTests: XCTestCase {
    func testRoundTripsServerAndThread() throws {
        let serverURL = URL(string: "wss://codex.example.com:8443/ws")!
        let identity = CodexThreadEntityID(serverURL: serverURL, threadID: "thread-123")
        let raw = identity.rawValue
        XCTAssertFalse(raw.contains("+"))
        XCTAssertFalse(raw.contains("/"))
        XCTAssertFalse(raw.contains("="))
        let decoded = try XCTUnwrap(CodexThreadEntityID(rawValue: raw))
        XCTAssertEqual(decoded, identity)
        XCTAssertEqual(decoded.threadID, "thread-123")
        XCTAssertEqual(decoded.serverKey, "wss://codex.example.com:8443/ws")
    }

    func testSameThreadOnDifferentServersHasDifferentID() {
        let threadID = "thread-1"
        let a = CodexThreadEntityID(serverURL: URL(string: "wss://a.example.com/ws")!, threadID: threadID)
        let b = CodexThreadEntityID(serverURL: URL(string: "wss://b.example.com/ws")!, threadID: threadID)
        XCTAssertNotEqual(a.rawValue, b.rawValue)
    }

    func testCanonicalServerURLsProduceSameID() {
        let a = CodexThreadEntityID(serverURL: URL(string: "WSS://A.Example.com:443/ws/")!, threadID: "t1")
        let b = CodexThreadEntityID(serverURL: URL(string: "wss://a.example.com/ws")!, threadID: "t1")
        XCTAssertEqual(a.rawValue, b.rawValue)
    }

    func testRejectsMalformedIDs() {
        XCTAssertNil(CodexThreadEntityID(rawValue: "no-dot"))
        XCTAssertNil(CodexThreadEntityID(rawValue: "!!!.thread"))
        XCTAssertNil(CodexThreadEntityID(rawValue: ".thread"))
        XCTAssertNil(CodexThreadEntityID(rawValue: "aGVsbG8."))
    }
}

final class CodexThreadMatcherTests: XCTestCase {
    private func thread(id: String, name: String?, preview: String = "", cwd: String = "/tmp/project", updatedAt: Int64 = 0) -> CodexThread {
        CodexThread(
            id: id,
            name: name,
            preview: preview,
            cwd: cwd,
            createdAt: 0,
            updatedAt: updatedAt,
            status: .idle,
            turns: []
        )
    }

    func testEmptyQueryReturnsAllThreadsNewestFirst() {
        let threads = [
            thread(id: "t1", name: "Older", updatedAt: 10),
            thread(id: "t2", name: "Newer", updatedAt: 20),
            thread(id: "t3", name: "Same", updatedAt: 20),
        ]
        let matches = CodexThreadMatcher.match(query: "   ", threads: threads)
        XCTAssertEqual(matches.map(\.id), ["t2", "t3", "t1"])
    }

    func testCaseInsensitivePrefixMatch() {
        let threads = [
            thread(id: "t1", name: "Deploy API"),
            thread(id: "t2", name: "Fix tests"),
        ]
        XCTAssertEqual(CodexThreadMatcher.match(query: "deploy", threads: threads).map(\.id), ["t1"])
    }

    func testDuplicateExactNamesAreAllReturnedForExplicitDisambiguation() {
        let threads = [
            thread(id: "t1", name: "Deploy API", cwd: "/tmp/a", updatedAt: 10),
            thread(id: "t2", name: "Deploy API", cwd: "/tmp/b", updatedAt: 20),
            thread(id: "t3", name: "Deploy API v2", cwd: "/tmp/c", updatedAt: 30),
        ]
        let matches = CodexThreadMatcher.match(query: "Deploy API", threads: threads)
        XCTAssertEqual(Set(matches.map(\.id)), ["t1", "t2"])
        XCTAssertEqual(matches.count, 2)
    }

    func testExactMatchWinsOverSubstringMatches() {
        let threads = [
            thread(id: "t1", name: "Status page"),
            thread(id: "t2", name: "Status"),
            thread(id: "t3", name: "Status API"),
        ]
        XCTAssertEqual(CodexThreadMatcher.match(query: "status", threads: threads).map(\.id), ["t2"])
    }

    func testSubstringMatchesAreSortedByUpdatedAtThenID() {
        let threads = [
            thread(id: "t2", name: "Fix login bug", updatedAt: 10),
            thread(id: "t1", name: "Fix signup bug", updatedAt: 10),
            thread(id: "t3", name: "Fix logout bug", updatedAt: 20),
        ]
        XCTAssertEqual(CodexThreadMatcher.match(query: "fix", threads: threads).map(\.id), ["t3", "t1", "t2"])
    }

    func testMatchesIdPreviewAndWorkingDirectory() {
        let threads = [
            thread(id: "abc-123", name: "Unrelated", preview: "Investigate crash", cwd: "/Users/me/MyProject"),
            thread(id: "other", name: "Other", preview: "nothing", cwd: "/Users/me/Elsewhere"),
        ]
        XCTAssertEqual(CodexThreadMatcher.match(query: "abc-123", threads: threads).map(\.id), ["abc-123"])
        XCTAssertEqual(CodexThreadMatcher.match(query: "crash", threads: threads).map(\.id), ["abc-123"])
        XCTAssertEqual(CodexThreadMatcher.match(query: "myproject", threads: threads).map(\.id), ["abc-123"])
    }

    func testNoMatchesReturnsEmpty() {
        let threads = [thread(id: "t1", name: "Alpha"), thread(id: "t2", name: "Beta")]
        XCTAssertTrue(CodexThreadMatcher.match(query: "gamma", threads: threads).isEmpty)
    }
}

final class CodexEntityTests: XCTestCase {
    private func thread(id: String = "t1", name: String? = "Deploy API") -> CodexThread {
        CodexThread(
            id: id,
            name: name,
            preview: "Preview",
            cwd: "/tmp/project",
            createdAt: 10,
            updatedAt: 20,
            status: .idle,
            turns: []
        )
    }

    func testThreadEntityEncodesServerIdentityAndExposesProperties() {
        let serverURL = URL(string: "wss://codex.example.com/ws")!
        let entity = CodexThreadEntity(thread: thread(), serverURL: serverURL)
        XCTAssertEqual(entity.id, CodexThreadEntityID(serverURL: serverURL, threadID: "t1").rawValue)
        XCTAssertEqual(entity.threadID, "t1")
        XCTAssertEqual(entity.name, "Deploy API")
        XCTAssertEqual(entity.workingDirectory, "/tmp/project")
        XCTAssertEqual(entity.preview, "Preview")
        XCTAssertEqual(entity.serverURLString, "wss://codex.example.com/ws")
        XCTAssertEqual(CodexThreadEntityID(rawValue: entity.id)?.threadID, "t1")
        XCTAssertEqual(entity.$workingDirectory.title, "Working Directory")
    }

    func testThreadEntityUsesPreviewFallbackForName() {
        let entity = CodexThreadEntity(thread: thread(name: nil), serverURL: URL(string: "wss://codex.example.com/ws")!)
        XCTAssertEqual(entity.name, "Preview")
    }

    func testTurnSubmissionEntityMapsDeliveryResultAndExposesProperties() {
        let result = TurnSubmissionResult(
            operationID: "op-1",
            threadID: "t1",
            state: .ambiguous,
            turnID: nil,
            message: "Delivery is uncertain.",
            reconciled: false
        )
        let entity = CodexTurnSubmissionEntity(result: result)
        XCTAssertEqual(entity.id, "op-1")
        XCTAssertEqual(entity.threadID, "t1")
        XCTAssertEqual(entity.turnID, "")
        XCTAssertEqual(entity.deliveryStatus, "ambiguous")
        XCTAssertEqual(entity.message, "Delivery is uncertain.")
        XCTAssertFalse(entity.reconciled)
        XCTAssertEqual(entity.$deliveryStatus.title, "Delivery Status")
        XCTAssertEqual(entity.$turnID.title, "Turn ID")
    }

    func testStatusEntityMapsExecutionStatusAndPendingReconciliation() {
        let status = CodexExecutionStatus(
            thread: CodexThread(
                id: "t1",
                name: "Release",
                preview: "",
                cwd: "/tmp/project",
                createdAt: 1,
                updatedAt: 50,
                status: .active(activeFlags: [.waitingOnApproval]),
                turns: [
                    CodexTurn(id: "u1", status: .inProgress, items: [], error: CodexTurnError(message: "blocked")),
                ]
            )
        )
        let reconciliation = TurnSubmissionResult(
            operationID: "op-1",
            threadID: "t1",
            state: .acknowledged,
            turnID: "u1",
            message: "Prompt delivered.",
            reconciled: true
        )
        let entity = CodexStatusEntity(status: status, reconciliation: reconciliation)
        XCTAssertEqual(entity.threadID, "t1")
        XCTAssertEqual(entity.threadName, "Release")
        XCTAssertEqual(entity.state, "waitingOnApproval")
        XCTAssertEqual(entity.activeTurnID, "u1")
        XCTAssertEqual(entity.latestTurnID, "u1")
        XCTAssertEqual(entity.latestTurnStatus, "inProgress")
        XCTAssertTrue(entity.waitingOnApproval)
        XCTAssertFalse(entity.waitingOnUserInput)
        XCTAssertEqual(entity.errorMessage, "blocked")
        XCTAssertEqual(entity.pendingOperationState, "acknowledged")
        XCTAssertEqual(entity.pendingOperationTurnID, "u1")
        XCTAssertEqual(entity.pendingOperationMessage, "Prompt delivered.")
        XCTAssertEqual(entity.$state.title, "State")
    }

    func testIntentAuthenticationPoliciesAndBackgroundModes() {
        XCTAssertEqual(ListCodexThreadsIntent.authenticationPolicy, .requiresAuthentication)
        XCTAssertEqual(GetCodexStatusIntent.authenticationPolicy, .requiresAuthentication)
        XCTAssertEqual(GetCodexResponseIntent.authenticationPolicy, .requiresAuthentication)
        XCTAssertEqual(StartCodexThreadIntent.authenticationPolicy, .requiresLocalDeviceAuthentication)
        XCTAssertEqual(SendCodexPromptIntent.authenticationPolicy, .requiresLocalDeviceAuthentication)
        XCTAssertEqual(SteerCodexTurnIntent.authenticationPolicy, .requiresLocalDeviceAuthentication)
        XCTAssertEqual(InterruptCodexTurnIntent.authenticationPolicy, .requiresLocalDeviceAuthentication)
        XCTAssertEqual(ExecuteCodexRPCIntent.authenticationPolicy, .requiresLocalDeviceAuthentication)
    }

    func testRPCAllowlistIsExplicitAndReadOnly() {
        let allowlist = CodexClient.allowedRPCMethods
        XCTAssertTrue(allowlist.contains("thread/list"))
        XCTAssertTrue(allowlist.contains("thread/read"))
        XCTAssertTrue(allowlist.contains("thread/turns/list"))
        XCTAssertFalse(allowlist.contains("thread/start"))
        XCTAssertFalse(allowlist.contains("turn/start"))
        XCTAssertFalse(allowlist.contains("thread/delete"))
        XCTAssertFalse(allowlist.contains("fs/writeFile"))
        XCTAssertFalse(allowlist.contains("initialize"))
    }
}

final class ConnectorStorageTests: XCTestCase {
    func testSharedConfigurationStoreRoundTripsServerURL() {
        let suite = "CodexConnectorIntentsTests.\(UUID().uuidString)"
        let store = SharedConfigurationStore(suiteName: suite)
        XCTAssertNil(store.loadServerURLString())
        store.saveServerURLString("wss://codex.example.com/ws")
        XCTAssertEqual(store.loadServerURLString(), "wss://codex.example.com/ws")
        store.saveServerURLString(nil)
        XCTAssertNil(store.loadServerURLString())
        UserDefaults().removePersistentDomain(forName: suite)
    }

    func testRuntimeThrowsNotConfiguredWithoutServerURL() {
        let suite = "CodexConnectorIntentsTests.\(UUID().uuidString)"
        let runtime = ConnectorRuntime(
            configurationStore: SharedConfigurationStore(suiteName: suite),
            credentialStore: KeychainCredentialStore(service: "test-\(suite)", account: "token", accessGroup: nil)
        )
        XCTAssertThrowsError(try runtime.resolve()) { error in
            XCTAssertEqual(error as? CodexClientError, .notConfigured)
        }
        UserDefaults().removePersistentDomain(forName: suite)
    }

    func testRuntimeRejectsMalformedServerURLBeforeReadingCredential() {
        let suite = "CodexConnectorIntentsTests.\(UUID().uuidString)"
        let store = SharedConfigurationStore(suiteName: suite)
        store.saveServerURLString("not a url")
        let runtime = ConnectorRuntime(
            configurationStore: store,
            credentialStore: KeychainCredentialStore(service: "test-\(suite)", account: "token", accessGroup: nil)
        )
        XCTAssertThrowsError(try runtime.resolve()) { error in
            XCTAssertEqual(error as? ConnectorIntentError, .invalidServerURL)
        }
        UserDefaults().removePersistentDomain(forName: suite)
    }

    func testKeychainCredentialStoreRoundTripsToken() throws {
        let service = "CodexConnectorTests.\(UUID().uuidString)"
        let store = KeychainCredentialStore(service: service, account: "bearer-token", accessGroup: nil)
        try store.deleteToken()
        XCTAssertNil(try store.loadToken())

        try store.saveToken("first-token")
        XCTAssertEqual(try store.loadToken(), "first-token")

        try store.saveToken("second-token")
        XCTAssertEqual(try store.loadToken(), "second-token")

        try store.deleteToken()
        XCTAssertNil(try store.loadToken())
    }
}
