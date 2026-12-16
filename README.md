# Codex Connector for Apple Shortcuts

A minimal iOS app, App Intents extension, and Swift package that let Shortcuts talk to a long-running Codex App Server over an authenticated WebSocket. Shortcuts handles dictation, prompt compilation, orchestration, and speech. The Swift code handles transport, JSON-RPC, Codex protocol methods, typed App Intents, and Keychain storage. Codex owns threads, history, and execution.

The implementation follows `../ideation/codex-connector-handoff.md` and `AGENTS.md`.

## Layout

```text
Package.swift                 Swift package (Transport, JSONRPC, Codex, Intents)
Sources/
  Transport/                  RPCTransport protocol and WebSocketTransport
  JSONRPC/                    JSON value model, message codec, JSONRPCClient actor
  Codex/                      Typed Codex client, models, configuration, Keychain
  Intents/                    App Intents, entities, queries, runtime wiring
App/                          Minimal SwiftUI configuration screen
AppIntentsExtension/          ExtensionKit App Intents extension entry point
Tests/                        Unit tests with mocked transports
Schemas/codex/                Generated Codex app-server schemas
Shortcuts/                    Shortcut build guide and source manifests
Prompts/                      Versioned prompt compiler and summarizer templates
Docs/validation.md            Live server probes and device validation checklist
Docs/manual-test-matrix.md    Beginner-friendly manual verification matrix
Docs/carplay.md               Voice-only CarPlay setup and checklist
project.yml                   XcodeGen project definition
CodexConnector.xcodeproj      Generated Xcode project
```

## Requirements

- Xcode 27.3 or newer with the iOS 26 SDK or newer
- Codex CLI that exposes `app-server --listen`, `--ws-auth capability-token`, and `--ws-token-file`
- An Apple Intelligence device for the on-device prompt compiler and summarizer in Shortcuts
- Apple Developer Program signing for reliable physical-device installation

The generated schemas and live probes in this repository used Codex CLI `0.178.0-alpha.5`.

## 1. Run one persistent authenticated Codex App Server

Generate a capability token and keep it out of source control:

```sh
mkdir -p ~/.codex-connector
chmod 700 ~/.codex-connector
openssl rand -hex 32 | tr -d '\n' > ~/.codex-connector/ws-token
chmod 600 ~/.codex-connector/ws-token
```

Start the server once on the development machine. Keep this process running across Shortcut invocations. The app never spawns a server.

```sh
codex app-server \
  --listen ws://127.0.0.1:45123 \
  --ws-auth capability-token \
  --ws-token-file "$HOME/.codex-connector/ws-token"
```

The server reports `readyz` and `healthz` endpoints on the same port. Its WebSocket endpoint expects `Authorization: Bearer <token>` on the upgrade request. The local listener binds loopback only by default. For an iPhone or iPad, put it behind a trusted TLS tunnel or reverse proxy that forwards WebSocket upgrades and the `Authorization` header, then use the `wss://` URL in the app. The client rejects plain `ws://` URLs except loopback hosts.

