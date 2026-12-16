# Validation Record

This file records live probes against the installed Codex CLI and the remaining device checks. The probes used Codex CLI `0.178.0-alpha.5` from `/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex` on macOS 27.3.

## Server command verified

```sh
codex app-server --listen ws://127.0.0.1:45123 --ws-auth capability-token --ws-token-file <token-file>
```

The server printed `codex app-server (WebSockets)`, `listening on: ws://127.0.0.1:45123`, and loopback-only guidance. A WebSocket upgrade with `Authorization: Bearer <token>` succeeded. Query-string tokens returned HTTP 401. A wrong bearer token was rejected with HTTP 401 in the Swift client probe.

## Protocol and P0 probes

| Check | Result | Evidence |
|---|---|---|
| Initialize handshake | Pass | `initialize` returned `userAgent`, `codexHome`, `platformFamily`, `platformOs`. Responses omit `jsonrpc`. `initialized` notification accepted. |
| Thread discovery | Pass | `thread/list` returned persisted threads after the connector created them. `thread/start` returned the thread entity fields. |
| Turn acknowledgment | Pass | `turn/start` returned `turn.id` with `status: inProgress`. |
| Detached execution | Pass | The client closed the socket immediately after `turn/start`. A new connection later read the same turn as `inProgress`, then `completed` with the final agent message. |
| Reconnect and status | Pass | Fresh connections called `initialize`, then `thread/read` with `includeTurns: true` and recovered status, turns, items, and final text. |
| `thread/resume` requirement | Confirmed | On a fresh connection, `turn/start` on an unloaded thread failed with `thread not found`. Calling `thread/resume` first loaded the thread and `turn/start` succeeded. |
| Steering | Pass | `turn/steer` with `expectedTurnId` returned the active turn ID. A wrong `expectedTurnId` returned `expected active turn id ... but found ...`. |
| Interrupt | Pass | `turn/interrupt` returned `{}` and the turn became `interrupted`. Interrupting an idle thread returned `no active turn to interrupt`. |
| Operation identity | Pass | `turn/start` `clientUserMessageId` was persisted on the user message item as `clientId` and recovered by `thread/read`. `clientTurnId` on the turn was null, so reconciliation uses the user message `clientId`. |
| Pending approval recovery | Pass | On an approval request (`item/commandExecution/requestApproval`), the probe closed the socket without answering. A new connection saw thread status `active` with `activeFlags: ["waitingOnApproval"]`. `initialize` and `thread/read` did not replay the request. `thread/resume` replayed the same server request on the new connection. The connector ignores it and never auto-approves. `turn/interrupt` declined the command and ended the turn. |
| Auth rejection | Pass | Wrong bearer token returned HTTP 401 and surfaced as `The server rejected the credential.` |

The Python probes that produced these observations ran outside the repository. The Swift package was then validated end to end against the same server with a temporary executable that used `CodexClient` and `WebSocketTransport`:

```text
CONNECT macos test/0.178.0-alpha.5 ... (codex-connector; 1.0.0)
LIST before=1
START thread=01a27c5e-4dec-70d2-8755-9f7a13354dcc ... status=idle
SUBMIT state=acknowledged turn=01a27c5e-4e02-7e30-aaa2-ca27515c5e49 ... reconciled=false
RESPONSE attempt=0 status=inProgress final=false text=
RESPONSE attempt=6 status=completed final=true text=swift-client-ok
STATUS after state=idle activeTurn=nil latest=01a27c5e-4e02-7e30-aaa2-ca27515c5e49 latestStatus=completed error=nil
LONG SUBMIT state=acknowledged turn=01a27c5e-5a6e-7031-aca6-558df3162d32
LONG STATUS immediate state=active active=01a27c5e-5a6e-7031-aca6-558df3162d32
STEER ack=steered turn=01a27c5e-5a6e-7031-aca6-558df3162d32 msg=Steering instructions delivered.
INTERRUPT ack=interrupted turn=01a27c5e-5a6e-7031-aca6-558df3162d32
AFTER INTERRUPT status=interrupted text= error=nil
RPC thread/read id=01a27c5e-4dec-70d2-8755-9f7a13354dcc
RPC REJECT The RPC method thread/delete is not on the allowlist.
LIST after=2 contains=true
AUTH REJECT The server rejected the credential.
DONE thread=01a27c5e-4dec-70d2-8755-9f7a13354dcc
```

Each Swift operation used a separate short-lived connection. The long prompt was submitted, steered, and interrupted from separate connections after the submitting connection had closed.

## Unit tests

`swift test` runs mocked scenarios only. The suite covers:

- JSON-RPC correlation, out-of-order responses, error decoding, notifications, server requests, timeout cleanup, cancellation, and disconnect handling
- Transport URL policy, bearer header construction, and token validation
- Codex handshake payloads, thread listing and pagination, thread start safety, status mapping, response extraction, steering, interruption, allowlist enforcement, and receipt storage
- Ambiguous delivery reconciliation by operation ID, refusal to use prompt text as identity, no automatic retry, and retained receipts
- Approval replay blocking without answering server requests
- Entity identity stability across servers, duplicate-name disambiguation, matcher ranking, and result entity property mapping
- Keychain credential round trip

## Simulator build

An unsigned simulator build completed with `xcodebuild` and produced:

- `CodexConnector.app`
- `CodexConnector.app/Extensions/CodexConnectorIntents.appex`
- `Metadata.appintents` in the extension bundle
- Eight App Intent actions and three entities in `extract.actionsdata`

The App Intents metadata reports explicit authentication policies, `supportedModes: 1`, and `openAppWhenRun: false`.

The built app also installed and launched on an iPhone 17 simulator running iOS 27.3. The configuration screen rendered with the server address field, secure credential field, Save Configuration and Test Connection buttons, and status section. The full suite runs 72 unit tests with zero failures.

## Device validation required before release

These checks need physical hardware and a signing team. They remain release gates.

- Install the signed app and confirm the App Intents extension runs from Shortcuts and Siri without opening the app
- Confirm locked-device behavior for read-only and mutating actions and verify sensitive output stays hidden
- Verify shared App Group defaults and Keychain access group between app and extension under the signed provisioning profile
- Test Siri invocation, audio-only interaction, cancellation, background time limits, and Wi-Fi/cellular transitions
- Confirm desktop Codex clients can open and control the same threads while mobile actions are in use
- Confirm pending approval and clarification requests remain blocked and visible in Codex, and that desktop approval resolves them
- Test on-device Foundation Models prompt compilation and summarization for requirement preservation, syntax accuracy, first-pass success, clarification rate, latency, and total Codex usage
- Benchmark raw dictation against compiled prompts on the target device
- Import and run the exported `.shortcut` files on device