Official Codex docs describe WebSocket transport as experimental and unsupported. They do not provide a token provisioning command; generating the token file is an operator step. Prefer `--ws-token-file`. The alternative `--ws-token-sha256 HEX` is only a verifier and the client still needs the original token. Signed bearer tokens are available with `--ws-auth signed-bearer-token --ws-shared-secret-file` plus optional issuer, audience, and clock-skew flags. Non-loopback WebSocket listeners currently allow unauthenticated connections by default during rollout, so always configure authentication and terminate TLS outside Codex. See the [official App Server docs](https://learn.chatgpt.com/docs/app-server).

Do not expose the server without authentication. Treat the capability token as a password and rotate it if it leaks.

## 2. Build and sign the app and extension

Regenerate the Xcode project after changing `project.yml`:

```sh
xcodegen generate
```

Open `CodexConnector.xcodeproj` and select your development team. The project is configured for the `amatelabs.xyz` reverse-DNS identifiers:

- Bundle identifiers: `xyz.amatelabs.codexconnector` and `xyz.amatelabs.codexconnector.intents`
- App Group: `group.xyz.amatelabs.codexconnector`
- Keychain access group: `$(AppIdentifierPrefix)xyz.amatelabs.codexconnector.shared`
- `CodexKeychainAccessGroup` in both `Info.plist` files
- Constants in `Sources/Codex/ConnectorStorage.swift`

If you fork the project under another domain, update all of those together and regenerate the project with `xcodegen generate`.

The app and extension share the App Group defaults suite and Keychain access group. Signed builds expand `$(AppIdentifierPrefix)` in the Info.plist key. If the group is unavailable or the app runs unsigned in a simulator, the Keychain store falls back to the default access group.

An unsigned simulator build was verified with:

```sh
xcodebuild -project CodexConnector.xcodeproj \
  -scheme CodexConnector \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

The build embeds `CodexConnectorIntents.appex` in `CodexConnector.app/Extensions/` and exports App Intents metadata with all eight actions and the three entities.

## 3. Configure the app

Open Codex Connector and enter:

1. The secure WebSocket URL, for example `wss://codex-connector.example.com/ws`
2. The bearer token from `~/.codex-connector/ws-token`

Tap Save Configuration, then Test Connection. The server URL is stored in shared defaults. The token is stored in Keychain with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`. The app never writes the token to defaults, logs, or entity identifiers.

## App Intents

| Action | Inputs | Output | Authentication policy |
|---|---|---|---|
| List Codex Threads | Optional project filter | Thread entities | `requiresAuthentication` |
| Start Codex Thread | Working directory, optional model | Thread entity | `requiresLocalDeviceAuthentication` |
| Send Codex Prompt | Thread, compiled prompt | Turn submission entity with turn ID and delivery status | `requiresLocalDeviceAuthentication` |
| Get Codex Status | Thread | Typed status entity | `requiresAuthentication` |
| Get Codex Response | Thread, optional turn ID | Response text | `requiresAuthentication` |
| Steer Codex Turn | Thread, active turn ID, instructions | Acknowledgment | `requiresLocalDeviceAuthentication` |
| Interrupt Codex Turn | Thread, active turn ID | Acknowledgment | `requiresLocalDeviceAuthentication` |
| Execute Codex RPC | Allowlisted method, JSON object parameters | JSON response | `requiresLocalDeviceAuthentication` |

All actions opt into background execution. Each action opens one short-lived authenticated WebSocket, runs `initialize`, performs the logical transaction, and closes the connection. No action uses `LongRunningIntent` because every transaction returns after acknowledgment or one read, with bounded per-request timeouts. The `initialized` notification follows the initialize response. The client accepts Codex responses that omit the `jsonrpc` field.

Thread entities encode the canonical server URL and the thread ID, so the same thread ID on two servers produces different entity IDs. Name lookup returns all exact matches, which makes Shortcuts show a picker when names collide. The matcher also checks working directory, preview text, and ID prefixes.

### Restricted RPC allowlist

`Execute Codex RPC` only accepts these read-only methods:

`thread/list`, `thread/read`, `thread/turns/list`, `thread/items/list`, `thread/loaded/list`, `thread/goal/get`, `thread/attachment/list`, `threadSection/list`, `model/list`, `modelProvider/list`, `mcpServerStatus/list`.

The action rejects other methods before opening a connection. All RPC calls still require the stored bearer token.

## Delivery safety and approvals

`Send Codex Prompt` captures the thread state before sending, generates a local operation ID, and persists a minimal receipt in shared defaults. The receipt stores only the operation ID, thread ID, pre-submit turn IDs, and timestamp. It does not store prompt text.

The prompt goes to `turn/start` as `clientUserMessageId`. Codex persists that value on the user message item as `clientId`. If the connection drops or times out after transmission, the client reconnects, reads authoritative thread state, and confirms delivery only when a new turn contains that operation ID. Matching prompt text alone never confirms delivery. Inconclusive reconciliation returns `ambiguous`, keeps the receipt, and does not retry. `Get Codex Status` retries reconciliation from the saved receipt without resubmitting the prompt.

Server-initiated approval, permission, and user-input requests are recorded and ignored. The client never answers them automatically. A thread with `waitingOnApproval` or `waitingOnUserInput` blocks new prompt submission with a concise explanation. Codex replays pending requests after `thread/resume`; the connector still leaves them unanswered so the desktop client can resolve them.

## Prompts and Shortcuts

- `Prompts/compiler.md` compiles spoken text into Markdown for Codex.
- `Prompts/summarizer.md` summarizes status and results for speech.
- `Prompts/VERSION` and `Prompts/CHANGELOG.md` version the templates independently of the Swift package.
- `Shortcuts/README.md` explains how to build and export the five Shortcuts on device.
- `Shortcuts/source/` contains the action graph source manifests.

Binary `.shortcut` exports and Apple Intelligence `Use Model` configuration must be created and exported in the Shortcuts app on a compatible device. The repository includes the source manifests and setup instructions instead of unverified binary exports.

## CarPlay

CarPlay support is voice-only through Siri running the `Talk to Codex` and `Codex Status` shortcuts. The app needs no CarPlay entitlement for this path because CarPlay shows Siri's normal voice interface, not a Codex Connector screen. A custom CarPlay UI would require an Apple-approved app category and entitlement, so it stays out of scope.

Enable Siri, allow running scripts in Shortcuts, add Siri phrases for the voice shortcuts, and invoke them from the CarPlay voice button while parked. Authentication policies still apply on a locked iPhone. See `Docs/carplay.md` for setup, safety rules, and the manual checklist.

## Tests and validation

Run unit tests with mocked transports:

```sh
swift test
```

The suite covers JSON-RPC correlation, error decoding, notifications, server-initiated requests, timeouts, cancellation, transport security, Codex wire payloads, entity matching, identity encoding, allowlist enforcement, Keychain storage, and the ambiguous-delivery state machine. Unit tests never contact a live server.

See `Docs/validation.md` for live server probe results, including detached execution, reconnection, approval replay, authentication rejection, steering, and interruption. Follow `Docs/manual-test-matrix.md` for the short verification path that covers a remote app server, simulator smoke tests, signed device install, core App Intent checks, P0 safety behaviors, voice Shortcuts, and security checks.

## Remaining device gates

Before treating the system as complete, validate on physical iPhone and iPad hardware:

- Signed app installs and the App Intents extension runs without opening the app
- Siri invocation and Shortcuts discovery show the eight actions
- Locked-device policy blocks read and mutate actions as configured
- Keychain sharing works between app and extension under the signed team and App Group
- Background time limits, cancellation, and Wi-Fi/cellular transitions behave as expected
- Threads created from the connector appear in the desktop Codex client and remain controllable there
- Pending approvals stay blocked until reviewed in Codex
- On-device Foundation Models compile and summarize accurately on the target language and device
- Exported `.shortcut` files import cleanly and match the source manifests
